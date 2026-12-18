import Foundation

/// Read-only, deterministic exercise-history boundary for ATHLTH Coach.
///
/// This is shared by the live strength progression hint and the future
/// cross-app Coach decision engine. It never mutates workouts or plans.
/// Missing exercise identity/load provenance must not become permission
/// to treat unrelated exercises or apparatus weights as equivalent.
enum ATHLTHCoachStrengthComparableHistory {
    struct Session {
        let workoutID: UUID
        let date: Date
        let exercise: StrengthExerciseLog
        /// More than one matching exercise in this workout is ambiguous.
        let isAmbiguous: Bool
    }

    /// The snapshot does not contain a stable exercise-catalog identifier.
    /// `plannedExerciseID` identifies a planned entry, not necessarily the
    /// underlying reusable library exercise. Until catalog-ID provenance is
    /// persisted for live logs, use conservative movement/equipment matching.
    private struct Signature: Equatable {
        let libraryExerciseID: UUID?
        let loadBasis: ATHLTHStrengthLoadBasis?
        let name: String
        let equipment: [String]
        let primaryMuscles: [String]

        init(_ snapshot: ExerciseSnapshot) {
            libraryExerciseID = snapshot.libraryExerciseID
            loadBasis = snapshot.coachLoadBasis
            name = Self.normalized(snapshot.name)
            equipment = Self.normalizedSet(snapshot.equipment)
            primaryMuscles = Self.normalizedSet(snapshot.primaryMuscles)
        }

        private static func normalized(_ value: String) -> String {
            value
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        private static func normalizedSet(_ values: [String]) -> [String] {
            Array(Set(values.map(normalized).filter { !$0.isEmpty })).sorted()
        }

        func matches(_ other: Signature) -> Bool {
            guard !equipment.isEmpty, !other.equipment.isEmpty else { return false }
            let reviewedAlias: Bool
            if let lhs = libraryExerciseID, let rhs = other.libraryExerciseID {
                reviewedAlias = ATHLTHExerciseReferenceResolver.areReviewedAliases(lhs, rhs)
            } else {
                reviewedAlias = false
            }
            guard equipment == other.equipment || reviewedAlias else { return false }
            // A known load basis must match on both sides; one unknown
            // record cannot be assumed to use the same per-hand/total kg.
            if loadBasis != nil || other.loadBasis != nil {
                guard loadBasis == other.loadBasis else { return false }
            }
            // The canonical library ID is authoritative when present on both
            // sides. Renaming an exercise does not create a different exercise.
            // A single missing ID can never be guessed from name alone.
            if libraryExerciseID != nil || other.libraryExerciseID != nil {
                // Catalog identity is authoritative. Muscle labels and the
                // display name can change over time without splitting history.
                return libraryExerciseID != nil &&
                    (libraryExerciseID == other.libraryExerciseID || reviewedAlias)
            }
            guard !name.isEmpty, name == other.name else { return false }
            // For legacy records without an ID, explicit muscle conflicts
            // are a conservative reason not to merge separate exercises.
            if !primaryMuscles.isEmpty && !other.primaryMuscles.isEmpty {
                return primaryMuscles == other.primaryMuscles
            }
            return true
        }
    }

    /// Use this single provenance check across both the live Coach and
    /// scheduled-plan Coach. It compares identity and load-equipment semantics.
    static func isSameExercise(
        _ lhs: ExerciseSnapshot,
        _ rhs: ExerciseSnapshot
    ) -> Bool {
        Signature(lhs).matches(Signature(rhs))
    }

    /// Stable grouping key for Coach trend summaries and plan suggestions.
    /// Different equipment always means different evidence, even when
    /// exercises share the same visible name or catalog ID.
    static func identityKey(for exercise: ExerciseSnapshot) -> String? {
        let signature = Signature(exercise)
        guard !signature.equipment.isEmpty else { return nil }
        let identity = signature.libraryExerciseID?.uuidString ??
            ("legacy:" + signature.name)
        guard !identity.isEmpty else { return nil }
        let legacyMuscleKey = signature.libraryExerciseID == nil
            ? "|" + signature.primaryMuscles.joined(separator: ",")
            : ""
        let basisKey = signature.loadBasis.map { "|" + $0.rawValue } ?? ""
        return identity + "|" + signature.equipment.joined(separator: ",") +
            legacyMuscleKey + basisKey
    }

    struct TargetEvidence {
        let workingSetIDs: [UUID]
        let maximumRecordedWeightKg: Double
        let minimumRecordedWeightKg: Double
        let metAllTargets: Bool
    }

    /// A verified session must contain at least two recorded working sets,
    /// not skipped or warm-up sets, and every one must meet prescribed reps
    /// and weight. Very hard RPE/RIR scores prevent automatic weight review.
    /// Missing effort scores do not become invented RIR values.
    static func targetEvidence(
        for exercise: StrengthExerciseLog,
        minimumLoadKg: Double? = nil
    ) -> TargetEvidence? {
        // A skipped/unresolved prescribed working set is not success.
        let prescribed = exercise.sets.filter {
            $0.isWarmUp != true &&
            $0.plannedSetType != .warmUp &&
            $0.hybridPhaseKind == nil
        }
        let working = prescribed.filter(\.countsTowardTrainingLoad)
        guard exercise.isEmbeddedRunningInterval != true,
              exercise.auditedSkippedSets == 0,
              exercise.groupStyle != .dropSet,
              prescribed.count >= 2,
              prescribed.count == working.count,
              minimumLoadKg.map({ $0.isFinite && $0 > 0 }) ?? true else {
            return nil
        }
        var weights: [Double] = []
        var allMet = true
        for set in working {
            guard isComparableWorkingSet(set),
                  let actualWeight = set.completedWeightKilograms,
                  let targetWeight = set.plannedWeightKilograms,
                  targetWeight.isFinite, targetWeight > 0,
                  let actualReps = set.resolvedCompletedReps,
                  let targetReps = set.plannedReps,
                  targetReps > 0 else {
                allMet = false
                break
            }
            if actualReps < targetReps ||
                actualWeight + 0.01 < targetWeight ||
                (minimumLoadKg.map { actualWeight + 0.01 < $0 } ?? false) ||
                (set.rpe.map { !$0.isFinite || $0 > 9 } ?? false) ||
                (set.rir.map { !$0.isFinite || $0 < 1 } ?? false) {
                allMet = false
            }
            weights.append(actualWeight)
        }
        guard !weights.isEmpty else { return nil }
        return TargetEvidence(
            workingSetIDs: working.map(\.id),
            maximumRecordedWeightKg: weights.max() ?? 0,
            minimumRecordedWeightKg: weights.min() ?? 0,
            metAllTargets: allMet && weights.count == working.count
        )
    }

    /// One completed HealthKit recording is one exposure even if imported
    /// under different local IDs. Validate chronology before deduplicating.
    static func independentCompletedWorkouts(
        _ history: [StrengthWorkoutLog], now: Date, earliest: Date
    ) -> [StrengthWorkoutLog] {
        var localIDs = Set<UUID>()
        var healthIDs = Set<UUID>()
        var watchIDs = Set<UUID>()
        return history.filter { log in
            guard log.isFinished, let end = log.endedAt,
                  log.startedAt.timeIntervalSince1970.isFinite,
                  end.timeIntervalSince1970.isFinite else { return false }
            return log.startedAt <= end && end <= now && end >= earliest
        }.sorted {
            ($0.endedAt ?? $0.startedAt) > ($1.endedAt ?? $1.startedAt)
        }.filter { log in
            guard !localIDs.contains(log.id) else { return false }
            if let healthID = log.healthMetrics.healthKitWorkoutUUID,
               healthIDs.contains(healthID) { return false }
            if let watchID = log.watchSessionID, watchIDs.contains(watchID) { return false }
            if let healthID = log.healthMetrics.healthKitWorkoutUUID { healthIDs.insert(healthID) }
            if let watchID = log.watchSessionID { watchIDs.insert(watchID) }
            localIDs.insert(log.id)
            return true
        }
    }

    /// Count actual working-set exposure separately from the progression
    /// timeline, which must retain skipped/latest failed prescriptions.
    static func hasWorkingSetExposure(_ log: StrengthWorkoutLog) -> Bool {
        log.exercises.contains { exercise in
            exercise.isEmbeddedRunningInterval != true && !exercise.isWarmUpExercise &&
                exercise.sets.contains {
                    $0.countsTowardTrainingLoad && $0.isWarmUp != true &&
                        $0.plannedSetType != .warmUp
                }
        }
    }

    /// Actual recent exposures, not planned work. Unknown identities do
    /// not get merged; skipped and warm-up sets do not count as exposure.
    static func recentExposureCount(for snapshot: ExerciseSnapshot, history: [StrengthWorkoutLog],
                                    now: Date = Date()) -> Int {
        independentCompletedWorkouts(history, now: now, earliest: now.addingTimeInterval(-7 * 86_400))
            .filter { workout in
                workout.exercises.contains { exercise in
                    isSameExercise(snapshot, exercise.exercise) && !exercise.isWarmUpExercise &&
                    exercise.isEmbeddedRunningInterval != true &&
                    exercise.sets.contains { $0.countsTowardTrainingLoad && $0.isWarmUp != true && $0.plannedSetType != .warmUp }
                }
            }.count
    }

    /// Observed repetitions-based working sets, not a muscle-growth or
    /// readiness measurement. Direct and indirect dose are kept separate.
    struct MuscleDose: Equatable {
        var direct: [String: Int] = [:]
        var indirect: [String: Int] = [:]
        var recentDirect: [String: Int] = [:]
        var recentIndirect: [String: Int] = [:]

        func penalty(primary: Set<String>, secondary: Set<String>) -> Int {
            let primaryCost = primary.map { muscle in
                min(12, recentDirect[muscle, default: 0] * 2 + recentIndirect[muscle, default: 0])
                    + min(6, max(0, direct[muscle, default: 0] - 6))
            }.max() ?? 0
            let secondaryCost = secondary.subtracting(primary).map { muscle in
                min(6, recentDirect[muscle, default: 0] + recentIndirect[muscle, default: 0] / 2)
            }.max() ?? 0
            return primaryCost + secondaryCost
        }
    }

    static func doseMuscleKeys(_ tags: [String]) -> Set<String> {
        let groups: Set<String> = ["Legs", "Glutes", "Chest", "Back", "Shoulders", "Biceps", "Triceps", "Core"]
        let primary = ATHLTHExerciseReferenceResolver.key(tags.joined(separator: " "))
        return ATHLTHUniversalCoachPolicy.selectedMuscleMatches(primary, groups: groups)
    }

    static func recentMuscleDose(_ history: [StrengthWorkoutLog], now: Date = Date()) -> MuscleDose {
        var dose = MuscleDose()
        let week = now.addingTimeInterval(-7 * 86_400)
        let recent = now.addingTimeInterval(-2 * 86_400)
        for workout in independentCompletedWorkouts(history, now: now, earliest: week) {
            let isRecent = (workout.endedAt ?? workout.startedAt) >= recent
            var seen = Set<UUID>()
            for exercise in workout.exercises where !exercise.isWarmUpExercise && exercise.isEmbeddedRunningInterval != true {
                let primary = doseMuscleKeys(exercise.exercise.primaryMuscles)
                let secondary = doseMuscleKeys(exercise.exercise.secondaryMuscles ?? []).subtracting(primary)
                let count = exercise.sets.filter { set in
                    guard set.countsTowardTrainingLoad, set.isWarmUp != true,
                          set.plannedSetType != .warmUp, set.hybridPhaseKind == nil,
                          set.resolvedTargetKind == .reps, (set.resolvedCompletedReps ?? 0) > 0 else { return false }
                    return seen.insert(set.id).inserted
                }.count
                guard count > 0 else { continue }
                for muscle in primary {
                    dose.direct[muscle, default: 0] += count
                    if isRecent { dose.recentDirect[muscle, default: 0] += count }
                }
                for muscle in secondary {
                    dose.indirect[muscle, default: 0] += count
                    if isRecent { dose.recentIndirect[muscle, default: 0] += count }
                }
            }
        }
        return dose
    }

    /// Small continuity preference from the latest unambiguous recorded
    /// target success, not an inference of regional muscle hypertrophy.
    static func successfulExerciseKeys(_ history: [StrengthWorkoutLog], now: Date = Date()) -> Set<String> {
        var examined = Set<String>()
        var successful = Set<String>()
        for workout in independentCompletedWorkouts(history, now: now, earliest: now.addingTimeInterval(-28 * 86_400)) {
            let grouped = Dictionary(grouping: workout.exercises.compactMap { exercise -> (String, StrengthExerciseLog)? in
                guard !exercise.isWarmUpExercise, exercise.isEmbeddedRunningInterval != true,
                      let key = identityKey(for: exercise.exercise) else { return nil }
                return (key, exercise)
            }, by: { $0.0 })
            for (key, entries) in grouped where examined.insert(key).inserted {
                if entries.count == 1, targetEvidence(for: entries[0].1)?.metAllTargets == true {
                    successful.insert(key)
                }
            }
        }
        return successful
    }

    /// Timing is an estimate from recorded measurements, not a prescription.
    /// Do not alter the canonical player clock, rest targets or saved plan.
    struct TimingProfile {
        var secondsPerRep: [String: Double] = [:]
        var betweenSetSeconds: Double?
        var transitionSeconds: Double?

        var hasEvidence: Bool {
            !secondsPerRep.isEmpty || betweenSetSeconds != nil || transitionSeconds != nil
        }
    }

    static func measuredTiming(_ history: [StrengthWorkoutLog], now: Date = Date()) -> TimingProfile {
        let recent = independentCompletedWorkouts(history, now: now,
            earliest: now.addingTimeInterval(-56 * 86_400))
        var rates: [String: [Double]] = [:]
        var rateSessions: [String: Set<UUID>] = [:]
        var rests: [Double] = [], transitions: [Double] = []
        var restSessions = Set<UUID>(), transitionSessions = Set<UUID>()
        for workout in recent.prefix(24) {
            var seen = Set<UUID>()
            for exercise in workout.exercises where !exercise.isWarmUpExercise &&
                exercise.isEmbeddedRunningInterval != true && exercise.groupID == nil && exercise.groupStyle == nil {
                let work = exercise.sets.filter { set in
                    set.countsTowardTrainingLoad && set.isWarmUp != true &&
                    set.plannedSetType != .warmUp && set.hybridPhaseKind == nil &&
                    set.resolvedTargetKind == .reps && set.effortSegments?.isEmpty != false &&
                    (set.resolvedCompletedReps ?? 0) > 0 && seen.insert(set.id).inserted
                }.sorted { ($0.completedAt ?? .distantPast) < ($1.completedAt ?? .distantPast) }
                if let key = identityKey(for: exercise.exercise) {
                    for set in work {
                        guard let elapsed = set.actualSetElapsedSeconds, elapsed.isFinite,
                              (5...180).contains(elapsed), let reps = set.resolvedCompletedReps,
                              (3...30).contains(reps) else { continue }
                        let rate = elapsed / Double(reps)
                        guard (1...12).contains(rate) else { continue }
                        rates[key, default: []].append(rate)
                        rateSessions[key, default: []].insert(workout.id)
                    }
                }
                // Final-set rest and transition may describe the same time.
                // Only use explicitly measured intervals, never planned values.
                for set in work.dropLast() {
                    if let seconds = set.actualRestAfterSeconds, seconds.isFinite,
                       (15...600).contains(seconds) {
                        rests.append(seconds)
                        restSessions.insert(workout.id)
                    }
                }
                if !work.isEmpty, exercise.isCompleted,
                   let seconds = exercise.transitionToNextExerciseSeconds, seconds.isFinite,
                   (5...600).contains(seconds) {
                    transitions.append(seconds)
                    transitionSessions.insert(workout.id)
                }
            }
        }
        func median(_ values: [Double]) -> Double? {
            guard values.count >= 4 else { return nil }
            let sorted = values.sorted()
            let middle = sorted.count / 2
            return sorted.count.isMultiple(of: 2)
                ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
        }
        var result = TimingProfile()
        for (key, values) in rates where (rateSessions[key]?.count ?? 0) >= 2 {
            result.secondsPerRep[key] = median(values)
        }
        if restSessions.count >= 2 { result.betweenSetSeconds = median(rests) }
        if transitionSessions.count >= 2 { result.transitionSeconds = median(transitions) }
        return result
    }

    /// A second estimate for conventional strength only. Never shorten
    /// planned rest or add transition time twice. Unsupported group clocks
    /// and mixed sessions retain the standard estimator.
    static func personalizedSeconds(_ blocks: [WorkoutTemplateBlock], timing: TimingProfile) -> Double? {
        guard timing.hasEvidence, !blocks.isEmpty, !blocks.exceedsExecutionLimit,
              blocks.allSatisfy({ $0.groupID == nil && $0.groupKind == nil && $0.kind != .run }),
              let baseline = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks) else { return nil }
        let steps = blocks.expandedForExecution()
        var delta = 0.0
        var usedEvidence = false
        for (index, step) in steps.enumerated() {
            if step.kind == .exercise, step.resolvedPhase == .main,
               step.durationSeconds == nil, let reps = step.repetitions, reps > 0,
               let snapshot = step.exerciseSnapshot, let key = identityKey(for: snapshot),
               let rate = timing.secondsPerRep[key] {
                delta += Double(reps) * (rate - 4)
                usedEvidence = true
            }
            if step.kind == .rest, let planned = step.durationSeconds, index > 0,
               steps.indices.contains(index + 1), steps[index - 1].kind == .exercise,
               steps[index + 1].kind == .exercise,
               steps[index - 1].resolvedPhase == .main, steps[index + 1].resolvedPhase == .main {
                let same = steps[index - 1].exerciseSnapshot.flatMap { a in
                    steps[index + 1].exerciseSnapshot.map { isSameExercise(a, $0) }
                } ?? false
                if let measured = same ? timing.betweenSetSeconds : timing.transitionSeconds {
                    delta += max(0, measured - planned)
                    usedEvidence = true
                }
            }
        }
        // Keep an estimate bounded; incomplete logs are not exact time data.
        guard usedEvidence else { return nil }
        return max(baseline * 0.75, min(baseline * 1.5, baseline + delta))
    }

    /// Nonintrusive advice for the next conventional set after two
    /// comparable shortfalls. No automatic weight change or invented plates.
    static func shouldReviewLiveLoad(_ exercise: StrengthExerciseLog, next: StrengthSetLog) -> Bool {
        guard exercise.groupID == nil, exercise.groupStyle == nil,
              !exercise.isWarmUpExercise, exercise.isEmbeddedRunningInterval != true,
              next.skippedAt == nil, !next.isCompleted, next.isWarmUp != true,
              next.plannedSetType != .warmUp, next.resolvedTargetKind == .reps,
              next.resolvedLoadKind == .weightKilograms,
              let target = next.plannedReps, target > 0,
              let load = next.plannedWeightKilograms, load.isFinite, load > 0 else { return false }
        let prior = exercise.sets.filter {
            $0.setNumber < next.setNumber && $0.isWarmUp != true && $0.plannedSetType != .warmUp
        }.sorted { $0.setNumber > $1.setNumber }.prefix(2)
        return prior.count == 2 && prior.allSatisfy {
            isComparableWorkingSet($0) && $0.plannedReps == target &&
                ATHLTHLiveStrengthReview.belowRepTarget(target: target, load: load,
                    actualReps: $0.resolvedCompletedReps, actualLoad: $0.completedWeightKilograms)
        }
    }

    /// An observed same-session mismatch can prompt a review. Machine
    /// resistance is not kilograms, and a damper level is not intensity.
    /// Do not compare different machines, mixed effort segments or missing RPE.
    static func shouldReviewLiveMachineEffort(_ exercise: StrengthExerciseLog,
                                              next: StrengthSetLog) -> Bool {
        guard exercise.groupID == nil, exercise.groupStyle == nil,
              !exercise.isWarmUpExercise, exercise.isEmbeddedRunningInterval != true,
              next.skippedAt == nil, !next.isCompleted, next.isWarmUp != true,
              next.plannedSetType != .warmUp, next.resolvedTargetKind == .time,
              next.resolvedLoadKind == .resistanceLevel,
              let level = next.plannedResistanceLevel, (1...10).contains(level),
              let effort = next.plannedRPE, effort.isFinite, (1...8).contains(effort),
              let duration = next.plannedDurationSeconds, duration > 0 else { return false }
        let prior = exercise.sets.filter {
            $0.setNumber < next.setNumber && $0.isWarmUp != true && $0.plannedSetType != .warmUp
        }.sorted { $0.setNumber > $1.setNumber }.prefix(2)
        return prior.count == 2 && prior.allSatisfy { set in
            guard set.countsTowardTrainingLoad, set.resolvedLoadKind == .resistanceLevel,
                  set.resolvedTargetKind == .time, set.plannedDurationSeconds == duration,
                  set.completedResistanceLevel == level, set.effortSegments?.isEmpty != false,
                  let actual = set.resolvedCompletedDurationSeconds, actual > 0,
                  let rpe = set.rpe, rpe.isFinite, (1...10).contains(rpe) else { return false }
            return ATHLTHLiveStrengthReview.aboveMachineEffort(target: effort, level: level,
                actualRPE: rpe, actualLevel: set.completedResistanceLevel, actualSeconds: actual)
        }
    }

    /// Private descriptive history, not a prescribed damper setting.
    /// Keep actual recorded values together; never infer pulse or pace.
    struct MachineObservation: Codable, Hashable {
        let level: Int
        let seconds: Int
        let meters: Double?
        let effort: Double?
    }

    static func recentMachineObservation(for snapshot: ExerciseSnapshot,
        history: [StrengthWorkoutLog], now: Date = Date()) -> MachineObservation? {
        guard snapshot.defaultStrengthLoadKind == .resistanceLevel,
              snapshot.libraryExerciseID != nil else { return nil }
        for workout in independentCompletedWorkouts(history, now: now,
            earliest: now.addingTimeInterval(-56 * 86_400)).prefix(24) {
            let sets = workout.exercises.filter {
                !$0.isWarmUpExercise && $0.isEmbeddedRunningInterval != true &&
                $0.groupID == nil && $0.groupStyle == nil && isSameExercise($0.exercise, snapshot)
            }.flatMap(\.sets).sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
            for set in sets {
                guard set.countsTowardTrainingLoad, set.resolvedLoadKind == .resistanceLevel,
                      set.resolvedTargetKind == .time, set.effortSegments?.isEmpty != false,
                      let level = set.completedResistanceLevel, (1...10).contains(level),
                      let seconds = set.resolvedCompletedDurationSeconds, seconds > 0 else { continue }
                let meters = set.resolvedCompletedDistanceMeters.flatMap {
                    $0.isFinite && $0 > 0 ? $0 : nil
                }
                let effort = set.rpe.flatMap { $0.isFinite && (1...10).contains($0) ? $0 : nil }
                return MachineObservation(level: level, seconds: seconds, meters: meters, effort: effort)
            }
        }
        return nil
    }

    struct RecentReview: Equatable {
        let comparedExercises: Int
        let metTargets: Int
        let needsReview: Int
    }

    /// Evaluate only the latest independent session. Missing comparable
    /// set targets are not interpreted as failure, progress or readiness.
    static func latestReview(history: [StrengthWorkoutLog], now: Date = Date()) -> RecentReview? {
        guard let latest = independentCompletedWorkouts(history, now: now,
            earliest: now.addingTimeInterval(-14 * 86_400)).first else { return nil }
        let evidence = latest.exercises.filter { !$0.isWarmUpExercise }.compactMap { targetEvidence(for: $0) }
        guard !evidence.isEmpty else { return nil }
        let met = evidence.filter(\.metAllTargets).count
        return RecentReview(comparedExercises: evidence.count, metTargets: met, needsReview: evidence.count - met)
    }

    struct RepetitionTarget: Equatable {
        let weightKg: Double
        let reps: Int
        let addedRep: Bool
    }

    /// Exact comparison only. The latest two independent sessions must
    /// contain the same working-set count, load basis, prescribed reps and
    /// recorded load. No stale fallback after a missed or ambiguous session.
    static func nextRepetitionTarget(for snapshot: ExerciseSnapshot,
                                     history: [StrengthWorkoutLog], sets: Int, reps: Int,
                                     allowAdditionalRep: Bool, now: Date = Date()) -> RepetitionTarget? {
        guard (2...5).contains(sets), (1...30).contains(reps),
              identityKey(for: snapshot) != nil else { return nil }
        let recent = independentCompletedWorkouts(history, now: now,
            earliest: now.addingTimeInterval(-56 * 86_400))
        var matched: [[StrengthSetLog]] = []
        for workout in recent {
            let exercises = workout.exercises.filter { isSameExercise(snapshot, $0.exercise) }
            guard !exercises.isEmpty else { continue }
            guard exercises.count == 1, let exercise = exercises.first,
                  let evidence = targetEvidence(for: exercise), evidence.metAllTargets else { return nil }
            let work = exercise.sets.filter(\.countsTowardTrainingLoad)
            guard work.count == sets, work.allSatisfy({ $0.plannedReps == reps }) else { return nil }
            matched.append(work)
            if matched.count == 2 { break }
        }
        guard matched.count == 2 else { return nil }
        let work = matched.flatMap { $0 }
        guard let weight = work.first?.completedWeightKilograms, weight.isFinite, weight > 0,
              work.allSatisfy({ set in
                  guard let actual = set.completedWeightKilograms,
                        let planned = set.plannedWeightKilograms else { return false }
                  return abs(actual - weight) <= 0.01 && abs(planned - weight) <= 0.01
              }) else { return nil }
        let add = allowAdditionalRep && reps < 30 && work.allSatisfy {
            ($0.resolvedCompletedReps ?? 0) >= reps + 1 &&
            ($0.rir.map { $0.isFinite && $0 >= 2 } ?? false)
        }
        return RepetitionTarget(weightKg: weight, reps: reps + (add ? 1 : 0), addedRep: add)
    }

    /// A logged working set is eligible for weight-based progression evidence
    /// only if actual repetitions and an actual external load are recorded.
    /// Timed stations, bodyweight-only, resistance levels, skipped/warm-up
    /// sets and compound dropset segments require a different policy.
    static func isComparableWorkingSet(_ set: StrengthSetLog) -> Bool {
        guard set.countsTowardTrainingLoad,
              set.resolvedTargetKind == .reps,
              set.resolvedLoadKind == .weightKilograms,
              set.recordsWeight != false,
              set.effortSegments?.isEmpty != false,
              let weight = set.completedWeightKilograms,
              weight.isFinite, weight > 0,
              let repetitions = set.resolvedCompletedReps,
              repetitions > 0 else { return false }
        return true
    }

    /// Bound reads to the last eight weeks and a small number of complete,
    /// independent workouts. Do not compare to a future or ongoing workout.
    /// This produces evidence, never a recommendation or automatic increase.
    static func sessions(
        for target: StrengthExerciseLog,
        in history: [StrengthWorkoutLog],
        now: Date = Date(),
        windowDays: Int = 56,
        limit: Int = 4
    ) -> [Session] {
        guard target.isEmbeddedRunningInterval != true,
              target.sets.contains(where: {
                  $0.resolvedTargetKind == .reps &&
                  $0.resolvedLoadKind == .weightKilograms
              }) else { return [] }

        let signature = Signature(target.exercise)
        guard identityKey(for: target.exercise) != nil else { return [] }
        let days = min(max(windowDays, 1), 56)
        let earliest = now.addingTimeInterval(-Double(days) * 86_400)
        let maximum = min(max(limit, 0), 12)
        guard maximum > 0 else { return [] }

        return independentCompletedWorkouts(history, now: now, earliest: earliest)
            .compactMap { workout -> Session? in
                let matching = workout.exercises.filter { candidate in
                    candidate.isEmbeddedRunningInterval != true &&
                    signature.matches(Signature(candidate.exercise))
                }
                guard let first = matching.first else { return nil }
                // Include even a fully skipped or invalid latest exercise:
                // it must block stale increases from older successful logs.
                // More than one matching entry cannot be treated as two
                // independent successes.
                return Session(
                    workoutID: workout.id,
                    date: workout.endedAt ?? workout.startedAt,
                    exercise: first,
                    isAmbiguous: matching.count != 1
                )
            }
            .prefix(maximum)
            .map { $0 }
    }
}
