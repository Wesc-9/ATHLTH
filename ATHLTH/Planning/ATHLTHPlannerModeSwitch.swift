import SwiftUI

/// Shared visual sizing; the actual tap targets stay 44 points high.
enum ATHLTHWorkoutHeaderMetrics {
    static let modeWidth: CGFloat = 112
    static let modeHeight: CGFloat = 26
    static let gearDiameter: CGFloat = 28
    static let hitHeight: CGFloat = 44
}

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
        .padding(.horizontal, 2)
        .frame(width: ATHLTHWorkoutHeaderMetrics.modeWidth, height: ATHLTHWorkoutHeaderMetrics.hitHeight)
        .background {
            Capsule()
                .fill(advancedColors ? ATHLTHAdvancedWorkoutPalette.canvas : ATHLTHPlanDesign.canvas)
                .frame(height: ATHLTHWorkoutHeaderMetrics.modeHeight)
        }
        .overlay {
            Capsule()
                .strokeBorder(advancedColors ? ATHLTHAdvancedWorkoutPalette.rule : ATHLTHPlanDesign.outline, lineWidth: 0.65)
                .frame(height: ATHLTHWorkoutHeaderMetrics.modeHeight)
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
                .font(.system(size: 11, weight: selected ? .semibold : .regular))
                .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: 22)
                .background {
                    if selected {
                        Capsule()
                            .fill((advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface))
                            .shadow(color: (advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink).opacity(0.08),
                                    radius: 2, y: 1)
                    }
                }
                .frame(height: ATHLTHWorkoutHeaderMetrics.hitHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// Use the same compact gear artwork in Menu, NavigationLink and Button.
struct ATHLTHWorkoutHeaderSettingsLabel: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    var body: some View {
        Image(systemName: "gearshape")
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze)
            .frame(width: ATHLTHWorkoutHeaderMetrics.gearDiameter,
                   height: ATHLTHWorkoutHeaderMetrics.gearDiameter)
            .background(advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface, in: Circle())
            .frame(width: 44, height: ATHLTHWorkoutHeaderMetrics.hitHeight)
            .contentShape(Rectangle())
    }
}
