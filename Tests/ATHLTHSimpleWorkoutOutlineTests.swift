import XCTest
@testable import ATHLTH

/// Simple/Advanced are two projections of the same real workout timeline.
/// Neither Plan Studio nor Quick Train may rewrite a recipe for presentation.
final class ATHLTHSimpleWorkoutOutlineTests: XCTestCase {
    private func block(
        _ title: String,
        kind: WorkoutTemplateBlockKind = .run,
        phase: WorkoutPhaseKind,
        index: Int,
        duration: TimeInterval = 60,
        pace: Double? = nil
    ) -> WorkoutTemplateBlock {
        WorkoutTemplateBlock(
            sequence: index, kind: kind, title: title,
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: duration, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: phase,
            targetPaceSecondsPerKilometer: pace
        )
    }

    func testCoachPreparationOnlyFoldsContiguousExactLibraryMatches() {
        let id = UUID()
        var warmup = WorkoutTemplateBlock(sequence: 1, kind: .exercise, title: "Press",
            exerciseSlug: nil, distanceMeters: nil, repetitions: 8, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .warmup)
        warmup.exerciseID = id
        warmup.setCount = 2
        var main = warmup
        main.phase = .main
        main.sequence = 2
        main.setCount = 3
        let exact = ATHLTHCoachPreparationProjection.byMainIndex([warmup, main])
        XCTAssertEqual(exact, [1: [0]])
        XCTAssertEqual(ATHLTHCoachPreparationProjection.inlineIndices(exact), [0])

        var other = warmup
        other.exerciseID = UUID()
        let earlier = ATHLTHCoachPreparationProjection.byMainIndex([warmup, other, main])
        XCTAssertEqual(earlier, [2: [0]])
        XCTAssertTrue(ATHLTHCoachPreparationProjection.inlineIndices(earlier).isEmpty)
        XCTAssertTrue(ATHLTHCoachPreparationProjection.byMainIndex([warmup, main, main]).isEmpty)
        XCTAssertTrue(ATHLTHCoachPreparationProjection.byMainIndex([main, warmup]).isEmpty)
        XCTAssertTrue(ATHLTHCoachPreparationProjection.byMainIndex([other, main]).isEmpty)
    }

    func testNativeStrengthParentKeepsSetsAndExternalPauseSeparate() {
        var exercise = WorkoutTemplateBlock(sequence: 1, kind: .exercise,
            title: "Bench press", exerciseSlug: nil, distanceMeters: nil,
            repetitions: 8, durationSeconds: nil, targetWeightKilograms: 40,
            loadNote: nil, notes: nil, phase: .main)
        exercise.setCount = 3
        exercise.restBetweenSetsSeconds = 90
        let pause = WorkoutTemplateBlock(sequence: 2, kind: .rest,
            title: "Pause", exerciseSlug: nil, distanceMeters: nil,
            repetitions: nil, durationSeconds: 60, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: .recovery)
        var second = exercise
        second.sequence = 3
        second.title = "Seated row"
        second.editorDragID = UUID()

        let items = ATHLTHBasicFormatProjection.items(for: [exercise, pause, second])
        XCTAssertEqual(items.map(\.id), [0, 1, 2])
        XCTAssertEqual(items.map(\.representedSteps), [1, 1, 1])
        XCTAssertFalse(items[0].title.contains("×"))
        XCTAssertTrue(items[0].detail.contains("3"))
        XCTAssertEqual(items[1].title, pause.title)
    }

    func testOneMinuteIntervalsCompactIntoSingleSimpleMainGroup() {
        var recipe = [
            block("Warm up", phase: .warmup, index: 1, duration: 600)
        ]
        for index in 1...12 {
            recipe.append(block(
                "1min VO2-maks", phase: .main,
                index: recipe.count + 1
            ))
            if index < 12 {
                recipe.append(block(
                    "Active recovery", kind: .rest,
                    phase: .recovery, index: recipe.count + 1
                ))
            }
        }
        recipe.append(block(
            "Cool down", phase: .cooldown,
            index: recipe.count + 1, duration: 480
        ))
        let untouched = recipe
        let stages = ATHLTHSimpleWorkoutOutline.stages(for: recipe)
        XCTAssertEqual(stages.count, 3)
        XCTAssertEqual(stages[1].phase, .main)
        XCTAssertEqual(stages[1].sourceStepCount, 23)
        XCTAssertEqual(stages[1].items.count, 1)
        XCTAssertEqual(stages[1].items[0].repetitions, 12)
        XCTAssertEqual(stages[1].items[0].representedSteps, 23)
        XCTAssertTrue(stages[1].items[0].title.contains("12 ×"))
        XCTAssertEqual(stages[1].plannedSeconds, 23 * 60)
        XCTAssertEqual(recipe, untouched)
    }

    func testQuickTrainBasicOverviewShowsFourByFourAsThreePartsAndExactTime() {
        var recipe = [block("Oppvarming", phase: .warmup, index: 1, duration: 600)]
        for index in 1...4 {
            recipe.append(block("Intervall", phase: .main, index: recipe.count + 1, duration: 240, pace: 257))
            if index < 4 {
                recipe.append(block("Pause", kind: .rest, phase: .recovery, index: recipe.count + 1, duration: 120))
            }
        }
        recipe.append(block("Nedjogging", phase: .cooldown, index: 9, duration: 600))
        let original = recipe
        let stages = ATHLTHSimpleWorkoutOutline.stages(for: recipe, workoutTitle: "4x4", maximumBPM: 190, includePace: true)
        XCTAssertEqual(stages.flatMap(\.items).count, 3)
        XCTAssertEqual(stages[1].items.first?.repetitions, 4)
        XCTAssertTrue(stages[1].items.first?.detail.contains("4 × 4 min") == true)
        XCTAssertTrue(stages[1].items.first?.detail.contains("4:17/km") == true)
        XCTAssertTrue(stages[1].items.first?.detail.contains("152–171") == true)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: recipe), 2520)
        XCTAssertEqual(original, recipe)
        for index in recipe.indices where recipe[index].kind == .run {
            recipe[index].isIndoor = true
            recipe[index].treadmillInclinePercent = 0
        }
        let treadmill = ATHLTHSimpleWorkoutOutline.stages(for: recipe, includePace: true)
        XCTAssertTrue(treadmill[1].items.first?.detail.contains("14.0 km/t") == true)
    }

    func testPersonalTargetsMustNotBeHiddenByGroupingDistinctRepeats() {
        let recipe = [
            block("VO2", phase: .main, index: 1, pace: 300),
            block("Recovery", kind: .rest, phase: .recovery, index: 2),
            block("VO2", phase: .main, index: 3, pace: 275),
            block("Recovery", kind: .rest, phase: .recovery, index: 4)
        ]
        let items = ATHLTHSimpleWorkoutOutline.stages(for: recipe)[0].items
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items.map(\.representedSteps), [2, 2])
    }

    func testOverviewVisualIdentityFollowsAuthoredRowsAndCacheTracksNewEditorIDs() {
        let first = block("First", phase: .main, index: 1, duration: 60)
        let second = block("Second", kind: .exercise, phase: .main, index: 2)
        let original = [first, second]
        let reordered = [second, first]
        let before = ATHLTHBasicFormatProjection.items(for: original)
        let after = ATHLTHBasicFormatProjection.items(for: reordered)
        XCTAssertEqual(before.map(\.stableID), [first.editorDragID, second.editorDragID])
        XCTAssertEqual(after.map(\.stableID), [second.editorDragID, first.editorDragID])
        XCTAssertEqual(after.map(\.id), [0, 1])
        var recreated = first
        recreated.editorDragID = UUID()
        XCTAssertEqual(first, recreated)
        XCTAssertNotEqual(ATHLTHBasicFormatProjection.CacheKey(blocks: [first]),
                          ATHLTHBasicFormatProjection.CacheKey(blocks: [recreated]))
    }

    func testGroupedProjectionRetainsFullPreviewWithoutRebuildingSummary() {
        let group = UUID()
        let members = ["First", "Second", "Third"].enumerated().map { index, name in
            var step = block(name, kind: .exercise, phase: .main, index: index + 1)
            step.groupID = group
            step.groupKind = .circuit
            step.groupRounds = 2
            return step
        }
        let items = ATHLTHBasicFormatProjection.items(for: members)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.previewLines, ["First", "Second", "Third"])
        XCTAssertEqual(items.first?.representedSteps, 3)
        XCTAssertEqual(items.first?.stableID, members.first?.editorDragID)
    }

    func testFlatBasicProjectionKeepsWarmupRunStrengthCircuitAndCooldownInOrder() {
        let warmup = block("Warmup run", phase: .warmup, index: 1, duration: 600)
        let squat = block("Squat", kind: .exercise, phase: .main, index: 2)
        let group = UUID()
        var circuit = (3...5).map { index -> WorkoutTemplateBlock in
            var station = block("Station \(index)", kind: .exercise, phase: .main, index: index)
            station.groupID = group
            station.groupKind = .circuit
            station.groupRounds = 3
            return station
        }
        var rest = block("Round rest", kind: .rest, phase: .recovery, index: 6, duration: 75)
        rest.groupID = group
        rest.groupKind = .circuit
        rest.groupRounds = 3
        circuit.append(rest)
        let cooldown = block("Cooldown run", phase: .cooldown, index: 7, duration: 180)
        let recipe = [warmup, squat] + circuit + [cooldown]
        let original = recipe
        let items = ATHLTHBasicRunningExerciseOutline.items(for: recipe)
        XCTAssertEqual(items.map(\.id), [0, 1, 2, 6])
        XCTAssertEqual(items.map(\.representedSteps), [1, 1, 4, 1])
        XCTAssertEqual(items[2].repetitions, 3)
        XCTAssertEqual(items[2].title, WorkoutBlockGroupKind.circuit.title)
        XCTAssertEqual(recipe, original)
        XCTAssertEqual(recipe.expandedForExecution().filter { $0.kind == .rest }.count, 2)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: circuit), 690)
        for kind in [WorkoutBlockGroupKind.circuit, .superset] {
            let oneRound = circuit.map { source -> WorkoutTemplateBlock in
                var member = source
                member.groupKind = kind
                member.groupRounds = 1
                return member
            }
            XCTAssertEqual(oneRound.expandedForExecution().filter { $0.kind == .rest }.count, 0)
            XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: oneRound), 180)
        }
        let removed = ATHLTHBasicWorkoutContentsPolicy.removing(from: recipe,
            startingAt: items[2].id, representedSteps: items[2].representedSteps)
        XCTAssertEqual(removed.map(\.resolvedPhase), [.warmup, .main, .cooldown])
        XCTAssertEqual(removed.map(\.title), [warmup.title, squat.title, cooldown.title])
    }

    func testCompactModeNeverChangesSourceOrderOrSequence() {
        let recipe = [
            block("Warm up", phase: .warmup, index: 1, duration: 300),
            block("Work", phase: .main, index: 2, duration: 120),
            block("Recovery", kind: .rest, phase: .recovery, index: 3),
            block("Cool down", phase: .cooldown, index: 4, duration: 300)
        ]
        let before = recipe.map(\.sequence)
        _ = ATHLTHSimpleWorkoutOutline.stages(for: recipe)
        XCTAssertEqual(recipe.map(\.sequence), before)
        XCTAssertEqual(recipe.count, 4)
    }
    func testBasicRemoveOneExerciseKeepsOtherExercisesAndOrder() {
        let a = block("Squat", kind: .exercise, phase: .main, index: 1)
        let b = block("Press", kind: .exercise, phase: .main, index: 2)
        let c = block("Deadlift", kind: .exercise, phase: .main, index: 3)
        let original = [a, b, c]
        let result = ATHLTHBasicWorkoutContentsPolicy.removing(
            from: original, startingAt: 1, representedSteps: 1
        )
        XCTAssertEqual(result.map(\.title), ["Squat", "Deadlift"])
        XCTAssertEqual(original.count, 3, "Basic must not mutate saved source")
    }

    func testBasicRemoveCompactIntervalRemovesWholeGroupSafely() {
        let group = UUID()
        var effort = block("4 minutes", phase: .main, index: 1)
        effort.groupID = group
        var rest = block(
            "2 minutes", kind: .rest, phase: .recovery, index: 2
        )
        rest.groupID = group
        let next = block("Cool down", phase: .cooldown, index: 3)
        let original = [effort, rest, next]
        let result = ATHLTHBasicWorkoutContentsPolicy.removing(
            from: original, startingAt: 0, representedSteps: 1
        )
        XCTAssertEqual(result.map(\.title), ["Cool down"],
            "Never keep half an imported interval or superset group")
        XCTAssertEqual(original.count, 3)
    }

    func testBasicRemoveRejectsInvalidIndicesWithoutDataLoss() {
        let original = [block("Run", phase: .main, index: 1)]
        XCTAssertEqual(
            ATHLTHBasicWorkoutContentsPolicy.removing(
                from: original, startingAt: -1, representedSteps: 1
            ),
            original
        )
        XCTAssertEqual(
            ATHLTHBasicWorkoutContentsPolicy.removing(
                from: original, startingAt: 0, representedSteps: 0
            ),
            original
        )
    }


    func testBasicFreeRunIsOneUntargetedOriginalBlock() {
        let free = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        XCTAssertTrue(ATHLTHBasicFreeRunPolicy.isFreeRunning([free]))
        XCTAssertEqual(free.kind, .run)
        XCTAssertNil(free.durationSeconds)
        XCTAssertNil(free.distanceMeters)
        XCTAssertNil(free.targetPaceSecondsPerKilometer)
        XCTAssertNil(ATHLTHWorkoutDurationEstimator.minutes(for: [free]),
                     "Do not fabricate a 30-minute training goal")
        let steps = PlannedWorkoutWatchBuilder.runningStepsFromEditedBlocks([free])
        XCTAssertEqual(steps.count, 1)
        XCTAssertEqual(steps.first?.measure, .open,
                       "Watch running must wait for the user's own finish")
    }

    func testBasicFreeRunCalendarEstimateDoesNotBecomeRunningTarget() {
        let free = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        let minutes = ATHLTHBasicFreeRunPolicy.scheduledMinutes(
            blocks: [free], requestedMinutes: nil, basicFreeRunning: true
        )
        XCTAssertEqual(minutes, 30)
        XCTAssertNil(free.durationSeconds)
        XCTAssertTrue(ATHLTHPlanStructuredWorkoutBlueprint(
            title: "Free run", kind: .running,
            durationMinutes: minutes ?? 30, routeID: nil, blocks: [free]
        ).isValid, "Free running must also save inside a structured training plan")
        XCTAssertEqual(ATHLTHBasicFreeRunPolicy.scheduledMinutes(
            blocks: [free], requestedMinutes: nil, basicFreeRunning: false
        ), nil)
    }

    func testBasicFreeRunMustNotMisidentifyTargetedOrMultiStepRuns() {
        let free = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        var targeted = free
        targeted.durationSeconds = 1_200
        XCTAssertFalse(ATHLTHBasicFreeRunPolicy.isFreeRunning([targeted]))
        var distance = free
        distance.distanceMeters = 5_000
        XCTAssertFalse(ATHLTHBasicFreeRunPolicy.isFreeRunning([distance]))
        var paced = free
        paced.targetPaceSecondsPerKilometer = 300
        XCTAssertFalse(ATHLTHBasicFreeRunPolicy.isFreeRunning([paced]))
        XCTAssertFalse(ATHLTHBasicFreeRunPolicy.isFreeRunning([free, free]))
        XCTAssertFalse(ATHLTHBasicFreeRunPolicy.isFreeRunning([]))
        XCTAssertNil(ATHLTHBasicFreeRunPolicy.scheduledMinutes(
            blocks: [targeted], requestedMinutes: nil, basicFreeRunning: true
        ))
    }


    func testBasicRouteUsesSameFreeRunInsteadOfAppendingSecondRun() {
        let original = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        let id = UUID()
        let attached = ATHLTHBasicWorkoutRoutePolicy.attachingToOpenRun(
            routeID: id, distanceMeters: 5300,
            in: [original]
        )
        XCTAssertEqual(attached?.count, 1)
        XCTAssertEqual(attached?.first?.routeID, id)
        XCTAssertNil(attached?.first?.distanceMeters,
                     "A route must not convert free running into a distance target")
        XCTAssertEqual(attached?.first?.title, original.title)
        XCTAssertEqual(attached?.first?.editorDragID, original.editorDragID)
        XCTAssertNil(ATHLTHBasicWorkoutRoutePolicy.attachingToOpenRun(
            routeID: id, distanceMeters: .nan,
            in: [original]
        ))
    }

    func testRemovingRouteNeverDeletesWorkoutStepsOrTargets() {
        let routeID = UUID()
        var routedRun = block("Run", phase: .main, index: 1)
        routedRun.routeID = routeID
        routedRun.distanceMeters = 5000
        let strength = block(
            "Squats", kind: .exercise, phase: .main, index: 2
        )
        let before = [routedRun, strength]
        let after = ATHLTHBasicWorkoutRoutePolicy.clearingRoute(
            routeID, in: before
        )
        XCTAssertEqual(after.count, 2)
        XCTAssertNil(after[0].routeID)
        XCTAssertEqual(after[0].distanceMeters, 5000)
        XCTAssertEqual(after[1], strength)
        XCTAssertEqual(before[0].routeID, routeID,
                       "Never mutate original recipe while previewing")
    }

    func testRemovingExerciseDoesNotUnselectUnrelatedGlobalRoute() {
        let selectedID = UUID()
        let exercise = block(
            "Squats", kind: .exercise, phase: .main, index: 1
        )
        let after = ATHLTHBasicWorkoutContentsPolicy.removing(
            from: [exercise], startingAt: 0, representedSteps: 1
        )
        XCTAssertFalse(ATHLTHBasicWorkoutRoutePolicy.shouldClearSelectedRoute(
            routeID: selectedID, before: [exercise], after: after
        ))
        var routed = block("Run", phase: .main, index: 1)
        routed.routeID = selectedID
        XCTAssertTrue(ATHLTHBasicWorkoutRoutePolicy.shouldClearSelectedRoute(
            routeID: selectedID, before: [routed], after: []
        ))
    }

    func testBasicRestoresSingleStructuredRunningStepAsStructured() {
        var oneInterval = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        oneInterval.title = "4-minute interval"
        oneInterval.durationSeconds = 240
        XCTAssertEqual(
            ATHLTHBasicFreeRunPolicy.initialMode(
                blocks: [oneInterval], routeID: nil
            ).rawValue,
            RunQuickStartMode.structured.rawValue
        )
        XCTAssertEqual(
            ATHLTHBasicFreeRunPolicy.initialMode(
                blocks: [ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()],
                routeID: nil
            ).rawValue,
            RunQuickStartMode.free.rawValue
        )
        XCTAssertEqual(
            ATHLTHBasicFreeRunPolicy.initialMode(
                blocks: [], routeID: UUID()
            ).rawValue,
            RunQuickStartMode.route.rawValue
        )
    }

    func testBasicNeverSilentlyReplacesCustomOpenEndedRunningExercise() {
        let free = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        var named = free
        named.title = "My long slow run"
        XCTAssertFalse(ATHLTHBasicFreeRunPolicy.isFreeRunning([named]))
        var routed = free
        routed.routeID = UUID()
        XCTAssertTrue(ATHLTHBasicFreeRunPolicy.isFreeRunning([routed]),
                      "Navigation alone cannot make Free Run a target workout")
        var annotated = free
        annotated.notes = "Stay at easy effort and check form"
        XCTAssertFalse(ATHLTHBasicFreeRunPolicy.isFreeRunning([annotated]))
        var strength = free
        strength.kind = .exercise
        XCTAssertFalse(ATHLTHBasicFreeRunPolicy.isFreeRunning([strength]))
    }

    func testBasicSavedStrengthModesCannotEnterRunningComposer() {
        var strength = block(
            "Superset press", kind: .exercise,
            phase: .main, index: 1
        )
        strength.groupID = UUID()
        strength.groupKind = .superset
        XCTAssertFalse(ATHLTHStrengthModeAvailability.canImport(
            [strength], initialActivity: .running, containsStrength: false
        ))
        XCTAssertTrue(ATHLTHStrengthModeAvailability.canImport(
            [strength], initialActivity: .strength, containsStrength: false
        ))
    }

    func testBasicImportDeniesOtherSportsEvenWithoutStrengthGroups() {
        let run = block("Run", kind: .run, phase: .main, index: 1)
        let squat = block("Squat", kind: .exercise, phase: .main, index: 2)
        let rest = block("Rest", kind: .rest, phase: .recovery, index: 3)
        XCTAssertTrue(ATHLTHBasicWorkoutImportPolicy.accepts(
            blocks: [run, rest], initialActivity: .running
        ))
        XCTAssertTrue(ATHLTHBasicWorkoutImportPolicy.accepts(
            blocks: [squat, rest], initialActivity: .strength
        ))
        XCTAssertFalse(ATHLTHBasicWorkoutImportPolicy.accepts(
            blocks: [squat], initialActivity: .running
        ), "A plain strength exercise must not silently become a run")
        XCTAssertFalse(ATHLTHBasicWorkoutImportPolicy.accepts(
            blocks: [run, squat], initialActivity: .strength
        ), "Hybrid recipes belong in Advanced, not a one-tap Basic session")
    }

    func testRemovingRouteFromFreeRunLeavesOpenBlockUntargeted() {
        let original = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        let id = UUID()
        let routed = ATHLTHBasicWorkoutRoutePolicy.attachingToOpenRun(
            routeID: id, distanceMeters: 3500, in: [original]
        )!
        let cleared = ATHLTHBasicWorkoutRoutePolicy.clearingRoute(
            id, in: routed
        )
        XCTAssertEqual(cleared.count, 1)
        XCTAssertEqual(cleared[0].editorDragID, original.editorDragID)
        XCTAssertTrue(ATHLTHBasicFreeRunPolicy.isFreeRunning(cleared),
                      "Free run should still be Free run after removing navigation")
        XCTAssertNil(cleared[0].durationSeconds)
        XCTAssertNil(cleared[0].distanceMeters)
    }

    func testBasicRoutedFreeRunSurvivesSaveAndReopenWithoutTarget() {
        let id = UUID()
        let free = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        let routed = ATHLTHBasicWorkoutRoutePolicy.attachingToOpenRun(
            routeID: id, distanceMeters: 7_500, in: [free]
        )!
        XCTAssertTrue(ATHLTHBasicFreeRunPolicy.isFreeRunning(routed))
        XCTAssertEqual(
            ATHLTHBasicFreeRunPolicy.initialMode(blocks: routed, routeID: id),
            .free
        )
        XCTAssertEqual(ATHLTHBasicFreeRunPolicy.scheduledMinutes(
            blocks: routed, requestedMinutes: nil, basicFreeRunning: true
        ), 30, "A calendar estimate is allowed only outside the open run step")
        let steps = PlannedWorkoutWatchBuilder.runningStepsFromEditedBlocks(
            routed
        )
        XCTAssertEqual(steps.count, 1)
        XCTAssertEqual(steps.first?.measure, .open)
        XCTAssertNil(steps.first?.distanceMeters)
        XCTAssertNil(steps.first?.durationSeconds)
    }

    func testBasicOneTapActivitiesKeepTheirOriginalSport() {
        let expected: [(ATHLTHPlannedWorkoutType, ATHLTHWorkoutSportMode, Int)] = [
            (.walking, .walking, 30),
            (.cycling, .cycling, 30),
            (.mobility, .yoga, 15)
        ]
        for (type, expectedSport, minutes) in expected {
            let created = ATHLTHBasicWorkoutQuickStepPolicy.makeStep(
                for: type
            )
            XCTAssertNotNil(created)
            guard let created else { continue }
            XCTAssertEqual(ATHLTHWorkoutSportMode.forBlock(created),
                           expectedSport)
            XCTAssertEqual(created.durationSeconds, Double(minutes * 60))
            XCTAssertEqual(created.resolvedPhase, .main)
            XCTAssertNil(created.exerciseID,
                         "Quick activity cannot invent a library exercise ID")
            XCTAssertNil(created.groupID)
        }
        XCTAssertNil(ATHLTHBasicWorkoutQuickStepPolicy.makeStep(for: .running))
        XCTAssertNil(ATHLTHBasicWorkoutQuickStepPolicy.makeStep(for: .strength))
    }

    func testRestoredBasicModeUsesActualRecipeNotOldDraftLabel() {
        let open = ATHLTHBasicFreeRunPolicy.makeOpenRunningBlock()
        var timed = open
        timed.durationSeconds = 600
        XCTAssertEqual(
            ATHLTHBasicFreeRunPolicy.restoredMode(
                blocks: [timed], routeID: nil, previouslySelected: .free
            ).rawValue,
            RunQuickStartMode.structured.rawValue
        )
        XCTAssertEqual(
            ATHLTHBasicFreeRunPolicy.restoredMode(
                blocks: [open], routeID: UUID(),
                previouslySelected: .route
            ).rawValue,
            RunQuickStartMode.free.rawValue
        )
        XCTAssertEqual(
            ATHLTHBasicFreeRunPolicy.restoredMode(
                blocks: [], routeID: nil, previouslySelected: .structured
            ).rawValue,
            RunQuickStartMode.structured.rawValue
        )
    }

    func testBasicFourByFourRemainsOneCardAfterDifferentPersonalPaces() {
        var recipe: [WorkoutTemplateBlock] = []
        let groupID = UUID()
        for index in 1...4 {
            var effort = block(
                "Drag \(index)", phase: .main, index: recipe.count + 1,
                duration: 240, pace: Double(325 - index * 5)
            )
            effort.groupID = groupID
            effort.groupKind = .intervals
            recipe.append(effort)
            if index < 4 {
                var recovery = block(
                    "Pause \(index)", kind: .rest,
                    phase: .recovery, index: recipe.count + 1,
                    duration: 120
                )
                recovery.groupID = groupID
                recovery.groupKind = .intervals
                recipe.append(recovery)
            }
        }
        recipe.append(block(
            "Cool down", phase: .cooldown, index: recipe.count + 1,
            duration: 600
        ))
        let before = recipe
        let items = ATHLTHBasicRunningExerciseOutline.items(for: recipe)
        XCTAssertEqual(items.count, 2, "One 4x4 card plus the separate cooldown")
        XCTAssertEqual(items[0].id, 0)
        XCTAssertEqual(items[0].representedSteps, 7)
        XCTAssertEqual(items[0].repetitions, 4)
        XCTAssertTrue(items[0].title.contains("4"))
        XCTAssertEqual(items[1].id, 7)
        XCTAssertEqual(recipe, before, "Basic presentation must never rewrite targets")

        let remaining = ATHLTHBasicWorkoutContentsPolicy.removing(
            from: recipe, startingAt: items[0].id,
            representedSteps: items[0].representedSteps
        )
        XCTAssertEqual(remaining.count, 1)
        XCTAssertEqual(remaining.first?.title, "Cool down")
    }

    @MainActor
    func testCollapsedFormatPreviewOffersCompletePrefixesWithAccurateHiddenCounts() {
        let candidates = ATHLTHBasicFormatNames.previewCandidates(["A", "B", "", "C", "D", "E", "F"])
        XCTAssertEqual(candidates.map(\.remaining), [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(candidates[0].text, "A · B · C · D · E · F")
        XCTAssertEqual(candidates[3].text, "A · B · C")
        XCTAssertEqual(candidates[5].text, "A")
        let pair = ATHLTHBasicFormatNames.preview(["Drag", "Pause"])
        XCTAssertEqual(pair.text, "Drag · Pause")
        XCTAssertEqual(pair.remaining, 0)
        XCTAssertTrue(ATHLTHBasicFormatNames.previewCandidates([]).isEmpty)
        XCTAssertEqual(ATHLTHBasicFormatNames.preview([]).remaining, 0)
    }

    func testOverviewKeepsFinalIntervalEffortInSameFormatCard() {
        let group = UUID()
        var recipe: [WorkoutTemplateBlock] = []
        for i in 0..<12 {
            var effort = block("Effort", phase: .main, index: recipe.count + 1, duration: 60)
            effort.groupID = group
            effort.groupKind = .intervals
            effort.groupRounds = 1
            recipe.append(effort)
            if i < 11 {
                var pause = block("Pause", kind: .rest, phase: .recovery, index: recipe.count + 1, duration: 60)
                pause.groupID = group
                pause.groupKind = .intervals
                pause.groupRounds = 1
                recipe.append(pause)
            }
        }
        let original = recipe
        let items = ATHLTHBasicFormatProjection.items(for: recipe)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.representedSteps, 23)
        XCTAssertTrue(items.first?.title.contains("12") == true)
        let summary = ATHLTHBasicFormatProjection.Summary(kind: .intervals, members: recipe)
        XCTAssertEqual(summary.lines.count, 2)
        XCTAssertEqual(recipe, original)
    }

    func testBasicFourByFourCardRetainsActiveRecoveriesForDrillDown() {
        let group = UUID()
        var timeline: [WorkoutTemplateBlock] = []
        for ordinal in 1...4 {
            var work = block(
                "Intervall \(ordinal)", phase: .main,
                index: timeline.count + 1, duration: 240, pace: 240
            )
            work.groupID = group
            work.groupKind = .intervals
            work.groupRounds = 1
            timeline.append(work)
            if ordinal < 4 {
                var rest = block(
                    "Aktiv pause \(ordinal)", phase: .recovery,
                    index: timeline.count + 1, duration: 120, pace: 600
                )
                rest.groupID = group
                rest.groupKind = .intervals
                rest.groupRounds = 1
                rest.activityTag = "active_recovery"
                rest.cardioActivity = .running
                rest.targetHeartRateZone = 1
                timeline.append(rest)
            }
        }
        let before = timeline
        let items = ATHLTHBasicRunningExerciseOutline.items(for: timeline)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.representedSteps, 7)
        XCTAssertEqual(items.first?.repetitions, 4)
        XCTAssertEqual(timeline, before)
        XCTAssertEqual(timeline.filter(\.isActiveRecovery).count, 3)
        let selection = Set(
            timeline.dropFirst(items[0].id)
                .prefix(items[0].representedSteps).map(\.editorDragID)
        )
        XCTAssertEqual(selection.count, 7)
        XCTAssertEqual(timeline.filter {
            selection.contains($0.editorDragID)
        }.count, 7)
    }

}
