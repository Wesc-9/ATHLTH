import CoreLocation
import XCTest
@testable import ATHLTH

final class ATHLTHRouteCameraTests: XCTestCase {
    private let start = CLLocationCoordinate2D(latitude: 59.41, longitude: 9.07)

    func testMapFollowsTheRunnerAwayFromTheStart() throws {
        let first = try XCTUnwrap(ATHLTHRouteCamera.next(
            user: start, courseDegrees: 90, routeBearing: 90, turnDistanceMeters: nil, previous: nil))
        let later = ATHLTHRouteCamera.coordinate(from: start, bearing: 90, meters: 2_000)
        let second = try XCTUnwrap(ATHLTHRouteCamera.next(
            user: later, courseDegrees: 90, routeBearing: 90, turnDistanceMeters: nil, previous: first))
        XCTAssertLessThan(ATHLTHRouteCamera.meters(second.center, later), 150)
        XCTAssertGreaterThan(ATHLTHRouteCamera.meters(first.center, second.center), 1_900)
    }

    func testMapStaysCalmForSmallChangesAndStandstill() throws {
        let first = try XCTUnwrap(ATHLTHRouteCamera.next(
            user: start, courseDegrees: 90, routeBearing: nil, turnDistanceMeters: nil, previous: nil))
        let nearby = ATHLTHRouteCamera.coordinate(from: start, bearing: 90, meters: 2)
        XCTAssertNil(ATHLTHRouteCamera.next(
            user: nearby, courseDegrees: 96, routeBearing: nil, turnDistanceMeters: nil, previous: first))
        XCTAssertNil(ATHLTHRouteCamera.next(
            user: start, courseDegrees: nil, routeBearing: 270, turnDistanceMeters: nil, previous: first))
        XCTAssertEqual(ATHLTHRouteCamera.difference(355, 5), 10, accuracy: 0.001)
    }

    func testMapZoomsInBeforeATurn() throws {
        let far = try XCTUnwrap(ATHLTHRouteCamera.next(
            user: start, courseDegrees: 0, routeBearing: nil, turnDistanceMeters: 180, previous: nil))
        let near = try XCTUnwrap(ATHLTHRouteCamera.next(
            user: start, courseDegrees: 0, routeBearing: nil, turnDistanceMeters: 80, previous: far))
        XCTAssertLessThan(near.distance, far.distance)
    }

    func testWindowSplitsTheRouteAtTheRunner() {
        let route = (0...50).map { ATHLTHRouteCamera.coordinate(from: start, bearing: 90, meters: Double($0) * 100) }
        let meters = (0...50).map { Double($0) * 100 }
        let window = ATHLTHRouteWindow.make(route: route, cumulativeMeters: meters, nearestIndex: 20)
        XCTAssertEqual(window.passed.count, 3)
        XCTAssertEqual(window.ahead.count, 14)
        XCTAssertNil(window.finish)
        XCTAssertEqual(window.bearing ?? 0, 90, accuracy: 0.5)
        let end = ATHLTHRouteWindow.make(route: route, cumulativeMeters: meters, nearestIndex: 50)
        XCTAssertNotNil(end.finish)
        XCTAssertEqual(end.ahead.count, 1)
        XCTAssertTrue(ATHLTHRouteWindow.make(route: [], cumulativeMeters: [], nearestIndex: 0).ahead.isEmpty)
    }

    func testAScreenshotNeverPausesButASecondPressDoes() {
        var gate = ATHLTHSystemPauseGate()
        let now = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(gate.request(at: now), .ask)
        XCTAssertEqual(gate.request(at: now.addingTimeInterval(0.1)), .ignore)
        XCTAssertEqual(gate.request(at: now.addingTimeInterval(2)), .confirm)
        XCTAssertEqual(gate.request(at: now.addingTimeInterval(3)), .ask)
        // A new screenshot a minute later is a new question.
        XCTAssertEqual(gate.request(at: now.addingTimeInterval(63)), .ask)
    }
}
