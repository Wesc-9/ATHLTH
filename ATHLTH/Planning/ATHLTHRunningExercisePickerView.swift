import SwiftUI

/// Reuse the illustrated exercise library and its public, mine and favorite
/// scopes. The initial activity is a removable browse filter, not a second
/// cardio database.
struct ATHLTHRunningExercisePickerView: View {
    @Environment(\.dismiss) private var dismiss
    let userID: UUID
    let phase: WorkoutPhaseKind
    var walkingOnly = false
    let onSelect: ([WorkoutTemplateBlock]) -> Void

    var body: some View {
        ExerciseLibraryView(
            initialActivity: walkingOnly ? .walking : .running,
            insertionPhase: phase,
            onSelectCompound: { blocks in
                onSelect(ATHLTHIntervalRecipeEditing.forEditing(blocks))
                dismiss()
            },
            selectionTitle: ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser"),
            selectionActionTitle: ATHLTHLocalization.choose(english: "Add to workout", norwegian: "Legg til i økten"),
            onSelect: { entry in
                onSelect([ATHLTHRunningLibraryExerciseAdapter.block(for: entry, phase: phase)])
                dismiss()
            }
        )
    }
}
