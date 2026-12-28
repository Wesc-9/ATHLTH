import SwiftUI

/// The Activity workspace keeps historical club deep links intact while the
/// primary navigation remains just Overview, Chat, Activity and Information.
enum CommunityClubActivitySection: String, CaseIterable, Identifiable {
    case calendar, events, challenges, log
    var id: String { rawValue }

    var title: String {
        switch self {
        case .calendar: ATHLTHLocalization.choose(english: "Calendar", norwegian: "Kalender")
        case .events: ATHLTHLocalization.choose(english: "Events", norwegian: "Events")
        case .challenges: ATHLTHLocalization.choose(english: "Challenges", norwegian: "Challenges")
        case .log: ATHLTHLocalization.choose(english: "Log", norwegian: "Logg")
        }
    }

    var symbol: String {
        switch self {
        case .calendar: "calendar"
        case .events: "person.2"
        case .challenges: "trophy"
        case .log: "clock.arrow.circlepath"
        }
    }
}

enum CommunityClubCalendarPolicy {
    static func week(containing date: Date, calendar: Calendar) -> [Date] {
        let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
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
    let canCreate: Bool
    let onCreateEvent: (Date) -> Void
    let onCreateChallenge: () -> Void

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

    var body: some View {
        let week = CommunityClubCalendarPolicy.week(containing: selectedDay, calendar: calendar)
        let dayEvents = entries(on: selectedDay)
        let dayChallenges = selectedChallenges
        return VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 4) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Club calendar", "Klubbkalender"))
                            .font(.system(.title2, design: .serif).weight(.semibold))
                            .foregroundStyle(.white)
                        if let first = week.first, let last = week.last {
                            Text(first.formatted(.dateTime.day().month(.abbreviated).locale(locale)) +
                                " – " + last.formatted(.dateTime.day().month(.abbreviated).year().locale(locale)))
                                .font(.caption)
                                .foregroundStyle(cover.cardSecondaryInk)
                        }
                    }
                    Spacer(minLength: 4)
                    weekButton("chevron.left", offset: -7, title: tr("Previous week", "Forrige uke"))
                    weekButton("chevron.right", offset: 7, title: tr("Next week", "Neste uke"))
                }

                let columns = dynamicTypeSize.isAccessibilitySize ? 4 : 7
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 30), spacing: 3), count: columns), spacing: 5) {
                    ForEach(week, id: \.self) { day in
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
                    if canCreate {
                        Menu {
                            Button(tr("Plan a club session", "Planlegg fellesøkt"), systemImage: "calendar.badge.plus") {
                                let nextHour = Date().addingTimeInterval(3600)
                                let hours = calendar.dateComponents([.hour, .minute], from: nextHour)
                                let start = calendar.date(bySettingHour: hours.hour ?? 12, minute: hours.minute ?? 0, second: 0, of: selectedDay) ?? nextHour
                                onCreateEvent(max(start, nextHour))
                            }
                            .disabled(calendar.startOfDay(for: selectedDay) < calendar.startOfDay(for: Date()))
                            Button(tr("Create challenge", "Opprett utfordring"), systemImage: "trophy", action: onCreateChallenge)
                        } label: {
                            Label(tr("Create", "Opprett"), systemImage: "plus")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(cover.forest)
                                .padding(.horizontal, 13)
                                .frame(minHeight: 44)
                                .background(Color.white, in: Capsule())
                        }.buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
            .background(ATHLTHClubCover.gradient, in: .rect(cornerRadius: 28))

            Text(selectedDay.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale)))
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityIdentifier("athlth-club-calendar-selected-day")

            if dayEvents.isEmpty && dayChallenges.isEmpty {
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
                        CommunityGroupEventDetailView(group: group, event: entry.event)
                    } label: {
                        eventRow(entry)
                    }.buttonStyle(.plain)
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

    private func weekButton(_ symbol: String, offset: Int, title: String) -> some View {
        Button {
            if let date = calendar.date(byAdding: .day, value: offset, to: selectedDay) {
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
        let hasChallenge = challenges.contains { CommunityClubCalendarPolicy.marks($0, on: day, calendar: calendar) }
        return Button {
            selectedDay = day
        } label: {
            VStack(spacing: 5) {
                Text(day.formatted(.dateTime.weekday(.abbreviated).locale(locale)))
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                Text(day.formatted(.dateTime.day().locale(locale)))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                HStack(spacing: 3) {
                    Circle().fill(hasEvent ? (selected ? cover.forest : Color.white) : .clear).frame(width: 5, height: 5)
                    Circle().fill(hasChallenge ? ATHLTHTheme.premiumGold : .clear).frame(width: 5, height: 5)
                }.accessibilityHidden(true)
            }
            .foregroundStyle(selected ? cover.forest : Color.white)
            .frame(maxWidth: .infinity, minHeight: 64)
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
                                 hasChallenge ? tr("Challenge milestone", "Utfordringsfrist") : nil]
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
                .foregroundStyle(ATHLTHTheme.premiumGold)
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
