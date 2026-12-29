import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHClubOwnContentTests: XCTestCase {
    private let owner = UUID()

    private func workout(_ title: String) -> PlannedSession {
        PlannedSession(
            id: UUID(), title: title, kind: .strength, scheduledStart: Date(), durationMinutes: 35,
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            routeID: UUID(), exercises: [], notes: "Rolig start")
    }

    private func runningWorkout() -> RunningWorkoutTemplate {
        RunningWorkoutTemplate(
            id: UUID(), title: "Bakkedrag", type: .intervals, summary: "", blocks: [], routeID: UUID(),
            isBuiltIn: false, createdAt: Date(), updatedAt: Date())
    }

    /// Points about 111 metres apart.
    private func route(points: Int, visibility: ProfileVisibility = .privateOnly) -> TrainingRoute {
        TrainingRoute(
            id: UUID(), ownerID: owner, title: "Runden", visibility: visibility,
            coordinates: (0..<points).map {
                RouteCoordinate(latitude: 66.3 + Double($0) * 0.001, longitude: 14.1, altitude: nil, sequence: $0)
            },
            distanceKilometers: Double(points - 1) * 0.111, elevationGainMeters: nil, importedFilename: "hjem.gpx",
            createdAt: Date(), startName: "Hjemme", endName: "Hjemme")
    }

    func testOnlyOwnWorkoutsCanBeSharedWithTheClub() {
        var received = workout("Fra en annen")
        received.sharedSourceOwnerID = UUID()
        received.sharedSourceSessionID = UUID()
        // A workout saved from the builder remembers its own draft.
        var own = workout("Styrke")
        own.sharedSourceSessionID = UUID()
        let hills = runningWorkout()
        let items = ATHLTHClubOwnContent.workouts(saved: [received, own], running: [hills])
        XCTAssertEqual(items.map(\.sourceID), [hills.id, own.id])
        XCTAssertTrue(items[1].detail.hasSuffix("35 min"))
    }

    func testTheClubGetsTheRecipeAndNothingPrivate() throws {
        var own = workout("Styrke")
        own.gearIDs = [UUID()]
        own.reminderMinutesBefore = 30
        own.sharedSourceSessionID = UUID()
        own.runningWorkout = runningWorkout()
        let copy = ATHLTHClubOwnContent.portable(own, library: [])
        XCTAssertEqual(copy.title, "Styrke")
        XCTAssertEqual(copy.notes, "Rolig start")
        XCTAssertNil(copy.scheduledStart)
        XCTAssertNil(copy.routeID)
        XCTAssertNil(copy.runningWorkout?.routeID)
        XCTAssertNil(copy.gearIDs)
        XCTAssertNil(copy.reminderMinutesBefore)
        XCTAssertNil(copy.sharedSourceSessionID)
        let text = try ATHLTHClubOwnContent.payload(
            ATHLTHClubOwnItem(sourceID: own.id, source: .workout(own)), library: [], owner: owner,
            username: nil, hidesRouteEnds: true)
        XCTAssertEqual(try JSONDecoder().decode(PlannedSession.self, from: Data(text.utf8)).title, "Styrke")
    }

    func testARouteFollowsTheChoiceOfHidingItsEnds() throws {
        let long = route(points: 40)
        let hidden = try ATHLTHClubOwnContent.portable(long, hidesEnds: true)
        XCTAssertLessThan(hidden.coordinates.count, 40)
        XCTAssertGreaterThan(hidden.coordinates[0].latitude, long.coordinates[2].latitude)
        XCTAssertNil(hidden.startName)
        XCTAssertNil(hidden.importedFilename)
        XCTAssertEqual(hidden.visibility, .privateOnly)
        XCTAssertEqual(try ATHLTHClubOwnContent.portable(long, hidesEnds: false).coordinates, long.coordinates)
        XCTAssertThrowsError(try ATHLTHClubOwnContent.portable(route(points: 3), hidesEnds: true))
    }

    func testTheHomeZoneIsHiddenAlsoWhenTheRouteIsPrivate() throws {
        var own = route(points: 60)
        own.hideSharedStartNearHome = true
        let copy = try ATHLTHClubOwnContent.portable(own, hidesEnds: false)
        XCTAssertLessThan(copy.coordinates.count, 60)
        XCTAssertNil(copy.hideSharedStartNearHome)
    }

    func testTheCoverKeepsTheShapeItWasChosenIn() {
        // The whole picture is shown on a phone. A wide screen fills the header.
        XCTAssertEqual(CommunityClubCoverShape.height(width: 400, limit: 335), 175)
        XCTAssertEqual(CommunityClubCoverShape.height(width: 1_000, limit: 335), 335)
        let crop = CommunityImageCropTarget.wideCover.outputSize
        XCTAssertEqual(CommunityClubCoverShape.ratio, crop.width / crop.height, accuracy: 0.001)
    }

    func testACoachRoleCountsOnlyWhileItLasts() {
        let now = Date()
        func role(from start: TimeInterval, to end: TimeInterval?) -> ATHLTHClubCoachRole {
            ATHLTHClubCoachRole(group_id: UUID(), starts_at: now.addingTimeInterval(start),
                                ends_at: end.map { now.addingTimeInterval($0) })
        }
        XCTAssertTrue(role(from: -60, to: nil).isActive(at: now))
        XCTAssertFalse(role(from: 60, to: nil).isActive(at: now))
        XCTAssertFalse(role(from: -60, to: 0).isActive(at: now))
    }
}
