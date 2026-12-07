import XCTest
@testable import ATHLTH

final class ATHLTHCoachRouteIntentTests: XCTestCase {
    func testUnderstandsNorwegianRequestWithoutPretendingToHaveRoute() {
        let prompt = "Kan du lage en løperute på 7,5 km grus nær sentrum?"
        XCTAssertTrue(ATHLTHCoachRouteIntent.isRequest(prompt))
        let brief = ATHLTHCoachRouteIntent.initialBrief(from: prompt)
        XCTAssertEqual(brief.distanceKilometers, 7.5)
        XCTAssertEqual(brief.surface, .gravel)
        XCTAssertEqual(brief.setting, .central)
    }

    func testTimeOnlyAndNearbyStart() {
        let prompt = "Finn en rute i nærheten, 45 minutter på sti"
        XCTAssertTrue(ATHLTHCoachRouteIntent.isRequest(prompt))
        let brief = ATHLTHCoachRouteIntent.initialBrief(from: prompt)
        XCTAssertFalse(brief.useDistance)
        XCTAssertTrue(brief.useDuration)
        XCTAssertEqual(brief.durationMinutes, 45)
        XCTAssertEqual(brief.startMode, .nearby)
        XCTAssertEqual(brief.surface, .path)
    }

    func testNotTriggeredForUnrelatedOrCyclingRequest() {
        XCTAssertFalse(ATHLTHCoachRouteIntent.isRequest("Hva er ruten min i dag?"))
        XCTAssertFalse(ATHLTHCoachRouteIntent.isRequest("Lag en sykkelrute"))
    }

    func testRefinementPreservesUnmentionedPreferences() {
        var initial = ATHLTHCoachRouteBrief()
        initial.startMode = .nearby
        initial.startRadiusKilometers = 10
        initial.routeShape = .loop
        initial.distanceKilometers = 5
        initial.maximumDistanceKilometers = 8
        initial.elevation = .hilly
        let updated = ATHLTHCoachRouteIntent.initialBrief(from: "Mer sti og mindre asfalt", preserving: initial)
        XCTAssertEqual(updated.surface, .path)
        XCTAssertEqual(updated.startMode, .nearby)
        XCTAssertEqual(updated.startRadiusKilometers, 10)
        XCTAssertEqual(updated.routeShape, .loop)
        XCTAssertEqual(updated.distanceKilometers, 5)
        XCTAssertEqual(updated.maximumDistanceKilometers, 8)
        XCTAssertEqual(updated.elevation, .hilly)
    }

    func testNatureRequestAwayFromCityDoesNotSelectCentralSetting() {
        let brief = ATHLTHCoachRouteIntent.initialBrief(from: "Finn en rute bort fra sentrum i skog og ved vann")
        XCTAssertEqual(brief.setting, .quietNature)
        XCTAssertTrue(brief.surroundings.contains(.forest))
        XCTAssertTrue(brief.surroundings.contains(.water))
        XCTAssertTrue(brief.prefersNatureRoute)
    }

    func testExplicitDistanceReplacesPreviousRange() {
        var initial = ATHLTHCoachRouteBrief()
        initial.distanceKilometers = 5
        initial.maximumDistanceKilometers = 10
        let result = ATHLTHCoachRouteIntent.initialBrief(from: "7 km", preserving: initial)
        XCTAssertEqual(result.distanceKilometers, 7)
        XCTAssertNil(result.maximumDistanceKilometers)
    }

    func testRejectsMissingLengthAndTime() {
        var brief = ATHLTHCoachRouteBrief()
        brief.useDistance = false
        brief.useDuration = false
        XCTAssertNotNil(brief.validationMessage)
    }

    func testDurationToDistanceUsesChosenPace() {
        var brief = ATHLTHCoachRouteBrief()
        brief.useDistance = false
        brief.useDuration = true
        brief.durationMinutes = 30
        brief.paceMinutesPerKilometer = 6
        XCTAssertEqual(brief.targetMeters, 5000)
    }
}
