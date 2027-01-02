import Foundation
import XCTest
@testable import ATHLTH

final class StrengthWorkoutCompletionRecoveryTests: XCTestCase {
    @MainActor
    func testResizePreservesLiveDraftAcrossRecovery() throws {
        let owner = UUID()
        defer {
            UserDefaults.standard.removeObject(forKey: AccountLocalStorage.key("strengthActive", userID: owner))
            UserDefaults.standard.removeObject(forKey: AccountLocalStorage.key("strengthHistory", userID: owner))
            StrengthWorkoutCompletionJournal.remove(userID: owner)
        }
        let store = StrengthWorkoutStore()
        store.switchAccount(owner)
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        store.appendExercise(Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil,
            name: "Bench Press", instructions: [], primaryMuscles: [], secondaryMuscles: [],
            equipment: [], imageURL: nil, isVisibleOutsideOwnerLibrary: true), sets: 2, reps: 8)
        let exercise = try XCTUnwrap(store.activeWorkout?.exercises.first)
        let selected = try XCTUnwrap(store.currentSet?.id)
        store.setDraft(reps: 13, weightKilograms: 62.5, restSeconds: 75, rpe: 7)
        store.setDraft(weightKilograms: .nan, rpe: .infinity)
        XCTAssertTrue(store.adjustActiveExerciseSetCount(exercise.id, to: 4))
        XCTAssertTrue(store.adjustActiveExerciseSetCount(exercise.id, to: 3))
        let recovered = StrengthWorkoutStore()
        recovered.switchAccount(owner)
        XCTAssertEqual(recovered.currentSet?.id, selected)
        XCTAssertEqual(recovered.currentExercise?.sets.count, 3)
        XCTAssertEqual(recovered.draftReps, 13)
        XCTAssertEqual(recovered.draftWeightKilograms, 62.5)
        XCTAssertEqual(recovered.draftRestSeconds, 75)
        XCTAssertEqual(recovered.draftRPE, 7)
        XCTAssertFalse(recovered.adjustActiveExerciseSetCount(exercise.id, to: 2))
    }

    @MainActor
    func testLeavingSharedOrderSurvivesAccountCheckpointRecovery() throws {
        let owner = UUID(), other = UUID(), action = UUID(), occurrence = UUID()
        defer {
            for user in [owner, other] {
                UserDefaults.standard.removeObject(forKey: AccountLocalStorage.key("strengthActive", userID: user))
                UserDefaults.standard.removeObject(forKey: AccountLocalStorage.key("strengthHistory", userID: user))
                StrengthWorkoutCompletionJournal.remove(userID: user)
            }
        }
        let store = StrengthWorkoutStore()
        store.switchAccount(owner)
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        store.appendExercise(Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil,
            name: "Shared squat", instructions: [], primaryMuscles: [], secondaryMuscles: [],
            equipment: [], imageURL: nil, isVisibleOutsideOwnerLibrary: true),
            sets: 2, reps: 8, sharedOccurrenceID: occurrence)
        let original = try XCTUnwrap(store.activeWorkout)
        store.applySharedExecutionOrder([occurrence], workoutID: original.id)
        XCTAssertTrue(store.isFollowingSharedOrder)
        store.leaveSharedExecutionOrder(actionID: action, workoutID: original.id)
        XCTAssertFalse(store.isFollowingSharedOrder)
        store.switchAccount(other)
        XCTAssertFalse(store.hasLocallyExitedSharedOrder(actionID: action, workoutID: original.id))
        store.switchAccount(owner)
        XCTAssertEqual(store.activeWorkout?.id, original.id)
        XCTAssertTrue(store.hasLocallyExitedSharedOrder(actionID: action, workoutID: original.id))
        XCTAssertFalse(store.hasLocallyExitedSharedOrder(actionID: UUID(), workoutID: original.id))
        XCTAssertFalse(store.isFollowingSharedOrder)
        XCTAssertEqual(store.activeWorkout?.exercises.first?.sets.map(\.id), original.exercises.first?.sets.map(\.id))
        store.discardActiveWorkout()
    }

    @MainActor
    func testManualStrengthPauseExcludesOnlyExplicitPauseAndKeepsWorkoutIdentity() throws {
        let owner = UUID()
        defer {
            UserDefaults.standard.removeObject(forKey: AccountLocalStorage.key("strengthActive", userID: owner))
            UserDefaults.standard.removeObject(forKey: AccountLocalStorage.key("strengthHistory", userID: owner))
            StrengthWorkoutCompletionJournal.remove(userID: owner)
        }
        let store = StrengthWorkoutStore()
        store.switchAccount(owner)
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        let original = try XCTUnwrap(store.activeWorkout)
        let pause = original.startedAt.addingTimeInterval(300)
        store.toggleManualWorkoutPause(expectedID: original.id, at: pause)
        let paused = try XCTUnwrap(store.activeWorkout)
        XCTAssertEqual(paused.manualPausedAt, pause)
        XCTAssertEqual(store.elapsedSessionSeconds(for: paused, at: pause.addingTimeInterval(120)), 300, accuracy: 0.01)
        store.toggleManualWorkoutPause(expectedID: original.id, at: pause.addingTimeInterval(120))
        let resumed = try XCTUnwrap(store.activeWorkout)
        XCTAssertEqual(resumed.id, original.id)
        XCTAssertNil(resumed.manualPausedAt)
        XCTAssertEqual(resumed.excludedRecoverySeconds ?? 0, 120, accuracy: 0.01)
        XCTAssertEqual(store.elapsedSessionSeconds(for: resumed, at: pause.addingTimeInterval(180)), 360, accuracy: 0.01)
        store.discardActiveWorkout()
    }

    @MainActor
    func testActiveSummarySurvivesCheckpointRecoveryWithoutCrossingAccounts() throws {
        let owner = UUID()
        let other = UUID()
        defer {
            for id in [owner, other] {
                UserDefaults.standard.removeObject(forKey: AccountLocalStorage.key("strengthActive", userID: id))
                UserDefaults.standard.removeObject(forKey: AccountLocalStorage.key("strengthHistory", userID: id))
                StrengthWorkoutCompletionJournal.remove(userID: id)
            }
        }
        let store = StrengthWorkoutStore()
        store.switchAccount(owner)
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        let original = try XCTUnwrap(store.activeWorkout)
        store.setActiveSummaryWorkoutID(original.id)
        XCTAssertEqual(store.activeSummaryWorkoutID, original.id)
        store.setActiveSummaryWorkoutID(UUID())
        XCTAssertEqual(store.activeSummaryWorkoutID, original.id)
        store.switchAccount(other)
        XCTAssertNil(store.activeSummaryWorkoutID)
        store.switchAccount(owner)
        XCTAssertEqual(store.activeWorkout?.id, original.id)
        XCTAssertEqual(store.activeSummaryWorkoutID, original.id)
        XCTAssertTrue(store.isPhoneRecoveryPending)
        let savedAt = try XCTUnwrap(store.recoveredCheckpointSavedAt)
        store.acknowledgeRecoveredWorkout(at: savedAt.addingTimeInterval(120))
        XCTAssertFalse(store.isPhoneRecoveryPending)
        XCTAssertEqual(store.activeWorkout?.excludedRecoverySeconds ?? 0, 120, accuracy: 0.01)
        XCTAssertEqual(store.activeSummaryWorkoutID, original.id)
        store.discardActiveWorkout()
        XCTAssertNil(store.activeSummaryWorkoutID)
    }

    @MainActor
    func testManualPauseRejectsStrengthQueueMutationsUntilResumed() throws {
        let owner = UUID()
        defer {
            UserDefaults.standard.removeObject(forKey: AccountLocalStorage.key("strengthActive", userID: owner))
            UserDefaults.standard.removeObject(forKey: AccountLocalStorage.key("strengthHistory", userID: owner))
            StrengthWorkoutCompletionJournal.remove(userID: owner)
        }
        let store = StrengthWorkoutStore()
        store.switchAccount(owner)
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        let exercise = Exercise(
            id: UUID(), origin: .publicCatalog, ownerID: nil,
            name: "Pause regression squat", instructions: [],
            primaryMuscles: ["Quadriceps"], secondaryMuscles: [],
            equipment: [], imageURL: nil, isVisibleOutsideOwnerLibrary: true
        )
        store.appendExercise(exercise, sets: 2, reps: 8, restSeconds: 60)
        let original = try XCTUnwrap(store.activeWorkout)
        let item = try XCTUnwrap(original.exercises.first)
        let second = try XCTUnwrap(item.sets.last)
        let pause = original.startedAt.addingTimeInterval(300)
        store.toggleManualWorkoutPause(expectedID: original.id, at: pause)
        XCTAssertTrue(store.isManuallyPaused)
        XCTAssertFalse(store.selectSetForNow(exerciseID: item.id, setID: second.id))
        XCTAssertFalse(store.skipCurrentSet())
        XCTAssertFalse(store.addExtraSetToCurrentExercise())
        XCTAssertFalse(store.adjustActiveExerciseSetCount(item.id, to: 4))
        XCTAssertFalse(store.enqueueStrength(exerciseID: item.id, setID: second.id))
        XCTAssertFalse(store.updatePendingStrengthSet(exerciseID: item.id, setID: second.id,
            reps: 12, duration: nil, weight: 40, rest: 90, resistance: nil))
        store.appendExercise(exercise)
        let paused = try XCTUnwrap(store.activeWorkout)
        XCTAssertEqual(paused.exercises.map(\.id), original.exercises.map(\.id))
        XCTAssertEqual(paused.exercises.first?.sets.map(\.id), item.sets.map(\.id))
        store.toggleManualWorkoutPause(expectedID: original.id, at: pause.addingTimeInterval(30))
        XCTAssertFalse(store.isManuallyPaused)
        XCTAssertTrue(store.addExtraSetToCurrentExercise())
        XCTAssertEqual(store.activeWorkout?.exercises.first?.sets.count, 3)
        store.discardActiveWorkout()
    }

    @MainActor
    func testExplicitPauseShiftsUnfinishedTimedGroupsAndExcludesTransitionOverlap() throws {
        let store = StrengthWorkoutStore()
        defer { store.discardActiveWorkout() }
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        for name in ["First station", "Second station", "Completed group"] {
            store.appendExercise(Exercise(
                id: UUID(), origin: .publicCatalog, ownerID: nil,
                name: name, instructions: [], primaryMuscles: [], secondaryMuscles: [],
                equipment: [], imageURL: nil, isVisibleOutsideOwnerLibrary: true
            ), sets: 1, reps: 8)
        }
        var workout = try XCTUnwrap(store.activeWorkout)
        XCTAssertEqual(workout.exercises.count, 3)
        let group = UUID()
        let origin = workout.startedAt
        for index in workout.exercises.indices {
            workout.exercises[index].groupID = index == 2 ? UUID() : group
            workout.exercises[index].groupStyle = .emom
            workout.exercises[index].groupClockSeconds = 60
            workout.exercises[index].groupStartedAt = origin
        }
        let completed = origin.addingTimeInterval(10)
        for index in [0, 2] {
            workout.exercises[index].sets[0].completedAt = completed
            workout.exercises[index].completedAt = completed
        }
        let pause = origin.addingTimeInterval(20)
        let resume = origin.addingTimeInterval(320)
        XCTAssertTrue(workout.beginManualPause(at: pause))
        let duration = try XCTUnwrap(workout.closeManualPause(at: resume))
        workout.shiftOpenGroupClocksForPause(start: pause, duration: duration)
        XCTAssertEqual(workout.exercises[0].groupStartedAt, origin.addingTimeInterval(300))
        XCTAssertEqual(workout.exercises[1].groupStartedAt, origin.addingTimeInterval(300))
        XCTAssertEqual(workout.exercises[2].groupStartedAt, origin)
        XCTAssertEqual(workout.exercises[0].sets[0].completedAt, completed)
        XCTAssertEqual(workout.recordedTransitionSeconds(from: completed, until: resume.addingTimeInterval(15)), 25, accuracy: 0.01)
        XCTAssertEqual(workout.recordedTransitionSeconds(from: resume, until: resume.addingTimeInterval(15)), 15, accuracy: 0.01)
    }

    @MainActor
    func testDelayedWatchResultCannotEndOrModifyAnotherStrengthSession() throws {
        let owner = UUID()
        defer {
            StrengthWorkoutCompletionJournal.remove(userID: owner)
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthHistory", userID: owner)
            )
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthActive", userID: owner)
            )
        }

        let store = StrengthWorkoutStore()
        store.switchAccount(owner)
        store.startFreestyle(watchSessionID: UUID(), captureDevice: .appleWatch)
        let original = try XCTUnwrap(store.activeWorkout)
        var result = WatchWorkoutResult(
            id: UUID(), kind: .strength, healthKitWorkoutUUID: UUID(),
            startedAt: original.startedAt,
            endedAt: original.startedAt.addingTimeInterval(120),
            duration: 120, activeCalories: 60, distanceMeters: 0,
            averageHeartRate: 120, maxHeartRate: 145, routePointCount: 0
        )
        result.strengthSnapshot = try XCTUnwrap(store.watchSnapshot)

        XCTAssertTrue(ATHLTHWatchStrengthResultIdentityPolicy.matches(
            result: result, workout: original
        ))
        var mismatchedResult = result
        var wrongSnapshot = try XCTUnwrap(result.strengthSnapshot)
        wrongSnapshot.workoutID = UUID()
        mismatchedResult.strengthSnapshot = wrongSnapshot
        XCTAssertFalse(ATHLTHWatchStrengthResultIdentityPolicy.matches(
            result: mismatchedResult, workout: original
        ))
        var wrongCapture = original
        wrongCapture.captureDevice = .iPhone
        XCTAssertFalse(ATHLTHWatchStrengthResultIdentityPolicy.matches(
            result: result, workout: wrongCapture
        ))
        // The result ID itself is unrelated to the authoritative workout.
        XCTAssertNotEqual(result.id, original.id)
        XCTAssertTrue(store.finish(completedAt: result.endedAt))
        XCTAssertEqual(store.workoutHistory.first?.endedAt, result.endedAt)

        // A different current session must survive late metrics from the
        // previous finished workout; only its exact history entry changes.
        let originalID = original.id
        store.startFreestyle(watchSessionID: UUID(), captureDevice: .appleWatch)
        let nextID = try XCTUnwrap(store.activeWorkout?.id)
        let measured = LinkedHealthWorkoutMetrics(
            healthKitWorkoutUUID: result.healthKitWorkoutUUID,
            duration: 120, activeCalories: 60,
            averageHeartRate: 120, maxHeartRate: 145
        )
        XCTAssertTrue(store.attachFinishedWatchMetrics(
            measured, workoutID: originalID, ownerID: owner
        ))
        XCTAssertEqual(store.activeWorkout?.id, nextID)
        XCTAssertNil(store.activeWorkout?.healthMetrics.healthKitWorkoutUUID)
        XCTAssertEqual(
            store.workoutHistory.first(where: { $0.id == originalID })?
                .healthMetrics.healthKitWorkoutUUID,
            result.healthKitWorkoutUUID
        )
        XCTAssertFalse(store.attachFinishedWatchMetrics(
            measured, workoutID: nextID, ownerID: owner
        ))
        // A later callback without HealthKit identity must not clear the
        // already linked UUID from a completed Watch workout.
        let missingIdentity = LinkedHealthWorkoutMetrics(
            healthKitWorkoutUUID: nil,
            duration: 125, activeCalories: 63,
            averageHeartRate: 121, maxHeartRate: 146
        )
        XCTAssertFalse(store.attachFinishedWatchMetrics(
            missingIdentity, workoutID: originalID, ownerID: owner
        ))
        XCTAssertEqual(
            store.workoutHistory.first(where: { $0.id == originalID })?
                .healthMetrics.healthKitWorkoutUUID,
            result.healthKitWorkoutUUID
        )
        // Reusing this HealthKit recording for a second completed session
        // would double-count the original Apple Health workout.
        XCTAssertTrue(store.finish())
        XCTAssertFalse(store.attachFinishedWatchMetrics(
            measured, workoutID: nextID, ownerID: owner
        ))
    }

    @MainActor
    func testWatchResultImportWaitsForCorrectStrengthSessionWithoutBlockingOtherSports() throws {
        let owner = UUID()
        defer {
            StrengthWorkoutCompletionJournal.remove(userID: owner)
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthHistory", userID: owner)
            )
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthActive", userID: owner)
            )
        }

        let store = StrengthWorkoutStore()
        store.switchAccount(owner)
        store.startFreestyle(watchSessionID: UUID(), captureDevice: .appleWatch)
        let active = try XCTUnwrap(store.activeWorkout)
        var result = WatchWorkoutResult(
            id: UUID(), kind: .strength, healthKitWorkoutUUID: UUID(),
            startedAt: active.startedAt,
            endedAt: active.startedAt.addingTimeInterval(60),
            duration: 60, activeCalories: 30, distanceMeters: 0,
            averageHeartRate: 115, maxHeartRate: 140, routePointCount: 0
        )
        result.strengthSnapshot = try XCTUnwrap(store.watchSnapshot)

        func eligible(_ result: WatchWorkoutResult,
                      activeStrength: StrengthWorkoutLog?,
                      savedStrength: [StrengthWorkoutLog] = [],
                      ready: Bool = true,
                      free: Bool = false) -> Bool {
            ATHLTHWatchStrengthResultIdentityPolicy.canReconcile(
                result: result, activeStrength: activeStrength,
                savedStrength: savedStrength, strengthAccountReady: ready,
                recordingSlotAvailable: free
            )
        }

        XCTAssertTrue(eligible(result, activeStrength: active))
        XCTAssertFalse(eligible(result, activeStrength: active, ready: false))
        var otherResult = result
        var otherSnapshot = try XCTUnwrap(result.strengthSnapshot)
        otherSnapshot.workoutID = UUID()
        otherResult.strengthSnapshot = otherSnapshot
        XCTAssertFalse(eligible(otherResult, activeStrength: active))
        XCTAssertFalse(eligible(otherResult, activeStrength: nil))
        XCTAssertTrue(eligible(otherResult, activeStrength: nil, free: true))

        // A previously completed exact match remains importable while a
        // different strength session is recording. No duplicate recording.
        XCTAssertTrue(store.finish())
        let finished = try XCTUnwrap(store.workoutHistory.first)
        store.startFreestyle(watchSessionID: UUID(), captureDevice: .appleWatch)
        let newer = try XCTUnwrap(store.activeWorkout)
        XCTAssertTrue(eligible(result, activeStrength: newer, savedStrength: [finished]))
        XCTAssertFalse(eligible(otherResult, activeStrength: newer, savedStrength: [finished]))

        result.kind = .running
        XCTAssertTrue(eligible(result, activeStrength: newer),
                      "Unrelated sport must not be blocked behind a strength result")
        result.kind = .strength
        result.strengthSnapshot = nil
        XCTAssertTrue(eligible(result, activeStrength: newer),
                      "Legacy Watch results keep their generic processing route")
    }

    @MainActor
    func testLatePhoneHealthKitUUIDBackfillsExactWorkoutWithoutRewindingJournal() throws {
        let owner = UUID()
        defer {
            StrengthWorkoutCompletionJournal.remove(userID: owner)
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthHistory", userID: owner)
            )
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthActive", userID: owner)
            )
        }

        let store = StrengthWorkoutStore()
        store.switchAccount(owner)
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        let firstID = try XCTUnwrap(store.activeWorkout?.id)
        XCTAssertTrue(store.finish())
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        let secondID = try XCTUnwrap(store.activeWorkout?.id)
        XCTAssertTrue(store.finish())
        XCTAssertEqual(StrengthWorkoutCompletionJournal.read(userID: owner)?.id, secondID)

        let uuid = UUID()
        XCTAssertTrue(store.attachFinishedWorkoutHealthKitUUID(
            uuid, workoutID: firstID, ownerID: owner
        ))
        XCTAssertTrue(store.attachFinishedWorkoutHealthKitUUID(
            uuid, workoutID: firstID, ownerID: owner
        ), "Duplicate callback for the same HealthKit UUID is harmless")
        XCTAssertFalse(store.attachFinishedWorkoutHealthKitUUID(
            UUID(), workoutID: firstID, ownerID: owner
        ), "A second HealthKit recording cannot steal a committed session")
        XCTAssertFalse(store.attachFinishedWorkoutHealthKitUUID(
            UUID(), workoutID: secondID, ownerID: UUID()
        ), "Never attach a previous account's HealthKit UUID")
        XCTAssertFalse(store.attachFinishedWorkoutHealthKitUUID(
            UUID(), workoutID: UUID(), ownerID: owner
        ))
        XCTAssertFalse(store.attachFinishedWorkoutHealthKitUUID(
            uuid, workoutID: secondID, ownerID: owner
        ), "One HealthKit workout UUID cannot identify two finished sessions")

        XCTAssertEqual(
            store.workoutHistory.first(where: { $0.id == firstID })?
                .healthMetrics.healthKitWorkoutUUID,
            uuid
        )
        XCTAssertNil(
            store.workoutHistory.first(where: { $0.id == secondID })?
                .healthMetrics.healthKitWorkoutUUID
        )
        XCTAssertEqual(
            StrengthWorkoutCompletionJournal.read(userID: owner)?.id,
            secondID,
            "Late HealthKit writes must not overwrite the newest completion"
        )
    }

    @MainActor
    func testFinishedStrengthWorkoutIsRestoredAfterHistoryWriteIsLost() throws {
        let userID = UUID()
        defer {
            StrengthWorkoutCompletionJournal.remove(userID: userID)
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthHistory", userID: userID)
            )
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthActive", userID: userID)
            )
        }

        let store = StrengthWorkoutStore()
        store.switchAccount(userID)
        let plan = PlannedSession(
            id: UUID(), title: "Recovery test", kind: .strength,
            scheduledStart: nil, durationMinutes: 20,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil, routeID: nil,
            exercises: [], notes: nil
        )
        store.start(
            session: plan, watchSessionID: nil,
            trackingMode: .advanced, captureDevice: .iPhone
        )
        let activeID = try XCTUnwrap(store.activeWorkout?.id)
        XCTAssertThrowsError(
            try StrengthWorkoutCompletionJournal.save(
                try XCTUnwrap(store.activeWorkout), userID: userID
            )
        )

        XCTAssertTrue(store.finish())
        XCTAssertNil(store.activeWorkout)
        XCTAssertNil(store.completionSaveError)
        XCTAssertEqual(store.workoutHistory.filter { $0.id == activeID }.count, 1)
        XCTAssertEqual(StrengthWorkoutCompletionJournal.read(userID: userID)?.id, activeID)
        let finished = try XCTUnwrap(store.workoutHistory.first { $0.id == activeID })
        let ended = try XCTUnwrap(finished.endedAt)
        XCTAssertGreaterThanOrEqual(ended, finished.startedAt)
        XCTAssertLessThanOrEqual(abs(ended.timeIntervalSinceNow), 5)

        // Simulate UserDefaults history not surviving a process exit while
        // the atomic journal did. The active checkpoint may still exist.
        try AccountLocalStorage.writeChecked(
            [StrengthWorkoutLog](), name: "strengthHistory", userID: userID
        )
        let restored = StrengthWorkoutStore()
        restored.switchAccount(userID)
        XCTAssertNil(restored.activeWorkout)
        XCTAssertEqual(restored.workoutHistory.filter { $0.id == activeID }.count, 1)

        // Repeated launches must not generate duplicate sessions.
        let secondRead = StrengthWorkoutStore()
        secondRead.switchAccount(userID)
        XCTAssertEqual(secondRead.workoutHistory.filter { $0.id == activeID }.count, 1)

        secondRead.removeWorkoutFromHistory(matching: [activeID])
        XCTAssertNil(StrengthWorkoutCompletionJournal.read(userID: userID))
    }

    @MainActor
    func testStrengthCompletionJournalRejectsInvalidFinishAndOlderReceipt() throws {
        let owner = UUID()
        defer {
            StrengthWorkoutCompletionJournal.remove(userID: owner)
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthHistory", userID: owner)
            )
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthActive", userID: owner)
            )
        }

        let store = StrengthWorkoutStore()
        store.switchAccount(owner)
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        let first = try XCTUnwrap(store.activeWorkout)
        var invalid = first
        invalid.endedAt = first.startedAt.addingTimeInterval(-1)
        XCTAssertThrowsError(
            try StrengthWorkoutCompletionJournal.save(invalid, userID: owner)
        )
        XCTAssertNil(StrengthWorkoutCompletionJournal.read(userID: owner))

        var older = first
        older.endedAt = first.startedAt.addingTimeInterval(60)
        var newer = first
        newer.endedAt = first.startedAt.addingTimeInterval(180)
        try StrengthWorkoutCompletionJournal.save(newer, userID: owner)
        try StrengthWorkoutCompletionJournal.save(older, userID: owner)
        XCTAssertEqual(StrengthWorkoutCompletionJournal.read(userID: owner)?.id,
                       newer.id)
        XCTAssertEqual(StrengthWorkoutCompletionJournal.read(userID: owner)?.endedAt,
                       newer.endedAt)

        // Two distinct workouts can share the same end timestamp.
        // A late packet must not replace the already durable identity.
        let otherStore = StrengthWorkoutStore()
        let otherOwner = UUID()
        defer {
            StrengthWorkoutCompletionJournal.remove(userID: otherOwner)
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthHistory", userID: otherOwner)
            )
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthActive", userID: otherOwner)
            )
        }
        otherStore.switchAccount(otherOwner)
        otherStore.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        var other = try XCTUnwrap(otherStore.activeWorkout)
        other.endedAt = newer.endedAt
        XCTAssertNotEqual(other.id, newer.id)
        try StrengthWorkoutCompletionJournal.save(other, userID: owner)
        XCTAssertEqual(StrengthWorkoutCompletionJournal.read(userID: owner)?.id,
                       newer.id)
    }

    @MainActor
    func testStrengthCompletionJournalIsIsolatedBetweenAccounts() throws {
        let firstAccount = UUID()
        let secondAccount = UUID()
        defer {
            for account in [firstAccount, secondAccount] {
                StrengthWorkoutCompletionJournal.remove(userID: account)
                UserDefaults.standard.removeObject(
                    forKey: AccountLocalStorage.key("strengthHistory", userID: account)
                )
                UserDefaults.standard.removeObject(
                    forKey: AccountLocalStorage.key("strengthActive", userID: account)
                )
            }
        }

        let store = StrengthWorkoutStore()
        store.switchAccount(firstAccount)
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        var completed = try XCTUnwrap(store.activeWorkout)
        completed.endedAt = completed.startedAt.addingTimeInterval(30)
        try StrengthWorkoutCompletionJournal.save(completed, userID: firstAccount)
        XCTAssertNil(StrengthWorkoutCompletionJournal.read(userID: secondAccount))
        XCTAssertEqual(StrengthWorkoutCompletionJournal.read(userID: firstAccount)?.id,
                       completed.id)
    }

    @MainActor
    func testAccountHistoryMergeDoesNotDuplicateHealthKitRecording() throws {
        let localOwner = UUID()
        let remoteOwner = UUID()
        defer {
            for owner in [localOwner, remoteOwner] {
                StrengthWorkoutCompletionJournal.remove(userID: owner)
                UserDefaults.standard.removeObject(
                    forKey: AccountLocalStorage.key("strengthHistory", userID: owner)
                )
                UserDefaults.standard.removeObject(
                    forKey: AccountLocalStorage.key("strengthActive", userID: owner)
                )
            }
        }

        let sharedHealthKitUUID = UUID()
        let local = StrengthWorkoutStore()
        local.switchAccount(localOwner)
        local.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        XCTAssertTrue(local.finish(healthKitWorkoutUUID: sharedHealthKitUUID))
        let saved = try XCTUnwrap(local.workoutHistory.first)

        let remote = StrengthWorkoutStore()
        remote.switchAccount(remoteOwner)
        remote.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        XCTAssertTrue(remote.finish(healthKitWorkoutUUID: sharedHealthKitUUID))
        let duplicate = try XCTUnwrap(remote.workoutHistory.first)
        XCTAssertNotEqual(saved.id, duplicate.id)

        XCTAssertEqual(
            try local.mergeAccountSyncedWorkouts([duplicate], for: localOwner), 0
        )
        XCTAssertEqual(local.workoutHistory.count, 1)
        XCTAssertEqual(local.workoutHistory.first?.id, saved.id)
        XCTAssertEqual(
            local.workoutHistory.first?.healthMetrics.healthKitWorkoutUUID,
            sharedHealthKitUUID
        )

        var invalidInterval = duplicate
        invalidInterval.endedAt = invalidInterval.startedAt.addingTimeInterval(-1)
        XCTAssertEqual(
            try local.mergeAccountSyncedWorkouts([invalidInterval], for: localOwner), 0
        )
        XCTAssertEqual(local.workoutHistory.count, 1)
    }

    @MainActor
    func testResultBreakdownExcludesUncompletedSetsAndClampsRest() throws {
        let store = StrengthWorkoutStore()
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        let exercise = Exercise(
            id: UUID(), origin: .publicCatalog, ownerID: nil,
            name: "Phase 7 squat", instructions: [],
            primaryMuscles: ["Quadriceps"], secondaryMuscles: [],
            equipment: [], imageURL: nil, isVisibleOutsideOwnerLibrary: true
        )
        store.appendExercise(exercise, sets: 2, reps: 10, restSeconds: 60)
        var workout = try XCTUnwrap(store.activeWorkout)
        XCTAssertEqual(workout.exercises.count, 1)
        XCTAssertEqual(workout.exercises[0].sets.count, 2)
        workout.exercises[0].sets[0].completedAt =
            workout.startedAt.addingTimeInterval(20)
        workout.exercises[0].sets[0].completedReps = 10
        workout.exercises[0].sets[0].completedWeightKilograms = 20
        workout.exercises[0].sets[0].actualSetElapsedSeconds = 20
        workout.exercises[0].sets[0].actualRestAfterSeconds = 40
        // Legacy draft values on a skipped set are not completed evidence.
        workout.exercises[0].sets[1].completedReps = 50
        workout.exercises[0].sets[1].skippedAt =
            workout.startedAt.addingTimeInterval(70)
        workout.exercises[0].sets[1].actualRestAfterSeconds = 800

        XCTAssertEqual(workout.totalCompletedReps, 10)
        XCTAssertEqual(workout.recordedRestDurationsSeconds, [40])
        XCTAssertEqual(workout.totalActualRestSeconds, 40)
        let summary = StrengthWorkoutResultBreakdown(
            workout: workout, elapsedSeconds: 180
        )
        XCTAssertEqual(summary.totalSeconds, 180)
        XCTAssertEqual(summary.restSeconds, 40)
        XCTAssertEqual(summary.activeSeconds, 140)
        XCTAssertEqual(summary.segments[0].completedSets, 1)
        XCTAssertEqual(summary.segments[0].completedReps, 10)
        XCTAssertEqual(summary.segments[0].registeredEffortSeconds, 20)

        // HealthKit duration is provisional until the whole session has
        // finished. An open rest period is included only in the live preview.
        workout.healthMetrics.duration = 90
        let live = StrengthWorkoutResultBreakdown(
            workout: workout, elapsedSeconds: 180, ongoingRestSeconds: 30
        )
        XCTAssertEqual(live.totalSeconds, 180)
        XCTAssertEqual(live.restSeconds, 70)
        XCTAssertEqual(live.activeSeconds, 110)

        // After Finish, use valid recorded HealthKit duration. Corrupted
        // historical rest cannot exceed it or produce negative active time.
        workout.endedAt = workout.startedAt.addingTimeInterval(180)
        workout.exercises[0].sets[0].actualRestAfterSeconds = 200
        let bounded = StrengthWorkoutResultBreakdown(
            workout: workout, elapsedSeconds: 180
        )
        XCTAssertEqual(bounded.totalSeconds, 90)
        XCTAssertEqual(bounded.restSeconds, 90)
        XCTAssertEqual(bounded.activeSeconds, 0)
        workout.healthMetrics.duration = .infinity
        XCTAssertEqual(
            StrengthWorkoutResultBreakdown(
                workout: workout, elapsedSeconds: 180
            ).totalSeconds, 180
        )
    }

    @MainActor
    func testLiveSummaryKeepsChronologyAndAvoidsDuplicateTransitionRest() throws {
        let store = StrengthWorkoutStore()
        defer { store.discardActiveWorkout() }
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        for name in ["Squat", "Treadmill Running"] {
            store.appendExercise(Exercise(
                id: UUID(), origin: .publicCatalog, ownerID: nil,
                name: name, instructions: [], primaryMuscles: [], secondaryMuscles: [],
                equipment: [], imageURL: nil, isVisibleOutsideOwnerLibrary: true
            ), sets: 2, reps: 8)
        }
        var workout = try XCTUnwrap(store.activeWorkout)
        let origin = workout.startedAt
        workout.exercises[0].sets[0].completedAt = origin.addingTimeInterval(20)
        workout.exercises[0].sets[0].actualRestAfterSeconds = 10
        workout.exercises[0].sets[1].completedAt = origin.addingTimeInterval(60)
        workout.exercises[0].sets[1].actualRestAfterSeconds = 40
        workout.exercises[0].completedAt = origin.addingTimeInterval(60)
        workout.exercises[0].transitionToNextExerciseSeconds = 40
        workout.exercises[1].sets[0].completedAt = origin.addingTimeInterval(130)
        workout.exercises[1].sets[0].hybridPhaseKind = "rest"
        workout.exercises[1].sets[0].actualSetElapsedSeconds = 30
        workout.exercises[1].sets[1].skippedAt = origin.addingTimeInterval(140)
        workout.exercises[1].sets[1].actualRestAfterSeconds = 999
        let projection = StrengthActiveSummaryProjection(workout: workout)
        XCTAssertEqual(projection.entries.map { $0.set.id },
            [workout.exercises[0].sets[0].id, workout.exercises[0].sets[1].id, workout.exercises[1].sets[0].id])
        XCTAssertEqual(projection.recordedRestSeconds, 80, accuracy: 0.01)
        XCTAssertTrue(projection.entries[1].betweenExercises)
        XCTAssertTrue(projection.entries[2].isRecoveryPhase)
        XCTAssertEqual(projection.ongoingRestSeconds(startedAt: origin.addingTimeInterval(140),
            at: origin.addingTimeInterval(160)), 20, accuracy: 0.01)
        XCTAssertEqual(projection.ongoingRestSeconds(startedAt: nil, at: origin.addingTimeInterval(160)), 0)
    }

    @MainActor
    func testHybridResultKeepsSensorDistanceSeparateFromManualEstimates() throws {
        let store = StrengthWorkoutStore()
        store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
        let exercise = Exercise(
            id: UUID(), origin: .publicCatalog, ownerID: nil,
            name: "Phase 7 interval", instructions: [],
            primaryMuscles: [], secondaryMuscles: [],
            equipment: [], imageURL: nil, isVisibleOutsideOwnerLibrary: true
        )
        store.appendExercise(
            exercise, sets: 1, reps: nil, targetKind: .time,
            targetDurationSeconds: 60, restSeconds: 0
        )
        var workout = try XCTUnwrap(store.activeWorkout)
        workout.exercises[0].isEmbeddedRunningInterval = true
        workout.exercises[0].sets[0].completedAt =
            workout.startedAt.addingTimeInterval(70)
        workout.exercises[0].sets[0].completedDurationSeconds = 60
        workout.exercises[0].sets[0].actualSetElapsedSeconds = 70
        workout.exercises[0].sets[0].watchActiveDurationSeconds = 65
        workout.exercises[0].sets[0].watchMeasuredDistanceMeters = 220
        workout.exercises[0].sets[0].completedDistanceMeters = 220
        workout.exercises[0].sets[0].manuallyEstimatedTreadmillDistanceMeters = 250

        let segment = try XCTUnwrap(
            StrengthWorkoutResultBreakdown(
                workout: workout, elapsedSeconds: 90
            ).segments.first
        )
        XCTAssertTrue(segment.isCardio)
        XCTAssertEqual(segment.completedSets, 1)
        XCTAssertEqual(segment.registeredEffortSeconds, 70)
        XCTAssertEqual(segment.measuredDistanceMeters, 220)
        XCTAssertEqual(segment.loggedDistanceMeters, 0)
        XCTAssertEqual(segment.estimatedTreadmillDistanceMeters, 250)
    }

    @MainActor
    func testHistoricalStrengthPRUsesOnlyEarlierCompletedWorkouts() throws {
        let owner = UUID()
        defer {
            StrengthWorkoutCompletionJournal.remove(userID: owner)
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthHistory", userID: owner)
            )
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthActive", userID: owner)
            )
        }
        let store = StrengthWorkoutStore()
        store.switchAccount(owner)
        let exercise = Exercise(
            id: UUID(), origin: .publicCatalog, ownerID: nil,
            name: "Phase 7 bench press", instructions: [],
            primaryMuscles: ["Chest"], secondaryMuscles: [],
            equipment: [], imageURL: nil, isVisibleOutsideOwnerLibrary: true
        )

        for weight in [90.0, 80.0, 100.0] {
            store.startFreestyle(watchSessionID: nil, captureDevice: .iPhone)
            store.appendExercise(exercise, sets: 1, reps: 3, restSeconds: 0)
            store.setDraft(reps: 3, weightKilograms: weight)
            store.completeCurrentDraftSet()
            XCTAssertTrue(store.finish())
        }

        let chronological = store.workoutHistory.sorted {
            $0.startedAt < $1.startedAt
        }
        XCTAssertEqual(chronological.count, 3)
        XCTAssertTrue(
            store.workoutPersonalRecords(for: chronological[0]).isEmpty,
            "The first workout remains a baseline, even after later training"
        )
        XCTAssertTrue(
            store.workoutPersonalRecords(for: chronological[1]).isEmpty,
            "Lighter training is not a new PR"
        )
        XCTAssertFalse(
            store.workoutPersonalRecords(for: chronological[2]).isEmpty,
            "The genuine later improvement is supported by prior evidence"
        )
    }

    @MainActor
    func testAbandonedWatchStrengthSaveDoesNotKeepTheOpenHours() throws {
        let owner = UUID()
        defer {
            StrengthWorkoutCompletionJournal.remove(userID: owner)
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthHistory", userID: owner)
            )
            UserDefaults.standard.removeObject(
                forKey: AccountLocalStorage.key("strengthActive", userID: owner)
            )
        }
        let store = StrengthWorkoutStore()
        store.switchAccount(owner)
        store.startFreestyle(watchSessionID: UUID(), captureDevice: .appleWatch)
        let started = try XCTUnwrap(store.activeWorkout?.startedAt)
        let closedAt = started.addingTimeInterval((26 * 60 * 60) + (38 * 60) + 40)
        XCTAssertTrue(store.finishWatchOwnedLogAwaitingConfirmation(now: closedAt))
        XCTAssertNil(store.activeWorkout)
        let saved = try XCTUnwrap(store.workoutHistory.first)
        XCTAssertEqual(saved.captureDevice, .appleWatch)
        XCTAssertEqual(saved.healthMetrics.duration ?? 0, 1, accuracy: 0.001)
        XCTAssertEqual(saved.recordedSessionDuration, 1, accuracy: 0.001)
        XCTAssertEqual(
            saved.elapsedSessionSeconds(at: saved.endedAt ?? closedAt),
            1,
            accuracy: 0.001
        )
        XCTAssertFalse(ATHLTHWatchLateFinishPolicy.ranOn(
            resultEnd: started.addingTimeInterval(30 * 60), savedEnd: saved.endedAt))

        let measured = LinkedHealthWorkoutMetrics(
            healthKitWorkoutUUID: UUID(), duration: 1_800, activeCalories: 210,
            averageHeartRate: 128, maxHeartRate: 156)
        XCTAssertTrue(store.attachFinishedWatchMetrics(
            measured, workoutID: saved.id, ownerID: owner))
        XCTAssertEqual(
            store.workoutHistory.first?.healthMetrics.duration ?? 0,
            1_800,
            accuracy: 0.001
        )
        XCTAssertEqual(
            store.workoutHistory.first?.recordedSessionDuration ?? 0,
            1_800,
            accuracy: 0.001
        )
    }
}
