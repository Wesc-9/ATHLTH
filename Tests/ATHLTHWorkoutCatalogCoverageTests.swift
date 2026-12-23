import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHWorkoutCatalogCoverageTests: XCTestCase {
    @MainActor
    func testOfflineCatalogIncludesHybridAndStrengthPrescriptions() {
        let entries = WorkoutTemplateCatalogEntry.bundledCatalog
        XCTAssertEqual(entries.filter { $0.category == "hybrid" }.count, 3)
        let strengthEntries = entries.filter { $0.category == "strength" }
        let expectedStrengthEntries = ATHLTHCuratedStrengthWorkouts.entries
            + ATHLTHPremiumStrengthSessions.entries
            + ATHLTHGymCoachStrengthLibrary.workoutCatalogEntries
        XCTAssertEqual(strengthEntries.count, expectedStrengthEntries.count)
        XCTAssertEqual(Set(strengthEntries.map(\.id)), Set(expectedStrengthEntries.map(\.id)))
        XCTAssertEqual(Set(entries.map(\.id)).count, entries.count)
        XCTAssertEqual(Set(entries.map(\.slug)).count, entries.count)
    }

    @MainActor
    func testEveryStrengthRecipeHasRealSetsRepsRestAndWarmup() {
        for entry in ATHLTHCuratedStrengthWorkouts.entries {
            XCTAssertEqual(entry.workoutKind, .strength)
            XCTAssertNotNil(entry.estimatedDurationMinutes)
            XCTAssertTrue(entry.blocks.contains { $0.resolvedPhase == .warmup })
            let exerciseBlocks = entry.blocks.filter { $0.kind == .exercise }
            if entry.slug == "athlth-strength-107" {
                XCTAssertEqual(exerciseBlocks.count, 2, entry.slug)
            } else {
                XCTAssertGreaterThanOrEqual(exerciseBlocks.count, 4, entry.slug)
            }
            XCTAssertTrue(exerciseBlocks.allSatisfy {
                ($0.setCount ?? 0) > 0 &&
                (($0.repetitions ?? 0) > 0 || ($0.durationSeconds ?? 0) > 0) &&
                ($0.restBetweenSetsSeconds ?? 0) > 0
            }, entry.slug)
            let session = entry.plannedSession()
            XCTAssertEqual(session.workoutCategory, "strength")
            XCTAssertEqual(session.resolvedWorkoutBlocks, entry.blocks)
            XCTAssertFalse(entry.blocks.expandedForExecution().isEmpty)
        }
    }

    @MainActor
    func testStrengthFormatsKeepStableGroupingAndExecutableTargets() throws {
        let curated = ATHLTHCuratedStrengthWorkouts.entries
        XCTAssertEqual(curated.count, 40)
        let expected: [(Int, WorkoutBlockGroupKind, Int, Int?)] = [
            (17, .superset, 3, nil),
            (18, .superset, 3, nil),
            (19, .circuit, 3, nil),
            (20, .emom, 4, 60),
            (21, .amrap, 1, 720)
        ]
        for (number, kind, rounds, clock) in expected {
            let slug = String(format: "athlth-strength-%02d", number)
            let entry = try XCTUnwrap(curated.first { $0.slug == slug })
            let grouped = entry.blocks.filter { $0.groupKind == kind }
            XCTAssertGreaterThanOrEqual(grouped.count, 4, slug)
            XCTAssertTrue(grouped.allSatisfy {
                $0.groupID != nil &&
                $0.groupRounds == rounds &&
                $0.groupClockSeconds == clock.map(TimeInterval.init) &&
                $0.targetWeightKilograms == nil
            }, slug)
            let again = try XCTUnwrap(
                ATHLTHCuratedStrengthWorkouts.entries.first { $0.slug == slug }
            )
            XCTAssertEqual(entry.blocks, again.blocks, slug)
            XCTAssertEqual(entry.plannedSession().resolvedWorkoutBlocks, entry.blocks)
        }
    }

    @MainActor
    func testBuiltInRunningWorkoutRemainsNativeWhenUsedInTrainingPlan() {
        guard let run = RunningWorkoutLibraryStore.builtInTemplates.first else {
            return XCTFail("Built-in running workouts are missing")
        }
        let workout = run.plannedSession()
        XCTAssertEqual(workout.kind, .running)
        XCTAssertEqual(workout.runningWorkout?.id, run.id)
        XCTAssertEqual(workout.runningWorkout?.blocks, run.blocks)
        XCTAssertEqual(workout.routeID, run.routeID)
        XCTAssertFalse(run.recipePreviewBlocks.isEmpty)
        XCTAssertFalse(ATHLTHUnifiedWorkout.editorBlocks(from: workout).isEmpty)
    }

    @MainActor
    func testStrengthIdsRemainStableAcrossCatalogAccess() {
        let first = ATHLTHCuratedStrengthWorkouts.entries.map(\.id)
        let second = ATHLTHCuratedStrengthWorkouts.entries.map(\.id)
        XCTAssertEqual(first, second)
    }

    @MainActor
    func testEveryExistingBuiltInRunningWorkoutHasVisiblePreviewSteps() {
        for source in RunningWorkoutLibraryStore.builtInTemplates {
            let workout = source.plannedSession()
            let steps = ATHLTHUnifiedWorkout.editorBlocks(from: workout)
            XCTAssertFalse(steps.isEmpty, source.title)
            XCTAssertEqual(
                steps.map(\.sequence),
                Array(1...steps.count),
                "Step order must remain chronological: \(source.title)"
            )
            XCTAssertEqual(
                steps.count,
                source.recipePreviewBlocks.count,
                "Workout preview must include actual running reps and rests: \(source.title)"
            )
        }
    }

    @MainActor
    func testThirtyThirtyTwentyRepsShowsWarmupNineteenPausesAndCooldown() throws {
        let source = try XCTUnwrap(
            RunningWorkoutLibraryStore.builtInTemplates.first {
                ["30/30 – 20 drag", "30/30 – 20 reps"].contains($0.title)
            }
        )
        let workout = source.plannedSession()
        // This is the exact source that previously showed an empty preview,
        // even though the template already contained a complete interval recipe.
        XCTAssertTrue(workout.resolvedWorkoutBlocks.isEmpty)
        let steps = ATHLTHUnifiedWorkout.editorBlocks(from: workout)
        XCTAssertEqual(steps.count, 41)
        XCTAssertEqual(steps.first?.resolvedPhase, .warmup)
        XCTAssertEqual(steps.last?.resolvedPhase, .cooldown)
        let rests = steps.filter { $0.isRestOrActiveRecovery }
        XCTAssertEqual(rests.count, 19)
        XCTAssertTrue(rests.allSatisfy {
            $0.isActiveRecovery && $0.cardioActivity == .walking &&
            $0.resolvedPhase == .recovery && $0.durationSeconds == 30
        })
        let efforts = steps.filter { $0.kind == .run && !$0.isRestOrActiveRecovery && $0.resolvedPhase == .main }
        XCTAssertEqual(efforts.count, 20)
        XCTAssertTrue(efforts.allSatisfy { $0.durationSeconds == 30 })
        for (index, step) in steps.dropFirst().dropLast().enumerated() {
            XCTAssertEqual(step.isRestOrActiveRecovery, !index.isMultiple(of: 2))
        }
        XCTAssertFalse(steps[steps.count - 2].isRestOrActiveRecovery)
        let seconds = steps.compactMap(\.durationSeconds).reduce(0, +)
        XCTAssertEqual(seconds, 2_490, accuracy: 0.001)
        XCTAssertEqual(source.blocks.count, 3, "Source template must stay unchanged")
    }

    @MainActor
    func testAllCurrentCatalogRecipesAlsoShowOriginalExerciseSteps() {
        for entry in WorkoutTemplateCatalogEntry.bundledCatalog {
            let workout = entry.plannedSession()
            let steps = ATHLTHUnifiedWorkout.editorBlocks(from: workout)
            // Read-time migration restores authored typed targets from legacy
            // notes; compare against the same lossless normalized source.
            XCTAssertEqual(steps, entry.blocks.recoveringLegacyStructuredTargets(), entry.slug)
        }
    }

}
