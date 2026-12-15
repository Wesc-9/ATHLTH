import Foundation

/// Non-AI, evidence-only recommendations. Suggestions never mutate a workout.
/// The athlete must review and approve a specific pending change.
enum ATHLTHTrainProgressionCoach {
    struct Suggestion: Identifiable, Hashable {
        var id: UUID { exerciseID }
        let workoutID: UUID
        let exerciseID: UUID
        let exerciseName: String
        let workoutName: String
        let scheduledDate: Date
        let weekNumber: Int
        let beforeLoad: Double
        let proposedLoad: Double
        let matchingFinishedWorkouts: Int
        let workingSetsVerified: Int
        let reasoning: String
        /// Exact workout identifiers used for this proposal.
        let sourceWorkoutIDs: [UUID]
        let sourceSetIDs: [UUID]
    }

    /// Count distinct finished workouts where every logged working set
    /// (with a prescribed target) met both the rep and load targets.
    private struct Evidence {
        let date: Date
        let workoutID: UUID
        let exercise: ExerciseSnapshot
        let workingSetIDs: [UUID]
        let minimumWorkingWeightKg: Double
        let metTargets: Bool
    }

    private struct Candidate {
        let workout: PlannedSession
        let date: Date
        let weekNumber: Int
    }

    /// A moved session keeps its plan identity. Choose the next eligible
    /// occurrence by actual schedule, including sessions moved out of a past week.
    private static func upcomingStrengthSessions(
        _ plan: TrainingPlan, start: Date, today: Date, calendar: Calendar,
        completed: Set<UUID>, skipped: Set<UUID>
    ) -> [Candidate] {
        var candidates: [Candidate] = []
        for (index, week) in plan.weeks.enumerated() {
            for day in week.days {
                let fallback = calendar.date(byAdding: .day, value: index * 7 + day.dayIndex - 1, to: start)
                for workout in day.sessions where workout.kind == .strength {
                    guard !completed.contains(workout.id), !skipped.contains(workout.id),
                          workout.cancelledAt == nil, !workout.isExplicitRestDay,
                          workout.trainTogetherMode == nil, workout.recoveryAdjustedAt == nil,
                          let date = workout.scheduledStart ?? fallback, date >= today else { continue }
                    candidates.append(Candidate(workout: workout, date: date, weekNumber: index + 1))
                }
            }
        }
        return candidates.sorted { $0.date < $1.date }
    }

    // One planned workout supplies at most one observation, even after a sync retry.
    private static func progressionLogs(_ plan: TrainingPlan, history: [StrengthWorkoutLog],
                                        skipped: Set<UUID>, now: Date) -> [StrengthWorkoutLog] {
        let ids = Set(plan.weeks.flatMap(\.days).flatMap(\.sessions).filter {
            $0.kind == .strength && !$0.isExplicitRestDay && $0.cancelledAt == nil && !skipped.contains($0.id)
        }.map(\.id))
        let cutoff = now.addingTimeInterval(-56 * 86_400)
        var seen = Set<UUID>()
        var grouped: [UUID: [StrengthWorkoutLog]] = [:]
        for log in history {
            let end = log.endedAt ?? log.startedAt
            guard log.isFinished, log.startedAt <= end, end >= cutoff, end <= now,
                  let id = log.plannedSessionID, ids.contains(id), seen.insert(log.id).inserted else { continue }
            grouped[id, default: []].append(log)
        }
        return grouped.values.compactMap { $0.count == 1 ? $0.first : nil }
            .sorted { $0.startedAt > $1.startedAt }
    }

    static func suggestions(
        plan: TrainingPlan,
        strengthHistory: [StrengthWorkoutLog],
        completedSessionIDs: Set<UUID>,
        skippedSessionIDs: Set<UUID>,
        increaseKg: Double = 1,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [Suggestion] {
        guard increaseKg.isFinite, (0.5...5).contains(increaseKg),
              let start = plan.startDate else { return [] }

        let logList = progressionLogs(plan, history: strengthHistory, skipped: skippedSessionIDs, now: now)
        var evidenceByIdentity: [String: [Evidence]] = [:]
        for log in logList {
            var grouped: [String: [StrengthExerciseLog]] = [:]
            for entry in log.exercises {
                guard let key = ATHLTHCoachStrengthComparableHistory
                    .identityKey(for: entry.exercise) else { continue }
                grouped[key, default: []].append(entry)
            }
            for (key, entries) in grouped {
                guard let entry = entries.first else { continue }
                // Repeated occurrences in one session are ambiguous and
                // cannot be counted as successful independent evidence.
                let evidence = entries.count == 1
                    ? ATHLTHCoachStrengthComparableHistory.targetEvidence(
                        for: entry
                    )
                    : nil
                evidenceByIdentity[key, default: []].append(Evidence(
                    date: log.endedAt ?? log.startedAt,
                    workoutID: log.id,
                    exercise: entry.exercise,
                    workingSetIDs: evidence?.workingSetIDs ?? [],
                    minimumWorkingWeightKg: evidence?.minimumRecordedWeightKg ?? 0,
                    metTargets: evidence?.metAllTargets == true
                ))
            }
        }

        let startDay = calendar.startOfDay(for: start)
        let today = calendar.startOfDay(for: now)
        var suggestions: [Suggestion] = []
        var suggestedNames = Set<String>()
        for candidate in upcomingStrengthSessions(
            plan, start: startDay, today: today, calendar: calendar,
            completed: completedSessionIDs, skipped: skippedSessionIDs
        ) {
            let workout = candidate.workout
            for exercise in progressionExercises(workout) {
                let name = exercise.embeddedExercise.displayName
                guard let identityKey = ATHLTHCoachStrengthComparableHistory
                    .identityKey(for: exercise.embeddedExercise),
                      !suggestedNames.contains(identityKey),
                      exercise.resolvedTargetKind == .reps,
                      exercise.resolvedLoadKind == .weightKilograms,
                      let current = plannedWorkingLoad(exercise),
                      current > 0 else { continue }

                let records = (evidenceByIdentity[identityKey] ?? [])
                    .filter {
                        $0.date < now &&
                        ATHLTHCoachStrengthComparableHistory.isSameExercise(
                            $0.exercise, exercise.embeddedExercise
                        )
                    }
                    .sorted { $0.date > $1.date }
                // Require two distinct verified finished sessions,
                // not two sets from the same session.
                var unique: [Evidence] = []
                var usedIDs = Set<UUID>()
                for record in records where usedIDs.insert(record.workoutID).inserted {
                    unique.append(record)
                    if unique.count == 2 { break }
                }
                let assessment = ATHLTHCoachStrengthDecision.assess(
                    evidence: unique.map {
                        ATHLTHCoachStrengthDecision.Evidence(
                            workoutID: $0.workoutID,
                            date: $0.date,
                            workingSetIDs: $0.workingSetIDs,
                            minimumWorkingWeightKg: $0.minimumWorkingWeightKg,
                            metTargets: $0.metTargets
                        )
                    },
                    prescribedLoadKg: current,
                    incrementKg: increaseKg
                )
                guard assessment.action == .reviewSmallIncrease,
                      let proposed = assessment.proposedWeightKg else { continue }
                suggestedNames.insert(identityKey)
                suggestions.append(Suggestion(
                    workoutID: workout.id,
                    exerciseID: exercise.id,
                    exerciseName: name,
                    workoutName: workout.title,
                    scheduledDate: candidate.date,
                    weekNumber: candidate.weekNumber,
                    beforeLoad: current,
                    proposedLoad: proposed,
                    matchingFinishedWorkouts: assessment.sourceWorkoutIDs.count,
                    workingSetsVerified: assessment.sourceSetIDs.count,
                    reasoning: ATHLTHLocalization.choose(
                        english: "You met your targets in two separate workouts. Review the suggested increase before applying it.",
                        norwegian: "Du nådde målene i to separate økter. Vurder den foreslåtte økningen før du godkjenner den."),
                    sourceWorkoutIDs: assessment.sourceWorkoutIDs,
                    sourceSetIDs: assessment.sourceSetIDs
                ))
            }
        }
        return suggestions
    }

    struct RepetitionSuggestion: Identifiable, Hashable {
        var id: UUID { exerciseID }
        let workoutID: UUID
        let exerciseID: UUID
        let exerciseName: String
        let workoutName: String
        let scheduledDate: Date
        let beforeReps: Int
        let proposedReps: Int
        let prescribedWeightKg: Double
        let supportingSessions: Int
        let supportingSets: Int
        /// Same read-only provenance as the decision engine.
        let sourceWorkoutIDs: [UUID]
        let sourceSetIDs: [UUID]
    }

    struct VolumeReviewSuggestion: Identifiable, Hashable {
        var id: UUID { exerciseID }
        let workoutID: UUID
        let exerciseID: UUID
        let exerciseName: String
        let workoutName: String
        let scheduledDate: Date
        let currentReps: Int
        let currentWeightKg: Double
        let comparableWorkouts: Int
        let verifiedWorkingSets: Int
        /// This is a review prompt, never an automatic set prescription.
        let sourceWorkoutIDs: [UUID]
    }

    /// Separate entry points, one shared scan/policy for both results.
    static func volumeReviewSuggestions(
        plan: TrainingPlan,
        strengthHistory: [StrengthWorkoutLog],
        completedSessionIDs: Set<UUID>,
        skippedSessionIDs: Set<UUID>,
        range: ATHLTHCoachStrengthRepetitionVolume.RepRange,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [VolumeReviewSuggestion] {
        progressionReviews(
            plan: plan,
            strengthHistory: strengthHistory,
            completedSessionIDs: completedSessionIDs,
            skippedSessionIDs: skippedSessionIDs,
            range: range,
            now: now,
            calendar: calendar
        ).volumes
    }

    /// An explicit range is required; goal comes from the saved plan.
    /// No future workout, completed workout, or saved history is modified.
    static func repetitionSuggestions(
        plan: TrainingPlan,
        strengthHistory: [StrengthWorkoutLog],
        completedSessionIDs: Set<UUID>,
        skippedSessionIDs: Set<UUID>,
        range: ATHLTHCoachStrengthRepetitionVolume.RepRange,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [RepetitionSuggestion] {
        progressionReviews(
            plan: plan,
            strengthHistory: strengthHistory,
            completedSessionIDs: completedSessionIDs,
            skippedSessionIDs: skippedSessionIDs,
            range: range,
            now: now,
            calendar: calendar
        ).repetitions
    }

    /// Shared evidence scan for repetition and volume suggestions.
    /// Allows a single evaluation per Coach screen render.
    static func progressionReviews(
        plan: TrainingPlan,
        strengthHistory: [StrengthWorkoutLog],
        completedSessionIDs: Set<UUID>,
        skippedSessionIDs: Set<UUID>,
        range: ATHLTHCoachStrengthRepetitionVolume.RepRange,
        now: Date,
        calendar: Calendar
    ) -> (repetitions: [RepetitionSuggestion], volumes: [VolumeReviewSuggestion]) {
        guard let goal = plan.builderProfile?.goal,
              goal == .getStronger || goal == .buildMuscle,
              let planStart = plan.startDate else { return ([], []) }
        let completed = progressionLogs(plan, history: strengthHistory, skipped: skippedSessionIDs, now: now)
            .filter { ($0.endedAt ?? $0.startedAt) < now }
        let start = calendar.startOfDay(for: planStart)
        let today = calendar.startOfDay(for: now)
        var result: [RepetitionSuggestion] = []
        var volumeReviews: [VolumeReviewSuggestion] = []
        var usedExerciseKeys = Set<String>()

        for candidate in upcomingStrengthSessions(
            plan, start: start, today: today, calendar: calendar,
            completed: completedSessionIDs, skipped: skippedSessionIDs
        ) {
            let workout = candidate.workout
            for planned in progressionExercises(workout) {
                guard planned.resolvedTargetKind == .reps,
                      planned.resolvedLoadKind == .weightKilograms,
                      let prescription = uniformRepetitionPrescription(planned),
                      range.lower <= prescription.reps,
                      prescription.reps <= range.upper,
                      let identity = ATHLTHCoachStrengthComparableHistory
                          .identityKey(for: planned.embeddedExercise),
                      !usedExerciseKeys.contains(identity) else { continue }

                var sessionEvidence: [ATHLTHCoachStrengthRepetitionVolume.Session] = []
                for logged in completed {
                    let date = logged.endedAt ?? logged.startedAt
                    let matches = logged.exercises.filter {
                        ATHLTHCoachStrengthComparableHistory.isSameExercise(
                            $0.exercise, planned.embeddedExercise
                        )
                    }
                    guard !matches.isEmpty else { continue }
                    // Multiple occurrences in one workout are not
                    // independent successes; require manual review.
                    let sample = matches.count == 1 ? matches.first.flatMap {
                        ATHLTHCoachStrengthRepetitionVolume.evidence(
                            workoutID: logged.id,
                            date: date,
                            exercise: $0,
                            prescribedLoadKg: prescription.load
                        )
                    } : nil
                    if let sample {
                        sessionEvidence.append(sample)
                    } else {
                        // An invalid latest attempt cannot vanish and
                        // reveal older successes as the most recent.
                        sessionEvidence.append(
                            ATHLTHCoachStrengthRepetitionVolume.Session(
                                workoutID: logged.id,
                                date: date,
                                workingSetIDs: [],
                                minimumReps: 0,
                                minimumWeightKg: 0,
                                allTargetsMet: false,
                                effortSupportsMore: false
                            )
                        )
                    }
                }
                let assessment = ATHLTHCoachStrengthRepetitionVolume.assess(
                    sessions: sessionEvidence,
                    goal: goal,
                    range: range,
                    prescribedReps: prescription.reps,
                    prescribedLoadKg: prescription.load
                )
                switch assessment.action {
                case .reviewOneMoreRep:
                    guard let next = assessment.proposedReps,
                          let adjusted = updatingWorkout(workout, exerciseID: planned.id, transform: {
                              adjustedExerciseRepetitions($0, expectedReps: prescription.reps, approvedReps: next, range: range)
                          }),
                          ATHLTHCoachGoalStrategy.respectsTimeLimit(adjusted, preferences: plan.builderProfile?.coachPreferences)
                    else { continue }
                    usedExerciseKeys.insert(identity)
                    result.append(RepetitionSuggestion(
                        workoutID: workout.id,
                        exerciseID: planned.id,
                        exerciseName: planned.embeddedExercise.displayName,
                        workoutName: workout.title,
                        scheduledDate: candidate.date,
                        beforeReps: prescription.reps,
                        proposedReps: next,
                        prescribedWeightKg: prescription.load,
                        supportingSessions: min(2, assessment.sourceWorkoutIDs.count),
                        supportingSets: assessment.sourceSetIDs.count,
                        sourceWorkoutIDs: Array(assessment.sourceWorkoutIDs.prefix(2)),
                        sourceSetIDs: assessment.sourceSetIDs
                    ))
                case .reviewTrainingVolume:
                    guard goal == .buildMuscle else { continue }
                    // The review is justified by the latest THREE
                    // separate workouts. Do not count an optional
                    // fourth observation in the visible set total.
                    let sourceIDs = Array(assessment.sourceWorkoutIDs.prefix(3))
                    let eligibleIDs = Set(sourceIDs)
                    let verifiedSetCount = sessionEvidence
                        .filter { eligibleIDs.contains($0.workoutID) }
                        .reduce(0) { $0 + $1.workingSetIDs.count }
                    usedExerciseKeys.insert(identity)
                    volumeReviews.append(VolumeReviewSuggestion(
                        workoutID: workout.id,
                        exerciseID: planned.id,
                        exerciseName: planned.embeddedExercise.displayName,
                        workoutName: workout.title,
                        scheduledDate: candidate.date,
                        currentReps: prescription.reps,
                        currentWeightKg: prescription.load,
                        comparableWorkouts: min(3, assessment.sourceWorkoutIDs.count),
                        verifiedWorkingSets: verifiedSetCount,
                        sourceWorkoutIDs: sourceIDs
                    ))
                case .collectEvidence, .hold:
                    break
                }
            }
        }
        return (result, volumeReviews)
    }

    /// The native timeline is authoritative. Project only unambiguous
    /// ordinary main-section prescriptions into the existing evidence policy.
    /// A library ID may identify only one occurrence within this workout;
    /// group protocols, timed stations and explicit mixed sets stay untouched.
    private static func nativeTargets(_ workout: PlannedSession) -> [(index: Int, exercise: PlannedExercise)] {
        guard let blocks = workout.workoutBlocks, !blocks.isEmpty,
              workout.recoveryAdjustedAt == nil else { return [] }
        let counts = Dictionary(grouping: blocks.filter { $0.kind == .exercise }.compactMap(\.exerciseID), by: { $0 })
        return blocks.enumerated().compactMap { index, block in
            guard block.kind == .exercise, block.resolvedPhase == .main,
                  block.groupID == nil, block.groupKind == nil,
                  block.individualSetTargets?.isEmpty != false,
                  block.compoundExerciseID == nil,
                  block.sourceLoadAlternativesKilograms?.isEmpty != false,
                  block.durationSeconds == nil,
                  let id = block.exerciseID, counts[id]?.count == 1,
                  let snapshot = block.exerciseSnapshot,
                  let sets = block.setCount, (2...20).contains(sets),
                  let reps = block.repetitions, (1...100).contains(reps),
                  let load = block.targetWeightKilograms, load.isFinite, load > 0
            else { return nil }
            let rest = block.restBetweenSetsSeconds ?? 0
            guard rest.isFinite, (0...3600).contains(rest) else { return nil }
            let exercise = PlannedExercise(id: id, exerciseID: id, embeddedExercise: snapshot,
                sets: sets, reps: reps, targetWeightKilograms: load,
                targetRPE: block.targetEffortRPE.map(Double.init), restSeconds: Int(rest.rounded()), notes: block.notes)
            guard exercise.resolvedTargetKind == .reps, exercise.resolvedLoadKind == .weightKilograms else { return nil }
            return (index, exercise)
        }
    }

    static func progressionExercises(_ workout: PlannedSession) -> [PlannedExercise] {
        if workout.workoutBlocks?.isEmpty == false { return nativeTargets(workout).map { $0.exercise } }
        return workout.exercises
    }

    /// Re-use the same approved-change policy, then write back the one
    /// addressed native block. Never regenerate the entire source recipe.
    static func updatingWorkout(_ original: PlannedSession, exerciseID: UUID,
                               transform: (PlannedExercise) -> PlannedExercise?) -> PlannedSession? {
        var workout = original
        if var blocks = original.workoutBlocks, !blocks.isEmpty {
            guard let target = nativeTargets(original).first(where: { $0.exercise.id == exerciseID }),
                  let updated = transform(target.exercise),
                  updated.id == target.exercise.id else { return nil }
            if let maximum = blocks[target.index].targetRepetitionsMaximum,
               let reps = updated.reps, reps > maximum { return nil }
            blocks[target.index].repetitions = updated.reps
            blocks[target.index].targetWeightKilograms = updated.targetWeightKilograms
            guard ATHLTHPlanDraftValidator.nativeBlockIssues(blocks).isEmpty,
                  let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks) else { return nil }
            workout.workoutBlocks = blocks
            workout.exercises = []
            workout.durationMinutes = Int(ceil(seconds / 60))
        } else {
            guard let index = workout.exercises.firstIndex(where: { $0.id == exerciseID }),
                  let updated = transform(workout.exercises[index]) else { return nil }
            workout.exercises[index] = updated
        }
        return workout == original ? nil : workout
    }

    /// Reject mixed working prescriptions instead of changing unrelated sets.
    static func uniformRepetitionPrescription(
        _ exercise: PlannedExercise
    ) -> (reps: Int, load: Double)? {
        guard exercise.resolvedTargetKind == .reps,
              exercise.resolvedLoadKind == .weightKilograms else { return nil }
        if exercise.hasIndividualSetTargets {
            let targets = exercise.resolvedSetTargets.filter {
                $0.isWarmUp != true && $0.setType != .warmUp
            }
            guard targets.count >= 2,
                  let first = targets.first,
                  let reps = first.reps, reps > 0,
                  let weight = first.weightKilograms, weight.isFinite, weight > 0,
                  targets.allSatisfy({
                      $0.reps == reps &&
                      $0.weightKilograms == weight
                  }) else { return nil }
            return (reps, weight)
        }
        guard exercise.sets >= 2,
              let reps = exercise.reps, reps > 0,
              let weight = exercise.targetWeightKilograms,
              weight.isFinite, weight > 0 else { return nil }
        return (reps, weight)
    }

    /// Safe, approved change for *one* future planned exercise. Does not touch
    /// other workouts, warm-ups, IDs, time-based sets or recorded history.
    static func adjustedExerciseRepetitions(
        _ original: PlannedExercise,
        expectedReps: Int,
        approvedReps: Int,
        range: ATHLTHCoachStrengthRepetitionVolume.RepRange
    ) -> PlannedExercise? {
        guard let current = uniformRepetitionPrescription(original),
              current.reps == expectedReps,
              approvedReps == current.reps + 1,
              approvedReps <= range.upper,
              current.reps >= range.lower else { return nil }
        var updated = original
        if original.hasIndividualSetTargets {
            updated.setTargets = original.setTargets?.map { target in
                var copy = target
                if target.isWarmUp != true && target.setType != .warmUp {
                    copy.reps = approvedReps
                }
                return copy
            }
        }
        updated.reps = approvedReps
        return updated == original ? nil : updated
    }

    static func plannedWorkingLoad(_ exercise: PlannedExercise) -> Double? {
        guard exercise.resolvedTargetKind == .reps,
              exercise.resolvedLoadKind == .weightKilograms else { return nil }
        if exercise.hasIndividualSetTargets {
            let working = exercise.resolvedSetTargets.filter {
                $0.isWarmUp != true && $0.setType != .warmUp
            }
            let weights = working.compactMap(\.weightKilograms)
            // Mixed/unprescribed loads should be reviewed manually.
            guard !working.isEmpty, weights.count == working.count,
                  weights.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
            return weights.max()
        }
        guard let current = exercise.targetWeightKilograms,
              current.isFinite && current > 0 else { return nil }
        return current
    }

    /// Apply a reviewed delta to positive prescribed *working* loads only.
    /// Warm-up sets, 0 kg, unprescribed sets and non-weight exercises remain.
    static func adjustedExercise(
        _ original: PlannedExercise,
        increaseKg: Double
    ) -> PlannedExercise? {
        guard increaseKg.isFinite, (0.5...5).contains(increaseKg),
              plannedWorkingLoad(original) != nil else { return nil }
        var result = original
        if original.hasIndividualSetTargets {
            result.setTargets = original.setTargets?.map { target in
                var target = target
                guard target.isWarmUp != true,
                      target.setType != .warmUp,
                      let value = target.weightKilograms,
                      value > 0 else { return target }
                target.weightKilograms = (value + increaseKg).rounded(toPlaces: 2)
                return target
            }
            // Mirror the first working prescription into the Basic display,
            // without turning an unprescribed target into a prescription.
            if let firstWorking = result.setTargets?.first(where: {
                $0.isWarmUp != true && $0.setType != .warmUp
            }), firstWorking.weightKilograms != nil {
                result.targetWeightKilograms = firstWorking.weightKilograms
            }
        } else if let current = original.targetWeightKilograms {
            result.targetWeightKilograms = (current + increaseKg).rounded(toPlaces: 2)
        }
        return result == original ? nil : result
    }
}

private extension Double {
    func rounded(toPlaces digits: Int) -> Double {
        let factor = pow(10, Double(digits))
        return (self * factor).rounded() / factor
    }
}
