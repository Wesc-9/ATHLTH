import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHPlannedDayWellnessAndPlacesTests: XCTestCase {
    private func timedWellness(
        _ type: WorkoutWellnessKind = .meditation,
        seconds: TimeInterval = 300
    ) -> WorkoutTemplateBlock {
        var block = WorkoutTemplateBlock(
            sequence: 1, kind: .note, title: type.title,
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: seconds, targetWeightKilograms: nil,
            loadNote: nil, notes: nil,
            phase: type == .meditation ? .recovery : .main
        )
        block.wellnessKind = type
        return block
    }

    func testMeditationWithoutStrengthCanBeScheduledAndTimed() throws {
        let meditation = timedWellness()
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.minutes(for: [meditation]), 5)
        XCTAssertEqual([meditation].expandedForExecution().first?.wellnessKind,
                       .meditation)

        let blueprint = ATHLTHPlanStructuredWorkoutBlueprint(
            title: "Fem minutter ro", kind: .recovery,
            durationMinutes: 5, routeID: nil, blocks: [meditation]
        )
        XCTAssertTrue(blueprint.isValid)
        let scheduled = blueprint.applying(to: nil)
        XCTAssertEqual(scheduled.kind, .recovery)
        XCTAssertEqual(scheduled.workoutCategory, "recovery")
    }

    func testStretchingCanBeAStandalonePlannedWorkout() {
        let stretching = timedWellness(.stretching, seconds: 600)
        let blueprint = ATHLTHPlanStructuredWorkoutBlueprint(
            title: "Uttøying", kind: .mobility,
            durationMinutes: 10, routeID: nil, blocks: [stretching]
        )
        XCTAssertTrue(blueprint.isValid)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.minutes(for: [stretching]), 10)
    }

    func testPlaceStaysOnOneDayAndDoesNotBecomeMeetingPoint() {
        let place = ATHLTHTrainingPlace(kind: .hotel,
             name: "Hotel gym", address: "Testveien 20")
        var edit = ATHLTHPlanWeekDayEdit()
        edit.trainingPlace = place
        let sample = PlannedSession(
            id: UUID(), title: "4x4", kind: .running,
            scheduledStart: nil, durationMinutes: 30,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil, routeID: nil,
            exercises: [], notes: nil
        )
        let chosen = edit.scheduledSessions(from: [sample])
        XCTAssertEqual(chosen.first?.plannedTrainingPlace, place)
        XCTAssertNil(chosen.first?.meetingPoint)
        XCTAssertNil(ATHLTHPlanWeekDayEdit().scheduledSessions(from: [sample])
            .first?.plannedTrainingPlace)
        XCTAssertTrue(edit.scheduledSessions(from: []).isEmpty,
            "Choosing only a place must not create a phantom workout")
        edit.isRestDay = true
        XCTAssertTrue(edit.scheduledSessions(from: [sample]).isEmpty)
    }

    func testRecoveryPlannerBuildsTimedCalendarRecipe() throws {
        let date = Date(timeIntervalSince1970: 1_800_001_234)
        let guide = try XCTUnwrap(ATHLTHWellnessGuide.all.first { $0.category == .zen })
        let planned = ATHLTHRecoveryPlannedWorkoutFactory.make(
            mode: .zen, guide: guide, date: date, durationMinutes: 20, notes: "Test"
        )
        XCTAssertEqual(planned.scheduledStart, date)
        XCTAssertEqual(planned.kind, .recovery)
        XCTAssertFalse(planned.isExplicitRestDay)
        XCTAssertEqual(planned.resolvedWorkoutBlocks.first?.wellnessKind, .meditation)
        XCTAssertEqual(planned.resolvedWorkoutBlocks.first?.durationSeconds, Double(guide.seconds))
        XCTAssertEqual(planned.notes, "Test")
        let active = ATHLTHRecoveryPlannedWorkoutFactory.make(
            mode: .recovery, guide: nil, date: date, durationMinutes: 20, notes: ""
        )
        XCTAssertEqual(active.resolvedWorkoutBlocks.first?.durationSeconds, 1200)
        XCTAssertEqual(active.durationMinutes, 20)
        let rest = ATHLTHRecoveryPlannedWorkoutFactory.make(
            mode: .rest, guide: nil, date: date, durationMinutes: 20, notes: ""
        )
        XCTAssertTrue(rest.isExplicitRestDay)
        XCTAssertTrue(rest.resolvedWorkoutBlocks.isEmpty)
    }

    func testRecoveryRecipesUseStableCatalogIDsAndExactDurations() {
        let recipes = ATHLTHRecoveryRecipe.all
        let catalog = ATHLTHRecoveryRecipe.catalogEntries
        XCTAssertEqual(recipes.count, 8)
        XCTAssertEqual(Set(catalog.map(\.id)).count, recipes.count)
        for recipe in recipes {
            let steps = recipe.steps
            XCTAssertTrue(steps.allSatisfy { $0.guide != nil })
            let planned = ATHLTHRecoveryPlannedWorkoutFactory.make(
                mode: .combined, steps: steps, date: Date(), title: recipe.title, notes: ""
            )
            XCTAssertEqual(planned.durationMinutes, recipe.minutes)
            XCTAssertEqual(planned.resolvedWorkoutBlocks.count, steps.count)
            XCTAssertFalse(planned.isExplicitRestDay)
        }
    }

    func testEveningModeIsExclusiveToRecoveryAndMobilityRecipes() throws {
        let guide = try XCTUnwrap(ATHLTHWellnessGuide.all.first { $0.category == .zen })
        var workout = ATHLTHRecoveryPlannedWorkoutFactory.make(
            mode: .zen, guide: guide, date: Date(), durationMinutes: 5, notes: ""
        )
        let blocks = workout.resolvedWorkoutBlocks
        XCTAssertTrue(ATHLTHRecoveryEveningModePolicy.isAvailable(for: workout, blocks: blocks))
        workout.kind = .strength
        XCTAssertFalse(ATHLTHRecoveryEveningModePolicy.isAvailable(for: workout, blocks: blocks))
        workout.kind = .running
        XCTAssertFalse(ATHLTHRecoveryEveningModePolicy.isAvailable(for: workout, blocks: blocks))
        let rest = ATHLTHRestDayQuickScheduling.session(for: Date())
        XCTAssertFalse(ATHLTHRecoveryEveningModePolicy.isAvailable(for: rest, blocks: []))
    }

    func testQuickRestDayUsesSelectedCalendarDateWithoutWorkoutLoad() {
        let selected = Date(timeIntervalSince1970: 1_800_001_234)
        let rest = ATHLTHRestDayQuickScheduling.session(for: selected)
        XCTAssertEqual(rest.scheduledStart, Calendar.current.startOfDay(for: selected))
        XCTAssertTrue(rest.isExplicitRestDay)
        XCTAssertEqual(rest.workoutCategory, "rest_day")
        XCTAssertEqual(rest.kind, .recovery)
        XCTAssertNil(rest.durationMinutes)
        XCTAssertTrue(rest.exercises.isEmpty)
    }

    func testQuickRestDayDoesNotDuplicateSameCalendarDay() throws {
        let selected = Date(timeIntervalSince1970: 1_800_001_234)
        let first = ATHLTHRestDayQuickScheduling.session(for: selected)
        let nextDay = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: selected))
        XCTAssertTrue(ATHLTHRestDayQuickScheduling.isAlreadyScheduled(
            on: selected, among: [first]
        ))
        XCTAssertFalse(ATHLTHRestDayQuickScheduling.isAlreadyScheduled(
            on: nextDay, among: [first]
        ))
        XCTAssertFalse(ATHLTHRestDayQuickScheduling.isAlreadyScheduled(
            on: selected, among: []
        ))
    }

    func testWarmupHasIndependentTimePaceAndHeartRateZone() {
        var warmup = WorkoutTemplateBlock(
            sequence: 1, kind: .run, title: "Oppvarming – rolig jogg",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: 600, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: .warmup,
            targetPaceSecondsPerKilometer: 360, targetHeartRateZone: 2
        )
        warmup.cardioActivity = .running
        var effort = warmup
        effort.title = "4x4 hoveddel"
        effort.phase = .main
        effort.durationSeconds = 240
        effort.targetPaceSecondsPerKilometer = 270
        effort.targetHeartRateZone = 4
        let blocks = [warmup, effort].expandedForExecution()
        XCTAssertEqual(blocks.first?.resolvedPhase, .warmup)
        XCTAssertEqual(blocks.first?.targetPaceSecondsPerKilometer, 360)
        XCTAssertEqual(blocks.first?.targetHeartRateZone, 2)
        XCTAssertEqual(blocks.last?.resolvedPhase, .main)
        XCTAssertEqual(blocks.last?.targetHeartRateZone, 4)
    }
    func testMeasuredRecoveryWalkPreservesRealWalkingTransfer() throws {
        let steps = [ATHLTHRecoveryRecipeStep(guideID: "easy-walk", seconds: 600)]
        let workout = try XCTUnwrap(ATHLTHRecoveryPlannedWorkoutFactory.measuredWalk(
            steps: steps, date: Date(), zone: 1, notes: "Rolig"))
        XCTAssertEqual(workout.kind, .walking)
        XCTAssertEqual(workout.resolvedWorkoutBlocks.first?.cardioActivity, .walking)
        XCTAssertEqual(workout.resolvedWorkoutBlocks.first?.durationSeconds, 600)
        XCTAssertEqual(workout.resolvedWorkoutBlocks.first?.targetHeartRateZone, 1)
        XCTAssertEqual(ATHLTHPlannedWorkoutCaptureRoute.resolve(workout, device: .appleWatch), .watchEndurance)
        XCTAssertEqual(ATHLTHPlannedWorkoutCaptureRoute.resolve(workout, device: .iPhone), .phoneEndurance)
        XCTAssertNil(ATHLTHRecoveryPlannedWorkoutFactory.measuredWalk(
            steps: steps + [ATHLTHRecoveryRecipeStep(guideID: "calm-46", seconds: 60)],
            date: Date(), zone: 1, notes: ""))
    }
    func testRecoveryHistoryCountsOnlyCompletedWellnessReceipts() {
        let now = Date()
        func receipt(category: String, completed: Int = 1) -> StructuredWorkoutCompletion {
            StructuredWorkoutCompletion(id: UUID(), workoutTemplateID: nil, sourceWorkoutID: UUID(),
                title: "Test", category: category, startedAt: now.addingTimeInterval(-120),
                endedAt: now, completedBlockCount: completed, totalBlockCount: 1,
                activeDurationSeconds: 100)
        }
        let recovery = receipt(category: "recovery")
        let history = ATHLTHRecoveryHistorySummary.make(
            from: [recovery, recovery, receipt(category: "strength"), receipt(category: "mobility", completed: 0)],
            now: now)
        XCTAssertEqual(history.sessions, 1)
        XCTAssertEqual(history.seconds, 100)
        XCTAssertEqual(history.activeDays, 1)
    }

    func testRecoveryCoachUsesOnlyAllowedGuidesAndNoUnselectedEquipment() {
        let guides = ATHLTHWellnessGuide.all.filter { $0.category == .massage }
        let candidates = ATHLTHRecoveryCoachSelection.candidates(
            guides: guides, focus: "upper", hasEquipment: false)
        XCTAssertEqual(candidates.map(\.id), ["self-massage"])
        let result = ATHLTHRecoveryCoachSelection.steps(candidates: candidates, order: [999], minutes: 5)
        XCTAssertEqual(result.map(\.guideID), ["self-massage"])
        XCTAssertLessThanOrEqual(result.reduce(0) { $0 + $1.seconds }, 300)
    }

    func testRecoveryCoachHonorsBudgetAndDoesNotInventOrExtendExercises() {
        let candidates = ATHLTHRecoveryCoachSelection.candidates(
            guides: ATHLTHWellnessGuide.all, focus: "legs", hasEquipment: false)
        XCTAssertLessThanOrEqual(candidates.count, 24)
        XCTAssertEqual(candidates.first?.focusKey, "legs")
        let result = ATHLTHRecoveryCoachSelection.steps(candidates: candidates,
            order: [0, 0, 999], minutes: 10)
        XCTAssertFalse(result.isEmpty)
        XCTAssertLessThanOrEqual(result.reduce(0) { $0 + $1.seconds }, 600)
        XCTAssertEqual(Set(result.map(\.guideID)).count, result.count)
        for step in result {
            XCTAssertTrue(candidates.contains { $0.id == step.guideID && step.seconds <= $0.seconds })
        }
    }

}
