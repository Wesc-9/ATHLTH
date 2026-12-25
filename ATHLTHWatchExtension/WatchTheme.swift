import SwiftUI

enum WatchTheme {
    fileprivate static var appearance: String { UserDefaults.standard.string(forKey: "athlth.appearance.theme") ?? "champagne" }
    fileprivate static func themed(_ champagne: UInt32, _ navy: UInt32, _ original: UInt32) -> Color {
        let selected = appearance
        let rgb = selected == "midnightNavy" ? navy : selected == "original" ? original : champagne
        return Color(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    // The iPhone training-plan palette, for the light pages in an active
    // workout. Home and its pages use WatchNightTheme.
    static var planCanvas: Color { themed(0xFDFBF9, 0xF6F9FC, 0xFDFBF9) }
    static var planInk: Color { themed(0x292B2D, 0x171E28, 0x2E2E2B) }
    static var planSecondary: Color { themed(0x625F5B, 0x495D73, 0x625F5B) }
    // Match the canonical iPhone/iPad training-plan colors exactly.
    static var planAccent: Color { themed(0xC3AA7B, 0x26374A, 0xC5A05B) }
    static var planBorder: Color { themed(0xDFD0BD, 0xC9D2DC, 0xE4D6B8) }

    // One visual system for all ATHLTH Watch training surfaces: warm ivory,
    // ink/slate primary actions and restrained training-plan gold.
    // The metrics-first dark running screen keeps a dark *ink* canvas for
    // outdoor legibility, not the previous unrelated neon/cyan palette.
    static let liveCanvas = Color(red: 0.090, green: 0.110, blue: 0.155)
    static let liveCyan = Color(red: 0.88, green: 0.72, blue: 0.49)
    static let liveLime = Color(red: 0.99, green: 0.94, blue: 0.83)
    static let liveHeart = Color(red: 0.93, green: 0.35, blue: 0.42)
    static var liveStrengthReps: Color { themed(0x545E7A, 0x394963, 0x545E7A) }
    static var liveStrengthLoad: Color { themed(0x795A38, 0x234F78, 0x795A38) }
    static let liveAction = Color(red: 0.20, green: 0.25, blue: 0.35)

    // Gold highlights are never used as the fill behind white button text:
    // dark ink meets contrast requirements across Watch sizes.
    static var accent: Color { themed(0x292B2D, 0x26374A, 0x404D69) }
    static var accentDeep: Color { themed(0x202224, 0x171E28, 0x2E384F) }
    /// Buttons and switches in an active workout.
    static var actionTint: Color { appearance == "midnightNavy" ? accentDeep : accent }
    static var accentSoft: Color { themed(0xF5F1EA, 0xE6EEF6, 0xF5F1EA) }
    static var premiumGold: Color { planAccent }

    static let slate = Color(red: 0.36, green: 0.39, blue: 0.46)
    // Retain legacy symbolic colour names for older screens, but point all
    // of them at the shared ATHLTH brand rather than green/teal.
    static var green: Color { accent }

    static var canvas: Color { planCanvas }
    static let card = Color.white

    static var textPrimary: Color { planInk }
    static var textSecondary: Color { planSecondary }
    static var muted: Color { themed(0x655F57, 0x506379, 0x655F57) }
    static var border: Color { planBorder }

    /// Accent for text on the light live pages, in the chosen app theme.
    static var liveInkAccent: Color { themed(0x7A5A1E, 0x1D4F80, 0x7A5A1E) }

    static let danger = Color(red: 0.82, green: 0.20, blue: 0.22)
}

/// Everything outside an active workout: dark, so the system clock stays
/// readable and the screen meets the edge of the Watch without a frame.
enum WatchNightTheme {
    private static func themed(_ champagne: UInt32, _ navy: UInt32, _ original: UInt32) -> Color {
        WatchTheme.themed(champagne, navy, original)
    }
    static var canvas: Color { themed(0x0C0A08, 0x05080D, 0x080A0F) }
    static var surface: Color { themed(0x241E18, 0x1A2430, 0x1C2230) }
    static var tile: Color { themed(0x3D3026, 0x26374A, 0x2E384F) }
    static let ink = Color.white
    static var secondary: Color { themed(0xCFC4B4, 0xB2C3D6, 0xBEC5D4) }
    static var accent: Color { themed(0xF0D9AE, 0xDCEBFF, 0xF2DCA8) }
    static var track: Color { Color.white.opacity(0.24) }
    /// Toggles and filled buttons, behind white text.
    static var action: Color { themed(0x86632B, 0x3A6EA5, 0x56678F) }
    /// Text on the white start button.
    static var onPrimary: Color { themed(0x1C1712, 0x0E1620, 0x12161F) }
    static let danger = Color(red: 1.0, green: 0.55, blue: 0.53)
    static let warning = Color(red: 1.0, green: 0.71, blue: 0.38)
}

private struct WatchNightKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True on Home and the pages opened from it, false during a workout.
    /// Views used in both places pick their colours from it.
    var watchNight: Bool {
        get { self[WatchNightKey.self] }
        set { self[WatchNightKey.self] = newValue }
    }
}

/// The white start button on Home and the pages opened from it.
struct WatchPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(WatchNightTheme.onPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Color.white, in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}

/// Colors for the pages shown while running and walking. Light while the
/// wrist is raised; the Always-On screen has its own black dashboard.
enum WatchLiveTheme {
    static var canvas: Color { WatchTheme.canvas }
    static var textPrimary: Color { WatchTheme.textPrimary }
    static var textSecondary: Color { WatchTheme.textSecondary }
    static var muted: Color { WatchTheme.muted }
    static var accent: Color { WatchTheme.liveInkAccent }
    static var accentDeep: Color { WatchTheme.liveInkAccent }
    static var premiumGold: Color { WatchTheme.liveInkAccent }
    static let positive = Color(red: 0.04, green: 0.44, blue: 0.24)
    static let warning = Color(red: 0.70, green: 0.34, blue: 0.0)
    static let liveHeart = Color(red: 0.78, green: 0.13, blue: 0.24)
    static let planSelected = Color.black.opacity(0.07)
    static let cardRaised = Color.black.opacity(0.07)
    static let planBorder = Color.black.opacity(0.14)
    /// Button fill behind white text.
    static let liveAction = Color(red: 0.13, green: 0.38, blue: 0.68)
    static let danger = Color(red: 0.80, green: 0.18, blue: 0.21)

    // Apple's Watch map is always dark, so marks on it stay bright.
    static let mapRoute = Color(red: 0.36, green: 0.80, blue: 1.0)
    static let mapGhost = Color(red: 0.99, green: 0.80, blue: 0.40)
    static let mapWarning = Color(red: 1.0, green: 0.62, blue: 0.22)
}

/// Light page with a dark field behind the system clock, which is always white.
struct WatchLiveBackground: View {
    var body: some View {
        ZStack(alignment: .topTrailing) {
            WatchLiveTheme.canvas
            Capsule()
                .fill(Color(red: 0.09, green: 0.12, blue: 0.17))
                .frame(width: 64, height: 30)
                .padding(.top, 10)
                .padding(.trailing, 8)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct WatchSurfaceModifier: ViewModifier {
    @Environment(\.watchNight) private var night
    var radius: CGFloat = 18

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .foregroundStyle(night ? WatchNightTheme.ink : WatchTheme.textPrimary)
            .background(night ? WatchNightTheme.surface : WatchTheme.card, in: shape)
            .overlay {
                shape.stroke(night ? Color.clear : WatchTheme.border, lineWidth: 0.75)
            }
    }
}

extension View {
    func watchLiveSurface(radius: CGFloat = 18) -> some View {
        foregroundStyle(WatchLiveTheme.textPrimary)
            .background(WatchLiveTheme.cardRaised, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    func watchSurface(
        radius: CGFloat = 18
    ) -> some View {
        modifier(
            WatchSurfaceModifier(radius: radius)
        )
    }
}
