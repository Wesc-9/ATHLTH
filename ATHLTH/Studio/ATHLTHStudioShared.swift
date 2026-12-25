import SwiftUI

/// Studio follows the theme chosen in Settings, with the same tokens as iPhone.
/// Computed, never stored: a stored colour would keep the theme it was first read in.
enum ATHLTHStudioStyle {
    static var canvas: Color { ATHLTHSidebarPalette.canvas }
    static let paper = Color.white
    static var ink: Color { ATHLTHTheme.primaryText }
    /// Readable on light surfaces. Dark cards and photographs use `onDark`.
    static var gold: Color { ATHLTHTheme.planGoldInk }
    static var outline: Color { ATHLTHTheme.planGoldRule }
    static var onDark: Color { ATHLTHTheme.onDarkAccent }
    static var onDarkMuted: Color {
        ATHLTHTheme.isMidnight ? Color(red: 0.66, green: 0.73, blue: 0.80) : Color(red: 0.68, green: 0.69, blue: 0.66)
    }
    static var darkCard: Color {
        ATHLTHTheme.isMidnight ? ATHLTHTheme.accentDeep : Color(red: 0.105, green: 0.115, blue: 0.11)
    }
    static var darkCardLift: Color {
        ATHLTHTheme.isMidnight ? ATHLTHTheme.accent : Color(red: 0.14, green: 0.155, blue: 0.14)
    }
}

struct ATHLTHStudioMetricCard: View {
    let title: String
    let value: String
    let note: String
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 27, weight: .semibold, design: .rounded))
                .foregroundStyle(ATHLTHStudioStyle.ink)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(note)
                .font(.caption2)
                .foregroundStyle(ATHLTHStudioStyle.gold)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(ATHLTHStudioStyle.paper, in: RoundedRectangle(cornerRadius: 19))
        .overlay(RoundedRectangle(cornerRadius: 19).stroke(ATHLTHStudioStyle.outline.opacity(0.45)))
    }
}
