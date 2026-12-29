import CoreGraphics
import XCTest
@testable import ATHLTH

final class ATHLTHStudioBlockReorderTests: XCTestCase {
    private func step(
        _ title: String, phase: WorkoutPhaseKind = .warmup,
        groupID: UUID? = nil
    ) -> WorkoutTemplateBlock {
        var block = WorkoutTemplateBlock(
            sequence: 1, kind: .run, title: title,
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: 60, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: phase
        )
        block.groupID = groupID
        if groupID != nil { block.groupKind = .intervals; block.groupRounds = 4 }
        return block
    }

    func testMoveDownAndBackUpChangesRealExecutionOrder() {
        let a = step("A"), b = step("B"), c = step("C")
        let down = ATHLTHStudioBlockReorder.moving(
            a.editorDragID, to: .warmup, over: b.editorDragID,
            in: [a, b, c]
        )
        XCTAssertEqual(down.map(\.title), ["B", "A", "C"])
        XCTAssertEqual(down.map(\.sequence), [1, 2, 3])
        let up = ATHLTHStudioBlockReorder.moving(
            a.editorDragID, to: .warmup, over: b.editorDragID, in: down
        )
        XCTAssertEqual(up.map(\.title), ["A", "B", "C"])
    }

    func testIntervalsMoveAsGroupWithoutSplitting() {
        let groupID = UUID()
        let a = step("A")
        let effort = step("Effort", groupID: groupID)
        let rest = step("Rest", groupID: groupID)
        let b = step("B")
        let result = ATHLTHStudioBlockReorder.moving(
            rest.editorDragID, to: .warmup, over: b.editorDragID,
            in: [a, effort, rest, b]
        )
        XCTAssertEqual(result.map(\.title), ["A", "B", "Effort", "Rest"])
        XCTAssertEqual(result[2].groupID, groupID)
        XCTAssertEqual(result[3].groupID, groupID)
        XCTAssertEqual(result.map(\.sequence), [1, 2, 3, 4])
    }

    func testMoveToAnotherPhasePreservesDataAndIDs() {
        var run = step("Running", phase: .warmup)
        run.targetHeartRateZone = 3
        let main = step("Main", phase: .main)
        let result = ATHLTHStudioBlockReorder.moving(
            run.editorDragID, to: .main, over: nil, in: [run, main]
        )
        XCTAssertEqual(result.map(\.title), ["Main", "Running"])
        XCTAssertEqual(result[1].resolvedPhase, .main)
        XCTAssertEqual(result[1].editorDragID, run.editorDragID)
        XCTAssertEqual(result[1].targetHeartRateZone, 3)
    }

    func testActivePauseMovesFromRecoveryIntoMainWithoutLosingTargets() {
        let run = step("Running", phase: .main)
        var rest = step("Rest", phase: .recovery)
        rest.kind = .rest
        let active = ATHLTHActiveRecovery.convert(rest, active: true)
        let moved = ATHLTHStudioBlockReorder.moving(
            active.editorDragID, to: .main, over: nil, in: [run, active]
        )
        XCTAssertEqual(moved.map(\.editorDragID), [run.editorDragID, active.editorDragID])
        XCTAssertTrue(moved[1].isActiveRecovery)
        XCTAssertEqual(moved[1].resolvedPhase, .main)
        XCTAssertEqual(moved[1].durationSeconds, active.durationSeconds)
        XCTAssertEqual(moved[1].targetHeartRateZone, active.targetHeartRateZone)
        XCTAssertEqual(ATHLTHWorkoutPhaseDeletionPolicy.orderedVisiblePhases(
            for: moved, visiblePhases: [.main, .recovery]), [.main])
        let back = ATHLTHStudioBlockReorder.moving(
            active.editorDragID, to: .recovery, over: nil, in: moved
        )
        XCTAssertEqual(back[1].resolvedPhase, .recovery)
    }

    func testDroppedOnOwnGroupDoesNotSplitIt() {
        let id = UUID()
        let a = step("A", groupID: id), b = step("B", groupID: id)
        let source = [a, b]
        XCTAssertEqual(
            ATHLTHStudioBlockReorder.moving(
                a.editorDragID, to: .warmup, over: b.editorDragID, in: source
            ).map(\.title),
            ["A", "B"]
        )
    }

    func testSuggestedNameUsesDurationButDoesNotStoreText() {
        let run = step("Running")
        let name = ATHLTHWorkoutNameSuggestion.suggested(
            activity: .running, blocks: [run], durationMinutes: 20,
            routeTitle: nil
        )
        XCTAssertTrue(name.contains("20 min"))
        XCTAssertEqual(ATHLTHWorkoutNameSuggestion.displayStepTitle(run),
                       ATHLTHLocalization.choose(english: "Run", norwegian: "Løping"))
        let cooldown = step("Nedjogging", phase: .cooldown)
        XCTAssertEqual(ATHLTHWorkoutNameSuggestion.displayStepTitle(cooldown),
                       ATHLTHLocalization.choose(english: "Run", norwegian: "Løping"))
        XCTAssertEqual(run.title, "Running")
        XCTAssertEqual(cooldown.title, "Nedjogging")
        XCTAssertEqual(ATHLTHWorkoutNameSuggestion.displayStepTitle(step("Running", phase: .main)),
                       ATHLTHLocalization.choose(english: "Running", norwegian: "Løping"))
    }
    func testFreeStrengthCanMoveFromWarmupToMainWithoutGainingSets() {
        let free = ATHLTHFreeStrengthRecipePolicy.make(phase: .warmup)
        let warmup = step("Warmup", phase: .warmup)
        let main = step("Main", phase: .main)
        let moved = ATHLTHStudioBlockReorder.moving(
            free.editorDragID, to: .main, over: nil, in: [warmup, free, main]
        )
        XCTAssertEqual(moved.map(\.title), [
            "Warmup", "Main",
            ATHLTHLocalization.choose(
                english: "Free strength training", norwegian: "Fri styrketrening"
            )
        ])
        let relocated = moved.last!
        XCTAssertEqual(relocated.resolvedPhase, .main)
        XCTAssertEqual(relocated.editorDragID, free.editorDragID)
        XCTAssertEqual(relocated.durationSeconds, 2_700)
        XCTAssertEqual(relocated.setCount, 1)
        XCTAssertNil(relocated.repetitions)
    }

    func testGroupedStrengthExerciseRelocatesAsOneGroup() {
        let group = UUID()
        var a = step("Squat", phase: .warmup, groupID: group)
        var b = step("Lunge", phase: .warmup, groupID: group)
        a.groupKind = .superset
        b.groupKind = .superset
        let main = step("Main", phase: .main)
        let reordered = ATHLTHStudioBlockReorder.moving(
            b.editorDragID, to: .main, over: nil,
            in: [a, b, main]
        )
        XCTAssertEqual(reordered.map(\.title), ["Main", "Squat", "Lunge"])
        XCTAssertTrue(reordered.suffix(2).allSatisfy {
            $0.resolvedPhase == .main && $0.groupID == group
        })
        XCTAssertEqual(reordered.map(\.sequence), [1, 2, 3])
    }


    func testNativeDropAlwaysInsertsBeforeTargetInsteadOfSwappingDirection() {
        let a = step("A"), b = step("B"), c = step("C")
        let result = ATHLTHStudioBlockReorder.moving(
            a.editorDragID, to: .warmup, over: c.editorDragID,
            in: [a, b, c], insertBeforeTarget: true
        )
        XCTAssertEqual(result.map(\.editorDragID), [b.editorDragID, a.editorDragID, c.editorDragID])
        XCTAssertEqual(result.map(\.sequence), [1, 2, 3])
    }

    func testNativeDropBeforeGroupDoesNotSplitIntervalMembers() {
        let group = UUID()
        let a = step("Effort", phase: .main, groupID: group)
        let b = step("Recovery", phase: .main, groupID: group)
        var copied = step("Library exercise", phase: .main)
        copied.exerciseID = UUID()
        copied.targetWeightKilograms = 40
        let result = ATHLTHStudioBlockReorder.moving(
            copied.editorDragID, to: .main, over: b.editorDragID,
            in: [a, b, copied], insertBeforeTarget: true
        )
        XCTAssertEqual(result.map(\.editorDragID), [copied.editorDragID, a.editorDragID, b.editorDragID])
        XCTAssertEqual(result.first?.exerciseID, copied.exerciseID)
        XCTAssertEqual(result.first?.targetWeightKilograms, 40)
        XCTAssertTrue(result.suffix(2).allSatisfy { $0.groupID == group })
    }

    func testFormatHeaderDropFromMainToWarmupPreservesCircuitAndIntervalRecipes() {
        for kind: WorkoutBlockGroupKind in [.intervals, .circuit, .superset, .emom, .amrap, .dropSet] {
            let group = UUID()
            var first = step("First", phase: .main, groupID: group)
            first.groupKind = kind
            first.kind = kind == .intervals ? .run : .exercise
            first.targetHeartRateZone = 4
            first.repetitions = 10
            var second = step("Second", phase: .main, groupID: group)
            second.groupKind = kind
            second.kind = .rest
            second.durationSeconds = 30
            let warmup = step("Warmup", phase: .warmup)
            let main = step("Main", phase: .main)
            let source = [warmup, main, first, second]
            let result = ATHLTHStudioBlockReorder.moving(
                first.editorDragID, to: .warmup, over: warmup.editorDragID,
                in: source, insertBeforeTarget: true
            )
            XCTAssertEqual(result.map(\.editorDragID),
                           [first.editorDragID, second.editorDragID, warmup.editorDragID, main.editorDragID])
            XCTAssertEqual(result.prefix(2).map(\.resolvedPhase), [.warmup, .warmup])
            XCTAssertEqual(result.prefix(2).map(\.groupID), [group, group])
            for (original, moved) in zip([first, second], result.prefix(2)) {
                var expected = original
                expected.phase = .warmup
                expected.sequence = moved.sequence
                XCTAssertEqual(moved, expected)
            }
        }
    }

    func testNativeMoveBetweenPhasesRetainsWholeGroupAndTargets() {
        let group = UUID()
        var a = step("Effort", phase: .warmup, groupID: group)
        a.targetHeartRateZone = 4
        let b = step("Recovery", phase: .warmup, groupID: group)
        let c = step("Main", phase: .main)
        let result = ATHLTHStudioBlockReorder.moving(
            b.editorDragID, to: .main, over: c.editorDragID,
            in: [a, b, c], insertBeforeTarget: true
        )
        XCTAssertEqual(result.map(\.editorDragID), [a.editorDragID, b.editorDragID, c.editorDragID])
        XCTAssertEqual(result.first?.targetHeartRateZone, 4)
        XCTAssertTrue(result.allSatisfy { $0.resolvedPhase == .main })
        XCTAssertEqual(result.map(\.sequence), [1, 2, 3])
    }

    func testExtractCircuitStationPreservesRemainingGroupAndPause() {
        let group = UUID()
        let stations = (1...4).map { number -> WorkoutTemplateBlock in
            var item = step("Station \(number)", phase: .main, groupID: group)
            item.kind = .exercise
            item.groupKind = .circuit
            item.groupRounds = 3
            item.repetitions = 10
            item.targetWeightKilograms = 20
            return item
        }
        var pause = step("Pause", phase: .main, groupID: group)
        pause.kind = .rest
        pause.groupKind = .circuit
        pause.groupRounds = 3
        let result = ATHLTHStudioBlockReorder.extractingStation(
            stations[0].editorDragID, to: .warmup, over: nil, in: stations + [pause]
        )
        XCTAssertEqual(result.first?.editorDragID, stations[0].editorDragID)
        XCTAssertEqual(result.first?.resolvedPhase, .warmup)
        XCTAssertNil(result.first?.groupID)
        XCTAssertNil(result.first?.groupRounds)
        XCTAssertEqual(result.first?.setCount, 1)
        XCTAssertEqual(result.first?.targetWeightKilograms, 20)
        XCTAssertEqual(result.first?.repetitions, 10)
        XCTAssertEqual(result.dropFirst().map(\.editorDragID), (Array(stations.dropFirst()) + [pause]).map(\.editorDragID))
        XCTAssertTrue(result.dropFirst().allSatisfy { $0.groupID == group && $0.groupRounds == 3 })
    }

    func testExtractLastStationRemovesOrphanedPause() {
        let group = UUID()
        var station = step("Station", phase: .main, groupID: group)
        station.kind = .exercise
        station.groupKind = .circuit
        var pause = step("Pause", phase: .main, groupID: group)
        pause.kind = .rest
        pause.groupKind = .circuit
        let result = ATHLTHStudioBlockReorder.extractingStation(
            station.editorDragID, to: .cooldown, over: nil, in: [station, pause]
        )
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.editorDragID, station.editorDragID)
        XCTAssertNil(result.first?.groupKind)
        XCTAssertEqual(result.first?.resolvedPhase, .cooldown)
    }

    func testNativeDragTokenRoundTripAndEditorIsolation() {
        let id = UUID(), editor = UUID(), otherEditor = UUID()
        let exercise = ATHLTHStudioDragPayload.exercise(id)
        let block = ATHLTHStudioDragPayload.block(editor: editor, id: id)
        XCTAssertEqual(ATHLTHStudioDragPayload.decode([exercise.encoded]), exercise)
        XCTAssertEqual(ATHLTHStudioDragPayload.decode([block.encoded]), block)
        XCTAssertEqual(block.localBlockID(in: editor), id)
        XCTAssertNil(block.localBlockID(in: otherEditor))
        XCTAssertNil(exercise.localBlockID(in: editor))
    }

    func testInvalidAndMultipleDragTokensAreRejected() {
        let id = UUID()
        let valid = ATHLTHStudioDragPayload.exercise(id).encoded
        XCTAssertNil(ATHLTHStudioDragPayload.decode([]))
        XCTAssertNil(ATHLTHStudioDragPayload.decode([valid, valid]))
        XCTAssertNil(ATHLTHStudioDragPayload.decode(["athlth-exercise:not-a-uuid"]))
        XCTAssertNil(ATHLTHStudioDragPayload.decode(["athlth-exercise:" + id.uuidString + ":extra"]))
        XCTAssertNil(ATHLTHStudioDragPayload.decode(["athlth-block:" + id.uuidString]))
        XCTAssertNil(ATHLTHStudioDragPayload.decode([String(repeating: "x", count: 101)]))
        XCTAssertNil(ATHLTHStudioDragPayload.decode([id.uuidString]))
    }


    func testOverviewDropMovesMainExerciseIntoWarmupAndBack() {
        let warmup = step("Run", phase: .warmup)
        var treadmill = step("Treadmill walk", phase: .main)
        treadmill.isIndoor = true
        treadmill.treadmillInclinePercent = 5
        let result = ATHLTHStudioBlockReorder.movingOverviewSection(
            treadmill.editorDragID, to: .warmup, over: warmup.editorDragID,
            in: [warmup, treadmill])
        XCTAssertEqual(result.map(\.editorDragID), [treadmill.editorDragID, warmup.editorDragID])
        XCTAssertTrue(result.allSatisfy { $0.resolvedPhase == .warmup })
        XCTAssertEqual(result.first?.isIndoor, true)
        XCTAssertEqual(result.first?.treadmillInclinePercent, 5)
        let back = ATHLTHStudioBlockReorder.movingOverviewSection(
            treadmill.editorDragID, to: .main, over: nil, in: result)
        XCTAssertEqual(back.map(\.editorDragID), [warmup.editorDragID, treadmill.editorDragID])
        XCTAssertEqual(back.last?.resolvedPhase, .main)
    }

    func testOverviewDropKeepsAnExerciseAndItsPauseTogether() {
        let a = step("A", phase: .main)
        var pause = step("Pause", phase: .main)
        pause.kind = .rest
        let b = step("B", phase: .main)
        let down = ATHLTHStudioBlockReorder.movingOverviewSection(
            a.editorDragID, to: .main, over: b.editorDragID, in: [a, pause, b])
        XCTAssertEqual(down.map(\.editorDragID), [b.editorDragID, a.editorDragID, pause.editorDragID])
        let past = ATHLTHStudioBlockReorder.movingOverviewSection(
            b.editorDragID, to: .main, over: a.editorDragID, in: down)
        XCTAssertEqual(past.map(\.editorDragID), [a.editorDragID, pause.editorDragID, b.editorDragID])
    }

    func testOverviewDropMovesWholeFormatAcrossPhasesAndRejectsUnknownTarget() {
        let group = UUID()
        let a = step("Effort", phase: .main, groupID: group)
        let b = step("Recovery", phase: .main, groupID: group)
        let warm = step("Warmup", phase: .warmup)
        let original = [warm, a, b]
        let result = ATHLTHStudioBlockReorder.movingOverviewSection(
            group, to: .warmup, over: warm.editorDragID, in: original)
        XCTAssertEqual(result.map(\.editorDragID), [a.editorDragID, b.editorDragID, warm.editorDragID])
        XCTAssertTrue(result.prefix(2).allSatisfy { $0.groupID == group && $0.resolvedPhase == .warmup })
        XCTAssertEqual(ATHLTHStudioBlockReorder.movingOverviewSection(
            group, to: .warmup, over: UUID(), in: original), original)
        XCTAssertEqual(ATHLTHStudioBlockReorder.movingOverviewSection(
            group, to: .main, over: warm.editorDragID, in: original), original)
    }


    func testLiveDragCrossesNeighborMidpointAndDoesNotReverseOnSameMotion() {
        let a = step("A"), b = step("B"), c = step("C", phase: .main)
        let rows = [a, b, c].map { ATHLTHLiveCardDrag.Row(id: $0.editorDragID, phase: $0.resolvedPhase) }
        let frames = Dictionary(uniqueKeysWithValues: rows.enumerated().map { index, row in
            (row.id, CGRect(x: 0, y: CGFloat(index * 100), width: 300, height: 80))
        })
        XCTAssertNil(ATHLTHLiveCardDrag.crossedRow(rows: rows, source: a.editorDragID,
            frames: frames, centerY: 130, direction: 12))
        XCTAssertEqual(ATHLTHLiveCardDrag.crossedRow(rows: rows, source: a.editorDragID,
            frames: frames, centerY: 145, direction: 15)?.id, b.editorDragID)
        XCTAssertEqual(ATHLTHLiveCardDrag.crossedRow(rows: rows, source: a.editorDragID,
            frames: frames, centerY: 250, direction: 40)?.id, c.editorDragID)
        XCTAssertNil(ATHLTHLiveCardDrag.crossedRow(rows: rows, source: a.editorDragID,
            frames: frames, centerY: 250, direction: -1))
    }


    func testOnlyActualMountedGripCanBeginHostDrag() {
        let drag = ATHLTHLiveCardDrag()
        let id = UUID()
        drag.frames[id] = CGRect(x: 10, y: 20, width: 300, height: 100)
        drag.gripFrames[id] = CGRect(x: 22, y: 65, width: 28, height: 28)
        XCTAssertTrue(drag.containsGrip(at: CGPoint(x: 36, y: 78)))
        XCTAssertFalse(drag.containsGrip(at: CGPoint(x: 36, y: 40))) // environment icon
        XCTAssertFalse(drag.containsGrip(at: CGPoint(x: 120, y: 78))) // artwork/title
        XCTAssertFalse(drag.containsGrip(at: CGPoint(x: 285, y: 78))) // menu
        drag.frames.removeValue(forKey: id)
        XCTAssertFalse(drag.containsGrip(at: CGPoint(x: 36, y: 78))) // unmounted row
    }

}
