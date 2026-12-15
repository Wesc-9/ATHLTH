import Foundation

/// Local, read-only training intelligence for ATHLTH Coach.
/// Inspired by GymCoach's evidence-first training context, but operates only
/// on ATHLTH's existing on-device workout records. No AI, network or mutation.
enum ATHLTHCoachStrengthIntelligence {
    struct ExerciseSignal: Encodable, Equatable {
        let exercise: String
        let completedSessions: Int
        let mostRecentWorkingWeightKg: Double?
        let bestEstimatedOneRepMaxKg: Double?
        let trend: String
        let recommendation: String
        let evidence: String
    }

    struct Snapshot: Encodable, Equatable {
        let windowDays: Int
        let completedStrengthSessions: Int
        let strengthSessionsLastSevenDays: Int
        let completedWorkingSets: Int
        let recordedVolumeKg: Double
        let exerciseSignals: [ExerciseSignal]

        var hasEvidence: Bool { completedStrengthSessions > 0 }
        var summary: String {
            guard hasEvidence else {
                return ATHLTHLocalization.choose(
                    english: "No completed strength workouts found in the past \(windowDays) days.",
                    norwegian: "Ingen fullførte styrkeøkter funnet de siste \(windowDays) dagene."
                )
            }
            let base = ATHLTHLocalization.choose(
                english: "\(completedStrengthSessions) strength sessions in \(windowDays) days, \(strengthSessionsLastSevenDays) within the last seven days of that window, \(completedWorkingSets) completed weight-based working sets.",
                norwegian: "\(completedStrengthSessions) styrkeøkter på \(windowDays) dager, \(strengthSessionsLastSevenDays) innenfor de siste syv dagene av perioden, \(completedWorkingSets) fullførte vektbaserte arbeidssett."
            )
            guard let notable = exerciseSignals.first else { return base }
            let trendText: String
            switch notable.trend {
            case "improving":
                trendText = ATHLTHLocalization.choose(
                    english: "measurable progress", norwegian: "målbar fremgang"
                )
            case "plateau":
                trendText = ATHLTHLocalization.choose(
                    english: "no clear increase yet", norwegian: "ingen tydelig økning ennå"
                )
            default:
                trendText = ATHLTHLocalization.choose(
                    english: "more training data needed",
                    norwegian: "trenger flere økter for å vurdere utviklingen"
                )
            }
            let more = ATHLTHLocalization.choose(
                english: "Latest focus: \(notable.exercise) – \(trendText).",
                norwegian: "Siste analyse: \(notable.exercise) – \(trendText)."
            )
            return base + " " + more
        }
    }

    /// A descriptive review of actual recorded set targets, separate from
    /// any future prescription. Unknown data is not a failed target.
    struct WorkoutReview: Equatable {
        let completedSets: Int
        let metTargets: Int
        let belowTargets: Int
        let unverifiedSets: Int
        let skippedSets: Int
        let hardEffortSets: Int
        let progressionReviewExercises: [String]
    }

    static func review(workout: StrengthWorkoutLog, history: [StrengthWorkoutLog],
                       now: Date = Date()) -> WorkoutReview? {
        guard workout.isFinished, let end = workout.endedAt,
              workout.startedAt <= end, end <= now else { return nil }
        var completed = 0, met = 0, below = 0, unknown = 0, skipped = 0, hard = 0
        var ready: [String] = []
        let exercises = workout.exercises.filter { $0.isEmbeddedRunningInterval != true && !$0.isWarmUpExercise }
        let keys = Dictionary(grouping: exercises.compactMap { exercise -> (String, StrengthExerciseLog)? in
            guard let key = ATHLTHCoachStrengthComparableHistory.identityKey(for: exercise.exercise) else { return nil }
            return (key, exercise)
        }, by: { $0.0 })
        // Evaluate historical workouts as of their own completion, not using
        // later records or a second imported copy of the current workout.
        let originalHealthID = workout.healthMetrics.healthKitWorkoutUUID
        let originalWatchID = workout.watchSessionID
        let earlier = history.filter {
            $0.id != workout.id &&
                (originalHealthID == nil || $0.healthMetrics.healthKitWorkoutUUID != originalHealthID) &&
                (originalWatchID == nil || $0.watchSessionID != originalWatchID) &&
                ($0.endedAt ?? $0.startedAt) < end
        }
        for exercise in exercises {
            skipped += max(0, exercise.auditedSkippedSets)
            for set in exercise.sets where set.countsTowardTrainingLoad && set.skippedAt == nil {
                completed += 1
                if set.rpe.map({ $0.isFinite && $0 >= 9 }) == true ||
                    set.rir.map({ $0.isFinite && $0 <= 1 }) == true { hard += 1 }
                var checks: [Bool] = []
                var missing = false
                if let target = set.plannedReps, target > 0 {
                    if let actual = set.resolvedCompletedReps, actual >= 0 { checks.append(actual >= target) }
                    else { missing = true }
                }
                if let target = set.plannedDurationSeconds, target > 0 {
                    if let actual = set.resolvedCompletedDurationSeconds, actual >= 0 { checks.append(actual >= target) }
                    else { missing = true }
                }
                if let target = set.plannedWeightKilograms, target.isFinite, target > 0, set.recordsWeight != false {
                    if set.effortSegments?.isEmpty == false { missing = true }
                    else if let actual = set.completedWeightKilograms, actual.isFinite, actual >= 0 { checks.append(actual + 0.01 >= target) }
                    else { missing = true }
                }
                if let target = set.plannedResistanceLevel, target > 0 {
                    if let actual = set.completedResistanceLevel, actual >= 0 { checks.append(actual >= target) }
                    else { missing = true }
                }
                if missing || checks.isEmpty { unknown += 1 }
                else if checks.allSatisfy({ $0 }) { met += 1 }
                else { below += 1 }
            }
            guard let key = ATHLTHCoachStrengthComparableHistory.identityKey(for: exercise.exercise),
                  keys[key]?.count == 1,
                  let current = ATHLTHCoachStrengthComparableHistory.targetEvidence(for: exercise),
                  current.metAllTargets,
                  exercise.auditedSkippedSets == 0 else { continue }
            let previous = ATHLTHCoachStrengthComparableHistory.sessions(for: exercise, in: earlier, now: end, limit: 1)
            guard let last = previous.first, !last.isAmbiguous,
                  let lastEvidence = ATHLTHCoachStrengthComparableHistory.targetEvidence(for: last.exercise) else { continue }
            let result = ATHLTHCoachStrengthDecision.assess(evidence: [
                .init(workoutID: workout.id, date: end, workingSetIDs: current.workingSetIDs,
                      minimumWorkingWeightKg: current.minimumRecordedWeightKg, metTargets: current.metAllTargets),
                .init(workoutID: last.workoutID, date: last.date, workingSetIDs: lastEvidence.workingSetIDs,
                      minimumWorkingWeightKg: lastEvidence.minimumRecordedWeightKg, metTargets: lastEvidence.metAllTargets)
            ], prescribedLoadKg: current.minimumRecordedWeightKg)
            if result.action == .reviewSmallIncrease { ready.append(exercise.exercise.name) }
        }
        return WorkoutReview(completedSets: completed, metTargets: met, belowTargets: below,
            unverifiedSets: unknown, skippedSets: skipped, hardEffortSets: hard,
            progressionReviewExercises: ready)
    }

    private struct SetEvidence {
        let actualWeight: Double?
        let actualReps: Int?
        let estimatedOneRepMax: Double?
        let metPlannedTarget: Bool?
    }

    private struct SessionEvidence {
        let id: UUID
        let date: Date
        let load: Double?
        let minimumRecordedWorkingLoad: Double?
        let oneRepMax: Double?
        let verifiedTargetSuccess: Bool
        let workingSetIDs: [UUID]
        let workingSets: Int
    }

    /// Conservative Epley estimate for recorded external loads only.
    /// Excludes unweighted exercises and sets outside 1...12 repetitions;
    /// neither cardio samples nor manually entered resistance levels are 1RM.
    static func estimatedOneRepMax(weightKg: Double, reps: Int) -> Double? {
        guard weightKg.isFinite, weightKg > 0,
              (1...12).contains(reps) else { return nil }
        let value = weightKg * (1 + Double(reps) / 30)
        let rounded = (value * 10).rounded() / 10
        return rounded.isFinite ? rounded : nil
    }

    static func snapshot(
        from history: [StrengthWorkoutLog],
        now: Date = Date(),
        maxExercises: Int = 10,
        windowDays: Int = 56
    ) -> Snapshot {
        let days = min(max(windowDays, 1), 56)
        let start = now.addingTimeInterval(-Double(days) * 86_400)
        let recentCutoff = now.addingTimeInterval(-7 * 86_400)
        let completed = ATHLTHCoachStrengthComparableHistory.independentCompletedWorkouts(
            history, now: now, earliest: start)
        var grouped: [String: (display: String, entries: [SessionEvidence])] = [:]
        var totalSets = 0
        var totalVolume = 0.0

        for log in completed {
            let day = log.endedAt ?? log.startedAt
            let eligible = log.exercises.filter { $0.isEmbeddedRunningInterval != true && !$0.isWarmUpExercise }
            let counts = Dictionary(grouping: eligible.compactMap { ATHLTHCoachStrengthComparableHistory.identityKey(for: $0.exercise) }, by: { $0 })
            for exercise in eligible {
                guard let key = ATHLTHCoachStrengthComparableHistory
                    .identityKey(for: exercise.exercise) else { continue }
                let sets = exercise.sets.filter {
                    $0.countsTowardTrainingLoad &&
                        $0.resolvedLoadKind == .weightKilograms
                }
                // An unresolved or skipped latest prescription must still
                // appear in the timeline and veto stale load increases.
                guard !sets.isEmpty || exercise.auditedSkippedSets > 0 ||
                    exercise.sets.contains(where: { $0.plannedReps != nil || $0.plannedWeightKilograms != nil }) else { continue }
                totalSets += sets.count
                totalVolume += sets.map(\.volumeKilograms).filter { $0.isFinite && $0 > 0 }.reduce(0, +)
                let evidence = sets.map(setEvidence)
                let valid = evidence.compactMap(\.estimatedOneRepMax).max()
                let latestLoad = evidence.compactMap(\.actualWeight).max()
                // All Coach surfaces use the same verified working-set
                // evidence. Never let a skipped set or an equipment variant
                // create a contradictory progression signal.
                let reviewed = ATHLTHCoachStrengthComparableHistory
                    .targetEvidence(for: exercise)
                let item = SessionEvidence(
                    id: log.id, date: day, load: latestLoad,
                    minimumRecordedWorkingLoad: reviewed?.minimumRecordedWeightKg,
                    oneRepMax: valid,
                    verifiedTargetSuccess: reviewed?.metAllTargets == true && counts[key]?.count == 1,
                    workingSetIDs: reviewed?.workingSetIDs ?? [],
                    workingSets: sets.count
                )
                if grouped[key] == nil {
                    grouped[key] = (display: String(exercise.exercise.name.prefix(100)), entries: [])
                }
                grouped[key]?.entries.append(item)
            }
        }

        let entries: [(date: Date, signal: ExerciseSignal)] = grouped.values.compactMap { group in
            var observedSessionIDs = Set<UUID>()
            let records = group.entries
                .sorted { $0.date > $1.date }
                .filter { observedSessionIDs.insert($0.id).inserted }
            guard let latest = records.first else { return nil }
            let best = records.compactMap(\.oneRepMax).max()
            let qualified = records.filter { $0.oneRepMax != nil }
            let trend: String
            if qualified.count >= 3,
               let oldest = qualified.last, let first = qualified.first,
               let earlier = oldest.oneRepMax, let latest = first.oneRepMax,
               first.date.timeIntervalSince(oldest.date) >= 14 * 86_400,
               latest <= earlier * 1.02 {
                trend = "plateau"
            } else if qualified.count >= 2,
                      let oldest = qualified.last?.oneRepMax,
                      let newest = qualified.first?.oneRepMax,
                      newest >= oldest * 1.025 {
                trend = "improving"
            } else {
                trend = "insufficient_evidence"
            }

            let recommendation: String
            let evidenceText: String
            let decision = ATHLTHCoachStrengthDecision.assess(
                evidence: records.prefix(2).map {
                    ATHLTHCoachStrengthDecision.Evidence(
                        workoutID: $0.id,
                        date: $0.date,
                        workingSetIDs: $0.workingSetIDs,
                        minimumWorkingWeightKg: $0.minimumRecordedWorkingLoad ?? 0,
                        metTargets: $0.verifiedTargetSuccess
                    )
                },
                prescribedLoadKg: latest.minimumRecordedWorkingLoad ?? 0
            )
            if decision.action == .reviewSmallIncrease {
                recommendation = "review_small_increase"
                evidenceText = "Two comparable, completed sessions met their working-set targets; any increase requires athlete approval."
            } else if trend == "plateau" {
                recommendation = "review_plateau"
                evidenceText = "No clear estimated strength increase across at least three sessions spanning two weeks; review fatigue, load, technique and goals."
            } else {
                recommendation = "hold_and_collect_evidence"
                evidenceText = "Keep planned training unless individual targets and recovery justify changing it."
            }
            return (
                date: latest.date,
                signal: ExerciseSignal(
                    exercise: group.display,
                    completedSessions: Set(records.map(\.id)).count,
                    mostRecentWorkingWeightKg: latest.load,
                    bestEstimatedOneRepMaxKg: best,
                    trend: trend,
                    recommendation: recommendation,
                    evidence: evidenceText
                )
            )
        }
        let sorted = entries.sorted {
            $0.date == $1.date
                ? $0.signal.exercise < $1.signal.exercise
                : $0.date > $1.date
        }
        return Snapshot(
            windowDays: days,
            completedStrengthSessions: completed.filter(ATHLTHCoachStrengthComparableHistory.hasWorkingSetExposure).count,
            strengthSessionsLastSevenDays: completed.filter {
                ($0.endedAt ?? $0.startedAt) >= recentCutoff &&
                    ATHLTHCoachStrengthComparableHistory.hasWorkingSetExposure($0)
            }.count,
            completedWorkingSets: totalSets,
            recordedVolumeKg: (totalVolume * 10).rounded() / 10,
            exerciseSignals: Array(sorted.prefix(min(max(maxExercises, 0), 12)).map(\.signal))
        )
    }

    private static func setEvidence(_ set: StrengthSetLog) -> SetEvidence {
        let values: [(weight: Double, reps: Int)]
        if let segments = set.effortSegments, !segments.isEmpty {
            values = segments.compactMap { segment in
                guard let w = segment.weightKilograms, w.isFinite, w > 0,
                      let reps = segment.reps, reps > 0 else { return nil }
                return (w, reps)
            }
        } else if let w = set.completedWeightKilograms, w.isFinite, w > 0,
                  let reps = set.resolvedCompletedReps, reps > 0 {
            values = [(w, reps)]
        } else {
            values = []
        }
        let weight = values.map { $0.weight }.max()
        let maxEstimate = values.compactMap {
            estimatedOneRepMax(weightKg: $0.weight, reps: $0.reps)
        }.max()
        let met: Bool?
        if let targetWeight = set.plannedWeightKilograms,
           targetWeight.isFinite, targetWeight > 0,
           let targetReps = set.plannedReps, targetReps > 0 {
            met = !values.isEmpty &&
                (set.resolvedCompletedReps ?? 0) >= targetReps &&
                values.allSatisfy { $0.weight >= targetWeight }
        } else {
            met = nil
        }
        return SetEvidence(
            actualWeight: weight,
            actualReps: set.resolvedCompletedReps,
            estimatedOneRepMax: maxEstimate,
            metPlannedTarget: met
        )
    }
}

