import Foundation

/// A local, deterministic and opt-in recovery advisor.
/// No health information leaves the device; this engine never writes a plan.
enum ATHLTHTrainRecoveryAdvisor {
    /// Same freshness gate for plan creation and subsequent recovery review.
    /// Missing samples, an insufficient baseline or an old reading are not
    /// evidence of low (or high) readiness.
    static func freshReadiness(_ readiness: RecoveryReadinessSummary,
                               sleepEnd: Date?, hrvDate: Date?, restingDate: Date?,
                               now: Date = Date()) -> RecoveryReadinessSummary? {
        guard readiness.baselineDays >= 5, let score = readiness.score, (0...100).contains(score),
              readiness.state != .buildingBaseline,
              let sleepEnd, let hrvDate, let restingDate,
              [sleepEnd, hrvDate, restingDate].allSatisfy({
                  let age = now.timeIntervalSince($0)
                  return age >= 0 && age <= 48 * 3600
              }) else { return nil }
        return readiness
    }

    /// Uses the same remaining-load estimate as Insights. The number is
    /// not a diagnosis or proof that a particular exercise accelerates recovery.
    struct WellnessSuggestion {
        let recipe: ATHLTHRecoveryRecipe
        let muscleGroups: [String]
        let preferRest: Bool
        let limitedEvidence: Bool
    }

    static func wellnessSuggestion(
        statuses: [MuscleRecoveryStatus],
        selfReportedEnergy: Int?,
        readiness: RecoveryReadinessSummary?,
        now: Date = Date()
    ) -> WellnessSuggestion? {
        let recent = statuses.filter { status in
            status.soreness != .none || status.lastTrainedAt.map {
                $0 <= now && now.timeIntervalSince($0) <= Double(MuscleRecoveryEngine.historyDays) * 86_400
            } == true
        }
        let loaded = recent.filter {
            $0.currentLoadScore(at: now) > 1 - Double(MuscleRecoveryStatus.readyPercent) / 100
        }.sorted {
            let left = $0.currentLoadScore(at: now), right = $1.currentLoadScore(at: now)
            return left == right ? $0.muscleGroup < $1.muscleGroup : left > right
        }
        let highSoreness = recent.contains { $0.soreness == .high }
        let lowEnergy = selfReportedEnergy.map { (1...2).contains($0) } ?? false
        let lowReadiness = readiness.map { $0.baselineDays >= 5 && (0...100).contains($0.score ?? -1) &&
            ($0.state == .recover || $0.state == .takeItEasy) } ?? false
        let preferRest = highSoreness || lowEnergy || lowReadiness ||
            loaded.contains { $0.currentLoadScore(at: now) >= 0.84 }
        let focus = Array(loaded.prefix(3).map(\.muscleGroup))
        let guideIDs: [String]
        if preferRest {
            guideIDs = ["mindful-calm", "calm-46"]
        } else {
            let mapping: [String: [String]] = [
                "Chest": ["shoulder", "mobility-shoulder"],
                "Back": ["mobility-spine", "lats"],
                "Lower Back": ["mobility-spine", "knees-to-chest"],
                "Shoulders": ["mobility-shoulder", "rear-shoulder"],
                "Arms": ["triceps", "wrist-flexor", "wrist-extensor"],
                "Core": ["mobility-spine", "side-bend"],
                "Glutes": ["mobility-hip", "figure-four"],
                "Quads": ["quadriceps", "mobility-hip"],
                "Hamstrings": ["hamstrings", "mobility-hip"],
                "Calves": ["mobility-ankle", "calves"],
                "Adductors": ["mobility-hip", "butterfly"],
                "Hip Flexors": ["mobility-hip", "hip"],
                "Shins": ["mobility-ankle", "ankle-rock"],
                "Feet": ["mobility-ankle", "ankle-rock"]
            ]
            var seen = Set<String>()
            // Do not prescribe rolling equipment or loaded exercise.
            guideIDs = (focus.flatMap { mapping[$0] ?? [] } + ["mindful-calm"])
                .filter { seen.insert($0).inserted }
        }
        let items = guideIDs.prefix(6).compactMap { id -> (String, Int)? in
            guard let guide = ATHLTHWellnessGuide.all.first(where: { $0.id == id }) else { return nil }
            return (id, guide.seconds)
        }
        if focus.isEmpty && !preferRest {
            guard let general = ATHLTHRecoveryRecipe.all.first(where: { $0.slug == "athlth-recovery-morning" }) else { return nil }
            return WellnessSuggestion(recipe: general, muscleGroups: [], preferRest: false, limitedEvidence: recent.isEmpty)
        }
        guard !items.isEmpty else { return nil }
        let recipe = ATHLTHRecoveryRecipe(
            id: UUID(uuidString: "BA571A00-0000-4000-8000-000000000099")!,
            slug: "athlth-recovery-personal",
            titleNO: preferRest ? "Rolig avspenning" : "Tilpasset restitusjon",
            titleEN: preferRest ? ATHLTHLocalization.choose(english: "Gentle relaxation", norwegian: "Rolig avspenning") : ATHLTHLocalization.choose(english: "Personal recovery", norwegian: "Personlig restitusjon"),
            items: items
        )
        return WellnessSuggestion(recipe: recipe, muscleGroups: focus, preferRest: preferRest, limitedEvidence: recent.isEmpty)
    }

    enum Signal: Hashable {
        case lowSelfReportedEnergy
        case lowRecentReadiness
        case denseRecentStrengthTraining
    }

    struct Proposal: Identifiable {
        var id: UUID { workoutID }
        let workoutID: UUID
        let workoutTitle: String
        let scheduledDay: Date
        let signals: [Signal]
        let beforeWorkingSets: Int
        let afterWorkingSets: Int
        let beforeWeight: Double?
        let afterWeight: Double?
        let proposedSession: PlannedSession

        var hasChanges: Bool {
            beforeWorkingSets != afterWorkingSets ||
                beforeWeight != afterWeight
        }
    }

    static func scheduledDay(for workout: PlannedSession, week: Int, day: Int,
                             plan: TrainingPlan, calendar: Calendar = .current) -> Date? {
        guard let start = plan.startDate, week > 0, week <= plan.weeks.count,
              (1...7).contains(day), workout.cancelledAt == nil,
              let nominal = calendar.date(byAdding: .day, value: (week - 1) * 7 + day - 1,
                                          to: calendar.startOfDay(for: start)) else { return nil }
        let date = calendar.startOfDay(for: workout.scheduledStart ?? nominal)
        guard ATHLTHTrainingPlanSchedule.contains(date, start: start, end: plan.endDate,
            weekCount: plan.weeks.count, calendar: calendar) else { return nil }
        return date
    }

    /// Only a *real* existing planned strength workout, scheduled for today
    /// or tomorrow, may receive an actionable suggestion. Other activity
    /// types receive no fabricated prescriptions.
    static func proposals(
        plan: TrainingPlan,
        completedIDs: Set<UUID>,
        skippedIDs: Set<UUID>,
        strengthHistory: [StrengthWorkoutLog],
        selfReportedEnergy: Int?,
        readiness: RecoveryReadinessSummary?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [Proposal] {
        let today = calendar.startOfDay(for: now)
        guard let latest = calendar.date(byAdding: .day, value: 1, to: today) else { return [] }
        let recentSessions = MuscleRecoveryEngine.recordedStrength(
            strengthHistory, since: now.addingTimeInterval(-72 * 3600), now: now)

        var signals: [Signal] = []
        if let energy = selfReportedEnergy, (1...5).contains(energy), energy <= 2 {
            signals.append(.lowSelfReportedEnergy)
        }
        if let readiness, readiness.baselineDays >= 5, let score = readiness.score, (0...100).contains(score),
           readiness.state == .recover || readiness.state == .takeItEasy {
            signals.append(.lowRecentReadiness)
        }
        if recentSessions.count >= 3 {
            signals.append(.denseRecentStrengthTraining)
        }
        guard !signals.isEmpty else { return [] }

        var output: [Proposal] = []
        for week in plan.weeks {
            for day in week.days {
                for workout in day.sessions where workout.kind == .strength {
                    guard !completedIDs.contains(workout.id), !skippedIDs.contains(workout.id),
                          let date = scheduledDay(for: workout, week: week.weekNumber,
                              day: day.dayIndex, plan: plan, calendar: calendar),
                          date >= today, date <= latest else { continue }
                    guard let adapted = lighterStrengthSession(workout) else { continue }
                    let beforeSets = workingSets(in: workout)
                    let afterSets = workingSets(in: adapted)
                    let beforeWeight = peakWorkingLoad(in: workout)
                    let afterWeight = peakWorkingLoad(in: adapted)
                    output.append(Proposal(
                        workoutID: workout.id,
                        workoutTitle: workout.title,
                        scheduledDay: date,
                        signals: signals,
                        beforeWorkingSets: beforeSets,
                        afterWorkingSets: afterSets,
                        beforeWeight: beforeWeight,
                        afterWeight: afterWeight,
                        proposedSession: adapted
                    ))
                }
            }
        }
        return output.sorted { $0.scheduledDay < $1.scheduledDay }
    }

    /// A modest example adjustment for athlete review, not a physiological
    /// claim. Reduce working sets ~25%, preserving at least one, and reduce
    /// positive prescribed working loads by 10% (rounded to nearest 0.5 kg).
    static func lighterStrengthSession(_ original: PlannedSession) -> PlannedSession? {
        guard original.kind == .strength, original.cancelledAt == nil,
              !original.isExplicitRestDay, original.trainTogetherMode == nil,
              original.recoveryAdjustedAt == nil else { return nil }
        if let source = original.workoutBlocks, !source.isEmpty {
            // Preserve exact recipe and metadata; use the existing shared
            // native progression rule, not a second set/round calculator.
            guard original.exercises.isEmpty,
                  let result = TrainingBlockProgressionEngine.adjustedRecipe(original, weekOffset: 0,
                      rule: TrainingBlockProgressionRule(kind: .recovery,
                          recoveryVolumeFactor: 0.75, recoveryWeightFactor: 0.9)),
                  let adjusted = result.workout.workoutBlocks else { return nil }
            var proposed = original
            proposed.workoutBlocks = adjusted
            proposed.durationMinutes = result.workout.durationMinutes
            proposed.recoveryOriginalBlocks = source
            proposed.recoveryAdjustedBlocks = adjusted
            proposed.recoveryOriginalDurationMinutes = original.durationMinutes
            proposed.recoveryAdjustedDurationMinutes = proposed.durationMinutes
            proposed.recoveryAdjustedAt = Date()
            return proposed
        }
        var proposed = original
        for index in proposed.exercises.indices {
            var exercise = proposed.exercises[index]
            if exercise.hasIndividualSetTargets {
                let current = exercise.resolvedSetTargets
                let working = current.filter {
                    $0.isWarmUp != true && $0.setType != .warmUp
                }
                guard !working.isEmpty else { continue }
                let desiredCount = max(1, Int((Double(working.count) * 0.75).rounded()))
                var kept = 0
                var reduced: [PlannedExerciseSetTarget] = []
                for target in current {
                    let isWarmup = target.isWarmUp == true || target.setType == .warmUp
                    if !isWarmup {
                        guard kept < desiredCount else { continue }
                        kept += 1
                    }
                    var updated = target
                    if !isWarmup, exercise.resolvedLoadKind == .weightKilograms,
                       let oldWeight = updated.weightKilograms, oldWeight > 0,
                       oldWeight.isFinite {
                        updated.weightKilograms = roundedLoad(oldWeight * 0.9)
                    }
                    reduced.append(updated)
                }
                exercise.setTargets = reduced
                exercise.sets = reduced.count
                if let workingLoad = reduced.first(where: {
                    $0.isWarmUp != true && $0.setType != .warmUp
                })?.weightKilograms, workingLoad > 0 {
                    exercise.targetWeightKilograms = workingLoad
                }
            } else {
                exercise.sets = max(1, Int((Double(max(exercise.sets, 1)) * 0.75).rounded()))
                if exercise.resolvedLoadKind == .weightKilograms,
                   let oldWeight = exercise.targetWeightKilograms,
                   oldWeight > 0, oldWeight.isFinite {
                    exercise.targetWeightKilograms = roundedLoad(oldWeight * 0.9)
                }
            }
            proposed.exercises[index] = exercise
        }
        guard proposed.exercises != original.exercises else { return nil }
        // The original remains available for an exact one-tap reversal.
        proposed.recoveryOriginalExercises = original.exercises
        proposed.recoveryAdjustedExercises = proposed.exercises
        proposed.recoveryAdjustedAt = Date()
        return proposed
    }

    /// Exact reversal, only while the approved prescription remains unchanged.
    static func restoringOriginal(_ workout: PlannedSession) -> PlannedSession? {
        guard workout.recoveryAdjustedAt != nil, workout.cancelledAt == nil,
              workout.trainTogetherMode == nil else { return nil }
        var restored = workout
        if let original = workout.recoveryOriginalBlocks, let adjusted = workout.recoveryAdjustedBlocks {
            guard workout.workoutBlocks == adjusted,
                  workout.durationMinutes == workout.recoveryAdjustedDurationMinutes,
                  workout.exercises.isEmpty else { return nil }
            restored.workoutBlocks = original
            restored.durationMinutes = workout.recoveryOriginalDurationMinutes
        } else {
            guard workout.workoutBlocks?.isEmpty != false,
                  let original = workout.recoveryOriginalExercises,
                  let adjusted = workout.recoveryAdjustedExercises,
                  workout.exercises == adjusted else { return nil }
            restored.exercises = original
        }
        restored.recoveryOriginalBlocks = nil
        restored.recoveryAdjustedBlocks = nil
        restored.recoveryOriginalDurationMinutes = nil
        restored.recoveryAdjustedDurationMinutes = nil
        restored.recoveryOriginalExercises = nil
        restored.recoveryAdjustedExercises = nil
        restored.recoveryAdjustedAt = nil
        return restored
    }

    static func workingSets(in session: PlannedSession) -> Int {
        if let blocks = session.workoutBlocks, !blocks.isEmpty {
            return blocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }.reduce(0) { total, block in
                if block.groupKind == .circuit || block.groupKind == .superset {
                    return total + max(0, block.groupRounds ?? 1)
                }
                guard block.groupKind == nil, block.individualSetTargets?.isEmpty != false,
                      (block.repetitions ?? 0) > 0 else { return total }
                return total + max(0, block.setCount ?? 1)
            }
        }
        return session.exercises.reduce(0) { partial, exercise in
            partial + (exercise.hasIndividualSetTargets
                ? exercise.resolvedSetTargets.filter {
                    $0.isWarmUp != true && $0.setType != .warmUp
                  }.count
                : max(exercise.sets, 0))
        }
    }

    static func peakWorkingLoad(in session: PlannedSession) -> Double? {
        if let blocks = session.workoutBlocks, !blocks.isEmpty {
            return blocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }
                .compactMap(\.targetWeightKilograms).filter { $0.isFinite && $0 > 0 }.max()
        }
        let loads = session.exercises.flatMap { exercise -> [Double] in
            guard exercise.resolvedLoadKind == .weightKilograms else { return [] }
            if exercise.hasIndividualSetTargets {
                return exercise.resolvedSetTargets.filter {
                    $0.isWarmUp != true && $0.setType != .warmUp
                }.compactMap(\.weightKilograms).filter {
                    $0.isFinite && $0 > 0
                }
            }
            return exercise.targetWeightKilograms.map { [$0] } ?? []
        }
        return loads.max()
    }

    private static func roundedLoad(_ value: Double) -> Double {
        max(0, (value * 2).rounded() / 2)
    }
}
