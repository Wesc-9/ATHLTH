import XCTest
@testable import ATHLTH

final class ATHLTHCalendarOwnershipTests: XCTestCase {
    private let workout = "session:\(UUID().uuidString)"
    private let clubEvent = "group-event:\(UUID().uuidString)"

    func testEveryKindOfEventHasASource() {
        let expected: [(String, ATHLTHCalendarOwnership.Source?)] = [
            ("session", .plans), ("standalone-session", .plans), ("event", .communityEvents),
            ("group-event", .clubEvents), ("club-challenge", .clubChallenges),
            ("challenge", .challenges), ("challenge-meetup", .challenges),
            ("tournament-exercise", .tournaments), ("tournament-deadline", .tournaments),
            ("something-newer", nil)
        ]
        for (kind, source) in expected {
            XCTAssertEqual(ATHLTHCalendarOwnership.Source(key: "\(kind):\(UUID().uuidString)"), source, kind)
        }
    }

    /// Right after sign-in the lists are empty because nothing is loaded yet.
    func testNothingIsRemovedBeforeItsSourceIsLoaded() {
        XCTAssertFalse(ATHLTHCalendarOwnership.mayRemove(key: workout, loaded: [], writtenHere: []))
        XCTAssertFalse(ATHLTHCalendarOwnership.mayRemove(key: clubEvent, loaded: [.plans, .challenges], writtenHere: []))
        XCTAssertTrue(ATHLTHCalendarOwnership.mayRemove(key: workout, loaded: [.plans], writtenHere: []))
        XCTAssertTrue(ATHLTHCalendarOwnership.mayRemove(key: clubEvent, loaded: [.clubEvents], writtenHere: []))
    }

    func testAWorkoutDeletedOfflineOnThisPhoneIsRemoved() {
        XCTAssertTrue(ATHLTHCalendarOwnership.mayRemove(key: workout, loaded: [], writtenHere: [workout]))
        // Club events are not kept on the phone, so an empty list says nothing.
        XCTAssertFalse(ATHLTHCalendarOwnership.mayRemove(key: clubEvent, loaded: [], writtenHere: [clubEvent]))
    }

    func testAnUnknownKindIsNeverRemoved() {
        let key = "something-newer:\(UUID().uuidString)"
        XCTAssertFalse(ATHLTHCalendarOwnership.mayRemove(
            key: key, loaded: Set(ATHLTHCalendarOwnership.Source.allCases), writtenHere: [key]))
    }

    func testEventsBelongToOneAccount() {
        let mine = ATHLTHCalendarOwnership.tag(for: UUID())
        let other = ATHLTHCalendarOwnership.tag(for: UUID())
        XCTAssertNotEqual(mine, other)
        XCTAssertTrue(ATHLTHCalendarOwnership.belongs(owner: mine, to: mine, claimsUnmarked: false))
        XCTAssertFalse(ATHLTHCalendarOwnership.belongs(owner: other, to: mine, claimsUnmarked: true))
        XCTAssertTrue(ATHLTHCalendarOwnership.belongs(owner: nil, to: mine, claimsUnmarked: true))
        XCTAssertFalse(ATHLTHCalendarOwnership.belongs(owner: nil, to: mine, claimsUnmarked: false))
    }

    func testOwnerIsReadFromTheNotesAndDoesNotRevealTheAccount() {
        let account = UUID()
        let tag = ATHLTHCalendarOwnership.tag(for: account)
        let notes = "ATHLTH\n\(ATHLTHCalendarOwnership.marker(for: tag))"
        XCTAssertEqual(ATHLTHCalendarOwnership.owner(in: notes), tag)
        XCTAssertNil(ATHLTHCalendarOwnership.owner(in: "Tur med Kari"))
        XCTAssertNil(ATHLTHCalendarOwnership.owner(in: nil))
        XCTAssertEqual(tag.count, 12)
        XCTAssertFalse(account.uuidString.lowercased().contains(tag))
    }
}

@MainActor
final class ATHLTHCalendarAccountTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "ATHLTHCalendarAccountTests"

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func choice(_ account: UUID) -> Bool? {
        AccountLocalStorage.read(Bool.self, name: AppleCalendarSyncStore.enabledName, userID: account, defaults: defaults)
    }

    func testTheEarlierConnectionMovesToTheAccountAndSurvivesSignOut() {
        let first = UUID(), second = UUID()
        defaults.set(true, forKey: "calendarSync.enabled")
        let store = AppleCalendarSyncStore(defaults: defaults)
        XCTAssertFalse(store.isEnabled)

        store.switchAccount(first)
        XCTAssertTrue(store.isEnabled)
        XCTAssertEqual(choice(first), true)

        store.switchAccount(nil)
        XCTAssertFalse(store.isEnabled)
        XCTAssertEqual(choice(first), true)

        // Another account on the same phone does not inherit the connection.
        store.switchAccount(second)
        XCTAssertFalse(store.isEnabled)
        XCTAssertNil(choice(second))

        store.switchAccount(first)
        XCTAssertTrue(store.isEnabled)
    }

    /// An unused phone must not turn the calendar off for the whole account.
    func testAnEarlierOffIsNotSentToTheAccount() {
        let account = UUID()
        defaults.set(false, forKey: "calendarSync.enabled")
        let store = AppleCalendarSyncStore(defaults: defaults)
        store.switchAccount(account)
        XCTAssertFalse(store.isEnabled)
        XCTAssertNil(choice(account))
    }

    func testTurningOffIsKeptForTheAccount() {
        let account = UUID()
        defaults.set(true, forKey: "calendarSync.enabled")
        let store = AppleCalendarSyncStore(defaults: defaults)
        store.switchAccount(account)
        store.disable()
        XCTAssertFalse(store.isEnabled)
        XCTAssertEqual(choice(account), false)
        XCTAssertTrue(ATHLTHAccountPreferenceKeys.account.contains(AppleCalendarSyncStore.enabledName))
    }

    func testTheCalendarsOwnStartTimeBecomesTheUsualTrainingTime() {
        defaults.set(6, forKey: "calendarSync.defaultStartHour")
        defaults.set(30, forKey: "calendarSync.defaultStartMinute")
        XCTAssertEqual(AppSettingsStore.storedWorkoutStartMinuteOfDay(defaults), 390)
        // Only once, so a later choice is not overwritten.
        defaults.set(1_020, forKey: "settings.plannedWorkoutStartMinuteOfDay")
        XCTAssertEqual(AppSettingsStore.storedWorkoutStartMinuteOfDay(defaults), 1_020)
    }

    func testAChosenTrainingTimeWinsOverTheCalendars() {
        defaults.set(1_020, forKey: "settings.plannedWorkoutStartMinuteOfDay")
        defaults.set(6, forKey: "calendarSync.defaultStartHour")
        XCTAssertEqual(AppSettingsStore.storedWorkoutStartMinuteOfDay(defaults), 1_020)
    }
}

final class ATHLTHTrainingSettingsTests: XCTestCase {
    func testTheChosenDeviceIsUsedOnHome() {
        let automatic = ATHLTHHomeQuickCaptureChoice.automatic
        XCTAssertEqual(automatic.displayedChoice(watchConfigured: true, preferred: .iPhone), .iPhone)
        XCTAssertEqual(automatic.displayedChoice(watchConfigured: true, preferred: .appleWatch), .appleWatch)
        XCTAssertEqual(automatic.displayedChoice(watchConfigured: true, preferred: .automatic), .appleWatch)
        XCTAssertEqual(automatic.displayedChoice(watchConfigured: false, preferred: .appleWatch), .iPhone)
        XCTAssertEqual(automatic.toggled(watchConfigured: true, preferred: .iPhone), .appleWatch)
    }

    func testTheStartSentenceSaysWhatWasChosen() {
        for environment in RunEnvironment.allCases {
            let now = ATHLTHTrainingStartSummary.text(environment: environment, countdown: .immediate)
            let later = ATHLTHTrainingStartSummary.text(environment: environment, countdown: .ten)
            XCTAssertFalse(now.contains("0"), now)
            XCTAssertTrue(later.contains("10"), later)
        }
    }

    func testNewNamesAreFoundInSearch() {
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("lydcoach").contains(.audio))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("rekkefølge på beskjeder").contains(.guidancePriority))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("kalendertilgang").contains(.calendar))
    }
}
