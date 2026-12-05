import Foundation
import HealthKit
import XCTest
@testable import ATHLTH

final class InsightsSessionBaselinesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_900_000_000)

    private func summary(
        _ activity: HKWorkoutActivityType,
        daysAgo: TimeInterval,
        minutes: TimeInterval
    ) -> WorkoutSummary {
        let start = now.addingTimeInterval(-daysAgo * 86_400)
        let duration = minutes * 60
        let workout = HKWorkout(
            activityType: activity,
            start: start,
            end: start.addingTimeInterval(duration),
            duration: duration,
            totalEnergyBurned: nil,
            totalDistance: nil,
            metadata: nil
        )
        return WorkoutSummary(workout: workout)
    }

    func testHomeInsightsAndPersonalizedHistoryShareCompletedWorkoutEligibility() {
        let run = summary(.running, daysAgo: 1, minutes: 30)
        let strength = summary(.traditionalStrengthTraining, daysAgo: 2, minutes: 60)
        // Starts before now but has not ended yet.
        let unfinished = summary(.running, daysAgo: 1.0 / 1440, minutes: 90)
        let history = [run, run, strength, unfinished]
        let baseline = InsightsSessionBaselines.calculate(workouts: history, at: now)
        XCTAssertEqual(baseline.allSessionMinutes ?? 0, 45, accuracy: 0.001)
        XCTAssertEqual(baseline.runningWeeklySessions ?? 0, 0.25, accuracy: 0.001)
        let home = HomeDailyRecommendationPolicy.TrainingHistory.from(workouts: history, now: now)
        XCTAssertEqual(home.sessionsLast28Days, 2)
        XCTAssertEqual(home.runsLast28Days, 1)
        XCTAssertEqual(home.averageRecentRunMinutes, 30)
        let personalized = HomeTrainingPatternAdvisor.snapshot(
            workouts: history, strengthHistory: [], phoneHistory: [], now: now)
        XCTAssertEqual(personalized.events.count, 2)
        XCTAssertEqual(personalized.pattern(.running)?.count42Days, 1)
    }

    func testCalculatesRunningAndAllWorkoutsInOnePass() {
        let workouts = [
            summary(.running, daysAgo: 1, minutes: 30),
            summary(.running, daysAgo: 2, minutes: 60),
            summary(.traditionalStrengthTraining, daysAgo: 3, minutes: 90),
            summary(.running, daysAgo: 40, minutes: 300)
        ]

        let result = InsightsSessionBaselines.calculate(
            workouts: workouts,
            at: now
        )

        XCTAssertEqual(result.allSessionMinutes ?? 0, 60, accuracy: 0.001)
        XCTAssertEqual(result.runningSessionMinutes ?? 0, 45, accuracy: 0.001)
    }

    func testEmptyAndOldHistoryDoNotInventWorkoutAverages() {
        let old = summary(.running, daysAgo: 40, minutes: 80)
        let empty = InsightsSessionBaselines.calculate(workouts: [], at: now)
        let expired = InsightsSessionBaselines.calculate(
            workouts: [old], at: now
        )

        XCTAssertNil(empty.allSessionMinutes)
        XCTAssertNil(empty.runningSessionMinutes)
        XCTAssertNil(expired.allSessionMinutes)
        XCTAssertNil(expired.runningSessionMinutes)
    }

    func testRunningStrengthAndWalkingHaveSeparateWeeklyAverages() {
        let workouts = [
            summary(.running, daysAgo: 1, minutes: 50),
            summary(.traditionalStrengthTraining, daysAgo: 2, minutes: 45),
            summary(.functionalStrengthTraining, daysAgo: 3, minutes: 35),
            summary(.walking, daysAgo: 4, minutes: 40)
        ]
        let result = InsightsSessionBaselines.calculate(
            workouts: workouts, at: now
        )
        XCTAssertEqual(result.runningWeeklyMinutes ?? 0, 12.5, accuracy: 0.001)
        XCTAssertEqual(result.strengthWeeklyMinutes ?? 0, 20, accuracy: 0.001)
        XCTAssertEqual(result.walkingWeeklyMinutes ?? 0, 10, accuracy: 0.001)
        XCTAssertEqual(result.strengthWeeklySessions ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(result.allWeeklyMinutes ?? 0, 42.5, accuracy: 0.001)
    }

    func testMissingActivityHistoryIsNotReplacedWithInventedBaseline() {
        let onlyWalking = summary(.walking, daysAgo: 1, minutes: 40)
        let result = InsightsSessionBaselines.calculate(
            workouts: [onlyWalking], at: now
        )
        XCTAssertNil(result.runningWeeklyMinutes)
        XCTAssertNil(result.strengthWeeklyMinutes)
        XCTAssertEqual(result.walkingWeeklyMinutes ?? 0, 10, accuracy: 0.001)
    }

    func testNonRunningWorkoutDoesNotBecomeRunningBaseline() {
        let strength = summary(
            .functionalStrengthTraining, daysAgo: 2, minutes: 50
        )

        let result = InsightsSessionBaselines.calculate(
            workouts: [strength],
            at: now
        )

        XCTAssertEqual(result.allSessionMinutes ?? 0, 50, accuracy: 0.001)
        XCTAssertNil(result.runningSessionMinutes)
    }
}
