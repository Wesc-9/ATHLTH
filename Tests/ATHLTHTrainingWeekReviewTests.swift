import Foundation
import HealthKit
import XCTest
@testable import ATHLTH

final class ATHLTHTrainingWeekReviewTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo")!
        return calendar
    }
    private func date(_ year: Int = 2026, _ month: Int = 12, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }
    private func run(_ when: Date, minutes: Double = 30) -> WorkoutSummary {
        WorkoutSummary(workout: HKWorkout(activityType: .running, start: when,
            end: when.addingTimeInterval(minutes * 60), duration: minutes * 60,
            totalEnergyBurned: nil, totalDistance: nil, metadata: nil))
    }
    func testWeeksExcludeCurrentPartialWeekFromComparisonAndDeduplicate() throws {
        let previous = run(date(2026, 12, 6))
        let last = run(date(2026, 12, 7), minutes: 60)
        let current = run(date(2026, 12, 14))
        let future = run(date(2026, 12, 20))
        let review = try XCTUnwrap(ATHLTHTrainingWeekReview.calculate([previous, last, last, current, future],
            now: date(2026, 12, 18), calendar: calendar))
        XCTAssertEqual(review.weeks.count, 12)
        XCTAssertEqual(review.lastCompleted?.workouts, 1)
        XCTAssertEqual(review.lastCompleted?.seconds, 3600)
        XCTAssertEqual(review.changePercent, 100)
        XCTAssertEqual(review.current.workouts, 1)
        XCTAssertEqual(review.recordedWorkoutCount, 3)
        XCTAssertEqual(review.weeksWithActivity, 2)
        XCTAssertEqual(review.current.dominantActivity, .running)
    }
    func testRestDaysAndMissingBaseline() throws {
        let workouts = (0..<10).map { run(date(2026, 12, 9).addingTimeInterval(Double($0) * 1800), minutes: 15) }
        let review = try XCTUnwrap(ATHLTHTrainingWeekReview.calculate(workouts,
            now: date(2026, 12, 18), calendar: calendar))
        XCTAssertNil(review.changePercent)
        XCTAssertEqual(review.lastCompleted?.activeDays, 1)
        XCTAssertEqual(review.weeksWithActivity, 1)
        XCTAssertEqual(review.largestMilestone, 10)
        XCTAssertEqual(review.nextMilestone, 25)
    }
    func testDSTUsesCalendarWeeks() throws {
        let review = try XCTUnwrap(ATHLTHTrainingWeekReview.calculate([], now: date(2026, 3, 30), calendar: calendar))
        let week = try XCTUnwrap(review.lastCompleted)
        XCTAssertEqual(calendar.component(.weekday, from: week.start), 2)
        XCTAssertEqual(calendar.component(.weekday, from: week.end), 2)
        XCTAssertEqual(week.end.timeIntervalSince(week.start), 167 * 3600)
        XCTAssertNil(review.changePercent)
    }
}
