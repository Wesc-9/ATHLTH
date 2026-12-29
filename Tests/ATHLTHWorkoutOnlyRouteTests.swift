import CoreLocation
import XCTest
@testable import ATHLTH

/// A route is in My routes only when the athlete has saved it.
@MainActor
final class ATHLTHWorkoutOnlyRouteTests: XCTestCase {
    private var suite = ""

    override func setUp() async throws { suite = "WorkoutOnlyRoutes.\(UUID().uuidString)" }
    override func tearDown() async throws { UserDefaults.standard.removePersistentDomain(forName: suite) }

    private func makeStore() throws -> AppSessionStore {
        let store = AppSessionStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        store.signedIn = true
        return store
    }

    private func points(_ count: Int = 6) -> [RouteCoordinate] {
        (0..<count).map { RouteCoordinate(latitude: 59 + Double($0) * 0.001, longitude: 9, altitude: nil, sequence: $0) }
    }

    private func route(owner: UUID, visibility: ProfileVisibility = .publicProfile) -> TrainingRoute {
        TrainingRoute(id: UUID(), ownerID: owner, title: "Drawn", visibility: visibility, coordinates: points(),
                      distanceKilometers: 0.55, elevationGainMeters: nil, importedFilename: nil, createdAt: Date())
    }

    private func workout(_ routeID: UUID) -> PlannedSession {
        PlannedSession(id: UUID(), title: "Run", kind: .running, scheduledStart: Date().addingTimeInterval(86_400),
                       durationMinutes: nil, targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                       routeID: routeID, exercises: [], notes: nil)
    }

    private func activity(_ actor: UUID, visibility: String, indoor: Bool = false) throws -> SocialActivityRecord {
        let preview = try XCTUnwrap(WorkoutRouteSharing.encode(points()))
        return SocialActivityRecord(id: UUID(), actorID: actor, kind: "workout", title: "Running", subtitle: nil,
            metadata: ["route_preview": preview, "is_indoor": indoor ? "true" : "false"], visibility: visibility,
            eventKey: nil, workoutSessionID: nil, createdAt: Date())
    }

    func testPlanningARouteDoesNotSaveIt() throws {
        let store = try makeStore()
        let drawn = route(owner: store.profile.userID)
        let kept = store.keepRouteForWorkout(drawn)
        store.addStandalonePlannedSession(workout(kept.id))

        XCTAssertTrue(store.libraryRoutes.isEmpty)
        XCTAssertFalse(store.isRouteSaved(drawn.id))
        XCTAssertEqual(store.savedRoutes.first { $0.id == drawn.id }?.visibility, .privateOnly, "Never published")
        XCTAssertEqual(store.workoutRoute(drawn.id)?.coordinates, drawn.coordinates, "The workout keeps its map")

        store.saveTrainedRoute(drawn)
        XCTAssertEqual(store.libraryRoutes.map(\.id), [drawn.id])
        XCTAssertEqual(store.savedRoutes.count, 1, "The same route is moved, not copied")
        store.saveTrainedRoute(drawn)
        XCTAssertEqual(store.savedRoutes.count, 1)
    }

    func testHeldRouteIsStoredWithTheWorkoutThatUsesIt() throws {
        let store = try makeStore()
        let foreign = route(owner: UUID())
        let picked = store.routeForWorkout(from: foreign, held: true)
        XCTAssertTrue(store.savedRoutes.isEmpty)
        XCTAssertEqual(store.routeForWorkout(from: foreign, held: true).id, picked.id, "Picked twice is one route")

        store.addStandalonePlannedSession(workout(picked.id))
        let stored = try XCTUnwrap(store.savedRoutes.first)
        XCTAssertEqual(stored.id, picked.id)
        XCTAssertTrue(stored.followsWorkoutOnly)
        XCTAssertEqual(stored.sharedSourceOwnerID, foreign.ownerID)
        XCTAssertTrue(store.libraryRoutes.isEmpty)

        // A route held under its original ID must still be found by that ID.
        let original = route(owner: UUID())
        store.holdWorkoutRoute(original)
        store.addStandalonePlannedSession(workout(original.id))
        XCTAssertEqual(store.savedRoutes.filter { $0.id == original.id }.count, 1)
        XCTAssertEqual(store.savedRoutes.first { $0.id == original.id }?.ownerID, store.profile.userID)
    }

    func testRouteDisappearsWithItsWorkoutUnlessSaved() throws {
        let store = try makeStore()
        let owner = store.profile.userID
        defer { ATHLTHWorkoutOnlyRoutes.clearReleased(owner: owner) }
        let dropped = store.keepRouteForWorkout(route(owner: owner))
        let saved = store.keepRouteForWorkout(route(owner: owner))
        let first = workout(dropped.id), second = workout(saved.id)
        store.addStandalonePlannedSession(first)
        store.addStandalonePlannedSession(second)
        store.alignWorkoutRoutes(owner: owner)
        store.removeReleasedWorkoutRoutes()
        XCTAssertEqual(store.savedRoutes.count, 2, "Still in use")

        store.saveWorkoutRoute(saved.id)
        store.removeStandalonePlannedSession(first.id)
        store.removeStandalonePlannedSession(second.id)
        store.alignWorkoutRoutes(owner: owner)
        store.removeReleasedWorkoutRoutes()
        XCTAssertEqual(store.savedRoutes.map(\.id), [saved.id])
    }

    func testOnlyPublicRoutesFromOthersCanBeSaved() throws {
        let store = try makeStore()
        let me = store.profile.userID, author = UUID()
        XCTAssertNil(ATHLTHTrainedRoute.shared(try activity(author, visibility: "friends"), authorName: "Kari", owner: me))
        XCTAssertNil(ATHLTHTrainedRoute.shared(try activity(author, visibility: "public", indoor: true), authorName: "Kari", owner: me))

        let post = try activity(author, visibility: "public")
        let offered = try XCTUnwrap(ATHLTHTrainedRoute.shared(post, authorName: "Kari", owner: me))
        XCTAssertEqual(offered.coordinates.count, points().count, "Only what the post shows")
        XCTAssertEqual(offered.visibility, .privateOnly)
        XCTAssertFalse(ATHLTHPersonalSharePolicy.route(offered, ownerID: me), "Cannot be shared as one's own")
        XCTAssertNil(ATHLTHTrainedRoute.saved(offered, in: store.libraryRoutes))

        store.saveTrainedRoute(offered)
        let again = try XCTUnwrap(ATHLTHTrainedRoute.shared(post, authorName: "Kari", owner: me))
        XCTAssertNotNil(ATHLTHTrainedRoute.saved(again, in: store.libraryRoutes), "Shown as saved next time")
    }

    func testRecordedRouteKeepsItsFinishAndNeedsRealDistance() throws {
        let start = Date(timeIntervalSince1970: 1_780_000_000), id = UUID(), owner = UUID()
        func track(_ count: Int, step: Double) -> [CLLocation] {
            (0..<count).map {
                CLLocation(coordinate: .init(latitude: 59 + Double($0) * step, longitude: 9), altitude: 10,
                           horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: start.addingTimeInterval(Double($0)))
            }
        }
        func recorded(_ locations: [CLLocation]) -> TrainingRoute? {
            ATHLTHTrainedRoute.recorded(locations, workoutID: id, activity: .running, startedAt: start,
                                        distanceMeters: 5_000, duration: 1_500, owner: owner)
        }
        let long = track(3_200, step: 0.00001)
        let result = try XCTUnwrap(recorded(long))
        XCTAssertLessThanOrEqual(result.coordinates.count, 1_501)
        XCTAssertEqual(try XCTUnwrap(result.coordinates.last).latitude, try XCTUnwrap(long.last).coordinate.latitude, accuracy: 0.0000001)
        XCTAssertEqual(result.distanceKilometers, 5, accuracy: 0.001)
        XCTAssertNil(recorded(track(20, step: 0.0000001)), "Standing still is not a route")
        XCTAssertNil(recorded([]))
    }

    func testOlderSavedRoutesStayInMyRoutes() throws {
        let old = route(owner: UUID())
        let data = try JSONEncoder().encode(old)
        XCTAssertFalse(try XCTUnwrap(String(data: data, encoding: .utf8)).contains("workoutOnly"))
        XCTAssertFalse(try JSONDecoder().decode(TrainingRoute.self, from: data).followsWorkoutOnly)
    }
}
