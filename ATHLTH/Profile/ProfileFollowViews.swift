import SwiftUI

enum ProfileFollowListMode: String, Identifiable {
    case followers
    case following

    var id: String { rawValue }

    var title: String {
        switch self {
        case .followers:
            return ATHLTHLocalization.choose(
                english: "Followers",
                norwegian: "Følgere"
            )
        case .following:
            return ATHLTHLocalization.choose(
                english: "Following",
                norwegian: "Følger"
            )
        }
    }
}

struct ProfileFollowListView: View {
    @EnvironmentObject private var social: SocialStore

    /// Starts on the list that was tapped; the tabs switch without going back.
    @State private var mode: ProfileFollowListMode

    init(mode: ProfileFollowListMode) {
        _mode = State(initialValue: mode)
    }

    private static let champagne = Color(red: 0.79, green: 0.70, blue: 0.49)
    private static let champagneInk = Color(red: 0.55, green: 0.44, blue: 0.24)
    private static let ivory = Color(red: 0.96, green: 0.95, blue: 0.92)

    private var profiles: [SocialProfileCard] {
        switch mode {
        case .followers: return social.followers
        case .following: return social.following
        }
    }

    private var expectedCount: Int {
        count(for: mode)
    }

    private func count(for mode: ProfileFollowListMode) -> Int {
        switch mode {
        case .followers: return social.followerCount
        case .following: return social.followingCount
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(
                alignment: .leading,
                spacing: 10
            ) {
                if profiles.isEmpty {
                    premiumEmptyState
                } else {
                    ForEach(profiles) { profile in
                        memberCard(profile)
                    }
                }

                if expectedCount > profiles.count {
                    privateProfilesNote
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 120)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background {
            ATHLTHPremiumCanvas(
                accent: Self.champagne.opacity(0.10)
            )
            .ignoresSafeArea()
        }
        .navigationTitle(mode.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(
            .hidden,
            for: .navigationBar
        )
        .toolbar {
            // The tabs are the title, so nothing sits in the middle.
            ToolbarItem(placement: .principal) {
                Color.clear
                    .frame(width: 1, height: 1)
                    .accessibilityHidden(true)
            }
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 18) {
                    tab(.following)
                    tab(.followers)
                }
                .padding(.horizontal, 6)
            }
        }
        .task {
            await social.refresh()
        }
        .refreshable {
            await social.refresh()
        }
    }

    private func tab(_ value: ProfileFollowListMode) -> some View {
        let selected = mode == value
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) { mode = value }
        } label: {
            VStack(spacing: 3) {
                HStack(alignment: .top, spacing: 3) {
                    Text(value.title)
                        .font(.system(.headline, design: .serif).weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? ATHLTHTheme.primaryText : ATHLTHTheme.mutedText)
                    Text(count(for: value).formatted())
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(selected ? Self.champagneInk : ATHLTHTheme.mutedText)
                }
                Capsule()
                    .fill(selected ? Self.champagneInk : Color.clear)
                    .frame(height: 1.5)
            }
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("profile-follow-tab-\(value.rawValue)")
    }

    private var premiumEmptyState: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(
                        listAccent
                            .opacity(0.09)
                    )
                    .frame(
                        width: 76,
                        height: 76
                    )

                Image(
                    systemName:
                        mode == .followers
                            ? "person.2"
                            : "person.crop.circle.badge.checkmark"
                )
                .font(
                    .system(
                        size: 30,
                        weight: .light
                    )
                )
                .foregroundStyle(
                    listAccent
                )
            }

            Text(emptyTitle)
                .font(
                    .title3
                        .weight(.bold)
                )
                .foregroundStyle(
                    ATHLTHTheme.primaryText
                )

            Text(emptyDetail)
                .font(.subheadline)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .padding(.horizontal, 20)
        .background(
            Color.white.opacity(0.84),
            in: RoundedRectangle(
                cornerRadius: 28,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 28,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.72),
                lineWidth: 0.8
            )
        }
    }

    /// The whole card opens the profile; the button on it only follows or unfollows.
    private func memberCard(
        _ profile: SocialProfileCard
    ) -> some View {
        let following = social.isFollowing(profile.userID)
        let showsButton = mode == .following || !following

        return NavigationLink {
            FriendProfileView(
                userID: profile.userID
            )
        } label: {
            HStack(spacing: 15) {
                ATHLTHSocialStatusAvatar(
                    profile: profile,
                    size: 48
                )
                .padding(3)
                .overlay {
                    Circle().strokeBorder(Self.champagne, lineWidth: 1)
                }

                VStack(
                    alignment: .leading,
                    spacing: 4
                ) {
                    Text(profile.resolvedName)
                        .font(.system(.body, design: .serif))
                        .foregroundStyle(Self.ivory)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 7) {
                        Text(profile.usernameLabel)
                            .font(.caption)
                            .foregroundStyle(Self.ivory.opacity(0.55))
                            .lineLimit(1)
                        if social.isMutualFollow(profile.userID) {
                            Image(systemName: "arrow.left.arrow.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Self.champagne)
                                .accessibilityLabel(ATHLTHLocalization.choose(
                                    english: "You follow each other",
                                    norwegian: "Dere følger hverandre"))
                        }
                    }
                }

                Spacer(minLength: 6)

                if showsButton {
                    // Room for the button laid over this corner.
                    followButtonLabel(profile)
                        .hidden()
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Self.ivory.opacity(0.45))
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(minHeight: 88)
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.13, green: 0.17, blue: 0.22),
                        Color(red: 0.08, green: 0.10, blue: 0.13)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .contentShape(Rectangle())
            .shadow(color: Color.black.opacity(0.14), radius: 9, y: 6)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if showsButton {
                followButton(profile)
                    .padding(.trailing, 16)
            }
        }
    }

    private func followButton(_ profile: SocialProfileCard) -> some View {
        Button {
            Task {
                if social.isFollowing(profile.userID) {
                    await social.unfollow(profile.userID)
                } else {
                    await social.follow(profile)
                }
            }
        } label: {
            followButtonLabel(profile)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isRequested(profile))
    }

    private func isRequested(_ profile: SocialProfileCard) -> Bool {
        !social.isFollowing(profile.userID) &&
            social.relationshipState(with: profile.userID) == .outgoingPending
    }

    private func followButtonLabel(_ profile: SocialProfileCard) -> some View {
        let following = social.isFollowing(profile.userID)
        let requested = isRequested(profile)
        let title = following
            ? ATHLTHLocalization.choose(english: "Following", norwegian: "Følger")
            : requested
                ? ATHLTHLocalization.choose(english: "Requested", norwegian: "Forespurt")
                : ATHLTHLocalization.choose(english: "Follow back", norwegian: "Følg tilbake")
        let filled = !following && !requested

        return Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(1.4)
            .foregroundStyle(filled ? Color(red: 0.10, green: 0.12, blue: 0.16) : Self.champagne)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(filled ? Self.champagne : Color.clear, in: Capsule())
            .overlay {
                Capsule().stroke(Self.champagne.opacity(filled ? 0 : 0.4), lineWidth: 0.8)
            }
            .fixedSize()
    }

    private var privateProfilesNote: some View {
        Label(
            privateProfilesDetail,
            systemImage: "lock.fill"
        )
        .font(.caption)
        .foregroundStyle(
            ATHLTHTheme.mutedText
        )
        .padding(.horizontal, 4)
    }

    private var listAccent: Color {
        Self.champagneInk
    }

    private var emptyTitle: String {
        switch mode {
        case .followers:
            return ATHLTHLocalization.choose(
                english: "No followers yet",
                norwegian: "Ingen følgere ennå"
            )
        case .following:
            return ATHLTHLocalization.choose(
                english:
                    "Not following anyone yet",
                norwegian:
                    "Du følger ingen ennå"
            )
        }
    }

    private var emptyDetail: String {
        switch mode {
        case .followers:
            return ATHLTHLocalization.choose(
                english:
                    "People who follow your ATHLTH profile will appear here.",
                norwegian:
                    "Personer som følger ATHLTH-profilen din vises her."
            )
        case .following:
            return ATHLTHLocalization.choose(
                english:
                    "Profiles you follow will appear here.",
                norwegian:
                    "Profiler du følger vises her."
            )
        }
    }

    private var privateProfilesDetail: String {
        let count =
            expectedCount - profiles.count

        return ATHLTHLocalization.choose(
            english:
                "\(count) private profile\(count == 1 ? "" : "s") are included in the count but cannot be opened.",
            norwegian:
                "\(count) privat\(count == 1 ? "" : "e") profil\(count == 1 ? "" : "er") er med i antallet, men kan ikke åpnes."
        )
    }
}
