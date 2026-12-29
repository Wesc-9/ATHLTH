import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHStepExtrasTests: XCTestCase {
    private func step(
        _ title: String, _ phase: WorkoutPhaseKind, kind: WorkoutTemplateBlockKind = .run,
        seconds: Double? = 600, group: UUID? = nil
    ) -> WorkoutTemplateBlock {
        var block = WorkoutTemplateBlock(
            sequence: 1, kind: kind, title: title, exerciseSlug: nil, distanceMeters: nil,
            repetitions: nil, durationSeconds: seconds, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: phase
        )
        if kind == .run { block.cardioActivity = .running }
        if let group {
            block.groupID = group
            block.groupKind = .intervals
            block.groupRounds = 1
        }
        return block
    }

    private func interval(_ group: UUID) -> [WorkoutTemplateBlock] {
        [step("Drag", .main, seconds: 240, group: group), step("Pause", .recovery, kind: .rest, seconds: 120, group: group),
         step("Drag", .main, seconds: 240, group: group)]
    }

    private var fourByFour: RunningWorkoutTemplate? {
        RunningWorkoutLibraryStore.builtInTemplates.first { $0.id.uuidString.hasSuffix("000000000051") }
    }

    func testFourByFourEndsWithTenMinutesOfCooldownFromTheLibrary() throws {
        let source = try XCTUnwrap(fourByFour)
        let steps = ATHLTHUnifiedWorkout.editorBlocks(from: source.plannedSession())
        XCTAssertEqual(steps.first?.resolvedPhase, .warmup)
        XCTAssertEqual(steps.last?.resolvedPhase, .cooldown)
        XCTAssertEqual(steps.last?.durationSeconds, 600)
        XCTAssertEqual(steps.last?.exerciseSlug, "running")
        XCTAssertTrue(steps.filter { $0.kind == .run }.allSatisfy { $0.exerciseSlug?.isEmpty == false })
    }

    func testPersonalCopyKeepsTheSectionsOfTheLibraryWorkout() throws {
        let source = try XCTUnwrap(fourByFour)
        var copy = source
        copy.blocks[copy.blocks.count - 1].kind = .work
        copy.blocks[0].kind = .steady
        let restored = ATHLTHLibraryRecipeSections.restoring(copy, from: source)
        XCTAssertEqual(restored.blocks.map(\.kind), source.blocks.map(\.kind))
    }

    func testEasyRunAfterTheIntervalsBecomesTheCooldown() throws {
        let source = try XCTUnwrap(fourByFour)
        let group = UUID()
        let steps = [step("Løping", .main)] + interval(group) + [step("Løping", .main, seconds: nil)]
        let restored = ATHLTHLibraryRecipeSections.restoring(steps, from: source)
        XCTAssertEqual(restored.first?.resolvedPhase, .warmup)
        XCTAssertEqual(restored.last?.resolvedPhase, .cooldown)
        XCTAssertEqual(restored.last?.durationSeconds, 600)
        // Without a library workout behind it, the athlete's own choice stands.
        XCTAssertEqual(ATHLTHLibraryRecipeSections.restoring(steps, from: nil).last?.resolvedPhase, .main)
    }

    func testExerciseAndItsPauseMoveTogether() {
        let run = step("Løping", .warmup), pause = step("Pause", .warmup, kind: .rest, seconds: 60)
        let group = UUID()
        let moved = ATHLTHStudioBlockReorder.movingOverviewSection(
            run.editorDragID, to: .cooldown, over: nil, in: [run, pause] + interval(group))
        XCTAssertEqual(moved.suffix(2).map(\.editorDragID), [run.editorDragID, pause.editorDragID])
        XCTAssertEqual(moved.suffix(2).map(\.resolvedPhase), [.cooldown, .cooldown])
        // Changing place with the interval passes all of it, pause included.
        let next = step("Løping", .main), rest = step("Pause", .main, kind: .rest, seconds: 60)
        let efforts = interval(group)
        let down = ATHLTHStudioBlockReorder.moving(
            next.editorDragID, to: .main, over: efforts[0].editorDragID, in: [next, rest] + efforts, carryingPause: true)
        XCTAssertEqual(down.map(\.editorDragID), (efforts + [next, rest]).map(\.editorDragID))
    }

    func testIntervalExtrasReachOnlyItsEfforts() {
        let group = UUID()
        let blocks = [step("Oppvarming", .warmup)] + interval(group)
        let target = ATHLTHStepExtrasTarget.group(group)
        let effort = ATHLTHStepExtras.settingEffort(8, for: target, in: blocks)
        XCTAssertEqual(effort.map(\.targetEffortRPE), [nil, 8, nil, 8])
        let note = ATHLTHStepExtras.settingNote("  Lett i skuldrene ", for: target, in: blocks)
        XCTAssertEqual(note.map(\.notes), [nil, "Lett i skuldrene", nil, "Lett i skuldrene"])
        XCTAssertTrue(ATHLTHStepExtras.lines(for: target, in: blocks).isEmpty)
        XCTAssertEqual(ATHLTHStepExtras.lines(for: target, in: note).map(\.id), ["note"])
    }

    func testStageTestCoversEveryEffortAndCanBeRemoved() {
        let group = UUID()
        let blocks = interval(group), target = ATHLTHStepExtrasTarget.group(group)
        XCTAssertEqual(Set(ATHLTHStepExtras.measurements(for: target, in: blocks)), [.lactateStep, .conconiStep])
        let measured = ATHLTHStepExtras.settingMeasurement(.lactateStep, for: target, in: blocks)
        XCTAssertEqual(measured[0].assessmentMethod, .lactateStep)
        XCTAssertNil(measured[2].assessmentMethod)
        XCTAssertEqual(measured[0].assessmentScope?.selectedStepIDs,
                       [measured[0], measured[2]].compactMap(\.measurementStepID))
        let removed = ATHLTHStepExtras.settingMeasurement(nil, for: target, in: measured)
        XCTAssertTrue(removed.allSatisfy { $0.assessmentMethod == nil && $0.assessmentScope == nil })
    }

    func testReviewNamesTheIntervalAndListsItsPauses() throws {
        typealias Model = ATHLTHWorkoutReviewModel
        let source = try XCTUnwrap(fourByFour)
        let steps = ATHLTHUnifiedWorkout.editorBlocks(from: source.plannedSession())
        let interval = try XCTUnwrap(Model.items(for: steps).first(where: \.isInterval))
        XCTAssertTrue(ATHLTHIntervalNaming.title(executedSteps: interval.steps).hasPrefix("4 × 4 inter"))
        let lines = Model.intervalLines(for: interval, all: false)
        XCTAssertEqual(lines.map(\.isPause), [false, true, false, true, false, true, false])
        XCTAssertEqual(lines.map(\.detail), ["4 min", "2 min", "4 min", "2 min", "4 min", "2 min", "4 min"])
        XCTAssertTrue(Model.detail(for: interval).contains("3 pau"))
    }

    func testLongUniformSeriesIsTwoLinesUntilOpened() throws {
        typealias Model = ATHLTHWorkoutReviewModel
        let group = UUID()
        let series = (0..<10).flatMap { _ in
            [step("Drag", .main, seconds: 30, group: group), step("Pause", .recovery, kind: .rest, seconds: 30, group: group)]
        }
        let interval = try XCTUnwrap(Model.items(for: series).first)
        XCTAssertEqual(Model.intervalLines(for: interval, all: false).count, 2)
        XCTAssertEqual(Model.intervalLines(for: interval, all: true).count, interval.steps.count)
        XCTAssertTrue(ATHLTHIntervalNaming.title(for: series).hasPrefix("10 × 30 se"))
    }

    func testDayBeforeReminderSaysTomorrow() {
        let previous = ATHLTHLocalization.isNorwegian
        let start = Date().addingTimeInterval(48 * 3_600)
        let title = PlannedWorkoutReminderChoice.notificationTitle(PlannedWorkoutReminderChoice.dayBefore)
        XCTAssertEqual(title, previous ? "Husk økten i morgen" : "Remember your workout tomorrow")
        XCTAssertNotEqual(title, PlannedWorkoutReminderChoice.notificationTitle(60))
        XCTAssertTrue(PlannedWorkoutReminderChoice.notificationBody(
            PlannedWorkoutReminderChoice.dayBefore, workoutTitle: "4 × 4", start: start).hasPrefix("4 × 4 · "))
        XCTAssertFalse(PlannedWorkoutReminderChoice.isTooLate(PlannedWorkoutReminderChoice.dayBefore, start: start))
        XCTAssertTrue(PlannedWorkoutReminderChoice.isTooLate(
            PlannedWorkoutReminderChoice.dayBefore, start: Date().addingTimeInterval(3_600)))
    }
}
