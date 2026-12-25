import XCTest
@testable import ATHLTH

final class ATHLTHWorkoutSetExpansionTests: XCTestCase {
    func testReadOnlyDropdownShowsExactSetsAndBetweenSetPauses() {
        var block = WorkoutTemplateBlock(
            sequence: 1, kind: .exercise, title: "Bench press",
            exerciseSlug: "bench-press", distanceMeters: nil, repetitions: 8,
            durationSeconds: nil, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: .main
        )
        block.setCount = 3
        block.restBetweenSetsSeconds = 120
        block.individualSetTargets = [
            .init(repetitions: 8, weightKilograms: 40),
            .init(repetitions: 6, weightKilograms: 45),
            .init(repetitions: 4, weightKilograms: 50)
        ]
        let rows = ATHLTHWorkoutSetExpansion.readOnlyTimeline(for: [block])
        XCTAssertEqual(rows.map { $0.block.kind }, [.exercise, .rest, .exercise, .rest, .exercise])
        XCTAssertEqual(rows.compactMap(\.setNumber), [1, 2, 3])
        XCTAssertTrue(rows.allSatisfy { $0.totalSets == 3 })
        XCTAssertEqual(rows.filter { $0.setNumber != nil }.compactMap { $0.block.repetitions }, [8, 6, 4])
        XCTAssertEqual(rows.filter { $0.setNumber != nil }.compactMap { $0.block.targetWeightKilograms }, [40, 45, 50])
        XCTAssertEqual(rows.filter { $0.block.kind == .rest }.compactMap { $0.block.durationSeconds }, [120, 120])
        XCTAssertEqual(rows.last?.setNumber, 3)
        XCTAssertEqual(block.individualSetTargets?.count, 3)
    }

    func testFreeStrengthIsOneTimedWorkoutWithoutRepetitions() {
        let block = ATHLTHFreeStrengthRecipePolicy.make()
        XCTAssertTrue(ATHLTHFreeStrengthRecipePolicy.isFreeStrength(block))
        XCTAssertEqual(block.setCount, 1)
        XCTAssertNil(block.repetitions)
        XCTAssertNil(block.restBetweenSetsSeconds)
        XCTAssertNil(block.individualSetTargets)
        XCTAssertEqual(block.durationSeconds, 45 * 60)
        XCTAssertEqual(block.resolvedPhase, .main)
    }

    func testExplicitCoachTimerPreservesZeroRestAndDurationAcrossNormalization() {
        var timer = ATHLTHFreeStrengthRecipePolicy.make(phase: .warmup)
        timer.durationSeconds = 240
        timer.targetEffortRPE = 2
        timer.restBetweenSetsSeconds = 0
        let normalized = ATHLTHFreeStrengthRecipePolicy.normalized(timer)
        XCTAssertTrue(ATHLTHFreeStrengthRecipePolicy.isPortableCoachWarmup(normalized))
        XCTAssertEqual(normalized.durationSeconds, 240)
        XCTAssertEqual(normalized.restBetweenSetsSeconds, 0)
        XCTAssertEqual(ATHLTHFreeStrengthRecipePolicy.normalized(normalized), normalized)
    }

    func testLegacyFreeStrengthThreeSetsIsNormalizedNotDuplicated() {
        var legacy = ATHLTHFreeStrengthRecipePolicy.make(phase: .warmup)
        legacy.title = "Free Strength Training"
        legacy.durationSeconds = nil
        legacy.setCount = 3
        legacy.repetitions = 10
        legacy.restBetweenSetsSeconds = 90
        let normalized = ATHLTHFreeStrengthRecipePolicy.normalized(legacy)
        XCTAssertEqual(normalized.setCount, 1)
        XCTAssertNil(normalized.repetitions)
        XCTAssertEqual(normalized.durationSeconds, 2_700)
        XCTAssertNil(normalized.restBetweenSetsSeconds)
        XCTAssertEqual(normalized.resolvedPhase, .warmup)
        XCTAssertEqual(normalized.editorDragID, legacy.editorDragID)
        XCTAssertEqual(
            ATHLTHWorkoutNameSuggestion.displayStepTitle(normalized),
            ATHLTHLocalization.choose(
                english: "Free strength training", norwegian: "Fri styrketrening"
            )
        )
    }

    func testRegularStrengthKeepsSetsAndRest() {
        var squat = WorkoutTemplateBlock(
            sequence: 1, kind: .exercise, title: "Squat", exerciseSlug: "squat",
            distanceMeters: nil, repetitions: 10, durationSeconds: nil,
            targetWeightKilograms: 60, loadNote: nil, notes: nil, phase: .main
        )
        squat.setCount = 3
        squat.restBetweenSetsSeconds = 90
        XCTAssertEqual(ATHLTHFreeStrengthRecipePolicy.normalized(squat), squat)
    }
}
