import SwiftUI

enum TrainTogetherHubTab: Hashable {
    case join
    case invite
}

struct TrainTogetherCreateRequest: Identifiable {
    let id = UUID()
    let mode: SocialWorkoutParticipationMode
    var invitee: TrainTogetherInvitee? = nil
}

/// The social front page: join someone's workout, or invite someone who is
/// ready. Friends, club members and public athletes share the same lists.
struct TrainTogetherMarketplaceView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore

    /// Lets Community's shared create hub open the workout planner directly.
    let initialCreationMode: SocialWorkoutParticipationMode?
    let lobbyMode: Bool
    let onClose: (() -> Void)?

    @StateObject private var marketplace = TrainTogetherMarketplaceStore()
    @StateObject private var hub = TrainTogetherSocialHubStore()

    @State private var tab: TrainTogetherHubTab = .join
    @State private var audience: TrainTogetherAudienceFilter
    @State private var kindFilter: ATHLTHPlannedWorkoutType?
    @State private var modeFilter: SocialWorkoutParticipationMode?
    @State private var searchText = ""
    @State private var showingMap = false
    @State private var showingReady = false
    @State private var showingMine = false
    @State private var createRequest: TrainTogetherCreateRequest?
    @State private var joinRequestPost: TrainTogetherPost?
    @State private var didOpenInitialCreation = false

    init(initialCreationMode: SocialWorkoutParticipationMode? = nil, openFriendsOnly: Bool = false,
         lobbyMode: Bool = false, onClose: (() -> Void)? = nil) {
        self.initialCreationMode = initialCreationMode
        self.lobbyMode = lobbyMode
        self.onClose = onClose
        _audience = State(initialValue: openFriendsOnly ? .friends : .all)
    }

    var body: some View {
        let friendIDs = Set(social.mutualFollows.map(\.userID))
        let items = feedItems(friendIDs: friendIDs)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                Text(ATHLTHLocalization.choose(english: "Train Together", norwegian: "Tren sammen"))
                    .font(.system(.largeTitle, design: .serif, weight: .bold))
                    .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
                    .accessibilityAddTraits(.isHeader)

                TrainTogetherReadyStrip(status: hub.myReady) { showingReady = true }

                TrainTogetherDoorTabs(
                    tab: $tab,
                    openCount: items.filter { $0.post.spotsLeft > 0 }.count,
                    readyPeople: hub.readyAthletes.map(\.card)
                )
                .accessibilityIdentifier("athlth-train-together-lobby-tabs")

                if pendingInvitationCount > 0 {
                    TrainTogetherInvitationBanner(count: pendingInvitationCount) { showingMine = true }
                }

                TrainTogetherFilterBar(
                    audience: $audience,
                    kind: $kindFilter,
                    mode: $modeFilter,
                    showingMap: $showingMap,
                    showsWorkoutFilters: tab == .join
                )

                switch tab {
                case .join:
                    TrainTogetherJoinFeed(
                        items: items,
                        showsMap: showingMap,
                        onJoin: join,
                        onRespond: { showingMine = true },
                        onCreate: { startCreating() },
                        onRetry: { Task { await refresh() } }
                    )
                case .invite:
                    TrainTogetherReadyList(
                        audience: audience,
                        searchText: searchText,
                        onBecomeReady: { showingReady = true },
                        onCreate: { startCreating(invitee: $0) }
                    )
                }
            }
            .padding(16)
            .padding(.bottom, 34)
        }
        .environmentObject(marketplace)
        .environmentObject(hub)
        .background(ATHLTHTrainTogetherDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(english: "Train Together", norwegian: "Tren sammen"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
            }
            if let onClose {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk"),
                           systemImage: "xmark", action: onClose)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingMine = true
                } label: {
                    TrainTogetherMinePill(badge: mineBadge)
                }
            }
        }
        .searchable(
            text: $searchText,
            prompt: ATHLTHLocalization.choose(english: "Area, workout or athlete",
                                              norwegian: "Område, økt eller utøver")
        )
        .navigationDestination(isPresented: $showingMine) {
            TrainTogetherMineView(onCreate: { startCreating() })
                .environmentObject(marketplace)
                .environmentObject(hub)
        }
        .sheet(isPresented: $showingReady.keepingPresentedWhenInactive(scenePhase)) {
            TrainTogetherReadySheet()
                .environmentObject(hub)
        }
        .sheet(item: $joinRequestPost.keepingPresentedItemWhenInactive(scenePhase)) { post in
            TrainTogetherJoinRequestSheet(post: post)
                .environmentObject(marketplace)
        }
        .sheet(item: $createRequest.keepingPresentedItemWhenInactive(scenePhase)) { request in
            NavigationStack {
                TrainTogetherPostCreateView(
                    initialParticipationMode: request.mode,
                    invitee: request.invitee,
                    onPublished: { searchText = "" }
                )
                .environmentObject(marketplace)
            }
        }
        .task(id: session.profile.userID) {
            if let initialCreationMode, !didOpenInitialCreation {
                didOpenInitialCreation = true
                createRequest = TrainTogetherCreateRequest(mode: initialCreationMode)
            }
            await refresh()
        }
        .refreshable { await refresh() }
        .alert(
            ATHLTHLocalization.choose(english: "Train Together", norwegian: "Tren sammen"),
            isPresented: Binding(
                get: { marketplace.errorMessage != nil || hub.errorMessage != nil },
                set: { visible in
                    if !visible {
                        marketplace.errorMessage = nil
                        hub.errorMessage = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(marketplace.errorMessage ?? hub.errorMessage ?? "")
        }
    }

    // MARK: - Data

    private var pendingInvitationCount: Int {
        let me = session.profile.userID
        let posted = hub.pendingInvites(for: me).count
        let direct = social.workoutInvites.filter { $0.participant.state == .invited }.count
        return posted + direct
    }

    private var mineBadge: Int {
        let me = session.profile.userID
        let ownPostIDs = Set(marketplace.posts.filter { $0.creatorID == me && $0.isUpcomingAndListed }.map(\.id))
        let waiting = marketplace.requests.filter { $0.state == .pending && ownPostIDs.contains($0.postID) }.count
        return waiting + pendingInvitationCount
    }

    private func feedItems(friendIDs: Set<UUID>) -> [TrainTogetherFeedItem] {
        let me = session.profile.userID
        let now = Date()
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        var mine: [UUID: TrainTogetherRequestState] = [:]
        for request in marketplace.requests where request.requesterID == me && mine[request.postID] == nil {
            mine[request.postID] = request.state
        }
        let invited = Set(hub.pendingInvites(for: me).map(\.postID))

        return marketplace.posts.compactMap { post -> TrainTogetherFeedItem? in
            guard post.creatorID != me,
                  post.status == .open || post.status == .full,
                  post.scheduledStart > now,
                  !social.isMuted(post.creatorID) else { return nil }
            if let kindFilter, post.activityType != kindFilter { return nil }
            if let modeFilter, post.resolvedParticipationMode != modeFilter { return nil }
            if !query.isEmpty,
               !post.title.localizedCaseInsensitiveContains(query),
               !post.broadArea.localizedCaseInsensitiveContains(query),
               !post.creatorDisplayName.localizedCaseInsensitiveContains(query) {
                return nil
            }
            let roster = hub.rosters[post.id]
            let relation = roster.map { TrainTogetherRelation(serverValue: $0.hostRelation) }
                ?? (friendIDs.contains(post.creatorID) ? .friend : .everyone)
            guard audience.includes(relation) else { return nil }
            return TrainTogetherFeedItem(
                post: post,
                relation: relation,
                roster: roster,
                requestState: mine[post.id],
                isInvited: invited.contains(post.id)
            )
        }
        .sorted { $0.post.scheduledStart < $1.post.scheduledStart }
    }

    private func refresh() async {
        async let market: Void = marketplace.refresh()
        async let socialRefresh: Void = social.refresh()
        async let hubRefresh: Void = hub.refresh()
        _ = await (market, socialRefresh, hubRefresh)
        await hub.loadRosters(for: marketplace.posts.map(\.id))
    }

    private func startCreating(invitee: TrainTogetherInvitee? = nil) {
        createRequest = TrainTogetherCreateRequest(
            mode: modeFilter == .remote ? .remote : .physical,
            invitee: invitee
        )
    }

    private func join(_ post: TrainTogetherPost) {
        guard post.resolvedJoinPolicy == .open else {
            joinRequestPost = post
            return
        }
        Task {
            guard await marketplace.joinOpen(postID: post.id) else { return }
            await social.refresh()
            await hub.loadRosters(for: [post.id])
        }
    }
}

struct TrainTogetherMinePill: View {
    let badge: Int

    var body: some View {
        HStack(spacing: 6) {
            Text(ATHLTHLocalization.choose(english: "Mine", norwegian: "Mine"))
                .font(.subheadline.weight(.semibold))
            if badge > 0 {
                Text(badge, format: .number)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(ATHLTHTrainTogetherDesign.accent, in: Capsule())
            }
        }
        .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
    }
}

struct TrainTogetherReadyStrip: View {
    let status: TrainTogetherReadyStatus?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: status == nil ? "circle" : "circle.fill")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(status == nil ? ATHLTHTrainTogetherDesign.accent : TrainTogetherRelation.friend.ink)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(ATHLTHTrainTogetherDesign.ink)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 50)
            .athlthTrainTogetherCard(radius: 18, subtle: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-train-together-ready")
    }

    private var title: String {
        guard let status else {
            return ATHLTHLocalization.choose(english: "Want to be invited? Say you're ready",
                                             norwegian: "Vil du bli invitert? Meld deg klar")
        }
        let until = Calendar.current.isDateInToday(status.endsAt)
            ? status.endsAt.formatted(date: .omitted, time: .shortened)
            : status.endsAt.formatted(.dateTime.weekday(.wide))
        return ATHLTHLocalization.format(english: "You're ready until %@ · Change",
                                         norwegian: "Du er klar til %@ · Endre", until)
    }
}

/// Two photo doors instead of a segmented control.
struct TrainTogetherDoorTabs: View {
    @Binding var tab: TrainTogetherHubTab
    let openCount: Int
    let readyPeople: [SocialProfileCard]

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            door(
                .join,
                title: ATHLTHLocalization.choose(english: "Join", norwegian: "Bli med"),
                subtitle: openCount == 1
                    ? ATHLTHLocalization.choose(english: "1 workout has room", norwegian: "1 økt venter på folk")
                    : ATHLTHLocalization.format(english: "%d workouts have room",
                                                norwegian: "%d økter venter på folk", openCount),
                image: "ATHLTHTrackTeam"
            )
            door(
                .invite,
                title: ATHLTHLocalization.choose(english: "Invite", norwegian: "Inviter"),
                subtitle: readyPeople.count == 1
                    ? ATHLTHLocalization.choose(english: "1 is ready now", norwegian: "1 er klar nå")
                    : ATHLTHLocalization.format(english: "%d are ready now",
                                                norwegian: "%d er klare nå", readyPeople.count),
                image: "StrengthFeedGym"
            )
        }
    }

    private func door(_ value: TrainTogetherHubTab, title: String, subtitle: String, image: String) -> some View {
        let selected = tab == value
        return Button {
            withAnimation(.snappy) { tab = value }
        } label: {
            VStack(spacing: 7) {
                TrainTogetherDoorFace(
                    title: title,
                    subtitle: subtitle,
                    image: image,
                    selected: selected,
                    people: value == .invite ? Array(readyPeople.prefix(3)) : []
                )
                Capsule()
                    .fill(selected ? ATHLTHTrainTogetherDesign.accent : Color.clear)
                    .frame(width: 28, height: 4)
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: selected ? .infinity : 136)
        .accessibilityLabel("\(title). \(subtitle)")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

struct TrainTogetherDoorFace: View {
    let title: String
    let subtitle: String
    let image: String
    let selected: Bool
    let people: [SocialProfileCard]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !selected && !people.isEmpty {
                TrainTogetherAvatarStack(people: people, size: 30)
            }
            Spacer(minLength: 0)
            Text(title)
                .font(.system(selected ? .title : .title3, design: .serif, weight: .bold))
                .foregroundStyle(selected ? Color.white : ATHLTHTrainTogetherDesign.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(subtitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(selected ? Color.white.opacity(0.85) : ATHLTHTrainTogetherDesign.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 118, maxHeight: 132, alignment: .bottomLeading)
        .background {
            if selected {
                TrainTogetherPhotoBackdrop(image: image)
            } else {
                ATHLTHTrainTogetherDesign.surface
            }
        }
        .clipShape(.rect(cornerRadius: 24))
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(selected ? Color.clear : ATHLTHTrainTogetherDesign.outline, lineWidth: 1)
        }
        .contentShape(.rect(cornerRadius: 24))
    }
}

struct TrainTogetherPhotoBackdrop: View {
    let image: String

    var body: some View {
        Color(red: 0.08, green: 0.11, blue: 0.16)
            .overlay {
                Image(image)
                    .resizable()
                    .scaledToFill()
            }
            .clipped()
            .overlay {
                LinearGradient(
                    colors: [Color.black.opacity(0.72), Color.black.opacity(0.22)],
                    startPoint: .bottomLeading,
                    endPoint: .topTrailing
                )
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

struct TrainTogetherAvatarStack: View {
    let people: [SocialProfileCard]
    let size: CGFloat

    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(people, id: \.userID) { person in
                SocialAvatar(profile: person, size: size)
                    .overlay { Circle().strokeBorder(ATHLTHTrainTogetherDesign.surface, lineWidth: 2) }
            }
        }
        .accessibilityHidden(true)
    }
}

struct TrainTogetherInvitationBanner: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "envelope.badge.fill")
                    .accessibilityHidden(true)
                Text(count == 1
                     ? ATHLTHLocalization.choose(english: "You have 1 invitation", norwegian: "Du har 1 invitasjon")
                     : ATHLTHLocalization.format(english: "You have %d invitations",
                                                 norwegian: "Du har %d invitasjoner", count))
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                Text(ATHLTHLocalization.choose(english: "Reply", norwegian: "Svar"))
                    .font(.subheadline.weight(.bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(ATHLTHTrainTogetherDesign.accent, in: .rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }
}

struct TrainTogetherFilterBar: View {
    @Binding var audience: TrainTogetherAudienceFilter
    @Binding var kind: ATHLTHPlannedWorkoutType?
    @Binding var mode: SocialWorkoutParticipationMode?
    @Binding var showingMap: Bool
    let showsWorkoutFilters: Bool

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(TrainTogetherAudienceFilter.allCases) { item in
                    TrainTogetherChip(title: item.title, selected: audience == item) {
                        audience = item
                    }
                }
                if showsWorkoutFilters {
                    Menu {
                        Picker(ATHLTHLocalization.choose(english: "Activity", norwegian: "Aktivitet"), selection: $kind) {
                            Text(ATHLTHLocalization.choose(english: "All activities", norwegian: "Alle aktiviteter"))
                                .tag(ATHLTHPlannedWorkoutType?.none)
                            ForEach(ATHLTHPlannedWorkoutType.defaultOrder) { value in
                                Label(value.title, systemImage: value.symbol)
                                    .tag(ATHLTHPlannedWorkoutType?.some(value))
                            }
                        }
                        Picker(ATHLTHLocalization.choose(english: "Where", norwegian: "Oppmøte"), selection: $mode) {
                            Text(ATHLTHLocalization.choose(english: "Everywhere", norwegian: "Alle"))
                                .tag(SocialWorkoutParticipationMode?.none)
                            Text(ATHLTHLocalization.choose(english: "Meet in person", norwegian: "Møtes fysisk"))
                                .tag(SocialWorkoutParticipationMode?.some(.physical))
                            Text(ATHLTHLocalization.choose(english: "From a distance", norwegian: "På avstand"))
                                .tag(SocialWorkoutParticipationMode?.some(.remote))
                        }
                        Toggle(ATHLTHLocalization.choose(english: "Show on map", norwegian: "Vis på kart"),
                               isOn: $showingMap)
                    } label: {
                        Image(systemName: hasWorkoutFilter ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                            .font(.title2)
                            .foregroundStyle(ATHLTHTrainTogetherDesign.accent)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Filter workouts", norwegian: "Filtrer økter"))
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var hasWorkoutFilter: Bool {
        kind != nil || mode != nil || showingMap
    }
}

struct TrainTogetherChip: View {
    let title: String
    let selected: Bool
    /// The setup pages use navy for what is chosen.
    var navy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? Color.white : ATHLTHTrainTogetherDesign.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(selected ? (navy ? ATHLTHSetupStyle.midnight : ATHLTHTrainTogetherDesign.accent)
                                : ATHLTHTrainTogetherDesign.surface,
                            in: Capsule())
                .overlay {
                    Capsule().strokeBorder(selected ? Color.clear : ATHLTHTrainTogetherDesign.outline, lineWidth: 1)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

enum TrainTogetherSport {
    static func title(_ kind: WorkoutKind) -> String {
        switch kind {
        case .running: return ATHLTHLocalization.choose(english: "Run", norwegian: "Løp")
        case .walking: return ATHLTHLocalization.choose(english: "Walk", norwegian: "Gåtur")
        case .strength: return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        case .mobility, .recovery, .custom: return ATHLTHLocalization.choose(english: "Other", norwegian: "Annet")
        }
    }

    static func title(rawValue: String) -> String {
        title(WorkoutKind(rawValue: rawValue) ?? .custom)
    }
}
