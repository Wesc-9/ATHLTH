import CoreLocation
import MapKit
import XCTest
@testable import ATHLTH

final class ATHLTHExploreRoutePolicyTests: XCTestCase {

    func testGradeColorsUseMeasuredAltitudeAndReverseDirection() {
        let points = [
            RouteCoordinate(latitude: 63.43, longitude: 10.39, altitude: 20, sequence: 0),
            RouteCoordinate(latitude: 63.431, longitude: 10.39, altitude: 30, sequence: 1),
            RouteCoordinate(latitude: 63.432, longitude: 10.39, altitude: 40, sequence: 2)
        ]
        var route = TrainingRoute(id: UUID(), ownerID: UUID(), title: "Grade",
            visibility: .privateOnly, coordinates: points, distanceKilometers: 0.22,
            elevationGainMeters: 20, importedFilename: nil, createdAt: Date())
        let forward = ExploreRouteMapStylePolicy.gradeSegments(route, reversed: false)
        let reverse = ExploreRouteMapStylePolicy.gradeSegments(route, reversed: true)
        XCTAssertEqual(forward.count, 2)
        XCTAssertEqual(reverse.count, 2)
        XCTAssertTrue(forward.allSatisfy { $0.gradient > 6 })
        XCTAssertTrue(reverse.allSatisfy { $0.gradient < -6 })
        route.coordinates = [
            points[0],
            RouteCoordinate(latitude: 63.431, longitude: 10.39, altitude: nil, sequence: 1),
            points[2]
        ]
        XCTAssertTrue(ExploreRouteMapStylePolicy.gradeSegments(route, reversed: false).isEmpty)
    }

    func testRouteConditionsSampleEndpointsAndDistanceAlongSegments() throws {
        let route = TrainingRoute(id: UUID(), ownerID: UUID(), title: "Conditions",
            visibility: .privateOnly, coordinates: [
                RouteCoordinate(latitude: 63.43, longitude: 10.39, altitude: nil, sequence: 0),
                RouteCoordinate(latitude: 63.431, longitude: 10.39, altitude: nil, sequence: 1),
                RouteCoordinate(latitude: 63.432, longitude: 10.39, altitude: nil, sequence: 2)
            ], distanceKilometers: 0.22, elevationGainMeters: nil, importedFilename: nil, createdAt: Date())
        let samples = ExploreRouteConditionsPolicy.samples(route)
        XCTAssertEqual(samples.count, 3)
        XCTAssertEqual(samples.first?.latitude, 63.43)
        XCTAssertEqual(samples.last?.latitude, 63.432)
        let onRoute = CLLocationCoordinate2D(latitude: 63.4305, longitude: 10.39)
        XCTAssertLessThan(try XCTUnwrap(ExploreRouteConditionsPolicy.distance(onRoute, to: route)), 2)
        let away = CLLocationCoordinate2D(latitude: 63.4305, longitude: 10.41)
        XCTAssertGreaterThan(try XCTUnwrap(ExploreRouteConditionsPolicy.distance(away, to: route)), 500)
    }

    func testSelectedPolylineRejectsCollapsedLoopButAcceptsClosedTrack() {
        let start = CLLocationCoordinate2D(latitude: 63.43, longitude: 10.39)
        let turn = CLLocationCoordinate2D(latitude: 63.44, longitude: 10.40)
        XCTAssertFalse(ATHLTHExploreRoutePolicy.hasVisibleGeometry([]))
        XCTAssertFalse(ATHLTHExploreRoutePolicy.hasVisibleGeometry([start, start]))
        XCTAssertTrue(ATHLTHExploreRoutePolicy.hasVisibleGeometry([start, turn, start]))
    }

    func testHeatmapOnlyUsesPublicRoutesWithoutHiddenEndpoints() {
        let owner = UUID()
        var route = TrainingRoute(id: UUID(), ownerID: owner, title: "Public route",
            visibility: .publicProfile, coordinates: [], distanceKilometers: 4,
            elevationGainMeters: nil, importedFilename: nil, createdAt: Date())
        XCTAssertTrue(ExploreHeatmapPolicy.canShow(route))
        route.visibility = .privateOnly
        XCTAssertFalse(ExploreHeatmapPolicy.canShow(route))
        route.visibility = .friends
        XCTAssertFalse(ExploreHeatmapPolicy.canShow(route))
        route.visibility = .publicProfile
        route.hideSharedStartNearHome = true
        XCTAssertFalse(ExploreHeatmapPolicy.canShow(route))
        route.hideSharedStartNearHome = false
        route.hideSharedEndNearHome = true
        XCTAssertFalse(ExploreHeatmapPolicy.canShow(route))
        route.hideSharedEndNearHome = false
        route.sharedSourceRouteID = UUID()
        XCTAssertFalse(ExploreHeatmapPolicy.canShow(route))
    }

    func testHeatmapUsesBoundedPopularityBands() {
        XCTAssertEqual(ExploreHeatmapPolicy.band(0), 0)
        XCTAssertEqual(ExploreHeatmapPolicy.band(2), 0)
        XCTAssertEqual(ExploreHeatmapPolicy.band(3), 1)
        XCTAssertEqual(ExploreHeatmapPolicy.band(9), 1)
        XCTAssertEqual(ExploreHeatmapPolicy.band(10), 2)
        XCTAssertEqual(ExploreHeatmapPolicy.band(29), 2)
        XCTAssertEqual(ExploreHeatmapPolicy.band(30), 3)
        XCTAssertEqual(ExploreHeatmapPolicy.band(100000), 3)
    }

    func testCatalogMemoReusesResultsAcrossCameraAndSelectionUpdates() {
        let memo = ExploreRouteRevisionMemo<[Int]>()
        var builds = 0
        for _ in 0..<100 {
            XCTAssertEqual(memo.value(for: "account-A|revision-1|filters-A") {
                builds += 1
                return [1, 2, 3]
            }, [1, 2, 3])
        }
        XCTAssertEqual(builds, 1)
        XCTAssertEqual(memo.value(for: "account-A|revision-2|filters-A") {
            builds += 1
            return [4]
        }, [4])
        XCTAssertEqual(memo.value(for: "account-B|revision-2|filters-A") {
            builds += 1
            return [5]
        }, [5])
        XCTAssertEqual(builds, 3)
        memo.clear()
        XCTAssertEqual(memo.value(for: "account-B|revision-2|filters-A") {
            builds += 1
            return [6]
        }, [6])
        XCTAssertEqual(builds, 4)
    }

    func testSelectedGeometryIsBoundedAndReversibleWithoutMutatingRoute() {
        let points = (0..<2000).map { index in
            RouteCoordinate(latitude: 63.4 + Double(index) * 0.000001,
                            longitude: 10.4 + sin(Double(index) * 0.05) * 0.001,
                            altitude: nil, sequence: index)
        }
        let route = TrainingRoute(id: UUID(), ownerID: UUID(), title: "Dense route",
            visibility: .privateOnly, coordinates: points, distanceKilometers: 8,
            elevationGainMeters: nil, importedFilename: nil, createdAt: Date())
        let geometry = ExploreSelectedGeometry(route: route)
        XCTAssertLessThanOrEqual(geometry.forward.count, 600)
        XCTAssertEqual(geometry.reverse.count, geometry.forward.count)
        XCTAssertEqual(geometry.forward.first?.latitude, points.first?.latitude)
        XCTAssertEqual(geometry.reverse.first?.latitude, points.last?.latitude)
        XCTAssertLessThanOrEqual(geometry.forwardCues.count, 6)
        XCTAssertLessThanOrEqual(geometry.paintedForward.count, geometry.forward.count * 3)
        XCTAssertEqual(geometry.paintedForward.first?.latitude, points.first?.latitude)
        XCTAssertEqual(geometry.paintedReverse.first?.latitude, points.last?.latitude)
        XCTAssertLessThanOrEqual(geometry.reverseCues.count, 6)
        XCTAssertEqual(geometry.forwardCues.first?.id, -1)
        XCTAssertEqual(geometry.reverseCues.first?.id, -1)
        XCTAssertEqual(route.coordinates.count, 2000)
    }

    func testPaintRoundingPreservesEndpointsAndBoundsCornerCut() {
        let source = [
            CLLocationCoordinate2D(latitude: 63.43, longitude: 10.39),
            CLLocationCoordinate2D(latitude: 63.431, longitude: 10.39),
            CLLocationCoordinate2D(latitude: 63.431, longitude: 10.392)
        ]
        let painted = ATHLTHExploreRoutePolicy.roundedPaintPoints(source)
        XCTAssertEqual(painted.count, 5)
        XCTAssertEqual(painted.first?.latitude, source.first?.latitude)
        XCTAssertEqual(painted.last?.longitude, source.last?.longitude)
        let corner = MKMapPoint(source[1])
        XCTAssertTrue(painted[1...3].allSatisfy { MKMapPoint($0).distance(to: corner) <= 10.1 })
        XCTAssertTrue(painted.allSatisfy(CLLocationCoordinate2DIsValid))
        XCTAssertEqual(source.count, 3)
    }

    func testPaintRoundingDoesNotRoundStraightLinesOrHairpins() {
        let a = CLLocationCoordinate2D(latitude: 63.43, longitude: 10.39)
        let b = CLLocationCoordinate2D(latitude: 63.431, longitude: 10.39)
        let c = CLLocationCoordinate2D(latitude: 63.432, longitude: 10.39)
        XCTAssertEqual(ATHLTHExploreRoutePolicy.roundedPaintPoints([a, b, c]).count, 3)
        XCTAssertEqual(ATHLTHExploreRoutePolicy.roundedPaintPoints([a, b, a]).count, 3)
    }

    func testFastPreviewAndBackgroundUpgradePreserveEndpoints() async {
        let source = (0..<5_000).map { index in
            CLLocationCoordinate2D(latitude: 63.4 + Double(index) * 0.000001,
                longitude: 10.4 + sin(Double(index) * 0.04) * 0.001)
        }
        let quick = ATHLTHExploreRoutePolicy.quickDisplayPoints(source, maximum: 160)
        XCTAssertEqual(quick.count, 160)
        XCTAssertEqual(quick.first?.latitude, source.first?.latitude)
        XCTAssertEqual(quick.last?.longitude, source.last?.longitude)
        let detailed = await ATHLTHExploreRoutePolicy.preparedDisplayPoints(source, maximum: 600)
        XCTAssertLessThanOrEqual(detailed.count, 600)
        XCTAssertEqual(detailed.first?.latitude, source.first?.latitude)
        XCTAssertEqual(detailed.last?.longitude, source.last?.longitude)
        XCTAssertEqual(source.count, 5_000)
    }

    func testGeometryBudgetPreservesEndPointsAndSharpTurn() {
        let coordinates = (0..<401).map { index -> CLLocationCoordinate2D in
            if index <= 200 {
                return CLLocationCoordinate2D(
                    latitude: 63.4,
                    longitude: 10.4 + Double(index) * 0.00001
                )
            }
            return CLLocationCoordinate2D(
                latitude: 63.4 + Double(index - 200) * 0.00001,
                longitude: 10.402
            )
        }

        let overview = ATHLTHExploreRoutePolicy.displayPoints(
            coordinates, maximum: 48
        )
        XCTAssertLessThanOrEqual(overview.count, 48)
        XCTAssertEqual(overview.first?.longitude, coordinates.first?.longitude)
        XCTAssertEqual(overview.last?.latitude, coordinates.last?.latitude)
        XCTAssertTrue(overview.contains {
            abs($0.latitude - 63.4) < 0.000001 &&
            abs($0.longitude - 10.402) < 0.000001
        })
    }

    func testLoopVersusPointToPoint() {
        let start = CLLocationCoordinate2D(latitude: 63.4, longitude: 10.4)
        let finish = CLLocationCoordinate2D(latitude: 63.4, longitude: 10.401)
        XCTAssertTrue(ATHLTHExploreRoutePolicy.isLoop([start, start]))
        XCTAssertFalse(ATHLTHExploreRoutePolicy.isLoop([start, finish]))
    }

    func testReversingAWorkoutDoesNotChangeSavedSource() {
        let points = [
            RouteCoordinate(latitude: 63.4, longitude: 10.4, altitude: nil, sequence: 0),
            RouteCoordinate(latitude: 63.5, longitude: 10.5, altitude: nil, sequence: 1)
        ]
        let route = TrainingRoute(
            id: UUID(), ownerID: UUID(), title: "Utendørs runde",
            visibility: .publicProfile, coordinates: points,
            distanceKilometers: 4.0, elevationGainMeters: 120,
            importedFilename: nil, createdAt: Date(),
            startName: "A", endName: "B"
        )

        let reversed = ATHLTHExploreRoutePolicy.reversedForWorkout(route)
        XCTAssertEqual(reversed.id, route.id)
        XCTAssertEqual(reversed.coordinates.first?.longitude, points.last?.longitude)
        XCTAssertEqual(reversed.coordinates.last?.sequence, 1)
        XCTAssertEqual(reversed.startName, "B")
        XCTAssertEqual(reversed.endName, "A")
        XCTAssertEqual(route.coordinates.first?.longitude, points.first?.longitude)
    }

    func testClusteringWith100500And1000Routes() {
        let region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 63.42, longitude: 10.4),
            span: MKCoordinateSpan(latitudeDelta: 0.4, longitudeDelta: 0.4)
        )
        for count in [100, 500, 1_000, 5_000] {
            let centers = (0..<count).map { index in
                ATHLTHExploreRoutePolicy.Center(
                    id: UUID(),
                    latitude: 63.38 + Double(index % 50) * 0.001,
                    longitude: 10.36 + Double(index / 50) * 0.001
                )
            }
            let clusters = ATHLTHExploreRoutePolicy.clusters(
                centers, region: region
            )
            XCTAssertEqual(clusters.reduce(0) { $0 + $1.count }, count)
            XCTAssertLessThan(clusters.count, count)
            XCTAssertEqual(Set(clusters.flatMap(\.routeIDs)).count, count)
        }
    }

    func testDenseRouteOverviewBudgetAt1000Tracks() {
        let source = (0..<1_000).map { index in
            CLLocationCoordinate2D(
                latitude: 63.4 + Double(index) * 0.000001,
                longitude: 10.4 + sin(Double(index) * 0.04) * 0.001
            )
        }
        measure {
            for _ in 0..<100 {
                let simplified = ATHLTHExploreRoutePolicy.displayPoints(
                    source, maximum: 160
                )
                XCTAssertLessThanOrEqual(simplified.count, 160)
            }
        }
    }
}

final class ATHLTHRouteGhostTemplateTests: XCTestCase {
    func testTemplateRetainsDirectionAndDoesNotDuplicateOrRestoreDeletedRoute() throws {
        let route = TrainingRoute(
            id: UUID(), ownerID: UUID(), title: "Test route",
            visibility: .publicProfile, coordinates: (0..<10).map {
                RouteCoordinate(latitude: 63.4 + Double($0) * 0.001,
                                longitude: 10.4, altitude: nil, sequence: $0)
            }, distanceKilometers: 1, elevationGainMeters: 0,
            importedFilename: nil, createdAt: Date(), startName: "A", endName: "B"
        )
        let reverse = ATHLTHExploreRoutePolicy.reversedForWorkout(route)
        let link = try XCTUnwrap(ATHLTHRouteGhostTemplate.matchingLibraryRoute(reverse, in: [route]))
        XCTAssertTrue(link.reversed)
        let template = ATHLTHRouteGhostTemplate(id: UUID(), name: "Reverse", routeID: link.id,
            reversed: link.reversed, durationSeconds: 300, strategy: .even)
        XCTAssertEqual(template.resolve(in: [route])?.coordinates.first?.latitude,
                       reverse.coordinates.first?.latitude)
        XCTAssertNil(template.resolve(in: []))
        XCTAssertNil(ATHLTHRouteGhostTemplate.matchingLibraryRoute(route, in: []))
    }
}
