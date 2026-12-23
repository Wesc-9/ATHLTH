import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHEditedRunningWatchTransferTests: ATHLTHNorwegianTextTestCase {
    private func planned(
        _ blocks: [WorkoutTemplateBlock], title: String = "Intervals"
    ) -> PlannedSession {
        var workout = PlannedSession(
            id: UUID(), title: title, kind: .running,
            scheduledStart: nil,
            durationMinutes: ATHLTHWorkoutDurationEstimator.minutes(for: blocks),
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: nil
        )
        workout.workoutBlocks = blocks
        return workout
    }

    func testEditedManualDistanceAndOpenStepsPreserveTargetsInPlannedTransfer() throws {
        var distance = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        distance.distanceMeters = 2_000
        distance.manuallyAdvance = true
        distance.targetPaceSecondsPerKilometer = 320
        distance.targetPaceMaxSecondsPerKilometer = 340
        var open = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        open.cardioActivity = .walking
        open.targetHeartRateZone = 2
        let transfer = PlannedWorkoutWatchBuilder.runningTransfer(
            from: planned([distance, open]), routeAlerts: .standard
        )
        let restored = try JSONDecoder().decode(WatchRunningWorkoutTransfer.self, from: JSONEncoder().encode(transfer))
        XCTAssertEqual(restored.steps.count, 2)
        let first = try XCTUnwrap(restored.steps.first)
        XCTAssertEqual(first.measure, .distance)
        XCTAssertEqual(first.distanceMeters, 2_000)
        XCTAssertEqual(first.manuallyAdvance, true)
        XCTAssertEqual(first.targetPaceMinSecondsPerKilometer, 320)
        XCTAssertEqual(first.targetPaceMaxSecondsPerKilometer, 340)
        XCTAssertFalse(ATHLTHRunningStepEngine.isCompleted(
            step: first, elapsedTime: 1_000, distanceMeters: 3_000,
            stepStartElapsedTime: 0, stepStartDistanceMeters: 0
        ))
        XCTAssertEqual(restored.steps.last?.measure, .open)
        XCTAssertEqual(restored.steps.last?.targetHeartRateZone, 2)
        XCTAssertNil(restored.steps.last?.distanceMeters)
        XCTAssertNil(restored.steps.last?.durationSeconds)
    }

    func testRepeatedExecutionRoundsKeepUniqueStepIDsAndSharedGhostSource() throws {
        var blocks = ATHLTHRunningExercisePreset.fourByFour.blocks(in: .main)
        let sourceID = UUID()
        blocks[0].ghostSegmentID = sourceID
        let expanded = blocks.expandedForExecution()
        XCTAssertEqual(expanded.first?.ghostSegmentID, sourceID)
        let transfer = PlannedWorkoutWatchBuilder.runningTransfer(
            from: planned(blocks), routeAlerts: .standard
        )
        XCTAssertEqual(Set(transfer.steps.map(\.id)).count, transfer.steps.count)
        XCTAssertEqual(transfer.steps.first?.ghostSourceSegmentID, sourceID)
    }

    func testSavedRecipeGhostSettingsAndSegmentIdentityReachLiveTransfer() throws {
        var blocks = ATHLTHRunningExercisePreset.fourByFour.blocks(in: .main)
        let selectedID = UUID()
        blocks[0].ghostSegmentID = selectedID
        var ghost = ATHLTHIntervalGhostPacer.WorkoutConfiguration()
        ghost.isEnabled = true
        ghost.coverage = .selectedSegments
        ghost.defaultPaceSecondsPerKilometer = 300
        ghost.segments = [.init(id: selectedID, enabled: true,
                                paceSecondsPerKilometer: 270)]
        blocks[0].intervalGhostConfiguration = ghost
        let workout = planned(blocks)
        let transfer = PlannedWorkoutWatchBuilder.runningTransfer(
            from: workout, routeAlerts: .standard
        )
        XCTAssertEqual(transfer.intervalGhostConfiguration, ghost)
        XCTAssertEqual(transfer.steps.first?.ghostSourceSegmentID, selectedID)
        let restored = try JSONDecoder().decode(
            WatchRunningWorkoutTransfer.self,
            from: JSONEncoder().encode(transfer)
        )
        let progress = try XCTUnwrap(restored.intervalGhostConfiguration?.progress(
            from: .init(), segmentID: selectedID, kind: .work,
            elapsedSeconds: 270, actualMeters: 1_050
        ))
        XCTAssertEqual(progress.leadMeters, 50, accuracy: 0.001)
        let excluded = try XCTUnwrap(restored.intervalGhostConfiguration?.progress(
            from: progress, segmentID: UUID(), kind: .work,
            elapsedSeconds: 300, actualMeters: 900
        ))
        XCTAssertEqual(excluded.leadMeters, 50, accuracy: 0.001)
    }

    func testIntervalGhostSettingsSurviveWatchTransferSerialization() throws {
        let blocks = ATHLTHRunningExercisePreset.fourByFour.blocks(in: .main)
        var transfer = PlannedWorkoutWatchBuilder.runningTransfer(
            from: planned(blocks), routeAlerts: .standard
        )
        var ghost = ATHLTHIntervalGhostPacer.WorkoutConfiguration()
        ghost.isEnabled = true
        ghost.defaultPaceSecondsPerKilometer = 300
        ghost.pauseBehavior = .followActualDistance
        ghost.coverage = .selectedSegments
        ghost.segments = [.init(
            id: transfer.steps[0].id,
            enabled: true,
            paceSecondsPerKilometer: 275
        )]
        transfer.intervalGhostConfiguration = ghost
        let restored = try JSONDecoder().decode(
            WatchRunningWorkoutTransfer.self,
            from: JSONEncoder().encode(transfer)
        )
        XCTAssertEqual(restored.intervalGhostConfiguration, ghost)
        XCTAssertEqual(restored.intervalGhostConfiguration?.segments.first?.id,
                       restored.steps[0].id)
        let progress = restored.intervalGhostConfiguration?.progress(
            from: .init(), segmentID: restored.steps[0].id,
            kind: .work, elapsedSeconds: 275, actualMeters: 1_100
        )
        XCTAssertEqual(try XCTUnwrap(progress).leadMeters, 100, accuracy: 0.001)
    }

    func testThirtyThirtyPreservesAllFortyWatchStepsAndLastActiveRecovery() throws {
        let blocks = ATHLTHRunningExercisePreset.thirtyThirty.blocks(in: .main)
        let workout = planned(blocks, title: "30/30")
        let transfer = PlannedWorkoutWatchBuilder.runningTransfer(
            from: workout, routeAlerts: .standard
        )
        XCTAssertEqual(transfer.sourceWorkoutID, workout.id)
        XCTAssertEqual(transfer.steps.count, 40)
        XCTAssertEqual(transfer.steps.filter { $0.phase == "work" }.count, 20)
        XCTAssertEqual(transfer.steps.filter { $0.phase == "recovery" }.count, 20)
        XCTAssertEqual(transfer.steps.map(\.durationSeconds),
                       Array(repeating: 30.0, count: 40))
        XCTAssertEqual(transfer.steps.last?.phase, "recovery")
        XCTAssertEqual(transfer.autoAdvanceTimedSteps, true)
        XCTAssertNil(transfer.steps[1].coachBrief)

        let restored = try JSONDecoder().decode(
            WatchRunningWorkoutTransfer.self,
            from: JSONEncoder().encode(transfer)
        )
        XCTAssertEqual(restored.steps.count, 40)
        XCTAssertEqual(restored.sourceWorkoutID, workout.id)
        XCTAssertFalse(ATHLTHRunningStepEngine.isCompleted(
            step: restored.steps[0], elapsedTime: 29,
            distanceMeters: 0, stepStartElapsedTime: 0,
            stepStartDistanceMeters: 0
        ))
        XCTAssertTrue(ATHLTHRunningStepEngine.isCompleted(
            step: restored.steps[0], elapsedTime: 30,
            distanceMeters: 0, stepStartElapsedTime: 0,
            stepStartDistanceMeters: 0
        ))
    }

    func testFourByFourWatchTransferRetainsFourthRecoveryAndPerDragTargets() throws {
        var blocks = ATHLTHRunningExercisePreset.fourByFour.blocks(in: .main)
        blocks[0].targetPaceSecondsPerKilometer = 300
        blocks[0].targetHeartRateZone = 4
        blocks[2].targetPaceSecondsPerKilometer = 270
        blocks[2].targetHeartRateZone = 5
        let workout = planned(blocks, title: "4 × 4")
        let transfer = PlannedWorkoutWatchBuilder.runningTransfer(
            from: workout, routeAlerts: .standard
        )
        XCTAssertEqual(transfer.steps.count, 8)
        XCTAssertEqual(transfer.steps.filter { $0.phase == "work" }.count, 4)
        XCTAssertEqual(transfer.steps.filter { $0.phase == "recovery" }.count, 4)
        XCTAssertEqual(transfer.steps[0].targetPaceMinSecondsPerKilometer, 300)
        XCTAssertEqual(transfer.steps[0].targetHeartRateZone, 4)
        XCTAssertEqual(transfer.steps[2].targetPaceMinSecondsPerKilometer, 270)
        XCTAssertEqual(transfer.steps[2].targetHeartRateZone, 5)
        XCTAssertEqual(transfer.steps[1].phase, "recovery")
        XCTAssertEqual(transfer.steps.last?.durationSeconds, 180)
    }

    func testTreadmillSpeedInclineAndDistanceTargetsReachWatch() throws {
        var blocks = ATHLTHRunningExercisePreset.treadmill.blocks(in: .main)
        XCTAssertNil(blocks[0].durationSeconds)
        XCTAssertNil(blocks[0].distanceMeters)
        XCTAssertNil(blocks[0].targetPaceSecondsPerKilometer)
        // The athlete explicitly sets the duration; the preset must stay open.
        blocks[0].durationSeconds = 1_200
        blocks[0].targetPaceSecondsPerKilometer = 360
        blocks[0].treadmillInclinePercent = 2
        blocks[0].targetHeartRateZone = 3
        let transfer = PlannedWorkoutWatchBuilder.runningTransfer(
            from: planned(blocks), routeAlerts: .standard
        )
        XCTAssertEqual(transfer.steps.count, 1)
        XCTAssertEqual(transfer.steps[0].durationSeconds, 1_200)
        XCTAssertEqual(transfer.steps[0].targetPaceMinSecondsPerKilometer, 360)
        XCTAssertEqual(transfer.steps[0].targetTreadmillInclinePercent, 2)
        XCTAssertEqual(transfer.steps[0].targetHeartRateZone, 3)
        XCTAssertEqual(transfer.treadmillInclinePercent, 2)

        var treadmillDistance = blocks
        treadmillDistance[0].durationSeconds = nil
        treadmillDistance[0].distanceMeters = 1_200
        let distanceTransfer = PlannedWorkoutWatchBuilder.runningTransfer(
            from: planned(treadmillDistance), routeAlerts: .standard
        )
        XCTAssertEqual(distanceTransfer.steps.count, 1)
        XCTAssertEqual(distanceTransfer.steps[0].measure, .distance)
        XCTAssertEqual(distanceTransfer.steps[0].distanceMeters, 1_200)
        XCTAssertEqual(distanceTransfer.steps[0].targetPaceMinSecondsPerKilometer, 360)
        XCTAssertEqual(distanceTransfer.steps[0].targetTreadmillInclinePercent, 2)
        XCTAssertEqual(distanceTransfer.steps[0].targetHeartRateZone, 3)

        let distance = ATHLTHRunningExercisePreset.sixByFourHundred.blocks(in: .main)
        let watch = PlannedWorkoutWatchBuilder.runningTransfer(
            from: planned(distance), routeAlerts: .standard
        )
        XCTAssertEqual(watch.steps.count, 12)
        XCTAssertEqual(watch.steps.filter { $0.phase == "work" }.count, 6)
        XCTAssertEqual(watch.steps.filter { $0.phase == "recovery" }.count, 6)
        XCTAssertEqual(watch.steps[0].measure, .distance)
        XCTAssertEqual(watch.steps[0].distanceMeters, 400)
        XCTAssertEqual(watch.steps[1].measure, .time)
        XCTAssertEqual(watch.steps[1].durationSeconds, 90)
    }

    func testZonedOneMinuteIntervalsReachWatchWithActualZ5AndZ1Targets() throws {
        let source = try XCTUnwrap(ATHLTHZonedPlanLibrary.workoutCatalogEntries.first {
            $0.slug == "zoned-vma-006"
        })
        let workout = planned(
            ATHLTHWorkoutLibraryPersonalization.blankTargets(source.blocks),
            title: source.title
        )
        let transfer = PlannedWorkoutWatchBuilder.runningTransfer(
            from: workout, routeAlerts: .standard
        )
        let z5 = transfer.steps.filter {
            $0.phase == "work" && $0.targetHeartRateZone == 5
        }
        let z1 = transfer.steps.filter {
            $0.phase == "recovery" && $0.targetHeartRateZone == 1
        }
        XCTAssertEqual(z5.count, 12)
        XCTAssertEqual(z1.count, 11)
        XCTAssertTrue(z5.allSatisfy { $0.durationSeconds == 60 })
        XCTAssertTrue(z1.allSatisfy { $0.durationSeconds == 60 })

        // Encoding to Watch must not replace a target with display-only text.
        let decoded = try JSONDecoder().decode(
            WatchRunningWorkoutTransfer.self,
            from: JSONEncoder().encode(transfer)
        )
        XCTAssertEqual(decoded.steps.filter {
            $0.targetHeartRateZone == 5 && $0.durationSeconds == 60
        }.count, 12)
    }

    func testZonedWarmupZ1ToZ2TransfersExactPercentBoundsToWatch() throws {
        let source = try XCTUnwrap(ATHLTHZonedPlanLibrary.workoutCatalogEntries.first {
            $0.slug == "zoned-vma-006"
        })
        let workout = planned(source.blocks)
        let transfer = PlannedWorkoutWatchBuilder.runningTransfer(
            from: workout, routeAlerts: .standard
        )
        let warmup = try XCTUnwrap(transfer.steps.first {
            $0.phase == "warmup" && $0.targetHeartRateZone == nil &&
            $0.targetHeartRatePercentMin == 50 &&
            $0.targetHeartRatePercentMax == 70
        })
        let serialized = try JSONDecoder().decode(
            WatchRunningWorkoutTransfer.self,
            from: JSONEncoder().encode(transfer)
        )
        let restored = try XCTUnwrap(serialized.steps.first {
            $0.id == warmup.id
        })
        XCTAssertNil(restored.targetHeartRateZone)
        XCTAssertEqual(restored.targetHeartRatePercentMin, 50)
        XCTAssertEqual(restored.targetHeartRatePercentMax, 70)
        let config = ATHLTHHeartRateZoneCoachTarget.configuration(
            configured: nil,
            stepZone: restored.targetHeartRateZone,
            maximumBPM: 190,
            stepPercentMin: restored.targetHeartRatePercentMin,
            stepPercentMax: restored.targetHeartRatePercentMax
        )
        XCTAssertEqual(config?.heartRateMinimumBPM, 95)
        XCTAssertEqual(config?.heartRateMaximumBPM, 133)
        XCTAssertTrue(config?.heartRateEnabled == true)
    }

    func testEveryPureRunningZonedRecipeKeepsTargetsInWatchTransfer() {
        let candidates = ATHLTHZonedPlanLibrary.workoutCatalogEntries.filter {
            $0.category == "running" && !$0.blocks.isEmpty &&
            $0.blocks.allSatisfy { $0.kind == .run || $0.kind == .rest }
        }
        XCTAssertFalse(candidates.isEmpty)
        for source in candidates {
            let blocks = source.blocks
            let expected = blocks.expandedForExecution()
            let transfer = PlannedWorkoutWatchBuilder.runningTransfer(
                from: planned(blocks, title: source.title),
                routeAlerts: .standard
            )
            XCTAssertEqual(transfer.steps.count, expected.count, source.slug)
            for (index, step) in transfer.steps.enumerated() {
                guard expected.indices.contains(index) else { break }
                let block = expected[index]
                XCTAssertEqual(step.targetHeartRateZone,
                               block.targetHeartRateZone,
                               "\(source.slug) step \(index)")
                XCTAssertEqual(step.targetHeartRatePercentMin,
                               block.targetHeartRatePercentMin,
                               "\(source.slug) step \(index)")
                XCTAssertEqual(step.targetHeartRatePercentMax,
                               block.targetHeartRatePercentMax,
                               "\(source.slug) step \(index)")
                XCTAssertEqual(step.durationSeconds, block.durationSeconds,
                               "\(source.slug) step \(index)")
                XCTAssertEqual(step.distanceMeters, block.distanceMeters,
                               "\(source.slug) step \(index)")
            }
        }
    }

    func testLegacyRunningTemplateStillUsesItsExistingWatchBuilder() throws {
        var workout = planned([], title: "Legacy")
        workout.runningWorkout = try XCTUnwrap(
            RunningWorkoutLibraryStore.builtInTemplates.first {
                ["4 × 4 intervaller", "4 × 4 intervals"].contains($0.title)
            }
        )
        let transfer = PlannedWorkoutWatchBuilder.runningTransfer(
            from: workout, routeAlerts: .standard
        )
        XCTAssertEqual(transfer.steps.count, 9)
        XCTAssertEqual(transfer.steps.filter { $0.phase == "recovery" }.count, 3)
    }
}
