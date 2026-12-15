import XCTest
@testable import ATHLTH

final class ATHLTHQuickRunTimelineAdapterTests: XCTestCase {
    private func block(
        _ name: String, kind: WorkoutTemplateBlockKind = .run,
        phase: WorkoutPhaseKind, seconds: Double
    ) -> WorkoutTemplateBlock {
        WorkoutTemplateBlock(
            sequence: 1, kind: kind, title: name, exerciseSlug: nil,
            distanceMeters: nil, repetitions: nil, durationSeconds: seconds,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: phase
        )
    }

    private func workout(_ blocks: [WorkoutTemplateBlock]) -> PlannedSession {
        var session = PlannedSession(
            id: UUID(), title: "Intervals", kind: .running,
            scheduledStart: nil, durationMinutes: 30,
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: nil
        )
        session.workoutBlocks = blocks
        return session
    }

    func testPlannedAndQuickUseSameCompletionRuleAndKeepBothTargets() throws {
        var effort = block("Drag", phase: .main, seconds: 240)
        effort.distanceMeters = 1_000
        effort.targetHeartRatePercentMin = 85
        effort.targetHeartRatePercentMax = 95
        let source = workout([effort])
        let quick = try XCTUnwrap(ATHLTHQuickRunTimelineAdapter.transfer(
            from: source, title: source.title, routeAlerts: .standard, autoPauseEnabled: false
        )?.steps.first)
        let planned = try XCTUnwrap(PlannedWorkoutWatchBuilder.runningTransfer(
            from: source, routeAlerts: .standard
        ).steps.first)
        for step in [quick, planned] {
            // Shared completion policy: distance ends the phase while
            // duration remains available as guidance on both devices.
            XCTAssertEqual(step.measure, .distance)
            XCTAssertEqual(step.distanceMeters, 1_000)
            XCTAssertEqual(step.durationSeconds, 240)
            XCTAssertEqual(step.targetHeartRatePercentMin, 85)
            XCTAssertEqual(step.targetHeartRatePercentMax, 95)
        }
    }

    func testOpenStepWithPercentHeartRateTargetKeepsItsIdentity() throws {
        var effort = block("Rolig", phase: .main, seconds: 60)
        effort.durationSeconds = nil
        effort.targetHeartRatePercentMin = 65
        let source = workout([effort])
        let quick = try XCTUnwrap(ATHLTHQuickRunTimelineAdapter.transfer(
            from: source, title: source.title, routeAlerts: .standard, autoPauseEnabled: false))
        XCTAssertEqual(quick.sourceWorkoutID, source.id)
        XCTAssertEqual(quick.steps.first?.phase, "work")
        effort.cardioActivity = .walking
        let walking = PlannedWorkoutWatchBuilder.runningStepsFromEditedBlocks([effort])
        XCTAssertFalse(ATHLTHQuickRunTimelineAdapter.isFreeStep(walking))
    }

    func testQuickRunRejectsOverlongRecipeBeforeTruncatingSteps() {
        let effort = block("Drag", phase: .main, seconds: 30)
        let source = workout((1...1_001).map { index in
            var step = effort
            step.sequence = index
            return step
        })
        XCTAssertNotNil(ATHLTHQuickRunTimelineAdapter.validationError(for: source))
        XCTAssertNil(ATHLTHQuickRunTimelineAdapter.transfer(
            from: source, title: source.title, routeAlerts: .standard, autoPauseEnabled: false))
    }

    func testManualTimedStepKeepsTargetAcrossTransfer() throws {
        var step = block("Manual run", phase: .main, seconds: 300)
        step.manuallyAdvance = true
        step.targetPaceSecondsPerKilometer = 320
        step.targetPaceMaxSecondsPerKilometer = 340
        let restored = try JSONDecoder().decode(WorkoutTemplateBlock.self, from: JSONEncoder().encode(step))
        XCTAssertEqual(restored, step)
        let transfer = try XCTUnwrap(ATHLTHQuickRunTimelineAdapter.transfer(
            from: workout([restored]), title: "Run", routeAlerts: .standard, autoPauseEnabled: true
        ))
        let received = try XCTUnwrap(transfer.steps.first)
        XCTAssertEqual(received.measure, .time)
        XCTAssertEqual(received.durationSeconds, 300)
        XCTAssertEqual(received.manuallyAdvance, true)
        XCTAssertEqual(received.targetPaceMinSecondsPerKilometer, 320)
        XCTAssertEqual(received.targetPaceMaxSecondsPerKilometer, 340)
        XCTAssertFalse(ATHLTHRunningStepEngine.isCompleted(
            step: received, elapsedTime: 400, distanceMeters: 1000,
            stepStartElapsedTime: 0, stepStartDistanceMeters: 0
        ))
        var automatic = received
        automatic.manuallyAdvance = nil
        XCTAssertTrue(ATHLTHRunningStepEngine.isCompleted(
            step: automatic, elapsedTime: 400, distanceMeters: 1000,
            stepStartElapsedTime: 0, stepStartDistanceMeters: 0
        ))
    }

    func testSharedTimelinePreservesRunningPhases() {
        let warmup = block("Warm up", phase: .warmup, seconds: 600)
        var work = block("Work", phase: .main, seconds: 240)
        work.targetHeartRateZone = 4
        work.targetPaceSecondsPerKilometer = 270
        let rest = block("Rest", kind: .rest, phase: .recovery, seconds: 120)
        let source = workout([warmup, work, rest])
        let result = ATHLTHQuickRunTimelineAdapter.transfer(
            from: source, title: source.title,
            routeAlerts: .standard, autoPauseEnabled: true
        )
        XCTAssertEqual(result?.steps.map(\.phase), ["warmup", "work", "recovery"])
        XCTAssertEqual(result?.steps.map(\.durationSeconds), [600, 240, 120])
        XCTAssertEqual(result?.steps[1].targetHeartRateZone, 4)
        XCTAssertEqual(result?.steps[1].targetPaceMinSecondsPerKilometer, 270)
        XCTAssertEqual(result?.sourceWorkoutID, source.id)
    }

    func testIntervalRoundsUseSameExpansionAsPlan() {
        let id = UUID()
        var work = block("Fast", phase: .main, seconds: 240)
        work.groupID = id
        work.groupKind = .intervals
        work.groupRounds = 4
        work.targetPaceSecondsPerKilometer = 320
        work.targetPaceMaxSecondsPerKilometer = 340
        work.manuallyAdvance = true
        var recovery = block("Jog", kind: .rest, phase: .recovery, seconds: 120)
        recovery.groupID = id
        recovery.groupKind = .intervals
        recovery.groupRounds = 4
        let transfer = ATHLTHQuickRunTimelineAdapter.transfer(
            from: workout([work, recovery]), title: "4 × 4",
            routeAlerts: .standard, autoPauseEnabled: false
        )
        let efforts = transfer?.steps.filter { $0.phase == "work" } ?? []
        let recoveries = transfer?.steps.filter { $0.phase == "recovery" } ?? []
        XCTAssertEqual(efforts.count, 4)
        XCTAssertEqual(recoveries.count, 3)
        XCTAssertTrue(efforts.allSatisfy {
            $0.targetPaceMinSecondsPerKilometer == 320 &&
            $0.targetPaceMaxSecondsPerKilometer == 340 &&
            $0.manuallyAdvance == true
        })
        XCTAssertTrue(recoveries.allSatisfy {
            $0.manuallyAdvance == nil && $0.durationSeconds == 120
        })
    }

    func testTimedStepsKeepAutomaticProgressionWhenAnotherStepIsOpen() {
        let timed = block("Timed run", phase: .main, seconds: 300)
        var open = block("Open run", phase: .main, seconds: 300)
        open.durationSeconds = nil
        let transfer = ATHLTHQuickRunTimelineAdapter.transfer(
            from: workout([timed, open]), title: "Free finale",
            routeAlerts: .standard, autoPauseEnabled: true
        )
        XCTAssertEqual(transfer?.steps[0].measure, .time)
        XCTAssertEqual(transfer?.steps[1].measure, .open)
        XCTAssertEqual(transfer?.autoAdvanceTimedSteps, true)
    }

    func testActiveJogRecoveryInMainPhaseIsNotAnIntervalEffort() {
        var warmup = block("Warm up", phase: .warmup, seconds: 300)
        warmup.cardioActivity = .running
        var effort = block("Fast", phase: .main, seconds: 180)
        effort.targetHeartRateZone = 4
        var jog = block("Jog recovery", phase: .main, seconds: 90)
        jog.activityTag = "active_recovery"
        jog.targetHeartRateZone = 1
        let source = workout([warmup, effort, jog])
        let transfer = ATHLTHQuickRunTimelineAdapter.transfer(
            from: source, title: source.title,
            routeAlerts: .standard, autoPauseEnabled: false
        )
        XCTAssertEqual(transfer?.steps.map(\.phase),
                       ["warmup", "work", "recovery"])
        XCTAssertEqual(transfer?.steps[2].targetHeartRateZone, 1)
        XCTAssertEqual(transfer?.steps[2].measure, .time)
    }

    func testRunWalkIsSameRecipeInQuickRunAndTrainingPlan() throws {
        var walk = block("Walk warm-up", phase: .warmup, seconds: 300)
        walk.cardioActivity = .walking
        var run = block("Run interval", phase: .main, seconds: 240)
        run.cardioActivity = .running
        var walkingRecovery = block(
            "Walking recovery", phase: .recovery, seconds: 90
        )
        walkingRecovery.cardioActivity = .walking
        let planned = workout([walk, run, walkingRecovery])
        XCTAssertEqual(ATHLTHUnifiedActivityProfile.category(for: planned), "running")
        XCTAssertEqual(
            ATHLTHPlannedWorkoutCaptureRoute.resolve(planned, device: .iPhone),
            .phoneEndurance
        )
        XCTAssertNil(ATHLTHQuickRunTimelineAdapter.validationError(for: planned))

        let transferred = try XCTUnwrap(ATHLTHQuickRunTimelineAdapter.transfer(
            from: planned, title: planned.title,
            routeAlerts: .standard, autoPauseEnabled: false
        ))
        XCTAssertEqual(transferred.sourceWorkoutID, planned.id)
        XCTAssertEqual(transferred.steps.map(\.phase), [
            "warmup", "work", "recovery"
        ])
        XCTAssertEqual(transferred.steps.map(\.durationSeconds), [300, 240, 90])

        let walkingOnly = workout([walk, walkingRecovery])
        XCTAssertNotNil(
            ATHLTHQuickRunTimelineAdapter.validationError(for: walkingOnly),
            "Pure walking must use the walking capture mode, not running"
        )
    }

    func testOpenEndedRecoveryTransfersAsManualNextWithoutInventedTime() throws {
        for id in ["HIL-005", "HIL-006", "VMA-019", "RP-016"] {
            let source = try XCTUnwrap(
                ATHLTHZonedPlanLibrary.workouts.first { $0.id == id }
            )
            let recipe = ATHLTHZonedPlanLibrary.blocks(for: source)
            let session = workout(recipe)
            XCTAssertNil(
                ATHLTHQuickRunTimelineAdapter.validationError(for: session),
                "An open recovery is valid, \(id)"
            )
            let transferred = try XCTUnwrap(
                ATHLTHQuickRunTimelineAdapter.transfer(
                    from: session, title: source.nameEn,
                    routeAlerts: .standard, autoPauseEnabled: false
                )
            )
            let openRecovery = transferred.steps.filter {
                $0.phase == "recovery" && $0.measure == .open
            }
            XCTAssertFalse(openRecovery.isEmpty, id)
            XCTAssertTrue(openRecovery.allSatisfy {
                $0.durationSeconds == nil && $0.distanceMeters == nil
            }, id)
            XCTAssertEqual(transferred.steps.count,
                           recipe.expandedForExecution().count, id)
            XCTAssertEqual(transferred.autoAdvanceTimedSteps, true)
        }
    }

    func testInvalidTargetsStillFailValidationWithoutInventingDurations() {
        var rest = block("Untimed jog downhill", kind: .rest,
                         phase: .recovery, seconds: 60)
        rest.durationSeconds = nil
        let work = block("Hill effort", phase: .main, seconds: 180)
        XCTAssertNil(ATHLTHQuickRunTimelineAdapter.validationError(
            for: workout([work, rest])
        ))

        rest.durationSeconds = -10
        XCTAssertNotNil(ATHLTHQuickRunTimelineAdapter.validationError(
            for: workout([work, rest])
        ))
    }

    func testImportedRunningRecipeCarriesSelectedVenueWithoutPersistingItToLibrary() throws {
        let source = RunningWorkoutTemplate(id: UUID(), title: "4 × 4 intervaller",
            type: .intervals, summary: "Test", blocks: [
                RunningWorkoutBlock(kind: .work, title: "Intervall", repetitions: 4,
                    work: RunningStepTarget(measure: .time, distanceMeters: nil, durationSeconds: 240,
                        intensity: RunningIntensityTarget(kind: .pace, paceMinSecondsPerKilometer: 257,
                            paceMaxSecondsPerKilometer: 257, heartRateZone: 4, rpe: nil)))
            ], routeID: nil, isBuiltIn: true, createdAt: Date(), updatedAt: Date())
        var chosen = source
        chosen.launchRunEnvironment = .treadmill
        let blocks = ATHLTHQuickRunTimelineAdapter.editorBlocks(from: chosen)
        XCTAssertFalse(blocks.isEmpty)
        XCTAssertTrue(blocks.allSatisfy { $0.isIndoor == true && $0.treadmillInclinePercent == 0 })
        XCTAssertEqual(blocks.first?.targetPaceSecondsPerKilometer, 257)
        XCTAssertEqual(blocks.first?.targetHeartRateZone, 4)
        let decoded = try JSONDecoder().decode(RunningWorkoutTemplate.self, from: JSONEncoder().encode(chosen))
        XCTAssertNil(decoded.launchRunEnvironment)
        XCTAssertNil(source.launchRunEnvironment)
        chosen.launchRunEnvironment = .indoor
        XCTAssertTrue(ATHLTHQuickRunTimelineAdapter.editorBlocks(from: chosen).allSatisfy {
            $0.isIndoor == true && $0.treadmillInclinePercent == nil
        })
    }

    func testPlannedIndoorRunRemainsIndoorAfterQuickStart() {
        var run = block("Indoor", phase: .main, seconds: 1_200)
        run.isIndoor = true
        var saved = workout([run])
        saved.workoutCategory = "indoor"
        XCTAssertEqual(RunEnvironment.forPlannedSession(saved), .indoor)
        XCTAssertEqual(ATHLTHQuickRunTimelineAdapter.environment(for: saved),
                       .indoor)
        saved = ATHLTHQuickRunTimelineAdapter.withEnvironment(
            saved, environment: .indoor
        )
        XCTAssertTrue(saved.resolvedWorkoutBlocks.allSatisfy {
            $0.kind != .run || $0.isIndoor == true
        })
        XCTAssertEqual(RunEnvironment.forPlannedSession(saved), .indoor)
        saved.workoutCategory = "treadmill"
        XCTAssertEqual(RunEnvironment.forPlannedSession(saved), .treadmill)
    }

    func testStrengthOrMixedWorkoutIsRejected() {
        let run = block("Run", phase: .main, seconds: 600)
        let strength = block("Strength", kind: .exercise, phase: .main, seconds: 60)
        XCTAssertNotNil(ATHLTHQuickRunTimelineAdapter.validationError(
            for: workout([run, strength])
        ))
    }

    func testAdvancedRunEnvironmentSelectionChangesLaunchRecipeWithoutMutatingSource() {
        let routeID = UUID()
        var run = block("Steady run", phase: .main, seconds: 1_200)
        run.routeID = routeID
        run.targetPaceSecondsPerKilometer = 330
        var original = workout([run])
        original.routeID = routeID

        let treadmill = ATHLTHQuickRunTimelineAdapter.withEnvironment(
            original, environment: .treadmill
        )
        XCTAssertEqual(treadmill.workoutCategory, "treadmill")
        XCTAssertNil(treadmill.routeID)
        XCTAssertEqual(treadmill.resolvedWorkoutBlocks.first?.isIndoor, true)
        XCTAssertEqual(treadmill.resolvedWorkoutBlocks.first?.treadmillInclinePercent, 0)
        XCTAssertNil(treadmill.resolvedWorkoutBlocks.first?.routeID)
        XCTAssertEqual(
            treadmill.resolvedWorkoutBlocks.first?.targetPaceSecondsPerKilometer,
            330
        )

        // Choosing the environment is not an in-place edit of a saved plan.
        XCTAssertEqual(original.routeID, routeID)
        XCTAssertEqual(original.resolvedWorkoutBlocks.first?.isIndoor, nil)
        XCTAssertEqual(original.resolvedWorkoutBlocks.first?.routeID, routeID)

        let outdoor = ATHLTHQuickRunTimelineAdapter.withEnvironment(
            treadmill, environment: .outdoor
        )
        XCTAssertEqual(outdoor.workoutCategory, "running")
        XCTAssertEqual(outdoor.resolvedWorkoutBlocks.first?.isIndoor, false)
        XCTAssertNil(outdoor.resolvedWorkoutBlocks.first?.treadmillInclinePercent)

        let indoor = ATHLTHQuickRunTimelineAdapter.withEnvironment(
            original, environment: .indoor
        )
        XCTAssertEqual(indoor.workoutCategory, "indoor")
        XCTAssertEqual(indoor.resolvedWorkoutBlocks.first?.isIndoor, true)
        XCTAssertNil(indoor.resolvedWorkoutBlocks.first?.treadmillInclinePercent)
        XCTAssertNil(indoor.routeID)
    }

    func testTreadmillChoicePreservesExistingIncline() {
        var run = block("Incline repeats", phase: .main, seconds: 240)
        run.isIndoor = true
        run.treadmillInclinePercent = 4
        let updated = ATHLTHQuickRunTimelineAdapter.withEnvironment(
            workout([run]), environment: .treadmill
        )
        XCTAssertEqual(updated.resolvedWorkoutBlocks.first?.treadmillInclinePercent, 4)
        XCTAssertNil(ATHLTHQuickRunTimelineAdapter.validationError(for: updated))
    }

    func testAllFourBasicGoalsBecomeRealWatchRunningSteps() throws {
        let cases: [ATHLTHBasicRunGoalKind] = [
            .distance, .time, .pace, .heartRateZone
        ]
        for kind in cases {
            let goal = ATHLTHBasicRunGoalRecipe.make(
                id: UUID(), title: "", kind: kind,
                distanceKilometers: 5, timeMinutes: 30,
                paceSecondsPerKilometer: 330, heartRateZone: 3,
                environment: .outdoor
            )
            XCTAssertNil(ATHLTHQuickRunTimelineAdapter.validationError(for: goal))
            let transfer = try XCTUnwrap(ATHLTHQuickRunTimelineAdapter.transfer(
                from: goal, title: goal.title,
                routeAlerts: .standard, autoPauseEnabled: false
            ))
            XCTAssertEqual(transfer.steps.count, 1)
            XCTAssertEqual(transfer.steps[0].phase, "work")
            XCTAssertEqual(transfer.sourceWorkoutID, goal.id)
            switch kind {
            case .distance:
                XCTAssertEqual(transfer.steps[0].measure, .distance)
                XCTAssertEqual(transfer.steps[0].distanceMeters, 5_000)
            case .time:
                XCTAssertEqual(transfer.steps[0].measure, .time)
                XCTAssertEqual(transfer.steps[0].durationSeconds, 1_800)
            case .pace:
                XCTAssertEqual(transfer.steps[0].measure, .open)
                XCTAssertEqual(transfer.steps[0].targetPaceMinSecondsPerKilometer, 330)
            case .heartRateZone:
                XCTAssertEqual(transfer.steps[0].measure, .open)
                XCTAssertEqual(transfer.steps[0].targetHeartRateZone, 3)
            }
        }
    }

    func testBasicGoalsCanCombineDistanceTimePaceAndHeartRate() throws {
        let goals: Set<ATHLTHBasicRunGoalKind> =
            [.distance, .time, .pace, .heartRateZone]
        let planned = ATHLTHBasicRunGoalRecipe.make(
            id: UUID(), title: "Combined target", kind: .distance,
            distanceKilometers: 8, timeMinutes: 42,
            paceSecondsPerKilometer: 315, heartRateZone: 3,
            environment: .outdoor, selectedGoals: goals
        )
        let step = try XCTUnwrap(planned.resolvedWorkoutBlocks.first)
        XCTAssertEqual(step.distanceMeters, 8_000)
        XCTAssertEqual(step.durationSeconds, 2_520)
        XCTAssertEqual(step.targetPaceSecondsPerKilometer, 315)
        XCTAssertEqual(step.targetHeartRateZone, 3)
        XCTAssertEqual(planned.targetDistanceKilometers, 8)
        XCTAssertEqual(planned.durationMinutes, 42)
        let transfer = try XCTUnwrap(ATHLTHQuickRunTimelineAdapter.transfer(
            from: planned, title: planned.title,
            routeAlerts: .standard, autoPauseEnabled: false
        ))
        // The distance is the completion trigger; time is the guide.
        XCTAssertEqual(transfer.steps.first?.measure, .distance)
        XCTAssertEqual(transfer.steps.first?.durationSeconds, 2_520)
        XCTAssertEqual(transfer.steps.first?.targetHeartRateZone, 3)
    }

    func testBasicGoalsWithoutDistanceUseTimeAsCompletionTrigger() throws {
        let planned = ATHLTHBasicRunGoalRecipe.make(
            id: UUID(), title: "Time and pace", kind: .time,
            distanceKilometers: 5, timeMinutes: 35,
            paceSecondsPerKilometer: 330, heartRateZone: 2,
            environment: .indoor, selectedGoals: [.time, .pace]
        )
        let transfer = try XCTUnwrap(ATHLTHQuickRunTimelineAdapter.transfer(
            from: planned, title: planned.title,
            routeAlerts: .standard, autoPauseEnabled: false
        ))
        XCTAssertEqual(transfer.steps.first?.measure, .time)
        XCTAssertEqual(transfer.steps.first?.durationSeconds, 2_100)
        XCTAssertEqual(transfer.steps.first?.targetPaceMinSecondsPerKilometer, 330)
    }

    func testBasicGoalHasCorrectIndoorEnvironmentWithoutGPS() throws {
        let goal = ATHLTHBasicRunGoalRecipe.make(
            id: UUID(), title: "Easy indoor",
            kind: .heartRateZone, distanceKilometers: 5,
            timeMinutes: 30, paceSecondsPerKilometer: 360,
            heartRateZone: 2, environment: .indoor
        )
        XCTAssertEqual(goal.workoutCategory, "indoor")
        XCTAssertNil(goal.routeID)
        XCTAssertEqual(goal.resolvedWorkoutBlocks.first?.isIndoor, true)
        XCTAssertNil(goal.resolvedWorkoutBlocks.first?.treadmillInclinePercent)
        XCTAssertEqual(RunEnvironment.forPlannedSession(goal), .indoor)
    }

    func testTreadmillSelectionUsesPlanMetadata() {
        var run = block("Treadmill", phase: .main, seconds: 600)
        run.isIndoor = true
        run.treadmillInclinePercent = 2
        XCTAssertEqual(
            ATHLTHQuickRunTimelineAdapter.environment(for: workout([run])),
            .treadmill
        )
    }
}
