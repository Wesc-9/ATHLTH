import SwiftUI

enum WatchTheme {
    private static var appearance: String { UserDefaults.standard.string(forKey: "athlth.appearance.theme") ?? "champagne" }
    private static func themed(_ champagne: UInt32, _ navy: UInt32, _ original: UInt32) -> Color {
        let rgb = appearance == "midnightNavy" ? navy : appearance == "original" ? original : champagne
        return Color(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    // Match the iPhone training-plan palette on Watch navigation surfaces.
    // These tokens are home-only: active workout metrics keep their own
    // high-contrast colours for readability during exercise.
    static var planCanvas: Color { themed(0xFAF9F6, 0xF5F7F9, 0xFBF9F5) }
    static var planInk: Color { themed(0x292B2D, 0x171E28, 0x2E2E2B) }
    static var planSecondary: Color { themed(0x696761, 0x576575, 0x6E6B69) }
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
    static let liveStrengthReps = Color(red: 0.33, green: 0.37, blue: 0.48)
    static let liveStrengthLoad = Color(red: 0.54, green: 0.43, blue: 0.30)
    static let liveAction = Color(red: 0.20, green: 0.25, blue: 0.35)

    // Gold highlights are never used as the fill behind white button text:
    // dark ink meets contrast requirements across Watch sizes.
    static var accent: Color { themed(0x292B2D, 0x26374A, 0x404D69) }
    static var accentDeep: Color { themed(0x202224, 0x171E28, 0x2E384F) }
    static var accentSoft: Color { themed(0xF4F1EA, 0xEAF0F5, 0xF9F4EB) }
    static var premiumGold: Color { planAccent }
    // Readable accent for text on light workout surfaces, not the lighter
    // decorative gold used for chart fills and selected markers.
    static var metricAccent: Color { themed(0x795A38, 0x26374A, 0x795A38) }

    static let slate = Color(red: 0.36, green: 0.39, blue: 0.46)
    static let slateSoft = Color(red: 0.947, green: 0.940, blue: 0.928)

    // Retain legacy symbolic colour names for older screens, but point all
    // of them at the shared ATHLTH brand rather than green/teal.
    static var green: Color { accent }
    static var deepGreen: Color { accentDeep }

    static var canvas: Color { planCanvas }
    static var card: Color { themed(0xFFFFFF, 0xFFFFFF, 0xFEFDFB) }
    static var cardRaised: Color { planSelected }

    static var textPrimary: Color { planInk }
    static var textSecondary: Color { planSecondary }
    static let muted = Color(red: 0.50, green: 0.48, blue: 0.45)
    static var border: Color { themed(0xE5E2DB, 0xDDE3E9, 0xE7E1D6) }

    static let danger = Color(red: 0.82, green: 0.20, blue: 0.22)
    static let warning = Color(red: 0.85, green: 0.48, blue: 0.14)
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
                .strokeBorder(
                    WatchTheme.border,
                    lineWidth: 0.75
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}

extension View {
    func watchSurface(
        radius: CGFloat = 18
    ) -> some View {
        modifier(
            WatchSurfaceModifier(radius: radius)
        )
    }
}
