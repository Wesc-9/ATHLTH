import XCTest
@testable import ATHLTH

final class ATHLTHPlannedWorkoutMetricsTests: XCTestCase {
    private func makeRunBlock(
        seconds: Double? = nil,
        meters: Double? = nil,
        pace: Double? = nil,
        indoor: Bool? = nil,
        incline: Double? = nil
    ) -> WorkoutTemplateBlock {
        var block = WorkoutTemplateBlock(
            sequence: 1, kind: .run, title: "Running",
            exerciseSlug: nil, distanceMeters: meters,
            repetitions: nil, durationSeconds: seconds,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: .main
        )
        block.cardioActivity = .running
        block.targetPaceSecondsPerKilometer = pace
        block.isIndoor = indoor
        block.treadmillInclinePercent = incline
        return block
    }

    private func rest(seconds: Double, pace: Double? = nil) -> WorkoutTemplateBlock {
        var block = makeRunBlock(seconds: seconds, pace: pace)
        block.kind = .rest
        block.title = "Pause"
        return block
    }

    func testWellnessGuideSurvivesExpansionAndTriggersSideCue() throws {
        let guide = try XCTUnwrap(ATHLTHWellnessGuide.all.first { $0.id == "hip" })
        let recipe = ATHLTHWellnessBlockFactory.block(for: guide, phase: .main)
        let step = try XCTUnwrap([recipe].expandedForExecution().first)
        XCTAssertEqual(step.wellnessGuideID, "hip")
        XCTAssertEqual(ATHLTHWellnessSideCuePolicy.switchTime(guideID: step.wellnessGuideID, duration: 80), 40)
    }

    func testOversizedWorkoutCannotReportTruncatedDistance() {
        var blocks = Array(repeating: makeRunBlock(meters: 100), count: 1_000)
        XCTAssertFalse(blocks.exceedsExecutionLimit)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(for: blocks), 100)
        blocks.append(makeRunBlock(meters: 100))
        XCTAssertTrue(blocks.exceedsExecutionLimit)
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.previewDistance(for: blocks))
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(for: blocks))
    }

    func testMixedSharedOutdoorAndTreadmill() {
        var treadmill = makeRunBlock(indoor: true)
        treadmill.exerciseSlug = "treadmill-running"
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.runningLocation(
            for: [makeRunBlock(), treadmill], sharedEnvironment: .outdoor), .mixed)
    }

    func testLateWatchDataPreservesSamples() {
        let saved = LinkedHealthWorkoutMetrics(healthKitWorkoutUUID: UUID(), activeCalories: 120, averageHeartRate: 124)
        let update = LinkedHealthWorkoutMetrics(healthKitWorkoutUUID: saved.healthKitWorkoutUUID, activeCalories: 123)
        let merged = update.fillingMissingValues(from: saved)
        XCTAssertEqual(merged.averageHeartRate, 124)
        XCTAssertEqual(merged.activeCalories, 123)
    }

    func testStrengthExerciseCountExcludesCardioRecoveryAndNotes() {
        var strength = makeRunBlock()
        strength.kind = .exercise
        strength.title = "Squat"
        strength.setCount = 3
        strength.groupRounds = 4
        var walking = makeRunBlock(seconds: 60)
        walking.cardioActivity = .walking
        var legacyRunning = strength
        legacyRunning.title = "Running"
        var note = makeRunBlock()
        note.kind = .note
        note.activityTag = "cycling"
        let nonStrength = [makeRunBlock(seconds: 60), walking, rest(seconds: 30), legacyRunning, note]
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.strengthExerciseCount(for: []), 0)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.strengthExerciseCount(for: nonStrength), 0)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.strengthExerciseCount(for: nonStrength + [strength]), 1)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.strengthExerciseCount(for: [strength, strength]), 2)
    }

    func testSharedIndoorDefaultPreservesExplicitOutdoorWalkingBlock() {
        var walk = makeRunBlock(indoor: false)
        walk.cardioActivity = .walking
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.runningLocation(for: [], sharedEnvironment: .indoor), .indoor)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.runningLocation(for: [walk], sharedEnvironment: .indoor), .outdoor)
        walk.isIndoor = nil
        let updated = ATHLTHPlannedWorkoutMetrics.sharedEnvironmentBlock(walk, environment: .indoor)
        XCTAssertEqual(updated.isIndoor, true)
        XCTAssertEqual(updated.cardioActivity, .walking)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.runningLocation(for: [updated]), .indoor)
        let outdoor = ATHLTHPlannedWorkoutMetrics.sharedEnvironmentBlock(updated, environment: .outdoor)
        XCTAssertEqual(outdoor.isIndoor, true)
    }

    func testSharedEnvironmentDefaultsUnsetStrengthCardioAndActiveRecovery() {
        var strength = makeRunBlock()
        strength.kind = .exercise
        strength.title = "Squat"
        strength.repetitions = 10
        strength.targetWeightKilograms = 25
        var walk = makeRunBlock(seconds: 60)
        walk.cardioActivity = .walking
        walk.phase = .recovery
        walk.activityTag = "active_recovery"
        let pause = rest(seconds: 30)
        let source = [strength, makeRunBlock(seconds: 120), walk, pause]
        let indoor = source.map {
            ATHLTHPlannedWorkoutMetrics.sharedEnvironmentBlock($0, environment: .indoor)
        }
        XCTAssertTrue(indoor.prefix(3).allSatisfy { $0.isIndoor == true })
        XCTAssertEqual(indoor[0].repetitions, 10)
        XCTAssertEqual(indoor[0].targetWeightKilograms, 25)
        XCTAssertEqual(indoor[2].cardioActivity, .walking)
        XCTAssertEqual(indoor[3], pause)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.workoutLocation(for: indoor, defaultIndoor: false), .indoor)
        let outdoor = indoor.map {
            ATHLTHPlannedWorkoutMetrics.sharedEnvironmentBlock($0, environment: .outdoor)
        }
        XCTAssertTrue(outdoor.prefix(3).allSatisfy { $0.isIndoor == true })
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.workoutLocation(for: outdoor, defaultIndoor: true), .indoor)
        XCTAssertEqual(outdoor[3], pause)
    }

    func testEditorEnvironmentInheritsOnlyUnsetCardioAndPreservesRoute() {
        let unset = makeRunBlock(seconds: 600)
        var explicitOutdoor = unset
        explicitOutdoor.isIndoor = false
        var route = unset
        route.routeID = UUID()
        var treadmill = unset
        treadmill.exerciseSlug = "treadmill-running"
        var strength = unset
        strength.kind = .exercise
        let pause = rest(seconds: 30)
        func prepare(_ block: WorkoutTemplateBlock, shared: Bool = false) -> WorkoutTemplateBlock {
            ATHLTHPlannedWorkoutMetrics.editorEnvironmentBlock(
                block, environment: .indoor, shared: shared, inheritsCardioDefault: true)
        }
        XCTAssertEqual(prepare(unset).isIndoor, true)
        XCTAssertEqual(prepare(explicitOutdoor), explicitOutdoor)
        XCTAssertEqual(prepare(route).routeID, route.routeID)
        XCTAssertEqual(prepare(route).isIndoor, false)
        XCTAssertEqual(prepare(route, shared: true).isIndoor, false)
        XCTAssertEqual(prepare(route, shared: true).routeID, route.routeID)
        XCTAssertEqual(prepare(treadmill).isIndoor, true)
        XCTAssertEqual(prepare(treadmill).treadmillInclinePercent, 0)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.runningLocation(for: [treadmill]), .treadmill)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.runningLocation(for: [explicitOutdoor, treadmill]), .mixed)
        XCTAssertEqual(prepare(strength), strength)
        XCTAssertEqual(prepare(strength, shared: true).isIndoor, true)
        XCTAssertEqual(prepare(pause, shared: true), pause)
        XCTAssertEqual(prepare(prepare(unset)), prepare(unset))
        XCTAssertEqual(ATHLTHWorkoutRunEnvironmentSync.applying(.indoor, to: route).routeID, route.routeID)
    }

    func testSharedIndoorSettingPreservesTreadmillIncline() {
        let treadmill = makeRunBlock(indoor: true, incline: 4)
        let updated = ATHLTHPlannedWorkoutMetrics.sharedEnvironmentBlock(treadmill, environment: .indoor)
        XCTAssertEqual(updated.treadmillInclinePercent, 4)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.runningLocation(for: [updated], sharedEnvironment: .indoor), .treadmill)
    }

    func testTreadmillTwentyMinutesAtTenKilometersPerHourIsAboutThreePointThreeKm() {
        let treadmill = makeRunBlock(
            seconds: 20 * 60, pace: 360, indoor: true, incline: 1
        )
        XCTAssertEqual(
            ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(
                for: [treadmill]
            ) ?? -1,
            10.0 / 3,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            ATHLTHPlannedWorkoutMetrics.commonPaceSecondsPerKilometer(
                for: [treadmill]
            ), 360
        )
        XCTAssertEqual(
            ATHLTHPlannedWorkoutMetrics.runningLocation(for: [treadmill]),
            .treadmill
        )
        XCTAssertEqual(
            ATHLTHPlannedWorkoutMetrics.treadmillInclineRange(for: [treadmill]),
            1.0...1.0
        )
    }

    func testDistanceRecomputesWhenTimeOrTargetPaceChanges() {
        var step = makeRunBlock(seconds: 1_200, pace: 360)
        XCTAssertEqual(
            ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(for: [step]) ?? -1,
            10.0 / 3, accuracy: 0.0001
        )
        step.targetPaceSecondsPerKilometer = 300
        XCTAssertEqual(
            ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(for: [step]) ?? -1,
            4, accuracy: 0.0001
        )
        step.durationSeconds = 900
        XCTAssertEqual(
            ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(for: [step]) ?? -1,
            3, accuracy: 0.0001
        )
    }

    func testDifferentIntervalSpeedsAndPacedRecoveriesAreSummedIndividually() {
        let steps = [
            makeRunBlock(seconds: 240, pace: 300),
            rest(seconds: 60, pace: 600),
            makeRunBlock(seconds: 240, pace: 240),
            rest(seconds: 60, pace: 600)
        ]
        // 0.8 km + 0.1 km + 1.0 km + 0.1 km.
        XCTAssertEqual(
            ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(for: steps) ?? -1,
            2.0, accuracy: 0.0001
        )
        XCTAssertNil(
            ATHLTHPlannedWorkoutMetrics.commonPaceSecondsPerKilometer(for: steps)
        )
        XCTAssertTrue(ATHLTHPlannedWorkoutMetrics.hasVariablePace(for: steps))
    }

    func testCompactIntervalGroupExpandsBeforeEstimatingTotalDistance() {
        let group = UUID()
        var effort = makeRunBlock(seconds: 240, pace: 300)
        effort.groupID = group
        effort.groupKind = .intervals
        effort.groupRounds = 2
        var pause = rest(seconds: 60, pace: 600)
        pause.groupID = group
        pause.groupKind = .intervals
        pause.groupRounds = 2
        let original = [effort, pause]
        XCTAssertEqual(
            ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(for: original) ?? -1,
            1.7, accuracy: 0.0001
        )
        XCTAssertEqual(original.count, 2)
        XCTAssertEqual(original[0].groupRounds, 2)
    }

    func testExplicitDistanceAddsToKnownTimedDistance() {
        let steps = [
            makeRunBlock(meters: 5_000),
            makeRunBlock(seconds: 600, pace: 300),
            rest(seconds: 90)
        ]
        XCTAssertEqual(
            ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(for: steps) ?? -1,
            7.0, accuracy: 0.0001
        )
    }

    func testIncompleteOrInvalidSpeedNeverFabricatesDistance() {
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(
            for: [makeRunBlock(seconds: 1_200)]
        ))
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(
            for: [makeRunBlock(seconds: 1_200, pace: 360), makeRunBlock(seconds: 300)]
        ))
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(
            for: [makeRunBlock(seconds: 1_200, pace: 0)]
        ))
        var active = rest(seconds: 60)
        active.activityTag = "active_recovery"
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(
            for: [makeRunBlock(seconds: 1_200, pace: 360), active]
        ))
    }

    func testIndoorOutdoorAndMixedEnvironmentsAndInclineRange() {
        let outdoor = makeRunBlock(seconds: 600, pace: 360)
        let indoor = makeRunBlock(seconds: 600, pace: 360, indoor: true)
        let treadmill = makeRunBlock(
            seconds: 600, pace: 360, indoor: true, incline: 0
        )
        var uphill = treadmill
        uphill.treadmillInclinePercent = 2.5
        XCTAssertEqual(
            ATHLTHPlannedWorkoutMetrics.runningLocation(for: [outdoor]),
            .outdoor
        )
        XCTAssertEqual(
            ATHLTHPlannedWorkoutMetrics.runningLocation(for: [indoor]),
            .indoor
        )
        XCTAssertEqual(
            ATHLTHPlannedWorkoutMetrics.runningLocation(for: [treadmill, uphill]),
            .treadmill
        )
        XCTAssertEqual(
            ATHLTHPlannedWorkoutMetrics.runningLocation(for: [outdoor, treadmill]),
            .mixed
        )
        XCTAssertEqual(
            ATHLTHPlannedWorkoutMetrics.treadmillInclineRange(
                for: [treadmill, uphill]
            ), 0...2.5
        )
    }

    func testPreviewEstimatesMixedRunTestWarmupAndWalkJogCooldown() throws {
        let previous = UserDefaults.standard.string(forKey: "settings.language")
        defer {
            if let previous { UserDefaults.standard.set(previous, forKey: "settings.language") }
            else { UserDefaults.standard.removeObject(forKey: "settings.language") }
        }
        UserDefaults.standard.set("nb", forKey: "settings.language")

        var warmup = makeRunBlock(seconds: 600)
        warmup.sourceIntensityZoneLabel = "Z1-Z2"
        warmup.targetHeartRatePercentMin = 50
        warmup.targetHeartRatePercentMax = 70
        var drills = makeRunBlock(seconds: 300)
        drills.title = "Driller"
        var assessment = makeRunBlock(seconds: 180)
        assessment.title = "3 min maksimaltest"
        assessment.targetHeartRateZone = 5
        var cooldown = makeRunBlock(seconds: 600)
        cooldown.title = "Gå, deretter rolig jogg"
        cooldown.targetHeartRateZone = 1

        let steps = [warmup, drills, assessment, cooldown]
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.estimatedDistanceKilometers(for: steps))
        let preview = try XCTUnwrap(ATHLTHPlannedWorkoutMetrics.previewDistance(for: steps))
        XCTAssertEqual(preview.kilometers,
                       600/420.0 + 300/360.0 + 180/270.0 + 600/600.0,
                       accuracy: 0.001)
        XCTAssertTrue(preview.usesEstimatedDistance)
        XCTAssertTrue(preview.usesAssumedPace)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.plannedHeartRateZoneRange(for: steps),
                       1...5)
        // Estimated distances must never become displayed target pace.
        XCTAssertNil(
            ATHLTHPlannedWorkoutMetrics.commonPaceSecondsPerKilometer(for: steps)
        )
    }

    func testAddingTargetPaceImmediatelyChangesPreviewWithoutMutatingInput() throws {
        var timed = makeRunBlock(seconds: 600)
        let original = timed
        let fallback = try XCTUnwrap(ATHLTHPlannedWorkoutMetrics.previewDistance(for: [timed]))
        XCTAssertEqual(fallback.kilometers, 600 / 360.0, accuracy: 0.0001)
        timed.targetPaceSecondsPerKilometer = 300
        let faster = try XCTUnwrap(ATHLTHPlannedWorkoutMetrics.previewDistance(for: [timed]))
        XCTAssertEqual(faster.kilometers, 2, accuracy: 0.0001)
        XCTAssertFalse(faster.usesAssumedPace)
        XCTAssertTrue(faster.usesEstimatedDistance)
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.commonPaceSecondsPerKilometer(for: [original]))
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.commonPaceSecondsPerKilometer(for: [timed]), 300)
        XCTAssertNil(original.targetPaceSecondsPerKilometer)
    }

    func testPreviewWalkTreadmillAndStationaryPauseAreNotOvercounted() throws {
        var walk = makeRunBlock(seconds: 720)
        walk.cardioActivity = .walking
        let treadmill = makeRunBlock(seconds: 600, pace: 300, indoor: true, incline: 2)
        let resting = rest(seconds: 120)
        let preview = try XCTUnwrap(
            ATHLTHPlannedWorkoutMetrics.previewDistance(for: [walk, treadmill, resting])
        )
        XCTAssertEqual(preview.kilometers, 3.0, accuracy: 0.0001)
        XCTAssertTrue(preview.usesAssumedPace)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.runningLocation(for: [walk, treadmill]),
                       .mixed)
    }

    func testZoneRangePreservesOriginalMultiZoneAndMapsZ6ToS5() {
        var ranged = makeRunBlock(seconds: 600)
        ranged.sourceIntensityZoneLabel = "Z1-Z2"
        var high = makeRunBlock(seconds: 180)
        high.sourceIntensityZoneLabel = "Z4-Z6"
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.plannedHeartRateZoneRange(for: [ranged, high]),
                       1...5)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.plannedHeartRateZoneRange(for: [high]),
                       4...5)
        ranged.sourceIntensityZoneLabel = nil
        ranged.targetHeartRatePercentMin = 60
        ranged.targetHeartRatePercentMax = 80
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.plannedHeartRateZoneRange(for: [ranged]),
                       2...3)
    }

    func testOverviewDistanceRetainsBoundedCardioWithOpenRun() throws {
        let open = makeRunBlock()
        let timed = makeRunBlock(seconds: 600, pace: 300)
        let distance = try XCTUnwrap(ATHLTHPlannedWorkoutMetrics.overviewDistance(for: [open, timed]))
        XCTAssertEqual(distance.kilometers, 2, accuracy: 0.001)
        XCTAssertTrue(distance.isPartial)
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.previewDistance(for: [open, timed]))
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.overviewDistance(for: [open]))
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.overviewDistance(for: [timed])?.isPartial, false)
    }

    func testOverviewHidesDefaultInclineAndKeepsExplicitHillTargets() {
        let flat = makeRunBlock(indoor: true, incline: 0)
        let hill = makeRunBlock(indoor: true, incline: 4)
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.overviewInclineRange(for: [flat]))
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.overviewInclineRange(for: [flat, hill]), 0...4)
    }

    func testNeverInventStrengthOrOpenEndedCardioDistances() {
        var strength = makeRunBlock(seconds: 900)
        strength.kind = .exercise
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.previewDistance(for: [strength]))
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.plannedHeartRateZoneRange(for: [strength]))
        let open = makeRunBlock(seconds: nil)
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.previewDistance(for: [open]))
        let invalid = makeRunBlock(seconds: 600, pace: 0)
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.previewDistance(for: [invalid]))
    }

    func testIntervalRepeatsAndThreeStationaryRecoveriesKeepCorrectDistance() throws {
        let groupID = UUID()
        var main = makeRunBlock(seconds: 240, pace: 300)
        main.groupID = groupID
        main.groupKind = .intervals
        main.groupRounds = 4
        var rest = rest(seconds: 120)
        rest.groupID = groupID
        rest.groupKind = .intervals
        rest.groupRounds = 4
        let preview = try XCTUnwrap(
            ATHLTHPlannedWorkoutMetrics.previewDistance(for: [main, rest])
        )
        XCTAssertEqual(preview.kilometers, 3.2, accuracy: 0.0001)
        XCTAssertFalse(preview.usesAssumedPace)
    }



    func testKnownDistanceAndTimeNeedNoPaceAssumptionOrDisplayValue() throws {
        var prescribed = makeRunBlock(seconds: 900, meters: 2_500)
        // The athlete has supplied both facts, but has NOT selected tempo.
        XCTAssertNil(prescribed.targetPaceSecondsPerKilometer)
        let result = try XCTUnwrap(
            ATHLTHPlannedWorkoutMetrics.previewDistance(for: [prescribed])
        )
        XCTAssertEqual(result.kilometers, 2.5, accuracy: 0.0001)
        XCTAssertFalse(result.usesEstimatedDistance)
        XCTAssertFalse(result.usesAssumedPace)
        XCTAssertNil(
            ATHLTHPlannedWorkoutMetrics.commonPaceSecondsPerKilometer(
                for: [prescribed]
            )
        )
        XCTAssertEqual(
            ATHLTHWorkoutDurationEstimator.previewSeconds(for: [prescribed]),
            900
        )

        // An updated expected time affects time-based planning, not the known
        // distance nor the unset tempo target.
        prescribed.durationSeconds = 780
        let updated = try XCTUnwrap(
            ATHLTHPlannedWorkoutMetrics.previewDistance(for: [prescribed])
        )
        XCTAssertEqual(updated.kilometers, 2.5, accuracy: 0.0001)
        XCTAssertFalse(updated.usesAssumedPace)
        XCTAssertNil(
            ATHLTHPlannedWorkoutMetrics.commonPaceSecondsPerKilometer(
                for: [prescribed]
            )
        )
        XCTAssertEqual(
            ATHLTHWorkoutDurationEstimator.previewSeconds(for: [prescribed]),
            780
        )
    }

    func testAddingTimeImprovesDistancePreviewWithoutWritingAssumedPace() throws {
        var block = makeRunBlock(seconds: nil)
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.previewDistance(for: [block]))
        block.durationSeconds = 600
        let first = try XCTUnwrap(
            ATHLTHPlannedWorkoutMetrics.previewDistance(for: [block])
        )
        XCTAssertEqual(first.kilometers, 600 / 360.0, accuracy: 0.0001)
        XCTAssertTrue(first.usesAssumedPace)
        XCTAssertTrue(first.usesEstimatedDistance)
        XCTAssertNil(block.targetPaceSecondsPerKilometer)
        XCTAssertNil(
            ATHLTHPlannedWorkoutMetrics.commonPaceSecondsPerKilometer(
                for: [block]
            )
        )
        block.durationSeconds = 900
        let longer = try XCTUnwrap(
            ATHLTHPlannedWorkoutMetrics.previewDistance(for: [block])
        )
        XCTAssertEqual(longer.kilometers, 900 / 360.0, accuracy: 0.0001)
        XCTAssertNil(block.targetPaceSecondsPerKilometer)
    }

    func testExplicitMixedPacesCannotBecomeOneMisleadingWorkoutTempo() {
        let work = makeRunBlock(seconds: 240, pace: 300)
        let recovery = makeRunBlock(seconds: 240, pace: 450)
        XCTAssertNil(
            ATHLTHPlannedWorkoutMetrics.commonPaceSecondsPerKilometer(
                for: [work, recovery]
            )
        )
        XCTAssertTrue(
            ATHLTHPlannedWorkoutMetrics.hasVariablePace(
                for: [work, recovery]
            )
        )
    }


    func testLibraryDistanceLabelsDistinguishFixedEstimatedAndOpenEnded() {
        let run = makeRunBlock(meters: 5000)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.libraryDistanceLabel(category: "running", blocks: [run]), "5 km")
        let timed = makeRunBlock(seconds: 1800, pace: 360)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.libraryDistanceLabel(category: "running", blocks: [timed]), "~5 km")
        var walk = makeRunBlock(seconds: 3600)
        walk.cardioActivity = .walking
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.libraryDistanceLabel(category: "walking", blocks: [walk]), "~5 km")
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.libraryDistanceLabel(category: "running", blocks: [makeRunBlock()]), "– km")
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.libraryDistanceLabel(category: "strength", blocks: [run]))
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.libraryDistanceLabel(category: "walking", blocks: [], explicitKilometers: 4), "4 km")
    }


    func testOverviewCountsRunningWalkingAndStrengthWithoutCountingPausesOrSets() {
        let run = makeRunBlock(seconds: 600)
        var walk = makeRunBlock(seconds: 300)
        walk.cardioActivity = .walking
        var strength = makeRunBlock()
        strength.kind = .exercise
        strength.title = "Squat"
        strength.repetitions = 10
        strength.setCount = 3
        var activePause = walk
        activePause.activityTag = "active_recovery"
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.authoredMovementCount(
            for: [run, strength, strength, strength, rest(seconds: 30)]), 4)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.authoredMovementCount(
            for: [run, walk, strength, activePause, rest(seconds: 30)]), 3)
    }


    func testOverviewZoneCoversStrengthAndIntervalCountsAsOneExercise() {
        let group = UUID()
        var effort = makeRunBlock(seconds: 240)
        effort.targetHeartRateZone = 5
        effort.groupID = group
        effort.groupKind = .intervals
        var strength = makeRunBlock()
        strength.kind = .exercise
        strength.title = "Push-up"
        strength.repetitions = 10
        strength.setCount = 3
        let running = ATHLTHPlannedWorkoutMetrics.overviewHeartRateZone(for: [effort, effort])
        XCTAssertEqual(running?.range, 5...5)
        XCTAssertEqual(running?.isEstimated, false)
        let hybrid = ATHLTHPlannedWorkoutMetrics.overviewHeartRateZone(for: [strength, effort])
        XCTAssertEqual(hybrid?.range, 2...5)
        XCTAssertEqual(hybrid?.isEstimated, true)
        XCTAssertNil(ATHLTHPlannedWorkoutMetrics.overviewHeartRateZone(for: [strength]))
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.authoredMovementCount(
            for: [strength, effort, rest(seconds: 120), effort, effort, effort]), 2)
    }

    func testContentCardSeparatesEstimatedTimeFromAuthoredDuration() {
        let run = makeRunBlock(meters: 5_000, pace: 360)
        let metrics = ATHLTHWorkoutContentMetric.steps(run, routeDistance: nil, isRoute: false, zone: nil)
        XCTAssertTrue(metrics.contains { $0.id == "estimate" })
        XCTAssertFalse(metrics.contains { $0.id == "duration" })
        let open = ATHLTHWorkoutContentMetric.steps(makeRunBlock(), routeDistance: nil, isRoute: false, zone: nil)
        XCTAssertFalse(open.contains { $0.id == "estimate" })
        XCTAssertTrue(open.contains { $0.id == "open" })
    }

    func testRouteCardUsesFixedDistanceAndSuppressesLegacyDuration() {
        let metrics = ATHLTHWorkoutContentMetric.steps(
            makeRunBlock(seconds: 60, meters: 1_000, indoor: true),
            routeDistance: 4_364, isRoute: true, zone: nil)
        XCTAssertEqual(metrics.first { $0.id == "distance" }?.value,
                       ATHLTHPlannedRunStepEditor.readOnlyRouteDistance(4_364))
        XCTAssertFalse(metrics.contains { $0.id == "duration" || $0.id == "open" })
        XCTAssertTrue(metrics.contains { $0.id == "estimate" })
    }

    func testIndividualSetVolumeUsesEveryActualPlannedTarget() {
        var block = makeRunBlock()
        block.kind = .exercise
        block.repetitions = 10
        block.targetWeightKilograms = 10
        block.setCount = 2
        block.individualSetTargets = [
            ATHLTHStrengthSetTarget(repetitions: 8, weightKilograms: 15),
            ATHLTHStrengthSetTarget(repetitions: 6, weightKilograms: 20)
        ]
        XCTAssertEqual(ATHLTHWorkoutContentMetric.plannedVolume(block), 240)
        let metrics = ATHLTHWorkoutContentMetric.steps(block, routeDistance: nil, isRoute: false, zone: nil)
        XCTAssertFalse(metrics.contains { $0.id == "reps" || $0.id == "weight" })
        XCTAssertTrue(metrics.contains { $0.id == "volume" })
        block.individualSetTargets = [
            ATHLTHStrengthSetTarget(repetitions: 8, weightKilograms: 15),
            ATHLTHStrengthSetTarget(repetitions: 6, weightKilograms: nil)
        ]
        XCTAssertNil(ATHLTHWorkoutContentMetric.plannedVolume(block))
        block.groupID = UUID()
        XCTAssertNil(ATHLTHWorkoutContentMetric.plannedVolume(block))
    }


    func testCoachSharedVenueChoiceIsNotLockedToDefault() {
        typealias Metrics = ATHLTHPlannedWorkoutMetrics
        XCTAssertTrue(Metrics.coachPlaceAllowed(.gym, combined: false, shared: true, hasRoute: false, hasTreadmill: false))
        XCTAssertTrue(Metrics.coachPlaceAllowed(.home, combined: false, shared: true, hasRoute: false, hasTreadmill: false))
        XCTAssertTrue(Metrics.coachPlaceAllowed(.outdoors, combined: false, shared: true, hasRoute: false, hasTreadmill: false))
        XCTAssertEqual(Metrics.coachEnvironment(place: .gym, current: .outdoor), .indoor)
        XCTAssertEqual(Metrics.coachEnvironment(place: .home, current: .outdoor), .indoor)
        XCTAssertEqual(Metrics.coachEnvironment(place: .outdoors, current: .indoor), .outdoor)
        XCTAssertEqual(Metrics.coachEnvironment(place: .gym, current: .treadmill), .treadmill)
    }

    func testCoachSharedVenuePreservesRouteAndTreadmillConstraints() {
        typealias Metrics = ATHLTHPlannedWorkoutMetrics
        XCTAssertTrue(Metrics.coachPlaceAllowed(.outdoors, combined: false, shared: true, hasRoute: true, hasTreadmill: false))
        XCTAssertFalse(Metrics.coachPlaceAllowed(.gym, combined: false, shared: true, hasRoute: true, hasTreadmill: false))
        XCTAssertFalse(Metrics.coachPlaceAllowed(.home, combined: false, shared: true, hasRoute: true, hasTreadmill: false))
        XCTAssertTrue(Metrics.coachPlaceAllowed(.gym, combined: false, shared: true, hasRoute: false, hasTreadmill: true))
        XCTAssertFalse(Metrics.coachPlaceAllowed(.outdoors, combined: false, shared: true, hasRoute: false, hasTreadmill: true))
        XCTAssertFalse(Metrics.coachPlaceAllowed(.home, combined: true, shared: false, hasRoute: false, hasTreadmill: false))
    }

    func testCoachSupplementRejectsDuplicateExercisesAndKeepsOriginalTargets() {
        var original = makeRunBlock()
        original.kind = .exercise
        original.title = "Shoulder press"
        original.exerciseID = UUID()
        original.setCount = 4
        original.repetitions = 8
        original.targetWeightKilograms = 25
        var duplicate = original
        duplicate.editorDragID = UUID()
        var addition = makeRunBlock(seconds: 120)
        addition.kind = .exercise
        addition.title = "Lateral raise"
        addition.exerciseID = UUID()
        var cooldown = makeRunBlock(seconds: 180)
        cooldown.phase = .cooldown
        let selected = ATHLTHPlannedWorkoutMetrics.coachSupplement(existing: [original, cooldown],
            proposed: [duplicate, addition], phase: .main)
        XCTAssertEqual(selected.map(\.title), [addition.title])
        let revised = ATHLTHPlannedWorkoutMetrics.coachAppending(selected, to: [original, cooldown], phase: .main)
        XCTAssertTrue(ATHLTHPlannedWorkoutMetrics.coachPreservesOriginal([original, cooldown], in: revised))
        XCTAssertEqual(revised.first?.targetWeightKilograms, 25)
        XCTAssertEqual(revised.first?.setCount, 4)
        XCTAssertEqual(revised.last?.editorDragID, cooldown.editorDragID)
        XCTAssertEqual(revised.count, 3)
        var changed = revised
        changed[0].repetitions = 1
        XCTAssertFalse(ATHLTHPlannedWorkoutMetrics.coachPreservesOriginal([original, cooldown], in: changed))
    }

    func testCoachSupplementDoesNotSplitFormatOrChangeRoute() {
        var route = makeRunBlock(meters: 4_364, indoor: false)
        route.routeID = UUID()
        var already = makeRunBlock()
        already.kind = .exercise
        already.title = "Existing exercise"
        already.exerciseID = UUID()
        let group = UUID()
        var repeated = already
        repeated.groupID = group
        var newMember = makeRunBlock(seconds: 60)
        newMember.kind = .exercise
        newMember.title = "New exercise"
        newMember.groupID = group
        XCTAssertTrue(ATHLTHPlannedWorkoutMetrics.coachSupplement(existing: [already, route],
            proposed: [repeated, newMember], phase: .main).isEmpty)
        var warmup = makeRunBlock(seconds: 300)
        warmup.phase = .warmup
        let additions = ATHLTHPlannedWorkoutMetrics.coachSupplement(existing: [route], proposed: [warmup], phase: .warmup)
        let revised = ATHLTHPlannedWorkoutMetrics.coachAppending(additions, to: [route], phase: .warmup)
        XCTAssertTrue(ATHLTHPlannedWorkoutMetrics.coachPreservesOriginal([route], in: revised))
        XCTAssertEqual(revised.last?.routeID, route.routeID)
        XCTAssertEqual(revised.last?.distanceMeters, 4_364)
    }

    func testSharedMixedRouteRunningTreadmillAndIndoorStrengthKeepPerStepSettings() {
        var route = makeRunBlock(meters: 4_364, indoor: false)
        route.routeID = UUID()
        var strength = makeRunBlock(indoor: true)
        strength.kind = .exercise
        strength.title = "Squat"
        strength.repetitions = 10
        var treadmill = makeRunBlock(seconds: 300, indoor: true, incline: 3)
        treadmill.exerciseSlug = "athlth-native-incline-treadmill-running"
        let outdoor = makeRunBlock(seconds: 300, indoor: false)
        let recipe = [route, strength, treadmill, outdoor]
        for setting in [RunEnvironment.indoor, .outdoor] {
            let preserved = recipe.map { ATHLTHPlannedWorkoutMetrics.sharedEnvironmentBlock($0, environment: setting) }
            XCTAssertEqual(preserved[0].routeID, route.routeID)
            XCTAssertEqual(preserved[0].distanceMeters, 4_364)
            XCTAssertEqual(preserved.map(\.isIndoor), [false, true, true, false])
            XCTAssertEqual(preserved[2].treadmillInclinePercent, 3)
            XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.runningLocation(for: preserved, sharedEnvironment: setting), .mixed)
            XCTAssertFalse(ATHLTHPlannedWorkoutMetrics.sharedIndoorFlag(for: preserved, defaultIndoor: true))
        }
    }

    func testNewExercisesDefaultByActivityWithoutOverwritingExplicitVenue() {
        var strength = makeRunBlock()
        strength.kind = .exercise
        strength.title = "Squat"
        strength.repetitions = 10
        let run = makeRunBlock(seconds: 300)
        var treadmill = run
        treadmill.exerciseSlug = "treadmill-running"
        var route = run
        route.routeID = UUID()
        route.distanceMeters = 4_364
        route.isIndoor = true
        let pause = rest(seconds: 30)
        let defaults = [strength, run, treadmill, route, pause].map(ATHLTHPlannedWorkoutMetrics.newExerciseEnvironment)
        XCTAssertEqual(defaults[0].isIndoor, true)
        XCTAssertEqual(defaults[1].isIndoor, false)
        XCTAssertEqual(defaults[2].isIndoor, true)
        XCTAssertEqual(defaults[3].isIndoor, false)
        XCTAssertEqual(defaults[3].routeID, route.routeID)
        XCTAssertEqual(defaults[3].distanceMeters, 4_364)
        XCTAssertEqual(defaults[4], pause)
        strength.isIndoor = false
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.newExerciseEnvironment(strength), strength)
        var indoorRun = run
        indoorRun.isIndoor = true
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.newExerciseEnvironment(indoorRun), indoorRun)
    }

    func testCompactPlanRowUsesRealDistanceAndPrescribedIntensity() {
        var run = makeRunBlock(meters: 5000)
        run.targetHeartRateZone = 2
        let workout = ATHLTHPlanStructuredWorkoutBlueprint(
            title: "Run", kind: .running, durationMinutes: 30, routeID: nil, blocks: [run])
        let row = ATHLTHPlanWorkoutRowMetrics.text(for: workout)
        XCTAssertTrue(row.contains("30 min"))
        XCTAssertTrue(row.contains("5 km"))
        XCTAssertTrue(row.contains("Z2"))
    }

    func testCompactPlanRowNeverInventsDistanceOrIntensity() {
        let workout = ATHLTHPlanStructuredWorkoutBlueprint(
            title: "Run", kind: .running, durationMinutes: 30, routeID: nil,
            blocks: [makeRunBlock(seconds: 1800)])
        let row = ATHLTHPlanWorkoutRowMetrics.text(for: workout)
        XCTAssertTrue(row.contains("30 min"))
        XCTAssertFalse(row.contains("km"))
        XCTAssertFalse(row.contains("RPE"))
        XCTAssertFalse(row.contains("Z"))
    }

    func testCompactPlanRowShowsHybridAndAuthoredStrengthCount() {
        var strength = makeRunBlock()
        strength.kind = .exercise
        strength.title = "Squat"
        strength.repetitions = 10
        strength.setCount = 3
        let workout = ATHLTHPlanStructuredWorkoutBlueprint(
            title: "Hybrid", kind: .custom, durationMinutes: 45, routeID: nil,
            blocks: [makeRunBlock(meters: 3000), strength])
        let row = ATHLTHPlanWorkoutRowMetrics.text(for: workout)
        XCTAssertTrue(row.contains("Hybrid"))
        XCTAssertTrue(row.contains("3 km"))
        XCTAssertTrue(row.contains(ATHLTHLocalization.choose(english: "1 exercises", norwegian: "1 øvelser")))
    }

    func testWorkoutEnvironmentNeverReplacesAnIndividualChoice() {
        func step(_ kind: WorkoutTemplateBlockKind, indoor: Bool?) -> WorkoutTemplateBlock {
            var block = WorkoutTemplateBlock(
                sequence: 1, kind: kind, title: "Push-up",
                exerciseSlug: nil, distanceMeters: nil,
                repetitions: 10, durationSeconds: nil,
                targetWeightKilograms: nil, loadNote: nil,
                notes: nil, phase: .main
            )
            block.isIndoor = indoor
            return block
        }
        let chosen = step(.exercise, indoor: true)
        let other = step(.exercise, indoor: true)
        let result = ATHLTHPlannedWorkoutMetrics.applyingWorkoutEnvironment(
            .outdoor, to: [chosen, other], keeping: [chosen.editorDragID])
        XCTAssertEqual(result.map(\.isIndoor), [true, false])
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.workoutLocation(for: result, defaultIndoor: false), .mixed)
    }

    func testTrainTogetherResumeMarkerIsUsedOnceAndExpires() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "athlth.test.resume.\(UUID())"))
        let user = UUID(), partner = UUID(), now = Date()
        ATHLTHTrainTogetherResumeMarker.save(partnerID: partner, userID: user, now: now, defaults: defaults)
        XCTAssertNil(ATHLTHTrainTogetherResumeMarker.take(userID: UUID(), now: now, defaults: defaults))
        XCTAssertEqual(ATHLTHTrainTogetherResumeMarker.take(userID: user, now: now, defaults: defaults), partner)
        XCTAssertNil(ATHLTHTrainTogetherResumeMarker.take(userID: user, now: now, defaults: defaults))
        ATHLTHTrainTogetherResumeMarker.save(partnerID: partner, userID: user, now: now, defaults: defaults)
        XCTAssertNil(ATHLTHTrainTogetherResumeMarker.take(
            userID: user, now: now.addingTimeInterval(13 * 3_600), defaults: defaults))
    }
}
