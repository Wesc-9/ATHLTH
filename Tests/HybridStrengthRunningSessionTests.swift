import Foundation
import XCTest
@testable import ATHLTH

final class HybridStrengthRunningSessionTests: XCTestCase {
    private func emptyStrengthPlan() -> PlannedSession {
        PlannedSession(
            id: UUID(), title: "Strength", kind: .strength,
            scheduledStart: nil, durationMinutes: 30,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: nil
        )
    }

    @MainActor
    private func intervalPlan() -> PlannedSession {
        let template = RunningWorkoutLibraryStore.builtInTemplates.first {
            ["4 × 4 intervaller", "4 × 4 intervals"].contains($0.title)
        }!
        return PlannedSession(
            id: UUID(), title: template.title, kind: .running,
            scheduledStart: nil, durationMinutes: nil,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: template.summary,
            runningWorkout: template
        )
    }

    @MainActor
    func testFreeTreadmillUsesCountUpAndKeepsOneRecording() throws {
        let store = StrengthWorkoutStore()
        store.start(session: emptyStrengthPlan(), watchSessionID: nil,
            trackingMode: .advanced, captureDevice: .iPhone)
        let original = try XCTUnwrap(store.activeWorkout)
        XCTAssertTrue(store.appendFreeTreadmillPart(startNow: true))
        XCTAssertEqual(store.currentSet?.hybridPhaseKind, "free")
        XCTAssertNil(store.currentSet?.plannedDurationSeconds)
        XCTAssertNil(store.currentTimedSetCountdown)
        let clock = try XCTUnwrap(store.currentSetEffortClock)
        store.completeCurrentDraftSet(completedAt: clock.startedAt.addingTimeInterval(360))
        XCTAssertEqual(store.activeWorkout?.id, original.id)
        XCTAssertEqual(store.activeWorkout?.exercises.first?.sets.first?.completedDurationSeconds, 360)
        XCTAssertTrue(store.continueFreeTrainingBetweenExercises())
    }

    @MainActor
    func testManualPauseFreezesPhoneHybridIntervalAndPreservesRecording() throws {
        let store = StrengthWorkoutStore()
        defer { store.discardActiveWorkout() }
        store.start(session: emptyStrengthPlan(), watchSessionID: nil,
            trackingMode: .advanced, captureDevice: .iPhone)
        let original = try XCTUnwrap(store.activeWorkout)
        let run = try XCTUnwrap(ATHLTHHybridWorkoutLaunchPlan.quickTreadmillPart(minutes: 12))
        XCTAssertTrue(store.appendWorkoutDuringSession(run, startNow: true))
        let timer = try XCTUnwrap(store.currentTimedSetCountdown)
        let started = try XCTUnwrap(timer.resumedAt)
        let pause = started.addingTimeInterval(60)
        XCTAssertTrue(store.supportsManualWorkoutPause)
        store.toggleManualWorkoutPause(expectedID: original.id, at: pause)
        let frozen = try XCTUnwrap(store.currentTimedSetCountdown)
        XCTAssertFalse(frozen.isRunning)
        XCTAssertEqual(frozen.remaining(at: pause.addingTimeInterval(900)), 660, accuracy: 0.01)
        store.advanceEmbeddedIntervalIfNeeded(at: pause.addingTimeInterval(900))
        XCTAssertEqual(store.currentSet?.id, timer.setID)
        XCTAssertEqual(store.activeWorkout?.totalCompletedSets, 0)
        let resume = pause.addingTimeInterval(900)
        store.toggleManualWorkoutPause(expectedID: original.id, at: resume)
        let resumed = try XCTUnwrap(store.currentTimedSetCountdown)
        XCTAssertTrue(resumed.isRunning)
        XCTAssertEqual(resumed.remaining(at: resume.addingTimeInterval(30)), 630, accuracy: 0.01)
        XCTAssertEqual(store.activeWorkout?.id, original.id)
    }

    @MainActor
    func testQuickTreadmillSwitchKeepsOriginalStrengthRecording() throws {
        let store = StrengthWorkoutStore()
        let watchID = UUID()
        store.start(session: emptyStrengthPlan(), watchSessionID: watchID,
            trackingMode: .advanced, captureDevice: .appleWatch)
        let original = try XCTUnwrap(store.activeWorkout)
        let run = try XCTUnwrap(ATHLTHHybridWorkoutLaunchPlan.quickTreadmillPart(minutes: 12))
        XCTAssertTrue(store.appendWorkoutDuringSession(run, startNow: true))
        XCTAssertEqual(store.activeWorkout?.id, original.id)
        XCTAssertEqual(store.activeWorkout?.watchSessionID, watchID)
        XCTAssertEqual(store.currentExercise?.isEmbeddedRunningInterval, true)
        XCTAssertEqual(store.currentSet?.plannedDurationSeconds, 720)
        XCTAssertNil(ATHLTHHybridWorkoutLaunchPlan.quickTreadmillPart(minutes: 0))
        XCTAssertNil(ATHLTHHybridWorkoutLaunchPlan.quickTreadmillPart(minutes: 121))
    }

    @MainActor
    func testFourByFourAppendsNinePhasesUnderOneWorkoutID() throws {
        let store = StrengthWorkoutStore()
        let watchSessionID = UUID()
        store.start(
            session: emptyStrengthPlan(), watchSessionID: watchSessionID,
            trackingMode: .advanced, captureDevice: .appleWatch
        )
        let before = try XCTUnwrap(store.activeWorkout?.id)
        XCTAssertTrue(store.appendWorkoutDuringSession(intervalPlan()))

        let workout = try XCTUnwrap(store.activeWorkout)
        XCTAssertEqual(workout.id, before)
        XCTAssertEqual(workout.watchSessionID, watchSessionID)
        XCTAssertEqual(workout.captureDevice, .appleWatch)
        XCTAssertEqual(workout.exercises.count, 1)

        let phases = try XCTUnwrap(workout.exercises.first)
        XCTAssertTrue(phases.isEmbeddedRunningInterval == true)
        XCTAssertEqual(phases.sets.count, 9)
        XCTAssertEqual(
            phases.sets.compactMap(\.plannedDurationSeconds).reduce(0, +),
            42 * 60
        )
        XCTAssertTrue(phases.sets.allSatisfy { $0.hybridPhaseKind != nil })
        XCTAssertEqual(workout.totalCompletedSets, 0)

        // Watch must know this is a running phase even though HealthKit
        // retains one combined strength workout.
        let watch = try XCTUnwrap(store.watchSnapshot)
        XCTAssertEqual(watch.isEmbeddedRunningInterval, true)
        XCTAssertEqual(watch.exerciseName, "Treadmill Running")
        XCTAssertNotNil(watch.embeddedRunningPhaseTitle)
        XCTAssertNotNil(watch.embeddedRunningPhaseKind)
        let wire = try JSONEncoder().encode(watch)
        let restored = try JSONDecoder().decode(
            WatchStrengthSessionSnapshot.self, from: wire
        )
        XCTAssertEqual(restored.isEmbeddedRunningInterval, true)
        XCTAssertEqual(restored.embeddedRunningPhaseTitle, watch.embeddedRunningPhaseTitle)
    }

    @MainActor
    func testExistingStrengthSetIDsSurviveAppendingAnotherWorkout() throws {
        let exercise = PlannedExercise(
            id: UUID(),
            exerciseID: nil,
            embeddedExercise: ExerciseSnapshot(
                name: "Squat", instructions: [],
                primaryMuscles: ["Quadriceps"], equipment: ["Barbell"],
                imageURL: nil
            ),
            sets: 3, reps: 8, targetWeightKilograms: 50,
            targetRPE: nil, restSeconds: 90,
            notes: nil, targetRIR: nil, supersetGroupID: nil,
            progression: .none
        )
        var plan = emptyStrengthPlan()
        plan.exercises = [exercise]

        let store = StrengthWorkoutStore()
        store.start(
            session: plan, watchSessionID: UUID(),
            trackingMode: .advanced, captureDevice: .appleWatch
        )
        let original = try XCTUnwrap(store.activeWorkout)
        let originalIDs = original.exercises[0].sets.map(\.id)
        XCTAssertTrue(store.appendWorkoutDuringSession(intervalPlan()))
        let updated = try XCTUnwrap(store.activeWorkout)

        XCTAssertEqual(updated.id, original.id)
        XCTAssertEqual(updated.watchSessionID, original.watchSessionID)
        XCTAssertEqual(updated.exercises[0].sets.map(\.id), originalIDs)
        XCTAssertFalse(updated.exercises[0].isCompleted)
        XCTAssertTrue(updated.exercises.last?.isEmbeddedRunningInterval == true)
    }

    @MainActor
    func testDistanceOnlyOutdoorRunIsRejectedWithoutMutatingSession() throws {
        let store = StrengthWorkoutStore()
        store.start(
            session: emptyStrengthPlan(), watchSessionID: UUID(),
            trackingMode: .advanced, captureDevice: .appleWatch
        )
        let original = try XCTUnwrap(store.activeWorkout)
        let distanceRun = PlannedSession(
            id: UUID(), title: "Outdoor 5 km",
            kind: .running, scheduledStart: nil,
            durationMinutes: nil, targetDistanceKilometers: 5,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: nil
        )
        XCTAssertFalse(store.appendWorkoutDuringSession(distanceRun))
        XCTAssertEqual(store.activeWorkout?.id, original.id)
        XCTAssertEqual(store.activeWorkout?.exercises.count, 0)
    }

    @MainActor
    func testRunPhaseAutoAdvancePreservesWorkoutIdentity() throws {
        let store = StrengthWorkoutStore()
        store.start(
            session: emptyStrengthPlan(), watchSessionID: UUID(),
            trackingMode: .advanced, captureDevice: .iPhone
        )
        XCTAssertTrue(store.appendWorkoutDuringSession(intervalPlan()))
        let workoutID = try XCTUnwrap(store.activeWorkout?.id)
        store.startOrResumeTimedSet()
        let started = Date()
        store.advanceEmbeddedIntervalIfNeeded(
            at: started.addingTimeInterval(10 * 60 + 1)
        )
        XCTAssertEqual(store.activeWorkout?.id, workoutID)
        XCTAssertGreaterThanOrEqual(
            store.currentExercise?.sets.filter(\.isCompleted).count ?? 0,
            1
        )
    }
}

extension HybridStrengthRunningSessionTests {
    @MainActor
    func testWatchExerciseQueueKeepsRestAndDeduplicatesAcknowledgementRetry() throws {
        let owner = UUID()
        let store = StrengthWorkoutStore()
        store.switchAccount(owner)
        defer { store.discardActiveWorkout() }
        store.startFreestyle(watchSessionID: UUID(), captureDevice: .appleWatch)

        func exercise(_ name: String) -> Exercise {
            .init(id: UUID(), origin: .custom, ownerID: owner, name: name, instructions: [],
                primaryMuscles: ["Chest"], secondaryMuscles: [], equipment: [], imageURL: nil,
                isVisibleOutsideOwnerLibrary: false)
        }

        let current = exercise("Test bench press")
        store.appendExercise(current, sets: 2, restSeconds: 90)
        store.completeCurrentSet(reps: 8, weightKilograms: 40, rpe: 7)
        let workout = try XCTUnwrap(store.activeWorkout)
        let restEnd = try XCTUnwrap(store.restEndsAt)
        let restStart = try XCTUnwrap(store.restStartedAt)
        let log = try XCTUnwrap(workout.exercises.first)
        let added = exercise("Test shoulder press")
        let command = WatchStrengthExercisePickerRequest(id: UUID(), ownerID: owner,
            workoutID: workout.id, watchStartedAt: workout.startedAt, sentAt: Date(),
            filter: .shoulders, offset: 0, exerciseID: added.id)

        XCTAssertTrue(store.queueExerciseFromWatch(added, request: command))
        XCTAssertTrue(store.queueExerciseFromWatch(added, request: command))
        XCTAssertEqual(store.activeWorkout?.id, workout.id)
        XCTAssertEqual(store.activeWorkout?.exercises.count, 2)
        XCTAssertEqual(store.activeWorkout?.exercises.last?.id, command.id)
        XCTAssertEqual(store.currentExercise?.id, log.id)
        XCTAssertEqual(store.activeWorkout?.exercises.first?.sets, log.sets)
        XCTAssertEqual(store.restEndsAt, restEnd)
        XCTAssertEqual(store.restStartedAt, restStart)
        XCTAssertTrue(store.watchSnapshot?.hasNextExercise == true)

        let unknownOwner = WatchStrengthExercisePickerRequest(id: UUID(), ownerID: UUID(),
            workoutID: workout.id, watchStartedAt: workout.startedAt, sentAt: Date(),
            filter: .all, offset: 12, exerciseID: added.id)
        XCTAssertFalse(store.queueExerciseFromWatch(added, request: unknownOwner))
        XCTAssertEqual(store.activeWorkout?.exercises.count, 2)

        store.completeCurrentSet(reps: 8, weightKilograms: 40, rpe: 7,
                                 completedAt: restEnd.addingTimeInterval(1))
        XCTAssertEqual(store.currentExercise?.id, log.id)
        XCTAssertTrue(store.watchSnapshot?.currentExerciseComplete == true)
        let nextRest = try XCTUnwrap(store.restStartedAt)
        store.moveToNextExercise(at: nextRest.addingTimeInterval(10))
        XCTAssertEqual(store.currentExercise?.id, command.id)
        XCTAssertEqual(store.activeWorkout?.id, workout.id)
    }

    @MainActor
    func testLockedPlannedStrengthDoesNotAcceptWatchExercisePicker() throws {
        let owner = UUID()
        let store = StrengthWorkoutStore()
        store.switchAccount(owner)
        defer { store.discardActiveWorkout() }
        var plan = emptyStrengthPlan()
        plan.exercises = [PlannedExercise(
            id: UUID(), exerciseID: nil,
            embeddedExercise: ExerciseSnapshot(name: "Squat", instructions: [],
                primaryMuscles: ["Quadriceps"], equipment: ["Barbell"], imageURL: nil),
            sets: 3, reps: 8, targetWeightKilograms: nil, targetRPE: nil,
            restSeconds: 90, notes: nil, targetRIR: nil, supersetGroupID: nil,
            progression: .none)]
        store.start(session: plan, watchSessionID: UUID(),
            trackingMode: .advanced, captureDevice: .appleWatch)
        let workout = try XCTUnwrap(store.activeWorkout)
        XCTAssertFalse(workout.exercises.isEmpty)
        let request = WatchStrengthExercisePickerRequest(id: UUID(), ownerID: owner,
            workoutID: workout.id, watchStartedAt: workout.startedAt, sentAt: Date(),
            filter: .all, offset: 0, exerciseID: nil)
        XCTAssertFalse(store.acceptsWatchExercisePicker(request))
        XCTAssertEqual(store.watchSnapshot?.supportsLiveExercisePicker, false)
    }

    @MainActor
    func testEmptyPlannedStrengthAllowsLiveExerciseBuilding() throws {
        let owner = UUID()
        let store = StrengthWorkoutStore()
        store.switchAccount(owner)
        defer { store.discardActiveWorkout() }
        store.start(session: emptyStrengthPlan(), watchSessionID: UUID(),
            trackingMode: .advanced, captureDevice: .appleWatch)
        let workout = try XCTUnwrap(store.activeWorkout)
        XCTAssertTrue(workout.exercises.isEmpty)
        let request = WatchStrengthExercisePickerRequest(id: UUID(), ownerID: owner,
            workoutID: workout.id, watchStartedAt: workout.startedAt, sentAt: Date(),
            filter: .all, offset: 0, exerciseID: nil)
        XCTAssertTrue(store.acceptsWatchExercisePicker(request))
        XCTAssertEqual(store.watchSnapshot?.supportsLiveExercisePicker, true)
    }

    @MainActor
    func testWatchExercisePickerScopeFreshnessAndPageBound() {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        let owner = UUID(), workout = UUID()
        func request(offset: Int, sentAt: Date, startedAt: Date) -> WatchStrengthExercisePickerRequest {
            .init(id: UUID(), ownerID: owner, workoutID: workout, watchStartedAt: startedAt, sentAt: sentAt,
                  filter: .calves, offset: offset, exerciseID: nil)
        }
        let valid = request(offset: 12, sentAt: start, startedAt: start)
        XCTAssertTrue(valid.matches(owner: owner, workout: workout, startedAt: start, now: start))
        XCTAssertFalse(valid.matches(owner: owner, workout: UUID(), startedAt: start, now: start))
        XCTAssertFalse(valid.matches(owner: owner, workout: workout, startedAt: start,
                                     now: start.addingTimeInterval(31)))
        XCTAssertFalse(request(offset: -12, sentAt: start, startedAt: start)
            .matches(owner: owner, workout: workout, startedAt: start, now: start))
        XCTAssertFalse(request(offset: 5, sentAt: start, startedAt: start)
            .matches(owner: owner, workout: workout, startedAt: start, now: start))
        XCTAssertFalse(request(offset: 0, sentAt: start, startedAt: start.addingTimeInterval(-91))
            .matches(owner: owner, workout: workout, startedAt: start, now: start))
        XCTAssertEqual(WatchStrengthExerciseFilter.muscleFilters.compactMap(\.canonicalMuscle),
                       ExerciseLibraryStore.commonMuscleFilters)
    }
}
