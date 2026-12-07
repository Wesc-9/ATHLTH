import XCTest
@testable import ATHLTH

final class ATHLTHPlanWeekBalanceAdvisorTests: XCTestCase {
    private func session(
        kind: WorkoutKind,
        minutes: Int? = 45
    ) -> PlannedSession {
        PlannedSession(
            id: UUID(),
            title: kind.title,
            kind: kind,
            scheduledStart: nil,
            durationMinutes: minutes,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil,
            exercises: [],
            notes: nil
        )
    }

    private func week(
        number: Int = 1,
        scheduled: [Int: [PlannedSession]]
    ) -> TrainingPlanWeek {
        TrainingPlanWeek(
            id: UUID(),
            weekNumber: number,
            title: "Week \(number)",
            days: (1...7).map { number in
                TrainingPlanDay(
                    id: UUID(),
                    dayIndex: number,
                    title: "Day \(number)",
                    sessions: scheduled[number] ?? []
                )
            }
        )
    }

    func testMuscleVolumeCountsWholeRoundsButNotWarmupOrTimedGroups() {
        let stations = (1...3).map { i -> WorkoutTemplateBlock in
            var block = WorkoutTemplateBlock(sequence: i, kind: .exercise, title: "Station \(i)",
                exerciseSlug: nil, distanceMeters: nil, repetitions: 10, durationSeconds: nil,
                targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main)
            block.exerciseSnapshot = ExerciseSnapshot(name: block.title, instructions: [],
                primaryMuscles: ["quads"], secondaryMuscles: ["glutes"], equipment: ["bodyweight"], imageURL: nil)
            return block
        }
        let circuit = ATHLTHUniversalCoachPolicy.groupedStrength(stations, method: .circuit, rounds: 3, restSeconds: 75)
        var workout = session(kind: .strength, minutes: 19)
        workout.workoutBlocks = circuit
        let report = ATHLTHPlanWeekBalanceAdvisor.muscleVolume(workouts: [workout])
        XCTAssertEqual(report.setsByMuscle["quads"], 9)
        XCTAssertNil(report.setsByMuscle["glutes"])
        XCTAssertEqual(report.secondarySetsByMuscle["glutes"], 9)
        XCTAssertNil(report.secondarySetsByMuscle["quads"])
        XCTAssertEqual(report.unclassifiedExercises, 0)
        let reduced = ATHLTHCoachAdaptationPolicy.reducedStrength(workout)
        XCTAssertNotNil(reduced)
        if let reduced {
            let blocks = reduced.resolvedWorkoutBlocks
            XCTAssertEqual(blocks.first?.resolvedPhase, .warmup)
            XCTAssertEqual(blocks.last?.resolvedPhase, .cooldown)
            XCTAssertTrue(blocks.filter { $0.groupID != nil }.allSatisfy { $0.groupRounds == 2 })
            XCTAssertEqual(ATHLTHPlanWeekBalanceAdvisor.muscleVolume(workouts: [reduced]).setsByMuscle["quads"], 6)
        }
    }

    func testMixedStrengthAndRunSameDayIsAnInformationalReview() {
        let report = ATHLTHPlanWeekBalanceAdvisor.inspect(week(scheduled: [
            1: [session(kind: .running), session(kind: .strength)],
            4: [session(kind: .running)]
        ]))
        XCTAssertEqual(report.runningCount, 2)
        XCTAssertEqual(report.strengthCount, 1)
        XCTAssertEqual(report.scheduledDays, 2)
        XCTAssertEqual(report.completePlannedMinutes, 135)
        XCTAssertTrue(report.findings.contains(where: {
            $0.kind == .mixedDay && $0.dayIndex == 1
        }))
    }

    func testThreeConsecutiveRunsSuggestReviewWithoutAssumingIntensity() {
        let report = ATHLTHPlanWeekBalanceAdvisor.inspect(week(scheduled: [
            1: [session(kind: .running)],
            2: [session(kind: .running)],
            3: [session(kind: .running)]
        ]))
        XCTAssertTrue(report.findings.contains(where: {
            $0.kind == .consecutiveRuns && $0.dayIndex == 3
        }))
        XCTAssertFalse(report.findings.contains(where: { $0.kind == .consecutiveStrength }))
    }

    func testThreeConsecutiveStrengthDaysSuggestExerciseReview() {
        let report = ATHLTHPlanWeekBalanceAdvisor.inspect(week(scheduled: [
            2: [session(kind: .strength)],
            3: [session(kind: .strength)],
            4: [session(kind: .strength)]
        ]))
        XCTAssertTrue(report.findings.contains(where: {
            $0.kind == .consecutiveStrength && $0.dayIndex == 4
        }))
    }

    func testFiveConsecutiveRunOrStrengthDaysAreNotMedicalRiskScore() {
        let report = ATHLTHPlanWeekBalanceAdvisor.inspect(week(scheduled: [
            1: [session(kind: .running)],
            2: [session(kind: .strength)],
            3: [session(kind: .running)],
            4: [session(kind: .strength)],
            5: [session(kind: .running)]
        ]))
        XCTAssertTrue(report.findings.contains(where: {
            $0.kind == .crowdedWeek && $0.dayIndex == 5
        }))
        XCTAssertEqual(report.scheduledDays, 5)
    }

    func testMissingDurationsAreNotSilentlyEstimated() {
        let report = ATHLTHPlanWeekBalanceAdvisor.inspect(week(scheduled: [
            1: [session(kind: .running, minutes: 30)],
            3: [session(kind: .strength, minutes: nil)]
        ]))
        XCTAssertNil(report.completePlannedMinutes)
        XCTAssertEqual(report.knownDurationMinutes, 30)
        XCTAssertEqual(report.sessionsWithoutDuration, 1)
    }

    func testLongDayRequiresCompleteDayDurations() {
        let reported = ATHLTHPlanWeekBalanceAdvisor.inspect(week(scheduled: [
            1: [session(kind: .running, minutes: 95),
                session(kind: .strength, minutes: 60)]
        ]))
        XCTAssertTrue(reported.findings.contains(where: { $0.kind == .longDay }))

        let unknown = ATHLTHPlanWeekBalanceAdvisor.inspect(week(scheduled: [
            1: [session(kind: .running, minutes: 95),
                session(kind: .strength, minutes: nil)]
        ]))
        XCTAssertFalse(unknown.findings.contains(where: { $0.kind == .longDay }))
    }

    func testMobilityAndWalkingNotMisclassifiedAsRunningOrStrength() {
        let report = ATHLTHPlanWeekBalanceAdvisor.inspect(week(scheduled: [
            1: [session(kind: .walking)],
            2: [session(kind: .mobility)],
            3: [session(kind: .recovery)]
        ]))
        XCTAssertEqual(report.otherCount, 3)
        XCTAssertEqual(report.runningCount, 0)
        XCTAssertEqual(report.strengthCount, 0)
        XCTAssertTrue(report.findings.isEmpty)
    }
}
