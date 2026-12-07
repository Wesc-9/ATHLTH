import SwiftUI

enum SocialHubTab: String, CaseIterable, Identifiable {
    case feed
    case messages
    case requests
    case discover

    var id: String { rawValue }

    var title: String {
        switch self {
        case .feed: return "Feed"
        case .messages: return "Messages"
        case .requests: return "Requests"
        case .discover: return "Discover"
        }
    }
}

struct ProfileFriendsSection: View {
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var messaging: MessagingStore
    @EnvironmentObject private var realtime: ATHLTHRealtimeSocialStore

    var body: some View {
        ATHLTHCard {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Following")
                        .font(.title3.weight(.bold))
                    Text("See training from athletes you follow.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                NavigationLink {
                    ProfileFollowListView(mode: .following)
                } label: {
                    HStack(spacing: 5) {
                        let socialBadgeCount =
                            social.pendingRequestCount +
                            messaging.unreadCount +
                            messaging.messageRequestCount
                        if socialBadgeCount > 0 {
                            Text("\(socialBadgeCount)")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(.red, in: Circle())
                        }

                        Text("Social")
                            .font(.caption.weight(.semibold))
                        Image(systemName: "chevron.right")
                            .font(.caption2.bold())
                    }
                    .foregroundStyle(ATHLTHTheme.accent)
                }
            }

            if social.following.isEmpty {
                NavigationLink {
                    SocialHubView(initialTab: .discover)
                } label: {
                    HStack(spacing: 13) {
                        Image(systemName: "person.2.badge.plus")
                            .font(.title2)
                            .foregroundStyle(ATHLTHTheme.accent)
                            .frame(width: 44, height: 44)
                            .background(ATHLTHTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Find your training crew")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("Search athletes and follow public profiles instantly.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 12)
                }
                .buttonStyle(.plain)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(social.following.prefix(6)) { friend in
                            NavigationLink {
                                FriendProfileView(userID: friend.userID)
                            } label: {
                                VStack(spacing: 7) {
                                    ATHLTHSocialStatusAvatar(
                                        profile: friend,
                                        size: 54
                                    )

                                    Text(friend.resolvedName)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                        .frame(width: 72)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 12)
                }
            }
        }
        .task {
            await realtime.refreshOnlineUsers()
            await realtime.refreshVisibleLiveSessions()
        }
    }
}

/// Both Inbox and Train Together render these exact same records. Responding
/// changes the backend participant state, not a screen-local copy.
struct ATHLTHWorkoutInvitationSection: View {
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var notifications: ATHLTHNotificationStore

    var showsAccepted = true
    var showsEmptyState = false
    var searchText = ""
    var highlightedSessionID: UUID? = nil
    // Inbox is a lightweight index. Keep full cards in Train Together.
    var compactInbox = false

    @State private var respondingToID: UUID?
    @State private var openedInvite: SocialWorkoutInviteDisplay?
    @State private var responseError: String?

    private var matchingInvites: [SocialWorkoutInviteDisplay] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let sorted = social.workoutInvites.sorted { first, second in
            let firstHighlighted = first.session.id == highlightedSessionID
            let secondHighlighted = second.session.id == highlightedSessionID
            if firstHighlighted != secondHighlighted { return firstHighlighted }
            return first.session.createdAt > second.session.createdAt
        }
        var seenSessionIDs = Set<UUID>()
        return sorted.filter { invite in
            // Never render duplicate notifications for the same session.
            guard seenSessionIDs.insert(invite.session.id).inserted else {
                return false
            }
            return query.isEmpty ||
                invite.session.title.localizedCaseInsensitiveContains(query) ||
                invite.session.workoutKind.localizedCaseInsensitiveContains(query) ||
                (invite.creator?.resolvedName.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private var pendingInvites: [SocialWorkoutInviteDisplay] {
        matchingInvites.filter { $0.participant.state == .invited }
    }

    private var acceptedInvites: [SocialWorkoutInviteDisplay] {
        guard showsAccepted else { return [] }
        return matchingInvites.filter { $0.participant.state == .accepted }
    }

    var body: some View {
        let matches = matchingInvites
        let pendingInvites = matches.filter { $0.participant.state == .invited }
        let acceptedInvites = showsAccepted ? matches.filter { $0.participant.state == .accepted } : []
        LazyVStack(alignment: .leading, spacing: compactInbox ? 6 : 12) {
            if !pendingInvites.isEmpty {
                ATHLTHTrainTogetherSectionTitle(
                    title: ATHLTHLocalization.choose(
                        english: "Invitations", norwegian: "Invitasjoner"
                    ),
                    subtitle: ATHLTHLocalization.choose(
                        english: "Reply here or in Train Together. One invite, one status.",
                        norwegian: "Svar her eller i Tren sammen. Samme invitasjon begge steder."
                    )
                )
                ForEach(pendingInvites) { invite in
                    if compactInbox { compactInvitationRow(invite) }
                    else { invitationCard(invite) }
                }
            }

            if !acceptedInvites.isEmpty {
                ATHLTHTrainTogetherSectionTitle(
                    title: ATHLTHLocalization.choose(
                        english: "Upcoming together", norwegian: "Kommende fellesøkter"
                    ),
                    subtitle: ATHLTHLocalization.choose(
                        english: "Accepted workouts you can open again.",
                        norwegian: "Godtatte økter du kan åpne igjen."
                    )
                )
                ForEach(acceptedInvites) { invite in
                    if compactInbox { compactInvitationRow(invite) }
                    else { invitationCard(invite) }
                }
            }

            if let responseError {
                Label(responseError, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if showsEmptyState && pendingInvites.isEmpty && acceptedInvites.isEmpty {
                ContentUnavailableView(
                    ATHLTHLocalization.choose(
                        english: "No workout invitations", norwegian: "Ingen treningsinvitasjoner"
                    ),
                    systemImage: "person.2.badge.plus",
                    description: Text(ATHLTHLocalization.choose(
                        english: "New requests will appear here and in Train Together.",
                        norwegian: "Nye forespørsler vises her og under Tren sammen."
                    ))
                )
                .padding(.vertical, 18)
            }
        }
        .sheet(item: $openedInvite) { invite in
            let current = social.workoutInvites.first(where: { $0.participant.id == invite.participant.id }) ?? invite
            if compactInbox && current.participant.state == .invited {
                NavigationStack {
                    ScrollView {
                        VStack(spacing: 16) {
                            invitationCard(current)
                            if let responseError {
                                Text(responseError).font(.caption).foregroundStyle(.secondary)
                            }
                        }.padding(20)
                    }
                    .navigationTitle("Treningsinvitasjon")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Lukk") { openedInvite = nil } } }
                }
            } else {
                WorkoutInviteLaunchSheet(invite: current)
            }
        }
    }

    private func compactInvitationRow(_ invite: SocialWorkoutInviteDisplay) -> some View {
        let accepted = invite.participant.state == .accepted
        return Button {
            responseError = nil
            openedInvite = invite
        } label: {
            HStack(spacing: 11) {
                if let creator = invite.creator {
                    SocialAvatar(profile: creator, size: 40)
                } else {
                    Image(systemName: "person.2.fill")
                        .font(.subheadline).foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                        .frame(width: 40, height: 40)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(invite.creator?.resolvedName ?? "ATHLTH-utøver")
                        .font(.subheadline.weight(.semibold)).lineLimit(1)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                    Text(invite.session.title).font(.caption).lineLimit(1)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                    Text(accepted ? "Godtatt" : "Invitasjon · krever svar")
                        .font(.caption2).foregroundStyle(accepted ? ATHLTHTrainTogetherDesign.secondary : ATHLTHTrainTogetherDesign.accent)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(invite.session.startedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(minHeight: 60)
            .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 13))
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
        .accessibilityIdentifier("athlth-workout-invite-\(invite.participant.id)")
    }

    private func invitationCard(_ invite: SocialWorkoutInviteDisplay) -> some View {
        let accepted = invite.participant.state == .accepted
        return VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .center, spacing: 12) {
                if let creator = invite.creator {
                    SocialAvatar(profile: creator, size: 44)
                } else {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.title2)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                        .frame(width: 44, height: 44)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(invite.creator?.resolvedName ??
                         ATHLTHLocalization.choose(
                            english: "ATHLTH athlete", norwegian: "ATHLTH-utøver"
                         ))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                    Text(invite.session.title)
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)
                        .lineLimit(2)
                    Text(invite.session.startedAt.formatted(
                        date: .abbreviated, time: .shortened
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if accepted {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                        .accessibilityLabel(
                            ATHLTHLocalization.choose(
                                english: "Accepted", norwegian: "Godtatt"
                            )
                        )
                }
            }

            HStack(spacing: 10) {
                Button {
                    respond(to: invite, accept: false)
                } label: {
                    Text(accepted
                         ? ATHLTHLocalization.choose(
                             english: "Leave", norwegian: "Forlat"
                         )
                         : ATHLTHLocalization.choose(
                             english: "Decline", norwegian: "Avslå"
                         ))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(respondingToID != nil)

                Button {
                    if accepted {
                        openedInvite = invite
                    } else {
                        respond(to: invite, accept: true)
                    }
                } label: {
                    HStack {
                        if respondingToID == invite.participant.id {
                            ProgressView().tint(.white).controlSize(.small)
                        }
                        Text(accepted
                             ? ATHLTHLocalization.choose(
                                 english: "Open workout", norwegian: "Åpne økt"
                             )
                             : ATHLTHLocalization.choose(
                                 english: "Accept", norwegian: "Godta"
                             ))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTrainTogetherDesign.accent)
                .disabled(respondingToID != nil)
            }
            .controlSize(.regular)
        }
        .padding(15)
        .athlthTrainTogetherCard(radius: 19, subtle: true)
        .overlay {
            if invite.session.id == highlightedSessionID {
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .strokeBorder(ATHLTHTrainTogetherDesign.accent, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityIdentifier("athlth-workout-invite-\(invite.participant.id)")
    }

    private func respond(to invite: SocialWorkoutInviteDisplay, accept: Bool) {
        guard respondingToID == nil else { return }
        respondingToID = invite.participant.id
        responseError = nil
        Task {
            let success: Bool
            if accept {
                success = await social.acceptWorkoutInvite(invite)
            } else {
                success = await social.declineWorkoutInvite(invite)
            }
            respondingToID = nil
            if success {
                for item in notifications.items where
                    item.socialEventKind?.lowercased() == "workout_invite" &&
                    item.socialEntityID == invite.session.id &&
                    item.readAt == nil {
                    notifications.markRead(item.id)
                }
                if accept {
                    openedInvite = social.workoutInvites.first(where: {
                        $0.participant.id == invite.participant.id
                    }) ?? invite
                } else if openedInvite?.participant.id == invite.participant.id {
                    openedInvite = nil
                }
            } else {
                responseError = social.errorMessage ??
                    ATHLTHLocalization.choose(
                        english: "Could not update invitation. Try again.",
                        norwegian: "Kunne ikke oppdatere invitasjonen. Prøv igjen."
                    )
            }
        }
    }
}

struct SocialHubView: View {
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var messaging: MessagingStore
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var realtime: ATHLTHRealtimeSocialStore

    let initialTab: SocialHubTab

    @State private var selectedTab: SocialHubTab
    @State private var searchText = ""
    @State private var showingNewMessage = false

    private var clubForest: Color {
        Color(red: 0.025, green: 0.30, blue: 0.21)
    }

    private var clubEmerald: Color {
        Color(red: 0.055, green: 0.49, blue: 0.32)
    }

    private var clubMint: Color {
        Color(red: 0.90, green: 0.96, blue: 0.92)
    }

    private var suggestedProfiles:
        [SocialProfileCard] {
        social.visibleProfiles
            .filter {
                profile in

                profile.userID !=
                    social.currentUserID &&
                !social.isFollowing(
                    profile.userID
                )
            }
            .prefix(5)
            .map { $0 }
    }

    init(initialTab: SocialHubTab = .feed) {
        self.initialTab = initialTab
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(SocialHubTab.allCases) { tab in
                        Button {
                            selectedTab = tab
                        } label: {
                            HStack(spacing: 6) {
                                Text(tab.title)

                                let messageBadgeCount =
                                    messaging.unreadCount +
                                    messaging.messageRequestCount +
                                    groups.unreadClubGroupIDs.count
                                if tab == .messages, messageBadgeCount > 0 {
                                    Text("\(messageBadgeCount)")
                                        .font(.caption2.bold())
                                        .foregroundStyle(
                                            selectedTab == tab
                                                ? ATHLTHTheme.accent
                                                : Color.white
                                        )
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(
                                            selectedTab == tab
                                                ? Color.white
                                                : clubForest,
                                            in: Capsule()
                                        )
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(
                                selectedTab == tab
                                    ? Color.white
                                    : ATHLTHTheme.primaryText
                            )
                            .padding(.horizontal, 13)
                            .padding(.vertical, 9)
                            .background(
                                selectedTab == tab
                                    ? AnyShapeStyle(
                                        LinearGradient(
                                            colors: [
                                                clubForest,
                                                clubEmerald
                                            ],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    : AnyShapeStyle(
                                        Color.white.opacity(
                                            0.92
                                        )
                                    ),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
            }

            if let error = social.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
                    .padding(.bottom, 6)
            }

            Group {
                switch selectedTab {
                case .feed:
                    SocialFeedView()
                case .messages:
                    MessageInboxView {
                        showingNewMessage = true
                    }
                case .requests:
                    requestsContent
                case .discover:
                    discoverContent
                }
            }
        }
        .background(
            ATHLTHPremiumCanvas(
                accent:
                    clubEmerald.opacity(
                        0.14
                    )
            )
        )
        .navigationTitle(
            ATHLTHLocalization.choose(
                english: "Social",
                norwegian: "Sosialt"
            )
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if selectedTab == .messages {
                    Button {
                        showingNewMessage = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .bold))
                            .frame(width: 38, height: 38)
                    }
                    .accessibilityLabel("New message")
                }
            }
        }
        .sheet(isPresented: $showingNewMessage) {
            NewMessageView()
        }
        .task {
            async let socialRefresh: Void =
                social.refresh()
            async let messageRefresh: Void =
                messaging.refresh()
            async let onlineRefresh: Void =
                realtime.refreshOnlineUsers()
            async let liveRefresh: Void =
                realtime.refreshVisibleLiveSessions()

            _ = await (
                socialRefresh,
                messageRefresh,
                onlineRefresh,
                liveRefresh
            )
        }
        .refreshable {
            async let socialRefresh: Void =
                social.refresh()
            async let messageRefresh: Void =
                messaging.refresh()
            async let onlineRefresh: Void =
                realtime.refreshOnlineUsers()
            async let liveRefresh: Void =
                realtime.refreshVisibleLiveSessions()

            _ = await (
                socialRefresh,
                messageRefresh,
                onlineRefresh,
                liveRefresh
            )
        }
    }

    private var requestsContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if social.incomingRequests.isEmpty &&
                    social.outgoingRequests.isEmpty &&
                    social.workoutInvites.isEmpty {
                    ContentUnavailableView(
                        "No requests",
                        systemImage: "person.crop.circle.badge.checkmark",
                        description: Text("Follow and workout requests will appear here.")
                    )
                    .padding(.vertical, 50)
                }

                if !social.workoutInvites.isEmpty {
                    ATHLTHWorkoutInvitationSection()
                }

                if !social.incomingRequests.isEmpty {
                    sectionTitle("Follow Requests")

                    ForEach(social.incomingRequests) { request in
                        SocialProfileRow(profile: request.profile) {
                            HStack(spacing: 7) {
                                Button("Decline") {
                                    Task { await social.decline(request) }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button("Accept") {
                                    Task { await social.accept(request) }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .tint(clubForest)
                            }
                        }
                    }
                }

                if !social.outgoingRequests.isEmpty {
                    sectionTitle("Follow Requests Sent")

                    ForEach(social.outgoingRequests) { request in
                        SocialProfileRow(profile: request.profile) {
                            Button("Cancel") {
                                Task { await social.cancel(request) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }
            .padding()
        }
    }

    private var discoverContent:
        some View {
        ScrollView {
            VStack(
                alignment: .leading,
                spacing: 16
            ) {
                discoverHero
                discoverSearchField

                if searchText.isEmpty {
                    if !suggestedProfiles
                        .isEmpty {
                        HStack {
                            Text(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Suggested for you",
                                    norwegian:
                                        "Forslag til deg"
                                )
                            )
                            .font(
                                .title3
                                    .weight(.bold)
                            )

                            Spacer()
                        }

                        VStack(spacing: 8) {
                            ForEach(
                                suggestedProfiles
                            ) {
                                profile in

                                NavigationLink {
                                    FriendProfileView(
                                        userID:
                                            profile
                                                .userID
                                    )
                                } label: {
                                    SocialProfileRow(
                                        profile:
                                            profile
                                    ) {
                                        relationshipAction(
                                            profile
                                        )
                                    }
                                    .padding(
                                        .horizontal,
                                        12
                                    )
                                    .padding(
                                        .vertical,
                                        4
                                    )
                                    .background(
                                        Color.white
                                            .opacity(
                                                0.94
                                            ),
                                        in:
                                            RoundedRectangle(
                                                cornerRadius:
                                                    18,
                                                style:
                                                    .continuous
                                            )
                                    )
                                    .overlay {
                                        RoundedRectangle(
                                            cornerRadius:
                                                18,
                                            style:
                                                .continuous
                                        )
                                        .stroke(
                                            clubMint,
                                            lineWidth:
                                                0.8
                                        )
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }

                    } else {
                        VStack(spacing: 12) {
                            Image(
                                systemName:
                                    "person.2.badge.plus"
                            )
                            .font(
                                .system(
                                    size: 36,
                                    weight:
                                        .medium
                                )
                            )
                            .foregroundStyle(
                                clubForest
                            )
                            .frame(
                                width: 76,
                                height: 76
                            )
                            .background(
                                clubMint,
                                in:
                                    RoundedRectangle(
                                        cornerRadius:
                                            22,
                                        style:
                                            .continuous
                                    )
                            )

                            Text(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Find ATHLTH users",
                                    norwegian:
                                        "Finn ATHLTH-brukere"
                                )
                            )
                            .font(
                                .title3
                                    .weight(.bold)
                            )

                            Text(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Search by name or @username.",
                                    norwegian:
                                        "Søk etter navn eller @brukernavn."
                                )
                            )
                            .font(.subheadline)
                            .foregroundStyle(
                                ATHLTHTheme
                                    .mutedText
                            )
                        }
                        .frame(
                            maxWidth:
                                .infinity
                        )
                        .padding(
                            .vertical,
                            50
                        )
                    }
                } else if social
                    .discoverResults
                    .isEmpty {
                    HStack(spacing: 12) {
                        Image(
                            systemName:
                                "magnifyingglass"
                        )
                        .foregroundStyle(
                            clubForest
                        )

                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "No matching ATHLTH users.",
                                norwegian:
                                    "Ingen treff på ATHLTH-brukere."
                            )
                        )
                        .font(.subheadline)
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )

                        Spacer()
                    }
                    .padding(15)
                    .background(
                        Color.white.opacity(
                            0.94
                        ),
                        in:
                            RoundedRectangle(
                                cornerRadius: 18,
                                style:
                                    .continuous
                            )
                    )
                } else {
                    VStack(spacing: 8) {
                        ForEach(
                            social
                                .discoverResults
                        ) {
                            profile in

                            NavigationLink {
                                FriendProfileView(
                                    userID:
                                        profile
                                            .userID
                                )
                            } label: {
                                SocialProfileRow(
                                    profile:
                                        profile
                                ) {
                                    relationshipAction(
                                        profile
                                    )
                                }
                                .padding(
                                    .horizontal,
                                    12
                                )
                                .padding(
                                    .vertical,
                                    4
                                )
                                .background(
                                    Color.white
                                        .opacity(
                                            0.94
                                        ),
                                    in:
                                        RoundedRectangle(
                                            cornerRadius:
                                                18,
                                            style:
                                                .continuous
                                        )
                                )
                                .overlay {
                                    RoundedRectangle(
                                        cornerRadius:
                                            18,
                                        style:
                                            .continuous
                                    )
                                    .stroke(
                                        clubMint,
                                        lineWidth:
                                            0.8
                                    )
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
    }

    private var discoverHero:
        some View {
        ZStack(
            alignment: .bottomLeading
        ) {
            Image("CommunityHero")
                .resizable()
                .scaledToFill()
                .athlthBoundedFill()
                .frame(height: 170)
                .frame(
                    maxWidth: .infinity
                )
                .clipped()

            LinearGradient(
                colors: [
                    Color.clear,
                    clubForest.opacity(0.86)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(
                alignment: .leading,
                spacing: 5
            ) {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Find new training friends",
                        norwegian:
                            "Finn nye treningsvenner"
                    )
                )
                .font(
                    .title2.weight(
                        .bold
                    )
                )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Search by name or @username and discover more of the ATHLTH community.",
                        norwegian:
                            "Søk etter navn eller @brukernavn og oppdag mer av ATHLTH-fellesskapet."
                    )
                )
                .font(.caption)
                .foregroundStyle(
                    .white.opacity(0.88)
                )
                .lineLimit(2)
            }
            .foregroundStyle(.white)
            .padding(16)
        }
        .frame(height: 170)
        .clipShape(
            RoundedRectangle(
                cornerRadius: 24,
                style: .continuous
            )
        )
        .shadow(
            color:
                clubForest.opacity(
                    0.13
                ),
            radius: 15,
            y: 6
        )
    }

    private var discoverSearchField:
        some View {
        HStack(spacing: 10) {
            Image(
                systemName:
                    "magnifyingglass"
            )
            .font(
                .system(
                    size: 15,
                    weight:
                        .semibold
                )
            )
            .foregroundStyle(
                clubForest
            )

            TextField(
                ATHLTHLocalization.choose(
                    english:
                        "Name or @username",
                    norwegian:
                        "Navn eller @brukernavn"
                ),
                text: $searchText
            )
            .textInputAutocapitalization(
                .never
            )
            .autocorrectionDisabled()
            .submitLabel(.search)
            .onSubmit {
                Task {
                    await social.search(
                        searchText
                    )
                }
            }

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                    social.clearSearch()
                } label: {
                    Image(
                        systemName:
                            "xmark.circle.fill"
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .mutedText
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 15)
        .frame(height: 52)
        .background(
            LinearGradient(
                colors: [
                    Color.white
                        .opacity(0.96),
                    clubMint
                        .opacity(0.48)
                ],
                startPoint:
                    .leading,
                endPoint:
                    .trailing
            ),
            in:
                RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 18,
                style: .continuous
            )
            .stroke(
                clubMint,
                lineWidth: 0.9
            )
        }
        .onChange(
            of: searchText
        ) { _, value in
            if value
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )
                .count >= 2 {
                Task {
                    try? await Task.sleep(
                        for:
                            .milliseconds(
                                300
                            )
                    )

                    guard value ==
                            searchText
                    else {
                        return
                    }

                    await social.search(
                        value
                    )
                }
            } else {
                social.clearSearch()
            }
        }
    }

    @ViewBuilder
    private func relationshipAction(
        _ profile: SocialProfileCard
    ) -> some View {
        if social.isFollowing(profile.userID) {
            Text("Following")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(clubForest)
        } else if social.isFollowedBy(profile.userID) {
            Button(
                profile.isPrivateProfile
                    ? "Request back"
                    : "Follow back"
            ) {
                Task {
                    if profile.isPrivateProfile {
                        await social.sendFollowRequest(to: profile)
                    } else {
                        await social.follow(profile)
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(clubForest)
        } else {
            switch social.relationshipState(
                with: profile.userID
            ) {
            case .outgoingPending:
                Text("Requested")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

            case .incomingPending:
                Text("Respond")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)

            case .blocked:
                Text("Blocked")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.red)

            case .mutualFollow:
                Button("Follow") {
                    Task {
                        await social.follow(profile)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(clubForest)

            case .none:
                Button("Follow") {
                    Task {
                        if profile.isPrivateProfile {
                            await social.sendFollowRequest(
                                to: profile
                            )
                        } else {
                            await social.follow(profile)
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(clubForest)

            case .selfUser:
                EmptyView()
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption2.bold())
            .tracking(1.2)
            .foregroundStyle(.secondary)
    }
}

struct SocialFeedView: View {
    @EnvironmentObject private var social: SocialStore

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if social.feed.isEmpty {
                    ContentUnavailableView(
                        "Your social feed is quiet",
                        systemImage: "bolt.heart.fill",
                        description: Text("Workouts, trophies, goals and challenges can appear here when athletes you follow choose to share them.")
                    )
                    .padding(.vertical, 50)
                } else {
                    ForEach(social.feed) { item in
                        SocialActivityCard(item: item)
                    }
                }
            }
            .padding()
        }
    }
}

struct SocialActivityCard: View {
    @EnvironmentObject private var social: SocialStore

    let item: SocialFeedItem
    var communityStyle = false

    private var accent: Color {
        communityStyle ? ATHLTHInsightsStyle.accent : ATHLTHTheme.accent
    }

    @State private var commentText = ""

    private var canChallenge: Bool {
        item.actor.userID != social.currentUserID &&
            social.isMutualFollow(item.actor.userID)
    }

    private var cleanComment: String {
        commentText.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                NavigationLink {
                    FriendProfileView(userID: item.actor.userID)
                } label: {
                    SocialAvatar(profile: item.actor, size: 42)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.actor.resolvedName)
                        .font(.subheadline.weight(.semibold))
                    Text(item.activity.createdAt, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: activityIcon(item.activity.kind))
                    .foregroundStyle(accent)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(item.activity.title)
                    .font(communityStyle ? .system(.title3, design: .serif).weight(.medium) : .headline)

                if let subtitle = item.activity.subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if let names = item.activity.metadata?["with_names"],
                   !names.isEmpty {
                    Label(
                        "with \(names)",
                        systemImage: "person.2.fill"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                }

                if let caption = item.activity.metadata?["caption"],
                   !caption.isEmpty {
                    Text(caption)
                        .font(.subheadline)
                        .padding(.top, 2)
                }
            }

            if communityStyle && item.activity.kind == "workout" {
                CommunitySharedWorkoutVisual(activity: item.activity)
            }

            reactionRow

            if !item.comments.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(item.comments.suffix(3)) { comment in
                        commentRow(comment)
                    }

                    if item.comments.count > 3 {
                        Text(
                            "\(item.comments.count - 3) more comment" +
                            (item.comments.count - 3 == 1 ? "" : "s")
                        )
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                }
            }

            HStack(spacing: 8) {
                TextField(
                    ATHLTHLocalization.choose(english: "Add a comment…", norwegian: "Skriv en kommentar…"),
                    text: $commentText,
                    axis: .vertical
                )
                .lineLimit(1...3)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    Color(.tertiarySystemGroupedBackground),
                    in: RoundedRectangle(
                        cornerRadius: 14,
                        style: .continuous
                    )
                )
                .onSubmit {
                    submitComment()
                }

                Button {
                    submitComment()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(
                            cleanComment.isEmpty
                                ? Color.secondary.opacity(0.35)
                                : ATHLTHTheme.accentDeep,
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .disabled(cleanComment.isEmpty)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Post comment", norwegian: "Publiser kommentar"))

                if canChallenge {
                    ATHLTHFriendChallengeLauncher(
                        friend: item.actor,
                        isAllowed: canChallenge,
                        style: .feedAction
                    )
                }
            }
        }
        .padding(15)
        .background(
            communityStyle ? Color.white : Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 20)
        )
        .overlay {
            if communityStyle {
                RoundedRectangle(cornerRadius: 20)
                    .strokeBorder(ATHLTHInsightsStyle.track, lineWidth: 0.8)
                    .allowsHitTesting(false)
            }
        }

    }

    private var reactionRow: some View {
        HStack(spacing: 7) {
            ForEach(SocialActivityReaction.allCases) { reaction in
                Button {
                    let mine = item.reactions.first {
                        $0.userID == social.currentUserID
                    }

                    Task {
                        await social.setReaction(
                            activityID: item.id,
                            reaction:
                                mine?.reaction == reaction
                                    ? nil
                                    : reaction
                        )
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(reaction.emoji)

                        let count = item.reactions.filter {
                            $0.reaction == reaction
                        }.count

                        if count > 0 {
                            Text("\(count)")
                                .font(.caption2.bold())
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        item.reactions.contains(where: {
                            $0.userID == social.currentUserID &&
                            $0.reaction == reaction
                        })
                            ? accent.opacity(0.12)
                            : Color(.tertiarySystemGroupedBackground),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if !item.comments.isEmpty {
                Label(
                    "\(item.comments.count)",
                    systemImage: "bubble.left"
                )
                .font(.caption2.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.mutedText)
            }
        }
    }

    @ViewBuilder
    private func commentRow(
        _ comment: SocialActivityCommentRecord
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if let profile = social.profile(for: comment.userID) {
                SocialAvatar(
                    profile: profile,
                    size: 28
                )
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .frame(width: 28, height: 28)
                    .background(
                        ATHLTHTheme.accentSoft,
                        in: Circle()
                    )
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(commentAuthor(comment))
                        .font(.caption.weight(.semibold))

                    Text(comment.createdAt, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Text(comment.body)
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
            }

            Spacer(minLength: 0)
        }
        .contextMenu {
            if comment.userID == social.currentUserID ||
                item.actor.userID == social.currentUserID {
                Button(
                    "Delete comment",
                    role: .destructive
                ) {
                    Task {
                        await social.deleteComment(
                            comment.id
                        )
                    }
                }
            }
        }
    }

    private func commentAuthor(
        _ comment: SocialActivityCommentRecord
    ) -> String {
        if comment.userID == social.currentUserID {
            return "You"
        }

        return social.profile(
            for: comment.userID
        )?.resolvedName ?? "ATHLTH athlete"
    }

    private func submitComment() {
        let body = cleanComment
        guard !body.isEmpty else { return }

        commentText = ""

        Task {
            await social.addComment(
                activityID: item.id,
                body: body
            )
        }
    }

    private func activityIcon(_ kind: String) -> String {
        switch kind {
        case "workout": return "figure.run"
        case "trophy": return "trophy.fill"
        case "goal": return "target"
        case "challenge": return "person.2.fill"
        case "personal_record": return "bolt.fill"
        default: return "sparkles"
        }
    }
}

private struct CommunitySharedWorkoutVisual: View {
    let activity: SocialActivityRecord
    private var safe: [String: String] {
        WorkoutFeedSafety.sanitizedMetadata(activity.metadata ?? [:])
    }
    private func positive(_ key: String) -> Double? {
        guard let value = safe[key].flatMap(Double.init), value.isFinite, value > 0 else { return nil }
        return value
    }
    private var route: [RouteCoordinate] {
        WorkoutRouteSharing.decode(safe["route_preview"])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !route.isEmpty {
                WorkoutRouteSharePreview(coordinates: route)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) { metrics }
                VStack(alignment: .leading, spacing: 10) { metrics }
            }
        }
    }

    @ViewBuilder
    private var metrics: some View {
        if let distance = positive("distance_meters") {
            metric((distance / 1000).formatted(.number.precision(.fractionLength(2))) + " km",
                   ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"))
        }
        if let seconds = positive("duration_seconds"), seconds < Double(Int.max / 2) {
            let minutes = Int(seconds / 60)
            let remainder = Int(seconds) % 60
            metric("\(minutes):" + remainder.formatted(.number.precision(.integerLength(2))),
                   ATHLTHLocalization.choose(english: "Time", norwegian: "Tid"))
        }
        if let exercises = positive("exercise_count"), exercises < Double(Int.max / 2) {
            metric(exercises.formatted(.number.precision(.fractionLength(0))),
                   ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser"))
        }
        if let volume = positive("volume_kg") {
            metric(volume.formatted(.number.precision(.fractionLength(0))) + " kg",
                   ATHLTHLocalization.choose(english: "Volume", norwegian: "Volum"))
        }
    }

    private func metric(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(.title3, design: .serif).weight(.medium))
                .foregroundStyle(ATHLTHInsightsStyle.ink)
                .monospacedDigit()
            Text(title).font(.caption).foregroundStyle(ATHLTHInsightsStyle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct FriendProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var messaging: MessagingStore
    @EnvironmentObject private var session: AppSessionStore

    let userID: UUID

    @State private var profile: SocialFriendProfile?
    @State private var loading = true
    @State private var showingTrainingEditor = false
    @State private var trainPhysically = true
    @State private var showingReport = false
    @State private var confirmBlock = false
    @State private var followOverview = SocialFollowOverview.empty
    @State private var followActionInProgress = false
    @State private var followActionError: String?
    @State private var showAllSharedWorkouts = false

    var body: some View {
        ATHLTHPinnedHeroLayout(
            // Use exactly the same hero-to-paper treatment as the owner:
            // warm palette, subtle pull-down fade, and 8pt sheet overlap.
            accent: ATHLTHTrainDesign.gold.opacity(0.16),
            softTransition: true,
            pullDownFadeBridge: true,
            warmHomePalette: true,
            sheetOverlapOverride: 8,
            fadeBridgeIntensity: 0.58
        ) {
            if let profile {
                remoteProfileHero(profile)
            } else {
                Color.clear
                    .frame(height: 236)
            }
        } content: {
            LazyVStack(spacing: 12) {
                if loading && profile == nil {
                    ProgressView("Loading profile…")
                        .padding(.top, 70)
                } else if let profile {
                    actionBar(profile)

                    if profile.card.isPrivateProfile &&
                        !social.isFollowing(userID) {
                        privateProfileNotice
                    } else {
                        // The friend's profile uses the same warm paper cards
                        // as My Profile, led by their *consented* workout feed.
                        let workouts = profile.recentActivities.filter {
                            $0.activity.kind == "workout"
                        }
                        workoutHistoryCard(workouts)

                        if let performance = profile.performance {
                            performanceCard(
                                performance,
                                activities: profile.recentActivities
                            )
                        } else {
                            remoteEmptySection(
                                title: ATHLTHLocalization.choose(
                                    english: "Performance stats",
                                    norwegian: "Prestasjonsstatistikk"
                                ),
                                icon: "chart.bar.fill",
                                message: ATHLTHLocalization.choose(
                                    english: "No performance data is shared.",
                                    norwegian: "Ingen prestasjonsdata er delt."
                                )
                            )
                        }

                        // Gear has the same prominence as on My Profile.
                        // The backend only supplies rows the viewer may see.
                        remoteGearCard(profile.gear)

                        ATHLTHProfileCompetitionCard(
                            userID: profile.card.userID,
                            limitedToVisibleCompetitions: true
                        )

                        if !profile.trophies.isEmpty {
                            trophyCard(profile.trophies)
                        }

                        if !profile.publicPets.isEmpty {
                            remotePetsCard(profile.publicPets)
                        }

                        if !profile.goals.isEmpty {
                            remoteGoalsCard(profile.goals)
                        }

                        if !profile.workoutMedia.isEmpty {
                            remoteHighlightsCard(profile.workoutMedia)
                        }

                    }
                } else {
                    ContentUnavailableView(
                        "Profile unavailable",
                        systemImage: "person.crop.circle.badge.questionmark",
                        description: Text(
                            "This profile may be private or unavailable."
                        )
                    )
                    .padding(.top, 70)
                }
            }
            .padding(.horizontal, 14)
            // Match the owner's hero-to-content spacing.
            .padding(.top, 24)
            .padding(.bottom, 120)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            if profile != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(
                            social.isMuted(userID)
                                ? "Unmute activity"
                                : "Mute activity"
                        ) {
                            Task {
                                await social.setMuted(
                                    userID,
                                    muted:
                                        !social.isMuted(
                                            userID
                                        )
                                )
                            }
                        }

                        Button("Report") {
                            showingReport = true
                        }

                        Button("Block User", role: .destructive) {
                            confirmBlock = true
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .frame(width: 29, height: 29)
                            .background(
                                ATHLTHTheme.cardWarm.opacity(0.82),
                                in: Circle()
                            )
                            .overlay {
                                Circle()
                                    .stroke(Color.white.opacity(0.46), lineWidth: 0.7)
                            }
                            // A smaller visual control still keeps a 44pt hit target.
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                }
            }
        }
        .background {
            // Keep native edge-swipe navigation even without a visible
            // back button on visited profiles.
            ATHLTHSwipeBackEnabler()
                .frame(width: 0, height: 0)
        }
        .task {
            await load()
        }
        .refreshable {
            await load(force: true)
        }
        .sheet(isPresented: $showingTrainingEditor.keepingPresentedWhenInactive(scenePhase)) {
            SessionEditorView(
                standaloneDate: Date(),
                partnerID: userID,
                physicalMeetup: trainPhysically
            )
        }
        .sheet(isPresented: $showingReport) {
            if let profile {
                ReportUserView(profile: profile.card)
            }
        }
        .confirmationDialog(
            "Block this user?",
            isPresented: $confirmBlock,
            titleVisibility: .visible
        ) {
            Button("Block", role: .destructive) {
                Task {
                    if await social.block(userID) {
                        await messaging.refresh()
                        dismiss()
                    }
                }
            }
        }
        .alert(
            "Follow unavailable",
            isPresented: Binding(
                get: { followActionError != nil },
                set: { visible in
                    if !visible {
                        followActionError = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {
                followActionError = nil
            }
        } message: {
            Text(
                followActionError ??
                    "ATHLTH could not update this follow right now."
            )
        }
    }

    private func remoteProfileHero(
        _ profile: SocialFriendProfile
    ) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                remoteProfileHeaderImage(
                    profile.card
                )
                .athlthBoundedFill()
                .frame(
                    width: proxy.size.width,
                    height: proxy.size.height
                )
                .clipped()

                Color.black
                    .opacity(
                        min(
                            max(
                                profile.card
                                    .headerDimStrength ??
                                0,
                                0
                            ),
                            0.45
                        )
                    )
                    .allowsHitTesting(false)

                LinearGradient(
                    stops: [
                        .init(
                            color:
                                Color.black.opacity(0.06),
                            location: 0
                        ),
                        .init(
                            color:
                                Color.black.opacity(0.12),
                            location: 0.42
                        ),
                        .init(
                            color:
                                Color.black.opacity(0.74),
                            location: 1
                        )
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(
                    alignment: .leading,
                    spacing: 12
                ) {
                    Spacer()

                    HStack(
                        alignment: .top,
                        spacing: 14
                    ) {
                        ATHLTHSocialStatusAvatar(
                            profile: profile.card,
                            size: 84
                        )
                        .shadow(
                            color:
                                Color.black.opacity(0.20),
                            radius: 9,
                            y: 4
                        )

                        ATHLTHProfileHeroIdentityView(
                            name: profile.card.resolvedName,
                            username: profile.card.usernameLabel,
                            trainingFocus: ProfileTrainingFocus.profileSummary(
                                ids: profile.trainingFocuses,
                                fallback: profile.trainingFocus
                            ),
                            bio: profile.card.bio
                        )

                        Spacer(minLength: 0)
                    }
                    .offset(y: ATHLTHProfileHeroIdentityView.heroRowDownshift)

                    remoteProfileStats(
                        profile
                    )
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
                .shadow(
                    color:
                        Color.black.opacity(0.28),
                    radius: 12,
                    y: 5
                )
            }
        }
        .frame(height: 236)
        .clipped()
    }

    @ViewBuilder
    private func remoteProfileHeaderImage(
        _ profile:
            SocialProfileCard
    ) -> some View {
        if let raw =
                profile.headerImageURL,
           let url =
                URL(string: raw) {
            ATHLTHStorageImage(
                url: url,
                maxPixelSize: 1800
            ) { phase in
                switch phase {
                case .success(
                    let image
                ):
                    image
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                default:
                    Image(
                        profile
                            .headerArtworkName ??
                        "ProfileHero"
                    )
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                }
            }
        } else {
            Image(
                profile
                    .headerArtworkName ??
                "ProfileHero"
            )
            .resizable()
            .interpolation(.high)
            .scaledToFill()
        }
    }

    private func relationshipPill(
        _ title: String,
        systemImage: String
    ) -> some View {
        Label(title, systemImage: systemImage)
            .font(.caption2.weight(.bold))
            .foregroundStyle(ATHLTHTheme.accentDeep)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                Color.white.opacity(0.66),
                in: Capsule()
            )
            .lineLimit(1)
    }

    private func remoteProfileStats(
        _ profile: SocialFriendProfile
    ) -> some View {
        HStack(spacing: 6) {
            remoteHeroStat(
                value:
                    followOverview
                        .followerCount
                        .formatted(),
                title:
                    ATHLTHLocalization.choose(
                        english: "Followers",
                        norwegian: "Følgere"
                    ),
                icon: "person.fill"
            )

            remoteHeroStat(
                value:
                    followOverview
                        .followingCount
                        .formatted(),
                title:
                    ATHLTHLocalization.choose(
                        english: "Following",
                        norwegian: "Følger"
                    ),
                icon: "person.2.fill"
            )

            remoteHeroStat(
                value:
                    (profile.performance?.totalWorkoutCount).map { $0.formatted() } ?? "—",
                title:
                    ATHLTHLocalization.choose(
                        english: "Workouts",
                        norwegian: "Økter"
                    ),
                icon: "figure.run"
            )

            remoteHeroStat(
                value:
                    remoteLifetimeDistance(
                        profile.performance
                    ),
                title:
                    ATHLTHLocalization.choose(
                        english: "Total km",
                        norwegian: "Km totalt"
                    ),
                icon: "chart.bar.fill"
            )
        }
    }

    private func remoteHeroStat(
        value: String,
        title: String,
        icon: String
    ) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(
                        .system(
                            size: 11.5,
                            weight: .semibold
                        )
                    )
                    .frame(width: 14)

                Text(value)
                    .font(
                        .system(
                            size: 14,
                            weight: .bold,
                            design: .rounded
                        )
                    )
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.58)
            }

            Text(title)
                .font(
                    .system(
                        size: 9,
                        weight: .medium
                    )
                )
                .lineLimit(1)
                .minimumScaleFactor(0.58)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity)
        .frame(height: 46)
        .background(
            Color.black.opacity(0.43),
            in: RoundedRectangle(
                cornerRadius: 16,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 16,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.12),
                lineWidth: 0.6
            )
        }
    }

    private func remoteLifetimeDistance(
        _ performance:
            SocialPerformanceStats?
    ) -> String {
        guard let meters =
                performance?
                    .totalRunningDistanceMeters,
              meters > 0 else {
            return "—"
        }

        let kilometers =
            meters / 1_000

        if kilometers >= 1_000 {
            return String(
                format: "%.0f",
                kilometers
            )
        }

        return String(
            format: "%.1f",
            kilometers
        )
    }

    @ViewBuilder
    private func followStats(
        _ profile: SocialFriendProfile
    ) -> some View {
        let canBrowseConnections =
            !profile.card.isPrivateProfile ||
            social.isFollowing(userID)

        HStack(spacing: 0) {
            if canBrowseConnections {
                NavigationLink {
                    ProfileConnectionsView(
                        title: "Followers",
                        profiles: followOverview.followers,
                        totalCount: followOverview.followerCount
                    )
                } label: {
                    followStat(
                        value: followOverview.followerCount,
                        title: "Followers",
                        icon: "person.2.fill"
                    )
                }
                .buttonStyle(.plain)
            } else {
                followStat(
                    value: followOverview.followerCount,
                    title: "Followers",
                    icon: "person.2.fill"
                )
            }

            Divider()
                .frame(height: 34)

            if canBrowseConnections {
                NavigationLink {
                    ProfileConnectionsView(
                        title:
                        ATHLTHLocalization.choose(
                            english: "Following",
                            norwegian: "Følger"
                        ),
                        profiles: followOverview.following,
                        totalCount: followOverview.followingCount
                    )
                } label: {
                    followStat(
                        value: followOverview.followingCount,
                        title:
                        ATHLTHLocalization.choose(
                            english: "Following",
                            norwegian: "Følger"
                        ),
                        icon: "person.badge.plus"
                    )
                }
                .buttonStyle(.plain)
            } else {
                followStat(
                    value: followOverview.followingCount,
                    title:
                        ATHLTHLocalization.choose(
                            english: "Following",
                            norwegian: "Følger"
                        ),
                    icon: "person.badge.plus"
                )
            }
        }
        .padding(.vertical, 12)
        .background(
            Color.white.opacity(0.70),
            in: RoundedRectangle(
                cornerRadius: 18,
                style: .continuous
            )
        )
    }

    private func followStat(
        value: Int,
        title: String,
        icon: String
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(
                    .system(
                        size: 18,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme.accentDeep.opacity(0.68)
                )

            VStack(
                alignment: .leading,
                spacing: 1
            ) {
                Text("\(value)")
                    .font(
                        .headline.monospacedDigit()
                    )
                    .foregroundStyle(
                        ATHLTHTheme.primaryText
                    )

                Text(title)
                    .font(
                        .caption.weight(.medium)
                    )
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
            }
        }
        .frame(
            maxWidth: .infinity,
            alignment: .center
        )
        .contentShape(Rectangle())
    }

    /// Ultra-minimal profile actions: one low, four-column icon strip.
    /// Preserve the full 56pt touch area without visible button backgrounds.
    /// Challenge and Train Together remain adjacent.
    private func actionBar(
        _ profile: SocialFriendProfile
    ) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                mainFollowButton(profile)
                    .frame(maxWidth: .infinity)

                NavigationLink {
                    DirectMessageThreadView(
                        friend: profile.card
                    )
                } label: {
                    profileActionLabel(
                        title: ATHLTHLocalization.choose(
                            english: "Message",
                            norwegian: "Melding"
                        ),
                        icon: "bubble.left",
                        tint: ATHLTHTheme.accentDeep,
                        emphasized: false
                    )
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)

                ATHLTHFriendChallengeLauncher(
                    friend: profile.card,
                    isAllowed: social.isMutualFollow(userID),
                    style: .profileAction,
                    onUnavailable: {
                        followActionError = ATHLTHLocalization.choose(
                            english: "Follow each other before sending a challenge.",
                            norwegian: "Dere må følge hverandre før du kan sende en utfordring."
                        )
                    }
                )
                .frame(maxWidth: .infinity)

                Button {
                    if social.mutualFollows.contains(
                        where: { $0.userID == userID }
                    ) {
                        showingTrainingEditor = true
                    } else {
                        followActionError = ATHLTHLocalization.choose(
                            english: "Follow each other before sending a workout invitation.",
                            norwegian: "Dere må følge hverandre før du kan sende en treningsinvitasjon."
                        )
                    }
                } label: {
                    profileActionLabel(
                        title: ATHLTHLocalization.choose(
                            english: "Train Together",
                            norwegian: "Tren sammen"
                        ),
                        icon: "figure.run",
                        tint: ATHLTHTheme.accentDeep,
                        emphasized: false
                    )
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity)

            Rectangle()
                .fill(ATHLTHTheme.accentDeep.opacity(0.10))
                .frame(height: 0.5)
                .padding(.horizontal, 6)
                .accessibilityHidden(true)
        }
        .padding(.top, 1)
        .padding(.bottom, 1)
    }

    /// A readable small caption sits below a restrained icon. The invisible
    /// hit region stays comfortable even on narrow phones and with VoiceOver.
    private func profileActionLabel(
        title: String,
        icon: String,
        tint: Color,
        emphasized: Bool
    ) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(
                    emphasized ? ATHLTHTheme.accentDeep : tint
                )
                .frame(height: 25)

            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(
                    emphasized
                        ? ATHLTHTheme.primaryText
                        : ATHLTHTheme.mutedText
                )
                .lineLimit(1)
                .minimumScaleFactor(0.76)
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
    }

    @ViewBuilder
    private func mainFollowButton(
        _ profile: SocialFriendProfile
    ) -> some View {
        let relationship =
            social.relationshipState(
                with: userID
            )
        let followsYou =
            social.isFollowedBy(userID)

        if social.isFollowing(userID) {
            Menu {
                Button(role: .destructive) {
                    Task {
                        followActionInProgress = true
                        await social.unfollow(userID)

                        if let error = social.errorMessage {
                            followActionError = error
                        } else {
                            followOverview =
                                await social
                                    .loadFollowOverview(
                                        for: userID
                                    )
                        }

                        followActionInProgress = false
                    }
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Unfollow",
                            norwegian: "Slutt å følge"
                        ),
                        systemImage: "person.fill.xmark"
                    )
                }
            } label: {
                profileActionLabel(
                    title: ATHLTHLocalization.choose(
                        english: "Following",
                        norwegian: "Følger"
                    ),
                    icon: "person.crop.circle.badge.checkmark",
                    tint: ATHLTHTheme.accentDeep,
                    emphasized: true
                )
            }
            .accessibilityHint(
                ATHLTHLocalization.choose(
                    english: "Opens follow options",
                    norwegian: "Åpner valg for å slutte å følge"
                )
            )
            .disabled(followActionInProgress)
        } else if relationship == .outgoingPending {
            profileActionLabel(
                title:
                    ATHLTHLocalization.choose(
                        english: "Requested",
                        norwegian: "Forespurt"
                    ),
                icon: "clock.fill",
                tint: ATHLTHTheme.mutedText,
                emphasized: false
            )
        } else if relationship == .blocked {
            profileActionLabel(
                title:
                    ATHLTHLocalization.choose(
                        english: "Blocked",
                        norwegian: "Blokkert"
                    ),
                icon: "nosign",
                tint: .red,
                emphasized: false
            )
        } else if relationship == .selfUser {
            EmptyView()
        } else if profile.card.isPrivateProfile {
            Button {
                Task {
                    followActionInProgress = true
                    await social.sendFollowRequest(
                        to: profile.card
                    )

                    if let error = social.errorMessage {
                        followActionError = error
                    } else {
                        await load(force: true)
                    }

                    followActionInProgress = false
                }
            } label: {
                profileActionLabel(
                    title:
                        followsYou
                            ? ATHLTHLocalization.choose(
                                english: "Follow back",
                                norwegian: "Følg tilbake"
                            )
                            : ATHLTHLocalization.choose(
                                english: "Follow",
                                norwegian: "Følg"
                            ),
                    icon: "person.badge.plus",
                    tint: ATHLTHTheme.accentDeep,
                    emphasized: true
                )
            }
            .buttonStyle(.plain)
            .disabled(followActionInProgress)
        } else {
            Button {
                Task {
                    followActionInProgress = true
                    await social.follow(
                        profile.card
                    )

                    if let error = social.errorMessage {
                        followActionError = error
                    } else {
                        followOverview =
                            await social
                                .loadFollowOverview(
                                    for: userID
                                )
                    }

                    followActionInProgress = false
                }
            } label: {
                profileActionLabel(
                    title:
                        followsYou
                            ? ATHLTHLocalization.choose(
                                english: "Follow back",
                                norwegian: "Følg tilbake"
                            )
                            : ATHLTHLocalization.choose(
                                english: "Follow",
                                norwegian: "Følg"
                            ),
                    icon: "person.badge.plus",
                    tint: ATHLTHTheme.accentDeep,
                    emphasized: true
                )
            }
            .buttonStyle(.plain)
            .disabled(followActionInProgress)
        }
    }

    private var privateProfileNotice: some View {
        VStack(spacing: 10) {
            Image(systemName: "lock.fill")
                .font(.title3)
                .foregroundStyle(ATHLTHTheme.accentDeep)

            Text(ATHLTHLocalization.choose(
                english: "This profile is private", norwegian: "Denne profilen er privat"
            ))
                .font(.headline)

            Text(
                ATHLTHLocalization.choose(
                    english: "Send a follow request to view what this athlete shares with followers.",
                    norwegian: "Send en følgeforespørsel for å se innholdet personen deler med godkjente følgere."
                )
            )
            .font(.caption)
            .foregroundStyle(ATHLTHTheme.mutedText)
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .background(
            Color.white.opacity(0.76),
            in: RoundedRectangle(
                cornerRadius: 22,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 22,
                style: .continuous
            )
            .stroke(Color.white.opacity(0.72), lineWidth: 1)
        }
    }

    private func remoteEmptySection(
        title: String,
        icon: String,
        message: String
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 10
        ) {
            Label(
                title,
                systemImage: icon
            )
            .font(.title3.weight(.bold))

            HStack(spacing: 10) {
                Image(
                    systemName:
                        "minus.circle"
                )
                .font(.subheadline)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )

                Text(message)
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )

                Spacer()
            }
            .padding(10)
            .background(
                Color.black.opacity(0.022),
                in: RoundedRectangle(
                    cornerRadius: 14,
                    style: .continuous
                )
            )
        }
        .padding(14)
        .background(
            Color.white.opacity(0.91),
            in: RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.88),
                lineWidth: 0.9
            )
        }
        .shadow(
            color:
                Color.black.opacity(0.035),
            radius: 14,
            y: 6
        )
    }

    private func remoteGearCard(
        _ items: [ProfileGearItem]
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 12
        ) {
            HStack {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Gear",
                        norwegian: "Utstyr"
                    ),
                    systemImage:
                        "shoeprints.fill"
                )
                .font(
                    .headline.weight(.bold)
                )

                Spacer()

                Text(
                    "\(items.count)"
                )
                .font(
                    .caption.weight(.semibold)
                )
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
            }

            if items.isEmpty {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "No shared gear yet.",
                        norwegian:
                            "Ingen delt utstyr ennå."
                    )
                )
                .font(.caption)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
                .padding(.vertical, 6)
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8)
                    ],
                    spacing: 8
                ) {
                    ForEach(
                        Array(items.prefix(4))
                    ) { item in
                    HStack(spacing: 7) {
                        Image(
                            systemName:
                                item.category
                                    .systemImage
                        )
                        .font(
                            .system(
                                size: 15,
                                weight:
                                    .semibold
                            )
                        )
                        .foregroundStyle(
                            ATHLTHTheme
                                .accentDeep
                        )
                        .frame(
                            width: 34,
                            height: 34
                        )
                        .background(
                            ATHLTHTheme
                                .accentSoft,
                            in:
                                RoundedRectangle(
                                    cornerRadius:
                                        10,
                                    style:
                                        .continuous
                                )
                        )

                        VStack(
                            alignment: .leading,
                            spacing: 1
                        ) {
                            Text(item.name)
                                .font(
                                    .system(
                                        size: 11,
                                        weight:
                                            .semibold
                                    )
                                )
                                .lineLimit(1)
                                .minimumScaleFactor(
                                    0.66
                                )

                            Text(
                                item.category
                                    .shortTitle
                            )
                            .font(
                                .system(
                                    size: 8
                                )
                            )
                            .foregroundStyle(
                                ATHLTHTheme
                                    .mutedText
                            )
                            .lineLimit(1)
                        }

                        Spacer(
                            minLength: 0
                        )
                    }
                    .padding(8)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: 58
                    )
                    .background(
                        Color.black
                            .opacity(0.022),
                        in:
                            RoundedRectangle(
                                cornerRadius: 15,
                                style:
                                    .continuous
                            )
                    )
                    }
                }
            }
        }
        .padding(13)
        .background(
            Color.white.opacity(0.91),
            in: RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.88),
                lineWidth: 0.9
            )
        }
        .shadow(
            color:
                Color.black.opacity(0.035),
            radius: 14,
            y: 6
        )
    }

    private func remotePetsCard(_ pets: [SocialSharedPet]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "pawprint.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(ATHLTHLocalization.choose(
                    english: "Training companions", norwegian: "Turkamerater"
                ))
                .font(.system(size: 17, weight: .medium, design: .serif))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer()
            }
            HStack(spacing: 8) {
                ForEach(pets.prefix(3)) { pet in
                    HStack(spacing: 6) {
                        Image(systemName: pet.species == "horse"
                              ? "figure.equestrian.sports" : "pawprint.fill")
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        Text(pet.name)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(
                        ATHLTHPlanDesign.selectedSurface.opacity(0.5),
                        in: Capsule()
                    )
                }
            }
        }
        .padding(14)
        .athlthTrainPaper()
        .accessibilityIdentifier("athlth-friend-profile-pets")
    }

    private func remoteHighlightsCard(
        _ media: [WorkoutMediaRecord]
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 12
        ) {
            HStack {
                Label(
                    ATHLTHLocalization.choose(
                        english:
                            "Photos & highlights",
                        norwegian:
                            "Bilder og høydepunkter"
                    ),
                    systemImage:
                        "photo.on.rectangle.angled"
                )
                .font(
                    .title3.weight(.bold)
                )

                Spacer()
                Text("\(media.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }

            if media.isEmpty {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "No shared photos or highlights yet.",
                        norwegian:
                            "Ingen delte bilder eller høydepunkter ennå."
                    )
                )
                .font(.caption)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
                .padding(.vertical, 6)
            } else {
                HStack(spacing: 8) {
                    ForEach(
                        Array(media.prefix(4))
                    ) { item in
                    ATHLTHStorageImage(
                        url:
                            URL(
                                string:
                                    item.imageURL
                            ),
                        maxPixelSize: 420
                    ) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                        default:
                            Rectangle()
                                .fill(
                                    ATHLTHTheme
                                        .accentSoft
                                )
                                .overlay {
                                    Image(
                                        systemName:
                                            "photo"
                                    )
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .accentDeep
                                    )
                                }
                        }
                    }
                    .frame(
                        maxWidth: .infinity
                    )
                    .frame(height: 82)
                    .clipped()
                    .clipShape(
                        RoundedRectangle(
                            cornerRadius: 14,
                            style: .continuous
                        )
                    )
                    }
                }
            }
        }
        .padding(14)
        .background(
            Color.white.opacity(0.91),
            in: RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.88),
                lineWidth: 0.9
            )
        }
        .shadow(
            color:
                Color.black.opacity(0.035),
            radius: 14,
            y: 6
        )
    }

    private func workoutHistoryCard(_ items: [SocialFeedItem]) -> some View {
        let visible = Array(items.prefix(showAllSharedWorkouts ? 20 : 4))
        return VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 8) {
                Image(systemName: "figure.run.circle.fill")
                    .font(.title3)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ATHLTHLocalization.choose(
                        english: "Training feed", norwegian: "Treningsfeed"
                    ))
                    .font(.system(size: 18, weight: .medium, design: .serif))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(ATHLTHLocalization.choose(
                        english: "Workouts shared with you", 
                        norwegian: "Økter som er delt med deg"
                    ))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer(minLength: 4)
                if items.count > 4 {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showAllSharedWorkouts.toggle()
                        }
                    } label: {
                        Label(
                            showAllSharedWorkouts
                                ? ATHLTHLocalization.choose(
                                    english: "Show fewer", norwegian: "Vis færre"
                                  )
                                : ATHLTHLocalization.choose(
                                    english: "See all", norwegian: "Se alle"
                                  ),
                            systemImage: showAllSharedWorkouts
                                ? "chevron.up" : "chevron.down"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    }
                    .buttonStyle(.plain)
                }
            }
            if visible.isEmpty {
                HStack(spacing: 11) {
                    Image(systemName: "figure.run")
                        .font(.title3)
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 43, height: 43)
                        .background(
                            ATHLTHPlanDesign.selectedSurface.opacity(0.7),
                            in: RoundedRectangle(cornerRadius: 13)
                        )
                    Text(ATHLTHLocalization.choose(
                        english: "No workouts shared with you yet.",
                        norwegian: "Ingen treningsøkter er delt med deg ennå."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .padding(.vertical, 8)
            } else {
                LazyVStack(spacing: 1) {
                    ForEach(visible) { item in
                        remoteActivityRow(item)
                        if item.id != visible.last?.id {
                            Divider()
                                .overlay(ATHLTHPlanDesign.warmDivider)
                                .padding(.leading, 50)
                        }
                    }
                }
            }
        }
        .padding(15)
        .athlthTrainPaper()
        .accessibilityIdentifier("athlth-friend-profile-training-feed")
    }

    private func remoteActivityRow(
        _ item: SocialFeedItem
    ) -> some View {
        HStack(spacing: 11) {
            Image(
                systemName:
                    socialIcon(item)
            )
            .font(
                .system(
                    size: 16,
                    weight: .semibold
                )
            )
            .foregroundStyle(
                ATHLTHTheme.accentDeep
            )
            .frame(width: 40, height: 40)
            .background(
                ATHLTHTheme.accentSoft,
                in: RoundedRectangle(
                    cornerRadius: 12,
                    style: .continuous
                )
            )

            VStack(
                alignment: .leading,
                spacing: 2
            ) {
                Text(item.activity.title)
                    .font(
                        .subheadline
                            .weight(.semibold)
                    )
                    .foregroundStyle(
                        ATHLTHTheme.primaryText
                    )
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Text(
                        item.activity.createdAt,
                        style: .relative
                    )

                    if let subtitle =
                            item.activity.subtitle,
                       !subtitle.isEmpty {
                        Text("·")
                        Text(subtitle)
                            .lineLimit(1)
                    }
                }
                .font(.caption)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
            }

            Spacer()
        }
        .padding(.vertical, 9)
    }

    private func remoteGoalsCard(
        _ goals: [SocialProfileGoalRecord]
    ) -> some View {
        let sorted = goals.sorted {
            if $0.isPrimary != $1.isPrimary {
                return $0.isPrimary && !$1.isPrimary
            }
            return $0.progress > $1.progress
        }

        return ATHLTHCard {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Text("Goals")
                        .font(.headline)
                    Spacer()
                    Text("\(goals.count)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.green)
                }

                if let goal = sorted.first {
                    Text(goal.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .lineLimit(2)

                    Text(
                        ATHLTHLocalization.format(
                            english: "%d%% complete",
                            norwegian: "%d %% fullført",
                            Int((goal.progress * 100).rounded())
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    ProgressView(value: goal.progress)
                        .tint(.green)

                    if let deadline = goal.deadline {
                        Label(
                            deadline.formatted(date: .abbreviated, time: .omitted),
                            systemImage: "calendar"
                        )
                        .font(.caption2)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                }
            }
        }
    }

    private func performanceCard(
        _ performance:
            SocialPerformanceStats?,
        activities _: [SocialFeedItem]
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 12
        ) {
            HStack {
                Label(
                    ATHLTHLocalization.choose(
                        english:
                            "Performance & records",
                        norwegian:
                            "Prestasjoner og rekorder"
                    ),
                    systemImage:
                        "chart.bar.fill"
                )
                .font(
                    .title3.weight(.bold)
                )

                Spacer()
                Text(ATHLTHLocalization.choose(
                    english: "Selected results",
                    norwegian: "Utvalgte resultater"
                ))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8)
                ],
                spacing: 8
            ) {
                remoteRecordTile(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Fastest 1K",
                            norwegian: "Raskeste 1 km"
                        ),
                    value:
                        formatTime(
                            performance?
                                .fastest1KSeconds
                        ),
                    icon: "figure.run",
                    tint: ATHLTHPlanDesign.accentInk
                )

                remoteRecordTile(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Fastest 5K",
                            norwegian: "Raskeste 5 km"
                        ),
                    value:
                        formatTime(
                            performance?
                                .fastest5KSeconds
                        ),
                    icon: "5.circle.fill",
                    tint: ATHLTHPlanDesign.accentInk
                )

                remoteRecordTile(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Marathon",
                            norwegian: "Maraton"
                        ),
                    value:
                        formatTime(
                            performance?
                                .fastestMarathonSeconds
                        ),
                    icon:
                        "flag.checkered",
                    tint: ATHLTHPlanDesign.accentInk
                )

                remoteRecordTile(
                    title:
                        ATHLTHLocalization.choose(
                            english:
                                "Longest run",
                            norwegian:
                                "Lengste løpetur"
                        ),
                    value:
                        formatDistance(
                            performance?
                                .longestRunMeters
                        ),
                    icon:
                        "point.topleft.down.to.point.bottomright.curvepath",
                    tint: ATHLTHPlanDesign.accentInk
                )
            }
        }
        .padding(14)
        .background(
            Color.white.opacity(0.91),
            in: RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.88),
                lineWidth: 0.9
            )
        }
        .shadow(
            color:
                Color.black.opacity(0.035),
            radius: 14,
            y: 6
        )
    }

    private func remoteRecordTile(
        title: String,
        value: String,
        icon: String,
        tint: Color
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 5
        ) {
            Image(systemName: icon)
                .font(
                    .system(
                        size: 12,
                        weight: .semibold
                    )
                )
                .foregroundStyle(tint)
                .frame(
                    width: 29,
                    height: 29
                )
                .background(
                    tint.opacity(0.10),
                    in: RoundedRectangle(
                        cornerRadius: 9,
                        style: .continuous
                    )
                )

            Text(title)
                .font(
                    .system(
                        size: 10.5,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme
                        .primaryText
                )
                .lineLimit(2)
                .minimumScaleFactor(0.66)

            Text(value)
                .font(
                    .system(
                        size: 17,
                        weight: .semibold,
                        design: .rounded
                    )
                )
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.56)
        }
        .padding(8)
        .frame(
            maxWidth: .infinity,
            minHeight: 94,
            alignment: .topLeading
        )
        .background(
            Color.black.opacity(0.022),
            in: RoundedRectangle(
                cornerRadius: 16,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 16,
                style: .continuous
            )
            .stroke(
                tint.opacity(0.09),
                lineWidth: 0.7
            )
        }
    }

    private func trophyCard(
        _ items:
            [SocialTrophyShowcaseItem]
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 12
        ) {
            HStack(spacing: 9) {
                Image(
                    systemName:
                        "trophy.fill"
                )
                .font(
                    .system(
                        size: 16,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme.accentDeep
                )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Trophy cabinet",
                        norwegian:
                            "Troféskap"
                    )
                )
                .font(
                    .title3.weight(.bold)
                )

                Spacer()
                Text("\(items.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }

            HStack(
                alignment: .top,
                spacing: 8
            ) {
                ForEach(
                    0..<4,
                    id: \.self
                ) { index in
                    if items.indices
                        .contains(index) {
                        let item =
                            items[index]

                        VStack(spacing: 3) {
                            ZStack {
                                ATHLTHTrophyPlateShape()
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                .black,
                                                ATHLTHTheme
                                                    .accent
                                                    .opacity(
                                                        0.62
                                                    )
                                            ],
                                            startPoint:
                                                .topLeading,
                                            endPoint:
                                                .bottomTrailing
                                        )
                                    )

                                ATHLTHMarkShape()
                                    .fill(.white)
                                    .frame(
                                        width: 10,
                                        height: 8
                                    )
                            }
                            .frame(
                                width: 28,
                                height: 32
                            )

                            Text(item.title)
                                .font(
                                    .system(
                                        size: 8.0,
                                        weight: .bold
                                    )
                                )
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .primaryText
                                )
                                .lineLimit(1)
                                .minimumScaleFactor(
                                    0.58
                                )
                        }
                        .frame(
                            maxWidth:
                                .infinity
                        )
                    } else {
                        VStack(spacing: 5) {
                            ATHLTHTrophyPlateShape()
                                .fill(
                                    Color.black
                                        .opacity(
                                            0.025
                                        )
                                )
                                .frame(
                                    width: 28,
                                    height: 32
                                )
                                .overlay {
                                    ATHLTHTrophyPlateShape()
                                        .stroke(
                                            ATHLTHTheme
                                                .border
                                                .opacity(
                                                    0.45
                                                ),
                                            style:
                                                StrokeStyle(
                                                    lineWidth:
                                                        0.8,
                                                    dash:
                                                        [
                                                            3,
                                                            3
                                                        ]
                                                )
                                        )
                                }

                            Text("—")
                                .font(
                                    .system(
                                        size: 8.5,
                                        weight:
                                            .semibold
                                    )
                                )
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .mutedText
                                )
                        }
                        .frame(
                            maxWidth:
                                .infinity
                        )
                    }
                }
            }
        }
        .padding(14)
        .background(
            Color.white.opacity(0.91),
            in: RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
            .stroke(
                Color.white.opacity(0.88),
                lineWidth: 0.9
            )
        }
        .shadow(
            color:
                Color.black.opacity(0.035),
            radius: 14,
            y: 6
        )
    }

    private func load(force: Bool = false) async {
        loading = true
        async let profileTask = social.loadFriendProfile(
            userID,
            forceRefresh: force
        )
        async let followTask = social.loadFollowOverview(for: userID)

        profile = await profileTask
        followOverview = await followTask
        loading = false
    }

    private func formatTime(_ seconds: Double?) -> String {
        guard let seconds, seconds > 0 else { return "—" }
        let total = Int(seconds.rounded())
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let remainder = total % 60

        if hours > 0 {
            return String(
                format: "%d:%02d:%02d",
                hours,
                minutes,
                remainder
            )
        }

        return String(
            format: "%d:%02d",
            minutes,
            remainder
        )
    }

    private func formatDistance(_ meters: Double?) -> String {
        guard let meters, meters > 0 else { return "—" }
        return String(format: "%.1f km", meters / 1_000)
    }

    private func socialIcon(
        _ item: SocialFeedItem
    ) -> String {
        if item.activity.kind == "workout" {
            switch item.activity.metadata?["kind"] {
            case "strength":
                return "dumbbell.fill"
            case "walking", "walk":
                return "figure.walk"
            case "cycling":
                return "bicycle"
            case "running", "run":
                return "figure.run"
            default:
                return "figure.run"
            }
        }

        switch item.activity.kind {
        case "trophy":
            return "trophy.fill"
        case "goal":
            return "target"
        case "challenge":
            return "person.2.fill"
        default:
            return "sparkles"
        }
    }

    private func socialIcon(_ kind: String) -> String {
        switch kind {
        case "workout": return "figure.run"
        case "trophy": return "trophy.fill"
        case "goal": return "target"
        case "challenge": return "person.2.fill"
        default: return "sparkles"
        }
    }
}

struct ProfileConnectionsView: View {
    let title: String
    let profiles: [SocialProfileCard]
    let totalCount: Int

    var body: some View {
        List {
            if profiles.isEmpty {
                ContentUnavailableView(
                    totalCount > 0
                        ? "Profiles unavailable"
                        : "No \(title.lowercased()) yet",
                    systemImage: "person.2",
                    description: Text(
                        totalCount > profiles.count
                            ? "Some profiles are not currently visible to you."
                            : "This list is empty."
                    )
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(profiles) { profile in
                    NavigationLink {
                        FriendProfileView(userID: profile.userID)
                    } label: {
                        HStack(spacing: 12) {
                            SocialAvatar(profile: profile, size: 44)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(profile.resolvedName)
                                    .font(.subheadline.weight(.semibold))

                                Text(profile.usernameLabel)
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHTheme.mutedText)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct BlockedUsersView: View {
    @EnvironmentObject private var social: SocialStore

    var body: some View {
        List {
            if social.blockedUsers.isEmpty {
                ContentUnavailableView(
                    "No blocked users",
                    systemImage: "person.crop.circle.badge.checkmark"
                )
            } else {
                ForEach(social.blockedUsers) { blocked in
                    HStack(spacing: 12) {
                        SocialAvatar(profile: blocked.profile, size: 42)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(blocked.profile.resolvedName)
                            Text(blocked.profile.usernameLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button("Unblock") {
                            Task { await social.unblock(blocked.id) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
        .navigationTitle("Blocked Users")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await social.refresh()
        }
    }
}

struct ReportUserView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var social: SocialStore

    let profile: SocialProfileCard

    @State private var reason = "harassment"
    @State private var details = ""
    @State private var submitting = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SocialProfileRow(profile: profile) {
                        EmptyView()
                    }
                }

                Section("Reason") {
                    Picker("Reason", selection: $reason) {
                        Text("Spam").tag("spam")
                        Text("Harassment").tag("harassment")
                        Text("Impersonation").tag("impersonation")
                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "Inappropriate profile image/header",
                                norwegian:
                                    "Upassende profilbilde/header"
                            )
                        )
                        .tag(
                            "profile_image"
                        )
                        Text("Unsafe content").tag("unsafe_content")
                        Text("Other").tag("other")
                    }

                    TextField(
                        "Additional details (optional)",
                        text: $details,
                        axis: .vertical
                    )
                    .lineLimit(3...7)
                }

                Section {
                    Button("Submit Report") {
                        Task {
                            submitting = true
                            let success = await social.report(
                                profile.userID,
                                reason: reason,
                                details: details
                            )
                            submitting = false
                            if success { dismiss() }
                        }
                    }
                    .disabled(submitting)
                }
            }
            .navigationTitle("Report User")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

enum ATHLTHAvatarPixelPolicy {
    // Shared size buckets avoid separate downloads/decodes for e.g. 56,
    // 58 and 60 point avatars while preserving device-scale resolution.
    static func pixels(points: CGFloat, scale: CGFloat) -> Int {
        let requested = max(160, Int(ceil(points * scale)))
        return ((requested + 31) / 32) * 32
    }
}

struct SocialAvatar: View {
    @Environment(\.displayScale) private var displayScale
    let profile: SocialProfileCard
    let size: CGFloat

    var body: some View {
        Group {
            if let avatarURL = profile.avatarURL,
               let url = URL(string: avatarURL) {
                ATHLTHStorageImage(
                    url: url,
                    maxPixelSize: ATHLTHAvatarPixelPolicy.pixels(points: size, scale: displayScale)
                ) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var fallback: some View {
        Circle()
            .fill(ATHLTHTheme.accent.opacity(0.12))
            .overlay {
                Text(profile.resolvedName.prefix(1).uppercased())
                    .font(.system(size: size * 0.34, weight: .bold))
                    .foregroundStyle(ATHLTHTheme.accent)
            }
    }
}

private struct SocialProfileRow<Accessory: View>: View {
    let profile: SocialProfileCard
    let accessory: Accessory

    init(
        profile: SocialProfileCard,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.profile = profile
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: 12) {
            SocialAvatar(profile: profile, size: 48)

            VStack(alignment: .leading, spacing: 2) {
                Text(profile.resolvedName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                if !profile.usernameLabel.isEmpty {
                    Text(profile.usernameLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            accessory
        }
        .padding(12)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 17)
        )
    }
}

private extension View {
    func socialCard() -> some View {
        self
            .background(
                Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 22, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.primary.opacity(0.05), lineWidth: 1)
            }
    }
}


struct WorkoutInviteLaunchSheet: View {
    @Environment(\.dismiss) private var dismiss

    @EnvironmentObject private var session:
        AppSessionStore
    @EnvironmentObject private var settings:
        AppSettingsStore
    @EnvironmentObject private var social:
        SocialStore
    @EnvironmentObject private var strengthWorkout:
        StrengthWorkoutStore
    @EnvironmentObject private var watchConnection:
        AppleWatchConnectionStore
    @EnvironmentObject private var spotify:
        SpotifyPlaybackStore
    @EnvironmentObject private var gear:
        ProfileGearStore
    @EnvironmentObject private var phoneWorkout:
        IPhoneWorkoutStore
    @EnvironmentObject private var ghostRace:
        GhostRaceStore

    let invite: SocialWorkoutInviteDisplay

    @State private var captureDevice:
        WorkoutCaptureDevice

    init(invite: SocialWorkoutInviteDisplay) {
        self.invite = invite
        _captureDevice = State(
            initialValue:
                invite.participant.captureDevice ==
                    "apple_watch"
                    ? .appleWatch
                    : .iPhone
        )
    }
    @State private var isStarting = false
    @State private var launchError: String?
    @State private var showingStrengthWorkout = false
    @State private var isChangingArrival = false
    @StateObject private var sharedDraft = TrainTogetherLiveDraftStore()
    @StateObject private var arrivalLocator = ATHLTHMeetingLocationRequest()
    @State private var confirmingIndependentStart = false
    @State private var roomDestination: ATHLTHReadyRoomDestination?
    @State private var isUndoingReady = false
    @State private var readyWaitTask: Task<Void, Never>?

    private var ownParticipant: SocialWorkoutParticipantRecord? {
        social.workoutParticipants.first {
            $0.sessionID == invite.session.id &&
            $0.userID == social.currentUserID
        } ?? invite.participant
    }

    private var resolvedSession: SocialWorkoutSessionRecord {
        social.workoutSessions.first {
            $0.id == invite.session.id
        } ?? invite.session
    }

    private var isReady: Bool {
        ownParticipant?.isReady == true
    }

    private var canUndoReady: Bool {
        isReady &&
        resolvedSession.status == .active &&
        resolvedSession.resolvedWorkoutPhase == .planned &&
        resolvedSession.coordinatedStartAt == nil &&
        resolvedSession.invitePayload?.startIndependently != true &&
        ownParticipant?.workoutStartedAt == nil
    }

    private var appleWatchSelectable: Bool {
        ATHLTHDeviceRole.isIPad ||
            watchConnection.isReady
    }

    private var payload:
        SocialWorkoutInvitePayload? {
        resolvedSession.invitePayload
    }

    private var independentStartEnabled: Bool {
        let currentPayload = social.workoutSessions.first {
            $0.id == invite.session.id
        }?.invitePayload ?? payload
        return currentPayload?.startIndependently == true
    }

    private var copiedWorkout:
        PlannedSession? {
        guard let payload else {
            return nil
        }

        var copy = payload.recipientCopy()
        copy.sharedSourceOwnerID =
            invite.session.creatorID
        copy.sharedSourceSessionID =
            payload.workout.id
        return copy
    }

    @ViewBuilder private func guestReadinessControls(_ copiedWorkout: PlannedSession) -> some View {
        lobbyStatusCard

        if isReady {
            HStack(spacing: 10) {
                Label(
                    ATHLTHLocalization.choose(
                        english: "You are ready",
                        norwegian: "Du er klar"
                    ),
                    systemImage: "checkmark.circle.fill"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTrainTogetherDesign.accent)

                Spacer(minLength: 0)

                if canUndoReady {
                    Button {
                        undoReady()
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Undo Ready",
                                norwegian: "Angre klar"
                            ),
                            systemImage: "arrow.uturn.backward"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 38)
                        .background(
                            ATHLTHTrainTogetherDesign.accentSoft,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isUndoingReady)
                }
            }
            .padding(.vertical, 8)
            if !isStarting, !independentStartEnabled, ownParticipant?.workoutStartedAt == nil,
               resolvedSession.status == .active {
                Button {
                    readyAndWait(copiedWorkout, alreadyReady: true)
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Resume waiting for start", norwegian: "Fortsett å vente på start"),
                          systemImage: "play.circle")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent).tint(ATHLTHTrainTogetherDesign.accent)
                .disabled(isUndoingReady)
            }
        } else {
            Button {
                readyAndWait(copiedWorkout)
            } label: {
                HStack(spacing: 9) {
                    if isStarting {
                        ProgressView().tint(.white)
                    } else {
                        Image(
                            systemName: captureDevice == .appleWatch
                                ? "applewatch" : "iphone"
                        )
                    }
                    Text(startButtonTitle)
                        .font(.headline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(ATHLTHTrainTogetherDesign.accent)
            .disabled(
                isStarting || isUndoingReady ||
                (captureDevice == .appleWatch && !appleWatchSelectable)
            )
        }

        if independentStartEnabled {
            Button {
                confirmingIndependentStart = true
            } label: {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Start my recording",
                        norwegian: "Start mitt treningsopptak"
                    ),
                    systemImage: "figure.run"
                )
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(ATHLTHTrainTogetherDesign.accent)
            .controlSize(.large)
            .disabled(
                isUndoingReady ||
                (captureDevice == .appleWatch &&
                 !appleWatchSelectable)
            )
        }
    }

    private var embeddedGuestControls: some View {
        ATHLTHTrainTogetherSurface {
            if let copiedWorkout {
                devicePicker
                guestReadinessControls(copiedWorkout)
            }
            if let launchError {
                Text(launchError).font(.caption).foregroundStyle(.red)
            }
        }
    }

    var body: some View {
        Group {
            if let source = payload?.workout.id, let draft = sharedDraft.draft,
               draft.sourceWorkoutID == source, draft.partnerID == social.currentUserID,
               ownParticipant?.state == .accepted, draft.cancelledAt == nil,
               !sharedDraft.isWithdrawn(source) {
                NavigationStack {
                    TrainTogetherLiveDraftRoomView(sourceWorkoutID: source, showsClose: true,
                        openedFromReady: true, readinessContent: AnyView(embeddedGuestControls),
                        readinessClose: {
                            if canUndoReady { undoReady() }
                            else if !isStarting { dismiss() }
                        },
                        readinessCloseDisabled: isUndoingReady || (isStarting && !canUndoReady))
                }
            } else if let source = payload?.workout.id,
                      sharedDraft.isWithdrawn(source) || sharedDraft.confirmedMissingSourceID != source {
                ATHLTHReadyRoomLookupView(withdrawn: sharedDraft.isWithdrawn(source),
                    onRetry: { Task { await sharedDraft.refresh(source) } },
                    onClose: {
                        if canUndoReady { undoReady() }
                        else if !isStarting { dismiss() }
                    })
            } else {
                legacyReadyLobby
            }
        }
        .task(id: payload?.workout.id) {
            if let source = payload?.workout.id { await sharedDraft.watch(source) }
        }
        .sheet(item: $roomDestination) { destination in
            ATHLTHReadyRoomPresentation(sessionID: invite.session.id,
                sourceID: payload?.workout.id, draftStore: sharedDraft, destination: destination)
                .presentationDetents([.large]).presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Start your recording in the shared workout?", norwegian: "Starte ditt opptak i fellesøkten?"
            ),
            isPresented: $confirmingIndependentStart,
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Start recording", norwegian: "Start opptak"
            )) {
                guard ownParticipant?.workoutStartedAt == nil,
                      ownParticipant?.workoutFinishedAt == nil, ownParticipant?.launchFailedAt == nil,
                      resolvedSession.status == .active else { return }
                social.requestParticipantIndependentStart(sessionID: invite.session.id)
                if !isStarting, let copiedWorkout {
                    readyAndWait(copiedWorkout)
                }
            }
            Button(ATHLTHLocalization.choose(
                english: "Wait for everyone", norwegian: "Vent på alle"
            ), role: .cancel) {}
        }
        .interactiveDismissDisabled(
            isStarting || isUndoingReady
        )
        .fullScreenCover(
            isPresented:
                $showingStrengthWorkout
        ) {
            ActiveStrengthWorkoutView()
                .environmentObject(
                    strengthWorkout
                )
                .environmentObject(
                    session
                )
        }
    }

    private var legacyReadyLobby: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    introCard

                    if let copiedWorkout {
                        workoutSummary(
                            copiedWorkout
                        )
                        devicePicker
                        Label(ATHLTHLocalization.choose(
                            english: "Recorded duration, distance and exercise count are shared only with accepted workout participants.",
                            norwegian: "Registrert tid, distanse og antall øvelser deles kun med godkjente deltakere."),
                            systemImage: "lock.shield").font(.caption).foregroundStyle(.secondary)

                        if let draft = sharedDraft.draft, draft.isPhysical, draft.cancelledAt == nil,
                           ownParticipant?.state == .accepted, ownParticipant?.workoutStartedAt == nil,
                           let meeting = payload?.workout.meetingPoint,
                           draft.workout?.meetingPoint == meeting,
                           ATHLTHMeetingCheckInPolicy.validPoint(meeting),
                           let user = social.currentUserID, user == draft.partnerID,
                           resolvedSession.status == .active {
                            ATHLTHSharedWorkoutCheckInCard(sourceID: draft.sourceWorkoutID,
                                revision: draft.meetingCheckInRevision, meeting: meeting, userID: user,
                                participants: social.workoutParticipants.filter {
                                    $0.sessionID == invite.session.id && $0.state != .declined
                                }.map { ($0.userID, $0.displayNameSnapshot) })
                                .id("\(draft.sourceWorkoutID.uuidString)-\(draft.meetingCheckInRevision)")
                        }

                        guestReadinessControls(copiedWorkout)
                    } else {
                        ContentUnavailableView(
                            ATHLTHLocalization.choose(
                                english:
                                    "Workout copy unavailable",
                                norwegian:
                                    "Øktkopien er ikke tilgjengelig"
                            ),
                            systemImage:
                                "exclamationmark.triangle",
                            description:
                                Text(
                                    ATHLTHLocalization.choose(
                                        english:
                                            "Ask the sender to send a new Train Together invitation.",
                                        norwegian:
                                            "Be avsenderen sende en ny Tren sammen-invitasjon."
                                    )
                                )
                        )
                        .padding(.vertical, 28)
                    }

                    if let launchError {
                        Text(launchError)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(
                                .center
                            )
                    }
                }
                .padding(16)
            }
            .background(ATHLTHTrainTogetherDesign.canvas.ignoresSafeArea())
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english: "Train Together",
                    norwegian: "Tren sammen"
                )
            )
            .navigationBarTitleDisplayMode(
                .inline
            )
            .toolbar {
                ToolbarItem(
                    placement:
                        .cancellationAction
                ) {
                    Button {
                        if canUndoReady {
                            undoReady()
                        } else if !isStarting {
                            dismiss()
                        }
                    } label: {
                        Text(canUndoReady
                            ? ATHLTHLocalization.choose(english: "Undo Ready", norwegian: "Angre klar")
                            : ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk"))
                    }
                    // Closing a view is not declining an accepted invitation.
                    // During countdown keep the waiter alive until launch resolves.
                    .disabled(isUndoingReady || (isStarting && !canUndoReady))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(ATHLTHReadyRoomDestination.allCases) { destination in
                            Button { roomDestination = destination } label: {
                                Label(destination.title, systemImage: destination.icon)
                            }
                        }
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Shared room", norwegian: "Felleslobby"), systemImage: "rectangle.grid.1x2")
                            .labelStyle(.iconOnly)
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Open shared room", norwegian: "Åpne felleslobby"))
                    .disabled(isStarting || isUndoingReady || ownParticipant?.state != .accepted)
                }
            }
        }
    }

    private var introCard: some View {
        ATHLTHTrainTogetherSurface {
            HStack(spacing: 12) {
                if let creator =
                        invite.creator {
                    SocialAvatar(
                        profile: creator,
                        size: 48
                    )
                } else {
                    Image(
                        systemName:
                            "person.2.fill"
                    )
                    .font(.title3)
                    .foregroundStyle(
                        ATHLTHTrainTogetherDesign.accent
                    )
                    .frame(
                        width: 48,
                        height: 48
                    )
                    .background(
                        ATHLTHTrainTogetherDesign.accentSoft,
                        in: Circle()
                    )
                }

                VStack(
                    alignment: .leading,
                    spacing: 3
                ) {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Invitation accepted",
                            norwegian:
                                "Invitasjonen er godtatt"
                        )
                    )
                    .font(
                        .subheadline
                            .weight(.semibold)
                    )

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "You get your own copy of the sender's workout.",
                            norwegian:
                                "Du får din egen kopi av økten til avsenderen."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()
            }
        }
    }

    private func workoutSummary(
        _ workout: PlannedSession
    ) -> some View {
        ATHLTHTrainTogetherSurface {
            VStack(
                alignment: .leading,
                spacing: 10
            ) {
                HStack {
                    Label(
                        workout.title,
                        systemImage:
                            workout.kind
                                .systemImage
                    )
                    .font(
                        .headline.weight(
                            .semibold
                        )
                    )

                    Spacer()
                }

                if workout.kind ==
                    .strength {
                    Text(
                        ATHLTHLocalization.format(
                            english:
                                "%d exercises copied",
                            norwegian:
                                "%d øvelser kopiert",
                            workout.exercises.count
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                } else if let route =
                            payload?.route {
                    Text(
                        String(
                            format:
                                "%.1f km · %@",
                            route
                                .distanceKilometers,
                            ATHLTHLocalization.choose(
                                english:
                                    "route copied",
                                norwegian:
                                    "rute kopiert"
                            )
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                } else if let running =
                            workout
                                .resolvedRunningWorkouts
                                .first {
                    Text(running.title)
                        .font(.caption)
                        .foregroundStyle(
                            .secondary
                        )
                }

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Device, gear and music stay personal to you.",
                        norwegian:
                            "Enhet, utstyr og musikk velger du selv."
                    )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var devicePicker: some View {
        ATHLTHTrainTogetherSurface {
            VStack(
                alignment: .leading,
                spacing: 10
            ) {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Where do you want to train?",
                        norwegian:
                            "Hvor vil du trene?"
                    )
                )
                .font(
                    .subheadline
                        .weight(.semibold)
                )

                HStack(spacing: 10) {
                    deviceButton(
                        device: .iPhone,
                        title: "iPhone",
                        icon: "iphone",
                        enabled: true
                    )

                    deviceButton(
                        device: .appleWatch,
                        title: "Apple Watch",
                        icon: "applewatch",
                        enabled:
                            appleWatchSelectable
                    )
                }

                if ATHLTHDeviceRole.isIPad {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "iPad sends your choice to iPhone. Apple Watch starts through the paired iPhone.",
                            norwegian:
                                "iPad sender valget ditt til iPhone. Apple Watch startes via den parede iPhonen."
                        )
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                } else if !watchConnection.isReady {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Apple Watch is unavailable right now. You can still start the copied workout on iPhone.",
                            norwegian:
                                "Apple Watch er ikke tilgjengelig akkurat nå. Du kan fortsatt starte øktkopien på iPhone."
                        )
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func deviceButton(
        device: WorkoutCaptureDevice,
        title: String,
        icon: String,
        enabled: Bool
    ) -> some View {
        Button {
            guard enabled else { return }
            captureDevice = device
        } label: {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.title3)

                Text(title)
                    .font(
                        .caption
                            .weight(.semibold)
                    )
            }
            .foregroundStyle(
                captureDevice == device
                    ? Color.white
                    : ATHLTHTheme
                        .primaryText
            )
            .frame(
                maxWidth: .infinity,
                minHeight: 72
            )
            .background(
                captureDevice == device
                    ? ATHLTHTrainTogetherDesign.accent
                    : ATHLTHTrainTogetherDesign.accentSoft.opacity(0.50),
                in: RoundedRectangle(cornerRadius: 17, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(ATHLTHTrainTogetherDesign.outline, lineWidth: 0.8)
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }

    private var startButtonTitle:
        String {
        if isStarting {
            return ATHLTHLocalization.choose(
                english: "Waiting for shared start…",
                norwegian: "Venter på felles start…"
            )
        }

        if ATHLTHDeviceRole.isIPad &&
            captureDevice == .appleWatch {
            return ATHLTHLocalization.choose(
                english:
                    "Ready · Watch via iPhone",
                norwegian:
                    "Klar · Watch via iPhone"
            )
        }

        return ATHLTHLocalization.choose(
            english:
                captureDevice == .appleWatch
                    ? "Ready on Apple Watch"
                    : "Ready on iPhone",
            norwegian:
                captureDevice == .appleWatch
                    ? "Klar på Apple Watch"
                    : "Klar på iPhone"
        )
    }

    private var ownArrival: SocialWorkoutArrivalStatus? {
        social.workoutParticipants.first(where: {
            $0.sessionID == invite.session.id && $0.userID == social.currentUserID
        })?.arrivalStatus
    }

    private var arrivalControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ATHLTHLocalization.choose(
                english: "Before meeting up", norwegian: "Før dere møtes"
            ))
            .font(.caption.weight(.semibold))
            .foregroundStyle(ATHLTHTrainTogetherDesign.secondary)

            HStack(spacing: 8) {
                ForEach(SocialWorkoutArrivalStatus.allCases, id: \.self) { status in
                    let selected = ownArrival == status
                    Button {
                        guard !isChangingArrival else { return }
                        isChangingArrival = true
                        Task {
                            let next: SocialWorkoutArrivalStatus? =
                                selected ? nil : status
                            if next == .here, let meeting = payload?.workout.meetingPoint {
                                do {
                                    let position = try await arrivalLocator.locate()
                                    let outcome = ATHLTHMeetingCheckInPolicy.evaluate(position, meeting: meeting)
                                    guard outcome == .confirmed else {
                                        launchError = ATHLTHMeetingCheckInPolicy.message(outcome)
                                        isChangingArrival = false
                                        return
                                    }
                                } catch {
                                    launchError = error.localizedDescription
                                    isChangingArrival = false
                                    return
                                }
                            }
                            let saved = await social.setCurrentWorkoutArrival(
                                sessionID: invite.session.id, status: next
                            )
                            if !saved {
                                launchError = social.errorMessage ??
                                    ATHLTHLocalization.choose(
                                        english: "Could not update arrival.",
                                        norwegian: "Kunne ikke oppdatere ankomst."
                                    )
                            }
                            isChangingArrival = false
                        }
                    } label: {
                        Label(status == .here && payload?.workout.meetingPoint != nil
                              ? ATHLTHLocalization.choose(english: "Check in", norwegian: "Sjekk inn")
                              : status.label, systemImage: status.symbol)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(selected
                                ? ATHLTHTrainTogetherDesign.accent
                                : ATHLTHTrainTogetherDesign.secondary)
                            .frame(maxWidth: .infinity, minHeight: 37)
                            .background(
                                selected
                                    ? ATHLTHTrainTogetherDesign.accentSoft
                                    : ATHLTHTrainTogetherDesign.surface,
                                in: Capsule()
                            )
                            .overlay {
                                Capsule().stroke(ATHLTHTrainTogetherDesign.outline,
                                                 lineWidth: 0.8)
                            }
                    }
                    .buttonStyle(.plain)
                    .disabled(isChangingArrival || isStarting)
                }
            }
            Text(ATHLTHLocalization.choose(
                english: "Only your arrival label is shared; never your location.",
                norwegian: "Kun ankomststatusen deles – aldri posisjonen din."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    private var lobbyStatusCard: some View {
        ATHLTHTrainTogetherSurface {
            VStack(alignment: .leading, spacing: 10) {
                Text(
                    ATHLTHLocalization.choose(
                        english: "Shared start",
                        norwegian: "Felles start"
                    )
                )
                .font(.subheadline.weight(.semibold))

                if ownParticipant?.state == .accepted {
                    Button {
                        roomDestination = .chat
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Workout chat", norwegian: "Øktchat"
                            ),
                            systemImage: "bubble.left"
                        )
                        .font(.caption.weight(.medium))
                    }
                    .tint(ATHLTHTrainTogetherDesign.accent)
                }

                if payload?.resolvedParticipationMode == .physical,
                   ownParticipant?.state == .accepted, sharedDraft.draft == nil {
                    arrivalControls
                }

                if let scheduled = payload?.workout.scheduledStart {
                    Label(
                        scheduled.formatted(date: .abbreviated, time: .shortened),
                        systemImage: "calendar"
                    )
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                }

                let participants =
                    social.workoutParticipants
                        .filter {
                            $0.sessionID ==
                                invite.session.id
                        }

                ForEach(participants) { participant in
                    HStack(spacing: 9) {
                        Circle()
                            .fill(
                                participant.launchFailedAt != nil
                                    ? Color.red
                                    : participant.workoutStartedAt != nil
                                        ? ATHLTHTrainTogetherDesign.accent
                                        : participant.readyAt != nil
                                            ? ATHLTHTrainTogetherDesign.accent
                                            : ATHLTHTrainTogetherDesign.accent.opacity(0.60)
                            )
                            .frame(width: 8, height: 8)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(participant.displayNameSnapshot)
                                .font(.caption.weight(.semibold))
                            if let arrival = participant.arrivalStatus,
                               sharedDraft.draft == nil, participant.workoutFinishedAt == nil {
                                Label(arrival.label, systemImage: arrival.symbol)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                            }
                        }

                        Spacer()

                        Text(
                            participant.workoutFinishedAt != nil
                                ? ATHLTHLocalization.choose(
                                    english: "Finished", norwegian: "Ferdig"
                                )
                                : participant.launchFailedAt != nil
                                ? ATHLTHLocalization.choose(
                                    english: "Couldn’t start",
                                    norwegian: "Kunne ikke starte"
                                )
                                : participant.workoutStartedAt != nil
                                    ? ATHLTHLocalization.choose(
                                        english: "Training",
                                        norwegian: "Trener"
                                    )
                                    : participant.readyAt != nil
                                        ? ATHLTHLocalization.choose(
                                            english: "Ready",
                                            norwegian: "Klar"
                                        )
                                        : participant.state == .accepted
                                            ? ATHLTHLocalization.choose(
                                                english: "Accepted",
                                                norwegian: "Godtatt"
                                            )
                                            : ATHLTHLocalization.choose(
                                                english: "Invited",
                                                norwegian: "Invitert"
                                            )
                        )
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                }

                if !independentStartEnabled, let startAt =
                        social.workoutSessions
                            .first(
                                where: {
                                    $0.id ==
                                        invite.session.id
                                }
                            )?
                            .coordinatedStartAt {
                    TimelineView(
                        .periodic(
                            from: .now,
                            by: 0.2
                        )
                    ) { context in
                        let remaining =
                            max(
                                startAt
                                    .timeIntervalSince(
                                        context.date
                                    ),
                                0
                            )
                        let count =
                            max(
                                Int(
                                    ceil(remaining)
                                ),
                                0
                            )

                        HStack {
                            Spacer()

                            Text(
                                count > 0
                                    ? "\(count)"
                                    : ATHLTHLocalization.choose(
                                        english: "GO",
                                        norwegian: "KJØR"
                                    )
                            )
                            .font(
                                .system(
                                    size: 42,
                                    weight: .black,
                                    design: .rounded
                                )
                            )
                            .foregroundStyle(
                                ATHLTHTrainTogetherDesign.accent
                            )

                            Spacer()
                        }
                        .padding(.vertical, 4)
                    }
                }

                Text(
                    independentStartEnabled
                        ? ATHLTHLocalization.choose(
                            english: "Start when you are ready. Your friends' live progress remains available.",
                            norwegian: "Start når du er klar. Du kan fortsatt følge vennenes fremdrift direkte."
                        )
                        : ATHLTHLocalization.choose(
                            english: "When the organizer starts the group, everyone gets the same 3–2–1 countdown.",
                            norwegian: "Når arrangøren starter gruppen, får alle samme 3–2–1-nedtelling."
                        )
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
        .task {
            try? await social.refreshWorkoutLobby(
                sessionID: invite.session.id
            )
        }
    }

    /// Keep the invitation accepted while returning to the waiting state.
    /// Do not cancel the local start waiter until the server confirms undo.
    private func undoReady() {
        guard canUndoReady, !isUndoingReady else { return }
        isUndoingReady = true
        launchError = nil

        Task { @MainActor in
            let undone = await social.unmarkCurrentUserReady(
                sessionID: invite.session.id
            )
            if undone {
                readyWaitTask?.cancel()
                readyWaitTask = nil
                isStarting = false
            } else {
                launchError = social.errorMessage ??
                    ATHLTHLocalization.choose(
                        english: "Could not undo Ready.",
                        norwegian: "Kunne ikke angre Klar."
                    )
            }
            isUndoingReady = false
        }
    }

    private func readyAndWait(_ workout: PlannedSession, alreadyReady: Bool = false) {
        guard !isStarting, !isUndoingReady, social.currentUserID == ownParticipant?.userID,
              ownParticipant?.state == .accepted, ownParticipant?.workoutStartedAt == nil,
              ownParticipant?.workoutFinishedAt == nil, ownParticipant?.launchFailedAt == nil,
              resolvedSession.status == .active,
              !(payload.map { sharedDraft.isWithdrawn($0.workout.id) } ?? false) else { return }

        isStarting = true
        launchError = nil
        readyWaitTask = Task { @MainActor in
            let didMarkReady: Bool
            if alreadyReady {
                didMarkReady = ownParticipant?.isReady == true && ownParticipant?.state == .accepted
            } else {
                didMarkReady = await social.markCurrentUserReady(
                    sessionID: invite.session.id, captureDevice: captureDevice)
            }
            guard didMarkReady else {
                if !Task.isCancelled {
                    launchError = social.errorMessage ??
                        ATHLTHLocalization.choose(
                            english: "Could not mark you as ready.",
                            norwegian: "Kunne ikke markere deg som klar."
                        )
                }
                isStarting = false
                readyWaitTask = nil
                return
            }

            guard !Task.isCancelled else {
                isStarting = false
                readyWaitTask = nil
                return
            }

            let started = await social.waitForCoordinatedWorkoutStart(
                sessionID: invite.session.id
            )

            // Undo cancels the waiting task. Never start a local workout from
            // an old, cancelled waiter even when a network response was late.
            guard !Task.isCancelled else {
                isStarting = false
                readyWaitTask = nil
                return
            }

            if !started {
                launchError = social.errorMessage ??
                    ATHLTHLocalization.choose(
                        english: "The shared workout was cancelled.",
                        norwegian: "Fellesøkten ble avbrutt."
                    )
                isStarting = false
                readyWaitTask = nil
                return
            }

            readyWaitTask = nil
            isStarting = false
            // Refresh copied recipe from the same server session after start authorization.
            start(copiedWorkout ?? workout)
        }
    }

    private func start(
        _ workout: PlannedSession
    ) {
        guard !isStarting else { return }

        isStarting = true
        launchError = nil

        Task { @MainActor in
            do {
                switch workout.kind {
                case .strength:
                    let trackingMode =
                        payload?
                            .strengthTrackingMode ??
                        (
                            workout.exercises
                                .isEmpty
                                ? .simple
                                : .advanced
                        )

                    var advanced =
                        payload?
                            .strengthAdvancedConfiguration ??
                        .standard
                    advanced.spotifyPlaylist = nil
                    advanced.spotifyAutoplay = false

                    let audioCoach =
                        workout
                            .audioCoachConfiguration ??
                        advanced
                            .audioCoach
                            .watchConfiguration

                    let didStart =
                        try await WorkoutLaunchCoordinator
                            .startStrength(
                            workout: workout,
                            captureDevice:
                                captureDevice,
                            trackingMode:
                                trackingMode,
                            selectedFriends: [],
                            audioCoach:
                                audioCoach,
                            advancedConfiguration:
                                advanced,
                            session: session,
                            settings: settings,
                            social: social,
                            strengthWorkout:
                                strengthWorkout,
                            watchConnection:
                                watchConnection,
                            spotify: spotify
                        )

                    guard didStart else {
                        if ATHLTHDeviceRole.isIPad {
                            _ = await social
                                .confirmCurrentJoinedWorkoutStarted()
                            dismiss()
                        }
                        isStarting = false
                        return
                    }

                    showingStrengthWorkout =
                        true

                case .running:
                    let runningWorkout =
                        workout
                            .resolvedRunningWorkouts
                            .first
                    let environment = RunEnvironment.forPlannedSession(workout)
                    let route = environment == .outdoor ? payload?.route : nil
                    let advanced = workout.resolvedWorkoutBlocks.isEmpty ? nil : workout
                    let mode: RunQuickStartMode = advanced != nil || runningWorkout != nil
                        ? .structured : route != nil ? .route : .free

                    try await WorkoutLaunchCoordinator
                        .startRunQuick(
                            configuration:
                                RunQuickStartConfiguration(
                                    mode: mode,
                                    route: route,
                                    workout:
                                        runningWorkout,
                                    captureDevice:
                                        captureDevice,
                                    environment: environment,
                                    treadmillInclinePercent: environment == .treadmill
                                        ? (workout.resolvedWorkoutBlocks.first(where: { $0.kind == .run })?.treadmillInclinePercent ?? 0)
                                        : nil,
                                    audioCoach:
                                        workout
                                            .audioCoachConfiguration ??
                                        .disabled,
                                    routeAlerts:
                                        payload?
                                            .routeAlerts ??
                                        settings
                                            .routeAlertConfiguration,
                                    ghostTargetDurationSeconds:
                                        nil,
                                    ghostUpdates:
                                        nil,
                                    autoPauseEnabled:
                                        workout
                                            .autoPauseEnabled ??
                                        settings
                                            .autoPauseOutdoorWorkouts,
                                    spotifyPlaylist: nil,
                                    spotifyAutoplay: false,
                                    friends: [],
                                    socialMode:
                                        payload?
                                            .resolvedParticipationMode ??
                                        .physical,
                                    gearIDs: [],
                                    customWorkoutTitle: workout.title,
                                    advancedWorkout: advanced
                                ),
                            session: session,
                            settings: settings,
                            gear: gear,
                            phoneWorkout:
                                phoneWorkout,
                            watchConnection:
                                watchConnection,
                            spotify: spotify,
                            ghostRace:
                                ghostRace
                        )
                    _ = await social
                        .confirmCurrentJoinedWorkoutStarted()
                    dismiss()

                case .walking:
                    try await WorkoutLaunchCoordinator
                        .startWalkQuick(
                            configuration:
                                WalkQuickStartConfiguration(
                                    captureDevice:
                                        captureDevice,
                                    audioCoach:
                                        workout
                                            .audioCoachConfiguration ??
                                        .disabled,
                                    autoPauseEnabled:
                                        workout
                                            .autoPauseEnabled ??
                                        settings
                                            .autoPauseOutdoorWorkouts,
                                    spotifyPlaylist: nil,
                                    spotifyAutoplay: false,
                                    friends: [],
                                    socialMode:
                                        payload?
                                            .resolvedParticipationMode ??
                                        .physical,
                                    gearIDs: [],
                                    route: RunEnvironment.forPlannedSession(workout) == .outdoor ? payload?.route : nil,
                                    advancedWorkout: workout
                                ),
                            settings: settings,
                            gear: gear,
                            phoneWorkout:
                                phoneWorkout,
                            watchConnection:
                                watchConnection,
                            spotify: spotify
                        )
                    _ = await social
                        .confirmCurrentJoinedWorkoutStarted()
                    dismiss()

                case .mobility,
                     .recovery,
                     .custom:
                    throw NSError(
                        domain:
                            "ATHLTH.TrainTogether",
                        code: 1,
                        userInfo: [
                            NSLocalizedDescriptionKey:
                                ATHLTHLocalization.choose(
                                    english:
                                        "This copied workout type cannot be launched yet.",
                                    norwegian:
                                        "Denne typen øktkopi kan ikke startes ennå."
                                )
                        ]
                    )
                }
            } catch {
                await social
                    .markCurrentJoinedWorkoutLaunchFailed()
                launchError =
                    error.localizedDescription
            }

            isStarting = false
        }
    }
}