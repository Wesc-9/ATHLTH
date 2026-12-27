import XCTest
@testable import ATHLTH

final class ATHLTHOneSidedExerciseTests: XCTestCase {
    private func perSide(_ name: String, explicit: Bool? = nil, notes: String? = nil) -> Bool {
        ATHLTHOneSidedExercise.resolve(explicit: explicit, names: [name], notes: notes)
    }

    func testRecognizesOneSidedExercisesInEnglishAndNorwegian() {
        for name in [
            "Single-Arm Dumbbell Row", "Bulgarian Split Squat", "Side Plank",
            "Reverse Lunge", "Dumbbell Step-Up", "Utfall bakover",
            "Ettarms roing", "Ettbens markløft"
        ] {
            XCTAssertTrue(perSide(name), name)
        }
    }

    func testLeavesBothSidedAndAlternatingExercisesAlone() {
        for name in [
            "Barbell Bench Press", "Back Squat", "Walking Lunge", "Gående utfall",
            "Alternating Lunge", "Sandbag Lunge", "Bulgarian Bag Spin"
        ] {
            XCTAssertFalse(perSide(name), name)
        }
    }

    func testExplicitChoiceWinsOverTheName() {
        XCTAssertFalse(perSide("Side Plank", explicit: false))
        XCTAssertTrue(perSide("Bench Press", explicit: true))
    }

    func testTotalsExplainedInNotesAreNotDoubled() {
        XCTAssertFalse(perSide("Pallof Press", notes: "12 per side"))
        XCTAssertFalse(perSide("Side Plank", notes: "20 s på hver side"))
        XCTAssertFalse(perSide("Side Plank", notes: "Split the hold equally between sides."))
        XCTAssertFalse(perSide("Short Side Plank", notes: "Left side."))
        XCTAssertFalse(perSide("Short Side Plank", notes: "Høyre side."))
        XCTAssertFalse(perSide("Lunge", notes: "10 per ben."))
        XCTAssertTrue(perSide("Lunge", notes: "One set per bench"))
        XCTAssertTrue(perSide("Side Plank", notes: "Hold hips high"))
    }

    func testTimerCoversBothSidesAndTheChange() {
        let total = ATHLTHOneSidedExercise.timerSeconds(perSide: 40)
        XCTAssertEqual(total, 85)
        XCTAssertEqual(ATHLTHOneSidedExercise.perSideSeconds(timerSeconds: total), 40)
        XCTAssertEqual(ATHLTHOneSidedExercise.timerPart(remaining: 85, perSide: 40).part, .firstSide)
        XCTAssertEqual(ATHLTHOneSidedExercise.timerPart(remaining: 45, perSide: 40).part, .switching)
        XCTAssertEqual(ATHLTHOneSidedExercise.timerPart(remaining: 40, perSide: 40).part, .secondSide)
        XCTAssertEqual(ATHLTHOneSidedExercise.timerPart(remaining: 45, perSide: 40).remaining, 5)
    }

    func testRecordsTheAverageHeldPerSide() {
        XCTAssertEqual(ATHLTHOneSidedExercise.recordedSecondsPerSide(elapsed: 25, perSide: 40), 25)
        XCTAssertEqual(ATHLTHOneSidedExercise.recordedSecondsPerSide(elapsed: 85, perSide: 40), 40)
        XCTAssertEqual(ATHLTHOneSidedExercise.recordedSecondsPerSide(elapsed: 65, perSide: 40), 30)
    }

    func testVolumeCountsBothSides() {
        var set = StrengthSetLog(
            id: UUID(), setNumber: 1, plannedReps: 8,
            plannedWeightKilograms: 20, completedReps: 8,
            completedWeightKilograms: 20, rpe: nil,
            completedAt: Date(), restSeconds: 60
        )
        XCTAssertEqual(set.volumeKilograms, 160)
        set.perSide = true
        XCTAssertEqual(set.volumeKilograms, 320)
        XCTAssertEqual(set.repetitionsBothSides, 16)
    }

    func testOlderRecipeBlocksStillDecode() throws {
        var block = WorkoutTemplateBlock(
            sequence: 1, kind: .exercise, title: "Bench Press", exerciseSlug: nil,
            distanceMeters: nil, repetitions: 8, durationSeconds: nil,
            targetWeightKilograms: 60, loadNote: nil, notes: nil
        )
        let old = try JSONDecoder().decode(
            WorkoutTemplateBlock.self, from: JSONEncoder().encode(block)
        )
        XCTAssertNil(old.isUnilateral)
        XCTAssertFalse(old.isPerSide)

        block.isUnilateral = true
        let chosen = try JSONDecoder().decode(
            WorkoutTemplateBlock.self, from: JSONEncoder().encode(block)
        )
        XCTAssertEqual(chosen.isUnilateral, true)
        XCTAssertTrue(chosen.isPerSide)
    }
}
