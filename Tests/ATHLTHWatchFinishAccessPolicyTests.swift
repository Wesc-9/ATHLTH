import XCTest
@testable import ATHLTH

final class ATHLTHWatchFinishAccessPolicyTests: XCTestCase {
    private func eligible(
        progress: Double? = 97,
        remaining: Double? = 70,
        finishDistance: Double? = 34,
        recordedRoute: Double? = 4_600,
        expectedRoute: Double? = 5_000,
        accuracy: Double? = 8,
        age: Double? = 2,
        elapsed: Double = 1_800,
        warmup: Bool = false,
        awaitingMain: Bool = false
    ) -> Bool {
        ATHLTHWatchFinishAccessPolicy.shouldShowRouteFinish(
            routeProgressPercent: progress,
            routeRemainingMeters: remaining,
            recordedRouteMeters: recordedRoute,
            expectedRouteMeters: expectedRoute,
            metersFromFinish: finishDistance,
            gpsHorizontalAccuracy: accuracy,
            gpsAgeSeconds: age,
            workoutElapsedSeconds: elapsed,
            inWarmup: warmup,
            awaitingMainStart: awaitingMain
        )
    }

    func testVisibleOnlyAtVerifiedFinish() {
        XCTAssertTrue(eligible())
        XCTAssertFalse(eligible(progress: 5, remaining: 50,
                                finishDistance: 20)) // Loop starts beside the finish.
        XCTAssertFalse(eligible(progress: 70))
        XCTAssertFalse(eligible(remaining: 240))
        XCTAssertFalse(eligible(finishDistance: 185))
        XCTAssertFalse(eligible(recordedRoute: 500)) // Start/finish overlap.
        XCTAssertFalse(eligible(recordedRoute: nil))
        XCTAssertFalse(eligible(expectedRoute: nil))
    }

    func testGpsMustBeAccurateAndCurrent() {
        XCTAssertFalse(eligible(accuracy: 65))
        XCTAssertFalse(eligible(age: 21))
        XCTAssertFalse(eligible(accuracy: nil))
        XCTAssertFalse(eligible(finishDistance: nil))
        XCTAssertFalse(eligible(progress: nil))
    }

    func testWarmupOrShortStartNeverShowsFinishButton() {
        XCTAssertFalse(eligible(warmup: true))
        XCTAssertFalse(eligible(awaitingMain: true))
        XCTAssertFalse(eligible(elapsed: 30))
        XCTAssertFalse(eligible(progress: 100, remaining: 0,
                                finishDistance: 0, elapsed: 0))
    }

    func testNoInvalidSensorInputCountsAsFinish() {
        XCTAssertFalse(eligible(progress: .nan))
        XCTAssertFalse(eligible(remaining: -.infinity))
        XCTAssertFalse(eligible(finishDistance: .infinity))
    }

    func testAWorkoutEndedOnIPhoneEndsAtThatTimeOnTheWatch() {
        let start = Date(timeIntervalSince1970: 1_798_728_960), end = start.addingTimeInterval(86 * 60)
        typealias Policy = ATHLTHWatchLateFinishPolicy
        // Six hours later the Watch hears about it.
        XCTAssertEqual(Policy.trimmedEnd(requested: end, startedAt: start, now: end.addingTimeInterval(6 * 3_600)), end)
        // Right away, or without a usable time, it ends as before.
        XCTAssertNil(Policy.trimmedEnd(requested: end, startedAt: start, now: end.addingTimeInterval(4)))
        XCTAssertNil(Policy.trimmedEnd(requested: nil, startedAt: start, now: end))
        XCTAssertNil(Policy.trimmedEnd(requested: start.addingTimeInterval(-60), startedAt: start, now: end))
        XCTAssertNil(Policy.trimmedEnd(requested: end, startedAt: nil, now: end.addingTimeInterval(6 * 3_600)))
    }

    func testIPhoneRemindsTheWatchUntilItsRecordingArrives() {
        let end = Date(timeIntervalSince1970: 1_798_734_120)
        typealias Policy = ATHLTHWatchLateFinishPolicy
        XCTAssertTrue(Policy.awaitsWatch(endedAt: end, hasHealthWorkout: false, now: end.addingTimeInterval(6 * 3_600)))
        XCTAssertFalse(Policy.awaitsWatch(endedAt: end, hasHealthWorkout: true, now: end.addingTimeInterval(60)))
        XCTAssertFalse(Policy.awaitsWatch(endedAt: end, hasHealthWorkout: false, now: end.addingTimeInterval(25 * 3_600)))
        XCTAssertFalse(Policy.awaitsWatch(endedAt: nil, hasHealthWorkout: false, now: end))
        // A saved workout is not stretched by a Watch that was left running.
        XCTAssertTrue(Policy.ranOn(resultEnd: end.addingTimeInterval(6 * 3_600), savedEnd: end))
        XCTAssertFalse(Policy.ranOn(resultEnd: end.addingTimeInterval(20), savedEnd: end))
        XCTAssertFalse(Policy.ranOn(resultEnd: end, savedEnd: nil))
    }
}
