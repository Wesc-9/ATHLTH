import SwiftUI

/// Consistent high-contrast premium surfaces for secondary ATHLTH screens.
/// Intentionally mirrors ATHLTHCard's zero-spacing layout to preserve the
/// semantics of live metrics and controls already in each screen.
enum ATHLTHUnifiedDesign {
    static var canvas: Color { ATHLTHPlanDesign.canvas }
    static var ink: Color { ATHLTHTheme.primaryText }
    static var secondary: Color { ATHLTHPlanDesign.secondaryInk }
    static var accent: Color { ATHLTHPlanDesign.accentInk }
    static var outline: Color { ATHLTHPlanDesign.outline }
    static var surface: Color { ATHLTHPlanDesign.surface }
    static var selected: Color { ATHLTHPlanDesign.selectedSurface }
    static let radius: CGFloat = ATHLTHPlanDesign.cardRadius
}

struct ATHLTHUnifiedCard<Content: View>: View {
    @AppStorage("athlth.appearance.theme") private var appearanceTheme = ATHLTHAppearance.champagne.rawValue

    var compact = false
    @ViewBuilder var content: Content

    var body: some View {
        let _ = appearanceTheme
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(compact ? 13 : 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPremiumSurface(compact ? .compact : .standard,
                              radius: compact ? 17 : ATHLTHUnifiedDesign.radius)
    }
}


// Default ATHLTH chrome for secondary screens that would otherwise inherit
// iOS system-gray grouped forms and bright-blue accents. Core Train/Insight
// cards retain their own premium layouts, and semantic metric colors remain.
struct ATHLTHBrandedFormChrome: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .tint(ATHLTHPlanDesign.accentInk)
            .environment(\.defaultMinListRowHeight, 50)
    }
}

extension View {
    func athlthBrandedForm() -> some View {
        modifier(ATHLTHBrandedFormChrome())
    }

    /// For neutral, undecorated secondary cards. Keeps the same corner
    /// radius and hairline gold/stone border as Plan and Train.
    func athlthBrandedCard(
        radius: CGFloat = ATHLTHPlanDesign.cardRadius
    ) -> some View {
        athlthPremiumSurface(.standard, radius: radius)
    }
}
