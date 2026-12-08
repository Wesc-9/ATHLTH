import SwiftUI

/// Shared visual sizing; the actual tap targets stay 44 points high.
enum ATHLTHWorkoutHeaderMetrics {
    static let modeWidth: CGFloat = 112
    static let modeHeight: CGFloat = 26
    static let gearDiameter: CGFloat = 28
    static let hitHeight: CGFloat = 44
}

/// Compatibility entry point for older callers. Not a mode preference.
struct ATHLTHPlannerModeSwitch: View {
    @Binding var advanced: Bool

    var body: some View {
        Button { advanced.toggle() } label: {
            Label(advanced
                  ? ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")
                  : ATHLTHLocalization.choose(english: "Workout builder", norwegian: "Øktbygger"),
                  systemImage: advanced ? "checkmark" : "slider.horizontal.3")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(minHeight: ATHLTHWorkoutHeaderMetrics.hitHeight)
        }
        .buttonStyle(.plain)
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
