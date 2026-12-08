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
    var combinedCardio = false
    let onSelect: ([WorkoutTemplateBlock]) -> Void

    var body: some View {
        if compact || combinedCardio {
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
        ScrollView {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(combinedCardio ? [false, true] : [walkingOnly], id: \.self) { walking in
                    ForEach(ATHLTHCardioChoice.allCases) { choice in
                        cardioRow(choice, walking: walking)
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle(combinedCardio
            ? ATHLTHLocalization.choose(english: "Running and walking", norwegian: "Løping og gå")
            : ATHLTHLocalization.choose(english: "Choose exercise", norwegian: "Velg øvelse"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) { dismiss() }
            }
        }
    }

    private func cardioRow(_ choice: ATHLTHCardioChoice, walking: Bool) -> some View {
        let available = choice.libraryEntry(walking: walking, entries: exerciseLibrary.selectableExercises)
        return Button {
            guard let entry = available else { return }
            onSelect([ATHLTHRunningLibraryExerciseAdapter.block(for: entry, phase: phase)])
            dismiss()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: choice.symbol(walking: walking))
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 30)
                Text(choice.title(walking: walking))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Image(systemName: "plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .background(ATHLTHPlanDesign.selectedSurface.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(available == nil)
        .accessibilityIdentifier("athlth-cardio-choice-\(walking ? "walk" : "run")-\(choice)")
    }
}
