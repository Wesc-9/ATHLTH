import Foundation
import HealthKit
import SwiftUI
import XCTest
@testable import ATHLTH

final class ATHLTHInsightsPremiumTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_900_000_000)

    private func workout(daysAgo: Int, durationMinutes: Int) -> WorkoutSummary {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: now)
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: startOfToday)!
        let start = day.addingTimeInterval(12 * 3600)
        let duration = TimeInterval(durationMinutes * 60)
        return WorkoutSummary(workout: HKWorkout(
            activityType: .running,
            start: start,
            end: start.addingTimeInterval(duration),
            duration: duration,
            totalEnergyBurned: nil,
            totalDistance: nil,
            metadata: nil
        ))
    }

    func testInsightsUsesOneCoverBaselineWithRoomForAccessibilityText() {
        XCTAssertEqual(ATHLTHInsightsCoverLayout.contentTopInset(accessibilitySize: false), -26)
        XCTAssertEqual(ATHLTHInsightsCoverLayout.contentTopInset(accessibilitySize: true), -16)
    }

    func testTrainingMixDeduplicatesAndKeepsSportsDistinctFromRunning() {
        let calendar = Calendar.current
        let anchor = calendar.startOfDay(for: now).addingTimeInterval(23 * 3600)
        let run = workout(daysAgo: 2, durationMinutes: 30)
        var sport = workout(daysAgo: 3, durationMinutes: 60)
        sport.isSports = true
        let older = workout(daysAgo: 15, durationMinutes: 30)
        let historical = workout(daysAgo: 40, durationMinutes: 90)
        let future = workout(daysAgo: -1, durationMinutes: 30)
        let result = ATHLTHInsightsRecordedSummary.calculate(
            [run, run, sport, older, historical, future], now: anchor, calendar: calendar
        )
        XCTAssertEqual(result.recentSessions, 2)
        XCTAssertEqual(result.recentActiveDays, 2)
        XCTAssertEqual(result.recentSeconds, 90 * 60)
        XCTAssertEqual(result.totalSeconds, 120 * 60)
        XCTAssertEqual(result.entries.first { $0.category == .running }?.sessions, 2)
        XCTAssertEqual(result.entries.first { $0.category == .sports }?.seconds, 60 * 60)
        XCTAssertEqual(result.weeklyRatio ?? -1, 3, accuracy: 0.001)
        XCTAssertEqual(result.longestWorkout?.id, historical.id)
    }

    func testEmptyTrainingHistoryHasNoInventedComparison() {
        let result = ATHLTHInsightsRecordedSummary.calculate([], now: now, calendar: .current)
        XCTAssertFalse(result.hasRecordedHistory)
        XCTAssertTrue(result.entries.isEmpty)
        XCTAssertNil(result.weeklyRatio)
        XCTAssertNil(result.longestRun)
        XCTAssertNil(result.longestWorkout)
    }

    private func week(_ index: Int, minutes: Double) -> ATHLTHTrainingWeekReview.Week {
        let start = now.addingTimeInterval(Double(index - 12) * 7 * 86_400)
        return .init(start: start, end: start.addingTimeInterval(7 * 86_400), workouts: minutes > 0 ? 1 : 0,
                     activeDays: minutes > 0 ? 1 : 0, seconds: minutes * 60, activities: [:])
    }

    func testLoadComparesTheLastSevenDaysWithTheAthletesOwnNormal() throws {
        let weeks = (0..<12).map { week($0, minutes: $0 >= 8 ? 100 : 0) }
        let review = ATHLTHTrainingWeekReview.Snapshot(
            weeks: weeks, current: week(12, minutes: 30), recordedWorkoutCount: 5)
        let summary = try XCTUnwrap(ATHLTHInsightsLoadSummary.make(review: review, recentSeconds: 160 * 60))
        // Weeks before the first workout are not counted as rest.
        XCTAssertEqual(summary.normalSeconds, 100 * 60)
        XCTAssertEqual(summary.status, .muchHigher)
        XCTAssertEqual(summary.bars.count, 8)
        XCTAssertEqual(summary.bars.last?.isCurrentWeek, true)
    }

    func testLoadDoesNotInventANormalFromSparseHistory() throws {
        let weeks = (0..<12).map { week($0, minutes: $0 >= 10 ? 60 : 0) }
        let review = ATHLTHTrainingWeekReview.Snapshot(
            weeks: weeks, current: week(12, minutes: 0), recordedWorkoutCount: 2)
        let summary = try XCTUnwrap(ATHLTHInsightsLoadSummary.make(review: review, recentSeconds: 60 * 60))
        XCTAssertNil(summary.normalSeconds)
        XCTAssertEqual(summary.status, .learning)
        XCTAssertNil(ATHLTHInsightsLoadSummary.make(review: nil, recentSeconds: 0))
    }

    @MainActor
    func testMissingNightsAreNotCountedAsZeroSleep() {
        let days = (0..<28).map { index in
            RecoveryTrendDay(date: now.addingTimeInterval(Double(index) * 86_400),
                             sleepDuration: index == 27 ? nil : (index < 21 ? 8 : 7) * 3_600,
                             hrvMilliseconds: nil, restingHeartRate: nil, respiratoryRate: nil, trainingMinutes: 0)
        }
        let sleep = ATHLTHInsightsRecoveryCard.Reading.make(.sleep, days: days)
        XCTAssertEqual(sleep.week.count, 7)
        XCTAssertEqual(sleep.average, 7 * 3_600)
        XCTAssertEqual(sleep.normal, 8 * 3_600)
        XCTAssertNil(ATHLTHInsightsRecoveryCard.Reading.make(.hrv, days: days).average)
    }

    func testReadyGroupsExcludeRestingMuscles() {
        let tired = MuscleRecoveryStatus(muscleGroup: "Chest", lastTrainedAt: Date(), completedSets: 12,
                                         estimatedRecoveryHours: 48, soreness: .high)
        let ready = ATHLTHMuscleRecoveryPresentation.readyGroups([tired])
        if !ATHLTHMuscleRecoveryPresentation.isReady(tired) {
            XCTAssertFalse(ready.contains("Chest"))
            XCTAssertEqual(ATHLTHMuscleRecoveryPresentation.restingGroups([tired]).map(\.muscleGroup), ["Chest"])
        }
        XCTAssertLessThanOrEqual(ready.count, 3)
    }
}
