import CoreLocation
import Foundation
import MapKit
import XCTest
@testable import ATHLTH

final class ATHLTHExploreRouteMapPolicyTests: XCTestCase {
    func testBrowseKindPrioritizesOwnershipAndSavedStatus() {
        typealias Kind = ATHLTHExploreRouteMapPolicy.BrowseKind
        XCTAssertEqual(Kind.resolve(isMine: true, isSaved: true, isPublicTrail: true), .owned)
        XCTAssertEqual(Kind.resolve(isMine: false, isSaved: true, isPublicTrail: true), .saved)
        XCTAssertEqual(Kind.resolve(isMine: false, isSaved: false, isPublicTrail: true), .publicTrail)
        XCTAssertEqual(Kind.resolve(isMine: false, isSaved: false, isPublicTrail: false), .community)
    }

    func testBrowseMarkersFavorOwnedRoutesAndKeepLabelsFromRepeating() {
        typealias Policy = ATHLTHExploreRouteMapPolicy
        let trail = UUID(), own = UUID(), saved = UUID(), other = UUID()
        let candidates: [Policy.BrowseMarker] = [
            .init(id: trail, title: "Turrute", point: CGPoint(x: 93, y: 100), kind: .publicTrail),
            .init(id: own, title: "Turrute", point: CGPoint(x: 100, y: 100), kind: .owned),
            .init(id: saved, title: "  TURRUTE  ", point: CGPoint(x: 280, y: 100), kind: .saved),
            .init(id: other, title: "Skogstur", point: CGPoint(x: 100, y: 240), kind: .publicTrail)
        ]
        let center = CLLocationCoordinate2D(latitude: 59.4, longitude: 9.1)
        let viewport = CGSize(width: 390, height: 700)
        let close = Policy.browseMarkerLayout(candidates, region: MKCoordinateRegion(center: center,
            span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.04)), viewport: viewport)
        XCTAssertEqual(close.markerIDs, [own, saved, other])
        XCTAssertEqual(close.labelIDs, [own, other])
        let wide = Policy.browseMarkerLayout(candidates, region: MKCoordinateRegion(center: center,
            span: MKCoordinateSpan(latitudeDelta: 0.14, longitudeDelta: 0.20)), viewport: viewport)
        XCTAssertTrue(wide.labelIDs.isEmpty)
        XCTAssertEqual(wide.markerIDs, close.markerIDs)
    }

    func testBrowseMarkersAvoidFacilityIconsAndOffscreenLabels() {
        typealias Policy = ATHLTHExploreRouteMapPolicy
        let blocked = UUID(), edge = UUID(), clear = UUID()
        let candidates: [Policy.BrowseMarker] = [
            .init(id: blocked, title: "Blocked", point: CGPoint(x: 100, y: 100), kind: .saved),
            .init(id: edge, title: "Long route name", point: CGPoint(x: 4, y: 100), kind: .publicTrail),
            .init(id: clear, title: "Quiet route", point: CGPoint(x: 220, y: 200), kind: .community)
        ]
        let layout = Policy.browseMarkerLayout(candidates, region: MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 59.4, longitude: 9.1),
            span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.04)),
            viewport: CGSize(width: 390, height: 700),
            reserved: [CGRect(x: 88, y: 88, width: 24, height: 24)])
        XCTAssertEqual(layout.markerIDs, [edge, clear])
        XCTAssertEqual(layout.labelIDs, [clear])
    }

    func testBrowseControlsYieldToEverySelectionPreview() {
        XCTAssertTrue(ATHLTHExploreRouteMapPolicy.showsBrowseControls(
            hasRoute: false, hasEvent: false, hasPublicWorkout: false))
        XCTAssertFalse(ATHLTHExploreRouteMapPolicy.showsBrowseControls(
            hasRoute: true, hasEvent: false, hasPublicWorkout: false))
        XCTAssertFalse(ATHLTHExploreRouteMapPolicy.showsBrowseControls(
            hasRoute: false, hasEvent: true, hasPublicWorkout: false))
        XCTAssertFalse(ATHLTHExploreRouteMapPolicy.showsBrowseControls(
            hasRoute: false, hasEvent: false, hasPublicWorkout: true))
        XCTAssertGreaterThan(ATHLTHExploreRouteMapPolicy.browseDockAttributionClearance, 39)
    }

    func testSelectedRouteFitsAboveMeasuredPhonePreview() throws {
        let points = [point(63.429, 10.39), point(63.45, 10.43), point(63.435, 10.48)]
        let size = CGSize(width: 390, height: 760)
        let rect = try XCTUnwrap(ATHLTHExploreRouteMapPolicy.focusRect(
            points: points, viewport: size, top: 88, bottom: 420))
        XCTAssertEqual(rect.size.width / rect.size.height, 390.0 / 760.0, accuracy: 0.00001)
        for coordinate in points {
            let p = MKMapPoint(coordinate)
            let x = (p.x - rect.origin.x) / rect.size.width * Double(size.width)
            let y = (p.y - rect.origin.y) / rect.size.height * Double(size.height)
            XCTAssertGreaterThanOrEqual(x, 23.99)
            XCTAssertLessThanOrEqual(x, 366.01)
            XCTAssertGreaterThanOrEqual(y, 107.99)
            XCTAssertLessThanOrEqual(y, 316.01)
        }
    }

    func testSelectedRouteFitsBesideWideStudioPreview() throws {
        let points = [point(63.43, 10.39), point(63.45, 10.43)]
        let size = CGSize(width: 950, height: 720)
        let rect = try XCTUnwrap(ATHLTHExploreRouteMapPolicy.focusRect(
            points: points, viewport: size, top: 84, bottom: 20, leading: 400))
        for coordinate in points {
            let p = MKMapPoint(coordinate)
            let x = (p.x - rect.origin.x) / rect.size.width * Double(size.width)
            let y = (p.y - rect.origin.y) / rect.size.height * Double(size.height)
            XCTAssertGreaterThanOrEqual(x, 423.99)
            XCTAssertLessThanOrEqual(x, 926.01)
            XCTAssertGreaterThanOrEqual(y, 103.99)
            XCTAssertLessThanOrEqual(y, 676.01)
        }
    }

    func testRouteFocusRejectsUnusableViewportAndHandlesDateLine() throws {
        XCTAssertNil(ATHLTHExploreRouteMapPolicy.focusRect(
            points: [], viewport: CGSize(width: 390, height: 760), top: 80, bottom: 300))
        XCTAssertNil(ATHLTHExploreRouteMapPolicy.focusRect(
            points: [point(63.4, 10.4)], viewport: CGSize(width: 390, height: 200), top: 100, bottom: 100))
        let wrapped = try XCTUnwrap(ATHLTHExploreRouteMapPolicy.focusRect(
            points: [point(60, 179.9), point(60, -179.9)],
            viewport: CGSize(width: 390, height: 760), top: 80, bottom: 300))
        XCTAssertLessThan(wrapped.size.width, MKMapRect.world.size.width / 100)
    }

    func testStudioExploreUsesActualDetailWidth() {
        XCTAssertFalse(ATHLTHExploreStudioLayoutPolicy.usesWideMap(width: 600))
        XCTAssertNil(ATHLTHExploreStudioLayoutPolicy.previewWidth(width: 600))
        XCTAssertNil(ATHLTHExploreStudioLayoutPolicy.controlsWidth(width: 600))
        XCTAssertTrue(ATHLTHExploreStudioLayoutPolicy.usesWideMap(width: 800))
        XCTAssertEqual(ATHLTHExploreStudioLayoutPolicy.previewWidth(width: 800), 384)
        XCTAssertEqual(ATHLTHExploreStudioLayoutPolicy.previewWidth(width: 1200), 480)
        XCTAssertEqual(ATHLTHExploreStudioLayoutPolicy.controlsWidth(width: 800), 680)
        XCTAssertFalse(ATHLTHExploreStudioLayoutPolicy.usesWideMap(width: .infinity))
    }

    private func point(_ lat: Double, _ lon: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    func testLineTapSelectsTheActualRouteRatherThanADifferentRouteWithin240m() {
        let selectedID = UUID()
        let parallelID = UUID()
        let candidates: [ATHLTHExploreRouteMapPolicy.Candidate] = [
            .init(id: parallelID, points: [
                point(63.4408, 10.4100), point(63.4408, 10.4200)
            ]),
            .init(id: selectedID, points: [
                point(63.4400, 10.4100), point(63.4400, 10.4200)
            ])
        ]
        XCTAssertEqual(
            ATHLTHExploreRouteMapPolicy.nearestRouteID(
                to: point(63.4400, 10.4160),
                candidates: candidates, toleranceMeters: 16
            ),
            selectedID
        )
        XCTAssertNil(
            ATHLTHExploreRouteMapPolicy.nearestRouteID(
                to: point(63.4420, 10.4160),
                candidates: candidates, toleranceMeters: 16
            ),
            "A map tap 130+ m away must not select another route"
        )
    }

    func testPickingUsesSegmentsNotDownsampledWaypoints() {
        let id = UUID()
        let route = ATHLTHExploreRouteMapPolicy.Candidate(
            id: id,
            points: [point(63.4400, 10.4100), point(63.4400, 10.4200)]
        )
        XCTAssertEqual(
            ATHLTHExploreRouteMapPolicy.nearestRouteID(
                to: point(63.4400, 10.4150),
                candidates: [route], toleranceMeters: 12
            ),
            id,
            "Midpoint is near the line even when it is far from both samples"
        )
    }

    func testPreviouslySelectedOverlappingLineKeepsItsIdentity() {
        let original = UUID()
        let other = UUID()
        let geometry = [point(63.4400, 10.4100), point(63.4400, 10.4200)]
        let candidates: [ATHLTHExploreRouteMapPolicy.Candidate] = [
            .init(id: other, points: geometry),
            .init(id: original, points: geometry)
        ]
        XCTAssertEqual(
            ATHLTHExploreRouteMapPolicy.nearestRouteID(
                to: point(63.4400, 10.4150),
                candidates: candidates, toleranceMeters: 18,
                preferredID: original
            ),
            original
        )
    }

    func testDirectionCuesAreAtTurnsNotAnArbitraryThirdOfTheRoute() {
        let route = [
            point(63.4400, 10.4100),
            point(63.4415, 10.4100),
            point(63.4430, 10.4100),
            point(63.4430, 10.4130),
            point(63.4430, 10.4160)
        ]
        let turns = ATHLTHExploreRouteMapPolicy.directionCues(for: route)
        XCTAssertEqual(turns.count, 1)
        XCTAssertEqual(turns[0].id, 2)
        XCTAssertEqual(turns[0].bearingDegrees, 90, accuracy: 7)
        XCTAssertTrue(turns[0].coordinate.longitude > route[2].longitude)
        XCTAssertEqual(
            ATHLTHExploreRouteMapPolicy.directionCues(
                for: [point(63.4400, 10.4100),
                      point(63.4420, 10.4100),
                      point(63.4440, 10.4100)]
            ).count,
            0,
            "Do not clutter straight segments with false turn arrows"
        )
    }

    func testTravelArrowsIncludeDepartureAndReverseDirection() throws {
        let route = [point(63.4400, 10.4100), point(63.4400, 10.4200)]
        let forward = ATHLTHExploreRouteMapPolicy.travelCues(for: route)
        let reverse = ATHLTHExploreRouteMapPolicy.travelCues(for: Array(route.reversed()))
        let first = try XCTUnwrap(forward.first)
        let back = try XCTUnwrap(reverse.first)
        XCTAssertEqual(first.id, -1)
        XCTAssertEqual(back.id, -1)
        XCTAssertEqual(first.bearingDegrees, 90, accuracy: 5)
        XCTAssertEqual(back.bearingDegrees, -90, accuracy: 5)
        XCTAssertGreaterThan(first.coordinate.longitude, route[0].longitude)
        XCTAssertLessThan(back.coordinate.longitude, route[1].longitude)
        XCTAssertGreaterThan(forward.count, 1)
    }

    func testDenseLoopHasDepartureAndTurnArrows() {
        let a = (0...20).map { point(63.44, 10.41 + Double($0) * 0.0001) }
        let b = (1...10).map { point(63.44 + Double($0) * 0.0001, 10.412) }
        let c = (1...20).map { point(63.441, 10.412 - Double($0) * 0.0001) }
        let d = (1...10).map { point(63.441 - Double($0) * 0.0001, 10.41) }
        let arrows = ATHLTHExploreRouteMapPolicy.travelCues(for: a + b + c + d)
        XCTAssertEqual(arrows.first?.id, -1)
        XCTAssertTrue(arrows.contains { $0.id >= 10000 && $0.id < 20000 })
        XCTAssertLessThanOrEqual(arrows.count, 14)
    }

    func testWalkAndRunEstimatesAreDifferentWithoutInventingARecordedTime() {
        let estimates = ATHLTHExploreRouteMapPolicy.estimatedTimes(
            distanceKilometers: 4
        )
        XCTAssertEqual(estimates?.walk, 48 * 60)
        XCTAssertEqual(estimates?.run, 24 * 60)
        let published = ATHLTHExploreRouteMapPolicy.estimatedTimes(
            distanceKilometers: 4,
            publicWalkSeconds: 3250,
            publicRunSeconds: 1150
        )
        XCTAssertEqual(published?.walk, 3250)
        XCTAssertEqual(published?.run, 1150)
        XCTAssertNil(ATHLTHExploreRouteMapPolicy.estimatedTimes(
            distanceKilometers: 0
        ))
    }

    func testSurfaceIsSourceBoundAndUnknownIsNeverInvented() {
        let result = ATHLTHExploreRouteMapPolicy.surfaceLabel(
            percentages: ["asphalt": 70, "gravel": 30]
        )
        XCTAssertTrue(result.contains("70"))
        XCTAssertTrue(result.contains("30"))
        let unknown = ATHLTHExploreRouteMapPolicy.surfaceLabel(percentages: nil)
        XCTAssertFalse(unknown.contains("Asfalt"))
        XCTAssertFalse(unknown.contains("100"))
        XCTAssertEqual(
            ATHLTHExploreRouteMapPolicy.surfaceLabel(
                percentages: [:], publishedSummary: "Gravel and forest path"
            ),
            "Gravel and forest path"
        )
    }
}
