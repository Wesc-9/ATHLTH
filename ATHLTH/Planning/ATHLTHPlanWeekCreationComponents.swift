import SwiftUI

/// Two presentations of the same dated training-plan model, not two engines.
enum ATHLTHPlanWeekPlanningApproach: String, Codable {
    case quick
    case guided
}

struct ATHLTHPlanWeekApproachCard: View {
    let icon: String
    let title: String
    let subtitle: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 13) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .frame(width: 48, height: 48)
                    .background(ATHLTHPlanDesign.selectedSurface,
                                in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 5) {
                    Text(title)
                        .font(.system(size: 19, weight: .semibold, design: .serif))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 2)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 90, alignment: .leading)
            .athlthPlanCard(radius: 22)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title + ". " + subtitle)
    }
}

/// Pick a whole workout recipe, never a lone exercise.
struct ATHLTHPlanWorkoutLibraryPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var didChoose = false
    let onSelect: (PlannedSession) -> Void

    var body: some View {
        NavigationStack {
            ATHLTHUnifiedWorkoutsLibraryView(onSelectPlanned: { workout in
                // A second tap while the page closes must not add it twice.
                guard !didChoose else { return }
                didChoose = true
                onSelect(workout)
                dismiss()
            })
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Add workout", norwegian: "Legg til treningsøkt"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) {
                        dismiss()
                    }
                    .accessibilityIdentifier("plan-workout-library-close")
                }
            }
        }
        .presentationDetents([.large])
    }
}
