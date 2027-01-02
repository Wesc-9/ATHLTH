import XCTest
@testable import ATHLTH

final class ATHLTHCompetitionTimeEstimateTests: XCTestCase {
    func testTimeLimitIsExactForEveryAttempt() {
        var draft = ATHLTHCompetitionMeasureDraft(activity: .running, measure: .distanceInTime)
        draft.durationSeconds = 1_800
        draft.attempts = 2
        XCTAssertEqual(ATHLTHCompetitionTimeEstimate.value(for: draft),
                       .init(seconds: 3_600, exact: true))
    }

    func testDistanceAndLiftsAreEstimates() {
        var run = ATHLTHCompetitionMeasureDraft(activity: .running, measure: .fastestDistance)
        run.distanceMeters = 5_000
        run.attempts = 1
        XCTAssertEqual(ATHLTHCompetitionTimeEstimate.value(for: run),
                       .init(seconds: 1_800, exact: false))
        var lift = ATHLTHCompetitionMeasureDraft(activity: .strength, measure: .heaviest)
        lift.attempts = 1
        XCTAssertEqual(ATHLTHCompetitionTimeEstimate.value(for: lift).minutes, 5)
    }

    func testRouteTimeFollowsWalkOrRun() {
        XCTAssertEqual(ATHLTHCompetitionTimeEstimate.route(kilometers: 5, walking: false),
                       .init(seconds: 1_800, exact: false))
        XCTAssertEqual(ATHLTHCompetitionTimeEstimate.route(kilometers: 5, walking: true),
                       .init(seconds: 3_600, exact: false))
        XCTAssertNil(ATHLTHCompetitionTimeEstimate.route(kilometers: 0, walking: false))
    }

    func testLibraryTargets() {
        XCTAssertEqual(ATHLTHCompetitionTimeEstimate.value(metric: "duration", targetValue: 90, walking: false),
                       .init(seconds: 90, exact: true))
        XCTAssertEqual(ATHLTHCompetitionTimeEstimate.value(metric: "repetitions", targetValue: nil, walking: false)?.minutes, 3)
        XCTAssertNil(ATHLTHCompetitionTimeEstimate.value(metric: "distance", targetValue: nil, walking: false))
    }
}
