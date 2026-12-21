import XCTest
@testable import ATHLTH

final class ATHLTHStudioPhaseRenderRowsTests: XCTestCase {
    private func block(
        _ title: String,
        kind: WorkoutTemplateBlockKind = .exercise,
        group: UUID? = nil,
        groupKind: WorkoutBlockGroupKind? = nil
    ) -> WorkoutTemplateBlock {
        var result = WorkoutTemplateBlock(
            sequence: 1,
            kind: kind,
            title: title,
            exerciseSlug: kind == .exercise ? title : nil,
            distanceMeters: nil,
            repetitions: kind == .exercise ? 8 : nil,
            durationSeconds: kind == .rest ? 90 : 45,
            targetWeightKilograms: nil,
            loadNote: nil,
            notes: nil,
            phase: kind == .rest ? .recovery : .main
        )
        result.groupID = group
        result.groupKind = groupKind
        result.groupRounds = groupKind == .intervals ? 1 : 3
        return result
    }

    func testFourByFourGuidanceDescribesEffortAndActiveRecovery() {
        let recipe = ATHLTHRunningExercisePreset.fourByFour.blocks(in: .main)
        guard let effort = recipe.first(where: { !$0.isRestOrActiveRecovery }),
              let pause = recipe.first(where: \.isActiveRecovery) else {
            return XCTFail("Expected work and active recovery")
        }
        let effortText = ATHLTHWorkoutStepGuidance.detail(for: effort, in: recipe).instructions
        let pauseText = ATHLTHWorkoutStepGuidance.detail(for: pause, in: recipe).instructions
        XCTAssertTrue(effortText.contains("85–95"))
        XCTAssertTrue(pauseText.contains("60–70"))
        var walk = pause
        walk.cardioActivity = .walking
        let walkText = ATHLTHWorkoutStepGuidance.detail(for: walk, in: recipe).instructions
        XCTAssertTrue(walkText.hasPrefix(ATHLTHLocalization.choose(english: "Walk gently", norwegian: "Gå rolig")))
        XCTAssertEqual(pause.cardioActivity, .walking)
    }

    func testFiveKilometerEffortsCollapseWithoutAddingFinalRecovery() throws {
        let id = UUID()
        var effort = block("1 km", kind: .run, group: id, groupKind: .intervals)
        effort.durationSeconds = nil
        effort.distanceMeters = 1_000
        var rest = block("Pause", kind: .rest, group: id, groupKind: .intervals)
        rest.durationSeconds = 120
        let recipe = (0..<5).flatMap { index -> [WorkoutTemplateBlock] in
            index == 4 ? [effort] : [effort, rest]
        }
        let index = ATHLTHStudioPhaseRenderRows.GroupIndex(recipe)
        let summary = try XCTUnwrap(index.intervalSummary(id))
        let compact = try XCTUnwrap(index.compactInterval(id))
        XCTAssertEqual(summary.rounds, 5)
        XCTAssertEqual(summary.recoveryCount, 4)
        XCTAssertFalse(summary.hasFinalRecovery)
        XCTAssertEqual(compact.title, "5 × 1 km")
        XCTAssertEqual(compact.effort, "5 × 1 km")
        XCTAssertEqual(compact.recovery, "4 × 2 min")
        XCTAssertEqual(ATHLTHStudioPhaseRenderRows.make(from: recipe).count, 1)
        XCTAssertEqual(recipe.count, 9)
    }

    func testIndexedIntervalSummaryPreservesContiguityAndPositions() {
        let id = UUID()
        let effort = block("Effort", kind: .run, group: id, groupKind: .intervals)
        let rest = block("Rest", kind: .rest, group: id, groupKind: .intervals)
        let source = [block("Strength"), effort, rest, effort]
        let index = ATHLTHStudioPhaseRenderRows.GroupIndex(source)
        XCTAssertEqual(index.members[id]?.map(\.offset), [1, 2, 3])
        XCTAssertEqual(index.intervalSummary(id),
                       ATHLTHIntervalRecipeEditing.summary(for: id, in: source))
        let separated = [effort, block("Strength"), rest, effort]
        XCTAssertNil(ATHLTHStudioPhaseRenderRows.GroupIndex(separated).intervalSummary(id))
        XCTAssertNil(ATHLTHIntervalRecipeEditing.summary(for: id, in: separated))
    }

    func testFlowAnnotationsUseRoundsEffortsOrTimeWithoutChangingRecipe() {
        typealias Annotation = ATHLTHStudioPhaseRenderRows.FlowAnnotation
        XCTAssertEqual(Annotation.strength(kind: .circuit, rounds: 2, clockSeconds: nil), "2×")
        XCTAssertEqual(Annotation.strength(kind: .superset, rounds: 3, clockSeconds: nil), "3×")
        XCTAssertEqual(Annotation.strength(kind: .emom, rounds: 10, clockSeconds: 60), "10×")
        XCTAssertEqual(Annotation.strength(kind: .amrap, rounds: 1, clockSeconds: 480), "8 min")
        XCTAssertNil(Annotation.strength(kind: .dropSet, rounds: 3, clockSeconds: nil))
        XCTAssertNil(Annotation.strength(kind: .amrap, rounds: 1, clockSeconds: .infinity))
        XCTAssertEqual(Annotation.interval(efforts: 12), "12×")
        XCTAssertNil(Annotation.interval(efforts: 0))
    }

    func testIndexedStrengthFormatsReuseExplanationAndOriginalPositions() {
        for kind: WorkoutBlockGroupKind in [.circuit, .superset, .emom, .amrap, .dropSet] {
            let id = UUID()
            let members = [
                block("Squat", group: id, groupKind: kind),
                block("Lunge", group: id, groupKind: kind),
                block("Rest", kind: .rest, group: id, groupKind: kind)
            ]
            let source = [block("Other")] + members
            let index = ATHLTHStudioPhaseRenderRows.GroupIndex(source)
            XCTAssertEqual(index.members[id]?.map(\.offset), [1, 2, 3])
            XCTAssertEqual(index.members[id]?.map(\.element.editorDragID), members.map(\.editorDragID))
            XCTAssertEqual(index.strengthExplanation(id),
                           ATHLTHStudioPhaseRenderRows.GroupExplanation.strength(kind: kind, members: members))
        }
    }

    func testBatchPhaseClassificationMatchesSingleRowPolicy() {
        let intervalID = UUID()
        var warmup = block("Warmup", kind: .run)
        warmup.phase = .warmup
        var effort = block("Effort", kind: .run, group: intervalID, groupKind: .intervals)
        effort.phase = .main
        let rest = block("Recovery", kind: .rest, group: intervalID, groupKind: .intervals)
        var cool = block("Cooldown", kind: .run)
        cool.phase = .cooldown
        let source = [warmup, block("Independent pause", kind: .rest),
                      effort, rest, effort, block("Strength"), cool]
        for visible: Set<WorkoutPhaseKind> in [[.warmup, .main, .cooldown], [.warmup, .main, .cooldown, .recovery], []] {
            let expected = source.indices.map {
                ATHLTHWorkoutPhaseDeletionPolicy.presentedPhase(at: $0, in: source, visiblePhases: visible)
            }
            XCTAssertEqual(ATHLTHWorkoutPhaseDeletionPolicy.presentedPhases(for: source, visiblePhases: visible), expected)
        }
    }

    func testSharedPhaseIndexPreservesRowsOrderAndIdentity() {
        let group = UUID()
        var warmup = block("Warmup", kind: .run)
        warmup.phase = .warmup
        let effort = block("Effort", kind: .run, group: group, groupKind: .intervals)
        var rest = block("Rest", kind: .rest, group: group, groupKind: .intervals)
        rest = ATHLTHActiveRecovery.convert(rest, active: true)
        var next = effort
        next.editorDragID = UUID()
        let source = [warmup, effort, rest, next]
        let visible: Set<WorkoutPhaseKind> = [.warmup, .main, .cooldown]
        let key = ATHLTHStudioPhaseRenderRows.PhaseIndexKey(blocks: source, visiblePhases: visible)
        let index = ATHLTHStudioPhaseRenderRows.PhaseIndex(key: key)
        XCTAssertEqual(index.phases, [.warmup, .main, .cooldown])
        XCTAssertEqual(index.rows[.main]?.map(\.editorDragID), [effort, rest, next].map(\.editorDragID))
        XCTAssertEqual(index.phaseByID[rest.editorDragID], .main)
        let projectionKey = ATHLTHStudioPhaseRenderRows.ProjectionKey(
            blocks: source, visiblePhases: visible, phase: .main, expanded: true, walking: false)
        let projection = ATHLTHStudioPhaseRenderRows.projection(for: projectionKey, phaseIndex: index)
        XCTAssertEqual(projection.displayRows.count, 1)
        XCTAssertEqual(projection.groups.intervalSummary(group)?.rounds, 2)
        XCTAssertNil(projection.groups.compactInterval(group))
        var replacement = source
        replacement[1].editorDragID = UUID()
        XCTAssertNotEqual(key, ATHLTHStudioPhaseRenderRows.PhaseIndexKey(blocks: replacement, visiblePhases: visible))
        XCTAssertNotEqual(key, ATHLTHStudioPhaseRenderRows.PhaseIndexKey(blocks: source, visiblePhases: [.main]))
    }

    func testExecutionStepCountMatchesMaterializedSteps() {
        let group = UUID()
        var effort = block("Effort", kind: .run, group: group, groupKind: .intervals)
        effort.groupRounds = 60
        var pause = block("Rest", kind: .rest, group: group, groupKind: .intervals)
        pause.groupRounds = 60
        var strength = block("Squat")
        strength.setCount = 3
        strength.restBetweenSetsSeconds = 60
        let recipe = [effort, pause, strength]
        XCTAssertEqual(recipe.executionStepCount, 124)
        XCTAssertEqual(recipe.executionStepCount, recipe.expandedForExecution().count)
        XCTAssertFalse(recipe.exceedsExecutionLimit)
        let oversized = (0..<9).flatMap { _ -> [WorkoutTemplateBlock] in
            var a = effort
            var b = pause
            a.groupID = UUID()
            b.groupID = a.groupID
            return [a, b]
        }
        XCTAssertEqual(oversized.executionStepCount, 1_001)
        XCTAssertTrue(oversized.exceedsExecutionLimit)
    }

    func testThirtyFiveStepWorkoutRendersInSourceOrder() {
        let original = (0..<35).map { index in
            block("Exercise \(index)", kind: index.isMultiple(of: 3) ? .rest : .exercise)
        }
        let rows = ATHLTHStudioPhaseRenderRows.make(from: original)
        XCTAssertEqual(rows.count, 35)
        XCTAssertEqual(rows.map(\.id), original.map(\.editorDragID))
        XCTAssertEqual(rows.map(\.position), Array(0..<35))
        XCTAssertTrue(rows.allSatisfy { $0.kind == .step })
    }

    func testStrengthAndIntervalGroupsCreateOneDisplayCardEach() {
        let strengthID = UUID()
        let intervalID = UUID()
        let strength = [
            block("Squat", group: strengthID, groupKind: .superset),
            block("Lunge", group: strengthID, groupKind: .superset),
            block("Calf Raise", group: strengthID, groupKind: .superset)
        ]
        let intervals = [
            block("Run 1", kind: .run, group: intervalID, groupKind: .intervals),
            block("Recovery 1", kind: .rest, group: intervalID, groupKind: .intervals),
            block("Run 2", kind: .run, group: intervalID, groupKind: .intervals),
            block("Recovery 2", kind: .rest, group: intervalID, groupKind: .intervals)
        ]
        let tail = [block("Other"), block("Rest", kind: .rest)]
        let all = strength + intervals + tail
        let rows = ATHLTHStudioPhaseRenderRows.make(from: all)

        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(rows.map(\.position), [0, 3, 7, 8])
        XCTAssertEqual(rows[0].kind, .strengthGroup(strengthID))
        XCTAssertEqual(rows[1].kind, .intervalGroup(intervalID))
        XCTAssertEqual(rows[2].kind, .step)
        XCTAssertEqual(rows[3].kind, .step)
        XCTAssertEqual(all.count, 9, "The executable source must not be altered")
    }

    func testStandaloneSetEditorPreservesSingleSourceBlock() {
        var exercise = block("Back Extension")
        exercise.setCount = 3
        exercise.restBetweenSetsSeconds = 90
        let rows = ATHLTHStudioPhaseRenderRows.make(
            from: [exercise, block("Pause", kind: .rest)]
        )
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].kind, .strengthSets)
        XCTAssertEqual(rows[1].kind, .step)
        XCTAssertEqual(rows[0].block.setCount, 3)
    }

    func testPhaseProjectionInvalidatesOnTargetAndIdentityChanges() {
        var source = block("Plank")
        source.setCount = 3
        source.repetitions = nil
        let original = ATHLTHStudioPhaseRenderRows.ProjectionKey(
            blocks: [source], visiblePhases: [.main], phase: .main,
            expanded: true, walking: false
        )
        let rendered = ATHLTHStudioPhaseRenderRows.projection(for: original)
        XCTAssertEqual(rendered.displayRows.map(\.id), [source.editorDragID])
        XCTAssertEqual(rendered.displayRows.first?.kind, .strengthSets)
        var replacement = source
        replacement.editorDragID = UUID()
        XCTAssertEqual(source, replacement)
        let newIdentity = ATHLTHStudioPhaseRenderRows.ProjectionKey(
            blocks: [replacement], visiblePhases: [.main], phase: .main,
            expanded: true, walking: false
        )
        XCTAssertNotEqual(original, newIdentity)
        XCTAssertEqual(ATHLTHStudioPhaseRenderRows.projection(for: newIdentity).displayRows.map(\.id),
                       [replacement.editorDragID])
        source.durationSeconds = 60
        let edited = ATHLTHStudioPhaseRenderRows.ProjectionKey(
            blocks: [source], visiblePhases: [.main], phase: .main,
            expanded: true, walking: false
        )
        XCTAssertNotEqual(original, edited)
        let collapsed = ATHLTHStudioPhaseRenderRows.ProjectionKey(
            blocks: [source], visiblePhases: [.main], phase: .main,
            expanded: false, walking: false
        )
        XCTAssertTrue(ATHLTHStudioPhaseRenderRows.projection(for: collapsed).displayRows.isEmpty)
        XCTAssertEqual(ATHLTHStudioPhaseRenderRows.projection(for: collapsed).rows.count, 1)
    }

    func testIntervalExplanationTracksFinalRecovery() throws {
        let id = UUID()
        let effort = block("Effort", kind: .run, group: id, groupKind: .intervals)
        let rest = block("Rest", kind: .rest, group: id, groupKind: .intervals)
        let without = try XCTUnwrap(ATHLTHIntervalRecipeEditing.summary(
            for: id, in: [effort, rest, effort, rest, effort, rest, effort]
        ))
        let with = try XCTUnwrap(ATHLTHIntervalRecipeEditing.summary(
            for: id, in: [effort, rest, effort, rest, effort, rest, effort, rest]
        ))
        let first = ATHLTHStudioPhaseRenderRows.GroupExplanation.interval(without)
        let second = ATHLTHStudioPhaseRenderRows.GroupExplanation.interval(with)
        XCTAssertTrue(first.contains("4"))
        XCTAssertTrue(second.contains("4"))
        XCTAssertTrue(first.contains(ATHLTHLocalization.choose(
            english: "without a final recovery", norwegian: "uten avsluttende pause"
        )))
        XCTAssertTrue(second.contains(ATHLTHLocalization.choose(
            english: "including the last", norwegian: "også det siste"
        )))
        XCTAssertNotEqual(first, second)
        for explanation in [first, second] {
            XCTAssertTrue(explanation.contains("(1)"))
            XCTAssertTrue(explanation.contains("(2)"))
            XCTAssertFalse(explanation.contains("A1"))
            XCTAssertFalse(explanation.contains("A2"))
        }
    }

    func testStrengthExplanationUsesRoundsAndExplicitRest() {
        let id = UUID()
        var a = block("Bench", group: id, groupKind: .superset)
        var b = block("Row", group: id, groupKind: .superset)
        var rest = block("Pause", kind: .rest, group: id, groupKind: .superset)
        a.groupRounds = 4
        b.groupRounds = 4
        rest.groupRounds = 4
        rest.durationSeconds = 75
        let summary = ATHLTHStudioPhaseRenderRows.GroupExplanation.strength(
            kind: .superset, members: [a, b, rest]
        )
        XCTAssertTrue(summary.contains("75"))
        XCTAssertTrue(summary.contains("4"))
        let noRest = ATHLTHStudioPhaseRenderRows.GroupExplanation.strength(
            kind: .superset, members: [a, b]
        )
        XCTAssertFalse(noRest.contains("75"))
        a.groupRounds = 2
        let changed = ATHLTHStudioPhaseRenderRows.GroupExplanation.strength(
            kind: .superset, members: [a, b, rest]
        )
        XCTAssertNotEqual(summary, changed)
    }

    func testTimedStrengthExplanationUsesConfiguredClock() {
        var station = block("Squat", group: UUID(), groupKind: .emom)
        station.groupClockSeconds = 90
        station.groupRounds = 8
        let emom = ATHLTHStudioPhaseRenderRows.GroupExplanation.strength(
            kind: .emom, members: [station]
        )
        XCTAssertTrue(emom.contains("90"))
        XCTAssertTrue(emom.contains("8"))
        station.groupClockSeconds = 900
        let amrap = ATHLTHStudioPhaseRenderRows.GroupExplanation.strength(
            kind: .amrap, members: [station]
        )
        XCTAssertTrue(amrap.contains("15 min"))
    }

    func testCompactFourByFourRecognizesTwoMinuteRecoveriesAndKeepsAllSteps() throws {
        let id = UUID()
        var efforts = (0..<4).map { _ in
            block("Effort", kind: .run, group: id, groupKind: .intervals)
        }
        for i in efforts.indices { efforts[i].durationSeconds = 240 }
        var rests = (0..<3).map { _ in
            block("Rest", kind: .rest, group: id, groupKind: .intervals)
        }
        for i in rests.indices { rests[i].durationSeconds = 120 }
        let source = [efforts[0], rests[0], efforts[1], rests[1], efforts[2], rests[2], efforts[3]]
        let summary = try XCTUnwrap(ATHLTHIntervalRecipeEditing.summary(for: id, in: source))
        let compact = ATHLTHStudioPhaseRenderRows.CompactInterval(summary: summary, members: source)
        XCTAssertEqual(compact.title, "4 × 4")
        XCTAssertEqual(compact.effort, "4 × 4 min")
        XCTAssertEqual(compact.recovery, "3 × 2 min")
        XCTAssertEqual(source.count, 7)
        XCTAssertEqual(ATHLTHStudioPhaseRenderRows.make(from: source).count, 1)

        var changed = source
        changed[2].durationSeconds = 300
        let changedSummary = try XCTUnwrap(ATHLTHIntervalRecipeEditing.summary(for: id, in: changed))
        let varied = ATHLTHStudioPhaseRenderRows.CompactInterval(summary: changedSummary, members: changed)
        XCTAssertNotEqual(varied.title, "4 × 4")
        XCTAssertTrue(varied.effort.contains(ATHLTHLocalization.choose(english: "Varied", norwegian: "Varierer")))
        XCTAssertEqual(changed.map(\.editorDragID), source.map(\.editorDragID))
    }

    func testCompactProjectionCachesLongIntervalAndPreservesOriginalOrder() throws {
        let id = UUID()
        var recipe: [WorkoutTemplateBlock] = []
        for round in 0..<20 {
            var effort = block("Drag", kind: .run, group: id, groupKind: .intervals)
            effort.durationSeconds = 30
            recipe.append(effort)
            if round < 19 {
                var rest = block("Pause", kind: .rest, group: id, groupKind: .intervals)
                rest.durationSeconds = 30
                rest = ATHLTHActiveRecovery.convert(rest, active: true)
                recipe.append(rest)
            }
        }
        let index = ATHLTHStudioPhaseRenderRows.GroupIndex(recipe)
        let compact = try XCTUnwrap(index.compactInterval(id))
        XCTAssertEqual(compact.title, "30/30")
        XCTAssertEqual(compact.effort, "20 × " + ATHLTHLocalization.choose(english: "30 sec", norwegian: "30 sek"))
        XCTAssertEqual(compact.recoveryTitle, ATHLTHLocalization.choose(english: "Active recovery", norwegian: "Aktiv pause"))
        XCTAssertEqual(index.members[id]?.map { $0.element.editorDragID }, recipe.map(\.editorDragID))
        XCTAssertEqual(ATHLTHStudioPhaseRenderRows.make(from: recipe).count, 1)
        XCTAssertEqual(index.intervalSummary(id)?.recoveryCount, 19)
        var mixed = recipe
        mixed[1] = ATHLTHActiveRecovery.convert(mixed[1], active: false)
        XCTAssertEqual(ATHLTHStudioPhaseRenderRows.GroupIndex(mixed).compactInterval(id)?.recoveryTitle,
                       ATHLTHLocalization.choose(english: "Mixed recovery", norwegian: "Variert pause"))
    }

    func testCompactTargetsReflectOnlyConfiguredValuesAndOverrides() throws {
        let id = UUID()
        var effort = block("Effort", kind: .run, group: id, groupKind: .intervals)
        effort.durationSeconds = 240
        effort.targetHeartRateZone = 4
        effort.targetPaceSecondsPerKilometer = 285
        effort.treadmillInclinePercent = 2
        effort.isIndoor = true
        var rest = block("Rest", kind: .rest, group: id, groupKind: .intervals)
        rest.durationSeconds = 120
        rest = ATHLTHActiveRecovery.convert(rest, active: true)
        let original = [effort, rest, effort]
        let summary = try XCTUnwrap(ATHLTHIntervalRecipeEditing.summary(for: id, in: original))
        let compact = ATHLTHStudioPhaseRenderRows.CompactInterval(summary: summary, members: original)
        XCTAssertEqual(compact.effortTargets.zone, .value("Z4"))
        XCTAssertEqual(compact.effortTargets.pace, .value(285))
        XCTAssertEqual(compact.effortTargets.incline, .value(2))
        XCTAssertEqual(compact.effortTargets.rpe, .unset)
        XCTAssertTrue(compact.effortTargets.treadmill)
        XCTAssertEqual(compact.recoveryTargets.pace, .unset)
        XCTAssertEqual(compact.recoveryTargets.activeRecoveryActivity, .value(.walking))

        var changed = original
        changed[2].targetPaceSecondsPerKilometer = 260
        changed[2].targetHeartRateZone = nil
        changed[2].treadmillInclinePercent = 1
        let varied = ATHLTHStudioPhaseRenderRows.CompactInterval(summary: summary, members: changed)
        XCTAssertEqual(varied.effortTargets.zone, .varied)
        XCTAssertEqual(varied.effortTargets.pace, .varied)
        XCTAssertEqual(varied.effortTargets.incline, .varied)
        XCTAssertEqual(changed.map(\.editorDragID), original.map(\.editorDragID))
    }

    func testCompactTargetsDoNotShowStaleGradeForFlatTreadmill() throws {
        let id = UUID()
        var effort = block("Treadmill running", kind: .run, group: id, groupKind: .intervals)
        effort.exerciseSlug = ATHLTHIntervalCardioExercise.treadmillRun.slug
        effort.isIndoor = true
        effort.treadmillInclinePercent = 3
        let source = [effort]
        let summary = try XCTUnwrap(ATHLTHIntervalRecipeEditing.summary(for: id, in: source))
        let compact = ATHLTHStudioPhaseRenderRows.CompactInterval(summary: summary, members: source)
        XCTAssertEqual(compact.effortTargets.incline, .unset)
        XCTAssertTrue(compact.effortTargets.treadmill)
    }

    func testCompactTargetsOmitMissingValuesAndPassiveRecovery() throws {
        let id = UUID()
        let effort = block("Effort", kind: .run, group: id, groupKind: .intervals)
        let rest = block("Rest", kind: .rest, group: id, groupKind: .intervals)
        let source = [effort, rest, effort]
        let summary = try XCTUnwrap(ATHLTHIntervalRecipeEditing.summary(for: id, in: source))
        let compact = ATHLTHStudioPhaseRenderRows.CompactInterval(summary: summary, members: source)
        XCTAssertEqual(compact.effortTargets.zone, .unset)
        XCTAssertEqual(compact.effortTargets.pace, .unset)
        XCTAssertEqual(compact.effortTargets.incline, .unset)
        XCTAssertEqual(compact.recoveryTargets.activeRecoveryActivity, .unset)
        XCTAssertFalse(compact.recoveryTargets.treadmill)
    }

    func testIncompleteIntervalKeepsAllIndividuallyEditableSteps() {
        let group = UUID()
        let steps = [
            block("Run 1", kind: .run, group: group, groupKind: .intervals),
            block("Run 2", kind: .run, group: group, groupKind: .intervals)
        ]
        let rows = ATHLTHStudioPhaseRenderRows.make(from: steps)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.map(\.kind), [.step, .step])
    }
}
