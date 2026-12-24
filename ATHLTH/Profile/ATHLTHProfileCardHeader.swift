import SwiftUI

extension Font {
    /// One title for every full-width card on the profile.
    static let athlthProfileCardTitle = Font.system(size: 18, weight: .medium, design: .serif)
}

/// Icon, title and an optional small action, shared by the profile cards so
/// their type sizes and the space above the content are the same.
struct ATHLTHProfileCardHeader<Trailing: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .accessibilityHidden(true)
            Text(title)
                .font(.athlthProfileCardTitle)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 5)
            trailing
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
    }
}

/// "See all" and "Edit" in a card header.
struct ATHLTHProfileCardAction: View {
    let title: String

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
            Image(systemName: "chevron.right").font(.caption2)
        }
        // A larger touch area without more empty space in the card.
        .contentShape(Rectangle().inset(by: -14))
    }
}

/// Small round buttons in the profile header, drawn on the photo. The system's
/// shared glass cell is much larger.
struct ATHLTHProfileHeroToolbarItem<Buttons: View>: ToolbarContent {
    @ViewBuilder let buttons: Buttons

    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .topBarTrailing) { row }
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarTrailing) { row }
        }
    }

    private var row: some View {
        HStack(spacing: 0) { buttons }
            .buttonStyle(.plain)
            .fixedSize()
    }
}

struct ATHLTHProfileHeroToolbarIcon: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(Color.black.opacity(0.34), in: Circle())
            .overlay { Circle().strokeBorder(Color.white.opacity(0.42), lineWidth: 0.8) }
            .frame(width: 40, height: 44)
            .contentShape(Rectangle())
    }
}
