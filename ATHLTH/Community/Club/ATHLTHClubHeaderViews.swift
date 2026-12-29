import SwiftUI

/// One shape for a club's cover: where it is cropped, previewed and shown.
enum CommunityClubCoverShape {
    static let ratio: CGFloat = 16 / 7

    /// The whole picture on a phone. A wide screen fills the header.
    static func height(width: CGFloat, limit: CGFloat) -> CGFloat {
        min(max(width, 0) / ratio, max(limit, 0))
    }
}

/// The club cover: picture fading into the club colour, the club's identity
/// and, on the overview, the members.
struct ATHLTHClubHeaderView<Actions: View, Members: View>: View {
    let club: CommunityGroupRecord
    let height: CGFloat
    let topInset: CGFloat
    let width: CGFloat
    let showsMembers: Bool
    let onBack: () -> Void
    @ViewBuilder let actions: () -> Actions
    @ViewBuilder let members: () -> Members

    private var theme: CommunityClubTheme { club.clubTheme }

    private var meta: String {
        var parts = [club.visibility == "private"
            ? ATHLTHLocalization.choose(english: "Private", norwegian: "Privat")
            : ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig")]
        let place = club.locationName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !place.isEmpty { parts.append(place) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            cover
            fade.allowsHitTesting(false)

            VStack(spacing: 14) {
                identity
                if showsMembers {
                    Rectangle().fill(.white.opacity(0.16)).frame(height: 1)
                    members()
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 18)
        }
        .frame(width: max(width, 0), height: height + max(topInset, 0))
        .overlay(alignment: .top) {
            HStack {
                Button(action: onBack) { ATHLTHClubHeaderCircle(symbol: "chevron.left") }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Back", norwegian: "Tilbake"))
                Spacer()
                actions()
            }
            .padding(.horizontal, 16)
            .padding(.top, max(topInset + 8, 18))
        }
        .clipShape(.rect(bottomLeadingRadius: 30, bottomTrailingRadius: 30, style: .continuous))
    }

    private var total: CGFloat { height + max(topInset, 0) }
    private var pictureHeight: CGFloat { CommunityClubCoverShape.height(width: width, limit: total) }

    /// The same part of the picture as in club settings. It used to fill the
    /// whole header, which cut away both sides.
    private var cover: some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(height: pictureHeight)
                .overlay {
                    if let value = club.headerImageURL {
                        ATHLTHArtworkImage(reference: value, fallbackAssetName: "CommunityHero", maxPixelSize: 1200)
                    } else {
                        theme.gradient
                    }
                }
                .clipped()
            theme.forest
        }
        .accessibilityHidden(true)
    }

    /// Dark behind the buttons, and the club colour behind the name.
    private var fade: some View {
        let identityTop = total - 86 - (showsMembers ? 77 : 0)
        let solid = max(min(pictureHeight, identityTop + 34), 1) / max(total, 1)
        return ZStack {
            LinearGradient(colors: [.black.opacity(0.30), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: solid * 0.6))
            LinearGradient(
                stops: [
                    .init(color: theme.forest.opacity(0), location: solid * 0.45),
                    .init(color: theme.forest.opacity(0.62), location: solid * 0.80),
                    .init(color: theme.forest, location: solid)
                ],
                startPoint: .top, endPoint: .bottom
            )
        }
    }

    private var identity: some View {
        HStack(spacing: 14) {
            Group {
                if let value = club.imageURL, !value.isEmpty {
                    ATHLTHArtworkImage(reference: value, fallbackAssetName: "CommunityHero", maxPixelSize: 260)
                } else {
                    Image(systemName: "person.3.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.gradient)
                }
            }
            .frame(width: 68, height: 68)
            .clipShape(.rect(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.85), lineWidth: 1.5) }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(club.name)
                    .font(.system(size: 30, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                Text(meta)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
    }
}

/// The round glass button used on top of the cover.
struct ATHLTHClubHeaderCircle: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(.black.opacity(0.30), in: Circle())
            .overlay { Circle().strokeBorder(.white.opacity(0.28), lineWidth: 0.8) }
            .frame(width: 44, height: 44)
            .contentShape(.circle)
    }
}

/// Underlined text tabs under the cover.
struct ATHLTHClubTabBar: View {
    let tabs: [CommunityGroupsTab]
    let selected: CommunityGroupsTab
    /// Someone waits to be let in, shown on the tab for those who run the club.
    var waitingRequests = false
    let unreadChat: Bool
    let onSelect: (CommunityGroupsTab) -> Void

    private func marked(_ tab: CommunityGroupsTab) -> Bool {
        (tab == .chat && unreadChat) || (tab == .manage && waitingRequests)
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                let isSelected = selected == tab
                Button { onSelect(tab) } label: {
                    VStack(spacing: 9) {
                        HStack(spacing: 5) {
                            Text(tab.displayTitle)
                                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            if marked(tab) {
                                Circle().fill(ATHLTHPlanDesign.ink).frame(width: 6, height: 6)
                                    .accessibilityHidden(true)
                            }
                        }
                        .foregroundStyle(isSelected ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.secondaryInk)
                        Capsule()
                            .fill(isSelected ? ATHLTHPlanDesign.ink : .clear)
                            .frame(height: 2)
                    }
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .bottom)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityValue(!marked(tab) ? "" : tab == .chat
                    ? ATHLTHLocalization.choose(english: "Unread messages", norwegian: "Uleste meldinger")
                    : ATHLTHLocalization.choose(english: "Someone wants to join", norwegian: "Noen vil bli med"))
            }
        }
        .background(alignment: .bottom) {
            Rectangle().fill(ATHLTHPlanDesign.ink.opacity(0.09)).frame(height: 1)
        }
    }
}
