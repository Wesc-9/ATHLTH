import SwiftUI

/// One fixed bottom action surface shared by iPhone running, strength,
/// and the structured multi-sport workout player.
/// Strength keeps its existing media, instructions and inline set inputs;
/// the content slot provides context without duplicating action buttons.
/// No additional model, timer or HealthKit recording is created here.
struct ATHLTHLiveWorkoutBottomDock<Details: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let mode: ATHLTHLiveWorkoutBottomMode
    let subtitle: String?
    let primaryDisabled: Bool
    let secondaryDisabled: Bool
    let skipsCurrentSet: Bool
    let onPrimary: () -> Void
    let onSecondary: (() -> Void)?
    let detailsCollapsed: Bool
    let onCollapse: (() -> Void)?
    var showsDetails: Bool { !detailsCollapsed || onCollapse == nil }
    let details: Details

    init(
        mode: ATHLTHLiveWorkoutBottomMode,
        subtitle: String? = nil,
        primaryDisabled: Bool = false,
        secondaryDisabled: Bool = false,
        skipsCurrentSet: Bool = false,
        onPrimary: @escaping () -> Void,
        onSecondary: (() -> Void)? = nil,
        detailsCollapsed: Bool = false,
        onCollapse: (() -> Void)? = nil,
        @ViewBuilder details: () -> Details
    ) {
        self.mode = mode
        self.subtitle = subtitle
        self.primaryDisabled = primaryDisabled
        self.secondaryDisabled = secondaryDisabled
        self.skipsCurrentSet = skipsCurrentSet
        self.onPrimary = onPrimary
        self.onSecondary = onSecondary
        self.detailsCollapsed = detailsCollapsed
        self.onCollapse = onCollapse
        self.details = details()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: onCollapse == nil ? 11 : 4) {
            if showsDetails {
                HStack(spacing: 9) {
                    Image(systemName: mode.primarySymbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ATHLTHTheme.planGoldInk)
                        .frame(width: 28, height: 28)
                        .background(
                            ATHLTHTheme.premiumGold.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 10)
                        )
                        .accessibilityHidden(true)
    
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mode.phaseTitle)
                            .font(.caption2.weight(.semibold))
                            .tracking(0.85)
                            .foregroundStyle(ATHLTHTrainDesign.secondary)
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(ATHLTHTrainDesign.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
    
                details
            }

            if let onCollapse {
                Button(action: onCollapse) {
                    Image(systemName: detailsCollapsed ? "chevron.up" : "chevron.down")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                        .frame(width: 64, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(detailsCollapsed
                    ? ATHLTHLocalization.choose(english: "Show set details", norwegian: "Vis settinformasjon")
                    : ATHLTHLocalization.choose(english: "Hide set details", norwegian: "Skjul settinformasjon"))
                .accessibilityIdentifier(detailsCollapsed
                    ? "athlth-strength-dock-expand" : "athlth-strength-dock-collapse")
            }

            let actionLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 8))
                : AnyLayout(HStackLayout(spacing: 9))
            actionLayout {
                primaryButton
                secondaryButton
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, showsDetails ? 13 : 0)
        .padding(.bottom, 10)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background {
            UnevenRoundedRectangle(
                topLeadingRadius: 23,
                topTrailingRadius: 23
            )
            .fill(ATHLTHTrainDesign.paper)
            .ignoresSafeArea(edges: .bottom)
            .shadow(color: ATHLTHTheme.primaryText.opacity(0.06), radius: 8, y: -2)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(ATHLTHTheme.neutralCardOutline)
                .frame(height: 1)
        }
        .accessibilityIdentifier("athlth-shared-live-bottom-dock")
    }

    private var primaryButton: some View {
        Button(action: onPrimary) {
            Label(mode.primaryTitle, systemImage: mode.primarySymbol)
                .font(.headline)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(ATHLTHTheme.featuredText)
                .background(
                    ATHLTHTheme.primaryAction,
                    in: RoundedRectangle(cornerRadius: 17)
                )
                .contentShape(RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(.plain)
        .disabled(primaryDisabled)
        .opacity(primaryDisabled ? 0.48 : 1)
        .accessibilityIdentifier("athlth-shared-live-primary-action")
    }

    // Only the active strength set opts into skipping. Other shared
    // workout surfaces retain their original mode-specific secondary action.
    var resolvedSecondaryTitle: String? {
        skipsCurrentSet && (mode == .strengthReady || mode == .strengthWorking)
            ? ATHLTHLocalization.choose(english: "Skip set", norwegian: "Hopp over")
            : mode.secondaryTitle
    }

    var resolvedSecondarySymbol: String? {
        skipsCurrentSet && (mode == .strengthReady || mode == .strengthWorking)
            ? "forward.end" : mode.secondarySymbol
    }

    @ViewBuilder
    private var secondaryButton: some View {
        if let onSecondary, let title = resolvedSecondaryTitle,
           let symbol = resolvedSecondarySymbol {
            Button(action: onSecondary) {
                Label(title, systemImage: symbol)
                    .font(.caption.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(minWidth: 103, maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, minHeight: 54)
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .background(
                        ATHLTHTheme.surfaceStone,
                        in: RoundedRectangle(cornerRadius: 17)
                    )
            }
            .buttonStyle(.plain)
            .disabled(secondaryDisabled)
            .opacity(secondaryDisabled ? 0.48 : 1)
            .accessibilityIdentifier("athlth-shared-live-secondary-action")
        }
    }
}
