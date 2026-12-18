import Foundation

/// Defensive schema validation of generated training programs before the user
/// is offered the option of saving or filling a plan. This is NOT a medical
/// or complete sports-science validation engine.
enum ATHLTHPlanDraftValidator {
    static func issues(
        in draft: AIProgramDraft,
        expectedWeeks: Int? = nil,
        allowedDayIndexes: Set<Int>? = nil,
        maximumSessionsPerWeek: Int? = nil,
        lockedDayKeys: Set<String> = [],
        requireFullWeeks: Bool = false,
        requireExecutableWorkouts: Bool = false,
        allowRestOnly: Bool = false
    ) -> [String] {
        var issues: [String] = []
        if draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append("missing_title")
        }
        if draft.weeks.isEmpty || draft.weeks.count > 52 {
            issues.append("invalid_week_count")
        }
        if let expectedWeeks, draft.weeks.count != expectedWeeks {
            issues.append("incomplete_program")
        }
        if draft.sessionCount == 0 && !allowRestOnly {
            issues.append("no_sessions")
        }

        for (index, week) in draft.weeks.enumerated() {
            if week.weekNumber != index + 1 {
                issues.append("week_order")
            }

            let indices = week.days.map(\.dayIndex)
            if requireFullWeeks && Set(indices) != Set(1...7) {
                issues.append("incomplete_week_days")
            }
            let weekSessionCount = week.days.reduce(0) { $0 + $1.sessions.count }
            if let maximumSessionsPerWeek, weekSessionCount > maximumSessionsPerWeek {
                issues.append("exceeds_weekly_session_limit")
            }
            if Set(indices).count != indices.count ||
                indices.contains(where: { !(1...7).contains($0) }) {
                issues.append("invalid_day_indices")
            }

            for day in week.days {
                if !day.sessions.isEmpty,
                   let allowedDayIndexes,
                   !allowedDayIndexes.contains(day.dayIndex) {
                    issues.append("outside_available_days")
                }
                if !day.sessions.isEmpty,
                   lockedDayKeys.contains("\(week.weekNumber):\(day.dayIndex)") {
                    issues.append("overwrites_existing_workout")
                }
                if requireFullWeeks && day.sessions.count > 1 {
                    issues.append("multiple_sessions_on_day")
                }
                if day.sessions.count > 5 {
                    issues.append("too_many_daily_sessions")
                }
                for workout in day.sessions {
                    if workout.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        issues.append("missing_workout_title")
                    }
                    if let duration = workout.durationMinutes,
                       !(1...360).contains(duration) {
                        issues.append("invalid_duration")
                    }
                    if let distance = workout.targetDistanceKilometers,
                       !distance.isFinite || distance <= 0 {
                        issues.append("invalid_distance")
                    }
                    if let pace = workout.targetPaceSecondsPerKilometer,
                       !pace.isFinite || pace <= 0 {
                        issues.append("invalid_pace")
                    }
                    if requireExecutableWorkouts {
                        // Native user-edited recipes are authoritative; the
                        // compact AI copy may be stale. Validate raw generated
                        // steps before conversion can drop malformed targets.
                        if workout.authoredWorkout == nil {
                            issues.append(contentsOf: generatedStepIssues(workout))
                        }
                        let authored = workout.authoredWorkout?.resolvedWorkoutBlocks ?? []
                        issues.append(contentsOf: nativeBlockIssues(authored))
                        let isStrength = workout.kind == "strength"
                        let isCardio = workout.kind == "running" ||
                            workout.kind == "walking"
                        let playableStrength = workout.exercises.contains {
                            !$0.name.trimmingCharacters(
                                in: .whitespacesAndNewlines
                            ).isEmpty && $0.sets > 0 &&
                                ($0.reps ?? 0) > 0
                        } || (workout.blocks ?? []).contains {
                            $0.kind == "exercise" &&
                                (($0.repetitions ?? 0) > 0 ||
                                 ($0.durationSeconds ?? 0) > 0)
                        } || authored.contains {
                            $0.kind == .exercise &&
                                (($0.repetitions ?? 0) > 0 ||
                                 ($0.durationSeconds ?? 0) > 0)
                        }
                        if isStrength && !playableStrength {
                            issues.append("strength_missing_structured_sets")
                        }
                        if isCardio {
                            let timedBlocks = (workout.blocks ?? []).filter {
                                $0.kind == "run" &&
                                (($0.durationSeconds ?? 0) > 0 ||
                                 ($0.distanceMeters ?? 0) > 0)
                            }
                            let authoredRun = authored.contains {
                                $0.kind == .run &&
                                    (($0.durationSeconds ?? 0) > 0 ||
                                     ($0.distanceMeters ?? 0) > 0)
                            }
                            if timedBlocks.isEmpty && !authoredRun &&
                                (workout.durationMinutes ?? 0) <= 0 &&
                                (workout.targetDistanceKilometers ?? 0) <= 0 {
                                issues.append("cardio_missing_executable_target")
                            }
                            let lower = workout.title.lowercased()
                            let interval = lower.contains("interval") ||
                                lower.contains("intervall") ||
                                lower.contains("4x4") ||
                                lower.contains("4×4")
                            if interval {
                                let main = (workout.blocks ?? []).filter {
                                    $0.kind == "run" && $0.phase == "main"
                                }.count
                                let recovery = (workout.blocks ?? []).contains {
                                    $0.kind == "rest" || $0.phase == "recovery"
                                }
                                let actualMain = authored.filter {
                                    $0.kind == .run && $0.resolvedPhase == .main
                                }.count
                                let actualRecovery = authored.contains {
                                    $0.kind == .rest || $0.resolvedPhase == .recovery
                                }
                                if (main < 2 || !recovery) &&
                                    (actualMain < 2 || !actualRecovery) {
                                    issues.append("interval_missing_drags")
                                }
                            }
                        }
                    }

                    for exercise in workout.exercises {
                        if exercise.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                           !(1...30).contains(exercise.sets) ||
                           exercise.reps.map({ !(1...1000).contains($0) }) == true ||
                           exercise.restSeconds.map({ !(0...3600).contains($0) }) == true ||
                           exercise.targetRPE.map({ !$0.isFinite || !(1...10).contains($0) }) == true {
                            issues.append("invalid_exercise")
                        }
                    }
                }
            }
        }

        return Array(Set(issues)).sorted()
    }

    /// The compact model response is not a trusted execution recipe.
    /// Match the conversion limits so approval cannot silently lose steps
    /// or turn malformed prescriptions into open-ended activities.
    static func generatedStepIssues(_ workout: AIProgramDraftSession) -> [String] {
        let steps = workout.blocks ?? []
        var issues: [String] = []
        if steps.count > 100 { issues.append("too_many_ai_blocks") }
        let cardio = workout.kind == "running" || workout.kind == "walking"
        for step in steps {
            guard let kind = WorkoutTemplateBlockKind(rawValue: step.kind),
                  WorkoutPhaseKind(rawValue: step.phase) != nil,
                  !step.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                issues.append("invalid_ai_step")
                continue
            }
            if cardio && kind != .run && kind != .rest && kind != .note {
                issues.append("incompatible_ai_step")
            }
            if step.durationSeconds.map({ !$0.isFinite || $0 <= 0 || $0 > 21600 }) == true ||
                step.distanceMeters.map({ !$0.isFinite || $0 <= 0 }) == true ||
                step.repetitions.map({ !(1...100).contains($0) }) == true ||
                step.targetPaceSecondsPerKilometer.map({ !$0.isFinite || !(120...1200).contains($0) }) == true ||
                step.treadmillInclinePercent.map({ !$0.isFinite || !(0...20).contains($0) }) == true ||
                step.targetHeartRateZone.map({ !(1...5).contains($0) }) == true ||
                step.targetEffortRPE.map({ !(1...10).contains($0) }) == true {
                issues.append("invalid_ai_step_target")
            }
            if kind == .run && step.durationSeconds == nil && step.distanceMeters == nil {
                issues.append("ai_run_missing_target")
            }
            if kind == .exercise && (step.repetitions ?? 0) <= 0 && (step.durationSeconds ?? 0) <= 0 {
                issues.append("ai_exercise_missing_target")
            }
        }
        return Array(Set(issues)).sorted()
    }

    /// Reject malformed values before timeline expansion or scheduling.
    static func nativeBlockIssues(_ blocks: [WorkoutTemplateBlock]) -> [String] {
        var issues = timedGroupIssues(blocks)
        if blocks.count > 200 { issues.append("too_many_blocks") }
        for block in blocks {
            if block.durationSeconds.map({ !$0.isFinite || $0 < 0 || ($0 == 0 && block.kind != .rest) || $0 > 21600 }) == true ||
                block.distanceMeters.map({ !$0.isFinite || $0 <= 0 }) == true ||
                block.targetWeightKilograms.map({ !$0.isFinite || $0 < 0 }) == true ||
                block.targetResistanceLevel.map({ !(1...10).contains($0) || block.kind != .exercise ||
                    block.targetWeightKilograms != nil || block.exerciseSnapshot?.defaultStrengthLoadKind != .resistanceLevel }) == true ||
                block.repetitions.map({ !(1...1000).contains($0) }) == true ||
                block.setCount.map({ !(1...30).contains($0) }) == true ||
                block.groupRounds.map({ !(1...60).contains($0) }) == true ||
                block.targetEffortRPE.map({ !(1...10).contains($0) }) == true {
                issues.append("invalid_native_target")
            }
            if (block.groupKind == nil) != (block.groupID == nil) {
                issues.append("invalid_group_identity")
            }
        }
        for id in Set(blocks.compactMap(\.groupID)) {
            let members = blocks.filter { $0.groupID == id }
            let indices = blocks.indices.filter { blocks[$0].groupID == id }
            if let lo = indices.first, let hi = indices.last, hi - lo + 1 != indices.count {
                issues.append("noncontiguous_group")
            }
            if let first = members.first, first.groupKind == .circuit || first.groupKind == .superset {
                let exercises = members.filter { $0.kind == .exercise }
                if exercises.count < 2 || exercises.contains(where: {
                    ($0.repetitions ?? 0) <= 0 && ($0.durationSeconds ?? 0) <= 0
                }) { issues.append("invalid_round_group_stations") }
            }
            if let first = members.first, members.contains(where: {
                $0.groupKind != first.groupKind || $0.groupRounds != first.groupRounds
            }) { issues.append("inconsistent_group_targets") }
        }
        return Array(Set(issues)).sorted()
    }

    /// Check native clock groups before expansion. The AMRAP deadline,
    /// not a fabricated round limit, governs execution.
    static func timedGroupIssues(_ blocks: [WorkoutTemplateBlock]) -> [String] {
        var issues: [String] = []
        let timed = blocks.filter { $0.groupKind == .emom || $0.groupKind == .amrap }
        if timed.contains(where: { $0.groupID == nil }) { issues.append("timed_group_missing_id") }
        for id in Set(timed.compactMap(\.groupID)) {
            let members = blocks.filter { $0.groupID == id }
            guard let first = members.first, let kind = first.groupKind,
                  let clock = first.groupClockSeconds, clock.isFinite,
                  clock > 0, clock <= 3600,
                  members.allSatisfy({ $0.groupKind == kind && $0.groupClockSeconds == clock }) else {
                issues.append("invalid_timed_group_clock")
                continue
            }
            let indices = blocks.indices.filter { blocks[$0].groupID == id }
            if let lo = indices.first, let hi = indices.last, hi - lo + 1 != indices.count {
                issues.append("noncontiguous_timed_group")
            }
            let exercises = members.filter { $0.kind == .exercise }
            if exercises.isEmpty || exercises.contains(where: {
                ($0.repetitions ?? 0) <= 0 && ($0.durationSeconds ?? 0) <= 0
            }) { issues.append("timed_group_missing_station") }
            if kind == .emom {
                let rounds = first.groupRounds ?? 1
                if !(1...60).contains(rounds) || members.contains(where: { ($0.groupRounds ?? 1) != rounds }) ||
                    clock * Double(rounds) * Double(exercises.count) > 14400 {
                    issues.append("invalid_emom_rounds")
                }
            }
        }
        return Array(Set(issues)).sorted()
    }
}
