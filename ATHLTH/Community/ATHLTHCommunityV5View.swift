import SwiftUI
@preconcurrency import CoreLocation

// MARK: - Fellesskap · native premium 2.0.6 rebuild
// Old Community list and shortcut screens are removed. Club, challenge,
// Arena and RSVP stores remain authoritative and are not deleted.
enum ATHLTHCommunityMainTab: String, CaseIterable, Identifiable {
    case overview
    var id: String { rawValue }

    var heroAssetName: String {
        switch self {
        case .overview: "CommunityHero"
        }
    }

    var title: String {
        switch self {
        case .overview:
            return ATHLTHLocalization.choose(english: "Overview", norwegian: "Oversikt")
        }
    }
}


// Interest chips organize real content only; no fictitious clubs or events.
enum CommunityInterest: String, CaseIterable, Identifiable {
    case all, running, strength, yoga, outdoors, social
    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return ATHLTHLocalization.choose(english: "All", norwegian: "Alle")
        case .running: return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case .strength: return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        case .yoga: return "Yoga"
        case .outdoors: return ATHLTHLocalization.choose(english: "Outdoors", norwegian: "Tur")
        case .social: return ATHLTHLocalization.choose(english: "Social", norwegian: "Sosialt")
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .running: "figure.run"
        case .strength: "dumbbell"
        case .yoga: "figure.mind.and.body"
        case .outdoors: "mountain.2"
        case .social: "person.3"
        }
    }

    // Search public descriptions rather than claiming unsupported categories.
    func matchesClub(_ club: CommunityGroupRecord) -> Bool {
        guard self != .all else { return true }
        let text = [club.name, club.summary].joined(separator: " ").lowercased()
        let terms: [String]
        switch self {
        case .all: return true
        case .running: terms = ["løp", "run", "jogg", "maraton"]
        case .strength: terms = ["styrke", "strength", "gym", "crossfit"]
        case .yoga: terms = ["yoga", "pilates"]
        case .outdoors: terms = ["tur", "fjell", "friluft", "hike", "walk", "outdoor"]
        case .social: terms = ["sosial", "social", "fellesskap", "community"]
        }
        return terms.contains { text.contains($0) }
    }

    func matchesPublicEvent(_ event: CommunityEventRecord) -> Bool {
        guard self != .all else { return true }
        let text = [event.activityType.rawValue, event.title, event.summary]
            .joined(separator: " ").lowercased()
        let terms: [String]
        switch self {
        case .all: return true
        case .running: terms = ["running", "løp", "jogg", "run"]
        case .strength: terms = ["strength", "styrke", "gym"]
        case .yoga: terms = ["yoga", "pilates"]
        case .outdoors: terms = ["hiking", "walking", "tur", "fjell", "outdoor", "friluft"]
        case .social: terms = ["social", "sosial", "meetup", "samling"]
        }
        return terms.contains { text.contains($0) }
    }

    func matchesEvent(_ event: CommunityGroupEventRecord) -> Bool {
        guard self != .all else { return true }
        let text = [event.activityType, event.title, event.summary]
            .joined(separator: " ").lowercased()
        let terms: [String]
        switch self {
        case .all: return true
        case .running: terms = ["running", "løp", "jogg", "run"]
        case .strength: terms = ["strength", "styrke", "gym"]
        case .yoga: terms = ["yoga", "pilates"]
        case .outdoors: terms = ["hiking", "walking", "tur", "fjell", "outdoor", "friluft"]
        case .social: terms = ["social", "sosial", "meetup", "samling"]
        }
        return terms.contains { text.contains($0) }
    }
}


private enum CommunityReferenceStyle {
    static let gold = ATHLTHInsightsStyle.accent
    static let darkGold = ATHLTHInsightsStyle.accent
    static let ink = Color(red: 0.11, green: 0.12, blue: 0.16)
    static let muted = Color(red: 0.43, green: 0.44, blue: 0.48)
    static let canvas = ATHLTHInsightsStyle.canvas
    static let paper = Color.white
    static let edge = Color(red: 0.91, green: 0.90, blue: 0.88)
    static let cream = ATHLTHInsightsStyle.accent.opacity(0.09)
}

private struct CommunityReferenceCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(
                CommunityReferenceStyle.paper,
                in: RoundedRectangle(cornerRadius: 21, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 21, style: .continuous)
                    .strokeBorder(CommunityReferenceStyle.edge.opacity(0.65), lineWidth: 0.7)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.025), radius: 8, y: 2)
    }
}

private extension View {
    func communityReferenceCard() -> some View {
        modifier(CommunityReferenceCard())
    }
}

struct ATHLTHCommunityV5View: View {
    /// TabView may initialize non-selected views. Defer the Community refresh
    /// until its tab is actually foregrounded, keeping its cached UI alive.
    var isActive = true
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var weekly: OfficialWeeklyChallengeStore
    @EnvironmentObject private var challenges: ChallengeStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var messaging: MessagingStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var health: HealthKitManager
    @Environment(\.athlthStudioFullscreenEditing) private var studioFullscreenEditing


    /// Single overview; keep the initializer compatible with restored Studio state.
    init(initialTab: ATHLTHCommunityMainTab = .overview, isActive: Bool = true) {
        self.isActive = isActive
    }
    @State private var tournamentSnapshot: TournamentSnapshot?
    private struct TournamentSnapshot {
        let owner: UUID
        let records: [ATHLTHTournamentRemote]
        let pending: Set<UUID>
        let members: Set<UUID>
    }

    @State private var lastBackgroundRefreshAt: Date?
    @State private var lastBackgroundRefreshAccountID: UUID?

    // Only mutual followers may expose online/training presence, and only
    // when they have opted in. Do not infer status from their membership.
    private var upcomingGathering: CommunityGroupEventRecord? {
        guard groups.homeUpcomingEventsAccountID == session.profile.userID else { return nil }
        return groups.homeUpcomingEvents
            .filter {
                $0.status != "cancelled" &&
                $0.status != "draft" &&
                $0.startsAt >= Date() &&
                groups.joinedGroupIDs.contains($0.groupID)
            }
            .sorted { $0.startsAt < $1.startsAt }
            .first
    }

    var body: some View {
        NavigationStack {
            GeometryReader { viewport in
                let extendsToTop = weekly.activeChallenge != nil && !studioFullscreenEditing
                let topInset = extendsToTop ? viewport.safeAreaInsets.top : 0
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if let challenge = weekly.activeChallenge {
                            weeklyTopHero(challenge, topInset: topInset)
                                .frame(width: viewport.size.width)
                        } else {
                            VStack(alignment: .leading, spacing: 16) {
                                cover(onArtwork: false)
                                weeklyChallengeHighlight
                            }
                            .padding(.horizontal, 14)
                            .frame(width: min(viewport.size.width, 760))
                            .frame(maxWidth: .infinity)
                        }

                        overview
                            .padding(.horizontal, 14)
                            .padding(.top, 16)
                            .padding(.bottom, 112)
                            .frame(width: min(viewport.size.width, 760))
                            .frame(maxWidth: .infinity)
                    }
                    // The top image fills the actual window or Studio detail
                    // column; only the subsequent cards retain their margins.
                    .frame(width: viewport.size.width)
                }
                .ignoresSafeArea(.container, edges: extendsToTop ? .top : [])
                .scrollIndicators(.hidden)
                .athlthScrollPhaseProbe(.community)
                .scrollDismissesKeyboard(.interactively)
                .background(CommunityReferenceStyle.canvas.ignoresSafeArea())
            }
            .toolbar(.hidden, for: .navigationBar)
            .task(id: "\(isActive)-\(session.profile.userID.uuidString)") {
                guard isActive else { return }
                // Rapid tab changes should never restart six backend refreshes.
                // Explicit pull-to-refresh still bypasses this foreground gate.
                let accountID = session.profile.userID
                if lastBackgroundRefreshAccountID == accountID,
                   let lastBackgroundRefreshAt,
                   Date().timeIntervalSince(lastBackgroundRefreshAt) < 90 {
                    return
                }
                let signpost = ATHLTHPerformance.begin("CommunityTabRefresh")
                await refreshContent(force: false)
                ATHLTHPerformance.end("CommunityTabRefresh", id: signpost)
                guard !Task.isCancelled else { return }
                lastBackgroundRefreshAccountID = accountID
                lastBackgroundRefreshAt = Date()
            }
            .refreshable {
                await refreshContent(force: true)
                lastBackgroundRefreshAccountID = session.profile.userID
                lastBackgroundRefreshAt = Date()
            }
        }
    }

    // MARK: - Hero images: one per Community destination.

    private func weeklyTopHero(_ challenge: OfficialWeeklyChallenge, topInset: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            cover(onArtwork: true)
            CommunityWeeklyChallengeHero(
                challenge: challenge,
                profiles: social.mutualFollows,
                embeddedInTopHero: true
            )
        }
        .padding(.horizontal, 14)
        .padding(.top, topInset)
        .padding(.bottom, 4)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background {
            CommunityWeeklyChallengeHeroBackground(challenge: challenge)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
        .clipped()
        .accessibilityIdentifier("athlth-community-weekly-full-bleed")
    }

    private func cover(onArtwork: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text(tr("Community", "Fellesskap"))
                    .font(.system(size: 34, weight: .medium, design: .serif))
                    .foregroundStyle(onArtwork ? Color.white : CommunityReferenceStyle.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(tr("Friends, clubs and shared goals", "Venner, klubber og felles mål"))
                    .font(.subheadline)
                    .foregroundStyle(onArtwork ? Color.white.opacity(0.88) : CommunityReferenceStyle.muted)
            }
            Spacer(minLength: 0)
            NavigationLink {
                MessageInboxDestinationView()
            } label: {
                headerIcon("envelope", tr("Inbox", "Innboks"))
            }.buttonStyle(.plain)
            NavigationLink {
                ATHLTHNotificationCenterView()
            } label: {
                headerIcon("bell", tr("Notifications", "Varsler"))
            }.buttonStyle(.plain)
        }
        .padding(.top, 10)
        .accessibilityIdentifier("athlth-community-header")
    }

    private func headerIcon(_ symbol: String, _ title: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(CommunityReferenceStyle.ink)
            .frame(width: 44, height: 44)
            .background(CommunityReferenceStyle.paper, in: RoundedRectangle(cornerRadius: 13))
            .overlay {
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(CommunityReferenceStyle.edge, lineWidth: 0.7)
            }
            .accessibilityLabel(title)
    }

    // MARK: - Community sections

    private var overview: some View {
        LazyVStack(alignment: .leading, spacing: 20) {
            if !social.mutualFollows.isEmpty {
                CommunityFriendsVsFriendsCard(
                    currentUserID: session.profile.userID,
                    currentDisplayName: session.profile.displayName,
                    currentAvatarURL: session.profile.avatarURL,
                    friends: social.mutualFollows,
                    feed: social.feed,
                    ownWorkouts: health.workouts,
                    isActive: isActive
                )
            }
            communityCircle
            if pendingActionCount > 0 { pendingActions }
            trainTogetherOverviewCard
            if !upcomingSharedWorkouts.isEmpty { sharedWorkoutsSection }
            competitionSection
            myClubsSection
            if upcomingGathering != nil { nextGatheringCard }
            if !sharedWeekItems.isEmpty { sharedWeekSection }
            activitySection
        }
        .accessibilityIdentifier("athlth-community-overview")
    }

    /// Compact shortcut between the weekly challenge and the club / Arena
    /// cards. The existing marketplace owns discovery and creation state.
    private var trainTogetherOverviewCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 11) {
                Image(systemName: "figure.run")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(CommunityReferenceStyle.darkGold)
                    .frame(width: 38, height: 38)
                    .background(
                        CommunityReferenceStyle.cream,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(tr("Train Together", "Tren sammen"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(CommunityReferenceStyle.ink)
                        let pendingInvites = social.workoutInvites.filter {
                            $0.participant.state == .invited
                        }.count
                        if pendingInvites > 0 {
                            Text("\(pendingInvites)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(CommunityReferenceStyle.darkGold)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(CommunityReferenceStyle.cream, in: Capsule())
                                .accessibilityLabel(tr(
                                    "\(pendingInvites) workout invitations",
                                    "\(pendingInvites) treningsinvitasjoner"
                                ))
                        }
                    }
                    Text(tr(
                        "Find a shared workout or invite other athletes.",
                        "Finn en fellesøkt eller inviter andre til å trene."
                    ))
                    .font(.caption)
                    .foregroundStyle(CommunityReferenceStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 9) {
                NavigationLink {
                    TrainTogetherMarketplaceView()
                } label: {
                    Label(tr("Find workouts", "Finn økter"), systemImage: "magnifyingglass")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CommunityReferenceStyle.darkGold)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(CommunityReferenceStyle.cream, in: Capsule())
                }
                .buttonStyle(.plain)

                NavigationLink {
                    TrainTogetherMarketplaceView(initialCreationMode: .physical)
                } label: {
                    Label(tr("Create workout", "Opprett økt"), systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CommunityReferenceStyle.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            CommunityReferenceStyle.gold.opacity(0.32),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(13)
        .communityReferenceCard()
    }

    // MARK: - Fellesskap 2.0.6: native editorial components
    // Screenshot images inform the layout. These cards read real store state
    // and route into the existing, authoritative detail editors.

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var weeklyChallengeHighlight: some View {
        Group {
            if let challenge = weekly.activeChallenge {
                CommunityWeeklyChallengeHero(
                    challenge: challenge,
                    profiles: social.mutualFollows
                )
                .accessibilityIdentifier("athlth-community-weekly-challenge")
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("The next official challenge appears here when published.",
                            "Neste offisielle utfordring vises her når den er publisert."))
                        .font(.subheadline).foregroundStyle(CommunityReferenceStyle.muted)
                    NavigationLink {
                        ChallengeHubView()
                    } label: {
                        creamButton(tr("Explore", "Utforsk"), symbol: "arrow.right")
                    }.buttonStyle(.plain)
                }.padding(14).communityReferenceCard()
            }
        }
    }

    // The new overview consumes the same account-scoped stores as Home and
    // Inbox. No new presence polls, competition engine or feed cache.
    private var accountFriends: [SocialProfileCard] {
        guard social.currentUserID == session.profile.userID else { return [] }
        return social.mutualFollows.filter { !social.isMuted($0.userID) }
    }

    private var friendFeed: [SocialFeedItem] {
        guard social.currentUserID == session.profile.userID else { return [] }
        let ids = Set(accountFriends.map(\.userID))
        return social.feed.filter { ids.contains($0.actor.userID) }
            .sorted { $0.activity.createdAt > $1.activity.createdAt }
    }

    private var sharedWeekItems: [SocialFeedItem] {
        let now = Date()
        guard let interval = Calendar.current.dateInterval(of: .weekOfYear, for: now) else { return [] }
        return friendFeed.filter {
            $0.activity.kind == "workout" &&
            $0.activity.createdAt >= interval.start && $0.activity.createdAt <= now
        }
    }

    private var pendingActionCount: Int {
        guard session.signedIn, social.currentUserID == session.profile.userID else { return 0 }
        return social.incomingRequests.count
            + social.workoutInvites.filter { $0.participant.state == .invited }.count
            + challenges.incomingInvitations(for: session.profile.userID).count
            + groups.ownInvites.filter {
                $0.userID == session.profile.userID && $0.status == "pending"
            }.count
    }

    private var upcomingSharedWorkouts: [SocialWorkoutSessionRecord] {
        guard session.signedIn, social.currentUserID == session.profile.userID else { return [] }
        let owner = session.profile.userID
        let acceptedIDs = Set(social.workoutParticipants.filter {
            $0.userID == owner && ($0.state == .accepted || $0.state == .creator)
        }.map(\.sessionID))
        let now = Date()
        return Array(social.workoutSessions.filter {
            $0.status == .active &&
            ($0.creatorID == owner || acceptedIDs.contains($0.id)) &&
            $0.resolvedWorkoutPhase == .planned &&
            (scheduledDate($0).map { $0 >= now } ?? false)
        }.sorted {
            (scheduledDate($0) ?? .distantFuture) < (scheduledDate($1) ?? .distantFuture)
        }.prefix(3))
    }

    private func scheduledDate(_ workout: SocialWorkoutSessionRecord) -> Date? {
        workout.invitePayload?.workout.scheduledStart ?? workout.coordinatedStartAt
    }

    private var activeChallenges: [ATHLTHChallenge] {
        guard session.signedIn, social.currentUserID == session.profile.userID else { return [] }
        let owner = session.profile.userID
        return challenges.visibleChallenges.filter { challenge in
            challenge.status != .completed && challenge.status != .cancelled &&
            (challenge.creatorID == owner || challenge.participants.contains {
                $0.userID == owner && $0.state == .accepted
            })
        }
    }

    private var communityCircle: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                editorialHeading(tr("Your circle", "Ditt fellesskap"))
                Spacer()
                NavigationLink {
                    SocialHubView(initialTab: .discover)
                } label: {
                    Label(tr("Add friend", "Legg til venn"), systemImage: "person.badge.plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CommunityReferenceStyle.darkGold)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
            if accountFriends.isEmpty {
                NavigationLink {
                    SocialHubView(initialTab: .discover)
                } label: {
                    overviewRow(tr("Find a training friend", "Finn en treningsvenn"),
                                detail: tr("Share workouts and motivate each other.", "Del økter og motiver hverandre."),
                                symbol: "person.2")
                }.buttonStyle(.plain)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(accountFriends, id: \.userID) { friend in
                            NavigationLink {
                                FriendProfileView(userID: friend.userID)
                            } label: {
                                VStack(spacing: 5) {
                                    ATHLTHSocialStatusAvatar(profile: friend, size: 48)
                                        .frame(width: 56, height: 56)
                                    Text(friend.resolvedName)
                                        .font(.caption)
                                        .foregroundStyle(CommunityReferenceStyle.ink)
                                        .lineLimit(1)
                                }
                                .frame(width: 74)
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
                CommunityLiveFriendsSection(friends: accountFriends)
            }
        }
        .padding(14)
        .communityReferenceCard()
        .accessibilityIdentifier("athlth-community-circle")
    }

    private var pendingActions: some View {
        NavigationLink {
            ATHLTHCommunityActionCenterView()
        } label: {
            overviewRow(tr("Needs your attention", "Venter på deg"),
                        detail: tr("\(pendingActionCount) pending invitations or requests",
                                   "\(pendingActionCount) ventende invitasjoner eller forespørsler"),
                        symbol: "tray.full")
                .padding(14)
                .communityReferenceCard()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-community-pending-actions")
    }

    private var sharedWorkoutsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            editorialHeading(tr("Upcoming shared workouts", "Kommende fellesøkter"))
            ForEach(upcomingSharedWorkouts) { workout in
                NavigationLink {
                    TrainTogetherCreatorLobbyView(sessionID: workout.id)
                } label: {
                    CommunityUpcomingWorkoutCard(
                        workout: workout,
                        participants: social.workoutParticipants.filter { $0.sessionID == workout.id }
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityIdentifier("athlth-community-upcoming-workouts")
    }

    private var activeTournaments: [ATHLTHTournamentRemote] {
        guard session.signedIn, let snapshot = tournamentSnapshot,
              snapshot.owner == session.profile.userID else { return [] }
        return snapshot.records.filter {
            ATHLTHArenaV3Filter.active.includes(status: $0.status,
                isMember: snapshot.members.contains($0.id),
                isInvited: snapshot.pending.contains($0.id))
        }.sorted { $0.createdAt > $1.createdAt }
    }

    private var tournamentInvitations: [ATHLTHTournamentRemote] {
        guard session.signedIn, let snapshot = tournamentSnapshot,
              snapshot.owner == session.profile.userID else { return [] }
        return snapshot.records.filter {
            ATHLTHArenaV3Filter.invitations.includes(status: $0.status,
                isMember: snapshot.members.contains($0.id),
                isInvited: snapshot.pending.contains($0.id))
        }
    }

    private var competitionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            editorialHeading(tr("Competition", "Konkurranse"))
            ForEach(Array(tournamentInvitations.prefix(3))) { tournament in
                NavigationLink {
                    ATHLTHTournamentLiveDetailView(tournament: tournament)
                } label: {
                    overviewRow(tournament.title,
                                detail: tournament.displayFormatTitle + " · " + tr("Respond to invitation", "Svar på invitasjon"),
                                symbol: tournament.displayFormatSymbol)
                        .padding(14).communityReferenceCard()
                }.buttonStyle(.plain)
            }
            ForEach(Array(activeTournaments.prefix(3))) { tournament in
                NavigationLink {
                    ATHLTHTournamentLiveDetailView(tournament: tournament)
                } label: {
                    overviewRow(tournament.title,
                                detail: tournament.displayFormatTitle + " · " +
                                    (tournament.status == "inviting" ? tr("Inviting", "Invitasjonsfase") : tr("Active", "Pågår")),
                                symbol: tournament.displayFormatSymbol)
                        .padding(14).communityReferenceCard()
                }.buttonStyle(.plain)
            }
            ForEach(Array(activeChallenges.prefix(3))) { challenge in
                NavigationLink {
                    ChallengeDetailView(challengeID: challenge.id)
                } label: {
                    overviewRow(challenge.title,
                                detail: tr("Duel", "Duell") + " · " + challenge.sport.title,
                                symbol: "flag.checkered")
                        .padding(14).communityReferenceCard()
                }.buttonStyle(.plain)
            }
            VStack(spacing: 0) {
                NavigationLink {
                    ATHLTHCompetitionEntryView()
                } label: {
                    overviewRow(tr("Your competitions", "Dine konkurranser"),
                                detail: tr("Duels, leagues, cups and sprints", "Duell, liga, cup og sprint"),
                                symbol: "trophy")
                        .padding(14)
                }.buttonStyle(.plain)
                Divider().padding(.horizontal, 14)
                NavigationLink {
                    ChallengeHubView()
                } label: {
                    overviewRow(tr("Challenges", "Utfordringer"),
                                detail: activeChallenges.isEmpty
                                    ? tr("Explore shared goals", "Utforsk felles mål")
                                    : tr("\(activeChallenges.count) ongoing challenges", "\(activeChallenges.count) pågående utfordringer"),
                                symbol: "flag.checkered")
                        .padding(14)
                }.buttonStyle(.plain)
            }
            .communityReferenceCard()
        }
        .accessibilityIdentifier("athlth-community-competition")
    }

    private var sharedWeekSection: some View {
        let items = sharedWeekItems
        return VStack(alignment: .leading, spacing: 12) {
            editorialHeading(tr("Together this week", "Sammen denne uken"))
            Text(tr("Based on workouts your friends shared in the feed this week.",
                    "Basert på økter vennene dine har delt i feeden denne uken."))
                .font(.caption).foregroundStyle(CommunityReferenceStyle.muted)
            HStack(alignment: .top, spacing: 10) {
                weekMetric(items.count, tr("Shared workouts", "Delte økter"))
                weekMetric(Set(items.map { $0.actor.userID }).count, tr("Friends", "Venner"))
            }
        }
        .padding(14)
        .communityReferenceCard()
        .accessibilityIdentifier("athlth-community-week-summary")
    }

    private func weekMetric(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(value, format: .number)
                .font(.system(.largeTitle, design: .serif))
                .foregroundStyle(CommunityReferenceStyle.darkGold)
                .monospacedDigit()
            Text(label).font(.caption).foregroundStyle(CommunityReferenceStyle.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(CommunityReferenceStyle.cream, in: RoundedRectangle(cornerRadius: 15))
        .accessibilityElement(children: .combine)
    }

    private var activitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                editorialHeading(tr("Activity", "Aktivitet"))
                Spacer()
                NavigationLink {
                    SocialHubView(initialTab: .feed)
                } label: {
                    Label(tr("See all", "Se alle"), systemImage: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CommunityReferenceStyle.darkGold)
                        .frame(minHeight: 44)
                }.buttonStyle(.plain)
            }
            if friendFeed.isEmpty {
                Text(tr("Workouts and milestones your friends share will appear here.",
                        "Økter og milepæler vennene dine deler, vises her."))
                    .font(.subheadline)
                    .foregroundStyle(CommunityReferenceStyle.muted)
                    .padding(14)
                    .communityReferenceCard()
            } else {
                ForEach(Array(friendFeed.prefix(3))) { item in
                    SocialActivityCard(item: item, communityStyle: true)
                }
            }
        }
        .accessibilityIdentifier("athlth-community-activity")
    }

    private func editorialHeading(_ title: String) -> some View {
        Text(title)
            .font(.system(.title2, design: .serif).weight(.medium))
            .foregroundStyle(CommunityReferenceStyle.ink)
            .accessibilityAddTraits(.isHeader)
    }

    private func overviewRow(_ title: String, detail: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title3.weight(.medium))
                .foregroundStyle(CommunityReferenceStyle.darkGold)
                .frame(width: 44, height: 44)
                .background(CommunityReferenceStyle.cream, in: RoundedRectangle(cornerRadius: 13))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                    .foregroundStyle(CommunityReferenceStyle.ink)
                Text(detail).font(.caption)
                    .foregroundStyle(CommunityReferenceStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(CommunityReferenceStyle.darkGold)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var myClubsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                editorialHeading(tr("Clubs", "Klubber"))
                Spacer()
                NavigationLink {
                    ATHLTHClubsHubView(showsNavigationBack: true)
                } label: {
                    Label(tr("See all", "Se alle"), systemImage: "chevron.right")
                        .font(.caption.weight(.semibold)).foregroundStyle(CommunityReferenceStyle.darkGold)
                }.buttonStyle(.plain)
            }
            if groups.joinedGroups.isEmpty {
                NavigationLink {
                    ATHLTHClubsHubView(showsNavigationBack: true)
                } label: {
                    creamButton(tr("Find your club", "Finn din klubb"), symbol: "person.3")
                }.buttonStyle(.plain)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 9) {
                        ForEach(groups.joinedGroups) { club in
                            NavigationLink {
                                CommunityGroupDetailView(group: club)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ATHLTHArtworkImage(reference: club.headerImageURL ?? club.imageURL,
                                                       fallbackAssetName: "CommunityClubsHero", maxPixelSize: 400)
                                        .athlthBoundedFill()
                                        .frame(width: 146, height: 62)
                                        .clipped().clipShape(RoundedRectangle(cornerRadius: 10))
                                    Text(club.name).font(.caption.weight(.semibold))
                                        .foregroundStyle(CommunityReferenceStyle.ink).lineLimit(1)
                                    if !club.locationName.isEmpty {
                                        Text(club.locationName).font(.caption2)
                                            .foregroundStyle(CommunityReferenceStyle.muted).lineLimit(1)
                                    }
                                }.padding(8).frame(width: 162, alignment: .leading)
                                    .communityReferenceCard()
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var nextGatheringCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            cardHeading(ATHLTHLocalization.choose(
                english: "Next gathering", norwegian: "Neste samling"
            ), icon: "calendar")
            if let event = upcomingGathering,
               let club = groups.group(for: event.groupID) {
                NavigationLink {
                    CommunityGroupEventDetailView(group: club, event: event)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        ZStack(alignment: .topTrailing) {
                            ATHLTHArtworkImage(
                                reference: event.imageURL,
                                fallbackAssetName: "GoalAdventure",
                                maxPixelSize: 1200
                            )
                            .athlthBoundedFill()
                            .frame(height: 61)
                            .frame(maxWidth: .infinity)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 11))

                            Text(event.startsAt.formatted(
                                .dateTime.day().month(.abbreviated)
                            ))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(CommunityReferenceStyle.ink)
                            .padding(5)
                            .background(.white.opacity(0.92),
                                        in: RoundedRectangle(cornerRadius: 6))
                            .padding(5)
                        }
                        Text(event.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CommunityReferenceStyle.ink)
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            Image(systemName: "mappin")
                            Text(event.meetingName.isEmpty
                                ? club.locationName : event.meetingName)
                            Spacer(minLength: 0)
                            Image(systemName: "clock")
                            Text(event.startsAt.formatted(.dateTime.hour().minute()))
                        }
                        .font(.system(size: 9))
                        .foregroundStyle(CommunityReferenceStyle.muted)
                        .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
                NavigationLink {
                    CommunityGroupEventDetailView(group: club, event: event)
                } label: {
                    creamButton(ATHLTHLocalization.choose(
                        english: "Details", norwegian: "Se detaljer"
                    ), symbol: "chevron.right")
                }
                .buttonStyle(.plain)
            } else {
                Image("GoalAdventure")
                    .resizable()
                    .scaledToFill()
                    .athlthBoundedFill()
                    .frame(height: 65)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 11))
                Text(ATHLTHLocalization.choose(
                    english: "No gathering scheduled",
                    norwegian: "Ingen samling planlagt"
                ))
                .font(.system(size: 11))
                .foregroundStyle(CommunityReferenceStyle.muted)
                Spacer(minLength: 0)
                NavigationLink {
                    CommunityEventsView()
                } label: {
                    creamButton(ATHLTHLocalization.choose(
                        english: "Find gatherings", norwegian: "Finn samlinger"
                    ), symbol: "chevron.right")
                }
                .buttonStyle(.plain)
            }
        }
        .padding(11)
        .frame(height: 173, alignment: .topLeading)
        .communityReferenceCard()
    }

    // MARK: - Shared screenshot controls

    private func cardHeading(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(CommunityReferenceStyle.darkGold)
                .font(.system(size: 13))
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(CommunityReferenceStyle.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 1)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(CommunityReferenceStyle.muted)
        }
    }

    private func creamButton(_ title: String, symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(CommunityReferenceStyle.darkGold)
        .frame(maxWidth: .infinity, minHeight: 34)
        .background(
            CommunityReferenceStyle.cream,
            in: Capsule()
        )
    }

    @MainActor
    private func refreshTournamentSnapshot() async {
        let owner = session.profile.userID
        guard session.signedIn else { tournamentSnapshot = nil; return }
        if tournamentSnapshot?.owner != owner { tournamentSnapshot = nil }
        let cloud = ATHLTHTournamentCloudService()
        do {
            async let records = cloud.visibleTournaments()
            async let pending = cloud.pendingInvitationIDs(userID: owner)
            async let members = cloud.myTournamentIDs(userID: owner)
            let result = try await (records, pending, members)
            guard !Task.isCancelled, session.signedIn, session.profile.userID == owner else { return }
            tournamentSnapshot = TournamentSnapshot(owner: owner, records: result.0,
                                                    pending: result.1, members: result.2)
        } catch {
            // Keep only the same-account snapshot during transient network errors.
        }
    }

    @MainActor
    private func refreshContent(force: Bool) async {
        async let a: Void = groups.refresh(force: force)
        async let b: Void = groups.refreshHomeUpcomingEvents(force: force)
        async let d: Void = messaging.refresh(force: force)
        async let e: Void = weekly.refresh(force: force)
        async let f: Void = force
            ? social.refresh(challengeStore: challenges)
            : social.refreshIfStale(challengeStore: challenges)
        async let g: Void = refreshTournamentSnapshot()
        _ = await (a, b, d, e, f, g)
    }
}


private struct CommunityLiveFriendsSection: View {
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var realtime: ATHLTHRealtimeSocialStore
    let friends: [SocialProfileCard]

    var body: some View {
        let training = friends.filter {
            social.isMutualFollow($0.userID) && !social.isMuted($0.userID) &&
            realtime.isTrainingNow($0.userID)
        }
        if !training.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Divider()
                Text(ATHLTHLocalization.choose(english: "Training now", norwegian: "Trener nå"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CommunityReferenceStyle.darkGold)
                ForEach(Array(training.prefix(3)), id: \.userID) { friend in
                    NavigationLink {
                        FriendProfileView(userID: friend.userID)
                    } label: {
                        HStack(spacing: 10) {
                            ATHLTHSocialStatusAvatar(profile: friend, size: 32)
                            Text(friend.resolvedName)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(CommunityReferenceStyle.ink)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(CommunityReferenceStyle.darkGold)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            .accessibilityIdentifier("athlth-community-live-friends")
        }
    }
}

private struct CommunityUpcomingWorkoutCard: View {
    @EnvironmentObject private var social: SocialStore
    let workout: SocialWorkoutSessionRecord
    let participants: [SocialWorkoutParticipantRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "calendar")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(CommunityReferenceStyle.gold)
                    .frame(width: 44, height: 44)
                    .background(CommunityReferenceStyle.cream, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(workout.title).font(.headline)
                        .foregroundStyle(CommunityReferenceStyle.ink)
                    if let date = workout.invitePayload?.workout.scheduledStart ?? workout.coordinatedStartAt {
                        Text(date, format: .dateTime.weekday(.abbreviated).day().month().hour().minute())
                            .font(.subheadline).foregroundStyle(CommunityReferenceStyle.muted)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CommunityReferenceStyle.gold)
                    .accessibilityHidden(true)
            }
            if !participants.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(participants) { participant in
                            VStack(spacing: 4) {
                                if let profile = social.profile(for: participant.userID) {
                                    SocialAvatar(profile: profile, size: 38)
                                } else {
                                    Image(systemName: "person.crop.circle.fill")
                                        .font(.system(size: 38))
                                        .foregroundStyle(CommunityReferenceStyle.gold)
                                        .accessibilityHidden(true)
                                }
                                Text(participant.displayNameSnapshot)
                                    .font(.caption.weight(.medium)).lineLimit(1)
                                    .foregroundStyle(CommunityReferenceStyle.ink)
                                Label(statusTitle(participant), systemImage: statusSymbol(participant))
                                    .font(.caption2)
                                    .foregroundStyle(CommunityReferenceStyle.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(width: 84)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            Text(ATHLTHLocalization.choose(english: "Open lobby", norwegian: "Åpne lobby"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CommunityReferenceStyle.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(CommunityReferenceStyle.gold.opacity(0.23), in: Capsule())
        }
        .padding(14)
        .communityReferenceCard()
    }

    private func statusTitle(_ participant: SocialWorkoutParticipantRecord) -> String {
        switch participant.state {
        case .creator: return ATHLTHLocalization.choose(english: "Organizer", norwegian: "Arrangør")
        case .invited: return ATHLTHLocalization.choose(english: "Awaiting reply", norwegian: "Venter på svar")
        case .accepted:
            return participant.isReady
                ? ATHLTHLocalization.choose(english: "Ready", norwegian: "Klar")
                : ATHLTHLocalization.choose(english: "Accepted", norwegian: "Godkjent")
        case .declined: return ATHLTHLocalization.choose(english: "Declined", norwegian: "Avslått")
        }
    }

    private func statusSymbol(_ participant: SocialWorkoutParticipantRecord) -> String {
        switch participant.state {
        case .creator: return "person.fill"
        case .invited: return "clock"
        case .accepted: return "checkmark.circle"
        case .declined: return "xmark.circle"
        }
    }
}

// MARK: - Standalone Clubs hub

/// One directory for both sidebar destinations. Existing club detail,
/// membership, invitations and creation flows remain authoritative.
struct ATHLTHClubsHubView: View {
    var showsNavigationBack = false
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @State private var showCreate = false
    @State private var discovery = false
    @State private var query = ""
    @State private var place = ""
    @State private var interest: CommunityInterest = .all
    @State private var busyGroup: UUID?
    @State private var notice: String?
    @State private var searchLoading = false
    @EnvironmentObject private var social: SocialStore
    @StateObject private var locationStore = ChallengeLocationStore()
    @State private var pinnedClubID: UUID?
    @State private var preferredInterest: CommunityInterest = .all
    @State private var showingAdministration = false
    @State private var invitationClub: CommunityGroupRecord?
    @State private var adminRequests: [CommunityGroupJoinRequestRecord] = []
    @State private var loadingRequests = false
    @State private var requestError: String?
    @State private var distances: [UUID: Double] = [:]
    @State private var locating = false
    @State private var locationNotice: String?

    private var preferenceKey: String { "athlth.clubs.hub." + session.profile.userID.uuidString }

    private func reloadPreferences() {
        pinnedClubID = UserDefaults.standard.string(forKey: preferenceKey + ".pinned").flatMap(UUID.init(uuidString:))
        preferredInterest = CommunityInterest(rawValue: UserDefaults.standard.string(forKey: preferenceKey + ".interest") ?? "") ?? .all
    }

    private func togglePinned(_ club: CommunityGroupRecord) {
        guard memberships.contains(where: { $0.id == club.id }) else { return }
        pinnedClubID = pinnedClubID == club.id ? nil : club.id
        UserDefaults.standard.set(pinnedClubID?.uuidString, forKey: preferenceKey + ".pinned")
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var memberships: [CommunityGroupRecord] {
        guard session.signedIn else { return [] }
        let account = session.profile.userID
        return groups.groups.filter {
            groups.joinedGroupIDs.contains($0.id) || $0.creatorID == account
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func manages(_ club: CommunityGroupRecord) -> Bool {
        ATHLTHClubHubPolicy.manages(club, memberships: groups.ownMemberships,
                                    account: session.profile.userID)
    }

    private var managed: [CommunityGroupRecord] { memberships.filter(manages) }
    private var joined: [CommunityGroupRecord] { memberships.filter { !manages($0) } }
    private var favorite: CommunityGroupRecord? { memberships.first { $0.id == pinnedClubID } }
    private var activity: [CommunityGroupActivityRecord] {
        let ids = Set(memberships.map(\.id))
        return Array(groups.communityActivity.filter { ids.contains($0.groupID) }
            .sorted { $0.createdAt > $1.createdAt }.prefix(5))
    }

    // The public club creator is visible in the directory. Private membership
    // records are never fetched or inferred for recommendations.
    private var friendCreators: Set<UUID> {
        guard social.currentUserID == session.profile.userID else { return [] }
        return Set(social.mutualFollows.map(\.userID))
    }

    private var invites: [CommunityGroupInviteRecord] {
        groups.ownInvites.filter {
            $0.userID == session.profile.userID && $0.status == "pending"
        }
    }

    private var requests: [CommunityGroupJoinRequestRecord] {
        groups.ownJoinRequests.filter {
            $0.userID == session.profile.userID && $0.status == "pending"
        }
    }

    private var upcomingEvents: [CommunityGroupEventRecord] {
        guard groups.homeUpcomingEventsAccountID == session.profile.userID else { return [] }
        let ids = Set(memberships.map(\.id))
        return Array(groups.homeUpcomingEvents.filter {
            ids.contains($0.groupID) && $0.startsAt >= Date() &&
            $0.status != "draft" && $0.status != "cancelled"
        }.sorted { $0.startsAt < $1.startsAt }.prefix(3))
    }

    private var searchTerm: String {
        let local = place.trimmingCharacters(in: .whitespacesAndNewlines)
        return local.isEmpty ? query.trimmingCharacters(in: .whitespacesAndNewlines) : local
    }

    private var results: [CommunityGroupRecord] {
        guard session.signedIn else { return [] }
        let matches = ATHLTHClubHubPolicy.discovery(
            groups.groups + groups.searchResults,
            excluded: Set(memberships.map(\.id) + invites.map(\.groupID)),
            query: query, place: place, interest: interest
        )
        return ATHLTHClubHubPolicy.ranked(matches, preferred: preferredInterest,
                                         friendCreators: friendCreators, distances: distances)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                Picker(tr("Club section", "Klubbseksjon"), selection: $discovery) {
                    Text(tr("My clubs", "Mine klubber")).tag(false)
                    Text(tr("Discover", "Utforsk")).tag(true)
                }
                .pickerStyle(.segmented)

                if discovery {
                    discoveryPage
                } else {
                    personalPage
                }
                if let error = groups.errorMessage, !error.isEmpty {
                    Text(error).font(.caption).foregroundStyle(CommunityReferenceStyle.muted)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(CommunityReferenceStyle.canvas)
        .navigationTitle(tr("Clubs", "Klubber"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(showsNavigationBack ? .visible : .hidden, for: .navigationBar)
        .sheet(isPresented: $showCreate, onDismiss: {
            Task { await groups.refresh(force: true) }
        }) {
            CommunityGroupCreateView()
        }
        .alert(tr("Clubs", "Klubber"), isPresented: Binding(
            get: { notice != nil }, set: { if !$0 { notice = nil } }
        )) {
            Button("OK", role: .cancel) { notice = nil }
        } message: { Text(notice ?? "") }
        .sheet(item: $invitationClub) { club in
            CommunityGroupInviteMemberView(group: club)
        }
        .sheet(isPresented: $showingAdministration) {
            NavigationStack {
                administrationPage
                    .navigationTitle(tr("Administration", "Administrasjon"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(tr("Done", "Ferdig")) { showingAdministration = false }
                        }
                    }
            }
        }
        .task(id: session.profile.userID) {
            reloadPreferences()
            await groups.refresh(force: false)
            guard !Task.isCancelled else { return }
            await groups.refreshRecentChatActivity()
            await groups.refreshHomeUpcomingEvents()
        }
        .task(id: "\(session.profile.userID)-\(managed.map(\.id))") { await reloadAdminRequests() }
        .refreshable {
            await groups.refresh(force: true)
            if discovery && searchTerm.count >= 2 { await groups.search(searchTerm) }
            await groups.refreshRecentChatActivity(force: true)
            await groups.refreshHomeUpcomingEvents(force: true)
            await reloadAdminRequests()
        }
        .task(id: "\(session.profile.userID)-\(discovery)-\(searchTerm)") {
            guard discovery, searchTerm.count >= 2 else {
                searchLoading = false
                groups.clearSearch()
                return
            }
            searchLoading = true
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard !Task.isCancelled else { return }
            await groups.search(searchTerm)
            if !Task.isCancelled { searchLoading = false }
        }
        .onChange(of: session.profile.userID) { _, _ in
            query = ""; place = ""; interest = .all; discovery = false
            pinnedClubID = nil; preferredInterest = .all
            distances = [:]; locationNotice = nil; adminRequests = []
            busyGroup = nil; requestError = nil; loadingRequests = false
            showingAdministration = false; invitationClub = nil
            reloadPreferences()
        }
        .accessibilityIdentifier("athlth-standalone-clubs-hub")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("TRAIN TOGETHER", "TREN SAMMEN"))
                        .font(.caption2.weight(.semibold)).tracking(2)
                        .foregroundStyle(CommunityReferenceStyle.darkGold)
                    Text(tr("Clubs", "Klubber"))
                        .font(.system(size: 37, design: .serif))
                        .foregroundStyle(CommunityReferenceStyle.ink)
                    Text(tr("Find your people. Build something together.",
                            "Finn ditt treningsfellesskap. Bygg noe sammen."))
                        .font(.subheadline)
                        .foregroundStyle(CommunityReferenceStyle.muted)
                }
                Spacer(minLength: 8)
                Button { showCreate = true } label: {
                    Image(systemName: "plus")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(CommunityReferenceStyle.darkGold, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Create club", "Opprett klubb"))
                .accessibilityIdentifier("athlth-create-club")
            }
            HStack(spacing: 8) {
                summaryMetric(memberships.count, tr("Memberships", "Medlemskap"), "person.3")
                summaryMetric(managed.count, tr("Managed", "Administrerer"), "person.badge.key")
                summaryMetric(invites.count, tr("Invitations", "Invitasjoner"), "envelope")
            }
        }
        .padding(16)
        .communityReferenceCard()
    }

    private func summaryMetric(_ count: Int, _ label: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(CommunityReferenceStyle.gold)
            Text("\(count)").font(.title2.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(CommunityReferenceStyle.muted)
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        .foregroundStyle(CommunityReferenceStyle.ink)
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .padding(8)
        .background(CommunityReferenceStyle.canvas, in: RoundedRectangle(cornerRadius: 13))
    }

    private var personalPage: some View {
        VStack(alignment: .leading, spacing: 15) {
            if !invites.isEmpty {
                heading(tr("Invitations", "Invitasjoner"), "envelope")
                ForEach(invites, id: \.groupID) { invitation in
                    invitationRow(invitation)
                }
            }
            if !requests.isEmpty {
                heading(tr("Pending membership requests", "Ventende medlemsforespørsler"), "clock")
                ForEach(requests, id: \.groupID) { request in
                    if let club = groups.group(for: request.groupID) {
                        clubRow(club, status: tr("Awaiting approval", "Venter på godkjenning"))
                    }
                }
            }
            if let favorite {
                heading(tr("Favorite club", "Favorittklubb"), "star.fill")
                clubGrid([favorite], isManagement: manages(favorite))
            }
            if !managed.isEmpty {
                Button { showingAdministration = true } label: {
                    HStack {
                        Label(tr("Administration", "Administrasjon"), systemImage: "person.badge.key")
                            .font(.headline)
                        Spacer()
                        if !adminRequests.isEmpty {
                            Text("\(adminRequests.count)").monospacedDigit()
                        }
                        Image(systemName: "chevron.right")
                    }
                    .foregroundStyle(CommunityReferenceStyle.darkGold)
                    .padding(15).communityReferenceCard()
                }.buttonStyle(.plain)
            }
            heading(tr("Clubs I manage", "Klubber jeg administrerer"), "person.badge.key")
            if managed.isEmpty {
                empty(tr("No clubs to manage", "Ingen klubber å administrere"),
                      tr("Create a club for your training friends.", "Opprett en klubb for treningsvennene dine."))
                Button { showCreate = true } label: {
                    actionLabel(tr("Create club", "Opprett klubb"), "plus")
                }.buttonStyle(.plain)
            } else {
                clubGrid(managed.filter { $0.id != favorite?.id }, isManagement: true)
            }

            heading(tr("My memberships", "Mine medlemskap"), "person.3")
            if joined.isEmpty {
                empty(tr("No other memberships yet", "Ingen andre medlemskap ennå"),
                      tr("Discover a club that suits you.", "Utforsk klubber som passer deg."))
            } else {
                clubGrid(joined.filter { $0.id != favorite?.id }, isManagement: false)
            }
            if !activity.isEmpty {
                heading(tr("Latest club activity", "Siste klubbaktivitet"), "bolt")
                ForEach(activity) { item in
                    if let club = groups.group(for: item.groupID) {
                        NavigationLink {
                            CommunityGroupDetailView(group: club)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(club.name).font(.caption.weight(.semibold))
                                    .foregroundStyle(CommunityReferenceStyle.darkGold)
                                Text(item.headline).font(.subheadline.weight(.medium))
                                    .foregroundStyle(CommunityReferenceStyle.ink)
                                Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2).foregroundStyle(CommunityReferenceStyle.muted)
                            }.padding(12).communityReferenceCard()
                        }.buttonStyle(.plain)
                    }
                }
            }
            if !upcomingEvents.isEmpty {
                heading(tr("Upcoming club events", "Kommende klubbarrangementer"), "calendar")
                ForEach(upcomingEvents) { event in
                    if let club = groups.group(for: event.groupID) {
                        NavigationLink {
                            CommunityGroupEventDetailView(group: club, event: event)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(event.title).font(.headline).foregroundStyle(CommunityReferenceStyle.ink)
                                Text(club.name).font(.caption).foregroundStyle(CommunityReferenceStyle.muted)
                                Text(event.startsAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(CommunityReferenceStyle.darkGold)
                            }.padding(12).communityReferenceCard()
                        }.buttonStyle(.plain)
                    }
                }
            }
            Button { discovery = true } label: {
                actionLabel(tr("Find clubs", "Finn klubber"), "magnifyingglass")
            }.buttonStyle(.plain)
        }
    }

    private func clubGrid(_ clubs: [CommunityGroupRecord], isManagement: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 12)], spacing: 12) {
            ForEach(clubs) { club in
                VStack(alignment: .leading, spacing: 9) {
                    clubRow(club, status: isManagement
                        ? (club.creatorID == session.profile.userID
                            ? tr("Owner", "Eier") : tr("Admin", "Administrator"))
                        : tr("Member", "Medlem"))
                    HStack(spacing: 8) {
                        Button { togglePinned(club) } label: {
                            actionLabel(pinnedClubID == club.id ? tr("Pinned", "Festet") : tr("Pin", "Fest"),
                                        pinnedClubID == club.id ? "star.fill" : "star")
                        }.buttonStyle(.plain)
                        if isManagement {
                            Button { invitationClub = club } label: {
                                actionLabel(tr("Invite", "Inviter"), "person.badge.plus")
                            }.buttonStyle(.plain)
                        }
                    }
                    if isManagement || groups.unreadClubGroupIDs.contains(club.id) {
                        HStack(spacing: 8) {
                            if isManagement {
                                NavigationLink {
                                    CommunityGroupMembersView(group: club, managementMode: true)
                                } label: {
                                    actionLabel(tr("Members", "Medlemmer"), "person.2")
                                }.buttonStyle(.plain)
                            }
                            if groups.unreadClubGroupIDs.contains(club.id) {
                                NavigationLink {
                                    CommunityGroupDetailView(group: club, initialTab: .chat)
                                } label: {
                                    actionLabel(tr("Unread chat", "Ulest chat"), "message.badge")
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    private var discoveryPage: some View {
        VStack(alignment: .leading, spacing: 13) {
            heading(tr("Discover clubs", "Oppdag klubber"), "magnifyingglass")
            VStack(spacing: 9) {
                searchField(tr("Search name or interest", "Søk på navn eller interesse"),
                            symbol: "magnifyingglass", text: $query)
                searchField(tr("City or area", "By eller nærområde"),
                            symbol: "mappin.and.ellipse", text: $place)
                Text(tr("Search by a club’s registered location. No GPS access needed.",
                        "Søk etter klubbens registrerte sted. Krever ikke posisjonstilgang."))
                    .font(.caption).foregroundStyle(CommunityReferenceStyle.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12).communityReferenceCard()

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(CommunityInterest.allCases) { item in
                        Button { interest = item } label: {
                            Label(item.title, systemImage: item.symbol)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12).frame(minHeight: 40)
                                .foregroundStyle(interest == item ? Color.white : CommunityReferenceStyle.darkGold)
                                .background(interest == item ? CommunityReferenceStyle.darkGold : CommunityReferenceStyle.cream,
                                            in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(interest == item ? .isSelected : [])
                    }
                }
            }
            VStack(alignment: .leading, spacing: 9) {
                Picker(tr("Preferred training interest", "Foretrukket treningsinteresse"), selection: $preferredInterest) {
                    ForEach(CommunityInterest.allCases) { item in Text(item.title).tag(item) }
                }
                .tint(CommunityReferenceStyle.darkGold)
                .onChange(of: preferredInterest) { _, value in
                    UserDefaults.standard.set(value.rawValue, forKey: preferenceKey + ".interest")
                }
                Button {
                    Task { await locateNearbyClubs() }
                } label: {
                    actionLabel(locating ? tr("Finding clubs…", "Finner klubber…") :
                                    tr("Sort by nearby", "Sorter etter nærhet"), "location")
                }.buttonStyle(.plain).disabled(locating)
                if let locationNotice {
                    Text(locationNotice).font(.caption).foregroundStyle(CommunityReferenceStyle.muted)
                }
            }.padding(12).communityReferenceCard()
            heading(place.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? tr("Discover public clubs", "Utforsk offentlige klubber")
                    : tr("Clubs in your area", "Klubber i området"), "location")
            if searchLoading || groups.isLoading {
                ProgressView().frame(maxWidth: .infinity)
            }
            if results.isEmpty && !searchLoading && !groups.isLoading {
                empty(tr("No matching clubs", "Ingen klubber funnet"),
                      tr("Try a different location, interest or name.", "Prøv et annet sted, en annen interesse eller et annet navn."))
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 12)], spacing: 12) {
                ForEach(results) { club in
                    VStack(spacing: 8) {
                        clubRow(club, status: club.joinMode == "approval"
                                ? tr("Approval required", "Krever godkjenning")
                                : tr("Public club", "Offentlig klubb"))
                        if let km = distances[club.id] {
                            Text(tr("Approx. \(Int(km.rounded())) km to registered place",
                                    "Ca. \(Int(km.rounded())) km til registrert sted"))
                                .font(.caption).foregroundStyle(CommunityReferenceStyle.muted)
                        }
                        if friendCreators.contains(club.creatorID) {
                            Label(tr("Created by a mutual friend", "Opprettet av en gjensidig venn"),
                                  systemImage: "person.2")
                                .font(.caption).foregroundStyle(CommunityReferenceStyle.darkGold)
                        }
                        let pending = requests.contains { $0.groupID == club.id }
                        Button {
                            join(club)
                        } label: {
                            if busyGroup == club.id {
                                ProgressView().frame(maxWidth: .infinity, minHeight: 44)
                            } else {
                                actionLabel(pending ? tr("Request sent", "Forespørsel sendt")
                                    : club.joinMode == "approval"
                                        ? tr("Request membership", "Søk om medlemskap")
                                        : tr("Join club", "Bli med"), "person.badge.plus")
                            }
                        }.buttonStyle(.plain).disabled(pending || busyGroup != nil)
                    }
                }
            }
            if groups.canLoadMoreGroups {
                Button {
                    Task { await groups.loadMoreGroups() }
                } label: {
                    actionLabel(tr("Load more clubs", "Vis flere klubber"), "arrow.down")
                }
                .buttonStyle(.plain)
                .disabled(groups.isLoadingMoreGroups || groups.isLoading)
            }
        }
    }

    private var administrationPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                heading(tr("Incoming requests", "Innkommende medlemsforespørsler"), "person.badge.plus")
                if loadingRequests { ProgressView() }
                if let requestError {
                    Text(requestError).font(.caption).foregroundStyle(CommunityReferenceStyle.muted)
                    Button(tr("Retry", "Prøv igjen")) { Task { await reloadAdminRequests() } }
                } else if adminRequests.isEmpty && !loadingRequests {
                    empty(tr("No pending requests", "Ingen ventende forespørsler"),
                          tr("New membership requests appear here.", "Nye medlemsforespørsler vises her."))
                }
                ForEach(adminRequests, id: \.self) { request in
                    if let club = managed.first(where: { $0.id == request.groupID }) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(club.name).font(.caption.weight(.semibold))
                                .foregroundStyle(CommunityReferenceStyle.darkGold)
                            if let profile = groups.profileCard(for: request.userID) {
                                Text(profile.resolvedName).font(.headline)
                                HStack {
                                    Button { answer(request, accept: false) } label: {
                                        actionLabel(tr("Decline", "Avslå"), "xmark")
                                    }.buttonStyle(.plain)
                                    Button { answer(request, accept: true) } label: {
                                        actionLabel(tr("Approve", "Godkjenn"), "checkmark")
                                    }.buttonStyle(.plain)
                                }.disabled(busyGroup != nil)
                            } else {
                                NavigationLink {
                                    CommunityGroupMembersView(group: club, managementMode: true)
                                } label: { actionLabel(tr("Review request", "Se forespørsel"), "person.2") }
                            }
                        }.padding(12).communityReferenceCard()
                    }
                }
                heading(tr("Manage clubs", "Administrer klubber"), "gearshape")
                ForEach(managed) { club in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(club.name).font(.headline)
                        NavigationLink {
                            CommunityGroupSettingsView(group: club)
                        } label: { actionLabel(tr("Club settings", "Klubbinnstillinger"), "gearshape") }
                        NavigationLink {
                            CommunityGroupMembersView(group: club, managementMode: true)
                        } label: { actionLabel(tr("Manage members", "Administrer medlemmer"), "person.2") }
                        NavigationLink {
                            CommunityGroupInviteMemberView(group: club)
                        } label: { actionLabel(tr("Invite people", "Inviter personer"), "person.badge.plus") }
                    }.padding(12).communityReferenceCard()
                }
            }.padding(18)
        }
        .background(CommunityReferenceStyle.canvas)
        .refreshable { await reloadAdminRequests() }
    }

    private func reloadAdminRequests() async {
        guard session.signedIn else { adminRequests = []; return }
        let account = session.profile.userID
        loadingRequests = true
        defer { if session.profile.userID == account { loadingRequests = false } }
        do {
            let rows = try await groups.loadHubJoinRequests(groupIDs: managed.map(\.id))
            guard !Task.isCancelled, session.profile.userID == account else { return }
            adminRequests = rows; requestError = nil
        } catch {
            guard !Task.isCancelled, session.profile.userID == account else { return }
            requestError = tr("Could not load membership requests.", "Kunne ikke hente medlemsforespørsler.")
        }
    }

    private func answer(_ request: CommunityGroupJoinRequestRecord, accept: Bool) {
        guard busyGroup == nil, managed.contains(where: { $0.id == request.groupID }) else { return }
        busyGroup = request.groupID
        let account = session.profile.userID
        Task {
            let success = await groups.respondToJoinRequest(groupID: request.groupID,
                                                              userID: request.userID, accept: accept)
            guard session.profile.userID == account else { return }
            busyGroup = nil
            if success { await reloadAdminRequests() }
            else { requestError = tr("Could not respond. Try again.", "Kunne ikke svare. Prøv igjen.") }
        }
    }

    // Only requested on explicit tap. Coordinates remain local; the geocoder
    // receives public registered place names, not a member's GPS location.
    private func locateNearbyClubs() async {
        guard !locating else { return }
        locating = true
        let account = session.profile.userID
        defer { locating = false }
        guard let origin = await locationStore.requestCurrentLocation(),
              session.profile.userID == account else {
            locationNotice = tr("Location unavailable. Search by city instead.",
                                "Posisjon utilgjengelig. Søk etter by i stedet.")
            return
        }
        let candidates = Array(results.prefix(20))
        let geocoder = CLGeocoder()
        var byPlace: [String: CLLocation] = [:]
        var attempted = Set<String>()
        var measured: [UUID: Double] = [:]
        for club in candidates {
            guard !Task.isCancelled, session.profile.userID == account else { return }
            let name = club.locationName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            if !attempted.contains(name), attempted.count < 10 {
                attempted.insert(name)
                if let matches = try? await geocoder.geocodeAddressString(name),
                   matches.count == 1, let point = matches.first?.location {
                    byPlace[name] = point
                }
            }
            if let point = byPlace[name] {
                measured[club.id] = origin.distance(from: point) / 1_000
            }
        }
        guard session.profile.userID == account else { return }
        distances = measured
        locationNotice = measured.isEmpty
            ? tr("No unambiguous registered locations found.", "Fant ingen entydige registrerte steder.")
            : tr("Approximate distances for the first clubs with known places. Not exact club addresses.",
                 "Omtrentlige avstander for de første klubbene med kjente steder. Ikke eksakte klubbadresser.")
    }

    private func searchField(_ placeholder: String, symbol: String, text: Binding<String>) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).foregroundStyle(CommunityReferenceStyle.gold)
            TextField(placeholder, text: text).autocorrectionDisabled()
            if !text.wrappedValue.isEmpty {
                Button { text.wrappedValue = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(CommunityReferenceStyle.muted)
                }.buttonStyle(.plain)
            }
        }
        .padding(11)
        .background(CommunityReferenceStyle.canvas, in: RoundedRectangle(cornerRadius: 12))
    }

    private func clubRow(_ club: CommunityGroupRecord, status: String) -> some View {
        NavigationLink {
            CommunityGroupDetailView(group: club)
        } label: {
            VStack(alignment: .leading, spacing: 11) {
                ATHLTHArtworkImage(reference: club.headerImageURL ?? club.imageURL,
                                   fallbackAssetName: "CommunityClubsHero", maxPixelSize: 500)
                    .athlthBoundedFill()
                    .frame(height: 96)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(status).font(.caption.weight(.semibold))
                            .foregroundStyle(CommunityReferenceStyle.darkGold)
                        Text(club.name).font(.headline)
                            .foregroundStyle(CommunityReferenceStyle.ink)
                        if !club.locationName.isEmpty {
                            Label(club.locationName, systemImage: "mappin")
                                .font(.caption).foregroundStyle(CommunityReferenceStyle.muted)
                        }
                        if !club.summary.isEmpty {
                            Text(club.summary).font(.caption)
                                .foregroundStyle(CommunityReferenceStyle.muted).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(CommunityReferenceStyle.gold)
                }
            }
            .padding(12).communityReferenceCard()
        }.buttonStyle(.plain)
    }

    private func invitationRow(_ invitation: CommunityGroupInviteRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(groups.group(for: invitation.groupID)?.name ?? tr("Club invitation", "Klubbinvitasjon"))
                .font(.headline).foregroundStyle(CommunityReferenceStyle.ink)
            HStack {
                Button { respond(invitation, accept: false) } label: {
                    actionLabel(tr("Decline", "Avslå"), "xmark")
                }.buttonStyle(.plain)
                Button { respond(invitation, accept: true) } label: {
                    actionLabel(tr("Accept", "Godta"), "checkmark")
                }.buttonStyle(.plain)
            }.disabled(busyGroup != nil)
        }
        .padding(12).communityReferenceCard()
    }

    private func heading(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.headline).foregroundStyle(CommunityReferenceStyle.ink)
    }

    private func actionLabel(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(CommunityReferenceStyle.darkGold)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(CommunityReferenceStyle.cream, in: RoundedRectangle(cornerRadius: 13))
    }

    private func empty(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(CommunityReferenceStyle.ink)
            Text(detail).font(.caption).foregroundStyle(CommunityReferenceStyle.muted)
        }.padding(15).communityReferenceCard()
    }

    private func join(_ club: CommunityGroupRecord) {
        guard busyGroup == nil else { return }
        busyGroup = club.id
        Task {
            let result = await groups.requestJoin(club)
            busyGroup = nil
            switch result {
            case "joined": notice = tr("You joined the club.", "Du er nå medlem av klubben.")
            case "error", "unavailable":
                notice = groups.errorMessage ?? tr("Could not join. Try again.", "Kunne ikke bli med. Prøv igjen.")
            default: notice = tr("Membership request sent.", "Medlemsforespørsel sendt.")
            }
        }
    }

    private func respond(_ invitation: CommunityGroupInviteRecord, accept: Bool) {
        guard busyGroup == nil else { return }
        busyGroup = invitation.groupID
        Task {
            let ok = await groups.respondToInvite(groupID: invitation.groupID, accept: accept)
            busyGroup = nil
            if !ok { notice = groups.errorMessage ?? tr("Could not respond.", "Kunne ikke svare på invitasjonen.") }
        }
    }
}

enum ATHLTHClubHubPolicy {
    static func ranked(_ clubs: [CommunityGroupRecord], preferred: CommunityInterest,
                       friendCreators: Set<UUID>, distances: [UUID: Double]) -> [CommunityGroupRecord] {
        clubs.sorted { lhs, rhs in
            if !distances.isEmpty {
                let a = distances[lhs.id] ?? .infinity, b = distances[rhs.id] ?? .infinity
                if a != b { return a < b }
            }
            func score(_ club: CommunityGroupRecord) -> Int {
                (preferred != .all && preferred.matchesClub(club) ? 2 : 0) +
                    (friendCreators.contains(club.creatorID) ? 1 : 0)
            }
            let a = score(lhs), b = score(rhs)
            if a != b { return a > b }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    static func manages(_ club: CommunityGroupRecord, memberships: [CommunityGroupMemberRecord],
                        account: UUID) -> Bool {
        club.creatorID == account || memberships.contains {
            $0.userID == account && $0.groupID == club.id && ["owner", "admin"].contains($0.role)
        }
    }

    static func discovery(_ clubs: [CommunityGroupRecord], excluded: Set<UUID>,
                          query: String, place: String, interest: CommunityInterest) -> [CommunityGroupRecord] {
        var seen = Set<UUID>()
        return clubs.filter { club in
            club.visibility == "public" && !excluded.contains(club.id) &&
            seen.insert(club.id).inserted &&
            ATHLTHCommunityDiscoveryPolicy.matches(query, in: [club.name, club.summary, club.locationName]) &&
            ATHLTHCommunityDiscoveryPolicy.matches(place, in: [club.locationName]) &&
            interest.matchesClub(club)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
