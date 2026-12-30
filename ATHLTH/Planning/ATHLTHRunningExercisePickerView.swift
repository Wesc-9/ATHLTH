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
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(ATHLTHLocalization.choose(english: "Choose activity", norwegian: "Velg aktivitet"))
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .frame(width: 34, height: 34)
                        .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk"))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(combinedCardio ? [walkingOnly, !walkingOnly] : [walkingOnly], id: \.self) { walking in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(walking
                                 ? ATHLTHLocalization.choose(english: "Walking", norwegian: "Gå")
                                 : ATHLTHLocalization.choose(english: "Running", norwegian: "Løping"))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                .padding(.leading, 4)
                                .accessibilityAddTraits(.isHeader)
                            VStack(spacing: 10) {
                                ForEach(ATHLTHCardioChoice.allCases) { choice in
                                    cardioRow(choice, walking: walking)
                                }
                            }
                        }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .accessibilityAction(.escape) { dismiss() }
    }

    private func cardioRow(_ choice: ATHLTHCardioChoice, walking: Bool) -> some View {
        let available = choice.libraryEntry(walking: walking, entries: exerciseLibrary.selectableExercises)
        return Button {
            guard let entry = available else { return }
            onSelect([ATHLTHRunningLibraryExerciseAdapter.block(for: entry, phase: phase)])
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Group {
                    if let available, available.imageStartURL != nil {
                        // Same picture as the exercise has in the library.
                        ExerciseArtwork(entry: available, size: 52).equatable()
                    } else {
                        Image(systemName: choice.symbol(walking: walking))
                            .font(.system(size: 24, weight: .medium))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(width: 52, height: 52)
                            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                .accessibilityHidden(true)
                Text(choice.title(walking: walking))
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 44, height: 44)
                    .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(available == nil)
        .opacity(available == nil ? 0.48 : 1)
        .accessibilityIdentifier("athlth-cardio-choice-\(walking ? "walk" : "run")-\(choice)")
    }
}
