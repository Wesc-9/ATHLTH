import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHCoachLocalPlanReviewTests: XCTestCase {
    func testAdaptationShortensActualContinuousBlockWithoutChangingIdentity() throws {
        var workout = PlannedSession(id: UUID(), title: "Easy run", kind: .running,
            scheduledStart: nil, durationMinutes: 40, targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil, routeID: nil, exercises: [], notes: nil)
        var block = WorkoutTemplateBlock(sequence: 1, kind: .run, title: "Easy",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: 2400,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main)
        workout.workoutBlocks = [block]
        let edited = try XCTUnwrap(ATHLTHCoachAdaptationPolicy.shorter(workout, minutes: 32))
        XCTAssertEqual(edited.id, workout.id)
        XCTAssertEqual(edited.durationMinutes, 32)
        XCTAssertEqual(edited.resolvedWorkoutBlocks.first?.durationSeconds, 1920)
        block.distanceMeters = 5000
        workout.workoutBlocks = [block]
        XCTAssertNil(ATHLTHCoachAdaptationPolicy.shorter(workout, minutes: 32))
        block.distanceMeters = nil
        block.targetEffortRPE = 9
        workout.workoutBlocks = [block]
        XCTAssertNil(ATHLTHCoachAdaptationPolicy.shorter(workout, minutes: 32))
        workout.workoutBlocks = [block, block]
        XCTAssertNil(ATHLTHCoachAdaptationPolicy.shorter(workout, minutes: 32))
    }

    func testPhasedEasyRunShortensMainWithoutDroppingWarmupOrCooldown() throws {
        var workout = PlannedSession(id: UUID(), title: "Easy run", kind: .running,
            scheduledStart: nil, durationMinutes: 40, targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil, routeID: nil, exercises: [], notes: nil)
        let phases: [WorkoutPhaseKind] = [.warmup, .main, .cooldown]
        let source = phases.enumerated().map { index, phase -> WorkoutTemplateBlock in
            var block = WorkoutTemplateBlock(sequence: index + 1, kind: .run, title: "Run",
                exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                durationSeconds: [300.0, 1800, 300][index], targetWeightKilograms: nil,
                loadNote: nil, notes: nil, phase: phase)
            block.targetEffortRPE = 3
            block.cardioActivity = .running
            return block
        }
        workout.workoutBlocks = source
        let edited = try XCTUnwrap(ATHLTHCoachAdaptationPolicy.shorter(workout, minutes: 32))
        // Legacy steps gain only the native reference; both supporting
        // phases retain every other authored field and their identity.
        var expected = source
        expected[0].exerciseSlug = "running"
        expected[2].exerciseSlug = "running"
        XCTAssertEqual(edited.workoutBlocks?.first, expected.first)
        XCTAssertEqual(edited.workoutBlocks?.last, expected.last)
        XCTAssertEqual(edited.workoutBlocks?[1].durationSeconds, 1320)
        XCTAssertEqual(edited.durationMinutes, 32)
        XCTAssertNil(ATHLTHCoachAdaptationPolicy.shorter(workout, minutes: 12))
        workout.workoutBlocks?[1].targetPaceSecondsPerKilometer = 300
        XCTAssertNil(ATHLTHCoachAdaptationPolicy.shorter(workout, minutes: 32))
    }

    func testAdaptationReducesActualStrengthSetsWithoutIncreasingLoad() throws {
        var workout = PlannedSession(id: UUID(), title: "Strength", kind: .strength,
            scheduledStart: nil, durationMinutes: 30, targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil, routeID: nil, exercises: [], notes: nil)
        var block = WorkoutTemplateBlock(sequence: 1, kind: .exercise, title: "Squat",
            exerciseSlug: nil, distanceMeters: nil, repetitions: 10, durationSeconds: nil,
            targetWeightKilograms: 20, loadNote: nil, notes: nil, phase: .main)
        block.setCount = 4
        block.restBetweenSetsSeconds = 240
        workout.workoutBlocks = [block]
        let edited = try XCTUnwrap(ATHLTHCoachAdaptationPolicy.reducedStrength(workout))
        XCTAssertEqual(edited.id, workout.id)
        XCTAssertEqual(edited.resolvedWorkoutBlocks.first?.setCount, 3)
        XCTAssertEqual(edited.resolvedWorkoutBlocks.first?.targetWeightKilograms, 20)
        XCTAssertEqual(edited.resolvedWorkoutBlocks.first?.restBetweenSetsSeconds, 240)
        XCTAssertNotNil(ATHLTHCoachAdaptationPolicy.shorter(workout, minutes: try XCTUnwrap(edited.durationMinutes)))
        workout.recoveryAdjustedAt = Date()
        XCTAssertNil(ATHLTHCoachAdaptationPolicy.reducedStrength(workout))
        workout.recoveryAdjustedAt = nil
        block.groupKind = .circuit
        block.groupID = UUID()
        workout.workoutBlocks = [block]
        XCTAssertNil(ATHLTHCoachAdaptationPolicy.reducedStrength(workout))
    }

    @MainActor func testAdaptationMoveUsesOnlyEligibleFutureSessionAndEmptyDay() throws {
        let suite = "ATHLTHAdaptation.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppSessionStore(defaults: defaults)
        let today = Calendar.current.startOfDay(for: Date())
        let plan = try XCTUnwrap(store.createTrainingPlan(title: "Adaptive", summary: "", weekCount: 1, startDate: today))
        let workout = PlannedSession(id: UUID(), title: "Run", kind: .running,
            scheduledStart: nil, durationMinutes: 30, targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil, routeID: nil, exercises: [], notes: nil)
        store.addSession(workout, toDay: plan.weeks[0].days[0].id, inPlan: plan.id)
        let saved = try XCTUnwrap(store.trainingPlan(withID: plan.id))
        XCTAssertTrue(ATHLTHCoachAdaptationPolicy.candidates(in: saved, eligibleIDs: [], notes: "Flytt økt", now: today).isEmpty)
        let change = try XCTUnwrap(ATHLTHCoachAdaptationPolicy.candidates(in: saved, eligibleIDs: [workout.id], notes: "Flytt økt", now: today).first)
        XCTAssertEqual(change.kind, .moveWorkout)
        XCTAssertEqual(change.sessionID, workout.id)
        XCTAssertEqual(change.targetDate, Calendar.current.date(byAdding: .day, value: 1, to: today))
        XCTAssertTrue(ATHLTHCoachAdaptationPolicy.candidates(in: saved, eligibleIDs: [workout.id], notes: "Jeg gikk glipp av en økt", now: today).isEmpty)
    }

    func testReviewAndMoveIntentsDoNotConfusePlanCreation() {
        XCTAssertTrue(ATHLTHCoachLocalPlanReview.isReviewRequest("Gjennomgå treningsplanen min"))
        XCTAssertFalse(ATHLTHCoachLocalPlanReview.isReviewRequest("Lag en treningsplan"))
        XCTAssertTrue(ATHLTHCoachLocalPlanReview.isMoveRequest("Flytt økten min til i morgen"))
        XCTAssertFalse(ATHLTHCoachLocalPlanReview.isMoveRequest("Lag en økt i morgen"))
        XCTAssertTrue(ATHLTHCoachLocalGoalReview.isRequest("Hvordan ligger jeg an med målene mine?"))
        XCTAssertFalse(ATHLTHCoachLocalGoalReview.isRequest("Lag en treningsplan med mål om styrke"))
    }

    func testNoActiveGoalsDoesNotClaimProgress() {
        let result = ATHLTHCoachLocalGoalReview.render(goals: [], profile: .init(), norwegian: true)
        XCTAssertTrue(result.contains("Ingen") || result.contains("ingen"))
    }

    @MainActor func testReviewAttachmentRejectsUpdatedPlanAndPersistsInChat() throws {
        let suite = "ATHLTHCoachLocalPlanReviewTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppSessionStore(defaults: defaults)
        var plan = try XCTUnwrap(store.createTrainingPlan(title: "Review", summary: "", weekCount: 1, startDate: Date()))
        let review = ATHLTHCoachLocalPlanReview(plan: plan)
        XCTAssertTrue(review.matches(plan))
        plan.version += 1
        XCTAssertFalse(review.matches(plan))
        let message = RecoveryCoachMessage(role: .assistant, text: "Review", localPlanReview: review)
        let restored = try JSONDecoder().decode(RecoveryCoachMessage.self, from: JSONEncoder().encode(message))
        XCTAssertEqual(restored.localPlanReview, review)
    }
    @MainActor func testExposureBasedReviewRequiresEligibleFutureWorkoutAndEvidence() throws {
        let suite = "ATHLTHExposureReview.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppSessionStore(defaults: defaults)
        let today = Calendar.current.startOfDay(for: Date())
        let plan = try XCTUnwrap(store.createTrainingPlan(title: "Adaptive", summary: "", weekCount: 1, startDate: today))
        var workout = PlannedSession(id: UUID(), title: "Easy run", kind: .running,
            scheduledStart: nil, durationMinutes: 40, targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil, routeID: nil, exercises: [], notes: nil)
        var block = WorkoutTemplateBlock(sequence: 1, kind: .run, title: "Easy",
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: 2400,
            targetWeightKilograms: nil, loadNote: nil, notes: nil, phase: .main)
        block.targetEffortRPE = 3
        block.cardioActivity = .running
        workout.workoutBlocks = [block]
        store.addSession(workout, toDay: plan.weeks[0].days[0].id, inPlan: plan.id)
        let saved = try XCTUnwrap(store.trainingPlan(withID: plan.id))
        var evidence = ATHLTHUniversalCoachPolicy.AerobicEvidence()
        evidence.recentExposureReview = .init(previousRuns: 3, durationMinutes: 50,
            previousLongestMinutes: 40, distanceMeters: 8000,
            previousLongestDistanceMeters: 6000, longerThanPrevious: true, fartherThanPrevious: true)
        XCTAssertTrue(ATHLTHCoachAdaptationPolicy.candidates(in: saved, eligibleIDs: [workout.id], notes: "", now: today).isEmpty)
        XCTAssertTrue(ATHLTHCoachAdaptationPolicy.candidates(in: saved, eligibleIDs: [], notes: "", now: today,
            aerobicEvidence: [.running: evidence]).isEmpty)
        let changes = ATHLTHCoachAdaptationPolicy.candidates(in: saved, eligibleIDs: [workout.id], notes: "", now: today,
            aerobicEvidence: [.running: evidence])
        XCTAssertEqual(changes.count, 1)
        XCTAssertEqual(changes.first?.kind, .adjustDuration)
        XCTAssertEqual(changes.first?.durationMinutes, 32)
        XCTAssertEqual(changes.first?.sessionID, workout.id)
        XCTAssertEqual(saved.weeks[0].days[0].sessions.first?.durationMinutes, 40)
    }

}

extension ATHLTHCoachLocalPlanReviewTests {
    @MainActor func testMissedWorkoutOnlyMovesForBetterSpacingAndRespectsActualDates() throws {
        let suite = "ATHLTHSpacing.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AppSessionStore(defaults: defaults)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var plan = try XCTUnwrap(store.createTrainingPlan(title: "Spacing", summary: "", weekCount: 1, startDate: today))
        func run(_ date: Date? = nil) -> PlannedSession {
            PlannedSession(id: UUID(), title: "Run", kind: .running,
                scheduledStart: date, durationMinutes: 30, targetDistanceKilometers: nil,
                targetPaceSecondsPerKilometer: nil, routeID: nil, exercises: [], notes: nil)
        }
        let first = run()
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: today))
        let peer = run(tomorrow)
        plan.weeks[0].days[0].sessions = [first]
        plan.weeks[0].days[6].sessions = [peer]
        let notes = "Jeg gikk glipp av en økt"
        let change = try XCTUnwrap(ATHLTHCoachAdaptationPolicy.candidates(
            in: plan, eligibleIDs: [first.id], notes: notes, now: today).first)
        XCTAssertEqual(change.targetDate, calendar.date(byAdding: .day, value: 3, to: today))
        XCTAssertTrue(ATHLTHCoachAdaptationPolicy.candidates(in: plan, eligibleIDs: [first.id],
            notes: notes, skippedIDs: [peer.id], now: today).isEmpty)
        let move = try XCTUnwrap(ATHLTHCoachAdaptationPolicy.candidates(in: plan, eligibleIDs: [first.id],
            notes: "Flytt økt", skippedIDs: [peer.id], now: today).first)
        XCTAssertNotEqual(move.targetDate, tomorrow)
        plan.weeks[0].days[1].sessions = [run()]
        XCTAssertTrue(ATHLTHCoachAdaptationPolicy.candidates(in: plan,
            eligibleIDs: [plan.weeks[0].days[1].sessions[0].id], notes: "Flytt økten i dag", now: today).isEmpty)
    }
}
