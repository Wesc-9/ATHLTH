import SwiftUI

/// Approved ATHLTH gym artwork, bundled locally at 1600 px.
enum ATHLTHConversationArtwork {
    static let sharedHeader = "ConversationGymHero"
    // Keep the DM title and avatar at the original height, unobstructed by branding.
    static let directMessageHeader = "ConversationGymHeroUnbranded"
}

/// Compact header for conversations that retain their native navigation bar.
struct ATHLTHConversationArtworkBanner: View {
    var height: CGFloat = 112

    var body: some View {
        GeometryReader { proxy in
            Image(ATHLTHConversationArtwork.sharedHeader)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
        }
        .frame(height: height)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// Compact gold-branded title shared by message and attachment pickers.
/// Visual photography, when selected, remains a separate asset decision.
struct ATHLTHMessagingCompactHeader: View {
    let eyebrow: String
    let title: String
    let symbol: String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(eyebrow.uppercased())
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(2.0)
                    .foregroundStyle(ATHLTHTheme.premiumGold)

                Text(title)
                    .font(.system(size: 31, weight: .semibold, design: .serif))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .minimumScaleFactor(0.78)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            Image(systemName: symbol)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(ATHLTHTheme.premiumGold)
                .frame(width: 55, height: 55)
                .background(
                    LinearGradient(
                        colors: [
                            ATHLTHTheme.champagneSoft,
                            ATHLTHTheme.premiumGoldSoft
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 19, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 19, style: .continuous)
                        .stroke(ATHLTHTheme.premiumGold.opacity(0.24), lineWidth: 1)
                }
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

struct ATHLTHConversationHero<
    Avatar: View,
    Trailing: View
>: View {
    let title: String
    let subtitle: String
    let backgroundAsset: String?
    let solidBackground: Color?
    let onBack: () -> Void
    let onProfileTap: (() -> Void)?

    private let avatar: Avatar
    private let trailing: Trailing

    private let heroHeight: CGFloat
    private let identityTopSpacing: CGFloat
    private let compactCentered: Bool

    init(
        title: String,
        subtitle: String,
        backgroundAsset: String? = nil,
        solidBackground: Color? = nil,
        heroHeight: CGFloat = 252,
        identityTopSpacing: CGFloat = 10,
        compactCentered: Bool = false,
        onBack: @escaping () -> Void,
        onProfileTap: (() -> Void)? = nil,
        @ViewBuilder avatar: () -> Avatar,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.backgroundAsset = backgroundAsset
        self.solidBackground = solidBackground
        self.heroHeight = heroHeight
        self.identityTopSpacing = identityTopSpacing
        self.compactCentered = compactCentered
        self.onBack = onBack
        self.onProfileTap = onProfileTap
        self.avatar = avatar()
        self.trailing = trailing()
    }

    var body: some View {
        if compactCentered {
            centeredHeader
        } else {
            artworkHeader
        }
    }

    private var centeredHeader: some View {
        HStack(alignment: .center, spacing: 8) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .frame(width: 44, height: 44)
                    .athlthConversationGloss(in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Back", norwegian: "Tilbake"))

            Button {
                onProfileTap?()
            } label: {
                VStack(spacing: 4) {
                    avatar
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(onProfileTap == nil)
            .accessibilityElement(children: .combine)
            .accessibilityHint(ATHLTHLocalization.choose(english: "View profile", norwegian: "Vis profil"))

            trailing
                .frame(width: 44, height: 44)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background {
            (solidBackground ?? ATHLTHPlanDesign.surface)
                .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(ATHLTHTheme.border.opacity(0.55))
                .frame(height: 0.5)
                .allowsHitTesting(false)
        }
    }

    private var artworkHeader: some View {
        GeometryReader { proxy in
            let safeTop =
                max(
                    proxy.safeAreaInsets.top,
                    48
                )

            ZStack(
                alignment: .top
            ) {
                if let solidBackground {
                    solidBackground
                        .frame(width: proxy.size.width, height: heroHeight)
                        .accessibilityHidden(true)
                } else if let backgroundAsset {
                    // Preserve photographic resolution: aspect-fill at the
                    // view's exact display size, no thumbnail or screenshots.
                    Image(backgroundAsset)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: heroHeight)
                        .clipped()
                        .accessibilityHidden(true)
                } else {
                    // Conversation headers should not borrow the library's
                    // mountain hero. Use restrained brand tones instead.
                    LinearGradient(
                        colors: [
                            ATHLTHTheme.accentDeep,
                            Color(red: 0.28, green: 0.29, blue: 0.31),
                            ATHLTHPlanDesign.outgoingMessage
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(width: proxy.size.width, height: heroHeight)
                    .overlay(alignment: .bottomTrailing) {
                        ATHLTHMarkShape()
                            .fill(ATHLTHTheme.champagne.opacity(0.13))
                            .frame(width: 180, height: 126)
                            .offset(x: 24, y: 16)
                            .accessibilityHidden(true)
                    }
                }

                if solidBackground == nil {
                    LinearGradient(
                        stops: [
                            .init(
                                color:
                                    Color.black
                                        .opacity(0.34),
                                location: 0
                            ),
                            .init(
                                color:
                                    Color.black
                                        .opacity(0.08),
                                location: 0.46
                            ),
                            .init(
                                color:
                                    Color.black
                                        .opacity(0.22),
                                location: 1
                            )
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                }

                HStack(spacing: 10) {
                    Button(
                        action: onBack
                    ) {
                        Image(
                            systemName:
                                "chevron.left"
                        )
                        .font(
                            .system(
                                size: 17,
                                weight: .bold
                            )
                        )
                        .foregroundStyle(solidBackground == nil ? Color.white : ATHLTHTheme.primaryText)
                        .frame(
                            width: 42,
                            height: 42
                        )
                        .athlthConversationGloss(in: Circle(),
                            tint: solidBackground == nil ? ATHLTHTheme.accentDeep : ATHLTHTheme.card,
                            dark: solidBackground == nil)
                    }
                    .buttonStyle(.plain)

                    Button {
                        onProfileTap?()
                    } label: {
                        HStack(spacing: 10) {
                        avatar
                            .frame(
                                width: 44,
                                height: 44
                            )
                            .shadow(
                                color:
                                    Color.black.opacity(solidBackground == nil ? 0.16 : 0),
                                radius: 7,
                                y: 3
                            )
    
                        VStack(
                            alignment: .leading,
                            spacing: 2
                        ) {
                            Text(title)
                                .font(
                                    .headline
                                        .weight(.bold)
                                )
                                .foregroundStyle(solidBackground == nil ? Color.white : ATHLTHTheme.primaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(
                                    0.78
                                )
    
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(
                                    solidBackground == nil ? Color.white.opacity(0.88) : ATHLTHTheme.mutedText
                                )
                                .lineLimit(1)
                                .minimumScaleFactor(
                                    0.80
                                )
                        }
                        .shadow(
                            color:
                                Color.black.opacity(solidBackground == nil ? 0.30 : 0),
                            radius: 5,
                            y: 2
                        )
                        .layoutPriority(1)
    
                            }
                    }
                    .buttonStyle(.plain)
                    .disabled(onProfileTap == nil)
                    .accessibilityLabel(
                        onProfileTap == nil ? title :
                            ATHLTHLocalization.choose(
                                english: "\(title) · View profile",
                                norwegian: "\(title) · Vis profil"
                            )
                    )

                    Spacer(
                        minLength: 8
                    )

                    trailing
                        .frame(
                            width: 48,
                            height: 48
                        )
                }
                .padding(
                    .horizontal,
                    14
                )
                // Places the conversation identity directly below the
                // Dynamic Island / status area while the artwork itself
                // remains full bleed all the way to the top edge.
                .padding(
                    .top,
                    safeTop + identityTopSpacing
                )
            }
            .frame(
                width: proxy.size.width,
                height: heroHeight
            )
            .clipped()
        }
        .frame(height: heroHeight)
        .clipped()
    }
}

extension View {
    /// A glass-like static highlight rather than live backdrop blur.
    func athlthConversationGloss<S: InsettableShape>(in shape: S, tint: Color = ATHLTHTheme.card, dark: Bool = false) -> some View {
        self
            .background {
                shape.fill(tint)
                    .overlay {
                        shape.fill(LinearGradient(colors: [
                            Color.white.opacity(dark ? 0.20 : 0.88),
                            Color.white.opacity(dark ? 0.06 : 0.20),
                            Color.black.opacity(dark ? 0.20 : 0.035)
                        ], startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
            }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [
                    Color.white.opacity(dark ? 0.40 : 0.95),
                    ATHLTHTheme.border.opacity(dark ? 0.35 : 0.92)
                ], startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
            }
    }

    func athlthConversationPanelChrome()
        -> some View {
        self
            .background(Color.white)
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: 32,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 32,
                    style: .continuous
                )
            )
            .overlay(
                alignment: .top
            ) {
                UnevenRoundedRectangle(
                    topLeadingRadius: 32,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 32,
                    style: .continuous
                )
                .stroke(
                    Color.white
                        .opacity(0.92),
                    lineWidth: 1
                )
            }

    }

    func athlthConversationComposerChrome()
        -> some View {
        self
            .background(Color.white)
            .overlay(
                alignment: .top
            ) {
                Rectangle()
                    .fill(
                        Color.black
                            .opacity(0.055)
                    )
                    .frame(height: 0.7)
            }
    }
}
