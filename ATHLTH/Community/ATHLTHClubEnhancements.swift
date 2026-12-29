import SwiftUI
import UserNotifications

// Weekdays use ISO order, Monday = 1 and Sunday = 7, independent of locale.
struct ATHLTHClubPlanningSummary: Decodable {
    let ownDays: [Int]
    let dayCounts: [Int]
    let currentWorkouts: Int
    let previousWorkouts: Int
    let activeMembers: Int
    let eventAttendees: Int
    let challengeDistanceKM: Double
    let challengeMinutes: Double

    enum CodingKeys: String, CodingKey {
        case ownDays = "own_days", dayCounts = "day_counts"
        case currentWorkouts = "current_workouts", previousWorkouts = "previous_workouts"
        case activeMembers = "active_members", eventAttendees = "event_attendees"
        case challengeDistanceKM = "challenge_distance_km", challengeMinutes = "challenge_minutes"
    }
}

struct ATHLTHClubPlanningParams: Encodable { let p_group_id: UUID }
struct ATHLTHClubAvailabilityParams: Encodable { let p_group_id: UUID; let p_days: [Int] }

struct ATHLTHClubPlanningCard: View {
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    let group: CommunityGroupRecord
    @State private var summary: ATHLTHClubPlanningSummary?
    @State private var selected = Set<Int>()
    @State private var failed = false
    @State private var saving = false
    @State private var owner: UUID?

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("Preferred training days", "Foretrukne treningsdager"))
                    .font(.system(.headline, design: .serif))
                Spacer(minLength: 8)
                if let summary, owner == session.profile.userID, selected != Set(summary.ownDays) {
                    Button { Task { await save() } } label: {
                        Text(tr("Save", "Lagre"))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 32)
                            .background(group.clubTheme.emerald, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                }
            }
            if let summary, owner == session.profile.userID {
                HStack(spacing: 5) {
                    ForEach(1...7, id: \.self) { day in dayButton(day, summary: summary) }
                }
                Text(tr("Choose your days. The numbers show how many members prefer each day.",
                        "Velg dine dager. Tallene viser hvor mange medlemmer som foretrekker dagen."))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !failed {
                ProgressView().frame(maxWidth: .infinity)
            }
            if failed {
                Text(tr("The training days could not be loaded or saved.", "Treningsdagene kunne ikke hentes eller lagres."))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Button(tr("Try again", "Prøv igjen")) { Task { await load() } }.font(.subheadline)
            }
        }
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .padding(14)
        .athlthPlanCard()
        .task(id: session.profile.userID) {
            summary = nil; selected = []; owner = nil
            await load()
        }
    }

    private func dayButton(_ day: Int, summary: ATHLTHClubPlanningSummary) -> some View {
        let isSelected = selected.contains(day)
        let count = summary.dayCounts.indices.contains(day - 1) ? summary.dayCounts[day - 1] : 0
        return Button {
            if isSelected { selected.remove(day) } else { selected.insert(day) }
        } label: {
            VStack(spacing: 1) {
                Text(weekday(day)).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(count.formatted()).font(.caption2.monospacedDigit()).opacity(0.75)
            }
            .foregroundStyle(isSelected ? Color.white : ATHLTHPlanDesign.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isSelected ? group.clubTheme.emerald : ATHLTHPlanDesign.selectedSurface,
                        in: RoundedRectangle(cornerRadius: 11))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Calendar.current.weekdaySymbols[day % 7])
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityValue(count.formatted() + " " + tr("members", "medlemmer"))
    }

    private func weekday(_ day: Int) -> String {
        Calendar.current.shortWeekdaySymbols[day % 7].replacingOccurrences(of: ".", with: "")
    }

    @MainActor private func load() async {
        let account = session.profile.userID
        failed = false
        let result = await groups.clubPlanningSummary(group)
        guard !Task.isCancelled, session.signedIn, account == session.profile.userID else { return }
        summary = result; owner = account
        selected = Set(result?.ownDays ?? []); failed = result == nil
    }
    @MainActor private func save() async {
        guard owner == session.profile.userID, !saving else { return }
        saving = true
        defer { saving = false }
        let account = session.profile.userID
        let ok = await groups.saveClubAvailability(group, days: selected.sorted())
        guard !Task.isCancelled, account == session.profile.userID else { return }
        if ok { await load() } else { failed = true }
    }
}

/// The weekdays most members prefer, for the one who plans a session.
enum ATHLTHClubPopularDayPolicy {
    /// At most three, the most popular first. Days nobody chose are left out.
    static func top(_ counts: [Int]) -> [(day: Int, count: Int)] {
        var chosen: [(day: Int, count: Int)] = []
        for (index, count) in counts.prefix(7).enumerated() where count > 0 {
            chosen.append((day: index + 1, count: count))
        }
        chosen.sort { first, second in
            if first.count != second.count { return first.count > second.count }
            return first.day < second.day
        }
        return Array(chosen.prefix(3))
    }

    /// 1 is Monday and 7 is Sunday.
    static func weekday(of date: Date, calendar: Calendar) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7 + 1
    }

    /// The next such weekday that has not passed, at the time already chosen.
    static func next(_ day: Int, keeping date: Date, now: Date, calendar: Calendar) -> Date {
        let clock = calendar.dateComponents([.hour, .minute], from: date)
        let match = DateComponents(hour: clock.hour, minute: clock.minute, second: 0, weekday: day % 7 + 1)
        return calendar.nextDate(after: now, matching: match, matchingPolicy: .nextTime) ?? date
    }
}

struct ATHLTHClubPopularDays: View {
    @EnvironmentObject private var groups: CommunityGroupStore
    let group: CommunityGroupRecord
    @Binding var date: Date
    @State private var counts: [Int] = []

    var body: some View {
        let days = ATHLTHClubPopularDayPolicy.top(counts)
        VStack(alignment: .leading, spacing: 7) {
            if !days.isEmpty {
                Text(ATHLTHLocalization.choose(english: "Members prefer", norwegian: "Medlemmene foretrekker"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach(days, id: \.day) { item in chip(item.day, count: item.count) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: group.id) {
            // The session can be planned just as well without it.
            if let summary = await groups.clubPlanningSummary(group), !Task.isCancelled { counts = summary.dayCounts }
        }
    }

    private func chip(_ day: Int, count: Int) -> some View {
        let calendar = Calendar.current
        let selected = ATHLTHClubPopularDayPolicy.weekday(of: date, calendar: calendar) == day
        return Button {
            date = ATHLTHClubPopularDayPolicy.next(day, keeping: date, now: Date(), calendar: calendar)
        } label: {
            Text(calendar.standaloneWeekdaySymbols[day % 7].capitalized + " · \(count)")
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(selected ? Color.white : ATHLTHPlanDesign.ink)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(selected ? group.clubTheme.emerald : group.clubTheme.emerald.opacity(0.08), in: Capsule())
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(ATHLTHLocalization.choose(english: "Moves the session to this weekday", norwegian: "Flytter økten til denne ukedagen"))
    }
}

@MainActor
enum ATHLTHClubReminders {
    struct Reminder {
        let id: String
        let date: Date
        let title: String
        let body: String
    }

    private static let prefix = "athlth.club-reminder."
    private static func key(_ owner: UUID, _ group: UUID) -> String {
        prefix + owner.uuidString + "." + group.uuidString
    }
    static func hasEnabled(owner: UUID) -> Bool {
        let start = prefix + owner.uuidString + "."
        return UserDefaults.standard.dictionaryRepresentation().contains { $0.key.hasPrefix(start) && ($0.value as? Bool == true) }
    }
    static func enabled(owner: UUID, group: UUID) -> Bool {
        UserDefaults.standard.bool(forKey: key(owner, group))
    }
    static func setEnabled(_ value: Bool, owner: UUID, group: UUID) async -> Bool {
        let center = UNUserNotificationCenter.current()
        if value {
            do {
                let settings = await center.notificationSettings()
                if settings.authorizationStatus == .denied { return false }
                if settings.authorizationStatus == .notDetermined {
                    guard try await center.requestAuthorization(options: [.alert, .sound]) else { return false }
                }
            } catch { return false }
        }
        UserDefaults.standard.set(value, forKey: key(owner, group))
        if !value { await cancel(owner: owner, group: group) }
        return true
    }
    static func cancel(owner: UUID, group: UUID? = nil) async {
        let identifier = group.map { key(owner, $0) } ?? (prefix + owner.uuidString + ".")
        let center = UNUserNotificationCenter.current()
        let ids = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(identifier) }.map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }
    static func sync(owner: UUID, group: UUID, category: String, reminders: [Reminder], isCurrent: @escaping @MainActor () -> Bool) async {
        guard isCurrent(), enabled(owner: owner, group: group) else { return }
        let center = UNUserNotificationCenter.current()
        let base = key(owner, group) + "." + category + "."
        let existing = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(base) }.map(\.identifier)
        guard isCurrent(), enabled(owner: owner, group: group) else { return }
        let upcoming = reminders.filter { $0.date > Date().addingTimeInterval(60) }.sorted { $0.date < $1.date }.prefix(12)
        let wanted = Set(upcoming.map { base + $0.id })
        center.removePendingNotificationRequests(withIdentifiers: existing.filter { !wanted.contains($0) })
        for reminder in upcoming {
            guard isCurrent(), enabled(owner: owner, group: group) else { return }
            let content = UNMutableNotificationContent()
            content.title = reminder.title; content.body = reminder.body; content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(60, reminder.date.timeIntervalSinceNow), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: base + reminder.id, content: content, trigger: trigger))
            if !isCurrent() || !enabled(owner: owner, group: group) {
                center.removePendingNotificationRequests(withIdentifiers: [base + reminder.id])
            }
        }
    }
}

struct ATHLTHClubReminderToggle: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var groups: CommunityGroupStore
    let group: CommunityGroupRecord
    var onEnabled: () async -> Void = {}
    @State private var enabled = false
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Toggle(isOn: Binding(get: { enabled }, set: { value in
                let owner = session.profile.userID
                busy = true
                Task {
                    let ok = await ATHLTHClubReminders.setEnabled(value, owner: owner, group: group.id)
                    guard owner == session.profile.userID else {
                        await ATHLTHClubReminders.cancel(owner: owner, group: group.id)
                        busy = false
                        return
                    }
                    if ok {
                        enabled = value; failed = false
                        if value {
                            await groups.syncClubEventReminders(group.id)
                            await groups.refreshCalendarChallenges()
                            await groups.syncClubMatchReminders(group.id)
                            await onEnabled()
                        }
                    } else { failed = true }
                    busy = false
                }
            })) {
                Label(ATHLTHLocalization.choose(english: "Club reminders", norwegian: "Klubbpåminnelser"), systemImage: "bell.badge")
                    .font(.subheadline.weight(.medium))
            }.disabled(busy)
            Text(ATHLTHLocalization.choose(english: "On this device: confirmed sessions, sign-up deadlines, challenges and club matches.",
                                            norwegian: "På denne enheten: påmeldte økter, påmeldingsfrister, utfordringer og klubboppgjør."))
                .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            if failed {
                Text(ATHLTHLocalization.choose(english: "Enable ATHLTH notifications in iOS Settings first.", norwegian: "Aktiver varslinger for ATHLTH i iOS-innstillinger først."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.task(id: session.profile.userID) {
            enabled = ATHLTHClubReminders.enabled(owner: session.profile.userID, group: group.id)
        }
    }
}
