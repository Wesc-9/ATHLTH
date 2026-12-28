import SwiftUI

/// The coach list lives inside many different scroll views. It hands its two
/// add actions up to the host, which pins them to the bottom of the screen.
struct ATHLTHCoachAddBarActions: Equatable, Sendable {
    let id: String
    let addGroup: @MainActor @Sendable () -> Void
    let addCommand: @MainActor @Sendable () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

struct ATHLTHCoachAddBarKey: PreferenceKey {
    static var defaultValue: ATHLTHCoachAddBarActions? { nil }

    static func reduce(value: inout ATHLTHCoachAddBarActions?,
                       nextValue: () -> ATHLTHCoachAddBarActions?) {
        value = value ?? nextValue()
    }
}

extension EnvironmentValues {
    @Entry var athlthCoachAddBarIsPinned = false
}

struct ATHLTHCoachAddButtons: View {
    let addGroup: () -> Void
    let addCommand: () -> Void

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: addGroup) {
                Label(tr("Add group", "Legg til gruppe"), systemImage: "plus.circle")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(ATHLTHTheme.onPremiumAccent)
                    .background(ATHLTHTheme.premiumGold, in: RoundedRectangle(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-coach-add-group")

            Button(action: addCommand) {
                Label(tr("Add command", "Legg til kommando"), systemImage: "waveform.badge.plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .background(ATHLTHTheme.planPaleGold, in: RoundedRectangle(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-coach-add-general-command")
        }
    }
}

private struct ATHLTHCoachAddBarModifier: ViewModifier {
    @State private var actions: ATHLTHCoachAddBarActions?

    func body(content: Content) -> some View {
        content
            .environment(\.athlthCoachAddBarIsPinned, true)
            .onPreferenceChange(ATHLTHCoachAddBarKey.self) { value in
                Task { @MainActor in actions = value }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let actions {
                    ATHLTHCoachAddButtons(addGroup: actions.addGroup, addCommand: actions.addCommand)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(maxWidth: 650)
                        .frame(maxWidth: .infinity)
                        .background(ATHLTHPlanDesign.canvas)
                }
            }
    }
}

extension View {
    /// Apply to the scroll view that contains an Audio Coach list.
    func athlthCoachAddBar() -> some View {
        modifier(ATHLTHCoachAddBarModifier())
    }
}
