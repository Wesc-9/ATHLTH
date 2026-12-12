import CoreLocation
import XCTest
@testable import ATHLTH

final class IPhoneWorkoutLiveRouteMetricsTests: XCTestCase {
    @MainActor
    func testBuildsKilometerSplitsFromRecordedGPSPoints() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let points = makePoints(
            count: 22,
            start: start,
            secondsBetween: 30,
            metersBetween: 100,
            altitudeStep: 0
        )

        let workout = PhoneWorkout(
            walking: false,
            start: start,
            resumedAt: nil,
            lastCheckpoint: start,
            points: points
        )

        let metrics =
            IPhoneWorkoutLiveRouteMetrics.calculate(
                workout: workout,
                splitMeters: 1_000
            )

        XCTAssertGreaterThanOrEqual(
            metrics.splits.count,
            2
        )
        XCTAssertEqual(
            metrics.splits[0].seconds,
            300,
            accuracy: 8
        )
        XCTAssertEqual(
            metrics.splits[1].seconds,
            300,
            accuracy: 8
        )
    }

    @MainActor
    func testPauseGapDoesNotBecomeSplitDistance() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let points = makePoints(
            count: 12,
            start: start,
            secondsBetween: 30,
            metersBetween: 100,
            altitudeStep: 0
        )

        let workout = PhoneWorkout(
            walking: false,
            start: start,
            resumedAt: nil,
            lastCheckpoint: start,
            pauses: [
                PhoneWorkoutPauseInterval(
                    startedAt:
                        start.addingTimeInterval(145),
                    endedAt:
                        start.addingTimeInterval(185)
                )
            ],
            points: points
        )

        let metrics =
            IPhoneWorkoutLiveRouteMetrics.calculate(
                workout: workout,
                splitMeters: 1_000
            )

        XCTAssertTrue(metrics.splits.isEmpty)
    }

    @MainActor
    func testElevationGainIsDerivedWithoutUsingRawNoiseDirectly() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let points = makePoints(
            count: 18,
            start: start,
            secondsBetween: 20,
            metersBetween: 70,
            altitudeStep: 2
        )

        let workout = PhoneWorkout(
            walking: false,
            start: start,
            resumedAt: nil,
            lastCheckpoint: start,
            points: points
        )

        let metrics =
            IPhoneWorkoutLiveRouteMetrics.calculate(
                workout: workout,
                splitMeters: 1_000
            )

        XCTAssertGreaterThan(
            metrics.elevationGainMeters,
            5
        )
    }

    @MainActor
    func testDisplaySamplingKeepsEndpointsAndEnforcesBudget() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let points = makePoints(count: 601, start: start, secondsBetween: 1,
                                metersBetween: 1, altitudeStep: 0)
        let projection = ATHLTHLiveRouteDisplayProjection()
        let result = projection.recorded(points)
        XCTAssertEqual(result.count, 600)
        XCTAssertEqual(result.first?.longitude, points.first?.longitude)
        XCTAssertEqual(result.last?.longitude, points.last?.longitude)
        let updated = Array(points.dropLast())
        XCTAssertEqual(projection.recorded(updated).last?.longitude, updated.last?.longitude)
        XCTAssertEqual(points.count, 601, "Rendering must not mutate recorded GPS samples")
    }

    private func makePoints(
        count: Int,
        start: Date,
        secondsBetween: TimeInterval,
        metersBetween: Double,
        altitudeStep: Double
    ) -> [PhoneRoutePoint] {
        let metersPerDegreeLongitude =
            111_319.49079327357
        let degreeStep =
            metersBetween /
            metersPerDegreeLongitude

        return (0..<count).map { index in
            let location = CLLocation(
                coordinate:
                    CLLocationCoordinate2D(
                        latitude: 0,
                        longitude:
                            Double(index) *
                            degreeStep
                    ),
                altitude:
                    Double(index) *
                    altitudeStep,
                horizontalAccuracy: 5,
                verticalAccuracy: 5,
                timestamp:
                    start.addingTimeInterval(
                        Double(index) *
                        secondsBetween
                    )
            )

            return PhoneRoutePoint(location)
        }
    }
}

extension IPhoneWorkoutLiveRouteMetricsTests {
    private func outdoorFix(seconds: Double, latitude: Double = 60, speed: Double = -1) -> CLLocation {
        CLLocation(coordinate: .init(latitude: latitude, longitude: 10), altitude: 0,
                   horizontalAccuracy: 5, verticalAccuracy: 5, course: -1, speed: speed,
                   timestamp: Date(timeIntervalSince1970: 1_700_000_000 + seconds))
    }

    func testJumpIsRejectedUntilANewAnchorIsNeeded() {
        let previous = outdoorFix(seconds: 0)
        func accepts(seconds: Double) -> Bool {
            let fix = outdoorFix(seconds: seconds, latitude: 60.003)
            return ATHLTHOutdoorFixPolicy.accepts(fix, since: previous.timestamp, now: fix.timestamp,
                                                  previous: previous, accuracyLimit: 30, gap: 20)
        }
        XCTAssertFalse(accepts(seconds: -1))
        XCTAssertFalse(accepts(seconds: 0))
        XCTAssertFalse(accepts(seconds: 1))
        XCTAssertTrue(accepts(seconds: 30))
    }

    func testAutoPauseRequiresContinuousEvidenceAfterSignalLoss() {
        var detector = OutdoorAutoPauseDetector()
        detector.reset(enabled: true)
        XCTAssertNil(detector.evaluate(outdoorFix(seconds: 0, speed: 0), walking: false))
        XCTAssertNil(detector.evaluate(outdoorFix(seconds: 20), walking: false))
        XCTAssertNil(detector.evaluate(outdoorFix(seconds: 28), walking: false))
        XCTAssertNotNil(detector.evaluate(outdoorFix(seconds: 36), walking: false))
        XCTAssertTrue(detector.isAutoPaused)
        XCTAssertNil(detector.evaluate(outdoorFix(seconds: 37, speed: 2), walking: false))
        XCTAssertNotNil(detector.evaluate(outdoorFix(seconds: 39, speed: 2), walking: false))
        XCTAssertFalse(detector.isAutoPaused)
    }
}
