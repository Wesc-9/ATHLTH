import SwiftUI

/// The midnight cover the club screens open with: kicker, serif title and
/// whatever the screen puts under it.
struct ATHLTHClubHero<Extra: View>: View {
    let kicker: String
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var extra: () -> Extra

    private var theme: CommunityClubTheme { .midnight }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ATHLTHClubKicker(text: kicker, color: theme.cardSecondaryInk)
            Text(title)
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(theme.cardSecondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            extra()
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous).fill(ATHLTHClubCover.gradient)
                .shadow(color: theme.forest.opacity(0.20), radius: 14, y: 7)
        }
    }
}

extension ATHLTHClubHero where Extra == EmptyView {
    init(kicker: String, title: String, subtitle: String? = nil) {
        self.init(kicker: kicker, title: title, subtitle: subtitle) { EmptyView() }
    }
}

enum ATHLTHClubCover {
    static var gradient: LinearGradient {
        let theme = CommunityClubTheme.midnight
        return LinearGradient(colors: [theme.leaf, theme.forest, theme.forest],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// The midnight top of a fixture card: status, both crests and the title.
/// A card below it must use a radius of 24.
struct ATHLTHClubFixtureCover: View {
    let kicker: String
    let status: String
    let left: ATHLTHClubVersusRow.Side
    let right: ATHLTHClubVersusRow.Side
    let title: String
    /// Rounds the bottom corners too, when no card follows.
    var standsAlone = false

    var body: some View {
        let theme = CommunityClubTheme.midnight
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                ATHLTHClubKicker(text: kicker, color: theme.cardSecondaryInk)
                Spacer(minLength: 6)
                Text(status)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.14), in: Capsule())
            }
            ATHLTHClubVersusRow(left: left, right: right)
            Text(title)
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(ATHLTHClubCover.gradient,
                    in: UnevenRoundedRectangle(topLeadingRadius: 24,
                                               bottomLeadingRadius: standsAlone ? 24 : 0,
                                               bottomTrailingRadius: standsAlone ? 24 : 0,
                                               topTrailingRadius: 24))
    }
}

/// Label to the left, value to the right.
struct ATHLTHClubFactRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Spacer(minLength: 12)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }
}

/// A rule that applies to the match.
struct ATHLTHClubRuleChip: View {
    let text: String
    let symbol: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(ATHLTHPlanDesign.ink.opacity(0.06), in: Capsule())
    }
}

/// The full-width capsule used for the main choices on club screens.
struct ATHLTHClubCapsuleLabel: View {
    enum Style { case filled, soft, onDark }

    let title: String
    var symbol: String? = nil
    var style: Style = .filled

    var body: some View {
        let theme = CommunityClubTheme.midnight
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
            Text(title).multilineTextAlignment(.center)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(style == .filled ? Color.white
                         : style == .onDark ? theme.forest : ATHLTHPlanDesign.ink)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(style == .filled ? theme.forest
                    : style == .onDark ? Color.white : ATHLTHPlanDesign.ink.opacity(0.06),
                    in: Capsule())
        .contentShape(.capsule)
    }
}

/// A card that leads on to another club screen.
struct ATHLTHClubLinkRow: View {
    let symbol: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(ATHLTHClubCover.gradient, in: .rect(cornerRadius: 14))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.headline, design: .serif))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .accessibilityHidden(true)
        }
        .padding(14)
        .athlthPlanCard(radius: 24)
        .contentShape(.rect)
    }
}

/// A number worth reading at a glance.
struct ATHLTHClubStatTile: View {
    let value: String
    let title: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(.title, design: .serif).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, minHeight: 72)
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .athlthPlanCard(radius: 20)
        .accessibilityElement(children: .combine)
    }
}

/// Club and season, chosen from the cover.
struct ATHLTHClubSeasonPickers: View {
    let clubs: [CommunityGroupRecord]
    @Binding var club: UUID?
    @Binding var year: Int

    var body: some View {
        HStack(spacing: 10) {
            if clubs.count > 1 {
                Menu {
                    Picker(ATHLTHLocalization.choose(english: "Club", norwegian: "Klubb"), selection: $club) {
                        ForEach(clubs) { item in Text(item.name).tag(Optional(item.id)) }
                    }
                } label: {
                    chip(ATHLTHLocalization.choose(english: "Change club", norwegian: "Bytt klubb"))
                }
            }
            Menu {
                Picker(ATHLTHLocalization.choose(english: "Season", norwegian: "Sesong"), selection: $year) {
                    ForEach((2026...max(2026, ClubAgreementRules.season(Date()))).reversed(), id: \.self) { value in
                        Text(String(value)).tag(value)
                    }
                }
            } label: {
                chip(ATHLTHLocalization.choose(english: "Season \(String(year))", norwegian: "Sesong \(String(year))"))
            }
        }
        .padding(.top, 4)
    }

    private func chip(_ text: String) -> some View {
        HStack(spacing: 6) {
            Text(text)
            Image(systemName: "chevron.up.chevron.down").font(.caption2).accessibilityHidden(true)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(.white.opacity(0.14), in: Capsule())
        .contentShape(.capsule)
    }
}

/// A titled card on a club screen.
struct ATHLTHClubSectionCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 24)
    }
}
