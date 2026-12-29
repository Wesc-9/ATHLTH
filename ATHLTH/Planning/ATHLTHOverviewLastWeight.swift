import SwiftUI
import UIKit

/// What the athlete lifted the last time they did an exercise.
struct ATHLTHLastLift: Equatable {
    let weightKilograms: Double
    let repetitions: Int

    var text: String {
        "\(repetitions) × " + weightKilograms.formatted(.number.precision(.fractionLength(0...2))) + " kg"
    }

    /// Exercises with one plain weight. Own targets per set, falling drop-set
    /// weights and loads the author has given are never replaced.
    static func applies(to block: WorkoutTemplateBlock) -> Bool {
        block.kind == .exercise && !block.isRestOrActiveRecovery &&
            (block.repetitions ?? 0) > 0 && block.durationSeconds == nil &&
            block.individualSetTargets?.isEmpty != false && block.compoundExerciseID == nil &&
            block.sourceLoadAlternativesKilograms?.isEmpty != false &&
            block.targetResistanceLevel == nil && block.assessmentMethod == nil &&
            block.groupKind != .dropSet
    }

    /// The weight used for most sets the last time; the heaviest of equals.
    /// `recent` is newest first.
    static func find(_ snapshot: ExerciseSnapshot, in recent: [StrengthWorkoutLog]) -> ATHLTHLastLift? {
        for workout in recent {
            let sets = workout.exercises
                .filter {
                    $0.isEmbeddedRunningInterval != true && $0.groupStyle != .dropSet &&
                        mayMatch(snapshot, $0.exercise) &&
                        ATHLTHCoachStrengthComparableHistory.isSameExercise(snapshot, $0.exercise)
                }
                .flatMap(\.sets)
                .filter {
                    $0.countsTowardTrainingLoad && $0.recordsWeight != false && $0.resolvedLoadKind == .weightKilograms
                }
            let lifts = sets.compactMap { set -> ATHLTHLastLift? in
                guard let reps = set.resolvedCompletedReps, reps > 0,
                      let weight = set.completedWeightKilograms, weight.isFinite, weight > 0 else { return nil }
                return ATHLTHLastLift(weightKilograms: weight, repetitions: reps)
            }
            let counts = Dictionary(lifts.map { ($0.weightKilograms, 1) }, uniquingKeysWith: +)
            guard let usual = counts.max(by: { ($0.value, $0.key) < ($1.value, $1.key) })?.key else { continue }
            return lifts.first { $0.weightKilograms == usual }
        }
        return nil
    }

    /// A quick look before the full comparison, which folds every name.
    private static func mayMatch(_ lhs: ExerciseSnapshot, _ rhs: ExerciseSnapshot) -> Bool {
        switch (lhs.libraryExerciseID, rhs.libraryExerciseID) {
        case let (left?, right?):
            return left == right || ATHLTHExerciseReferenceResolver.areReviewedAliases(left, right)
        case (nil, nil): return true
        default: return false
        }
    }
}

/// Looks each exercise up once for every change in the history.
@MainActor
enum ATHLTHLastLifts {
    private static var revision: UUID?
    private static var recent: [StrengthWorkoutLog] = []
    private static var found: [ExerciseSnapshot: ATHLTHLastLift?] = [:]

    static func lift(for snapshot: ExerciseSnapshot, in store: StrengthWorkoutStore) -> ATHLTHLastLift? {
        if revision != store.workoutHistoryRevision {
            revision = store.workoutHistoryRevision
            recent = ATHLTHCoachStrengthComparableHistory.independentCompletedWorkouts(
                store.workoutHistory, now: Date(), earliest: .distantPast)
            found = [:]
        }
        if let known = found[snapshot] { return known }
        let lift = ATHLTHLastLift.find(snapshot, in: recent)
        found.updateValue(lift, forKey: snapshot)
        return lift
    }
}

/// "Last: 8 × 60 kg" under an exercise. Nothing is filled in until the
/// athlete taps. Only this line follows the strength history, not the editor.
struct ATHLTHOverviewLastWeightLine: View {
    @EnvironmentObject private var strengthHistory: StrengthWorkoutStore

    let snapshot: ExerciseSnapshot
    let ownerID: UUID
    let chosenWeight: Double?
    var leading: CGFloat = 0
    let onUse: (Double) -> Void

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        if strengthHistory.recordingAccountID == ownerID,
           let last = ATHLTHLastLifts.lift(for: snapshot, in: strengthHistory) {
            Group {
                if chosenWeight == nil {
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        onUse(last.weightKilograms)
                    } label: {
                        HStack(spacing: 6) {
                            Text(tr("Last: ", "Sist: ") + last.text)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            Text(tr("Use", "Bruk"))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(ATHLTHPlanDesign.surface, in: Capsule())
                                .overlay { Capsule().strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8) }
                        }
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr("Last time ", "Sist ") + last.text)
                    .accessibilityHint(tr("Uses this weight", "Bruker denne vekten"))
                    .accessibilityIdentifier("athlth-overview-use-last-weight")
                } else {
                    Text(tr("Last: ", "Sist: ") + last.text)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .padding(.bottom, 5)
                }
            }
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.leading, leading)
        }
    }
}
