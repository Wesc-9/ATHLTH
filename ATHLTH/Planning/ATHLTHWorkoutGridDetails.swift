import SwiftUI

/// The workout exercise filter must select a real movement, not arbitrary
/// keyword matches against marketing descriptions or muscle groups.
struct ATHLTHWorkoutExerciseFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedExercise: String?
    let exerciseNames: [String]
    @State private var query = ""

    private var visibleExercises: [String] {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return exerciseNames
        }
        return exerciseNames.filter {
            $0.localizedStandardContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Button {
                    selectedExercise = nil
                    dismiss()
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "All exercises", norwegian: "Alle øvelser"
                        ),
                        systemImage: selectedExercise == nil
                            ? "checkmark.circle.fill" : "square.grid.2x2"
                    )
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                }

                ForEach(visibleExercises, id: \.self) { name in
                    Button {
                        selectedExercise = name
                        dismiss()
                    } label: {
                        HStack(spacing: 11) {
                            Image(systemName: "dumbbell")
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            Text(name)
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            Spacer(minLength: 2)
                            if ATHLTHWorkoutLibraryExerciseIndex.normalize(
                                selectedExercise ?? ""
                            ) == ATHLTHWorkoutLibraryExerciseIndex.normalize(name) {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            }
                        }
                        .frame(minHeight: 43)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .scrollContentBackground(.hidden)
            .background(ATHLTHPlanDesign.warmCanvas)
            .searchable(
                text: $query,
                prompt: ATHLTHLocalization.choose(
                    english: "Search exercises in workouts",
                    norwegian: "Søk etter øvelse i treningsøkter"
                )
            )
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Find workouts by exercise",
                norwegian: "Finn økter med en øvelse"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(ATHLTHLocalization.choose(
                        english: "Close", norwegian: "Lukk"
                    )) { dismiss() }
                }
            }
            .overlay {
                if visibleExercises.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
    }
}
