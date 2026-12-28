import SwiftUI

/// A single visual contract for the training-plan experience.
/// Uses the existing ATHLTH brand palette instead of introducing a second app theme.
enum ATHLTHPlanDesign {
    static var canvas: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.canvasTop : Color(red: 0.991, green: 0.986, blue: 0.979) }
    static var ink: Color { ATHLTHTheme.primaryText }
    static var secondaryInk: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.mutedText : Color(red: 0.39, green: 0.38, blue: 0.37) }
    static var accent: Color { ATHLTHTheme.premiumGold }
    // The same readable contrast companion as the training-plan palette.
    static var accentInk: Color { ATHLTHTheme.planGoldInk }
    static var outline: Color { ATHLTHTheme.planGoldRule }
    static var surface: Color { ATHLTHTheme.card }
    static var selectedSurface: Color { ATHLTHTheme.planPaleGold.opacity(0.45) }
    // Shared editorial surfaces for Train, Library, Community and onboarding.
    // Keep the legacy palette API intact while individual screens migrate.
    static var warmCanvas: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.canvasTop : Color(red: 0.986, green: 0.978, blue: 0.963) }
    static var warmSurface: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.cardWarm : Color(red: 0.964, green: 0.951, blue: 0.929) }
    static var warmDivider: Color { ATHLTHTheme.planGoldRule }
    // Outgoing messages need white-text contrast; plain champagne is too light.
    static var outgoingMessage: Color { ATHLTHTheme.usesFlatSurfaces ? ATHLTHTheme.primaryAction : Color(red: 0.38, green: 0.29, blue: 0.21) }
    static let cardRadius: CGFloat = 20
    static let fieldRadius: CGFloat = 14
    static let minTapHeight: CGFloat = 48
    static let maxContentWidth: CGFloat = 720

    enum Density: String, CaseIterable, Identifiable {
        case comfortable
        case compact
        var id: String { rawValue }
        var cardPadding: CGFloat { self == .comfortable ? 18 : 13 }
        var stackSpacing: CGFloat { self == .comfortable ? 16 : 10 }
        var title: String {
            switch self {
            case .comfortable:
                return ATHLTHLocalization.choose(english: "Comfortable", norwegian: "Luftig")
            case .compact:
                return ATHLTHLocalization.choose(english: "Compact", norwegian: "Kompakt")
            }
        }
    }
}

/// One height, color and hit target for library activity and child filters.
enum ATHLTHLibraryFilterLayout {
    static let height: CGFloat = 44
    static let accessibilityHeight: CGFloat = 58
    static let muscleIconSize: CGFloat = 20

    static func toggled<Value: Equatable>(_ current: Value, _ tapped: Value, all: Value) -> Value {
        current == tapped ? all : tapped
    }
}

private struct ATHLTHLibraryFilterChrome: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let selected: Bool

    func body(content: Content) -> some View {
        content
            .font(.caption.weight(.semibold))
            .foregroundStyle(selected ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.ink)
            .lineLimit(1)
            .padding(.horizontal, 13)
            .frame(height: dynamicTypeSize.isAccessibilitySize
                ? ATHLTHLibraryFilterLayout.accessibilityHeight : ATHLTHLibraryFilterLayout.height)
            .background(selected ? ATHLTHTheme.planPaleGold : ATHLTHAdvancedWorkoutPalette.paper, in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(selected ? ATHLTHTheme.premiumGold : ATHLTHPlanDesign.outline,
                                  lineWidth: selected ? 1.2 : 0.8)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
    }
}

extension View {
    func athlthLibraryFilterChrome(selected: Bool) -> some View {
        modifier(ATHLTHLibraryFilterChrome(selected: selected))
    }
}

/// Reusable low-cost plan surface. Ghost depth is deliberately restrained;
/// content and accessibility contrast always take priority over blur effects.
struct ATHLTHPlanSurface<Content: View>: View {
    var highlighted = false
    var ghost = false
    var density: ATHLTHPlanDesign.Density = .comfortable
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: density.stackSpacing) {
            content
        }
        .padding(density.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: ATHLTHPlanDesign.cardRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            ATHLTHPlanDesign.surface,
                            ghost ? ATHLTHTheme.cardWarm : ATHLTHPlanDesign.surface
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius: ATHLTHPlanDesign.cardRadius, style: .continuous)
                .stroke(
                    highlighted ? ATHLTHPlanDesign.accent.opacity(0.65)
                        : ATHLTHPlanDesign.outline,
                    lineWidth: highlighted ? 1.2 : 0.8
                )
        }
        .shadow(
            color: ghost ? ATHLTHTheme.accentDeep.opacity(0.055) : .clear,
            radius: ghost ? 13 : 0,
            x: 0,
            y: ghost ? 6 : 0
        )
    }
}

/// Unified warm chrome used by every nested plan surface, including Studio.
struct ATHLTHPlanCardChrome: ViewModifier {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    var radius: CGFloat = ATHLTHPlanDesign.cardRadius
    var warm = true

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(
                        colors: [
                            (advancedColors ? ATHLTHAdvancedWorkoutPalette.paper : ATHLTHPlanDesign.surface),
                            advancedColors ? ATHLTHAdvancedWorkoutPalette.groupSurface : (warm ? ATHLTHTheme.cardWarm.opacity(0.38) : ATHLTHPlanDesign.surface)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                    // Shadow the card shape only. On the whole card every
                    // label and image is blurred too, which stutters in scroll.
                    .shadow(color: ATHLTHTheme.accentDeep.opacity(warm ? 0.055 : 0.035),
                            radius: warm ? 13 : 9, y: warm ? 6 : 3)
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke((advancedColors ? ATHLTHAdvancedWorkoutPalette.rule : ATHLTHPlanDesign.outline), lineWidth: 0.8)
            }
    }
}

extension View {
    func athlthPlanCard(radius: CGFloat = ATHLTHPlanDesign.cardRadius,
                        warm: Bool = true) -> some View {
        modifier(ATHLTHPlanCardChrome(radius: radius, warm: warm))
    }
}

/// The same editorial hero header on the wizard, day picker and library.
struct ATHLTHPlanSectionIntro: View {
    let eyebrow: String
    let title: String
    let subtitle: String
    let icon: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .frame(width: 50, height: 50)
                .background(ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Text(eyebrow.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.45)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Text(title)
                    .font(.system(size: 25, weight: .semibold, design: .serif))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(ATHLTHPlanDesign.Density.comfortable.cardPadding)
        .athlthPlanCard(radius: 24)
    }
}

/// Reused by the first-step mode picker and the source chooser.
struct ATHLTHPlanSelectionCard: View {
    let title: String
    let subtitle: String
    let symbol: String
    var selected = false
    var accent: Color = ATHLTHPlanDesign.accent
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ATHLTHPlanSurface(highlighted: selected) {
                HStack(alignment: .center, spacing: 15) {
                    Image(systemName: symbol)
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(selected ? .white : accent)
                        .frame(width: 48, height: 48)
                        .background(
                            selected ? ATHLTHTheme.accentDeep : accent.opacity(0.11),
                            in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                        )
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title)
                            .font(.system(size: 19, weight: .semibold, design: .rounded))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: selected ? "checkmark.circle.fill" : "chevron.right")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(selected ? accent : ATHLTHPlanDesign.secondaryInk)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: ATHLTHPlanDesign.minTapHeight)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title + ". " + subtitle)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Debug-only entry point is hosted by the plan builder. Uses the very same
/// production components and tokens, but never changes the user's saved plan.
struct ATHLTHPlanDesignLabView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var density: ATHLTHPlanDesign.Density = .comfortable
    @State private var ghost = true
    @State private var preview = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(ATHLTHLocalization.choose(
                        english: "Preview the visual system without editing a real training plan.",
                        norwegian: "Forhåndsvis designet uten å endre en ekte treningsplan."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)

                    Picker("Preview", selection: $preview) {
                        Text(ATHLTHLocalization.choose(english: "Plan", norwegian: "Plan")).tag(0)
                        Text(ATHLTHLocalization.choose(english: "Week", norwegian: "Uke")).tag(1)
                        Text(ATHLTHLocalization.choose(english: "Insights", norwegian: "Innsikt")).tag(2)
                    }
                    .pickerStyle(.segmented)

                    Picker(ATHLTHLocalization.choose(english: "Layout", norwegian: "Oppsett"), selection: $density) {
                        ForEach(ATHLTHPlanDesign.Density.allCases) { value in
                            Text(value.title).tag(value)
                        }
                    }
                    .pickerStyle(.segmented)

                    Toggle(
                        ATHLTHLocalization.choose(english: "Ghost depth", norwegian: "Ghost-dybde"),
                        isOn: $ghost
                    )
                    .tint(ATHLTHTheme.accentDeep)

                    ATHLTHPlanSurface(ghost: ghost, density: density) {
                        Text(preview == 0 ? "ATHLTH / PLAN" :
                             (preview == 1 ? "ATHLTH / WEEK" : "ATHLTH / INSIGHTS"))
                            .font(.caption2.weight(.semibold))
                            .tracking(2)
                            .foregroundStyle(ATHLTHPlanDesign.accent)

                        Text(preview == 0
                            ? ATHLTHLocalization.choose(english: "Stronger and faster", norwegian: "Sterkere og raskere")
                            : preview == 1
                            ? ATHLTHLocalization.choose(english: "Your training week", norwegian: "Din treningsuke")
                            : ATHLTHLocalization.choose(english: "Your progress", norwegian: "Din fremgang"))
                            .font(.system(size: 28, weight: .semibold, design: .serif))
                            .foregroundStyle(ATHLTHPlanDesign.ink)

                        if preview == 0 {
                            Label("8 " + ATHLTHLocalization.choose(english: "weeks", norwegian: "uker"), systemImage: "calendar")
                        } else if preview == 1 {
                            Label(ATHLTHLocalization.choose(english: "Strength · Monday", norwegian: "Styrke · mandag"), systemImage: "dumbbell")
                            Label(ATHLTHLocalization.choose(english: "Intervals · Wednesday", norwegian: "Intervaller · onsdag"), systemImage: "figure.run")
                        } else {
                            Text("83 %")
                                .font(.system(size: 34, weight: .medium, design: .rounded))
                            ProgressView(value: 0.83)
                                .tint(ATHLTHPlanDesign.accent)
                        }
                    }
                    ATHLTHPlanSelectionCard(
                        title: ATHLTHLocalization.choose(english: "Advanced", norwegian: "Avansert"),
                        subtitle: ATHLTHLocalization.choose(
                            english: "Full control of weeks, sessions and exercises.",
                            norwegian: "Full kontroll på uker, økter og øvelser."
                        ),
                        symbol: "slider.horizontal.3",
                        selected: true,
                        action: {}
                    )
                    .allowsHitTesting(false)
                }
                .frame(maxWidth: ATHLTHPlanDesign.maxContentWidth)
                .frame(maxWidth: .infinity)
                .padding(18)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Plan Design Lab", norwegian: "Plan Design Lab"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) {
                        dismiss()
                    }
                }
            }
        }
        .preferredColorScheme(.light)
    }
}


/// Shared start control for all Quick Train setup sheets. Choosing iPhone or
/// Apple Watch only selects the recorder; Start workout is what starts.
struct ATHLTHQuickStartDeviceLaunchBar: View {
    let watchAvailable: Bool
    let onIPhone: () -> Void
    let onAppleWatch: () -> Void
    /// Preselect Watch when it is genuinely paired.
    var preferAppleWatch: Bool = false
    var supportingText: String? = nil
    var canStart: Bool = true
    /// Nil until the athlete chooses, so a Watch that connects late can still
    /// become the suggestion without replacing a choice.
    @State private var chosen: WorkoutCaptureDevice?

    private var device: WorkoutCaptureDevice {
        chosen ?? (preferAppleWatch && watchAvailable ? .appleWatch : .iPhone)
    }
    private var ready: Bool { canStart && (device == .iPhone || watchAvailable) }

    private func label(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                choice(.iPhone, title: "iPhone", icon: "iphone", enabled: true)
                choice(.appleWatch, title: "Apple Watch", icon: "applewatch", enabled: watchAvailable)
            }

            Button {
                if device == .appleWatch { onAppleWatch() } else { onIPhone() }
            } label: {
                Label(label("Start workout", "Start trening"), systemImage: "play.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(ATHLTHTrainDesign.ink, in: RoundedRectangle(cornerRadius: 15))
            }
            .buttonStyle(.plain)
            .disabled(!ready)
            .opacity(ready ? 1 : 0.45)
            .accessibilityIdentifier("athlth-quick-start-launch")

            if !canStart {
                note(label("Choose a route or workout above before starting.",
                           "Velg rute eller treningsøkt ovenfor før du starter."))
            }
            if !watchAvailable {
                note(label("Apple Watch is not ready for live recording. Start with iPhone or reconnect your watch.",
                           "Apple Watch er ikke klar for registrering. Start med iPhone eller koble til klokken igjen."))
            }
            if let supportingText {
                Text(supportingText)
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(.regularMaterial)
        .overlay(alignment: .top) {
            ATHLTHPlanDesign.outline.frame(height: 1)
        }
    }

    private func note(_ text: String) -> some View {
        Label(text, systemImage: "info.circle")
            .font(.caption)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func choice(_ option: WorkoutCaptureDevice, title: String, icon: String, enabled: Bool) -> some View {
        let selected = device == option
        return Button { chosen = option } label: {
            Label(title, systemImage: selected ? "checkmark" : icon)
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .foregroundStyle(ATHLTHTrainDesign.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? ATHLTHTheme.surfaceStone : Color.clear, in: RoundedRectangle(cornerRadius: 13))
                .overlay {
                    RoundedRectangle(cornerRadius: 13)
                        .strokeBorder(selected ? ATHLTHTrainDesign.ink.opacity(0.55) : ATHLTHPlanDesign.outline, lineWidth: 1)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(label("Chooses where the workout is recorded. Does not start it.",
                                 "Velger hvor økten registreres. Starter den ikke."))
    }
}
