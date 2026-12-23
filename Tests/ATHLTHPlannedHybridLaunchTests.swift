import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHPlannedHybridLaunchTests: XCTestCase {
    private func strengthExercise(
        _ title: String,
        phase: WorkoutPhaseKind
    ) -> PlannedExercise {
        var item = PlannedExercise(
            id: UUID(),
            exerciseID: nil,
            embeddedExercise: ExerciseSnapshot(
                name: title,
                instructions: [],
                primaryMuscles: [],
                equipment: [],
                imageURL: nil
            ),
            sets: 3,
            reps: 10,
            targetWeightKilograms: 20,
            targetRPE: nil,
            restSeconds: 60,
            notes: nil,
            targetRIR: nil,
            supersetGroupID: nil,
            progression: .none
        )
        item.workoutPhase = phase
        if phase == .warmup { item.setEntireExerciseWarmUp(true) }
        return item
    }

    @MainActor
    private func plannedHybrid() throws -> PlannedSession {
        let template = try XCTUnwrap(
            RunningWorkoutLibraryStore.builtInTemplates.first {
                ["4 × 4 intervaller", "4 × 4 intervals"].contains($0.title)
            }
        )
        var session = PlannedSession(
            id: UUID(),
            title: "Hybrid 4 × 4",
            kind: .running,
            scheduledStart: nil,
            durationMinutes: 48,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil,
            exercises: [
                strengthExercise("Mobilisering", phase: .warmup),
                strengthExercise("Knebøy", phase: .main),
                strengthExercise("Uttøying", phase: .cooldown)
            ],
            notes: nil,
            runningWorkout: template
        )
        session.workoutCategory = "treadmill"
        return session
    }

    @MainActor
    func testPreparedFourByFourKeepsOneWorkoutAndAllNineTimedPhases() throws {
        let session = try plannedHybrid()
        let parts = try XCTUnwrap(
            ATHLTHHybridWorkoutLaunchPlan.parts(for: session)
        )
        XCTAssertEqual(parts.map(\.kind), [
            .strength, .running, .running, .strength, .running, .strength
        ])
        XCTAssertTrue(parts.allSatisfy { $0.id == session.id })
        let store = StrengthWorkoutStore()
        let watchID = UUID()
        XCTAssertTrue(store.startPlannedHybrid(
            session: session,
            validatedParts: parts,
            watchSessionID: watchID,
            trackingMode: .advanced,
            captureDevice: .appleWatch
        ))
        let active = try XCTUnwrap(store.activeWorkout)
        XCTAssertEqual(active.plannedSessionID, session.id)
        XCTAssertEqual(active.watchSessionID, watchID)
        XCTAssertEqual(active.captureDevice, .appleWatch)
        XCTAssertEqual(active.exercises.count, 6)

        let treadmillSegments = active.exercises.filter {
            $0.isEmbeddedRunningInterval == true
        }
        XCTAssertEqual(treadmillSegments.count, 3)
        XCTAssertEqual(
            treadmillSegments.flatMap(\.sets).count, 9
        )
        XCTAssertEqual(
            treadmillSegments.flatMap(\.sets)
                .compactMap(\.plannedDurationSeconds).reduce(0, +),
            42 * 60
        )
        XCTAssertEqual(
            active.exercises.filter {
                $0.isEmbeddedRunningInterval != true
            }.count,
            3
        )
        XCTAssertEqual(active.totalCompletedSets, 0)
    }

    @MainActor
    func testHybridRequiresExplicitTreadmillInsteadOfInventingGPS() throws {
        var session = try plannedHybrid()
        session.workoutCategory = "running"
        XCTAssertTrue(ATHLTHHybridWorkoutLaunchPlan.isCandidate(session))
        XCTAssertNil(ATHLTHHybridWorkoutLaunchPlan.parts(for: session))
        session.workoutCategory = "treadmill"
        session.targetDistanceKilometers = 5
        XCTAssertNotNil(ATHLTHHybridWorkoutLaunchPlan.parts(for: session))
        session.routeID = UUID()
        XCTAssertNil(ATHLTHHybridWorkoutLaunchPlan.parts(for: session))
    }

    @MainActor
    func testDistanceOnlyIntervalNeverCreatesPartialRecording() throws {
        var session = try plannedHybrid()
        session.runningWorkout = nil
        session.runningWorkouts = nil
        session.workoutBlocks = [
            WorkoutTemplateBlock(
                sequence: 1,
                kind: .run,
                title: "5 km",
                exerciseSlug: nil,
                distanceMeters: 5_000,
                repetitions: nil,
                durationSeconds: nil,
                targetWeightKilograms: nil,
                loadNote: nil,
                notes: nil,
                phase: .main,
                isIndoor: true
            ),
            WorkoutTemplateBlock(
                sequence: 2,
                kind: .exercise,
                title: "Knebøy",
                exerciseSlug: nil,
                distanceMeters: nil,
                repetitions: 10,
                durationSeconds: nil,
                targetWeightKilograms: 20,
                loadNote: nil,
                notes: nil,
                phase: .main
            )
        ]
        XCTAssertNil(ATHLTHHybridWorkoutLaunchPlan.parts(for: session))
    }
    @MainActor
    func testWatchReceivesEveryEmbeddedTreadmillPhaseWithoutNewRecording() throws {
        let planned = try plannedHybrid()
        let parts = try XCTUnwrap(ATHLTHHybridWorkoutLaunchPlan.parts(for: planned))
        let store = StrengthWorkoutStore()
        let watchID = UUID()
        XCTAssertTrue(store.startPlannedHybrid(
            session: planned, validatedParts: parts, watchSessionID: watchID,
            trackingMode: .advanced, captureDevice: .appleWatch
        ))
        let workoutID = try XCTUnwrap(store.activeWorkout?.id)
        let run = try XCTUnwrap(store.activeWorkout?.exercises.first {
            $0.isEmbeddedRunningInterval == true && $0.sets.count > 1
        })
        XCTAssertTrue(store.selectExerciseForNow(run.id))
        let watch = try XCTUnwrap(store.watchSnapshot)
        let exercise = try XCTUnwrap(watch.exerciseQueue?.first {
            $0.index == watch.exerciseIndex
        })
        let plans = try XCTUnwrap(exercise.setPlans)
        XCTAssertEqual(watch.workoutID, workoutID)
        XCTAssertEqual(watch.plannedSessionID, planned.id)
        XCTAssertEqual(store.activeWorkout?.watchSessionID, watchID)
        XCTAssertEqual(exercise.isEmbeddedRunningInterval, true)
        XCTAssertEqual(plans.count, run.sets.count)
        for (plan, source) in zip(plans, run.sets) {
            XCTAssertEqual(plan.durationSeconds, source.plannedDurationSeconds)
            XCTAssertEqual(plan.hybridPhaseTitle, source.hybridPhaseTitle)
            XCTAssertEqual(plan.hybridPhaseKind, source.hybridPhaseKind)
            XCTAssertEqual(plan.hybridTargetHeartRateZone, source.hybridTargetHeartRateZone)
            XCTAssertEqual(plan.hybridTargetPaceSecondsPerKilometer,
                           source.hybridTargetPaceSecondsPerKilometer)
        }
        XCTAssertEqual(watch.embeddedRunningTargetPaceSecondsPerKilometer,
                       run.sets[0].hybridTargetPaceSecondsPerKilometer)
    }

    @MainActor
    func testWatchCompletesOnlyActiveEmbeddedRunningIntervals() throws {
        let planned = try plannedHybrid()
        let parts = try XCTUnwrap(ATHLTHHybridWorkoutLaunchPlan.parts(for: planned))
        let store = StrengthWorkoutStore()
        XCTAssertTrue(store.startPlannedHybrid(
            session: planned, validatedParts: parts, watchSessionID: UUID(),
            trackingMode: .advanced, captureDevice: .appleWatch
        ))
        let run = try XCTUnwrap(store.activeWorkout?.exercises.first {
            $0.isEmbeddedRunningInterval == true
        })
        XCTAssertTrue(store.selectExerciseForNow(run.id))
        var watch = try XCTUnwrap(store.watchSnapshot)
        let beganAt = Date(timeIntervalSince1970: 1_000)
        watch.timedSetCountdown = WatchTimedStrengthCountdown(
            targetSeconds: 60, secondsAtPause: 60, resumedAt: beganAt
        )
        let before = beganAt.addingTimeInterval(59)
        let after = beganAt.addingTimeInterval(61)

        XCTAssertFalse(ATHLTHHybridWatchIntervalPolicy.shouldAutoAdvance(
            watch, workoutState: .running, at: before
        ))
        XCTAssertTrue(ATHLTHHybridWatchIntervalPolicy.shouldAutoAdvance(
            watch, workoutState: .running, at: after
        ))
        XCTAssertFalse(ATHLTHHybridWatchIntervalPolicy.shouldAutoAdvance(
            watch, workoutState: .paused, at: after
        ))
        watch.inputMode = .iPhone
        XCTAssertFalse(ATHLTHHybridWatchIntervalPolicy.shouldAutoAdvance(
            watch, workoutState: .running, at: after
        ))
        watch.inputMode = .both
        watch.isResting = true
        XCTAssertFalse(ATHLTHHybridWatchIntervalPolicy.shouldAutoAdvance(
            watch, workoutState: .running, at: after
        ))
        watch.isResting = false
        watch.isEmbeddedRunningInterval = false
        XCTAssertFalse(ATHLTHHybridWatchIntervalPolicy.shouldAutoAdvance(
            watch, workoutState: .running, at: after
        ))
    }

    @MainActor
    func testOfflineWatchPauseResumePreservesEventClock() throws {
        let planned = try plannedHybrid()
        let parts = try XCTUnwrap(ATHLTHHybridWorkoutLaunchPlan.parts(for: planned))
        let store = StrengthWorkoutStore()
        XCTAssertTrue(store.startPlannedHybrid(
            session: planned, validatedParts: parts, watchSessionID: UUID(),
            trackingMode: .advanced, captureDevice: .appleWatch
        ))
        let run = try XCTUnwrap(store.activeWorkout?.exercises.first {
            $0.isEmbeddedRunningInterval == true
        })
        XCTAssertTrue(store.selectExerciseForNow(run.id))
        let initial = try XCTUnwrap(store.currentTimedSetCountdown)
        let started = try XCTUnwrap(initial.resumedAt)
        let stopped = started.addingTimeInterval(12)
        let resumed = started.addingTimeInterval(120)

        store.pauseTimedSet(at: stopped)
        let paused = try XCTUnwrap(store.currentTimedSetCountdown)
        XCTAssertNil(paused.resumedAt)
        XCTAssertEqual(paused.remaining(at: resumed),
                       Double(initial.targetSeconds - 12), accuracy: 0.001)
        store.startOrResumeTimedSet(at: resumed)
        let continued = try XCTUnwrap(store.currentTimedSetCountdown)
        XCTAssertEqual(continued.resumedAt, resumed)
        XCTAssertEqual(continued.remaining(at: resumed),
                       Double(initial.targetSeconds - 12), accuracy: 0.001)
        XCTAssertEqual(store.activeWorkout?.plannedSessionID, planned.id)
    }

    @MainActor
    func testHybridPhaseClockHasOneOwnerAcrossPhoneAndWatch() throws {
        let session = try plannedHybrid()
        let parts = try XCTUnwrap(ATHLTHHybridWorkoutLaunchPlan.parts(for: session))

        let watchStore = StrengthWorkoutStore()
        XCTAssertTrue(watchStore.startPlannedHybrid(
            session: session, validatedParts: parts,
            watchSessionID: UUID(), trackingMode: .advanced,
            captureDevice: .appleWatch
        ))
        let watchRun = try XCTUnwrap(watchStore.activeWorkout?.exercises.first {
            $0.isEmbeddedRunningInterval == true
        })
        XCTAssertTrue(watchStore.selectExerciseForNow(watchRun.id))
        XCTAssertFalse(watchStore.controlsEmbeddedHybridClockOnIPhone)
        let watchClock = try XCTUnwrap(watchStore.currentTimedSetCountdown)
        let watchStart = try XCTUnwrap(watchClock.resumedAt)
        watchStore.advanceEmbeddedIntervalIfNeeded(
            at: watchStart.addingTimeInterval(TimeInterval(watchClock.targetSeconds + 2))
        )
        // Watch-owned intervals are committed exclusively by Watch commands.
        // Hybrid running phases are deliberately excluded from the strength
        // totalCompletedSets metric; inspect the actual timed phase records.
        let watchCompletedPhases = watchStore.activeWorkout?.exercises
            .flatMap(\.sets)
            .filter { $0.hybridPhaseKind != nil && $0.isCompleted }
            .count
        XCTAssertEqual(watchCompletedPhases, 0)

        let phoneStore = StrengthWorkoutStore()
        XCTAssertTrue(phoneStore.startPlannedHybrid(
            session: session, validatedParts: parts,
            watchSessionID: nil, trackingMode: .advanced,
            captureDevice: .iPhone
        ))
        let phoneRun = try XCTUnwrap(phoneStore.activeWorkout?.exercises.first {
            $0.isEmbeddedRunningInterval == true
        })
        XCTAssertTrue(phoneStore.selectExerciseForNow(phoneRun.id))
        XCTAssertTrue(phoneStore.controlsEmbeddedHybridClockOnIPhone)
        let phoneClock = try XCTUnwrap(phoneStore.currentTimedSetCountdown)
        let phoneStart = try XCTUnwrap(phoneClock.resumedAt)
        phoneStore.advanceEmbeddedIntervalIfNeeded(
            at: phoneStart.addingTimeInterval(TimeInterval(phoneClock.targetSeconds + 2))
        )
        let phoneCompletedPhases = phoneStore.activeWorkout?.exercises
            .flatMap(\.sets)
            .filter { $0.hybridPhaseKind != nil && $0.isCompleted }
            .count ?? 0
        XCTAssertGreaterThanOrEqual(phoneCompletedPhases, 1)
    }

    func testWatchHybridPhaseRecordsElapsedNotJustPlannedDuration() {
        let start = Date(timeIntervalSince1970: 1_900_000_000)
        var timer = WatchTimedStrengthCountdown(
            targetSeconds: 240, secondsAtPause: 240, resumedAt: start
        )
        XCTAssertEqual(timer.elapsed(at: start.addingTimeInterval(90)), 90, accuracy: 0.001)
        let pausedAt = start.addingTimeInterval(90)
        timer.secondsAtPause = timer.remaining(at: pausedAt)
        timer.resumedAt = nil
        XCTAssertEqual(timer.elapsed(at: start.addingTimeInterval(600)), 90, accuracy: 0.001)
        timer.resumedAt = start.addingTimeInterval(600)
        XCTAssertEqual(timer.elapsed(at: start.addingTimeInterval(750)), 240, accuracy: 0.001)
        XCTAssertEqual(timer.elapsed(at: start.addingTimeInterval(775)), 265, accuracy: 0.001)
    }


    @MainActor
    func testHybridLaunchRejectsStaleOrReorderedValidatedParts() throws {
        let session = try plannedHybrid()
        let parts = try XCTUnwrap(
            ATHLTHHybridWorkoutLaunchPlan.parts(for: session)
        )

        let tooFew = Array(parts.dropLast())
        let store = StrengthWorkoutStore()
        XCTAssertFalse(store.startPlannedHybrid(
            session: session, validatedParts: tooFew,
            watchSessionID: nil, trackingMode: .advanced,
            captureDevice: .iPhone
        ))
        XCTAssertNil(store.activeWorkout)

        var retyped = parts
        retyped[1].kind = .strength
        XCTAssertFalse(store.startPlannedHybrid(
            session: session, validatedParts: retyped,
            watchSessionID: nil, trackingMode: .advanced,
            captureDevice: .iPhone
        ))
        XCTAssertNil(store.activeWorkout)
    }

    @MainActor
    func testHybridLaunchNeverAppendsTamperedButPlausiblePartContent() throws {
        let session = try plannedHybrid()
        let parts = try XCTUnwrap(
            ATHLTHHybridWorkoutLaunchPlan.parts(for: session)
        )
        var changed = parts
        // A stale caller snapshot could quietly lose the run's intervals.
        // Execution must reconstruct them from the original session.
        changed[1].workoutBlocks = []
        let store = StrengthWorkoutStore()
        XCTAssertTrue(store.startPlannedHybrid(
            session: session, validatedParts: changed,
            watchSessionID: nil, trackingMode: .advanced,
            captureDevice: .iPhone
        ))
        XCTAssertEqual(
            store.activeWorkout?.exercises.filter {
                $0.isEmbeddedRunningInterval == true
            }.count, 3
        )
    }

    @MainActor
    private func outdoorTimedHybrid() throws -> PlannedSession {
        var session = try plannedHybrid()
        session.workoutCategory = "running"
        session.runningWorkout = nil
        session.runningWorkouts = nil
        session.workoutBlocks = [
            WorkoutTemplateBlock(
                sequence: 1, kind: .run, title: "Outdoor run",
                exerciseSlug: nil, distanceMeters: nil,
                repetitions: nil, durationSeconds: 600,
                targetWeightKilograms: nil, loadNote: nil,
                notes: nil, phase: .main, isIndoor: false
            ),
            WorkoutTemplateBlock(
                sequence: 2, kind: .exercise, title: "Squat",
                exerciseSlug: nil, distanceMeters: nil,
                repetitions: 10, durationSeconds: nil,
                targetWeightKilograms: 20, loadNote: nil,
                notes: nil, phase: .main
            )
        ]
        return session
    }

    @MainActor
    func testTimedOutdoorHybridUsesOneWatchWorkoutAndRealGPSProvenance() throws {
        let plan = try outdoorTimedHybrid()
        XCTAssertTrue(ATHLTHHybridWorkoutLaunchPlan.isOutdoorTimedHybrid(plan))
        XCTAssertNil(ATHLTHHybridWorkoutLaunchPlan.parts(for: plan))
        let parts = try XCTUnwrap(ATHLTHHybridWorkoutLaunchPlan.parts(
            for: plan, allowOutdoorGPS: true
        ))
        XCTAssertEqual(parts.map(\.kind), [.running, .strength])
        XCTAssertTrue(parts.allSatisfy { $0.id == plan.id })
        let watchID = UUID()
        let store = StrengthWorkoutStore()
        XCTAssertTrue(store.startPlannedHybrid(
            session: plan, validatedParts: parts,
            watchSessionID: watchID, trackingMode: .advanced,
            captureDevice: .appleWatch
        ))
        let result = try XCTUnwrap(store.activeWorkout)
        XCTAssertEqual(result.plannedSessionID, plan.id)
        XCTAssertEqual(result.watchSessionID, watchID)
        XCTAssertEqual(result.isOutdoorHybrid, true)
        XCTAssertEqual(result.exercises.count, 2)
        let run = try XCTUnwrap(result.exercises.first {
            $0.isEmbeddedRunningInterval == true
        })
        XCTAssertEqual(run.exercise.name, "Outdoor Running")
        XCTAssertEqual(run.sets.first?.plannedDurationSeconds, 600)
        XCTAssertEqual(run.sets.first?.hybridPhaseTitle, "Outdoor run")
        XCTAssertEqual(result.exercises.filter {
            $0.isEmbeddedRunningInterval != true
        }.count, 1)
        let roundtrip = try JSONDecoder().decode(
            StrengthWorkoutLog.self, from: JSONEncoder().encode(result)
        )
        XCTAssertEqual(roundtrip.isOutdoorHybrid, true)

        let phoneStore = StrengthWorkoutStore()
        XCTAssertFalse(phoneStore.startPlannedHybrid(
            session: plan, validatedParts: parts,
            watchSessionID: nil, trackingMode: .advanced,
            captureDevice: .iPhone
        ))
        XCTAssertNil(phoneStore.activeWorkout)
    }

    @MainActor
    func testOutdoorHybridRejectsDistanceOnlyAndMixedEnvironments() throws {
        var plan = try outdoorTimedHybrid()
        plan.workoutBlocks?[0].distanceMeters = 1_000
        plan.workoutBlocks?[0].durationSeconds = nil
        XCTAssertNotNil(ATHLTHHybridWorkoutLaunchPlan.parts(
            for: plan, allowOutdoorGPS: true
        ))

        plan = try outdoorTimedHybrid()
        plan.workoutBlocks?[0].isIndoor = true
        XCTAssertFalse(ATHLTHHybridWorkoutLaunchPlan.isOutdoorTimedHybrid(plan))
        XCTAssertNil(ATHLTHHybridWorkoutLaunchPlan.parts(
            for: plan, allowOutdoorGPS: true
        ))

        plan = try outdoorTimedHybrid()
        plan.routeID = UUID()
        XCTAssertNil(ATHLTHHybridWorkoutLaunchPlan.parts(
            for: plan, allowOutdoorGPS: true
        ))
    }

    @MainActor
    func testOutdoorDistanceGoalPreservesExactWatchTargetWithoutInventedTime()
        throws {
        var plan = try outdoorTimedHybrid()
        plan.workoutBlocks?[0].distanceMeters = 1_500
        plan.workoutBlocks?[0].durationSeconds = nil
        let parts = try XCTUnwrap(ATHLTHHybridWorkoutLaunchPlan.parts(
            for: plan, allowOutdoorGPS: true
        ))
        let store = StrengthWorkoutStore()
        XCTAssertTrue(store.startPlannedHybrid(
            session: plan, validatedParts: parts,
            watchSessionID: UUID(), trackingMode: .advanced,
            captureDevice: .appleWatch
        ))
        let run = try XCTUnwrap(store.activeWorkout?.exercises.first {
            $0.isEmbeddedRunningInterval == true
        })
        XCTAssertNil(run.sets.first?.plannedDurationSeconds)
        XCTAssertEqual(run.sets.first?.hybridTargetDistanceMeters, 1_500)
        XCTAssertEqual(store.watchSnapshot?.embeddedRunningTargetDistanceMeters, 1_500)
        XCTAssertEqual(store.watchSnapshot?.isOpenEndedTimedSet, true)
        let plans = try XCTUnwrap(store.watchSnapshot?.exerciseQueue?
            .first(where: { $0.isEmbeddedRunningInterval == true })?.setPlans)
        XCTAssertEqual(plans.first?.hybridTargetDistanceMeters, 1_500)
        let original = try XCTUnwrap(store.activeWorkout)
        let restored = try JSONDecoder().decode(
            StrengthWorkoutLog.self, from: JSONEncoder().encode(original)
        )
        XCTAssertEqual(restored.exercises[0].sets[0].hybridTargetDistanceMeters, 1_500)
    }

    @MainActor
    func testCompactIndoorIntervalPreservesEveryEffortAndActivePause() throws {
        var plan = try outdoorTimedHybrid()
        plan.workoutCategory = "hybrid"
        let original = plan.resolvedWorkoutBlocks
        let group = UUID()
        var effort = original[0]
        effort.isIndoor = true
        effort.durationSeconds = 60
        effort.groupID = group
        effort.groupKind = .intervals
        effort.groupRounds = 4
        var recovery = ATHLTHActiveRecovery.convert(effort, active: true)
        recovery.editorDragID = UUID()
        recovery.sequence = 2
        recovery.phase = .recovery
        recovery.durationSeconds = 30
        var strength = original[1]
        strength.sequence = 3
        plan.workoutBlocks = [effort, recovery, strength]
        let parts = try XCTUnwrap(ATHLTHHybridWorkoutLaunchPlan.parts(for: plan))
        let store = StrengthWorkoutStore()
        defer { store.discardActiveWorkout() }
        XCTAssertTrue(store.startPlannedHybrid(
            session: plan, validatedParts: parts,
            watchSessionID: UUID(), trackingMode: .advanced,
            captureDevice: .appleWatch
        ))
        let run = try XCTUnwrap(store.activeWorkout?.exercises.first)
        XCTAssertEqual(run.isEmbeddedRunningInterval, true)
        XCTAssertEqual(run.sets.compactMap(\.plannedDurationSeconds), [60, 30, 60, 30, 60, 30, 60])
        XCTAssertEqual(store.activeWorkout?.exercises.count, 2)
        XCTAssertEqual(store.watchSnapshot?.exerciseQueue?
            .first(where: { $0.isEmbeddedRunningInterval == true })?.setPlans?.count, 7)
    }

    @MainActor
    func testBlockRouteCannotSilentlyDisappearDuringHybridPreflight() throws {
        var plan = try outdoorTimedHybrid()
        plan.workoutBlocks?[0].routeID = UUID()
        XCTAssertNil(ATHLTHHybridWorkoutLaunchPlan.parts(for: plan, allowOutdoorGPS: true))
        XCTAssertEqual(ATHLTHPlannedWorkoutCaptureRoute.resolve(plan, device: .appleWatch), .unavailable)
    }

    @MainActor
    func testLegacyRecoveryStrengthPhaseRemainsInHybrid() throws {
        var plan = try plannedHybrid()
        plan.exercises.append(strengthExercise("Recovery mobility", phase: .recovery))
        let parts = try XCTUnwrap(ATHLTHHybridWorkoutLaunchPlan.parts(for: plan))
        XCTAssertEqual(parts.flatMap(\.exercises).map { $0.embeddedExercise.name },
                       ["Mobilisering", "Knebøy", "Recovery mobility", "Uttøying"])
    }

    @MainActor
    func testLiveAppendKeepsMixedRecipeOrderAndRejectsWholeInvalidRecipe() throws {
        var plan = try outdoorTimedHybrid()
        plan.workoutCategory = "hybrid"
        let original = plan.resolvedWorkoutBlocks
        var warmup = original[1]
        warmup.sequence = 1
        warmup.title = "Warmup strength"
        warmup.phase = .warmup
        var firstRun = original[0]
        firstRun.sequence = 2
        firstRun.isIndoor = true
        var main = original[1]
        main.sequence = 3
        main.title = "Main strength"
        main.editorDragID = UUID()
        var secondRun = firstRun
        secondRun.sequence = 4
        secondRun.editorDragID = UUID()
        plan.workoutBlocks = [warmup, firstRun, main, secondRun]
        let root = PlannedSession(
            id: UUID(), title: "Strength", kind: .strength,
            scheduledStart: nil, durationMinutes: nil,
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: nil
        )
        let store = StrengthWorkoutStore()
        defer { store.discardActiveWorkout() }
        store.start(session: root, watchSessionID: nil,
                    trackingMode: .advanced, captureDevice: .iPhone)
        let parentID = try XCTUnwrap(store.activeWorkout?.id)
        var invalid = plan
        invalid.workoutBlocks?[3].routeID = UUID()
        XCTAssertFalse(store.appendWorkoutDuringSession(invalid))
        XCTAssertTrue(store.activeWorkout?.exercises.isEmpty == true)
        XCTAssertTrue(store.appendWorkoutDuringSession(plan, startNow: true))
        let workout = try XCTUnwrap(store.activeWorkout)
        XCTAssertEqual(workout.id, parentID)
        XCTAssertEqual(workout.exercises.map { $0.isEmbeddedRunningInterval == true },
                       [false, true, false, true])
        XCTAssertEqual(store.currentExercise?.id, workout.exercises.first?.id)
    }

    @MainActor
    func testRelayedHybridPreservesBothMotorsAndRemoteRequestIdentity()
        throws {
        let plan = try plannedHybrid()
        let parts = try XCTUnwrap(ATHLTHHybridWorkoutLaunchPlan.parts(for: plan))
        let store = StrengthWorkoutStore()
        let relay = UUID()
        let watchID = UUID()
        XCTAssertTrue(store.startPlannedHybrid(
            session: plan, validatedParts: parts,
            watchSessionID: watchID,
            trackingMode: .advanced, captureDevice: .appleWatch,
            relayRequestID: relay
        ))
        XCTAssertEqual(store.activeWorkout?.relayRequestID, relay)
        XCTAssertEqual(store.activeWorkout?.plannedSessionID, plan.id)
        XCTAssertEqual(store.activeWorkout?.watchSessionID, watchID)
        XCTAssertEqual(store.activeWorkout?.exercises.filter {
            $0.isEmbeddedRunningInterval == true
        }.count, 3)
        XCTAssertEqual(store.activeWorkout?.id, store.watchSnapshot?.workoutID)
    }
}
