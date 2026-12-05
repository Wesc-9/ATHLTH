import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHHomeWorkoutComposerRecoveryTests: XCTestCase {
    func testColdLaunchRecoversTheOriginalCalendarDayForSameAccount() {
        let userID = UUID()
        let otherID = UUID()
        let suite = "athlth.home.navigation.test.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            XCTFail("Isolated defaults unavailable")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let selectedDay = 710_000_000.0

        ATHLTHHomeWorkoutComposerRecoveryPolicy.save(
            accountID: userID, day: selectedDay, defaults: defaults, now: now
        )
        XCTAssertEqual(
            ATHLTHHomeWorkoutComposerRecoveryPolicy.load(
                for: userID, defaults: defaults, now: now
            )?.day, selectedDay
        )
        XCTAssertNil(ATHLTHHomeWorkoutComposerRecoveryPolicy.load(
            for: otherID, defaults: defaults, now: now
        ))
        ATHLTHHomeWorkoutComposerRecoveryPolicy.clear(
            for: otherID, defaults: defaults
        )
        XCTAssertNotNil(ATHLTHHomeWorkoutComposerRecoveryPolicy.load(
            for: userID, defaults: defaults, now: now
        ))
        ATHLTHHomeWorkoutComposerRecoveryPolicy.clear(
            for: userID, defaults: defaults
        )
        XCTAssertNil(ATHLTHHomeWorkoutComposerRecoveryPolicy.load(
            for: userID, defaults: defaults, now: now
        ))
    }

    func testExpiredOrMalformedComposerNeverAutoOpens() {
        let userID = UUID()
        let suite = "athlth.home.navigation.test.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            XCTFail("Isolated defaults unavailable")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        ATHLTHHomeWorkoutComposerRecoveryPolicy.save(
            accountID: userID, day: 710_000_000,
            defaults: defaults, now: now
        )
        XCTAssertNil(ATHLTHHomeWorkoutComposerRecoveryPolicy.load(
            for: userID, defaults: defaults,
            now: now.addingTimeInterval(15 * 86_400)
        ))
        ATHLTHHomeWorkoutComposerRecoveryPolicy.clear(
            for: userID, defaults: defaults
        )
        ATHLTHHomeWorkoutComposerRecoveryPolicy.save(
            accountID: userID, day: .nan, defaults: defaults, now: now
        )
        XCTAssertNil(ATHLTHHomeWorkoutComposerRecoveryPolicy.load(
            for: userID, defaults: defaults, now: now
        ))
    }

    func testTwoAccountsKeepIndependentComposerIntents() throws {
        let suite = "athlth.home.navigation.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = UUID(), b = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let policy = ATHLTHHomeWorkoutComposerRecoveryPolicy.self
        policy.save(accountID: a, day: 710_000_000, defaults: defaults, now: now)
        policy.save(accountID: b, day: 720_000_000, defaults: defaults, now: now)
        XCTAssertEqual(policy.load(for: a, defaults: defaults, now: now)?.day, 710_000_000)
        XCTAssertEqual(policy.load(for: b, defaults: defaults, now: now)?.day, 720_000_000)
        policy.clear(for: b, defaults: defaults)
        XCTAssertNil(policy.load(for: b, defaults: defaults, now: now))
        XCTAssertEqual(policy.load(for: a, defaults: defaults, now: now)?.day, 710_000_000)
    }

    func testLegacyIntentSurvivesAnotherAccountSavingAndClearing() throws {
        let suite = "athlth.home.navigation.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = UUID(), b = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let policy = ATHLTHHomeWorkoutComposerRecoveryPolicy.self
        let legacyKey = "athlth.home.workoutComposer.intent.v2"
        let legacy = ATHLTHHomeWorkoutComposerRecoveryPolicy.Intent(accountID: a, day: 710_000_000, updatedAt: now)
        defaults.set(try JSONEncoder().encode(legacy), forKey: legacyKey)
        policy.save(accountID: b, day: 720_000_000, defaults: defaults, now: now)
        XCTAssertEqual(policy.load(for: a, defaults: defaults, now: now)?.day, 710_000_000)
        policy.clear(for: b, defaults: defaults)
        XCTAssertNotNil(defaults.data(forKey: legacyKey))
        policy.save(accountID: a, day: 730_000_000, defaults: defaults, now: now)
        XCTAssertNil(defaults.data(forKey: legacyKey))
        XCTAssertEqual(policy.load(for: a, defaults: defaults, now: now)?.day, 730_000_000)
        policy.clear(for: a, defaults: defaults)
        XCTAssertNil(policy.load(for: a, defaults: defaults, now: now))
    }

    func testExplicitClearRemovesMatchingLegacyIntent() throws {
        let suite = "athlth.home.navigation.test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let account = UUID()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let legacy = ATHLTHHomeWorkoutComposerRecoveryPolicy.Intent(accountID: account, day: 710_000_000, updatedAt: now)
        defaults.set(try JSONEncoder().encode(legacy), forKey: "athlth.home.workoutComposer.intent.v2")
        ATHLTHHomeWorkoutComposerRecoveryPolicy.clear(for: account, defaults: defaults)
        XCTAssertNil(ATHLTHHomeWorkoutComposerRecoveryPolicy.load(for: account, defaults: defaults, now: now))
    }

    func testRestoresOnlySameAccountWithValidDate() {
        let id = UUID()
        XCTAssertTrue(ATHLTHHomeWorkoutComposerRecoveryPolicy.canRestore(
            account: id.uuidString, currentAccountID: id, day: 600_000_000
        ))
        XCTAssertFalse(ATHLTHHomeWorkoutComposerRecoveryPolicy.canRestore(
            account: UUID().uuidString, currentAccountID: id, day: 600_000_000
        ))
        for day in [0.0, -1.0, Double.infinity, Double.nan] {
            XCTAssertFalse(ATHLTHHomeWorkoutComposerRecoveryPolicy.canRestore(
                account: id.uuidString, currentAccountID: id, day: day
            ))
        }
    }
    func testEmptyCalendarSceneDateCannotBecomeJanuary2001() {
        let fallback = Date(timeIntervalSince1970: 1_763_200_000)
        let date = ATHLTHHomeWorkoutComposerRecoveryPolicy.validComposerDate(
            referenceInterval: 0, fallback: fallback
        )
        XCTAssertTrue(Calendar.current.isDate(date, inSameDayAs: fallback))
        let nonFinite = ATHLTHHomeWorkoutComposerRecoveryPolicy.validComposerDate(
            referenceInterval: .nan, fallback: fallback
        )
        XCTAssertTrue(Calendar.current.isDate(nonFinite, inSameDayAs: fallback))
    }

    func testValidSelectedCalendarDateIsPreserved() {
        let selected = Date(timeIntervalSince1970: 1_763_200_000)
        let restored = ATHLTHHomeWorkoutComposerRecoveryPolicy.validComposerDate(
            referenceInterval: selected.timeIntervalSinceReferenceDate,
            fallback: Date()
        )
        XCTAssertEqual(restored, selected)
    }

}
