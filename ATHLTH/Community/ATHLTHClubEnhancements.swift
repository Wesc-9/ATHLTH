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
        VStack(alignment: .leading, spacing: 14) {
            Label(tr("Club statistics", "Klubbstatistikk"), systemImage: "chart.bar.xaxis")
                .font(.headline)
            if let summary, owner == session.profile.userID {
                Text(tr("Last 30 days", "Siste 30 dager")).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 115), spacing: 8)], spacing: 8) {
                    stat(summary.currentWorkouts.formatted(), tr("Workouts", "Økter"))
                    stat(summary.activeMembers.formatted(), tr("Active members", "Aktive medlemmer"))
                    stat(summary.eventAttendees.formatted(), tr("Event sign-ups", "Påmeldinger"))
                    stat(summary.previousWorkouts.formatted(), tr("Previous 30 days", "Forrige 30 dager"))
                }
                Text(tr("Verified challenge contributions", "Verifiserte utfordringsbidrag")).font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                HStack(spacing: 8) {
                    stat(summary.challengeDistanceKM.formatted(.number.precision(.fractionLength(0...1))) + " km", tr("Distance", "Distanse"))
                    stat(summary.challengeMinutes.formatted(.number.precision(.fractionLength(0))) + " min", tr("Training time", "Treningstid"))
                }
                Divider()
                Label(tr("Preferred training days", "Foretrukne treningsdager"), systemImage: "calendar.badge.clock").font(.headline)
                Text(tr("Share only your preferred weekdays with the club. Counts show how many members prefer each day.",
                        "Del kun foretrukne ukedager med klubben. Tallene viser hvor mange medlemmer som foretrekker dagen."))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 62), spacing: 6)], spacing: 6) {
                    ForEach(1...7, id: \.self) { day in
                        let isSelected = selected.contains(day)
                        let count = summary.dayCounts.indices.contains(day - 1) ? summary.dayCounts[day - 1] : 0
                        Button {
                            if isSelected { selected.remove(day) } else { selected.insert(day) }
                        } label: {
                            VStack(spacing: 4) {
                                Text(weekday(day)).font(.caption.weight(.semibold))
                                Text(count.formatted()).font(.subheadline.monospacedDigit())
                            }
                            .foregroundStyle(isSelected ? Color.white : ATHLTHPlanDesign.ink)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(isSelected ? ATHLTHTheme.primaryAction : ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(.plain)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .accessibilityValue(count.formatted() + " " + tr("members", "medlemmer"))
                    }
                }
                Button {
                    Task { await save() }
                } label: {
                    Label(tr("Save availability", "Lagre tilgjengelighet"), systemImage: "checkmark")
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.borderedProminent).tint(ATHLTHTheme.primaryAction)
                    .disabled(saving || selected == Set(summary.ownDays))
            } else if !failed {
                ProgressView().frame(maxWidth: .infinity)
            }
            if failed {
                Text(tr("Club statistics or availability could not be loaded or saved.", "Klubbstatistikk eller tilgjengelighet kunne ikke hentes eller lagres."))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Button(tr("Try again", "Prøv igjen")) { Task { await load() } }.font(.subheadline)
            }
        }.foregroundStyle(ATHLTHPlanDesign.ink).padding(14).athlthPlanCard()
            .task(id: session.profile.userID) {
                summary = nil; selected = []; owner = nil
                await load()
            }
    }

    private func weekday(_ day: Int) -> String {
        Calendar.current.shortWeekdaySymbols[day % 7]
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 12))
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

/// Confirmed RSVPs remain club records, not shadow PlannedSessions. This
/// agenda can be reused in the training plan without changing its program.
struct ATHLTHPersonalClubAgenda: View {
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @State private var loadedOwner: UUID?
    @State private var confirmed: [CommunityGroupEventRecord] = []
    @State private var unavailable = false

    private struct Entry: Identifiable {
        let event: CommunityGroupEventRecord
        let date: Date
        var id: UUID { event.id }
    }

    var body: some View {
        let now = Date()
        let rows = confirmed.compactMap { event -> Entry? in
            guard let date = event.nextOccurrenceStart(relativeTo: now) else { return nil }
            return Entry(event: event, date: date)
        }.sorted { $0.date < $1.date }
        if session.signedIn && !session.previewModeEnabled {
        VStack(alignment: .leading, spacing: 10) {
            Label(ATHLTHLocalization.choose(english: "My club sessions", norwegian: "Mine fellesøkter"), systemImage: "person.2")
                .font(.headline)
            if unavailable {
                Button(ATHLTHLocalization.choose(english: "Retry calendar", norwegian: "Prøv kalenderen igjen")) {
                    Task { await reload() }
                }
            } else if loadedOwner != session.profile.userID {
                ProgressView()
            } else if rows.isEmpty {
                Text(ATHLTHLocalization.choose(english: "No confirmed upcoming club sessions.", norwegian: "Ingen kommende fellesøkter du er påmeldt."))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else {
                ForEach(rows.prefix(12)) { row in
                    if let club = groups.group(for: row.event.groupID) {
                        NavigationLink {
                            CommunityGroupEventDetailView(group: club, event: row.event)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "calendar").foregroundStyle(ATHLTHPlanDesign.accentInk)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(row.event.title).font(.subheadline.weight(.semibold))
                                    Text(club.name + " · " + row.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption)
                            }.frame(minHeight: 44)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }.foregroundStyle(ATHLTHPlanDesign.ink).padding(14).athlthPlanCard()
            .task(id: session.profile.userID) { await reload() }
            .onChange(of: groups.eventRSVPsByGroup) { _, _ in
                if loadedOwner == session.profile.userID {
                    confirmed = groups.confirmedUpcomingClubSessions()
                }
            }
            .onChange(of: groups.eventsByGroup) { _, _ in
                if loadedOwner == session.profile.userID {
                    confirmed = groups.confirmedUpcomingClubSessions()
                }
            }
        }
    }

    @MainActor private func reload() async {
        let account = session.profile.userID
        guard session.signedIn, !session.previewModeEnabled else { return }
        if loadedOwner != account { confirmed = []; loadedOwner = nil }
        unavailable = false
        await groups.refresh()
        guard !Task.isCancelled, account == session.profile.userID else { return }
        await groups.refreshCalendarContent()
        guard !Task.isCancelled, account == session.profile.userID else { return }
        confirmed = groups.confirmedUpcomingClubSessions()
        unavailable = groups.errorMessage != nil && confirmed.isEmpty
        loadedOwner = account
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
