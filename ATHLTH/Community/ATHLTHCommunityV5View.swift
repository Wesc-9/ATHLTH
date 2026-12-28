import SwiftUI
import Supabase
@preconcurrency import CoreLocation

// MARK: - Fellesskap · native premium 2.0.6 rebuild
// Old Community list and shortcut screens are removed. Club, challenge,
// Arena and RSVP stores remain authoritative and are not deleted.
enum ATHLTHCommunityMainTab: String, CaseIterable, Identifiable {
    case overview
    var id: String { rawValue }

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

}


private enum CommunityReferenceStyle {
    // Computed: a stored colour would keep the theme it was first read in.
    static var gold: Color { ATHLTHInsightsStyle.accent }
    static var darkGold: Color { ATHLTHInsightsStyle.accent }
    static let ink = Color(red: 0.11, green: 0.12, blue: 0.16)
    static let muted = Color(red: 0.43, green: 0.44, blue: 0.48)
    static var canvas: Color { ATHLTHInsightsStyle.canvas }
    static let paper = Color.white
    static var edge: Color { ATHLTHTheme.isMidnight ? ATHLTHTheme.planPaleGold : Color(red: 0.91, green: 0.90, blue: 0.88) }
    static var cream: Color { ATHLTHInsightsStyle.accent.opacity(0.09) }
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
    var onClose: (() -> Void)?
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var weekly: OfficialWeeklyChallengeStore
    @EnvironmentObject private var challenges: ChallengeStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var messaging: MessagingStore
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.athlthStudioFullscreenEditing) private var studioFullscreenEditing


    /// Single overview; keep the initializer compatible with restored Studio state.
    init(initialTab: ATHLTHCommunityMainTab = .overview, isActive: Bool = true, onClose: (() -> Void)? = nil) {
        self.isActive = isActive
        self.onClose = onClose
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

    private var upcomingGathering: CommunityGroupEventRecord? {
        guard session.signedIn, groups.homeUpcomingEventsAccountID == session.profile.userID else { return nil }
        let joined = groups.joinedGroupIDs
        let now = Date()
        return groups.homeUpcomingEvents.lazy.filter {
            joined.contains($0.groupID) && $0.startsAt >= now &&
                !["cancelled", "draft", "completed"].contains($0.status.lowercased())
        }.min { $0.startsAt < $1.startsAt }
    }

    private var unreadMessages: Int {
        guard session.signedIn, messaging.currentUserID == session.profile.userID else { return 0 }
        return messaging.unreadCount + messaging.messageRequestCount
    }

    var body: some View {
        NavigationStack {
            GeometryReader { viewport in
                let friends = accountFriends
                let wide = viewport.size.width >= 740 && !typeSize.isAccessibilitySize
                let contentWidth = min(viewport.size.width, wide ? 1060 : 760)
                let extendsToTop = weekly.activeChallenge != nil && !studioFullscreenEditing
                let topInset = extendsToTop ? viewport.safeAreaInsets.top : 0
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if let challenge = weekly.activeChallenge {
                            AnyView(weeklyTopHero(challenge, topInset: topInset, friends: friends))
                                .frame(width: viewport.size.width)
                        } else {
                            VStack(alignment: .leading, spacing: 16) {
                                AnyView(cover(onArtwork: false))
                                AnyView(weeklyChallengeHighlight(friends))
                            }
                            .padding(.horizontal, 14)
                        .frame(width: min(viewport.size.width, 760))
                            .frame(maxWidth: .infinity)
                        }

                        // Isolate the overview's generic metadata from the navigation root.
                        AnyView(overview(friends: friends, wide: wide))
                            .padding(.horizontal, 14)
                            .padding(.top, 16)
                            .padding(.bottom, 112)
                            .frame(width: contentWidth)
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
            .task(id: "\(isActive)-\(session.signedIn)-\(session.profile.userID.uuidString)-\(scenePhase == .active)") {
                guard isActive, scenePhase == .active else { return }
                guard session.signedIn else {
                    lastBackgroundRefreshAccountID = nil
                    tournamentSnapshot = nil
                    return
                }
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
                guard !Task.isCancelled, session.signedIn, accountID == session.profile.userID else { return }
                lastBackgroundRefreshAccountID = accountID
                lastBackgroundRefreshAt = Date()
            }
            .refreshable {
                let owner = session.profile.userID
                guard session.signedIn else { return }
                await refreshContent(force: true)
                guard !Task.isCancelled, session.signedIn, owner == session.profile.userID else { return }
                lastBackgroundRefreshAccountID = owner
                lastBackgroundRefreshAt = Date()
            }
        }
    }

    // MARK: - Hero images: one per Community destination.

    private func weeklyTopHero(_ challenge: OfficialWeeklyChallenge, topInset: CGFloat, friends: [SocialProfileCard]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            cover(onArtwork: true)
            CommunityWeeklyChallengeHero(
                challenge: challenge,
                profiles: friends,
                embeddedInTopHero: true
            )
        }
        .padding(.horizontal, 14)
        .padding(.top, topInset)
        .padding(.bottom, 4)
        .frame(maxWidth: 1060)
        .frame(maxWidth: .infinity)
        .background {
            CommunityWeeklyChallengeHeroBackground(challenge: challenge)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
        .clipped()
        .accessibilityIdentifier("athlth-community-weekly-full-bleed")
    }

    // Keep heavy destination types out of the overview's generic view tree.
    // SwiftUI still owns presentation, identity and environment propagation.
    private func cover(onArtwork: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            if let onClose {
                Button(action: onClose) {
                    headerIcon("chevron.left", tr("Back", "Tilbake"))
                }
                .buttonStyle(.plain)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(tr("Community", "Fellesskap"))
                    .font(.system(size: onClose == nil ? 34 : 27, weight: .medium, design: .serif))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(onArtwork ? Color.white : CommunityReferenceStyle.ink)
                    .accessibilityAddTraits(.isHeader)
                if !onArtwork {
                    Text(tr("Friends, clubs and shared goals", "Venner, klubber og felles mål"))
                        .font(.subheadline).foregroundStyle(CommunityReferenceStyle.muted)
                }
            }
            Spacer(minLength: 0)
            NavigationLink {
                AnyView(MessageInboxDestinationView())
            } label: {
                let count = unreadMessages
                headerIcon("envelope", tr("Messages", "Meldinger"))
                    .overlay(alignment: .topTrailing) {
                        if count > 0 {
                            Text(count > 99 ? "99+" : String(count))
                                .font(.caption2.bold()).monospacedDigit()
                                .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 20)
                                .foregroundStyle(.white).background(CommunityReferenceStyle.ink, in: Capsule())
                                .offset(x: 4, y: -4).accessibilityHidden(true)
                        }
                    }
                    .accessibilityValue(tr("\(count) unread or pending", "\(count) uleste eller ventende"))
            }.buttonStyle(.plain)
            NavigationLink {
                AnyView(ATHLTHNotificationCenterView())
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

    private func overview(friends: [SocialProfileCard], wide: Bool) -> some View {
        let pending = pendingActionCount
        let planned = plannedSharedWorkouts
        let invites = tournamentInvitations
        return LazyVStack(alignment: .leading, spacing: 20) {
            if !invites.isEmpty && pending + invites.count > 1 {
                DisclosureGroup {
                    if pending > 0 { pendingActions(count: pending) }
                    tournamentRequests(invites)
                } label: {
                    Label(tr("Invitations and requests", "Invitasjoner og forespørsler"), systemImage: "tray.full")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text((pending + invites.count).formatted()).bold()
                }
                .tint(CommunityReferenceStyle.darkGold)
                .padding(14).communityReferenceCard()
            } else if pending > 0 {
                pendingActions(count: pending)
            } else if !invites.isEmpty {
                tournamentRequests(invites)
            }
            CommunityFriendRail(friends: friends, isActive: isActive, refreshed: lastBackgroundRefreshAt)
            AnyView(liveLobbyLinks)
            if !planned.delayed.isEmpty {
                DisclosureGroup {
                    compactWorkouts(planned.delayed)
                } label: {
                    Label(tr("Waiting to start", "Venter på oppstart"), systemImage: "clock")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(planned.delayed.count.formatted()).monospacedDigit()
                }
                .tint(CommunityReferenceStyle.darkGold)
                .padding(14).communityReferenceCard()
            }
            if !planned.upcoming.isEmpty { sharedWorkoutsSection(planned.upcoming) }
            AnyView(communityShortcuts(wide: wide))
            if wide && !friends.isEmpty {
                HStack(alignment: .top, spacing: 22) {
                    VStack(alignment: .leading, spacing: 20) {
                        if !friends.isEmpty { CommunityFriendActivity(friends: friends, isActive: isActive, refreshed: lastBackgroundRefreshAt) }
                        competitionSection
                    }.frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 20) {
                        nextGatheringCard
                        myClubsSection
                        if !friends.isEmpty { CommunityComparison(friends: friends, isActive: isActive) }
                    }.frame(maxWidth: .infinity)
                }
            } else {
                nextGatheringCard
                competitionSection
                if !friends.isEmpty { CommunityFriendActivity(friends: friends, isActive: isActive, refreshed: lastBackgroundRefreshAt) }
                myClubsSection
                if !friends.isEmpty { CommunityComparison(friends: friends, isActive: isActive) }
            }
        }
        .accessibilityIdentifier("athlth-community-overview")
        .sheet(item: $selectedWorkout) { selected in
            if session.signedIn, social.currentUserID == session.profile.userID,
               let current = social.workoutInvites.first(where: {
                   $0.id == selected.id && $0.participant.userID == session.profile.userID &&
                   $0.participant.state == .accepted && !$0.session.lobbyClosed
               }) {
                AnyView(WorkoutInviteLaunchSheet(invite: current))
            } else {
                Text(tr("Workout no longer available", "Økten er ikke lenger tilgjengelig"))
            }
        }
    }

    private func communityShortcuts(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                editorialHeading(tr("Explore", "Utforsk"))
                Spacer()
                Menu {
                    NavigationLink { AnyView(TrainTogetherMarketplaceView(initialCreationMode: .physical)) } label: {
                        Label(tr("In person", "Fysisk sammen"), systemImage: "person.2")
                    }
                    NavigationLink { AnyView(TrainTogetherMarketplaceView(initialCreationMode: .remote)) } label: {
                        Label(tr("In different places", "Hver for seg"), systemImage: "globe")
                    }
                } label: {
                    Label(tr("Plan a workout", "Planlegg økt"), systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .foregroundStyle(.white).background(CommunityReferenceStyle.ink, in: Capsule())
                        .frame(minHeight: 44)
                }
            }
            if wide {
                HStack(spacing: 12) { destinations(wide: true) }
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 12) { destinations(wide: false) }
                        .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-community-shortcuts")
    }

    @ViewBuilder
    private func destinations(wide: Bool) -> some View {
        NavigationLink { AnyView(TrainTogetherMarketplaceView()) } label: {
            destination(tr("Train together", "Tren sammen"), "ATHLTHTrackTeam", "person.2.fill", wide)
        }
        NavigationLink { AnyView(ATHLTHCompetitionEntryView()) } label: {
            destination(tr("Compete", "Konkurranse"), "ATHLTHTrackRace", "trophy.fill", wide)
        }
        NavigationLink { AnyView(ATHLTHClubsHubView(showsNavigationBack: true)) } label: {
            destination(tr("Clubs", "Klubber"), "CommunityClubsHero", "person.3.fill", wide)
        }
        NavigationLink { AnyView(CommunityEventsView()) } label: {
            destination(tr("Events", "Arrangementer"), "GoalAdventure", "calendar", wide)
        }
    }

    private func destination(_ title: String, _ asset: String, _ symbol: String, _ wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol).font(.subheadline.weight(.medium))
                .frame(width: 34, height: 34)
                .background(.black.opacity(0.42), in: Circle())
                .accessibilityHidden(true)
            Spacer(minLength: 26)
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(title).font(.system(.title3, design: .serif).weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.caption.bold()).accessibilityHidden(true)
            }
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(.white)
        .padding(14)
        .frame(width: wide ? nil : (typeSize.isAccessibilitySize ? 260 : 204))
        .frame(maxWidth: .infinity, minHeight: wide ? 168 : 148)
        .background {
            ZStack {
                GeometryReader { frame in
                    Image(asset).resizable().scaledToFill()
                        .frame(width: frame.size.width, height: frame.size.height).clipped()
                }
                LinearGradient(colors: [.black.opacity(0.12), .black.opacity(0.04), .black.opacity(0.86)],
                               startPoint: .top, endPoint: .bottom)
            }
            .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
        .contentShape(Rectangle())
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private func weeklyChallengeHighlight(_ friends: [SocialProfileCard]) -> some View {
        Group {
            if let challenge = weekly.activeChallenge ?? weekly.upcomingChallenges.first {
                CommunityWeeklyChallengeHero(
                    challenge: challenge,
                    profiles: friends
                )
                .accessibilityIdentifier("athlth-community-weekly-challenge")
            } else {
                HStack(spacing: 12) {
                    Text(weekly.readState.message)
                        .font(.subheadline).foregroundStyle(CommunityReferenceStyle.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !weekly.isLoading {
                        Button {
                            Task { await weekly.refresh(force: true) }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(CommunityReferenceStyle.darkGold)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tr("Refresh weekly challenge", "Oppdater ukens utfordring"))
                    }
                }
                .padding(14)
                .communityReferenceCard()
            }
        }
    }

    // The new overview consumes the same account-scoped stores as Home and
    // Inbox. No new presence polls, competition engine or feed cache.
    private var accountFriends: [SocialProfileCard] {
        guard session.signedIn, social.currentUserID == session.profile.userID else { return [] }
        return social.mutualFollows.filter { !social.isMuted($0.userID) }
    }

    private var pendingActionCount: Int {
        guard session.signedIn else { return 0 }
        let socialCount = social.currentUserID == session.profile.userID
            ? social.incomingRequests.count
                + social.workoutInvites.filter { $0.participant.state == .invited }.count
            : 0
        return socialCount
            + challenges.incomingInvitations(for: session.profile.userID).count
            + groups.ownInvites.filter {
                $0.userID == session.profile.userID && $0.status == "pending"
            }.count
    }

    private var liveLobbies: [SocialWorkoutSessionRecord] {
        let owner = session.profile.userID
        guard session.signedIn, social.currentUserID == owner else { return [] }
        let eligible = Set(social.workoutParticipants.filter {
            $0.userID == owner && ($0.state == .accepted || $0.state == .creator)
                && $0.workoutFinishedAt == nil && !$0.isTraining
        }.map(\.sessionID))
        return social.workoutSessions.filter {
            $0.status == .active && $0.resolvedWorkoutPhase == .active &&
            $0.endedAt == nil && eligible.contains($0.id)
        }
    }

    @State private var selectedWorkout: SocialWorkoutInviteDisplay?

    @ViewBuilder
    private func lobbyLink<LabelContent: View>(_ workout: SocialWorkoutSessionRecord,
                                                @ViewBuilder label: () -> LabelContent) -> some View {
        if workout.creatorID == session.profile.userID {
            NavigationLink { AnyView(TrainTogetherCreatorLobbyView(sessionID: workout.id)) } label: { label() }
        } else if let invite = social.workoutInvites.first(where: {
            $0.session.id == workout.id && $0.participant.userID == session.profile.userID &&
            $0.participant.state == .accepted && !$0.session.lobbyClosed
        }) {
            Button { selectedWorkout = invite } label: { label() }
        } else {
            // An invitation may be refreshing or unavailable after a failed launch.
            NavigationLink { AnyView(TrainTogetherMarketplaceView()) } label: { label() }
        }
    }

    private var liveLobbyLinks: some View {
        ForEach(liveLobbies) { workout in
            lobbyLink(workout) {
                overviewRow(workout.title, detail: tr("In progress · Open lobby", "Pågår nå · Åpne lobby"),
                            symbol: "waveform.path.ecg")
                    .padding(12).communityReferenceCard()
            }.buttonStyle(.plain)
        }
    }

    private var plannedSharedWorkouts: (delayed: [SocialWorkoutSessionRecord], upcoming: [SocialWorkoutSessionRecord]) {
        let owner = session.profile.userID
        guard session.signedIn, social.currentUserID == owner else { return ([], []) }
        let acceptedIDs = Set(social.workoutParticipants.filter {
            $0.userID == owner && $0.state == .accepted && !$0.isTraining && $0.workoutFinishedAt == nil
        }.map(\.sessionID))
        let eligible = social.workoutSessions.filter {
            $0.status == .active && $0.endedAt == nil && $0.resolvedWorkoutPhase == .planned &&
            ($0.creatorID == owner || acceptedIDs.contains($0.id))
        }
        return CommunityOverviewPolicy.partitionPlanned(eligible, now: Date(), date: scheduledDate)
    }

    private func scheduledDate(_ workout: SocialWorkoutSessionRecord) -> Date? {
        workout.coordinatedStartAt ?? workout.invitePayload?.workout.scheduledStart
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


    private func pendingActions(count: Int) -> some View {
        NavigationLink {
            AnyView(ATHLTHCommunityActionCenterView())
        } label: {
            overviewRow(tr("Invitations and requests", "Invitasjoner og forespørsler"),
                        detail: count == 1 ? tr("One awaiting your reply", "Én venter på svar")
                            : tr("\(count) awaiting your reply", "\(count) venter på svar"),
                        symbol: "tray.full")
                .padding(14)
                .communityReferenceCard()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-community-pending-actions")
    }

    private func compactWorkouts(_ workouts: [SocialWorkoutSessionRecord]) -> some View {
        ForEach(workouts) { workout in
            if let date = scheduledDate(workout) {
                lobbyLink(workout) {
                    overviewRow(workout.title,
                                detail: date.formatted(.dateTime.weekday(.wide).day().month().hour().minute()),
                                symbol: "calendar")
                        .padding(.horizontal, 14).padding(.vertical, 8)
                }.buttonStyle(.plain)
            }
        }
    }

    private func sharedWorkoutsSection(_ workouts: [SocialWorkoutSessionRecord]) -> some View {
        let next = workouts.first
        let participants = social.workoutParticipants.filter { $0.sessionID == next?.id }
        return VStack(alignment: .leading, spacing: 10) {
            editorialHeading(tr("Upcoming shared workouts", "Kommende fellesøkter"))
            if let next {
                lobbyLink(next) {
                    CommunityUpcomingWorkoutCard(workout: next, participants: participants)
                }.buttonStyle(.plain)
            }
            if workouts.count > 1 {
                compactWorkouts(Array(workouts.dropFirst().prefix(2))).communityReferenceCard()
            }
            if workouts.count > 3 {
                DisclosureGroup(tr("More workouts", "Flere økter")) {
                    compactWorkouts(Array(workouts.dropFirst(3)))
                }
                .tint(CommunityReferenceStyle.darkGold)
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

    private func tournamentRequests(_ invites: [ATHLTHTournamentRemote]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(invites) { tournament in
                NavigationLink {
                    AnyView(ATHLTHTournamentLiveDetailView(tournament: tournament))
                } label: {
                    overviewRow(tournament.title,
                                detail: tournament.displayFormatTitle + " · " + tr("Respond to invitation", "Svar på invitasjon"),
                                symbol: tournament.displayFormatSymbol)
                        .padding(14).communityReferenceCard()
                }.buttonStyle(.plain)
            }
        }
    }

    private func duelDetail(_ challenge: ATHLTHChallenge) -> String {
        let fallback = tr("Duel", "Duell") + " · " + challenge.sport.title
        let board = challenges.leaderboard(for: challenge.id)
        guard board.count >= 2, board.allSatisfy({ $0.score != nil }),
              let mine = board.first(where: { $0.participant.userID == session.profile.userID }),
              let rank = mine.rank, let value = mine.score else { return fallback }
        let rule = challenge.rules.scoring
        let unit: String
        switch rule {
        case .fastestDistance, .fastestRoute, .heartRateZoneTime: unit = "s"
        case .mostDistance, .farthestInTime: unit = "m"
        case .heaviestWeight, .exerciseVolume, .workoutVolume: unit = "kg"
        case .mostReps: unit = "reps"
        }
        func display(_ number: Double) -> String {
            number.formatted(.number.precision(.fractionLength(0...2))) + " " + unit
        }
        var label = "#\(rank) · " + display(value)
        if let gap = CommunityOverviewPolicy.nextGap(score: value, others: board.compactMap(\.score),
                                                      lowerWins: rule.prefersLowerScore) {
            label += " · " + display(gap) + tr(" behind", " bak")
        }
        return label
    }

    @ViewBuilder
    private var competitionSection: some View {
        let tournaments = activeTournaments
        let duels = activeChallenges
        if !tournaments.isEmpty || !duels.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                editorialHeading(tr("My competitions", "Mine konkurranser"))
                ForEach(Array(tournaments.prefix(3))) { tournament in
                    NavigationLink {
                        AnyView(ATHLTHTournamentLiveDetailView(tournament: tournament))
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            overviewRow(tournament.title,
                                        detail: tournament.displayFormatTitle + " · " +
                                            (tournament.status == "inviting" ? tr("Inviting", "Invitasjonsfase") : tr("Active", "Pågår")),
                                        symbol: tournament.displayFormatSymbol)
                            if tournament.status != "inviting", !tournament.isDuel, !tournament.singleEventMode,
                               tournamentSnapshot?.members.contains(tournament.id) == true {
                                CommunityTournamentScore(tournamentID: tournament.id, owner: session.profile.userID,
                                                         active: isActive && scenePhase == .active, refreshed: lastBackgroundRefreshAt)
                            }
                        }.padding(14).communityReferenceCard()
                    }.buttonStyle(.plain)
                }
                ForEach(Array(duels.prefix(3))) { challenge in
                    NavigationLink {
                        AnyView(ChallengeDetailView(challengeID: challenge.id))
                    } label: {
                        overviewRow(challenge.title,
                                    detail: duelDetail(challenge),
                                    symbol: "flag.checkered")
                            .padding(14).communityReferenceCard()
                    }.buttonStyle(.plain)
                }
            }
            .accessibilityIdentifier("athlth-community-competition")
        }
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

    private func suggestedClubs(_ friends: [SocialProfileCard]) -> [CommunityGroupRecord] {
        guard session.signedIn else { return [] }
        let owner = session.profile.userID
        let excluded = Set(groups.ownInvites.filter {
            $0.userID == owner && $0.status == "pending"
        }.map(\.groupID) + groups.ownJoinRequests.filter {
            $0.userID == owner && $0.status == "pending"
        }.map(\.groupID))
        let key = "athlth.clubs.hub." + owner.uuidString + ".interest"
        let interest = CommunityInterest(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .all
        let creators = Set(friends.map(\.userID))
        let candidates = ATHLTHClubHubPolicy.discovery(groups.groups, excluded: excluded,
            query: "", place: "", interest: .all).filter { $0.creatorID != owner }
        return Array(ATHLTHClubHubPolicy.ranked(candidates, preferred: interest,
            friendCreators: creators, distances: [:]).prefix(5))
    }

    @ViewBuilder
    private var myClubsSection: some View {
        let memberships = session.signedIn ? groups.joinedGroups : []
        let clubs = memberships.isEmpty ? suggestedClubs(accountFriends) : memberships
        if session.signedIn {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    editorialHeading(memberships.isEmpty ? tr("Discover clubs", "Oppdag klubber") : tr("My clubs", "Mine klubber"))
                    Spacer()
                    NavigationLink {
                        AnyView(ATHLTHClubsHubView(showsNavigationBack: true, startInDiscovery: memberships.isEmpty))
                    } label: {
                        ATHLTHTrailingChevronLabel(title: tr("See all", "Se alle"))
                            .font(.caption.weight(.semibold)).foregroundStyle(CommunityReferenceStyle.darkGold)
                        .frame(minHeight: 44)
                    }.buttonStyle(.plain)
                }
                NavigationLink {
                    AnyView(ATHLTHClubsHubView(showsNavigationBack: true, startInDiscovery: true, nearby: true))
                } label: {
                    Label(tr("Find clubs nearby", "Finn klubber i nærheten"), systemImage: "location")
                        .font(.subheadline.weight(.medium)).foregroundStyle(CommunityReferenceStyle.darkGold)
                        .frame(minHeight: 44)
                }.buttonStyle(.plain)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 9) {
                        ForEach(clubs) { club in
                                NavigationLink {
                                    AnyView(CommunityGroupDetailView(group: club))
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

    @ViewBuilder
    private var nextGatheringCard: some View {
        if let event = upcomingGathering, let club = groups.group(for: event.groupID) {
            VStack(alignment: .leading, spacing: 10) {
                editorialHeading(tr("Next club event", "Neste klubbsamling"))
                NavigationLink {
                    AnyView(CommunityGroupEventDetailView(group: club, event: event))
                } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        if event.imageURL != nil {
                            ATHLTHArtworkImage(reference: event.imageURL, fallbackAssetName: "GoalAdventure", maxPixelSize: 840)
                                .athlthBoundedFill()
                                .frame(height: 61)
                                .frame(maxWidth: .infinity)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 13))
                                .accessibilityHidden(true)
                        }
                        HStack(spacing: 12) {
                        VStack(spacing: 2) {
                            Text(event.startsAt, format: .dateTime.day())
                                .font(.system(.title, design: .serif).weight(.semibold))
                            Text(event.startsAt, format: .dateTime.month(.abbreviated))
                                .font(.caption.weight(.semibold))
                        }
                        .frame(minWidth: 54, minHeight: 64).padding(.horizontal, 4)
                        .background(CommunityReferenceStyle.cream, in: RoundedRectangle(cornerRadius: 15))
                        VStack(alignment: .leading, spacing: 5) {
                            Text(club.name).font(.caption.weight(.medium)).foregroundStyle(CommunityReferenceStyle.muted)
                            Text(event.title).font(.headline)
                            Text(event.startsAt, format: .dateTime.weekday(.wide).hour().minute())
                                .font(.subheadline)
                            let place = event.meetingName.isEmpty ? club.locationName : event.meetingName
                            if !place.isEmpty {
                                Label(place, systemImage: "mappin").font(.caption)
                                    .foregroundStyle(CommunityReferenceStyle.muted)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
                        }
                    }
                    .foregroundStyle(CommunityReferenceStyle.ink)
                    .multilineTextAlignment(.leading).padding(14).communityReferenceCard()
                    .accessibilityElement(children: .combine)
                }.buttonStyle(.plain)
            }
        }
    }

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
        let owner = session.profile.userID
        async let clubs: Void = refreshClubs(force: force, owner: owner)
        async let inbox: Void = messaging.refresh(force: force)
        async let challenge: Void = weekly.refresh(force: force)
        async let friends: Void = force
            ? social.refresh(challengeStore: challenges)
            : social.refreshIfStale(challengeStore: challenges)
        async let tournaments: Void = refreshTournamentSnapshot()
        _ = await (clubs, inbox, challenge, friends, tournaments)
    }

    @MainActor
    private func refreshClubs(force: Bool, owner: UUID) async {
        await groups.refresh(force: force)
        guard !Task.isCancelled, session.signedIn, session.profile.userID == owner else { return }
        await groups.refreshHomeUpcomingEvents(force: force)
    }
}

private struct CommunityTournamentScore: View {
    let tournamentID: UUID
    let owner: UUID
    let active: Bool
    let refreshed: Date?
    @State private var score: (owner: UUID, tournament: UUID, rank: Int, points: Int, gap: Int?)?

    var body: some View {
        VStack(alignment: .leading) {
            if let score, score.owner == owner, score.tournament == tournamentID {
                let points = ATHLTHLocalization.choose(english: "points", norwegian: "poeng")
                let behind = ATHLTHLocalization.choose(english: "behind", norwegian: "bak")
                let gap = score.gap.map { " · \($0) \(points) \(behind)" } ?? ""
                Text("#\(score.rank) · \(score.points) \(points)" + gap)
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(CommunityReferenceStyle.darkGold)
            }
        }
        .task(id: "\(owner)-\(tournamentID)-\(active)-\(refreshed?.timeIntervalSince1970 ?? 0)") {
            guard active, refreshed != nil else { return }
            guard let rows = try? await ATHLTHTournamentCloudService().standings(for: tournamentID),
                  !Task.isCancelled, let mine = rows.first(where: { $0.userID == owner }), mine.played > 0 else {
                if !Task.isCancelled { score = nil }
                return
            }
            let gap = rows.filter { $0.groupIndex == mine.groupIndex && $0.points > mine.points }
                .map { $0.points - mine.points }.min()
            score = (owner, tournamentID, mine.rank, mine.points, gap)
        }
    }
}

private struct CommunityComparison: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var health: HealthKitManager
    let friends: [SocialProfileCard]
    let isActive: Bool

    var body: some View {
        CommunityFriendsVsFriendsCard(
            currentUserID: session.profile.userID, currentDisplayName: session.profile.displayName,
            currentAvatarURL: session.profile.avatarURL, friends: friends,
            ownWorkouts: health.workouts, isActive: isActive
        )
    }
}

private struct CommunityFriendActivity: View {
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var session: AppSessionStore
    let friends: [SocialProfileCard]
    let isActive: Bool
    let refreshed: Date?
    @Environment(\.scenePhase) private var phase
    private struct WeekKey: Equatable {
        let owner: UUID
        let friends: Set<UUID>
        let start: Date
        let refresh: Date?
        let active: Bool
    }
    private struct WeekSummary {
        let key: WeekKey
        let counts: [Int]
        let people: Int
        let total: Int
    }
    @State private var summary: WeekSummary?

    var body: some View {
        if session.signedIn, session.profile.userID == social.currentUserID {
            let ids = Set(friends.map(\.userID))
            let now = Date()
            let start = Calendar.current.dateInterval(of: .weekOfYear, for: now)?.start ?? now
            let visible = social.feed.filter { ids.contains($0.actor.userID) }
            let key = WeekKey(owner: session.profile.userID, friends: ids, start: start,
                              refresh: refreshed, active: isActive && phase == .active)
            let recent = CommunityOverviewPolicy.recent(visible, date: { $0.activity.createdAt },
                session: { $0.activity.kind == "workout" ? $0.activity.workoutSessionID : nil })
            VStack(alignment: .leading, spacing: 16) {
                if let summary, summary.key.owner == key.owner, summary.key.start == start,
                   summary.key.friends == ids, summary.total > 0 {
                    sharedWeekSection(summary, start: start, now: now)
                }
                activitySection(recent)
            }
            .task(id: key) {
                guard key.active, !ids.isEmpty, refreshed != nil else { return }
                if let summary, summary.key == key { return }
                do {
                    let rows = try await SupabaseSocialService().sharedWorkoutDates(
                        owner: key.owner, friends: ids, since: start, through: now)
                    guard !Task.isCancelled, session.signedIn, session.profile.userID == key.owner,
                          social.currentUserID == key.owner else { return }
                    // Build the graph once per fetch. Reactions and comments redraw
                    // the feed without regrouping every workout or retaining raw rows.
                    let counts = CommunityOverviewPolicy.dailyCounts(rows.map(\.createdAt),
                        start: start, now: now, calendar: Calendar.current)
                    summary = WeekSummary(key: key, counts: counts,
                                          people: Set(rows.map(\.actorID)).count, total: counts.reduce(0, +))
                } catch {
                    if !Task.isCancelled { summary = nil }
                }
            }
        }
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private func sharedWeekSection(_ summary: WeekSummary, start: Date, now: Date) -> some View {
        let calendar = Calendar.current
        let counts = summary.counts
        let peak = max(counts.max() ?? 0, 1)
        let people = summary.people
        return VStack(alignment: .leading, spacing: 14) {
            Text(tr("Together this week", "Sammen denne uken"))
                .font(.system(.title2, design: .serif).weight(.medium)).accessibilityAddTraits(.isHeader)
            Text(tr("\(summary.total) \(summary.total == 1 ? "workout" : "workouts") shared by \(people) \(people == 1 ? "friend" : "friends")",
                    "\(summary.total) \(summary.total == 1 ? "økt" : "økter") delt av \(people) \(people == 1 ? "venn" : "venner")"))
                .font(.subheadline.weight(.medium))
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(0..<7, id: \.self) { offset in
                    let day = calendar.date(byAdding: .day, value: offset, to: start) ?? start
                    let count = counts[offset]
                    let today = calendar.isDate(day, inSameDayAs: now)
                    VStack(spacing: 7) {
                        Text(count > 0 ? count.formatted() : " ")
                            .font(.caption2.weight(.semibold)).monospacedDigit()
                        Capsule()
                            .fill(.white.opacity(0.12))
                            .frame(width: 9, height: 50)
                            .overlay(alignment: .bottom) {
                                if count > 0 {
                                    Capsule().fill(ATHLTHTrainDesign.paleGold)
                                        .frame(height: max(8, 50 * CGFloat(count) / CGFloat(peak)))
                                }
                            }
                        Text(day, format: .dateTime.weekday(.narrow))
                            .font(.caption.weight(today ? .bold : .regular))
                            .foregroundStyle(.white.opacity(today ? 1 : 0.72))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide)))
                    .accessibilityValue(Text(count, format: .number))
                    .accessibilityHidden(day > now)
                }
            }
        }
        .padding(18)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [CommunityReferenceStyle.ink, Color(red: 0.19, green: 0.23, blue: 0.30)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityIdentifier("athlth-community-week-summary")
    }

    private func activitySection(_ friendFeed: [SocialFeedItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                editorialHeading(tr("Activity", "Aktivitet"))
                Spacer()
                NavigationLink {
                    AnyView(SocialHubView(initialTab: .feed))
                } label: {
                    ATHLTHTrailingChevronLabel(title: tr("See all", "Se alle"))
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
                ForEach(friendFeed) { item in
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
}

enum CommunityOverviewPolicy {
    static func partitionPlanned<Item>(_ items: [Item], now: Date, date: (Item) -> Date?)
        -> (delayed: [Item], upcoming: [Item]) {
        var delayed: [(Date, Item)] = []
        var upcoming: [(Date, Item)] = []
        for item in items {
            guard let start = date(item) else { continue }
            if start < now { delayed.append((start, item)) }
            else { upcoming.append((start, item)) }
        }
        return (delayed.sorted { $0.0 > $1.0 }.map { $0.1 },
                upcoming.sorted { $0.0 < $1.0 }.map { $0.1 })
    }

    static func friendRank(score: Double, others: [Double]) -> Int {
        1 + others.filter { $0 > score }.count
    }

    static func nextGap(score: Double, others: [Double], lowerWins: Bool) -> Double? {
        others.map { lowerWins ? score - $0 : $0 - score }.filter { $0 > 0 }.min()
    }

    static func dailyCounts(_ dates: [Date], start: Date, now: Date, calendar: Calendar) -> [Int] {
        var counts = Array(repeating: 0, count: 7)
        for date in dates where date >= start && date <= now {
            if let day = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: date)).day,
               counts.indices.contains(day) {
                counts[day] += 1
            }
        }
        return counts
    }

    /// Keep three newest visible entries, collapsing shared sessions only
    /// after applying the account and mute filters.
    static func recent<Item>(_ items: [Item], date: (Item) -> Date, session: (Item) -> UUID?) -> [Item] {
        var result: [Item] = []
        for item in items {
            if let id = session(item), let index = result.firstIndex(where: { session($0) == id }) {
                guard date(item) > date(result[index]) else { continue }
                result.remove(at: index)
            }
            let index = result.firstIndex { date($0) < date(item) } ?? result.endIndex
            guard index < 3 else { continue }
            result.insert(item, at: index)
            if result.count > 3 { result.removeLast() }
        }
        return result
    }
}


private struct CommunityFriendRail: View {
    @EnvironmentObject private var realtime: ATHLTHRealtimeSocialStore
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    let friends: [SocialProfileCard]
    let isActive: Bool
    let refreshed: Date?

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        let owner = session.profile.userID
        let active = Set(friends.filter { realtime.currentUserID == owner && realtime.isTrainingNow($0.userID) }.map(\.userID))
        let ordered = friends.filter { active.contains($0.userID) } + friends.filter { !active.contains($0.userID) }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(tr("Friends", "Venner"))
                    .font(.system(.title2, design: .serif).weight(.medium))
                    .accessibilityAddTraits(.isHeader)
                if !active.isEmpty {
                    Text(tr("\(active.count) training", "\(active.count) trener nå"))
                        .font(.caption.weight(.semibold)).foregroundStyle(CommunityReferenceStyle.darkGold)
                        .accessibilityIdentifier("athlth-community-live-friends")
                }
                Spacer(minLength: 4)
                NavigationLink { AnyView(SocialHubView(initialTab: .feed)) } label: {
                    Label(tr("Feed", "Feed"), systemImage: "rectangle.stack")
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
            }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 10) {
                    NavigationLink { AnyView(SocialHubView(initialTab: .discover)) } label: {
                        VStack(spacing: 7) {
                            Image(systemName: "person.badge.plus").font(.title3)
                                .foregroundStyle(CommunityReferenceStyle.darkGold)
                                .frame(width: 58, height: 58)
                                .background(CommunityReferenceStyle.cream, in: Circle())
                                .overlay { Circle().strokeBorder(CommunityReferenceStyle.gold.opacity(0.55),
                                    style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
                            Text(tr("Add friend", "Legg til")).font(.caption.weight(.medium))
                        }.frame(width: 76)
                    }.accessibilityLabel(tr("Add friend", "Legg til venn"))
                    if friends.isEmpty {
                        NavigationLink { AnyView(SocialHubView(initialTab: .discover)) } label: {
                            Text(tr("Find friends to train with", "Finn noen å trene med"))
                                .font(.headline).multilineTextAlignment(.leading)
                                .frame(width: 172, alignment: .leading)
                                .frame(minHeight: 58)
                        }
                    }
                    ForEach(ordered, id: \.userID) { friend in
                        let training = active.contains(friend.userID)
                        NavigationLink { AnyView(FriendProfileView(userID: friend.userID)) } label: {
                            VStack(spacing: 7) {
                                ATHLTHSocialStatusAvatar(profile: friend, size: 54).frame(width: 58, height: 58)
                                Text(friend.resolvedName).font(.caption.weight(.medium)).lineLimit(1)
                                if training {
                                    if let live = realtime.sharedLiveWorkout(for: friend.userID, viewer: owner) {
                                        Text(live.title.isEmpty ? live.activity : live.title)
                                            .font(.caption2.bold()).lineLimit(2)
                                        if live.status == "paused" {
                                            Text(tr("Paused", "Pause")).font(.caption2)
                                        } else {
                                            Text(live.startedAt, style: .relative).font(.caption2).monospacedDigit()
                                        }
                                    } else {
                                        Text(tr("Training", "Trener nå")).font(.caption2.bold())
                                            .foregroundStyle(CommunityReferenceStyle.darkGold)
                                    }
                                }
                            }
                            .frame(width: 76)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }.padding(.vertical, 3)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: active)
            }.scrollIndicators(.hidden)
            .task(id: "\(owner)-\(isActive && phase == .active)-\(friends.isEmpty)-\(refreshed?.timeIntervalSince1970 ?? 0)") {
                guard isActive, phase == .active, session.signedIn, !friends.isEmpty else { return }
                await realtime.refreshTrainingNowUsers()
                guard !Task.isCancelled, session.profile.userID == owner,
                      friends.contains(where: { realtime.isTrainingNow($0.userID) }) else { return }
                await realtime.refreshVisibleLiveSessions()
            }
            if !friends.isEmpty {
                NavigationLink { AnyView(TrainTogetherMarketplaceView(openFriendsOnly: true)) } label: {
                    HStack {
                        Label(tr("Open workouts with friends", "Åpne venneøkter"), systemImage: "person.2.badge.plus")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .foregroundStyle(CommunityReferenceStyle.darkGold)
            }
        }
        .foregroundStyle(CommunityReferenceStyle.ink)
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-community-circle")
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
                    if let date = workout.coordinatedStartAt ?? workout.invitePayload?.workout.scheduledStart {
                        Text(date, format: .dateTime.weekday(.abbreviated).day().month().hour().minute())
                            .font(.subheadline).foregroundStyle(CommunityReferenceStyle.muted)
                        TimelineView(.periodic(from: .now, by: 60)) { tick in
                            if date > tick.date {
                                HStack(spacing: 4) {
                                    Text(ATHLTHLocalization.choose(english: "Starts in", norwegian: "Starter om"))
                                    Text(date, style: .relative)
                                }
                            } else {
                                Text(ATHLTHLocalization.choose(english: "Waiting to start", norwegian: "Venter på oppstart"))
                            }
                        }
                        .font(.caption.bold()).foregroundStyle(CommunityReferenceStyle.darkGold)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CommunityReferenceStyle.gold)
                    .accessibilityHidden(true)
            }
            if !participants.isEmpty {
                let confirmed = participants.filter { $0.state == .accepted || $0.state == .creator }
                if !confirmed.isEmpty {
                    HStack(spacing: 10) {
                        HStack(spacing: -8) {
                            ForEach(Array(confirmed.prefix(4))) { participant in
                                if let profile = social.profile(for: participant.userID) {
                                    SocialAvatar(profile: profile, size: 30)
                                        .overlay { Circle().strokeBorder(.white, lineWidth: 1.5) }
                                }
                            }
                        }.accessibilityHidden(true)
                        Text(ATHLTHLocalization.choose(english: "\(confirmed.count) confirmed", norwegian: "\(confirmed.count) bekreftet"))
                            .font(.subheadline.weight(.semibold))
                    }
                }
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(participants) { participant in
                            VStack(spacing: 4) {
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

    let nearby: Bool
    let onClose: (() -> Void)?
    @State private var requestedNearby = false
    @State private var showingAllClubs = false
    @State private var showingAllActivity = false

    init(showsNavigationBack: Bool = false, startInDiscovery: Bool = false, nearby: Bool = false,
         initialQuery: String = "", onClose: (() -> Void)? = nil) {
        self.nearby = nearby
        self.onClose = onClose
        self.showsNavigationBack = showsNavigationBack
        _discovery = State(initialValue: startInDiscovery || !initialQuery.isEmpty)
        _query = State(initialValue: initialQuery)
        _searchExpanded = State(initialValue: !initialQuery.isEmpty)
    }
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
    @State private var searchExpanded = false
    @State private var clubExit: ATHLTHClubExit.Request?
    @State private var notificationClub: CommunityGroupRecord?
    @State private var settingsClub: CommunityGroupRecord?
    @State private var membersClub: CommunityGroupRecord?
    @State private var captainClub: CommunityGroupRecord?
    @State private var matchClub: CommunityGroupRecord?
    @State private var eventsClub: CommunityGroupRecord?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
    @State private var matchRevision = 0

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
        let joined = groups.joinedGroupIDs
        return groups.groups.filter {
            joined.contains($0.id) || $0.creatorID == account
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func manages(_ club: CommunityGroupRecord) -> Bool {
        ATHLTHClubHubPolicy.manages(club, memberships: groups.ownMemberships,
                                    account: session.profile.userID)
    }

    private var managed: [CommunityGroupRecord] { memberships.filter(manages) }
    private var orderedMemberships: [CommunityGroupRecord] {
        ATHLTHClubHubPolicy.pinnedFirst(memberships, pinnedID: pinnedClubID)
    }
    private var activity: [CommunityGroupActivityRecord] {
        let ids = Set(memberships.map(\.id))
        return groups.communityActivity.filter { ids.contains($0.groupID) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private var discoveryPreview: [CommunityGroupRecord] {
        guard session.signedIn else { return [] }
        let candidates = ATHLTHClubHubPolicy.discovery(
            groups.groups, excluded: Set(memberships.map(\.id) + invites.map(\.groupID)),
            query: "", place: "", interest: .all
        )
        return Array(ATHLTHClubHubPolicy.ranked(candidates, preferred: preferredInterest,
            friendCreators: friendCreators, distances: distances)
            .prefix(ATHLTHClubHubPolicy.discoveryPreviewLimit(membershipCount: memberships.count)))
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
            VStack(alignment: .leading, spacing: 14) {
                if !showsNavigationBack || !adminRequests.isEmpty { hubActions }
                VStack(alignment: .leading, spacing: 0) {
                    ATHLTHClubMatchSpotlight(clubIDs: memberships.map(\.id), revision: matchRevision)
                    personalPage
                }
                if let error = groups.errorMessage, !error.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.circle")
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        Text(tr("Could not update clubs", "Kunne ikke oppdatere klubber"))
                            .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        Spacer(minLength: 0)
                        Button(tr("Retry", "Prøv igjen")) {
                            Task { await groups.refresh(force: true) }
                        }
                        .font(.caption.weight(.semibold))
                        .frame(minHeight: 44)
                    }
                    .padding(.horizontal, 12).athlthPlanCard(radius: 15)
                }
            }
            .padding(16)
            .frame(maxWidth: 920, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(ATHLTHPlanDesign.canvas)
        .accessibilityAction(named: Text(tr("Search clubs", "Søk i klubber"))) {
            discovery = true
            searchExpanded = true
        }
        .navigationTitle(tr("Clubs", "Klubber"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(showsNavigationBack ? .visible : .hidden, for: .navigationBar)
        .toolbar {
            if showsNavigationBack {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showCreate = true } label: {
                        Image(systemName: "plus").font(.headline)
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(tr("Create club", "Opprett klubb"))
                    .accessibilityIdentifier("athlth-create-club")
                }
            }
        }
        .sheet(isPresented: $discovery) {
            NavigationStack {
                ScrollView {
                    discoveryPage.padding(16).frame(maxWidth: 920)
                        .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .background(ATHLTHPlanDesign.canvas)
                .navigationTitle(tr("Discover clubs", "Oppdag klubber"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("Done", "Ferdig")) { discovery = false }
                    }
                }
            }
        }
        .navigationDestination(isPresented: $showingAllClubs) {
            ScrollView {
                membershipGrid(orderedMemberships)
                    .padding(16)
                    .frame(maxWidth: 920)
                    .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas)
            .navigationTitle(tr("Your clubs", "Dine klubber"))
            .toolbar(.visible, for: .navigationBar)
        }
        .navigationDestination(isPresented: $showingAllActivity) {
            ScrollView {
                LazyVStack(spacing: 9) {
                    ForEach(activity) { item in
                        activityRow(item)
                    }
                }
                .padding(16)
                .frame(maxWidth: 920)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas)
            .navigationTitle(tr("Club activity", "Klubbaktivitet"))
            .toolbar(.visible, for: .navigationBar)
        }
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
        .sheet(item: $notificationClub) { club in
            CommunityGroupNotificationSettingsView(group: club)
        }
        .navigationDestination(item: $settingsClub) { club in
            CommunityGroupSettingsView(group: club)
        }
        .navigationDestination(item: $membersClub) { club in
            CommunityGroupMembersView(group: club, managementMode: manages(club))
        }
        .navigationDestination(item: $captainClub) { club in
            ATHLTHClubCaptainsView(group: club)
        }
        .navigationDestination(item: $matchClub) { club in
            ATHLTHClubMatchHubView(initialClubID: club.id)
        }
        .navigationDestination(item: $eventsClub) { club in
            CommunityGroupDetailView(group: club, initialTab: .events)
        }
        .athlthClubExitSheet($clubExit)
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
            if nearby && !requestedNearby && session.signedIn {
                requestedNearby = true
                await locateNearbyClubs()
            }
            guard !Task.isCancelled else { return }
            await groups.refreshRecentChatActivity()
            await groups.refreshHomeUpcomingEvents()
        }
        .task(id: "\(session.profile.userID)-\(managed.map(\.id))") {
            if !managed.isEmpty { await reloadAdminRequests() }
        }
        .refreshable {
            await groups.refresh(force: true)
            if discovery && searchTerm.count >= 2 { await groups.search(searchTerm) }
            await groups.refreshRecentChatActivity(force: true)
            await groups.refreshHomeUpcomingEvents(force: true)
            await reloadAdminRequests()
            matchRevision += 1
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
            query = ""; place = ""; interest = .all; discovery = false; searchExpanded = false
            clubExit = nil; notificationClub = nil; settingsClub = nil; membersClub = nil; captainClub = nil; matchClub = nil; eventsClub = nil
            pinnedClubID = nil; preferredInterest = .all
            distances = [:]; locationNotice = nil; adminRequests = []
            busyGroup = nil; requestError = nil; loadingRequests = false
            showingAdministration = false; invitationClub = nil
            showingAllClubs = false; showingAllActivity = false
            reloadPreferences()
        }
        .accessibilityIdentifier("athlth-standalone-clubs-hub")
    }

    private var hubActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                if !showsNavigationBack { hubTitle.fixedSize(horizontal: true, vertical: false) }
                Spacer(minLength: 4)
                hubActionButtons
            }
            VStack(alignment: .leading, spacing: 8) {
                if !showsNavigationBack { hubTitle }
                HStack {
                    Spacer(minLength: 0)
                    hubActionButtons
                }
            }
        }
    }

    private var hubTitle: some View {
        Text(tr("Your clubs", "Dine klubber"))
            .font(.system(.largeTitle, design: .serif).weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .accessibilityAddTraits(.isHeader)
    }

    private var hubActionButtons: some View {
        HStack(spacing: 8) {
            if !adminRequests.isEmpty {
                Button { showingAdministration = true } label: {
                    Label("\(adminRequests.count)", systemImage: "person.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(minHeight: 44)
                }.buttonStyle(.plain)
                .accessibilityLabel(tr("Membership requests", "Medlemsforespørsler"))
            }
            if !showsNavigationBack {
                Button { showCreate = true } label: {
                    Label(tr("New club", "Ny klubb"), systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 13).frame(minHeight: 44)
                        .background(ATHLTHTheme.accentDeep, in: Capsule())
                }.buttonStyle(.plain)
                .accessibilityLabel(tr("Create club", "Opprett klubb"))
                .accessibilityIdentifier("athlth-create-club")
            }
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(width: 44, height: 44)
                        .background(ATHLTHPlanDesign.surface, in: Circle())
                }.buttonStyle(.plain)
                    .accessibilityLabel(tr("Close clubs", "Lukk klubber"))
            }
        }
    }

    private var personalPage: some View {
        let scheduled = upcomingEvents
        let previewClubs = ATHLTHClubHubPolicy.membershipPreview(orderedMemberships)
        let shownInCards = Set(previewClubs.compactMap { club in
            scheduled.first(where: { $0.groupID == club.id })?.id
        })
        let remainingEvents = scheduled.filter { !shownInCards.contains($0.id) }
        return VStack(alignment: .leading, spacing: 18) {
            if !invites.isEmpty {
                heading(tr("Invitations", "Invitasjoner"), "envelope")
                ForEach(invites, id: \.groupID) { invitation in invitationRow(invitation) }
            }
            if !requests.isEmpty {
                heading(tr("Pending requests", "Ventende forespørsler"), "clock")
                ForEach(requests, id: \.groupID) { request in
                    if let club = groups.group(for: request.groupID) {
                        clubRow(club, status: tr("Awaiting approval", "Venter på godkjenning"))
                    }
                }
            }
            if memberships.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("You have no clubs yet", "Du er ikke medlem av noen klubber ennå"))
                        .font(.headline)
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(tr("Create your own club or discover one that suits you.", "Opprett din egen klubb eller finn en som passer deg."))
                        .font(.subheadline).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16).athlthPlanCard(radius: 20)
            } else {
                membershipGrid(ATHLTHClubHubPolicy.membershipPreview(orderedMemberships))
                if memberships.count > ATHLTHClubHubPolicy.membershipPreviewLimit {
                    Button { showingAllClubs = true } label: {
                        HStack {
                            Text(tr("All clubs (\(memberships.count))", "Alle klubber (\(memberships.count))"))
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain)
                }
            }
            discoverySection
            if !remainingEvents.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    clubSectionTitle(tr("Coming up", "Kommende")).frame(minHeight: 44)
                    ForEach(remainingEvents) { event in
                        if let club = groups.group(for: event.groupID) {
                            NavigationLink {
                                CommunityGroupEventDetailView(group: club, event: event)
                            } label: {
                                HStack(spacing: 10) {
                                    clubArtwork(club, size: 34)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(event.title).font(.subheadline.weight(.semibold))
                                            .foregroundStyle(ATHLTHPlanDesign.ink).lineLimit(2)
                                        Text(club.name + " · " + event.startsAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk).lineLimit(2)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "chevron.right").font(.caption)
                                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                }.frame(minHeight: 50).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if event.id != remainingEvents.last?.id { Divider() }
                        }
                    }
                }.padding(.horizontal, 12).padding(.bottom, 4).athlthPlanCard(radius: 18)
            }
            if !activity.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        clubSectionTitle(tr("Latest activity", "Siste aktivitet"))
                        Spacer()
                        if activity.count > 3 {
                            Button(tr("See all", "Se alle")) { showingAllActivity = true }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                .frame(minHeight: 44)
                        }
                    }.frame(minHeight: 34)
                    ForEach(Array(activity.prefix(3))) { item in
                        activityRow(item)
                    }
                }
            }
        }
    }

    private func clubSectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(.title3, design: .serif).weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .accessibilityAddTraits(.isHeader)
    }

    private func membershipGrid(_ clubs: [CommunityGroupRecord]) -> some View {
        LazyVGrid(columns: dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : [GridItem(.adaptive(minimum: 285), spacing: 12)], spacing: 12) {
            ForEach(clubs) { club in
                membershipCard(club, featured: club.id == pinnedClubID)
            }
        }
    }

    // Club identity comes from the actual club photo and chosen theme.
    // All actions open existing destinations and need no extra fetches.
    private func membershipCard(_ club: CommunityGroupRecord, featured: Bool) -> some View {
        let accent = club.themeKey == nil ? ATHLTHPlanDesign.accent : club.clubTheme.emerald
        let unread = groups.unreadClubGroupIDs.contains(club.id)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 4) {
                NavigationLink { CommunityGroupDetailView(group: club) } label: {
                    HStack(alignment: .center, spacing: 12) {
                        clubArtwork(club, size: 70)
                            .overlay {
                                RoundedRectangle(cornerRadius: 17)
                                    .strokeBorder(accent.opacity(0.22), lineWidth: 1)
                                    .allowsHitTesting(false)
                            }
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 5) {
                                Text(club.name)
                                    .font(.system(.title3, design: .serif).weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                                if featured {
                                    Image(systemName: "pin.fill").font(.caption2)
                                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                        .accessibilityLabel(tr("Pinned", "Festet"))
                                }
                            }
                            Text(roleLabel(club))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(accent.opacity(0.12), in: Capsule())
                            if !club.locationName.isEmpty {
                                Label(club.locationName, systemImage: "mappin")
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                    .lineLimit(2)
                            }
                            if let members = groups.membersByGroup[club.id] {
                                Label(members.count == 1 ? tr("1 member", "1 medlem") :
                                        tr("\(members.count) members", "\(members.count) medlemmer"), systemImage: "person.2")
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-club-card-open")
                VStack(spacing: 2) {
                    membershipMenu(club)
                    if unread {
                        Circle().fill(ATHLTHPlanDesign.accent)
                            .frame(width: 7, height: 7)
                            .accessibilityLabel(tr("Unread messages", "Uleste meldinger"))
                    }
                }
            }
            if let event = upcomingEvents.first(where: { $0.groupID == club.id }) {
                NavigationLink {
                    CommunityGroupEventDetailView(group: club, event: event)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar").foregroundStyle(ATHLTHPlanDesign.accentInk)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.title).font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink).lineLimit(2)
                            Text(event.startsAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption2)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    clubQuickAction(tr("Club sessions", "Fellesøkter"), symbol: "calendar") { eventsClub = club }
                    clubQuickAction(tr("Matches", "Oppgjør"), symbol: "flag.checkered") { matchClub = club }
                }
                VStack(spacing: 6) {
                    clubQuickAction(tr("Club sessions", "Fellesøkter"), symbol: "calendar") { eventsClub = club }
                    clubQuickAction(tr("Matches", "Oppgjør"), symbol: "flag.checkered") { matchClub = club }
                }
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 22)
                .fill(ATHLTHPlanDesign.surface)
                .overlay {
                    RoundedRectangle(cornerRadius: 22)
                        .fill(LinearGradient(colors: [accent.opacity(featured ? 0.11 : 0.055), .clear],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(featured ? accent.opacity(0.65) : ATHLTHPlanDesign.outline.opacity(0.55),
                              lineWidth: featured ? 1.2 : 0.7)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.045), radius: 8, y: 3)
        .accessibilityIdentifier("athlth-club-membership-card")
    }

    private func clubQuickAction(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 13))
        }.buttonStyle(.plain)
    }

    private func clubArtwork(_ club: CommunityGroupRecord, size: CGFloat) -> some View {
        Group {
            if let image = club.imageURL ?? club.headerImageURL {
                ATHLTHArtworkImage(reference: image, fallbackAssetName: "CommunityClubsHero", maxPixelSize: size >= 64 ? 240 : 180)
                    .athlthBoundedFill()
            } else {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 19, weight: .medium)).foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ATHLTHPlanDesign.selectedSurface)
            }
        }.frame(width: size, height: size).clipped()
            .clipShape(RoundedRectangle(cornerRadius: size >= 64 ? 17 : 12))
            .accessibilityHidden(true)
    }

    private var discoverySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                discovery = true
                searchExpanded = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 18, weight: .medium))
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("Discover clubs", "Oppdag klubber"))
                            .font(.headline.weight(.semibold))
                        Text(tr("Find clubs by location and interest", "Finn klubber etter sted og interesse"))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.82))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.subheadline.weight(.medium))
                }
                .foregroundStyle(.white)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ATHLTHTheme.accentDeep, in: RoundedRectangle(cornerRadius: 20))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-discover-clubs")
            ForEach(discoveryPreview) { club in
                clubRow(club, status: club.joinMode == "approval" ?
                    tr("Approval required", "Krever godkjenning") : tr("Public club", "Offentlig klubb"))
            }
        }
    }

    @ViewBuilder
    private func activityRow(_ item: CommunityGroupActivityRecord) -> some View {
        if let club = groups.group(for: item.groupID) {
            NavigationLink { CommunityGroupDetailView(group: club, initialTab: .activities) } label: {
                HStack(spacing: 11) {
                    Image(systemName: ATHLTHClubActivityPresentation.icon(kind: item.kind))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 42, height: 42)
                        .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 13))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ATHLTHClubActivityPresentation.localizedHeadline(item.headline))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink).lineLimit(2)
                        Text(club.name + " · " + item.createdAt.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk).lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
                .athlthPlanCard(radius: 18)
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    private func roleLabel(_ club: CommunityGroupRecord) -> String {
        if club.creatorID == session.profile.userID { return tr("Owner", "Eier") }
        if manages(club) { return tr("Admin", "Administrator") }
        return tr("Member", "Medlem")
    }

    private func membershipMenu(_ club: CommunityGroupRecord) -> some View {
        Menu {
            Button(tr("Matches", "Oppgjør"), systemImage: "flag.checkered") { matchClub = club }
            Button(tr("Club sessions", "Fellesøkter"), systemImage: "calendar") { eventsClub = club }
            Divider()
            Button(pinnedClubID == club.id ? tr("Unpin club", "Løsne klubb") : tr("Pin club", "Fest klubb"),
                   systemImage: pinnedClubID == club.id ? "pin.slash" : "pin") { togglePinned(club) }
            if manages(club) {
                Button(tr("Invite members", "Inviter medlemmer"), systemImage: "person.badge.plus") { invitationClub = club }
                Button(tr("Club settings", "Klubbinnstillinger"), systemImage: "gearshape") {
                    settingsClub = club
                }
                Button(tr("Membership requests", "Medlemsforespørsler"), systemImage: "person.badge.key") {
                    showingAdministration = true
                }
            }
            Button(tr("Members", "Medlemmer"), systemImage: "person.2") { membersClub = club }
            Button(tr("Coaches", "Trenere"), systemImage: "shield") { captainClub = club }
            Button(tr("Notifications", "Varslinger"), systemImage: "bell") { notificationClub = club }
            Button(role: .destructive) { clubExit = .init(club: club, mode: .leave) } label: {
                Label(tr("Leave club", "Forlat klubben"), systemImage: "rectangle.portrait.and.arrow.right")
            }
            if club.creatorID == session.profile.userID {
                Button(role: .destructive) { clubExit = .init(club: club, mode: .delete) } label: {
                    Label(tr("Delete club", "Slett klubben"), systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis").font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .frame(width: 34, height: 34)
                .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                .frame(width: 44, height: 44)
        }.accessibilityLabel(tr("Club actions", "Klubbhandlinger"))
    }

    private var discoveryPage: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                heading(tr("Discover clubs", "Oppdag klubber"), "magnifyingglass")
                Spacer()
                Button { searchExpanded.toggle() } label: {
                    Image(systemName: "magnifyingglass").frame(width: 44, height: 44)
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }.buttonStyle(.plain).accessibilityLabel(tr("Search", "Søk"))
            }
            if searchExpanded || !query.isEmpty || !place.isEmpty {
            VStack(spacing: 9) {
                searchField(tr("Search name or interest", "Søk på navn eller interesse"),
                            symbol: "magnifyingglass", text: $query)
                searchField(tr("City or area", "By eller nærområde"),
                            symbol: "mappin.and.ellipse", text: $place)
                Text(tr("Search by a club’s registered location. No GPS access needed.",
                        "Søk etter klubbens registrerte sted. Krever ikke posisjonstilgang."))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12).athlthPlanCard()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(CommunityInterest.allCases) { item in
                        Button { interest = item } label: {
                            Label(item.title, systemImage: item.symbol)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12).frame(minHeight: 40)
                                .foregroundStyle(interest == item ? Color.white : ATHLTHPlanDesign.accentInk)
                                .background(interest == item ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.selectedSurface,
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
                .tint(ATHLTHPlanDesign.accentInk)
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
                    Text(locationNotice).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }.padding(12).athlthPlanCard()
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
                                .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        if friendCreators.contains(club.creatorID) {
                            Label(tr("Created by a mutual friend", "Opprettet av en gjensidig venn"),
                                  systemImage: "person.2")
                                .font(.caption).foregroundStyle(ATHLTHPlanDesign.accentInk)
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
                    Text(requestError).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Button(tr("Retry", "Prøv igjen")) { Task { await reloadAdminRequests() } }
                } else if adminRequests.isEmpty && !loadingRequests {
                    empty(tr("No pending requests", "Ingen ventende forespørsler"),
                          tr("New membership requests appear here.", "Nye medlemsforespørsler vises her."))
                }
                ForEach(adminRequests, id: \.self) { request in
                    if let club = managed.first(where: { $0.id == request.groupID }) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(club.name).font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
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
                        }.padding(12).athlthPlanCard()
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
                    }.padding(12).athlthPlanCard()
                }
            }.padding(18)
        }
        .background(ATHLTHPlanDesign.canvas)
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
            Image(systemName: symbol).foregroundStyle(ATHLTHPlanDesign.accentInk)
            TextField(placeholder, text: text).autocorrectionDisabled()
            if !text.wrappedValue.isEmpty {
                Button { text.wrappedValue = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }.buttonStyle(.plain)
            }
        }
        .padding(11)
        .background(ATHLTHPlanDesign.canvas, in: RoundedRectangle(cornerRadius: 12))
    }

    private func clubRow(_ club: CommunityGroupRecord, status: String) -> some View {
        NavigationLink {
            CommunityGroupDetailView(group: club)
        } label: {
            HStack(spacing: 12) {
                Group {
                    if let artwork = club.imageURL ?? club.headerImageURL {
                        ATHLTHArtworkImage(reference: artwork, fallbackAssetName: "CommunityClubsHero", maxPixelSize: 240)
                            .athlthBoundedFill()
                    } else {
                        Image(systemName: "shield.lefthalf.filled")
                            .font(.title2).foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(ATHLTHPlanDesign.selectedSurface)
                    }
                }.frame(width: 70, height: 70).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 4) {
                    Text(club.name).font(.headline).foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(status).font(.caption.weight(.medium)).foregroundStyle(ATHLTHPlanDesign.accentInk)
                    if !club.locationName.isEmpty {
                        Label(club.locationName, systemImage: "mappin")
                            .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    if !club.summary.isEmpty {
                        Text(club.summary).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(ATHLTHPlanDesign.accentInk)
            }.padding(12).athlthPlanCard(radius: 16)
        }.buttonStyle(.plain)
    }

    private func invitationRow(_ invitation: CommunityGroupInviteRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(groups.group(for: invitation.groupID)?.name ?? tr("Club invitation", "Klubbinvitasjon"))
                .font(.headline).foregroundStyle(ATHLTHPlanDesign.ink)
            HStack {
                Button { respond(invitation, accept: false) } label: {
                    actionLabel(tr("Decline", "Avslå"), "xmark")
                }.buttonStyle(.plain)
                Button { respond(invitation, accept: true) } label: {
                    actionLabel(tr("Accept", "Godta"), "checkmark")
                }.buttonStyle(.plain)
            }.disabled(busyGroup != nil)
        }
        .padding(12).athlthPlanCard()
    }

    private func heading(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.headline).foregroundStyle(ATHLTHPlanDesign.ink)
    }

    private func actionLabel(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 13))
    }

    private func empty(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.ink)
            Text(detail).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }.padding(15).athlthPlanCard()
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
    static let membershipPreviewLimit = 3

    static func discoveryPreviewLimit(membershipCount: Int) -> Int {
        min(2, max(0, membershipPreviewLimit - max(0, membershipCount)))
    }

    static func membershipPreview(_ ordered: [CommunityGroupRecord]) -> [CommunityGroupRecord] {
        Array(ordered.prefix(membershipPreviewLimit))
    }

    static func pinnedFirst(_ clubs: [CommunityGroupRecord], pinnedID: UUID?) -> [CommunityGroupRecord] {
        guard let pinnedID, let pinned = clubs.first(where: { $0.id == pinnedID }) else { return clubs }
        return [pinned] + clubs.filter { $0.id != pinnedID }
    }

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


// MARK: - Inter-club match invitations. Acceptance is not a scored result.
struct ATHLTHClubMatchProposal: Decodable, Identifiable {
    let id: UUID
    let challengerClubID: UUID
    let opponentClubID: UUID
    let challengerName: String
    let opponentName: String
    let title: String
    let format: String
    let startsAt: Date
    let endsAt: Date
    let status: String
    let aggregation: String
    let metric: String
    let teamSize: Int
    let exerciseID: UUID?
    let registrationDeadline: Date?
    let lineupDeadline: Date?
    let selectionMode: String?
    let shortTeamPolicy: String?
    let minimumTeamSize: Int?
    let scheduleState: String?
    let yellowCards: Bool?
    let captainDouble: Bool?
    let absencePercent: Int?
    let mvpPoints: Int?
    let seriesID: UUID?
    let seriesTitle: String?
    let roundNumber: Int?
    let roundCount: Int?
    let arenaTemplateID: UUID?
    let arenaTemplateTitle: String?
    let weightReps: Int?
    let weightBasis: String?
    var measurementDetail: String? {
        if let arenaTemplateTitle { return arenaTemplateTitle }
        if let weightReps, metric == "weight" {
            let basis = weightBasis == "kilogramsPerHand" ? ATHLTHLocalization.choose(english: "per hand", norwegian: "per hånd") : weightBasis == "machineStackKilograms" ? "vektmagasin" : ATHLTHLocalization.choose(english: "total weight", norwegian: "totalvekt")
            return ATHLTHLocalization.choose(english: "Heaviest lift · \(weightReps) reps · \(basis) · one attempt", norwegian: "Tyngste løft · \(weightReps) reps · \(basis) · ett forsøk")
        }
        return nil
    }
    static let selectionColumns = "id,challenger_club_id,opponent_club_id,challenger_name,opponent_name,title,format,starts_at,ends_at,status,aggregation,metric,team_size,exercise_id,registration_deadline,lineup_deadline,selection_mode,short_team_policy,minimum_team_size,schedule_state,yellow_cards,captain_double,absence_percent,mvp_points,series_id,series_title,round_number,round_count,arena_template_id,arena_template_title,weight_reps,weight_basis"
    var pointsMode: Bool { aggregation == "points" }
    var registrationCloses: Date { registrationDeadline ?? startsAt }
    var lineupCloses: Date { lineupDeadline ?? startsAt }
    var minimumPlayers: Int { minimumTeamSize ?? teamSize }

    enum CodingKeys: String, CodingKey {
        case registrationDeadline = "registration_deadline"
        case lineupDeadline = "lineup_deadline"
        case selectionMode = "selection_mode"
        case shortTeamPolicy = "short_team_policy"
        case minimumTeamSize = "minimum_team_size"
        case scheduleState = "schedule_state"
        case yellowCards = "yellow_cards"
        case captainDouble = "captain_double"
        case absencePercent = "absence_percent"
        case mvpPoints = "mvp_points"
        case seriesID = "series_id"
        case seriesTitle = "series_title"
        case roundNumber = "round_number"
        case roundCount = "round_count"
        case arenaTemplateID = "arena_template_id"
        case arenaTemplateTitle = "arena_template_title"
        case weightReps = "weight_reps"
        case weightBasis = "weight_basis"
        case id, title, format, status, aggregation, metric
        case teamSize = "team_size"
        case exerciseID = "exercise_id"
        case challengerClubID = "challenger_club_id"
        case opponentClubID = "opponent_club_id"
        case challengerName = "challenger_name"
        case opponentName = "opponent_name"
        case startsAt = "starts_at"
        case endsAt = "ends_at"
    }
}

private struct ATHLTHClubMatchCreateParams: Encodable {
    let p_challenger: UUID
    let p_opponent: UUID
    let p_title: String
    let p_format: String
    let p_starts_at: Date
    let p_ends_at: Date
    let p_aggregation: String
    let p_metric: String
    let p_team_size: Int
    let p_exercise: UUID?
    let p_registration_deadline: Date
    let p_lineup_deadline: Date
    let p_selection_mode: String
    let p_short_team_policy: String
    let p_minimum_team_size: Int
    let p_yellow_cards: Bool
    let p_captain_double: Bool
    let p_absence_percent: Int
    let p_mvp_points: Int
    let p_template: UUID?
    let p_weight_reps: Int
    let p_weight_basis: String

    enum CodingKeys: String, CodingKey {
        case p_registration_deadline, p_lineup_deadline, p_selection_mode, p_short_team_policy, p_minimum_team_size
        case p_yellow_cards, p_captain_double, p_absence_percent, p_mvp_points
        case p_template, p_weight_reps, p_weight_basis
        case p_challenger, p_opponent, p_title, p_format, p_starts_at, p_ends_at
        case p_aggregation, p_metric, p_team_size, p_exercise
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_challenger, forKey: .p_challenger)
        try c.encode(p_opponent, forKey: .p_opponent)
        try c.encode(p_title, forKey: .p_title)
        try c.encode(p_format, forKey: .p_format)
        try c.encode(p_starts_at, forKey: .p_starts_at)
        try c.encode(p_ends_at, forKey: .p_ends_at)
        try c.encode(p_aggregation, forKey: .p_aggregation)
        try c.encode(p_metric, forKey: .p_metric)
        try c.encode(p_team_size, forKey: .p_team_size)
        try c.encode(p_exercise, forKey: .p_exercise)
        try c.encode(p_registration_deadline, forKey: .p_registration_deadline)
        try c.encode(p_lineup_deadline, forKey: .p_lineup_deadline)
        try c.encode(p_selection_mode, forKey: .p_selection_mode)
        try c.encode(p_short_team_policy, forKey: .p_short_team_policy)
        try c.encode(p_minimum_team_size, forKey: .p_minimum_team_size)
        try c.encode(p_yellow_cards, forKey: .p_yellow_cards)
        try c.encode(p_captain_double, forKey: .p_captain_double)
        try c.encode(p_absence_percent, forKey: .p_absence_percent)
        try c.encode(p_mvp_points, forKey: .p_mvp_points)
        try c.encode(p_template, forKey: .p_template)
        try c.encode(p_weight_reps, forKey: .p_weight_reps)
        try c.encode(p_weight_basis, forKey: .p_weight_basis)
    }
}

private struct ATHLTHClubMatchResponseParams: Encodable {
    let p_match: UUID
    let p_decision: String
}

struct ATHLTHClubMatchHubView: View {
    let initialClubID: UUID?
    /// Set when an administrator arrives from «Challenge another club».
    var createOnAppear = false
    @State private var didOpenCreate = false
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @State private var proposals: [ATHLTHClubMatchProposal] = []
    @State private var showingCreate = false
    @State private var source: UUID?
    @State private var opponent: UUID?
    @State private var search = ""
    @State private var title = ""
    @State private var format = "team"
    @State private var aggregation = "average"
    @State private var metric = "repetitions"
    @State private var teamSize = 3
    @State private var registrationDeadline = Date().addingTimeInterval(86400)
    @State private var lineupDeadline = Date().addingTimeInterval(2 * 86400)
    @State private var selectionMode = "manual"
    @State private var shortTeamPolicy = "cancel"
    @State private var minimumTeamSize = 2
    @State private var yellowCards = false
    @State private var captainDouble = false
    @State private var absencePercent = 0
    @State private var mvpPoints = 0
    @State private var exerciseID: UUID?
    @State private var arenaTemplateID: UUID?
    @State private var weightReps = 1
    @State private var weightBasis = "totalKilograms"
    @State private var firstRoundTitle = ""
    @State private var extraRounds: [ATHLTHClubRoundDraft] = []
    @State private var startsAt = Date().addingTimeInterval(86400)
    @State private var endsAt = Date().addingTimeInterval(8 * 86400)
    @State private var loading = false
    @State private var saving = false
    @State private var error: String?
    @State private var creationError: String?
    @State private var searchLoading = false

    private var manageable: [CommunityGroupRecord] {
        guard session.signedIn else { return [] }
        return groups.groups.filter { $0.visibility == "public" && groups.canManage($0) &&
            (initialClubID == nil || $0.id == initialClubID) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    private var opponents: [CommunityGroupRecord] {
        var seen = Set<UUID>()
        return (groups.groups + groups.searchResults).filter {
            $0.visibility == "public" && $0.id != source && seen.insert($0.id).inserted &&
                ATHLTHCommunityDiscoveryPolicy.matches(search, in: [$0.name, $0.locationName])
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func startNewProposal() {
        source = manageable.first(where: { $0.id == initialClubID })?.id ?? manageable.first?.id
        opponent = nil; search = ""; title = ""; creationError = nil
        aggregation = "average"; metric = "repetitions"; teamSize = 3; exerciseID = nil
        registrationDeadline = Date().addingTimeInterval(86400)
        lineupDeadline = Date().addingTimeInterval(2 * 86400)
        startsAt = Date().addingTimeInterval(3 * 86400)
        endsAt = Date().addingTimeInterval(10 * 86400)
        selectionMode = "manual"; shortTeamPolicy = "cancel"; minimumTeamSize = 2
        yellowCards = false; captainDouble = false; absencePercent = 0; mvpPoints = 0
        firstRoundTitle = ""; extraRounds = []; arenaTemplateID = nil; weightReps = 1; weightBasis = "totalKilograms"
        showingCreate = true
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                ATHLTHClubHero(
                    kicker: "ATHLTH Arena",
                    title: tr("Club vs club", "Klubb mot klubb"),
                    subtitle: tr("Agree on a shared challenge with another club. Both administrators must approve before planning the competition.",
                                 "Avtal en felles utfordring med en annen klubb. Begge klubbenes administratorer må godkjenne før konkurransen planlegges.")
                ) {
                    if !manageable.isEmpty {
                        Button {
                            startNewProposal()
                        } label: {
                            ATHLTHClubCapsuleLabel(title: tr("Challenge a club", "Utfordre en klubb"),
                                                   symbol: "plus", style: .onDark)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 6)
                    }
                }
                if loading { ProgressView().frame(maxWidth: .infinity) }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Button(tr("Retry", "Prøv igjen")) { Task { await reload() } }
                } else if !loading && proposals.isEmpty {
                    ContentUnavailableView(tr("No club match proposals", "Ingen klubboppgjør ennå"),
                        systemImage: "shield",
                        description: Text(tr("Agreed challenges will appear here.", "Forslag og avtalte utfordringer vises her.")))
                }
                ForEach(displayProposals) { proposal in
                    if let seriesID = proposal.seriesID {
                        seriesCard(proposals.filter { $0.seriesID == seriesID }
                            .sorted { ($0.roundNumber ?? 0) < ($1.roundNumber ?? 0) })
                    } else {
                        proposalCard(proposal)
                    }
                }
                NavigationLink {
                    ATHLTHClubSeasonOverview(initialClubID: initialClubID)
                } label: {
                    ATHLTHClubLinkRow(symbol: "chart.bar.xaxis",
                                      title: tr("Club statistics", "Klubbstatistikk"),
                                      subtitle: tr("History and season overview", "Historikk og sesongoversikt"))
                }.buttonStyle(.plain)
                NavigationLink {
                    ATHLTHClubPlayerStatisticsView(initialClubID: initialClubID)
                } label: {
                    ATHLTHClubLinkRow(symbol: "person.3.sequence.fill",
                                      title: tr("Player statistics", "Spillerstatistikk"),
                                      subtitle: tr("Matches, no-shows, captaincies and bonus",
                                                   "Deltakelse, stryk, kapteinsroller og bonus"))
                }.buttonStyle(.plain)
            }.padding(16).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(tr("Club vs club", "Klubb mot klubb"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: session.profile.userID) {
            if createOnAppear && !didOpenCreate && !manageable.isEmpty {
                didOpenCreate = true
                startNewProposal()
            }
            await reload()
        }
        .onChange(of: session.profile.userID) { _, _ in
            proposals = []; showingCreate = false; source = nil; opponent = nil
            search = ""; title = ""; error = nil; creationError = nil
        }
        .refreshable { await reload() }
        .sheet(isPresented: $showingCreate) {
            NavigationStack { createPage }
        }
    }

    private var displayProposals: [ATHLTHClubMatchProposal] {
        var seen = Set<UUID>()
        return proposals.filter { item in
            guard let seriesID = item.seriesID else { return true }
            return seen.insert(seriesID).inserted
        }
    }

    private func side(_ id: UUID, _ name: String) -> ATHLTHClubVersusRow.Side {
        let club = (groups.groups + groups.searchResults).first { $0.id == id }
        return .init(name: name, imageURL: club?.imageURL, themeKey: club?.themeKey, readyCount: nil)
    }

    private func seriesCard(_ rounds: [ATHLTHClubMatchProposal]) -> some View {
        VStack(spacing: 0) {
            if let first = rounds.first {
                ATHLTHClubFixtureCover(
                    kicker: tr("\(first.roundCount ?? rounds.count) exercises", "\(first.roundCount ?? rounds.count) øvelser"),
                    status: statusTitle(first.status),
                    left: side(first.challengerClubID, first.challengerName),
                    right: side(first.opponentClubID, first.opponentName),
                    title: first.seriesTitle ?? first.title
                )
                VStack(alignment: .leading, spacing: 12) {
                    if let seriesID = first.seriesID, first.status == "accepted" {
                        NavigationLink {
                            ATHLTHClubSeriesOverview(seriesID: seriesID, rounds: rounds)
                        } label: {
                            ATHLTHClubCapsuleLabel(title: tr("Overall score and results", "Samlet oppgjør og resultater"),
                                                   symbol: "trophy")
                        }.buttonStyle(.plain)
                    }
                    if rounds.count != first.roundCount {
                        Text("Ikke alle rundene er lastet inn. Oppdater før du godkjenner.")
                            .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    ForEach(rounds) { round in
                        roundBlock(round)
                    }
                    if first.status == "pending" && manageable.contains(where: { $0.id == first.opponentClubID }) {
                        VStack(spacing: 4) {
                            Button { Task { await respond(first, decision: "accepted") } } label: {
                                ATHLTHClubCapsuleLabel(title: tr("Approve all exercises", "Godkjenn alle øvelser"),
                                                       symbol: "checkmark")
                            }
                            .buttonStyle(.plain)
                            .disabled(rounds.count != first.roundCount || first.registrationCloses <= Date())
                            Button(tr("Decline the match", "Avslå oppgjør"), role: .destructive) {
                                Task { await respond(first, decision: "declined") }
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                        }.disabled(saving)
                    }
                    if first.status == "pending" && manageable.contains(where: { $0.id == first.challengerClubID }) {
                        Button(tr("Withdraw the match", "Trekk oppgjør"), role: .destructive) {
                            Task { await respond(first, decision: "cancelled") }
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .disabled(saving)
                    }
                }
                .padding(16)
            }
        }
        .athlthPlanCard(radius: 24)
    }

    private func roundBlock(_ round: ATHLTHClubMatchProposal) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ATHLTHClubKicker(text: tr("Round \(round.roundNumber ?? 1)", "Runde \(round.roundNumber ?? 1)"))
            Text(round.title)
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            facts(round)
            if round.status == "accepted" {
                NavigationLink {
                    ATHLTHClubMatchLobbyView(proposal: round)
                } label: {
                    ATHLTHClubCapsuleLabel(title: tr("Lobby and teams", "Lobby og lag"),
                                           symbol: "person.3.fill", style: .soft)
                }.buttonStyle(.plain)
                NavigationLink {
                    ATHLTHClubSpectatorView(proposal: round)
                } label: {
                    ATHLTHClubCapsuleLabel(title: tr("Live and results", "Live og resultater"),
                                           symbol: "dot.radiowaves.left.and.right", style: .soft)
                }.buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(ATHLTHPlanDesign.ink.opacity(0.035), in: .rect(cornerRadius: 18))
    }

    /// Scoring, teams, deadlines and extra rules for one exercise.
    private func facts(_ item: ATHLTHClubMatchProposal) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                ATHLTHClubFactRow(title: tr("Scoring", "Poeng"),
                                  value: ATHLTHClubScoringRule.label(item.aggregation, metric: item.metric))
                Divider()
                ATHLTHClubFactRow(title: tr("Teams", "Lag"),
                                  value: tr("\(item.teamSize) per club", "\(item.teamSize) per klubb"))
                if let detail = item.measurementDetail {
                    Divider()
                    ATHLTHClubFactRow(title: tr("Measured", "Måling"), value: detail)
                }
                if item.registrationDeadline != nil {
                    Divider()
                    ATHLTHClubFactRow(title: tr("Sign-up", "Påmelding"), value: moment(item.registrationCloses))
                    Divider()
                    ATHLTHClubFactRow(title: tr("Team ready", "Lag klart"), value: moment(item.lineupCloses))
                    Divider()
                    ATHLTHClubFactRow(title: tr("Selection", "Uttak"),
                                      value: item.selectionMode == "automatic"
                                        ? tr("Automatic", "Automatisk") : tr("Coach picks", "Trener velger"))
                    Divider()
                    ATHLTHClubFactRow(title: tr("Short team", "Få deltakere"),
                                      value: ATHLTHClubSchedulePolicy.label(item.shortTeamPolicy))
                }
                Divider()
                ATHLTHClubFactRow(title: "Start", value: moment(item.startsAt))
                Divider()
                ATHLTHClubFactRow(title: tr("End", "Slutt"), value: moment(item.endsAt))
            }
            rules(item)
            if item.scheduleState == "cancelled" {
                Label(tr("Called off", "Avlyst"), systemImage: "calendar.badge.exclamationmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
            }
        }
    }

    @ViewBuilder
    private func rules(_ item: ATHLTHClubMatchProposal) -> some View {
        let points = item.pointsMode
        let yellow = item.yellowCards == true || (item.absencePercent ?? 0) > 0
        if points || yellow || item.captainDouble == true || (item.mvpPoints ?? 0) > 0 {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { ruleChips(item) }
                VStack(alignment: .leading, spacing: 8) { ruleChips(item) }
            }
        }
    }

    @ViewBuilder
    private func ruleChips(_ item: ATHLTHClubMatchProposal) -> some View {
        if item.pointsMode {
            ATHLTHClubRuleChip(text: tr("Point duels", "Poengdueller"), symbol: "flag.2.crossed.fill")
        }
        if item.yellowCards == true {
            ATHLTHClubRuleChip(text: tr("Yellow card −1 / −2", "Gult kort −1 / −2"), symbol: "rectangle.portrait.fill")
        } else if (item.absencePercent ?? 0) > 0 {
            ATHLTHClubRuleChip(text: tr("Yellow card \(item.absencePercent ?? 0)%", "Gult kort \(item.absencePercent ?? 0) %"),
                               symbol: "rectangle.portrait.fill")
        }
        if item.captainDouble == true {
            ATHLTHClubRuleChip(text: tr("Captain counts double", "Kaptein teller dobbelt"), symbol: "c.circle.fill")
        }
        if (item.mvpPoints ?? 0) > 0 {
            ATHLTHClubRuleChip(text: tr("MVP +\(item.mvpPoints ?? 0)", "Beste spiller +\(item.mvpPoints ?? 0)"),
                               symbol: "star.fill")
        }
    }

    private func moment(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }

    private func proposalCard(_ proposal: ATHLTHClubMatchProposal) -> some View {
        VStack(spacing: 0) {
            ATHLTHClubFixtureCover(
                kicker: formatTitle(proposal.format),
                status: statusTitle(proposal.status),
                left: side(proposal.challengerClubID, proposal.challengerName),
                right: side(proposal.opponentClubID, proposal.opponentName),
                title: proposal.title
            )
            VStack(spacing: 10) {
                facts(proposal)
                if proposal.status == "pending" && manageable.contains(where: { $0.id == proposal.opponentClubID }) {
                    VStack(spacing: 4) {
                        Button { Task { await respond(proposal, decision: "accepted") } } label: {
                            ATHLTHClubCapsuleLabel(title: tr("Approve", "Godkjenn"), symbol: "checkmark")
                        }
                        .buttonStyle(.plain)
                        .disabled(proposal.startsAt <= Date())
                        Button(tr("Decline", "Avslå"), role: .destructive) {
                            Task { await respond(proposal, decision: "declined") }
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                    }.disabled(saving)
                }
                if proposal.status == "pending" && manageable.contains(where: { $0.id == proposal.challengerClubID }) {
                    Button(tr("Withdraw proposal", "Trekk forslag"), role: .destructive) {
                        Task { await respond(proposal, decision: "cancelled") }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
                    .disabled(saving)
                }
                if proposal.status == "accepted" {
                    NavigationLink {
                        ATHLTHClubMatchLobbyView(proposal: proposal)
                    } label: {
                        ATHLTHClubCapsuleLabel(title: tr("Lobby and teams", "Lobby og lag"),
                                               symbol: "person.3.fill")
                    }.buttonStyle(.plain)
                    NavigationLink {
                        ATHLTHClubSpectatorView(proposal: proposal)
                    } label: {
                        ATHLTHClubCapsuleLabel(title: tr("Live and results", "Live og resultater"),
                                               symbol: "dot.radiowaves.left.and.right", style: .soft)
                    }.buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .athlthPlanCard(radius: 24)
    }

    private var createPage: some View {
        Form {
            Section(tr("Clubs", "Klubber")) {
                Picker(tr("Your club", "Din klubb"), selection: $source) {
                    Text(tr("Choose club", "Velg klubb")).tag(UUID?.none)
                    ForEach(manageable) { club in Text(club.name).tag(Optional(club.id)) }
                }
                .onChange(of: source) { _, _ in opponent = nil }
                TextField(tr("Search public clubs", "Søk etter offentlige klubber"), text: $search)
                if searchLoading { ProgressView() }
                Picker(tr("Opponent", "Motstander"), selection: $opponent) {
                    Text(tr("Choose opponent", "Velg motstander")).tag(UUID?.none)
                    ForEach(opponents) { club in Text(club.name).tag(Optional(club.id)) }
                }
            }
            Section(tr("Proposal", "Forslag")) {
                TextField(tr("Competition name", "Navn på oppgjøret"), text: $title)
                Picker(tr("Format", "Format"), selection: $format) {
                    Text(tr("Team competition", "Lagkonkurranse")).tag("team")
                    Text(tr("League", "Liga")).tag("league")
                    Text(tr("Cup", "Cup")).tag("cup")
                }
                Picker(tr("Scoring", "Resultatberegning"), selection: $aggregation) {
                    Text(tr("Average", "Gjennomsnitt")).tag("average")
                    Text(tr("Total", "Totalt")).tag("total")
                    Text(tr("Best individual result", "Beste enkeltresultat")).tag("best")
                    Text("Poengdueller").tag("points")
                }
                if aggregation == "points" {
                    Toggle("Gult kort ved uteblitt resultat", isOn: $yellowCards)
                    Toggle("Kapteinens poeng teller dobbelt", isOn: $captainDouble)
                    Picker("Rundens beste spiller", selection: $mvpPoints) {
                        Text("Av").tag(0)
                        ForEach(1...3, id: \.self) { points in Text(ATHLTHLocalization.choose(english: "+\(points) pts", norwegian: "+\(points) p")).tag(points) }
                    }
                    if mvpPoints > 0 {
                        Text("Beste godkjente måling i oppgjøret får bonus. Ved lik prestasjon deles bonusen likt, uavhengig av kapteinsrollen.")
                            .font(.footnote)
                    }
                    Text("Spillerplass mot samme spillerplass: seier 1 poeng, uavgjort ½. Kaptein kan få dobbelt. Ved gult kort trekkes 1 poeng, eller 2 for kapteinen. Uteblitt eller underkjent resultat gir ingen duellpoeng.")
                        .font(.footnote)
                } else {
                    Picker("Gult kort · resultatjustering", selection: $absencePercent) {
                        Text("Av").tag(0)
                        ForEach([1, 2, 5, 10, 15, 20, 25], id: \.self) { percent in Text("\(percent) %").tag(percent) }
                    }
                    if absencePercent > 0 {
                        Text(ATHLTHLocalization.choose(english: "Per absent athlete: +\(absencePercent)% on time or −\(absencePercent)% on weight, distance and repetitions. A captain doubles the penalty. Max 100% in total.", norwegian: "Per uteblitt utøver: +\(absencePercent) % på tid eller −\(absencePercent) % på vekt, distanse og repetisjoner. Kaptein gir dobbelt trekk. Maks 100 % samlet."))
                            .font(.footnote)
                        Text("Målt prestasjon beholdes; kun klubbresultatet justeres. En uteblitt tid kan aldri bli null sekunder.")
                            .font(.footnote)
                    }
                }
                Picker(tr("Metric", "Måling"), selection: $metric) {
                    Text(tr("Time (lowest wins)", "Tid (lavest vinner)")).tag("time")
                    Text(tr("Repetitions", "Repetisjoner")).tag("repetitions")
                    Text(tr("Distance", "Distanse")).tag("distance")
                    Text(tr("Weight", "Vekt")).tag("weight")
                }
                Stepper(tr("\(teamSize) athletes per team", "\(teamSize) utøvere per lag"),
                        value: $teamSize, in: 2...20)
                ATHLTHClubMeasurementSelection(metric: metric, exercise: $exerciseID, template: $arenaTemplateID,
                    weightReps: $weightReps, weightBasis: $weightBasis)
            }
            Section("Tidslinje og laguttak") {
                DatePicker("Påmeldingsfrist", selection: $registrationDeadline, in: Date()...)
                DatePicker("Frist for godkjent lag", selection: $lineupDeadline, in: registrationDeadline...)
                DatePicker("Planlagt start", selection: $startsAt, in: lineupDeadline...)
                DatePicker("Slutt", selection: $endsAt, in: startsAt...)
                Picker("Laguttak", selection: $selectionMode) {
                    Text("Treneren velger").tag("manual")
                    Text("Automatisk ved påmeldingsfrist").tag("automatic")
                }
                Text("Sett av tid mellom fristene. Automatisk uttak krever uttrykkelig samtykke. Arena-regler og klarstatus må fortsatt godkjennes.")
                    .font(.footnote)
            }
            Section("Hvis laget ikke blir fullt") {
                Picker("Ved manglende utøvere", selection: $shortTeamPolicy) {
                    Text("Avlys oppgjøret").tag("cancel")
                    Text("Start som normalt").tag("normal")
                    Text("Start med handicap").tag("handicap")
                }
                if shortTeamPolicy != "cancel" {
                    Stepper(ATHLTHLocalization.choose(english: "At least \(min(minimumTeamSize, teamSize)) per team", norwegian: "Minst \(min(minimumTeamSize, teamSize)) per lag"), value: $minimumTeamSize, in: 2...max(2,teamSize))
                }
                Text(shortTeamPolicy == "handicap"
                    ? ATHLTHLocalization.choose(english: "Total or earned duel points × agreed team size / actual team size. Negative points are not adjusted.", norwegian: "Totalsum eller opptjente duellpoeng × avtalt lagstørrelse / faktisk lagstørrelse. Minuspoeng justeres ikke.")
                     : shortTeamPolicy == "normal" ? ATHLTHLocalization.choose(english: "Only confirmed athletes count. For total time, the time is adjusted to the agreed team size.", norwegian: "Kun bekreftede utøvere teller. Ved totaltid justeres tiden til avtalt lagstørrelse.")
                    : ATHLTHLocalization.choose(english: "Both teams must have every agreed slot approved by the team deadline.", norwegian: "Begge lag må ha alle avtalte plasser godkjent innen lagfristen."))
                    .font(.footnote)
                Text("Begge klubber godkjenner frister og regler før påmelding.").font(.footnote)
                if format != "team" {
                    Text("Automatisk oppstart støttes foreløpig bare for enkeltstående lagoppgjør. Liga og cup er avtaleforslag.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if format == "team" {
                Section("Flere øvelser i samme oppgjør") {
                    if !extraRounds.isEmpty {
                        TextField("Navn på første øvelse", text: $firstRoundTitle)
                        Text("Første øvelse bruker oppsettet over. Hver neste øvelse har egen lagformasjon, kaptein, reservebenk og lagfrist. Felles påmeldingsfrist og resultatmetode.")
                            .font(.footnote)
                    }
                    ForEach($extraRounds) { $round in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Ekstra øvelse").font(.headline)
                                Spacer()
                                Button(role: .destructive) { extraRounds.removeAll { $0.id == round.id } } label: {
                                    Image(systemName: "trash")
                                }.buttonStyle(.plain).accessibilityLabel("Fjern øvelse")
                            }
                            TextField("Navn på øvelse", text: $round.title)
                            Picker("Måling", selection: $round.metric) {
                                Text("Tid (lavest vinner)").tag("time")
                                Text("Repetisjoner").tag("repetitions")
                                Text("Distanse").tag("distance")
                                Text("Vekt").tag("weight")
                            }
                            ATHLTHClubMeasurementSelection(metric: round.metric, exercise: $round.exerciseID, template: $round.templateID,
                                weightReps: $round.weightReps, weightBasis: $round.weightBasis)
                            Stepper(ATHLTHLocalization.choose(english: "\(round.teamSize) per team", norwegian: "\(round.teamSize) per lag"), value: $round.teamSize, in: 2...20)
                            DatePicker("Lagfrist", selection: $round.lineupDeadline, in: registrationDeadline...)
                            DatePicker("Start", selection: $round.startsAt, in: round.lineupDeadline...)
                            DatePicker("Slutt", selection: $round.endsAt, in: round.startsAt...)
                        }
                    }
                    Button("Legg til øvelse", systemImage: "plus") {
                        let previousEnd = extraRounds.last?.endsAt ?? endsAt
                        extraRounds.append(ATHLTHClubRoundDraft(lineupDeadline: previousEnd.addingTimeInterval(3600),
                            startsAt: previousEnd.addingTimeInterval(7200), endsAt: previousEnd.addingTimeInterval(10800)))
                    }.disabled(extraRounds.count >= 7)
                    if !extraRounds.isEmpty && !validRounds {
                        Text("Velg øvelse eller Arena-mal og navn for alle runder. Hver runde må starte etter forrige rundes slutt, med lagfrist etter påmeldingsfristen.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if let creationError { Text(creationError).foregroundStyle(.secondary) }
        }
        .scrollContentBackground(.hidden)
        .background(ATHLTHPlanDesign.canvas)
        .tint(ATHLTHPlanDesign.accentInk)
        .navigationTitle(tr("New club match", "Nytt klubboppgjør"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(tr("Cancel", "Avbryt")) { showingCreate = false }.disabled(saving)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("Send", "Send")) { Task { await create() } }
                    .disabled(saving || source == nil || opponent == nil || source == opponent ||
                              title.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 ||
                              title.count > 80 || registrationDeadline <= Date() ||
                              lineupDeadline <= registrationDeadline || startsAt <= lineupDeadline || endsAt <= startsAt ||
                              (format == "team" && (!validMeasurement(metric, exercise: exerciseID, template: arenaTemplateID) ||
                               (!extraRounds.isEmpty && !validRounds))))
            }
        }
        .task(id: search) {
            guard search.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 else {
                searchLoading = false; return
            }
            searchLoading = true
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard !Task.isCancelled else { return }
            await groups.search(search)
            if !Task.isCancelled { searchLoading = false }
        }
        .interactiveDismissDisabled(saving)
    }

    @MainActor
    private func reload() async {
        let account = session.profile.userID
        loading = true; error = nil; proposals = []
        defer { if session.profile.userID == account { loading = false } }
        guard session.signedIn else { return }
        do {
            let request = SupabaseEnvironment.client.from("arena_club_match_proposals")
                .select(ATHLTHClubMatchProposal.selectionColumns)
            if let initialClubID {
                _ = request.or("challenger_club_id.eq.\(initialClubID.uuidString),opponent_club_id.eq.\(initialClubID.uuidString)")
            }
            let rows: [ATHLTHClubMatchProposal] = try await request
                .order("created_at", ascending: false).limit(100).execute().value
            guard !Task.isCancelled, session.profile.userID == account else { return }
            proposals = rows.filter { initialClubID == nil || $0.challengerClubID == initialClubID || $0.opponentClubID == initialClubID }
        } catch {
            guard !Task.isCancelled, session.profile.userID == account else { return }
            self.error = tr("Club matches could not be loaded.", "Kunne ikke hente klubboppgjør.")
        }
    }

    private func validMeasurement(_ metric: String, exercise: UUID?, template: UUID?) -> Bool {
        metric == "time" || metric == "distance" ? template != nil : exercise != nil
    }
    private var validRounds: Bool {
        guard validMeasurement(metric, exercise: exerciseID, template: arenaTemplateID), firstRoundTitle.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3,
              firstRoundTitle.count <= 80 else { return false }
        var previousEnd = endsAt
        for round in extraRounds {
            guard validMeasurement(round.metric, exercise: round.exerciseID, template: round.templateID), round.title.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3,
                  round.title.count <= 80, round.lineupDeadline > registrationDeadline,
                  round.startsAt > round.lineupDeadline, round.startsAt >= previousEnd, round.endsAt > round.startsAt else { return false }
            previousEnd = round.endsAt
        }
        return true
    }

    @MainActor
    private func create() async {
        guard !saving, let source, let opponent, source != opponent,
              manageable.contains(where: { $0.id == source }) else { return }
        saving = true; creationError = nil
        let account = session.profile.userID
        defer { saving = false }
        do {
            func parameters(name: String, exercise: UUID?, template: UUID?, measurement: String, size: Int,
                            reps: Int, basis: String, lineup: Date, start: Date, end: Date) -> ATHLTHClubMatchCreateParams {
                ATHLTHClubMatchCreateParams(p_challenger: source, p_opponent: opponent, p_title: name,
                    p_format: format, p_starts_at: start, p_ends_at: end,
                    p_aggregation: aggregation, p_metric: measurement, p_team_size: size,
                    p_exercise: measurement == "time" || measurement == "distance" ? nil : exercise, p_registration_deadline: registrationDeadline,
                    p_lineup_deadline: lineup, p_selection_mode: selectionMode,
                    p_short_team_policy: ClubAgreementRules.policy(shortTeamPolicy, metric: measurement, aggregation: aggregation), p_minimum_team_size: shortTeamPolicy == "cancel" ? size : min(size, minimumTeamSize),
                    p_yellow_cards: aggregation == "points" && yellowCards, p_captain_double: aggregation == "points" && captainDouble,
                    p_absence_percent: aggregation == "points" ? 0 : absencePercent,
                    p_mvp_points: aggregation == "points" ? mvpPoints : 0,
                    p_template: measurement == "time" || measurement == "distance" ? template : nil,
                    p_weight_reps: reps, p_weight_basis: basis)
            }
            if format == "team" && !extraRounds.isEmpty {
                guard validRounds else { creationError = ATHLTHLocalization.choose(english: "Check the exercises and deadlines.", norwegian: "Kontroller øvelsene og tidsfristene."); return }
                let rounds = [parameters(name: firstRoundTitle, exercise: exerciseID, template: arenaTemplateID, measurement: metric,
                    size: teamSize, reps: weightReps, basis: weightBasis, lineup: lineupDeadline, start: startsAt, end: endsAt)] +
                    extraRounds.map { parameters(name: $0.title, exercise: $0.exerciseID, template: $0.templateID, measurement: $0.metric,
                        size: $0.teamSize, reps: $0.weightReps, basis: $0.weightBasis, lineup: $0.lineupDeadline, start: $0.startsAt, end: $0.endsAt) }
                let _: UUID = try await SupabaseEnvironment.client.rpc("arena_propose_club_series",
                    params: ATHLTHClubSeriesParams(p_title: title, p_rounds: rounds)).execute().value
            } else {
                let _: UUID = try await SupabaseEnvironment.client.rpc("arena_propose_club_match_v6",
                    params: parameters(name: title, exercise: exerciseID, template: arenaTemplateID, measurement: metric, size: teamSize,
                        reps: weightReps, basis: weightBasis, lineup: lineupDeadline, start: startsAt, end: endsAt)).execute().value
            }
            guard session.profile.userID == account else { return }
            showingCreate = false
            await reload()
        } catch {
            if session.profile.userID == account {
                creationError = tr("Could not send the proposal. Check the clubs, dates and permissions.",
                                   "Kunne ikke sende forslaget. Kontroller klubbene, datoene og rettighetene.")
            }
        }
    }

    @MainActor
    private func respond(_ proposal: ATHLTHClubMatchProposal, decision: String) async {
        guard !saving else { return }
        saving = true
        let account = session.profile.userID
        defer { saving = false }
        do {
            try await SupabaseEnvironment.client.rpc("arena_respond_club_match",
                params: ATHLTHClubMatchResponseParams(p_match: proposal.id, p_decision: decision)).execute()
            guard session.profile.userID == account else { return }
            await reload()
        } catch {
            if session.profile.userID == account {
                self.error = tr("Could not update the proposal. Refresh and try again.", "Kunne ikke oppdatere forslaget. Oppdater og prøv igjen.")
            }
        }
    }

    private func formatTitle(_ value: String) -> String {
        switch value {
        case "league": return tr("League", "Liga")
        case "cup": return tr("Cup", "Cup")
        default: return tr("Team competition", "Lagkonkurranse")
        }
    }
    private func statusTitle(_ value: String) -> String {
        switch value {
        case "accepted": return tr("Agreed", "Godkjent avtale")
        case "declined": return tr("Declined", "Avslått")
        case "cancelled": return tr("Withdrawn", "Trukket")
        default: return tr("Awaiting approval", "Venter på godkjenning")
        }
    }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}

// MARK: - Club library. Store catalog references, never member health data.
private enum ATHLTHClubLibraryKind: String, CaseIterable, Identifiable, Codable {
    case plan, workout, route
    var id: String { rawValue }
    var title: String {
        switch self {
        case .plan: return ATHLTHLocalization.choose(english: "Plans", norwegian: "Treningsplaner")
        case .workout: return ATHLTHLocalization.choose(english: "Workouts", norwegian: "Treningsøkter")
        case .route: return ATHLTHLocalization.choose(english: "Routes", norwegian: "Ruter")
        }
    }
    var icon: String {
        switch self {
        case .plan: return "calendar"
        case .workout: return "dumbbell"
        case .route: return "map"
        }
    }
}

private struct ATHLTHClubLibraryItem: Identifiable, Decodable {
    let id: UUID
    let kind: ATHLTHClubLibraryKind
    let catalogID: UUID
    let title: String
    enum CodingKeys: String, CodingKey {
        case id, kind, title
        case catalogID = "catalog_id"
    }
}

private struct ATHLTHClubLibraryCandidate: Identifiable, Decodable {
    let id: UUID
    let title: String
}
private struct ATHLTHClubLibraryAddParams: Encodable {
    let p_club: UUID
    let p_kind: String
    let p_catalog: UUID
}
private struct ATHLTHClubLibraryRemoveParams: Encodable {
    let p_item: UUID
}

struct ATHLTHClubLibraryView: View {
    let group: CommunityGroupRecord
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @State private var items: [ATHLTHClubLibraryItem] = []
    @State private var kind: ATHLTHClubLibraryKind = .plan
    @State private var showAdd = false
    @State private var query = ""
    @State private var candidates: [ATHLTHClubLibraryCandidate] = []
    @State private var loading = false
    @State private var searching = false
    @State private var saving = false
    @State private var error: String?
    @State private var searchError: String?
    private var canManage: Bool { session.signedIn && groups.canManage(group) }
    private var taskKey: String { session.profile.userID.uuidString + "|" + kind.rawValue + "|" + query }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                Text(group.name).font(.system(.largeTitle, design: .serif).weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Text(tr("Recommended content from the club. Add a plan to your own schedule only if it suits you.",
                        "Anbefalt innhold fra klubben. Legg en plan i din egen kalender bare hvis den passer deg."))
                    .font(.subheadline).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                if canManage {
                    Button { kind = .plan; query = ""; showAdd = true } label: {
                        Label(tr("Add from ATHLTH library", "Legg til fra ATHLTH-biblioteket"), systemImage: "plus")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(ATHLTHTheme.primaryAction, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain)
                }
                if loading { ProgressView().frame(maxWidth: .infinity) }
                if let error {
                    Text(error).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Button(tr("Retry", "Prøv igjen")) { Task { await reload() } }
                } else if !loading && items.isEmpty {
                    ContentUnavailableView(tr("No shared content", "Ingen delt trening ennå"),
                        systemImage: "books.vertical")
                }
                ForEach(ATHLTHClubLibraryKind.allCases) { category in
                    let matching = items.filter { $0.kind == category }
                    if !matching.isEmpty {
                        Text(category.title).font(.system(.title2, design: .serif).weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink).accessibilityAddTraits(.isHeader)
                        ForEach(matching) { item in
                            HStack(spacing: 10) {
                                NavigationLink { ATHLTHClubLibraryDetail(item: item) } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: category.icon).foregroundStyle(ATHLTHPlanDesign.accentInk)
                                            .frame(width: 36, height: 44)
                                        Text(item.title).font(.subheadline.weight(.semibold))
                                            .foregroundStyle(ATHLTHPlanDesign.ink)
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.caption)
                                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                if canManage {
                                    Menu {
                                        Button(role: .destructive) { Task { await remove(item) } } label: {
                                            Label(tr("Remove from club library", "Fjern fra klubbibliotek"), systemImage: "trash")
                                        }
                                    } label: {
                                        Image(systemName: "ellipsis").frame(width: 44, height: 44)
                                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                    }.disabled(saving)
                                }
                            }.padding(12).athlthPlanCard(radius: 15)
                        }
                    }
                }
            }.padding(16).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(tr("Club library", "Klubbibliotek"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: session.profile.userID) { await reload() }
        .onChange(of: session.profile.userID) { _, _ in items = []; showAdd = false; candidates = [] }
        .refreshable { await reload() }
        .sheet(isPresented: $showAdd) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker(tr("Type", "Type"), selection: $kind) {
                            ForEach(ATHLTHClubLibraryKind.allCases) { value in
                                Text(value.title).tag(value)
                            }
                        }.pickerStyle(.segmented)
                        ATHLTHLibrarySearchField(text: $query, englishPlaceholder: "Search catalog", norwegianPlaceholder: "Søk i biblioteket")
                        if searching { ProgressView().frame(maxWidth: .infinity) }
                        if let searchError {
                            Text(searchError).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        ForEach(candidates) { candidate in
                            Button { Task { await add(candidate, category: kind) } } label: {
                                HStack {
                                    Text(candidate.title).font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Image(systemName: items.contains { $0.catalogID == candidate.id && $0.kind == kind } ? "checkmark" : "plus")
                                }.padding(12).athlthPlanCard(radius: 14)
                            }.buttonStyle(.plain)
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .disabled(saving || items.contains { $0.catalogID == candidate.id && $0.kind == kind })
                        }
                        if !searching && candidates.isEmpty && searchError == nil {
                            Text(tr("No matching catalog entries.", "Ingen treff i biblioteket."))
                                .font(.subheadline).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }.padding(16)
                }
                .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
                .navigationTitle(tr("Add shared content", "Legg til felles innhold"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { showAdd = false }.disabled(saving)
                } }
                .task(id: taskKey) { await searchCatalog() }
                .interactiveDismissDisabled(saving)
            }
        }
    }

    @MainActor private func reload() async {
        let account = session.profile.userID
        guard session.signedIn else { items = []; return }
        loading = true; error = nil
        defer { if session.profile.userID == account { loading = false } }
        do {
            let rows: [ATHLTHClubLibraryItem] = try await SupabaseEnvironment.client
                .from("community_group_library_items").select("id,kind,catalog_id,title")
                .eq("group_id", value: group.id).order("created_at", ascending: false).limit(100).execute().value
            guard !Task.isCancelled, session.profile.userID == account else { return }
            items = rows
        } catch {
            if !Task.isCancelled, session.profile.userID == account {
                self.error = tr("Could not load the club library.", "Kunne ikke hente klubbiblioteket.")
            }
        }
    }

    @MainActor private func searchCatalog() async {
        let request = taskKey
        let category = kind
        candidates = []; searching = true; searchError = nil
        defer { if request == taskKey { searching = false } }
        do {
            try await Task.sleep(for: .milliseconds(300))
            let rows: [ATHLTHClubLibraryCandidate]
            let clean = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
            switch category {
            case .plan, .workout:
                let table = category == .plan ? "training_plan_catalog" : "workout_template_catalog"
                rows = try await SupabaseEnvironment.client.from(table).select("id,title")
                    .eq("is_published", value: true).ilike("title", pattern: "%" + clean + "%")
                    .order("title", ascending: true).limit(30).execute().value
            case .route:
                // Reuse the official trail RPC; no GPS geometry or private routes.
                let params = RouteCatalogSearchParameters(
                    p_query: clean, p_sort: "Name A–Z", p_length: 0,
                    p_latitude: nil, p_longitude: nil, p_offset: 0, p_friends_only: false,
                    p_min_length: 0, p_max_length: 1000)
                let routes: [RouteLibraryEntry] = try await SupabaseEnvironment.client
                    .rpc("search_athlth_route_library", params: params).execute().value
                rows = routes.filter(\.isPublicTrail).map { ATHLTHClubLibraryCandidate(id: $0.id, title: $0.title) }
            }
            guard !Task.isCancelled, request == taskKey else { return }
            candidates = Array(rows.prefix(30))
        } catch {
            if !Task.isCancelled, request == taskKey {
                searchError = tr("Could not search the catalog.", "Kunne ikke søke i biblioteket.")
            }
        }
    }

    @MainActor private func add(_ candidate: ATHLTHClubLibraryCandidate, category: ATHLTHClubLibraryKind) async {
        guard !saving, canManage else { return }
        saving = true; searchError = nil
        let account = session.profile.userID
        defer { saving = false }
        do {
            try await SupabaseEnvironment.client.rpc("community_group_add_library_item",
                params: ATHLTHClubLibraryAddParams(p_club: group.id, p_kind: category.rawValue, p_catalog: candidate.id)).execute()
            if session.profile.userID == account { await reload() }
        } catch {
            if session.profile.userID == account {
                searchError = tr("Could not add content. Check your permissions.", "Kunne ikke legge til innhold. Kontroller rettighetene.")
            }
        }
    }

    @MainActor private func remove(_ item: ATHLTHClubLibraryItem) async {
        guard !saving, canManage else { return }
        saving = true
        let account = session.profile.userID
        defer { saving = false }
        do {
            try await SupabaseEnvironment.client.rpc("community_group_remove_library_item",
                params: ATHLTHClubLibraryRemoveParams(p_item: item.id)).execute()
            if session.profile.userID == account { await reload() }
        } catch {
            if session.profile.userID == account { self.error = tr("Could not remove content.", "Kunne ikke fjerne innhold.") }
        }
    }

    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
}

private struct ATHLTHClubLibraryDetail: View {
    let item: ATHLTHClubLibraryItem
    @EnvironmentObject private var session: AppSessionStore
    @State private var plan: TrainingPlanCatalogEntry?
    @State private var workout: WorkoutTemplateCatalogEntry?
    @State private var failed = false

    var body: some View {
        Group {
            if item.kind == .route {
                RouteLibraryDetailLoader(routeID: item.catalogID, sourceType: "public_trail")
            } else if let plan {
                TrainingPlanCatalogDetailView(entry: plan)
            } else if let workout {
                WorkoutTemplateDetailView(entry: workout)
            } else if failed {
                ContentUnavailableView(ATHLTHLocalization.choose(english: "Content unavailable", norwegian: "Innhold utilgjengelig"),
                                       systemImage: "books.vertical")
            } else {
                ProgressView()
            }
        }
        .task(id: session.profile.userID.uuidString + "|" + item.id.uuidString) {
            plan = nil; workout = nil; failed = false
            let account = session.profile.userID
            do {
                switch item.kind {
                case .plan:
                    let entry: TrainingPlanCatalogEntry = try await SupabaseEnvironment.client
                        .from("training_plan_catalog")
                        .select("id,slug,title,summary,category,goal,level,duration_weeks,sessions_per_week,workout_pattern,tags,sort_order,catalog_version")
                        .eq("id", value: item.catalogID).eq("is_published", value: true).single().execute().value
                    if !Task.isCancelled, session.profile.userID == account { plan = entry }
                case .workout:
                    let entry: WorkoutTemplateCatalogEntry = try await SupabaseEnvironment.client
                        .from("workout_template_catalog")
                        .select("id,slug,title,summary,category,difficulty,estimated_duration_minutes,tags,source_label,source_url,blocks,sort_order")
                        .eq("id", value: item.catalogID).eq("is_published", value: true).single().execute().value
                    if !Task.isCancelled, session.profile.userID == account { workout = entry.withCardioReferences() }
                case .route: break
                }
            } catch {
                if !Task.isCancelled, session.profile.userID == account { failed = true }
            }
        }
    }
}

// MARK: - Club roster and captain configuration

enum ATHLTHClubScoringRule {
    static func label(_ mode: String, metric: String) -> String {
        let name = mode == "points" ? ATHLTHLocalization.choose(english: "Point duels", norwegian: "Poengdueller") : mode == "total" ? ATHLTHLocalization.choose(english: "Total", norwegian: "Totalt") : mode == "best" ? ATHLTHLocalization.choose(english: "Best result", norwegian: "Beste resultat") : ATHLTHLocalization.choose(english: "Average", norwegian: "Gjennomsnitt")
        let unit = metric == "time" ? ATHLTHLocalization.choose(english: "time", norwegian: "tid") : metric == "distance" ? ATHLTHLocalization.choose(english: "distance", norwegian: "distanse") : metric == "weight" ? ATHLTHLocalization.choose(english: "weight", norwegian: "vekt") : ATHLTHLocalization.choose(english: "repetitions", norwegian: "repetisjoner")
        return name + " · " + unit
    }
    // No partial team scores, mixed measurements or inferred missing values.
    static func aggregate(_ values: [Double], teamSize: Int, mode: String, metric: String) -> Double? {
        guard teamSize >= 2, values.count == teamSize, values.allSatisfy({ $0.isFinite && $0 >= 0 }),
              ["average", "total", "best"].contains(mode),
              ["time", "distance", "weight", "repetitions"].contains(metric),
              metric != "time" || values.allSatisfy({ $0 > 0 }) else { return nil }
        switch mode {
        case "best": return metric == "time" ? values.min() : values.max()
        case "total": return values.reduce(0, +)
        default: return values.reduce(0, +) / Double(teamSize)
        }
    }
}

private struct ATHLTHClubExerciseOption: Decodable, Identifiable {
    let id: UUID
    let name: String
}
private struct ATHLTHClubExerciseSelector: View {
    @Binding var selection: UUID?
    @State private var query = ""
    @State private var results: [ATHLTHClubExerciseOption] = []
    var body: some View {
        TextField("Søk etter bestemt øvelse (valgfritt)", text: $query)
        Picker("Øvelse", selection: $selection) {
            Text("Ingen bestemt øvelse").tag(UUID?.none)
            if let selection, !results.contains(where: { $0.id == selection }) {
                Text("Valgt øvelse").tag(Optional(selection))
            }
            ForEach(results) { item in Text(item.name).tag(Optional(item.id)) }
        }
        .task(id: query) {
            guard query.count >= 2 else { results = []; return }
            do {
                try await Task.sleep(for: .milliseconds(300))
                let rows: [ATHLTHClubExerciseOption] = try await SupabaseEnvironment.client
                    .from("exercise_catalog").select("id,name").eq("is_published", value: true)
                    .ilike("name", pattern: "%" + String(query.prefix(100)) + "%").limit(30).execute().value
                if !Task.isCancelled { results = rows }
            } catch { if !Task.isCancelled { results = [] } }
        }
    }
}
private struct ATHLTHClubCaptain: Identifiable, Decodable {
    let id: UUID
    let group_id: UUID
    let user_id: UUID
    let exercise_id: UUID?
    let starts_at: Date
    let ends_at: Date?
}
private struct ATHLTHClubCaptainParams: Encodable {
    let p_club: UUID
    let p_user: UUID
    let p_exercise: UUID?
    let p_starts: Date
    let p_ends: Date?
    enum CodingKeys: String, CodingKey { case p_club, p_user, p_exercise, p_starts, p_ends }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_club, forKey: .p_club)
        try c.encode(p_user, forKey: .p_user)
        try c.encode(p_exercise, forKey: .p_exercise)
        try c.encode(p_starts, forKey: .p_starts)
        try c.encode(p_ends, forKey: .p_ends)
    }
}
private struct ATHLTHClubCaptainRemove: Encodable { let p_assignment: UUID }

struct ATHLTHClubCaptainsView: View {
    let group: CommunityGroupRecord
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @State private var rows: [ATHLTHClubCaptain] = []
    @State private var selected: UUID?
    @State private var exercise: UUID?
    @State private var starts = Date()
    @State private var ends = Date().addingTimeInterval(30 * 86400)
    @State private var limited = false
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        Form {
            Section("Klubbens trenere") {
                if rows.isEmpty { Text("Ingen trenere registrert").foregroundStyle(.secondary) }
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(name(row.user_id)).font(.headline)
                        Text(row.exercise_id == nil ? ATHLTHLocalization.choose(english: "Permanent coach", norwegian: "Fast trener") : ATHLTHLocalization.choose(english: "Exercise coach", norwegian: "Øvelsestrener")).font(.subheadline)
                        Text(row.starts_at.formatted(date: .abbreviated, time: .omitted) + " – " +
                             (row.ends_at?.formatted(date: .abbreviated, time: .omitted) ?? ATHLTHLocalization.choose(english: "Permanent role", norwegian: "Fast rolle")))
                            .font(.caption).foregroundStyle(.secondary)
                        if groups.canManage(group) {
                            Button("Fjern rolle", role: .destructive) { Task { await remove(row.id) } }.disabled(saving)
                        }
                    }
                }
            }
            if groups.canManage(group) {
                Section("Utnevn trener") {
                    Picker("Medlem", selection: $selected) {
                        Text("Velg medlem").tag(UUID?.none)
                        ForEach(groups.members(in: group.id), id: \.userID) { member in
                            Text(name(member.userID)).tag(Optional(member.userID))
                        }
                    }
                    ATHLTHClubExerciseSelector(selection: $exercise)
                    DatePicker("Fra", selection: $starts)
                    Toggle("Tidsavgrenset", isOn: $limited)
                    if limited { DatePicker("Til", selection: $ends, in: starts...) }
                    Text("Treneren tar ut laget, kan selv delta og får ikke administratorrettigheter.")
                        .font(.footnote)
                    Button("Utnevn trener") { Task { await assign() } }
                        .disabled(saving || selected == nil || (limited && ends <= starts))
                }
            }
            if let error { Text(error).foregroundStyle(.secondary) }
        }
        .scrollContentBackground(.hidden)
        .background(ATHLTHPlanDesign.canvas)
        .tint(ATHLTHPlanDesign.accentInk)
        .navigationTitle(ATHLTHLocalization.choose(english: "Coaches", norwegian: "Trenere"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: session.profile.userID) {
            await groups.loadGroupContent(group.id)
            await reload()
        }
        .onChange(of: session.profile.userID) { _, _ in rows = []; selected = nil; exercise = nil }
    }

    private func name(_ user: UUID) -> String {
        user == session.profile.userID ? ATHLTHLocalization.choose(english: "You", norwegian: "Deg") : groups.profileCard(for: user)?.resolvedName ?? ATHLTHLocalization.choose(english: "Club member", norwegian: "Klubbmedlem")
    }
    @MainActor private func reload() async {
        let account = session.profile.userID
        do {
            let result: [ATHLTHClubCaptain] = try await SupabaseEnvironment.client
                .from("community_group_captains").select().eq("group_id", value: group.id)
                .order("starts_at").execute().value
            if !Task.isCancelled, session.profile.userID == account { rows = result; error = nil }
        } catch { if session.profile.userID == account { self.error = ATHLTHLocalization.choose(english: "Could not load coaches.", norwegian: "Kunne ikke hente trenere.") } }
    }
    @MainActor private func assign() async {
        guard let selected, !saving, groups.canManage(group) else { return }
        saving = true; defer { saving = false }
        do {
            try await SupabaseEnvironment.client.rpc("community_set_captain", params: ATHLTHClubCaptainParams(
                p_club: group.id, p_user: selected, p_exercise: exercise, p_starts: starts,
                p_ends: limited ? ends : nil)).execute()
            await reload()
        } catch { self.error = ATHLTHLocalization.choose(english: "Could not appoint the coach. Check permissions and overlapping periods.", norwegian: "Kunne ikke utnevne trener. Sjekk rettigheter og overlappende perioder.") }
    }
    @MainActor private func remove(_ id: UUID) async {
        guard !saving, groups.canManage(group) else { return }
        saving = true; defer { saving = false }
        do {
            try await SupabaseEnvironment.client.rpc("community_remove_captain", params: ATHLTHClubCaptainRemove(p_assignment: id)).execute()
            await reload()
        } catch { self.error = ATHLTHLocalization.choose(english: "Could not remove the coach.", norwegian: "Kunne ikke fjerne treneren.") }
    }
}
private struct ATHLTHClubRosterRow: Decodable {
    let club_id: UUID
    let user_id: UUID
    let response: String
    let slot: Int
}
private struct ATHLTHClubRosterLock: Decodable {
    let club_id: UUID
}
private struct ATHLTHClubRosterRespond: Encodable {
    let p_match: UUID
    let p_accept: Bool
}
private struct ATHLTHClubRosterLockParams: Encodable {
    let p_match: UUID
    let p_club: UUID
}

struct ATHLTHClubRosterView: View {
    let proposal: ATHLTHClubMatchProposal
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @State private var rows: [ATHLTHClubRosterRow] = []
    @State private var locks: [ATHLTHClubRosterLock] = []
    @State private var captains: [ATHLTHClubCaptain] = []
    @State private var teamCaptains: [ATHLTHClubMatchCaptainRow] = []
    private var matchCaptain: UUID? { teamCaptains.first { $0.club_id == clubID }?.user_id }
    @State private var clubID: UUID?
    @State private var slots: [UUID?] = []
    @State private var pickingSlot: Int?
    @State private var reserves: Set<UUID> = []
    @State private var showingReservePicker = false
    @State private var showingReopenConfirmation = false
    @State private var lateSwap: ATHLTHClubLateSwap?
    @State private var reserveConsents: [ATHLTHClubReserveConsentRow] = []
    @State private var showingRepeatConfirmation = false
    @State private var showingSuggestionConfirmation = false
    @State private var availability: [ATHLTHClubAvailabilityRow] = []
    @State private var schedule: ATHLTHClubScheduleSnapshot?
    @State private var autoConsentClub: UUID?
    @State private var representedClubID: UUID?
    @State private var showingEventLink = false
    @State private var link: ATHLTHClubEventLink?
    @State private var result: ATHLTHClubEventResult?
    @State private var resultError = false
    @State private var eventOptions: [ATHLTHTournamentRemote] = []
    @State private var eventSelection: UUID?
    @State private var eventLoading = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var memberQuery = ""
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var selected: Set<UUID> { Set(slots.compactMap { $0 }) }
    private var captain: ATHLTHClubCaptain? {
        let now = Date()
        return captains.filter {
            $0.group_id == clubID && $0.starts_at <= now &&
            ($0.ends_at.map { $0 > now } ?? true) &&
            ($0.exercise_id == nil || $0.exercise_id == proposal.exerciseID)
        }.sorted {
            if ($0.exercise_id != nil) != ($1.exercise_id != nil) { return $0.exercise_id != nil }
            return $0.starts_at > $1.starts_at
        }.first
    }
    @State private var error: String?
    @State private var busy = false
    @State private var loading = true
    private var clubs: [CommunityGroupRecord] {
        groups.groups.filter { club in
            (club.id == proposal.challengerClubID || club.id == proposal.opponentClubID) &&
            (groups.canManage(club) || groups.isMember(of: club))
        }
    }
    private var canSelect: Bool {
        guard session.signedIn, let club = clubs.first(where: { $0.id == clubID }),
              representedClubID == nil || representedClubID == club.id else { return false }
        return groups.canManage(club) || captains.contains {
            $0.group_id == club.id && $0.user_id == session.profile.userID &&
            $0.starts_at <= Date() && ($0.ends_at.map { $0 > Date() } ?? true) &&
            ($0.exercise_id == nil || $0.exercise_id == proposal.exerciseID)
        }
    }
    @State private var signalRevision = UUID()
    private var isLocked: Bool { locks.contains { $0.club_id == clubID } }
    private var editable: Bool { proposal.lineupCloses > Date() && (schedule?.state ?? proposal.scheduleState) != "cancelled" && !isLocked && canSelect && !loading && !busy }
    private func side(_ id: UUID, _ name: String) -> ATHLTHClubVersusRow.Side {
        let club = groups.group(for: id)
        return .init(name: name, imageURL: club?.imageURL, themeKey: club?.themeKey, readyCount: nil)
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                ATHLTHClubFixtureCover(
                    kicker: ATHLTHLocalization.choose(english: "Team selection", norwegian: "Laguttak"),
                    status: ATHLTHLocalization.choose(english: "\(locks.count) of 2 locked", norwegian: "\(locks.count) av 2 låst"),
                    left: side(proposal.challengerClubID, proposal.challengerName),
                    right: side(proposal.opponentClubID, proposal.opponentName),
                    title: proposal.title,
                    standsAlone: true
                )
                if loading { ProgressView() }
                if let error { Text(error).font(.footnote).foregroundStyle(ATHLTHPlanDesign.secondaryInk) }
                if let own = rows.first(where: { $0.user_id == session.profile.userID }) {
                    invitationCard(own)
                }
                if !clubs.isEmpty {
                    availabilityCard
                    lineupSection
                }
                ATHLTHClubSectionCard(title: ATHLTHLocalization.choose(english: "Competition", norwegian: "Konkurranse")) {
                    VStack(alignment: .leading, spacing: 10) { competitionSection }
                        .buttonStyle(.bordered)
                }
                rulesCard
            }
            .padding(16)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(ATHLTHLocalization.choose(english: "Team and rules", norwegian: "Lag og regler"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: session.profile.userID) {
            clubID = clubs.first?.id
            await reload()
        }
        .task(id: clubID) {
            if let clubID { await groups.loadGroupContent(clubID) }
            guard !Task.isCancelled else { return }
            restoreFormation()
            pickingSlot = nil
            await loadReserves()
        }
        .onChange(of: session.profile.userID) { _, _ in
            rows = []; locks = []; captains = []; teamCaptains = []; slots = []; clubID = nil; pickingSlot = nil
            reserveConsents = []; lateSwap = nil
            reserves = []; availability = []; link = nil; result = nil; eventOptions = []; eventSelection = nil; schedule = nil; autoConsentClub = nil; representedClubID = nil
            showingReservePicker = false; showingEventLink = false
        }
        .sheet(isPresented: Binding(get: { pickingSlot != nil }, set: { if !$0 { pickingSlot = nil } })) {
            NavigationStack { memberPicker }
        }
        .sheet(isPresented: $showingReservePicker) {
            NavigationStack { reservePicker }
        }
        .sheet(isPresented: $showingEventLink) {
            NavigationStack { eventPicker }
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Confirm player change", norwegian: "Bekreft spillerbytte"), isPresented: Binding(
            get: { lateSwap != nil }, set: { if !$0 { lateSwap = nil } }
        ), titleVisibility: .visible) {
            if let swap = lateSwap {
                Button(ATHLTHLocalization.choose(english: "Make the change", norwegian: "Gjennomfør bytte")) { lateSwap = nil; Task { await performLateSwap(swap) } }
            }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) { lateSwap = nil }
        } message: {
            Text(canRebuildAfterSwap
                 ? ATHLTHLocalization.choose(english: "A linked Arena match is replaced automatically. The opponent must approve and the participants must confirm again. If creation fails, the original match is kept.", norwegian: "Et koblet Arena-oppgjør erstattes automatisk. Motparten må godkjenne og deltakerne må bekrefte på nytt. Hvis opprettelsen feiler, beholdes opprinnelig oppgjør.")
                 : ATHLTHLocalization.choose(english: "A linked Arena match is called off. A club administrator must create a new match for the opponent to approve before the start.", norwegian: "Et koblet Arena-oppgjør avlyses. En klubbadministrator må opprette et nytt oppgjør som motparten godkjenner før start."))
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Reopen team selection?", norwegian: "Åpne laguttaket på nytt?"), isPresented: $showingReopenConfirmation,
                            titleVisibility: .visible) {
            Button(ATHLTHLocalization.choose(english: "Open for changes", norwegian: "Åpne for bytte")) { Task { await reopenLineup() } }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(english: "Changes can be made before the team deadline as long as the Arena match is not linked. New athletes must accept their team place.", norwegian: "Bytter kan gjøres før lagfristen så lenge Arena-oppgjøret ikke er koblet til. Nye utøvere må godta lagplassen."))
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Replace the draft with the previous team?", norwegian: "Erstatte utkastet med forrige lag?"), isPresented: $showingRepeatConfirmation,
                            titleVisibility: .visible) {
            Button(ATHLTHLocalization.choose(english: "Use previous team", norwegian: "Bruk forrige lag")) { Task { await reuseLineup() } }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(english: "Only members who can still be selected. They must accept a new team place.", norwegian: "Kun medlemmer som fortsatt kan velges. De må godta en ny lagplass."))
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Accept an automatic team place?", norwegian: "Godta automatisk lagplass?"), isPresented: Binding(
            get: { autoConsentClub != nil }, set: { if !$0 { autoConsentClub = nil } }
        ), titleVisibility: .visible) {
            if let club = autoConsentClub {
                Button(ATHLTHLocalization.choose(english: "I accept automatic selection", norwegian: "Jeg godtar automatisk uttak")) { autoConsentClub = nil; Task { await setAvailability(club, available: true) } }
            }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) { autoConsentClub = nil }
        } message: {
            Text("Hvis du velges ved fristen, regnes lagplassen som godtatt. Du må fortsatt godkjenne Arena-reglene og trykke Klar.")
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Create a new team suggestion?", norwegian: "Lage nytt forslag til lag?"), isPresented: $showingSuggestionConfirmation,
                            titleVisibility: .visible) {
            Button(ATHLTHLocalization.choose(english: "Suggest team", norwegian: "Foreslå lag")) { Task { await suggestLineup() } }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(english: "The suggestion replaces the draft, but sends no invitations until you save.", norwegian: "Forslaget erstatter utkastet, men sender ingen invitasjoner før du lagrer."))
        }
        .modifier(ClubSignalObserver(scope: proposal.id, owner: session.signedIn ? session.profile.userID : nil, revision: $signalRevision))
        .task(id: "\(scenePhase)-\(session.profile.userID)-\(session.signedIn)-\(signalRevision)") {
            guard scenePhase == .active, session.signedIn else { return }
            while !Task.isCancelled {
                await refreshResult()
                guard schedule?.state != "cancelled", (link != nil || (proposal.registrationDeadline != nil && Date() < proposal.endsAt)), result?.state != "completed", result?.state != "invalid",
                      result?.state != "cancelled", result?.state != "incomplete" else { break }
                do { try await Task.sleep(for: .seconds(Date() < proposal.startsAt ? 60 : 30)) } catch { break }
            }
        }
        .scrollContentBackground(.hidden)
        .background(ATHLTHPlanDesign.canvas)
        .tint(ATHLTHPlanDesign.accentInk)
        .refreshable { await reload() }
    }
    private func invitationCard(_ own: ATHLTHClubRosterRow) -> some View {
        ATHLTHClubSectionCard(title: ATHLTHLocalization.choose(english: "Your invitation", norwegian: "Din invitasjon")) {
            Text(status(own.response))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            if !locks.contains(where: { $0.club_id == own.club_id }) && proposal.lineupCloses > Date() {
                Button { Task { await respond(true) } } label: {
                    ATHLTHClubCapsuleLabel(title: ATHLTHLocalization.choose(english: "Accept team place", norwegian: "Godta lagplass"),
                                           symbol: "checkmark")
                }
                .buttonStyle(.plain)
                .disabled(busy)
                Button(ATHLTHLocalization.choose(english: "Decline team place", norwegian: "Avslå lagplass"),
                       role: .destructive) { Task { await respond(false) } }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(busy)
            }
        }
    }
    private var availabilityCard: some View {
        ATHLTHClubSectionCard(title: ATHLTHLocalization.choose(english: "Availability", norwegian: "Tilgjengelighet")) {
            if let representedClubID, let club = clubs.first(where: { $0.id == representedClubID }) {
                Label(ATHLTHLocalization.choose(english: "Representing ", norwegian: "Representerer ") + club.name, systemImage: "shield.checkered")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            if clubs.count > 1 {
                Text("Du kan bare representere én klubb i hele oppgjøret. Første påmelding låser klubbvalget, også i de andre øvelsene. Livevisningen følger samme klubb.")
                    .font(.footnote).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            ForEach(clubs) { club in
                Toggle(isOn: Binding(
                    get: { availability.contains { $0.club_id == club.id && $0.user_id == session.profile.userID } },
                    set: { available in
                        if available && proposal.selectionMode == "automatic" { autoConsentClub = club.id }
                        else { Task { await setAvailability(club.id, available: available) } }
                    }
                )) {
                    Text(ATHLTHLocalization.choose(english: "I want to take part · ", norwegian: "Jeg ønsker å delta · ") + club.name)
                        .font(.subheadline.weight(.semibold))
                }.disabled(busy || loading || proposal.registrationCloses <= Date() || schedule?.state == "cancelled" ||
                    (representedClubID != nil && representedClubID != club.id) || locks.contains { $0.club_id == club.id })
            }
            Text(proposal.selectionMode == "automatic"
                ? ATHLTHLocalization.choose(english: "At the sign-up deadline you may be selected automatically, also as a reserve before the team deadline. You can withdraw your availability before the sign-up deadline.", norwegian: "Ved påmeldingsfristen kan du bli valgt automatisk, også som reserve før lagfristen. Du kan trekke tilgjengeligheten før påmeldingsfristen.")
                : ATHLTHLocalization.choose(english: "The coach selects the team. You must accept any invitation.", norwegian: "Treneren velger laget. Du må godta en eventuell invitasjon."))
                .font(.footnote).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            ForEach(clubs) { club in
                if representedClubID == club.id {
                    Toggle(isOn: Binding(
                        get: { reserveConsents.contains { $0.club_id == club.id && $0.user_id == session.profile.userID } },
                        set: { value in Task { await updateReserveConsent(club.id, consent: value) } }
                    )) {
                        Text(ATHLTHLocalization.choose(english: "I can step in as a reserve · ", norwegian: "Jeg kan tre inn som reserve · ") + club.name)
                            .font(.subheadline.weight(.semibold))
                    }.disabled(busy || proposal.startsAt <= Date() || schedule?.state == "cancelled")
                }
            }
            Text("Reservegodkjenning gir treneren lov til å sette deg inn før øvelsesstart. Du må fortsatt godta Arena-reglene.")
                .font(.footnote).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
    }
    @ViewBuilder private var lineupSection: some View {
        if clubs.count > 1 {
            HStack {
                Text(ATHLTHLocalization.choose(english: "Team for", norwegian: "Lag for"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer()
                Picker("Klubb", selection: $clubID) {
                    Text("Velg klubb").tag(UUID?.none)
                    ForEach(clubs) { club in Text(club.name).tag(Optional(club.id)) }
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .athlthPlanCard(radius: 20)
        }
        if let clubID, canSelect {
            formation
            reserveBench
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .athlthPlanCard(radius: 24)
            lineupActions(clubID)
        } else {
            Text("Treneren eller en administrator velger laget. Du kan svare på din egen invitasjon over.")
                .font(.footnote).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    @ViewBuilder private func lineupActions(_ clubID: UUID) -> some View {
        VStack(spacing: 10) {
            Button { Task { await save(clubID) } } label: {
                ATHLTHClubCapsuleLabel(title: ATHLTHLocalization.choose(english: "Save team and invite", norwegian: "Lagre uttak og inviter"),
                                       symbol: "paperplane.fill")
            }
            .buttonStyle(.plain)
            .disabled(!editable)
            Button { Task { await lock(clubID) } } label: {
                ATHLTHClubCapsuleLabel(title: ATHLTHLocalization.choose(english: "Lock approved team", norwegian: "Lås godkjent lag"),
                                       symbol: "lock.fill", style: .soft)
            }
            .buttonStyle(.plain)
            .disabled(!editable || selected.count < proposal.minimumPlayers ||
                      Set(rows.filter { $0.club_id == clubID && $0.response == "accepted" }.map(\.user_id)) != selected ||
                      !sameSavedFormation)
            if isLocked && link == nil && proposal.lineupCloses > Date() && schedule?.state != "cancelled" {
                Button { showingReopenConfirmation = true } label: {
                    ATHLTHClubCapsuleLabel(title: ATHLTHLocalization.choose(english: "Open the team for changes", norwegian: "Åpne laguttaket for bytte"),
                                           symbol: "lock.open", style: .soft)
                }
                .buttonStyle(.plain)
                .disabled(busy)
            }
            if canSelect && proposal.startsAt > Date() && schedule?.state != "cancelled" {
                Menu {
                    ForEach(rows.filter { $0.club_id == clubID && $0.response == "accepted" }, id: \.user_id) { row in
                        Button {
                            Task { await setMatchCaptain(row.user_id) }
                        } label: {
                            Label(memberName(row.user_id), systemImage: matchCaptain == row.user_id ? "checkmark.circle.fill" : "person")
                        }
                    }
                } label: {
                    ATHLTHClubCapsuleLabel(title: matchCaptain.map { ATHLTHLocalization.choose(english: "Captain: ", norwegian: "Kaptein: ") + memberName($0) }
                                           ?? ATHLTHLocalization.choose(english: "Choose captain from the team", norwegian: "Velg kaptein fra laget"),
                                           symbol: "c.circle", style: .soft)
                }.disabled(busy)
            }
            if editable {
                Button { showingSuggestionConfirmation = true } label: {
                    ATHLTHClubCapsuleLabel(title: ATHLTHLocalization.choose(english: "Suggest a team", norwegian: "Foreslå lag"),
                                           symbol: "sparkles", style: .soft)
                }.buttonStyle(.plain)
                Button { showingRepeatConfirmation = true } label: {
                    ATHLTHClubCapsuleLabel(title: ATHLTHLocalization.choose(english: "Use the previous team", norwegian: "Gjenbruk forrige lag"),
                                           symbol: "arrow.clockwise", style: .soft)
                }.buttonStyle(.plain)
            }
            Text("Trykk på en spillerplass for å velge eller bytte. Treneren står på sidelinjen og kan selv delta. Kapteinen velges fra bekreftede utøvere.")
                .font(.footnote).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private var rulesCard: some View {
        ATHLTHClubSectionCard(title: ATHLTHLocalization.choose(english: "Rules and deadlines", norwegian: "Regler og frister")) {
            VStack(spacing: 0) {
                ATHLTHClubFactRow(title: ATHLTHLocalization.choose(english: "Scoring", norwegian: "Poeng"),
                                  value: ATHLTHClubScoringRule.label(proposal.aggregation, metric: proposal.metric))
                Divider()
                ATHLTHClubFactRow(title: ATHLTHLocalization.choose(english: "Teams", norwegian: "Lag"),
                                  value: ATHLTHLocalization.choose(english: "\(proposal.teamSize) per club", norwegian: "\(proposal.teamSize) per klubb"))
                Divider()
                ATHLTHClubFactRow(title: ATHLTHLocalization.choose(english: "At least", norwegian: "Minst"),
                                  value: ATHLTHLocalization.choose(english: "\(proposal.minimumPlayers) confirmed per team", norwegian: "\(proposal.minimumPlayers) bekreftede per lag"))
                Divider()
                ATHLTHClubFactRow(title: ATHLTHLocalization.choose(english: "Short team", norwegian: "Få deltakere"),
                                  value: ATHLTHClubSchedulePolicy.label(proposal.shortTeamPolicy))
                if proposal.registrationDeadline != nil {
                    Divider()
                    ATHLTHClubFactRow(title: ATHLTHLocalization.choose(english: "Sign-up", norwegian: "Påmelding"),
                                      value: proposal.registrationCloses.formatted(date: .abbreviated, time: .shortened))
                    Divider()
                    ATHLTHClubFactRow(title: ATHLTHLocalization.choose(english: "Team ready", norwegian: "Lag klart"),
                                      value: proposal.lineupCloses.formatted(date: .abbreviated, time: .shortened))
                    Divider()
                    ATHLTHClubFactRow(title: ATHLTHLocalization.choose(english: "Start", norwegian: "Oppstart"),
                                      value: proposal.startsAt.formatted(date: .abbreviated, time: .shortened))
                }
            }
            if proposal.registrationDeadline != nil {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    if context.date < proposal.registrationCloses {
                        Text(ATHLTHLocalization.choose(english: "Sign-up closes ", norwegian: "Påmelding stenger ") + proposal.registrationCloses.formatted(.relative(presentation: .numeric)))
                            .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
                Text(ATHLTHClubSchedulePolicy.stateLabel(schedule?.state ?? proposal.scheduleState ?? "planning"))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.accentInk)
                if let reason = schedule?.reason {
                    Text(ATHLTHClubSchedulePolicy.reasonLabel(reason)).font(.footnote).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
        }
    }
    private var sameSavedFormation: Bool {
        rows.filter { $0.club_id == clubID }.allSatisfy { row in
            slots.indices.contains(row.slot - 1) && slots[row.slot - 1] == row.user_id
        } && rows.filter { $0.club_id == clubID }.count == selected.count
    }

    private func restoreFormation() {
        var next = Array<UUID?>(repeating: nil, count: proposal.teamSize)
        for row in rows where row.club_id == clubID {
            if next.indices.contains(row.slot - 1) { next[row.slot - 1] = row.user_id }
        }
        slots = next
    }

    private var formation: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("LAGOPPSTILLING").font(.caption.weight(.semibold)).tracking(1.5)
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    Text(ATHLTHLocalization.choose(english: "\(selected.count) / \(proposal.teamSize) players", norwegian: "\(selected.count) / \(proposal.teamSize) spillere"))
                        .font(.title3.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.ink)
                }
                Spacer()
                if isLocked {
                    Label("Låst", systemImage: "lock.fill").font(.caption.weight(.medium))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) { pitch; trainerEntry }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 8) {
                        pitch.frame(minWidth: CGFloat(ATHLTHClubFormation.rows(for: proposal.teamSize).map(\.count).max() ?? 1) * 55)
                        trainerEntry
                    }
                    VStack(alignment: .leading, spacing: 10) { pitch; trainerEntry }
                }
            }
            let legendLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                : AnyLayout(HStackLayout(spacing: 12))
            legendLayout {
                Label("Godtatt", systemImage: "checkmark.circle.fill")
                Label("Venter", systemImage: "clock")
                Label("Avslått", systemImage: "xmark.circle")
            }.font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .padding(12).athlthPlanCard(radius: 20)
    }

    @ViewBuilder private var trainerEntry: some View {
        if let club = clubs.first(where: { $0.id == clubID }), groups.canManage(club) {
            NavigationLink { ATHLTHClubCaptainsView(group: club) } label: { captainRail }
                .buttonStyle(.plain).accessibilityHint("Åpne trenerroller")
        } else { captainRail }
    }

    private var pitch: some View {
        let lines = ATHLTHClubFormation.rows(for: proposal.teamSize, maxColumns: dynamicTypeSize.isAccessibilitySize ? 2 : 4)
        return VStack(spacing: 15) {
            ForEach(Array(lines.enumerated()), id: \.offset) { line in
                HStack(alignment: .top, spacing: 5) {
                    ForEach(line.element, id: \.self) { index in
                        Button {
                            memberQuery = ""; pickingSlot = index
                        } label: {
                            playerSlot(index)
                        }
                        .buttonStyle(.plain)
                        .disabled(!editable)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 24).padding(.horizontal, 5)
        .frame(maxWidth: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 18)
                .fill(ATHLTHPlanDesign.selectedSurface)
            GeometryReader { geo in
                Path { path in
                    let w = geo.size.width, h = geo.size.height
                    path.addRoundedRect(in: CGRect(x: 6, y: 6, width: max(0,w-12), height: max(0,h-12)),
                                        cornerSize: CGSize(width: 8, height: 8))
                    path.move(to: CGPoint(x: 6, y: h/2))
                    path.addLine(to: CGPoint(x: w-6, y: h/2))
                    path.addEllipse(in: CGRect(x: w/2-22, y: h/2-22, width: 44, height: 44))
                    path.addRect(CGRect(x: w*0.3, y: 6, width: w*0.4, height: 18))
                    path.addRect(CGRect(x: w*0.3, y: h-24, width: w*0.4, height: 18))
                }.stroke(ATHLTHPlanDesign.accentInk.opacity(0.16), lineWidth: 1)
            }.allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func playerSlot(_ index: Int) -> some View {
        let user = slots.indices.contains(index) ? slots[index] : nil
        let response = rows.first { $0.club_id == clubID && $0.user_id == user }?.response
        return VStack(spacing: 4) {
            ZStack(alignment: .bottomTrailing) {
                if let user {
                    personAvatar(user, size: 42)
                    if matchCaptain == user { captainBand }
                    else {
                        Image(systemName: response == "accepted" ? "checkmark.circle.fill" :
                            response == "declined" ? "xmark.circle.fill" : "clock.fill")
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .padding(2).background(ATHLTHPlanDesign.surface, in: Circle())
                    }
                } else {
                    Circle().strokeBorder(ATHLTHPlanDesign.accentInk.opacity(0.7),
                                          style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                        .frame(width: 42, height: 42)
                        .overlay { Image(systemName: "plus").font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk) }
                }
            }
            if let user, let discipline = result?.own_discipline?.first(where: { $0.user_id == user }) {
                HStack(spacing: 3) {
                    if discipline.penalty > 0 {
                        RoundedRectangle(cornerRadius: 2).fill(Color.yellow).frame(width: 8,height: 12)
                        Text(proposal.pointsMode ? ATHLTHLocalization.choose(english: "−\(discipline.penalty) pts", norwegian: "−\(discipline.penalty)p") :
                             "\(proposal.metric == "time" ? "+" : "−")\(discipline.penalty * (proposal.absencePercent ?? 0)) %")
                            .font(.caption2.weight(.semibold))
                    } else {
                        Text("Stryk").font(.caption2.weight(.medium))
                    }
                }.foregroundStyle(ATHLTHPlanDesign.ink)
            }
            if let user, let award = result?.own_mvp?.first(where: { $0.user_id == user }) {
                Label(ATHLTHLocalization.choose(english: "+\(award.bonus.formatted(.number.precision(.fractionLength(0...2)))) pts", norwegian: "+\(award.bonus.formatted(.number.precision(.fractionLength(0...2)))) p"), systemImage: "star.fill")
                    .font(.caption2.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            Text(user.map { memberName($0) } ?? ATHLTHLocalization.choose(english: "Slot \(index + 1)", norwegian: "Plass \(index + 1)"))
                .font(.caption2.weight(.medium)).lineLimit(2).multilineTextAlignment(.center)
                .foregroundStyle(ATHLTHPlanDesign.ink)
        }
        .frame(minWidth: 44, maxWidth: 78, minHeight: 62)
        .contentShape(Rectangle())
        .accessibilityLabel(user.map { ATHLTHLocalization.choose(english: "Slot \(index + 1), ", norwegian: "Plass \(index + 1), ") + memberName($0) + ", " + status(response ?? "invited") } ?? ATHLTHLocalization.choose(english: "Add a player to slot \(index + 1)", norwegian: "Legg til spiller på plass \(index + 1)"))
    }

    private var captainRail: some View {
        VStack(spacing: 6) {
            Text("TRENER").font(.caption2.weight(.semibold)).tracking(0.8)
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
            ZStack(alignment: .trailing) {
                if let captain { personAvatar(captain.user_id, size: 48) }
                else {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 42)).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Image(systemName: "clipboard.fill").font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .padding(4).background(ATHLTHPlanDesign.surface, in: Circle()).offset(x: 4, y: 8)
            }
            Text(captain.map { memberName($0.user_id) } ?? ATHLTHLocalization.choose(english: "Not selected", norwegian: "Ikke valgt"))
                .font(.caption2.weight(.semibold)).multilineTextAlignment(.center)
                .foregroundStyle(ATHLTHPlanDesign.ink)
            if let trainer = captain, selected.contains(trainer.user_id) {
                Text("Spillende").font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            if captain?.exercise_id != nil {
                Text("Øvelse").font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
        .frame(width: dynamicTypeSize.isAccessibilitySize ? nil : 68)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private var captainBand: some View {
        Text("C").font(.caption2.weight(.black))
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 3))
            .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(ATHLTHPlanDesign.accentInk, lineWidth: 1.5) }
            .accessibilityLabel("Kaptein")
    }

    private func memberName(_ user: UUID) -> String {
        if user == session.profile.userID { return ATHLTHLocalization.choose(english: "You", norwegian: "Deg") }
        return groups.profileCard(for: user)?.resolvedName ?? ATHLTHLocalization.choose(english: "Club member", norwegian: "Klubbmedlem")
    }

    @ViewBuilder private func personAvatar(_ user: UUID, size: CGFloat) -> some View {
        if let profile = groups.profileCard(for: user) {
            SocialAvatar(profile: profile, size: size).frame(width: size, height: size)
        } else {
            Circle().fill(ATHLTHPlanDesign.surface).frame(width: size, height: size)
                .overlay { Image(systemName: "person.fill").foregroundStyle(ATHLTHPlanDesign.accentInk) }
        }
    }

    private var memberPicker: some View {
        List {
            if let index = pickingSlot, let clubID, editable {
                if slots.indices.contains(index), slots[index] != nil {
                    Button("Fjern spiller", role: .destructive) {
                        slots[index] = nil; pickingSlot = nil
                    }
                }
                ForEach(groups.members(in: clubID).filter {
                    memberQuery.isEmpty || memberName($0.userID).localizedCaseInsensitiveContains(memberQuery)
                }, id: \.userID) { member in
                    Button {
                        guard slots.indices.contains(index), editable else { return }
                        // Move or swap existing athletes; never create a duplicate.
                        if let other = slots.firstIndex(where: { $0 == member.userID }), other != index {
                            slots[other] = slots[index]
                        }
                        slots[index] = member.userID; reserves.remove(member.userID); pickingSlot = nil
                    } label: {
                        HStack(spacing: 12) {
                            personAvatar(member.userID, size: 38)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(memberName(member.userID)).foregroundStyle(ATHLTHPlanDesign.ink)
                                if availability.contains(where: { $0.club_id == clubID && $0.user_id == member.userID }) {
                                    Text("Tilgjengelig").font(.caption).foregroundStyle(ATHLTHPlanDesign.accentInk)
                                }
                            }
                            if matchCaptain == member.userID { captainBand }
                            Spacer()
                            if selected.contains(member.userID) { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(ATHLTHPlanDesign.canvas)
        .tint(ATHLTHPlanDesign.accentInk)
        .searchable(text: $memberQuery, prompt: ATHLTHLocalization.choose(english: "Search club members", norwegian: "Søk etter klubbmedlem"))
        .navigationTitle(pickingSlot.map { ATHLTHLocalization.choose(english: "Player slot \($0 + 1)", norwegian: "Spillerplass \($0 + 1)") } ?? ATHLTHLocalization.choose(english: "Choose player", norwegian: "Velg spiller"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) {
            Button("Lukk") { pickingSlot = nil }
        } }
    }

    private var reserveBench: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Reservebenk").font(.headline).foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer()
                if editable {
                    Button { showingReservePicker = true } label: {
                        Image(systemName: "plus").frame(width: 44, height: 44)
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    }.buttonStyle(.plain).accessibilityLabel("Velg reserver")
                }
            }
            if reserves.subtracting(selected).isEmpty {
                Text("Ingen reservekandidater").font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(reserves.subtracting(selected).sorted(by: { memberName($0) < memberName($1) }), id: \.self) { user in
                            VStack(spacing: 4) {
                                if isLocked && canSelect && proposal.startsAt > Date() && schedule?.state != "cancelled" &&
                                    reserveConsents.contains(where: { $0.club_id == clubID && $0.user_id == user }) {
                                    Menu {
                                        ForEach(rows.filter { $0.club_id == clubID && $0.response == "accepted" && $0.user_id != matchCaptain }, id: \.user_id) { row in
                                            Button(ATHLTHLocalization.choose(english: "Swap out ", norwegian: "Bytt ut ") + memberName(row.user_id)) {
                                                lateSwap = ATHLTHClubLateSwap(outgoing: row.user_id, incoming: user)
                                            }
                                        }
                                    } label: {
                                        personAvatar(user, size: 40)
                                            .overlay(alignment: .bottomTrailing) {
                                                Image(systemName: "arrow.left.arrow.right.circle.fill")
                                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                                    .background(ATHLTHPlanDesign.surface, in: Circle())
                                            }
                                    }.disabled(busy).accessibilityLabel(ATHLTHLocalization.choose(english: "Swap in ", norwegian: "Bytt inn ") + memberName(user))
                                } else {
                                    personAvatar(user, size: 40)
                                }
                                Text(memberName(user)).font(.caption2).lineLimit(1)
                            }.frame(width: 72)
                        }
                    }
                }
            }
            Text("Før låsing kan du velge fritt. Etter låsing kan en reserve som har samtykket, byttes inn frem til øvelsesstart. Bytt kaptein først dersom kapteinen skal ut.")
                .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }.padding(.vertical, 6)
    }
    private var reservePicker: some View {
        List {
            if let clubID {
                ForEach(groups.members(in: clubID).filter { !selected.contains($0.userID) }, id: \.userID) { member in
                    Button {
                        guard editable else { return }
                        if reserves.contains(member.userID) { reserves.remove(member.userID) }
                        else if reserves.count < proposal.teamSize { reserves.insert(member.userID) }
                    } label: {
                        HStack {
                            personAvatar(member.userID, size: 36)
                            Text(memberName(member.userID))
                            Spacer()
                            Image(systemName: reserves.contains(member.userID) ? "checkmark.circle.fill" : "circle")
                        }
                    }.disabled(!editable)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(ATHLTHPlanDesign.canvas)
        .tint(ATHLTHPlanDesign.accentInk)
        .navigationTitle(ATHLTHLocalization.choose(english: "Bench", norwegian: "Reservebenk"))
        .toolbar { ToolbarItem(placement: .confirmationAction) {
            Button("Ferdig") { showingReservePicker = false }
        } }
    }
    @MainActor private func reloadReserveConsents() async {
        let account = session.profile.userID
        do {
            let consent: [ATHLTHClubReserveConsentRow] = try await SupabaseEnvironment.client
                .from("arena_club_reserve_consents").select("club_id,user_id").eq("match_id", value: proposal.id).execute().value
            if !Task.isCancelled, account == session.profile.userID { reserveConsents = consent }
        } catch { if account == session.profile.userID { reserveConsents = [] } }
    }
    @MainActor private func updateReserveConsent(_ club: UUID, consent: Bool) async {
        guard !busy else { return }
        let account = session.profile.userID
        busy = true; defer { busy = false }
        do {
            try await SupabaseEnvironment.client.rpc("arena_set_club_reserve_consent",
                params: ATHLTHClubReserveConsentParams(p_match: proposal.id,p_club: club,p_consent: consent)).execute()
            if account == session.profile.userID { await reloadReserveConsents() }
        } catch { if account == session.profile.userID { self.error = ATHLTHLocalization.choose(english: "Could not update reserve approval.", norwegian: "Kunne ikke oppdatere reservegodkjenning.") } }
    }
    private var canRebuildAfterSwap: Bool {
        clubs.contains { $0.id == clubID && groups.canManage($0) }
    }
    @MainActor private func performLateSwap(_ swap: ATHLTHClubLateSwap) async {
        guard let clubID, canSelect, isLocked, !busy, proposal.startsAt > Date() else { return }
        let account = session.profile.userID
        busy = true; defer { busy = false }
        do {
            let params = ATHLTHClubLateSwapParams(p_match: proposal.id, p_club: clubID,
                p_outgoing: swap.outgoing, p_incoming: swap.incoming)
            if canRebuildAfterSwap {
                try await SupabaseEnvironment.client.rpc("arena_club_swap_and_prepare", params: params).execute()
            } else {
                try await SupabaseEnvironment.client.rpc("arena_substitute_club_reserve", params: params).execute()
            }
            if account == session.profile.userID { await reload() }
        } catch { if account == session.profile.userID { self.error = ATHLTHLocalization.choose(english: "Could not confirm the change. Refresh the team and check consent, captain, Arena invitations and the start deadline.", norwegian: "Kunne ikke bekrefte byttet. Oppdater laget og kontroller samtykke, kaptein, Arena-invitasjoner og startfrist.") } }
    }
    @MainActor private func loadReserves() async {
        guard let clubID, canSelect else { reserves = []; return }
        let account = session.profile.userID
        do {
            let rows: [ATHLTHClubReserveRow] = try await SupabaseEnvironment.client
                .from("arena_club_reserve_candidates").select("user_id")
                .eq("match_id", value: proposal.id).eq("club_id", value: clubID).execute().value
            guard !Task.isCancelled, self.clubID == clubID, account == session.profile.userID else { return }
            reserves = Set(rows.map(\.user_id)).subtracting(selected)
        } catch { if self.clubID == clubID && account == session.profile.userID { self.error = ATHLTHLocalization.choose(english: "Could not load reserves.", norwegian: "Kunne ikke hente reserver.") } }
    }
    @MainActor private func setAvailability(_ club: UUID, available: Bool) async {
        guard !busy else { return }
        let account = session.profile.userID
        busy = true; defer { busy = false }
        do {
            try await SupabaseEnvironment.client.rpc("arena_set_club_availability_v2",
                params: ATHLTHArenaClubAvailabilityParams(p_match: proposal.id,p_club: club,p_available: available,
                    p_auto_consent: available && proposal.selectionMode == "automatic")).execute()
            guard account == session.profile.userID else { return }
            let data: [ATHLTHClubAvailabilityRow] = try await SupabaseEnvironment.client
                .from("arena_club_match_availability").select("club_id,user_id").eq("match_id", value: proposal.id).execute().value
            if account == session.profile.userID {
                availability = data
                await refreshResult()
            }
        } catch { if account == session.profile.userID { self.error = ATHLTHLocalization.choose(english: "Could not update availability.", norwegian: "Kunne ikke oppdatere tilgjengelighet.") } }
    }
    @MainActor private func suggestLineup() async {
        guard let clubID, editable else { return }
        let account = session.profile.userID
        busy = true; defer { busy = false }
        do {
            let suggestions: [ATHLTHClubPreviousSlot] = try await SupabaseEnvironment.client
                .rpc("arena_suggest_club_lineup", params: ATHLTHClubSideParams(p_match: proposal.id,p_club: clubID)).execute().value
            guard account == session.profile.userID, self.clubID == clubID else { return }
            guard !suggestions.isEmpty else { error = ATHLTHLocalization.choose(english: "No available members yet. Members can register interest in the club match.", norwegian: "Ingen tilgjengelige medlemmer ennå. Medlemmer kan melde interesse i klubboppgjøret."); return }
            slots = Array<UUID?>(repeating: nil, count: proposal.teamSize)
            for item in suggestions where slots.indices.contains(item.slot - 1) { slots[item.slot - 1] = item.user_id }
            reserves.subtract(selected)
            error = nil
        } catch { if account == session.profile.userID { self.error = ATHLTHLocalization.choose(english: "Could not create a team suggestion.", norwegian: "Kunne ikke lage lagforslag.") } }
    }
    @MainActor private func reuseLineup() async {
        guard let clubID, editable else { return }
        let account = session.profile.userID
        busy = true; defer { busy = false }
        do {
            let old: [ATHLTHClubPreviousSlot] = try await SupabaseEnvironment.client
                .rpc("arena_previous_club_lineup", params: ATHLTHClubSideParams(p_match: proposal.id,p_club: clubID)).execute().value
            guard account == session.profile.userID, self.clubID == clubID else { return }
            guard !old.isEmpty else { error = ATHLTHLocalization.choose(english: "No previously approved team was found for this exercise and measurement.", norwegian: "Fant ikke et tidligere godkjent lag for denne øvelsen og målingen."); return }
            slots = Array<UUID?>(repeating: nil, count: proposal.teamSize)
            for item in old {
                if slots.indices.contains(item.slot - 1) { slots[item.slot - 1] = item.user_id }
                else if let empty = slots.firstIndex(where: { $0 == nil }) { slots[empty] = item.user_id }
            }
            reserves.subtract(selected)
        } catch { self.error = ATHLTHLocalization.choose(english: "Could not load the previous team selection.", norwegian: "Kunne ikke hente tidligere laguttak.") }
    }

    @ViewBuilder private var competitionSection: some View {
        if let result, result.state == "completed", let home = result.home_score, let away = result.away_score {
            VStack(spacing: 10) {
                HStack(alignment: .top) {
                    scoreColumn(proposal.challengerName, value: home)
                    Text("VS").font(.caption.weight(.bold)).foregroundStyle(ATHLTHPlanDesign.accentInk)
                    scoreColumn(proposal.opponentName, value: away)
                }
                Text(result.winner == "draw" ? ATHLTHLocalization.choose(english: "Draw", norwegian: "Uavgjort") :
                    (result.winner == "home" ? proposal.challengerName : proposal.opponentName) + ATHLTHLocalization.choose(english: " won", norwegian: " vant"))
                    .font(.headline).foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text("Godkjent Arena-resultat").font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                if (result.home_percent ?? 0) + (result.away_percent ?? 0) > 0,
                   let baseHome = result.home_base, let baseAway = result.away_base {
                    Text(ATHLTHLocalization.choose(english: "Before result adjustment: ", norwegian: "Før resultatjustering: ") + baseHome.formatted(.number.precision(.fractionLength(0...2))) + " – " +
                         baseAway.formatted(.number.precision(.fractionLength(0...2))))
                        .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                if (result.home_mvp_bonus ?? 0) + (result.away_mvp_bonus ?? 0) > 0 {
                    VStack(alignment: .leading, spacing: 5) {
                        Label("Rundens beste spiller", systemImage: "star.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.accentInk)
                        Text(proposal.challengerName + " +" + (result.home_mvp_bonus ?? 0).formatted(.number.precision(.fractionLength(0...2))) +
                             " p · " + proposal.opponentName + " +" + (result.away_mvp_bonus ?? 0).formatted(.number.precision(.fractionLength(0...2))) + " p")
                            .font(.caption)
                        ForEach(result.own_mvp ?? [], id: \.user_id) { award in
                            Text(memberName(award.user_id) + " · +" + award.bonus.formatted(.number.precision(.fractionLength(0...2))) + " p")
                                .font(.caption.weight(.medium))
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(10).athlthPlanCard(radius: 12)
                }
                if (result.home_missed ?? 0) + (result.away_missed ?? 0) > 0 {
                    Text(ATHLTHLocalization.choose(english: "Missed: \(result.home_missed ?? 0) – \(result.away_missed ?? 0)", norwegian: "Stryk: \(result.home_missed ?? 0) – \(result.away_missed ?? 0)"))
                        .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                if (result.home_yellow ?? 0) + (result.away_yellow ?? 0) > 0 {
                    HStack {
                        RoundedRectangle(cornerRadius: 2).fill(Color.yellow).frame(width: 10,height: 14)
                        Text(ATHLTHLocalization.choose(english: "Yellow cards \(result.home_yellow ?? 0) – \(result.away_yellow ?? 0)", norwegian: "Gule kort \(result.home_yellow ?? 0) – \(result.away_yellow ?? 0)") +
                             (proposal.pointsMode ? ATHLTHLocalization.choose(english: " · penalty \(result.home_penalty ?? 0) – \(result.away_penalty ?? 0) pts", norwegian: " · trekk \(result.home_penalty ?? 0) – \(result.away_penalty ?? 0) p") :
                              ATHLTHLocalization.choose(english: " · adjustment \(result.home_percent ?? 0)% – \(result.away_percent ?? 0)%", norwegian: " · justering \(result.home_percent ?? 0) % – \(result.away_percent ?? 0) %")))
                            .font(.caption).foregroundStyle(ATHLTHPlanDesign.ink)
                    }
                }
            }.padding(.vertical, 8)
        } else if let result, result.state == "progress" || result.state == "incomplete" {
            VStack(alignment: .leading, spacing: 10) {
                Text(result.state == "incomplete" ? ATHLTHLocalization.choose(english: "Missing approved results", norwegian: "Mangler godkjente resultater") : ATHLTHLocalization.choose(english: "Result status", norwegian: "Resultatstatus")).font(.headline)
                if let count = result.home_count, let size = result.home_size {
                    ProgressView(value: Double(count), total: Double(max(1,size))) {
                        Text(proposal.challengerName + " · \(count)/\(size)")
                    }.tint(ATHLTHPlanDesign.accentInk)
                } else {
                    Label(proposal.challengerName + ATHLTHLocalization.choose(english: " · hidden", norwegian: " · skjult"), systemImage: "lock")
                        .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                if let count = result.away_count, let size = result.away_size {
                    ProgressView(value: Double(count), total: Double(max(1,size))) {
                        Text(proposal.opponentName + " · \(count)/\(size)")
                    }.tint(ATHLTHPlanDesign.accentInk)
                } else {
                    Label(proposal.opponentName + ATHLTHLocalization.choose(english: " · hidden", norwegian: " · skjult"), systemImage: "lock")
                        .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Text("Målinger holdes skjult frem til alle bekreftede utøveres resultater er godkjent og Arena-oppgjøret er avsluttet.")
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }.padding(.vertical, 8)
        } else if result?.state == "invalid" || result?.state == "cancelled" {
            Text("Arena-oppgjøret samsvarer ikke lenger med avtalen, eller er avlyst. Ingen klubbvinner beregnes.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        if let link {
            Text(link.event_title).font(.headline)
            Text(link.definition.title + " · " + link.definition.metric +
                 (link.definition.target_value.map { ATHLTHLocalization.choose(english: " · Target: ", norwegian: " · Mål: ") + $0.formatted() } ?? ""))
                .font(.caption).foregroundStyle(.secondary)
            Text(link.approved_at == nil ? ATHLTHLocalization.choose(english: "Waiting for the opponent's approval", norwegian: "Venter på motstanderens godkjenning") : ATHLTHLocalization.choose(english: "Arena match approved", norwegian: "Arena-oppgjør godkjent"))
                .font(.caption).foregroundStyle(.secondary)
            if link.approved_at == nil, let club = clubs.first(where: { $0.id == clubID }),
               groups.canManage(club), club.id != link.proposed_by_club, proposal.startsAt > Date() {
                NavigationLink {
                    ATHLTHClubLinkedEventView(eventID: link.tournament_id)
                } label: {
                    Label("Gjennomgå Arena-reglene", systemImage: "doc.text.magnifyingglass")
                }
                Button("Godkjenn Arena-oppgjør") { Task { await approveLink(club.id) } }.disabled(busy)
            }
            NavigationLink { ATHLTHClubLinkedEventView(eventID: link.tournament_id) } label: {
                Label(link.approved_at == nil ? ATHLTHLocalization.choose(english: "Open lobby · accept and get ready", norwegian: "Åpne lobby · godta og gjør klar") : ATHLTHLocalization.choose(english: "Open Arena match", norwegian: "Åpne Arena-oppgjør"),
                      systemImage: "flag.checkered")
            }
        } else if locks.count == 2 && proposal.format == "team" && proposal.startsAt > Date(),
                  let club = clubs.first(where: { $0.id == clubID }), groups.canManage(club) {
            if proposal.arenaTemplateID != nil || (proposal.exerciseID != nil && (proposal.metric == "repetitions" || proposal.weightReps != nil)) {
                Button("Opprett Arena-oppgjør", systemImage: "bolt") {
                    Task { await prepareArenaEvent(club.id) }
                }.disabled(busy)
                Text("Bruker avtalt øvelse, låste lag og planlagt start. Alle må godta Arena-reglene. Uteblitt oppmøte registreres som stryk når øvelsesfristen utløper.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("Koble til eksisterende Arena-oppgjør", systemImage: "link") {
                eventSelection = nil; showingEventLink = true
            }.disabled(busy)
            Text("For målinger som krever et eget mål eller måleoppsett, bruk Arena-konkurransen med de avtalte lagene. Motstanderen godkjenner koblingen før start.")
                .font(.caption).foregroundStyle(.secondary)
        } else if proposal.format != "team" {
            Text("Liga og cup er foreløpig avtaler. Resultatkoblingen støtter enkeltstående lagoppgjør.")
                .font(.footnote).foregroundStyle(.secondary)
        } else {
            Text("Begge lag må låses før en Arena-konkurranse kan kobles til.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        if resultError {
            Button("Oppdater resultat") { Task { await refreshResult() } }
        }
    }
    private func scoreColumn(_ name: String, value: Double) -> some View {
        VStack(spacing: 5) {
            Text(name).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
            Text(value.formatted(.number.precision(.fractionLength(0...2))))
                .font(.system(.largeTitle, design: .rounded).weight(.bold)).monospacedDigit()
            Text(proposal.pointsMode ? ATHLTHLocalization.choose(english: "points", norwegian: "poeng") : proposal.metric == "time" ? ATHLTHLocalization.choose(english: "sec", norwegian: "sek") : proposal.metric == "distance" ? "m" : proposal.metric == "weight" ? "kg" : "reps")
                .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }.frame(maxWidth: .infinity)
    }
    private var eventPicker: some View {
        Form {
            Section("Eksisterende Arena-konkurranser") {
                if eventLoading { ProgressView() }
                Picker("Konkurranse", selection: $eventSelection) {
                    Text("Velg konkurranse").tag(UUID?.none)
                    ForEach(eventOptions) { event in Text(event.title).tag(Optional(event.id)) }
                }
                if !eventLoading && eventOptions.isEmpty { Text("Ingen aktuelle enkeltkonkurranser funnet.") }
                Text("Kun egne, ikke-startede enkeltkonkurranser. Velg planlagt start lik klubbavtalen. Serveren kontrollerer lag, øvelse og målemetode.")
                    .font(.footnote)
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.secondary) }
        }
        .scrollContentBackground(.hidden)
        .background(ATHLTHPlanDesign.canvas)
        .tint(ATHLTHPlanDesign.accentInk)
        .navigationTitle(ATHLTHLocalization.choose(english: "Link to Arena", norwegian: "Koble til Arena"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { showingEventLink = false }.disabled(busy) }
            ToolbarItem(placement: .confirmationAction) {
                Button("Send forslag") { Task { await proposeLink() } }.disabled(busy || eventSelection == nil)
            }
        }
        .task {
            eventLoading = true
            defer { eventLoading = false }
            do {
                let items: [ATHLTHTournamentRemote] = try await SupabaseEnvironment.client
                    .from("athlth_tournaments").select()
                    .eq("owner_id", value: session.profile.userID).eq("status", value: "inviting")
                    .eq("single_event_mode", value: true).order("created_at", ascending: false).limit(40).execute().value
                if !Task.isCancelled { eventOptions = items }
            } catch { if !Task.isCancelled { self.error = ATHLTHLocalization.choose(english: "Could not load Arena competitions.", norwegian: "Kunne ikke hente Arena-konkurranser.") } }
        }
    }
    @MainActor private func refreshResult() async {
        guard session.signedIn else { link = nil; result = nil; schedule = nil; representedClubID = nil; return }
        let account = session.profile.userID
        do {
            let snapshot: ATHLTHClubScheduleSnapshot = try await SupabaseEnvironment.client
                .rpc("arena_club_schedule_snapshot", params: ATHLTHClubMatchIDParams(p_match: proposal.id)).execute().value
            guard !Task.isCancelled, account == session.profile.userID else { return }
            if schedule != snapshot { schedule = snapshot }
            if representedClubID != snapshot.represented_club { representedClubID = snapshot.represented_club }
            let links: [ATHLTHClubEventLink] = try await SupabaseEnvironment.client
                .from("arena_club_event_links").select("tournament_id,event_title,definition,proposed_by_club,approved_at")
                .eq("match_id", value: proposal.id).limit(1).execute().value
            guard !Task.isCancelled, account == session.profile.userID else { return }
            if link != links.first { link = links.first }
            if link?.approved_at != nil {
                let snapshot: ATHLTHClubEventResult = try await SupabaseEnvironment.client
                    .rpc("arena_club_match_result", params: ATHLTHClubMatchIDParams(p_match: proposal.id)).execute().value
                guard !Task.isCancelled, account == session.profile.userID else { return }
                if result != snapshot { result = snapshot }
            } else if result != nil { result = nil }
            resultError = false
        } catch {
            if account == session.profile.userID && !Task.isCancelled {
                result = nil; resultError = true
            }
        }
    }
    @MainActor private func prepareArenaEvent(_ club: UUID) async {
        guard !busy, link == nil else { return }
        let account = session.profile.userID
        busy = true; defer { busy = false }
        do {
            let _: UUID = try await SupabaseEnvironment.client.rpc("arena_prepare_club_event",
                params: ATHLTHClubSideParams(p_match: proposal.id,p_club: club)).execute().value
            if session.profile.userID == account { await refreshResult() }
        } catch {
            if session.profile.userID == account {
                self.error = ATHLTHLocalization.choose(english: "Could not create the Arena match automatically. Check the exercise, invitation permissions and deadlines.", norwegian: "Kunne ikke opprette Arena-oppgjør automatisk. Kontroller øvelsen, invitasjonsrettigheter og tidsfristene.")
            }
        }
    }
    @MainActor private func proposeLink() async {
        guard let eventSelection, let clubID, !busy else { return }
        busy = true; defer { busy = false }
        do {
            try await SupabaseEnvironment.client.rpc("arena_propose_club_event_link",
                params: ATHLTHClubEventLinkParams(p_match: proposal.id,p_event: eventSelection,p_club: clubID)).execute()
            showingEventLink = false
            await refreshResult()
        } catch { self.error = ATHLTHLocalization.choose(english: "The competition must have the exact approved teams, one exercise and the agreed measurement.", norwegian: "Konkurransen må ha de eksakte godkjente lagene, én øvelse og avtalt måling.") }
    }
    @MainActor private func approveLink(_ club: UUID) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do {
            try await SupabaseEnvironment.client.rpc("arena_approve_club_event_link",
                params: ATHLTHClubSideParams(p_match: proposal.id,p_club: club)).execute()
            await refreshResult()
        } catch { self.error = ATHLTHLocalization.choose(english: "Could not approve. Check that the Arena setup has not changed.", norwegian: "Kunne ikke godkjenne. Kontroller at Arena-oppsettet ikke er endret.") }
    }

    private func status(_ value: String) -> String {
        value == "accepted" ? ATHLTHLocalization.choose(english: "Accepted", norwegian: "Godtatt") : value == "declined" ? ATHLTHLocalization.choose(english: "Declined", norwegian: "Avslått") : ATHLTHLocalization.choose(english: "Awaiting reply", norwegian: "Venter på svar")
    }
    @MainActor private func reload() async {
        let account = session.profile.userID
        loading = true; defer { if session.profile.userID == account { loading = false } }
        do {
            async let roster: [ATHLTHClubRosterRow] = SupabaseEnvironment.client
                .from("arena_club_match_roster").select("club_id,user_id,response,slot").eq("match_id", value: proposal.id).execute().value
            async let locked: [ATHLTHClubRosterLock] = SupabaseEnvironment.client
                .from("arena_club_match_locks").select("club_id").eq("match_id", value: proposal.id).execute().value
            async let captainRows: [ATHLTHClubCaptain] = SupabaseEnvironment.client
                .from("community_group_captains").select().in("group_id", values: [proposal.challengerClubID, proposal.opponentClubID]).execute().value
            async let volunteers: [ATHLTHClubAvailabilityRow] = SupabaseEnvironment.client
                .from("arena_club_match_availability").select("club_id,user_id").eq("match_id", value: proposal.id).execute().value
            async let chosen: [ATHLTHClubMatchCaptainRow] = SupabaseEnvironment.client
                .from("arena_club_match_captains").select("club_id,user_id").eq("match_id", value: proposal.id).execute().value
            let (r,l,c,v,tc) = try await (roster,locked,captainRows,volunteers,chosen)
            guard !Task.isCancelled, session.profile.userID == account else { return }
            rows = r; locks = l; captains = c; availability = v; teamCaptains = tc
            await reloadReserveConsents()
            restoreFormation(); error = nil
            await loadReserves()
            await refreshResult()
        } catch { if session.profile.userID == account { self.error = ATHLTHLocalization.choose(english: "Could not load the team selection.", norwegian: "Kunne ikke hente laguttaket.") } }
    }
    @MainActor private func reopenLineup() async {
        guard let clubID, canSelect, isLocked, !busy, link == nil else { return }
        busy = true; defer { busy = false }
        do {
            try await SupabaseEnvironment.client.rpc("arena_reopen_club_lineup",
                params: ATHLTHClubSideParams(p_match: proposal.id,p_club: clubID)).execute()
            await reload()
        } catch { self.error = ATHLTHLocalization.choose(english: "The team selection cannot be opened after the team deadline or once Arena is linked.", norwegian: "Laguttaket kan ikke åpnes etter lagfristen eller når Arena er koblet til.") }
    }
    @MainActor private func setMatchCaptain(_ user: UUID) async {
        guard let clubID, canSelect, !busy, proposal.startsAt > Date() else { return }
        busy = true; defer { busy = false }
        do {
            try await SupabaseEnvironment.client.rpc("arena_set_match_captain",
                params: ATHLTHClubMatchCaptainParams(p_match: proposal.id,p_club: clubID,p_user: user)).execute()
            await reload()
        } catch { self.error = ATHLTHLocalization.choose(english: "Could not choose the captain. The athlete must be confirmed and the exercise must not have started.", norwegian: "Kunne ikke velge kaptein. Utøveren må være bekreftet og øvelsen ikke startet.") }
    }
    @MainActor private func save(_ id: UUID) async {
        guard editable else { return }
        busy = true; defer { busy = false }
        do {
            try await SupabaseEnvironment.client.rpc("arena_save_club_lineup", params:
                ATHLTHClubLineupParams(p_match: proposal.id, p_club: id, p_users: slots,
                    p_reserves: Array(reserves.subtracting(selected)))).execute()
            await reload()
        } catch { self.error = ATHLTHLocalization.choose(english: "Could not save the selection. Check membership and team size.", norwegian: "Kunne ikke lagre uttaket. Sjekk medlemskap og lagstørrelse.") }
    }
    @MainActor private func respond(_ accept: Bool) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        do {
            try await SupabaseEnvironment.client.rpc("arena_respond_club_roster", params:
                ATHLTHClubRosterRespond(p_match: proposal.id, p_accept: accept)).execute()
            await reload()
        } catch { self.error = ATHLTHLocalization.choose(english: "Could not reply to the team invitation.", norwegian: "Kunne ikke svare på laginvitasjonen.") }
    }
    @MainActor private func lock(_ id: UUID) async {
        guard editable else { return }
        busy = true; defer { busy = false }
        do {
            try await SupabaseEnvironment.client.rpc("arena_lock_club_roster", params:
                ATHLTHClubRosterLockParams(p_match: proposal.id, p_club: id)).execute()
            await reload()
        } catch { self.error = ATHLTHLocalization.choose(english: "Every team place must be approved before the team can be locked.", norwegian: "Alle lagplasser må være godkjent før laget kan låses.") }
    }
}

enum ATHLTHClubFormation {
    static func rows(for count: Int, maxColumns: Int = 4) -> [[Int]] {
        let count = max(0, min(20, count))
        if maxColumns < 4 {
            let columns = max(1,maxColumns)
            return stride(from: 0, to: count, by: columns).map { Array($0..<min($0+columns,count)) }
        }
        let sizes: [Int]
        switch count {
        case 0: sizes = []
        case 1: sizes = [1]
        case 2: sizes = [1, 1]
        case 3: sizes = [2, 1]
        case 4: sizes = [1, 2, 1]
        case 5: sizes = [2, 1, 2]
        case 6: sizes = [2, 2, 2]
        case 7: sizes = [2, 3, 2]
        case 8: sizes = [3, 2, 3]
        case 9: sizes = [3, 3, 3]
        case 10: sizes = [3, 4, 3]
        case 11: sizes = [3, 3, 4, 1]
        default:
            let lines = (count + 3) / 4
            sizes = (0..<lines).map { count / lines + ($0 < count % lines ? 1 : 0) }
        }
        var offset = 0
        return sizes.map { size in
            defer { offset += size }
            return Array(offset..<(offset + size))
        }
    }
}

private struct ATHLTHClubReserveRow: Decodable { let user_id: UUID }
private struct ATHLTHClubPreviousSlot: Decodable { let user_id: UUID; let slot: Int }
private struct ATHLTHClubLineupParams: Encodable {
    let p_match: UUID; let p_club: UUID; let p_users: [UUID?]; let p_reserves: [UUID]
}
private struct ATHLTHClubSideParams: Encodable { let p_match: UUID; let p_club: UUID }
private struct ATHLTHClubMatchIDParams: Encodable { let p_match: UUID }
private struct ATHLTHClubEventLinkParams: Encodable { let p_match: UUID; let p_event: UUID; let p_club: UUID }
private struct ATHLTHClubEventLink: Decodable, Equatable {
    struct Definition: Decodable, Equatable { let title: String; let metric: String; let target_value: Double? }
    let tournament_id: UUID
    let event_title: String
    let definition: Definition
    let proposed_by_club: UUID
    let approved_at: Date?
}
private struct ATHLTHClubEventResult: Decodable, Equatable {
    let state: String
    let home_count: Int?
    let away_count: Int?
    let home_size: Int?
    let away_size: Int?
    let home_score: Double?
    let away_score: Double?
    let home_missed: Int?
    let away_missed: Int?
    let home_yellow: Int?
    let away_yellow: Int?
    let home_penalty: Int?
    let away_penalty: Int?
    let own_discipline: [ATHLTHClubDisciplineRow]?
    let home_base: Double?
    let away_base: Double?
    let home_percent: Int?
    let away_percent: Int?
    let home_mvp_bonus: Double?
    let away_mvp_bonus: Double?
    let own_mvp: [ATHLTHClubMVPRow]?
    let winner: String?
}
private struct ATHLTHClubLinkedEventView: View {
    let eventID: UUID
    @State private var event: ATHLTHTournamentRemote?
    @State private var unavailable = false
    var body: some View {
        Group {
            if let event { ATHLTHTournamentLiveDetailView(tournament: event) }
            else if unavailable { ContentUnavailableView("Arena-oppgjøret er ikke tilgjengelig", systemImage: "flag") }
            else { ProgressView() }
        }
        .task(id: eventID) {
            do {
                let loaded = try await ATHLTHTournamentCloudService().currentTournament(id: eventID)
                if !Task.isCancelled { event = loaded; unavailable = loaded == nil }
            } catch { if !Task.isCancelled { unavailable = true } }
        }
    }
}

private struct ATHLTHClubSeasonParams: Encodable { let p_club: UUID; let p_year: Int }
private struct ATHLTHClubSeasonResult: Decodable, Identifiable {
    let id: UUID
    let title: String
    let opponent: String
    let starts_at: Date
    let outcome: String
    let own_score: Double
    let opponent_score: Double
    let metric: String
    let aggregation: String
}
struct ATHLTHClubSeasonOverview: View {
    let initialClubID: UUID?
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @State private var club: UUID?
    @State private var year = ClubAgreementRules.season(Date())
    @State private var history: [ATHLTHClubSeasonResult] = []
    @State private var loading = false
    @State private var failed = false
    private var clubs: [CommunityGroupRecord] {
        groups.groups.filter { groups.isMember(of: $0) || groups.canManage($0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    private var key: String { session.profile.userID.uuidString + "|" + (club?.uuidString ?? "") + "|" + String(year) }
    private var clubName: String {
        clubs.first { $0.id == club }?.name ?? ATHLTHLocalization.choose(english: "Choose club", norwegian: "Velg klubb")
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ATHLTHClubHero(
                    kicker: ATHLTHLocalization.choose(english: "Season overview", norwegian: "Sesongoversikt"),
                    title: clubName
                ) {
                    ATHLTHClubSeasonPickers(clubs: clubs, club: $club, year: $year)
                }
                HStack(spacing: 10) {
                    ATHLTHClubStatTile(value: String(history.filter { $0.outcome == "win" }.count),
                                       title: ATHLTHLocalization.choose(english: "Wins", norwegian: "Seire"))
                    ATHLTHClubStatTile(value: String(history.filter { $0.outcome == "draw" }.count),
                                       title: ATHLTHLocalization.choose(english: "Draws", norwegian: "Uavgjort"))
                    ATHLTHClubStatTile(value: String(history.filter { $0.outcome == "loss" }.count),
                                       title: ATHLTHLocalization.choose(english: "Losses", norwegian: "Tap"))
                }
                Text(ATHLTHLocalization.choose(english: "Finished club matches", norwegian: "Fullførte klubboppgjør"))
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .padding(.top, 6)
                if loading { ProgressView().frame(maxWidth: .infinity) }
                else if failed { Button("Kunne ikke hente historikk · Prøv igjen") { Task { await reload() } } }
                else if history.isEmpty { ContentUnavailableView("Ingen godkjente oppgjør", systemImage: "trophy") }
                ForEach(history) { item in
                    result(item)
                }
                Text("Viser inntil 100 siste godkjente oppgjør i valgt kalenderår. Ingen ufullstendige resultater teller.")
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }.padding(16).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(english: "Season overview", norwegian: "Sesongoversikt"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear { if club == nil { club = clubs.first(where: { $0.id == initialClubID })?.id ?? clubs.first?.id } }
        .onChange(of: session.profile.userID) { _, _ in
            history = []; club = nil
        }
        .task(id: key) { await reload() }
        .refreshable { await reload() }
    }
    private func result(_ item: ATHLTHClubSeasonResult) -> some View {
        let won = item.outcome == "win"
        let outcome = won ? ATHLTHLocalization.choose(english: "Win", norwegian: "Seier")
            : item.outcome == "loss" ? ATHLTHLocalization.choose(english: "Loss", norwegian: "Tap")
            : ATHLTHLocalization.choose(english: "Draw", norwegian: "Uavgjort")
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(outcome)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(won ? Color.white : ATHLTHPlanDesign.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(won ? CommunityClubTheme.green.leaf : ATHLTHPlanDesign.ink.opacity(0.08), in: Capsule())
                Spacer(minLength: 6)
                Text(item.starts_at.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(english: "Against ", norwegian: "Mot ") + item.opponent)
                        .font(.system(.title3, design: .serif).weight(.semibold))
                    Text(item.title).font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer(minLength: 8)
                Text(item.own_score.formatted(.number.precision(.fractionLength(0...2))) + " – " +
                     item.opponent_score.formatted(.number.precision(.fractionLength(0...2))))
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .monospacedDigit()
            }
            Text(ATHLTHClubScoringRule.label(item.aggregation, metric: item.metric))
                .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .padding(16)
        .athlthPlanCard(radius: 24)
        .accessibilityElement(children: .combine)
    }
    @MainActor private func reload() async {
        let request = key
        history = []; failed = false
        guard session.signedIn, let club else { return }
        loading = true; defer { if request == key { loading = false } }
        do {
            let data: [ATHLTHClubSeasonResult] = try await SupabaseEnvironment.client
                .rpc("arena_club_season_history", params: ATHLTHClubSeasonParams(p_club: club,p_year: year)).execute().value
            if !Task.isCancelled, request == key { history = data }
        } catch { if !Task.isCancelled, request == key { failed = true } }
    }
}

private struct ATHLTHClubAvailabilityRow: Decodable { let club_id: UUID; let user_id: UUID }
private struct ATHLTHArenaClubAvailabilityParams: Encodable { let p_match: UUID; let p_club: UUID; let p_available: Bool; let p_auto_consent: Bool }

private struct ATHLTHClubScheduleSnapshot: Decodable, Equatable {
    let state: String
    let reason: String?
    let represented_club: UUID?
}
enum ATHLTHClubSchedulePolicy {
    static func label(_ policy: String?) -> String {
        switch policy { case "normal": return ATHLTHLocalization.choose(english: "Start as normal", norwegian: "Start som normalt"); case "handicap": return ATHLTHLocalization.choose(english: "Start with a handicap", norwegian: "Start med handicap"); default: return ATHLTHLocalization.choose(english: "Call off if the team is incomplete", norwegian: "Avlys ved ufullstendig lag") }
    }
    static func stateLabel(_ state: String) -> String {
        switch state { case "registration": return ATHLTHLocalization.choose(english: "Sign-up open", norwegian: "Påmelding åpen"); case "selection": return ATHLTHLocalization.choose(english: "Team selection in progress", norwegian: "Laguttak pågår"); case "ready": return ATHLTHLocalization.choose(english: "Teams are locked · prepare Arena", norwegian: "Lagene er låst · klargjør Arena"); case "waiting": return ATHLTHLocalization.choose(english: "Waiting for Arena setup", norwegian: "Venter på Arena-klargjøring"); case "started": return ATHLTHLocalization.choose(english: "The match has started", norwegian: "Oppgjøret er startet"); case "cancelled": return ATHLTHLocalization.choose(english: "The match has been called off", norwegian: "Oppgjøret er avlyst"); case "completed": return ATHLTHLocalization.choose(english: "The match is complete", norwegian: "Oppgjøret er fullført"); default: return ATHLTHLocalization.choose(english: "Planned match", norwegian: "Planlagt oppgjør") }
    }
    static func reasonLabel(_ reason: String) -> String {
        switch reason { case "short_team": return ATHLTHLocalization.choose(english: "Too few confirmed athletes by the team deadline.", norwegian: "For få bekreftede utøvere innen lagfristen."); case "arena_not_ready": return ATHLTHLocalization.choose(english: "The Arena rules, link or ready status were not approved before the start.", norwegian: "Arena-reglene, koblingen eller klarstatus var ikke godkjent innen start."); default: return ATHLTHLocalization.choose(english: "The match could not be started.", norwegian: "Oppgjøret kunne ikke startes.") }
    }
}

private struct ATHLTHClubMatchCaptainRow: Decodable { let club_id: UUID; let user_id: UUID }
private struct ATHLTHClubMatchCaptainParams: Encodable { let p_match: UUID; let p_club: UUID; let p_user: UUID }

private struct ATHLTHClubDisciplineRow: Decodable, Equatable { let user_id: UUID; let penalty: Int }

private struct ATHLTHClubMVPRow: Decodable, Equatable { let user_id: UUID; let bonus: Double }

private struct ATHLTHClubRoundDraft: Identifiable {
    let id = UUID()
    var title = ""
    var exerciseID: UUID?
    var templateID: UUID?
    var weightReps = 1
    var weightBasis = "totalKilograms"
    var metric = "repetitions"
    var teamSize = 3
    var lineupDeadline: Date
    var startsAt: Date
    var endsAt: Date
}
private struct ATHLTHClubSeriesParams: Encodable {
    let p_title: String
    let p_rounds: [ATHLTHClubMatchCreateParams]
}
private struct ATHLTHClubSpectatorSnapshot: Decodable, Equatable {
    let state: String
    let revealed: Bool
    let players: [ATHLTHClubSpectatorPlayer]
}
private struct ATHLTHClubSpectatorPlayer: Identifiable, Decodable, Equatable {
    let user_id: UUID
    let club_id: UUID
    let name: String
    let slot: Int
    let state: String
    let score: Double?
    var id: UUID { user_id }
}
private struct ATHLTHClubSpectatorView: View {
    let proposal: ATHLTHClubMatchProposal
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var snapshot: ATHLTHClubSpectatorSnapshot?
    @State private var failed = false
    @State private var signalRevision = UUID()
    private var taskKey: String { "\(session.profile.userID)|\(session.signedIn)|\(scenePhase)|\(signalRevision)" }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                Text(proposal.title).font(.system(.largeTitle, design: .serif).weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                if let snapshot {
                    Label(snapshot.revealed ? ATHLTHLocalization.choose(english: "The round is over · results open", norwegian: "Runden er ferdig · resultater åpne") : ATHLTHLocalization.choose(english: "The opponent's results are hidden", norwegian: "Motstanderens resultater er skjult"),
                          systemImage: snapshot.revealed ? "flag.checkered" : "lock.fill")
                        .font(.subheadline.weight(.medium)).foregroundStyle(ATHLTHPlanDesign.accentInk)
                    if snapshot.state == "cancelled" {
                        Text("Runden er avlyst.").foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    } else if snapshot.players.isEmpty {
                        Text("Ingen resultater tilgjengelig ennå.").foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    team(proposal.challengerName, id: proposal.challengerClubID, snapshot: snapshot)
                    team(proposal.opponentName, id: proposal.opponentClubID, snapshot: snapshot)
                } else if !failed { ProgressView().frame(maxWidth: .infinity) }
                if failed {
                    Button("Kunne ikke hente liveoversikten · Prøv igjen") { Task { await reload() } }
                }
                Text("Innsendte resultater er foreløpige frem til Arena har godkjent dem.")
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }.padding(16).frame(maxWidth: 820).frame(maxWidth: .infinity)
        }
        .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(english: "Live overview", norwegian: "Liveoversikt"))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: session.profile.userID) { _, _ in snapshot = nil; failed = false }
        .modifier(ClubSignalObserver(scope: proposal.id, owner: session.signedIn && snapshot?.revealed != true ? session.profile.userID : nil, revision: $signalRevision))
        .task(id: taskKey) {
            guard scenePhase == .active, session.signedIn else { return }
            while !Task.isCancelled {
                await reload()
                if snapshot?.revealed == true || ["cancelled","invalid","incomplete"].contains(snapshot?.state ?? "") { break }
                do { try await Task.sleep(for: .seconds(25)) } catch { break }
            }
        }
        .refreshable { await reload() }
    }
    private func team(_ name: String, id: UUID, snapshot: ATHLTHClubSpectatorSnapshot) -> some View {
        let players = snapshot.players.filter { $0.club_id == id }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "shield").foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(name).font(.headline).foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer()
                if players.isEmpty && !snapshot.revealed { Image(systemName: "lock").foregroundStyle(ATHLTHPlanDesign.secondaryInk) }
            }
            if players.isEmpty {
                Text(snapshot.revealed ? ATHLTHLocalization.choose(english: "No recorded results", norwegian: "Ingen registrerte resultater") : ATHLTHLocalization.choose(english: "Results hidden or not available yet", norwegian: "Resultater skjult eller ikke tilgjengelige ennå"))
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            ForEach(players) { player in
                HStack(spacing: 10) {
                    Text("\(player.slot)").font(.caption.weight(.semibold)).frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(player.name).font(.subheadline.weight(.medium))
                        Text(player.state == "approved" ? ATHLTHLocalization.choose(english: "Approved", norwegian: "Godkjent") : player.state == "submitted" ? ATHLTHLocalization.choose(english: "Under review", norwegian: "Til kontroll") :
                             player.state == "missed" ? ATHLTHLocalization.choose(english: "Missed", norwegian: "Stryk") : player.state == "rejected" ? ATHLTHLocalization.choose(english: "Rejected", norwegian: "Underkjent") : ATHLTHLocalization.choose(english: "Waiting", norwegian: "Venter"))
                            .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    Spacer()
                    if let score = player.score {
                        Text(score.formatted(.number.precision(.fractionLength(0...2))) + " " + unit)
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                }.foregroundStyle(ATHLTHPlanDesign.ink).padding(.vertical, 5)
            }
        }.padding(14).athlthPlanCard()
    }
    private var unit: String {
        switch proposal.metric { case "time": return ATHLTHLocalization.choose(english: "sec", norwegian: "sek"); case "distance": return "m"; case "weight": return "kg"; default: return "reps" }
    }
    @MainActor private func reload() async {
        let account = session.profile.userID
        guard session.signedIn else { snapshot = nil; return }
        do {
            let data: ATHLTHClubSpectatorSnapshot = try await SupabaseEnvironment.client.rpc("arena_club_spectator_snapshot",
                params: ATHLTHClubMatchIDParams(p_match: proposal.id)).execute().value
            guard !Task.isCancelled, account == session.profile.userID else { return }
            if snapshot != data { snapshot = data }
            if failed { failed = false }
        } catch {
            if !Task.isCancelled, account == session.profile.userID { snapshot = nil; failed = true }
        }
    }
}
private struct ATHLTHClubPlayerStat: Identifiable, Decodable {
    let user_id: UUID
    let name: String
    let rounds: Int
    let approved: Int
    let missed: Int
    let captain_rounds: Int
    let yellow_cards: Int
    let mvp_bonus: Double
    let total_points: Double
    var id: UUID { user_id }
}
struct ATHLTHClubPlayerStatisticsView: View {
    let initialClubID: UUID?
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @State private var club: UUID?
    @State private var year = ClubAgreementRules.season(Date())
    @State private var rows: [ATHLTHClubPlayerStat] = []
    @State private var failed = false
    @State private var loading = false
    private var clubs: [CommunityGroupRecord] {
        groups.groups.filter { groups.isMember(of: $0) || groups.canManage($0) }
    }
    private var key: String { session.profile.userID.uuidString + "|" + (club?.uuidString ?? "") + "|" + String(year) }
    private var clubName: String {
        clubs.first { $0.id == club }?.name ?? ATHLTHLocalization.choose(english: "Choose club", norwegian: "Velg klubb")
    }
    private var ranked: [ATHLTHClubPlayerStat] {
        rows.sorted {
            if $0.total_points != $1.total_points { return $0.total_points > $1.total_points }
            if $0.approved != $1.approved { return $0.approved > $1.approved }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ATHLTHClubHero(
                    kicker: ATHLTHLocalization.choose(english: "Player statistics", norwegian: "Spillerstatistikk"),
                    title: clubName
                ) {
                    ATHLTHClubSeasonPickers(clubs: clubs, club: $club, year: $year)
                }
                if loading { ProgressView().frame(maxWidth: .infinity) }
                else if failed { Button("Prøv igjen") { Task { await reload() } } }
                else if rows.isEmpty { ContentUnavailableView("Ingen spillerstatistikk ennå",systemImage: "chart.bar") }
                ForEach(Array(ranked.enumerated()), id: \.element.id) { index, row in
                    player(row, rank: index + 1)
                }
                Text("Kun fullførte klubbøvelser i valgt sesong. Totalpoeng er duellpoeng med kapteinsbonus, MVP, handicap og eventuelle minuspoeng. Råmålinger summeres ikke som poeng.")
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }.padding(16).frame(maxWidth: 820).frame(maxWidth: .infinity)
        }.background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(english: "Player statistics", norwegian: "Spillerstatistikk")).navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear { if club == nil { club = clubs.first(where: { $0.id == initialClubID })?.id ?? clubs.first?.id } }
        .onChange(of: session.profile.userID) { _, _ in rows = []; club = nil }
        .task(id: key) { await reload() }.refreshable { await reload() }
    }
    private func player(_ row: ATHLTHClubPlayerStat, rank: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("\(rank)")
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(rank <= 3 ? Color.white : ATHLTHPlanDesign.secondaryInk)
                    .frame(width: 36, height: 36)
                    .background(rank <= 3 ? CommunityClubTheme.midnight.forest : ATHLTHPlanDesign.ink.opacity(0.06),
                                in: Circle())
                Text(row.name)
                    .font(.system(.headline, design: .serif))
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(row.total_points.formatted(.number.precision(.fractionLength(0...2))))
                        .font(.system(.title, design: .serif).weight(.semibold)).monospacedDigit()
                    Text(ATHLTHLocalization.choose(english: "points", norwegian: "poeng"))
                        .font(.caption2).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            HStack {
                stat(ATHLTHLocalization.choose(english: "Rounds", norwegian: "Runder"),row.rounds)
                Divider()
                stat(ATHLTHLocalization.choose(english: "Approved", norwegian: "Godkjent"),row.approved)
                Divider()
                stat(ATHLTHLocalization.choose(english: "Missed", norwegian: "Stryk"),row.missed)
            }
            if row.captain_rounds > 0 || row.yellow_cards > 0 || row.mvp_bonus > 0 {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { honours(row) }
                    VStack(alignment: .leading, spacing: 8) { honours(row) }
                }
            }
        }
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .padding(16)
        .athlthPlanCard(radius: 24)
    }
    @ViewBuilder private func honours(_ row: ATHLTHClubPlayerStat) -> some View {
        if row.captain_rounds > 0 {
            ATHLTHClubRuleChip(text: ATHLTHLocalization.choose(english: "Captain \(row.captain_rounds)×", norwegian: "Kaptein \(row.captain_rounds)×"),
                               symbol: "c.circle.fill")
        }
        if row.yellow_cards > 0 {
            ATHLTHClubRuleChip(text: ATHLTHLocalization.choose(english: "\(row.yellow_cards) yellow cards", norwegian: "\(row.yellow_cards) gule kort"),
                               symbol: "rectangle.portrait.fill")
        }
        if row.mvp_bonus > 0 {
            ATHLTHClubRuleChip(text: row.mvp_bonus.formatted(.number.precision(.fractionLength(0...2)))
                               + ATHLTHLocalization.choose(english: " bonus points", norwegian: " bonuspoeng"),
                               symbol: "star.fill")
        }
    }
    private func stat(_ title: String, _ number: Int) -> some View {
        VStack(spacing: 2) {
            Text(String(number)).font(.system(.title3, design: .serif).weight(.semibold)).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }.frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
    @MainActor private func reload() async {
        let request = key
        rows = []; failed = false
        guard session.signedIn, let club else { loading = false; return }
        loading = true; defer { if request == key { loading = false } }
        do {
            let data: [ATHLTHClubPlayerStat] = try await SupabaseEnvironment.client.rpc("arena_club_player_statistics_v2",
                params: ATHLTHClubSeasonParams(p_club: club,p_year: year)).execute().value
            if !Task.isCancelled, request == key { rows = data }
        } catch { if !Task.isCancelled, request == key { failed = true } }
    }
}

private struct ATHLTHClubSeriesSummary: Decodable, Equatable {
    let home: Double
    let away: Double
    let completed: Int
    let total: Int
    let cancelled: Int
    let final: Bool
    let rounds: [ATHLTHClubSeriesRoundResult]
}
private struct ATHLTHClubSeriesRoundResult: Identifiable, Decodable, Equatable {
    let id: UUID
    let change: ClubRoundRequest?
    let state: String
    let winner: String?
    let home_score: Double?
    let away_score: Double?
}
private struct ATHLTHClubSeriesSummaryParams: Encodable { let p_series: UUID }
private struct ATHLTHClubSeriesOverview: View {
    let seriesID: UUID
    let rounds: [ATHLTHClubMatchProposal]
    @EnvironmentObject private var groups: CommunityGroupStore
    @State private var updatedRounds: [ATHLTHClubMatchProposal]?
    @State private var editingRound: ATHLTHClubMatchProposal?
    @State private var loadToken = UUID()
    private var fixtures: [ATHLTHClubMatchProposal] { updatedRounds ?? rounds }
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var summary: ATHLTHClubSeriesSummary?
    @State private var failed = false
    @State private var signalRevision = UUID()
    private var taskKey: String { "\(session.profile.userID)|\(session.signedIn)|\(scenePhase)|\(signalRevision)" }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if let first = fixtures.first {
                    Text(first.seriesTitle ?? first.title).font(.system(.largeTitle,design: .serif).weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    if let summary {
                        VStack(spacing: 8) {
                            HStack {
                                team(first.challengerName, score: summary.home)
                                Text("VS").font(.caption.weight(.bold)).foregroundStyle(ATHLTHPlanDesign.accentInk)
                                team(first.opponentName, score: summary.away)
                            }
                            Text(ATHLTHLocalization.choose(english: "\(summary.completed) of \(summary.total) rounds finished", norwegian: "\(summary.completed) av \(summary.total) runder ferdig"))
                                .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            if summary.final {
                                Text(summary.home == summary.away ? ATHLTHLocalization.choose(english: "Draw", norwegian: "Uavgjort") :
                                     (summary.home > summary.away ? first.challengerName : first.opponentName) + ATHLTHLocalization.choose(english: " won the match", norwegian: " vant oppgjøret"))
                                    .font(.headline).foregroundStyle(ATHLTHPlanDesign.accentInk)
                        } else if summary.total == 0 {
                            Text("Alle rundene er strøket. Ingen vinner kåres.")
                        } else if summary.cancelled > 0 {
                            Text(ATHLTHLocalization.choose(english: "\(summary.cancelled) called off · agree on a new time or exercise, or scratch the round.", norwegian: "\(summary.cancelled) avlyst · avtal ny tid, ny øvelse eller stryk runden."))
                                .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                            Text("Rundeseier 1 p · uavgjort ½ p. Ulike måleenheter summeres ikke.")
                                .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }.padding(16).athlthPlanCard()
                    }
                    ForEach(fixtures) { round in
                        let result = summary?.rounds.first { $0.id == round.id }
                        VStack(alignment: .leading, spacing: 7) {
                            Text(ATHLTHLocalization.choose(english: "ROUND \(round.roundNumber ?? 1)", norwegian: "RUNDE \(round.roundNumber ?? 1)")).font(.caption2.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            Text(round.title).font(.headline).foregroundStyle(ATHLTHPlanDesign.ink)
                            if result?.state == "completed", let home = result?.home_score, let away = result?.away_score {
                                Text(home.formatted(.number.precision(.fractionLength(0...2))) + " – " +
                                     away.formatted(.number.precision(.fractionLength(0...2))))
                                    .font(.title2.weight(.semibold)).monospacedDigit()
                                Text(ATHLTHClubScoringRule.label(round.aggregation, metric: round.metric)).font(.caption)
                            } else if result?.state == "omitted" {
                                Label("Strøket av begge klubber", systemImage: "minus.circle")
                            } else if result?.state == "cancelled" {
                                Label(result?.change == nil ? ATHLTHLocalization.choose(english: "Called off", norwegian: "Avlyst") : ATHLTHLocalization.choose(english: "Called off · proposal awaiting reply", norwegian: "Avlyst · forslag venter på svar"), systemImage: "calendar.badge.exclamationmark")
                                if groups.groups.contains(where: {
                                    ($0.id == round.challengerClubID || $0.id == round.opponentClubID) && groups.canManage($0)
                                }) {
                                    Button(result?.change == nil ? ATHLTHLocalization.choose(english: "Suggest change", norwegian: "Foreslå endring") : ATHLTHLocalization.choose(english: "Show proposal", norwegian: "Vis forslag")) { editingRound = round }
                                        .buttonStyle(.bordered)
                                }
                            } else {
                                Label("Motstanderens resultat skjult", systemImage: "lock")
                                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                            if result?.state != "omitted" && result?.state != "cancelled" {
                                NavigationLink { ATHLTHClubSpectatorView(proposal: round) } label: {
                                    Label("Se liveoversikt", systemImage: "dot.radiowaves.left.and.right").frame(minHeight: 44)
                                }
                                NavigationLink { ATHLTHClubRosterView(proposal: round) } label: {
                                    Label("Lagformasjon", systemImage: "person.3").frame(minHeight: 44)
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(14).athlthPlanCard()
                    }
                }
                if failed { Button("Prøv igjen") { Task { await reload() } } }
                else if summary == nil { ProgressView().frame(maxWidth: .infinity) }
            }.padding(16).frame(maxWidth: 820).frame(maxWidth: .infinity)
        }.background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(english: "Club match", norwegian: "Klubboppgjør")).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingRound) { round in
            ClubRoundEditor(round: round, request: summary?.rounds.first(where: { $0.id == round.id })?.change) {
                await reload()
            }
        }
        .onChange(of: session.profile.userID) { _, _ in summary = nil; updatedRounds = nil; editingRound = nil }
        .modifier(ClubSignalObserver(scope: seriesID, owner: session.signedIn && summary?.final != true ? session.profile.userID : nil, revision: $signalRevision))
        .task(id: taskKey) {
            guard scenePhase == .active, session.signedIn else { return }
            while !Task.isCancelled {
                await reload()
                if let summary, summary.final || summary.total == 0 { break }
                do { try await Task.sleep(for: .seconds(45)) } catch { break }
            }
        }.refreshable { await reload() }
    }
    private func team(_ name: String,score: Double) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "shield").font(.title2).foregroundStyle(ATHLTHPlanDesign.accentInk)
            Text(name).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
            Text(score.formatted(.number.precision(.fractionLength(0...1))))
                .font(.system(.largeTitle,design: .rounded).weight(.bold)).monospacedDigit()
        }.frame(maxWidth: .infinity).foregroundStyle(ATHLTHPlanDesign.ink)
    }
    @MainActor private func reload() async {
        let account = session.profile.userID
        let token = UUID()
        loadToken = token
        guard session.signedIn else { summary = nil; updatedRounds = nil; return }
        do {
            let data: ATHLTHClubSeriesSummary = try await SupabaseEnvironment.client
                .rpc("arena_club_series_summary",params: ATHLTHClubSeriesSummaryParams(p_series: seriesID)).execute().value
            let ids = data.rounds.map(\.id)
            if ids != fixtures.map(\.id) {
                let fresh: [ATHLTHClubMatchProposal] = try await SupabaseEnvironment.client
                    .from("arena_club_match_proposals").select(ATHLTHClubMatchProposal.selectionColumns)
                    .eq("series_id", value: seriesID).order("round_number").execute().value
                guard !Task.isCancelled, token == loadToken, account == session.profile.userID else { return }
                guard fresh.map(\.id) == ids else { failed = true; return }
                updatedRounds = fresh
            }
            if !Task.isCancelled, token == loadToken, account == session.profile.userID {
                if summary != data { summary = data }
                if failed { failed = false }
            }
        } catch { if !Task.isCancelled, token == loadToken, account == session.profile.userID { summary = nil; failed = true } }
    }
}

private struct ATHLTHClubLateSwap { let outgoing: UUID; let incoming: UUID }
private struct ATHLTHClubLateSwapParams: Encodable { let p_match: UUID; let p_club: UUID; let p_outgoing: UUID; let p_incoming: UUID }
private struct ATHLTHClubReserveConsentRow: Decodable, Equatable { let club_id: UUID; let user_id: UUID }
private struct ATHLTHClubReserveConsentParams: Encodable { let p_match: UUID; let p_club: UUID; let p_consent: Bool }

private struct ATHLTHClubArenaTemplate: Decodable, Identifiable {
    let id: UUID
    let title: String
}
private struct ATHLTHClubMeasurementSelection: View {
    let metric: String
    @Binding var exercise: UUID?
    @Binding var template: UUID?
    @Binding var weightReps: Int
    @Binding var weightBasis: String
    @State private var templates: [ATHLTHClubArenaTemplate] = []
    @State private var failed = false
    var body: some View {
        Group {
        if metric == "time" || metric == "distance" {
            Picker(metric == "time" ? ATHLTHLocalization.choose(english: "Fixed distance", norwegian: "Fast distanse") : ATHLTHLocalization.choose(english: "Fixed duration", norwegian: "Fast varighet"), selection: $template) {
                Text("Velg Arena-mal").tag(UUID?.none)
                ForEach(templates) { item in Text(item.title).tag(Optional(item.id)) }
            }
            if failed { Text("Kunne ikke hente Arena-maler.").font(.footnote).foregroundStyle(.secondary) }
            Text("Målet fra Arena-malen blir en del av avtalen.").font(.footnote)
        } else {
            ATHLTHClubExerciseSelector(selection: $exercise)
            if metric == "weight" {
                Stepper(ATHLTHLocalization.choose(english: "At least \(weightReps) repetitions", norwegian: "Minst \(weightReps) repetisjoner"), value: $weightReps, in: 1...100)
                Picker("Vektregistrering", selection: $weightBasis) {
                    Text("Totalvekt").tag("totalKilograms")
                    Text("Vekt per hånd").tag("kilogramsPerHand")
                    Text("Vektmagasin").tag("machineStackKilograms")
                }
                Text("Tyngste godkjente løft, ett forsøk per utøver.").font(.footnote)
            }
        }
        }
        .onChange(of: metric) { _, _ in exercise = nil; template = nil; templates = []; failed = false }
        .task(id: metric) { await loadTemplates() }
    }
    // Keep loading on the containing view rather than an individual picker.
    private func loadTemplates() async {
        guard metric == "time" || metric == "distance" else { return }
        do {
            let data: [ATHLTHClubArenaTemplate] = try await SupabaseEnvironment.client
                .from("athlth_tournament_activity_templates").select("id,title")
                .eq("is_active", value: true).eq("metric", value: metric == "time" ? "distance" : "duration")
                .order("title").limit(100).execute().value
            if !Task.isCancelled { templates = data; failed = false }
        } catch { if !Task.isCancelled { templates = []; failed = true } }
    }
}

 // A club-scoped, read-only entry point. No result values are fetched here.
 // All result visibility and roster permissions remain in the existing screens.
struct ATHLTHClubArenaOverviewCard: View {
    let club: CommunityGroupRecord
    var compact = false
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var groups: CommunityGroupStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var fixtures: [ATHLTHClubMatchProposal] = []
    @State private var loadedAccount: UUID?
    @State private var failed = false
    @State private var loading = false

    private var upcoming: ATHLTHClubMatchProposal? {
        guard loadedAccount == session.profile.userID, session.signedIn else { return nil }
        let now = Date()
        return fixtures.filter { $0.endsAt > now && $0.status == "accepted" && !["cancelled", "completed"].contains($0.scheduleState ?? "") }
            .min { $0.startsAt < $1.startsAt }
    }
    private var pending: ATHLTHClubMatchProposal? {
        guard loadedAccount == session.profile.userID, session.signedIn, groups.canManage(club) else { return nil }
        return fixtures.first { $0.status == "pending" && $0.opponentClubID == club.id && $0.registrationCloses > Date() }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.title2).foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 44, height: 44)
                    .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 3) {
                    Text("ATHLTH ARENA").font(.caption2.weight(.semibold)).tracking(1.1)
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    Text(ATHLTHLocalization.choose(english: "Club matches", norwegian: "Klubboppgjør"))
                        .font(.title3.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.ink)
                }
                Spacer(minLength: 0)
            }
            if let fixture = pending {
                NavigationLink { ATHLTHClubMatchHubView(initialClubID: club.id) } label: {
                    Label(ATHLTHLocalization.choose(english: "New match proposal from ", norwegian: "Nytt oppgjørsforslag fra ") + fixture.challengerName, systemImage: "envelope.badge")
                        .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10).background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).foregroundStyle(ATHLTHPlanDesign.accentInk)
            }
            if let fixture = upcoming {
                VStack(alignment: .leading, spacing: 8) {
                    Text(fixture.startsAt > Date() ? ATHLTHLocalization.choose(english: "NEXT ROUND", norwegian: "NESTE RUNDE") : ATHLTHLocalization.choose(english: "PLANNED TIME WINDOW", norwegian: "PLANLAGT TIDSVINDU"))
                        .font(.caption2.weight(.semibold)).tracking(0.8).foregroundStyle(ATHLTHPlanDesign.accentInk)
                    Text(fixture.challengerName + "  vs  " + fixture.opponentName)
                        .font(.headline).foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(fixture.seriesTitle.map { $0 + " · " + fixture.title } ?? fixture.title)
                        .font(.subheadline).foregroundStyle(ATHLTHPlanDesign.ink)
                    if let round = fixture.roundNumber, let total = fixture.roundCount {
                        Text(ATHLTHLocalization.choose(english: "Round \(round) of \(total)", norwegian: "Runde \(round) av \(total)")).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    Text(fixture.startsAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    if fixture.startsAt > Date() {
                        Text(ATHLTHLocalization.choose(english: "Team deadline ", norwegian: "Lagfrist ") + fixture.lineupCloses.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    let actions = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(spacing: 12))
                    actions {
                        NavigationLink { ATHLTHClubRosterView(proposal: fixture) } label: {
                            Label("Lag og regler", systemImage: "person.3").frame(minHeight: 44)
                        }
                        NavigationLink { ATHLTHClubSpectatorView(proposal: fixture) } label: {
                            Label("Live og resultat", systemImage: "dot.radiowaves.left.and.right").frame(minHeight: 44)
                        }
                    }.font(.caption.weight(.semibold)).foregroundStyle(ATHLTHPlanDesign.accentInk).buttonStyle(.plain)
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12).background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 14))
            } else if loading && loadedAccount != session.profile.userID {
                ProgressView().frame(maxWidth: .infinity)
            } else if failed {
                Button("Kunne ikke hente oppgjør · Prøv igjen") { Task { await load() } }
                    .font(.caption).foregroundStyle(ATHLTHPlanDesign.accentInk)
            } else if loadedAccount == session.profile.userID && !compact {
                Text("Ingen kommende klubboppgjør").font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            NavigationLink { ATHLTHClubMatchHubView(initialClubID: club.id) } label: {
                action(ATHLTHLocalization.choose(english: "All club matches", norwegian: "Alle klubboppgjør"), symbol: "flag.checkered")
            }.buttonStyle(.plain)
            if !compact {
                Divider()
                NavigationLink { ATHLTHClubPlayerStatisticsView(initialClubID: club.id) } label: {
                    action(ATHLTHLocalization.choose(english: "Player statistics", norwegian: "Spillerstatistikk"), symbol: "person.3.sequence.fill")
                }.buttonStyle(.plain)
                Divider()
                NavigationLink { ATHLTHClubSeasonOverview(initialClubID: club.id) } label: {
                    action(ATHLTHLocalization.choose(english: "Club statistics", norwegian: "Klubbstatistikk"), symbol: "chart.bar.xaxis")
                }.buttonStyle(.plain)
            }
        }.padding(15).athlthPlanCard(radius: 20)
        .task(id: session.profile.userID) {
            fixtures = []; loadedAccount = nil; failed = false
            await load()
        }
    }
    private func action(_ title: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).frame(width: 24).foregroundStyle(ATHLTHPlanDesign.accentInk)
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(ATHLTHPlanDesign.ink)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }.frame(minHeight: 44).contentShape(Rectangle())
    }
    @MainActor private func load() async {
        let account = session.profile.userID
        guard session.signedIn else { return }
        loading = true
        defer { if account == session.profile.userID { loading = false } }
        do {
            let data: [ATHLTHClubMatchProposal] = try await SupabaseEnvironment.client
                .from("arena_club_match_proposals").select(ATHLTHClubMatchProposal.selectionColumns)
                .or("challenger_club_id.eq.\(club.id.uuidString),opponent_club_id.eq.\(club.id.uuidString)")
                .gte("ends_at", value: ISO8601DateFormatter().string(from: Date()))
                .in("status", values: ["accepted", "pending"])
                .order("starts_at", ascending: true).limit(32).execute().value
            guard !Task.isCancelled, account == session.profile.userID else { return }
            fixtures = data; loadedAccount = account; failed = false
            await groups.syncClubMatchReminders(club.id, fixtures: data)
        } catch {
            guard !Task.isCancelled, account == session.profile.userID else { return }
            fixtures = []; loadedAccount = nil; failed = true
        }
    }
}


enum ClubAgreementRules {
    static func season(_ date: Date) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Oslo") ?? .gmt
        return calendar.component(.year, from: date)
    }

    static func policy(_ selected: String, metric: String, aggregation: String) -> String {
        selected == "normal" && metric == "time" && aggregation == "total" ? "handicap" : selected
    }
}

// Realtime only invalidates a view. Never consume a player's score from a broadcast.
struct ClubSignalObserver: ViewModifier {
    let scope: UUID
    let owner: UUID?
    @Binding var revision: UUID
    @Environment(\.scenePhase) private var phase
    @State private var pending: UUID?

    func body(content: Content) -> some View {
        content
            .task(id: "\(scope)|\(owner?.uuidString ?? "")|\(phase)") {
                guard phase == .active, let owner else { return }
                let client = SupabaseEnvironment.client
                while !Task.isCancelled, client.auth.currentUser?.id == owner {
                    if ATHLTHNetworkAvailability.permitsNetworkAttempt {
                        let channel = client.channel("club-refresh-\(scope)-\(UUID())")
                        let changes = channel.postgresChange(AnyAction.self, schema: "public",
                            table: "arena_club_signals", filter: "scope_id=eq.\(scope.uuidString.lowercased())")
                        do {
                            try await channel.subscribeWithError()
                            if !Task.isCancelled {
                                for await _ in changes {
                                    guard !Task.isCancelled, client.auth.currentUser?.id == owner else { break }
                                    pending = UUID()
                                }
                            }
                        } catch { /* The view keeps its fallback timer. */ }
                        await channel.unsubscribe()
                    }
                    do { try await Task.sleep(for: .seconds(30)) } catch { return }
                }
            }
            .task(id: pending) {
                guard let pending, phase == .active else { return }
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                guard !Task.isCancelled, phase == .active else { return }
                revision = pending
            }
    }
}

private struct ClubRoundRequest: Decodable, Equatable {
    let id: UUID
    let side: UUID
    let action: String
    let label: String?
    let registration: Double?
    let lineup: Double?
    let starts: Double?
    let ends: Double?
    let mine: Bool
}

private struct ClubChangeParameters: Encodable {
    let p_match: UUID
    let p_club: UUID
    let p_action: String
    let p_details: [String: String]
}

private struct ClubRoundEditor: View {
    let round: ATHLTHClubMatchProposal
    let request: ClubRoundRequest?
    let refresh: @MainActor () async -> Void
    @EnvironmentObject private var groups: CommunityGroupStore
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var action = "postpone"
    @State private var registration = Date().addingTimeInterval(86400)
    @State private var lineup = Date().addingTimeInterval(129600)
    @State private var start = Date().addingTimeInterval(172800)
    @State private var exercise: UUID?
    @State private var template: UUID?
    @State private var busy = false
    @State private var failure: String?
    private var clubs: [CommunityGroupRecord] {
        groups.groups.filter { ($0.id == round.challengerClubID || $0.id == round.opponentClubID) && groups.canManage($0) }
    }
    private var cardio: Bool { round.arenaTemplateID != nil }
    private var valid: Bool {
        if action == "omit" { return true }
        guard Date() < registration, registration < lineup, lineup < start else { return false }
        if action == "postpone" { return true }
        return cardio ? template != nil && template != round.arenaTemplateID :
            exercise != nil && exercise != round.exerciseID
    }
    var body: some View {
        NavigationStack {
            Form {
                Section(round.title) {
                    Text(ATHLTHClubScoringRule.label(round.aggregation, metric: round.metric))
                    if let request {
                        Text(request.action == "omit" ? ATHLTHLocalization.choose(english: "Scratch round", norwegian: "Stryk runden") : request.action == "replace" ? ATHLTHLocalization.choose(english: "Replace exercise", norwegian: "Erstatt øvelsen") : ATHLTHLocalization.choose(english: "Postpone round", norwegian: "Utsett runden"))
                            .font(.headline)
                        if let label = request.label { Text(label) }
                        if let value = request.registration { dateLine(ATHLTHLocalization.choose(english: "Sign-up deadline", norwegian: "Påmeldingsfrist"), value) }
                        if let value = request.lineup { dateLine(ATHLTHLocalization.choose(english: "Team deadline", norwegian: "Lagfrist"), value) }
                        if let value = request.starts { dateLine("Start", value) }
                        if let value = request.ends { dateLine(ATHLTHLocalization.choose(english: "End", norwegian: "Slutt"), value) }
                    } else {
                        Picker("Endring", selection: $action) {
                            Text("Utsett runden").tag("postpone")
                            Text("Erstatt øvelsen").tag("replace")
                            Text("Stryk runden").tag("omit")
                        }
                        if action == "replace" {
                            ATHLTHClubMeasurementSelection(metric: round.metric, exercise: $exercise,
                                template: $template, weightReps: .constant(round.weightReps ?? 1),
                                weightBasis: .constant(round.weightBasis ?? "totalKilograms"))
                        }
                        if action != "omit" {
                            DatePicker("Påmeldingsfrist", selection: $registration, in: Date()...)
                            DatePicker("Lagfrist", selection: $lineup, in: registration...)
                            DatePicker("Start", selection: $start, in: lineup...)
                            dateLine(ATHLTHLocalization.choose(english: "End", norwegian: "Slutt"), start.addingTimeInterval(round.endsAt.timeIntervalSince(round.startsAt)).timeIntervalSince1970)
                        }
                    }
                    Text((request?.action ?? action) == "omit"
                        ? ATHLTHLocalization.choose(english: "The round is removed from the result once both clubs have approved. At least one round must be completed to declare a winner.", norwegian: "Runden tas ut av resultatet når begge klubber har godkjent. Minst én runde må være fullført for å kåre en vinner.")
                        : ATHLTHLocalization.choose(english: "New sign-up and team selection are required. The measurement method and duration are kept. If team sizes differ, total time is adjusted automatically.", norwegian: "Ny påmelding og nytt laguttak kreves. Målemetode og varighet beholdes. Ved ulik lagstørrelse justeres samlet tid automatisk."))
                        .font(.footnote)
                }
                ForEach(clubs) { club in
                    Section(club.name) {
                        if let request {
                            if request.side == club.id {
                                Button("Trekk forslaget", role: .destructive) { submit("withdraw", club.id) }
                            } else if !request.mine {
                                Button("Godkjenn endringen") { submit("approve", club.id) }
                                Button("Avslå", role: .destructive) { submit("reject", club.id) }
                            } else { Text("En annen administrator må godkjenne.") }
                        } else {
                            Button("Send forslag til motparten") { submit(action, club.id) }.disabled(!valid)
                        }
                    }
                }
                if let failure { Text(failure).foregroundStyle(.red) }
                if busy { ProgressView() }
            }
            .disabled(busy)
            .interactiveDismissDisabled(busy)
            .navigationTitle(ATHLTHLocalization.choose(english: "Change called-off round", norwegian: "Endre avlyst runde"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Lukk") { dismiss() }.disabled(busy) }
        }
        .onChange(of: session.profile.userID) { _, _ in dismiss() }
    }
    private func dateLine(_ label: String, _ seconds: Double) -> some View {
        LabeledContent(label, value: Date(timeIntervalSince1970: seconds).formatted(date: .abbreviated, time: .shortened))
    }
    private func submit(_ decision: String, _ club: UUID) {
        guard !busy, session.signedIn else { return }
        let owner = session.profile.userID
        var details: [String: String] = [:]
        if let request { details["request"] = request.id.uuidString }
        else if decision != "omit" {
            let formatter = ISO8601DateFormatter()
            details["registration"] = formatter.string(from: registration)
            details["lineup"] = formatter.string(from: lineup)
            details["start"] = formatter.string(from: start)
            details["target"] = (cardio ? template : exercise)?.uuidString
        }
        let params = ClubChangeParameters(p_match: round.id, p_club: club, p_action: decision, p_details: details)
        busy = true
        Task { @MainActor in
            defer { busy = false }
            guard session.profile.userID == owner, SupabaseEnvironment.client.auth.currentUser?.id == owner else { return }
            do {
                try await SupabaseEnvironment.client.rpc("arena_club_round_change", params: params).execute()
                guard session.profile.userID == owner else { return }
                await refresh()
                dismiss()
            } catch {
                failure = ATHLTHLocalization.choose(english: "Could not change the round. Check deadlines and overlaps, or reopen the proposal.", norwegian: "Kunne ikke endre runden. Kontroller frister og overlapp, eller åpne forslaget på nytt.")
            }
        }
    }
}
