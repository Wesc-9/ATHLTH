import CoreLocation
import Foundation
import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHRouteDetailsPolicyTests: XCTestCase {
    func testLibraryMetricsHandleShortRoutesAndMissingElevation() {
        XCTAssertEqual(RouteCardPresentation.distance(0.35), "350 m")
        XCTAssertEqual(RouteCardPresentation.distance(.nan), "–")
        XCTAssertEqual(RouteCardPresentation.climb(0), ATHLTHLocalization.choose(english: "0 m", norwegian: "0 hm"))
        XCTAssertNil(RouteCardPresentation.climb(nil))
        XCTAssertNil(RouteCardPresentation.climb(-10))
        XCTAssertNil(RouteCardPresentation.climb(.infinity))
        XCTAssertEqual(RouteCardPresentation.duration(5, pace: 6), "30 min")
        XCTAssertEqual(RouteCardPresentation.duration(.infinity, pace: 6), "–")
    }

    func testLibraryCardShowsSinglePlaceOnlyOnce() {
        XCTAssertEqual(RouteCardPresentation.endpoints(start: "Lade", finish: "Lade"), "Lade")
        XCTAssertEqual(RouteCardPresentation.endpoints(start: "Lade", finish: nil), "Lade")
        XCTAssertNil(RouteCardPresentation.endpoints(start: "Min posisjon", finish: nil))
        XCTAssertNil(RouteCardPresentation.endpoints(start: "Lade", finish: "Lade", title: " lade "))
        XCTAssertEqual(RouteCardPresentation.endpoints(start: "Lade", finish: nil, title: "Kveldstur"), "Lade")
        let defaults = RouteCardPaces(workouts: [])
        XCTAssertEqual(defaults.walk, 12)
        XCTAssertEqual(defaults.run, 6)
    }

    func testLibraryRouteShapesMatchFilterMetadata() {
        XCTAssertEqual(RouteCardPresentation.documentedShape("CIRCUIT"), .loop)
        XCTAssertEqual(RouteCardPresentation.documentedShape("out_and_back"), .outAndBack)
        XCTAssertEqual(RouteCardPresentation.documentedShape("linear"), .pointToPoint)
        XCTAssertNil(RouteCardPresentation.documentedShape("unknown"))
    }

    private func route(
        coordinates: [RouteCoordinate],
        routeSource: String? = nil
    ) -> TrainingRoute {
        TrainingRoute(
            id: UUID(), ownerID: UUID(), title: "Testløype",
            visibility: .privateOnly,
            coordinates: coordinates,
            distanceKilometers: 5,
            elevationGainMeters: nil,
            importedFilename: nil,
            createdAt: Date(),
            routeSource: routeSource
        )
    }

    private func point(_ latitude: Double, _ longitude: Double,
                       _ elevation: Double?, _ sequence: Int) -> RouteCoordinate {
        RouteCoordinate(latitude: latitude, longitude: longitude,
                        altitude: elevation, sequence: sequence)
    }

    func testRouteHeroDoesNotRepeatAnUninformativeStartAndFinish() {
        XCTAssertNil(ATHLTHRouteHeroPresentation.endpointSubtitle(
            start: "Min posisjon", finish: "Min posisjon"
        ))
        XCTAssertNil(ATHLTHRouteHeroPresentation.endpointSubtitle(
            start: "  ", finish: "Mål"
        ))
        XCTAssertNil(ATHLTHRouteHeroPresentation.endpointSubtitle(
            start: nil, finish: "Mål"
        ))
    }

    func testRouteHeroKeepsUsefulStartAndFinishNames() {
        XCTAssertEqual(
            ATHLTHRouteHeroPresentation.endpointSubtitle(
                start: "Bø", finish: "Pizzafjøset"
            ),
            "Bø → Pizzafjøset"
        )
        XCTAssertEqual(
            ATHLTHRouteHeroPresentation.endpointSubtitle(
                start: "  Lade  ", finish: "  Lademoen "
            ),
            "Lade → Lademoen"
        )
    }

    func testRouteEndpointsPreferResolvedStreetAddressOverSavedPositionPlaceholder() {
        let coordinate = CLLocationCoordinate2D(latitude: 59.41, longitude: 9.07)
        XCTAssertEqual(
            ATHLTHRouteEndpointAddressPresentation.name(
                resolvedAddress: "Bøgata 12, Bø",
                storedName: "Min posisjon",
                coordinate: coordinate
            ),
            "Bøgata 12, Bø"
        )
    }

    func testRouteEndpointDoesNotCallCoordinatesMyPosition() {
        let coordinate = CLLocationCoordinate2D(latitude: 59.41, longitude: 9.07)
        XCTAssertEqual(
            ATHLTHRouteEndpointAddressPresentation.name(
                resolvedAddress: nil,
                storedName: "Min posisjon",
                coordinate: coordinate
            ),
            "59.41000, 9.07000"
        )
        XCTAssertEqual(
            ATHLTHRouteEndpointAddressPresentation.name(
                resolvedAddress: nil,
                storedName: "Torvgata 4, Bø",
                coordinate: coordinate
            ),
            "Torvgata 4, Bø"
        )
    }

    func testLegacyRouteJSONWithoutNewPropertiesDecodes() throws {
        let older = route(coordinates: [
            point(63.4, 10.4, nil, 0),
            point(63.5, 10.5, nil, 1)
        ])
        let data = try JSONEncoder().encode(older)
        var dict = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        dict.removeValue(forKey: "tags")
        dict.removeValue(forKey: "surfacePercentages")
        let legacyData = try JSONSerialization.data(withJSONObject: dict)
        let decoded = try JSONDecoder().decode(TrainingRoute.self, from: legacyData)
        XCTAssertNil(decoded.tags)
        XCTAssertNil(decoded.surfacePercentages)
        XCTAssertEqual(decoded.coordinates.count, 2)
    }

    func testKartverketSurfaceCodesAreLocalizedWithoutInventingPercentages() {
        let label = ATHLTHRouteDetailsPolicy.kartverketSurfaceLabel("1; 2; 3; 1; unknown")
        XCTAssertEqual(label, [
            ATHLTHLocalization.choose(english: "Asphalt/concrete", norwegian: "Asfalt/betong"),
            ATHLTHLocalization.choose(english: "Gravel", norwegian: "Grus"),
            ATHLTHLocalization.choose(english: "Natural ground", norwegian: "Naturlig grunn")
        ].joined(separator: " / "))
        XCTAssertFalse(label?.contains("%") ?? true)
        XCTAssertNil(ATHLTHRouteDetailsPolicy.kartverketSurfaceLabel("unknown"))
        XCTAssertNil(ATHLTHRouteDetailsPolicy.kartverketSurfaceLabel(nil))
    }

    func testKartverketSharesAndCompactOverview() {
        XCTAssertEqual(ATHLTHRouteDetailsPolicy.kartverketSurfacePercentages("asfalt/betong"), ["asphalt": 100])
        XCTAssertEqual(ATHLTHRouteDetailsPolicy.kartverketSurfacePercentages("grus 75%; asfalt/betong 25%"), ["gravel": 75, "asphalt": 25])
        XCTAssertEqual(ATHLTHRouteDetailsPolicy.kartverketSurfacePercentages("grus 60%; ukjent 40%"), ["gravel": 60])
        XCTAssertEqual(ATHLTHRouteDetailsPolicy.kartverketSurfacePercentages("grus; asfalt/betong"), [:])
        XCTAssertEqual(ATHLTHRouteDetailsPolicy.compactSurfaceLabel(["asphalt": 25, "gravel": 75]),
                       [ATHLTHRouteSurface.gravel.title, ATHLTHRouteSurface.asphalt.title].joined(separator: " / "))
        XCTAssertEqual(ATHLTHRouteDetailsPolicy.compactSurfaceLabel(["asphalt": 100]), ATHLTHRouteSurface.asphalt.title)
    }

    func testUnspecifiedSurfaceStaysUnknown() {
        XCTAssertEqual(ATHLTHRouteDetailsPolicy.cleanedSurfaces([:]), [:])
        XCTAssertEqual(ATHLTHRouteDetailsPolicy.unclassifiedPercent([:]), 100)
        XCTAssertEqual(ATHLTHRouteDetailsPolicy.cleanedSurfaces(
            ["asphalt": 70, "trail": 20]
        ), ["asphalt": 70, "trail": 20])
        XCTAssertEqual(ATHLTHRouteDetailsPolicy.unclassifiedPercent(
            ["asphalt": 70, "trail": 20]
        ), 10)
    }

    func testSurfaceTotalsNeverExceed100AndUnknownKeysAreDropped() {
        let result = ATHLTHRouteDetailsPolicy.cleanedSurfaces([
            "asphalt": 80, "gravel": 80,
            "invented": 40, "trail": -5
        ])
        XCTAssertEqual(result.values.reduce(0, +), 100)
        XCTAssertNil(result["invented"])
        XCTAssertEqual(ATHLTHRouteDetailsPolicy.unclassifiedPercent(result), 0)
    }

    func testTagCleaningDeduplicatesAndBounds() {
        XCTAssertEqual(
            ATHLTHRouteDetailsPolicy.cleanedTags(
                [" Intervall ", "intervall", "Utsikt", "", "  "]
            ),
            ["Intervall", "Utsikt"]
        )
        XCTAssertEqual(
            ATHLTHRouteDetailsPolicy.cleanedTags((0..<15).map { "Tag\($0)" }).count,
            8
        )
    }

    func testElevationNotInventedForRoutesWithoutAltitude() {
        let route = route(coordinates: [
            point(63.4, 10.4, nil, 0),
            point(63.41, 10.41, nil, 1)
        ])
        XCTAssertTrue(ATHLTHRouteDetailsPolicy.elevationSamples(route).isEmpty)
    }

    func testAvailableElevationOrderedByGPSSequence() {
        let route = route(coordinates: [
            point(63.41, 10.41, 160, 1),
            point(63.4, 10.4, 130, 0),
            point(63.42, 10.42, 145, 2)
        ])
        XCTAssertEqual(ATHLTHRouteDetailsPolicy.elevationSamples(route),
                       [130, 160, 145])
        let change = try? XCTUnwrap(
            ATHLTHRouteDetailsPolicy.ascentDescent([130, 160, 145])
        )
        XCTAssertEqual(change?.ascent, 30)
        XCTAssertEqual(change?.descent, 15)
    }

    func testRouteTypeUsesGeometryAndExplicitOutAndBackSource() {
        let first = point(63.40, 10.40, nil, 0)
        let second = point(63.41, 10.41, nil, 1)
        let last = point(63.40, 10.40, nil, 2)
        XCTAssertEqual(
            ATHLTHRouteDetailsPolicy.shape(route(coordinates: [first, second, last],
                                                  routeSource: "apple_maps_walking_out_and_back")),
            .outAndBack
        )
        XCTAssertEqual(
            ATHLTHRouteDetailsPolicy.shape(route(coordinates: [first, second])),
            .pointToPoint
        )
    }

    func testEstimatesAreApproximateAndNeverMadeUpForZeroDistance() {
        XCTAssertNil(ATHLTHRouteDetailsPolicy.estimateSeconds(
            distanceKilometers: 0, running: true
        ))
        XCTAssertEqual(ATHLTHRouteDetailsPolicy.estimateSeconds(
            distanceKilometers: 5, running: false
        ), 3_600)
        XCTAssertEqual(ATHLTHRouteDetailsPolicy.estimateSeconds(
            distanceKilometers: 5, running: true
        ), 1_800)
    }

    func testRouteLengthFiltersHaveNonoverlappingBoundaries() {
        typealias Length = ATHLTHRouteBrowseCriteria.Length
        XCTAssertTrue(Length.short.matches(4.999))
        XCTAssertFalse(Length.short.matches(5))
        XCTAssertTrue(Length.medium.matches(5))
        XCTAssertTrue(Length.medium.matches(9.999))
        XCTAssertFalse(Length.medium.matches(10))
        XCTAssertTrue(Length.long.matches(10))
        XCTAssertFalse(Length.long.matches(.infinity))
        XCTAssertFalse(Length.short.matches(0))
    }

    func testRouteFiltersCombineAndDoNotGuessUnknownSurface() {
        var value = route(coordinates: [point(63.4, 10.4, nil, 0), point(63.41, 10.41, nil, 1)])
        var criteria = ATHLTHRouteBrowseCriteria()
        criteria.length = .medium
        criteria.direction = .oneWay
        XCTAssertTrue(criteria.matches(value))
        criteria.surface = .gravel
        XCTAssertFalse(criteria.matches(value))
        value.surfacePercentages = ["asphalt": 30, "gravel": 70]
        XCTAssertTrue(criteria.matches(value))
        criteria.direction = .returnTrip
        XCTAssertFalse(criteria.matches(value))
        XCTAssertTrue(ATHLTHRouteBrowseCriteria.documentedSurface("1; 2", matches: .gravel, kartverket: true))
        XCTAssertFalse(ATHLTHRouteBrowseCriteria.documentedSurface("unknown", matches: .asphalt, kartverket: false))
    }
}
