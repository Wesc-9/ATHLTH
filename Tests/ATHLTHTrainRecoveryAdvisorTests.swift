import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHTrainRecoveryAdvisorTests: XCTestCase {
    private var start: Date {
        Calendar.current.startOfDay(
            for: Date(timeIntervalSince1970: 1_920_000_000)
        )
    }

    private func makeExercise() -> PlannedExercise {
        PlannedExercise(
            id: UUID(),
            exerciseID: nil,
            embeddedExercise: ExerciseSnapshot(
                name: "Squat", instructions: [],
                primaryMuscles: ["quads"], secondaryMuscles: [],
                equipment: ["Barbell"], imageURL: nil
            ),
            sets: 4, reps: 8,
            targetWeightKilograms: 80,
            targetRPE: nil, restSeconds: 120,
            notes: nil
        )
    }

    private func makeSession(kind: WorkoutKind = .strength) -> PlannedSession {
        PlannedSession(
            id: UUID(), title: "Legs", kind: kind,
            scheduledStart: nil, durationMinutes: 60,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil,
            exercises: kind == .strength ? [makeExercise()] : [],
            notes: nil
        )
    }

    private func plan(day: Int = 1, kind: WorkoutKind = .strength) -> TrainingPlan {
        TrainingPlan(
            id: UUID(), ownerID: UUID(), title: "Build",
            summary: "", visibility: .privateOnly,
            version: 1, weeks: [
                TrainingPlanWeek(
                    id: UUID(), weekNumber: 1, title: "Week",
                    days: [
                        TrainingPlanDay(
                            id: UUID(), dayIndex: day,
                            title: "Today", sessions: [makeSession(kind: kind)]
                        )
                    ]
                )
            ],
            tags: [], createdAt: start,
            updatedAt: start, startDate: start
        )
    }

    private var lowReadiness: RecoveryReadinessSummary {
        RecoveryReadinessSummary(
            score: 42, state: .recover, detail: "Low",
            baselineDays: 7, averageSleepDuration: 25_000,
            baselineHRVMilliseconds: 50,
            baselineRestingHeartRate: 60
        )
    }

    func testSharedFreshnessGateRejectsMissingStaleAndFutureSamples() {
        let policy = ATHLTHTrainRecoveryAdvisor.self
        XCTAssertNotNil(policy.freshReadiness(lowReadiness, sleepEnd: start, hrvDate: start, restingDate: start, now: start))
        XCTAssertNil(policy.freshReadiness(lowReadiness, sleepEnd: nil, hrvDate: start, restingDate: start, now: start))
        XCTAssertNil(policy.freshReadiness(lowReadiness, sleepEnd: start.addingTimeInterval(-49 * 3600), hrvDate: start, restingDate: start, now: start))
        XCTAssertNil(policy.freshReadiness(lowReadiness, sleepEnd: start, hrvDate: start.addingTimeInterval(60), restingDate: start, now: start))
        XCTAssertNil(policy.freshReadiness(.buildingBaseline, sleepEnd: start, hrvDate: start, restingDate: start, now: start))
    }

    func testNoOptInOrRecentSignalsNeverSuggestsWorkout() {
        let source = plan()
        let proposals = ATHLTHTrainRecoveryAdvisor.proposals(
            plan: source, completedIDs: [], skippedIDs: [],
            strengthHistory: [], selfReportedEnergy: nil,
            readiness: nil, now: start
        )
        XCTAssertTrue(proposals.isEmpty)
    }

    func testNativeRecoveryUsesCanonicalRecipeAndExactUndo() throws {
        var workout = makeSession()
        workout.exercises = []
        let warmup = WorkoutTemplateBlock(sequence: 1, kind: .run, title: "Warmup",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: 300,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .warmup)
        var block = WorkoutTemplateBlock(sequence: 2, kind: .exercise, title: "Squat",
            exerciseSlug: nil, distanceMeters: nil, repetitions: 8, durationSeconds: nil,
            targetWeightKilograms: 80, loadNote: nil, notes: nil, phase: .main)
        block.setCount = 4
        block.restBetweenSetsSeconds = 120
        workout.workoutBlocks = [warmup, block]
        let lighter = try XCTUnwrap(ATHLTHTrainRecoveryAdvisor.lighterStrengthSession(workout))
        XCTAssertEqual(lighter.workoutBlocks?.first, warmup)
        XCTAssertEqual(lighter.workoutBlocks?[1].targetWeightKilograms, 72)
        XCTAssertEqual(ATHLTHTrainRecoveryAdvisor.workingSets(in: lighter), 3)
        XCTAssertEqual(ATHLTHTrainRecoveryAdvisor.restoringOriginal(lighter), workout)
        var manual = lighter
        manual.workoutBlocks?[1].repetitions = 9
        XCTAssertNil(ATHLTHTrainRecoveryAdvisor.restoringOriginal(manual))
        let decoded = try JSONDecoder().decode(PlannedSession.self, from: JSONEncoder().encode(lighter))
        XCTAssertEqual(ATHLTHTrainRecoveryAdvisor.restoringOriginal(decoded), workout)
    }

    func testManualLowEnergySuggestsFutureStrengthWorkout() throws {
        let source = plan()
        let result = ATHLTHTrainRecoveryAdvisor.proposals(
            plan: source, completedIDs: [], skippedIDs: [],
            strengthHistory: [], selfReportedEnergy: 2,
            readiness: nil, now: start
        )
        let suggestion = try XCTUnwrap(result.first)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(suggestion.beforeWorkingSets, 4)
        XCTAssertEqual(suggestion.afterWorkingSets, 3)
        XCTAssertEqual(suggestion.beforeWeight, 80)
        XCTAssertEqual(suggestion.afterWeight, 72)
        XCTAssertTrue(suggestion.hasChanges)
        XCTAssertEqual(source.weeks[0].days[0].sessions[0].exercises[0].sets, 4)
    }

    func testReadinessWithoutBaselineDoesNotFabricateSuggestion() {
        let empty = RecoveryReadinessSummary.buildingBaseline
        let result = ATHLTHTrainRecoveryAdvisor.proposals(
            plan: plan(), completedIDs: [], skippedIDs: [],
            strengthHistory: [], selfReportedEnergy: nil,
            readiness: empty, now: start
        )
        XCTAssertTrue(result.isEmpty)
    }

    func testFreshLowReadinessCanSuggestWithoutManualEnergy() {
        let result = ATHLTHTrainRecoveryAdvisor.proposals(
            plan: plan(), completedIDs: [], skippedIDs: [],
            strengthHistory: [], selfReportedEnergy: nil,
            readiness: lowReadiness, now: start
        )
        XCTAssertEqual(result.count, 1)
        XCTAssertTrue(result[0].signals.contains(.lowRecentReadiness))
    }

    func testCompletedSkippedAndPastDaysAreProtected() {
        let source = plan()
        let id = source.weeks[0].days[0].sessions[0].id
        let completed = ATHLTHTrainRecoveryAdvisor.proposals(
            plan: source, completedIDs: [id], skippedIDs: [],
            strengthHistory: [], selfReportedEnergy: 1,
            readiness: nil, now: start
        )
        let skipped = ATHLTHTrainRecoveryAdvisor.proposals(
            plan: source, completedIDs: [], skippedIDs: [id],
            strengthHistory: [], selfReportedEnergy: 1,
            readiness: nil, now: start
        )
        let past = ATHLTHTrainRecoveryAdvisor.proposals(
            plan: source, completedIDs: [], skippedIDs: [],
            strengthHistory: [], selfReportedEnergy: 1,
            readiness: nil, now: start.addingTimeInterval(3 * 86_400)
        )
        XCTAssertTrue(completed.isEmpty)
        XCTAssertTrue(skipped.isEmpty)
        XCTAssertTrue(past.isEmpty)
    }

    func testRunningIsNotChangedByStrengthRule() {
        let result = ATHLTHTrainRecoveryAdvisor.proposals(
            plan: plan(kind: .running),
            completedIDs: [], skippedIDs: [],
            strengthHistory: [], selfReportedEnergy: 1,
            readiness: lowReadiness, now: start
        )
        XCTAssertTrue(result.isEmpty)
    }

    func testIndividualWarmupTargetsAndIDsArePreserved() throws {
        var workout = makeSession()
        let warmup = PlannedExerciseSetTarget(
            reps: 10, weightKilograms: 20,
            isWarmUp: true, setType: .warmUp
        )
        let first = PlannedExerciseSetTarget(reps: 8, weightKilograms: 80)
        let second = PlannedExerciseSetTarget(reps: 8, weightKilograms: 85)
        let third = PlannedExerciseSetTarget(reps: 8, weightKilograms: 90)
        let fourth = PlannedExerciseSetTarget(reps: 8, weightKilograms: 95)
        workout.exercises[0].sets = 5
        workout.exercises[0].setTargets = [warmup, first, second, third, fourth]

        let lighter = try XCTUnwrap(
            ATHLTHTrainRecoveryAdvisor.lighterStrengthSession(workout)
        )
        XCTAssertEqual(lighter.exercises[0].sets, 4)
        XCTAssertEqual(lighter.exercises[0].setTargets?.first?.id, warmup.id)
        XCTAssertEqual(lighter.exercises[0].setTargets?.first?.weightKilograms, 20)
        XCTAssertEqual(lighter.exercises[0].setTargets?[1].id, first.id)
        XCTAssertEqual(lighter.exercises[0].setTargets?[1].weightKilograms, 72)
        XCTAssertNotNil(lighter.recoveryOriginalExercises)
        XCTAssertEqual(lighter.recoveryAdjustedExercises, lighter.exercises)
        XCTAssertEqual(workout.exercises[0].setTargets?.count, 5)
        XCTAssertNil(ATHLTHTrainRecoveryAdvisor.lighterStrengthSession(lighter))
    }

    func testMissingWeightNeverGetsInvented() throws {
        var workout = makeSession()
        workout.exercises[0].targetWeightKilograms = nil
        let adjusted = try XCTUnwrap(
            ATHLTHTrainRecoveryAdvisor.lighterStrengthSession(workout)
        )
        XCTAssertNil(adjusted.exercises[0].targetWeightKilograms)
        XCTAssertEqual(adjusted.exercises[0].sets, 3)
        XCTAssertEqual(workout.exercises[0].sets, 4)
    }

    func testPastSessionCannotBeSuggestedWithFutureReadiness() {
        let source = plan(day: 1)
        let result = ATHLTHTrainRecoveryAdvisor.proposals(
            plan: source, completedIDs: [], skippedIDs: [],
            strengthHistory: [], selfReportedEnergy: 1,
            readiness: lowReadiness,
            now: start.addingTimeInterval(86_400)
        )
        XCTAssertTrue(result.isEmpty)
    }
    func testWellnessSuggestionUsesLoadedMusclesWithoutInventingEvidence() throws {
        let now = Date()
        let status = MuscleRecoveryStatus(
            muscleGroup: "Calves", lastTrainedAt: now, completedSets: 8,
            estimatedRecoveryHours: 24, soreness: .none,
            recoveryDoses: [MuscleRecoveryDose(endedAt: now, load: 0.5, recoveryHours: 24)]
        )
        let suggestion = try XCTUnwrap(ATHLTHTrainRecoveryAdvisor.wellnessSuggestion(
            statuses: [status], selfReportedEnergy: nil, readiness: nil, now: now))
        XCTAssertEqual(suggestion.muscleGroups, ["Calves"])
        XCTAssertTrue(suggestion.recipe.items.contains { $0.0 == "mobility-ankle" })
        XCTAssertFalse(suggestion.preferRest)
        let tired = try XCTUnwrap(ATHLTHTrainRecoveryAdvisor.wellnessSuggestion(
            statuses: [status], selfReportedEnergy: 1, readiness: nil, now: now))
        XCTAssertTrue(tired.preferRest)
        XCTAssertTrue(tired.recipe.steps.allSatisfy { $0.guide?.category == .zen })
        let unknown = try XCTUnwrap(ATHLTHTrainRecoveryAdvisor.wellnessSuggestion(
            statuses: [], selfReportedEnergy: nil, readiness: nil, now: now))
        XCTAssertTrue(unknown.limitedEvidence)
        XCTAssertTrue(unknown.muscleGroups.isEmpty)
    }
}

extension ATHLTHTrainRecoveryAdvisorTests {
    func testReschedulingInEitherDirectionUsesActualDayForSuggestions() throws {
        let calendar = Calendar.current
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: start))
        let later = try XCTUnwrap(calendar.date(byAdding: .day, value: 4, to: start))
        func dates(_ day: Int, movedTo date: Date) -> [Date] {
            var source = plan(day: day)
            source.weeks[0].days[0].sessions[0].scheduledStart = date
            return ATHLTHTrainRecoveryAdvisor.proposals(plan: source, completedIDs: [],
                skippedIDs: [], strengthHistory: [], selfReportedEnergy: 1,
                readiness: nil, now: start).map(\.scheduledDay)
        }
        XCTAssertTrue(dates(1, movedTo: later).isEmpty)
        XCTAssertTrue(dates(1, movedTo: start.addingTimeInterval(-600)).isEmpty)
        XCTAssertEqual(dates(5, movedTo: tomorrow.addingTimeInterval(3600)), [tomorrow])
    }

    func testInvalidReadinessCannotReduceTargets() {
        let invalid = RecoveryReadinessSummary(score: -1, state: .recover, detail: "",
            baselineDays: 7, averageSleepDuration: nil, baselineHRVMilliseconds: nil,
            baselineRestingHeartRate: nil)
        XCTAssertNil(ATHLTHTrainRecoveryAdvisor.freshReadiness(invalid, sleepEnd: start,
            hrvDate: start, restingDate: start, now: start))
        XCTAssertTrue(ATHLTHTrainRecoveryAdvisor.proposals(plan: plan(), completedIDs: [],
            skippedIDs: [], strengthHistory: [], selfReportedEnergy: nil, readiness: invalid,
            now: start).isEmpty)
    }
}
