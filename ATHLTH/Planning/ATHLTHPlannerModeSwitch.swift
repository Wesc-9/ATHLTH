import SwiftUI

/// Small, low-contrast plan mode selector, with full-sized hit areas.
struct ATHLTHPlannerModeSwitch: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    @Binding var advanced: Bool

    var body: some View {
        HStack(spacing: 2) {
            option(
                ATHLTHLocalization.choose(english: "Simple", norwegian: "Enkel"),
                selected: !advanced
            ) { advanced = false }
            option(
                ATHLTHLocalization.choose(english: "Advanced", norwegian: "Avansert"),
                selected: advanced
            ) { advanced = true }
        }
        .padding(.horizontal, 3)
        .frame(width: 128, height: 44)
        .background {
            Capsule()
                .fill(advancedColors ? ATHLTHAdvancedWorkoutPalette.canvas : ATHLTHPlanDesign.canvas)
                .frame(height: 30)
        }
        .overlay {
            Capsule()
                .strokeBorder(advancedColors ? ATHLTHAdvancedWorkoutPalette.rule : ATHLTHPlanDesign.outline, lineWidth: 0.65)
                .frame(height: 30)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ATHLTHLocalization.choose(
            english: "Workout editor mode", norwegian: "Visning av øktbygger"
        ))
    }

    private func option(
        _ label: String, selected: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(label)
                .font(.caption.weight(selected ? .semibold : .regular))
                .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background {
                    if selected {
                        Capsule()
                            .fill((advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface))
                            .shadow(color: (advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink).opacity(0.08),
                                    radius: 2, y: 1)
                    }
                }
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}
