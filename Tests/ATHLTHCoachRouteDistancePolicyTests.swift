import CoreLocation
import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHCoachRouteDistancePolicyTests: XCTestCase {
    @MainActor
    func testSevenKilometreTargetRejectsTwelveKilometreSuggestions() {
        let target = 7_000.0
        XCTAssertTrue(ATHLTHCoachRouteGenerator.matchesRequestedDistance(
            actualMeters: 7_000, targetMeters: target
        ))
        XCTAssertTrue(ATHLTHCoachRouteGenerator.matchesRequestedDistance(
            actualMeters: 6_650, targetMeters: target
        ))
        XCTAssertTrue(ATHLTHCoachRouteGenerator.matchesRequestedDistance(
            actualMeters: 7_350, targetMeters: target
        ))
        XCTAssertTrue(ATHLTHCoachRouteGenerator.matchesRequestedDistance(
            actualMeters: 7_500, targetMeters: target
        ), "The distance is an estimate")
        for meters in [5_000.0, 9_000, 12_200, 15_600, 15_900] {
            XCTAssertFalse(ATHLTHCoachRouteGenerator.matchesRequestedDistance(
                actualMeters: meters, targetMeters: target
            ), "A 7 km preference must never display \\(meters / 1000) km")
        }
        XCTAssertFalse(ATHLTHCoachRouteGenerator.matchesRequestedDistance(
            actualMeters: .nan, targetMeters: target
        ))
    }

    @MainActor
    func testCorrectedWaypointsMoveTowardsRequestedDistance() {
        let tooLong = ATHLTHCoachRouteGenerator.tunedRadius(
            previousRadius: 2_000, actualMeters: 12_200, targetMeters: 7_000
        )
        XCTAssertLessThan(tooLong, 2_000)
        let tooShort = ATHLTHCoachRouteGenerator.tunedRadius(
            previousRadius: 2_000, actualMeters: 4_000, targetMeters: 7_000
        )
        XCTAssertGreaterThan(tooShort, 2_000)
        XCTAssertLessThanOrEqual(tooShort, 3_300)
    }

    @MainActor
    func testAutomaticOffersEveryRouteType() {
        var brief = ATHLTHCoachRouteBrief()
        XCTAssertEqual(brief.routeShape, .automatic)
        XCTAssertEqual(
            ATHLTHCoachRouteGenerator.preferredShapes(for: brief.routeShape),
            [.outAndBack, .loop, .oneWay]
        )
        for shape in ATHLTHCoachRouteGenerator.preferredShapes(for: .automatic) {
            XCTAssertLessThan(ATHLTHCoachRouteGenerator.suggestionLimit(for: shape, preference: .automatic), 3)
            XCTAssertEqual(ATHLTHCoachRouteGenerator.suggestionLimit(for: shape, preference: shape), 3)
        }
        brief.routeShape = .oneWay
        XCTAssertEqual(
            ATHLTHCoachRouteGenerator.preferredShapes(for: brief.routeShape),
            [.oneWay]
        )
        brief.routeShape = .outAndBack
        XCTAssertEqual(
            ATHLTHCoachRouteGenerator.preferredShapes(for: brief.routeShape),
            [.outAndBack]
        )
    }

    @MainActor
    func testOutAndBackTurnsAtHalfTheWantedDistance() throws {
        let path = (0...10).map { CLLocationCoordinate2D(latitude: 59 + Double($0) * 0.001, longitude: 9) }
        let half = ATHLTHCoachRouteGenerator.turnaroundPath(path, fraction: 0.55)
        XCTAssertEqual(half.count, 7)
        XCTAssertEqual(try XCTUnwrap(half.last).latitude, 59.0055, accuracy: 0.00001)
        XCTAssertEqual(ATHLTHCoachRouteGenerator.turnaroundPath(path, fraction: 1).count, path.count)
        XCTAssertEqual(ATHLTHCoachRouteGenerator.turnaroundPath(path, fraction: .nan).count, path.count)
    }

    @MainActor
    func testWalkingUsesWalkingPace() {
        var brief = ATHLTHCoachRouteBrief()
        brief.selectActivity(.walking)
        brief.useDistance = false
        brief.useDuration = true
        brief.durationMinutes = 60
        XCTAssertEqual(brief.targetMeters, 5000)
    }

    @MainActor
    func testRouteRankingUsesKnownElevationAndSurface() {
        var brief = ATHLTHCoachRouteBrief()
        brief.surface = .gravel
        brief.elevation = .flat
        let flat = ATHLTHCoachRouteGenerator.preferencePenalty(brief: brief, ascentMeters: 20, distanceMeters: 5000, surfaceCategories: ["gravel"])
        let hilly = ATHLTHCoachRouteGenerator.preferencePenalty(brief: brief, ascentMeters: 180, distanceMeters: 5000, surfaceCategories: ["asphalt"])
        let unknown = ATHLTHCoachRouteGenerator.preferencePenalty(brief: brief, ascentMeters: nil, distanceMeters: 5000, surfaceCategories: [])
        XCTAssertLessThan(flat, hilly)
        XCTAssertLessThan(flat, unknown)
        brief.elevation = .hilly
        brief.surface = .mixed
        XCTAssertLessThan(
            ATHLTHCoachRouteGenerator.preferencePenalty(brief: brief, ascentMeters: 180, distanceMeters: 5000, surfaceCategories: []),
            ATHLTHCoachRouteGenerator.preferencePenalty(brief: brief, ascentMeters: 20, distanceMeters: 5000, surfaceCategories: []))
    }

    @MainActor
    func testRangeIsStrictAndExactTargetsRetainTolerance() {
        var brief = ATHLTHCoachRouteBrief()
        brief.distanceKilometers = 5
        brief.maximumDistanceKilometers = 8
        XCTAssertEqual(brief.targetMeters, 6500)
        XCTAssertTrue(ATHLTHCoachRouteGenerator.matchesRequestedDistance(actualMeters: 5000, brief: brief))
        XCTAssertTrue(ATHLTHCoachRouteGenerator.matchesRequestedDistance(actualMeters: 8000, brief: brief))
        XCTAssertFalse(ATHLTHCoachRouteGenerator.matchesRequestedDistance(actualMeters: 4999, brief: brief))
        XCTAssertFalse(ATHLTHCoachRouteGenerator.matchesRequestedDistance(actualMeters: 8001, brief: brief))
        brief.maximumDistanceKilometers = 4
        XCTAssertNotNil(brief.validationMessage)
        XCTAssertFalse(ATHLTHCoachRouteGenerator.matchesRequestedDistance(actualMeters: 4500, brief: brief))
        brief.maximumDistanceKilometers = nil
        XCTAssertTrue(ATHLTHCoachRouteGenerator.matchesRequestedDistance(actualMeters: 4800, brief: brief))
    }

    @MainActor
    func testTimeOnlyStillProducesDistanceGoal() {
        var brief = ATHLTHCoachRouteBrief()
        brief.useDistance = false
        brief.useDuration = true
        brief.durationMinutes = 35
        brief.paceMinutesPerKilometer = 5.0
        XCTAssertEqual(brief.targetMeters, 7_000)
    }

    @MainActor
    func testBlankMinimumAllowsAnyPositiveDistanceUpToMaximum() {
        var brief = ATHLTHCoachRouteBrief()
        brief.distanceKilometers = 0
        brief.maximumDistanceKilometers = 5
        XCTAssertNil(brief.validationMessage)
        XCTAssertEqual(brief.distanceRangeMeters, 0...5000)
        XCTAssertTrue(ATHLTHCoachRouteGenerator.matchesRequestedDistance(actualMeters: 300, brief: brief))
        XCTAssertTrue(ATHLTHCoachRouteGenerator.matchesRequestedDistance(actualMeters: 5000, brief: brief))
        XCTAssertFalse(ATHLTHCoachRouteGenerator.matchesRequestedDistance(actualMeters: 5001, brief: brief))
        XCTAssertFalse(ATHLTHCoachRouteGenerator.matchesRequestedDistance(actualMeters: 0, brief: brief))
    }

    @MainActor
    func testNearbyQuietTrailDoesNotFallBackToArbitraryRoads() async {
        var brief = ATHLTHCoachRouteBrief()
        brief.startMode = .nearby
        brief.surface = .path
        brief.setting = .quietNature
        let location = CLLocation(coordinate: CLLocationCoordinate2D(latitude: 63.43, longitude: 10.39),
                                  altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10, timestamp: Date())
        XCTAssertTrue(brief.prefersNatureRoute)
        do {
            _ = try await ATHLTHCoachRouteGenerator.generate(brief: brief, location: location, publicTrails: [])
            XCTFail("Missing trail evidence must not produce an unrelated road route")
        } catch ATHLTHCoachRouteGenerator.GeneratorError.noNatureMatch {
            // Expected: do not invoke MapKit's arbitrary waypoint fallback.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    @MainActor
    func testNaturePreferenceIncludesPathMountainAndQuietSetting() {
        var brief = ATHLTHCoachRouteBrief()
        XCTAssertFalse(brief.prefersNatureRoute)
        brief.surface = .path
        XCTAssertTrue(brief.prefersNatureRoute)
        brief.surface = .mountain
        XCTAssertTrue(brief.prefersNatureRoute)
        brief.surface = .mixed
        brief.setting = .quietNature
        XCTAssertTrue(brief.prefersNatureRoute)
        brief.setting = .central
        XCTAssertFalse(brief.prefersNatureRoute)
    }

    @MainActor
    func testFlexibleRangePrefersSubstantialRouteWithoutChangingEligibility() {
        var brief = ATHLTHCoachRouteBrief()
        brief.distanceKilometers = 0
        brief.maximumDistanceKilometers = 5
        XCTAssertTrue(ATHLTHCoachRouteGenerator.matchesRequestedDistance(actualMeters: 1300, brief: brief))
        XCTAssertLessThan(
            ATHLTHCoachRouteGenerator.distancePreferencePenalty(actualMeters: 4100, brief: brief),
            ATHLTHCoachRouteGenerator.distancePreferencePenalty(actualMeters: 1300, brief: brief))
    }

    func testOptionalPaceParsing() {
        XCTAssertNil(ATHLTHCoachRouteBrief.parsePace(""))
        XCTAssertEqual(ATHLTHCoachRouteBrief.parsePace("5:30"), 5.5)
        XCTAssertEqual(ATHLTHCoachRouteBrief.parsePace("5,5"), 5.5)
        XCTAssertNil(ATHLTHCoachRouteBrief.parsePace("5:90"))
        XCTAssertNil(ATHLTHCoachRouteBrief.parsePace("0"))
    }

    @MainActor
    func testRouteDiversityRejectsReversedGeometryButAllowsDifferentBranches() {
        func point(_ latitude: Double, _ longitude: Double) -> CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
        let a = [point(67.28, 14.40), point(67.285, 14.40), point(67.285, 14.42)]
        let b = [point(67.28, 14.40), point(67.275, 14.40), point(67.275, 14.38)]
        XCTAssertTrue(ATHLTHCoachRouteDiversity.isNearDuplicate(a, a))
        XCTAssertTrue(ATHLTHCoachRouteDiversity.isNearDuplicate(a, Array(a.reversed())))
        XCTAssertFalse(ATHLTHCoachRouteDiversity.isNearDuplicate(a, b))
        XCTAssertFalse(ATHLTHCoachRouteDiversity.isNearDuplicate([], a))
    }


    @MainActor
    func testProfileSelectionUsesTravelledDistanceNotVertexCount() throws {
        let a = CLLocationCoordinate2D(latitude: 63.44, longitude: 10.41)
        let b = CLLocationCoordinate2D(latitude: 63.44, longitude: 10.411)
        let c = CLLocationCoordinate2D(latitude: 63.44, longitude: 10.42)
        let midpoint = try XCTUnwrap(ATHLTHCoachRouteDiversity.coordinate(at: 0.5, in: [a,b,c]))
        XCTAssertEqual(midpoint.longitude, 10.415, accuracy: 0.0001)
        XCTAssertNil(ATHLTHCoachRouteDiversity.coordinate(at: .nan, in: [a,b,c]))
        XCTAssertNil(ATHLTHCoachRouteDiversity.coordinate(at: 0.5, in: [a,a]))
    }


    @MainActor
    func testLoopRetracePenaltyDistinguishesOutAndBackFromOpenLoop() {
        let a = CLLocationCoordinate2D(latitude: 63.44, longitude: 10.41)
        let b = CLLocationCoordinate2D(latitude: 63.45, longitude: 10.41)
        let c = CLLocationCoordinate2D(latitude: 63.45, longitude: 10.42)
        let d = CLLocationCoordinate2D(latitude: 63.44, longitude: 10.42)
        XCTAssertGreaterThan(ATHLTHCoachRouteDiversity.loopRetraceRatio([a,b,a]), 0.20)
        XCTAssertLessThan(ATHLTHCoachRouteDiversity.loopRetraceRatio([a,b,c,d,a]), 0.05)
    }

}
