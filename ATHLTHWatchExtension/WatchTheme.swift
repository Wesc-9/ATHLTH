import SwiftUI

enum WatchTheme {
    private static var appearance: String { UserDefaults.standard.string(forKey: "athlth.appearance.theme") ?? "champagne" }
    private static func themed(_ champagne: UInt32, _ navy: UInt32, _ original: UInt32) -> Color {
        let selected = appearance
        let rgb = selected == "midnightNavy" ? navy : selected == "original" ? original : champagne
        return Color(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    // Match the iPhone training-plan palette on Watch navigation surfaces.
    // These tokens are home-only: active workout metrics keep their own
    // high-contrast colours for readability during exercise.
    static var planCanvas: Color { themed(0xFDFBF9, 0xF6F9FC, 0xFDFBF9) }
    static var planInk: Color { themed(0x292B2D, 0x171E28, 0x2E2E2B) }
    static var planSecondary: Color { themed(0x625F5B, 0x495D73, 0x625F5B) }
    // Match the canonical iPhone/iPad training-plan colors exactly.
    static var planAccent: Color { themed(0xC3AA7B, 0x26374A, 0xC5A05B) }
    static var planSelected: Color { themed(0xE9DFCC, 0xDCE2E8, 0xF5E7CB).opacity(0.45) }
    static var planBorder: Color { themed(0xDFD0BD, 0xC9D2DC, 0xE4D6B8) }
    static let planConnected = Color(red: 0.19, green: 0.61, blue: 0.43)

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
    static var accentSoft: Color { themed(0xF5F1EA, 0xE6EEF6, 0xF5F1EA) }
    static var premiumGold: Color { planAccent }

    static let slate = Color(red: 0.36, green: 0.39, blue: 0.46)
    // Retain legacy symbolic colour names for older screens, but point all
    // of them at the shared ATHLTH brand rather than green/teal.
    static var green: Color { accent }
    static var deepGreen: Color { accentDeep }

    static var heroBackground: Color { themed(0x3D3026, 0x171E28, 0x3D3026) }
    static var heroLabel: Color { themed(0xFCE0AD, 0xDCEBFF, 0xFCE0AD) }
    static var canvas: Color { planCanvas }
    static let card = Color.white
    static var cardRaised: Color { planSelected }

    static var textPrimary: Color { planInk }
    static var textSecondary: Color { planSecondary }
    static var muted: Color { themed(0x655F57, 0x506379, 0x655F57) }
    static var border: Color { planBorder }

    /// Accent for text on the light live pages, in the chosen app theme.
    static var liveInkAccent: Color { themed(0x7A5A1E, 0x1D4F80, 0x7A5A1E) }

    static let danger = Color(red: 0.82, green: 0.20, blue: 0.22)
    static let warning = Color(red: 0.85, green: 0.48, blue: 0.14)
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
    var radius: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .foregroundStyle(WatchTheme.textPrimary)
            .background(
                WatchTheme.card,
                in: RoundedRectangle(
                    cornerRadius: radius,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: radius,
                    style: .continuous
                )
                .stroke(
                    WatchTheme.border,
                    lineWidth: 0.75
                )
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
