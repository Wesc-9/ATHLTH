import SwiftUI

/// Who is coming, pace groups and replies on a workout's own page. Owns its
/// store because the page is also opened from Home, the map and notifications.
struct TrainTogetherParticipationSection: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var marketplace: TrainTogetherMarketplaceStore

    @StateObject private var hub = TrainTogetherSocialHubStore()

    let post: TrainTogetherPost
    let onAskToJoin: () -> Void

    @State private var showingInvite = false
    @State private var confirmingLeave = false

    var body: some View {
        let me = session.profile.userID
        let isHost = post.creatorID == me
        let request = marketplace.request(for: post.id, userID: me)
        let joined = request?.state == .accepted
        let roster = hub.rosters[post.id]
        VStack(spacing: 16) {
            if let invite = hub.pendingInvites(for: me).first(where: { $0.postID == post.id }), !joined {
                TrainTogetherIncomingInviteCard(invite: invite, post: post, linksToPost: false)
                    .environmentObject(hub)
            }

            TrainTogetherCrowdCard(post: post, roster: roster)

            if post.isLargeGroup && !isHost && post.isUpcomingAndListed {
                TrainTogetherReplyBar(
                    joined: joined,
                    pending: request?.state == .pending,
                    maybe: hub.maybePostIDs.contains(post.id),
                    full: post.spotsLeft == 0,
                    onComing: coming,
                    onMaybe: maybe,
                    onCannot: cannot
                )
                .disabled(hub.isWorking || marketplace.isWorking)
            }

            if !isHost && !joined && post.status == .full && post.scheduledStart > Date() {
                TrainTogetherWaitlistCard(
                    waiting: hub.waitlistPostIDs.contains(post.id),
                    count: hub.waitlistCounts[post.id] ?? 0,
                    working: hub.isWorking,
                    onToggle: toggleWaitlist
                )
            }

            if !post.paceGroupItems.isEmpty {
                TrainTogetherPaceGroupCard(
                    groups: post.paceGroupItems,
                    counts: roster?.paceCounts ?? [:],
                    selected: request?.paceGroup,
                    canChoose: joined,
                    onSelect: selectPaceGroup
                )
            }

            if isHost && post.isUpcomingAndListed {
                TrainTogetherWideButton(title: ATHLTHLocalization.choose(english: "Invite people",
                                                                         norwegian: "Inviter folk")) {
                    showingInvite = true
                }
                if post.repeatWeekly == true {
                    Button(ATHLTHLocalization.choose(english: "Stop repeating every week",
                                                     norwegian: "Stopp ukentlig gjentakelse"),
                           action: stopRepeating)
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                }
            } else if joined && !post.isLargeGroup && post.scheduledStart > Date() {
                Button(ATHLTHLocalization.choose(english: "I can't make it after all",
                                                 norwegian: "Jeg kan ikke likevel"),
                       role: .destructive) {
                    confirmingLeave = true
                }
                .frame(minHeight: 44)
                .confirmationDialog(
                    ATHLTHLocalization.choose(english: "Leave this workout?", norwegian: "Melde avbud til økten?"),
                    isPresented: $confirmingLeave, titleVisibility: .visible
                ) {
                    Button(ATHLTHLocalization.choose(english: "Leave", norwegian: "Meld avbud"),
                           role: .destructive, action: cannot)
                }
            }
            if post.isUpcomingAndListed {
                TrainTogetherShareRow(post: post, canAddToCalendar: isHost || joined)
            }
        }
        .task(id: post.id) { await reload() }
        .onChange(of: request?.state) { Task { await reload() } }
        .sheet(isPresented: $showingInvite) {
            TrainTogetherInviteSheet(post: post, joinedIDs: Set(roster?.participants.map(\.userID) ?? []))
                .environmentObject(hub)
        }
        .alert(
            ATHLTHLocalization.choose(english: "Train Together", norwegian: "Tren sammen"),
            isPresented: Binding(get: { hub.errorMessage != nil }, set: { if !$0 { hub.errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(hub.errorMessage ?? "")
        }
    }

    private func reload() async {
        await hub.refresh()
        await hub.loadRosters(for: [post.id])
        await hub.loadWaitlistCount(postID: post.id)
    }

    private func toggleWaitlist() {
        let waiting = !hub.waitlistPostIDs.contains(post.id)
        Task {
            guard await hub.setWaitlist(postID: post.id, waiting: waiting) else { return }
            await marketplace.refresh()
        }
    }

    private func coming() {
        guard post.resolvedJoinPolicy == .open else {
            onAskToJoin()
            return
        }
        Task {
            guard await marketplace.joinOpen(postID: post.id) else { return }
            await social.refresh()
            await reload()
        }
    }

    private func maybe() {
        Task {
            guard await hub.setMaybe(postID: post.id, maybe: true) else { return }
            await marketplace.refresh()
        }
    }

    private func cannot() {
        Task {
            let request = marketplace.request(for: post.id, userID: session.profile.userID)
            if request?.state == .accepted || request?.state == .pending {
                guard await hub.leave(postID: post.id) else { return }
            } else {
                guard await hub.setMaybe(postID: post.id, maybe: false) else { return }
            }
            await marketplace.refresh()
            await social.refresh()
            await reload()
        }
    }

    private func selectPaceGroup(_ id: String?) {
        Task {
            guard await hub.setPaceGroup(postID: post.id, group: id) else { return }
            await marketplace.refresh()
        }
    }

    private func stopRepeating() {
        Task {
            guard await hub.stopRepeating(postID: post.id) else { return }
            await marketplace.refresh()
        }
    }
}

struct TrainTogetherCrowdCard: View {
    let post: TrainTogetherPost
    let roster: TrainTogetherRoster?

    var body: some View {
        if isWorthShowing {
            ATHLTHTrainTogetherSurface(spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(post.acceptedGuests)")
                        .font(.system(.largeTitle, design: .serif, weight: .bold))
                    Text(ATHLTHLocalization.format(english: "of %d are coming", norwegian: "av %d kommer",
                                                   post.maxGuests))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                    Spacer()
                    if post.repeatWeekly == true {
                        Label(ATHLTHLocalization.choose(english: "Weekly", norwegian: "Hver uke"),
                              systemImage: "repeat")
                            .font(.caption.weight(.semibold))
                    }
                }
                ProgressView(value: Double(min(post.acceptedGuests, post.maxGuests)),
                             total: Double(max(post.maxGuests, 1)))
                    .tint(ATHLTHTrainTogetherDesign.accent)
                    .accessibilityHidden(true)
                if !people.isEmpty {
                    HStack(spacing: 10) {
                        TrainTogetherAvatarStack(people: people.prefix(5).map(\.card), size: 34)
                        Text(namesLine)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let maybe = roster?.maybeCount, maybe > 0 {
                    Text(ATHLTHLocalization.format(english: "%d maybe", norwegian: "%d kanskje", maybe))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                }
            }
            .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
        }
    }

    private var people: [TrainTogetherRosterPerson] {
        guard let roster else { return [] }
        return roster.participants.isEmpty ? roster.friends : roster.participants
    }

    private var isWorthShowing: Bool {
        post.resolvedFormat != .partner || !people.isEmpty
    }

    private var namesLine: String {
        let names = people.prefix(3).map(\.name).formatted(.list(type: .and))
        let others = people.count - min(people.count, 3)
        if others > 0 {
            return ATHLTHLocalization.format(english: "%@ and %d more", norwegian: "%@ og %d til", names, others)
        }
        return names
    }
}

struct TrainTogetherReplyBar: View {
    let joined: Bool
    let pending: Bool
    let maybe: Bool
    let full: Bool
    let onComing: () -> Void
    let onMaybe: () -> Void
    let onCannot: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            TrainTogetherWideButton(title: comingTitle, prominent: joined || pending || !maybe) {
                if !joined && !pending && !full { onComing() }
            }
            TrainTogetherWideButton(
                title: maybe && !joined
                    ? ATHLTHLocalization.choose(english: "Maybe ✓", norwegian: "Kanskje ✓")
                    : ATHLTHLocalization.choose(english: "Maybe", norwegian: "Kanskje"),
                prominent: maybe && !joined && !pending
            ) {
                if !joined && !pending { onMaybe() }
            }
            .disabled(joined || pending)
            TrainTogetherWideButton(title: ATHLTHLocalization.choose(english: "Can't", norwegian: "Kan ikke"),
                                    prominent: false, action: onCannot)
        }
    }

    private var comingTitle: String {
        if joined { return ATHLTHLocalization.choose(english: "Coming ✓", norwegian: "Kommer ✓") }
        if pending { return ATHLTHLocalization.choose(english: "Sent ✓", norwegian: "Sendt ✓") }
        if full { return ATHLTHLocalization.choose(english: "Full", norwegian: "Fullt") }
        return ATHLTHLocalization.choose(english: "Coming", norwegian: "Kommer")
    }
}

struct TrainTogetherPaceGroupCard: View {
    let groups: [TrainTogetherPaceGroup]
    let counts: [String: Int]
    let selected: String?
    let canChoose: Bool
    let onSelect: (String?) -> Void

    var body: some View {
        ATHLTHTrainTogetherSurface(spacing: 8) {
            Text(ATHLTHLocalization.choose(english: "Pace groups", norwegian: "Fartsgrupper"))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(groups) { group in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.label)
                            .font(.subheadline.weight(.bold))
                        Text(details(for: group))
                            .font(.caption)
                            .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                    }
                    Spacer()
                    if canChoose {
                        TrainTogetherPillButton(
                            title: selected == group.id
                                ? ATHLTHLocalization.choose(english: "Chosen ✓", norwegian: "Valgt ✓")
                                : ATHLTHLocalization.choose(english: "Choose", norwegian: "Velg"),
                            prominent: selected == group.id
                        ) {
                            onSelect(selected == group.id ? nil : group.id)
                        }
                    }
                }
                .frame(minHeight: 44)
            }
            if !canChoose {
                Text(ATHLTHLocalization.choose(english: "Join first, then pick a group.",
                                               norwegian: "Bli med først, så velger du gruppe."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
            }
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
    }

    private func details(for group: TrainTogetherPaceGroup) -> String {
        let count = ATHLTHLocalization.format(english: "%d people", norwegian: "%d personer", counts[group.id] ?? 0)
        return group.pace.isEmpty ? count : "\(group.pace) · \(count)"
    }
}

/// The host picks friends or ready athletes for an existing workout.
struct TrainTogetherInviteSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var hub: TrainTogetherSocialHubStore

    let post: TrainTogetherPost
    let joinedIDs: Set<UUID>

    var body: some View {
        NavigationStack {
            List {
                if !friends.isEmpty {
                    Section(ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")) {
                        ForEach(friends, id: \.userID) { person in
                            row(person, detail: nil)
                        }
                    }
                }
                if !ready.isEmpty {
                    Section(ATHLTHLocalization.choose(english: "Ready now", norwegian: "Klare nå")) {
                        ForEach(ready) { athlete in
                            row(athlete.card, detail: TrainTogetherReadyText.wants(
                                sports: athlete.sports, start: athlete.startsAt, end: athlete.endsAt))
                        }
                    }
                }
            }
            .overlay {
                if friends.isEmpty && ready.isEmpty {
                    ContentUnavailableView(
                        ATHLTHLocalization.choose(english: "No one to invite yet",
                                                  norwegian: "Ingen å invitere ennå"),
                        systemImage: "person.2"
                    )
                }
            }
            .navigationTitle(ATHLTHLocalization.choose(english: "Invite people", norwegian: "Inviter folk"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) { dismiss() }
                }
            }
        }
    }

    private var friends: [SocialProfileCard] {
        social.mutualFollows.filter { !joinedIDs.contains($0.userID) && $0.userID != post.creatorID }
    }

    private var ready: [TrainTogetherReadyAthlete] {
        let friendIDs = Set(social.mutualFollows.map(\.userID))
        return hub.readyAthletes.filter { !friendIDs.contains($0.userID) && !joinedIDs.contains($0.userID) }
    }

    private func row(_ person: SocialProfileCard, detail: String?) -> some View {
        let sent = hub.hasSentInvite(postID: post.id, recipient: person.userID)
        return HStack(spacing: 12) {
            SocialAvatar(profile: person, size: 40)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(person.resolvedName)
                    .font(.subheadline.weight(.semibold))
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(sent
                   ? ATHLTHLocalization.choose(english: "Sent ✓", norwegian: "Sendt ✓")
                   : ATHLTHLocalization.choose(english: "Invite", norwegian: "Inviter")) {
                invite(person.userID)
            }
            .buttonStyle(.bordered)
            .disabled(sent || hub.isWorking)
        }
    }

    private func invite(_ recipient: UUID) {
        Task {
            _ = await hub.sendInvite(postID: post.id, recipientID: recipient, message: nil)
        }
    }
}
