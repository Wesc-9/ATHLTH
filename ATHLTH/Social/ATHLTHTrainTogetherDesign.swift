import SwiftUI
import MapKit
import CryptoKit

/// One visual language for Train Together discovery, scheduling, invitations,
/// lobby, live progress, meetup and chat. Presentation-only; no state changes.
enum ATHLTHTrainTogetherDesign {
    static var canvas: Color { ATHLTHPlanDesign.canvas }
    static var surface: Color { ATHLTHPlanDesign.surface }
    static var stone: Color { ATHLTHTheme.cardWarm }
    static var ink: Color { ATHLTHPlanDesign.ink }
    static var secondary: Color { ATHLTHPlanDesign.secondaryInk }
    static var accent: Color { ATHLTHPlanDesign.accentInk }
    static var accentSoft: Color { ATHLTHPlanDesign.selectedSurface }
    static var outline: Color { ATHLTHPlanDesign.outline }
    static let radius: CGFloat = ATHLTHPlanDesign.cardRadius
    static let touchTarget: CGFloat = ATHLTHPlanDesign.minTapHeight
}

/// A single local, high-resolution photograph shared by the two lobby headers.
/// Source: StrengthFeedGym (2400 x 1350 px). No remote image, animation,
/// duplicate asset, or view-dependent image decoding task.
struct ATHLTHLobbyHeroBackground: View {
    @Environment(\.accessibilityContrast) private var contrast

    private var base: Color {
        ATHLTHTheme.isMidnight ? Color(red: 0.12, green: 0.20, blue: 0.29)
            : Color(red: 0.24, green: 0.20, blue: 0.15)
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                base
                Image("StrengthFeedGym")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height,
                           alignment: .trailing)
                    .clipped()
                    .saturation(0.45)
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .clear, location: 0.20),
                            .init(color: .black.opacity(0.30), location: 0.53),
                            .init(color: .black, location: 1)
                        ], startPoint: .leading, endPoint: .trailing)
                    }
                    .opacity(contrast == .increased ? 0.08 : 0.23)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct ATHLTHTrainTogetherCardChrome: ViewModifier {
    @AppStorage("athlth.appearance.theme") private var appearanceTheme = ATHLTHAppearance.champagne.rawValue

    let radius: CGFloat
    let subtle: Bool

    func body(content: Content) -> some View {
        let _ = appearanceTheme
        content
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(
                        colors: [
                            ATHLTHTrainTogetherDesign.surface,
                            subtle ? ATHLTHTrainTogetherDesign.surface
                                : ATHLTHTrainTogetherDesign.stone.opacity(0.40)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(ATHLTHTrainTogetherDesign.outline, lineWidth: 0.8)
            }
            .shadow(color: ATHLTHTrainTogetherDesign.accent.opacity(subtle ? 0.025 : 0.055),
                    radius: subtle ? 8 : 14, y: subtle ? 3 : 6)
    }
}

extension View {
    func athlthTrainTogetherCard(
        radius: CGFloat = ATHLTHTrainTogetherDesign.radius,
        subtle: Bool = false
    ) -> some View {
        modifier(ATHLTHTrainTogetherCardChrome(radius: radius, subtle: subtle))
    }
}

struct ATHLTHTrainTogetherSurface<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .athlthTrainTogetherCard()
    }
}

/// A Train Together-only source card; the existing planning workflows are
/// passed straight through as actions. Does not duplicate session models.
struct ATHLTHTrainTogetherWorkoutSourceCard: View {
    let context: String
    let onCreateNew: () -> Void
    let onUsePlanned: () -> Void

    var body: some View {
        ATHLTHTrainTogetherSurface {
            Text(context)
                .font(.subheadline)
                .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                .fixedSize(horizontal: false, vertical: true)

            sourceChoice(
                title: ATHLTHLocalization.choose(
                    english: "Build a new workout", norwegian: "Bygg en ny økt"
                ),
                subtitle: ATHLTHLocalization.choose(
                    english: "Plan exercises, intervals and rest.",
                    norwegian: "Sett opp øvelser, intervaller og pauser."
                ),
                icon: "plus.square.on.square",
                action: onCreateNew
            )

            sourceChoice(
                title: ATHLTHLocalization.choose(
                    english: "Choose workout", norwegian: "Velg treningsøkt"
                ),
                subtitle: ATHLTHLocalization.choose(
                    english: "Choose and adapt a workout from the library.",
                    norwegian: "Velg og tilpass en økt fra biblioteket."
                ),
                icon: "calendar.badge.checkmark",
                action: onUsePlanned
            )
        }
    }

    private func sourceChoice(
        title: String,
        subtitle: String,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                    .frame(width: 47, height: 47)
                    .background(
                        ATHLTHTrainTogetherDesign.accentSoft,
                        in: RoundedRectangle(cornerRadius: 15)
                    )
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold, design: .serif))
                        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
            }
            .padding(13)
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
            .athlthTrainTogetherCard(radius: 17, subtle: true)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title + ". " + subtitle)
    }
}

struct ATHLTHTrainTogetherSectionTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 23, weight: .semibold, design: .serif))
                .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


// Shared lobby presentation. Callers supply authoritative state; these views
// never approve rules, accept invitations or start a workout.
struct ATHLTHLobbyScheduleCard: View {
    let date: Date?
    let unscheduledText: String
    let place: String
    var placeDetail: String? = nil
    var placeIcon = "mappin.and.ellipse"
    var pendingDate: Date? = nil
    var workoutTitle: String? = nil
    var environment: String? = nil
    var goals: [ATHLTHLobbyGoalLine] = []
    var informationTitle: String? = nil
    var mapURL: URL? = nil
    var meetingInstructions: String? = nil
    var compactSharedStyle = false

    var body: some View {
        ATHLTHTrainTogetherSurface(spacing: compactSharedStyle ? 8 : 10) {
            if workoutTitle != nil || informationTitle != nil {
                Text(informationTitle ?? ATHLTHLocalization.choose(english: "Workout information", norwegian: "Øktinformasjon")).font(.headline)
                if let workoutTitle {
                    Text(workoutTitle).font(.subheadline.weight(.semibold))
                }
            }
            HStack(alignment: .top, spacing: 12) {
                symbol("calendar")
                VStack(alignment: .leading, spacing: 4) {
                    eyebrow("WHEN", "NÅR")
                    if let date {
                        Text(ATHLTHLocalization.choose(english: "", norwegian: "Kl. ") + date.formatted(date: .omitted, time: .shortened))
                            .font((compactSharedStyle ? Font.subheadline.weight(.semibold) : .headline).monospacedDigit())
                        Text(date.formatted(date: .abbreviated, time: .omitted))
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text(unscheduledText).font(compactSharedStyle ? .subheadline.weight(.semibold) : .headline)
                    }
                }
                Spacer(minLength: 0)
            }
            Divider()
            HStack(alignment: .top, spacing: 12) {
                symbol(placeIcon)
                VStack(alignment: .leading, spacing: 4) {
                    eyebrow("WHERE", "HVOR")
                    Text(place).font(compactSharedStyle ? .subheadline.weight(.semibold) : .headline)
                    if let placeDetail, !placeDetail.isEmpty {
                        Text(placeDetail).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if let mapURL {
                    Link(destination: mapURL) {
                        VStack(spacing: 4) {
                            Image(systemName: "map").font(.title3.weight(.medium))
                            Text(ATHLTHLocalization.choose(english: "Maps", norwegian: "Kart"))
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                        .frame(width: compactSharedStyle ? 48 : 62, height: compactSharedStyle ? 48 : 58)
                        .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Directions in Maps", norwegian: "Veibeskrivelse i Kart"))
                }
            }
            if let meetingInstructions, !meetingInstructions.isEmpty {
                Label(meetingInstructions, systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let environment {
                Divider()
                HStack(alignment: .top, spacing: 12) {
                    symbol("house.and.flag")
                    VStack(alignment: .leading, spacing: 4) {
                        eyebrow("ENVIRONMENT", "TRENINGSMILJØ")
                        Text(environment).font(.subheadline.weight(.semibold))
                    }
                    Spacer(minLength: 0)
                }
            }
            if !goals.isEmpty {
                Divider()
                HStack(alignment: .top, spacing: 12) {
                    symbol("speedometer")
                    VStack(alignment: .leading, spacing: 8) {
                        eyebrow("TARGET PACE", "MÅLTEMPO")
                        ForEach(goals) { goal in
                            HStack {
                                Text(goal.name).font(.subheadline)
                                Spacer(minLength: 8)
                                Text(goal.value).font(.subheadline.weight(.semibold).monospacedDigit())
                            }
                        }
                    }
                }
            }
            if let pendingDate {
                Divider()
                Label(ATHLTHLocalization.choose(english: "New time proposed", norwegian: "Nytt tidspunkt foreslått") + " · " + pendingDate.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar.badge.clock")
                    .font(.caption.weight(.semibold)).foregroundStyle(ATHLTHTrainTogetherDesign.accent)
            }
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: compactSharedStyle ? 17 : 21, weight: .medium))
            .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
            .frame(width: compactSharedStyle ? 36 : 44, height: compactSharedStyle ? 36 : 44)
            .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 13))
    }

    private func eyebrow(_ en: String, _ no: String) -> some View {
        Text(ATHLTHLocalization.choose(english: en, norwegian: no))
            .font(.caption2.weight(.semibold)).tracking(1.1).foregroundStyle(.secondary)
    }
}


/// Invitation acceptance and approval of the current workout revision are separate.
enum ATHLTHLobbyAcceptancePolicy {
    static func accepted(decision: PlannedWorkoutInviteDecision?, approved: Bool) -> Bool {
        if decision == .declined { return false }
        return decision == .accepted || approved
    }
}

/// Shared presentation state; the feature-specific backend remains authoritative.
enum ATHLTHLobbyPhase: Equatable {
    case waitingAcceptance, waitingApproval, waitingReady, ready, waitingExecution, training, completed, cancelled

    static func resolve(total: Int, accepted: Int, approved: Int, ready: Int,
                        started: Bool, training: Bool, completed: Bool, cancelled: Bool) -> Self {
        if cancelled { return .cancelled }
        if completed { return .completed }
        if training { return .training }
        if started { return .waitingExecution }
        if total < 2 || accepted < total { return .waitingAcceptance }
        if approved < total { return .waitingApproval }
        if ready < total { return .waitingReady }
        return .ready
    }

    var title: String {
        switch self {
        case .waitingAcceptance: return tr("Waiting for acceptance", "Venter på aksept")
        case .waitingApproval: return tr("Waiting for approval", "Venter på godkjenning")
        case .waitingReady: return tr("Waiting for Ready", "Venter på Klar")
        case .ready: return tr("Ready to start", "Klar til oppstart")
        case .waitingExecution: return tr("Waiting for workout", "Venter på utførelse")
        case .training: return tr("Workout in progress", "Pågående trening")
        case .completed: return tr("Completed", "Fullført")
        case .cancelled: return tr("Cancelled", "Avlyst")
        }
    }
    var symbol: String {
        switch self {
        case .waitingAcceptance: return "envelope"
        case .waitingApproval: return "checkmark.shield"
        case .waitingReady: return "clock"
        case .ready: return "flag.checkered"
        case .waitingExecution: return "hourglass"
        case .training: return "figure.run"
        case .completed: return "checkmark.circle.fill"
        case .cancelled: return "xmark.circle"
        }
    }
    func count(total: Int, accepted: Int, approved: Int, ready: Int) -> (Int, String)? {
        switch self {
        case .waitingAcceptance: return (accepted, tr("accepted", "bekreftet"))
        case .waitingApproval: return (approved, tr("approved", "godkjent"))
        case .waitingReady, .ready: return (ready, tr("ready", "klare"))
        default: return nil
        }
    }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}

enum ATHLTHLiveSamplePolicy {
    static func fresh(_ timestamp: Date, at now: Date) -> Bool {
        (0...20).contains(now.timeIntervalSince(timestamp))
    }
}

struct ATHLTHLobbyTrackMarker: Identifiable {
    let id: UUID
    let name: String
    let profile: SocialProfileCard?
    let accepted: Bool
    var fraction: Double? = nil
    var metric: String? = nil
    var status: String? = nil

    var approvedForStart: Bool? = nil
    var readyForStart: Bool? = nil
    var measuredAt: Date? = nil
    var liveMeters: Double? = nil

    func stale(at now: Date) -> Bool {
        guard let measuredAt else { return false }
        return !ATHLTHLiveSamplePolicy.fresh(measuredAt, at: now)
    }

    func waiting(for phase: ATHLTHLobbyPhase) -> Bool {
        switch phase {
        case .waitingAcceptance: return !accepted
        case .waitingApproval: return accepted && approvedForStart == false
        case .waitingReady: return accepted && readyForStart == false
        default: return false
        }
    }

    static func distanceGap(_ pair: [Self], now: Date) -> Double? {
        guard pair.count == 2, pair[0].id != pair[1].id,
              pair.allSatisfy({ $0.accepted }),
              let a = pair[0].measuredAt, let b = pair[1].measuredAt,
              ATHLTHLiveSamplePolicy.fresh(a, at: now),
              ATHLTHLiveSamplePolicy.fresh(b, at: now),
              abs(a.timeIntervalSince(b)) <= 5,
              let x = pair[0].liveMeters, let y = pair[1].liveMeters,
              x.isFinite, y.isFinite, x >= 0, y >= 0 else { return nil }
        return abs(x - y)
    }

    /// Last confirmed preparation milestone, independent of measured distance.
    var preparationStage: Int {
        guard accepted else { return 0 }
        guard approvedForStart == true else { return 1 }
        return readyForStart == true ? 3 : 2
    }

    // First quarter is the invitation stage. Remaining track is measured training.
    var position: Double? {
        guard accepted else { return 0 }
        guard let fraction, fraction.isFinite else { return nil }
        return 0.25 + 0.75 * min(1, max(0, fraction))
    }

    static func workout(person: SocialWorkoutParticipantRecord, profile: SocialProfileCard?,
                        state: SocialWorkoutLiveStateRecord?, targetKilometers: Double?) -> Self {
        let accepted = person.state == .creator || person.state == .accepted
        let state = state.flatMap { sample -> SocialWorkoutLiveStateRecord? in
            guard accepted, sample.sessionID == person.sessionID, sample.userID == person.userID,
                  let started = person.workoutStartedAt, sample.updatedAt >= started else { return nil }
            return sample
        }
        var fraction: Double? = person.workoutStartedAt == nil ? 0 : nil
        var metric: String?
        if let targetKilometers, targetKilometers.isFinite, targetKilometers > 0,
           let meters = state?.payload.distanceMeters, meters.isFinite, meters >= 0 {
            fraction = meters / (targetKilometers * 1000)
            metric = (meters / 1000).formatted(.number.precision(.fractionLength(1))) + " km"
        } else if let payload = state?.payload,
                  let progress = payload.progress ?? payload.exercises.flatMap(SocialWorkoutProgress.strength),
                  progress.total > 0 {
            fraction = progress.fraction
            metric = "\(progress.completed)/\(progress.total)"
        } else if let meters = state?.payload.distanceMeters, meters.isFinite, meters > 0 {
            metric = (meters / 1000).formatted(.number.precision(.fractionLength(2))) + " km"
        } else if let seconds = state?.payload.elapsedSeconds, seconds.isFinite, (0...864000).contains(seconds) {
            metric = "\(Int(seconds / 60)) min"
        }
        if person.workoutFinishedAt != nil {
            fraction = 1
            metric = ATHLTHLocalization.choose(english: "Done", norwegian: "Fullført")
        }
        if let state, Date().timeIntervalSince(state.updatedAt) > 20, person.isTraining {
            metric = (metric ?? "") + " · " + ATHLTHLocalization.choose(english: "Last known", norwegian: "Sist kjent")
        }
        var marker = Self(id: person.userID, name: person.displayNameSnapshot, profile: profile,
                    accepted: accepted, fraction: fraction, metric: metric,
                    status: person.workoutFinishedAt != nil ? ATHLTHLocalization.choose(english: "Completed", norwegian: "Fullført") : person.isTraining ? ATHLTHLocalization.choose(english: "Training", norwegian: "Trener") : person.isReady ? ATHLTHLocalization.choose(english: "Ready", norwegian: "Klar") : accepted ? ATHLTHLocalization.choose(english: "Not ready", norwegian: "Ikke klar") : ATHLTHLocalization.choose(english: "Invited", norwegian: "Invitert"))
        marker.readyForStart = person.isReady
        if person.isTraining && person.workoutFinishedAt == nil {
            marker.measuredAt = state?.updatedAt
            marker.liveMeters = state?.payload.distanceMeters
        }
        return marker
    }
}

/// Local read cursor, scoped to the signed-in viewer and exact room.
enum ATHLTHLobbyReadCursor {
    static func key(room: UUID, viewer: UUID, competition: Bool) -> String {
        "athlth.lobby.read." + (competition ? "competition." : "together.") + viewer.uuidString + "." + room.uuidString
    }

    static func lastRead(room: UUID, viewer: UUID, competition: Bool) -> Date {
        Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: key(room: room, viewer: viewer, competition: competition)))
    }

    static func markRead(room: UUID, viewer: UUID, competition: Bool, through date: Date?) {
        guard let date, date > lastRead(room: room, viewer: viewer, competition: competition) else { return }
        UserDefaults.standard.set(date.timeIntervalSince1970, forKey: key(room: room, viewer: viewer, competition: competition))
    }
}

/// Store only recipe fingerprints, never workout descriptions or chat bodies.
struct ATHLTHLobbyRecipeReview: Codable, Equatable {
    let revision: Int
    let fingerprints: [String]

    static func make(revision: Int, blocks: [WorkoutTemplateBlock]) -> Self? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var fingerprints: [String] = []
        for block in blocks {
            guard let data = try? encoder.encode(block) else { return nil }
            fingerprints.append(digest(data))
        }
        return Self(revision: revision, fingerprints: fingerprints)
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func changes(from previous: Self?) -> (indices: Set<Int>, removed: Int) {
        guard let previous, previous.revision < revision else { return ([], 0) }
        let old = previous.fingerprints
        return (Set(fingerprints.indices.filter { !old.indices.contains($0) || old[$0] != fingerprints[$0] }),
                max(0, old.count - fingerprints.count))
    }
}

enum ATHLTHLobbyReviewCache {
    private static func key(room: UUID, viewer: UUID, competition: Bool) -> String {
        "athlth.lobby.review." + (competition ? "competition." : "together.") + viewer.uuidString + "." + room.uuidString
    }
    static func load<Value: Decodable>(_ type: Value.Type, room: UUID, viewer: UUID, competition: Bool) -> Value? {
        guard let data = UserDefaults.standard.data(forKey: key(room: room, viewer: viewer, competition: competition)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
    static func save<Value: Encodable>(_ value: Value, room: UUID, viewer: UUID, competition: Bool) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: key(room: room, viewer: viewer, competition: competition))
    }
}

struct ATHLTHLobbyShortcutLabel: View {
    let title: String
    let symbol: String
    var detail: String? = nil
    var unread = 0

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol).font(.title3.weight(.medium))
                .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
            Text(title).font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                .lineLimit(1).minimumScaleFactor(0.75)
            if unread > 0 {
                Label(unread > 99 ? "99+" : String(unread), systemImage: "bell.fill")
                    .font(.caption2.weight(.semibold)).foregroundStyle(.red)
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Unread messages: ", norwegian: "Uleste meldinger: ") + String(unread))
            } else {
                Text(detail ?? " ").font(.caption2).foregroundStyle(.secondary)
                    .accessibilityHidden(detail == nil)
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 68)
        .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

struct ATHLTHLobbyScheduleHint: View {
    let date: Date?
    var terminalLabel: String? = nil
    var started = false

    var body: some View {
        if let terminalLabel {
            Text(terminalLabel).font(.caption.weight(.semibold)).foregroundStyle(.white)
        } else if !started, let date {
            TimelineView(.periodic(from: .now, by: 60)) { clock in
                let seconds = date.timeIntervalSince(clock.date)
                let label: String = {
                    if seconds < 0 { return ATHLTHLocalization.choose(english: "Scheduled time has passed", norwegian: "Planlagt tidspunkt passert") }
                    if seconds < 3600 {
                        let minutes = max(1, Int(ceil(seconds / 60)))
                        return ATHLTHLocalization.choose(english: "Starts in \(minutes) min", norwegian: "Starter om \(minutes) min")
                    }
                    if Calendar.current.isDate(date, inSameDayAs: clock.date) {
                        return ATHLTHLocalization.choose(english: "Starts today", norwegian: "Starter i dag")
                    }
                    if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: clock.date),
                       Calendar.current.isDate(date, inSameDayAs: tomorrow) {
                        return ATHLTHLocalization.choose(english: "Starts tomorrow", norwegian: "Starter i morgen")
                    }
                    return ATHLTHLocalization.choose(english: "Starts ", norwegian: "Starter ") + date.formatted(date: .abbreviated, time: .omitted)
                }()
                Text(label).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.85))
            }
        }
    }
}

struct ATHLTHLobbyStatusCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let phase: ATHLTHLobbyPhase
    let total: Int
    let accepted: Int
    let approved: Int
    let ready: Int
    var detail: String? = nil
    var markers: [ATHLTHLobbyTrackMarker] = []
    var finishLabel: String? = nil
    var compactSharedStyle = false
    var viewerID: UUID? = nil

    private var personalizedTitle: String {
        guard phase == .waitingApproval, let viewerID else { return phase.title }
        let waiting = markers.filter { $0.waiting(for: phase) }
        if waiting.contains(where: { $0.id == viewerID }) { return tr("Waiting for your approval", "Venter på din godkjenning") }
        if waiting.count == 1, let person = waiting.first { return tr("Waiting for ", "Venter på ") + person.name }
        return phase.title
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        Group {
            if compactSharedStyle {
                VStack(alignment: .leading, spacing: 8) { statusContent }
            } else {
                ATHLTHTrainTogetherSurface(spacing: 10) { statusContent }
            }
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
        .accessibilityIdentifier("athlth-universal-lobby-status")
    }

    @ViewBuilder private var statusContent: some View {
            HStack {
                Text(personalizedTitle).font(compactSharedStyle ? .title3.weight(.semibold) : .headline)
                    .foregroundStyle(phase == .cancelled ? Color.red : phase == .completed ? Color.green : ATHLTHTrainTogetherDesign.ink)
                Spacer()
                Image(systemName: phase.symbol).font(compactSharedStyle ? .body.weight(.medium) : .title2)
                    .foregroundStyle(phase == .cancelled ? Color.red : phase == .completed ? Color.green : ATHLTHTrainTogetherDesign.accent)
            }
            if phase == .cancelled {
                HStack(spacing: 0) {
                    Capsule().fill(Color.red.opacity(0.8)).frame(height: 3)
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.red)
                }
                .accessibilityHidden(true)
            } else if phase == .completed {
                HStack(spacing: 0) {
                    Capsule().fill(Color.green.opacity(0.8)).frame(height: 3)
                    Image(systemName: "checkmark.circle.fill").font(.title3.weight(.semibold)).foregroundStyle(.green)
                }.accessibilityHidden(true)
            } else if phase == .training && markers.count == 2 && markers.allSatisfy(\.accepted) {
                pairProgress
            } else if [.waitingAcceptance, .waitingApproval, .waitingReady, .ready].contains(phase) {
                sharedPreparationTrack
            } else if phase != .cancelled {
                let visible = Array(markers.prefix(8))
                let positioned = visible.filter { $0.position != nil }
                let unknown = visible.filter { $0.position == nil }
                GeometryReader { geometry in
                    let inset: CGFloat = 19
                    let width = max(0, geometry.size.width - 2 * inset)
                    let compact = positioned.count == 2 &&
                        positioned.allSatisfy { $0.metric == nil } &&
                        abs((positioned[0].position ?? 0) - (positioned[1].position ?? 0)) >= 0.20
                    let trackY = CGFloat(compact ? 1 : max(1, positioned.count)) * 34 + 2
                    let invitation = total > 0 ? min(1, max(0, Double(accepted) / Double(total))) * 0.25 : 0
                    let fill = max(invitation, positioned.compactMap(\.position).max() ?? 0)
                    ZStack(alignment: .topLeading) {
                        Capsule().fill(Color.secondary.opacity(0.19))
                            .frame(width: width, height: 5).offset(x: inset, y: trackY)
                        Capsule().fill(LinearGradient(colors: [ATHLTHTrainTogetherDesign.accent.opacity(0.65),
                            ATHLTHTrainTogetherDesign.accent], startPoint: .leading, endPoint: .trailing))
                            .frame(width: width * CGFloat(fill), height: 5).offset(x: inset, y: trackY)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: fill)
                        Rectangle().fill(ATHLTHTrainTogetherDesign.surface).frame(width: 2, height: 9)
                            .offset(x: inset + width * 0.25, y: trackY - 2)
                        ForEach(Array(positioned.enumerated()), id: \.element.id) { index, marker in
                            let x = inset + width * CGFloat(marker.position ?? 0)
                            let y = CGFloat(compact ? 0 : index) * 34
                            Rectangle().fill(ATHLTHTrainTogetherDesign.accent.opacity(0.35))
                                .frame(width: 1, height: max(1, trackY - y - 30))
                                .offset(x: x, y: y + 30)
                            avatar(marker).offset(x: x - 15, y: y)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: marker.position)
                            if let metric = marker.metric, !metric.isEmpty {
                                let labelWidth = min(CGFloat(104), max(0, geometry.size.width - 38))
                                Text(metric).font(.caption2.monospacedDigit())
                                    .lineLimit(1).foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                                    .frame(width: labelWidth, alignment: x > geometry.size.width / 2 ? .trailing : .leading)
                                    .offset(x: x > geometry.size.width / 2 ? max(0, x - 18 - labelWidth) : min(geometry.size.width - labelWidth, x + 18), y: y + 7)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
                .frame(height: CGFloat(positioned.count == 2 &&
                    positioned.allSatisfy { $0.metric == nil } &&
                    abs((positioned[0].position ?? 0) - (positioned[1].position ?? 0)) >= 0.20
                    ? 1 : max(1, positioned.count)) * 34 + 10)
                GeometryReader { geometry in
                    let width = max(0, geometry.size.width - 38)
                    ZStack(alignment: .leading) {
                        Text(tr("Invited", "Invitert")).fixedSize()
                        Text(tr("Accepted", "Godtatt")).fixedSize()
                            .position(x: 19 + width * 0.25, y: 8)
                        HStack { Spacer(); Text(finishLabel ?? tr("Finish", "Mål")) }
                    }
                }.frame(height: 16)
                    .font(.caption2).foregroundStyle(.secondary)
                if !unknown.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(unknown) { marker in
                            VStack(spacing: 2) {
                                avatar(marker)
                                if let metric = marker.metric {
                                    Text(metric).font(.caption2).lineLimit(1)
                                }
                            }
                        }
                        Text(tr("No measured position", "Ingen målt posisjon"))
                            .font(.caption2).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                }
                if markers.count > visible.count {
                    Text("+\(markers.count - visible.count) " + tr("participants", "deltakere"))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            if let count = phase.count(total: total, accepted: accepted, approved: approved, ready: ready), total > 0 {
                Text("\(min(max(0, count.0), total))/\(total) " + count.1)
                    .font(.caption).foregroundStyle(.secondary)
            }
            let waiting = markers.filter { $0.waiting(for: phase) }
            if !waiting.isEmpty && !(phase == .waitingApproval && waiting.count == 1 && viewerID != nil) {
                let names = waiting.prefix(3).map(\.name).joined(separator: ", ")
                let extra = waiting.count > 3 ? " +\(waiting.count - 3)" : ""
                Label(tr("Waiting for ", "Venter på ") + names + extra, systemImage: "hourglass")
                    .font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }
            if phase != .cancelled, let detail, !detail.isEmpty {
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
    }

    // Each participant appears once, at the last confirmed preparation stage.
    private var sharedPreparationTrack: some View {
        let stages = [tr("Invited", "Invitert"), tr("Accepted", "Godtatt"),
                      tr("Approved", "Godkjent"), tr("Ready", "Klar")]
        let common = markers.map(\.preparationStage).min() ?? 0
        return HStack(alignment: .top, spacing: 0) {
            ForEach(Array(stages.enumerated()), id: \.offset) { index, label in
                let people = markers.filter { $0.preparationStage == index }
                VStack(spacing: 5) {
                    ZStack {
                        Rectangle()
                            .fill(index <= common ? ATHLTHTrainTogetherDesign.accent : ATHLTHTrainTogetherDesign.outline)
                            .frame(height: 2)
                        if people.isEmpty {
                            Circle()
                                .fill(index <= common ? ATHLTHTrainTogetherDesign.accent : ATHLTHTrainTogetherDesign.surface)
                                .frame(width: 13, height: 13)
                                .overlay {
                                    Circle().strokeBorder(ATHLTHTrainTogetherDesign.accent.opacity(0.7), lineWidth: 1)
                                }
                        } else {
                            // Avatars replace the milestone dot on the track.
                            // Overlap only slightly when two people share a stage.
                            HStack(spacing: -7) {
                                ForEach(Array(people.prefix(2))) { marker in
                                    preparationAvatar(marker)
                                }
                                if people.count > 2 {
                                    Text("+\(people.count - 2)")
                                        .font(.caption2.weight(.semibold))
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                        .frame(width: 26, height: 26)
                                        .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                                        .background(ATHLTHTrainTogetherDesign.surface, in: Circle())
                                        .overlay {
                                            Circle().strokeBorder(ATHLTHTrainTogetherDesign.outline, lineWidth: 1)
                                        }
                                }
                            }
                        }
                    }
                    .frame(height: 30)
                    Text(label).font(.caption2.weight(index <= common ? .semibold : .regular))
                        .foregroundStyle(index <= common ? ATHLTHTrainTogetherDesign.accent : .secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label + (people.isEmpty ? "" : ": " + people.map(\.name).joined(separator: ", ")))
                .accessibilityValue(index <= common ? tr("Reached", "Oppnådd") : tr("Not yet reached by everyone", "Ikke nådd av alle"))
            }
        }
    }

    private func preparationAvatar(_ marker: ATHLTHLobbyTrackMarker) -> some View {
        Group {
            if let profile = marker.profile {
                SocialAvatar(profile: profile, size: 26)
            } else {
                Text(String(marker.name.prefix(2)).uppercased())
                    .font(.caption2.weight(.semibold))
                    .frame(width: 26, height: 26)
                    .background(ATHLTHTrainTogetherDesign.accentSoft, in: Circle())
            }
        }
        .overlay { Circle().strokeBorder(ATHLTHTrainTogetherDesign.surface, lineWidth: 1.5) }
        .accessibilityHidden(true)
    }

    private var pairProgress: some View {
        TimelineView(.periodic(from: .now, by: 5)) { clock in
            VStack(alignment: .leading, spacing: 10) {
                let measured = markers.filter { $0.fraction?.isFinite == true && !$0.stale(at: clock.date) }
                if measured.count == 2 {
                    GeometryReader { geometry in
                        let span = max(0, geometry.size.width - 32)
                        ZStack(alignment: .topLeading) {
                            Capsule().fill(Color.secondary.opacity(0.22))
                                .frame(width: span, height: 4).offset(x: 16, y: 34)
                            ForEach(Array(measured.enumerated()), id: \.element.id) { index, marker in
                                let x = span * CGFloat(min(1, max(0, marker.fraction ?? 0)))
                                Rectangle().fill(ATHLTHTrainTogetherDesign.accent)
                                    .frame(width: 2, height: 8).offset(x: x + 15, y: index == 0 ? 28 : 36)
                                avatar(marker).offset(x: x + 1, y: index == 0 ? 0 : 42)
                                    .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: x)
                            }
                        }
                    }.frame(height: 72).accessibilityHidden(true)
                    HStack {
                        Text(tr("Start", "Start"))
                        Spacer()
                        Text(finishLabel ?? tr("Finish", "Mål"))
                    }.font(.caption).foregroundStyle(.secondary)
                }
                ForEach(markers) { marker in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            avatar(marker).accessibilityHidden(true)
                            Text(marker.name).font(.subheadline.weight(.semibold))
                            Spacer(minLength: 6)
                            if let time = marker.measuredAt, marker.stale(at: clock.date) {
                                VStack(alignment: .trailing) {
                                    Label(tr("Last update", "Sist oppdatert"), systemImage: "clock.badge.exclamationmark")
                                    Text(time, style: .time)
                                }.font(.caption)
                            } else {
                                Text(marker.metric ?? marker.status ?? "—").font(.caption.monospacedDigit())
                            }
                        }
                        if measured.count < 2, !marker.stale(at: clock.date), let value = marker.fraction, value.isFinite {
                            ProgressView(value: min(1, max(0, value))).tint(ATHLTHTrainTogetherDesign.accent)
                        }
                    }.accessibilityElement(children: .combine)
                }
                if let gap = ATHLTHLobbyTrackMarker.distanceGap(markers, now: clock.date) {
                    Label(tr("Distance difference ", "Distanseforskjell ") +
                          gap.formatted(.number.precision(.fractionLength(0))) + " m", systemImage: "arrow.left.and.right")
                        .font(.caption.weight(.medium))
                }
            }
        }
    }

    private func avatar(_ marker: ATHLTHLobbyTrackMarker) -> some View {
        Group {
            if let profile = marker.profile {
                SocialAvatar(profile: profile, size: 30)
            } else {
                Text(String(marker.name.prefix(2)).uppercased())
                    .font(.caption2.weight(.semibold))
                    .frame(width: 30, height: 30)
                    .background(ATHLTHTrainTogetherDesign.accentSoft, in: Circle())
            }
        }
        .overlay { Circle().strokeBorder(Color.white, lineWidth: 2) }
        .accessibilityLabel(marker.name + (marker.metric.map { ", " + $0 } ?? ""))
    }
}

struct ATHLTHLobbyGoalLine: Identifiable {
    let id: UUID
    let name: String
    let value: String

    static func pace(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, (1...3600).contains(seconds) else { return "–" }
        let rounded = Int(seconds.rounded())
        return String(format: "%d:%02d/km", rounded / 60, rounded % 60)
    }
}

struct ATHLTHLobbyPeopleCard: View {
    let markers: [ATHLTHLobbyTrackMarker]
    var duel = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if duel && markers.count == 2 {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            layout {
                tile(markers[0], size: 64)
                Text("VS").font(.headline.bold()).italic()
                    .foregroundStyle(ATHLTHTheme.isMidnight ? ATHLTHTheme.champagne : Color(red: 0.95, green: 0.81, blue: 0.53))
                    .frame(minHeight: typeSize.isAccessibilitySize ? 24 : 70)
                tile(markers[1], size: 64)
            }
            .padding(20)
            .foregroundStyle(.white)
            .background(LinearGradient(colors: [Color(red: 0.14, green: 0.23, blue: 0.33),
                                               Color(red: 0.045, green: 0.09, blue: 0.16)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 24))
        } else {
            roster
        }
    }

    private var roster: some View {
        ATHLTHTrainTogetherSurface(spacing: 16) {
            if markers.count <= 2 {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
                layout {
                    ForEach(markers) { person in tile(person, size: 60) }
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 8)], spacing: 14) {
                    ForEach(Array(markers.prefix(8))) { person in tile(person, size: 48) }
                }
                if markers.count > 8 {
                    Text("+\(markers.count - 8) " + ATHLTHLocalization.choose(english: "more participants", norwegian: "flere deltakere"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func tile(_ person: ATHLTHLobbyTrackMarker, size: CGFloat) -> some View {
        VStack(spacing: 5) {
            Group {
                if let profile = person.profile {
                    SocialAvatar(profile: profile, size: size)
                } else {
                    Text(String(person.name.prefix(2)).uppercased())
                        .font(.system(size: size * 0.30, weight: .semibold))
                        .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                        .frame(width: size, height: size)
                        .background(ATHLTHTrainTogetherDesign.accentSoft, in: Circle())
                }
            }
            .padding(3)
            .overlay {
                Circle().strokeBorder(person.accepted && person.readyForStart == true ? Color.green : Color.secondary.opacity(0.25), lineWidth: 2)
            }
            .accessibilityHidden(true)
            Text(person.name).font(.subheadline.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? nil : 2).multilineTextAlignment(.center)
            Text(person.status ?? (person.accepted ? ATHLTHLocalization.choose(english: "Accepted", norwegian: "Godtatt") : ATHLTHLocalization.choose(english: "Invited", norwegian: "Invitert")))
                .font(.caption).multilineTextAlignment(.center)
                .foregroundStyle(duel && markers.count == 2 ? Color.white.opacity(0.85) : ATHLTHTrainTogetherDesign.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}


struct ATHLTHLobbyMeetingMapCard: View {
    let name: String
    let latitude: Double?
    let longitude: Double?

    var body: some View {
        if let latitude, let longitude, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: latitude, longitude: longitude)) {
            let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            ATHLTHTrainTogetherSurface {
                Text(ATHLTHLocalization.choose(english: "Meeting point", norwegian: "Oppmøteplass")).font(.headline)
                Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)))) {
                    Marker(name, coordinate: coordinate)
                }
                .id("\(latitude),\(longitude)")
                .frame(height: 160)
                .clipShape(RoundedRectangle(cornerRadius: 13))
                if let url = URL(string: "https://maps.apple.com/?ll=\(latitude),\(longitude)") {
                    Link(destination: url) {
                        Label(ATHLTHLocalization.choose(english: "Directions in Maps", norwegian: "Veibeskrivelse i Kart"), systemImage: "arrow.triangle.turn.up.right.diamond")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                    }
                }
            }
        }
    }
}


/// Shared scroll content for every lobby. Feature adapters own their state,
/// authorization, networking and actions; none of those are duplicated here.
struct ATHLTHLobbyPage<Content: View>: View {
    var maxWidth: CGFloat = 720
    var pinnedViews: PinnedScrollableViews = []
    var sectionSpacing: CGFloat = 16
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: sectionSpacing, pinnedViews: pinnedViews) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 34)
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .scrollIndicators(.hidden)
        .background(ATHLTHTrainTogetherDesign.canvas.ignoresSafeArea())
    }
}

/// A single container for actionable approval items, with no implicit writes.
/// Each item retains its existing version-aware server action.
struct ATHLTHLobbyApprovalCard<Content: View>: View {
    var resolved: Int
    var total: Int
    @ViewBuilder let content: Content

    var body: some View {
        ATHLTHTrainTogetherSurface(spacing: 12) {
            HStack {
                Text(ATHLTHLocalization.choose(english: "To approve", norwegian: "Til godkjenning"))
                    .font(.headline)
                Spacer()
                if total > 0 {
                    Text("\(min(max(0, resolved), total))/\(total)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                }
            }
            content
        }
        .accessibilityIdentifier("athlth-lobby-approval-card")
    }
}


/// Common fixed action for outstanding lobby approvals. The action only
/// navigates; acceptance is always explicit in the version-aware detail view.
struct ATHLTHLobbyApprovalAction: View {
    let title: String
    var subtitle: String = ATHLTHLocalization.choose(english: "Review outstanding choices", norwegian: "Se det som må avklares")
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.seal")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                    .frame(width: 40, height: 40)
                    .background(ATHLTHTrainTogetherDesign.accentSoft, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(subtitle).font(.caption).opacity(0.85)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
            }
            .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
            .padding(10)
            .frame(maxWidth: 720, minHeight: 54, alignment: .leading)
            .athlthTrainTogetherCard(radius: 18, subtle: true)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .background(ATHLTHTrainTogetherDesign.canvas)
        .accessibilityIdentifier("athlth-lobby-pending-action")
    }
}

/// Navigation shared by workout, competition, and event adapters.
struct ATHLTHLobbyTabs<Tab: Hashable>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selectedTabHighlight
    let tabs: [Tab]
    @Binding var selection: Tab
    let title: (Tab) -> String
    var icon: (Tab) -> String? = { _ in nil }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs, id: \.self) { tab in
                Button { selection = tab } label: {
                    VStack(spacing: 4) {
                        if let symbol = icon(tab) {
                            Image(systemName: symbol).font(.subheadline)
                        }
                        Text(title(tab))
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(selection == tab ? ATHLTHTrainTogetherDesign.ink : ATHLTHTrainTogetherDesign.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background {
                        if selection == tab {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(LinearGradient(colors: [ATHLTHTrainTogetherDesign.surface,
                                    ATHLTHTrainTogetherDesign.stone.opacity(0.35)],
                                    startPoint: .top, endPoint: .bottom))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12)
                                        .strokeBorder(ATHLTHTrainTogetherDesign.outline.opacity(0.65), lineWidth: 0.7)
                                }
                                .shadow(color: ATHLTHTrainTogetherDesign.ink.opacity(0.08), radius: 3, y: 2)
                                .matchedGeometryEffect(id: "active-lobby-tab", in: selectedTabHighlight)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selection)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .padding(4)
        .background {
            RoundedRectangle(cornerRadius: 15)
                .fill(LinearGradient(colors: [ATHLTHTrainTogetherDesign.surface,
                    ATHLTHTrainTogetherDesign.accentSoft], startPoint: .top, endPoint: .bottom))
                .overlay {
                    RoundedRectangle(cornerRadius: 15)
                        .strokeBorder(ATHLTHTrainTogetherDesign.outline.opacity(0.7), lineWidth: 0.8)
                }
        }
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityIdentifier("athlth-lobby-tabs")
    }
}

/// Shared, presentation-only navigation for wide iPad lobbies.
struct ATHLTHLobbyNavigationRail<Tab: Hashable>: View {
    let tabs: [Tab]
    @Binding var selection: Tab
    let title: (Tab) -> String
    let icon: (Tab) -> String
    var onNavigate: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text(ATHLTHLocalization.choose(english: "LOBBY", norwegian: "LOBBY"))
                    .font(.caption2.weight(.semibold))
                    .tracking(1.5)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                    .padding(.bottom, 8)
                ForEach(tabs, id: \.self) { tab in
                    Button {
                        selection = tab
                        onNavigate()
                    } label: {
                        Label(title(tab), systemImage: icon(tab))
                            .font(.subheadline.weight(selection == tab ? .semibold : .medium))
                            .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .padding(.horizontal, 10)
                            .background(selection == tab ? ATHLTHTrainTogetherDesign.accentSoft : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 11))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection == tab ? .isSelected : [])
                }
            }
            .padding(12)
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(ATHLTHTrainTogetherDesign.canvas)
        .accessibilityIdentifier("athlth-ipad-shared-lobby-navigation")
    }
}

/// One workout-content card for planning and coordinated start. Additional
/// actions belong to the feature adapter, not to the presentation layer.
/// Presentation-only live row, shared by planned and live workout rooms.
struct ATHLTHLobbyLiveAthleteRow: View {
    let name: String
    let participant: SocialWorkoutParticipantRecord?
    let sample: SocialWorkoutLiveStateRecord?

    private var progress: SocialWorkoutProgress? {
        sample?.payload.progress ?? sample?.payload.exercises.flatMap(SocialWorkoutProgress.strength)
    }

    private func status(at now: Date) -> String {
        if participant?.workoutFinishedAt != nil { return ATHLTHLocalization.choose(english: "Finished", norwegian: "Ferdig") }
        if participant?.workoutStartedAt != nil {
            if sample == nil || (sample.map { !ATHLTHLiveSamplePolicy.fresh($0.updatedAt, at: now) } ?? false) {
                return ATHLTHLocalization.choose(english: "Training · no recent update", norwegian: "Trener · ingen fersk oppdatering")
            }
            return ATHLTHLocalization.choose(english: "Training", norwegian: "Trener")
        }
        if participant?.state == .declined { return ATHLTHLocalization.choose(english: "Declined", norwegian: "Avslått") }
        if participant?.isReady == true { return ATHLTHLocalization.choose(english: "Ready", norwegian: "Klar") }
        return ATHLTHLocalization.choose(english: "Not started", norwegian: "Ikke startet")
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { clock in
            details(at: clock.date)
        }
    }

    private func details(at now: Date) -> some View {
        let fresh = sample.map { ATHLTHLiveSamplePolicy.fresh($0.updatedAt, at: now) } == true
        return Group {
            if participant?.isTraining == true && !fresh {
                VStack(alignment: .leading, spacing: 6) {
                    Text(name).font(.subheadline.bold())
                    Label(status(at: now), systemImage: "clock.badge.exclamationmark")
                        .font(.caption)
                    if let sample { Text(sample.updatedAt, style: .time).font(.caption) }
                }.accessibilityElement(children: .combine)
            } else {
                measuredDetails(at: now)
            }
        }
    }

    private func measuredDetails(at now: Date) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 8)
                Text(status(at: now)).font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
            }
            if let title = sample?.payload.currentTitle, participant?.workoutFinishedAt == nil {
                Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            if let sample, participant?.isTraining == true, participant?.workoutFinishedAt == nil {
                HStack {
                    if let number = sample.payload.currentSetNumber, let count = sample.payload.currentSetCount,
                       number > 0, number <= count {
                        Label(ATHLTHLocalization.choose(english: "Set", norwegian: "Sett") + " \(number)/\(count)", systemImage: "dumbbell")
                    }
                    if sample.payload.isResting == true {
                        Label(ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause"), systemImage: "pause.circle")
                    }
                }.font(.caption.monospacedDigit())
            }
            if let progress, progress.total > 0 {
                ProgressView(value: progress.fraction)
                    .tint(ATHLTHTrainTogetherDesign.accent)
                Text("\(min(max(0, progress.completed), progress.total))/\(progress.total)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if let sample {
                HStack(spacing: 12) {
                    if let distance = sample.payload.distanceMeters, distance.isFinite, distance >= 0 {
                        Label((distance / 1000).formatted(.number.precision(.fractionLength(0...2))) + " km", systemImage: "location")
                    }
                    if let elapsed = sample.payload.elapsedSeconds, elapsed.isFinite, elapsed >= 0, elapsed <= 86400 {
                        Label("\(Int(elapsed / 60)) min", systemImage: "clock")
                    }
                    if participant?.isTraining == true, ATHLTHLiveSamplePolicy.fresh(sample.updatedAt, at: now),
                       let pulse = sample.payload.heartRateBPM, pulse.isFinite, (25...250).contains(pulse) {
                        Label("\(Int(pulse.rounded())) bpm", systemImage: "heart")
                    }
                    Spacer(minLength: 0)
                    Text(sample.updatedAt, style: .relative)
                }.font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHTrainTogetherDesign.accentSoft.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

struct ATHLTHLobbyExerciseCard<Actions: View>: View {
    let workout: PlannedSession
    let routes: [TrainingRoute]
    var revision: Int? = nil
    var collapsible = false
    var showsPhaseLabels = true
    var flatPresentation = false
    var changedStepIndices: Set<Int> = []
    var removedStepCount = 0
    @ViewBuilder let actions: Actions
    @State private var expanded = false

    var body: some View {
        Group {
            if flatPresentation {
                VStack(alignment: .leading, spacing: 10) { outline; actions }
            } else {
                framedContent
            }
        }
        .accessibilityIdentifier("athlth-lobby-exercises")
    }

    private var framedContent: some View {
        ATHLTHTrainTogetherSurface(spacing: 10) {
            if collapsible {
                DisclosureGroup(isExpanded: $expanded) {
                    if expanded { outline }
                } label: {
                    heading.frame(minHeight: 44)
                }.tint(ATHLTHTrainTogetherDesign.accent)
            } else {
                heading
                outline
            }
            actions
        }
    }

    private var heading: some View {
        HStack {
            Text(ATHLTHLocalization.choose(english: "Workout", norwegian: "Treningsøkt"))
                .font(.headline)
            Spacer()
            if let revision {
                Text(ATHLTHLocalization.choose(english: "Version", norwegian: "Versjon") + " \(revision)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var outline: some View {
        if let routeID = workout.routeID,
           let route = routes.first(where: { $0.id == routeID || $0.sharedSourceRouteID == routeID }) {
            RouteMapSnapshotThumbnail(route: route, height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Route preview", norwegian: "Rutebilde"))
        }
        if !changedStepIndices.isEmpty || removedStepCount > 0 {
            HStack(spacing: 5) {
                Image(systemName: "asterisk").foregroundStyle(.red)
                Text(ATHLTHLocalization.choose(english: "Changed since the last reviewed version", norwegian: "Endret siden sist gjennomgåtte versjon")).italic()
            }.font(.caption).foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
            if removedStepCount > 0 {
                Text(ATHLTHLocalization.choose(english: "\(removedStepCount) steps removed", norwegian: "\(removedStepCount) øktdeler fjernet"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        ATHLTHWorkoutCompactOutlineView(
            blocks: ATHLTHUnifiedWorkout.editorBlocks(from: workout),
            isRunning: workout.kind == .running || workout.kind == .walking,
            showsExerciseArtwork: true,
            previewRoutes: routes,
            showsPhaseLabels: showsPhaseLabels,
            showsOverviewHeading: false,
            changedStepIndices: changedStepIndices
        )
    }
}

struct ATHLTHLobbyParticipantManagement<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var expanded = false

    var body: some View {
        ATHLTHTrainTogetherSurface {
            DisclosureGroup(isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 12) {
                    content
                }.padding(.top, 12)
            } label: {
                Label(ATHLTHLocalization.choose(english: "Participant details and actions", norwegian: "Deltakerdetaljer og handlinger"),
                      systemImage: "person.2")
                    .font(.subheadline.weight(.semibold))
            }
            .tint(ATHLTHTrainTogetherDesign.accent)
        }
    }
}


/// Open events use registration/check-in totals, not fictional two-person
/// acceptance or workout percentages. Existing attendance remains authoritative.
struct ATHLTHLobbyEventStatusCard: View {
    let status: String
    let registered: Int
    var capacity: Int? = nil
    var checkedIn: Int? = nil
    var waiting: Int? = nil

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
    private var presentation: (String, String) {
        switch status {
        case "draft": return (tr("Draft", "Utkast"), "pencil")
        case "upcoming": return (tr("Upcoming event", "Kommende arrangement"), "calendar")
        case "live": return (tr("Event in progress", "Arrangement pågår"), "figure.run")
        case "completed": return (tr("Completed", "Fullført"), "checkmark.circle")
        case "cancelled": return (tr("Cancelled", "Avlyst"), "xmark.circle")
        default: return (tr("Event status", "Arrangementsstatus"), "info.circle")
        }
    }
    var body: some View {
        ATHLTHTrainTogetherSurface {
            HStack {
                Text(presentation.0).font(.headline)
                Spacer()
                Image(systemName: presentation.1).font(.title2)
                    .foregroundStyle(status == "cancelled" ? Color.red : ATHLTHTrainTogetherDesign.accent)
            }
            HStack(alignment: .top, spacing: 16) {
                metric(capacity.map { "\(registered)/\($0)" } ?? "\(registered)", tr("Registered", "Påmeldte"))
                if let checkedIn {
                    metric("\(checkedIn)", tr("Checked in", "Innsjekket"))
                }
                if let waiting, waiting > 0 {
                    metric("\(waiting)", tr("Waitlist", "Venteliste"))
                }
            }
        }
        .accessibilityIdentifier("athlth-lobby-event-status")
    }
    private func metric(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.title2.weight(.semibold).monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


/// A common goal is a versioned, explicitly shared proposal, not a private
/// pace preference. Other approval items and competition results are independent.
struct ATHLTHLobbyPaceProposal: Decodable, Equatable {
    let revision: Int
    let actorID: UUID
    let proposerID: UUID
    let action: String
    let secondsPerKm: Double

    enum CodingKeys: String, CodingKey {
        case revision, action
        case actorID = "actor_id"
        case proposerID = "proposer_id"
        case secondsPerKm = "seconds_per_km"
    }

    func needsResponse(from userID: UUID) -> Bool {
        action == "propose" && proposerID != userID
    }
}

struct ATHLTHLobbyPaceProposalInput: Encodable {
    let sourceWorkoutID: UUID
    let expectedRevision: Int
    let actorID: UUID
    let proposerID: UUID
    let action: String
    let secondsPerKm: Double

    enum CodingKeys: String, CodingKey {
        case action
        case sourceWorkoutID = "source_workout_id"
        case expectedRevision = "expected_revision"
        case actorID = "actor_id"
        case proposerID = "proposer_id"
        case secondsPerKm = "seconds_per_km"
    }
}

struct ATHLTHLobbyPaceApprovalSection: View {
    let proposal: ATHLTHLobbyPaceProposal?
    let userID: UUID
    let proposerName: String?
    let canEdit: Bool
    let onRespond: (String) -> Void
    let onPropose: () -> Void

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(tr("Shared target pace", "Felles måltempo"), systemImage: "speedometer")
                .font(.subheadline.weight(.semibold))
            if let proposal {
                Text(ATHLTHLobbyGoalLine.pace(proposal.secondsPerKm))
                    .font(.title2.weight(.semibold).monospacedDigit())
                Text(proposal.action == "accept" ? tr("Accepted", "Godkjent") :
                    proposal.action == "decline" ? tr("Declined · individual goals are optional", "Avvist · individuelle mål er valgfrie") :
                    proposal.needsResponse(from: userID) ? tr("Your response is needed", "Venter på ditt svar") :
                    tr("Waiting for your partner", "Venter på treningspartner"))
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                if let proposerName {
                    Text(tr("Proposed by ", "Foreslått av ") + proposerName)
                        .font(.caption).foregroundStyle(.secondary)
                }
                if canEdit && proposal.needsResponse(from: userID) {
                    HStack {
                        Button(tr("Accept", "Godta")) { onRespond("accept") }
                            .buttonStyle(.borderedProminent).tint(ATHLTHTrainTogetherDesign.accent)
                        Button(tr("Change", "Endre")) { onPropose() }.buttonStyle(.bordered)
                        Button(tr("Decline", "Avvis"), role: .destructive) { onRespond("decline") }
                            .buttonStyle(.bordered)
                    }
                    .font(.subheadline.weight(.semibold))
                } else if canEdit {
                    Button(tr("New proposal", "Nytt forslag"), action: onPropose)
                        .buttonStyle(.bordered)
                }
            } else if canEdit {
                Button(tr("Propose a shared pace", "Foreslå felles måltempo"), action: onPropose)
                    .buttonStyle(.bordered)
            }
            Text(tr("Declining the pace does not decline the workout.", "Å avvise tempoet er ikke å avvise økten."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("athlth-lobby-pace-approval")
    }
}


/// Server returns only the state of the response gate, never private pace values.
enum ATHLTHLobbyPaceGate: String, Decodable {
    case ready
    case waitingShared = "waiting_shared_response"
    case waitingPersonal = "waiting_personal_response"
    case unavailable

    var permitsCoordinatedStart: Bool { self == .ready }
    var detail: String? {
        switch self {
        case .ready: return nil
        case .waitingShared:
            return ATHLTHLocalization.choose(english: "Resolve the shared pace proposal before starting together.", norwegian: "Avklar felles måltempo før dere starter sammen.")
        case .waitingPersonal:
            return ATHLTHLocalization.choose(english: "Both need to choose a goal or no target pace.", norwegian: "Begge må velge eget måltempo eller uten måltempo.")
        case .unavailable:
            return ATHLTHLocalization.choose(english: "Pace choices could not be checked.", norwegian: "Kunne ikke kontrollere tempovalget.")
        }
    }
}


/// Counts approval topics, not duplicate participant counters. The date is
/// resolved when there is no outstanding change request (including free start).
struct ATHLTHLobbyApprovalSummary: Equatable {
    let workoutApproved: Bool
    let dateResolved: Bool
    let needsPaceResponse: Bool
    let paceResolved: Bool

    var total: Int { needsPaceResponse ? 3 : 2 }
    var resolved: Int {
        (workoutApproved ? 1 : 0) + (dateResolved ? 1 : 0) +
            (needsPaceResponse && paceResolved ? 1 : 0)
    }
}

/// Shared compact comparison. A missing target is intentionally not
/// distinguished from a private target when viewing another athlete.
struct ATHLTHLobbyPaceComparisonRow: View {
    let target: Double?
    let reported: Double?
    let reportedLabel: String

    static func reportedAverage(distanceMeters: Double?, elapsedSeconds: Double?) -> Double? {
        guard let distanceMeters, let elapsedSeconds,
              distanceMeters.isFinite, elapsedSeconds.isFinite,
              distanceMeters >= 100, elapsedSeconds > 0 else { return nil }
        let seconds = elapsedSeconds / distanceMeters * 1000
        return (1...3600).contains(seconds) ? seconds : nil
    }

    var body: some View {
        if target != nil || reported != nil {
            HStack(alignment: .top, spacing: 12) {
                if let target {
                    metric(ATHLTHLocalization.choose(english: "Target pace", norwegian: "Måltempo"), value: target)
                }
                if let reported {
                    metric(reportedLabel, value: reported)
                }
            }
        }
    }

    private func metric(_ label: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(ATHLTHLobbyGoalLine.pace(value)).font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


/// Presentation only: it never changes check-in permission or server gates.
enum ATHLTHSharedLobbyPresentationPolicy {
    static func checkInIsRelevant(scheduledStart: Date?, now: Date, approved: Bool) -> Bool {
        guard approved else { return false }
        guard let scheduledStart else { return true }
        return scheduledStart.timeIntervalSince(now) <= 3_600
    }
}
