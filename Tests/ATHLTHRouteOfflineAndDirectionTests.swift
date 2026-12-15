import CoreLocation
import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHRouteOfflineAndDirectionTests: XCTestCase {
    private func location(_ latitude: Double, _ longitude: Double) -> CLLocation {
        CLLocation(latitude: latitude, longitude: longitude)
    }

    func testOppositeDirectionsAreClassifiedSeparatelyOnLoop() {
        let course = [
            location(63.40, 10.40),
            location(63.4018, 10.40),
            location(63.4018, 10.404),
            location(63.40, 10.404),
            location(63.40, 10.40)
        ]
        XCTAssertEqual(
            ATHLTHRouteAttemptDirectionPolicy.classify(
                reference: course, actual: course
            ),
            .forward
        )
        XCTAssertEqual(
            ATHLTHRouteAttemptDirectionPolicy.classify(
                reference: course, actual: Array(course.reversed())
            ),
            .reverse
        )
    }

    func testTwoPointRouteStillSupportsDirectionWhenEndpointsAreDistinct() {
        let start = location(63.4, 10.4)
        let finish = location(63.41, 10.41)
        XCTAssertEqual(
            ATHLTHRouteAttemptDirectionPolicy.classify(
                reference: [start, finish],
                actual: [start, finish]
            ), .forward
        )
        XCTAssertEqual(
            ATHLTHRouteAttemptDirectionPolicy.classify(
                reference: [start, finish],
                actual: [finish, start]
            ), .reverse
        )
    }

    func testRetracedOutAndBackConfirmsCanonicalDirectionWithFullGPS() {
        let course = [
            location(63.4, 10.4),
            location(63.402, 10.4),
            location(63.4, 10.4)
        ]
        XCTAssertEqual(
            ATHLTHRouteAttemptDirectionPolicy.classify(
                reference: course, actual: course
            ),
            .forward
        )
        // A truly retraced course is identical in the opposite ordering.
        // Its canonical direction remains forward, not "unknown".
        XCTAssertEqual(
            ATHLTHRouteAttemptDirectionPolicy.classify(
                reference: course, actual: Array(course.reversed())
            ),
            .forward
        )
    }

    func testIncompleteRetracedGPSDoesNotQualifyJustBecauseItTouchesStart() {
        let course = [
            location(63.4, 10.4),
            location(63.402, 10.4),
            location(63.4, 10.4)
        ]
        let shortened = [
            location(63.4, 10.4),
            location(63.4005, 10.4),
            location(63.4, 10.4)
        ]
        XCTAssertEqual(
            ATHLTHRouteAttemptDirectionPolicy.classify(
                reference: course, actual: shortened
            ),
            .unknown
        )
    }

    func testPointToPointDirectionUsesBothEndpoints() {
        let course = [
            location(63.4, 10.4),
            location(63.405, 10.405),
            location(63.41, 10.41)
        ]
        XCTAssertEqual(
            ATHLTHRouteAttemptDirectionPolicy.classify(
                reference: course, actual: course
            ), .forward
        )
        XCTAssertEqual(
            ATHLTHRouteAttemptDirectionPolicy.classify(
                reference: course, actual: Array(course.reversed())
            ), .reverse
        )
    }

    private func attempt(
        userID: UUID,
        seconds: Double,
        direction: ATHLTHRouteAttemptDirection?,
        ageDays: Double = 0
    ) -> RouteAttemptRecord {
        RouteAttemptRecord(
            id: UUID(),
            routeID: UUID(),
            userID: userID,
            workoutID: UUID(),
            activityType: "running",
            startedAt: Date().addingTimeInterval(-ageDays * 86400),
            durationSeconds: seconds,
            distanceMeters: 5000,
            routeMatchPercent: 95,
            averageDeviationMeters: 8,
            maxDeviationMeters: 24,
            source: "apple_health",
            direction: direction,
            username: nil,
            displayName: nil,
            avatarURL: nil
        )
    }

    func testBestTimesAreNeverMixedAcrossDirectionsOrUnknownLegacyRows() {
        let user = UUID()
        let records = [
            attempt(userID: user, seconds: 1200, direction: .forward, ageDays: 2),
            attempt(userID: user, seconds: 1340, direction: .reverse, ageDays: 1),
            attempt(userID: user, seconds: 1020, direction: .unknown, ageDays: 3),
            attempt(userID: UUID(), seconds: 1050, direction: .reverse)
        ]
        let forward = ATHLTHRouteAttemptDirectionPolicy.bestByAthlete(
            records, direction: .forward
        )
        let reverse = ATHLTHRouteAttemptDirectionPolicy.bestByAthlete(
            records, direction: .reverse
        )
        XCTAssertEqual(forward.count, 1)
        XCTAssertEqual(forward[0].durationSeconds, 1200)
        XCTAssertEqual(reverse.count, 2)
        XCTAssertEqual(reverse[0].durationSeconds, 1050)
        XCTAssertFalse(reverse.contains { $0.durationSeconds == 1020 })
    }

    func testTrendUsesOnlyLastTenVerifiedOwnTimesInChronologicalOrder() {
        let user = UUID()
        var records = (1...12).map { age in
            attempt(userID: user, seconds: 1200 + Double(age), direction: .forward, ageDays: Double(age))
        }
        records.append(attempt(userID: UUID(), seconds: 900, direction: .forward))
        records.append(attempt(userID: user, seconds: 920, direction: .reverse))
        records.append(attempt(userID: user, seconds: 930, direction: nil))
        let trend = ATHLTHRouteAttemptDirectionPolicy.personalProgress(
            records, direction: .forward, userID: user
        )
        XCTAssertEqual(trend.times, (1201...1210).reversed().map { Double($0) })
        XCTAssertTrue(ATHLTHRouteAttemptDirectionPolicy.personalProgress(
            records, direction: .unknown, userID: user
        ).times.isEmpty)
    }

    func testOwnAttemptProgressComparesOnlySameDirection() {
        let user = UUID()
        let attempts = [
            attempt(userID: user, seconds: 1500, direction: .forward, ageDays: 10),
            attempt(userID: user, seconds: 1390, direction: .forward, ageDays: 1),
            attempt(userID: user, seconds: 1100, direction: .reverse, ageDays: 0)
        ]
        let result = ATHLTHRouteAttemptDirectionPolicy.personalProgress(
            attempts, direction: .forward, userID: user
        )
        XCTAssertEqual(result.best?.durationSeconds, 1390)
        XCTAssertEqual(result.latest?.durationSeconds, 1390)
        XCTAssertEqual(result.gainSeconds, 110)
    }

    func testLegacyDirectionUnknownIsVisibleInMyAttemptsButNotLeaderboard() {
        let userID = UUID()
        let legacy = attempt(
            userID: userID, seconds: 2289,
            direction: nil, ageDays: 2
        )
        let other = attempt(
            userID: UUID(), seconds: 1500,
            direction: .forward
        )
        let attempts = [legacy, other]

        XCTAssertEqual(
            ATHLTHRouteAttemptDirectionPolicy.personalHistory(
                attempts, userID: userID
            ).map(\.id),
            [legacy.id]
        )
        XCTAssertEqual(
            ATHLTHRouteAttemptDirectionPolicy.visiblePersonalHistory(
                attempts, direction: .forward, userID: userID
            ).map(\.id),
            [legacy.id]
        )
        XCTAssertTrue(ATHLTHRouteAttemptDirectionPolicy.eligible(
            attempts, direction: .forward, userID: userID
        ).isEmpty)
    }

    func testPersonalHistoryDirectionFilterKeepsUnknownButExcludesOtherDirection() {
        let userID = UUID()
        let forward = attempt(
            userID: userID, seconds: 1400,
            direction: .forward, ageDays: 4
        )
        let reverse = attempt(
            userID: userID, seconds: 1200,
            direction: .reverse, ageDays: 1
        )
        let legacy = attempt(
            userID: userID, seconds: 2289,
            direction: .unknown, ageDays: 2
        )
        let attempts = [forward, reverse, legacy]
        XCTAssertEqual(
            ATHLTHRouteAttemptDirectionPolicy.visiblePersonalHistory(
                attempts, direction: .forward, userID: userID
            ).map(\.id),
            [legacy.id, forward.id]
        )
        XCTAssertEqual(
            ATHLTHRouteAttemptDirectionPolicy.personalHistory(
                attempts, userID: userID
            ).count,
            3
        )
    }

    func testGPXExportPreservesMeasuredGeometryAndEscapesXML() throws {
        let route = TrainingRoute(
            id: UUID(),
            ownerID: UUID(),
            title: "Test & <løype>",
            visibility: .privateOnly,
            coordinates: [
                RouteCoordinate(latitude: 63.4, longitude: 10.4,
                                altitude: 12, sequence: 0),
                RouteCoordinate(latitude: 63.401, longitude: 10.401,
                                altitude: nil, sequence: 1)
            ],
            distanceKilometers: 0.2,
            elevationGainMeters: nil,
            importedFilename: nil,
            createdAt: Date()
        )
        let xml = try XCTUnwrap(String(
            data: ATHLTHRouteGPXExport.document(route),
            encoding: .utf8
        ))
        XCTAssertTrue(xml.contains("Test &amp; &lt;løype&gt;"))
        XCTAssertTrue(xml.contains("<ele>12.0000000</ele>"))
        XCTAssertEqual(xml.components(separatedBy: "<trkpt ").count - 1, 2)
        XCTAssertTrue(xml.contains("</gpx>"))
        XCTAssertFalse(xml.contains("<time>"))
    }

    func testGPXRejectsIncompleteRoute() {
        let route = TrainingRoute(
            id: UUID(),
            ownerID: UUID(),
            title: "Incomplete",
            visibility: .privateOnly,
            coordinates: [],
            distanceKilometers: 0,
            elevationGainMeters: nil,
            importedFilename: nil,
            createdAt: Date()
        )
        XCTAssertThrowsError(try ATHLTHRouteGPXExport.document(route))
    }

    func testOfflineLiveProjectionUsesOneScaleAndKeepsPositionOnTrack() {
        let a = CLLocationCoordinate2D(latitude: 63.4, longitude: 10.4)
        let b = CLLocationCoordinate2D(latitude: 63.41, longitude: 10.41)
        let projection = ATHLTHOfflineLiveRouteProjection.project(
            planned: [a, b], recorded: [a, b], position: b,
            size: CGSize(width: 300, height: 220), follow: false)
        XCTAssertEqual(projection.planned, projection.recorded)
        XCTAssertEqual(projection.position, projection.planned.last)
        XCTAssertTrue(projection.planned.allSatisfy { (0...300).contains($0.x) && (0...220).contains($0.y) })
        let following = ATHLTHOfflineLiveRouteProjection.project(planned: [a, b], recorded: [a, b],
            position: b, size: CGSize(width: 300, height: 220), follow: true)
        XCTAssertEqual(following.position, CGPoint(x: 150, y: 110))
    }

}
