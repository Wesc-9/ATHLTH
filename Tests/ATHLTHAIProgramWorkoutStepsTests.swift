import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHAIProgramWorkoutStepsTests: XCTestCase {
    private func step(
        _ name: String, kind: String, phase: String,
        seconds: Double, pace: Double? = nil, incline: Double? = nil
    ) -> AIProgramDraftStep {
        AIProgramDraftStep(
            title: name, kind: kind, phase: phase,
            durationSeconds: seconds, distanceMeters: nil, repetitions: nil,
            targetPaceSecondsPerKilometer: pace,
            treadmillInclinePercent: incline,
            targetHeartRateZone: nil, targetEffortRPE: nil, notes: nil
        )
    }

    private func session(blocks: [AIProgramDraftStep]?) -> AIProgramDraftSession {
        AIProgramDraftSession(
            title: "4 x 4 intervaller", kind: "running", durationMinutes: 42,
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            notes: nil, exercises: [], blocks: blocks
        )
    }

    func testAIIntervalWorkoutProducesOneRealChronologicalExecutionRecipe() {
        var steps = [step("Warm-up", kind: "run", phase: "warmup", seconds: 600)]
        for index in 1...4 {
            steps.append(step("Intervall \(index)", kind: "run", phase: "main",
                              seconds: 240, pace: 270, incline: index == 1 ? 3 : nil))
            if index < 4 {
                steps.append(step("Recovery", kind: "rest", phase: "recovery",
                                  seconds: 120))
            }
        }
        steps.append(step("Cool-down", kind: "run", phase: "cooldown", seconds: 600))
        let planned = session(blocks: steps).makePlannedSession()
        XCTAssertEqual(planned.resolvedWorkoutBlocks.count, 9)
        XCTAssertTrue(planned.exercises.isEmpty)
        XCTAssertNil(planned.runningWorkout)
        XCTAssertEqual(planned.resolvedWorkoutBlocks.map(\.kind), [
            .run, .run, .rest, .run, .rest, .run, .rest, .run, .run
        ])
        XCTAssertEqual(planned.resolvedWorkoutBlocks[1].targetPaceSecondsPerKilometer, 270)
        XCTAssertEqual(planned.resolvedWorkoutBlocks[1].treadmillInclinePercent, 3)
        XCTAssertNil(planned.resolvedWorkoutBlocks[3].treadmillInclinePercent)
    }

    @MainActor
    func testIntensityRespectsRecoveryAndDoesNotOverrideExistingEnduranceFormat() {
        typealias Intensity = ATHLTHUniversalCoachPolicy.SessionIntensity
        XCTAssertEqual(Intensity.demanding.endurance(.automatic, recovery: true), .easy)
        XCTAssertEqual(Intensity.demanding.endurance(.automatic, recovery: false), .intervals)
        XCTAssertEqual(Intensity.demanding.endurance(.hills, recovery: false), .hills)
        XCTAssertEqual(Intensity.moderate.endurance(.automatic, recovery: false), .steady)
        XCTAssertEqual(Intensity.easy.effortCeiling, 6)
        XCTAssertEqual(Intensity.moderate.effortCeiling, 7)
        XCTAssertNil(Intensity.demanding.effortCeiling)
    }

    @MainActor
    func testFlexibleDurationHasAnExplicitBound() {
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.sessionMinuteCeiling(30, flexible: false), 30)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.sessionMinuteCeiling(30, flexible: true), 33)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.sessionMinuteCeiling(90, flexible: true), 95)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.sessionMinuteCeiling(180, flexible: true), 180)
    }

    @MainActor
    func testExercisePreferenceChangesRankingWithoutFabricatingHistory() {
        typealias Policy = ATHLTHUniversalCoachPolicy
        XCTAssertGreaterThan(
            Policy.movementPreferenceBonus(favorite: true, familiar: false, preference: .favorites, variation: .automatic, historyAvailable: true),
            Policy.movementPreferenceBonus(favorite: false, familiar: false, preference: .favorites, variation: .automatic, historyAvailable: true))
        XCTAssertGreaterThan(
            Policy.movementPreferenceBonus(favorite: false, familiar: true, preference: .balanced, variation: .progression, historyAvailable: true),
            Policy.movementPreferenceBonus(favorite: false, familiar: true, preference: .balanced, variation: .varied, historyAvailable: true))
        XCTAssertEqual(Policy.movementPreferenceBonus(favorite: false, familiar: true, preference: .novel, variation: .varied, historyAvailable: false), 0)
    }

    @MainActor
    func testExplicitWarmupFitsWithinTotalDurationAndDoesNotDuplicate() throws {
        let main = session(blocks: [step("Easy run", kind: "run", phase: "main", seconds: 600)]).makePlannedSession().resolvedWorkoutBlocks
        let prepared = try XCTUnwrap(ATHLTHUniversalCoachPolicy.explicitSingleWorkoutWarmup(main, kind: .running, maximumMinutes: 10))
        XCTAssertEqual(prepared.first?.resolvedPhase, .warmup)
        XCTAssertEqual(prepared.first?.cardioActivity, .walking)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: prepared), 600)
        let repeated = try XCTUnwrap(ATHLTHUniversalCoachPolicy.explicitSingleWorkoutWarmup(prepared, kind: .running, maximumMinutes: 10))
        XCTAssertEqual(repeated.count, prepared.count)
        XCTAssertEqual(repeated.filter { $0.resolvedPhase == .warmup }.count, 1)
    }

    @MainActor
    func testWarmupCannotConsumeHardIntervalTime() {
        var hard = session(blocks: [step("Interval", kind: "run", phase: "main", seconds: 600)]).makePlannedSession().resolvedWorkoutBlocks
        hard[0].targetEffortRPE = 8
        XCTAssertNil(ATHLTHUniversalCoachPolicy.explicitSingleWorkoutWarmup(hard, kind: .running, maximumMinutes: 10))
    }

    func testOldAIResponseWithoutBlocksStillCreatesCompatibleWorkout() throws {
        let legacy = """
        {"title":"Easy run","kind":"running","durationMinutes":40,
        "targetDistanceKilometers":6,"targetPaceSecondsPerKilometer":360,
        "notes":null,"exercises":[]}
        """
        let parsed = try JSONDecoder().decode(
            AIProgramDraftSession.self, from: Data(legacy.utf8)
        )
        XCTAssertNil(parsed.blocks)
        let planned = parsed.makePlannedSession()
        // Unified workouts store the execution target on the runnable
        // block, not on the parallel legacy session fields.
        XCTAssertNil(planned.targetDistanceKilometers)
        XCTAssertEqual(planned.durationMinutes, 40)
        let runBlocks = planned.resolvedWorkoutBlocks.filter { $0.kind == .run }
        XCTAssertEqual(runBlocks.count, 1)
        XCTAssertEqual(runBlocks.first?.distanceMeters, 6_000)
        XCTAssertEqual(runBlocks.first?.targetPaceSecondsPerKilometer, 360)
    }

    func testStrictApprovalRejectsMalformedStepsBeforeLossyConversion() {
        let invalid = session(blocks: [
            step("Impossible", kind: "run", phase: "main", seconds: -40, pace: 0, incline: 99),
            step("Unknown phase", kind: "run", phase: "invented", seconds: 240),
            step("Strength", kind: "exercise", phase: "main", seconds: 120)
        ])
        let draft = AIProgramDraft(title: "Coach", summary: "", weeks: [
            AIProgramDraftWeek(weekNumber: 1, title: "Week 1", days: [
                AIProgramDraftDay(dayIndex: 1, title: "Monday", sessions: [invalid])
            ])
        ])
        let issues = ATHLTHPlanDraftValidator.issues(in: draft, requireExecutableWorkouts: true)
        XCTAssertTrue(issues.contains("invalid_ai_step_target"))
        XCTAssertTrue(issues.contains("invalid_ai_step"))
        XCTAssertTrue(issues.contains("incompatible_ai_step"))
    }

    func testValidChronologicalStepsPassAndOversizedRecipesAreRejected() {
        let valid = step("Interval", kind: "run", phase: "main", seconds: 240, pace: 270)
        XCTAssertTrue(ATHLTHPlanDraftValidator.generatedStepIssues(session(blocks: [valid])).isEmpty)
        XCTAssertTrue(ATHLTHPlanDraftValidator.generatedStepIssues(
            session(blocks: Array(repeating: valid, count: 101))
        ).contains("too_many_ai_blocks"))
    }

    func testInvalidAIStepDoesNotBecomeWorkoutExecutionTarget() {
        let invalid = step("Impossible", kind: "run", phase: "main",
                           seconds: -40, pace: 0, incline: 99)
        let prepared = invalid.plannedBlock(sequence: 1, kind: .running)
        XCTAssertNil(prepared?.durationSeconds)
        XCTAssertNil(prepared?.targetPaceSecondsPerKilometer)
        XCTAssertNil(prepared?.treadmillInclinePercent)
    }
    @MainActor
    func testLongSingleStrengthWorkoutFitsRealWorkingSetsWithoutFiller() throws {
        var blocks: [WorkoutTemplateBlock] = []
        for index in 0..<6 {
            var block = WorkoutTemplateBlock(sequence: blocks.count + 1, kind: .exercise,
                title: "Movement \(index)", exerciseSlug: nil, distanceMeters: nil, repetitions: 10,
                durationSeconds: nil, targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main)
            block.setCount = 2
            block.restBetweenSetsSeconds = 120
            blocks.append(block)
            if index < 5 {
                blocks.append(WorkoutTemplateBlock(sequence: blocks.count + 1, kind: .rest,
                    title: "Pause", exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                    durationSeconds: 120, targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .recovery))
            }
        }
        let fitted = ATHLTHUniversalCoachPolicy.fitSingleStrengthWork(blocks, minutes: 60,
            reserveSeconds: 600, allowThirdSet: true)
        let work = fitted.filter { $0.kind == .exercise }
        XCTAssertEqual(work.count, 6)
        XCTAssertTrue(work.allSatisfy { (2...3).contains($0.setCount ?? 0) })
        XCTAssertTrue(work.allSatisfy { $0.restBetweenSetsSeconds == 120 })
        let seconds = try XCTUnwrap(ATHLTHWorkoutDurationEstimator.previewSeconds(for: fitted))
        XCTAssertGreaterThanOrEqual(seconds, 44 * 60)
        XCTAssertLessThanOrEqual(seconds, 50 * 60)
        XCTAssertEqual(fitted.filter { $0.kind == .rest }.count, 5)
        let easy = ATHLTHUniversalCoachPolicy.fitSingleStrengthWork(blocks, minutes: 60,
            reserveSeconds: 600, allowThirdSet: false)
        XCTAssertTrue(easy.filter { $0.kind == .exercise }.allSatisfy { $0.setCount == 2 })
    }
    @MainActor
    func testCoachGeneralWarmupAndAdjacentPracticePreserveWorkingOrder() throws {
        func exercise(_ title: String) -> WorkoutTemplateBlock {
            var block = WorkoutTemplateBlock(sequence: 1, kind: .exercise, title: title,
                exerciseSlug: nil, distanceMeters: nil, repetitions: 10, durationSeconds: nil,
                targetWeightKilograms: 25, loadNote: nil, notes: nil, phase: .main)
            block.exerciseID = UUID()
            block.exerciseSnapshot = ExerciseSnapshot(name: title, instructions: [],
                primaryMuscles: ["Back"], equipment: [], imageURL: nil)
            block.setCount = 3
            block.restBetweenSetsSeconds = 120
            block.targetEffortRPE = 7
            return block
        }
        let first = exercise("Row")
        let second = exercise("Press")
        let general = ATHLTHUniversalCoachPolicy.traditionalStrengthPreparation([first,second], minutes: 60)
        let prepared = try XCTUnwrap(ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
            general, kind: .strength, include: true, skip: false, maximumMinutes: 60))
        XCTAssertEqual(prepared.first?.kind, .note)
        XCTAssertEqual(prepared.first?.durationSeconds, 300)
        XCTAssertEqual(prepared.dropFirst().map(\.exerciseID), [first.exerciseID,first.exerciseID,second.exerciseID,second.exerciseID])
        XCTAssertEqual(prepared.dropFirst().map(\.resolvedPhase), [.warmup,.main,.warmup,.main])
        XCTAssertEqual(prepared.filter { $0.resolvedPhase == .main }.map(\.setCount), [3,3])
        XCTAssertTrue(prepared.filter { $0.kind == .exercise && $0.resolvedPhase == .warmup }.allSatisfy { $0.targetWeightKilograms == nil })
        let associations = ATHLTHCoachPreparationProjection.byMainIndex(prepared)
        let inline = ATHLTHCoachPreparationProjection.inlineIndices(associations)
        XCTAssertEqual(inline, Set([1,3]))
        XCTAssertEqual(ATHLTHWorkoutCompactOutlineView.visiblePhaseStarts(blocks: prepared, inlineIndices: inline),
                       [0:.warmup,2:.main])
        XCTAssertEqual(ATHLTHWorkoutPhaseDeletionPolicy.presentedPhases(for: prepared,
            visiblePhases: [.warmup,.main,.cooldown]), [.warmup,.main,.main,.main,.main])
        let skipped = try XCTUnwrap(ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
            prepared, kind: .strength, include: false, skip: true, maximumMinutes: 60))
        XCTAssertEqual(skipped.map(\.exerciseID), [first.exerciseID,second.exerciseID])
        XCTAssertEqual(skipped.map(\.setCount), [3,3])
    }
    @MainActor
    func testStrengthOrderPreservesExplicitPriorityAndAlternatesCompoundPatterns() {
        let patterns = ["push", "push", "pull", "accessory", "pull"]
        let compound = [true, true, true, false, true]
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.strengthOrder(patterns: patterns,
            compound: compound, priority: []), [0, 2, 1, 4, 3])
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.strengthOrder(patterns: patterns,
            compound: compound, priority: [3]), [3, 0, 2, 1, 4])
    }

    @MainActor
    func testReviewedBicepsFamiliesDistinguishShoulderPositions() {
        let incline = ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "incline-db-curl")
        let preacher = ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "preacher-curl")
        let neutral = ATHLTHUniversalCoachPolicy.strengthProfile(sourceIdentifier: "hammer-curl")
        XCTAssertNotNil(incline)
        XCTAssertNotNil(preacher)
        XCTAssertNotNil(neutral)
        XCTAssertNotEqual(incline?.family, preacher?.family)
        XCTAssertNotEqual(incline?.family, neutral?.family)
        XCTAssertEqual(incline?.compound, false)
        XCTAssertEqual(incline?.jointActions, ["elbow-flexion"])
        XCTAssertEqual(incline?.positionEmphasis, "shoulder-extended")
        XCTAssertEqual(preacher?.positionEmphasis, "shoulder-flexed")
        XCTAssertEqual(neutral?.positionEmphasis, "neutral-grip")
    }

    @MainActor
    func testFocusedCoachCoverageRecognizesRhomboidsAndRejectsUnrelatedWorkingMuscles() {
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.selectedMuscleMatches("rhomboids", groups: ["Back", "Chest"]), ["Back"])
        XCTAssertTrue(ATHLTHUniversalCoachPolicy.selectedMuscleMatches("quadriceps gluteus maximus", groups: ["Back", "Chest"]).isEmpty)
        XCTAssertEqual(ATHLTHUniversalCoachPolicy.selectedMuscleMatches("biceps brachii", groups: ["Biceps", "Triceps"]), ["Biceps"])
        for tag in ["biceps femoris", "biceps_femoris", "biceps-femoris"] {
            XCTAssertEqual(ATHLTHUniversalCoachPolicy.selectedMuscleMatches(tag, groups: ["Biceps", "Arms", "Legs"]), ["Legs"])
        }
    }

}
