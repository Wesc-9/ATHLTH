import CoreLocation
import XCTest
@testable import ATHLTH

final class ATHLTHExploreRouteCardTests: XCTestCase {
    private func line(_ steps: ClosedRange<Int>) -> [CLLocationCoordinate2D] {
        steps.map { CLLocationCoordinate2D(latitude: 59.41 + Double($0) * 0.0005, longitude: 9.06) }
    }

    func testOutAndBackTurnsHalfway() throws {
        let points = line(0...20) + line(0...19).reversed()
        let turn = try XCTUnwrap(ATHLTHExploreRouteTurnPolicy.turn(in: points, source: nil))
        XCTAssertEqual(turn.index, 20)
        XCTAssertEqual(turn.fraction, 0.5, accuracy: 0.01)
        XCTAssertEqual(turn.coordinate.latitude, 59.42, accuracy: 0.0001)
    }

    func testOneWayRouteHasNoTurn() {
        XCTAssertNil(ATHLTHExploreRouteTurnPolicy.turn(in: line(0...20), source: nil))
        XCTAssertNil(ATHLTHExploreRouteTurnPolicy.turn(in: [], source: "out_and_back"))
    }

    func testLineArrowsOnlyShowTheWayOut() {
        let points = line(0...20) + line(0...19).reversed()
        let route = self.route(points, visibility: .publicProfile)
        let geometry = ExploreSelectedGeometry(route: route)
        XCTAssertNotNil(geometry.turn)
        XCTAssertFalse(geometry.lineCues.isEmpty)
        // North on the way out, never south on the way home.
        XCTAssertTrue(geometry.lineCues.allSatisfy { abs($0.bearingDegrees) < 5 })
    }

    @MainActor
    func testSurfaceSharesAreNeverMadeUp() {
        XCTAssertTrue(ExploreRouteSurfaceSection.parts(nil).isEmpty)
        XCTAssertTrue(ExploreRouteSurfaceSection.parts([:]).isEmpty)
        let parts = ExploreRouteSurfaceSection.parts(["dirt": 30, "asphalt": 50])
        XCTAssertEqual(parts.map(\.id), ["asphalt", "dirt", "unknown"])
        XCTAssertEqual(parts.map(\.percent), [50, 30, 20])
    }

    @MainActor
    func testWeatherIsOnlyFetchedAutomaticallyForPublicRoutes() {
        let points = line(0...5)
        XCTAssertNotNil(ATHLTHRouteStartWeatherLoader.automaticPoint(for: route(points, visibility: .publicProfile)))
        XCTAssertNil(ATHLTHRouteStartWeatherLoader.automaticPoint(for: route(points, visibility: .friends)))
        XCTAssertNil(ATHLTHRouteStartWeatherLoader.automaticPoint(for: route(points, visibility: .privateOnly)))
        var hidden = route(points, visibility: .publicProfile)
        hidden.hideSharedStartNearHome = true
        XCTAssertNil(ATHLTHRouteStartWeatherLoader.automaticPoint(for: hidden))
    }

    private func route(
        _ points: [CLLocationCoordinate2D], visibility: ProfileVisibility
    ) -> TrainingRoute {
        TrainingRoute(
            id: UUID(), ownerID: UUID(), title: "Test", visibility: visibility,
            coordinates: points.enumerated().map {
                RouteCoordinate(latitude: $1.latitude, longitude: $1.longitude, altitude: nil, sequence: $0)
            },
            distanceKilometers: 2, elevationGainMeters: nil, importedFilename: nil, createdAt: Date())
    }
}
