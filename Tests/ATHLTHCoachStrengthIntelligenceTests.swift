import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHCoachStrengthIntelligenceTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 2_050_000_000)

    private func workout(
        daysAgo: Int,
        reps: Int = 8,
        plannedReps: Int = 8,
        weight: Double = 40,
        includeWarmup: Bool = false
    ) -> StrengthWorkoutLog {
        let when = now.addingTimeInterval(Double(-daysAgo) * 86_400)
        var sets = (1...3).map { index in
            StrengthSetLog(
                id: UUID(), setNumber: index,
                plannedReps: plannedReps,
                plannedWeightKilograms: weight,
                completedReps: reps,
                completedWeightKilograms: weight,
                rpe: nil, completedAt: when,
                restSeconds: 90
            )
        }
        if includeWarmup {
            var warmup = StrengthSetLog(
                id: UUID(), setNumber: 0,
                plannedReps: 8, plannedWeightKilograms: 20,
                completedReps: 8, completedWeightKilograms: 20,
                rpe: nil, completedAt: when, restSeconds: 30
            )
            warmup.isWarmUp = true
            sets.insert(warmup, at: 0)
        }
        return StrengthWorkoutLog(
            id: UUID(), plannedSessionID: nil, watchSessionID: nil,
            captureDevice: .iPhone, trackingMode: .advanced,
            title: "Strength", startedAt: when,
            endedAt: when.addingTimeInterval(1800),
            exercises: [StrengthExerciseLog(
                id: UUID(), plannedExerciseID: nil,
                exercise: ExerciseSnapshot(
                    name: "Bench Press", instructions: [],
                    primaryMuscles: ["chest"], secondaryMuscles: [],
                    equipment: ["barbell"], imageURL: nil
                ),
                sets: sets, completedAt: when
            )],
            healthMetrics: LinkedHealthWorkoutMetrics(
                healthKitWorkoutUUID: nil,
                duration: nil, activeCalories: nil,
                averageHeartRate: nil, maxHeartRate: nil
            )
        )
    }

    func testCompletedReviewUsesOnlyKnownTargetsAndEarlierComparableWorkouts() throws {
        let current = workout(daysAgo: 3, includeWarmup: true)
        let older = workout(daysAgo: 9)
        let later = workout(daysAgo: 1)
        let review = try XCTUnwrap(ATHLTHCoachStrengthIntelligence.review(workout: current, history: [older, later, current], now: now))
        XCTAssertEqual(review.completedSets, 3)
        XCTAssertEqual(review.metTargets, 3)
        XCTAssertEqual(review.progressionReviewExercises, ["Bench Press"])
        let futureOnly = try XCTUnwrap(ATHLTHCoachStrengthIntelligence.review(workout: current, history: [later], now: now))
        XCTAssertTrue(futureOnly.progressionReviewExercises.isEmpty)
        var incomplete = current
        incomplete.exercises[0].sets[1].completedReps = nil
        let uncertain = try XCTUnwrap(ATHLTHCoachStrengthIntelligence.review(workout: incomplete, history: [older], now: now))
        XCTAssertEqual(uncertain.unverifiedSets, 1)
        XCTAssertEqual(uncertain.belowTargets, 0)
        XCTAssertTrue(uncertain.progressionReviewExercises.isEmpty)
    }

    func testSkippedLatestExerciseVetoesOlderProgressionAndRemovedSets() {
        var newest = workout(daysAgo: 2)
        for index in newest.exercises[0].sets.indices {
            newest.exercises[0].sets[index].completedAt = nil
            newest.exercises[0].sets[index].skippedAt = newest.endedAt
        }
        let snapshot = ATHLTHCoachStrengthIntelligence.snapshot(
            from: [newest, workout(daysAgo: 8), workout(daysAgo: 14)], now: now)
        XCTAssertFalse(snapshot.exerciseSignals.contains { $0.recommendation == "review_small_increase" })
        var removed = workout(daysAgo: 2)
        removed.exercises[0].skippedPlannedSetCount = 1
        XCTAssertNil(ATHLTHCoachStrengthComparableHistory.targetEvidence(for: removed.exercises[0]))
    }

    func testDifferentLocalIDsForSameHealthWorkoutCountOnlyOnce() {
        var first = workout(daysAgo: 5)
        var second = workout(daysAgo: 4)
        let healthID = UUID()
        first.healthMetrics.healthKitWorkoutUUID = healthID
        second.healthMetrics.healthKitWorkoutUUID = healthID
        let result = ATHLTHCoachStrengthIntelligence.snapshot(from: [first, second], now: now)
        XCTAssertEqual(result.completedStrengthSessions, 1)
        XCTAssertEqual(result.completedWorkingSets, 3)
        XCTAssertFalse(result.exerciseSignals.contains { $0.recommendation == "review_small_increase" })
        XCTAssertTrue(ATHLTHCoachStrengthIntelligence.review(
            workout: second, history: [first], now: now)?.progressionReviewExercises.isEmpty == true)
    }

    func testInvalidDuplicateDoesNotHideValidStrengthEvidence() {
        let valid = workout(daysAgo: 3)
        var invalid = valid
        invalid.endedAt = now.addingTimeInterval(3600)
        let result = ATHLTHCoachStrengthIntelligence.snapshot(from: [invalid, valid], now: now)
        XCTAssertEqual(result.completedStrengthSessions, 1)
        XCTAssertEqual(result.completedWorkingSets, 3)
    }

    func testWatchCopiesAndEmptySessionsDoNotInflateStrengthExperience() {
        var first = workout(daysAgo: 5)
        var duplicate = workout(daysAgo: 4)
        first.watchSessionID = UUID()
        duplicate.watchSessionID = first.watchSessionID
        var empty = workout(daysAgo: 2)
        empty.exercises = []
        let history = [first, duplicate, empty]
        let result = ATHLTHCoachStrengthIntelligence.snapshot(from: history, now: now)
        XCTAssertEqual(result.completedStrengthSessions, 1)
        XCTAssertEqual(result.strengthSessionsLastSevenDays, 1)
        XCTAssertEqual(result.completedWorkingSets, 3)
        XCTAssertFalse(result.exerciseSignals.contains { $0.recommendation == "review_small_increase" })
        let dated = ATHLTHUniversalCoachPolicy.datedStrengthEvidence(
            history: history, anchor: now, now: now)
        XCTAssertEqual(dated.sessions.count, 1)
        XCTAssertTrue(ATHLTHCoachStrengthIntelligence.review(
            workout: duplicate, history: [first], now: now)?.progressionReviewExercises.isEmpty == true)
    }

    func testDatedStrengthEvidenceRejectsReversedDatesAndWarmupOnly() {
        let valid = workout(daysAgo: 3)
        var invalid = valid
        invalid.endedAt = invalid.startedAt.addingTimeInterval(-1)
        var warmup = workout(daysAgo: 4)
        for i in warmup.exercises[0].sets.indices {
            warmup.exercises[0].sets[i].isWarmUp = true
        }
        let result = ATHLTHUniversalCoachPolicy.datedStrengthEvidence(
            history: [invalid, warmup, valid], anchor: now, now: now)
        XCTAssertEqual(result.sessions.count, 1)
        XCTAssertEqual(result.sessions.first?.sessions, ["Bench Press"])
    }

    func testNoHistoryDoesNotInventStrengthOrRecommendations() {
        let snapshot = ATHLTHCoachStrengthIntelligence.snapshot(from: [], now: now)
        XCTAssertFalse(snapshot.hasEvidence)
        XCTAssertEqual(snapshot.completedStrengthSessions, 0)
        XCTAssertTrue(snapshot.exerciseSignals.isEmpty)
        XCTAssertEqual(snapshot.recordedVolumeKg, 0)
    }

    func testOneRepMaxIsBoundedToActualRecordedExternalLoad() {
        XCTAssertEqual(
            ATHLTHCoachStrengthIntelligence.estimatedOneRepMax(weightKg: 60, reps: 10),
            80
        )
        XCTAssertNil(ATHLTHCoachStrengthIntelligence.estimatedOneRepMax(weightKg: 0, reps: 5))
        XCTAssertNil(ATHLTHCoachStrengthIntelligence.estimatedOneRepMax(weightKg: 60, reps: 20))
        XCTAssertNil(ATHLTHCoachStrengthIntelligence.estimatedOneRepMax(weightKg: .infinity, reps: 5))
        XCTAssertNil(ATHLTHCoachStrengthIntelligence.estimatedOneRepMax(weightKg: .greatestFiniteMagnitude, reps: 12))
    }

    func testTwoVerifiedSessionsPermitOnlyReviewNotAutomaticIncrease() {
        let history = [workout(daysAgo: 4), workout(daysAgo: 11)]
        let snapshot = ATHLTHCoachStrengthIntelligence.snapshot(from: history, now: now)
        XCTAssertEqual(snapshot.completedStrengthSessions, 2)
        XCTAssertEqual(snapshot.strengthSessionsLastSevenDays, 1)
        XCTAssertEqual(snapshot.completedWorkingSets, 6)
        XCTAssertEqual(snapshot.exerciseSignals.count, 1)
        XCTAssertEqual(snapshot.exerciseSignals[0].recommendation, "review_small_increase")
        XCTAssertEqual(snapshot.exerciseSignals[0].completedSessions, 2)
    }

    func testWarmupIgnoredAndLatestMissedTargetsBlockLoadIncrease() {
        let history = [
            workout(daysAgo: 3, reps: 5, includeWarmup: true),
            workout(daysAgo: 9, includeWarmup: true)
        ]
        let snapshot = ATHLTHCoachStrengthIntelligence.snapshot(from: history, now: now)
        XCTAssertEqual(snapshot.completedWorkingSets, 6)
        XCTAssertEqual(snapshot.exerciseSignals[0].recommendation, "hold_and_collect_evidence")
    }

    func testDifferentEquipmentDoesNotGenerateCrossExerciseIncrease() {
        let barbell = workout(daysAgo: 3)
        var dumbbell = workout(daysAgo: 10)
        dumbbell.exercises[0].exercise.equipment = ["dumbbell"]
        let snapshot = ATHLTHCoachStrengthIntelligence.snapshot(
            from: [barbell, dumbbell], now: now
        )
        XCTAssertEqual(snapshot.exerciseSignals.count, 2)
        XCTAssertFalse(snapshot.exerciseSignals.contains {
            $0.recommendation == "review_small_increase"
        })
    }

    func testMostRecentNearFailureVetoesStrengthIncrease() {
        var newest = workout(daysAgo: 3)
        for index in newest.exercises[0].sets.indices {
            newest.exercises[0].sets[index].rir = 0
        }
        let snapshot = ATHLTHCoachStrengthIntelligence.snapshot(
            from: [newest, workout(daysAgo: 10)], now: now
        )
        XCTAssertEqual(snapshot.exerciseSignals.first?.recommendation,
                       "hold_and_collect_evidence")
    }

    func testOldAndUnfinishedSessionsDoNotBecomeEvidence() {
        var unfinished = workout(daysAgo: 3)
        unfinished.endedAt = nil
        let snapshot = ATHLTHCoachStrengthIntelligence.snapshot(
            from: [workout(daysAgo: 65), unfinished],
            now: now
        )
        XCTAssertEqual(snapshot.completedStrengthSessions, 0)
        XCTAssertTrue(snapshot.exerciseSignals.isEmpty)
    }

    func testThreeFlatSessionsAcrossTwoWeeksFlagPlateauForReview() {
        let history = [
            workout(daysAgo: 1),
            workout(daysAgo: 9),
            workout(daysAgo: 19)
        ].map { log -> StrengthWorkoutLog in
            var copy = log
            for i in copy.exercises.indices {
                for j in copy.exercises[i].sets.indices {
                    copy.exercises[i].sets[j].plannedReps = nil
                }
            }
            return copy
        }
        let snapshot = ATHLTHCoachStrengthIntelligence.snapshot(from: history, now: now)
        XCTAssertEqual(snapshot.exerciseSignals.first?.trend, "plateau")
        XCTAssertEqual(snapshot.exerciseSignals.first?.recommendation, "review_plateau")
    }
}
