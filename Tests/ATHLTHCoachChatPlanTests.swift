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
        // Leg strength is a strength plan with a muscle preference.
        XCTAssertEqual(intake.goal, .strength)
        XCTAssertEqual(intake.muscleFocus, Set([.legs]))
        XCTAssertEqual(intake.activeMuscleFocus, [.legs])
        XCTAssertEqual(intake.place, .seasonal)
        XCTAssertEqual(intake.sessionsPerWeek, 3)
        XCTAssertFalse(ATHLTHCoachChatPlanIntake.isCreationRequest("Endre treningsplanen min"))
    }

    func testHybridPlanBalancesIncludedTrainingFormsAndHonorsPriority() {
        typealias Inclusion = ATHLTHCoachChatPlanIntake.StrengthInclusion
        typealias Priority = ATHLTHCoachChatPlanIntake.PlanPriority
        typealias Modality = ATHLTHCoachChatPlanFactory.HybridModality
        func week(_ count: Int, _ inclusion: Inclusion, _ priority: Priority) -> [Modality] {
            (0..<count).map {
                ATHLTHCoachChatPlanFactory.hybridModality(
                    slot: $0, sessions: count, inclusion: inclusion, priority: priority
                )
            }
        }

        XCTAssertEqual(week(4, .strengthRunning, .balanced),
                       [.strength, .running, .strength, .running])
        XCTAssertEqual(week(4, .strengthRunning, .strength),
                       [.strength, .strength, .running, .strength])
        XCTAssertEqual(week(4, .strengthWalkingRunning, .balanced),
                       [.strength, .walking, .strength, .running])
        XCTAssertEqual(week(3, .strengthWalking, .cardio),
                       [.strength, .walking, .walking])
        XCTAssertEqual(week(2, .strengthRunning, .balanced),
                       [.strength, .running])
    }

    func testStrengthPrescriptionProgressesAndDeloadsByObjective() {
        var intake = ATHLTHCoachChatPlanIntake()
        intake.experience = .regular
        intake.trainingObjective = .muscleGrowth
        XCTAssertEqual(ATHLTHCoachChatPlanFactory.strengthPrescription(intake: intake, week: 1).sets, 3)
        XCTAssertEqual(ATHLTHCoachChatPlanFactory.strengthPrescription(intake: intake, week: 3).sets, 3)
        XCTAssertEqual(ATHLTHCoachChatPlanFactory.strengthPrescription(intake: intake, week: 4).sets, 3)
        XCTAssertEqual(ATHLTHCoachChatPlanFactory.strengthPrescription(intake: intake, week: 7).sets, 4)

        intake.trainingObjective = .strength
        XCTAssertEqual(ATHLTHCoachChatPlanFactory.strengthPrescription(intake: intake, week: 1).repetitions, 6)
        intake.trainingObjective = .endurance
        XCTAssertEqual(ATHLTHCoachChatPlanFactory.strengthPrescription(intake: intake, week: 1).repetitions, 15)
    }

    func testFiveSessionsAreHonoredAndAllHybridFormsAreIncluded() throws {
        var intake = ATHLTHCoachChatPlanIntake.prefilled(from: "Lag en treningsplan med 5 økter i uken i 2 uker")
        XCTAssertEqual(intake.sessionsPerWeek, 5)
        intake.goal = .walking
        let draft = try XCTUnwrap(ATHLTHCoachChatPlanFactory.makeDraft(intake))
        XCTAssertEqual(draft.program.sessionCount, 10)
        XCTAssertTrue(draft.program.weeks.allSatisfy { $0.days.reduce(0) { $0 + $1.sessions.count } == 5 })
        intake.goal = .strength
        intake.strengthInclusion = .strengthWalkingRunning
        intake.sessionsPerWeek = 2
        XCTAssertFalse(intake.isValid)
        let modalities = (0..<5).map {
            ATHLTHCoachChatPlanFactory.hybridModality(slot: $0, sessions: 5, inclusion: .strengthWalkingRunning, priority: .strength)
        }
        XCTAssertEqual(modalities, [.strength, .walking, .strength, .running, .strength])
    }

    func testTargetWorkoutDurationDefaultsToSixtyMinutesAndSupportsRange() {
        var intake = ATHLTHCoachChatPlanIntake()
        XCTAssertEqual(intake.activeSessionDuration, .minutes60)
        intake.sessionDuration = .minutes45
        XCTAssertEqual(intake.activeSessionDuration.rawValue, 45)
        XCTAssertEqual(ATHLTHCoachChatPlanIntake.SessionDuration.allCases.map(\.rawValue),
                       [30, 45, 60, 75, 90])
    }

    func testNewPlanChoicesRemainOptionalForLegacyDraftDecoding() throws {
        let intake = ATHLTHCoachChatPlanIntake()
        let data = try JSONEncoder().encode(intake)
        let restored = try JSONDecoder().decode(ATHLTHCoachChatPlanIntake.self, from: data)
        XCTAssertEqual(restored.activeStrengthInclusion, .strengthOnly)
        XCTAssertEqual(restored.activePlanPriority, .balanced)
        XCTAssertEqual(restored.activeTrainingObjective, .generalFitness)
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
