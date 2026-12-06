import SwiftUI

/// The running-session picker uses the same canonical exercise directory
/// as the Exercises tab. Personal saved main sections, old presets and
/// published running workout mains cannot diverge into duplicate pickers.
struct ATHLTHRunningExercisePickerView: View {
    @Environment(\.dismiss) private var dismiss

    let userID: UUID
    let phase: WorkoutPhaseKind
    var walkingOnly = false
    let onSelect: ([WorkoutTemplateBlock]) -> Void

    var body: some View {
        ATHLTHCompoundExerciseLibraryView(
            runningOnly: !walkingOnly, walkingOnly: walkingOnly, insertionPhase: phase,
            onSelect: { blocks in
                onSelect(ATHLTHIntervalRecipeEditing.forEditing(blocks))
                dismiss()
            }
        )
        .navigationTitle(ATHLTHLocalization.choose(
            english: walkingOnly ? "Add walking exercise" : "Add running exercise", norwegian: walkingOnly ? "Legg til gåøvelse" : "Legg til løpeøvelse"
        ))
    }
}
