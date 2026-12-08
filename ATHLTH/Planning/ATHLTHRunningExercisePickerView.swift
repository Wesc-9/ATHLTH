import SwiftUI

/// Compact selector for the basic cardio tiles. Full library browsing remains
/// available through the separate Add exercise action.
struct ATHLTHRunningExercisePickerView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    let userID: UUID
    let phase: WorkoutPhaseKind
    var walkingOnly = false
    var compact = false
    let onSelect: ([WorkoutTemplateBlock]) -> Void

    var body: some View {
        if compact {
            compactChoices
        } else {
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

    private var compactChoices: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(ATHLTHCardioChoice.allCases) { choice in
                let available = choice.libraryEntry(walking: walkingOnly, entries: exerciseLibrary.selectableExercises)
                Button {
                    guard let entry = available else { return }
                    let block = ATHLTHRunningLibraryExerciseAdapter.block(for: entry, phase: phase)
                    onSelect([block])
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: choice.symbol(walking: walkingOnly))
                            .frame(width: 32)
                        Text(choice.title(walking: walkingOnly))
                            .font(.headline)
                        Spacer()
                        Image(systemName: "plus")
                    }
                    .padding(14)
                    .athlthTrainPaper()
                }
                .buttonStyle(.plain)
                .disabled(available == nil)
            }
            Spacer(minLength: 0)
        }
        .padding()
        .navigationTitle(ATHLTHLocalization.choose(english: "Choose exercise", norwegian: "Velg øvelse"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) { dismiss() }
            }
        }
    }
}
