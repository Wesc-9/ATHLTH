import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHCoachStrengthComparableHistoryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 2_050_000_000)

    private func exercise(
        name: String = "Bench Press",
        equipment: [String] = ["barbell"],
        primaryMuscles: [String] = ["chest"],
        sets: [StrengthSetLog]? = nil
    ) -> StrengthExerciseLog {
        StrengthExerciseLog(
            id: UUID(),
            plannedExerciseID: nil,
            exercise: ExerciseSnapshot(
                name: name, instructions: [],
                primaryMuscles: primaryMuscles,
                secondaryMuscles: [],
                equipment: equipment,
                imageURL: nil
            ),
            sets: sets ?? [workingSet()],
            completedAt: now
        )
    }

    private func workingSet() -> StrengthSetLog {
        StrengthSetLog(
            id: UUID(),
            setNumber: 1,
            plannedReps: 8,
            plannedWeightKilograms: 60,
            completedReps: 8,
            completedWeightKilograms: 60,
            rpe: 8,
            completedAt: now,
            restSeconds: 90
        )
    }

    private func workout(
        daysAgo: Int,
        exercises: [StrengthExerciseLog],
        completed: Bool = true
    ) -> StrengthWorkoutLog {
        let date = now.addingTimeInterval(-Double(daysAgo) * 86_400)
        return StrengthWorkoutLog(
            id: UUID(),
            plannedSessionID: nil,
            watchSessionID: nil,
            captureDevice: .iPhone,
            trackingMode: .advanced,
            title: "Strength",
            startedAt: date,
            endedAt: completed ? date.addingTimeInterval(3_600) : nil,
            exercises: exercises,
            healthMetrics: LinkedHealthWorkoutMetrics(
                healthKitWorkoutUUID: nil,
                duration: nil,
                activeCalories: nil,
                averageHeartRate: nil,
                maxHeartRate: nil
            )
        )
    }

    @MainActor
    func testMuscleDoseCountsOnlyCompletedRecentRepetitionSets() {
        let row = exercise(name: "Row", primaryMuscles: ["rhomboids"])
        let bench = exercise(primaryMuscles: ["pectoralis major"])
        let current = workout(daysAgo: 1, exercises: [row, bench])
        let older = workout(daysAgo: 5, exercises: [bench])
        let history = [current, current, older, workout(daysAgo: 8, exercises: [row]),
                       workout(daysAgo: 2, exercises: [row], completed: false)]
        let dose = ATHLTHCoachStrengthComparableHistory.recentMuscleDose(history, now: now)
        XCTAssertEqual(dose.direct["Back"], 1)
        XCTAssertEqual(dose.direct["Chest"], 2)
        XCTAssertEqual(dose.recentDirect["Chest"], 1)
        XCTAssertNil(dose.direct["Biceps"])
    }

    func testMeasuredTimingRequiresIndependentRecordedSessions() {
        var first = workingSet()
        first.actualSetElapsedSeconds = 40
        first.actualRestAfterSeconds = 150
        var second = workingSet()
        second.setNumber = 2
        second.actualSetElapsedSeconds = 48
        let a = workout(daysAgo: 1, exercises: [exercise(sets: [first, second])])
        XCTAssertFalse(ATHLTHCoachStrengthComparableHistory.measuredTiming([a, a], now: now).hasEvidence)
        let b = workout(daysAgo: 3, exercises: [exercise(sets: [first, second])])
        let timing = ATHLTHCoachStrengthComparableHistory.measuredTiming([a, b], now: now)
        XCTAssertEqual(timing.secondsPerRep.values.first, 5.5)
        XCTAssertNil(timing.betweenSetSeconds)
    }

    func testLiveLoadReviewNeedsTwoComparableShortfalls() {
        var first = workingSet()
        first.completedReps = 6
        var second = workingSet()
        second.setNumber = 2
        second.completedReps = 7
        var next = workingSet()
        next.setNumber = 3
        next.completedAt = nil
        next.completedReps = nil
        next.completedWeightKilograms = nil
        XCTAssertTrue(ATHLTHCoachStrengthComparableHistory.shouldReviewLiveLoad(
            exercise(sets: [first, second, next]), next: next))
        second.completedReps = 8
        XCTAssertFalse(ATHLTHCoachStrengthComparableHistory.shouldReviewLiveLoad(
            exercise(sets: [first, second, next]), next: next))
    }

    func testMachineReviewRequiresComparableRecordedEffort() {
        var first = workingSet()
        first.loadKind = .resistanceLevel
        first.targetKind = .time
        first.plannedDurationSeconds = 120
        first.completedDurationSeconds = 120
        first.plannedResistanceLevel = 4
        first.completedResistanceLevel = 4
        first.plannedRPE = 6
        first.rpe = 8
        var second = workingSet()
        second.loadKind = first.loadKind
        second.targetKind = first.targetKind
        second.plannedDurationSeconds = first.plannedDurationSeconds
        second.completedDurationSeconds = first.completedDurationSeconds
        second.plannedResistanceLevel = first.plannedResistanceLevel
        second.completedResistanceLevel = first.completedResistanceLevel
        second.plannedRPE = first.plannedRPE
        second.rpe = first.rpe
        second.setNumber = 2
        var next = workingSet()
        next.loadKind = first.loadKind
        next.targetKind = first.targetKind
        next.plannedDurationSeconds = first.plannedDurationSeconds
        next.plannedResistanceLevel = first.plannedResistanceLevel
        next.plannedRPE = first.plannedRPE
        next.setNumber = 3
        next.completedAt = nil
        next.completedResistanceLevel = nil
        next.completedDurationSeconds = nil
        let rowing = exercise(name: "Rowing Machine", equipment: ["Rowing Machine"], sets: [first, second, next])
        XCTAssertTrue(ATHLTHCoachStrengthComparableHistory.shouldReviewLiveMachineEffort(rowing, next: next))
        second.completedResistanceLevel = 5
        XCTAssertFalse(ATHLTHCoachStrengthComparableHistory.shouldReviewLiveMachineEffort(
            exercise(name: "Rowing Machine", equipment: ["Rowing Machine"], sets: [first, second, next]), next: next))
    }

    func testMachineObservationUsesRecordedNotPlannedValuesAndExcludesWarmup() {
        var set = workingSet()
        set.loadKind = .resistanceLevel
        set.targetKind = .time
        set.plannedResistanceLevel = 2
        set.completedResistanceLevel = 5
        set.plannedDurationSeconds = 240
        set.completedDurationSeconds = 180
        set.completedDistanceMeters = 600
        set.rpe = 7
        var row = exercise(name: "Rowing Machine", equipment: ["Rowing Machine"], sets: [set])
        row.exercise.libraryExerciseID = UUID()
        let recorded = workout(daysAgo: 1, exercises: [row])
        let observed = ATHLTHCoachStrengthComparableHistory.recentMachineObservation(
            for: row.exercise, history: [recorded], now: now)
        XCTAssertEqual(observed?.level, 5)
        XCTAssertEqual(observed?.seconds, 180)
        XCTAssertEqual(observed?.meters, 600)
        XCTAssertEqual(observed?.effort, 7)
        var different = row.exercise
        different.libraryExerciseID = UUID()
        XCTAssertNil(ATHLTHCoachStrengthComparableHistory.recentMachineObservation(
            for: different, history: [recorded], now: now))
        row.sets[0].isWarmUp = true
        XCTAssertNil(ATHLTHCoachStrengthComparableHistory.recentMachineObservation(
            for: row.exercise, history: [workout(daysAgo: 1, exercises: [row])], now: now))
        XCTAssertNil(ATHLTHCoachStrengthComparableHistory.recentMachineObservation(
            for: row.exercise, history: [workout(daysAgo: 1, exercises: [row], completed: false)], now: now))
    }

    func testRecentExposureCountsOnlyCompletedMatchingSessionsInLastWeek() {
        let target = exercise()
        let history = [
            workout(daysAgo: 1, exercises: [exercise()]),
            workout(daysAgo: 2, exercises: [exercise(equipment: ["dumbbell"])]),
            workout(daysAgo: 3, exercises: [exercise()], completed: false),
            workout(daysAgo: 9, exercises: [exercise()])
        ]
        XCTAssertEqual(ATHLTHCoachStrengthComparableHistory.recentExposureCount(for: target.exercise, history: history, now: now), 1)
        XCTAssertNil(ATHLTHCoachStrengthComparableHistory.latestReview(history: [], now: now))
    }

    func testSameNameDifferentEquipmentCannotBecomeProgressionEvidence() {
        let target = exercise()
        let history = [
            workout(daysAgo: 1, exercises: [
                exercise(equipment: ["dumbbell"])
            ]),
            workout(daysAgo: 2, exercises: [
                exercise(name: " BENCH PRESS ", equipment: ["BARBELL"])
            ])
        ]
        let result = ATHLTHCoachStrengthComparableHistory.sessions(
            for: target, in: history, now: now
        )
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].exercise.exercise.equipment, ["BARBELL"])
    }

    func testDifferentMovementNeverMatchesEvenWithSameEquipment() {
        let result = ATHLTHCoachStrengthComparableHistory.sessions(
            for: exercise(),
            in: [workout(daysAgo: 1, exercises: [exercise(name: "Incline Bench Press")])],
            now: now
        )
        XCTAssertTrue(result.isEmpty)
    }

    func testWarmupSkippedTimedAndResistanceSetsAreNotWorkingEvidence() {
        var warmup = workingSet()
        warmup.isWarmUp = true
        var skipped = workingSet()
        skipped.completedAt = nil
        skipped.skippedAt = now
        var timed = workingSet()
        timed.targetKind = .time
        var resistance = workingSet()
        resistance.loadKind = .resistanceLevel
        var unloaded = workingSet()
        unloaded.recordsWeight = false
        var drop = workingSet()
        drop.effortSegments = [
            StrengthSetEffortSegment(
                reps: 4,
                weightKilograms: 60
            ),
            StrengthSetEffortSegment(
                reps: 4,
                weightKilograms: 45
            )
        ]

        for invalid in [warmup, skipped, timed, resistance, unloaded, drop] {
            XCTAssertFalse(
                ATHLTHCoachStrengthComparableHistory.isComparableWorkingSet(invalid)
            )
        }
        XCTAssertTrue(
            ATHLTHCoachStrengthComparableHistory.isComparableWorkingSet(workingSet())
        )
    }

    func testUnfinishedFutureAndStaleHistoryExcluded() {
        let target = exercise()
        let history = [
            workout(daysAgo: -1, exercises: [exercise()]),
            workout(daysAgo: 3, exercises: [exercise()], completed: false),
            workout(daysAgo: 60, exercises: [exercise()]),
            workout(daysAgo: 5, exercises: [exercise()])
        ]
        let result = ATHLTHCoachStrengthComparableHistory.sessions(
            for: target, in: history, now: now
        )
        XCTAssertEqual(result.count, 1)
    }

    func testDistinctSessionsAreOrderedAndBounded() {
        let workouts = (1...7).map {
            workout(daysAgo: $0, exercises: [exercise()])
        }
        let result = ATHLTHCoachStrengthComparableHistory.sessions(
            for: exercise(), in: workouts, now: now, limit: 3
        )
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(Set(result.map(\.workoutID)).count, 3)
        XCTAssertGreaterThan(result[0].date, result[1].date)
        XCTAssertGreaterThan(result[1].date, result[2].date)
    }

    func testCanonicalLibraryIdentityPreventsAccidentalMatching() {
        var original = exercise().exercise
        var variant = original
        let id = UUID()
        original.libraryExerciseID = id
        variant.libraryExerciseID = UUID()
        XCTAssertFalse(ATHLTHCoachStrengthComparableHistory.isSameExercise(
            original, variant
        ))
        variant.libraryExerciseID = nil
        XCTAssertFalse(ATHLTHCoachStrengthComparableHistory.isSameExercise(
            original, variant
        ))
        variant.libraryExerciseID = id
        variant.name = "Updated bench press label"
        variant.primaryMuscles = ["upper chest"]
        XCTAssertTrue(ATHLTHCoachStrengthComparableHistory.isSameExercise(
            original, variant
        ))
        XCTAssertEqual(
            ATHLTHCoachStrengthComparableHistory.identityKey(for: original),
            ATHLTHCoachStrengthComparableHistory.identityKey(for: variant)
        )
    }

    func testExplicitLoadBasisMustMatchAcrossSessions() {
        var total = exercise().exercise
        total.libraryExerciseID = UUID()
        total.coachLoadBasis = .totalKilograms
        var perHand = total
        perHand.coachLoadBasis = .kilogramsPerHand

        XCTAssertFalse(ATHLTHCoachStrengthComparableHistory.isSameExercise(
            total, perHand
        ))
        XCTAssertNotEqual(
            ATHLTHCoachStrengthComparableHistory.identityKey(for: total),
            ATHLTHCoachStrengthComparableHistory.identityKey(for: perHand)
        )

        perHand.coachLoadBasis = nil
        XCTAssertFalse(ATHLTHCoachStrengthComparableHistory.isSameExercise(
            total, perHand
        ))
        perHand.coachLoadBasis = .totalKilograms
        XCTAssertTrue(ATHLTHCoachStrengthComparableHistory.isSameExercise(
            total, perHand
        ))
    }

    func testMissingEquipmentCannotJustifyWeightIncrease() {
        let first = exercise(equipment: []).exercise
        let second = exercise(equipment: []).exercise
        XCTAssertFalse(ATHLTHCoachStrengthComparableHistory.isSameExercise(
            first, second
        ))
    }

    func testSkippedWorkingSetBlocksSuccessfulSessionEvidence() {
        var skipped = workingSet()
        skipped.completedAt = nil
        skipped.skippedAt = now
        let entry = exercise(sets: [workingSet(), workingSet(), skipped])
        XCTAssertNil(ATHLTHCoachStrengthComparableHistory.targetEvidence(
            for: entry
        ))
    }

    func testVeryHardEffortCannotSupportLoadIncrease() {
        var nearFailure = workingSet()
        nearFailure.rir = 0
        let entry = exercise(sets: [workingSet(), nearFailure])
        let result = ATHLTHCoachStrengthComparableHistory.targetEvidence(
            for: entry
        )
        XCTAssertEqual(result?.metAllTargets, false)
    }

    func testTwoSuccessfulSetsIncludeBothProvenanceIDs() {
        let first = workingSet()
        let second = workingSet()
        let result = ATHLTHCoachStrengthComparableHistory.targetEvidence(
            for: exercise(sets: [first, second]), minimumLoadKg: 60
        )
        XCTAssertEqual(result?.workingSetIDs.count, 2)
        XCTAssertEqual(result?.minimumRecordedWeightKg, 60)
        XCTAssertEqual(result?.metAllTargets, true)
    }

    func testFullySkippedLatestSessionIsStillVisibleAsVetoEvidence() {
        var skipped = workingSet()
        skipped.completedAt = nil
        skipped.skippedAt = now
        let prior = workout(daysAgo: 10, exercises: [
            exercise(sets: [workingSet(), workingSet()])
        ])
        let latest = workout(daysAgo: 1, exercises: [
            exercise(sets: [skipped, skipped])
        ])
        let sessions = ATHLTHCoachStrengthComparableHistory.sessions(
            for: exercise(), in: [prior, latest], now: now
        )
        XCTAssertEqual(sessions.count, 2)
        XCTAssertEqual(sessions.first?.workoutID, latest.id)
        XCTAssertNil(sessions.first.flatMap {
            ATHLTHCoachStrengthComparableHistory.targetEvidence(
                for: $0.exercise
            )
        })
    }

    func testRepeatedExerciseInOneWorkoutIsAmbiguous() {
        let repeated = workout(daysAgo: 1, exercises: [
            exercise(sets: [workingSet(), workingSet()]),
            exercise(sets: [workingSet(), workingSet()])
        ])
        let result = ATHLTHCoachStrengthComparableHistory.sessions(
            for: exercise(), in: [repeated], now: now
        )
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.isAmbiguous, true)
    }

    func testNoEvidenceWhenCurrentTargetIsTimedOrMachineResistance() {
        var timed = workingSet()
        timed.targetKind = .time
        var resistance = workingSet()
        resistance.loadKind = .resistanceLevel
        let history = [workout(daysAgo: 2, exercises: [exercise()])]
        for invalid in [timed, resistance] {
            XCTAssertTrue(
                ATHLTHCoachStrengthComparableHistory.sessions(
                    for: exercise(sets: [invalid]), in: history, now: now
                ).isEmpty
            )
        }
    }
    func testDuplicateHealthRecordingAndReversedDatesCannotSupportProgression() {
        let entry = exercise(sets: [workingSet(), workingSet()])
        var first = workout(daysAgo: 7, exercises: [entry])
        let healthID = UUID()
        first.healthMetrics.healthKitWorkoutUUID = healthID
        var duplicate = workout(daysAgo: 6, exercises: [entry])
        duplicate.healthMetrics.healthKitWorkoutUUID = healthID
        var invalid = workout(daysAgo: 1, exercises: [entry])
        invalid.endedAt = invalid.startedAt.addingTimeInterval(-1)
        let history = [first, duplicate, invalid]
        XCTAssertEqual(ATHLTHCoachStrengthComparableHistory.sessions(
            for: entry, in: history, now: now).count, 1)
        XCTAssertNil(ATHLTHCoachStrengthComparableHistory.nextRepetitionTarget(
            for: entry.exercise, history: history, sets: 2, reps: 8,
            allowAdditionalRep: true, now: now))
    }

    func testNextTargetUsesTwoComparableSessionsAndNeverIncreasesWeight() {
        var successful = workingSet()
        successful.completedReps = 9
        successful.rir = 2
        let entry = exercise(sets: [successful, successful])
        let first = workout(daysAgo: 7, exercises: [entry])
        let second = workout(daysAgo: 2, exercises: [entry])
        let history = [first, second]
        let target = ATHLTHCoachStrengthComparableHistory.nextRepetitionTarget(
            for: entry.exercise, history: history, sets: 2, reps: 8,
            allowAdditionalRep: true, now: now)
        XCTAssertEqual(target?.weightKg, 60)
        XCTAssertEqual(target?.reps, 9)
        XCTAssertEqual(target?.addedRep, true)
        let unchanged = ATHLTHCoachStrengthComparableHistory.nextRepetitionTarget(
            for: entry.exercise, history: history, sets: 2, reps: 8,
            allowAdditionalRep: false, now: now)
        XCTAssertEqual(unchanged?.reps, 8)
        XCTAssertNil(ATHLTHCoachStrengthComparableHistory.nextRepetitionTarget(
            for: entry.exercise, history: [first, first], sets: 2, reps: 8,
            allowAdditionalRep: true, now: now))
        var skipped = workingSet()
        skipped.completedAt = nil
        skipped.skippedAt = now
        let latest = workout(daysAgo: 1, exercises: [exercise(sets: [skipped, skipped])])
        XCTAssertNil(ATHLTHCoachStrengthComparableHistory.nextRepetitionTarget(
            for: entry.exercise, history: history + [latest], sets: 2, reps: 8,
            allowAdditionalRep: true, now: now))
    }

    @MainActor func testReplacementDoesNotTransferWeightOrMachineResistance() throws {
        var old = workingSet()
        old.completedAt = nil
        old.completedReps = nil
        old.completedWeightKilograms = nil
        old.plannedResistanceLevel = 6
        let replacement = exercise(name: "Dumbbell press", equipment: ["dumbbell"]).exercise
        let next = try XCTUnwrap(StrengthWorkoutStore.clearedReplacementSet(old, for: replacement))
        XCTAssertNil(next.plannedWeightKilograms)
        XCTAssertNil(next.plannedResistanceLevel)
        XCTAssertEqual(next.plannedReps, old.plannedReps)
        XCTAssertNil(StrengthWorkoutStore.clearedReplacementSet(workingSet(), for: replacement))
    }

}
