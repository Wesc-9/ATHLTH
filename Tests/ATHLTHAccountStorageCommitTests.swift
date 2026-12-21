import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHAccountStorageCommitTests: XCTestCase {
    private struct Unencodable: Encodable {
        enum Failure: Error { case deliberate }
        func encode(to encoder: Encoder) throws {
            throw Failure.deliberate
        }
    }

    func testFailedTrainingWritePreservesLastGoodValueAndDoesNotNotify() throws {
        let name = "ATHLTHStorageCommit.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let owner = UUID()
        var notifications = 0

        try ATHLTHAccountTrainingCommit.save(
            ["existing plan"], userID: owner, defaults: defaults
        ) { notifications += 1 }
        XCTAssertEqual(notifications, 1)
        let baseline = defaults.data(forKey: AccountLocalStorage.key(
            "training", userID: owner
        ))
        XCTAssertNotNil(baseline)

        XCTAssertThrowsError(
            try ATHLTHAccountTrainingCommit.save(
                Unencodable(), userID: owner, defaults: defaults
            ) { notifications += 1 }
        )
        XCTAssertEqual(notifications, 1)
        XCTAssertEqual(defaults.data(forKey: AccountLocalStorage.key(
            "training", userID: owner
        )), baseline)
    }

    func testLegacyMigrationReceiptRequiresCommittedSnapshot() throws {
        let name = "ATHLTHMigrationReceipt.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let owner = UUID()
        let marker = AccountLocalStorage.key("legacyMigrated", userID: owner)

        XCTAssertThrowsError(try ATHLTHAccountTrainingCommit.save(
            Unencodable(), userID: owner, defaults: defaults
        ) {
            defaults.set(true, forKey: marker)
        })
        XCTAssertFalse(defaults.bool(forKey: marker))
        XCTAssertNil(defaults.data(forKey: AccountLocalStorage.key(
            "training", userID: owner
        )))

        try ATHLTHAccountTrainingCommit.save(
            ["kept legacy session"], userID: owner, defaults: defaults
        ) {
            defaults.set(true, forKey: marker)
        }
        XCTAssertTrue(defaults.bool(forKey: marker))
    }

    @MainActor
    func testUndecodableTrainingSnapshotIsNotOverwrittenByAccountRecovery() throws {
        let name = "ATHLTHCorruptRecovery.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let owner = UUID()
        let key = AccountLocalStorage.key("training", userID: owner)
        let unreadable = Data("{incompatible training schema".utf8)
        defaults.set(true, forKey: "session.signedIn")
        defaults.set(true, forKey: AccountLocalStorage.key(
            "legacyMigrated", userID: owner
        ))
        defaults.set(unreadable, forKey: key)

        let session = AppSessionStore(defaults: defaults)
        XCTAssertTrue(session.restoreOfflineAccount(persistedAuthUserID: owner))
        XCTAssertTrue(session.trainingStorageRequiresRecovery)
        XCTAssertNotNil(session.trainingStorageError)
        XCTAssertEqual(defaults.data(forKey: key), unreadable)

        XCTAssertFalse(session.checkpointTrainingContent())
        session.reloadTrainingContent()
        XCTAssertTrue(session.trainingStorageRequiresRecovery)
        XCTAssertEqual(defaults.data(forKey: key), unreadable)
    }

    func testAccountScopedTrainingWriteCannotChangeAnotherAccount() throws {
        let name = "ATHLTHStorageIsolation.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let first = UUID(), second = UUID()
        try ATHLTHAccountTrainingCommit.save(
            ["A"], userID: first, defaults: defaults
        ) {}
        try ATHLTHAccountTrainingCommit.save(
            ["B"], userID: second, defaults: defaults
        ) {}
        XCTAssertEqual(AccountLocalStorage.read(
            [String].self, name: "training", userID: first, defaults: defaults
        ), ["A"])
        XCTAssertEqual(AccountLocalStorage.read(
            [String].self, name: "training", userID: second, defaults: defaults
        ), ["B"])
        XCTAssertThrowsError(try ATHLTHAccountTrainingCommit.save(
            Unencodable(), userID: first, defaults: defaults
        ) {})
        XCTAssertEqual(AccountLocalStorage.read(
            [String].self, name: "training", userID: second, defaults: defaults
        ), ["B"])
    }

    @MainActor
    func testDeletedPhoneWorkoutCannotBeResurrectedByBackupOrLateWrite() throws {
        let owner = UUID()
        defer { try? WorkoutHistoryDatabase.remove(owner) }
        let start = Date(timeIntervalSince1970: 1000)
        let workout = PhoneWorkout(walking: false, start: start, end: start.addingTimeInterval(600), lastCheckpoint: start)
        try WorkoutHistoryDatabase.save([workout], "phoneHistory", owner)
        let backup = try JSONEncoder().encode([workout])
        let remaining = try WorkoutHistoryDatabase.deletePhoneWorkouts(matching: [workout.id], receipt: nil, owner: owner)
        XCTAssertTrue(remaining.isEmpty)
        XCTAssertTrue(try WorkoutHistoryDatabase.wasPhoneWorkoutDeleted(workout.id, owner: owner))
        XCTAssertThrowsError(try WorkoutHistoryDatabase.save([workout], "phoneHistory", owner, changed: workout))
        try WorkoutHistoryDatabase.restore(["phoneHistory": backup], owner: owner)
        XCTAssertTrue(try WorkoutHistoryDatabase.load(PhoneWorkout.self, "phoneHistory", owner).isEmpty)
    }
}
