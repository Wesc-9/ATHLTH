import XCTest
import CoreLocation
@testable import ATHLTH

final class WorkoutIntegrity174Tests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func treadmill() -> PhoneWorkout {
        PhoneWorkout(walking: false, start: start, resumedAt: start,
                     lastCheckpoint: start, runEnvironment: .treadmill)
    }

    func testPartialRestoreDoesNotClearMissingPhoneHistory() throws {
        let owner = UUID()
        defer { try? WorkoutHistoryDatabase.remove(owner) }
        let workout = treadmill()
        try WorkoutHistoryDatabase.save([workout], "phoneHistory", owner)
        try WorkoutHistoryDatabase.restore(["strengthHistory": Data("[]".utf8)], owner: owner)
        let rows = try WorkoutHistoryDatabase.load(PhoneWorkout.self, "phoneHistory", owner)
        XCTAssertEqual(rows.map(\.id), [workout.id])
    }

    func testDuplicateIDsRejectedBeforeStagingRestore() throws {
        let owner = UUID(), workout = treadmill()
        let data = try JSONEncoder().encode([workout, workout])
        let payload = TrainingBackupPayload(version: 1, ownerID: owner, records: ["phoneHistory": data])
        XCTAssertThrowsError(try payload.validate(for: owner))
    }

    func testBackupOmitsPrivateMeasurementsButLocalRestoreKeepsThem() throws {
        let owner = UUID()
        defer { try? WorkoutHistoryDatabase.remove(owner) }
        var workout = treadmill()
        workout.points = [PhoneRoutePoint(CLLocation(latitude: 61, longitude: 10))]
        workout.plannedRouteCoordinates = [RouteCoordinate(latitude: 61, longitude: 10, altitude: nil, sequence: 0)]
        workout.measuredAverageHeartRate = 132
        workout.measuredMaximumHeartRate = 176
        workout.measuredActiveCalories = 350
        workout.healthExportPending = true
        try WorkoutHistoryDatabase.save([workout], "phoneHistory", owner)
        let payload = try TrainingBackupPayload.capture(userID: owner)
        let data = try XCTUnwrap(payload.records["phoneHistory"])
        let exported = try XCTUnwrap(JSONDecoder().decode([PhoneWorkout].self, from: data).first)
        XCTAssertTrue(exported.points.isEmpty)
        XCTAssertNil(exported.plannedRouteCoordinates)
        XCTAssertNil(exported.measuredAverageHeartRate)
        XCTAssertNil(exported.measuredMaximumHeartRate)
        XCTAssertNil(exported.measuredActiveCalories)
        XCTAssertNil(exported.healthExportPending)
        for _ in 0..<2 { try WorkoutHistoryDatabase.restore(payload.records, owner: owner) }
        let restored = try XCTUnwrap(WorkoutHistoryDatabase.load(PhoneWorkout.self, "phoneHistory", owner).first)
        XCTAssertEqual(restored.points, workout.points)
        XCTAssertEqual(restored.measuredAverageHeartRate, 132)
        XCTAssertEqual(restored.plannedRouteCoordinates, workout.plannedRouteCoordinates)
        XCTAssertEqual(restored.healthExportPending, true)
    }

    func testMigratingHistoryAndRetryKeepOriginalIDs() throws {
        let owner = UUID()
        let other = UUID()
        let key = AccountLocalStorage.key("phoneHistory", userID: owner)
        defer {
            UserDefaults.standard.removeObject(forKey: key)
            try? WorkoutHistoryDatabase.remove(owner)
            try? WorkoutHistoryDatabase.remove(other)
        }
        var recorded = treadmill()
        recorded.end = start.addingTimeInterval(600)
        recorded.healthRoutePending = true
        let otherWorkout = treadmill()
        UserDefaults.standard.set(try JSONEncoder().encode([recorded, otherWorkout]), forKey: key)
        let migrated = try WorkoutHistoryDatabase.load(PhoneWorkout.self, "phoneHistory", owner)
        XCTAssertEqual(Set(migrated.map(\.id)), Set([recorded.id, otherWorkout.id]))
        XCTAssertNil(UserDefaults.standard.object(forKey: key))
        XCTAssertTrue(try WorkoutHistoryDatabase.load(PhoneWorkout.self, "phoneHistory", other).isEmpty)
        recorded.healthID = UUID()
        recorded.healthRoutePending = false
        for _ in 0..<2 {
            try WorkoutHistoryDatabase.save([recorded, otherWorkout], "phoneHistory", owner, changed: recorded)
        }
        var invalid = recorded
        invalid.distanceMeters = .nan
        XCTAssertThrowsError(try WorkoutHistoryDatabase.save([invalid], "phoneHistory", owner))
        let restored = try WorkoutHistoryDatabase.load(PhoneWorkout.self, "phoneHistory", owner)
        XCTAssertEqual(restored.count, 2)
        let linked = try XCTUnwrap(restored.first { $0.id == recorded.id })
        XCTAssertEqual(linked.healthID, recorded.healthID)
        XCTAssertEqual(linked.healthRoutePending, false)
    }

    func testUnreadableLegacyHistoryIsNeverReplacedByEmptyHistory() throws {
        let owner = UUID()
        let key = AccountLocalStorage.key("phoneHistory", userID: owner)
        defer {
            UserDefaults.standard.removeObject(forKey: key)
            try? WorkoutHistoryDatabase.remove(owner)
        }
        let damaged = Data("[{".utf8)
        UserDefaults.standard.set(damaged, forKey: key)
        XCTAssertThrowsError(try WorkoutHistoryDatabase.load(PhoneWorkout.self, "phoneHistory", owner))
        XCTAssertThrowsError(try WorkoutHistoryDatabase.save([PhoneWorkout](), "phoneHistory", owner))
        XCTAssertEqual(UserDefaults.standard.data(forKey: key), damaged)
    }

    func testLargeHistoryUpdatingOneRowPreservesOtherRecords() throws {
        let owner = UUID()
        defer { try? WorkoutHistoryDatabase.remove(owner) }
        var rows = (0..<3000).map { _ in treadmill() }
        try WorkoutHistoryDatabase.save(rows, "phoneHistory", owner)
        rows[123].distanceMeters = 1234
        try WorkoutHistoryDatabase.save(rows, "phoneHistory", owner, changed: rows[123])
        let saved = try WorkoutHistoryDatabase.load(PhoneWorkout.self, "phoneHistory", owner)
        XCTAssertEqual(Set(saved.map(\.id)), Set(rows.map(\.id)))
        XCTAssertEqual(saved.first(where: { $0.id == rows[123].id })?.distanceMeters, 1234)
    }

    func testFourHoursOfTreadmillTicksWithLateUpdatesAndRestores() throws {
        var workout = treadmill()
        workout.setTreadmillSpeed(10, at: start)
        for second in 1...14_400 {
            let date = start.addingTimeInterval(TimeInterval(second))
            workout.advanceTreadmillDistance(at: date)
            if second.isMultiple(of: 60) {
                workout.advanceTreadmillDistance(at: date.addingTimeInterval(-5))
                workout.setTreadmillSpeed(20, at: date.addingTimeInterval(-2))
                workout.advanceTreadmillDistance(at: date)
            }
            if second.isMultiple(of: 1800) {
                workout.lastCheckpoint = date
                workout = try JSONDecoder().decode(PhoneWorkout.self, from: JSONEncoder().encode(workout))
                XCTAssertEqual(workout.distanceMeters, Double(second) * 10 / 3.6, accuracy: 0.001)
            }
        }
        XCTAssertEqual(workout.treadmillSpeedKilometersPerHour, 10)
        XCTAssertEqual(workout.treadmillSpeedHistory?.count, 1)
    }

    func testTreadmillIntegratesSpeedChangesAndExcludesPause() {
        var workout = treadmill()
        workout.setTreadmillSpeed(10, at: start)
        workout.advanceTreadmillDistance(at: start.addingTimeInterval(720))
        XCTAssertEqual(workout.distanceMeters, 2_000, accuracy: 0.001)
        workout.accumulatedSeconds = 720
        workout.resumedAt = nil
        workout.advanceTreadmillDistance(at: start.addingTimeInterval(1_020))
        XCTAssertEqual(workout.distanceMeters, 2_000, accuracy: 0.001)
        workout.setTreadmillSpeed(12, at: start.addingTimeInterval(1_020))
        workout.resumedAt = start.addingTimeInterval(1_020)
        workout.advanceTreadmillDistance(at: start.addingTimeInterval(1_320))
        XCTAssertEqual(workout.distanceMeters, 3_000, accuracy: 0.001)
        XCTAssertEqual(workout.elapsed(at: start.addingTimeInterval(1_320)), 1_020)
        // Duplicate ticks cannot double count the same active time.
        workout.advanceTreadmillDistance(at: start.addingTimeInterval(1_320))
        XCTAssertEqual(workout.distanceMeters, 3_000, accuracy: 0.001)
    }

    func testEnteringSpeedDoesNotBackfillUnknownDistanceOrAffectOutdoorRun() {
        var workout = treadmill()
        workout.advanceTreadmillDistance(at: start.addingTimeInterval(300))
        workout.setTreadmillSpeed(12, at: start.addingTimeInterval(300))
        workout.advanceTreadmillDistance(at: start.addingTimeInterval(600))
        XCTAssertEqual(workout.distanceMeters, 1_000, accuracy: 0.001)
        workout.setTreadmillSpeed(.nan, at: start.addingTimeInterval(600))
        XCTAssertEqual(workout.treadmillSpeedKilometersPerHour, 12)
        workout.runEnvironment = .outdoor
        workout.advanceTreadmillDistance(at: start.addingTimeInterval(900))
        XCTAssertEqual(workout.distanceMeters, 1_000, accuracy: 0.001)
    }

    func testPersistedTreadmillAnchorContinuesWithoutDoubleCounting() throws {
        var workout = treadmill()
        workout.setTreadmillSpeed(10, at: start)
        workout.advanceTreadmillDistance(at: start.addingTimeInterval(360))
        var restored = try JSONDecoder().decode(PhoneWorkout.self, from: JSONEncoder().encode(workout))
        restored.advanceTreadmillDistance(at: start.addingTimeInterval(720))
        XCTAssertEqual(restored.distanceMeters, 2_000, accuracy: 0.001)
    }

    func testCompletedWatchDurationDoesNotGrowWithLateDeliveryOrPause() {
        let snapshot = WatchWorkoutLiveSnapshot(
            kind: .strength, state: .completed, startedAt: start,
            capturedAt: start.addingTimeInterval(1_800), elapsedTime: 1_200,
            heartRate: 0, activeCalories: 50, distanceMeters: 0,
            averageHeartRate: nil, maxHeartRate: nil, routePointCount: 0
        )
        XCTAssertEqual(snapshot.confirmedActiveDuration, 1_200)
        var invalid = snapshot
        invalid.elapsedTime = .nan
        XCTAssertEqual(invalid.confirmedActiveDuration, 0)
    }

    @MainActor
    func testJournalRecoversCompletionBeforeHistoryFlushAndClearsOldActiveOnce() throws {
        let owner = UUID(), other = UUID()
        defer {
            PhoneWorkoutCompletionJournal.remove(userID: owner)
            for name in ["phoneActive", "phoneHistory"] {
                UserDefaults.standard.removeObject(forKey: AccountLocalStorage.key(name, userID: owner))
            }
        }
        var workout = treadmill()
        AccountLocalStorage.write(workout, name: "phoneActive", userID: owner)
        workout.end = start.addingTimeInterval(600)
        workout.accumulatedSeconds = 600
        workout.resumedAt = nil
        try PhoneWorkoutCompletionJournal.save(workout, userID: owner)
        XCTAssertNil(PhoneWorkoutCompletionJournal.read(userID: other))
        let store = IPhoneWorkoutStore()
        store.switchAccount(owner)
        XCTAssertNil(store.active)
        XCTAssertEqual(store.history.map(\.id), [workout.id])
        let reopened = IPhoneWorkoutStore()
        reopened.switchAccount(owner)
        XCTAssertNil(reopened.active)
        XCTAssertEqual(reopened.history.map(\.id), [workout.id])
        reopened.removeWorkoutFromHistory(matching: [workout.id])
        XCTAssertNil(PhoneWorkoutCompletionJournal.read(userID: owner))
        let afterDeletion = IPhoneWorkoutStore()
        afterDeletion.switchAccount(owner)
        // A durable completion must not reappear after its history entry is removed.
        XCTAssertTrue(afterDeletion.history.isEmpty)
        XCTAssertNil(afterDeletion.active)
    }

    func testFailedEncodingDoesNotReplacePreviousDurableCompletion() throws {
        let owner = UUID()
        defer { PhoneWorkoutCompletionJournal.remove(userID: owner) }
        var completed = treadmill()
        completed.end = start.addingTimeInterval(60)
        try PhoneWorkoutCompletionJournal.save(completed, userID: owner)
        var invalid = completed
        invalid.id = UUID()
        invalid.distanceMeters = .nan
        XCTAssertThrowsError(try PhoneWorkoutCompletionJournal.save(invalid, userID: owner))
        XCTAssertEqual(PhoneWorkoutCompletionJournal.read(userID: owner)?.id, completed.id)
    }

    func testInvalidElapsedTimeCannotReplaceDurablePhoneCompletion() throws {
        let owner = UUID()
        defer { PhoneWorkoutCompletionJournal.remove(userID: owner) }
        var original = treadmill()
        original.end = start.addingTimeInterval(60)
        original.accumulatedSeconds = 60
        original.resumedAt = nil
        try PhoneWorkoutCompletionJournal.save(original, userID: owner)
        var malformed = original
        malformed.id = UUID()
        malformed.end = start.addingTimeInterval(120)
        malformed.accumulatedSeconds = -10
        XCTAssertThrowsError(try PhoneWorkoutCompletionJournal.save(malformed, userID: owner))
        XCTAssertEqual(PhoneWorkoutCompletionJournal.read(userID: owner)?.id, original.id)
        malformed.accumulatedSeconds = .infinity
        XCTAssertThrowsError(try PhoneWorkoutCompletionJournal.save(malformed, userID: owner))
        XCTAssertEqual(PhoneWorkoutCompletionJournal.read(userID: owner)?.id, original.id)
    }

    @MainActor
    func testCompletionSummariesAreIsolatedAcrossAccountsLogoutAndDeletion() {
        let suite = "workout-completion-test-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = UUID(), second = UUID(), workoutID = UUID()
        let impact = WorkoutCompletionImpact(workoutID: workoutID, generatedAt: Date(), items: [])
        AccountLocalStorage.write([impact], name: "workoutCompletionImpacts", userID: first, defaults: defaults)
        let store = WorkoutCompletionCoordinator(defaults: defaults)
        XCTAssertTrue(store.impacts.isEmpty)
        store.switchAccount(first)
        XCTAssertNotNil(store.impact(for: workoutID))
        store.switchAccount(second)
        XCTAssertTrue(store.impacts.isEmpty)
        store.switchAccount(nil)
        XCTAssertTrue(store.impacts.isEmpty)
        store.switchAccount(first)
        XCTAssertNotNil(store.impact(for: workoutID))
        store.switchAccount(nil)
        defaults.set(true, forKey: AccountLocalStorage.key("deleted", userID: first))
        store.switchAccount(first)
        XCTAssertTrue(store.impacts.isEmpty)
    }
}
