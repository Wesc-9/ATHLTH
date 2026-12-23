import Foundation

/// Evidence-based indicators for goals linked to an ATHLTH training plan.
/// A numerical result is only shown when recorded data support it.
enum ATHLTHTrainGoalEvidence {
    struct Result {
        let observed: Double?
        let baseline: Double?
        let target: Double?
        let unit: String?
        let completionFraction: Double?
        let evidenceLabel: String
        let description: String
        let sampleCount: Int

        var hasEvidence: Bool { observed != nil }
    }

    static func evaluate(
        goal: ATHLTHGoal,
        plan: TrainingPlan,
        strengthHistory: [StrengthWorkoutLog],
        completedSessionIDs: Set<UUID>
    ) -> Result {
        guard goal.linkedTrainingPlanID == plan.id else {
            return .init(
                observed: nil, baseline: nil, target: nil,
                unit: nil, completionFraction: nil,
                evidenceLabel: ATHLTHLocalization.choose(english: "Not linked", norwegian: "Ikke tilknyttet"),
                description: ATHLTHLocalization.choose(english: "This goal is not linked to the chosen training plan.", norwegian: "Målet er ikke knyttet til den valgte treningsplanen."),
                sampleCount: 0
            )
        }

        guard let target = goal.target else {
            return .init(
                observed: nil, baseline: nil, target: nil,
                unit: nil, completionFraction: nil,
                evidenceLabel: ATHLTHLocalization.choose(english: "Manual goal", norwegian: "Manuelt mål"),
                description: ATHLTHLocalization.choose(english: "No numerical target. See the goal's milestones for progress.", norwegian: "Ikke noe tallfestet mål. Se delmålene for fremgang."),
                sampleCount: 0
            )
        }

        switch target.metric {
        case .workoutCount:
            // Only workouts explicitly completed against this plan count.
            let value = Double(completedSessionIDs.count)
            return .init(
                observed: value,
                baseline: target.baselineValue ?? 0,
                target: target.targetValue,
                unit: ATHLTHLocalization.choose(english: "workouts", norwegian: "økter"),
                completionFraction: ratio(
                    current: value,
                    baseline: target.baselineValue ?? 0,
                    target: target.targetValue
                ),
                evidenceLabel: ATHLTHLocalization.choose(english: "Plan session completions", norwegian: "Fullførte økter i planen"),
                description: ATHLTHLocalization.choose(english: "Counts completed planned workouts only; future sessions never count.", norwegian: "Teller bare fullførte planlagte økter. Kommende økter teller ikke."),
                sampleCount: completedSessionIDs.count
            )

        case .strengthWeightKilograms:
            let rawName = target.exerciseName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !rawName.isEmpty else {
                return unavailable(target: target, reason: ATHLTHLocalization.choose(english: "Choose an exercise for this strength goal.", norwegian: "Velg en øvelse for styrkemålet."))
            }

            // ATHLTH strength data are joined through planned-session IDs.
            // Never infer that a similarly named unrelated workout belongs to this plan.
            let plannedIDs = Set(plan.weeks.flatMap(\.days).flatMap(\.sessions).map(\.id))
            let logged = strengthHistory.filter {
                $0.isFinished && $0.plannedSessionID.map(plannedIDs.contains) == true
            }
            let weights = logged.flatMap(\.exercises)
                .filter {
                    $0.exercise.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        .localizedCaseInsensitiveCompare(rawName) == .orderedSame
                }
                .flatMap(\.sets)
                .filter {
                    $0.isCompleted && $0.isWarmUp != true &&
                    $0.plannedSetType != .warmUp
                }
                .flatMap { set -> [Double] in
                    // Sets with multiple effort segments should use their
                    // actual recorded loads instead of an empty aggregate.
                    if let segments = set.effortSegments, !segments.isEmpty {
                        return segments.compactMap(\.weightKilograms)
                            .filter { $0.isFinite && $0 >= 0 }
                    }
                    guard let weight = set.completedWeightKilograms,
                          weight.isFinite, weight >= 0 else { return [] }
                    return [weight]
                }
            guard let best = weights.max() else {
                return unavailable(
                    target: target,
                    reason: ATHLTHLocalization.choose(english: "No linked, completed working set with a recorded weight for this exercise.", norwegian: "Ingen fullførte arbeidssett med registrert vekt for denne øvelsen.")
                )
            }
            return .init(
                observed: best,
                baseline: target.baselineValue,
                target: target.targetValue,
                unit: "kg",
                completionFraction: target.baselineValue.flatMap {
                    ratio(current: best, baseline: $0, target: target.targetValue)
                },
                evidenceLabel: ATHLTHLocalization.choose(english: "Recorded working-set load", norwegian: "Registrert vekt i arbeidssett"),
                description: ATHLTHLocalization.choose(english: "Highest recorded working-set weight for this exercise in linked ATHLTH strength sessions. Not estimated 1RM.", norwegian: "Høyeste registrerte vekt i arbeidssett for øvelsen i tilknyttede styrkeøkter. Ikke estimert 1RM."),
                sampleCount: weights.count
            )

        default:
            return unavailable(
                target: target,
                reason: ATHLTHLocalization.choose(english: "This metric is managed by ATHLTH Goals. No unsupported plan-specific estimate is shown.", norwegian: "Dette følges i Mål. Vi viser ikke et anslag for planen når det ikke støttes.")
            )
        }
    }

    private static func unavailable(target: GoalTarget, reason: String) -> Result {
        Result(
            observed: nil,
            baseline: target.baselineValue,
            target: target.targetValue,
            unit: target.unit,
            completionFraction: nil,
            evidenceLabel: ATHLTHLocalization.choose(english: "Waiting for verified results", norwegian: "Venter på bekreftede resultater"),
            description: reason,
            sampleCount: 0
        )
    }

    private static func ratio(current: Double, baseline: Double, target: Double) -> Double? {
        guard current.isFinite, baseline.isFinite, target.isFinite,
              target > baseline else { return nil }
        return min(max((current - baseline) / (target - baseline), 0), 1)
    }
}
