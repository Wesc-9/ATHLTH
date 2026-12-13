import XCTest
@testable import ATHLTH

final class ATHLTHWorkoutDurationEstimatorTests: XCTestCase {
    func testPersonalSteadyPreviewUsesMedianWithoutChangingTargets() throws {
        let now = Date(timeIntervalSince1970: 2_050_000_000)
        var run = block(.run, "Steady run")
        run.phase = .main
        run.isIndoor = false
        run.cardioActivity = .running
        run.distanceMeters = 5_000
        let original = run
        func exposure(_ pace: Double, daysAgo: Double = 1, indoor: Bool = false) -> ATHLTHCoachRunningIntelligence.Exposure {
            let end = now.addingTimeInterval(-daysAgo * 86_400)
            return .init(id: UUID(), start: end.addingTimeInterval(-pace * 5),
                         end: end, duration: pace * 5, distanceMeters: 5_000, indoor: indoor)
        }
        let history = [exposure(300), exposure(360), exposure(420),
                       exposure(200, indoor: true), exposure(200, daysAgo: 40)]
        let preview = try XCTUnwrap(ATHLTHCoachRunningIntelligence.steadyPreview(
            for: run, history: history, now: now))
        XCTAssertEqual(preview.paceSecondsPerKilometer, 360)
        XCTAssertEqual(preview.durationSeconds, 1_800)
        XCTAssertEqual(preview.distanceMeters, 5_000)
        XCTAssertEqual(preview.comparableSessions, 3)
        XCTAssertEqual(run, original)
        XCTAssertNil(run.targetPaceSecondsPerKilometer)
        XCTAssertNil(ATHLTHCoachRunningIntelligence.steadyPreview(
            for: run, history: [history[0], history[0], history[1]], now: now))
        run.targetPaceSecondsPerKilometer = 300
        XCTAssertNil(ATHLTHCoachRunningIntelligence.steadyPreview(for: run, history: history, now: now))
        run = original
        run.groupID = UUID()
        XCTAssertNil(ATHLTHCoachRunningIntelligence.steadyPreview(for: run, history: history, now: now))
        run = original
        run.isIndoor = nil
        XCTAssertNil(ATHLTHCoachRunningIntelligence.steadyPreview(for: run, history: history, now: now))
    }

    func testDurationRejectsTruncatedExecutionButAcceptsExactLimit() {
        let step = block(.run, "Short effort", seconds: 1)
        let exact = Array(repeating: step, count: 1_000)
        let oversized = exact + [step]
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: exact), 1_000)
        XCTAssertNil(ATHLTHWorkoutDurationEstimator.minutes(for: oversized))
        XCTAssertNil(ATHLTHWorkoutDurationEstimator.previewSeconds(for: oversized))
        XCTAssertNil(ATHLTHWorkoutDurationEstimator.overviewDuration(for: oversized))
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.conciseDuration(.greatestFiniteMagnitude), "–")
    }

    func testExpandedClockAndRouteMetadataSurviveReexpansion() throws {
        var station = block(.exercise, "Squat", reps: 10)
        station.groupID = UUID()
        station.groupKind = .emom
        station.groupRounds = 3
        station.groupClockSeconds = 60
        let expanded = [station].expandedForExecution()
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: [station]), 180)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: expanded), 180)
        XCTAssertEqual(expanded.expandedForExecution().first?.executionGroupID, station.groupID)
        var route = block(.run, "Route", seconds: 600)
        route.routeID = UUID()
        XCTAssertEqual([route].expandedForExecution().first?.routeID, route.routeID)
    }

    func testOverviewIncludesKnownWorkoutDespiteOpenCardio() throws {
        let free = block(.run, "Free run")
        let work = block(.run, "Effort", seconds: 60)
        let pause = block(.rest, "Pause", seconds: 60)
        let strength = block(.exercise, "Squat", reps: 10)
        let source = [free, work, pause, strength]
        XCTAssertNil(ATHLTHWorkoutDurationEstimator.previewSeconds(for: source))
        let estimate = try XCTUnwrap(ATHLTHWorkoutDurationEstimator.overviewDuration(for: source))
        XCTAssertEqual(estimate.seconds, 175)
        XCTAssertTrue(estimate.isPartial)
        XCTAssertNil(ATHLTHWorkoutDurationEstimator.overviewDuration(for: [free]))
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.overviewDuration(for: [work, pause])?.isPartial, false)
    }

    func testStrengthSetsAndRestProduceUsableApproximation() {
        var strength = block(.exercise, "Squat", reps: 10)
        strength.setCount = 3
        strength.restBetweenSetsSeconds = 90

        // Three 10-rep sets with two recovery periods.
        XCTAssertEqual(
            ATHLTHWorkoutDurationEstimator.minutes(for: [strength]), 10
        )
    }

    func testWarmupIntervalsAndCooldownIncludeExplicitRest() {
        var warmup = block(.run, "Warm-up", seconds: 300)
        warmup.phase = .warmup
        let pause = block(.rest, "Recovery", seconds: 120)
        var cooldown = block(.run, "Cool-down", seconds: 300)
        cooldown.phase = .cooldown

        XCTAssertEqual(
            ATHLTHWorkoutDurationEstimator.minutes(
                for: [warmup, pause, cooldown]
            ), 15
        )
    }

    func testPlannedDistanceIncludesWarmupAndDefaultsByActivity() {
        var warmup = block(.run, "Warmup", seconds: 600)
        warmup.phase = .warmup
        var route = block(.run, "Route")
        route.distanceMeters = 7_500

        // Strict scheduling remains nil when no pace has been specified.
        XCTAssertNil(ATHLTHWorkoutDurationEstimator.minutes(for: [warmup, route]))
        XCTAssertEqual(
            ATHLTHWorkoutDurationEstimator.previewMinutes(for: [warmup, route]),
            55
        )

        route.cardioActivity = .walking
        XCTAssertEqual(
            ATHLTHWorkoutDurationEstimator.previewMinutes(for: [warmup, route]),
            100
        )
        route.targetPaceSecondsPerKilometer = 600
        XCTAssertEqual(
            ATHLTHWorkoutDurationEstimator.previewMinutes(for: [warmup, route]),
            85
        )
    }

    func testPlannedWalkingFallbackRespectsWorkoutCategory() {
        var route = block(.run, "Walking route")
        route.distanceMeters = 5_000
        XCTAssertEqual(
            ATHLTHWorkoutDurationEstimator.previewMinutes(
                for: [route], defaultActivity: .walking
            ), 60
        )
        XCTAssertEqual(
            ATHLTHWorkoutDurationEstimator.previewMinutes(
                for: [route], defaultActivity: .running
            ), 30
        )
    }

    func testUnknownRunningPaceDoesNotPretendToBeAccurate() {
        var run = block(.run, "Five kilometers")
        run.distanceMeters = 5_000
        XCTAssertNil(ATHLTHWorkoutDurationEstimator.minutes(for: [run]))
    }

    func testCyclingIsTimedActivityAndDoesNotInventDistance() {
        var cycling = block(.note, "Cycling", seconds: 1800)
        cycling.activityTag = "cycling"
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.minutes(for: [cycling]), 30)
        XCTAssertTrue(ATHLTHPlanStructuredWorkoutBlueprint(
            title: "Cycling", kind: .custom,
            durationMinutes: 30, routeID: nil, blocks: [cycling]
        ).isValid)
    }

    func testNotesOrRestWithoutTrainingAreNotAnExecutableEstimate() {
        XCTAssertNil(ATHLTHWorkoutDurationEstimator.minutes(for: []))
        XCTAssertNil(ATHLTHWorkoutDurationEstimator.minutes(
            for: [block(.rest, "Recovery", seconds: 90)]
        ))
    }

    func testFourByFourDistanceUsesEveryIndividualSpeedAndThreeRecoveries() {
        func pace(_ speed: Double) -> RunningIntensityTarget {
            RunningIntensityTarget(
                kind: .pace,
                paceMinSecondsPerKilometer: 3_600 / speed,
                paceMaxSecondsPerKilometer: 3_600 / speed,
                heartRateZone: nil, rpe: nil
            )
        }
        let warmup = RunningWorkoutBlock(
            kind: .warmup, title: "Oppvarming",
            work: .time(600, intensity: pace(10))
        )
        let effort = RunningWorkoutBlock(
            kind: .work, title: "4 × 4", repetitions: 4,
            work: .time(240, intensity: pace(11)),
            recovery: .time(120, intensity: pace(6)),
            repetitionOverrides: (1...4).map { number in
                RunningRepetitionOverride(
                    repetition: number,
                    work: .time(240, intensity: pace(10 + Double(number) * 0.5))
                )
            }
        )
        let cooldown = RunningWorkoutBlock(
            kind: .cooldown, title: "Nedjogging",
            work: .time(600, intensity: pace(9))
        )
        let now = Date()
        let workout = RunningWorkoutTemplate(
            id: UUID(), title: "4 × 4 intervaller", type: .intervals,
            summary: "", blocks: [warmup, effort, cooldown],
            routeID: nil, isBuiltIn: false, createdAt: now, updatedAt: now
        )

        XCTAssertEqual(workout.estimatedDurationSeconds ?? 0, 2_520, accuracy: 0.1)
        // 10 min warmup at 10 + individual 4 min efforts at
        // 10.5/11/11.5/12 + three 2 min active rests at 6
        // + 10 min cooldown at 9 = ~6.77 km.
        XCTAssertEqual(workout.estimatedDistanceMeters ?? 0, 6_766.67,
                       accuracy: 0.5)
    }

    func testMissingPauseSpeedNeverInflatesDistance() {
        let pace = RunningIntensityTarget(
            kind: .pace, paceMinSecondsPerKilometer: 300,
            paceMaxSecondsPerKilometer: 300,
            heartRateZone: nil, rpe: nil
        )
        let intervals = RunningWorkoutBlock(
            kind: .work, title: "4 × 4", repetitions: 4,
            work: .time(240, intensity: pace),
            recovery: .time(120, intensity: .easy)
        )
        let date = Date()
        let template = RunningWorkoutTemplate(
            id: UUID(), title: "4 × 4", type: .intervals,
            summary: "", blocks: [intervals],
            routeID: nil, isBuiltIn: false, createdAt: date, updatedAt: date
        )
        XCTAssertNil(template.estimatedDistanceMeters)
        XCTAssertEqual(template.estimatedDurationSeconds ?? 0, 1_320,
                       accuracy: 0.1)
    }

    func testDistanceBasedTargetDerivesDurationFromSpeed() {
        let pace = RunningIntensityTarget(
            kind: .pace, paceMinSecondsPerKilometer: 300,
            paceMaxSecondsPerKilometer: 300,
            heartRateZone: nil, rpe: nil
        )
        XCTAssertEqual(
            ATHLTHRunningEstimate.durationSeconds(
                for: .distance(2_000, intensity: pace)
            ) ?? 0, 600, accuracy: 0.1
        )
        XCTAssertEqual(
            ATHLTHRunningEstimate.distanceMeters(
                for: .time(240, intensity: pace)
            ) ?? 0, 800, accuracy: 0.1
        )
    }

    func testRecipePreviewEstimateCountsRestWithSpeedAndRequiresFullTargets() {
        var work = block(.run, "Drag", seconds: 240)
        work.targetPaceSecondsPerKilometer = 300
        var pause = block(.rest, "Aktiv pause", seconds: 120)
        pause.targetPaceSecondsPerKilometer = 600
        XCTAssertEqual(
            ATHLTHRunningEstimate.distanceMeters(for: [work, pause]) ?? 0,
            1_000, accuracy: 0.1
        )
        pause.targetPaceSecondsPerKilometer = nil
        XCTAssertNil(ATHLTHRunningEstimate.distanceMeters(for: [work, pause]))
    }

    private func block(
        _ kind: WorkoutTemplateBlockKind,
        _ name: String,
        reps: Int? = nil,
        seconds: Double? = nil
    ) -> WorkoutTemplateBlock {
        WorkoutTemplateBlock(
            sequence: 1,
            kind: kind,
            title: name,
            exerciseSlug: nil,
            distanceMeters: nil,
            repetitions: reps,
            durationSeconds: seconds,
            targetWeightKilograms: nil,
            loadNote: nil,
            notes: nil
        )
    }
    func testMixedWarmupMainCooldownCountsAllSpecifiedTimeAndPauses() {
        var warmCycling = block(.note, "Bike warm-up", seconds: 600)
        warmCycling.activityTag = "cycling"
        warmCycling.phase = .warmup
        var warmMobility = block(.exercise, "Warm-up mobility", seconds: 300)
        warmMobility.phase = .warmup
        var mainStrength = block(.exercise, "Strength", seconds: 1_200)
        mainStrength.phase = .main
        var runIntervals = block(.run, "Four running intervals", seconds: 240)
        runIntervals.phase = .main
        runIntervals.groupRounds = 4
        runIntervals.groupKind = .intervals
        runIntervals.groupID = UUID()
        var rest = block(.rest, "Recovery", seconds: 120)
        rest.phase = .main
        var walk = block(.run, "Walk down", seconds: 300)
        walk.phase = .cooldown
        var stretch = block(.exercise, "Stretch", seconds: 300)
        stretch.phase = .cooldown

        // The expanded runtime recipe is authoritative. Repetitions are
        // represented here as independent work/rest steps to test totals
        // without relying on editor-specific interval-group serialization.
        let timeline = [
            warmCycling, warmMobility, mainStrength,
            runIntervals, rest, runIntervals, rest,
            runIntervals, rest, runIntervals,
            walk, stretch
        ].map { step -> WorkoutTemplateBlock in
            var copy = step
            // These represent the four actual work steps, not four groups.
            copy.groupRounds = nil
            copy.groupKind = nil
            copy.groupID = nil
            return copy
        }
        // 10+5 warmup, 20 strength, 4x4 run + 3x2 pause, 5+5 cooldown
        // = 67 min, rounded to the planner's nearest upper 5-min bucket.
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.minutes(for: timeline), 70)
    }

    func testUnspecifiedCyclingAndRestDoNotUndercountWorkout() {
        let run = block(.run, "Run", seconds: 600)
        var cycling = block(.note, "Bike")
        cycling.activityTag = "cycling"
        XCTAssertNil(ATHLTHWorkoutDurationEstimator.minutes(for: [run, cycling]))

        let untimedRest = block(.rest, "Open-ended rest")
        XCTAssertNil(ATHLTHWorkoutDurationEstimator.minutes(
            for: [run, untimedRest]
        ))
    }

    func testInvalidOrOverLimitDurationsAreNotFakedAsFourHours() {
        XCTAssertNil(ATHLTHWorkoutDurationEstimator.minutes(
            for: [block(.run, "Infinite duration", seconds: .infinity)]
        ))
        XCTAssertNil(ATHLTHWorkoutDurationEstimator.minutes(
            for: [block(.run, "Five hour run", seconds: 18_000)]
        ))
    }


    func testOnlyDistanceBasedStepsReceiveUncertaintyOfAtMostTenMinutes() throws {
        let fixed = block(.run, "3 min maksimaltest", seconds: 180)
        XCTAssertNil(ATHLTHWorkoutDurationEstimator.previewDurationRange(for: [fixed]))
        XCTAssertEqual(
            ATHLTHWorkoutDurationEstimator.previewSeconds(for: [fixed]),
            180
        )

        var route = block(.run, "Langtur")
        route.distanceMeters = 10_000
        let range = try XCTUnwrap(
            ATHLTHWorkoutDurationEstimator.previewDurationRange(for: [route])
        )
        XCTAssertEqual(
            ATHLTHWorkoutDurationEstimator.previewSeconds(for: [route]),
            3_600
        )
        XCTAssertEqual(range.lowerBound, 3_000, accuracy: 0.01)
        XCTAssertEqual(range.upperBound, 4_200, accuracy: 0.01)
    }

    func testChangingTargetPaceShiftsEstimatedDistanceRunDurationAndNarrowsMargin() throws {
        var route = block(.run, "Fem kilometer")
        route.distanceMeters = 5_000
        let rough = try XCTUnwrap(
            ATHLTHWorkoutDurationEstimator.previewDurationRange(for: [route])
        )
        XCTAssertEqual(rough.lowerBound, 1_350, accuracy: 0.01)
        XCTAssertEqual(rough.upperBound, 2_250, accuracy: 0.01)

        route.targetPaceSecondsPerKilometer = 300
        let targeted = try XCTUnwrap(
            ATHLTHWorkoutDurationEstimator.previewDurationRange(for: [route])
        )
        XCTAssertEqual(
            ATHLTHWorkoutDurationEstimator.previewSeconds(for: [route]), 1_500
        )
        XCTAssertEqual(targeted.lowerBound, 1_380, accuracy: 0.01)
        XCTAssertEqual(targeted.upperBound, 1_620, accuracy: 0.01)
    }

    func testFixedTimeWarmupIsNotIncludedInDistanceGoalUncertainty() throws {
        let warmup = block(.run, "Oppvarming", seconds: 600)
        var main = block(.run, "Løp mot et mål")
        main.distanceMeters = 5_000
        let range = try XCTUnwrap(
            ATHLTHWorkoutDurationEstimator.previewDurationRange(for: [warmup, main])
        )
        XCTAssertEqual(range.lowerBound, 1_950, accuracy: 0.01)
        XCTAssertEqual(range.upperBound, 2_850, accuracy: 0.01)
    }

    func testZonesChangeFallbackPreviewNotPrescribedTime() {
        var hard = block(.run, "3 min maksimaltest", seconds: 180)
        hard.targetHeartRateZone = 5
        XCTAssertEqual(
            ATHLTHWorkoutDurationEstimator.previewSeconds(for: [hard]), 180
        )
        hard.durationSeconds = nil
        hard.distanceMeters = 1_000
        XCTAssertEqual(
            ATHLTHWorkoutDurationEstimator.previewSeconds(for: [hard]), 270
        )
        hard.targetPaceSecondsPerKilometer = 240
        XCTAssertEqual(
            ATHLTHWorkoutDurationEstimator.previewSeconds(for: [hard]), 240
        )
    }

    func testStudioBudgetKeepsFourEffortsAndPauses() throws {
        var warmup = block(.run, "Warm-up", seconds: 600)
        warmup.phase = .warmup
        var cooldown = block(.run, "Cooldown", seconds: 300)
        cooldown.phase = .cooldown
        var source = [warmup]
        for effort in 1...4 {
            source.append(block(.run, "Effort", seconds: 240))
            if effort < 4 { source.append(block(.rest, "Pause", seconds: 180)) }
        }
        source.append(cooldown)
        let elapsed = try XCTUnwrap(ATHLTHWorkoutDurationEstimator.previewSeconds(for: source))
        let budget = StudioTimeBudget(source: source, timeLimit: 35, keepWarmup: false, keepCooldown: false, keepSets: true)
        let revised = try XCTUnwrap(budget.fitTime(elapsed).revised)
        XCTAssertEqual(ATHLTHWorkoutDurationEstimator.previewSeconds(for: revised), 2100)
        XCTAssertEqual(revised.dropFirst().dropLast(), source.dropFirst().dropLast())
        let locked = StudioTimeBudget(source: source, timeLimit: 35, keepWarmup: true, keepCooldown: false, keepSets: true)
        XCTAssertNil(locked.fitTime(elapsed).revised)
    }
}
