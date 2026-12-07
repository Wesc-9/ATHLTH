import SwiftUI

/// Studio shares the brand palette with iPhone; layout remains iPad-specific.
enum ATHLTHStudioStyle {
    static var canvas: Color { ATHLTHTheme.canvasTop }
    static var paper: Color { ATHLTHTheme.card }
    static var ink: Color { ATHLTHTheme.primaryText }
    static var gold: Color { ATHLTHTheme.planGoldInk }
    static var outline: Color { ATHLTHTheme.neutralCardOutline }
}

struct ATHLTHStudioMetricCard: View {
    @AppStorage(ATHLTHAppearance.storageKey) private var appearanceTheme = ATHLTHAppearance.champagne.rawValue
    let title: String
    let value: String
    let note: String
    var body: some View {
        let _ = appearanceTheme
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.caption).foregroundStyle(ATHLTHTheme.secondaryText)
            Text(value)
                .font(.system(.title, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ATHLTHStudioStyle.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(note)
                .font(.caption2)
                .foregroundStyle(ATHLTHStudioStyle.gold)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .athlthPremiumSurface(radius: 19)
        .accessibilityElement(children: .combine)
    }
}
