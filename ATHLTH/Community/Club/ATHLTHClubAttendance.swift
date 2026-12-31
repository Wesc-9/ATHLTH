import CoreLocation
import SwiftUI

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

/// When attendance can be registered. The server follows the same limits.
enum ATHLTHClubAttendancePolicy {
    static let margin: TimeInterval = 3_600
    static let coachWindow: TimeInterval = 14 * 86_400

    static func canCheckIn(start: Date, end: Date, now: Date) -> Bool {
        now >= start.addingTimeInterval(-margin) && now <= end.addingTimeInterval(margin)
    }

    static func canMark(start: Date, now: Date) -> Bool {
        now >= start.addingTimeInterval(-margin) && now <= start.addingTimeInterval(coachWindow)
    }

    /// A weekly session is one event, so attendance belongs to a day (UTC).
    static func dayKey(_ start: Date) -> String {
        start.formatted(.iso8601.year().month().day())
    }

    /// The session a page is about when no day was chosen: the one now or
    /// next, but the last one until a day after it ended.
    static func defaultStart(_ event: CommunityGroupEventRecord, now: Date) -> Date {
        guard event.repeatRule == "weekly" else { return event.startsAt }
        let week: TimeInterval = 7 * 86_400
        guard let next = event.nextOccurrenceStart(relativeTo: now) else {
            guard let until = event.repeatUntil, until > event.startsAt else { return event.startsAt }
            let weeks = (until.timeIntervalSince(event.startsAt) / week).rounded(.down)
            return event.startsAt.addingTimeInterval(weeks * week)
        }
        let previous = next.addingTimeInterval(-week)
        let isRecent = now.timeIntervalSince(event.occurrenceEnd(for: previous)) < 86_400
        return next > now && previous >= event.startsAt && isRecent ? previous : next
    }

    static func meetingPoint(_ event: CommunityGroupEventRecord) -> PlannedWorkoutMeetingPoint? {
        guard let latitude = event.meetingLatitude, let longitude = event.meetingLongitude else { return nil }
        return PlannedWorkoutMeetingPoint(name: event.meetingName, address: "", latitude: latitude, longitude: longitude)
    }
}

struct ATHLTHClubSessionResults: Decodable, Equatable {
    struct Row: Decodable, Equatable, Identifiable {
        let user_id: UUID
        let seconds: Double?
        let meters: Double?
        let kilograms: Double?
        var id: UUID { user_id }
    }
    let people: Int
    let seconds: Double
    let meters: Double
    let kilograms: Double
    let rows: [Row]
}

@MainActor
final class ATHLTHClubAttendanceModel: ObservableObject {
    struct Row: Decodable, Equatable {
        let user_id: UUID
        let source: String
        let near_meeting_point: Bool
    }
    private struct Moment: Encodable {
        let p_event: UUID
        let p_at: Date
    }
    private struct CheckIn: Encodable {
        let p_event: UUID
        let p_at: Date
        let p_near: Bool
    }
    private struct Mark: Encodable {
        let p_event: UUID
        let p_at: Date
        let p_users: [UUID]
        let p_here: Bool
    }

    /// Empty until the server has answered once.
    @Published private(set) var rows: [Row] = []
    @Published private(set) var loaded = false
    @Published private(set) var results: ATHLTHClubSessionResults?
    @Published private(set) var working = false
    @Published private(set) var arrivals = 0
    @Published var message: String?

    func row(_ userID: UUID) -> Row? { rows.first { $0.user_id == userID } }

    func load(event: UUID, start: Date) async {
        do {
            let found: [Row] = try await SupabaseEnvironment.client
                .from("community_group_event_attendance").select("user_id,source,near_meeting_point")
                .eq("event_id", value: event)
                .eq("held_on", value: ATHLTHClubAttendancePolicy.dayKey(start))
                .order("created_at", ascending: true)
                .execute().value
            guard !Task.isCancelled else { return }
            if rows != found { rows = found }
            loaded = true
        } catch {
            // What is shown stays. Without an answer the card is not shown.
        }
    }

    func loadResults(event: UUID, start: Date) async {
        guard start < Date() else { return }
        let found: ATHLTHClubSessionResults? = try? await SupabaseEnvironment.client
            .rpc("club_session_results", params: Moment(p_event: event, p_at: start)).execute().value
        guard !Task.isCancelled, let found else { return }
        results = found
    }

    /// The position is read once and stays on the phone.
    func checkIn(event: CommunityGroupEventRecord, start: Date, locator: ATHLTHMeetingLocationRequest) async {
        guard !working else { return }
        working = true
        message = nil
        defer { working = false }
        do {
            var near = false
            if let meeting = ATHLTHClubAttendancePolicy.meetingPoint(event) {
                let position = try await locator.locate()
                try Task.checkCancellation()
                let outcome = ATHLTHMeetingCheckInPolicy.evaluate(position, meeting: meeting)
                guard outcome == .confirmed else {
                    message = ATHLTHMeetingCheckInPolicy.message(outcome)
                    return
                }
                near = true
            }
            try await SupabaseEnvironment.client
                .rpc("club_session_check_in", params: CheckIn(p_event: event.id, p_at: start, p_near: near)).execute()
            arrivals += 1
            await load(event: event.id, start: start)
        } catch is CancellationError {
            return
        } catch {
            message = (error as? ATHLTHMeetingLocationRequest.Failure)?.localizedDescription
                ?? tr("Could not check you in. Try again.", "Kunne ikke sjekke deg inn. Prøv igjen.")
        }
    }

    func checkOut(event: UUID, start: Date) async {
        await change(event: event, start: start) {
            try await SupabaseEnvironment.client
                .rpc("club_session_check_out", params: Moment(p_event: event, p_at: start)).execute()
        }
    }

    func mark(_ users: [UUID], here: Bool, event: UUID, start: Date) async {
        guard !users.isEmpty else { return }
        await change(event: event, start: start) {
            try await SupabaseEnvironment.client
                .rpc("club_session_mark", params: Mark(p_event: event, p_at: start, p_users: users, p_here: here)).execute()
        }
    }

    private func change(event: UUID, start: Date, _ action: () async throws -> Void) async {
        guard !working else { return }
        working = true
        message = nil
        do {
            try await action()
            await load(event: event, start: start)
        } catch {
            message = tr("Could not save the attendance. Try again.", "Kunne ikke lagre oppmøtet. Prøv igjen.")
        }
        working = false
    }
}

/// «Jeg er her» for the member, and the list that the coach ticks.
struct ATHLTHClubAttendanceCard: View {
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @ObservedObject var model: ATHLTHClubAttendanceModel
    @StateObject private var locator = ATHLTHMeetingLocationRequest()

    let group: CommunityGroupRecord
    let event: CommunityGroupEventRecord
    let start: Date
    let going: [UUID]
    let canMark: Bool

    private var me: UUID { session.profile.userID }
    private var end: Date { event.occurrenceEnd(for: start) }
    private var hasMeetingPoint: Bool { ATHLTHClubAttendancePolicy.meetingPoint(event) != nil }
    private var radiusText: String { "\(Int(ATHLTHMeetingCheckInPolicy.radius)) m" }

    /// Signed up first, then those who came anyway.
    private var listed: [UUID] {
        going + model.rows.map(\.user_id).filter { !going.contains($0) }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let now = timeline.date
            let open = ATHLTHClubAttendancePolicy.canCheckIn(start: start, end: end, now: now)
            let ticking = canMark && ATHLTHClubAttendancePolicy.canMark(start: start, now: now)
            if model.loaded && event.status != "draft" && event.status != "cancelled" {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    if open || model.row(me) != nil {
                        ownCheckIn(open: open)
                    } else if now < start {
                        Text(tr("Check-in opens an hour before the start.", "Innsjekking åpner en time før start."))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    if ticking {
                        Divider()
                        coachList
                    } else if !model.rows.isEmpty {
                        Divider()
                        ForEach(model.rows, id: \.user_id) { person($0.user_id, here: true) }
                    }
                    if let message = model.message {
                        Text(message).font(.caption).foregroundStyle(.red)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .athlthPlanCard(radius: 24)
            }
        }
        .onDisappear { locator.cancel() }
        .sensoryFeedback(.success, trigger: model.arrivals)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(tr("Attendance", "Oppmøte"))
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Text(tr("\(model.rows.count) here · \(going.count) signed up", "\(model.rows.count) her · \(going.count) påmeldt"))
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
    }

    @ViewBuilder
    private func ownCheckIn(open: Bool) -> some View {
        if let mine = model.row(me) {
            HStack(spacing: 10) {
                Label(mine.source == "coach"
                      ? tr("The coach has ticked you as here", "Treneren har krysset deg av som ankommet")
                      : tr("You are here", "Du er registrert som ankommet"),
                      systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(group.clubTheme.emerald)
                Spacer(minLength: 0)
                if mine.source == "self" && open {
                    Button(tr("Undo", "Angre")) {
                        Task { await model.checkOut(event: event.id, start: start) }
                    }
                    .font(.subheadline)
                    .frame(minHeight: 44)
                    .disabled(model.working)
                }
            }
        } else {
            Button {
                Task { await model.checkIn(event: event, start: start, locator: locator) }
            } label: {
                ATHLTHClubBottomLabel(
                    title: model.working ? tr("Checking…", "Sjekker…") : tr("I'm here", "Jeg er her"),
                    symbol: hasMeetingPoint ? "location.fill" : "checkmark",
                    theme: group.clubTheme, busy: model.working)
            }
            .buttonStyle(.plain)
            .disabled(model.working)
            .accessibilityIdentifier("athlth-club-session-check-in")
            Text(hasMeetingPoint
                 ? tr("You must be within \(radiusText) of the meeting point. The position is checked once and is not shared.",
                      "Du må være innenfor \(radiusText) fra møtestedet. Posisjonen sjekkes én gang og deles ikke.")
                 : tr("This session has no meeting point on the map, so the position is not checked.",
                      "Økten har ikke møtested på kartet, så posisjonen sjekkes ikke."))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var coachList: some View {
        let here = Set(model.rows.map(\.user_id))
        let missing = going.filter { !here.contains($0) }
        let others = groups.members(in: group.id).map(\.userID).filter { !listed.contains($0) }
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(tr("Tick those who came", "Kryss av de som kom"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer(minLength: 4)
                if missing.count > 1 {
                    Button(tr("Everyone came", "Alle kom")) {
                        Task { await model.mark(missing, here: true, event: event.id, start: start) }
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
                }
            }
            ForEach(listed, id: \.self) { id in
                Button {
                    Task { await model.mark([id], here: !here.contains(id), event: event.id, start: start) }
                } label: {
                    person(id, here: here.contains(id)).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(here.contains(id) ? .isSelected : [])
            }
            if !others.isEmpty {
                Menu {
                    ForEach(others, id: \.self) { id in
                        Button(name(id)) {
                            Task { await model.mark([id], here: true, event: event.id, start: start) }
                        }
                    }
                } label: {
                    Label(tr("Someone who did not sign up", "En som ikke var påmeldt"), systemImage: "plus")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                }
            }
        }
        .tint(group.clubTheme.emerald)
        .disabled(model.working)
    }

    private func name(_ id: UUID) -> String {
        groups.profileCard(for: id)?.resolvedName ?? tr("Member", "Medlem")
    }

    private func detail(_ id: UUID) -> String? {
        guard let row = model.row(id) else { return nil }
        if row.source == "coach" { return tr("Ticked by the coach", "Registrert av trener") }
        return row.near_meeting_point ? tr("Checked in at the meeting point", "Sjekket inn på møtestedet")
            : tr("Checked in", "Sjekket inn")
    }

    private func person(_ id: UUID, here: Bool) -> some View {
        HStack(spacing: 12) {
            if let profile = groups.profileCard(for: id) {
                CommunityGroupProfileAvatar(profile: profile, size: 36)
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .frame(width: 36, height: 36)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(name(id)).font(.subheadline.weight(.medium)).foregroundStyle(ATHLTHPlanDesign.ink)
                if let detail = detail(id) {
                    Text(detail).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            Spacer(minLength: 4)
            Image(systemName: here ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(here ? group.clubTheme.emerald : ATHLTHPlanDesign.secondaryInk)
        }
        .frame(minHeight: 48)
    }
}
