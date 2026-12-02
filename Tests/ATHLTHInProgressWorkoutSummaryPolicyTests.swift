import XCTest
@testable import ATHLTH

final class ATHLTHInProgressWorkoutSummaryPolicyTests: XCTestCase {
    private typealias Policy = ATHLTHInProgressWorkoutSummaryPolicy
    private func at(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSinceReferenceDate: 1000 + seconds)
    }

    func testWatchTransitionUsesRecordedTimeNotPlanTargets() throws {
        let recorded = ATHLTHRecordedRunningStep(index: 0, title: "Run", phase: "free",
            activeSeconds: 2113, distanceMeters: 3940)
        let totals = try XCTUnwrap(Policy.confirmedRunningTotals(
            completed: [recorded], transitionIndices: [1],
            currentTransitionIndex: 1, currentTransitionSeconds: 180, confirmedElapsed: 2293))
        XCTAssertEqual(totals.activeSeconds, 2113)
        XCTAssertEqual(totals.transitionSeconds, 180)
        XCTAssertEqual(totals.totalSeconds, 2293)
        XCTAssertNil(Policy.confirmedRunningTotals(
            completed: [recorded], transitionIndices: [1],
            currentTransitionIndex: 1, currentTransitionSeconds: 180, confirmedElapsed: 2300))
    }

    func testRunningThenTransitionThenStrengthThenOpenTransition() throws {
        let segments: [Policy.Segment] = [
            .init(kind: .exercise, startedAt: at(0), endedAt: at(2113)),
            .init(kind: .betweenExercises, startedAt: at(2113), endedAt: at(2293)),
            .init(kind: .exercise, startedAt: at(2293), endedAt: at(2713)),
            .init(kind: .betweenExercises, startedAt: at(2713), endedAt: nil)
        ]
        let totals = try XCTUnwrap(Policy.totals(startedAt: at(0), segments: segments, asOf: at(2856)))
        XCTAssertEqual(totals.activeSeconds, 2533)
        XCTAssertEqual(totals.pauseSeconds, 323)
        XCTAssertEqual(totals.totalSeconds, 2856)
        let later = try XCTUnwrap(Policy.totals(startedAt: at(0), segments: segments, asOf: at(2866)))
        XCTAssertEqual(later.activeSeconds, totals.activeSeconds)
        XCTAssertEqual(later.transitionSeconds, totals.transitionSeconds + 10)
    }

    func testPauseInsideExerciseIsDistinctFromTransition() throws {
        let segments: [Policy.Segment] = [
            .init(kind: .exercise, startedAt: at(0), endedAt: at(60)),
            .init(kind: .exercisePause, startedAt: at(60), endedAt: at(70)),
            .init(kind: .exercise, startedAt: at(70), endedAt: at(100)),
            .init(kind: .betweenExercises, startedAt: at(100), endedAt: at(120))
        ]
        let totals = try XCTUnwrap(Policy.totals(startedAt: at(0), segments: segments, asOf: at(120)))
        XCTAssertEqual(totals.activeSeconds, 90)
        XCTAssertEqual(totals.exercisePauseSeconds, 10)
        XCTAssertEqual(totals.transitionSeconds, 20)
        XCTAssertEqual(totals.totalSeconds, 120)
        XCTAssertNil(Policy.totals(startedAt: at(0), segments: segments, asOf: at(121)))
    }

    func testMissingOrOverlappingEvidenceIsRejected() {
        for secondStart in [at(59), at(61)] {
            XCTAssertNil(Policy.totals(startedAt: at(0), segments: [
                .init(kind: .exercise, startedAt: at(0), endedAt: at(60)),
                .init(kind: .betweenExercises, startedAt: secondStart, endedAt: nil)
            ], asOf: at(90)))
        }
        XCTAssertNil(Policy.totals(startedAt: at(0), segments: [
            .init(kind: .exercise, startedAt: at(0), endedAt: nil),
            .init(kind: .betweenExercises, startedAt: at(60), endedAt: nil)
        ], asOf: at(90)))
        XCTAssertNil(Policy.totals(startedAt: at(0), segments: [
            .init(kind: .exercise, startedAt: at(0), endedAt: at(100))
        ], asOf: at(90)))
    }
}
