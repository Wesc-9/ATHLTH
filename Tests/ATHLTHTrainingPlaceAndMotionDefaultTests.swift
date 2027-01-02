import CoreLocation
import MapKit
import XCTest
@testable import ATHLTH

final class ATHLTHNearbyTrainingPlacePolicyTests: XCTestCase {
    func testAFitnessCenterCountsEvenWhenTheNameIsOnlyTheChain() {
        XCTAssertTrue(ATHLTHNearbyTrainingPlacePolicy.accepts(name: "Spenst Bø", category: .fitnessCenter))
        XCTAssertTrue(ATHLTHNearbyTrainingPlacePolicy.accepts(name: "Idrettshallen", category: nil))
        XCTAssertTrue(ATHLTHNearbyTrainingPlacePolicy.accepts(name: "SATS", category: nil))
        XCTAssertTrue(ATHLTHNearbyTrainingPlacePolicy.looksLikeTrainingPlace("Svømmehall"))
        XCTAssertTrue(ATHLTHNearbyTrainingPlacePolicy.looksLikeTrainingPlace("Athletics track"))
        XCTAssertTrue(ATHLTHNearbyTrainingPlacePolicy.looksLikeTrainingPlace("Sports hall"))
        XCTAssertTrue(ATHLTHNearbyTrainingPlacePolicy.looksLikeTrainingPlace("City Stadium"))
    }

    func testTheSearchIsNotOnlyNorwegianWords() {
        let queries = ATHLTHNearbyTrainingPlacePolicy.nameQueries.map { $0.lowercased() }
        XCTAssertTrue(queries.contains("gym"))
        XCTAssertTrue(queries.contains("treningssenter"))
        XCTAssertTrue(queries.contains("athletics track"))
        XCTAssertTrue(queries.contains("friidrettsbane"))
        XCTAssertTrue(queries.contains("stadium"))
        XCTAssertTrue(queries.contains("idrettshall"))
        XCTAssertTrue(ATHLTHNearbyTrainingPlacePolicy.trainingCategories.contains(.fitnessCenter))
        XCTAssertTrue(ATHLTHNearbyTrainingPlacePolicy.trainingCategories.contains(.stadium))
        XCTAssertTrue(ATHLTHNearbyTrainingPlacePolicy.trainingCategories.contains(.swimming))
        XCTAssertTrue(ATHLTHNearbyTrainingPlacePolicy.accepts(
            name: "Spenst Bø", category: nil, fromCategorySearch: true
        ))
        XCTAssertFalse(ATHLTHNearbyTrainingPlacePolicy.accepts(
            name: "Spenst Bø", category: nil, fromCategorySearch: false
        ))
    }

    func testFoodAndShopsAreNotTrainingPlaces() {
        XCTAssertFalse(ATHLTHNearbyTrainingPlacePolicy.accepts(name: "Treningsbaren", category: .restaurant))
        XCTAssertFalse(ATHLTHNearbyTrainingPlacePolicy.accepts(name: "Fitness Cafe", category: .cafe))
        XCTAssertFalse(ATHLTHNearbyTrainingPlacePolicy.accepts(name: "Gvarv park", category: .park))
        XCTAssertFalse(ATHLTHNearbyTrainingPlacePolicy.accepts(name: "   ", category: .fitnessCenter))
    }

    func testAnEmptyRingKeepsLookingFurtherOut() {
        XCTAssertTrue(ATHLTHNearbyTrainingPlacePolicy.shouldWiden(foundInRing: 0, ring: 0))
        XCTAssertTrue(ATHLTHNearbyTrainingPlacePolicy.shouldWiden(foundInRing: 0, ring: 1))
        XCTAssertFalse(ATHLTHNearbyTrainingPlacePolicy.shouldWiden(foundInRing: 0, ring: 2))
        XCTAssertFalse(ATHLTHNearbyTrainingPlacePolicy.shouldWiden(foundInRing: 2, ring: 0))
        XCTAssertEqual(ATHLTHNearbyTrainingPlacePolicy.radiiMeters.first, 25_000)
        XCTAssertGreaterThan(ATHLTHNearbyTrainingPlacePolicy.radiiMeters.last ?? 0, 12_000)
    }
}

final class ATHLTHTripWarmupTests: XCTestCase {
    func testARealTripBecomesAWalkOrAnEasyRun() {
        XCTAssertNil(ATHLTHTripWarmup.plan(placeName: "Spenst", distanceMeters: 40, running: false, norwegian: true))
        let walk = try XCTUnwrap(ATHLTHTripWarmup.plan(
            placeName: "Spenst", distanceMeters: 2_000, running: false, norwegian: true))
        XCTAssertEqual(walk.title, "Til Spenst")
        XCTAssertTrue(walk.walking)
        XCTAssertEqual(walk.durationSeconds, 1_440, accuracy: 0.1)
        let run = try XCTUnwrap(ATHLTHTripWarmup.plan(
            placeName: "Spenst", distanceMeters: 2_000, running: true, norwegian: false))
        XCTAssertEqual(run.title, "To Spenst")
        XCTAssertFalse(run.walking)
        XCTAssertEqual(run.durationSeconds, 780, accuracy: 0.1)
    }

    func testTheJourneyStaysAndDoesNotChooseTheSport() {
        XCTAssertEqual(ATHLTHTripWarmup.blockTag, "trip-warmup")
        var trip = WorkoutTemplateBlock(
            sequence: 0, kind: .run, title: "Til Spenst", exerciseSlug: nil,
            distanceMeters: 1_200, repetitions: nil, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .warmup
        )
        trip.cardioActivity = .walking
        trip.routeID = UUID()
        trip.activityTag = ATHLTHTripWarmup.blockTag
        XCTAssertTrue(ATHLTHTripWarmup.isJourney(trip))
        let alone = ATHLTHUnifiedActivityProfile(blocks: [trip], fallbackKind: .custom)
        XCTAssertEqual(alone.category, "custom")
        XCTAssertEqual(alone.workoutKind, .custom)
        let execution = ATHLTHUnifiedActivityProfile(
            blocks: [trip], fallbackKind: .custom, includesSupportingPhases: true
        )
        XCTAssertEqual(execution.category, "custom")

        var lift = WorkoutTemplateBlock(
            sequence: 1, kind: .exercise, title: "Knebøy", exerciseSlug: nil,
            distanceMeters: nil, repetitions: 8, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main
        )
        let mixed = ATHLTHUnifiedActivityProfile(
            blocks: [trip, lift], fallbackKind: .custom, includesSupportingPhases: true
        )
        XCTAssertEqual(mixed.category, "strength")
        XCTAssertEqual(mixed.workoutKind, .strength)

        var session = PlannedSession(
            id: UUID(), title: "Økt", kind: .strength, scheduledStart: nil,
            durationMinutes: 45, targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil, routeID: nil, exercises: [], notes: nil
        )
        session.workoutBlocks = [trip, lift]
        XCTAssertFalse(ATHLTHHybridWorkoutLaunchPlan.isCandidate(session))
        XCTAssertNil(ATHLTHTripWarmup.navigationRouteID(
            blocks: [trip, lift], selectedRouteID: trip.routeID, workoutKind: .strength
        ))
    }

    func testTheEnduranceRecorderFollowsTheTripWithoutStealingAnotherRoute() {
        var trip = WorkoutTemplateBlock(
            sequence: 0, kind: .run, title: "Til banen", exerciseSlug: nil,
            distanceMeters: 1_800, repetitions: nil, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .warmup
        )
        trip.cardioActivity = .walking
        trip.routeID = UUID()
        trip.activityTag = ATHLTHTripWarmup.blockTag
        XCTAssertEqual(ATHLTHTripWarmup.navigationRouteID(
            blocks: [trip], selectedRouteID: nil, workoutKind: .running
        ), trip.routeID)
        XCTAssertEqual(ATHLTHTripWarmup.navigationRouteID(
            blocks: [trip], selectedRouteID: nil, workoutKind: .walking
        ), trip.routeID)
        XCTAssertNil(ATHLTHTripWarmup.navigationRouteID(
            blocks: [trip], selectedRouteID: nil, workoutKind: .custom
        ))

        let mainRoute = UUID()
        var main = WorkoutTemplateBlock(
            sequence: 1, kind: .run, title: "Intervaller", exerciseSlug: nil,
            distanceMeters: 5_000, repetitions: nil, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main
        )
        main.cardioActivity = .running
        main.routeID = mainRoute
        XCTAssertEqual(ATHLTHTripWarmup.navigationRouteID(
            blocks: [trip, main], selectedRouteID: trip.routeID, workoutKind: .running
        ), mainRoute)

        var treadmill = main
        treadmill.routeID = nil
        treadmill.isIndoor = true
        treadmill.treadmillInclinePercent = 1
        XCTAssertNil(ATHLTHTripWarmup.navigationRouteID(
            blocks: [trip, treadmill], selectedRouteID: nil, workoutKind: .running
        ))
    }

    func testAPlannedTripCanStartSomewhereOtherThanHere() {
        let home = CLLocationCoordinate2D(latitude: 59.41, longitude: 9.14)
        let now = CLLocationCoordinate2D(latitude: 59.40, longitude: 9.06)
        let chosen = ATHLTHTripWarmup.startCoordinate(chosen: home, current: now)
        XCTAssertEqual(chosen?.latitude ?? 0, home.latitude, accuracy: 0.000_001)
        XCTAssertEqual(chosen?.longitude ?? 0, home.longitude, accuracy: 0.000_001)
        let here = ATHLTHTripWarmup.startCoordinate(chosen: nil, current: now)
        XCTAssertEqual(here?.latitude ?? 0, now.latitude, accuracy: 0.000_001)
        XCTAssertNil(ATHLTHTripWarmup.startCoordinate(
            chosen: CLLocationCoordinate2D(latitude: 120, longitude: 0),
            current: nil
        ))
        XCTAssertNil(ATHLTHTripWarmup.startCoordinate(chosen: nil, current: nil))
    }
}
