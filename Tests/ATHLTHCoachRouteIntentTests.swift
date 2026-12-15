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

    func testNorwegianNatureDistanceRangePreservesBothBounds() {
        for text in ["Ønsker løype i naturen på rundt 3-5km", "3 til 5 km i naturen", "mellom 3 og 5 km i naturen", "3 km–5 km i naturen"] {
            let brief = ATHLTHCoachRouteIntent.initialBrief(from: text)
            XCTAssertEqual(brief.distanceKilometers, 3, text)
            XCTAssertEqual(brief.maximumDistanceKilometers, 5, text)
            XCTAssertEqual(brief.setting, .quietNature, text)
            XCTAssertEqual(brief.targetMeters, 4_000, text)
        }
    }

    func testDecimalRangeAndExplicitPace() {
        let brief = ATHLTHCoachRouteIntent.initialBrief(from: "Løperute 3,2–4,7 km, tempo 5:30 min/km")
        XCTAssertEqual(brief.distanceKilometers, 3.2)
        XCTAssertEqual(brief.maximumDistanceKilometers, 4.7)
        XCTAssertEqual(brief.paceMinutesPerKilometer, 5.5)
        XCTAssertFalse(brief.useDuration)
    }

    func testUpperBoundOnlyDoesNotInventLowerBound() {
        let brief = ATHLTHCoachRouteIntent.initialBrief(from: "Finn en løype på maks 5 km")
        XCTAssertEqual(brief.distanceKilometers, 0)
        XCTAssertEqual(brief.maximumDistanceKilometers, 5)
    }

    func testModelCannotOverrideExplicitSurfaceShapeOrRange() {
        let input = "Rundtur på grus 3–5 km"
        let local = ATHLTHCoachRouteIntent.initialBrief(from: input)
        let patch = ATHLTHCoachRouteIntent.PreferencePatch(
            distanceFrom: 5, distanceTo: 5, surface: "asphalt", routeShape: "oneWay"
        )
        let result = ATHLTHCoachRouteIntent.applying(patch, to: local, input: input)
        XCTAssertEqual(result.distanceKilometers, 3)
        XCTAssertEqual(result.maximumDistanceKilometers, 5)
        XCTAssertEqual(result.surface, .gravel)
        XCTAssertEqual(result.routeShape, .loop)
    }

    func testStartRadiusAloneCannotBecomeWorkoutLength() {
        let input = "Start innenfor 4,5 km"
        let local = ATHLTHCoachRouteIntent.initialBrief(from: input)
        let patch = ATHLTHCoachRouteIntent.PreferencePatch(distanceFrom: 2, startRadiusKilometers: 2)
        let result = ATHLTHCoachRouteIntent.applying(patch, to: local, input: input)
        XCTAssertEqual(result.distanceKilometers, local.distanceKilometers)
        XCTAssertEqual(result.startRadiusKilometers, 4.5)
        XCTAssertEqual(result.startMode, .nearby)
    }

    func testLocalModelCannotCollapseExplicitRange() throws {
        let input = "Ønsker løype i naturen på rundt 3-5km"
        let local = ATHLTHCoachRouteIntent.initialBrief(from: input)
        let patch = try XCTUnwrap(ATHLTHCoachRouteIntent.decodePatch(
            #"{"distanceFrom":5,"distanceTo":5,"surface":"path","routeShape":"loop","surroundings":["forest"]}"#
        ))
        let result = ATHLTHCoachRouteIntent.applying(patch, to: local, input: input)
        XCTAssertEqual(result.distanceKilometers, 3)
        XCTAssertEqual(result.maximumDistanceKilometers, 5)
        XCTAssertEqual(result.surface, .path)
        XCTAssertEqual(result.routeShape, .loop)
        XCTAssertEqual(result.surroundings, [.forest])
    }

    func testInvalidModelValuesDoNotReplaceValidPreferences() throws {
        var local = ATHLTHCoachRouteBrief()
        local.routeShape = .loop
        local.distanceKilometers = 4
        let patch = try XCTUnwrap(ATHLTHCoachRouteIntent.decodePatch(
            #"{"distanceFrom":-2,"paceMinutesPerKilometer":99,"routeShape":"unknown","surface":"unknown"}"#
        ))
        XCTAssertEqual(ATHLTHCoachRouteIntent.applying(patch, to: local, input: "rolig rute"), local)
        XCTAssertNil(ATHLTHCoachRouteIntent.decodePatch("not JSON"))
    }

    func testStartRadiusIsNotRouteLength() {
        let brief = ATHLTHCoachRouteIntent.initialBrief(from: "Løype 3–5 km innenfor 2 km")
        XCTAssertEqual(brief.distanceKilometers, 3)
        XCTAssertEqual(brief.maximumDistanceKilometers, 5)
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
    func testModelCannotChangeExplicitGait() {
        let prompt = "Finn en løperute på 5 km"
        var original = ATHLTHCoachRouteBrief()
        original.selectActivity(.walking)
        let local = ATHLTHCoachRouteIntent.initialBrief(from: prompt, preserving: original)
        XCTAssertEqual(local.activity, .running)
        let patch = ATHLTHCoachRouteIntent.PreferencePatch(activity: "walking", hikePreference: "forest")
        let result = ATHLTHCoachRouteIntent.applying(patch, to: local, input: prompt)
        XCTAssertEqual(result.activity, .running)
        XCTAssertNil(result.hikePreference)
    }
}
