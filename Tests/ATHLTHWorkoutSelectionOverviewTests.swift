import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHWorkoutSelectionOverviewTests: XCTestCase {
    private func strength(
        _ title: String = "Back Extension",
        slug: String = "back-extension",
        sets: Int = 3,
        rest: TimeInterval? = 90
    ) -> WorkoutTemplateBlock {
        var block = WorkoutTemplateBlock(
            sequence: 1, kind: .exercise, title: title,
            exerciseSlug: slug, distanceMeters: nil,
            repetitions: 8, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: .main
        )
        block.setCount = sets
        block.restBetweenSetsSeconds = rest
        return block
    }

    private func pause(
        _ title: String, seconds: TimeInterval? = 60
    ) -> WorkoutTemplateBlock {
        WorkoutTemplateBlock(
            sequence: 2, kind: .rest, title: title,
            exerciseSlug: nil, distanceMeters: nil,
            repetitions: nil, durationSeconds: seconds,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: .recovery
        )
    }

    func testWallPushUpsUseReviewedNorwegianTitleInSavedWorkoutOverview() {
        let previous = UserDefaults.standard.string(forKey: "settings.language")
        UserDefaults.standard.set("nb", forKey: "settings.language")
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: "settings.language")
            } else {
                UserDefaults.standard.removeObject(forKey: "settings.language")
            }
        }
        let legacy = strength("Wall armhevings · 1/3", slug: "wall-push-ups")
        XCTAssertEqual(ATHLTHWorkoutSelectionOverview.baseExerciseTitle(legacy), "Armheving mot vegg")
        let titleOnly = strength("Wall armhevings", slug: "")
        XCTAssertEqual(ATHLTHWorkoutSelectionOverview.baseExerciseTitle(titleOnly), "Armheving mot vegg")
        XCTAssertEqual(legacy.title, "Wall armhevings · 1/3")
    }

    func testOverviewNeverPresentsTruncatedStrengthRecipeAsComplete() {
        let station = strength(sets: 20, rest: 30)
        let oversized = Array(repeating: station, count: 26)
        XCTAssertTrue(oversized.exceedsExecutionLimit)
        let metrics = ATHLTHWorkoutSelectionOverview.metrics(for: oversized)
        XCTAssertNil(metrics.totalSeconds)
        XCTAssertEqual(metrics.executedStepCount, 0)
        XCTAssertTrue(ATHLTHWorkoutSelectionOverview.rows(for: oversized).isEmpty)
    }

    func testThreeSetsHaveTwoBetweenSetPausesAndOneExercise() {
        let workout = [strength()]
        let metrics = ATHLTHWorkoutSelectionOverview.metrics(for: workout)
        XCTAssertEqual(metrics.exerciseCount, 1)
        XCTAssertEqual(metrics.setCount, 3)
        XCTAssertEqual(metrics.pauseCount, 2)
        XCTAssertEqual(metrics.executedStepCount, 5)
        XCTAssertEqual(metrics.restSeconds, 180)
        // Existing estimation: 8 reps × 4s + 15s setup per set.
        XCTAssertEqual(metrics.activeSeconds ?? -1, 141, accuracy: 0.01)
        XCTAssertEqual(metrics.totalSeconds ?? -1, 321, accuracy: 0.01)

        let rows = ATHLTHWorkoutSelectionOverview.rows(for: workout)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].sets, 3)
        XCTAssertEqual(rows[0].betweenSetPauses, 2)
        XCTAssertEqual(rows[0].betweenSetRestSeconds, 180)
        XCTAssertEqual(rows[0].title, "Back Extension")
    }

    func testSelectionSectionsExposeActualExerciseNamesAndSetTargets() {
        var warmup = strength("Band pull apart", sets: 2, rest: nil)
        warmup.phase = .warmup
        let main = strength("Back Extension", sets: 3)
        var cooldown = strength("Stretch", sets: 1, rest: nil)
        cooldown.phase = .cooldown
        cooldown.repetitions = nil
        cooldown.durationSeconds = 45
        let recipe = [warmup, main, cooldown]
        let sections = ATHLTHWorkoutSelectionOverview.sections(for: recipe)
        XCTAssertEqual(sections.map(\.phase), [.warmup, .main, .cooldown])
        XCTAssertEqual(sections.flatMap(\.rows).map(\.title),
                       ["Band pull apart", "Back Extension", "Stretch"])
        XCTAssertEqual(sections[0].rows[0].prescription, "2 × 8 reps")
        XCTAssertEqual(sections[1].rows[0].prescription, "3 × 8 reps")
        XCTAssertEqual(sections[2].rows[0].prescription, "1 × 45 s")
        XCTAssertEqual(recipe[1].setCount, 3)
    }

    func testSelectionPreservesDifferentRepTargetsAndTransitionPauses() {
        var first = strength("Squat", sets: 1, rest: nil)
        first.repetitions = 8
        first.title = "Squat · 1/2"
        var second = first
        second.title = "Squat · 2/2"
        second.repetitions = 6
        let recipe = [first, second, pause("Mellom øvelser", seconds: 90),
                      strength("Press", slug: "press", sets: 1, rest: nil)]
        let sections = ATHLTHWorkoutSelectionOverview.sections(for: recipe)
        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections[0].rows.map(\.title), ["Squat", "Pause", "Press"])
        XCTAssertTrue(sections[0].rows[0].prescription.contains("8 / 6 reps"))
        XCTAssertTrue(sections[0].rows[1].isPause)
    }

    func testNoImplicitPauseIsInsertedBetweenDifferentExercises() {
        let workout = [
            strength("Back Extension", slug: "back", sets: 1, rest: nil),
            strength("Pulldown", slug: "pulldown", sets: 1, rest: nil)
        ]
        let metrics = ATHLTHWorkoutSelectionOverview.metrics(for: workout)
        XCTAssertEqual(metrics.exerciseCount, 2)
        XCTAssertEqual(metrics.setCount, 2)
        XCTAssertEqual(metrics.pauseCount, 0)
        XCTAssertEqual(ATHLTHWorkoutSelectionOverview.rows(for: workout).count, 2)
    }

    func testExplicitTransitionPauseIsPreservedAndNotGroupedWithSets() {
        let workout = [
            strength(sets: 2),
            pause("Mellom øvelser", seconds: 120),
            strength("Lat Pulldown", slug: "pulldown", sets: 2)
        ]
        let metrics = ATHLTHWorkoutSelectionOverview.metrics(for: workout)
        XCTAssertEqual(metrics.exerciseCount, 2)
        XCTAssertEqual(metrics.setCount, 4)
        XCTAssertEqual(metrics.pauseCount, 3)
        XCTAssertEqual(metrics.restSeconds, 300)
        XCTAssertTrue(metrics.hasBetweenExerciseRest)
        let rows = ATHLTHWorkoutSelectionOverview.rows(for: workout)
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0].sets, 2)
        XCTAssertEqual(rows[1].title, "Pause")
        XCTAssertTrue(rows[1].subtitle.contains("Mellom øvelser"))
        XCTAssertEqual(rows[2].sets, 2)
    }

    func testPauseIsMainTitleAndBetweenSetIsSubtitle() {
        let block = pause("Mellom sett", seconds: 90)
        let row = ATHLTHWorkoutSelectionOverview.Row(id: 0, steps: [block])
        XCTAssertEqual(row.title, "Pause")
        XCTAssertTrue(row.subtitle.contains(
            ATHLTHLocalization.choose(
                english: "Between sets", norwegian: "Mellom sett"
            )
        ))
        XCTAssertTrue(row.subtitle.contains("1:30"))
    }

    func testUnknownRestLeavesEstimatedRestAndActiveTimeUnknown() {
        let workout = [strength(sets: 1), pause("Pause", seconds: nil)]
        let metrics = ATHLTHWorkoutSelectionOverview.metrics(for: workout)
        XCTAssertEqual(metrics.pauseCount, 1)
        XCTAssertNil(metrics.restSeconds)
        XCTAssertNil(metrics.activeSeconds)
        XCTAssertNil(metrics.totalSeconds)
    }

    func testSimpleCircuitItemDrillsIntoActualRoundsAndRestRows() throws {
        let id = UUID()
        var recipe = ["Squat", "Row", "Push-up"].map { title -> WorkoutTemplateBlock in
            var step = strength(title, slug: title, sets: 1, rest: nil)
            step.groupID = id
            step.groupKind = .circuit
            step.groupRounds = 3
            return step
        }
        var rest = pause("Pause", seconds: 90)
        rest.phase = .main
        rest.groupID = id
        rest.groupKind = .circuit
        rest.groupRounds = 3
        recipe.append(rest)
        let items = ATHLTHBasicRunningExerciseOutline.items(for: recipe)
        XCTAssertEqual(items.count, 1)
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(item.title, WorkoutBlockGroupKind.circuit.title)
        XCTAssertEqual(item.representedSteps, 4)
        let detail = Array(recipe.dropFirst(item.id).prefix(item.representedSteps))
        let rows = ATHLTHWorkoutSelectionOverview.rows(for: detail)
        XCTAssertEqual(rows.count, 11)
        XCTAssertEqual(rows.enumerated().compactMap { $0.element.isPause ? $0.offset : nil }, [3, 7])
        XCTAssertEqual(rows.filter(\.isPause).compactMap { $0.first.durationSeconds }, [90, 90])
        XCTAssertFalse(try XCTUnwrap(rows.last).isPause)
        XCTAssertEqual(recipe.count, 4)
    }

    func testWorkoutGroupRoundsAreNeverCollapsedIntoStandaloneSets() {
        let groupID = UUID()
        var member = strength(sets: 1)
        member.groupID = groupID
        member.groupKind = .superset
        member.groupRounds = 3
        var other = strength("Lat Pulldown", slug: "pulldown", sets: 1)
        other.groupID = groupID
        other.groupKind = .superset
        other.groupRounds = 3
        let executed = [member, other].expandedForExecution()
        let rows = ATHLTHWorkoutSelectionOverview.rows(for: [member, other])
        XCTAssertEqual(rows.count, executed.count)
        XCTAssertTrue(rows.allSatisfy { $0.sets == 1 })
    }

    func testActiveRecoveryCountsAsPauseButNotPassiveRest() {
        let active = ATHLTHActiveRecovery.convert(
            pause("Pause", seconds: 60), active: true
        )
        let metrics = ATHLTHWorkoutSelectionOverview.metrics(for: [active])
        XCTAssertEqual(metrics.pauseCount, 1)
        XCTAssertEqual(metrics.restSeconds, 0)
        XCTAssertEqual(metrics.activeSeconds, 60)
        XCTAssertEqual(metrics.totalSeconds, 60)
    }

    func testTimedGroupDoesNotInventActiveRestBreakdown() {
        let id = UUID()
        var station = strength(sets: 1, rest: nil)
        station.groupID = id
        station.groupKind = .emom
        station.groupRounds = 3
        station.groupClockSeconds = 60
        let metrics = ATHLTHWorkoutSelectionOverview.metrics(for: [station])
        XCTAssertEqual(metrics.totalSeconds, 180)
        XCTAssertNil(metrics.activeSeconds)
        XCTAssertNil(metrics.restSeconds)
    }

    func testMusclesAndEquipmentComeFromRealEmbeddedExerciseMetadata() {
        var item = strength(sets: 2)
        item.exerciseSnapshot = ExerciseSnapshot(
            name: "Back Extension", instructions: [],
            primaryMuscles: ["Back"], equipment: ["Machine"], imageURL: nil
        )
        let metrics = ATHLTHWorkoutSelectionOverview.metrics(for: [item])
        XCTAssertEqual(metrics.primaryMuscles, ["Back"])
        XCTAssertEqual(metrics.equipment, ["Machine"])
    }

    private func run(_ title: String = "Running", seconds: TimeInterval) -> WorkoutTemplateBlock {
        WorkoutTemplateBlock(
            sequence: 1, kind: .run, title: title, exerciseSlug: nil, distanceMeters: nil,
            repetitions: nil, durationSeconds: seconds, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: .main
        )
    }

    func testReviewShowsOneLinePerExerciseWithSetsWeightAndPause() throws {
        typealias Model = ATHLTHWorkoutReviewModel
        var heavy = strength()
        heavy.targetWeightKilograms = 40
        let sections = Model.sections(for: [heavy, pause("Pause", seconds: 120), strength("Curl", slug: "curl", rest: nil)])
        XCTAssertEqual(sections.count, 1)
        let items = try XCTUnwrap(sections.first).items
        XCTAssertEqual(items.map(\.kind), [.exercise, .pause, .exercise])
        XCTAssertEqual(Model.detail(for: items[0]), "3 × 8 reps · 40 kg · pause 1:30")
        XCTAssertEqual(Model.detail(for: items[1]), "2 min")
        XCTAssertEqual(Model.detail(for: items[2]), "3 × 8 reps")
        XCTAssertEqual(Model.setCount(for: [heavy]), 3)
    }

    func testReviewShowsAnIntervalAsOneLineWithOrWithoutAFormat() throws {
        typealias Model = ATHLTHWorkoutReviewModel
        let group = UUID()
        let authored = [run(seconds: 240), pause("Pause", seconds: 180)].map { block -> WorkoutTemplateBlock in
            var copy = block
            copy.groupID = group
            copy.groupKind = .intervals
            copy.groupRounds = 4
            return copy
        }
        let separate = [run(seconds: 240), pause("Pause", seconds: 180), run(seconds: 240),
                        pause("Pause", seconds: 180), run(seconds: 240)]
        let first = try XCTUnwrap(Model.items(for: authored).first)
        XCTAssertEqual(Model.items(for: authored).count, 1)
        XCTAssertEqual(first.kind, .repeats)
        XCTAssertEqual(Model.title(for: first.first), "Running")
        XCTAssertEqual(Model.detail(for: first), "4 × 4 min · pause 3 min")
        XCTAssertEqual(Model.items(for: separate).map { Model.detail(for: $0) }, ["3 × 4 min · pause 3 min"])
    }

    func testReviewTitleDropsOnlyTheRoundedLength() {
        XCTAssertEqual(ATHLTHWorkoutReviewModel.reviewTitle("Styrkeøkt • 55 min"), "Styrkeøkt")
        XCTAssertEqual(ATHLTHWorkoutReviewModel.reviewTitle("Benk og rygg"), "Benk og rygg")
        XCTAssertEqual(ATHLTHWorkoutReviewModel.reviewTitle("55 min"), "55 min")
    }
}
