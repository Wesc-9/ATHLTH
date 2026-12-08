import SwiftUI

/// Compact selector for the basic cardio tiles. Full library browsing remains
/// available through the separate Add exercise action.
struct ATHLTHRunningExercisePickerView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    let userID: UUID
    let phase: WorkoutPhaseKind
    var walkingOnly = false
    let onSelect: ([WorkoutTemplateBlock]) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(ATHLTHCardioChoice.allCases) { choice in
                Button {
                    guard let block = choice.libraryBlock(walking: walkingOnly, entries: exerciseLibrary.selectableExercises, phase: phase) else { return }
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
                .disabled(choice.libraryBlock(walking: walkingOnly, entries: exerciseLibrary.selectableExercises, phase: phase) == nil)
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
