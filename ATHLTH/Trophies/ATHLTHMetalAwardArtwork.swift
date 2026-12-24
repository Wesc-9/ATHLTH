import SwiftUI

/// ATHLTH's unified metal award language.
/// Bronze, silver and gold are material tiers, not category colours.
/// Prestige awards use a separate sculpted gold cup.
enum ATHLTHMedalMetal: CaseIterable, Hashable {
    case bronze
    case silver
    case gold

    init(rarity: TrophyRarity) {
        switch rarity {
        case .core: self = .bronze
        case .rare: self = .silver
        case .epic, .signature: self = .gold
        }
    }

    var title: String {
        switch self {
        case .bronze: return ATHLTHLocalization.choose(english: "Bronze", norwegian: "Bronse")
        case .silver: return ATHLTHLocalization.choose(english: "Silver", norwegian: "Sølv")
        case .gold: return ATHLTHLocalization.choose(english: "Gold", norwegian: "Gull")
        }
    }

    // Bronze must be COPPER / red-brown, never amber or yellow gold.
    var highlights: [Color] {
        switch self {
        case .bronze:
            return [
                Color(red: 0.97, green: 0.66, blue: 0.47),
                Color(red: 0.71, green: 0.34, blue: 0.20),
                Color(red: 0.43, green: 0.19, blue: 0.13),
                Color(red: 0.86, green: 0.46, blue: 0.31),
                Color(red: 0.36, green: 0.15, blue: 0.12)
            ]
        case .silver:
            return [
                Color(red: 0.97, green: 0.98, blue: 1.00),
                Color(red: 0.72, green: 0.78, blue: 0.85),
                Color(red: 0.39, green: 0.45, blue: 0.54),
                Color(red: 0.87, green: 0.91, blue: 0.97),
                Color(red: 0.48, green: 0.55, blue: 0.64)
            ]
        case .gold:
            return [
                Color(red: 1.00, green: 0.95, blue: 0.61),
                Color(red: 0.99, green: 0.74, blue: 0.21),
                Color(red: 0.60, green: 0.36, blue: 0.07),
                Color(red: 0.98, green: 0.83, blue: 0.36),
                Color(red: 0.67, green: 0.40, blue: 0.09)
            ]
        }
    }

    var face: [Color] {
        switch self {
        case .bronze:
            return [
                Color(red: 0.74, green: 0.37, blue: 0.25),
                Color(red: 0.38, green: 0.17, blue: 0.12),
                Color(red: 0.55, green: 0.25, blue: 0.17)
            ]
        case .silver:
            return [
                Color(red: 0.87, green: 0.90, blue: 0.95),
                Color(red: 0.52, green: 0.58, blue: 0.67),
                Color(red: 0.71, green: 0.76, blue: 0.83)
            ]
        case .gold:
            return [
                Color(red: 0.94, green: 0.75, blue: 0.32),
                Color(red: 0.61, green: 0.40, blue: 0.10),
                Color(red: 0.80, green: 0.57, blue: 0.16)
            ]
        }
    }

    /// Finished pictures in the same finish as the record and profile plates.
    /// Small sizes have no lettering, so they stay clear.
    func artwork(for size: CGFloat) -> String {
        let name: String
        switch self {
        case .bronze: name = "ATHLTHMedalBronze"
        case .silver: name = "ATHLTHMedalSilver"
        case .gold: name = "ATHLTHMedalGold"
        }
        return size >= 80 ? name : name + "Small"
    }

    /// Raised symbols and lettering on the dark face of the medal.
    var relief: LinearGradient {
        LinearGradient(colors: [highlights[0], highlights[3], highlights[1]], startPoint: .top, endPoint: .bottom)
    }

    var shadow: Color {
        switch self {
        case .bronze: return Color(red: 0.30, green: 0.11, blue: 0.07)
        case .silver: return Color(red: 0.34, green: 0.41, blue: 0.51)
        case .gold: return Color(red: 0.39, green: 0.24, blue: 0.04)
        }
    }
}

/// A struck medal. The metal shows the level, the symbol shows what it is for.
struct ATHLTHMetalMedalArtwork: View {
    let trophy: TrophyProgressItem
    let size: CGFloat
    var rarityOverride: TrophyRarity? = nil

    private var metal: ATHLTHMedalMetal {
        ATHLTHMedalMetal(rarity: rarityOverride ?? trophy.displayRarity)
    }

    var body: some View {
        Image(metal.artwork(for: size))
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .clipShape(Circle())
            .overlay {
                symbol
                    .foregroundStyle(metal.relief)
                    .shadow(color: .black.opacity(0.6), radius: size * 0.012, y: size * 0.014)
            }
            .saturation(trophy.isUnlocked ? 1 : 0.15)
            .brightness(trophy.isUnlocked ? 0 : -0.12)
            .frame(width: size, height: size)
            .overlay(alignment: .bottomTrailing) {
                if !trophy.isUnlocked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: size * 0.13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(width: size * 0.29, height: size * 0.29)
                        .background(Color(red: 0.10, green: 0.12, blue: 0.16), in: Circle())
                        .overlay { Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 0.8) }
                }
            }
            .shadow(color: .black.opacity(0.22), radius: size * 0.05, y: size * 0.035)
            .accessibilityLabel("\(trophy.category.title), \(metal.title)")
    }

    @ViewBuilder private var symbol: some View {
        let side = size * (size >= 80 ? 0.31 : 0.42)
        if trophy.category == .signature {
            ATHLTHMarkShape().frame(width: side * 1.3, height: side)
        } else {
            Image(systemName: trophy.systemImage)
                .resizable()
                .scaledToFit()
                .symbolRenderingMode(.monochrome)
                .fontWeight(.semibold)
                .frame(width: side, height: side)
        }
    }
}

/// Decorative ATHLTH mint stamp for collection headers and rare fallback
/// unlocks where a cached TrophyProgressItem is not yet available.
struct ATHLTHMintedBrandSeal: View {
    let size: CGFloat
    let metal: ATHLTHMedalMetal

    var body: some View {
        Image(metal.artwork(for: size))
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .clipShape(Circle())
            .overlay {
                ATHLTHMarkShape()
                    .fill(metal.relief)
                    .frame(width: size * 0.42, height: size * 0.32)
                    .shadow(color: .black.opacity(0.6), radius: size * 0.012, y: size * 0.014)
            }
            .frame(width: size, height: size)
    }
}

/// The prestige cup in polished gold on a black base, with the athlete's name
/// on the plate. Reserved for earned prestige achievements, not regular medals.
struct ATHLTHGoldPrestigeCupArtwork: View {
    let size: CGFloat
    let isUnlocked: Bool
    var engravedName: String? = nil

    private var plateText: String {
        guard size >= 145, isUnlocked, let engravedName else { return "ATHLTH" }
        let value = engravedName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return value.isEmpty ? "ATHLTH" : value
    }

    var body: some View {
        Image("ATHLTHPrestigeCup")
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size * 1.10)
            .overlay {
                if size >= 78 {
                    Text(plateText)
                        .font(.system(size: size * 0.052, weight: .heavy, design: .rounded))
                        .tracking(size * 0.004)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .foregroundStyle(Color(red: 0.16, green: 0.11, blue: 0.04))
                        .frame(width: size * 0.36)
                        .offset(y: size * 0.455)
                }
            }
            .shadow(color: .black.opacity(0.22), radius: size * 0.05, y: size * 0.035)
            .saturation(isUnlocked ? 1 : 0)
            .opacity(isUnlocked ? 1 : 0.35)
            .accessibilityLabel(ATHLTHLocalization.choose(
                english: "Prestige gold trophy", norwegian: "Prestisjepokal i gull"))
    }
}
