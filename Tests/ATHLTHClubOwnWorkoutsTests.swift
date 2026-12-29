import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHClubOwnWorkoutsTests: XCTestCase {
    private func workout(_ title: String) -> PlannedSession {
        PlannedSession(
            id: UUID(), title: title, kind: .strength, scheduledStart: Date(), durationMinutes: 35,
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            routeID: UUID(), exercises: [], notes: "Rolig start")
    }

    func testOnlyOwnWorkoutsCanBeSharedWithTheClub() {
        var received = workout("Fra en annen")
        received.sharedSourceOwnerID = UUID()
        received.sharedSourceSessionID = UUID()
        let run = RunningWorkoutTemplate(
            id: UUID(), title: "Bakkedrag", type: .intervals, summary: "Seks drag", blocks: [], routeID: UUID(),
            isBuiltIn: false, createdAt: Date(), updatedAt: Date())
        let own = workout("Styrke")
        let choices = ATHLTHClubWorkoutImport.choices(saved: [received, own], running: [run])
        XCTAssertEqual(choices.map(\.id), [run.id, own.id])
        XCTAssertTrue(choices[1].detail.hasSuffix("35 min"))
    }

    func testTheClubGetsTheRecipeAndNothingPrivate() throws {
        var own = workout("Styrke")
        own.gearIDs = [UUID()]
        own.reminderMinutesBefore = 30
        own.runningWorkout = RunningWorkoutTemplate(
            id: UUID(), title: "Bakkedrag", type: .intervals, summary: "", blocks: [], routeID: UUID(),
            isBuiltIn: false, createdAt: Date(), updatedAt: Date())
        let copy = ATHLTHClubWorkoutImport.portable(own, library: [])
        XCTAssertEqual(copy.title, "Styrke")
        XCTAssertEqual(copy.notes, "Rolig start")
        XCTAssertNil(copy.scheduledStart)
        XCTAssertNil(copy.routeID)
        XCTAssertNil(copy.runningWorkout?.routeID)
        XCTAssertNil(copy.gearIDs)
        XCTAssertNil(copy.reminderMinutesBefore)
        let text = try ATHLTHClubWorkoutImport.payload(copy)
        XCTAssertEqual(try JSONDecoder().decode(PlannedSession.self, from: Data(text.utf8)).title, "Styrke")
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
        XCTAssertTrue(ATHLTHClubCoachRole(group_id: UUID(), starts_at: now.addingTimeInterval(-60), ends_at: nil).isActive(at: now))
        XCTAssertFalse(ATHLTHClubCoachRole(group_id: UUID(), starts_at: now.addingTimeInterval(60), ends_at: nil).isActive(at: now))
        XCTAssertFalse(ATHLTHClubCoachRole(group_id: UUID(), starts_at: now.addingTimeInterval(-60), ends_at: now).isActive(at: now))
    }
}
