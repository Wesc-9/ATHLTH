import Foundation
import XCTest
@testable import ATHLTH

final class StrengthActiveExerciseQueueTests: XCTestCase {
    func testGroupedBlockIdentityIsStableAndDistinguishesRepeatedExercises() {
        let first = StrengthWorkoutStore.sharedBlockOccurrenceID(blockKey: "0|exercise|Squat", ordinal: 0)
        XCTAssertEqual(first, StrengthWorkoutStore.sharedBlockOccurrenceID(blockKey: "0|exercise|Squat", ordinal: 0))
        XCTAssertNotEqual(first, StrengthWorkoutStore.sharedBlockOccurrenceID(blockKey: "0|exercise|Squat", ordinal: 1))
        XCTAssertNotEqual(first, StrengthWorkoutStore.sharedBlockOccurrenceID(blockKey: "0|exercise|Row", ordinal: 0))
    }

    func testCardioCompetitionUsesCompletedTotalsOnly() {
        XCTAssertEqual(SharedWorkoutRecordedScore.cardioResult(basis: "distance", duration: 1800, distance: 5000), 5000)
        XCTAssertEqual(SharedWorkoutRecordedScore.cardioResult(basis: "duration", duration: 1800, distance: nil), 1800)
        XCTAssertNil(SharedWorkoutRecordedScore.cardioResult(basis: "distance", duration: 1800, distance: nil))
        XCTAssertNil(SharedWorkoutRecordedScore.cardioResult(basis: "distance", duration: 0, distance: 5000))
        XCTAssertNil(SharedWorkoutRecordedScore.cardioResult(basis: "distance", duration: 1800, distance: .infinity))
        XCTAssertNil(SharedWorkoutRecordedScore.cardioResult(basis: "unknown", duration: 1800, distance: 5000))
    }

    func testMiniCompetitionDerivesOnlyActualWorkingSetResults() {
        var first = StrengthSetLog(id: UUID(), setNumber: 1, plannedReps: 12,
            plannedWeightKilograms: 120, completedReps: 10, completedWeightKilograms: 115,
            rpe: nil, completedAt: Date(), restSeconds: nil)
        var warm = first
        warm.isWarmUp = true
        var skipped = first
        skipped.completedAt = nil
        skipped.skippedAt = Date()
        var incomplete = first
        incomplete.completedAt = nil
        first.completedReps = 8
        let sets = [first, warm, skipped, incomplete]
        XCTAssertEqual(SharedWorkoutRecordedScore.result(metric: "reps", sets: sets), 8)
        XCTAssertEqual(SharedWorkoutRecordedScore.result(metric: "weight", sets: sets), 115)
        XCTAssertEqual(SharedWorkoutRecordedScore.result(metric: "volume", sets: sets), 920)
        XCTAssertNil(SharedWorkoutRecordedScore.result(metric: "time", sets: sets))
        XCTAssertNil(SharedWorkoutRecordedScore.result(metric: "reps", sets: [warm, skipped, incomplete]))
    }

    @MainActor
    func testSharedOrderAllowsTimedStandaloneExercise() throws {
        let store = StrengthWorkoutStore()
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        let first = UUID(), second = UUID()
        store.appendExercise(exercise("Squat"), sets: 2, reps: 8, sharedOccurrenceID: first)
        store.appendExercise(exercise("Plank", equipment: []), sets: 1, targetKind: .time,
            targetDurationSeconds: 30, sharedOccurrenceID: second)
        let workout = try XCTUnwrap(store.activeWorkout)
        XCTAssertTrue(StrengthWorkoutStore.validSharedExecutionOrder([first, second], exercises: workout.exercises))
        store.applySharedExecutionOrder([first, second], workoutID: workout.id)
        XCTAssertTrue(store.isFollowingSharedOrder)
        XCTAssertEqual(store.nextSharedExercise?.sharedOccurrenceID, first)
        XCTAssertTrue(store.hasNextExercise)
        XCTAssertEqual(store.nextPendingExercise?.sharedOccurrenceID, second)
        store.clearSharedExecutionOrder()
        XCTAssertFalse(store.isFollowingSharedOrder)
        XCTAssertEqual(store.activeWorkout?.id, workout.id)
    }

    @MainActor
    func testSharedOrderTreatsGroupedStationsAsAnIndivisibleUnit() throws {
        let store = StrengthWorkoutStore()
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        let first = UUID(), second = UUID(), third = UUID(), group = UUID()
        store.appendExercise(exercise("Squat"), sets: 2, reps: 8, sharedOccurrenceID: first)
        store.appendExercise(exercise("Press"), sets: 2, reps: 8, sharedOccurrenceID: second)
        store.appendExercise(exercise("Row"), sets: 2, reps: 8, sharedOccurrenceID: third)
        var logs = try XCTUnwrap(store.activeWorkout?.exercises)
        logs[0].groupID = group; logs[0].groupStyle = .circuit
        logs[1].groupID = group; logs[1].groupStyle = .circuit
        XCTAssertTrue(StrengthWorkoutStore.validSharedExecutionOrder([first, second, third], exercises: logs))
        XCTAssertTrue(StrengthWorkoutStore.validSharedExecutionOrder([third, first, second], exercises: logs))
        XCTAssertFalse(StrengthWorkoutStore.validSharedExecutionOrder([first, third, second], exercises: logs))
        XCTAssertFalse(StrengthWorkoutStore.validSharedExecutionOrder([second, first], exercises: logs))
        XCTAssertFalse(StrengthWorkoutStore.validSharedExecutionOrder([first], exercises: logs))
        XCTAssertFalse(StrengthWorkoutStore.validSharedExecutionOrder([first, first, second], exercises: logs))
    }

    private func exercise(_ title: String, equipment: [String] = ["Barbell"]) -> Exercise {
        Exercise(
            id: UUID(),
            origin: .publicCatalog,
            ownerID: nil,
            name: title,
            instructions: [],
            primaryMuscles: ["Quadriceps"],
            secondaryMuscles: [],
            equipment: equipment,
            imageURL: nil,
            isVisibleOutsideOwnerLibrary: true
        )
    }

    @MainActor
    func testDirectDragKeepsCurrentSetAndParentWatchWorkout() throws {
        let store = StrengthWorkoutStore()
        let watchID = UUID()
        store.startFreestyle(watchSessionID: watchID, captureDevice: .appleWatch)
        store.appendExercise(exercise("Knebøy"), sets: 3, reps: 8)
        store.appendExercise(exercise("Benkpress"), sets: 3, reps: 10)
        store.appendExercise(exercise("Markløft"), sets: 3, reps: 6)

        let original = try XCTUnwrap(store.activeWorkout)
        let exerciseIDs = original.exercises.map(\.id)
        let selectedID = try XCTUnwrap(store.currentExercise?.id)
        let setID = try XCTUnwrap(store.currentSet?.id)

        XCTAssertTrue(store.moveActiveExercise(exerciseIDs[2], before: exerciseIDs[0]))
        let after = try XCTUnwrap(store.activeWorkout)
        XCTAssertEqual(after.exercises.map(\.id),
                       [exerciseIDs[2], exerciseIDs[0], exerciseIDs[1]])
        XCTAssertEqual(after.id, original.id)
        XCTAssertEqual(after.watchSessionID, watchID)
        XCTAssertEqual(store.currentExercise?.id, selectedID)
        XCTAssertEqual(store.currentSet?.id, setID)
        XCTAssertFalse(store.moveActiveExercise(exerciseIDs[2], before: UUID()))
    }

    @MainActor
    func testDeleteOnlyUnrecordedExerciseAndKeepExistingResults() throws {
        let store = StrengthWorkoutStore()
        store.startFreestyle(watchSessionID: nil)
        store.appendExercise(exercise("Benkpress"), sets: 2, reps: 8)
        store.completeCurrentDraftSet()
        store.appendExercise(exercise("Knebøy"), sets: 3, reps: 10)
        let existing = try XCTUnwrap(store.activeWorkout)
        let recordedID = existing.exercises[0].id
        let pendingID = existing.exercises[1].id
        XCTAssertFalse(store.canRemoveActiveExercise(recordedID))
        XCTAssertFalse(store.removeActiveExercise(recordedID))
        XCTAssertTrue(store.canRemoveActiveExercise(pendingID))
        XCTAssertTrue(store.removeActiveExercise(pendingID))
        let updated = try XCTUnwrap(store.activeWorkout)
        XCTAssertEqual(updated.id, existing.id)
        XCTAssertEqual(updated.exercises.count, 1)
        XCTAssertEqual(updated.exercises[0].id, recordedID)
        XCTAssertEqual(updated.exercises[0].sets.filter(\.isCompleted).count, 1)
    }

    @MainActor
    func testWarmupCanBeAddedAfterWorkoutStartsAndNeverCountsAsVolume() throws {
        let store = StrengthWorkoutStore()
        store.startFreestyle(watchSessionID: nil)
        store.appendExercise(exercise("Benkpress"), sets: 1, reps: 8)
        store.completeCurrentDraftSet()
        store.appendExercise(exercise("Mobilisering", equipment: []),
                             sets: 2, reps: 12, warmUpSets: 2)
        let warm = try XCTUnwrap(store.activeWorkout?.exercises.last)
        XCTAssertTrue(warm.isWarmUpExercise)
        XCTAssertTrue(warm.sets.allSatisfy { $0.isWarmUp == true })
        XCTAssertTrue(store.moveActiveExercise(warm.id, before:
            store.activeWorkout!.exercises[0].id))
        XCTAssertEqual(store.activeWorkout?.exercises.first?.id, warm.id)
        XCTAssertEqual(store.activeWorkout?.totalCompletedSets, 1)
    }

    @MainActor
    func testEverySetRestartsStopwatchAndExcludesRestTime() throws {
        let store = StrengthWorkoutStore()
        store.startFreestyle(watchSessionID: nil)
        store.appendExercise(exercise("Knebøy"), sets: 2, reps: 8)
        XCTAssertNil(store.currentSetEffortClock)

        let start = Date().addingTimeInterval(-12)
        store.startCurrentSetEffort(at: start)
        XCTAssertEqual(
            store.currentSetEffortClock?.elapsedSeconds(at: start.addingTimeInterval(7))
                ?? -1, 7, accuracy: 0.01
        )
        let firstSetID = try XCTUnwrap(store.currentSet?.id)
        store.completeCurrentDraftSet()

        let first = try XCTUnwrap(
            store.activeWorkout?.exercises.first?.sets.first
        )
        XCTAssertEqual(first.id, firstSetID)
        XCTAssertGreaterThanOrEqual(first.actualSetElapsedSeconds ?? 0, 11)
        XCTAssertNil(store.currentSetEffortClock)
        XCTAssertTrue(store.isResting)

        store.skipRest()
        let next = try XCTUnwrap(store.currentSetEffortClock)
        XCTAssertNotEqual(next.setID, firstSetID)
        XCTAssertLessThan(next.elapsedSeconds(), 2)
        XCTAssertEqual(store.currentSet?.setNumber, 2)
    }

    @MainActor
    func testEditingPreviousTargetWeightKeepsActualResultAndActiveSet() throws {
        let store = StrengthWorkoutStore()
        store.startFreestyle(watchSessionID: nil)
        store.appendExercise(exercise("Benkpress"), sets: 3, reps: 10)
        store.setDraft(reps: 10, weightKilograms: 60)
        store.completeCurrentDraftSet()

        let exerciseID = try XCTUnwrap(store.activeWorkout?.exercises.first?.id)
        let previousSet = try XCTUnwrap(store.activeWorkout?.exercises.first?.sets.first)
        let activeSetID = try XCTUnwrap(store.currentSet?.id)
        let originalVolume = store.activeWorkout?.totalVolumeKilograms ?? 0

        XCTAssertTrue(store.updateActiveSetTargetWeight(
            exerciseID: exerciseID, setID: previousSet.id,
            kilograms: 72.5
        ))
        let updated = try XCTUnwrap(store.activeWorkout?.exercises.first?.sets.first)
        XCTAssertEqual(updated.plannedWeightKilograms ?? 0, 72.5, accuracy: 0.001)
        XCTAssertEqual(updated.completedWeightKilograms ?? 0, 60, accuracy: 0.001)
        XCTAssertEqual(store.activeWorkout?.totalVolumeKilograms ?? 0,
                       originalVolume, accuracy: 0.001)
        XCTAssertEqual(store.currentSet?.id, activeSetID)
        XCTAssertFalse(store.updateActiveSetTargetWeight(
            exerciseID: exerciseID, setID: UUID(),
            kilograms: 72.5
        ))
    }

    @MainActor
    func testCoachLoadBasisCanChangeBeforeFirstSetButNeverAfter() throws {
        let store = StrengthWorkoutStore()
        store.startFreestyle(watchSessionID: nil)
        let dumbbell = exercise("Dumbbell Press", equipment: ["Dumbbell"])
        store.appendExercise(
            dumbbell, sets: 2, reps: 8,
            targetWeightKilograms: 20, restSeconds: 0
        )
        let id = try XCTUnwrap(store.currentExercise?.id)
        let firstSetID = try XCTUnwrap(store.currentSet?.id)
        XCTAssertNil(store.currentExercise?.exercise.coachLoadBasis)
        XCTAssertTrue(store.setActiveExerciseCoachLoadBasis(
            id, basis: .kilogramsPerHand
        ))
        XCTAssertEqual(
            store.currentExercise?.exercise.coachLoadBasis,
            .kilogramsPerHand
        )
        XCTAssertEqual(store.currentSet?.id, firstSetID)
        XCTAssertEqual(store.currentSet?.plannedWeightKilograms, 20)
        store.setDraft(reps: 8, weightKilograms: 20)
        store.completeCurrentDraftSet()
        let completedWeight = store.activeWorkout?.exercises.first?
            .sets.first?.completedWeightKilograms
        XCTAssertEqual(completedWeight, 20)

        XCTAssertFalse(store.setActiveExerciseCoachLoadBasis(
            id, basis: .totalKilograms
        ))
        XCTAssertEqual(
            store.activeWorkout?.exercises.first?.exercise.coachLoadBasis,
            .kilogramsPerHand
        )
        XCTAssertEqual(
            store.activeWorkout?.exercises.first?.sets.first?.completedWeightKilograms,
            completedWeight
        )
        XCTAssertFalse(store.setActiveExerciseCoachLoadBasis(
            UUID(), basis: .totalKilograms
        ))
    }

    @MainActor
    func testWatchOwnedStrengthSessionRejectsPhoneBasisEdits() throws {
        let store = StrengthWorkoutStore()
        store.startFreestyle(
            watchSessionID: UUID(), captureDevice: .appleWatch
        )
        store.appendExercise(
            exercise("Dumbbell Press", equipment: ["Dumbbell"]),
            sets: 2, reps: 8
        )
        let id = try XCTUnwrap(store.currentExercise?.id)
        XCTAssertFalse(store.setActiveExerciseCoachLoadBasis(
            id, basis: .kilogramsPerHand
        ))
        XCTAssertNil(store.currentExercise?.exercise.coachLoadBasis)
    }

    @MainActor
    func testBarWeightIsMetadataNotAdditionalLoggedKilograms() throws {
        let store = StrengthWorkoutStore()
        store.startFreestyle(watchSessionID: nil)
        store.appendExercise(exercise("Smithmaskin knebøy"), sets: 1, reps: 10)
        let id = try XCTUnwrap(store.currentExercise?.id)
        store.setDraft(reps: 10, weightKilograms: 60)
        XCTAssertTrue(store.setActiveExerciseBarWeight(id, kilograms: 20))
        XCTAssertEqual(store.draftWeightKilograms, 60, accuracy: 0.001)
        store.completeCurrentDraftSet()
        let result = try XCTUnwrap(store.activeWorkout?.exercises.first)
        XCTAssertEqual(result.barWeightKilograms, 20)
        XCTAssertEqual(result.sets[0].completedWeightKilograms, 60)
        XCTAssertEqual(store.activeWorkout?.totalVolumeKilograms ?? 0,
                       600, accuracy: 0.001)

        let encoded = try JSONEncoder().encode(result)
        let decoded = try JSONDecoder().decode(StrengthExerciseLog.self,
                                               from: encoded)
        XCTAssertEqual(decoded.barWeightKilograms, 20)
        XCTAssertEqual(decoded.sets[0].completedWeightKilograms, 60)
        XCTAssertFalse(store.canRemoveActiveExercise(id))
    }

    @MainActor
    private func overviewStore(_ names: [String]) -> StrengthWorkoutStore {
        let store = StrengthWorkoutStore()
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        for name in names { store.appendExercise(exercise(name), sets: 2, reps: 8) }
        return store
    }

    @MainActor
    private func upcoming(_ store: StrengthWorkoutStore) -> [String] {
        ATHLTHLiveExerciseOverview.parts(store.activeWorkout?.exercises ?? [], currentID: store.currentExercise?.id)
            .upcoming.flatMap(\.exercises).map(\.exercise.name)
    }

    @MainActor
    func testStartingALaterExerciseReturnsToTheOneThatWasLeft() throws {
        let store = overviewStore(["Squat", "Press", "Row", "Curl"])
        let ids = try XCTUnwrap(store.activeWorkout?.exercises.map(\.id))
        XCTAssertTrue(store.selectExerciseForNow(ids[0]))
        store.completeCurrentDraftSet()
        XCTAssertTrue(store.startExerciseNow(ids[2]))
        XCTAssertEqual(store.currentExercise?.exercise.name, "Row")
        XCTAssertEqual(upcoming(store), ["Squat", "Press", "Curl"])
        XCTAssertEqual(store.nextPendingExercise?.id, ids[0], "The list must show the order the workout really follows")
        XCTAssertEqual(store.activeWorkout?.totalCompletedSets, 1, "Moving on never records or removes a set")
    }

    @MainActor
    func testDoLaterPutsTheCurrentExerciseLast() throws {
        let store = overviewStore(["Squat", "Press", "Row"])
        let ids = try XCTUnwrap(store.activeWorkout?.exercises.map(\.id))
        XCTAssertTrue(store.selectExerciseForNow(ids[0]))
        XCTAssertTrue(store.startExerciseNow(ids[1], leavingCurrentLast: true))
        XCTAssertEqual(store.currentExercise?.id, ids[1])
        XCTAssertEqual(upcoming(store), ["Row", "Squat"])
    }

    @MainActor
    func testArrangingTheRestKeepsTheCurrentSet() throws {
        let store = overviewStore(["Squat", "Press", "Row", "Curl"])
        let ids = try XCTUnwrap(store.activeWorkout?.exercises.map(\.id))
        XCTAssertTrue(store.selectExerciseForNow(ids[1]))
        let set = store.currentSet?.id
        XCTAssertEqual(upcoming(store), ["Row", "Curl", "Squat"])
        XCTAssertTrue(store.arrangeRemainingExercises([ids[3], ids[0], ids[2]]))
        XCTAssertEqual(upcoming(store), ["Curl", "Squat", "Row"])
        XCTAssertEqual(store.currentExercise?.id, ids[1])
        XCTAssertEqual(store.currentSet?.id, set)
        XCTAssertEqual(store.nextPendingExercise?.id, ids[3])
    }

    @MainActor
    func testACircuitMovesAsOneAndIsOnlyShownWhenItExists() throws {
        let store = overviewStore(["Squat", "Press", "Row", "Curl"])
        let ids = try XCTUnwrap(store.activeWorkout?.exercises.map(\.id))
        XCTAssertTrue(store.selectExerciseForNow(ids[0]))
        XCTAssertTrue(ATHLTHLiveExerciseOverview.units(store.activeWorkout?.exercises ?? []).allSatisfy { $0.style == nil })
        store.groupExercises(ids: [ids[1], ids[3]], style: .circuit)
        XCTAssertTrue(store.arrangeRemainingExercises([ids[2]]))
        XCTAssertEqual(upcoming(store), ["Row", "Press", "Curl"])
        let units = ATHLTHLiveExerciseOverview.units(store.activeWorkout?.exercises ?? [])
        XCTAssertEqual(units.count, 3)
        XCTAssertEqual(units.last?.style, .circuit)
        XCTAssertEqual(units.last?.nextExercise?.id, ids[1])
    }

    @MainActor
    func testRemovedExerciseComesBackWhereItWas() throws {
        let store = overviewStore(["Squat", "Press", "Row"])
        let ids = try XCTUnwrap(store.activeWorkout?.exercises.map(\.id))
        XCTAssertTrue(store.selectExerciseForNow(ids[0]))
        XCTAssertTrue(store.removeExerciseKeepingUndo(ids[1]))
        XCTAssertEqual(upcoming(store), ["Row"])
        XCTAssertTrue(store.canRestoreRemovedWork)
        XCTAssertTrue(store.restoreRemovedWork())
        XCTAssertEqual(store.activeWorkout?.exercises.map(\.id), ids)
        XCTAssertEqual(store.currentExercise?.id, ids[0])
        XCTAssertFalse(store.canRestoreRemovedWork)
    }

    @MainActor
    func testShorteningKeepsDoneSetsAndCanBeUndone() throws {
        let store = StrengthWorkoutStore()
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        for name in ["Squat", "Press", "Row"] { store.appendExercise(exercise(name), sets: 4, reps: 8) }
        let ids = try XCTUnwrap(store.activeWorkout?.exercises.map(\.id))
        XCTAssertTrue(store.selectExerciseForNow(ids[0]))
        store.completeCurrentDraftSet()
        let before = try XCTUnwrap(store.activeWorkout)
        let parts = ATHLTHLiveExerciseOverview.parts(before.exercises, currentID: ids[0])
        let plan = ATHLTHLiveWorkoutShortening.plan(parts, within: 10 * 60)
        XCTAssertTrue(plan.fits)
        XCTAssertLessThanOrEqual(plan.seconds, 10 * 60)
        XCTAssertFalse(plan.removed.contains(ids[0]), "What you are doing is never removed")
        XCTAssertEqual(store.activeWorkout, before, "A suggestion changes nothing")

        XCTAssertTrue(store.applyShortening(plan))
        XCTAssertEqual(store.activeWorkout?.totalCompletedSets, 1)
        let after = ATHLTHLiveExerciseOverview.parts(store.activeWorkout?.exercises ?? [], currentID: store.currentExercise?.id)
        let units = [after.now].compactMap { $0 } + after.upcoming
        XCTAssertEqual(ATHLTHLiveExerciseOverview.remainingSeconds(units), plan.seconds)

        XCTAssertTrue(store.restoreRemovedWork())
        XCTAssertEqual(store.activeWorkout?.exercises.map(\.id), ids)
        XCTAssertEqual(store.activeWorkout?.exercises.map(\.sets.count), [4, 4, 4])
    }

    @MainActor
    func testSwappingHalfwayKeepsTheSetsThatWereDone() throws {
        let store = overviewStore(["Squat", "Press"])
        let ids = try XCTUnwrap(store.activeWorkout?.exercises.map(\.id))
        XCTAssertTrue(store.selectExerciseForNow(ids[1]))
        store.completeCurrentDraftSet()
        XCTAssertTrue(store.replacePendingStrengthExercise(ids[1], with: exercise("Deadlift")))
        let logs = try XCTUnwrap(store.activeWorkout?.exercises)
        XCTAssertEqual(logs.map(\.exercise.name), ["Squat", "Press", "Deadlift"])
        XCTAssertEqual(logs[1].sets.filter(\.isCompleted).count, 1)
        XCTAssertTrue(logs[1].isCompleted)
        XCTAssertEqual(logs[2].sets.count, 1)
        XCTAssertNil(logs[2].sets[0].plannedWeightKilograms)
        XCTAssertEqual(store.currentExercise?.id, logs[2].id)
        XCTAssertEqual(store.activeWorkout?.totalCompletedSets, 1)
    }

    @MainActor
    func testSavedWorkoutTakesOverOrderSwapAndRemoval() throws {
        func block(_ sequence: Int, _ title: String, sets: Int) -> WorkoutTemplateBlock {
            var block = WorkoutTemplateBlock(
                sequence: sequence, kind: .exercise, title: title, exerciseSlug: nil, distanceMeters: nil,
                repetitions: 8, durationSeconds: nil, targetWeightKilograms: 40, loadNote: nil, notes: nil, phase: .main)
            block.setCount = sets
            block.exerciseID = UUID()
            return block
        }
        let source = [block(0, "Squat", sets: 3), block(1, "Press", sets: 3), block(2, "Row", sets: 2)]
        var workout = StrengthWorkoutLog(
            id: UUID(), plannedSessionID: nil, watchSessionID: nil, captureDevice: .iPhone, trackingMode: .simple,
            title: "Test", startedAt: Date(), endedAt: nil,
            exercises: StrengthWorkoutStore.strengthExerciseLogsFromBlocks(source),
            healthMetrics: LinkedHealthWorkoutMetrics(healthKitWorkoutUUID: nil, duration: nil, activeCalories: nil,
                                                      averageHeartRate: nil, maxHeartRate: nil))
        let same = try XCTUnwrap(ATHLTHLiveWorkoutPlanUpdate.blocks(source, from: workout))
        XCTAssertTrue(ATHLTHLiveWorkoutPlanUpdate.sameRecipe(source, same), "An unchanged workout has nothing to save")

        workout.exercises = [workout.exercises[2], workout.exercises[0]]
        workout.exercises[1].sets.removeLast()
        let updated = try XCTUnwrap(ATHLTHLiveWorkoutPlanUpdate.blocks(source, from: workout))
        XCTAssertEqual(updated.map(\.title), ["Row", "Squat"])
        XCTAssertEqual(updated.map(\.setCount), [2, 2])
        XCTAssertEqual(updated.map(\.sequence), [0, 1])
        XCTAssertFalse(ATHLTHLiveWorkoutPlanUpdate.sameRecipe(source, updated))
        XCTAssertFalse(ATHLTHLiveWorkoutPlanUpdate.summary(
            planned: source.map { (id: $0.exerciseID, sets: $0.setCount ?? 1) }, workout: workout).isEmpty)
    }

    @MainActor
    func testTheSetsThatAreNotStartedCanGetOtherReps() throws {
        let store = StrengthWorkoutStore()
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        store.appendExercise(exercise("Press"), sets: 3, reps: 10, restSeconds: 90)
        let item = try XCTUnwrap(store.activeWorkout?.exercises.first)
        store.startCurrentSetEffort()
        for set in item.sets.dropFirst() {
            XCTAssertTrue(store.updatePendingStrengthSet(exerciseID: item.id, setID: set.id, reps: 8,
                duration: nil, weight: nil, rest: nil, resistance: nil))
        }
        XCTAssertFalse(store.updatePendingStrengthSet(exerciseID: item.id, setID: item.sets[0].id, reps: 8,
            duration: nil, weight: nil, rest: nil, resistance: nil), "The set in progress is left alone")
        let after = try XCTUnwrap(store.activeWorkout?.exercises.first)
        XCTAssertEqual(after.sets.map(\.plannedReps), [10, 8, 8])
        XCTAssertEqual(after.sets.map(\.restSeconds), item.sets.map(\.restSeconds))
        XCTAssertEqual(after.sets.map(\.plannedWeightKilograms), item.sets.map(\.plannedWeightKilograms))
    }

    @MainActor
    private func finishedLog(_ names: [String]) throws -> StrengthWorkoutLog {
        try XCTUnwrap(overviewStore(names).activeWorkout)
    }

    @MainActor
    func testFinishedWorkoutAccountsForEverySecond() throws {
        var log = try finishedLog(["Squat", "Press"])
        let start = log.startedAt
        // Two measured sets of each: 40 s of training, 80 s pause, 180 s between exercises.
        let ends: [TimeInterval] = [100, 220, 440, 560]
        for (index, seconds) in ends.enumerated() {
            log.exercises[index / 2].sets[index % 2].completedAt = start.addingTimeInterval(seconds)
            log.exercises[index / 2].sets[index % 2].completedReps = 8
            log.exercises[index / 2].sets[index % 2].actualSetElapsedSeconds = 40
        }
        log.endedAt = start.addingTimeInterval(1_160)
        let time = ATHLTHFinishedWorkoutTimeline(workout: log)
        XCTAssertEqual(time.blocks.count, 2)
        XCTAssertEqual(time.before, 60, accuracy: 0.01)
        XCTAssertEqual(time.work, 160, accuracy: 0.01)
        XCTAssertEqual(time.betweenSets, 160, accuracy: 0.01)
        XCTAssertEqual(time.betweenExercises, 180, accuracy: 0.01)
        XCTAssertEqual(time.after, 600, accuracy: 0.01)
        XCTAssertEqual(time.unmeasured, 0, accuracy: 0.01)
        XCTAssertEqual(time.blocks[0].total, 160, accuracy: 0.01)
        XCTAssertEqual(time.before + time.work + time.betweenSets + time.betweenExercises + time.after,
                       time.total, accuracy: 0.01)
    }

    @MainActor
    func testSetsWithoutAClockAreNeverCalledTraining() throws {
        var log = try finishedLog(["Squat"])
        let start = log.startedAt
        log.exercises[0].sets[0].completedAt = start.addingTimeInterval(120)
        log.exercises[0].sets[0].completedReps = 8
        log.exercises[0].sets[0].actualRestAfterSeconds = 90
        log.exercises[0].sets[1].completedAt = start.addingTimeInterval(300)
        log.exercises[0].sets[1].completedReps = 8
        log.endedAt = start.addingTimeInterval(310)
        let time = ATHLTHFinishedWorkoutTimeline(workout: log)
        XCTAssertEqual(time.work, 0)
        XCTAssertNil(time.blocks.first?.rows.first?.work)
        XCTAssertEqual(time.betweenSets, 90, accuracy: 0.01)
        XCTAssertEqual(time.unmeasured, 210, accuracy: 0.01)
        XCTAssertEqual(time.after, 10, accuracy: 0.01)
    }

    @MainActor
    func testGoingBackToAnExerciseIsShownInTheOrderItHappened() throws {
        var log = try finishedLog(["Squat", "Press"])
        let start = log.startedAt
        for (seconds, place) in [(100.0, (0, 0)), (200.0, (1, 0)), (300.0, (0, 1))] {
            log.exercises[place.0].sets[place.1].completedAt = start.addingTimeInterval(seconds)
            log.exercises[place.0].sets[place.1].completedReps = 8
        }
        log.endedAt = start.addingTimeInterval(300)
        let blocks = ATHLTHFinishedWorkoutTimeline(workout: log).blocks
        XCTAssertEqual(blocks.compactMap { $0.exercises.first?.exercise.name }, ["Squat", "Press", "Squat"])
        XCTAssertEqual(blocks.map(\.isReturn), [false, false, true])
    }
}
