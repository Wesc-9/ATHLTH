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
