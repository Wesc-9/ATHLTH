import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHTrainProgressionCoachTests: XCTestCase {
    private let start = Calendar.current.date(
        from: DateComponents(year: 2030, month: 1, day: 7)
    )!

    private func planned(load: Double? = 14) -> PlannedExercise {
        PlannedExercise(
            id: UUID(), exerciseID: nil,
            embeddedExercise: ExerciseSnapshot(
                name: "Dumbbell Curl",
                instructions: [], primaryMuscles: ["biceps"],
                secondaryMuscles: [], equipment: ["Dumbbells"],
                imageURL: nil
            ),
            sets: 2, reps: 10,
            targetWeightKilograms: load, targetRPE: nil,
            restSeconds: 90, notes: nil
        )
    }

    private func makePlan(weeks: Int = 4, load: Double? = 14) -> TrainingPlan {
        let list = (1...weeks).map { index in
            let workout = PlannedSession(
                id: UUID(), title: "Upper Body", kind: .strength,
                scheduledStart: nil, durationMinutes: 45,
                targetDistanceKilometers: nil,
                targetPaceSecondsPerKilometer: nil,
                routeID: nil, exercises: [planned(load: load)],
                notes: nil
            )
            return TrainingPlanWeek(
                id: UUID(), weekNumber: index, title: "Week \(index)",
                days: [
                    TrainingPlanDay(
                        id: UUID(), dayIndex: 1, title: "Monday",
                        sessions: [workout]
                    )
                ]
            )
        }
        return TrainingPlan(
            id: UUID(), ownerID: UUID(), title: "Strong arms",
            summary: "", visibility: .privateOnly, version: 1,
            weeks: list, tags: [], createdAt: start,
            updatedAt: start, startDate: start
        )
    }

    private func logged(
        _ sessionID: UUID,
        offset: Int,
        achieved: Bool = true,
        planWeight: Double = 14
    ) -> StrengthWorkoutLog {
        let workoutDate = Calendar.current.date(
            byAdding: .day, value: offset * 7, to: start
        )!
        let reps = achieved ? 10 : 8
        let sets = (1...2).map { index in
            StrengthSetLog(
                id: UUID(), setNumber: index,
                plannedReps: 10, plannedWeightKilograms: planWeight,
                completedReps: reps, completedWeightKilograms: planWeight,
                rpe: nil, completedAt: workoutDate,
                restSeconds: 90
            )
        }
        return StrengthWorkoutLog(
            id: UUID(), plannedSessionID: sessionID,
            watchSessionID: nil, captureDevice: .iPhone,
            trackingMode: .advanced, title: "Upper Body",
            startedAt: workoutDate,
            endedAt: workoutDate.addingTimeInterval(1800),
            exercises: [
                StrengthExerciseLog(
                    id: UUID(), plannedExerciseID: nil,
                    exercise: ExerciseSnapshot(
                        name: "Dumbbell Curl",
                        instructions: [], primaryMuscles: ["biceps"],
                        secondaryMuscles: [], equipment: ["Dumbbells"],
                        imageURL: nil
                    ),
                    sets: sets, completedAt: workoutDate
                )
            ],
            healthMetrics: LinkedHealthWorkoutMetrics(
                healthKitWorkoutUUID: nil,
                duration: nil, activeCalories: nil,
                averageHeartRate: nil, maxHeartRate: nil
            )
        )
    }

    private func date(week: Int) -> Date {
        Calendar.current.date(
            byAdding: .day, value: (week - 1) * 7, to: start
        )!
    }

    func testNativeProgressionReadsHistoryAndWritesOnlyTheMatchingSourceBlock() throws {
        var plan = makePlan(weeks: 3)
        let first = plan.weeks[0].days[0].sessions[0]
        let second = plan.weeks[1].days[0].sessions[0]
        var target = plan.weeks[2].days[0].sessions[0]
        let exercise = try XCTUnwrap(target.exercises.first)
        let id = UUID()
        let warmup = WorkoutTemplateBlock(sequence: 1, kind: .run, title: "Warmup",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: 300,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .warmup)
        var block = WorkoutTemplateBlock(sequence: 2, kind: .exercise, title: "Dumbbell Curl",
            exerciseSlug: nil, distanceMeters: nil, repetitions: 10, durationSeconds: nil,
            targetWeightKilograms: 14, loadNote: nil, notes: nil, phase: .main)
        block.exerciseID = id
        block.exerciseSnapshot = exercise.embeddedExercise
        block.setCount = 2
        block.restBetweenSetsSeconds = 90
        target.workoutBlocks = [warmup, block]
        target.exercises = []
        plan.weeks[2].days[0].sessions[0] = target
        let history = [logged(first.id, offset: 0), logged(second.id, offset: 1)]
        let suggestions = ATHLTHTrainProgressionCoach.suggestions(plan: plan,
            strengthHistory: history, completedSessionIDs: [first.id, second.id],
            skippedSessionIDs: [], increaseKg: 1, now: date(week: 3))
        let suggestion = try XCTUnwrap(suggestions.first)
        XCTAssertEqual(suggestion.workoutID, target.id)
        XCTAssertEqual(suggestion.exerciseID, id)
        let adjusted = try XCTUnwrap(ATHLTHTrainProgressionCoach.updatingWorkout(target, exerciseID: id) {
            ATHLTHTrainProgressionCoach.adjustedExercise($0, increaseKg: 1)
        })
        XCTAssertEqual(adjusted.workoutBlocks?.first, warmup)
        XCTAssertEqual(adjusted.workoutBlocks?[1].targetWeightKilograms, 15)
        XCTAssertEqual(adjusted.workoutBlocks?[1].restBetweenSetsSeconds, 90)
        XCTAssertEqual(adjusted.id, target.id)
        XCTAssertTrue(adjusted.exercises.isEmpty)
        XCTAssertEqual(target.workoutBlocks?[1].targetWeightKilograms, 14)
        target.workoutBlocks?.append(block)
        XCTAssertTrue(ATHLTHTrainProgressionCoach.progressionExercises(target).isEmpty)
    }

    func testSuggestOnlyAfterTwoSeparateSuccessfulSessions() throws {
        let plan = makePlan(weeks: 3)
        let first = plan.weeks[0].days[0].sessions[0]
        let second = plan.weeks[1].days[0].sessions[0]
        let third = plan.weeks[2].days[0].sessions[0]
        let history = [
            logged(first.id, offset: 0),
            logged(second.id, offset: 1)
        ]
        let suggested = ATHLTHTrainProgressionCoach.suggestions(
            plan: plan, strengthHistory: history,
            completedSessionIDs: [first.id, second.id],
            skippedSessionIDs: [],
            increaseKg: 1,
            now: date(week: 3)
        )
        XCTAssertEqual(suggested.count, 1)
        XCTAssertEqual(suggested.first?.workoutID, third.id)
        XCTAssertEqual(suggested.first?.beforeLoad, 14)
        XCTAssertEqual(suggested.first?.proposedLoad, 15)
        XCTAssertEqual(suggested.first?.workingSetsVerified, 4)
        XCTAssertEqual(
            Set(suggested[0].sourceWorkoutIDs),
            Set(history.map(\.id))
        )
        XCTAssertEqual(
            Set(suggested[0].sourceSetIDs),
            Set(history.flatMap { $0.exercises.flatMap { $0.sets.map(\.id) } })
        )
        XCTAssertEqual(suggested[0].sourceSetIDs.count, 4)
    }

    func testOneSessionInsufficientAndFutureCompletedIsProtected() {
        let plan = makePlan(weeks: 3)
        let first = plan.weeks[0].days[0].sessions[0]
        let second = plan.weeks[1].days[0].sessions[0]
        let third = plan.weeks[2].days[0].sessions[0]
        let one = ATHLTHTrainProgressionCoach.suggestions(
            plan: plan, strengthHistory: [logged(first.id, offset: 0)],
            completedSessionIDs: [first.id], skippedSessionIDs: [],
            now: date(week: 3)
        )
        XCTAssertTrue(one.isEmpty)
        let fullyLogged = ATHLTHTrainProgressionCoach.suggestions(
            plan: plan,
            strengthHistory: [logged(first.id, offset: 0), logged(second.id, offset: 1)],
            completedSessionIDs: [first.id, second.id, third.id],
            skippedSessionIDs: [], now: date(week: 3)
        )
        XCTAssertTrue(fullyLogged.isEmpty)
    }

    func testLatestFailedTargetsPreventSuggestionEvenAfterOlderSuccesses() {
        let plan = makePlan(weeks: 4)
        let all = plan.weeks.map { $0.days[0].sessions[0].id }
        let log = [
            logged(all[0], offset: 0),
            logged(all[1], offset: 1),
            logged(all[2], offset: 2, achieved: false)
        ]
        let result = ATHLTHTrainProgressionCoach.suggestions(
            plan: plan, strengthHistory: log,
            completedSessionIDs: Set(all.prefix(3)),
            skippedSessionIDs: [], now: date(week: 4)
        )
        XCTAssertTrue(result.isEmpty)
    }

    func testUnlinkedLogsNeverQualify() {
        let plan = makePlan(weeks: 3)
        let first = plan.weeks[0].days[0].sessions[0].id
        let result = ATHLTHTrainProgressionCoach.suggestions(
            plan: plan, strengthHistory: [
                logged(first, offset: 0),
                logged(UUID(), offset: 1)
            ],
            completedSessionIDs: [first], skippedSessionIDs: [],
            now: date(week: 3)
        )
        XCTAssertTrue(result.isEmpty)
    }

    func testSameExerciseNameWithDifferentEquipmentDoesNotIncrease() {
        let plan = makePlan(weeks: 3)
        let first = plan.weeks[0].days[0].sessions[0].id
        let second = plan.weeks[1].days[0].sessions[0].id
        var wrongEquipment = logged(second, offset: 1)
        wrongEquipment.exercises[0].exercise.equipment = ["Cable"]
        let result = ATHLTHTrainProgressionCoach.suggestions(
            plan: plan,
            strengthHistory: [
                logged(first, offset: 0), wrongEquipment
            ],
            completedSessionIDs: [first, second],
            skippedSessionIDs: [], now: date(week: 3)
        )
        XCTAssertTrue(result.isEmpty)
    }

    func testLatestSkippedPrescribedSetBlocksPlanIncrease() {
        let plan = makePlan(weeks: 3)
        let first = plan.weeks[0].days[0].sessions[0].id
        let second = plan.weeks[1].days[0].sessions[0].id
        var skipped = logged(second, offset: 1)
        skipped.exercises[0].sets[1].completedAt = nil
        skipped.exercises[0].sets[1].skippedAt = date(week: 2)
        let result = ATHLTHTrainProgressionCoach.suggestions(
            plan: plan,
            strengthHistory: [logged(first, offset: 0), skipped],
            completedSessionIDs: [first, second],
            skippedSessionIDs: [], now: date(week: 3)
        )
        XCTAssertTrue(result.isEmpty)
    }

    func testExcessiveRequestedIncreaseIsNotSuggested() {
        let plan = makePlan(weeks: 3, load: 5)
        let first = plan.weeks[0].days[0].sessions[0].id
        let second = plan.weeks[1].days[0].sessions[0].id
        let result = ATHLTHTrainProgressionCoach.suggestions(
            plan: plan,
            strengthHistory: [
                logged(first, offset: 0, planWeight: 5),
                logged(second, offset: 1, planWeight: 5)
            ],
            completedSessionIDs: [first, second],
            skippedSessionIDs: [], increaseKg: 2.5,
            now: date(week: 3)
        )
        XCTAssertTrue(result.isEmpty)
    }

    func testNoInventionOfUnprescribedOrZeroWeight() {
        var exercise = planned(load: nil)
        XCTAssertNil(ATHLTHTrainProgressionCoach.adjustedExercise(
            exercise, increaseKg: 1
        ))
        exercise.targetWeightKilograms = 0
        XCTAssertNil(ATHLTHTrainProgressionCoach.adjustedExercise(
            exercise, increaseKg: 1
        ))
        let result = ATHLTHTrainProgressionCoach.suggestions(
            plan: makePlan(weeks: 3, load: nil),
            strengthHistory: [], completedSessionIDs: [],
            skippedSessionIDs: [], now: date(week: 3)
        )
        XCTAssertTrue(result.isEmpty)
    }

    func testRenamedLibraryExerciseStillUsesMatchingCanonicalID() {
        var plan = makePlan(weeks: 3)
        let exerciseID = UUID()
        for week in plan.weeks.indices {
            plan.weeks[week].days[0].sessions[0]
                .exercises[0].embeddedExercise.libraryExerciseID = exerciseID
        }
        let first = plan.weeks[0].days[0].sessions[0].id
        let second = plan.weeks[1].days[0].sessions[0].id
        var older = logged(first, offset: 0)
        var newer = logged(second, offset: 1)
        older.exercises[0].exercise.libraryExerciseID = exerciseID
        newer.exercises[0].exercise.libraryExerciseID = exerciseID
        older.exercises[0].exercise.name = "Old curl name"
        newer.exercises[0].exercise.name = "Updated curl name"
        let result = ATHLTHTrainProgressionCoach.suggestions(
            plan: plan, strengthHistory: [older, newer],
            completedSessionIDs: [first, second],
            skippedSessionIDs: [],
            increaseKg: 1,
            now: date(week: 3)
        )
        XCTAssertEqual(result.count, 1)
    }

    func testDuplicateExerciseEntriesWithinLatestWorkoutVetoWeightReview() {
        let plan = makePlan(weeks: 3)
        let first = plan.weeks[0].days[0].sessions[0].id
        let second = plan.weeks[1].days[0].sessions[0].id
        let earlier = logged(first, offset: 0)
        var latest = logged(second, offset: 1)
        latest.exercises.append(latest.exercises[0])
        let result = ATHLTHTrainProgressionCoach.suggestions(
            plan: plan,
            strengthHistory: [earlier, latest],
            completedSessionIDs: [first, second],
            skippedSessionIDs: [], now: date(week: 3)
        )
        XCTAssertTrue(result.isEmpty)
    }

    func testRepetitionProgressionRequiresExplicitRangeAndPlanGoal() {
        var plan = makePlan(weeks: 3, load: 14)
        plan.builderProfile = TrainingPlanBuilderProfile(
            mode: .advanced,
            primaryFocus: .hypertrophy,
            goal: .buildMuscle,
            sessionsPerWeek: 3,
            preferredDayIndexes: [1, 3, 5],
            injuriesOrLimitations: nil
        )
        let first = plan.weeks[0].days[0].sessions[0].id
        let second = plan.weeks[1].days[0].sessions[0].id
        var history = [
            logged(first, offset: 0),
            logged(second, offset: 1)
        ]
        for index in history.indices {
            for setIndex in history[index].exercises[0].sets.indices {
                history[index].exercises[0].sets[setIndex].rir = 3
            }
        }
        let range = ATHLTHCoachStrengthRepetitionVolume.RepRange(
            lower: 8, upper: 12
        )!
        let proposals = ATHLTHTrainProgressionCoach.repetitionSuggestions(
            plan: plan,
            strengthHistory: history,
            completedSessionIDs: [first, second],
            skippedSessionIDs: [],
            range: range,
            now: date(week: 3)
        )
        XCTAssertEqual(proposals.count, 1)
        XCTAssertEqual(proposals[0].beforeReps, 10)
        XCTAssertEqual(proposals[0].proposedReps, 11)
        XCTAssertEqual(proposals[0].prescribedWeightKg, 14)
        XCTAssertEqual(
            Set(proposals[0].sourceWorkoutIDs),
            Set(history.map(\.id))
        )
        XCTAssertEqual(
            Set(proposals[0].sourceSetIDs),
            Set(history.flatMap { $0.exercises.flatMap { $0.sets.map(\.id) } })
        )

        plan.builderProfile?.goal = .maintain
        XCTAssertTrue(
            ATHLTHTrainProgressionCoach.repetitionSuggestions(
                plan: plan, strengthHistory: history,
                completedSessionIDs: [first, second],
                skippedSessionIDs: [], range: range,
                now: date(week: 3)
            ).isEmpty
        )
    }

    func testRepetitionIncreaseOnlyChangesWorkingSetsAfterApproval() {
        var original = planned(load: 14)
        let warmup = PlannedExerciseSetTarget(
            reps: 5, weightKilograms: 6, isWarmUp: true, setType: .warmUp
        )
        let first = PlannedExerciseSetTarget(reps: 10, weightKilograms: 14)
        let second = PlannedExerciseSetTarget(reps: 10, weightKilograms: 14)
        original.sets = 3
        original.setTargets = [warmup, first, second]
        let range = ATHLTHCoachStrengthRepetitionVolume.RepRange(
            lower: 8, upper: 12
        )!
        let adjusted = ATHLTHTrainProgressionCoach.adjustedExerciseRepetitions(
            original, expectedReps: 10, approvedReps: 11, range: range
        )
        XCTAssertEqual(adjusted?.setTargets?.map(\.id),
                       [warmup.id, first.id, second.id])
        XCTAssertEqual(adjusted?.setTargets?.map(\.reps),
                       [5, 11, 11])
        XCTAssertEqual(adjusted?.reps, 11)
        XCTAssertEqual(original.setTargets?.map(\.reps), [5, 10, 10])
        XCTAssertNil(ATHLTHTrainProgressionCoach.adjustedExerciseRepetitions(
            original, expectedReps: 9, approvedReps: 11, range: range
        ))
        XCTAssertNil(ATHLTHTrainProgressionCoach.adjustedExerciseRepetitions(
            original, expectedReps: 10, approvedReps: 13, range: range
        ))
    }

    func testVolumeReviewRequiresThreeQualifiedSessionsAndNeverAddsSets() {
        var plan = makePlan(weeks: 4, load: 14)
        plan.builderProfile = TrainingPlanBuilderProfile(
            mode: .advanced,
            primaryFocus: .hypertrophy,
            goal: .buildMuscle,
            sessionsPerWeek: 3,
            preferredDayIndexes: [1, 3, 5],
            injuriesOrLimitations: nil
        )
        var history: [StrengthWorkoutLog] = []
        var completed = Set<UUID>()
        for week in 0..<3 {
            let sessionID = plan.weeks[week].days[0].sessions[0].id
            completed.insert(sessionID)
            plan.weeks[week].days[0].sessions[0].exercises[0].reps = 12
            var log = logged(sessionID, offset: week)
            for index in log.exercises[0].sets.indices {
                log.exercises[0].sets[index].plannedReps = 12
                log.exercises[0].sets[index].completedReps = 12
                log.exercises[0].sets[index].rir = 3
            }
            history.append(log)
        }
        plan.weeks[3].days[0].sessions[0].exercises[0].reps = 12
        let range = ATHLTHCoachStrengthRepetitionVolume.RepRange(
            lower: 8, upper: 12
        )!
        let reviews = ATHLTHTrainProgressionCoach.volumeReviewSuggestions(
            plan: plan,
            strengthHistory: history,
            completedSessionIDs: completed,
            skippedSessionIDs: [],
            range: range,
            now: date(week: 4)
        )
        XCTAssertEqual(reviews.count, 1)
        XCTAssertEqual(reviews.first?.comparableWorkouts, 3)
        XCTAssertEqual(reviews.first?.verifiedWorkingSets, 6)
        XCTAssertEqual(reviews.first?.currentReps, 12)
        XCTAssertEqual(Set(reviews[0].sourceWorkoutIDs).count, 3)
        XCTAssertEqual(plan.weeks[3].days[0].sessions[0].exercises[0].sets, 2)

        // A skipped latest session must suppress the review; never use
        // two older successes as evidence that the newest was completed.
        for i in history[2].exercises[0].sets.indices {
            history[2].exercises[0].sets[i].completedAt = nil
            history[2].exercises[0].sets[i].skippedAt = date(week: 3)
        }
        XCTAssertTrue(
            ATHLTHTrainProgressionCoach.volumeReviewSuggestions(
                plan: plan,
                strengthHistory: history,
                completedSessionIDs: completed,
                skippedSessionIDs: [],
                range: range,
                now: date(week: 4)
            ).isEmpty
        )
    }

    func testAdvancedWarmupPreservedAlongWithPerSetIdentity() throws {
        var exercise = planned(load: 14)
        let warmup = PlannedExerciseSetTarget(
            reps: 10, weightKilograms: 5,
            isWarmUp: true, setType: .warmUp
        )
        let first = PlannedExerciseSetTarget(reps: 10, weightKilograms: 14)
        let second = PlannedExerciseSetTarget(reps: 8, weightKilograms: 16)
        exercise.sets = 3
        exercise.setTargets = [warmup, first, second]
        let adjusted = try XCTUnwrap(
            ATHLTHTrainProgressionCoach.adjustedExercise(
                exercise, increaseKg: 1
            )
        )
        XCTAssertEqual(adjusted.setTargets?.map(\.id), [warmup.id, first.id, second.id])
        XCTAssertEqual(adjusted.setTargets?.map(\.weightKilograms), [5, 15, 17])
        XCTAssertEqual(adjusted.setTargets?[0].reps, 10)
        XCTAssertEqual(adjusted.targetWeightKilograms, 15)
        XCTAssertEqual(exercise.setTargets?[1].weightKilograms, 14)
    }
}

extension ATHLTHTrainProgressionCoachTests {
    func testMovedWorkoutUsesNextActualDateAndRetainsOriginalPlanIdentity() throws {
        var plan = makePlan(weeks: 4)
        let first = plan.weeks[0].days[0].sessions[0].id
        let second = plan.weeks[1].days[0].sessions[0].id
        let third = plan.weeks[2].days[0].sessions[0].id
        let fourth = plan.weeks[3].days[0].sessions[0].id
        let history = [logged(first, offset: 0), logged(second, offset: 1)]
        let today = date(week: 3).addingTimeInterval(86400)
        func next(_ current: TrainingPlan, skipped: Set<UUID> = []) -> ATHLTHTrainProgressionCoach.Suggestion? {
            ATHLTHTrainProgressionCoach.suggestions(
                plan: current, strengthHistory: history,
                completedSessionIDs: [first, second], skippedSessionIDs: skipped,
                increaseKg: 1, now: today
            ).first
        }
        XCTAssertEqual(next(plan)?.workoutID, fourth)
        let moved = today.addingTimeInterval(86400)
        plan.weeks[2].days[0].sessions[0].scheduledStart = moved
        let suggestion = try XCTUnwrap(next(plan))
        XCTAssertEqual(suggestion.workoutID, third)
        XCTAssertEqual(suggestion.weekNumber, 3)
        XCTAssertEqual(suggestion.scheduledDate, moved)
        XCTAssertEqual(next(plan, skipped: [third])?.workoutID, fourth)
        plan.weeks[2].days[0].sessions[0].scheduledStart = date(week: 5)
        XCTAssertEqual(next(plan)?.workoutID, fourth)
        XCTAssertNil(next(plan, skipped: [third, fourth]))
    }
}

extension ATHLTHTrainProgressionCoachTests {
    func testProgressionRequiresTwoDistinctNonSkippedSessions() {
        let plan = makePlan(weeks: 3)
        let ids = plan.weeks.map { $0.days[0].sessions[0].id }
        let first = logged(ids[0], offset: 0)
        let second = logged(ids[1], offset: 1)
        func suggests(_ logs: [StrengthWorkoutLog], skipped: Set<UUID> = []) -> Bool {
            !ATHLTHTrainProgressionCoach.suggestions(plan: plan, strengthHistory: logs,
                completedSessionIDs: Set(ids.prefix(2)).subtracting(skipped),
                skippedSessionIDs: skipped, now: date(week: 3)).isEmpty
        }
        XCTAssertTrue(suggests([first, second]))
        XCTAssertFalse(suggests([first, second], skipped: [ids[1]]))
        XCTAssertFalse(suggests([first, logged(ids[0], offset: 1)]))
    }
}
