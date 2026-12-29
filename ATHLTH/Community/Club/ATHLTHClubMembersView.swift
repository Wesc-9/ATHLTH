import SwiftUI

private func tr(_ english: String, _ norwegian: String) -> String {
    ATHLTHLocalization.choose(english: english, norwegian: norwegian)
}

/// The names and order of the roles in a club, the same everywhere.
enum ATHLTHClubMemberRole {
    static func title(_ role: String, isCoach: Bool = false) -> String {
        let coach = tr("Coach", "Trener")
        switch role {
        case "owner": return isCoach ? tr("Owner", "Eier") + " · " + coach : tr("Owner", "Eier")
        case "admin": return isCoach ? tr("Admin", "Administrator") + " · " + coach : tr("Admin", "Administrator")
        case "contributor":
            return isCoach ? tr("Contributor", "Bidragsyter") + " · " + coach : tr("Contributor", "Bidragsyter")
        default: return isCoach ? coach : tr("Member", "Medlem")
        }
    }

    static func symbol(_ role: String, isCoach: Bool = false) -> String {
        switch role {
        case "owner": "crown.fill"
        case "admin": "shield.fill"
        case "contributor": "megaphone.fill"
        default: isCoach ? "clipboard.fill" : "person.fill"
        }
    }

    /// The owner and admins can lead a match without being made coach.
    static func leadsMatches(_ role: String) -> Bool { role == "owner" || role == "admin" }

    static func rank(_ role: String, isCoach: Bool = false) -> Int {
        switch role {
        case "owner": 0
        case "admin": 1
        case "contributor": 2
        default: isCoach ? 3 : 4
        }
    }
}

/// Everyone in the club, with their role and a button to follow them.
struct CommunityGroupMembersView: View {
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var social: SocialStore

    let group: CommunityGroupRecord
    var managementMode = false

    private struct Edited: Identifiable {
        let userID: UUID
        let coach: ATHLTHClubCoach?
        var id: UUID { userID }
    }

    @State private var showingInvite = false
    @State private var memberPendingRemoval: UUID?
    @State private var roles: [ATHLTHClubCoach] = []
    @State private var editedCoach: Edited?
    @State private var explainedRole: ATHLTHClubGuideRole?

    private var currentGroup: CommunityGroupRecord { groups.group(for: group.id) ?? group }
    private var coaches: Set<UUID> { Set(roles.filter { $0.isActive() }.map(\.user_id)) }
    private var manages: Bool { managementMode && groups.canManage(currentGroup) }

    private struct Ranked {
        let member: CommunityGroupMemberRecord
        let rank: Int
        let name: String
    }

    /// Those who run the club first, then by name.
    private var members: [CommunityGroupMemberRecord] {
        let coaches = self.coaches
        var ranked: [Ranked] = []
        for member in groups.members(in: group.id) {
            let rank = ATHLTHClubMemberRole.rank(member.role, isCoach: coaches.contains(member.userID))
            ranked.append(Ranked(member: member, rank: rank, name: card(member.userID)?.resolvedName ?? ""))
        }
        ranked.sort { (first: Ranked, second: Ranked) -> Bool in
            if first.rank != second.rank { return first.rank < second.rank }
            return first.name.localizedStandardCompare(second.name) == .orderedAscending
        }
        return ranked.map(\.member)
    }

    var body: some View {
        let requests = manages ? groups.joinRequests(in: group.id) : []
        let everyone = members
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if !requests.isEmpty {
                    heading(tr("Wants to join", "Vil bli med"), count: requests.count)
                    ForEach(requests, id: \.userID) { request in requestCard(request) }
                    membersHeading(tr("Members", "Medlemmer"), count: everyone.count)
                        .padding(.top, 10)
                } else {
                    membersHeading(tr("In the club", "I klubben"), count: everyone.count)
                }
                ForEach(everyone, id: \.userID) { member in memberCard(member) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 60)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(ATHLTHPremiumCanvas(accent: currentGroup.clubTheme.emerald.opacity(0.14)).ignoresSafeArea())
        .navigationTitle(tr("Members", "Medlemmer"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if manages {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingInvite = true } label: { Image(systemName: "person.badge.plus") }
                        .accessibilityLabel(tr("Invite members", "Inviter medlemmer"))
                }
            }
        }
        .sheet(isPresented: $showingInvite) { CommunityGroupInviteMemberView(group: currentGroup) }
        .sheet(item: $explainedRole) { ATHLTHClubRoleGuide(group: currentGroup, role: $0) }
        .sheet(item: $editedCoach) { edited in
            ATHLTHClubCoachEditor(group: currentGroup, userID: edited.userID, existing: edited.coach) { await load() }
        }
        .athlthClosesWhenClubExits(group.id)
        .confirmationDialog(
            tr("Remove this person from the club?", "Fjerne medlemmet fra klubben?"),
            isPresented: Binding(get: { memberPendingRemoval != nil }, set: { if !$0 { memberPendingRemoval = nil } }),
            titleVisibility: .visible,
            presenting: memberPendingRemoval
        ) { userID in
            Button(tr("Remove member", "Fjern medlem"), role: .destructive) {
                Task { _ = await groups.removeMember(groupID: group.id, userID: userID) }
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        await groups.loadHubClubMembers(group.id)
        if let rows = try? await ATHLTHClubCoachService.load(clubs: [group.id]), !Task.isCancelled { roles = rows }
    }

    private func card(_ userID: UUID) -> SocialProfileCard? {
        groups.profileCard(for: userID) ?? social.profile(for: userID)
    }

    private func membersHeading(_ title: String, count: Int) -> some View {
        HStack {
            heading(title, count: count)
            Spacer(minLength: 8)
            Button { explainedRole = .member } label: {
                Label(tr("What the roles can do", "Hva kan rollene?"), systemImage: "info.circle")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private func heading(_ title: String, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(title)
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            Text(count.formatted())
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .padding(.leading, 4)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func memberCard(_ member: CommunityGroupMemberRecord) -> some View {
        let isMe = member.userID == social.currentUserID
        if let profile = card(member.userID) {
            ATHLTHPersonCard(profile: profile) {
                roleLabel(member)
            } actions: {
                HStack(spacing: 2) {
                    if isMe {
                        Text(tr("You", "Deg"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHPersonCardStyle.ivory.opacity(0.55))
                    } else if social.relationshipState(with: member.userID) != .blocked {
                        ATHLTHFollowPill(profile: profile)
                    }
                    if hasChoices(member) { manageMenu(member) }
                }
            }
        } else {
            // The profile is hidden or still loading. The role is known anyway.
            HStack(spacing: 14) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(ATHLTHPersonCardStyle.ivory.opacity(0.4))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Club member", "Klubbmedlem"))
                        .font(.system(.body, design: .serif))
                        .foregroundStyle(ATHLTHPersonCardStyle.ivory)
                    roleLabel(member)
                }
                Spacer(minLength: 0)
                if hasChoices(member) { manageMenu(member) }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 88)
            .background(ATHLTHPersonCardStyle.night, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func roleLabel(_ member: CommunityGroupMemberRecord) -> some View {
        let isCoach = coaches.contains(member.userID)
        let plain = member.role == "member" && !isCoach
        let title = ATHLTHClubMemberRole.title(member.role, isCoach: isCoach)
        // A coach for a period shows when it ends.
        let coach = role(of: member.userID)
        let text = isCoach && coach?.ends_at != nil ? title + " · " + (coach?.period() ?? "") : title
        return Button { explainedRole = ATHLTHClubGuideRole(role: member.role, isCoach: isCoach) } label: {
            Label(text,
                     systemImage: ATHLTHClubMemberRole.symbol(member.role, isCoach: isCoach))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(plain ? ATHLTHPersonCardStyle.ivory.opacity(0.7) : ATHLTHPersonCardStyle.champagne)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr("Shows what the role can do", "Viser hva rollen kan gjøre"))
    }

    /// The coach role that runs now, otherwise the next one.
    private func role(of userID: UUID) -> ATHLTHClubCoach? {
        let own = roles.filter { $0.user_id == userID && !$0.hasEnded() }
        return own.first { $0.isActive() } ?? own.first
    }

    // MARK: For those who run the club

    /// Only the owner changes an admin.
    private func canChange(_ member: CommunityGroupMemberRecord) -> Bool {
        manages && member.role != "owner" && member.userID != social.currentUserID
            && (member.role != "admin" || groups.isOwner(of: currentGroup))
    }

    /// Your own card as owner has nothing to choose.
    private func hasChoices(_ member: CommunityGroupMemberRecord) -> Bool {
        manages && (canChange(member) || role(of: member.userID) != nil
                    || !ATHLTHClubMemberRole.leadsMatches(member.role))
    }

    private func manageMenu(_ member: CommunityGroupMemberRecord) -> some View {
        let coach = role(of: member.userID)
        return Menu {
            // The owner and admins already have what a coach has.
            if coach != nil || !ATHLTHClubMemberRole.leadsMatches(member.role) {
                Button(coach == nil ? tr("Make coach", "Gjør til trener") : tr("Change coach role", "Endre trenerrolle"),
                       systemImage: "clipboard") {
                    editedCoach = Edited(userID: member.userID, coach: coach)
                }
            }
            if canChange(member) {
                Section(tr("Role", "Rolle")) {
                    if groups.isOwner(of: currentGroup) { roleButton(member, "admin") }
                    roleButton(member, "contributor")
                    roleButton(member, "member")
                }
                Button(tr("Remove from the club", "Fjern fra klubben"), systemImage: "person.badge.minus",
                       role: .destructive) { memberPendingRemoval = member.userID }
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(ATHLTHPersonCardStyle.ivory.opacity(0.7))
                .frame(width: 34, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(tr("Change role or remove", "Endre rolle eller fjern"))
    }

    private func roleButton(_ member: CommunityGroupMemberRecord, _ role: String) -> some View {
        Button {
            Task { _ = await groups.setMemberRole(groupID: group.id, userID: member.userID, role: role) }
        } label: {
            // The second line tells what the role means, right where it is chosen.
            Text(ATHLTHClubMemberRole.title(role))
            Text(ATHLTHClubGuideRole(role: role, isCoach: false).summary)
            Image(systemName: member.role == role ? "checkmark" : ATHLTHClubMemberRole.symbol(role))
        }
        .disabled(member.role == role)
    }

    @ViewBuilder
    private func requestCard(_ request: CommunityGroupJoinRequestRecord) -> some View {
        if let profile = card(request.userID) {
            ATHLTHPersonCard(profile: profile) {
                EmptyView()
            } actions: { answerButtons(request) }
        } else {
            HStack {
                Text(tr("ATHLTH member", "ATHLTH-bruker"))
                    .font(.system(.body, design: .serif))
                    .foregroundStyle(ATHLTHPersonCardStyle.ivory)
                Spacer(minLength: 0)
                answerButtons(request)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 88)
            .background(ATHLTHPersonCardStyle.night, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func answerButtons(_ request: CommunityGroupJoinRequestRecord) -> some View {
        HStack(spacing: 6) {
            answerButton(request, accept: false)
            answerButton(request, accept: true)
        }
    }

    private func answerButton(_ request: CommunityGroupJoinRequestRecord, accept: Bool) -> some View {
        Button {
            Task {
                _ = await groups.respondToJoinRequest(groupID: group.id, userID: request.userID, accept: accept)
            }
        } label: {
            Image(systemName: accept ? "checkmark" : "xmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accept ? ATHLTHPersonCardStyle.night : ATHLTHPersonCardStyle.ivory)
                .frame(width: 36, height: 36)
                .background(accept ? ATHLTHPersonCardStyle.champagne : ATHLTHPersonCardStyle.ivory.opacity(0.12), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accept ? tr("Approve", "Godkjenn") : tr("Decline", "Avslå"))
    }
}

/// The club the way an ordinary member sees it, for those who run it. The bar
/// stays on every page, so nobody wonders where the admin choices went.
struct ATHLTHClubMemberPreview: View {
    @Environment(\.dismiss) private var dismiss
    let group: CommunityGroupRecord

    var body: some View {
        VStack(spacing: 0) {
            NavigationStack {
                CommunityGroupDetailView(group: group, isMemberPreview: true)
            }
            HStack(spacing: 10) {
                Image(systemName: "eye").accessibilityHidden(true)
                Text(tr("You see the club as a member", "Du ser klubben som medlem"))
                    .lineLimit(2)
                Spacer(minLength: 6)
                Button { dismiss() } label: {
                    Text(tr("End", "Avslutt"))
                        .foregroundStyle(group.clubTheme.forest)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 36)
                        .background(.white, in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(group.clubTheme.forest.ignoresSafeArea(edges: .bottom))
        }
    }
}
