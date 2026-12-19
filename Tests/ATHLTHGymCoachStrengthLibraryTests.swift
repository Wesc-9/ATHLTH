import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHGymCoachStrengthLibraryTests: XCTestCase {
    @MainActor
    func testAllElevenTemplatesLoadWithExecutableExercises() {
        XCTAssertEqual(ATHLTHGymCoachStrengthLibrary.programs.count, 11)
        XCTAssertEqual(ATHLTHGymCoachStrengthLibrary.catalogEntries.count, 11)
        XCTAssertEqual(ATHLTHGymCoachStrengthLibrary.workoutCatalogEntries.count, 40)
        XCTAssertTrue(ATHLTHGymCoachStrengthLibrary.programs.allSatisfy {
            !$0.program.workouts.isEmpty && $0.program.workouts.allSatisfy {
                !$0.exercises.isEmpty
            }
        })
    }

    @MainActor
    func testAllImportedStrengthBlocksRetainPrescribedSetsRepsAndRecovery() {
        for program in ATHLTHGymCoachStrengthLibrary.programs {
            for workout in program.program.workouts {
                let blocks = ATHLTHGymCoachStrengthLibrary.blocks(for: workout)
                let exercises = blocks.filter { $0.kind == .exercise }
                XCTAssertEqual(exercises.count, workout.exercises.count, program.slug)
                XCTAssertEqual(blocks.first?.resolvedPhase, .warmup)
                for (block, source) in zip(exercises, workout.exercises) {
                    XCTAssertEqual(block.setCount, source.targetSets)
                    XCTAssertEqual(block.repetitions, source.targetRepsMin)
                    XCTAssertEqual(block.restBetweenSetsSeconds,
                                   Double(source.restSec))
                    XCTAssertEqual(block.targetEffortRPE, 10 - source.targetRIR)
                    XCTAssertNil(block.targetWeightKilograms)
                }
            }
        }
    }

    @MainActor
    func testNSunsIndividualSetTargetsSurvivePlanAndExecution() throws {
        let program = try XCTUnwrap(ATHLTHGymCoachStrengthLibrary.program(for: "gymcoach-nsuns-4day"))
        let workout = try XCTUnwrap(program.program.workouts.first)
        let session = ATHLTHGymCoachStrengthLibrary.plannedSession(workout, program: program, week: 1)
        let blocks = ATHLTHUnifiedWorkout.editorBlocks(from: session).filter { $0.kind == .exercise }
        let bench = try XCTUnwrap(blocks.first)
        XCTAssertEqual(bench.setCount, 9)
        XCTAssertEqual(bench.individualSetTargets?.compactMap(\.repetitions), [8, 6, 4, 4, 4, 5, 6, 7, 8])
        XCTAssertNil(bench.targetRepetitionsMaximum)
        let executed = [bench].expandedForExecution().filter { $0.kind == .exercise }
        XCTAssertEqual(executed.compactMap(\.repetitions), [8, 6, 4, 4, 4, 5, 6, 7, 8])
        let separated = ATHLTHWorkoutSetExpansion.separateSets(in: bench)
        XCTAssertEqual(separated.filter { $0.kind == .exercise }.compactMap(\.repetitions),
                       [8, 6, 4, 4, 4, 5, 6, 7, 8])
        XCTAssertEqual(separated.filter { $0.kind == .rest }.count, 8)
        XCTAssertTrue(executed.allSatisfy { $0.targetWeightKilograms == nil })
        XCTAssertEqual(blocks[1].individualSetTargets?.compactMap(\.repetitions), [6, 5, 3, 5, 7, 4, 6, 8])
        XCTAssertNil(blocks[2].individualSetTargets)
        XCTAssertEqual(blocks[2].targetRepetitionsMaximum, 12)
    }

    @MainActor
    func testSourceMusclesAndExperienceLevelsAreDiscoverable() throws {
        let entries = ATHLTHGymCoachStrengthLibrary.workoutCatalogEntries
        let beginner = try XCTUnwrap(entries.first {
            $0.slug.hasPrefix("gymcoach-full-body-3day-")
        })
        XCTAssertEqual(beginner.difficulty, ATHLTHLocalization.choose(
            english: "Beginner", norwegian: "Nybegynner"
        ))
        let advanced = try XCTUnwrap(entries.first {
            $0.slug.hasPrefix("gymcoach-nsuns-4day-")
        })
        XCTAssertEqual(advanced.difficulty, ATHLTHLocalization.choose(
            english: "Advanced", norwegian: "Avansert"
        ))
        for group in ["back", "shoulders"] {
            let filter = ATHLTHWorkoutDiscoveryFilter(
                muscleGroups: [group], runningType: nil, duration: .any
            )
            XCTAssertTrue(entries.contains(where: filter.matches), group)
        }
    }

    @MainActor
    func testABThreeDayPlansAlternateAcrossWeeks() throws {
        for slug in ["starting-strength-3day", "stronglifts-5x5-3day"] {
            let plan = try XCTUnwrap(ATHLTHGymCoachStrengthLibrary.programs.first {
                $0.slug == slug
            })
            let weekOne = ATHLTHGymCoachStrengthLibrary.sourceWorkouts(
                for: plan, week: 1
            )
            let weekTwo = ATHLTHGymCoachStrengthLibrary.sourceWorkouts(
                for: plan, week: 2
            )
            XCTAssertEqual(weekOne.count, 3)
            XCTAssertEqual(weekTwo.count, 3)
            XCTAssertEqual(weekOne[0].name, weekOne[2].name)
            XCTAssertNotEqual(weekOne[0].name, weekTwo[0].name)
        }
    }

    @MainActor
    func testPlanSessionsUseSingleATHLTHTimelineNotParallelExercises() throws {
        let program = try XCTUnwrap(ATHLTHGymCoachStrengthLibrary.programs.first)
        let source = try XCTUnwrap(program.program.workouts.first)
        let session = ATHLTHGymCoachStrengthLibrary.plannedSession(
            source, program: program, week: 2
        )
        XCTAssertEqual(session.kind, .strength)
        XCTAssertTrue(session.exercises.isEmpty)
        XCTAssertFalse(session.resolvedWorkoutBlocks.isEmpty)
        XCTAssertTrue(session.resolvedWorkoutBlocks.contains {
            $0.kind == .exercise
        })
        XCTAssertTrue(session.resolvedWorkoutBlocks.allSatisfy {
            $0.targetWeightKilograms == nil
        })
    }

    @MainActor
    func testEveryCatalogProgramCanResolveItsWeek() throws {
        for entry in ATHLTHGymCoachStrengthLibrary.catalogEntries {
            let program = try XCTUnwrap(
                ATHLTHGymCoachStrengthLibrary.program(for: entry.slug)
            )
            let sessions = ATHLTHGymCoachStrengthLibrary.sourceWorkouts(
                for: program, week: entry.durationWeeks
            )
            XCTAssertEqual(sessions.count, entry.sessionsPerWeek)
            for workout in sessions {
                let planned = ATHLTHGymCoachStrengthLibrary.plannedSession(
                    workout, program: program, week: entry.durationWeeks
                )
                XCTAssertFalse(planned.resolvedWorkoutBlocks.isEmpty)
            }
        }
    }
}
