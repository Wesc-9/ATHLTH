import Foundation
import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHStartupAccountRecoveryTests: XCTestCase {
    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let name = "ATHLTH.StartupRecovery.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    private func cacheVerifiedAccount(_ defaults: UserDefaults) throws -> UUID {
        var profile = AppSessionStore(defaults: defaults).profile
        let owner = UUID()
        profile.userID = owner
        profile.username = "startup-fixture"
        profile.displayName = "Startup fixture"
        defaults.set(try JSONEncoder().encode(profile), forKey: "session.verifiedOfflineProfile.v1")
        defaults.set(true, forKey: "session.signedIn")
        defaults.set(true, forKey: "session.onboardingCompleted")
        return owner
    }

    func testColdOfflineLaunchRestoresVerifiedOwnerWithoutNetwork() throws {
        try withDefaults { defaults in
            let owner = try cacheVerifiedAccount(defaults)
            let first = AppSessionStore(defaults: defaults)
            XCTAssertTrue(first.signedIn)
            XCTAssertTrue(first.onboardingCompleted)
            XCTAssertEqual(first.profile.userID, owner)
            XCTAssertTrue(first.restoreOfflineAccount(persistedAuthUserID: nil))
            let plan = try XCTUnwrap(first.createTrainingPlan(
                title: "Startup fixture", summary: "", weekCount: 1, startDate: .now
            ))
            XCTAssertTrue(first.checkpointTrainingContent())

            let second = AppSessionStore(defaults: defaults)
            XCTAssertTrue(second.restoreOfflineAccount(persistedAuthUserID: owner))
            XCTAssertEqual(second.profile.userID, owner)
            XCTAssertNotNil(second.trainingPlan(withID: plan.id))
        }
    }

    func testMismatchedKeychainOwnerNeverContinuesPreviousAccount() throws {
        try withDefaults { defaults in
            let owner = try cacheVerifiedAccount(defaults)
            let store = AppSessionStore(defaults: defaults)
            XCTAssertEqual(store.profile.userID, owner)
            XCTAssertFalse(store.restoreOfflineAccount(persistedAuthUserID: UUID()))
            XCTAssertFalse(store.signedIn)
            XCTAssertNil(store.activePlan)
        }
    }

    func testUnverifiedLegacySignInRequiresVerifiedIdentity() throws {
        try withDefaults { defaults in
            defaults.set(true, forKey: "session.signedIn")
            let store = AppSessionStore(defaults: defaults)
            XCTAssertFalse(store.restoreOfflineAccount(persistedAuthUserID: nil))
            let owner = UUID()
            XCTAssertTrue(store.restoreOfflineAccount(persistedAuthUserID: owner))
            XCTAssertEqual(store.profile.userID, owner)
        }
    }

    func testCorruptTrainingSnapshotIsProtectedOnColdLaunch() throws {
        try withDefaults { defaults in
            let owner = try cacheVerifiedAccount(defaults)
            let key = AccountLocalStorage.key("training", userID: owner)
            let original = Data("invalid-training-snapshot".utf8)
            defaults.set(original, forKey: key)
            let store = AppSessionStore(defaults: defaults)
            XCTAssertTrue(store.restoreOfflineAccount(persistedAuthUserID: owner))
            XCTAssertTrue(store.trainingStorageRequiresRecovery)
            XCTAssertNotNil(store.trainingStorageError)
            _ = store.checkpointTrainingContent()
            XCTAssertEqual(defaults.data(forKey: key), original)
        }
    }

    // The AccountTrainingContent schema on the frozen 3.1.4 SHA
    // 80e928c65ff37b50877e2ec79110d39f07b86f3d matches this schema.
    // Seed its persisted wire format directly, not via the 3.1.5 save path.
    func testBuild154TrainingSnapshotPreservesStandaloneWorkoutAcrossLaunches() throws {
        try withDefaults { defaults in
            let owner = try cacheVerifiedAccount(defaults)
            let workout = PlannedSession(
                id: UUID(), title: "Build 154 interval", kind: .running,
                scheduledStart: .now, durationMinutes: 42,
                targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                routeID: nil, exercises: [], notes: "Upgrade fixture"
            )
            let key = AccountLocalStorage.key("training", userID: owner)
            // Omit newer optional fields to exercise older snapshots too.
            let raw: [String: Any] = [
                "scheduledPlans": [],
                "planTemplates": [],
                "savedWorkoutTemplates": [],
                "standalonePlannedSessions": [
                    try JSONSerialization.jsonObject(with: JSONEncoder().encode(workout))
                ],
                "manuallyCompletedPlanSessions": [],
                "savedRoutes": []
            ]
            let bytes = try JSONSerialization.data(withJSONObject: raw)
            defaults.set(bytes, forKey: key)

            for _ in 0..<3 {
                let restored = AppSessionStore(defaults: defaults)
                XCTAssertTrue(restored.restoreOfflineAccount(persistedAuthUserID: owner))
                XCTAssertFalse(restored.trainingStorageRequiresRecovery)
                XCTAssertEqual(restored.standalonePlannedSessions.map(\.id), [workout.id])
                XCTAssertEqual(restored.standalonePlannedSessions.first?.durationMinutes, 42)
                XCTAssertEqual(restored.standalonePlannedSessions.first?.notes, "Upgrade fixture")
                XCTAssertTrue(restored.checkpointTrainingContent())
            }
        }
    }

    func testColdOfflineRestoreRetainsPausedManualWorkoutAndBlocksSecondRecorder() throws {
        try withDefaults { defaults in
            defer { ATHLTHManualTimedCapture.switchAccount(nil, defaults: defaults) }
            let owner = try cacheVerifiedAccount(defaults)
            let first = AppSessionStore(defaults: defaults)
            XCTAssertTrue(first.restoreOfflineAccount(persistedAuthUserID: owner))
            let config = CustomQuickWorkoutConfiguration(
                activity: .cycling, method: .intervals,
                durationMinutes: 30, workSeconds: 95, restSeconds: 35, rounds: 12
            )
            let started = try ATHLTHManualTimedCapture.beginOrResume(
                configuration: config, userID: owner, defaults: defaults
            )
            XCTAssertTrue(ATHLTHManualTimedCapture.update(
                id: started.id, userID: owner, accumulatedSeconds: 205,
                resumedAt: nil, approvedTimeLimit: 18_000, defaults: defaults
            ))
            XCTAssertTrue(first.checkpointTrainingContent())
            ATHLTHManualTimedCapture.switchAccount(nil, defaults: defaults)

            let second = AppSessionStore(defaults: defaults)
            XCTAssertTrue(second.restoreOfflineAccount(persistedAuthUserID: nil))
            XCTAssertTrue(ATHLTHManualTimedCapture.hasActiveCapture)
            let recovered = try XCTUnwrap(
                ATHLTHManualTimedCapture.switchAccount(owner, defaults: defaults)
            )
            XCTAssertEqual(recovered.id, started.id)
            XCTAssertEqual(recovered.accumulatedSeconds, 205)
            XCTAssertNil(recovered.resumedAt)
            XCTAssertEqual(recovered.recoveryConfiguration.rounds, 12)
            XCTAssertEqual(recovered.recoveryConfiguration.workSeconds, 95)
            XCTAssertEqual(recovered.recoveryConfiguration.restSeconds, 35)
            XCTAssertFalse(ATHLTHWorkoutRecordingArbiter.mayStartStrength())
            XCTAssertFalse(ATHLTHWorkoutRecordingArbiter.mayStartRunning())
            XCTAssertTrue(ATHLTHManualTimedCapture.discard(
                id: started.id, userID: owner, defaults: defaults
            ))
        }
    }


    func testLargeExistingTrainingSnapshotLoadsAndProjectsBoundedCalendar() throws {
        try withDefaults { defaults in
            let owner = try cacheVerifiedAccount(defaults)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
            let now = try XCTUnwrap(calendar.date(from: DateComponents(
                year: 2026, month: 12, day: 7, hour: 12
            )))
            let sessions: [PlannedSession] = try (-1500..<14).map { offset in
                let date = try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: now))
                return PlannedSession(
                    id: UUID(), title: "Fixture \(offset)", kind: .running,
                    scheduledStart: date, durationMinutes: 30,
                    targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                    routeID: nil, exercises: [], notes: nil
                )
            }
            let snapshot = AccountTrainingContent(
                activePlan: nil, scheduledPlans: [], planTemplates: [],
                savedWorkoutTemplates: [], standalonePlannedSessions: sessions,
                manuallyCompletedPlanSessions: [], savedRoutes: [], onboardingProfile: nil
            )
            defaults.set(
                try JSONEncoder().encode(snapshot),
                forKey: AccountLocalStorage.key("training", userID: owner)
            )
            let restored = AppSessionStore(defaults: defaults)
            XCTAssertTrue(restored.restoreOfflineAccount(persistedAuthUserID: owner))
            XCTAssertFalse(restored.trainingStorageRequiresRecovery)
            XCTAssertEqual(restored.standalonePlannedSessions.count, 1514)
            let window = ATHLTHStudioSchedule.studioHomeWindows(
                plans: restored.trainingPlans,
                standalone: restored.standalonePlannedSessions,
                selectedWeekDate: now, upcomingFrom: now, calendar: calendar
            )
            XCTAssertEqual(window.week.count, 7)
            XCTAssertEqual(window.upcoming.count, 14)
            XCTAssertEqual(Set(window.upcoming.map(\.workout.id)), Set(sessions.suffix(14).map(\.id)))
        }
    }

}
