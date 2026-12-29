import SwiftUI

/// Colours of the dark cards people are listed on.
enum ATHLTHPersonCardStyle {
    static let champagne = Color(red: 0.79, green: 0.70, blue: 0.49)
    static let ivory = Color(red: 0.96, green: 0.95, blue: 0.92)
    static let night = Color(red: 0.10, green: 0.12, blue: 0.16)
}

/// One person in a list, the same for followers and club members. The card
/// opens the profile; what lies to the right has its own buttons.
struct ATHLTHPersonCard<Detail: View, Actions: View>: View {
    @EnvironmentObject private var social: SocialStore

    let profile: SocialProfileCard
    var showsChevron = false
    @ViewBuilder var detail: () -> Detail
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(spacing: 6) {
            NavigationLink {
                if profile.userID == social.currentUserID { ATHLTHProfileView() }
                else { FriendProfileView(userID: profile.userID) }
            } label: { person }
                .buttonStyle(.plain)
            actions()
                .padding(.trailing, 14)
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.13, green: 0.17, blue: 0.22), Color(red: 0.08, green: 0.10, blue: 0.13)],
                startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: Color.black.opacity(0.14), radius: 9, y: 6)
    }

    private var person: some View {
        HStack(spacing: 14) {
            ATHLTHSocialStatusAvatar(profile: profile, size: 48)
                .padding(3)
                .overlay { Circle().strokeBorder(ATHLTHPersonCardStyle.champagne, lineWidth: 1) }
            VStack(alignment: .leading, spacing: 4) {
                Text(profile.resolvedName)
                    .font(.system(.body, design: .serif))
                    .foregroundStyle(ATHLTHPersonCardStyle.ivory)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 7) {
                    if !profile.usernameLabel.isEmpty {
                        Text(profile.usernameLabel)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPersonCardStyle.ivory.opacity(0.55))
                            .lineLimit(1)
                    }
                    if social.isMutualFollow(profile.userID) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(ATHLTHPersonCardStyle.champagne)
                            .accessibilityLabel(ATHLTHLocalization.choose(
                                english: "You follow each other", norwegian: "Dere følger hverandre"))
                    }
                }
                detail()
            }
            Spacer(minLength: 0)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPersonCardStyle.ivory.opacity(0.45))
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Follow, requested or following, for the dark cards.
struct ATHLTHFollowPill: View {
    @EnvironmentObject private var social: SocialStore

    let profile: SocialProfileCard
    var title = ATHLTHLocalization.choose(english: "Follow", norwegian: "Følg")

    var body: some View {
        let following = social.isFollowing(profile.userID)
        let requested = !following && social.relationshipState(with: profile.userID) == .outgoingPending
        let filled = !following && !requested
        let text = following
            ? ATHLTHLocalization.choose(english: "Following", norwegian: "Følger")
            : requested ? ATHLTHLocalization.choose(english: "Requested", norwegian: "Forespurt") : title
        Button {
            Task {
                if social.isFollowing(profile.userID) {
                    await social.unfollow(profile.userID)
                } else {
                    await social.follow(profile)
                }
            }
        } label: {
            Text(text.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.4)
                .foregroundStyle(filled ? ATHLTHPersonCardStyle.night : ATHLTHPersonCardStyle.champagne)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(filled ? ATHLTHPersonCardStyle.champagne : Color.clear, in: Capsule())
                .overlay {
                    Capsule().stroke(ATHLTHPersonCardStyle.champagne.opacity(filled ? 0 : 0.4), lineWidth: 0.8)
                }
                .fixedSize()
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(requested)
    }
}
