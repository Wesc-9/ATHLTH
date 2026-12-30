import Combine
import EventKit
import Foundation
import UIKit

/// Everything one calendar update is made from.
struct AppleCalendarSnapshot: Equatable {
    var ownerID: UUID
    var plans: [TrainingPlan] = []
    var standaloneSessions: [PlannedSession] = []
    var workoutStatuses: [UUID: ATHLTHCalendarWorkoutStatus] = [:]
    var communityEvents: [CommunityEventItem] = []
    var groupEvents: [CommunityGroupEventRecord] = []
    var groupEventRSVPs: [CommunityGroupEventRSVPRecord] = []
    var clubChallenges: [CommunityGroupChallengeRecord] = []
    var clubChallengeParticipations: [CommunityGroupChallengeParticipantRecord] = []
    var challenges: [ATHLTHChallenge] = []
    var tournamentExercises: [ATHLTHTournamentCalendarItem] = []
    var socialSessions: [SocialWorkoutSessionRecord] = []
    var socialParticipants: [SocialWorkoutParticipantRecord] = []
    /// Used for workouts without a time of their own.
    var defaultStartMinuteOfDay = 1_080
    /// What this phone has loaded for the account. Nothing else is removed.
    var loaded: Set<ATHLTHCalendarOwnership.Source> = []
}

/// Keeps the ATHLTH calendar up to date. The choice to use it follows the
/// account. Calendar access is given by iOS and is separate on every phone.
@MainActor
final class AppleCalendarSyncStore: ObservableObject {
    struct Trigger: Equatable {
        let enabled: Bool
        let request: Int
        let defaultStartMinuteOfDay: Int
    }

    @Published private(set) var authorizationStatus: EKAuthorizationStatus
    @Published private(set) var isEnabled = false
    @Published private(set) var isSyncing = false
    @Published private(set) var calendarIdentifier: String?
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var request = 0
    @Published var errorMessage: String?

    let calendarName = "ATHLTH"

    private let eventStore = EKEventStore()
    private let defaults: UserDefaults
    private var accountID: UUID?
    private var downloads: AnyCancellable?
    private var isUpdating = false
    private var needsAnotherUpdate = false
    private var written: AppleCalendarSnapshot?
    private var writtenAt: Date?

    private enum CalendarAttendanceState {
        case going
        case maybe
        case unanswered
        case waitlist

        var titlePrefix: String? {
            switch self {
            case .going: return nil
            case .maybe, .unanswered, .waitlist:
                return ATHLTHLocalization.choose(
                    english: "Tentative", norwegian: "Foreløpig"
                )
            }
        }

        var noteLabel: String {
            switch self {
            case .going:
                return ATHLTHLocalization.choose(english: "Going", norwegian: "Kommer")
            case .maybe:
                return ATHLTHLocalization.choose(english: "Maybe", norwegian: "Kanskje")
            case .unanswered:
                return ATHLTHLocalization.choose(english: "No response", norwegian: "Ikke svart")
            case .waitlist:
                return ATHLTHLocalization.choose(english: "Waitlist", norwegian: "Venteliste")
            }
        }
    }

    private enum Key {
        static let calendarIdentifier = "calendarSync.calendarIdentifier"
        /// The account that used the calendar on this phone before events were
        /// marked with their owner.
        static let phoneOwner = "calendarSync.phoneOwner.v1"
        // Stored once per phone until 3.3.9.
        static let phoneEnabled = "calendarSync.enabled"
        static let phoneLastSyncedAt = "calendarSync.lastSyncedAt"
    }

    /// Synced with the account, see ATHLTHAccountPreferenceKeys.
    static let enabledName = "calendarSyncEnabled"
    private static let lastSyncedName = "calendarLastSyncedAt"
    private static let writtenPlansName = "calendarWrittenPlanWorkouts"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        authorizationStatus = EKEventStore.authorizationStatus(for: .event)
        calendarIdentifier = defaults.string(forKey: Key.calendarIdentifier)
        downloads = NotificationCenter.default.publisher(for: ATHLTHAccountPreferencesStore.didDownload)
            .sink { [weak self] note in
                let userID = note.object as? UUID
                Task { @MainActor [weak self] in
                    guard let self, let userID, userID == self.accountID else { return }
                    self.readAccountChoice()
                }
            }
    }

    // MARK: Account

    /// Signing out never touches the calendar. The next sign-in reads the
    /// choice from the account again.
    func switchAccount(_ userID: UUID?) {
        guard accountID != userID else { return }
        if let accountID {
            defaults.removeObject(forKey: AccountLocalStorage.key(Self.writtenPlansName, userID: accountID))
        }
        accountID = userID
        written = nil
        writtenAt = nil
        needsAnotherUpdate = false
        if errorMessage != nil { errorMessage = nil }
        if isSyncing { isSyncing = false }
        if let userID { takeOverPhoneChoice(for: userID) }
        readAccountChoice()
        refreshAuthorizationStatus()
    }

    /// Only a connection that was on is carried over. Another phone where it
    /// was off must not turn it off for the whole account.
    private func takeOverPhoneChoice(for userID: UUID) {
        guard defaults.string(forKey: Key.phoneOwner) == nil else { return }
        defaults.set(userID.uuidString, forKey: Key.phoneOwner)
        guard defaults.bool(forKey: Key.phoneEnabled),
              AccountLocalStorage.read(Bool.self, name: Self.enabledName, userID: userID, defaults: defaults) == nil
        else { return }
        AccountLocalStorage.write(true, name: Self.enabledName, userID: userID, defaults: defaults)
        if let date = defaults.object(forKey: Key.phoneLastSyncedAt) as? Date {
            AccountLocalStorage.write(date, name: Self.lastSyncedName, userID: userID, defaults: defaults)
        }
    }

    private func readAccountChoice() {
        let enabled = accountID.flatMap {
            AccountLocalStorage.read(Bool.self, name: Self.enabledName, userID: $0, defaults: defaults)
        } ?? false
        let date = accountID.flatMap {
            AccountLocalStorage.read(Date.self, name: Self.lastSyncedName, userID: $0, defaults: defaults)
        }
        if isEnabled != enabled { isEnabled = enabled }
        if lastSyncedAt != date { lastSyncedAt = date }
    }

    private func setEnabled(_ enabled: Bool) {
        guard let accountID else { return }
        AccountLocalStorage.write(enabled, name: Self.enabledName, userID: accountID, defaults: defaults)
        if isEnabled != enabled { isEnabled = enabled }
    }

    private var claimsUnmarkedEvents: Bool {
        accountID != nil && accountID?.uuidString == defaults.string(forKey: Key.phoneOwner)
    }

    // MARK: Access

    var hasFullAccess: Bool {
        switch authorizationStatus {
        case .authorized, .fullAccess: return true
        default: return false
        }
    }

    /// On for the account, but iOS has not given this phone access yet.
    var needsAccessOnThisPhone: Bool { isEnabled && !hasFullAccess }

    /// Access was declined earlier, so only iOS Settings can change it.
    var accessIsBlocked: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    var calendarExists: Bool {
        guard let calendarIdentifier else { return false }
        return eventStore.calendar(withIdentifier: calendarIdentifier) != nil
    }

    func refreshAuthorizationStatus() {
        let status = EKEventStore.authorizationStatus(for: .event)
        if authorizationStatus != status { authorizationStatus = status }
        guard hasFullAccess, !calendarExists, let existing = existingCalendar() else { return }
        saveCalendarIdentifier(existing.calendarIdentifier)
    }

    private func existingCalendar() -> EKCalendar? {
        eventStore.calendars(for: .event).first {
            $0.title == calendarName && $0.allowsContentModifications
        }
    }

    // MARK: Choices

    /// Asks for access when needed. Saying no on one phone does not change the
    /// account, so the other phones keep their calendar.
    func enable() async {
        errorMessage = nil
        let owner = accountID
        do {
            guard try await requestFullAccessIfNeeded(), owner != nil, accountID == owner else { return }
            _ = try ensureCalendar()
            setEnabled(true)
            requestUpdate()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func disable() { setEnabled(false) }

    /// The app gathers workouts and events, then calls `update`.
    func requestUpdate() {
        guard isEnabled, hasFullAccess else { return }
        isSyncing = true
        written = nil
        request += 1
    }

    /// Nothing could be gathered, for example because the membership has ended.
    func stopProgress() {
        if isSyncing, !isUpdating { isSyncing = false }
    }

    func trigger(defaultStartMinuteOfDay: Int) -> Trigger {
        Trigger(enabled: isEnabled, request: request, defaultStartMinuteOfDay: defaultStartMinuteOfDay)
    }

    // MARK: Update

    /// Several changes often arrive at once. Only one update is gathered at a
    /// time, and one more afterwards if something changed meanwhile.
    func beginUpdate() -> Bool {
        guard isEnabled, hasFullAccess else { return false }
        if isUpdating {
            needsAnotherUpdate = true
            return false
        }
        isUpdating = true
        needsAnotherUpdate = false
        return true
    }

    /// Returns true when the update should run once more.
    func endUpdate() -> Bool {
        isUpdating = false
        let again = needsAnotherUpdate && isEnabled
        needsAnotherUpdate = false
        if !again, isSyncing { isSyncing = false }
        return again
    }

    func update(_ snapshot: AppleCalendarSnapshot) {
        guard isEnabled, snapshot.ownerID == accountID else { return }
        refreshAuthorizationStatus()
        guard hasFullAccess else { return }
        // Reading and writing the calendar is slow and happens on the main
        // thread, so an unchanged plan must not repeat it.
        if snapshot == written, let writtenAt, Date().timeIntervalSince(writtenAt) < 1_800, calendarExists { return }
        do {
            try synchronize(snapshot: snapshot, calendar: ensureCalendar())
            let now = Date()
            written = snapshot
            writtenAt = now
            lastSyncedAt = now
            AccountLocalStorage.write(now, name: Self.lastSyncedName, userID: snapshot.ownerID, defaults: defaults)
            if errorMessage != nil { errorMessage = nil }
        } catch {
            // Drop half-finished changes, so they are not saved by a later update.
            eventStore.reset()
            errorMessage = error.localizedDescription
        }
    }

    func removeATHLTHCalendar() async {
        errorMessage = nil
        do {
            refreshAuthorizationStatus()
            guard hasFullAccess else { throw AppleCalendarSyncError.calendarAccessRequired }
            if let calendarIdentifier, let calendar = eventStore.calendar(withIdentifier: calendarIdentifier) {
                try eventStore.removeCalendar(calendar, commit: true)
            }
            calendarIdentifier = nil
            defaults.removeObject(forKey: Key.calendarIdentifier)
            if let accountID {
                defaults.removeObject(forKey: AccountLocalStorage.key(Self.lastSyncedName, userID: accountID))
                defaults.removeObject(forKey: AccountLocalStorage.key(Self.writtenPlansName, userID: accountID))
            }
            lastSyncedAt = nil
            written = nil
            setEnabled(false)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func requestFullAccessIfNeeded()
        async throws -> Bool {
        refreshAuthorizationStatus()

        switch authorizationStatus {
        case .authorized, .fullAccess:
            return true

        case .notDetermined, .writeOnly:
            let granted =
                try await eventStore
                    .requestFullAccessToEvents()
            refreshAuthorizationStatus()
            return granted && hasFullAccess

        case .denied, .restricted:
            throw AppleCalendarSyncError
                .calendarAccessRequired

        @unknown default:
            throw AppleCalendarSyncError
                .calendarAccessRequired
        }
    }

    private func ensureCalendar()
        throws -> EKCalendar {
        if let calendarIdentifier,
           let existing =
            eventStore.calendar(
                withIdentifier:
                    calendarIdentifier
            ),
           existing.allowsContentModifications {
            return existing
        }

        // If iOS kept the calendar but UserDefaults was lost,
        // prefer reusing an editable ATHLTH calendar instead of
        // creating a duplicate.
        if let existing = existingCalendar() {
            saveCalendarIdentifier(
                existing.calendarIdentifier
            )
            return existing
        }

        guard let source =
                preferredCalendarSource()
        else {
            throw AppleCalendarSyncError
                .noWritableCalendarSource
        }

        let calendar = EKCalendar(
            for: .event,
            eventStore: eventStore
        )
        calendar.title = calendarName
        calendar.source = source
        calendar.cgColor =
            UIColor.systemGreen.cgColor

        try eventStore.saveCalendar(
            calendar,
            commit: true
        )

        saveCalendarIdentifier(
            calendar.calendarIdentifier
        )

        return calendar
    }

    private func preferredCalendarSource()
        -> EKSource? {
        let iCloud = eventStore.sources.first {
            $0.title.localizedCaseInsensitiveContains(
                "icloud"
            )
        }

        if let iCloud {
            return iCloud
        }

        if let source =
            eventStore
                .defaultCalendarForNewEvents?
                .source {
            return source
        }

        return eventStore.sources.first {
            switch $0.sourceType {
            case .calDAV, .local, .exchange:
                return true
            default:
                return false
            }
        }
    }

    private func synchronize(
        snapshot: AppleCalendarSnapshot,
        calendar: EKCalendar
    ) throws {
        let currentUserID = snapshot.ownerID
        let ownerTag = ATHLTHCalendarOwnership.tag(for: currentUserID)
        let claimsUnmarked = claimsUnmarkedEvents
        // Events from another account in the same calendar are left alone.
        let existingEvents = managedEvents(in: calendar).filter {
            ATHLTHCalendarOwnership.belongs(
                owner: ATHLTHCalendarOwnership.owner(in: $0.notes),
                to: ownerTag, claimsUnmarked: claimsUnmarked
            )
        }

        var existingByKey: [String: EKEvent] = [:]
        var duplicateEvents: [EKEvent] = []
        for event in existingEvents {
            guard let key = managedKey(from: event) else { continue }
            if existingByKey[key] == nil {
                existingByKey[key] = event
            } else {
                duplicateEvents.append(event)
            }
        }

        var activeKeys = Set<String>()
        func save(_ event: EKEvent, span: EKSpan = .thisEvent) throws {
            event.notes = [event.notes ?? "", ATHLTHCalendarOwnership.marker(for: ownerTag)]
                .joined(separator: "\n")
            try eventStore.save(event, span: span, commit: false)
        }

        // Scheduled competition exercises belong to the same user-managed
        // ATHLTH calendar. Stable marker keys update both opening and deadline
        // entries without duplicates, while avoiding multi-day busy blocks.
        let now = Date()
        for item in snapshot.tournamentExercises where item.deadlineAt >= now {
            if item.opensAt >= now.addingTimeInterval(-3_600) {
                let key = managedKey(type: "tournament-exercise", id: item.id)
                activeKeys.insert(key)
                let event = existingByKey[key] ?? EKEvent(eventStore: eventStore)
                configure(event, tournamentExercise: item, isDeadline: false, calendar: calendar)
                try save(event)
            }
            let cutoffKey = managedKey(type: "tournament-deadline", id: item.id)
            activeKeys.insert(cutoffKey)
            let cutoffEvent = existingByKey[cutoffKey] ?? EKEvent(eventStore: eventStore)
            configure(cutoffEvent, tournamentExercise: item, isDeadline: true, calendar: calendar)
            try save(cutoffEvent)
        }

        let defaultStart = min(1_439, max(0, snapshot.defaultStartMinuteOfDay))
        var syncedPlanIDs = Set<UUID>()
        for plan in snapshot.plans where syncedPlanIDs.insert(plan.id).inserted {
            for (weekIndex, week) in plan.weeks.enumerated() {
                for day in week.days {
                    for session in day.sessions {
                        // A moved workout may be on a different day from its
                        // original plan slot. Explicit scheduledStart wins.
                        guard plan.startDate != nil ||
                                session.scheduledStart != nil,
                              let dayDate = ATHLTHCalendarParticipationPolicy
                                .scheduledDate(
                                    session: session,
                                    planStart: plan.startDate ?? plan.createdAt,
                                    weekNumber: weekIndex + 1,
                                    dayIndex: day.dayIndex
                                )
                        else { continue }

                        let key = managedKey(type: "session", id: session.id)
                        activeKeys.insert(key)
                        let event = existingByKey[key] ??
                            EKEvent(eventStore: eventStore)
                        configure(
                            event, session: session,
                            plan: plan, dayDate: dayDate, calendar: calendar,
                            status: snapshot.workoutStatuses[session.id] ??
                                ATHLTHCalendarWorkoutStatus(),
                            partners: calendarPartners(for: session, snapshot: snapshot),
                            defaultStartMinuteOfDay: defaultStart
                        )
                        try save(event)
                    }
                }
            }
        }

        // One-off workouts are scheduled without an active training plan.
        // They must be synced, edited and removed just like plan workouts.
        for session in snapshot.standaloneSessions {
            guard let start = session.scheduledStart else { continue }
            let key = managedKey(type: "standalone-session", id: session.id)
            activeKeys.insert(key)
            let event = existingByKey[key] ??
                EKEvent(eventStore: eventStore)
            configure(
                event, session: session,
                plan: nil, dayDate: start, calendar: calendar,
                status: snapshot.workoutStatuses[session.id] ??
                    ATHLTHCalendarWorkoutStatus(),
                partners: calendarPartners(for: session, snapshot: snapshot),
                defaultStartMinuteOfDay: defaultStart
            )
            try save(event)
        }

        // A public event must belong to the athlete. An unanswered
        // public discovery item is not an invitation.
        for item in snapshot.communityEvents {
            let record = item.event
            let participant = item.participantRows.first {
                $0.userID == currentUserID
            }
            guard let decision = ATHLTHCalendarParticipationPolicy.community(
                eventStatus: record.status,
                endsAt: record.endsAt ??
                    record.startsAt.addingTimeInterval(3_600),
                attendance: participant?.attendanceStatus,
                isCreator: record.creatorID == currentUserID,
                now: now
            ) else { continue }
            let key = managedKey(type: "event", id: record.id)
            activeKeys.insert(key)
            let event = existingByKey[key] ?? EKEvent(eventStore: eventStore)
            configure(
                event, communityEvent: item,
                attendance: decision.isTentative ? .maybe : .going,
                calendar: calendar
            )
            try save(event)
        }

        // Members with no response are shown as tentative, not as
        // confirmed attendees. A declined RSVP removes the old entry.
        for record in snapshot.groupEvents {
            let response = snapshot.groupEventRSVPs.first {
                $0.eventID == record.id &&
                $0.userID == currentUserID
            }?.status
            guard let decision = ATHLTHCalendarParticipationPolicy.club(
                eventStatus: record.status,
                endsAt: record.endsAt ??
                    record.startsAt.addingTimeInterval(3_600),
                rsvp: response,
                now: now
            ) else { continue }

            let attendance: CalendarAttendanceState
            if !decision.isTentative {
                attendance = .going
            } else {
                switch response {
                case "maybe": attendance = .maybe
                case "waitlist": attendance = .waitlist
                default: attendance = .unanswered
                }
            }

            let key = managedKey(type: "group-event", id: record.id)
            activeKeys.insert(key)
            let event = existingByKey[key] ?? EKEvent(eventStore: eventStore)
            let wasRecurring = event.recurrenceRules?.isEmpty == false
            configure(
                event, groupEvent: record,
                attendance: attendance, calendar: calendar
            )
            try save(event, span: wasRecurring ? .futureEvents : .thisEvent)
        }

        // Club challenges require an explicit joined/accepted record.
        // Simply being a club member never confirms participation. The weekly
        // one is for everyone all week, so it is never an appointment.
        for record in snapshot.clubChallenges {
            guard record.challengeKind != "weekly",
                  (record.status == "upcoming" ||
                   record.status == "active" ||
                   record.status == "live"),
                  record.endsAt >= now,
                  snapshot.clubChallengeParticipations.contains(where: {
                      $0.challengeID == record.id &&
                      $0.userID == currentUserID &&
                      $0.status == "joined"
                  })
            else { continue }

            let key = managedKey(type: "club-challenge", id: record.id)
            activeKeys.insert(key)
            let event = existingByKey[key] ??
                EKEvent(eventStore: eventStore)
            configure(
                event, clubChallenge: record, calendar: calendar
            )
            try save(event)
        }

        for challenge in snapshot.challenges {
            let participant = challenge.participants.first {
                $0.userID == currentUserID
            }
            guard let decision = ATHLTHCalendarParticipationPolicy.challenge(
                status: challenge.status,
                participantState: participant?.state,
                isCreator: challenge.creatorID == currentUserID
            ) else { continue }
            let attendance: CalendarAttendanceState =
                decision.isTentative ? .unanswered : .going

            // An actual meetup has its own precise scheduled time and
            // place, separate from the challenge competition window.
            if let meetup = challenge.rules.meetup,
               meetup.scheduledAt.addingTimeInterval(3_600) >= now {
                let key = managedKey(
                    type: "challenge-meetup", id: challenge.id
                )
                activeKeys.insert(key)
                let event = existingByKey[key] ??
                    EKEvent(eventStore: eventStore)
                configure(
                    event, challengeMeetup: challenge,
                    attendance: attendance, calendar: calendar
                )
                try save(event)
            }

            // Avoid two duplicate events if the workout and meetup
            // have essentially the same starting time.
            let overlapsMeetup = challenge.rules.meetup.map {
                abs($0.scheduledAt.timeIntervalSince(
                    challenge.rules.startsAt
                )) < 1_800
            } ?? false
            guard !overlapsMeetup,
                  ATHLTHCalendarParticipationPolicy.challengeEnd(
                    start: challenge.rules.startsAt,
                    explicitEnd: challenge.rules.endsAt
                  ) >= now
            else { continue }

            let key = managedKey(type: "challenge", id: challenge.id)
            activeKeys.insert(key)
            let event = existingByKey[key] ??
                EKEvent(eventStore: eventStore)
            configure(
                event, challenge: challenge,
                attendance: attendance, calendar: calendar
            )
            try save(event)
        }

        // Keep past competition exercises as calendar history. Everything else
        // that is no longer planned goes, but only when this phone has loaded
        // where it comes from. An empty list right after sign-in is not an answer.
        let writtenHere = Set(AccountLocalStorage.read(
            [String].self, name: Self.writtenPlansName, userID: currentUserID, defaults: defaults
        ) ?? [])
        for (key, event) in existingByKey where !activeKeys.contains(key) {
            let isHistory = ATHLTHCalendarOwnership.Source(key: key) == .tournaments &&
                event.endDate <= now
            guard !isHistory, ATHLTHCalendarOwnership.mayRemove(
                key: key, loaded: snapshot.loaded, writtenHere: writtenHere
            ) else { continue }
            try remove(event)
        }
        for duplicate in duplicateEvents { try remove(duplicate) }

        try eventStore.commit()

        AccountLocalStorage.write(
            activeKeys.filter { ATHLTHCalendarOwnership.Source(key: $0) == .plans }.sorted(),
            name: Self.writtenPlansName, userID: currentUserID, defaults: defaults
        )

        // A successful EventKit commit is necessary but doesn't prove that
        // the expected workouts and invitations were actually written.
        // Re-read the ATHLTH calendar before reporting a successful sync.
        let presentKeys = Set(
            managedEvents(in: calendar).compactMap { managedKey(from: $0) }
        )
        let missingCount = activeKeys.subtracting(presentKeys).count
        guard missingCount == 0 else {
            throw AppleCalendarSyncError.verificationFailed(missingCount)
        }
    }

    private func remove(_ event: EKEvent) throws {
        try eventStore.remove(
            event,
            span: event.recurrenceRules?.isEmpty == false ? .futureEvents : .thisEvent,
            commit: false
        )
    }

    private func configure(
        _ event: EKEvent,
        tournamentExercise item: ATHLTHTournamentCalendarItem,
        isDeadline: Bool,
        calendar: EKCalendar
    ) {
        resetManagedEvent(event)
        event.alarms = nil
        event.calendar = calendar
        if isDeadline {
            event.title = ATHLTHLocalization.choose(english: "Deadline · \(item.exerciseTitle)", norwegian: "Frist · \(item.exerciseTitle)")
            event.startDate = item.deadlineAt.addingTimeInterval(-900)
            event.endDate = item.deadlineAt
            event.availability = .free
            event.addAlarm(EKAlarm(relativeOffset: -3_600))
        } else {
            event.title = "ATHLTH Arena · \(item.exerciseTitle)"
            event.startDate = item.opensAt
            event.endDate = min(
                item.deadlineAt, item.opensAt.addingTimeInterval(3_600)
            )
            event.availability = .busy
        }
        event.isAllDay = false
        event.notes = [
            "ATHLTH · Arena",
            ATHLTHLocalization.choose(english: "Tournament: \(item.tournamentTitle)", norwegian: "Turnering: \(item.tournamentTitle)"),
            ATHLTHLocalization.choose(english: "Exercise \(item.exerciseNumber)", norwegian: "Øvelse \(item.exerciseNumber)"),
            ATHLTHLocalization.choose(english: "Opens: \(item.opensAt.formatted(date: .abbreviated, time: .shortened))", norwegian: "Åpner: \(item.opensAt.formatted(date: .abbreviated, time: .shortened))"),
            ATHLTHLocalization.choose(english: "Deadline: \(item.deadlineAt.formatted(date: .abbreviated, time: .shortened))", norwegian: "Siste frist: \(item.deadlineAt.formatted(date: .abbreviated, time: .shortened))"),
            ATHLTHLocalization.choose(english: "Open ATHLTH → Arena to record your result.", norwegian: "Åpne ATHLTH → Arena for å registrere gjennomføring."),
            "",
            ATHLTHLocalization.choose(english: "Synced from ATHLTH", norwegian: "Lagt inn av ATHLTH"),
            managedMarker(
                type: isDeadline ? "tournament-deadline" : "tournament-exercise",
                id: item.id
            )
        ].joined(separator: "\n")
    }

    private func configure(
        _ event: EKEvent,
        communityEvent item: CommunityEventItem,
        attendance: CalendarAttendanceState,
        calendar: EKCalendar
    ) {
        let record = item.event

        resetManagedEvent(event)
        event.calendar = calendar
        event.title = titled(
            record.title,
            attendance: attendance
        )
        event.startDate = record.startsAt
        event.endDate =
            record.endsAt ??
            record.startsAt.addingTimeInterval(3_600)
        event.isAllDay = false
        event.availability = attendance == .going ? .busy : .tentative
        event.location =
            record.meetingName
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                .isEmpty
            ? nil
            : record.meetingName

        var lines = [
            ATHLTHLocalization.choose(english: "ATHLTH · Community event", norwegian: "ATHLTH · Arrangement"),
            Self.answerLine(attendance)
        ]

        if !record.summary
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            .isEmpty {
            lines.append("")
            lines.append(record.summary)
        }

        if let pace = record.paceLabel,
           !pace.trimmingCharacters(
                in: .whitespacesAndNewlines
           ).isEmpty {
            lines.append(ATHLTHLocalization.choose(english: "Pace: \(pace)", norwegian: "Tempo: \(pace)"))
        }

        if let route = record.routeTitle,
           !route.trimmingCharacters(
                in: .whitespacesAndNewlines
           ).isEmpty {
            lines.append(ATHLTHLocalization.choose(english: "Route: \(route)", norwegian: "Rute: \(route)"))
        }

        lines.append("")
        lines.append(ATHLTHLocalization.choose(english: "Synced from ATHLTH", norwegian: "Lagt inn av ATHLTH"))
        lines.append(
            managedMarker(
                type: "event",
                id: record.id
            )
        )

        event.notes = lines.joined(separator: "\n")
    }

    private func configure(
        _ event: EKEvent,
        groupEvent record: CommunityGroupEventRecord,
        attendance: CalendarAttendanceState,
        calendar: EKCalendar
    ) {
        resetManagedEvent(event)
        event.calendar = calendar
        event.title = titled(
            record.title,
            attendance: attendance
        )
        event.startDate = record.startsAt
        event.endDate =
            record.endsAt ??
            record.startsAt.addingTimeInterval(3_600)
        event.isAllDay = false
        event.availability = attendance == .going ? .busy : .tentative
        event.location =
            record.meetingName
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                .isEmpty
            ? nil
            : record.meetingName

        if record.repeatRule == "weekly" {
            let recurrenceEnd =
                record.repeatUntil.map {
                    EKRecurrenceEnd(end: $0)
                }

            event.addRecurrenceRule(
                EKRecurrenceRule(
                    recurrenceWith: .weekly,
                    interval: 1,
                    end: recurrenceEnd
                )
            )
        }

        var lines = [
            ATHLTHLocalization.choose(english: "ATHLTH · Club event", norwegian: "ATHLTH · Klubbarrangement"),
            Self.answerLine(attendance)
        ]

        if attendance == .unanswered {
            lines.append(
                ATHLTHLocalization.choose(english: "Open ATHLTH to respond.", norwegian: "Åpne ATHLTH for å svare.")
            )
        }

        if !record.summary
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            .isEmpty {
            lines.append("")
            lines.append(record.summary)
        }

        lines.append("")
        lines.append(ATHLTHLocalization.choose(english: "Synced from ATHLTH", norwegian: "Lagt inn av ATHLTH"))
        lines.append(
            managedMarker(
                type: "group-event",
                id: record.id
            )
        )

        event.notes = lines.joined(separator: "\n")
    }

    private func configure(
        _ event: EKEvent,
        clubChallenge record: CommunityGroupChallengeRecord,
        calendar: EKCalendar
    ) {
        resetManagedEvent(event)
        event.calendar = calendar
        event.title = ATHLTHLocalization.choose(
            english: "Club challenge", norwegian: "Klubbutfordring"
        ) + " · " + record.title
        event.startDate = record.startsAt
        event.endDate = ATHLTHCalendarParticipationPolicy.challengeEnd(
            start: record.startsAt, explicitEnd: record.endsAt
        )
        event.isAllDay = false
        event.availability = .busy
        event.notes = [
            ATHLTHLocalization.choose(english: "ATHLTH · Club challenge", norwegian: "ATHLTH · Klubbutfordring"),
            record.summary,
            "",
            ATHLTHLocalization.choose(english: "Synced from ATHLTH", norwegian: "Lagt inn av ATHLTH"),
            managedMarker(type: "club-challenge", id: record.id)
        ].joined(separator: "\n")
    }

    private func configure(
        _ event: EKEvent,
        challenge: ATHLTHChallenge,
        attendance: CalendarAttendanceState,
        calendar: EKCalendar
    ) {
        resetManagedEvent(event)
        event.calendar = calendar
        event.title = titled(
            ATHLTHLocalization.choose(english: "Challenge", norwegian: "Utfordring") + " · " + challenge.title,
            attendance: attendance
        )
        event.startDate = challenge.rules.startsAt
        event.endDate = ATHLTHCalendarParticipationPolicy.challengeEnd(
            start: challenge.rules.startsAt,
            explicitEnd: challenge.rules.endsAt
        )
        event.isAllDay = false
        event.availability = attendance == .going ? .busy : .tentative

        var lines = [
            ATHLTHLocalization.choose(english: "ATHLTH · Challenge", norwegian: "ATHLTH · Utfordring"),
            Self.answerLine(attendance)
        ]

        if attendance == .unanswered {
            lines.append(
                ATHLTHLocalization.choose(english: "Open ATHLTH to accept or decline.", norwegian: "Åpne ATHLTH for å takke ja eller nei.")
            )
        }

        lines.append(challenge.sport.title)

        if let distance =
            challenge.rules.targetDistanceMeters {
            lines.append(
                ATHLTHLocalization.choose(english: "Target: ", norwegian: "Mål: ") +
                    String(format: "%.1f km", distance / 1_000)
            )
        }

        lines.append("")
        lines.append(ATHLTHLocalization.choose(english: "Synced from ATHLTH", norwegian: "Lagt inn av ATHLTH"))
        lines.append(
            managedMarker(
                type: "challenge",
                id: challenge.id
            )
        )

        event.notes = lines.joined(separator: "\n")
    }

    private func configure(
        _ event: EKEvent,
        challengeMeetup challenge: ATHLTHChallenge,
        attendance: CalendarAttendanceState,
        calendar: EKCalendar
    ) {
        guard let meetup = challenge.rules.meetup else { return }
        resetManagedEvent(event)
        event.calendar = calendar
        event.title = titled(
            ATHLTHLocalization.choose(
                english: "Meetup", norwegian: "Samling"
            ) + " · " + challenge.title,
            attendance: attendance
        )
        event.startDate = meetup.scheduledAt
        event.endDate = meetup.scheduledAt.addingTimeInterval(3_600)
        event.isAllDay = false
        event.availability = attendance == .going ? .busy : .tentative
        event.location = meetup.placeName
        event.notes = [
            ATHLTHLocalization.choose(english: "ATHLTH · Challenge meetup", norwegian: "ATHLTH · Samling til utfordring"),
            Self.answerLine(attendance),
            challenge.title,
            "",
            ATHLTHLocalization.choose(english: "Synced from ATHLTH", norwegian: "Lagt inn av ATHLTH"),
            managedMarker(type: "challenge-meetup", id: challenge.id)
        ].joined(separator: "\n")
    }

    private static func answerLine(_ attendance: CalendarAttendanceState) -> String {
        ATHLTHLocalization.choose(english: "Your answer: ", norwegian: "Svaret ditt: ") + attendance.noteLabel
    }

    private func titled(
        _ base: String,
        attendance: CalendarAttendanceState
    ) -> String {
        guard let prefix =
            attendance.titlePrefix
        else {
            return base
        }

        return "\(prefix) · \(base)"
    }

    private func resetManagedEvent(
        _ event: EKEvent
    ) {
        event.recurrenceRules?.forEach {
            event.removeRecurrenceRule($0)
        }
        event.location = nil
        event.url = nil
    }

    private struct CalendarPartners {
        var names: [String] = []
        var tentative = false

        func title(for base: String) -> String {
            guard !names.isEmpty else { return base }
            let conjunction = ATHLTHLocalization.choose(english: " and ", norwegian: " og ")
            let label = names.count <= 2 ? names.joined(separator: conjunction) :
                ATHLTHLocalization.choose(english: "\(names.count) others", norwegian: "\(names.count) andre")
            let result = base + ATHLTHLocalization.choose(english: " with ", norwegian: " med ") + label
            return tentative ? ATHLTHLocalization.choose(english: "Tentative", norwegian: "Foreløpig") + " · " + result : result
        }
    }

    private func calendarPartners(for session: PlannedSession, snapshot: AppleCalendarSnapshot) -> CalendarPartners {
        let userID = snapshot.ownerID
        let matches = snapshot.socialSessions.filter {
            $0.status != .cancelled &&
            ($0.sourceWorkoutID == session.id ||
             $0.invitePayload?.workout.id == session.id ||
             (session.sharedSourceSessionID != nil && $0.invitePayload?.workout.id == session.sharedSourceSessionID))
        }.sorted { ($0.updatedAt ?? $0.createdAt) > ($1.updatedAt ?? $1.createdAt) }
        for match in matches {
            let rows = snapshot.socialParticipants.filter { $0.sessionID == match.id }
            let own = rows.first { $0.userID == userID }
            guard match.creatorID == userID || own?.state == .accepted || own?.state == .invited else { continue }
            let other = rows.filter { $0.userID != userID && ($0.state == .creator || $0.state == .accepted || $0.state == .invited) }
            var seen = Set<UUID>()
            let names = other.filter { seen.insert($0.userID).inserted }
                .map { $0.displayNameSnapshot.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }.sorted()
            return CalendarPartners(names: names, tentative: own?.state == .invited || other.contains { $0.state == .invited })
        }
        return CalendarPartners()
    }

    private func configure(
        _ event: EKEvent,
        session: PlannedSession,
        plan: TrainingPlan?,
        dayDate: Date,
        calendar: EKCalendar,
        status: ATHLTHCalendarWorkoutStatus,
        partners: CalendarPartners,
        defaultStartMinuteOfDay: Int
    ) {
        let calendarAPI = Calendar.current

        resetManagedEvent(event)
        event.calendar = calendar
        let originalTitle = plan.map { "\($0.title): \(session.title)" } ??
            session.title
        event.title = status.calendarTitle(partners.title(for: originalTitle))
        // When moved, scheduledStart is the absolute date and time. Never
        // replace its date with the session's old plan-day offset.
        event.startDate = session.scheduledStart ??
            calendarAPI.date(
                bySettingHour: defaultStartMinuteOfDay / 60,
                minute: defaultStartMinuteOfDay % 60,
                second: 0,
                of: dayDate
            ) ?? dayDate

        event.endDate =
            calendarAPI.date(
                byAdding: .minute,
                value: max(
                    session.durationMinutes ??
                    60,
                    5
                ),
                to: event.startDate
            ) ??
            event.startDate
                .addingTimeInterval(
                    3_600
                )

        if status.hasValidRecordedInterval,
           let actualStart = status.actualStart,
           let actualEnd = status.actualEnd {
            event.startDate = actualStart
            event.endDate = actualEnd
        }

        event.isAllDay = false
        event.availability = .busy

        var notes = eventNotes(session: session, plan: plan)
        if !partners.names.isEmpty {
            notes += "\n" + ATHLTHLocalization.choose(english: "Training partners: ", norwegian: "Treningspartnere: ") + partners.names.joined(separator: ", ")
        }
        if status.completed {
            notes += "\n" + ATHLTHLocalization.choose(english: "Completed", norwegian: "Fullført")
        } else if status.cancelled {
            notes += "\n" + ATHLTHLocalization.choose(english: "Cancelled", norwegian: "Avlyst")
        }
        event.notes = notes
    }

    private func eventNotes(
        session: PlannedSession,
        plan: TrainingPlan?
    ) -> String {
        var lines = ["ATHLTH · \(session.kind.title)"]
        if let plan {
            lines.append("Plan: \(plan.title)")
        } else {
            lines.append(ATHLTHLocalization.choose(english: "Planned on its own", norwegian: "Planlagt som enkeltøkt"))
        }

        if let minutes =
                session.durationMinutes {
            lines.append(
                ATHLTHLocalization.choose(english: "Duration: \(minutes) min", norwegian: "Varighet: \(minutes) min")
            )
        }

        if let distance =
                session
                    .targetDistanceKilometers {
            lines.append(
                ATHLTHLocalization.choose(english: "Distance: ", norwegian: "Distanse: ") +
                    String(format: "%.1f km", distance)
            )
        }

        if let notes = session.notes,
           !notes
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            .isEmpty {
            lines.append("")
            lines.append(notes)
        }

        lines.append("")
        lines.append(ATHLTHLocalization.choose(english: "Synced from ATHLTH", norwegian: "Lagt inn av ATHLTH"))
        lines.append(
            managedMarker(
                type: plan == nil ? "standalone-session" : "session",
                id: session.id
            )
        )
        lines.append(
            "[ATHLTH_SESSION:\(session.id.uuidString)]"
        )
        if let plan {
            lines.append(
                "[ATHLTH_PLAN:\(plan.id.uuidString)]"
            )
        }

        return lines.joined(
            separator: "\n"
        )
    }

    private func managedEvents(
        in calendar: EKCalendar
    ) -> [EKEvent] {
        let now = Date()
        let start =
            Calendar.current.date(
                byAdding: .year,
                value: -3,
                to: now
            ) ??
            now.addingTimeInterval(
                -94_608_000
            )
        let end =
            Calendar.current.date(
                byAdding: .year,
                value: 5,
                to: now
            ) ??
            now.addingTimeInterval(
                157_680_000
            )

        // EventKit limits event predicates to a four-year interval.
        // Query bounded windows so future workouts are not silently omitted.
        var events: [EKEvent] = []
        var cursor = start
        while cursor < end {
            let next = min(end, Calendar.current.date(byAdding: .year, value: 1, to: cursor) ?? end)
            let predicate = eventStore.predicateForEvents(
                withStart: cursor, end: next, calendars: [calendar]
            )
            events.append(contentsOf: eventStore.events(matching: predicate))
            cursor = next
        }

        // EventKit expands recurring series into multiple occurrences.
        // Treat a series as one owned event: otherwise every subsequent
        // sync interprets its occurrences as duplicates and deletes them.
        var seenCalendarItemIDs = Set<String>()
        return events
            .filter {
                let notes = $0.notes ?? ""
                return notes.contains("[ATHLTH_MANAGED:") ||
                    notes.contains("[ATHLTH_SESSION:")
            }
            .filter {
                seenCalendarItemIDs.insert($0.calendarItemIdentifier).inserted
            }
    }

    private func managedKey(
        type: String,
        id: UUID
    ) -> String {
        "\(type):\(id.uuidString)"
    }

    private func managedMarker(
        type: String,
        id: UUID
    ) -> String {
        "[ATHLTH_MANAGED:\(type):\(id.uuidString)]"
    }

    private func managedKey(
        from event: EKEvent
    ) -> String? {
        guard let notes = event.notes else {
            return nil
        }

        if let markerRange =
            notes.range(
                of: "[ATHLTH_MANAGED:"
            ) {
            let valueStart =
                markerRange.upperBound

            guard let closing =
                    notes[valueStart...]
                        .firstIndex(of: "]")
            else {
                return nil
            }

            let payload = String(
                notes[valueStart..<closing]
            )
            let parts = payload.split(
                separator: ":",
                maxSplits: 1
            )

            guard parts.count == 2,
                  let id = UUID(
                    uuidString: String(parts[1])
                  )
            else {
                return nil
            }

            return managedKey(
                type: String(parts[0]),
                id: id
            )
        }

        if let legacySessionID =
            sessionID(from: event) {
            return managedKey(
                type: "session",
                id: legacySessionID
            )
        }

        return nil
    }

    private func sessionID(
        from event: EKEvent
    ) -> UUID? {
        guard let notes = event.notes,
              let markerRange =
                notes.range(
                    of: "[ATHLTH_SESSION:"
                )
        else {
            return nil
        }

        let valueStart =
            markerRange.upperBound

        guard let closing =
                notes[valueStart...]
                    .firstIndex(of: "]")
        else {
            return nil
        }

        return UUID(
            uuidString:
                String(
                    notes[
                        valueStart..<closing
                    ]
                )
        )
    }

    private func saveCalendarIdentifier(
        _ identifier: String
    ) {
        calendarIdentifier = identifier
        defaults.set(
            identifier,
            forKey: Key.calendarIdentifier
        )
    }
}

private enum AppleCalendarSyncError:
    LocalizedError {
    case calendarAccessRequired
    case noWritableCalendarSource
    case verificationFailed(Int)

    var errorDescription: String? {
        switch self {
        case .calendarAccessRequired:
            return ATHLTHLocalization.choose(english: "ATHLTH needs full Calendar access to create and keep the ATHLTH training calendar synchronized.", norwegian: "ATHLTH trenger full kalendertilgang for å holde treningskalenderen oppdatert.")

        case .noWritableCalendarSource:
            return ATHLTHLocalization.choose(english: "ATHLTH could not find a writable Calendar account on this iPhone.", norwegian: "Fant ingen kalenderkonto ATHLTH kan skrive til på denne iPhonen.")
        case .verificationFailed(let missing):
            return ATHLTHLocalization.choose(english: "Calendar sync could not verify \(missing) ATHLTH event(s). Please check the Calendar account and retry.", norwegian: "Synkroniseringen kunne ikke bekrefte \(missing) hendelse(r). Kontroller kalenderkontoen og prøv igjen.")
        }
    }
}
