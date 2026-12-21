import XCTest
@testable import ATHLTH

final class ATHLTHRunningLibraryExerciseAdapterTests: XCTestCase {
    private func libraryStep(_ title: String) -> WorkoutTemplateBlock {
        WorkoutTemplateBlock(
            sequence: 1, kind: .exercise, title: title,
            exerciseSlug: "running", distanceMeters: nil, repetitions: 10,
            durationSeconds: nil, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: .warmup
        )
    }

    func testRunningLibraryExerciseUsesExistingRunStep() {
        var original = libraryStep("Running")
        original.exerciseID = UUID()
        let converted = ATHLTHRunningLibraryExerciseAdapter.adapt(original)
        XCTAssertEqual(converted.kind, .run)
        XCTAssertEqual(converted.cardioActivity, .running)
        XCTAssertNil(converted.durationSeconds)
        XCTAssertNil(converted.setCount)
        XCTAssertNil(converted.repetitions)
        XCTAssertEqual(converted.exerciseID, original.exerciseID)
        XCTAssertEqual(converted.editorDragID, original.editorDragID)
    }
    func testTreadmillAndRunningAliasesAreClassifiedCorrectly() {
        for name in ["Treadmill", "Treadmill running", "Løping på tredemølle"] {
            let converted = ATHLTHRunningLibraryExerciseAdapter.adapt(libraryStep(name))
            XCTAssertEqual(converted.kind, .run)
            XCTAssertEqual(converted.cardioActivity, .running)
            XCTAssertEqual(converted.isIndoor, true)
            XCTAssertEqual(converted.treadmillInclinePercent, 0)
            XCTAssertNil(converted.targetPaceSecondsPerKilometer)
            XCTAssertNil(converted.repetitions)
        }

        for name in ["Running", "Løping", "Jogging", "Jogg"] {
            let converted = ATHLTHRunningLibraryExerciseAdapter.adapt(libraryStep(name))
            XCTAssertEqual(converted.kind, .run)
            XCTAssertEqual(converted.cardioActivity, .running)
            XCTAssertNil(converted.treadmillInclinePercent)
            XCTAssertNotEqual(converted.isIndoor, true)
        }
    }

    func testWalkingTreadmillUsesLibraryIdentityAndIndoorDefault() {
        for title in ["Treadmill walking", "Gå på mølle", "Gåing på tredemølle"] {
            var original = libraryStep(title)
            original.exerciseID = UUID()
            let converted = ATHLTHRunningLibraryExerciseAdapter.adapt(original)
            XCTAssertEqual(converted.kind, .run)
            XCTAssertEqual(converted.cardioActivity, .walking)
            XCTAssertEqual(converted.exerciseID, original.exerciseID)
            XCTAssertEqual(converted.isIndoor, true)
            XCTAssertEqual(converted.treadmillInclinePercent, 0)
            XCTAssertNil(converted.durationSeconds)
            original.isIndoor = false
            XCTAssertEqual(ATHLTHRunningLibraryExerciseAdapter.adapt(original).isIndoor, true)
        }
    }

    func testInclineTreadmillRemainsDistinctFromFlatAndOutdoorCardio() {
        for (title, walking) in [("Incline treadmill running", false), ("Gå på tredemølle med stigning", true)] {
            let block = ATHLTHRunningLibraryExerciseAdapter.adapt(libraryStep(title))
            XCTAssertEqual(block.kind, .run)
            XCTAssertEqual(block.cardioActivity, walking ? .walking : .running)
            XCTAssertEqual(block.isIndoor, true)
            XCTAssertTrue(ATHLTHRunningLibraryExerciseAdapter.supportsIncline(block))
        }
        XCTAssertFalse(ATHLTHRunningLibraryExerciseAdapter.supportsIncline(libraryStep("Running")))
        XCTAssertFalse(ATHLTHRunningLibraryExerciseAdapter.supportsIncline(libraryStep("Treadmill running")))
        XCTAssertFalse(ATHLTHRunningLibraryExerciseAdapter.supportsIncline(libraryStep("Treadmill walking")))
    }

    func testTreadmillCannotBeMovedOutdoorsAndOverviewDetectsMixedEnvironment() {
        var treadmill = ATHLTHRunningLibraryExerciseAdapter.adapt(libraryStep("Treadmill running"))
        treadmill.treadmillInclinePercent = 5
        let outdoor = ATHLTHPlannedRunStepEditor.applyingIndoor(false, to: ATHLTHRunningLibraryExerciseAdapter.adapt(libraryStep("Running")))
        let result = ATHLTHPlannedRunStepEditor.applyingIndoor(false, to: treadmill)
        XCTAssertEqual(result.isIndoor, true)
        XCTAssertEqual(result.treadmillInclinePercent, 0)
        XCTAssertEqual(ATHLTHPlannedWorkoutMetrics.workoutLocation(for: [result, outdoor], defaultIndoor: false), .mixed)
    }

    func testProgressivePresetContainsIncreasingActualPaceTargets() {
        let steps = ATHLTHRunningExercisePreset.progressive.blocks(in: .main)
        XCTAssertEqual(steps.count, 3)
        XCTAssertEqual(steps.map(\.durationSeconds), [300, 300, 300])
        XCTAssertEqual(
            steps.compactMap(\.targetPaceSecondsPerKilometer),
            [420, 390, 360]
        )
        XCTAssertTrue(steps.allSatisfy { $0.kind == .run && $0.resolvedPhase == .main })
    }

    func testFartlekHasDifferentEffortLengthsAndRecoveries() {
        let steps = ATHLTHRunningExercisePreset.fartlek.blocks(in: .main)
        XCTAssertEqual(steps.count, 10)
        XCTAssertEqual(steps.enumerated().filter { $0.offset.isMultiple(of: 2) }
            .compactMap { $0.element.durationSeconds }, [60, 120, 180, 120, 60])
        XCTAssertEqual(steps.filter { $0.activityTag == "active_recovery" }.count, 5)
        XCTAssertEqual(steps.filter { $0.activityTag == "active_recovery" }
            .map(\.targetHeartRateZone), [2, 2, 2, 2, 2])
    }

    func testLongRecoveryAndPerformanceRunPresetsAreRealRunningSteps() {
        let long = ATHLTHRunningExercisePreset.longRun.blocks(in: .main)
        XCTAssertEqual(long.count, 1)
        XCTAssertEqual(long.first?.durationSeconds, 4_500)
        XCTAssertEqual(long.first?.targetHeartRateZone, 2)

        let recovery = ATHLTHRunningExercisePreset.recoveryRun.blocks(in: .cooldown)
        XCTAssertEqual(recovery.first?.targetHeartRateZone, 1)
        XCTAssertEqual(recovery.first?.durationSeconds, 1_500)

        let cooper = ATHLTHRunningExercisePreset.cooperTest.blocks(in: .main)
        XCTAssertEqual(cooper.first?.durationSeconds, 720)

        for (preset, meters) in [
            (ATHLTHRunningExercisePreset.oneKilometerTest, 1_000.0),
            (.fiveKilometerTest, 5_000.0),
            (.tenKilometerTest, 10_000.0)
        ] {
            let steps = preset.blocks(in: .main)
            XCTAssertEqual(steps.count, 1)
            XCTAssertEqual(steps.first?.kind, .run)
            XCTAssertEqual(steps.first?.distanceMeters, meters)
            XCTAssertNil(steps.first?.durationSeconds)
        }
    }

    @MainActor
    func testIntervalSelectorMapsToSixLibraryExercises() {
        XCTAssertEqual(ATHLTHIntervalCardioExercise(walking: true, treadmill: false), .walk)
        XCTAssertEqual(ATHLTHIntervalCardioExercise(walking: true, treadmill: true), .treadmillWalk)
        XCTAssertEqual(ATHLTHIntervalCardioExercise(walking: false, treadmill: false), .run)
        XCTAssertEqual(ATHLTHIntervalCardioExercise(walking: false, treadmill: true), .treadmillRun)
        XCTAssertEqual(ATHLTHIntervalCardioExercise(walking: false, treadmill: true, inclined: true), .inclineRun)
        XCTAssertEqual(ATHLTHIntervalCardioExercise(walking: true, treadmill: true, inclined: true), .inclineWalk)
        var source = libraryStep("Active recovery")
        source.kind = .run
        source.activityTag = "active_recovery"
        source.cardioActivity = .walking
        source.durationSeconds = 60
        source.targetHeartRateZone = 1
        for choice in ATHLTHIntervalCardioExercise.allCases {
            let selected = choice.applying(to: source, entries: [])
            XCTAssertEqual(ATHLTHIntervalCardioExercise(block: selected), choice)
            XCTAssertEqual(selected.exerciseSlug, choice.slug)
            XCTAssertEqual(selected.editorDragID, source.editorDragID)
            XCTAssertEqual(selected.durationSeconds, 60)
            XCTAssertEqual(selected.targetHeartRateZone, 1)
            XCTAssertTrue(selected.isActiveRecovery)
            XCTAssertEqual(selected.isIndoor, choice.treadmill)
            XCTAssertEqual(ATHLTHRunningLibraryExerciseAdapter.supportsIncline(selected), choice.inclined)
            XCTAssertEqual(selected.treadmillInclinePercent, choice.treadmill ? (choice.inclined ? 0.5 : 0) : nil)
        }
    }

    func testIntervalReferencePreservesRoleTargetsAndIdentity() {
        for choice in ATHLTHIntervalCardioExercise.allCases {
            var original = libraryStep(choice.title)
            original.kind = .run
            original.groupID = UUID()
            original.groupKind = .intervals
            original.activityTag = "active_recovery"
            original.cardioActivity = choice.walking ? .walking : .running
            original.treadmillInclinePercent = choice.treadmill ? (choice.inclined ? 3 : 0) : nil
            original.exerciseSlug = nil
            original.targetHeartRateZone = 1
            original.durationSeconds = 60
            let linked = ATHLTHIntervalCardioExercise.addingMissingReference(original)
            XCTAssertEqual(linked.exerciseSlug, choice.slug)
            XCTAssertEqual(ATHLTHIntervalCardioExercise(block: linked), choice)
            XCTAssertEqual(linked.editorDragID, original.editorDragID)
            XCTAssertEqual(linked.groupID, original.groupID)
            XCTAssertTrue(linked.isActiveRecovery)
            XCTAssertEqual(linked.durationSeconds, 60)
            XCTAssertEqual(linked.targetHeartRateZone, 1)
            var expected = original
            expected.exerciseSlug = choice.slug
            XCTAssertEqual(linked, expected)
        }
    }

    func testCanonicalCardioNormalizationPreservesExplicitGaitAndTargets() {
        for choice in ATHLTHIntervalCardioExercise.allCases {
            // Deliberately stale display title; authored gait is authoritative.
            var source = libraryStep(choice.walking ? "Run" : "Walk")
            source.kind = .run
            source.phase = .recovery
            source.activityTag = "active_recovery"
            source.cardioActivity = choice.walking ? .walking : .running
            source.treadmillInclinePercent = choice.treadmill ? (choice.inclined ? 3 : 0) : nil
            source.isIndoor = choice.treadmill
            source.durationSeconds = 90
            source.targetHeartRateZone = 2
            source.groupID = UUID()
            source.groupKind = .intervals
            let normalized = ATHLTHCardioRecipePolicy.normalize(source)
            var expected = source
            expected.exerciseSlug = choice.slug
            XCTAssertEqual(normalized, expected)
            XCTAssertEqual(ATHLTHCardioRecipePolicy.normalize(normalized), normalized)
        }
    }

    func testCanonicalCardioNormalizationPreservesBoundAndCustomReferences() {
        var source = libraryStep("Run")
        source.kind = .run
        source.phase = .recovery
        source.activityTag = "active_recovery"
        source.cardioActivity = .walking
        source.durationSeconds = 90
        source.targetHeartRateZone = 2
        source.exerciseID = UUID()
        XCTAssertEqual(ATHLTHCardioRecipePolicy.normalize(source), source)

        source.exerciseID = nil
        source.exerciseSlug = "custom-cardio"
        XCTAssertEqual(ATHLTHCardioRecipePolicy.normalize(source), source)

        source.exerciseSlug = nil
        var expected = source
        expected.exerciseSlug = "walking"
        XCTAssertEqual(ATHLTHCardioRecipePolicy.normalize(source), expected)
    }

    func testPassiveRecoveryDoesNotAcquireAnExerciseOrInventTime() {
        var source = libraryStep("Recovery")
        source.kind = .rest
        source.phase = .recovery
        source.durationSeconds = nil
        source.repetitions = nil
        source.exerciseSlug = nil
        source.cardioActivity = .running
        var expected = source
        expected.cardioActivity = nil
        XCTAssertEqual(ATHLTHCardioRecipePolicy.normalize(source), expected)
    }

    func testNeverConvertsStrengthOrGroupedExercises() {
        XCTAssertEqual(ATHLTHRunningLibraryExerciseAdapter.adapt(
            libraryStep("Squat")).kind, .exercise)
        var grouped = libraryStep("Running")
        grouped.groupID = UUID()
        XCTAssertEqual(ATHLTHRunningLibraryExerciseAdapter.adapt(
            grouped).kind, .exercise)
    }
}
