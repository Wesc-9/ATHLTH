import SwiftUI

extension LibraryFavoriteKind {
    /// The colour of the kind in every library list.
    var tint: Color {
        switch self {
        case .plan: Color.orange
        case .workout: ATHLTHTheme.vitality
        case .exercise: ATHLTHTheme.accent
        case .route: Color.green
        }
    }
}

/// One item in Favorites or the Marketplace. Both lists use this row, so
/// they always look the same; only the button beside it differs.
struct ATHLTHLibraryCollectionRow<Artwork: View, Badge: View>: View {
    let kindTitle: String
    let title: String
    let subtitle: String
    let tint: Color
    @ViewBuilder let artwork: () -> Artwork
    @ViewBuilder let badge: () -> Badge

    var body: some View {
        HStack(spacing: 13) {
            artwork()
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(kindTitle.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .minimumScaleFactor(0.8)
                        .tracking(1.2)
                        .foregroundStyle(tint)
                    badge()
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "arrow.right")
                .font(.caption.bold())
                .foregroundStyle(tint)
                .frame(width: 29, height: 29)
                .background(tint.opacity(0.08), in: Circle())
                .accessibilityHidden(true)
        }
        .padding(14)
        .background(
            LinearGradient(colors: [Color.white.opacity(0.96), tint.opacity(0.025)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 21, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 21, style: .continuous)
                .stroke(Color.white.opacity(0.94), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
        .contentShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
    }
}

/// The same item as a card in the grid.
struct ATHLTHLibraryCollectionTile<Artwork: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let artwork: () -> Artwork

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            artwork()
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct ATHLTHLibraryCollectionIcon: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 46

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A small word beside the kind, such as "MY OWN" or "NEW VERSION".
struct ATHLTHLibraryCollectionBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .minimumScaleFactor(0.8)
            .lineLimit(1)
            .foregroundStyle(ATHLTHTheme.accentDeep)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(ATHLTHTheme.premiumGoldSoft, in: Capsule())
    }
}

/// The filter pills above the list.
struct ATHLTHLibraryCollectionChip: View {
    let title: String
    let icon: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
                Text(title)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(selected ? Color.white : ATHLTHTheme.primaryText.opacity(0.80))
            .padding(.horizontal, 13)
            .frame(height: 38)
            .background(selected ? ATHLTHTheme.accentDeep : Color.white.opacity(0.84), in: Capsule())
            .overlay {
                Capsule()
                    .stroke(selected ? Color.white.opacity(0.16) : Color.black.opacity(0.035), lineWidth: 0.8)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The round button beside an item, like the star in Favorites.
struct ATHLTHLibraryCircleLabel: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 38, height: 38)
            .background(Color.white.opacity(0.88), in: Circle())
            .overlay { Circle().stroke(Color.black.opacity(0.05), lineWidth: 0.8) }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}
