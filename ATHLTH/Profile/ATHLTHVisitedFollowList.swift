import SwiftUI

extension ATHLTHVisitedProfilePolicy {
    /// Followers can be opened unless the profile is closed to this visitor.
    /// People who follow each other can always open them.
    static func canOpenFollowList(visibility: String?, isMutual: Bool, isBlocked: Bool) -> Bool {
        !isBlocked && (isMutual || visibility == "public")
    }
}

/// Who another athlete follows, or is followed by.
struct ATHLTHVisitedFollowList: View {
    let mode: ProfileFollowListMode
    let name: String
    let profiles: [SocialProfileCard]
    /// Includes people whose profile this visitor cannot find.
    let count: Int

    @EnvironmentObject private var social: SocialStore

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var title: String {
        let name = ATHLTHProfileVisitorText.shortName(name)
        return mode == .followers
            ? tr("People who follow \(name)", "Følger \(name)")
            : tr("\(name) follows", "\(name) følger")
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if profiles.isEmpty {
                    ContentUnavailableView(
                        count == 0 ? tr("Nobody yet", "Ingen ennå") : tr("No open profiles", "Ingen åpne profiler"),
                        systemImage: "person.2")
                        .padding(.vertical, 40)
                }
                ForEach(profiles) { profile in
                    NavigationLink {
                        if profile.userID == social.currentUserID { ATHLTHProfileView() }
                        else { FriendProfileView(userID: profile.userID) }
                    } label: { row(profile) }
                        .buttonStyle(.plain)
                    if profile.id != profiles.last?.id {
                        Rectangle().fill(ATHLTHPlanDesign.accentInk.opacity(0.09)).frame(height: 1).padding(.leading, 70)
                    }
                }
            }
            .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            if !profiles.isEmpty, count > profiles.count {
                Text(tr("\(count - profiles.count) more have a profile you cannot see.",
                        "\(count - profiles.count) til har en profil du ikke kan se."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .padding(.top, 8)
            }
        }
        .contentMargins(.all, 16, for: .scrollContent)
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ profile: SocialProfileCard) -> some View {
        HStack(spacing: 12) {
            SocialAvatar(profile: profile, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.resolvedName).font(.subheadline.weight(.semibold)).lineLimit(1)
                if !profile.usernameLabel.isEmpty {
                    Text(profile.usernameLabel).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if profile.userID == social.currentUserID {
                Text(tr("You", "Deg")).font(.caption.weight(.medium)).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else if social.isFollowing(profile.userID) {
                Text(tr("Following", "Følger")).font(.caption.weight(.medium)).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk).accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
