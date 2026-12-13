import XCTest
@testable import ATHLTH

final class ATHLTHCoachChatPlanTests: XCTestCase {
    func testLocalPlanIntentKeepsUnspecifiedFieldsAndRejectsInvalidChoices() {
        var baseline = ATHLTHCoachChatPlanIntake()
        baseline.place = .home
        baseline.weeks = 8
        let patch = ATHLTHCoachPlanIntentPatch(goal: "strength", muscleFocus: ["back", "chest"], weeks: 6, sessionsPerWeek: 4)
        let resolved = patch.resolve(baseline: baseline)
        XCTAssertEqual(resolved.intake.place, .home)
        XCTAssertEqual(resolved.intake.weeks, 6)
        XCTAssertEqual(resolved.intake.sessionsPerWeek, 4)
        XCTAssertEqual(resolved.intake.muscleFocus, Set([.back, .chest]))
        XCTAssertFalse(resolved.needsReview)
        let invalid = ATHLTHCoachPlanIntentPatch(goal: "unsupported", weeks: 99, sessionsPerWeek: 7)
            .resolve(baseline: baseline)
        XCTAssertTrue(invalid.needsReview)
        XCTAssertEqual(invalid.intake, baseline)
    }

    func testRecognizesPlanAndPrefillsExample() {
        let prompt = "Kan du lage en treningsplan for meg? Jeg trener 3-4 ganger i uken og vil bli sterkere i lår. Ute om sommeren og på senter om vinteren."
        XCTAssertTrue(ATHLTHCoachChatPlanIntake.isCreationRequest(prompt))
        let intake = ATHLTHCoachChatPlanIntake.prefilled(from: prompt)
        XCTAssertEqual(intake.goal, .legs)
        XCTAssertEqual(intake.place, .seasonal)
        XCTAssertEqual(intake.sessionsPerWeek, 3)
        XCTAssertFalse(ATHLTHCoachChatPlanIntake.isCreationRequest("Endre treningsplanen min"))
    }
    func testDraftRoundTripsThroughChat() throws {
        var intake = ATHLTHCoachChatPlanIntake()
        intake.goal = .legs
        intake.weeks = 4
        let draft = try XCTUnwrap(ATHLTHCoachChatPlanFactory.makeDraft(intake))
        XCTAssertEqual(draft.program.sessionCount, 12)
        let message = RecoveryCoachMessage(role: .assistant, text: "Draft", chatPlanDraft: draft)
        let restored = try JSONDecoder().decode(RecoveryCoachMessage.self, from: JSONEncoder().encode(message))
        XCTAssertEqual(restored.chatPlanDraft, draft)
    }
}
