import SwiftUI

/// Invitations, join requests, upcoming workouts and recent memories.
struct TrainTogetherMineView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var marketplace: TrainTogetherMarketplaceStore
    @EnvironmentObject private var hub: TrainTogetherSocialHubStore

    let onCreate: () -> Void

    var body: some View {
        let me = session.profile.userID
        let upcoming = upcomingPosts(me: me)
        let requests = waitingRequests(me: me)
        let invites = hub.pendingInvites(for: me).filter { invite in
            marketplace.posts.contains { $0.id == invite.postID && $0.isUpcomingAndListed }
        }
        let past = pastPosts(me: me)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text(ATHLTHLocalization.choose(english: "My workouts", norwegian: "Mine økter"))
                    .font(.system(.largeTitle, design: .serif, weight: .bold))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                    .accessibilityAddTraits(.isHeader)

                ForEach(invites) { invite in
                    if let post = marketplace.posts.first(where: { $0.id == invite.postID }) {
                        TrainTogetherIncomingInviteCard(invite: invite, post: post)
                    }
                }

                if !social.workoutInvites.isEmpty {
                    ATHLTHWorkoutInvitationSection()
                }

                ForEach(requests) { request in
                    if let post = marketplace.posts.first(where: { $0.id == request.postID }) {
                        TrainTogetherJoinRequestCard(request: request, post: post)
                    }
                }

                if !upcoming.isEmpty {
                    heading(ATHLTHLocalization.choose(english: "Upcoming", norwegian: "Kommende"))
                    ForEach(upcoming) { post in
                        TrainTogetherUpcomingCard(post: post, isHost: post.creatorID == me,
                                                  isMaybe: isMaybeOnly(post, me: me))
                    }
                }

                if !past.isEmpty {
                    heading(ATHLTHLocalization.choose(english: "Memories", norwegian: "Minner"))
                    ForEach(past) { post in
                        NavigationLink {
                            TrainTogetherPostDetailView(postID: post.id)
                                .environmentObject(marketplace)
                        } label: {
                            TrainTogetherMemoryRow(post: post)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if invites.isEmpty && requests.isEmpty && upcoming.isEmpty && past.isEmpty
                    && social.workoutInvites.isEmpty {
                    ContentUnavailableView(
                        ATHLTHLocalization.choose(english: "Nothing planned yet", norwegian: "Ingenting planlagt ennå"),
                        systemImage: "calendar",
                        description: Text(ATHLTHLocalization.choose(
                            english: "Join a workout or set up your own.",
                            norwegian: "Bli med på en økt eller sett opp din egen."))
                    )
                }

                Button(action: onCreate) {
                    Label(ATHLTHLocalization.choose(english: "New workout", norwegian: "Lag ny økt"), systemImage: "plus")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(ATHLTHTrainTogetherDesign.accent, in: .rect(cornerRadius: 18))
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
            .padding(16)
            .padding(.bottom, 34)
        }
        .background(ATHLTHTrainTogetherDesign.canvas.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
        .refreshable { await reload() }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.system(.title3, design: .serif, weight: .semibold))
            .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
            .padding(.top, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func reload() async {
        async let market: Void = marketplace.refresh()
        async let socialRefresh: Void = social.refresh()
        async let hubRefresh: Void = hub.refresh()
        _ = await (market, socialRefresh, hubRefresh)
        await hub.loadRosters(for: marketplace.posts.map(\.id))
    }

    private func acceptedIDs(me: UUID) -> Set<UUID> {
        Set(marketplace.requests.filter { $0.requesterID == me && $0.state == .accepted }.map(\.postID))
    }

    private func pendingIDs(me: UUID) -> Set<UUID> {
        Set(marketplace.requests.filter { $0.requesterID == me && $0.state == .pending }.map(\.postID))
    }

    private func isMaybeOnly(_ post: TrainTogetherPost, me: UUID) -> Bool {
        post.creatorID != me && !acceptedIDs(me: me).contains(post.id) && hub.maybePostIDs.contains(post.id)
    }

    private func upcomingPosts(me: UUID) -> [TrainTogetherPost] {
        let mine = acceptedIDs(me: me).union(pendingIDs(me: me)).union(hub.maybePostIDs)
        return marketplace.posts
            .filter { $0.isUpcomingAndListed && ($0.creatorID == me || mine.contains($0.id)) }
            .sorted { $0.scheduledStart < $1.scheduledStart }
    }

    private func waitingRequests(me: UUID) -> [TrainTogetherRequest] {
        let own = Set(marketplace.posts.filter { $0.creatorID == me && $0.isUpcomingAndListed }.map(\.id))
        return marketplace.requests.filter { $0.state == .pending && own.contains($0.postID) }
    }

    private func pastPosts(me: UUID) -> [TrainTogetherPost] {
        let joined = acceptedIDs(me: me)
        return marketplace.posts
            .filter { $0.scheduledStart < Date() && $0.status != .cancelled && ($0.creatorID == me || joined.contains($0.id)) }
            .sorted { $0.scheduledStart > $1.scheduledStart }
    }
}

struct TrainTogetherIncomingInviteCard: View {
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var marketplace: TrainTogetherMarketplaceStore
    @EnvironmentObject private var hub: TrainTogetherSocialHubStore

    let invite: TrainTogetherInvite
    let post: TrainTogetherPost
    var linksToPost = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                SocialAvatar(profile: invite.senderCard, size: 36)
                    .accessibilityHidden(true)
                Text(ATHLTHLocalization.format(english: "%@ INVITES YOU", norwegian: "%@ INVITERER DEG",
                                               invite.senderDisplayName.localizedUppercase))
                    .font(.caption.weight(.heavy))
                    .kerning(0.6)
            }
            if linksToPost {
                NavigationLink {
                    TrainTogetherPostDetailView(postID: post.id)
                        .environmentObject(marketplace)
                } label: {
                    summary
                }
                .buttonStyle(.plain)
            } else {
                summary
            }
            if let message = invite.message, !message.isEmpty {
                Text("«\(message)»")
                    .font(.subheadline)
            }
            HStack(spacing: 8) {
                TrainTogetherWideButton(title: ATHLTHLocalization.choose(english: "I'm in", norwegian: "Blir med")) {
                    respond(true)
                }
                TrainTogetherWideButton(title: ATHLTHLocalization.choose(english: "Can't", norwegian: "Kan ikke"),
                                        prominent: false) {
                    respond(false)
                }
            }
            .disabled(hub.isWorking)
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
        .padding(16)
        .athlthTrainTogetherCard(radius: 22)
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(ATHLTHTrainTogetherDesign.accent, lineWidth: 1.5)
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(post.title)
                .font(.system(.title3, design: .serif, weight: .bold))
                .multilineTextAlignment(.leading)
            Text("\(TrainTogetherDayLabel.title(for: post.scheduledStart)) \(post.scheduledStart.formatted(date: .omitted, time: .shortened)) · \(post.broadArea)")
                .font(.subheadline)
                .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
            TrainTogetherTypeTag(type: post.activityType)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    private func respond(_ accept: Bool) {
        Task {
            guard await hub.respondInvite(invite.id, accept: accept) else { return }
            await marketplace.refresh()
            await social.refresh()
        }
    }
}

struct TrainTogetherJoinRequestCard: View {
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var marketplace: TrainTogetherMarketplaceStore

    let request: TrainTogetherRequest
    let post: TrainTogetherPost

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                NavigationLink {
                    FriendProfileView(userID: request.requesterID)
                } label: {
                    SocialAvatar(profile: request.requesterCard, size: 42)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(request.requesterDisplayName)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.format(english: "%@ wants to join", norwegian: "%@ vil bli med",
                                                   request.requesterDisplayName))
                        .font(.subheadline.weight(.bold))
                    Text("\(post.title), \(TrainTogetherDayLabel.title(for: post.scheduledStart).localizedLowercase) \(post.scheduledStart.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                    if let message = request.message, !message.isEmpty {
                        Text("«\(message)»")
                            .font(.subheadline)
                    }
                }
            }
            HStack(spacing: 8) {
                TrainTogetherWideButton(title: ATHLTHLocalization.choose(english: "Accept", norwegian: "Godta")) {
                    respond(true)
                }
                TrainTogetherWideButton(title: ATHLTHLocalization.choose(english: "Not this time", norwegian: "Ikke denne gang"),
                                        prominent: false) {
                    respond(false)
                }
            }
            .disabled(marketplace.isWorking)
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
        .padding(16)
        .athlthTrainTogetherCard(radius: 20, subtle: true)
    }

    private func respond(_ accept: Bool) {
        Task {
            guard await marketplace.respond(requestID: request.id, accept: accept) else { return }
            await social.refresh()
        }
    }
}

struct TrainTogetherUpcomingCard: View {
    @EnvironmentObject private var marketplace: TrainTogetherMarketplaceStore

    let post: TrainTogetherPost
    let isHost: Bool
    let isMaybe: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink {
                TrainTogetherPostDetailView(postID: post.id)
                    .environmentObject(marketplace)
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(eyebrow.localizedUppercase)
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                        Text(post.title)
                            .font(.system(.title3, design: .serif, weight: .bold))
                            .multilineTextAlignment(.leading)
                        Text(post.broadArea)
                            .font(.caption)
                            .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                        TrainTogetherTypeTag(type: post.activityType)
                            .padding(.top, 2)
                    }
                    Spacer(minLength: 0)
                    if isHost {
                        Text("\(post.acceptedGuests)/\(post.maxGuests)")
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .accessibilityLabel(ATHLTHLocalization.format(
                                english: "%d of %d spots taken", norwegian: "%d av %d plasser tatt",
                                post.acceptedGuests, post.maxGuests))
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if isHost, let sessionID = post.socialWorkoutSessionID {
                NavigationLink {
                    TrainTogetherCreatorLobbyView(sessionID: sessionID)
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Open lobby", norwegian: "Åpne lobby"), systemImage: "person.2")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(ATHLTHTrainTogetherDesign.accent)
            }
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
        .padding(16)
        .athlthTrainTogetherCard(radius: 20, subtle: true)
    }

    private var eyebrow: String {
        var parts = [
            "\(TrainTogetherDayLabel.title(for: post.scheduledStart)) \(post.scheduledStart.formatted(date: .omitted, time: .shortened))"
        ]
        if isHost {
            parts.append(ATHLTHLocalization.choose(english: "You're hosting", norwegian: "Du er vert"))
        } else if isMaybe {
            parts.append(ATHLTHLocalization.choose(english: "Maybe", norwegian: "Kanskje"))
        }
        return parts.joined(separator: " · ")
    }
}

struct TrainTogetherMemoryRow: View {
    let post: TrainTogetherPost

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: post.activityType.symbol)
                .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                .frame(width: 38, height: 38)
                .background(ATHLTHTrainTogetherDesign.accentSoft, in: .rect(cornerRadius: 11))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(post.title)
                    .font(.subheadline.weight(.semibold))
                Text(post.scheduledStart, format: .dateTime.day().month(.abbreviated).hour().minute())
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                .accessibilityHidden(true)
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
        .padding(14)
        .athlthTrainTogetherCard(radius: 18, subtle: true)
    }
}

struct TrainTogetherWideButton: View {
    let title: String
    var prominent = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(prominent ? Color.white : ATHLTHTrainTogetherDesign.accent)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(prominent ? ATHLTHTrainTogetherDesign.accent : ATHLTHTrainTogetherDesign.surface,
                            in: .rect(cornerRadius: 14))
                .overlay {
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(ATHLTHTrainTogetherDesign.accent.opacity(prominent ? 0 : 0.5), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }
}
