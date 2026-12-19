import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHTrainingProfileIntegrationTests: XCTestCase {
    func testProfileDailyCheckInReusesExistingStoredValues() throws {
        let suite = "athlth.profile-checkin-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let insightsStore = RecoverySorenessStore(defaults: defaults)
        let profileStore = RecoverySorenessStore(defaults: defaults)
        XCTAssertFalse(profileStore.hasTodayCheckIn)

        insightsStore.setEnergy(4)
        insightsStore.setStress(2)
        profileStore.reloadFromStorage()

        XCTAssertTrue(profileStore.hasTodayCheckIn)
        XCTAssertEqual(profileStore.todayEnergy, 4)
        XCTAssertEqual(profileStore.todayStress, 2)

        profileStore.setMotivation(5)
        insightsStore.reloadFromStorage()
        XCTAssertEqual(insightsStore.todayMotivation, 5)
        XCTAssertEqual(insightsStore.todayEnergy, 4)
    }

    func testTrainingDistributionUsesRecentDurationAndDeduplicates() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func strength(_ started: Date) -> WorkoutSummary {
            WorkoutSummary(localStrengthWorkout: StrengthWorkoutLog(
                id: UUID(), plannedSessionID: nil, watchSessionID: nil,
                captureDevice: .iPhone, trackingMode: .simple, title: "Strength",
                startedAt: started, endedAt: started.addingTimeInterval(1800),
                exercises: [],
                healthMetrics: LinkedHealthWorkoutMetrics(healthKitWorkoutUUID: nil,
                    duration: 1800, activeCalories: nil, averageHeartRate: nil, maxHeartRate: nil)
            ))
        }
        let recent = strength(now.addingTimeInterval(-3600))
        let old = strength(now.addingTimeInterval(-35 * 86400))
        let snapshot = ATHLTHDigitalTrainingProfile.build(workouts: [recent, recent, old], strength: [], recoveryScore: nil, now: now)
        XCTAssertEqual(snapshot.activityShares.first(where: { $0.category == .strength })?.seconds, 1800)
        XCTAssertEqual(snapshot.activityShares.first(where: { $0.category == .strength })?.fraction, 1)
        XCTAssertEqual(snapshot.activityShares.first(where: { $0.category == .running })?.fraction, 0)
        XCTAssertTrue(ATHLTHDigitalTrainingProfile.activityShares([]).isEmpty)
    }

    func testTrainingProfileBodyMeasurementsRemainSingleSharedSource() {
        var profile = ATHLTHTrainingProfile()
        let initial = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(profile.record(metric: .weight, value: 78.5, at: initial))
        XCTAssertTrue(profile.record(metric: .waist, value: 84.0, at: initial))
        XCTAssertEqual(profile.readings(for: .weight).count, 1)
        XCTAssertEqual(profile.readings(for: .waist).count, 1)
        XCTAssertEqual(profile.latest(.weight)?.value, 78.5)
    }

    @MainActor
    func testGoalsKeepExistingPrimaryAndStatusSemantics() {
        let store = GoalStore()
        let first = ATHLTHGoal(title: "Run 10 km", category: .endurance,
                               isPrimary: true, dataSource: .manual)
        let second = ATHLTHGoal(title: "Build strength", category: .strength,
                                dataSource: .manual)
        store.add(first)
        store.add(second)
        XCTAssertEqual(store.primaryGoal?.id, first.id)
        store.setStatus(.paused, for: first.id)
        XCTAssertEqual(store.primaryGoal?.id, second.id)
        XCTAssertEqual(store.goals.filter { $0.status == .active }.count, 1)
    }
}
