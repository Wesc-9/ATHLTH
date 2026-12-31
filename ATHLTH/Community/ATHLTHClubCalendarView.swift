import SwiftUI

/// The Activity workspace keeps historical club deep links intact while the
/// primary navigation remains just Overview, Chat, Activity and Information.
enum CommunityClubCalendarPolicy {
    static func week(containing date: Date, calendar: Calendar) -> [Date] {
        let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    /// Whole weeks, so the first and last row can hold days of other months.
    static func month(containing date: Date, calendar: Calendar) -> [Date] {
        guard let month = calendar.dateInterval(of: .month, for: date),
              let last = calendar.date(byAdding: .day, value: -1, to: month.end) else { return [] }
        let from = week(containing: month.start, calendar: calendar).first ?? month.start
        let through = week(containing: last, calendar: calendar).last ?? last
        let count = calendar.dateComponents([.day], from: from, to: through).day ?? 0
        return (0...max(count, 0)).compactMap { calendar.date(byAdding: .day, value: $0, to: from) }
    }

    /// The chosen day at the next hour, but never a time that has passed.
    static func suggestedStart(on day: Date, now: Date, calendar: Calendar) -> Date {
        let soon = now.addingTimeInterval(3_600)
        let clock = calendar.dateComponents([.hour, .minute], from: soon)
        let start = calendar.date(bySettingHour: clock.hour ?? 12, minute: clock.minute ?? 0, second: 0, of: day) ?? soon
        return max(start, soon)
    }

    static func occurrence(_ event: CommunityGroupEventRecord, on day: Date, calendar: Calendar) -> Date? {
        guard event.status != "draft", event.status != "cancelled",
              let interval = calendar.dateInterval(of: .day, for: day),
              let start = event.nextOccurrenceStart(relativeTo: interval.start),
              start < interval.end,
              event.occurrenceEnd(for: start) > interval.start else { return nil }
        return start
    }

    static func includes(_ challenge: CommunityGroupChallengeRecord, on day: Date, calendar: Calendar) -> Bool {
        guard challenge.status != "draft", challenge.status != "cancelled",
              let interval = calendar.dateInterval(of: .day, for: day) else { return false }
        return challenge.startsAt < interval.end && challenge.endsAt >= interval.start
    }

    static func marks(_ challenge: CommunityGroupChallengeRecord, on day: Date, calendar: Calendar) -> Bool {
        includes(challenge, on: day, calendar: calendar) &&
            (calendar.isDate(challenge.startsAt, inSameDayAs: day) ||
             calendar.isDate(challenge.endsAt, inSameDayAs: day))
    }

    /// From the start to the end of a cup or league. Without a date to start,
    /// it counts from the day it was made; without one to end, until today.
    static func competitionPeriod(status: String, planned: Date?, started: Date?, created: Date,
                                  ends: Date?, completed: Date?, now: Date) -> ClosedRange<Date>? {
        guard status != "cancelled" else { return nil }
        let start = started ?? planned ?? created
        let end = status == "completed" ? (completed ?? ends ?? start) : (ends ?? now)
        return start...max(start, end)
    }

    static func period(_ competition: ATHLTHTournamentRemote, now: Date) -> ClosedRange<Date>? {
        competitionPeriod(status: competition.status, planned: competition.plannedStartsAt,
                          started: competition.startedAt, created: competition.createdAt,
                          ends: competition.raceRules.endDate, completed: competition.completedAt, now: now)
    }

    static func includes(_ period: ClosedRange<Date>, on day: Date, calendar: Calendar) -> Bool {
        guard let interval = calendar.dateInterval(of: .day, for: day) else { return false }
        return period.lowerBound < interval.end && period.upperBound >= interval.start
    }
}

/// What the calendar shows. Competitions and challenges are for everyone, so
/// they are left out as soon as something is chosen.
enum ATHLTHClubCalendarFilter: Hashable {
    case all, mine, activity(String)

    static let activities = ["running", "strength", "walking", "cycling"]

    /// Only what the club has sessions in, and nothing to choose between when
    /// there is only one.
    static func choices(_ types: Set<String>, hasMine: Bool) -> [ATHLTHClubCalendarFilter] {
        var result: [ATHLTHClubCalendarFilter] = [.all]
        if hasMine { result.append(.mine) }
        let present = activities.filter { types.contains($0) }
        if present.count > 1 {
            for type in present { result.append(.activity(type)) }
        }
        return result.count > 1 ? result : []
    }

    func includes(activity: String, isMine: Bool) -> Bool {
        switch self {
        case .all: true
        case .mine: isMine
        case .activity(let type): type == activity
        }
    }

    var title: String {
        switch self {
        case .all: ATHLTHLocalization.choose(english: "Everything", norwegian: "Alt")
        case .mine: ATHLTHLocalization.choose(english: "My sessions", norwegian: "Mine økter")
        case .activity(let type): ATHLTHClubSessionPolicy.activityTitle(type)
        }
    }
}

struct ATHLTHClubCalendarFilterRow: View {
    let choices: [ATHLTHClubCalendarFilter]
    @Binding var selection: ATHLTHClubCalendarFilter

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(choices, id: \.self) { choice in
                    let isOn = selection == choice
                    Button { selection = choice } label: {
                        Text(choice.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(isOn ? Color.white : ATHLTHPlanDesign.ink)
                            .padding(.horizontal, 15)
                            .frame(minHeight: 38)
                            .background(isOn ? CommunityClubTheme.midnight.forest : Color.white, in: Capsule())
                            .overlay { Capsule().strokeBorder(ATHLTHPlanDesign.outline.opacity(isOn ? 0 : 0.65)) }
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Calendar is a presentation of existing club events and challenges. All
/// RSVP, enrollment, editing and permissions remain in their existing detail views.
struct ATHLTHClubCalendarView: View {
    @EnvironmentObject private var groups: CommunityGroupStore
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Binding var selectedDay: Date
    let group: CommunityGroupRecord
    let events: [CommunityGroupEventRecord]
    let challenges: [CommunityGroupChallengeRecord]
    var competitions: [ATHLTHTournamentRemote] = []
    /// Offered to those who can plan sessions, with what the week holds.
    var onCopyWeek: ((Date, [CommunityGroupEventRecord]) -> Void)? = nil

    @AppStorage("athlth.club.calendar.month") private var showsMonth = false

    private var cover: CommunityClubTheme { .midnight }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private struct DayEvent: Identifiable {
        let event: CommunityGroupEventRecord
        let start: Date
        var id: UUID { event.id }
    }

    private func entries(on day: Date) -> [DayEvent] {
        events.compactMap { event in
            CommunityClubCalendarPolicy.occurrence(event, on: day, calendar: calendar)
                .map { DayEvent(event: event, start: $0) }
        }.sorted { $0.start < $1.start }
    }

    private var selectedChallenges: [CommunityGroupChallengeRecord] {
        challenges.filter { CommunityClubCalendarPolicy.includes($0, on: selectedDay, calendar: calendar) }
            .sorted { $0.endsAt < $1.endsAt }
    }

    private func dayCompetitions(_ day: Date) -> [ATHLTHTournamentRemote] {
        let now = Date()
        return competitions.filter { competition in
            guard let period = CommunityClubCalendarPolicy.period(competition, now: now) else { return false }
            return CommunityClubCalendarPolicy.includes(period, on: day, calendar: calendar)
        }
    }

    /// The day a cup or league starts, and the day it is set to end.
    private func marksCompetition(_ day: Date) -> Bool {
        competitions.contains { competition in
            guard competition.status != "cancelled" else { return false }
            let start = competition.startedAt ?? competition.plannedStartsAt
            let end = competition.completedAt ?? competition.raceRules.endDate
            return [start, end].compactMap { $0 }.contains { calendar.isDate($0, inSameDayAs: day) }
        }
    }

    var body: some View {
        let week = CommunityClubCalendarPolicy.week(containing: selectedDay, calendar: calendar)
        let dayEvents = entries(on: selectedDay)
        let copyable = onCopyWeek == nil ? [] : weekSessions(week)
        let dayChallenges = selectedChallenges
        let dayTournaments = dayCompetitions(selectedDay)
        return VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 4) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Club calendar", "Klubbkalender"))
                            .font(.system(.title2, design: .serif).weight(.semibold))
                            .foregroundStyle(.white)
                        if showsMonth {
                            Text(selectedDay.formatted(.dateTime.month(.wide).year().locale(locale)))
                                .font(.caption)
                                .foregroundStyle(cover.cardSecondaryInk)
                        } else if let first = week.first, let last = week.last {
                            Text(first.formatted(.dateTime.day().month(.abbreviated).locale(locale)) +
                                " – " + last.formatted(.dateTime.day().month(.abbreviated).year().locale(locale)))
                                .font(.caption)
                                .foregroundStyle(cover.cardSecondaryInk)
                        }
                    }
                    Spacer(minLength: 4)
                    weekButton("chevron.left", step: -1, title: showsMonth ? tr("Previous month", "Forrige måned") : tr("Previous week", "Forrige uke"))
                    weekButton("chevron.right", step: 1, title: showsMonth ? tr("Next month", "Neste måned") : tr("Next week", "Neste uke"))
                }

                let columns = dynamicTypeSize.isAccessibilitySize && !showsMonth ? 4 : 7
                if showsMonth {
                    HStack(spacing: 3) {
                        ForEach(week, id: \.self) { day in
                            Text(day.formatted(.dateTime.weekday(.abbreviated).locale(locale)))
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(cover.cardSecondaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .accessibilityHidden(true)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 30), spacing: 3), count: columns), spacing: 5) {
                    ForEach(showsMonth ? CommunityClubCalendarPolicy.month(containing: selectedDay, calendar: calendar) : week, id: \.self) { day in
                        dayButton(day)
                    }
                }
                HStack(spacing: 10) {
                    Button { selectedDay = calendar.startOfDay(for: Date()) } label: {
                        Label(tr("Today", "I dag"), systemImage: "calendar")
                            .font(.caption.weight(.medium))
                            .frame(minHeight: 44)
                    }.buttonStyle(.plain)
                        .foregroundStyle(.white)
                        .accessibilityIdentifier("athlth-club-calendar-today")
                    Spacer(minLength: 0)
                    if !copyable.isEmpty, let onCopyWeek, let first = week.first {
                        Button { onCopyWeek(first, copyable) } label: {
                            Label(tr("Copy week", "Kopier uke"), systemImage: "doc.on.doc")
                                .font(.caption.weight(.medium))
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white)
                    }
                    Button { withAnimation(.easeOut(duration: 0.2)) { showsMonth.toggle() } } label: {
                        Text(showsMonth ? tr("Week", "Uke") : tr("Month", "Måned"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 34)
                            .background(.white.opacity(0.14), in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("athlth-club-calendar-month")
                }
            }
            .padding(16)
            .background(ATHLTHClubCover.gradient, in: .rect(cornerRadius: 28))

            Text(selectedDay.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale)))
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityIdentifier("athlth-club-calendar-selected-day")

            if dayEvents.isEmpty && dayChallenges.isEmpty && dayTournaments.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label(tr("Nothing planned", "Ingenting planlagt"), systemImage: "calendar")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(tr("Choose another day or plan a club activity.", "Velg en annen dag eller planlegg en klubbaktivitet."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14).athlthPlanCard()
            }

            if !dayEvents.isEmpty {
                Text(tr("Events and club sessions", "Arrangementer og fellesøkter"))
                    .font(.subheadline.weight(.semibold))
                ForEach(dayEvents) { entry in
                    NavigationLink {
                        CommunityGroupEventDetailView(group: group, event: entry.event, occurrence: entry.start)
                    } label: {
                        eventRow(entry)
                    }.buttonStyle(.plain)
                }
            }

            if !dayTournaments.isEmpty {
                Text(tr("Competitions", "Konkurranser"))
                    .font(.subheadline.weight(.semibold))
                ForEach(dayTournaments) { competition in
                    ATHLTHClubCompetitionLink(competition: competition)
                }
            }

            if !dayChallenges.isEmpty {
                Text(tr("Challenges", "Utfordringer"))
                    .font(.subheadline.weight(.semibold))
                ForEach(dayChallenges) { challenge in
                    NavigationLink {
                        CommunityGroupChallengeDetailView(group: group, challenge: challenge)
                    } label: {
                        challengeRow(challenge)
                    }.buttonStyle(.plain)
                }
            }
        }
        .accessibilityIdentifier("athlth-club-calendar")
    }

    /// Sessions held in the week. A repeating one is only taken from its first.
    private func weekSessions(_ week: [Date]) -> [CommunityGroupEventRecord] {
        guard let first = week.first, let last = week.last,
              let end = calendar.date(byAdding: .day, value: 1, to: last) else { return [] }
        return events.filter { event in
            guard event.status != "draft", event.status != "cancelled" else { return false }
            return event.startsAt >= first && event.startsAt < end
        }.sorted { $0.startsAt < $1.startsAt }
    }

    private func weekButton(_ symbol: String, step: Int, title: String) -> some View {
        Button {
            if let date = calendar.date(byAdding: showsMonth ? .month : .day, value: showsMonth ? step : step * 7, to: selectedDay) {
                selectedDay = date
            }
        } label: {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.14), in: Circle())
        }.buttonStyle(.plain)
            .accessibilityLabel(title)
    }

    private func dayButton(_ day: Date) -> some View {
        let selected = calendar.isDate(day, inSameDayAs: selectedDay)
        let hasEvent = events.contains { CommunityClubCalendarPolicy.occurrence($0, on: day, calendar: calendar) != nil }
        let hasChallenge = challenges.contains { CommunityClubCalendarPolicy.marks($0, on: day, calendar: calendar) } || marksCompetition(day)
        return Button {
            selectedDay = day
        } label: {
            VStack(spacing: 5) {
                if !showsMonth {
                    Text(day.formatted(.dateTime.weekday(.abbreviated).locale(locale)))
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                }
                Text(day.formatted(.dateTime.day().locale(locale)))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                HStack(spacing: 3) {
                    Circle().fill(hasEvent ? (selected ? cover.forest : Color.white) : .clear).frame(width: 5, height: 5)
                    Circle().fill(hasChallenge ? cover.highlight : .clear).frame(width: 5, height: 5)
                }.accessibilityHidden(true)
            }
            .foregroundStyle(selected ? cover.forest : Color.white)
            .frame(maxWidth: .infinity, minHeight: showsMonth ? 46 : 64)
            .opacity(showsMonth && !calendar.isDate(day, equalTo: selectedDay, toGranularity: .month) ? 0.4 : 1)
            .background(selected ? Color.white : Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
            .overlay {
                if calendar.isDateInToday(day) && !selected {
                    RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.7), lineWidth: 1)
                }
            }
        }.buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
            .accessibilityValue([hasEvent ? tr("Events", "Arrangementer") : nil,
                                 hasChallenge ? tr("Competition starts or ends", "Konkurranse starter eller slutter") : nil]
                .compactMap { $0 }.joined(separator: ", "))
    }

    private func eventRow(_ entry: DayEvent) -> some View {
        let event = entry.event
        let going = groups.eventRSVPCount(eventID: event.id, status: "going")
        let rsvp = groups.eventRSVP(eventID: event.id)?.status
        return HStack(alignment: .center, spacing: 12) {
            VStack(spacing: 3) {
                Text(entry.start.formatted(date: .omitted, time: .shortened))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                Image(systemName: "calendar")
                    .font(.caption)
            }.foregroundStyle(.white)
                .frame(minWidth: 56, minHeight: 58)
                .padding(.horizontal, 3)
                .background(ATHLTHClubCover.gradient, in: RoundedRectangle(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 4) {
                Text(event.title).font(.system(.headline, design: .serif)).foregroundStyle(ATHLTHPlanDesign.ink)
                if !event.meetingName.isEmpty {
                    Label(event.meetingName, systemImage: "location").font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Text(event.capacity.map { "\(going)/\($0) " + tr("going", "påmeldt") } ?? "\(going) " + tr("going", "påmeldt"))
                    .font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                if let rsvp {
                    let label = rsvp == "going" ? tr("You are going", "Du er påmeldt") :
                        rsvp == "waitlist" ? tr("Waitlisted", "På venteliste") :
                        rsvp == "maybe" ? tr("Maybe", "Kanskje") : tr("Not going", "Deltar ikke")
                    Label(label, systemImage: rsvp == "going" ? "checkmark.circle.fill" : "person.crop.circle")
                        .font(.caption.weight(.medium)).foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
            }
            Spacer(minLength: 2)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).athlthPlanCard(radius: 24)
    }

    private func challengeRow(_ challenge: CommunityGroupChallengeRecord) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "trophy.fill")
                .font(.title3)
                .foregroundStyle(cover.highlight)
                .frame(width: 58, height: 58)
                .background(ATHLTHClubCover.gradient, in: RoundedRectangle(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 4) {
                Text(challenge.title).font(.system(.headline, design: .serif)).foregroundStyle(ATHLTHPlanDesign.ink)
                Text(challenge.challengeKind == "weekly" ? tr("Weekly challenge", "Ukesutfordring") : tr("Challenge", "Utfordring"))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Text(tr("Ends", "Avsluttes") + " " + challenge.endsAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            Spacer(minLength: 2)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).athlthPlanCard(radius: 24)
    }
}

/// One cup, league or shared competition of the club, opened with a tap.
struct ATHLTHClubCompetitionLink: View {
    @Environment(\.locale) private var locale
    let competition: ATHLTHTournamentRemote

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private func dayText(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }

    private var statusText: String {
        switch competition.status {
        case "completed":
            return tr("Completed", "Fullført")
        case "active":
            guard let end = competition.raceRules.endDate else { return tr("In progress", "Pågår") }
            return tr("In progress · ends ", "Pågår · avsluttes ") + dayText(end)
        default:
            guard let start = competition.plannedStartsAt else {
                return tr("Waiting for answers", "Venter på svar")
            }
            return tr("Starts ", "Starter ") + dayText(start)
        }
    }

    var body: some View {
        NavigationLink {
            ATHLTHTournamentLiveDetailView(tournament: competition)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: competition.displayFormatSymbol)
                    .font(.title3)
                    .foregroundStyle(CommunityClubTheme.midnight.highlight)
                    .frame(width: 58, height: 58)
                    .background(ATHLTHClubCover.gradient, in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 4) {
                    Text(competition.title)
                        .font(.system(.headline, design: .serif))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .multilineTextAlignment(.leading)
                    Text(competition.displayFormatTitle)
                        .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Text(statusText)
                        .font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer(minLength: 2)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .athlthPlanCard(radius: 24)
        }
        .buttonStyle(.plain)
    }
}
