import XCTest
@testable import ATHLTH

final class ATHLTHPlannedRunStepEditorTests: XCTestCase {
    func testTreadmillRemainsIndoorAcrossManualChangesAndSerialization() throws {
        for choice in [ATHLTHIntervalCardioExercise.inclineRun, .inclineWalk] {
            var block = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
            block.title = choice.title
            block.exerciseSlug = choice.slug
            block.cardioActivity = choice.walking ? .walking : .running
            block.isIndoor = true
            block.treadmillInclinePercent = 2
            block.targetHeartRateZone = 2
            block.durationSeconds = 1200
            let outdoor = ATHLTHPlannedRunStepEditor.applyingIndoor(false, to: block)
            XCTAssertEqual(outdoor.isIndoor, true)
            XCTAssertEqual(outdoor.treadmillInclinePercent, 2)
            XCTAssertEqual(outdoor.durationSeconds, 1200)
            XCTAssertEqual(outdoor.targetHeartRateZone, 2)
            let restored = try JSONDecoder().decode(WorkoutTemplateBlock.self, from: JSONEncoder().encode(outdoor))
            XCTAssertEqual(ATHLTHPlannedRunStepEditor.inheritingIndoor(true, to: restored), restored)
            XCTAssertEqual(ATHLTHPlannedRunStepEditor.applyingIndoor(true, to: restored).treadmillInclinePercent, 2)
        }
    }

    func testNewCardioInheritsEnvironmentOnlyWhenUnset() {
        var step = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        step.isIndoor = nil
        XCTAssertEqual(ATHLTHPlannedRunStepEditor.inheritingIndoor(true, to: step).isIndoor, true)
        step.isIndoor = false
        XCTAssertEqual(ATHLTHPlannedRunStepEditor.inheritingIndoor(true, to: step), step)
    }

    func testOnlyActiveRecoveryOffersActivitySelection() {
        var step = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        for activity in [WorkoutCardioActivity.running, .walking] {
            step.cardioActivity = activity
            step.activityTag = nil
            XCTAssertFalse(ATHLTHPlannedRunStepEditor.allowsRecoveryActivitySelection(for: step))
            step.activityTag = "active_recovery"
            XCTAssertTrue(ATHLTHPlannedRunStepEditor.allowsRecoveryActivitySelection(for: step))
        }
        step.kind = .rest
        XCTAssertFalse(ATHLTHPlannedRunStepEditor.allowsRecoveryActivitySelection(for: step))
    }


    func testOpenRunAndWalkRemainOpenWithOptionalIntensityTargets() throws {
        for activity in [WorkoutCardioActivity.running, .walking] {
            var block = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
            block.cardioActivity = activity
            block.targetHeartRateZone = 2
            block.targetPaceSecondsPerKilometer = 600
            XCTAssertEqual(ATHLTHPlannedRunStepEditor.endGoal(for: block), .open)
            let distance = ATHLTHPlannedRunStepEditor.applying(.distance, to: block)
            XCTAssertEqual(distance.distanceMeters, 1_000)
            XCTAssertNil(distance.durationSeconds)
            let timed = ATHLTHPlannedRunStepEditor.applying(.time, to: distance)
            XCTAssertEqual(timed.durationSeconds, 600)
            XCTAssertNil(timed.distanceMeters)
            let open = ATHLTHPlannedRunStepEditor.applying(.open, to: timed)
            XCTAssertNil(open.distanceMeters)
            XCTAssertNil(open.durationSeconds)
            XCTAssertEqual(open.cardioActivity, activity)
            XCTAssertEqual(open.targetHeartRateZone, 2)
            XCTAssertEqual(open.targetPaceSecondsPerKilometer, 600)
            let restored = try JSONDecoder().decode(
                WorkoutTemplateBlock.self, from: JSONEncoder().encode(open)
            )
            XCTAssertEqual(ATHLTHPlannedRunStepEditor.endGoal(for: restored), .open)
            XCTAssertNil(ATHLTHWorkoutDurationEstimator.previewSeconds(for: [restored]))
        }
    }

    func testBasicEndGoalEditsOnlySelectedRunAndWalkBlocks() {
        var run = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        run.targetHeartRateZone = 3
        run.targetPaceSecondsPerKilometer = 360
        var walk = WorkoutTemplateBlock(sequence: 2, kind: .run, title: "Walk",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main)
        walk.cardioActivity = .walking
        let source = [run, walk]
        let ids: Set<UUID> = [run.editorDragID]
        let timed = ATHLTHBasicExerciseEndGoalPolicy.settingValue(10, time: true,
            in: source, selectedIDs: ids)
        XCTAssertEqual(timed[0].durationSeconds, 600)
        XCTAssertNil(timed[0].distanceMeters)
        XCTAssertEqual(timed[1], walk)
        let distance = ATHLTHBasicExerciseEndGoalPolicy.settingValue(2.5, time: false,
            in: timed, selectedIDs: ids)
        XCTAssertEqual(distance[0].distanceMeters, 2500)
        XCTAssertNil(distance[0].durationSeconds)
        let open = ATHLTHBasicExerciseEndGoalPolicy.applying(.open, to: distance, selectedIDs: ids)
        XCTAssertNil(open[0].distanceMeters)
        XCTAssertNil(open[0].durationSeconds)
        XCTAssertEqual(open[0].targetHeartRateZone, 3)
        XCTAssertEqual(open[0].targetPaceSecondsPerKilometer, 360)
        XCTAssertEqual(open[1], walk)
        XCTAssertEqual(open[0].editorDragID, run.editorDragID)
        XCTAssertEqual(ATHLTHBasicExerciseEndGoalPolicy.applying(.open, to: distance,
            selectedIDs: ids, routeLockedIDs: ids), distance)
    }

    func testRouteEndGoalCannotBeCleared() {
        var route = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        route.routeID = UUID()
        route.distanceMeters = 5_000
        XCTAssertEqual(ATHLTHPlannedRunStepEditor.applying(.open, to: route), route)
    }

    func testReadOnlyRouteDistanceShowsActualRouteLength() {
        XCTAssertEqual(ATHLTHPlannedRunStepEditor.readOnlyRouteDistance(7_250),
                       "7" + Locale.current.decimalSeparator! + "25 km")
        XCTAssertEqual(ATHLTHPlannedRunStepEditor.readOnlyRouteDistance(450), "450 m")
    }

    func testOptionalRouteIDSurvivesExistingWorkoutSerialization() throws {
        var block = WorkoutTemplateBlock(
            sequence: 1, kind: .run, title: "Selected route",
            exerciseSlug: nil, distanceMeters: 7_250, repetitions: nil,
            durationSeconds: nil, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: .main
        )
        XCTAssertNil(block.routeID)
        let routeID = UUID()
        block.routeID = routeID
        let saved = try JSONEncoder().encode(block)
        let restored = try JSONDecoder().decode(WorkoutTemplateBlock.self, from: saved)
        XCTAssertEqual(restored.routeID, routeID)
        XCTAssertEqual(restored.distanceMeters, 7_250)
    }

    func testLegacyRunBlockWithoutRouteStillDecodes() throws {
        let old = WorkoutTemplateBlock(
            sequence: 1, kind: .run, title: "Free running",
            exerciseSlug: nil, distanceMeters: 1_000, repetitions: nil,
            durationSeconds: nil, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: .main
        )
        let decoded = try JSONDecoder().decode(
            WorkoutTemplateBlock.self, from: JSONEncoder().encode(old)
        )
        XCTAssertNil(decoded.routeID)
    }

    func testTreadmillSpeedAndPaceUseSameStoredTarget() {
        XCTAssertEqual(ATHLTHPlannedTreadmillTargets.pace(forSpeed: 12), 300)
        XCTAssertEqual(ATHLTHPlannedTreadmillTargets.speed(forPace: 300), 12)
        XCTAssertEqual(ATHLTHPlannedTreadmillTargets.pace(forSpeed: 0), 3_600)
        XCTAssertEqual(ATHLTHPlannedTreadmillTargets.speed(forPace: 0), 25)
    }

    func testOutdoorAndIndoorRunUseIdenticalSpeedToPaceTargets() {
        // Switching the editor's display between km/t and min/km must not
        // change the stored target or the estimated training distance.
        let speedKmH = 12.0
        let pace = ATHLTHPlannedTreadmillTargets.pace(forSpeed: speedKmH)
        XCTAssertEqual(pace, 300, accuracy: 0.0001)
        XCTAssertEqual(
            ATHLTHPlannedTreadmillTargets.speed(forPace: pace),
            speedKmH, accuracy: 0.0001
        )

        var outdoor = WorkoutTemplateBlock(
            sequence: 1, kind: .run, title: "Outdoor running",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: 1_200, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: .main
        )
        outdoor.cardioActivity = .running
        outdoor.targetPaceSecondsPerKilometer = pace
        var indoor = outdoor
        indoor.title = "Indoor running"
        indoor.isIndoor = true
        var treadmill = indoor
        treadmill.treadmillInclinePercent = 1.0

        for run in [outdoor, indoor, treadmill] {
            XCTAssertEqual(
                ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(
                    for: [run]
                ) ?? -1,
                4.0, accuracy: 0.0001
            )
            XCTAssertEqual(
                ATHLTHPlannedWorkoutMetrics.commonPaceSecondsPerKilometer(
                    for: [run]
                ),
                300
            )
        }
    }

    func testRunBlockSupportsIndoorTreadmillMetadataInExistingModel() throws {
        var block = WorkoutTemplateBlock(
            sequence: 1, kind: .run, title: "Løping",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: 3723, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: .main
        )
        block.isIndoor = true
        block.treadmillInclinePercent = 1.5
        block.targetPaceSecondsPerKilometer = 300
        block.targetHeartRateZone = 3
        block.targetEffortRPE = 6

        let decoded = try JSONDecoder().decode(
            WorkoutTemplateBlock.self, from: JSONEncoder().encode(block)
        )
        XCTAssertEqual(decoded.durationSeconds, 3723)
        XCTAssertEqual(decoded.treadmillInclinePercent, 1.5)
        XCTAssertEqual(decoded.targetPaceSecondsPerKilometer, 300)
        XCTAssertEqual(decoded.targetHeartRateZone, 3)
        XCTAssertEqual(decoded.targetEffortRPE, 6)
        XCTAssertEqual(decoded.isIndoor, true)
    }

    func testWholeWorkoutEnvironmentOverridesRunStepWithoutChangingTrainingTargets() {
        var effort = WorkoutTemplateBlock(
            sequence: 1, kind: .run, title: "3 min maksimaltest",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: 180, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: .main
        )
        effort.targetPaceSecondsPerKilometer = 300
        effort.targetHeartRateZone = 5
        effort.isIndoor = true // Legacy per-step choice must not override workout.
        effort.treadmillInclinePercent = 2.5

        let outdoor = ATHLTHWorkoutRunEnvironmentSync.applying(.outdoor, to: effort)
        XCTAssertEqual(outdoor.isIndoor, false)
        XCTAssertNil(outdoor.treadmillInclinePercent)
        XCTAssertEqual(outdoor.durationSeconds, 180)
        XCTAssertEqual(outdoor.targetPaceSecondsPerKilometer, 300)
        XCTAssertEqual(outdoor.targetHeartRateZone, 5)

        let indoor = ATHLTHWorkoutRunEnvironmentSync.applying(.indoor, to: effort)
        XCTAssertEqual(indoor.isIndoor, true)
        XCTAssertNil(indoor.treadmillInclinePercent)
        XCTAssertEqual(indoor.targetPaceSecondsPerKilometer, 300)

        let treadmill = ATHLTHWorkoutRunEnvironmentSync.applying(.treadmill, to: effort)
        XCTAssertEqual(treadmill.isIndoor, true)
        XCTAssertEqual(treadmill.treadmillInclinePercent, 2.5)
        XCTAssertEqual(treadmill.targetPaceSecondsPerKilometer, 300)

        // An incline is offered only because the entire workout is on a
        // treadmill; switching to that workout environment must not add pace.
        var noPace = effort
        noPace.targetPaceSecondsPerKilometer = nil
        noPace.treadmillInclinePercent = nil
        let updated = ATHLTHWorkoutRunEnvironmentSync.applying(.treadmill, to: noPace)
        XCTAssertEqual(updated.treadmillInclinePercent, 0)
        XCTAssertNil(updated.targetPaceSecondsPerKilometer)
    }

    func testWholeWorkoutEnvironmentLeavesNonRunningExerciseUntouched() {
        var strength = WorkoutTemplateBlock(
            sequence: 1, kind: .exercise, title: "Knebøy",
            exerciseSlug: nil, distanceMeters: nil, repetitions: 8,
            durationSeconds: nil, targetWeightKilograms: 40,
            loadNote: nil, notes: nil, phase: .main
        )
        strength.isIndoor = nil
        XCTAssertEqual(
            ATHLTHWorkoutRunEnvironmentSync.applying(.treadmill, to: strength),
            strength
        )
    }

}
