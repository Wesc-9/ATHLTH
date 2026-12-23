import Foundation
import Supabase

/// Ties a lobby response to the authentication and cache lifetime that issued it.
struct SocialWorkoutLobbyRefreshScope: Equatable {
    let accountID: UUID
    let cacheGeneration: UUID
    // An in-memory equality marker only; never stored, sent again, or logged.
    private let authenticationToken: String

    init(accountID: UUID, cacheGeneration: UUID, authenticationToken: String) {
        self.accountID = accountID
        self.cacheGeneration = cacheGeneration
        self.authenticationToken = authenticationToken
    }

    func permits(_ current: Self?, isCancelled: Bool) -> Bool {
        !isCancelled && current == self
    }
}

/// Read ordering is scoped to one cache lifetime. Full-list reads overlap
/// all rooms, while single-room reads overlap only that room.
struct SocialWorkoutLobbyReadOrder {
    private var issued: UInt64 = 0
    private var latestFull: UInt64 = 0
    private var latestRoom: [UUID: UInt64] = [:]

    mutating func begin() -> UInt64 {
        issued += 1
        return issued
    }

    mutating func accept(_ ticket: UInt64, room: UUID? = nil) -> Bool {
        guard ticket > 0, ticket <= issued, ticket > latestFull else { return false }
        if let room {
            guard ticket > (latestRoom[room] ?? 0) else { return false }
            latestRoom[room] = ticket
        } else {
            // A broad snapshot started before an accepted individual read
            // could erase a freshly accepted invitation or recording state.
            guard ticket > (latestRoom.values.max() ?? 0) else { return false }
            latestFull = ticket
            latestRoom.removeAll(keepingCapacity: true)
        }
        return true
    }
}

@MainActor
final class SocialStore: ObservableObject {
    @Published private(set) var followerIDs: Set<UUID> = []
    @Published private(set) var followingIDs: Set<UUID> = []
    @Published private(set) var incomingRequests: [SocialFriendRequestDisplay] = []
    @Published private(set) var outgoingRequests: [SocialFriendRequestDisplay] = []
    @Published private(set) var discoverResults: [SocialProfileCard] = []
    @Published private(set) var challengeSearchResults: [ATHLTHChallenge] = []
    @Published private(set) var visibleProfiles: [SocialProfileCard] = []
    @Published private(set) var feed: [SocialFeedItem] = []
    @Published private(set) var homeFriendFeed: [SocialFeedItem] = []
    @Published private(set) var homeFriendFeedLoading = false
    @Published private(set) var homeFriendFeedHasMore = true
    @Published private(set) var homeFriendFeedFailed = false
    private var homeFriendFeedOwner: UUID?
    private var homeFriendFeedScope: Set<UUID> = []
    private var homeFriendFeedOffset = 0
    private var homeFriendFeedGeneration = UUID()
    private var homeFriendFeedRefreshedAt: Date?
    @Published private(set) var ownPublishedWorkouts: [SocialFeedItem] = []
    @Published private(set) var ownPublishedWorkoutsLoading = false
    @Published private(set) var ownPublishedWorkoutsError = false
    @Published private(set) var ownPublishedWorkoutsHasMore = false
    private var ownPublishedWorkoutsOwner: UUID?
    private var ownPublishedWorkoutsOffset = 0
    private var ownPublishedWorkoutsGeneration = UUID()
    @Published private(set) var blockedUsers: [SocialBlockedUser] = []
    @Published private(set) var marketplaceBlockedCreatorIDs: Set<UUID> = []
    private var marketplaceBlockAccountID: UUID?

    private func loadMarketplaceBlockCache(_ owner: UUID) {
        guard marketplaceBlockAccountID != owner else { return }
        marketplaceBlockAccountID = owner
        marketplaceBlockedCreatorIDs = AccountLocalStorage.read(Set<UUID>.self, name: "marketplaceBlockedCreators.v1", userID: owner) ?? []
    }
    private func persistMarketplaceBlockCache(_ owner: UUID) {
        guard marketplaceBlockAccountID == owner, service.currentUserID == owner else { return }
        AccountLocalStorage.write(marketplaceBlockedCreatorIDs, name: "marketplaceBlockedCreators.v1", userID: owner)
    }

    func isMarketplaceCreatorBlocked(_ id: UUID?) -> Bool {
        guard let id, marketplaceBlockAccountID == service.currentUserID else { return false }
        return marketplaceBlockedCreatorIDs.contains(id)
    }
    private var socialBlockedIDs: Set<UUID> {
        guard let owner = currentUserID, marketplaceBlockAccountID == owner else { return [] }
        return marketplaceBlockedCreatorIDs
    }

    @Published private(set) var mutedUserIDs: Set<UUID> = []
    @Published private(set) var inboxEvents: [SocialInboxEvent] = []
    private var workoutLobbyCacheGeneration = UUID()
    private var workoutLobbyReadOrder = SocialWorkoutLobbyReadOrder()
    @Published private(set) var workoutSessions: [SocialWorkoutSessionRecord] = []
    @Published private(set) var workoutParticipants: [SocialWorkoutParticipantRecord] = []
    @Published private(set) var workoutInvites: [SocialWorkoutInviteDisplay] = []
    @Published private(set) var activeWorkoutSession: SocialWorkoutSessionRecord?
    @Published private(set) var activeWorkoutParticipants: [SocialWorkoutParticipantRecord] = []
    @Published private(set) var coordinatedLobbySessionID: UUID?
    @Published private(set) var isCoordinatedLobbyMinimized = false
    struct PlannedLobbyReturn: Identifiable, Equatable {
        let id: UUID
        let ownerID: UUID
        let title: String
    }
    @Published private(set) var minimizedPlannedLobbies: [PlannedLobbyReturn] = []
    var minimizedPlannedLobby: PlannedLobbyReturn? { minimizedPlannedLobbies.first }
    @Published private(set) var presentedPlannedLobby: PlannedLobbyReturn?
    @Published private(set) var currentJoinedWorkoutSessionID: UUID?
    struct SharedRoomLaunch: Identifiable {
        let id = UUID()
        let workoutID: UUID
        let sessionID: UUID?
        let accountID: UUID
        let device: WorkoutCaptureDevice
    }
    @Published private(set) var pendingSharedRoomLaunch: SharedRoomLaunch?
    /// The creator must tap Start alone, even for remote workouts.
    /// This local intent is not the server-side participation mode.
    private var creatorIndependentStartRequestedID: UUID?
    private var participantIndependentStartRequestedIDs: Set<UUID> = []
    private var creatorCaptureDevices: [UUID: WorkoutCaptureDevice] = [:]
    private var watchLobbyRequestInFlight = false
    private var watchLobbyLaunchClaims: Set<UUID> = []
    @Published private(set) var privacy: SocialPrivacySettings?
    @Published private(set) var workoutMedia: [WorkoutMediaRecord] = []
    @Published private(set) var isRefreshing = false
    @Published private(set) var isHomeFeedRefreshing = false
    @Published private(set) var isHomeFriendsRefreshing = false
    @Published var errorMessage: String?

    // Session-local Quick Train choice. This is never persisted to the backend.
    // The one-shot handoff prevents planned workouts inheriting Quick Train friends.
    @Published var quickTrainFriendIDs: Set<UUID> = []
    private var preparedQuickTrainFriendIDs: Set<UUID>?
    // Session-only profiles discovered using "Andre" in Quick Train.
    // Keep their snapshots until the setup has handed off selected IDs.
    private var quickTrainDiscoveredPartners: [UUID: SocialProfileCard] = [:]
    private let quickTrainMessaging = SupabaseMessagingService()

    private let service: SupabaseSocialService
    private var lastHomeFeedRefreshAt: Date?
    private var lastHomeFeedAccountID: UUID?
    private var lastHomeContextRefreshAt: Date?
    private var lastHomeContextAccountID: UUID?
    private var lastHomeFriendsRefreshAt: Date?
    private var lastHomeFriendsAccountID: UUID?
    private var lastHomeSocialStatusRefreshAt: Date?
    private var lastHomeSocialStatusAccountID: UUID?
    private var isHomeSocialStatusRefreshing = false
    private var lastFullRefreshAt: Date?
    private var fullRefreshOwner: UUID?
    private var socialRevision = UUID()
    private var profileSearchID = UUID()
    private var challengeSearchID = UUID()
    private var pendingInviteResponses = Set<UUID>()

    // Invalidate reads started before an account or relationship change.
    private func prepareSocialAccount(_ owner: UUID) {
        if let previous = fullRefreshOwner, previous != owner { reset() }
        fullRefreshOwner = owner
        loadMarketplaceBlockCache(owner)
    }

    private func invalidateSocialReads() {
        socialRevision = UUID()
        isRefreshing = false
        isHomeFeedRefreshing = false
        isHomeFriendsRefreshing = false
        lastFullRefreshAt = nil
        lastHomeFriendsRefreshAt = nil
        lastHomeFeedRefreshAt = nil
        lastHomeContextRefreshAt = nil
        profileSearchID = UUID()
        challengeSearchID = UUID()
    }
    private var isChallengeRefreshInFlight = false
    private var queuedChallengeRefreshStore: ChallengeStore?
    private var lastWorkoutMediaRefreshAt: Date?
    private var lastWorkoutMediaUserID: UUID?
    private let activationDate: Date

    init() {
        self.service = SupabaseSocialService()

        let defaults = UserDefaults.standard
        let key = "athlth.social.activationDate"

        if let existing = defaults.object(forKey: key) as? Date {
            activationDate = existing
        } else {
            let now = Date()
            defaults.set(now, forKey: key)
            activationDate = now
        }
    }

    var currentUserID: UUID? {
        service.currentUserID
    }

    /// One visible feed tile per shared workout session, while keeping the
    /// underlying athlete posts available for individual stats and consent.
    /// This does not merge private journals or rewrite reactions in the DB.
    var collapsedWorkoutFeed: [SocialFeedItem] {
        let ordered = feed.sorted {
            $0.activity.createdAt > $1.activity.createdAt
        }
        // Home can recompute this property while scrolling. Index creators
        // once instead of searching the full feed for every shared session
        // (O(sessions + feed) rather than O(sessions * feed)).
        var creators: [UUID: UUID] = [:]
        creators.reserveCapacity(workoutSessions.count)
        for session in workoutSessions {
            creators[session.id] = session.creatorID
        }
        let creatorPosts = Set(ordered.compactMap { item -> UUID? in
            guard item.activity.kind == "workout",
                  let sessionID = item.activity.workoutSessionID,
                  item.activity.actorID == creators[sessionID] else {
                return nil
            }
            return sessionID
        })
        var seenSessions = Set<UUID>()
        return ordered.filter { item in
            guard item.activity.kind == "workout",
                  let sessionID = item.activity.workoutSessionID
            else { return true }
            if creatorPosts.contains(sessionID),
               item.activity.actorID != creators[sessionID] {
                return false
            }
            return seenSessions.insert(sessionID).inserted
        }
    }

    var pendingRequestCount: Int {
        incomingRequests.count + workoutInvites.count
    }

    /// An invitation alone is not a workout. Restore a live social link
    /// after relaunch only when this athlete actually started that session.
    var recordingWorkoutSessionID: UUID? {
        guard let currentUserID else { return nil }

        let recordingSessions = workoutSessions
            .filter { $0.status == .active }
            .filter { session in
                workoutParticipants.contains {
                    $0.sessionID == session.id &&
                    $0.userID == currentUserID &&
                    $0.workoutStartedAt != nil &&
                    $0.workoutFinishedAt == nil &&
                    $0.launchFailedAt == nil
                }
            }

        // The local join pointer may be set before a session starts.
        // Require confirmed recording evidence, even for that session.
        if let currentJoinedWorkoutSessionID,
           recordingSessions.contains(where: {
               $0.id == currentJoinedWorkoutSessionID
           }) {
            return currentJoinedWorkoutSessionID
        }
        return recordingSessions
            .sorted { $0.createdAt > $1.createdAt }
            .first?.id
    }

    var followerCount: Int { followerIDs.count }
    var followingCount: Int { followingIDs.count }

    var followers: [SocialProfileCard] {
        visibleProfiles
            .filter { followerIDs.contains($0.userID) }
            .sorted {
                $0.resolvedName.localizedCaseInsensitiveCompare($1.resolvedName) == .orderedAscending
            }
    }

    var following: [SocialProfileCard] {
        visibleProfiles
            .filter { followingIDs.contains($0.userID) }
            .sorted {
                $0.resolvedName.localizedCaseInsensitiveCompare($1.resolvedName) == .orderedAscending
            }
    }

    func isFollowing(_ userID: UUID) -> Bool {
        followingIDs.contains(userID)
    }

    func isFollowedBy(_ userID: UUID) -> Bool {
        followerIDs.contains(userID)
    }

    func isMutualFollow(_ userID: UUID) -> Bool {
        followingIDs.contains(userID) &&
            followerIDs.contains(userID) &&
            !socialBlockedIDs.contains(userID)
    }

    func isMuted(_ userID: UUID) -> Bool {
        mutedUserIDs.contains(userID)
    }

    func profile(for userID: UUID) -> SocialProfileCard? {
        guard !socialBlockedIDs.contains(userID) else { return nil }
        return visibleProfiles.first { $0.userID == userID }
    }

    var mutualFollows: [SocialProfileCard] {
        visibleProfiles
            .filter { isMutualFollow($0.userID) }
            .sorted {
                $0.resolvedName.localizedCaseInsensitiveCompare(
                    $1.resolvedName
                ) == .orderedAscending
            }
    }

    /// People who can be invited into a shared workout.
    /// Workout invitation RLS requires a mutual follow relationship.
    var trainingPartners: [SocialProfileCard] {
        mutualFollows
    }

    /// Return selected mutual friends and explicitly chosen search results.
    /// Do not silently discard non-mutual athletes during a Quick Train launch.
    func resolvedQuickTrainPartners(_ ids: Set<UUID>) -> [SocialProfileCard] {
        ids.subtracting(socialBlockedIDs).compactMap { id in
            trainingPartners.first { $0.userID == id }
                ?? quickTrainDiscoveredPartners[id]
        }.sorted {
            $0.resolvedName.localizedCaseInsensitiveCompare(
                $1.resolvedName
            ) == .orderedAscending
        }
    }

    func rememberQuickTrainPartner(_ profile: SocialProfileCard) {
        guard profile.userID != currentUserID,
              !socialBlockedIDs.contains(profile.userID)
        else { return }
        quickTrainDiscoveredPartners[profile.userID] = profile
    }

    func searchQuickTrainPartners(_ query: String) async -> [SocialProfileCard] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 2, let owner = currentUserID else { return [] }
        prepareSocialAccount(owner)
        guard let scope = workoutLobbyRefreshScope else { return [] }
        let revision = socialRevision
        do {
            let results = try await service.searchProfiles(term)
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled),
                  revision == socialRevision else { return [] }
            let blocked = socialBlockedIDs
            return results.filter {
                $0.userID != currentUserID && !blocked.contains($0.userID)
            }
        } catch {
            return []
        }
    }

    /// Prepare the chosen mutual friends for exactly one Quick Train launch.
    func prepareQuickTrainFriendsForLaunch() {
        let eligible = Set(trainingPartners.map(\.userID))
        preparedQuickTrainFriendIDs = Set(
            quickTrainFriendIDs.intersection(eligible).prefix(5)
        )
    }

    /// The start sheet consumes this once; other workout entry points get nil.
    func takePreparedQuickTrainFriends() -> Set<UUID>? {
        defer { preparedQuickTrainFriendIDs = nil }
        return preparedQuickTrainFriendIDs
    }

    func discardPreparedQuickTrainFriends() {
        preparedQuickTrainFriendIDs = nil
    }

    func acceptedTrainingPartnerNames(for workoutID: UUID) -> [String] {
        guard let session = workoutSessions.first(where: {
            $0.creatorID == currentUserID &&
            $0.sourceWorkoutID == workoutID
        }) else {
            return []
        }

        return workoutParticipants
            .filter {
                $0.sessionID == session.id &&
                $0.userID != currentUserID &&
                $0.state == .accepted
            }
            .map(\.displayNameSnapshot)
    }

    func refresh(
        challengeStore: ChallengeStore? = nil,
        notificationStore: ATHLTHNotificationStore? = nil,
        deliverSystemAlertsForImportedInbox: Bool = true
    ) async {
        guard let currentUserID = service.currentUserID else {
            reset()
            return
        }

        prepareSocialAccount(currentUserID)
        let revision = socialRevision
        guard !isRefreshing else { return }

        isRefreshing = true
        errorMessage = nil
        defer { if revision == socialRevision { isRefreshing = false } }

        do {
            async let cardsTask = service.loadVisibleProfileCards()
            async let followersTask = service.loadFollowers(for: currentUserID)
            async let followingTask = service.loadFollowing(for: currentUserID)
            async let requestsTask = service.loadFriendRequests()
            async let privacyTask = service.loadPrivacySettings()
            async let feedTask = service.loadFeed()
            async let blockedTask = service.loadBlockedUsers()
            async let mutedTask = service.loadMutedUserIDs()
            async let inboxTask = service.loadInboxEvents()
            async let remoteChallengesTask = service.loadRemoteChallenges()
            let lobbyScope = workoutLobbyRefreshScope
            let lobbyTicket = workoutLobbyReadOrder.begin()
            async let workoutSessionsTask = service.loadWorkoutSessions()
            async let workoutParticipantsTask = service.loadWorkoutParticipants()

            let cards = try await cardsTask
            let followerRows = try await followersTask
            let followingRows = try await followingTask
            let requests = try await requestsTask
            let privacy = try await privacyTask
            let feed = try await feedTask
            let blockSnapshot = try await blockedTask
            let blocked = blockSnapshot.users
            let muted = try await mutedTask
            let inbox = try await inboxTask
            let remoteChallenges = try await remoteChallengesTask
            let workoutSessions = try await workoutSessionsTask
            let workoutParticipants = try await workoutParticipantsTask
            guard revision == socialRevision, !Task.isCancelled, service.currentUserID == currentUserID else { return }

            let blockedIDs = blockSnapshot.ids
            let visibleCards = cards.filter {
                !blockedIDs.contains($0.userID)
            }

            let refreshedFollowerIDs =
                Set(
                    followerRows.map(\.followerID)
                )
                .subtracting(blockedIDs)
            let refreshedFollowingIDs =
                Set(
                    followingRows.map(\.followingID)
                )
                .subtracting(blockedIDs)
            if visibleProfiles != visibleCards {
                visibleProfiles = visibleCards
            }
            if followerIDs != refreshedFollowerIDs {
                followerIDs = refreshedFollowerIDs
            }
            if followingIDs != refreshedFollowingIDs {
                followingIDs = refreshedFollowingIDs
            }

            applyRelationships(
                cards: visibleCards,
                requests: requests
            )

            if self.privacy != privacy {
                self.privacy = privacy
            }
            if blockedUsers != blocked {
                blockedUsers = blocked
            }
            let creatorIDs = blockedIDs
            if marketplaceBlockAccountID == currentUserID, service.currentUserID == currentUserID {
                if marketplaceBlockedCreatorIDs != creatorIDs { marketplaceBlockedCreatorIDs = creatorIDs }
                persistMarketplaceBlockCache(currentUserID)
            }
            if mutedUserIDs != muted {
                mutedUserIDs = muted
            }
            pruneHomeFeed()
            let refreshedFeed = scopedFeed(feed)
            if self.feed != refreshedFeed { self.feed = refreshedFeed }
            if inboxEvents != inbox {
                inboxEvents = inbox
            }
            syncApplicationIconBadge()
            if lobbyScope?.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) == true,
               workoutLobbyReadOrder.accept(lobbyTicket) {
                applyWorkoutSessions(
                    sessions: workoutSessions,
                    participants: workoutParticipants,
                    cards: visibleCards
                )
            }

            if let challengeStore {
                challengeStore
                    .replaceWithRemoteChallenges(
                        remoteChallenges, owner: currentUserID
                    )
            }

            if let notificationStore {
                importInboxEvents(
                    into: notificationStore,
                    deliverSystemAlerts: deliverSystemAlertsForImportedInbox
                )
            }

            lastFullRefreshAt = Date()
            errorMessage = nil
        } catch is CancellationError {
            // SwiftUI may cancel Community refresh work when the view
            // is replaced or pull-to-refresh supersedes an existing task.
            return
        } catch {
            guard !Task.isCancelled, revision == socialRevision, service.currentUserID == currentUserID else { return }
            errorMessage = error.localizedDescription
        }
    }

    func refreshChallenges(
        challengeStore: ChallengeStore
    ) async {
        guard let requestedUserID = service.currentUserID else {
            return
        }
        if isChallengeRefreshInFlight {
            // Preserve the most recent refresh request after an update:
            // a join/accept arriving during an earlier SELECT must not be
            // missed, but 10 simultaneous screens must not issue 10 queries.
            queuedChallengeRefreshStore = challengeStore
            return
        }

        isChallengeRefreshInFlight = true
        defer {
            isChallengeRefreshInFlight = false
            if let queued = queuedChallengeRefreshStore {
                queuedChallengeRefreshStore = nil
                Task { @MainActor [weak self] in
                    await self?.refreshChallenges(challengeStore: queued)
                }
            }
        }

        do {
            let remoteChallenges =
                try await service
                    .loadRemoteChallenges()
            guard !Task.isCancelled,
                  service.currentUserID == requestedUserID else { return }
            challengeStore
                .replaceWithRemoteChallenges(remoteChallenges, owner: requestedUserID)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled,
                  service.currentUserID == requestedUserID else { return }
            errorMessage = error.localizedDescription
        }
    }

    func refreshIfStale(
        maxAge: TimeInterval = 120,
        challengeStore: ChallengeStore? = nil,
        notificationStore: ATHLTHNotificationStore? = nil,
        deliverSystemAlertsForImportedInbox: Bool = true
    ) async {
        // An empty friends list is a valid result, not a cache miss.
        if let lastFullRefreshAt, let fullRefreshOwner, fullRefreshOwner == service.currentUserID,
           Date().timeIntervalSince(lastFullRefreshAt) < maxAge,
           privacy != nil {
            return
        }

        await refresh(
            challengeStore: challengeStore,
            notificationStore: notificationStore,
            deliverSystemAlertsForImportedInbox:
                deliverSystemAlertsForImportedInbox
        )
    }

    /// Home needs invitations and active challenges without loading the entire
    /// Community hub. Keep these three backend requests separate from the
    /// activity feed, and throttle quick tab switches.
    func refreshHomeSocialStatus(
        challengeStore: ChallengeStore,
        force: Bool = false
    ) async {
        guard let userID = service.currentUserID else { return }
        prepareSocialAccount(userID)
        if !force,
           lastHomeSocialStatusAccountID == userID,
           let lastHomeSocialStatusRefreshAt,
           Date().timeIntervalSince(lastHomeSocialStatusRefreshAt) < 120 {
            return
        }
        guard !isHomeSocialStatusRefreshing else { return }
        isHomeSocialStatusRefreshing = true
        defer { isHomeSocialStatusRefreshing = false }

        do {
            let lobbyScope = workoutLobbyRefreshScope
            let lobbyTicket = workoutLobbyReadOrder.begin()
            async let challengesTask = service.loadRemoteChallenges()
            async let sessionsTask = service.loadWorkoutSessions()
            async let participantsTask = service.loadWorkoutParticipants()

            let remoteChallenges = try await challengesTask
            let sessions = try await sessionsTask
            let participants = try await participantsTask

            // Do not publish another account's response after a sign-out.
            guard !Task.isCancelled, service.currentUserID == userID else {
                return
            }
            challengeStore.replaceWithRemoteChallenges(remoteChallenges, owner: userID)
            if lobbyScope?.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) == true,
               workoutLobbyReadOrder.accept(lobbyTicket) {
                applyWorkoutSessions(
                    sessions: sessions,
                    participants: participants,
                    cards: visibleProfiles
                )
            }
            lastHomeSocialStatusAccountID = userID
            lastHomeSocialStatusRefreshAt = Date()
        } catch is CancellationError {
            return
        } catch {
            // Retain cached social status on temporary network failures.
            // The next Home refresh may retry without disturbing the feed.
        }
    }

    /// Launch/Home bootstrap that loads only the relationship state needed
    /// to scope the feed, privacy, inbox and the small Activity Center page.
    /// Community performs the heavier relationship/session refresh on demand.
    func refreshHomeContext(
        notificationStore: ATHLTHNotificationStore? = nil,
        deliverSystemAlertsForImportedInbox: Bool = true,
        force: Bool = false
    ) async {
        guard let currentUserID = service.currentUserID else {
            reset()
            return
        }

        prepareSocialAccount(currentUserID)
        if !force,
           lastHomeContextAccountID == currentUserID,
           let lastHomeContextRefreshAt,
           Date().timeIntervalSince(lastHomeContextRefreshAt) < 120,
           privacy != nil {
            return
        }

        guard !isHomeFeedRefreshing else { return }

        let revision = socialRevision
        isHomeFeedRefreshing = true
        defer { if socialRevision == revision { isHomeFeedRefreshing = false } }

        do {
            async let followingTask = service.loadFollowing(
                for: currentUserID
            )
            async let followersTask = service.loadFollowers(
                for: currentUserID
            )
            async let privacyTask = service.loadPrivacySettings()
            async let feedTask = service.loadFeed(limit: 18)
            async let inboxTask = service.loadInboxEvents()

            let followingRows = try await followingTask
            let followersRows = try await followersTask
            let loadedPrivacy = try await privacyTask
            let loadedFeed = try await feedTask
            let loadedInbox = try await inboxTask
            guard !Task.isCancelled, revision == socialRevision, service.currentUserID == currentUserID else { return }

            let refreshedFollowingIDs =
                Set(
                    followingRows.map(
                        \.followingID
                    )
                )
            let refreshedFollowerIDs = Set(followersRows.map(\.followerID))
            if followingIDs != refreshedFollowingIDs {
                followingIDs = refreshedFollowingIDs
            }
            if followerIDs != refreshedFollowerIDs {
                followerIDs = refreshedFollowerIDs
            }
            pruneHomeFeed()
            if privacy != loadedPrivacy {
                privacy = loadedPrivacy
            }
            let refreshedFeed = scopedFeed(loadedFeed)
            if feed != refreshedFeed { feed = refreshedFeed }
            if inboxEvents != loadedInbox {
                inboxEvents = loadedInbox
            }
            syncApplicationIconBadge()
            let refreshedAt = Date()
            lastHomeFeedRefreshAt = refreshedAt
            lastHomeFeedAccountID = currentUserID
            lastHomeContextRefreshAt = refreshedAt
            lastHomeContextAccountID = currentUserID

            if let notificationStore {
                importInboxEvents(
                    into: notificationStore,
                    deliverSystemAlerts:
                        deliverSystemAlertsForImportedInbox
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            // Keep the last cached Home content. A full Community refresh can
            // surface a detailed error if the backend remains unavailable.
        }
    }

    /// Refresh mutual follows independently of the activity feed. The feed
    /// intentionally does not load followers or profile cards, so relying on
    /// it made Home's friend strip vanish until Community was opened.
    /// Keep the last successful snapshot on temporary network failure.
    func refreshHomeFriends(force: Bool = false) async {
        guard let userID = service.currentUserID else {
            reset()
            return
        }
        prepareSocialAccount(userID)
        if !force,
           lastHomeFriendsAccountID == userID,
           let lastHomeFriendsRefreshAt,
           Date().timeIntervalSince(lastHomeFriendsRefreshAt) < 120 {
            return
        }
        // The full refresh owns these same relationship collections.
        guard !isHomeFriendsRefreshing, !isRefreshing else { return }
        let revision = socialRevision
        isHomeFriendsRefreshing = true
        defer { if socialRevision == revision { isHomeFriendsRefreshing = false } }

        do {
            async let followingTask = service.loadFollowing(for: userID)
            async let followerTask = service.loadFollowers(for: userID)
            async let mutedTask = service.loadMutedUserIDs()
            async let blockedTask = service.loadBlockedUserIDs()

            let followingRows = try await followingTask
            let followerRows = try await followerTask
            let mutedIDs = try await mutedTask
            let blockedIDs = try await blockedTask

            let incomingIDs = Set(followerRows.map(\.followerID))
                .subtracting(blockedIDs)
            let outgoingIDs = Set(followingRows.map(\.followingID))
                .subtracting(blockedIDs)
            let mutualIDs = ATHLTHHomeFriendsEligibility.mutualIDs(
                followers: incomingIDs,
                following: outgoingIDs,
                blocked: blockedIDs,
                muted: mutedIDs
            )
            // Query the exact mutual IDs, not the first 500 directory cards.
            let cards = try await service.loadProfileCards(for: mutualIDs)

            guard !Task.isCancelled,
                  revision == socialRevision, service.currentUserID == userID,
                  !isRefreshing
            else { return }

            if marketplaceBlockAccountID == userID, marketplaceBlockedCreatorIDs != blockedIDs {
                marketplaceBlockedCreatorIDs = blockedIDs
                persistMarketplaceBlockCache(userID)
            }
            let validCards = cards.filter {
                mutualIDs.contains($0.userID)
                    && !blockedIDs.contains($0.userID)
                    && !mutedIDs.contains($0.userID)
            }
            let existingOthers = visibleProfiles.filter {
                !mutualIDs.contains($0.userID) &&
                    !blockedIDs.contains($0.userID)
            }
            let updatedCards = existingOthers + validCards
            if visibleProfiles != updatedCards {
                visibleProfiles = updatedCards
            }
            if followerIDs != incomingIDs {
                followerIDs = incomingIDs
            }
            if followingIDs != outgoingIDs {
                followingIDs = outgoingIDs
            }
            if mutedUserIDs != mutedIDs {
                mutedUserIDs = mutedIDs
            }
            pruneHomeFeed()
            lastHomeFriendsAccountID = userID
            lastHomeFriendsRefreshAt = Date()
        } catch is CancellationError {
            return
        } catch {
            // Keep already loaded friends. An empty/error response must not
            // be mistaken for the user removing every mutual follow.
        }
    }

    /// Lightweight Home refresh. The full social refresh fans out across
    /// relationships, privacy, inbox, challenges and workout sessions; Home
    /// only needs the activity feed for its Activity Center.
    func refreshHomeFeed(force: Bool = false) async {
        guard let currentUserID = service.currentUserID else {
            feed = []
            return
        }

        prepareSocialAccount(currentUserID)
        if !force,
           lastHomeFeedAccountID == currentUserID,
           let lastHomeFeedRefreshAt,
           Date().timeIntervalSince(lastHomeFeedRefreshAt) < 120 {
            return
        }

        guard !isHomeFeedRefreshing else { return }

        let revision = socialRevision
        isHomeFeedRefreshing = true
        defer { if socialRevision == revision { isHomeFeedRefreshing = false } }

        do {
            if lastHomeFriendsAccountID != currentUserID && lastHomeContextAccountID != currentUserID {
                await refreshHomeFriends()
            }
            guard !Task.isCancelled, revision == socialRevision, service.currentUserID == currentUserID else { return }
            let loadedFeed = try await service.loadFeed(limit: 18)
            guard !Task.isCancelled, revision == socialRevision, service.currentUserID == currentUserID else { return }
            let refreshedFeed = scopedFeed(loadedFeed)
            if feed != refreshedFeed {
                feed = refreshedFeed
            }
            lastHomeFeedRefreshAt = Date()
            lastHomeFeedAccountID = currentUserID
        } catch {
            // A lightweight Home refresh must not overwrite a more important
            // social error state or clear already cached activity.
        }
    }

    /// A separate, bounded Home timeline. General inbox/feed refreshes
    /// cannot truncate older pages or overwrite the Home pagination cursor.
    func homeFriendFeedSnapshot(for viewer: UUID?) -> [SocialFeedItem] {
        guard let viewer, viewer == currentUserID, viewer == homeFriendFeedOwner else { return [] }
        return homeFriendFeed
    }

    func refreshHomeFriendsAndFeed(force: Bool = false) async {
        await refreshHomeFriends(force: force)
        guard !Task.isCancelled else { return }
        await refreshHomeFriendFeed(force: force)
    }

    func refreshHomeFriendFeed(loadMore: Bool = false, force: Bool = false) async {
        guard let owner = currentUserID else { return }
        let excluded = mutedUserIDs.union(socialBlockedIDs)
        let friends = followingIDs.intersection(followerIDs).subtracting(excluded).subtracting([owner])
        if homeFriendFeedOwner != owner || homeFriendFeedScope != friends {
            homeFriendFeedGeneration = UUID()
            homeFriendFeedOwner = owner
            homeFriendFeedScope = friends
            homeFriendFeed = []
            homeFriendFeedOffset = 0
            homeFriendFeedRefreshedAt = nil
            homeFriendFeedLoading = false
            homeFriendFeedHasMore = true
        }
        guard !homeFriendFeedLoading else { return }
        if !loadMore && !force && ATHLTHOptionalScrollWork.isScrolling {
            guard await ATHLTHOptionalScrollWork.waitForQuiet(),
                  !Task.isCancelled, currentUserID == owner, homeFriendFeedScope == friends,
                  !homeFriendFeedLoading else { return }
        }
        if loadMore {
            guard homeFriendFeedHasMore else { return }
        } else if !force, let refreshed = homeFriendFeedRefreshedAt,
                  Date().timeIntervalSince(refreshed) < 120 { return }
        let generation = UUID()
        homeFriendFeedGeneration = generation
        homeFriendFeedLoading = true
        homeFriendFeedFailed = false
        defer {
            if homeFriendFeedGeneration == generation { homeFriendFeedLoading = false }
        }
        do {
            let page = try await service.loadHomeFriendFeedPage(friends: friends, excluded: excluded,
                offset: loadMore ? homeFriendFeedOffset : 0, limit: 6)
            guard !Task.isCancelled, currentUserID == owner,
                  homeFriendFeedGeneration == generation,
                  friends == followingIDs.intersection(followerIDs)
                      .subtracting(mutedUserIDs.union(socialBlockedIDs)).subtracting([owner])
            else { return }
            let updated = scopedHomeFeed((loadMore ? homeFriendFeed : []) + page.items)
            // Equal snapshots do not need to invalidate every Home card.
            if homeFriendFeed != updated { homeFriendFeed = updated }
            homeFriendFeedOffset = page.nextOffset
            if homeFriendFeedHasMore != page.hasMore { homeFriendFeedHasMore = page.hasMore }
            homeFriendFeedRefreshedAt = Date()
        } catch {
            guard !Task.isCancelled, currentUserID == owner, homeFriendFeedGeneration == generation else { return }
            homeFriendFeedFailed = true
        }
    }

    /// Re-fetch one post only, retaining the existing page cursor and
    /// dropping a post that has been deleted or made inaccessible.
    private func refreshHomeFriendPost(_ id: UUID) async {
        guard let owner = currentUserID, homeFriendFeedOwner == owner,
              homeFriendFeed.contains(where: { $0.id == id }) else { return }
        do {
            let updated = try await service.loadActivityFeedItem(id: id)
            guard currentUserID == owner, homeFriendFeedOwner == owner, !Task.isCancelled else { return }
            let excluded = mutedUserIDs.union(socialBlockedIDs)
            if let updated, ATHLTHHomeSocialFeedPolicy.includes(updated.activity, owner: owner,
                mutualFriends: followingIDs.intersection(followerIDs), excluded: excluded) {
                homeFriendFeed = homeFriendFeed.map { $0.id == id ? updated : $0 }
            } else {
                homeFriendFeed.removeAll { $0.id == id }
            }
        } catch { /* Retain the last authorized snapshot on transient failure. */ }
    }

    func refreshOwnPublishedWorkouts(loadMore: Bool = false) async {
        guard let owner = currentUserID else { return }
        if ownPublishedWorkoutsOwner != owner {
            ownPublishedWorkouts = []
            ownPublishedWorkoutsOffset = 0
            ownPublishedWorkoutsOwner = owner
            ownPublishedWorkoutsHasMore = false
            ownPublishedWorkoutsLoading = false
            ownPublishedWorkoutsGeneration = UUID()
        }
        if loadMore && (!ownPublishedWorkoutsHasMore || ownPublishedWorkoutsLoading) { return }
        let generation = UUID()
        ownPublishedWorkoutsGeneration = generation
        ownPublishedWorkoutsLoading = true
        ownPublishedWorkoutsError = false
        let offset = loadMore ? ownPublishedWorkoutsOffset : 0
        // Keep previously loaded history on refresh; query in bounded pages.
        let limit = 60
        defer {
            if ownPublishedWorkoutsGeneration == generation { ownPublishedWorkoutsLoading = false }
        }
        do {
            let rows = try await service.loadOwnPublishedWorkoutFeed(limit: limit, offset: offset)
            guard !Task.isCancelled, currentUserID == owner,
                  ownPublishedWorkoutsGeneration == generation else { return }
            let previous = loadMore ? ownPublishedWorkouts : []
            ownPublishedWorkouts = ATHLTHProfilePublishedFeedPolicy.items(previous + rows, owner: owner)
            ownPublishedWorkoutsOffset = offset + rows.count
            ownPublishedWorkoutsHasMore = rows.count == limit
        } catch {
            guard !Task.isCancelled, currentUserID == owner, ownPublishedWorkoutsGeneration == generation else { return }
            ownPublishedWorkoutsError = true
        }
    }

    func refreshActivityHistoryFeed(
        limit: Int = 100
    ) async {
        guard let currentUserID =
                service.currentUserID
        else {
            feed = []
            return
        }

        prepareSocialAccount(currentUserID)
        let revision = socialRevision
        do {
            await refreshHomeFriends()
            guard !Task.isCancelled, revision == socialRevision, service.currentUserID == currentUserID else { return }
            let loaded = try await service.loadFeed(limit: min(max(limit, 18), 150))
            guard !Task.isCancelled, revision == socialRevision, service.currentUserID == currentUserID else { return }
            feed = scopedFeed(loaded)
        } catch {
            // History keeps the previously cached feed if the network is
            // unavailable. Own local/Health workouts remain visible.
        }
    }

    func search(_ query: String) async {
        guard let owner = currentUserID else { discoverResults = []; return }
        prepareSocialAccount(owner)
        let request = UUID()
        profileSearchID = request
        guard let scope = workoutLobbyRefreshScope else { discoverResults = []; return }
        let requestedQuery = query.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard requestedQuery.count >= 2 else {
            discoverResults = []
            return
        }

        errorMessage = nil

        do {
            let results = try await service.searchProfiles(requestedQuery)

            guard request == profileSearchID, scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return }

            let blockedIDs = socialBlockedIDs
            discoverResults = results.filter {
                !blockedIDs.contains($0.userID)
            }
        } catch is CancellationError {
            return
        } catch {
            guard request == profileSearchID, scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return }
            discoverResults = []
            errorMessage = error.localizedDescription
        }
    }

    func clearSearch() {
        profileSearchID = UUID()
        discoverResults = []
    }

    func searchChallenges(_ query: String) async {
        let request = UUID()
        challengeSearchID = request
        guard let scope = workoutLobbyRefreshScope else { challengeSearchResults = []; return }
        let requestedQuery = query.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        guard requestedQuery.count >= 2 else {
            challengeSearchResults = []
            return
        }

        do {
            let results =
                try await service.searchRemoteChallenges(
                    requestedQuery
                )

            guard request == challengeSearchID, scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return }

            challengeSearchResults = results
        } catch is CancellationError {
            return
        } catch {
            guard request == challengeSearchID, scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return }
            challengeSearchResults = []
        }
    }

    func clearChallengeSearch() {
        challengeSearchID = UUID()
        challengeSearchResults = []
    }

    func follow(_ profile: SocialProfileCard) async {
        if profile.requiresFollowRequest {
            await sendFollowRequest(to: profile)
            return
        }
        guard let owner = currentUserID else { return }
        prepareSocialAccount(owner)
        guard let scope = workoutLobbyRefreshScope, !socialBlockedIDs.contains(profile.userID) else { return }
        errorMessage = nil

        do {
            try await service.follow(profile.userID)
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: false),
                  !socialBlockedIDs.contains(profile.userID) else { return }
            invalidateSocialReads()
            followingIDs.insert(profile.userID)
        } catch {
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return }
            errorMessage = error.localizedDescription
        }
    }

    func unfollow(_ userID: UUID) async {
        guard let owner = currentUserID else { return }
        prepareSocialAccount(owner)
        guard let scope = workoutLobbyRefreshScope else { return }
        errorMessage = nil

        do {
            try await service.unfollow(userID)
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: false) else { return }
            invalidateSocialReads()
            followingIDs.remove(userID)
            feed = scopedFeed(feed)
            pruneHomeFeed()
        } catch {
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return }
            errorMessage = error.localizedDescription
        }
    }

    func sendFollowRequest(to profile: SocialProfileCard) async {
        guard let owner = currentUserID, owner != profile.userID else { return }
        prepareSocialAccount(owner)
        guard let scope = workoutLobbyRefreshScope, !socialBlockedIDs.contains(profile.userID) else { return }
        errorMessage = nil
        do {
            try await service.sendFollowRequest(to: profile.userID)
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return }
            invalidateSocialReads()
            await refresh()
        } catch {
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return }
            errorMessage = error.localizedDescription
        }
    }

    func accept(_ request: SocialFriendRequestDisplay) async {
        await resolve(request, status: .accepted)
    }

    func decline(_ request: SocialFriendRequestDisplay) async {
        await resolve(request, status: .declined)
    }

    func cancel(_ request: SocialFriendRequestDisplay) async {
        await resolve(request, status: .cancelled)
    }

    @discardableResult
    func block(_ userID: UUID) async -> Bool {
        guard let owner = currentUserID else { return false }
        prepareSocialAccount(owner)
        guard let scope = workoutLobbyRefreshScope else { return false }
        errorMessage = nil

        do {
            try await service.blockUser(userID)
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: false) else { return false }
            invalidateSocialReads()
            if let owner = service.currentUserID {
                loadMarketplaceBlockCache(owner)
                marketplaceBlockedCreatorIDs.insert(userID)
                persistMarketplaceBlockCache(owner)
            }
            NotificationCenter.default.post(name: .athlthMarketplaceBlockDidChange, object: userID)
            followerIDs.remove(userID)
            followingIDs.remove(userID)
            visibleProfiles.removeAll { $0.userID == userID }
            discoverResults.removeAll { $0.userID == userID }
            incomingRequests.removeAll { $0.profile.userID == userID }
            outgoingRequests.removeAll { $0.profile.userID == userID }
            feed.removeAll { $0.activity.actorID == userID }
            homeFriendFeed.removeAll { $0.activity.actorID == userID }
            quickTrainDiscoveredPartners[userID] = nil
            quickTrainFriendIDs.remove(userID)
            preparedQuickTrainFriendIDs?.remove(userID)
            workoutInvites.removeAll { $0.session.creatorID == userID }
            await refresh()
            return true
        } catch {
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return false }
            errorMessage = error.localizedDescription
            return false
        }
    }

    func unblock(_ userID: UUID) async {
        guard let owner = currentUserID else { return }
        prepareSocialAccount(owner)
        guard let scope = workoutLobbyRefreshScope else { return }
        errorMessage = nil

        do {
            try await service.unblockUser(userID)
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: false) else { return }
            invalidateSocialReads()
            if let owner = service.currentUserID {
                loadMarketplaceBlockCache(owner)
                marketplaceBlockedCreatorIDs.remove(userID)
                persistMarketplaceBlockCache(owner)
            }
            blockedUsers.removeAll { $0.profile.userID == userID }
            NotificationCenter.default.post(name: .athlthMarketplaceBlockDidChange, object: nil)
            await refresh()
        } catch {
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return }
            errorMessage = error.localizedDescription
        }
    }

    func report(
        _ userID: UUID,
        reason: String,
        details: String?
    ) async -> Bool {
        errorMessage = nil

        do {
            try await service.reportUser(
                userID,
                reason: reason,
                details: details
            )
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func relationshipState(with userID: UUID) -> SocialRelationshipState {
        if let currentUserID, userID == currentUserID {
            return .selfUser
        }

        if socialBlockedIDs.contains(userID) {
            return .blocked
        }

        if isMutualFollow(userID) {
            return .mutualFollow
        }

        if incomingRequests.contains(where: { $0.profile.userID == userID }) {
            return .incomingPending
        }

        if outgoingRequests.contains(where: { $0.profile.userID == userID }) {
            return .outgoingPending
        }


        return .none
    }

    /// Unlike the legacy detail API, the compact preview must distinguish
    /// a failed fetch from a successful empty activity history.
    func loadVisibleActivitiesForMatchup(_ userID: UUID, ownerID: UUID) async -> [SocialActivityRecord]? {
        guard currentUserID == ownerID, isMutualFollow(userID), !isMuted(userID) else { return nil }
        do {
            let rows = try await service.loadActivities(for: userID)
            guard !Task.isCancelled, currentUserID == ownerID,
                  isMutualFollow(userID), !isMuted(userID) else { return nil }
            return rows
        } catch {
            return nil
        }
    }

    func loadActivitiesForMatchup(
        _ userID: UUID
    ) async -> [SocialActivityRecord] {
        do {
            return try await service.loadActivities(
                for: userID
            )
        } catch is CancellationError {
            return []
        } catch {
            guard !Task.isCancelled else { return [] }
            errorMessage = error.localizedDescription
            return []
        }
    }

    enum FriendProfileLoadResult {
        case loaded(SocialFriendProfile)
        case unavailable
        case retry
    }

    func loadFriendProfile(_ userID: UUID) async -> SocialFriendProfile? {
        if case let .loaded(profile) = await loadFriendProfileResult(userID) { return profile }
        return nil
    }

    func loadFriendProfileResult(_ userID: UUID) async -> FriendProfileLoadResult {
        guard let owner = currentUserID else { return .unavailable }
        prepareSocialAccount(owner)
        guard let scope = workoutLobbyRefreshScope, !socialBlockedIDs.contains(userID) else { return .unavailable }
        for _ in 0..<2 {
            let revision = socialRevision
            do {
                let profile = try await service.loadFriendProfile(userID)
                guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled),
                      !socialBlockedIDs.contains(userID) else { return .retry }
                if revision != socialRevision { continue }
                return .loaded(profile)
            } catch {
                guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled),
                      !socialBlockedIDs.contains(userID) else { return .retry }
                if revision != socialRevision { continue }
                if let serviceError = error as? SocialServiceError, case .profileUnavailable = serviceError {
                    return .unavailable
                }
                return .retry
            }
        }
        return .retry
    }

    func cancelledSharedWorkoutIDs(_ sourceIDs: [UUID], friendID: UUID) async throws -> Set<UUID> {
        guard let owner = currentUserID, !socialBlockedIDs.contains(friendID) else { return [] }
        prepareSocialAccount(owner)
        guard let scope = workoutLobbyRefreshScope else { return [] }
        let revision = socialRevision
        let result = try await service.cancelledSharedWorkoutIDs(sourceIDs, friendID: friendID)
        guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled),
              revision == socialRevision, !socialBlockedIDs.contains(friendID) else { throw CancellationError() }
        return result
    }

    func loadFollowOverview(
        for userID: UUID
    ) async -> SocialFollowOverview {
        guard let owner = currentUserID else { return .empty }
        prepareSocialAccount(owner)
        guard let scope = workoutLobbyRefreshScope, !socialBlockedIDs.contains(userID) else { return .empty }
        let revision = socialRevision
        do {
            async let followerRowsTask = service.loadFollowers(for: userID)
            async let followingRowsTask = service.loadFollowing(for: userID)

            let loadedFollowers = try await followerRowsTask
            let loadedFollowing = try await followingRowsTask

            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled),
                  revision == socialRevision, !socialBlockedIDs.contains(userID) else { return .empty }
            let excluded = socialBlockedIDs
            let followerRows = loadedFollowers.filter { !excluded.contains($0.followerID) }
            let followingRows = loadedFollowing.filter { !excluded.contains($0.followingID) }
            let cardByID = Dictionary(
                visibleProfiles.map { ($0.userID, $0) }, uniquingKeysWith: { first, _ in first }
            )

            let followerProfiles = followerRows
                .compactMap { cardByID[$0.followerID] }
                .sorted {
                    $0.resolvedName.localizedCaseInsensitiveCompare(
                        $1.resolvedName
                    ) == .orderedAscending
                }

            let followingProfiles = followingRows
                .compactMap { cardByID[$0.followingID] }
                .sorted {
                    $0.resolvedName.localizedCaseInsensitiveCompare(
                        $1.resolvedName
                    ) == .orderedAscending
                }

            return SocialFollowOverview(
                followerCount: followerRows.count,
                followingCount: followingRows.count,
                followers: followerProfiles,
                following: followingProfiles
            )
        } catch is CancellationError {
            return .empty
        } catch {
            guard !Task.isCancelled else { return .empty }
            return .empty
        }
    }

    /// One reaction per athlete and post, regardless of workout category.
    /// Update the shared feed immediately, and roll back if Supabase rejects
    /// the write. A second tap cannot race the first request.
    @Published private(set) var pendingReactionIDs: Set<UUID> = []

    func setReaction(
        activityID: UUID,
        reaction: SocialActivityReaction?
    ) async {
        guard let owner = currentUserID, !pendingReactionIDs.contains(activityID) else { return }
        errorMessage = nil
        pendingReactionIDs.insert(activityID)
        defer { if currentUserID == owner { pendingReactionIDs.remove(activityID) } }

        let homePost = homeFriendFeedSnapshot(for: owner).first { $0.id == activityID }
        let previous = homePost ?? feed.first { $0.id == activityID } ?? ownPublishedWorkouts.first { $0.id == activityID }
        let isHomePost = homePost != nil
        if let previous {
            let updated = previous.replacingReaction(
                from: owner,
                with: reaction
            )
            feed = feed.map { $0.id == activityID ? updated : $0 }
            ownPublishedWorkouts = ownPublishedWorkouts.map { $0.id == activityID ? updated : $0 }
            homeFriendFeed = homeFriendFeed.map { $0.id == activityID ? updated : $0 }
        }

        do {
            try await service.setReaction(
                activityID: activityID,
                reaction: reaction
            )
            guard currentUserID == owner else { return }
            // A successful write is never rolled back just because a feed
            // refresh temporarily fails. Retry on normal foreground refresh.
            if isHomePost {
                await refreshHomeFriendPost(activityID)
            } else if let refreshed = try? await service.loadFeed(), currentUserID == owner {
                feed = scopedFeed(refreshed)
            }
        } catch {
            guard currentUserID == owner else { return }
            if let previous {
                feed = feed.map { $0.id == activityID ? previous : $0 }
                ownPublishedWorkouts = ownPublishedWorkouts.map { $0.id == activityID ? previous : $0 }
                homeFriendFeed = homeFriendFeed.map { $0.id == activityID ? previous : $0 }
            }
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    func addComment(activityID: UUID, body: String) async -> Bool {
        guard let owner = currentUserID, !Task.isCancelled else { return false }
        errorMessage = nil
        do {
            try await service.addComment(activityID: activityID, body: body)
        } catch {
            if currentUserID == owner && !Task.isCancelled { errorMessage = error.localizedDescription }
            return false
        }
        // A successful write must not be retried just because the read failed.
        guard currentUserID == owner, !Task.isCancelled else { return true }
        if ownPublishedWorkouts.contains(where: { $0.id == activityID }) {
            await refreshOwnPublishedWorkouts()
        }
        guard currentUserID == owner, !Task.isCancelled else { return true }
        if homeFriendFeed.contains(where: { $0.id == activityID }) {
            await refreshHomeFriendPost(activityID)
        } else if let loaded = try? await service.loadFeed(), currentUserID == owner, !Task.isCancelled {
            feed = scopedFeed(loaded)
        }
        return true
    }

    func deleteComment(_ commentID: UUID) async {
        guard let owner = currentUserID else { return }
        errorMessage = nil
        do {
            try await service.deleteComment(commentID)
            guard currentUserID == owner, !Task.isCancelled else { return }
            if let post = homeFriendFeed.first(where: { $0.comments.contains { $0.id == commentID } }) {
                await refreshHomeFriendPost(post.id)
            }
            guard currentUserID == owner, !Task.isCancelled else { return }
            if ownPublishedWorkouts.contains(where: { $0.comments.contains { $0.id == commentID } }) {
                await refreshOwnPublishedWorkouts()
            }
            guard currentUserID == owner, !Task.isCancelled else { return }
            let loaded = try await service.loadFeed()
            guard currentUserID == owner, !Task.isCancelled else { return }
            feed = scopedFeed(loaded)
        } catch {
            guard currentUserID == owner, !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    func setMuted(
        _ userID: UUID,
        muted: Bool
    ) async {
        guard let owner = currentUserID else { return }
        prepareSocialAccount(owner)
        guard let scope = workoutLobbyRefreshScope else { return }
        errorMessage = nil

        do {
            try await service.setUserMuted(
                userID,
                muted: muted
            )
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: false) else { return }
            invalidateSocialReads()

            if muted {
                mutedUserIDs.insert(userID)
            } else {
                mutedUserIDs.remove(userID)
            }

            // The confirmed mute must affect local content even if the
            // subsequent feed request fails or the user loses connectivity.
            feed = scopedFeed(feed)
            pruneHomeFeed()
            let revision = socialRevision
            let loaded = try await service.loadFeed()
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled),
                  revision == socialRevision else { return }
            feed = scopedFeed(loaded)
        } catch {
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return }
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    func updatePrivacy(_ updated: SocialPrivacySettings) async -> Result<Void, Error> {
        guard let owner = currentUserID, updated.userID == owner else { return .failure(CancellationError()) }
        prepareSocialAccount(owner)
        guard let scope = workoutLobbyRefreshScope else { return .failure(CancellationError()) }
        var updated = updated
        updated.normalizeSectionVisibility()
        // Public profiles are searchable without a separate setting.
        // Preserve explicit search opt-outs on existing non-public profiles.
        if updated.profileVisibility == "public" {
            updated.discoverable = true
        }
        privacy = updated
        errorMessage = nil

        do {
            try await service.updatePrivacySettings(updated)
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: false) else { return .failure(CancellationError()) }
            return .success(())
        } catch {
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: false) else { return .failure(CancellationError()) }
            errorMessage = error.localizedDescription
            let restored = try? await service.loadPrivacySettings()
            if scope.permits(workoutLobbyRefreshScope, isCancelled: false) {
                privacy = restored?.userID == owner ? restored : nil
            }
            return .failure(error)
        }
    }

    func updateCorePrivacy(
        profileVisibility: ProfileVisibility,
        shareTrainingPresence: Bool
    ) async {
        guard var privacy else { return }

        let rawVisibility = profileVisibility.rawValue

        guard privacy.profileVisibility != rawVisibility ||
                privacy.shareTrainingPresence != shareTrainingPresence
        else {
            return
        }

        privacy.profileVisibility = rawVisibility
        privacy.shareTrainingPresence = shareTrainingPresence
        await updatePrivacy(privacy)
    }

    func syncOwnTrainingFocus(_ focus: TrainingFocus) async {
        errorMessage = nil

        do {
            try await service.syncTrainingFocus(focus)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func syncOwnProfileTrainingFocuses(
        _ focuses: Set<ProfileTrainingFocus>
    ) async {
        errorMessage = nil
        do {
            if let legacy = ProfileTrainingFocus.legacyFocus(focuses) {
                try await service.syncTrainingFocus(
                    legacy,
                    focuses: ProfileTrainingFocus.orderedIDs(focuses)
                )
            } else {
                try await service.clearTrainingFocus()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func syncOwnPerformance(_ stats: ProfilePerformanceStats?) async {
        guard let stats, let privacy, privacy.userID == currentUserID,
              privacy.sharesAnyProfilePerformance else { return }

        do {
            try await service.syncPerformanceStats(stats, privacy: privacy)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func syncOwnTrophies(_ trophies: [TrophyProgressItem]) async {
        do {
            try await service.syncTrophyShowcase(trophies)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func syncPresence(_ presence: TrainingPresence) async {
        do {
            try await service.syncPresence(
                state: presence.state,
                workoutTitle: presence.workoutTitle,
                startedAt: presence.startedAt
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Leave an invitation pending while starting a different workout.
    /// This only detaches the local launch; it never cancels the sent invites.
    func requestSharedRoomLaunch(workoutID: UUID, sessionID: UUID, device: WorkoutCaptureDevice) {
        guard let accountID = currentUserID, currentJoinedWorkoutSessionID == sessionID else { return }
        pendingSharedRoomLaunch = SharedRoomLaunch(workoutID: workoutID, sessionID: sessionID,
            accountID: accountID, device: device)
    }

    func requestSoloRoomLaunch(workoutID: UUID, device: WorkoutCaptureDevice) {
        guard let accountID = currentUserID, coordinatedLobbySessionID == nil,
              currentJoinedWorkoutSessionID == nil else { return }
        pendingSharedRoomLaunch = SharedRoomLaunch(workoutID: workoutID, sessionID: nil,
            accountID: accountID, device: device)
    }

    func takeSharedRoomLaunch() -> SharedRoomLaunch? {
        let request = pendingSharedRoomLaunch
        pendingSharedRoomLaunch = nil
        guard let request, request.accountID == currentUserID,
              request.sessionID == currentJoinedWorkoutSessionID,
              request.sessionID != nil || coordinatedLobbySessionID == nil else { return nil }
        return request
    }

    func proposedCreatorCaptureDevice(for sessionID: UUID) -> WorkoutCaptureDevice {
        creatorCaptureDevices[sessionID] ?? .iPhone
    }

    /// Choosing Ready only joins the lobby. A later host solo start must
    /// never automatically start the invited athlete's recording.
    func requestParticipantIndependentStart(sessionID: UUID) {
        participantIndependentStartRequestedIDs.insert(sessionID)
    }

    func prepareForAnotherWorkout() {
        coordinatedLobbySessionID = nil
        isCoordinatedLobbyMinimized = false
        creatorIndependentStartRequestedID = nil
        participantIndependentStartRequestedIDs.removeAll()

        if let sessionID = currentJoinedWorkoutSessionID,
           !workoutParticipants.contains(where: {
               $0.sessionID == sessionID &&
               $0.userID == currentUserID &&
               $0.workoutStartedAt != nil
           }) {
            currentJoinedWorkoutSessionID = nil
        }
    }

    func publishPlannedGroupLobby(workout: PlannedSession, friendIDs: Set<UUID>,
                                  creatorName: String, creatorUsername: String?, route: TrainingRoute?) async throws {
        guard let scope = workoutLobbyRefreshScope, let owner = currentUserID,
              workout.plannedGroupLobbyID == workout.id,
              (2...5).contains(friendIDs.count), !friendIDs.contains(owner),
              workout.scheduledStart.map({ $0 > Date() }) == true else {
            throw SocialWorkoutServiceError.workoutSessionUnavailable
        }
        let friends = trainingPartners.filter { friendIDs.contains($0.userID) && isMutualFollow($0.userID) }
        guard Set(friends.map(\.userID)) == friendIDs else { throw SocialWorkoutServiceError.workoutSessionUnavailable }
        let id = try await service.createPlannedGroupLobby(workout: workout, friends: friends,
            creatorName: creatorName, creatorUsername: creatorUsername, route: route)
        guard id == workout.id, scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else {
            throw CancellationError()
        }
        try? await refreshWorkoutLobby(sessionID: id, promoteToActive: false)
    }

    func savePlannedGroupRecipe(sessionID: UUID, revision: Int, workout: PlannedSession) async -> String? {
        guard let scope = workoutLobbyRefreshScope else { return ATHLTHLocalization.choose(english: "Sign in again.", norwegian: "Logg inn på nytt.") }
        do {
            _ = try await service.savePlannedGroupRecipe(sessionID: sessionID, revision: revision, workout: workout)
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else {
                return ATHLTHLocalization.choose(english: "The connection was interrupted. Open the lobby again.", norwegian: "Tilkoblingen ble avbrutt. Åpne lobbyen på nytt.")
            }
            try await refreshWorkoutLobby(sessionID: sessionID, promoteToActive: false)
            return nil
        } catch {
            try? await refreshWorkoutLobby(sessionID: sessionID, promoteToActive: false)
            return error.localizedDescription
        }
    }

    func enterPlannedGroupReadyLobby(sessionID: UUID) async -> Bool {
        guard let scope = workoutLobbyRefreshScope, let owner = currentUserID,
              currentJoinedWorkoutSessionID == nil, recordingWorkoutSessionID == nil,
              coordinatedLobbySessionID == nil else { return false }
        do {
            try await refreshWorkoutLobby(sessionID: sessionID, promoteToActive: false)
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled),
                  let room = workoutSessions.first(where: { $0.id == sessionID }),
                  room.creatorID == owner, room.status == .active,
                  room.invitePayload?.workout.plannedGroupLobbyID == sessionID,
                  currentJoinedWorkoutSessionID == nil, recordingWorkoutSessionID == nil,
                  coordinatedLobbySessionID == nil else { return false }
            coordinatedLobbySessionID = sessionID
            creatorCaptureDevices[sessionID] = .iPhone
            isCoordinatedLobbyMinimized = false
            return await waitForCoordinatedWorkoutStart(sessionID: sessionID)
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func beginWorkoutWithFriends(
        title: String,
        kind: WorkoutKind,
        friends: [SocialProfileCard],
        creatorName: String,
        creatorUsername: String?,
        invitePayload: SocialWorkoutInvitePayload? = nil,
        creatorCaptureDevice: WorkoutCaptureDevice? = nil
    ) async -> Bool {
        guard !friends.isEmpty else {
            prepareForAnotherWorkout()
            return true
        }

        errorMessage = nil

        // Lobby invitations currently require mutual follows (server RLS).
        // New contacts receive a genuine message request with the workout
        // attachment, rather than being silently omitted from the launch.
        let lobbyFriends = friends.filter { isMutualFollow($0.userID) }
        let messageRecipients = friends.filter { !isMutualFollow($0.userID) }

        // Existing invitations are pending plans, not workouts to cancel.
        prepareForAnotherWorkout()

        do {
            if !messageRecipients.isEmpty {
                let snapshot = invitePayload?.recipientCopy() ??
                    PlannedSession(
                        id: UUID(),
                        title: title,
                        kind: kind,
                        scheduledStart: nil,
                        durationMinutes: nil,
                        targetDistanceKilometers: nil,
                        targetPaceSecondsPerKilometer: nil,
                        routeID: nil,
                        exercises: [],
                        notes: nil
                    )
                let attachment = try MessageShareDraft(
                    kind: .workout,
                    title: snapshot.title,
                    subtitle: ATHLTHLocalization.choose(
                        english: "Invitation to train",
                        norwegian: "Invitasjon til økt"
                    ),
                    snapshot: snapshot,
                    sourceObjectID: snapshot.id,
                    sourceOwnerID: service.currentUserID,
                    shareVersion: 2
                )
                for recipient in messageRecipients {
                    let conversationID = try await quickTrainMessaging
                        .getOrCreateConversation(with: recipient.userID)
                    try await quickTrainMessaging.sendMessage(
                        conversationID: conversationID,
                        to: recipient.userID,
                        body: ATHLTHLocalization.choose(
                            english: "Workout invitation: \(snapshot.title). Open the invitation to respond.",
                            norwegian: "Treningsinvitasjon: \(snapshot.title). Åpne invitasjonen for å svare."
                        ),
                        attachment: attachment
                    )
                }
            }

            guard !lobbyFriends.isEmpty else {
                // New contacts must accept the message request first.
                // A pending DM is never treated as an accepted live lobby.
                return true
            }

            let session = try await service.createWorkoutSession(
                title: title,
                workoutKind: kind,
                creatorName: creatorName,
                creatorUsername: creatorUsername,
                friends: lobbyFriends,
                invitePayload: invitePayload
            )

            activeWorkoutSession = session
            creatorCaptureDevices[session.id] = creatorCaptureDevice ?? .iPhone
            coordinatedLobbySessionID = session.id
            isCoordinatedLobbyMinimized = false
            try await refreshWorkoutLobby(sessionID: session.id)

            // Creating an invitation is not the same as tapping Ready.
            // The creator must explicitly confirm readiness in the lobby.
            // Both physical and remote invitations wait in the lobby.
            // Neither mode starts its training engine before an explicit
            // Start together / Start alone action by the creator.
            return await waitForCoordinatedWorkoutStart(
                sessionID: session.id
            )
        } catch is CancellationError {
            coordinatedLobbySessionID = nil
            isCoordinatedLobbyMinimized = false
            return false
        } catch {
            coordinatedLobbySessionID = nil
            isCoordinatedLobbyMinimized = false
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// One shared server lobby for iPhone, iPad and Watch. A Watch Ready
    /// tap may open an approved owner draft, but cannot approve a changed draft.
    func handleWatchLobbyRequest(_ request: WatchSharedLobbyRequest, localWorkout: PlannedSession?,
                                 creatorName: String, creatorUsername: String?,
                                 routes: [TrainingRoute]) async -> WatchSharedLobbyReply {
        guard currentUserID == request.ownerID, !watchLobbyRequestInFlight,
              WatchSharedLobbyStartPolicy.accepts(sentAt: request.sentAt) else { return .unavailable(request) }
        watchLobbyRequestInFlight = true
        defer { watchLobbyRequestInFlight = false }
        guard let localWorkout else { return .unavailable(request, phase: .needsPhone) }
        do {
            let draftStore = TrainTogetherLiveDraftStore()
            await draftStore.refresh(request.sourceWorkoutID)
            guard currentUserID == request.ownerID, !Task.isCancelled, draftStore.errorMessage == nil,
                  !draftStore.isWithdrawn(request.sourceWorkoutID) else { return .unavailable(request) }
            let draft = draftStore.draft
            guard currentUserID == request.ownerID, !Task.isCancelled else { return .unavailable(request) }
            var match = workoutSessions.filter {
                $0.status == .active && $0.invitePayload?.workout.id == request.sourceWorkoutID
            }.max(by: { $0.createdAt < $1.createdAt })
            // A partner may have opened the lobby on a different device.
            if match == nil {
                match = try await service.loadWorkoutSessions().filter {
                    $0.status == .active && $0.invitePayload?.workout.id == request.sourceWorkoutID
                }.max(by: { $0.createdAt < $1.createdAt })
            }
            guard currentUserID == request.ownerID, !Task.isCancelled else { return .unavailable(request) }
            if let draft {
                // Only an explicit existing independent room can relax the
                // partner-approval requirement for the organizer. Watch must
                // not silently open such a room from a Ready tap.
                let earlyHost = draft.ownerID == request.ownerID && draft.ownerApproved &&
                    draft.cancelledAt == nil && draft.proposedStart == nil &&
                    match?.creatorID == request.ownerID && match?.invitePayload?.startIndependently == true
                guard (draft.bothApproved || earlyHost),
                      (try? await ATHLTHLobbyPaceGate.load(request.sourceWorkoutID)) == .ready else {
                    return .unavailable(request, phase: .needsApproval)
                }
            }
            if match == nil {
                guard let draft, let approved = draft.workout,
                      draft.ownerID == request.ownerID || draft.partnerID == request.ownerID else {
                    return .unavailable(request, phase: .needsPhone)
                }
                let owner = draft.ownerID == request.ownerID
                let people: [WatchSharedLobbyReply.Person] = [draft.ownerID, draft.partnerID].map { id in
                    .init(id: id, name: id == request.ownerID ? creatorName :
                        (profile(for: id)?.resolvedName ?? ATHLTHLocalization.choose(english: "Training partner", norwegian: "Treningspartner")), ready: false)
                }
                func draftResult(_ phase: WatchSharedLobbyReply.Phase) -> WatchSharedLobbyReply {
                    .init(requestID: request.id, ownerID: request.ownerID, sourceWorkoutID: request.sourceWorkoutID,
                          title: approved.title, physical: draft.isPhysical, people: people, phase: phase, startAt: nil)
                }
                guard currentJoinedWorkoutSessionID == nil, recordingWorkoutSessionID == nil,
                      coordinatedLobbySessionID == nil else { return draftResult(.unavailable) }
                guard owner else { return draftResult(.waiting) }
                guard request.action == .ready else { return draftResult(.ready) }
                guard let friend = trainingPartners.first(where: { $0.userID == draft.partnerID }) else {
                    return draftResult(.needsPhone)
                }
                let route = approved.routeID.flatMap { id in routes.first { $0.id == id || $0.sharedSourceRouteID == id } }
                guard approved.routeID == nil || route != nil else { return draftResult(.needsPhone) }
                match = try await service.createWorkoutSession(title: approved.title, workoutKind: approved.kind,
                    creatorName: creatorName, creatorUsername: creatorUsername, friends: [friend],
                    invitePayload: SocialWorkoutInvitePayload(workout: approved, route: route,
                        participationMode: draft.isPhysical ? .physical : .remote,
                        maxParticipants: 2, startIndependently: false))
            }
            guard currentUserID == request.ownerID, !Task.isCancelled, let match else { return .unavailable(request) }
            let id = match.id
            try await refreshWorkoutLobby(sessionID: id, promoteToActive: false)
            guard currentUserID == request.ownerID, !Task.isCancelled,
                  let live = workoutSessions.first(where: { $0.id == id }),
                  live.invitePayload?.workout.id == request.sourceWorkoutID,
                  let mine = workoutParticipants.first(where: { $0.sessionID == id && $0.userID == request.ownerID }),
                  mine.state != .declined else { return .unavailable(request, phase: .needsApproval) }
            let people = workoutParticipants.filter { $0.sessionID == id && $0.state != .declined }
            func result(_ phase: WatchSharedLobbyReply.Phase, _ start: Date? = nil) -> WatchSharedLobbyReply {
                .init(requestID: request.id, ownerID: request.ownerID, sourceWorkoutID: request.sourceWorkoutID,
                      title: live.title, physical: live.invitePayload.map { $0.resolvedParticipationMode == .physical },
                      people: people.prefix(8).map { .init(id: $0.userID, name: String($0.displayNameSnapshot.prefix(40)), ready: $0.isReady) },
                      phase: phase, startAt: start)
            }
            if live.status != .active || mine.workoutFinishedAt != nil { return result(.ended) }
            if mine.launchFailedAt != nil { return result(.failed) }
            if mine.workoutStartedAt != nil || currentJoinedWorkoutSessionID == id || watchLobbyLaunchClaims.contains(id) {
                return result(.launching)
            }
            guard WatchSharedLobbyStartPolicy.accepts(sentAt: request.sentAt) else { return result(.unavailable) }
            guard currentJoinedWorkoutSessionID == nil, recordingWorkoutSessionID == nil,
                  coordinatedLobbySessionID == nil || coordinatedLobbySessionID == id else { return result(.unavailable) }
            // The already-approved draft remains the only invitation the athlete
            // needs to review. A deliberate Ready tap can join its live instance.
            if mine.state == .invited, let draft, draft.partnerID == request.ownerID, draft.bothApproved {
                if request.action == .ready {
                    // Join the existing live invitation; never replay a stale
                    // Ready tap after an account switch or network delay.
                    guard await acceptWorkoutInvite(.init(session: live, participant: mine, creator: profile(for: live.creatorID))),
                          currentUserID == request.ownerID,
                          WatchSharedLobbyStartPolicy.accepts(sentAt: request.sentAt),
                          await markCurrentUserReady(sessionID: id, captureDevice: .appleWatch) else { return result(.unavailable) }
                    return result(.waiting)
                }
                return result(.ready)
            }
            guard mine.state == .creator || mine.state == .accepted else { return result(.needsApproval) }

            let independent = live.invitePayload?.startIndependently == true
            let isOwner = live.creatorID == request.ownerID
            let readyOnWatch = mine.isReady && mine.captureDevice == "apple_watch"
            if let startAt = live.coordinatedStartAt {
                if !readyOnWatch {
                    guard independent else { return result(.needsPhone) }
                    if request.action == .ready {
                        guard await markCurrentUserReady(sessionID: id, captureDevice: .appleWatch),
                              currentUserID == request.ownerID else { return result(.unavailable) }
                        return result(.start)
                    }
                    return result(.ready)
                }
                if independent && !isOwner && request.action != .start { return result(.start) }
                if startAt > Date() { return result(.countdown, startAt) }
                guard WatchSharedLobbyStartPolicy.permitsRecording(
                    ready: readyOnWatch, independent: independent,
                    explicitStart: isOwner || request.action == .start, scheduledAt: startAt)
                else { return result(.waiting) }
                if isOwner && coordinatedLobbySessionID == id {
                    // The existing creator waiter owns the canonical launch.
                    return result(.launching)
                }
                guard currentJoinedWorkoutSessionID == nil, recordingWorkoutSessionID == nil,
                      watchLobbyLaunchClaims.insert(id).inserted else { return result(.launching) }
                currentJoinedWorkoutSessionID = id
                requestSharedRoomLaunch(workoutID: localWorkout.id, sessionID: id, device: .appleWatch)
                return result(.launching)
            }

            if !readyOnWatch {
                if request.action == .ready {
                    guard await markCurrentUserReady(sessionID: id, captureDevice: .appleWatch),
                          currentUserID == request.ownerID else { return result(.unavailable) }
                    return result(.waiting)
                }
                return result(.ready)
            }
            let allReady = people.count > 1 && people.allSatisfy {
                ($0.state == .creator || $0.state == .accepted) && $0.isReady
            }
            if isOwner && (allReady || independent) {
                if request.action == .start {
                    let started = independent
                        ? await enableIndependentWorkoutStart(sessionID: id)
                        : await scheduleCoordinatedWorkoutStart(sessionID: id, countdownSeconds: 3)
                    guard started else { return result(.unavailable) }
                    if let scheduled = workoutSessions.first(where: { $0.id == id })?.coordinatedStartAt,
                       scheduled > Date() { return result(.countdown, scheduled) }
                    return result(.waiting)
                }
                return result(.start)
            }
            return result(.waiting)
        } catch { return .unavailable(request) }
    }

    func minimizePlannedLobby(sourceID: UUID, title: String) {
        guard let owner = currentUserID else { return }
        let room = PlannedLobbyReturn(id: sourceID, ownerID: owner, title: title)
        minimizedPlannedLobbies = Self.upsertingMinimizedLobby(room, into: minimizedPlannedLobbies)
        presentedPlannedLobby = nil
    }

    static func upsertingMinimizedLobby(_ room: PlannedLobbyReturn, into rooms: [PlannedLobbyReturn]) -> [PlannedLobbyReturn] {
        [room] + rooms.filter { $0.ownerID == room.ownerID && $0.id != room.id }
    }

    func presentMinimizedPlannedLobby(sourceID: UUID? = nil) {
        guard let room = minimizedPlannedLobbies.first(where: {
            $0.ownerID == currentUserID && (sourceID == nil || $0.id == sourceID)
        }) else { return }
        minimizedPlannedLobbies.removeAll { $0.id == room.id }
        presentedPlannedLobby = room
    }

    func clearMinimizedPlannedLobby(sourceID: UUID) {
        minimizedPlannedLobbies.removeAll { $0.id == sourceID }
    }

    func dismissPresentedPlannedLobby() {
        presentedPlannedLobby = nil
    }

    func minimizeCoordinatedLobby() {
        guard coordinatedLobbySessionID != nil else {
            return
        }

        isCoordinatedLobbyMinimized = true
    }

    func presentCoordinatedLobby() {
        guard coordinatedLobbySessionID != nil else {
            isCoordinatedLobbyMinimized = false
            return
        }

        isCoordinatedLobbyMinimized = false
    }

    private var workoutLobbyRefreshScope: SocialWorkoutLobbyRefreshScope? {
        guard let session = service.client.auth.currentSession else { return nil }
        return SocialWorkoutLobbyRefreshScope(accountID: session.user.id,
            cacheGeneration: workoutLobbyCacheGeneration, authenticationToken: session.accessToken)
    }

    /// Discover a newly opened start room without refreshing feeds, friends
    /// or challenges. Keep the same authentication-lifetime guard as lobby reads.
    func refreshWorkoutLobbyDiscovery() async throws {
        guard let scope = workoutLobbyRefreshScope else { throw CancellationError() }
        let ticket = workoutLobbyReadOrder.begin()
        async let sessions = service.loadWorkoutSessions()
        async let participants = service.loadWorkoutParticipants()
        let result = try await (sessions, participants)
        guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else {
            throw CancellationError()
        }
        guard workoutLobbyReadOrder.accept(ticket) else { return }
        applyWorkoutSessions(sessions: result.0, participants: result.1, cards: visibleProfiles)
    }

    func refreshWorkoutLobby(
        sessionID: UUID,
        promoteToActive: Bool = true
    ) async throws {
        guard let scope = workoutLobbyRefreshScope else { throw CancellationError() }
        let ticket = workoutLobbyReadOrder.begin()
        let (session, participants) =
            try await service.loadWorkoutLobby(
                sessionID: sessionID
            )
        // Check before touching any published cache. A sign-out/re-login to
        // the same account is also a different authentication lifetime.
        guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else {
            throw CancellationError()
        }

        guard session.id == sessionID, participants.allSatisfy({ $0.sessionID == sessionID }) else {
            throw CancellationError()
        }
        guard workoutLobbyReadOrder.accept(ticket, room: sessionID) else {
            // A later successful read already owns this cache. Callers use
            // the current cache, not the discarded response.
            return
        }

        // Ready lobby checks the server while waiting for both athletes.
        // @Published array mutations used to rebuild Home, Challenge and
        // every Train Together view on EACH poll, even with identical data.
        if let index = workoutSessions.firstIndex(
            where: { $0.id == session.id }
        ) {
            if workoutSessions[index] != session {
                workoutSessions[index] = session
            }
        } else {
            workoutSessions.insert(session, at: 0)
        }

        let existingParticipants = workoutParticipants.filter {
            $0.sessionID == sessionID
        }
        if Set(existingParticipants) != Set(participants) {
            // Assign once rather than removeAll + append (two redraws).
            workoutParticipants =
                workoutParticipants.filter { $0.sessionID != sessionID } +
                participants
        }

        // Reading a historical lobby must never take ownership of the
        // current workout. Explicit start/ready callers keep the old behavior.
        if session.creatorID == currentUserID &&
            (promoteToActive || activeWorkoutSession?.id == session.id) {
            if activeWorkoutSession != session {
                activeWorkoutSession = session
            }
            if activeWorkoutParticipants != participants {
                activeWorkoutParticipants = participants
            }
        }
    }

    @discardableResult
    func markCurrentUserReady(
        sessionID: UUID,
        captureDevice: WorkoutCaptureDevice,
        groupRecipeRevision: Int? = nil
    ) async -> Bool {
        guard let scope = workoutLobbyRefreshScope else { return false }
        let account = scope.accountID
        let shownRevision = groupRecipeRevision ?? workoutSessions.first(where: { $0.id == sessionID })?.invitePayload?.resolvedGroupRecipeRevision
        do {
            try await refreshWorkoutLobby(
                sessionID: sessionID
            )
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled),
                  let live = workoutSessions.first(where: { $0.id == sessionID }),
                  !live.lobbyClosed,
                  WatchSharedLobbyStartPolicy.permitsReady(
                    independent: live.invitePayload?.startIndependently == true,
                    scheduledAt: live.coordinatedStartAt),
                  let participant = workoutParticipants.first(
                    where: { $0.sessionID == sessionID && $0.userID == account }
                  ), (participant.state == .creator || participant.state == .accepted),
                  participant.workoutStartedAt == nil, participant.launchFailedAt == nil
            else { return false }

            if let payload = live.invitePayload, payload.workout.plannedGroupLobbyID == sessionID {
                guard let shownRevision, shownRevision == payload.resolvedGroupRecipeRevision else {
                    errorMessage = ATHLTHLocalization.choose(english: "The workout was updated. Review the latest version before you tap Ready.", norwegian: "Økten er oppdatert. Se gjennom siste versjon før du trykker Klar.")
                    return false
                }
                try await service.setPlannedGroupReady(sessionID: sessionID, revision: shownRevision, captureDevice: captureDevice)
            } else {
                try await service.setWorkoutReady(participantID: participant.id, captureDevice: captureDevice)
            }
            // Keep the recording-device choice made inside the ready
            // lobby for the actual scheduled-workout launch.
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return false }
            if workoutSessions.first(where: { $0.id == sessionID })?
                .creatorID == account {
                creatorCaptureDevices[sessionID] = captureDevice
            }
            try await refreshWorkoutLobby(sessionID: sessionID)
            let expected = captureDevice == .appleWatch ? "apple_watch" : "iphone"
            return scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) && workoutParticipants.contains {
                $0.sessionID == sessionID && $0.userID == account &&
                $0.isReady && $0.captureDevice == expected
            }
        } catch {
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return false }
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Undo Ready without leaving or declining the invitation.
    /// The backend rejects requests once a shared countdown is scheduled.
    @discardableResult
    func unmarkCurrentUserReady(sessionID: UUID) async -> Bool {
        guard let scope = workoutLobbyRefreshScope else { return false }
        let currentUserID = scope.accountID
        errorMessage = nil

        do {
            try await refreshWorkoutLobby(sessionID: sessionID)

            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return false }
            guard let workout = workoutSessions.first(where: { $0.id == sessionID }),
                  workout.status == .active,
                  workout.resolvedWorkoutPhase == .planned,
                  workout.coordinatedStartAt == nil,
                  workout.invitePayload?.startIndependently != true,
                  let participant = workoutParticipants.first(where: {
                      $0.sessionID == sessionID && $0.userID == currentUserID
                  }),
                  (participant.state == .creator || participant.state == .accepted),
                  participant.workoutStartedAt == nil
            else {
                errorMessage = ATHLTHLocalization.choose(
                    english: "Ready can only be undone before the shared start.",
                    norwegian: "Du kan bare angre Klar før fellesstarten."
                )
                return false
            }

            if participant.isReady {
                try await service.unsetWorkoutReady(sessionID: sessionID)
            }

            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return false }
            if workout.creatorID == currentUserID {
                creatorCaptureDevices.removeValue(forKey: sessionID)
                if creatorIndependentStartRequestedID == sessionID {
                    creatorIndependentStartRequestedID = nil
                }
            }
            participantIndependentStartRequestedIDs.remove(sessionID)

            try await refreshWorkoutLobby(sessionID: sessionID)
            return scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled)
        } catch {
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return false }
            errorMessage = error.localizedDescription
            try? await refreshWorkoutLobby(sessionID: sessionID)
            return false
        }
    }

    /// Share only an opt-in arrival label; never access precise location.
    @discardableResult
    func setCurrentWorkoutArrival(
        sessionID: UUID,
        status: SocialWorkoutArrivalStatus?
    ) async -> Bool {
        do {
            try await refreshWorkoutLobby(sessionID: sessionID)
            guard let currentUserID,
                  let workoutSession = workoutSessions.first(where: {
                      $0.id == sessionID
                  }),
                  workoutSession.status == .active,
                  workoutSession.invitePayload?.resolvedParticipationMode == .physical,
                  let participant = workoutParticipants.first(where: {
                      $0.sessionID == sessionID && $0.userID == currentUserID
                  }),
                  (participant.state == .creator || participant.state == .accepted),
                  participant.workoutStartedAt == nil
            else { return false }

            try await service.setWorkoutArrival(
                participantID: participant.id, status: status
            )
            try await refreshWorkoutLobby(sessionID: sessionID)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func scheduleCoordinatedWorkoutStart(
        sessionID: UUID,
        countdownSeconds: TimeInterval = 3
    ) async -> Bool {
        guard let scope = workoutLobbyRefreshScope, let ownUserID = currentUserID, countdownSeconds.isFinite else { return false }

        do {
            try await refreshWorkoutLobby(sessionID: sessionID)
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled),
                  let session = workoutSessions.first(where: { $0.id == sessionID }),
                  session.creatorID == ownUserID,
                  session.acceptsGroupStart,
                  !workoutParticipants.contains(where: { $0.sessionID == sessionID && $0.workoutStartedAt != nil }),
                  let creator = workoutParticipants.first(where: {
                      $0.sessionID == sessionID && $0.userID == ownUserID
                  }),
                  creator.isReady
            else { return false }

            let invitees = workoutParticipants.filter {
                $0.sessionID == sessionID &&
                $0.userID != ownUserID &&
                $0.state != .declined
            }
            guard !invitees.isEmpty,
                  invitees.allSatisfy({
                      $0.state == .accepted && $0.isReady
                  })
            else { return false }

            _ = try await service.scheduleWorkoutStart(
                sessionID: sessionID,
                countdownSeconds: Int(min(10, max(1, countdownSeconds.rounded())))
            )
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return false }
            try await refreshWorkoutLobby(
                sessionID: sessionID
            )
            return true
        } catch {
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return false }
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Switch an already created, in-person lobby to individual starts.
    /// This updates the shared server record, so all members see the same
    /// mode and still publish progress into the same session.
    @discardableResult
    func enableIndependentWorkoutStart(sessionID: UUID) async -> Bool {
        guard let scope = workoutLobbyRefreshScope, let currentUserID,
              let workout = workoutSessions.first(where: { $0.id == sessionID })
                  ?? activeWorkoutSession,
              workout.id == sessionID, !workout.lobbyClosed, workout.coordinatedStartAt == nil,
              workout.creatorID == currentUserID,
              var payload = workout.invitePayload
        else {
            return false
        }

        do {
            if payload.startIndependently != true {
                payload.startIndependently = true
                try await service.enableIndependentWorkoutStart(
                    sessionID: sessionID,
                    invitePayload: payload
                )
                guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return false }
                try await refreshWorkoutLobby(sessionID: sessionID)
            }

            // The database authorizes this specific creator start.
            // Readiness alone never authorizes an exercise recording.
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled),
                  let live = workoutSessions.first(where: { $0.id == sessionID }) ?? activeWorkoutSession,
                  live.id == sessionID, !live.lobbyClosed, live.coordinatedStartAt == nil,
                  live.invitePayload?.startIndependently == true else { return false }
            try await service.scheduleIndependentWorkoutStart(
                sessionID: sessionID
            )
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return false }
            try await refreshWorkoutLobby(sessionID: sessionID)

            // Invited athletes still explicitly start their own recording.
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return false }
            creatorIndependentStartRequestedID = sessionID
            return true
        } catch {
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return false }
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Invited participants wait independently; a creator's local wait
    /// stops when they choose to train separately, without withdrawing
    /// anyone's invitation from the server.
    private func canContinueCreatorWorkoutWait(
        sessionID: UUID
    ) -> Bool {
        guard workoutSessions.first(where: { $0.id == sessionID })?
            .creatorID == currentUserID
        else {
            return true
        }
        return coordinatedLobbySessionID == sessionID
    }

    @discardableResult
    func waitForCoordinatedWorkoutStart(
        sessionID: UUID
    ) async -> Bool {
        while !Task.isCancelled {
            guard canContinueCreatorWorkoutWait(sessionID: sessionID) else {
                return false
            }

            do {
                try await refreshWorkoutLobby(
                    sessionID: sessionID
                )

                guard canContinueCreatorWorkoutWait(sessionID: sessionID) else {
                    return false
                }

                guard let session = workoutSessions.first(
                    where: { $0.id == sessionID }
                ), session.status == .active
                else {
                    if coordinatedLobbySessionID == sessionID {
                        coordinatedLobbySessionID = nil
                        isCoordinatedLobbyMinimized = false
                    }
                    return false
                }

                guard let currentUserID,
                      let currentParticipant =
                        workoutParticipants.first(
                            where: {
                                $0.sessionID == sessionID &&
                                $0.userID == currentUserID
                            }
                        ),
                      (
                        currentParticipant.state == .creator ||
                        currentParticipant.state == .accepted
                      )
                else {
                    if coordinatedLobbySessionID == sessionID {
                        coordinatedLobbySessionID = nil
                        isCoordinatedLobbyMinimized = false
                    }
                    return false
                }

                // A Watch-originated launch may already own this exact session.
                // Never let a second waiting iPhone view start another recorder.
                if watchLobbyLaunchClaims.contains(sessionID) { return false }

                let independent = session.invitePayload?.startIndependently == true
                let explicitStart = session.creatorID == currentUserID
                    ? creatorIndependentStartRequestedID == sessionID
                    : participantIndependentStartRequestedIDs.contains(sessionID)
                if independent, WatchSharedLobbyStartPolicy.permitsRecording(
                    ready: currentParticipant.isReady, independent: true,
                    explicitStart: explicitStart, scheduledAt: session.coordinatedStartAt) {
                    guard currentJoinedWorkoutSessionID == nil, recordingWorkoutSessionID == nil else { return false }
                    currentJoinedWorkoutSessionID =
                        sessionID
                    creatorIndependentStartRequestedID = nil
                    participantIndependentStartRequestedIDs.remove(sessionID)

                    if coordinatedLobbySessionID ==
                        sessionID {
                        coordinatedLobbySessionID = nil
                        isCoordinatedLobbyMinimized = false
                    }

                    return true
                }

                // An independently starting invitee must explicitly press
                // Start; never fall through to the synchronized countdown.
                if !independent, let startAt = session.coordinatedStartAt {
                    let delay = startAt.timeIntervalSinceNow
                    if delay > 0 {
                        try await Task.sleep(
                            for: .milliseconds(
                                Int(delay * 1000)
                            )
                        )
                    }

                    try await refreshWorkoutLobby(sessionID: sessionID)
                    guard canContinueCreatorWorkoutWait(sessionID: sessionID),
                          !watchLobbyLaunchClaims.contains(sessionID),
                          currentJoinedWorkoutSessionID == nil,
                          recordingWorkoutSessionID == nil,
                          let latest = workoutSessions.first(where: { $0.id == sessionID }),
                          latest.status == .active, latest.coordinatedStartAt == startAt,
                          latest.invitePayload?.startIndependently != true,
                          let mine = workoutParticipants.first(where: {
                              $0.sessionID == sessionID && $0.userID == currentUserID
                          }),
                          (mine.state == .creator || mine.state == .accepted),
                          mine.readyAt != nil, mine.workoutStartedAt == nil,
                          mine.launchFailedAt == nil
                    else {
                        return false
                    }

                    currentJoinedWorkoutSessionID =
                        sessionID

                    if coordinatedLobbySessionID == sessionID {
                        coordinatedLobbySessionID = nil
                        isCoordinatedLobbyMinimized = false
                    }
                    return true
                }

                try await Task.sleep(
                    for: .milliseconds(750)
                )
            } catch is CancellationError {
                if coordinatedLobbySessionID == sessionID {
                    coordinatedLobbySessionID = nil
                }
                return false
            } catch {
                errorMessage = error.localizedDescription
                try? await Task.sleep(
                    for: .seconds(1)
                )
            }
        }

        return false
    }

    @discardableResult
    /// Called only by the paired phone's authenticated device-relay consumer.
    /// Reading a lobby or receiving a relay cannot by itself claim a recorder.
    func authorizeRelayedSharedStart(workout: PlannedSession, sourceID: UUID,
                                     lobbyID: UUID?, device: WorkoutCaptureDevice,
                                     ownerID: UUID, routes: [TrainingRoute]) async throws -> PlannedSession {
        func rejection() -> NSError {
            NSError(domain: "ATHLTH.SharedRelay", code: 409,
                userInfo: [NSLocalizedDescriptionKey: ATHLTHLocalization.choose(
                    english: "The shared workout is not approved or ready to start.",
                    norwegian: "Fellesøkten er ikke godkjent eller klar til oppstart.")])
        }
        guard currentUserID == ownerID,
              (workout.sharedSourceSessionID ?? workout.id) == sourceID,
              workout.cancelledAt == nil, !workout.isExplicitRestDay,
              currentJoinedWorkoutSessionID == nil, recordingWorkoutSessionID == nil else { throw rejection() }

        let store = TrainTogetherLiveDraftStore()
        await store.refresh(sourceID)
        // Refresh the exact room before relaxing the approval rule for
        // an independently starting organizer on another device.
        if let lobbyID { try await refreshWorkoutLobby(sessionID: lobbyID, promoteToActive: false) }
        guard currentUserID == ownerID, !Task.isCancelled, store.errorMessage == nil,
              !store.isWithdrawn(sourceID), let draft = store.draft,
              draft.ownerID == ownerID || draft.partnerID == ownerID,
              let approved = store.workout,
              approved.kind == workout.kind,
              try await ATHLTHLobbyPaceGate.load(sourceID) == .ready else { throw rejection() }
        let earlyHost = draft.ownerID == ownerID && draft.ownerApproved &&
            draft.cancelledAt == nil && draft.proposedStart == nil &&
            lobbyID.flatMap { id in workoutSessions.first(where: {
                $0.id == id && $0.creatorID == ownerID && $0.status == .active &&
                $0.invitePayload?.workout.id == sourceID && $0.invitePayload?.startIndependently == true
            }) } != nil
        guard draft.bothApproved || earlyHost else { throw rejection() }

        // Use the approved recipe, with this device's original local session
        // ID and private settings. Personal pace is resolved only on this phone.
        let recipe = TrainTogetherLiveDraftStore.mergingEditorRecipe(approved, into: workout)
        let local = await LobbyPaceGoal.localLaunchWorkout(recipe, userID: ownerID, routes: routes)
        guard currentUserID == ownerID, !Task.isCancelled,
              currentJoinedWorkoutSessionID == nil, recordingWorkoutSessionID == nil else { throw rejection() }
        if let lobbyID {
            try await refreshWorkoutLobby(sessionID: lobbyID, promoteToActive: false)
            guard currentUserID == ownerID, !Task.isCancelled,
                  currentJoinedWorkoutSessionID == nil, recordingWorkoutSessionID == nil,
                  let live = workoutSessions.first(where: { $0.id == lobbyID }),
                  live.status == .active, live.invitePayload?.workout.id == sourceID,
                  let participant = workoutParticipants.first(where: { $0.sessionID == lobbyID && $0.userID == ownerID }),
                  participant.state == .creator || participant.state == .accepted,
                  participant.isReady, participant.workoutStartedAt == nil,
                  participant.workoutFinishedAt == nil, participant.launchFailedAt == nil,
                  participant.captureDevice == (device == .appleWatch ? "apple_watch" : "iphone"),
                  WatchSharedLobbyStartPolicy.permitsRecording(ready: true,
                    independent: live.invitePayload?.startIndependently == true,
                    explicitStart: true, scheduledAt: live.coordinatedStartAt),
                  watchLobbyLaunchClaims.insert(lobbyID).inserted else { throw rejection() }
            currentJoinedWorkoutSessionID = lobbyID
        } else {
            // A separate approved workout may be explicitly started on its
            // own, but a running coordinated lobby cannot be bypassed.
            let sessions = try await service.loadWorkoutSessions()
            guard currentUserID == ownerID, !Task.isCancelled,
                  currentJoinedWorkoutSessionID == nil, recordingWorkoutSessionID == nil,
                  !sessions.contains(where: { $0.status == .active && $0.invitePayload?.workout.id == sourceID }) else { throw rejection() }
        }
        return local
    }

    func confirmCurrentJoinedWorkoutStarted() async -> Bool {
        guard let sessionID =
                currentJoinedWorkoutSessionID,
              let currentUserID
        else {
            return true
        }

        do {
            try await refreshWorkoutLobby(
                sessionID: sessionID
            )

            guard let participant =
                    workoutParticipants.first(
                        where: {
                            $0.sessionID == sessionID &&
                            $0.userID == currentUserID
                        }
                    ),
                  participant.launchFailedAt == nil
            else {
                return false
            }

            if participant.workoutStartedAt == nil {
                try await service
                    .markWorkoutParticipantStarted(
                        participantID:
                            participant.id
                    )
            }

            try? await refreshWorkoutLobby(
                sessionID: sessionID
            )
            return true
        } catch {
            errorMessage =
                error.localizedDescription
            return false
        }
    }

    func markCurrentJoinedWorkoutLaunchFailed() async {
        guard let sessionID =
                currentJoinedWorkoutSessionID,
              let currentUserID
        else {
            return
        }

        do {
            try await refreshWorkoutLobby(
                sessionID: sessionID
            )

            guard let participant =
                    workoutParticipants.first(
                        where: {
                            $0.sessionID == sessionID &&
                            $0.userID == currentUserID
                        }
                    ),
                  participant.workoutStartedAt == nil,
                  participant.launchFailedAt == nil
            else {
                currentJoinedWorkoutSessionID =
                    nil
                return
            }

            try await service
                .markWorkoutParticipantLaunchFailed(
                    participantID:
                        participant.id
                )
            try? await refreshWorkoutLobby(
                sessionID: sessionID
            )
        } catch {
            errorMessage =
                error.localizedDescription
        }

        currentJoinedWorkoutSessionID = nil
    }

    func cancelActiveWorkout(sessionID: UUID? = nil) async {
        guard let targetID = sessionID ?? activeWorkoutSession?.id,
              let target = workoutSessions.first(where: { $0.id == targetID })
                  ?? (activeWorkoutSession?.id == targetID
                      ? activeWorkoutSession : nil),
              target.creatorID == currentUserID,
              target.status == .active
        else {
            return
        }

        do {
            try await service.cancelWorkoutSession(target.id)
            if activeWorkoutSession?.id == target.id {
                activeWorkoutSession = nil
                activeWorkoutParticipants = []
            }
            if coordinatedLobbySessionID == target.id {
                coordinatedLobbySessionID = nil
                isCoordinatedLobbyMinimized = false
            }
            if creatorIndependentStartRequestedID == target.id {
                creatorIndependentStartRequestedID = nil
            }
            creatorCaptureDevices.removeValue(forKey: target.id)
            participantIndependentStartRequestedIDs.remove(target.id)
            if currentJoinedWorkoutSessionID == target.id {
                currentJoinedWorkoutSessionID = nil
            }
            workoutSessions.removeAll { $0.id == target.id }
            workoutParticipants.removeAll { $0.sessionID == target.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func finishActiveWorkout(
        sourceWorkoutID: UUID,
        endedAt: Date,
        completedWorkout: SocialPublishableWorkout? = nil,
        capturedSessionID: UUID? = nil,
        capturedOwnerID: UUID? = nil
    ) async {
        // Only an actually joined workout may be completed. A sent
        // invitation is not evidence that this recording belongs to it.
        // A just-finished workout can repair a missing start receipt.
        // Never infer its identity from a merely pending invitation.
        let target = capturedOwnerID == nil
            ? (currentJoinedWorkoutSessionID ?? recordingWorkoutSessionID)
            : capturedSessionID
        guard let sessionID = target, let currentUserID,
              capturedOwnerID == nil || capturedOwnerID == currentUserID
        else {
            return
        }

        do {
            try await refreshWorkoutLobby(
                sessionID: sessionID, promoteToActive: false
            )

            guard self.currentUserID == currentUserID, !Task.isCancelled else { return }
            guard let session = workoutSessions.first(
                where: { $0.id == sessionID }
            ),
            session.status == .active,
            let participant = workoutParticipants.first(
                where: {
                    $0.sessionID == sessionID &&
                    $0.userID == currentUserID
                }
            )
            else {
                if currentJoinedWorkoutSessionID == sessionID { currentJoinedWorkoutSessionID = nil }
                return
            }

            // A delayed Watch result must not finish a different later workout.
            if let completedWorkout {
                guard let scheduled = session.coordinatedStartAt,
                      completedWorkout.startDate >= scheduled.addingTimeInterval(-120),
                      completedWorkout.endDate >= completedWorkout.startDate,
                      participant.workoutFinishedAt == nil,
                      participant.workoutStartedAt.map({
                          abs($0.timeIntervalSince(completedWorkout.startDate)) <= 600
                      }) ?? true else { return }
            }

            var participantDidStart =
                participant.workoutStartedAt != nil

            // A completed local workout is authoritative evidence that the
            // launch succeeded. Repair a missed social start marker if the
            // network was unavailable immediately after 3-2-1.
            if !participantDidStart,
               participant.readyAt != nil,
               participant.launchFailedAt == nil,
               session.coordinatedStartAt != nil {
                try await service
                    .markWorkoutParticipantStarted(
                        participantID:
                            participant.id
                    )
                participantDidStart = true
            }

            guard participantDidStart else {
                if currentJoinedWorkoutSessionID == sessionID { currentJoinedWorkoutSessionID = nil }
                return
            }

            guard self.currentUserID == currentUserID, !Task.isCancelled else { return }
            if session.creatorID == currentUserID {
                try await service.recordWorkoutSessionSource(
                    sessionID: sessionID,
                    sourceWorkoutID: sourceWorkoutID
                )
            }

            // The new RPC atomically saves the local completed result and
            // marks this participant finished. Older server versions still
            // support the original finish receipt.
            if let completedWorkout {
                do {
                    try await service.finishWorkoutWithResult(sessionID: sessionID, workout: completedWorkout)
                } catch {
                    guard self.currentUserID == currentUserID, !Task.isCancelled else { return }
                    try await refreshWorkoutLobby(sessionID: sessionID, promoteToActive: false)
                    if !workoutParticipants.contains(where: {
                        $0.id == participant.id && $0.workoutFinishedAt != nil
                    }) {
                        try await service.markWorkoutParticipantFinished(participantID: participant.id)
                    }
                }
            } else {
                try await service.markWorkoutParticipantFinished(participantID: participant.id)
            }

            guard self.currentUserID == currentUserID else { return }
            try? await refreshWorkoutLobby(sessionID: sessionID, promoteToActive: false)
            if currentJoinedWorkoutSessionID == sessionID { currentJoinedWorkoutSessionID = nil }

            if activeWorkoutSession?.id == sessionID,
               workoutSessions.first(
                    where: { $0.id == sessionID }
               )?.status != .active {
                activeWorkoutSession = nil
                activeWorkoutParticipants = []
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    func acceptWorkoutInvite(
        _ invite: SocialWorkoutInviteDisplay
    ) async -> Bool {
        await resolveWorkoutInvite(
            invite,
            state: .accepted
        )
    }

    @discardableResult
    func declineWorkoutInvite(
        _ invite: SocialWorkoutInviteDisplay
    ) async -> Bool {
        await resolveWorkoutInvite(
            invite,
            state: .declined
        )
    }

    func withdrawWorkoutParticipant(
        _ participant: SocialWorkoutParticipantRecord
    ) async {
        guard participant.userID != currentUserID,
              participant.workoutStartedAt == nil
        else {
            return
        }

        do {
            try await service.withdrawWorkoutParticipant(
                participantID: participant.id
            )
            try await refreshWorkoutLobby(
                sessionID:
                    participant.sessionID
            )
        } catch {
            errorMessage =
                error.localizedDescription
        }
    }

    /// The athlete confirmed that an own run was a walk.
    func changeOwnRunToWalk(activityID: UUID) async -> Bool {
        guard let owner = currentUserID else { return false }
        errorMessage = nil
        do {
            let updated = try await service.changeOwnRunToWalk(activityID: activityID)
            guard currentUserID == owner else { return false }
            feed = feed.map { $0.id == activityID ? $0.replacingActivity(updated) : $0 }
            ownPublishedWorkouts = ownPublishedWorkouts.map { $0.id == activityID ? $0.replacingActivity(updated) : $0 }
            homeFriendFeed = homeFriendFeed.map { $0.id == activityID ? $0.replacingActivity(updated) : $0 }
            return true
        } catch {
            if currentUserID == owner { errorMessage = error.localizedDescription }
            return false
        }
    }

    func workoutActivity(for workoutID: UUID) async -> SocialActivityRecord? {
        try? await service.workoutActivity(for: workoutID)
    }

    /// A short account-scoped cache avoids re-fetching the same gallery
    /// on every profile visit. Pull-to-refresh still forces a reload.
    func refreshWorkoutMediaIfNeeded(forceRefresh: Bool = false) async {
        guard let userID = currentUserID else { return }
        if !forceRefresh, lastWorkoutMediaUserID == userID,
           let lastWorkoutMediaRefreshAt,
           Date().timeIntervalSince(lastWorkoutMediaRefreshAt) < 180 {
            return
        }
        await refreshWorkoutMedia(for: userID)
    }

    func refreshWorkoutMedia(
        for userID: UUID? = nil
    ) async {
        guard let resolvedUserID = userID ?? currentUserID,
              let viewerID = currentUserID
        else {
            workoutMedia = []
            return
        }

        do {
            let loaded = try await service.loadWorkoutMedia(
                for: resolvedUserID
            )
            // A signed-out or switched account must never receive a stale
            // gallery response from its previous profile session.
            // Allow other athletes' explicitly requested galleries, but
            // never apply a response after the signed-in viewer changes.
            guard currentUserID == viewerID else { return }
            workoutMedia = loaded
            lastWorkoutMediaUserID = resolvedUserID
            lastWorkoutMediaRefreshAt = Date()
        } catch is CancellationError {
            return
        } catch {
            errorMessage =
                error.localizedDescription
        }
    }

    func uploadWorkoutMedia(
        workoutID: UUID,
        jpegData: Data,
        caption: String?
    ) async -> Bool {
        do {
            let media =
                try await service
                    .uploadWorkoutMedia(
                        workoutID: workoutID,
                        jpegData: jpegData,
                        caption: caption
                    )
            workoutMedia.removeAll {
                $0.id == media.id
            }
            workoutMedia.insert(
                media,
                at: 0
            )
            return true
        } catch {
            errorMessage =
                error.localizedDescription
            return false
        }
    }

    func deleteWorkoutMedia(
        _ media: WorkoutMediaRecord
    ) async -> Bool {
        do {
            try await service
                .deleteWorkoutMedia(media)
            workoutMedia.removeAll {
                $0.id == media.id
            }
            return true
        } catch {
            errorMessage =
                error.localizedDescription
            return false
        }
    }

    func workoutAssociatedFriendIDs(for workoutID: UUID) -> Set<UUID> {
        guard let currentUserID,
              let session = workoutSessions.first(where: {
                  $0.creatorID == currentUserID &&
                  $0.sourceWorkoutID == workoutID
              })
        else {
            return []
        }

        return Set(
            workoutParticipants
                .filter {
                    $0.sessionID == session.id &&
                    $0.userID != currentUserID &&
                    ($0.state == .accepted || $0.state == .invited)
                }
                .map(\.userID)
        )
    }

    func saveWorkoutReview(
        _ workout: SocialPublishableWorkout,
        visibility: ProfileVisibility,
        description: String,
        effort: Int,
        friendIDs: Set<UUID>,
        creatorName: String,
        creatorUsername: String?,
        includeHealthData: Bool = false,
        pulseSamples: [ATHLTHRunningHeartRatePoint] = [],
        maximumHeartRateBPM: Double? = nil
    ) async -> Bool {
        guard let currentUserID else { return false }

        errorMessage = nil

        do {
            var linkedSession = workoutSessions.first {
                $0.creatorID == currentUserID &&
                $0.sourceWorkoutID == workout.id
            }

            let selectedFriends = trainingPartners.filter {
                friendIDs.contains($0.userID)
            }

            if linkedSession == nil && !selectedFriends.isEmpty {
                linkedSession = try await service.createCompletedWorkoutSession(
                    workout: workout,
                    creatorName: creatorName,
                    creatorUsername: creatorUsername,
                    friends: selectedFriends
                )
                await refresh()
            } else if let linkedSession {
                let existingIDs = Set(
                    workoutParticipants
                        .filter { $0.sessionID == linkedSession.id }
                        .map(\.userID)
                )
                let newFriends = selectedFriends.filter {
                    !existingIDs.contains($0.userID)
                }

                if !newFriends.isEmpty {
                    try await service.addWorkoutParticipants(
                        sessionID: linkedSession.id,
                        friends: newFriends,
                        creatorID: currentUserID
                    )
                    await refresh()
                }
            }

            let resolvedSession = workoutSessions.first {
                $0.creatorID == currentUserID &&
                $0.sourceWorkoutID == workout.id
            } ?? linkedSession

            let acceptedPartners: [SocialWorkoutParticipantRecord]
            if let resolvedSession {
                acceptedPartners = workoutParticipants.filter {
                    $0.sessionID == resolvedSession.id &&
                    $0.userID != currentUserID &&
                    $0.state == .accepted
                }
            } else {
                acceptedPartners = []
            }

            var metadata: [String: String] = [
                "workout_id": workout.id.uuidString,
                "kind": workout.activity.rawValue,
                "source": workout.source,
                "effort": "\(max(1, min(effort, 10)))"
            ]
            Self.enrichWorkoutActivityMetadata(
                &metadata,
                workout: workout,
                includeHealthData: false
            )
            metadata["share_health_data"] = "false"

            let cleanDescription = description
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if !cleanDescription.isEmpty {
                metadata["caption"] = cleanDescription
            }

            if !acceptedPartners.isEmpty {
                metadata["with_names"] = acceptedPartners
                    .map(\.displayNameSnapshot)
                    .joined(separator: ", ")
                metadata["with_count"] = "\(acceptedPartners.count)"
            }

            if !selectedFriends.isEmpty {
                metadata["partner_count_selected"] = "\(selectedFriends.count)"
            }

            try await service.publishWorkoutActivity(
                eventKey: "workout-\(workout.id.uuidString)",
                title: workout.feedTitle,
                subtitle: workout.summaryText,
                metadata: metadata,
                visibility: visibility,
                workoutSessionID: resolvedSession?.id
            )

            homeFriendFeedRefreshedAt = nil
            if ownPublishedWorkoutsOwner == currentUserID { await refreshOwnPublishedWorkouts() }
            feed = scopedFeed(try await service.loadFeed())
            if homeFriendFeedOwner == currentUserID { await refreshHomeFriendFeed(force: true) }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func publishWorkout(
        _ workout: SocialPublishableWorkout,
        visibility: ProfileVisibility,
        caption: String? = nil,
        routePreview: [RouteCoordinate] = [],
        hideRouteStartAndEnd: Bool = true,
        includeHealthData: Bool = false,
        pulseSamples: [ATHLTHRunningHeartRatePoint] = [],
        maximumHeartRateBPM: Double? = nil
    ) async -> Bool {
        errorMessage = nil

        do {
            let linkedSession = workoutSessions.first {
                $0.creatorID == currentUserID &&
                $0.sourceWorkoutID == workout.id
            }

            let acceptedPartners: [SocialWorkoutParticipantRecord]
            if let linkedSession {
                acceptedPartners = workoutParticipants.filter {
                    $0.sessionID == linkedSession.id &&
                    $0.userID != currentUserID &&
                    $0.state == .accepted
                }
            } else {
                acceptedPartners = []
            }

            var metadata: [String: String] = [
                "workout_id": workout.id.uuidString,
                "kind": workout.activity.rawValue,
                "source": workout.source
            ]
            Self.enrichWorkoutActivityMetadata(
                &metadata,
                workout: workout,
                includeHealthData: false
            )
            metadata["share_health_data"] = "false"
            metadata["hide_route_start_end"] = String(hideRouteStartAndEnd)
            if let preview = WorkoutRouteSharing.encode(routePreview) {
                metadata["route_preview"] = preview
            }

            if !acceptedPartners.isEmpty {
                metadata["with_names"] = acceptedPartners
                    .map(\.displayNameSnapshot)
                    .joined(separator: ", ")
                metadata["with_count"] = "\(acceptedPartners.count)"
            }

            let cleanCaption = caption?
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if let cleanCaption, !cleanCaption.isEmpty {
                metadata["caption"] = cleanCaption
            }

            try await service.publishWorkoutActivity(
                eventKey: "workout-\(workout.id.uuidString)",
                title: workout.feedTitle,
                subtitle: workout.summaryText,
                metadata: metadata,
                visibility: visibility,
                workoutSessionID: linkedSession?.id
            )

            homeFriendFeedRefreshedAt = nil
            if ownPublishedWorkoutsOwner == currentUserID { await refreshOwnPublishedWorkouts() }
            feed = scopedFeed(try await service.loadFeed())
            if homeFriendFeedOwner == currentUserID { await refreshHomeFriendFeed(force: true) }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func isWorkoutPublished(_ workoutID: UUID) async -> Bool {
        (try? await service.isActivityPublished(
            eventKey: "workout-\(workoutID.uuidString)"
        )) ?? false
    }

    func deleteWorkoutActivities(
        matching workoutIDs: Set<UUID>
    ) async {
        guard !workoutIDs.isEmpty,
              let currentUserID
        else {
            return
        }

        let normalizedIDs =
            Set(
                workoutIDs.map {
                    $0.uuidString.lowercased()
                }
            )

        let ownedMatches =
            Dictionary((feed + ownPublishedWorkouts + homeFriendFeed).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }).values.filter { item in
                guard item.activity.actorID == currentUserID,
                      item.activity.kind == "workout"
                else {
                    return false
                }

                if let metadataID =
                        item.activity
                            .metadata?["workout_id"]?
                            .lowercased(),
                   normalizedIDs.contains(metadataID) {
                    return true
                }

                guard let eventKey =
                        item.activity
                            .eventKey?
                            .lowercased()
                else {
                    return false
                }

                return normalizedIDs.contains {
                    eventKey == "workout-\($0)" ||
                    eventKey == "strength-workout-\($0)"
                }
            }

        guard !ownedMatches.isEmpty else {
            return
        }

        errorMessage = nil

        do {
            for item in ownedMatches {
                try await service.deleteActivity(
                    item.activity.id
                )
            }

            feed.removeAll { item in
                ownedMatches.contains {
                    $0.id == item.id
                }
            }
            ownPublishedWorkouts.removeAll { item in ownedMatches.contains { $0.id == item.id } }
            homeFriendFeed.removeAll { item in ownedMatches.contains { $0.id == item.id } }
            homeFriendFeedRefreshedAt = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func syncChallenges(_ challengeStore: ChallengeStore) async {
        guard let currentUserID =
                service.currentUserID
        else {
            return
        }

        guard challengeStore.accountID == currentUserID else { return }
        // Cancelled challenges are intentionally retained so both parties
        // continue to see the cancelled status on their invitations.
        for challenge in challengeStore.challenges {
            guard service.currentUserID == currentUserID, challengeStore.accountID == currentUserID, !Task.isCancelled else { return }
            do {
                if challenge.status == .cancelled {
                    continue
                }

                try await service.syncChallenge(
                    challenge
                )
            } catch {
                guard service.currentUserID == currentUserID, challengeStore.accountID == currentUserID, !Task.isCancelled else { return }
                let description =
                    error.localizedDescription

                if description
                    .localizedCaseInsensitiveContains(
                        "challenge has been deleted"
                    ) {
                    challengeStore.remove(
                        challenge.id
                    )
                    continue
                }

                errorMessage =
                    description
            }
        }
    }

    @discardableResult
    func joinPublicChallenge(
        _ challengeID: UUID
    ) async -> Bool {
        guard service.currentUserID != nil else {
            errorMessage =
                ATHLTHLocalization.choose(english: "Sign in to use ATHLTH social features.", norwegian: "Logg inn for å bruke de sosiale funksjonene i ATHLTH.")
            return false
        }

        do {
            try await service
                .joinPublicChallenge(
                    challengeID
                )
            return true
        } catch {
            errorMessage =
                error.localizedDescription
            return false
        }
    }

    private var challengeInvitationResponsesInFlight: Set<UUID> = []

    func respondToChallengeInvitation(challengeID: UUID, participantID: UUID,
                                      accept: Bool, challengeStore: ChallengeStore) async throws {
        guard let owner = service.currentUserID,
              let challenge = challengeStore.challenge(id: challengeID),
              challenge.participants.contains(where: { $0.id == participantID && $0.userID == owner }),
              challengeInvitationResponsesInFlight.insert(participantID).inserted else { throw CancellationError() }
        defer { challengeInvitationResponsesInFlight.remove(participantID) }
        let desired: ChallengeParticipantState = accept ? .accepted : .declined
        let confirmed = try await service.respondToChallengeInvitation(
            challengeID: challengeID, participantID: participantID, desired: desired)
        guard service.currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
        // Reconcile the actual server state, including a response on a
        // different device. Never overwrite it with an optimistic rollback.
        challengeStore.setParticipantState(challengeID: challengeID,
                                            participantID: participantID, state: confirmed)
        if confirmed != .invited {
            await markChallengeInviteRead(challengeID: challengeID)
        }
        guard confirmed == desired else {
            throw NSError(domain: "ATHLTH.Invitation", code: 2, userInfo: [
                NSLocalizedDescriptionKey: ATHLTHLocalization.choose(english: "The invitation status has changed.", norwegian: "Invitasjonsstatus er endret.")
            ])
        }
    }

    @discardableResult
    func syncChallenge(
        _ challenge: ATHLTHChallenge
    ) async -> Bool {
        guard service.currentUserID != nil else {
            errorMessage =
                ATHLTHLocalization.choose(english: "Sign in to use ATHLTH social features.", norwegian: "Logg inn for å bruke de sosiale funksjonene i ATHLTH.")
            return false
        }

        do {
            try await service.syncChallenge(
                challenge
            )
            return true
        } catch {
            errorMessage =
                error.localizedDescription
            return false
        }
    }

    @discardableResult
    func cancelChallenge(
        challengeID: UUID
    ) async -> Bool {
        guard service.currentUserID != nil else {
            errorMessage = ATHLTHLocalization.choose(
                english: "Sign in to cancel the challenge.",
                norwegian: "Logg inn for å avlyse utfordringen."
            )
            return false
        }
        do {
            try await service.cancelChallenge(challengeID)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func deleteChallenge(
        challengeID: UUID
    ) async -> Bool {
        guard service.currentUserID != nil else {
            errorMessage =
                ATHLTHLocalization.choose(english: "Sign in to use ATHLTH social features.", norwegian: "Logg inn for å bruke de sosiale funksjonene i ATHLTH.")
            return false
        }

        do {
            try await service.deleteChallenge(
                challengeID:
                    challengeID
            )
            await refresh()
            return true
        } catch {
            errorMessage =
                error.localizedDescription
            return false
        }
    }

    @discardableResult
    func withdrawChallengeInvite(
        participantID: UUID
    ) async -> Bool {
        guard service.currentUserID != nil else {
            errorMessage =
                ATHLTHLocalization.choose(english: "Sign in to use ATHLTH social features.", norwegian: "Logg inn for å bruke de sosiale funksjonene i ATHLTH.")
            return false
        }

        do {
            try await service
                .withdrawChallengeInvite(
                    participantID:
                        participantID
                )
            await refresh()
            return true
        } catch {
            errorMessage =
                error.localizedDescription
            return false
        }
    }

    func uploadChallengeCover(
        challengeID: UUID,
        jpegData: Data
    ) async -> String? {
        do {
            return try await service.uploadChallengeCover(
                challengeID: challengeID,
                jpegData: jpegData
            )
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func removeChallengeCover(
        challengeID: UUID
    ) async {
        do {
            try await service.removeChallengeCover(
                challengeID: challengeID
            )
        } catch {
            // Best-effort cleanup only. A failed delete must not block
            // challenge creation/retry.
        }
    }

    func publishStrengthWorkout(
        _ workout: StrengthWorkoutLog,
        visibility: ProfileVisibility = .friends
    ) async {
        guard let endedAt = workout.endedAt,
              endedAt >= activationDate,
              let userID = currentUserID,
              FriendFeedSharingPreference.isEnabled(userID: userID),
              privacy?.shareRecentActivity == true,
              let configuredVisibility = privacy.flatMap({
                  ProfileVisibility(rawValue: $0.recentActivityVisibility)
              }),
              configuredVisibility != .privateOnly
        else {
            return
        }

        let volume = workout.totalVolumeKilograms > 0
            ? String(format: "%.0f kg volume", workout.totalVolumeKilograms)
            : "\(workout.totalCompletedSets) sets"

        let performedExercises =
            workout.exercises.filter {
                $0.isCompleted ||
                $0.sets.contains(
                    where: {
                        $0.isCompleted
                    }
                )
            }

        var muscleGroups: [String] = []
        for raw in performedExercises.flatMap({
            $0.exercise.primaryMuscles +
            ($0.exercise.secondaryMuscles ?? [])
        }) {
            let value =
                raw.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

            guard !value.isEmpty,
                  !muscleGroups.contains(
                    where: {
                        $0.caseInsensitiveCompare(
                            value
                        ) == .orderedSame
                    }
                  )
            else {
                continue
            }

            muscleGroups.append(value)
        }

        if muscleGroups.isEmpty {
            for exercise in performedExercises {
                for region in
                    StrengthMuscleResolver
                        .fallbackRegions(
                            forExerciseName:
                                exercise
                                    .exercise
                                    .name
                        ) {
                    let value =
                        region.title

                    if !muscleGroups
                        .contains(
                            where: {
                                $0.caseInsensitiveCompare(
                                    value
                                ) ==
                                    .orderedSame
                            }
                        ) {
                        muscleGroups.append(
                            value
                        )
                    }
                }
            }
        }

        var metadata: [String: String] = [
            "workout_id": workout.id.uuidString,
            "kind": "strength",
            "duration_seconds": String(
                max(
                    endedAt.timeIntervalSince(
                        workout.startedAt
                    ),
                    0
                )
            ),
            "exercise_count":
                String(
                    performedExercises.count
                )
        ]

        if workout.totalVolumeKilograms > 0 {
            metadata["volume_kg"] =
                String(
                    workout.totalVolumeKilograms
                )
        }

        if !muscleGroups.isEmpty {
            metadata["muscle_groups"] =
                muscleGroups
                    .prefix(8)
                    .joined(
                        separator: "|"
                    )
        }

        do {
            try await service.publishActivity(
                eventKey: "strength-workout-\(workout.id.uuidString)",
                kind: "workout",
                title: workout.title,
                subtitle: volume,
                metadata: metadata,
                visibility: .friends
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func publishWorkout(
        result: WatchWorkoutResult,
        visibility: ProfileVisibility = .friends
    ) async {
        guard result.endedAt >= activationDate,
              let userID = currentUserID,
              FriendFeedSharingPreference.isEnabled(userID: userID),
              privacy?.shareRecentActivity == true,
              let configuredVisibility = privacy.flatMap({
                  ProfileVisibility(rawValue: $0.recentActivityVisibility)
              }),
              configuredVisibility != .privateOnly
        else {
            return
        }

        let distance: String
        if result.distanceMeters > 0 {
            distance = String(format: "%.2f km", result.distanceMeters / 1_000)
        } else {
            distance = Self.durationText(result.duration)
        }

        var workout = SocialPublishableWorkout(watchResult: result)
        let categories = ATHLTHSportCategory.load(userID: userID)
        if let category = categories[workout.id.uuidString] ?? categories[result.id.uuidString] {
            workout = workout.categorizedSport(category)
        }
        var metadata: [String: String] = [
            "workout_id": result.id.uuidString,
            "kind": result.kind.rawValue,
            "distance_meters": String(max(result.distanceMeters, 0)),
            "duration_seconds": String(max(result.duration, 0))
        ]
        if workout.isSports {
            metadata["activity_subtype"] = "sports"
            if let category = workout.sportCategory { metadata["sport_category"] = category.rawValue }
            if let name = workout.sportName { metadata["sport_name"] = name }
        }

        do {
            try await service.publishActivity(
                eventKey: "workout-\(result.id.uuidString)",
                kind: "workout",
                title: workout.feedTitle,
                subtitle: distance,
                metadata: metadata,
                visibility: .friends
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func publishRunningPersonalRecords(
        _ records: [HealthPersonalRecord],
        visibility: ProfileVisibility = .friends
    ) async {
        guard let scope = workoutLobbyRefreshScope else { return }
        guard let configuredVisibility = privacy.flatMap({
            ProfileVisibility(rawValue: $0.runningPRsVisibility)
        }),
        configuredVisibility != .privateOnly
        else {
            return
        }

        for record in records
        where record.date >= activationDate &&
              record.kind.isRunningRecord {
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return }
            do {
                try await service.publishActivity(
                    eventKey:
                        "running-pr-\(record.kind.rawValue)-" +
                        "\(Int(record.date.timeIntervalSince1970))-" +
                        "\(Int(record.value.rounded()))",
                    kind: "personal_record",
                    title: "New \(record.kind.title)",
                    subtitle: record.formattedValue,
                    metadata: [
                        "record_kind": record.kind.rawValue,
                        "pr_type": "running",
                        "verification": "apple_health",
                        "value": String(record.value)
                    ],
                    visibility: configuredVisibility
                )
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        if !records.isEmpty, scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled),
           let refreshedFeed = try? await service.loadFeed(),
           scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) {
            feed = scopedFeed(refreshedFeed)
        }
    }

    func publishStrengthRepPersonalRecords(
        _ records: [StrengthRepPersonalRecord],
        visibility: ProfileVisibility = .friends
    ) async {
        guard let scope = workoutLobbyRefreshScope else { return }
        guard let configuredVisibility = privacy.flatMap({
            ProfileVisibility(rawValue: $0.strengthPRsVisibility)
        }),
        configuredVisibility != .privateOnly
        else {
            return
        }

        for record in records where record.date >= activationDate {
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return }
            do {
                try await service.publishActivity(
                    eventKey:
                        "strength-rep-pr-" +
                        "\(record.sourceWorkoutID.uuidString)-" +
                        "\(record.reps)-" +
                        "\(Int((record.weightKilograms * 10).rounded()))",
                    kind: "personal_record",
                    title: "New \(record.reps)-rep PR · \(record.exerciseName)",
                    subtitle: record.value,
                    metadata: [
                        "exercise": record.exerciseName,
                        "reps": String(record.reps),
                        "weight_kg": String(record.weightKilograms),
                        "pr_type": "strength",
                        "verification": "manual",
                        "source_workout_id": record.sourceWorkoutID.uuidString
                    ],
                    visibility: configuredVisibility
                )
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        if !records.isEmpty, scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled),
           let refreshedFeed = try? await service.loadFeed(),
           scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) {
            feed = scopedFeed(refreshedFeed)
        }
    }

    func publishTrophyUnlocks(
        _ unlocks: [TrophyUnlockRecord],
        visibility: ProfileVisibility = .friends
    ) async {
        guard let configuredVisibility = privacy.flatMap({
            ProfileVisibility(rawValue: $0.trophyCabinetVisibility)
        }),
        configuredVisibility != .privateOnly
        else {
            return
        }

        for unlock in unlocks where unlock.unlockedAt >= activationDate && !unlock.isPrivateGoalAward {
            do {
                try await service.publishActivity(
                    eventKey: "trophy-\(unlock.stageKey)",
                    kind: "trophy",
                    title: "Unlocked \(unlock.title)",
                    subtitle: unlock.stageTitle,
                    metadata: [
                        "trophy_id": unlock.trophyID,
                        "rarity": unlock.rarity.title
                    ],
                    visibility: configuredVisibility
                )
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    @discardableResult
    func shareTrophyUnlock(
        _ unlock: TrophyUnlockRecord
    ) async -> Bool {
        guard !unlock.isPrivateGoalAward else { return false }
        errorMessage = nil

        do {
            let settings: SocialPrivacySettings
            if let privacy {
                settings = privacy
            } else {
                settings = try await service.loadPrivacySettings()
                self.privacy = settings
            }

            guard let configuredVisibility =
                    ProfileVisibility(
                        rawValue:
                            settings.trophyCabinetVisibility
                    ),
                  configuredVisibility != .privateOnly
            else {
                errorMessage =
                    ATHLTHLocalization.choose(english: "Trophy sharing is disabled in your profile privacy settings.", norwegian: "Deling av trofeer er slått av under personvern for profilen.")
                return false
            }

            try await service.publishActivity(
                eventKey: "trophy-\(unlock.stageKey)",
                kind: "trophy",
                title: "Unlocked \(unlock.title)",
                subtitle: unlock.stageTitle,
                metadata: [
                    "trophy_id": unlock.trophyID,
                    "rarity": unlock.rarity.title
                ],
                visibility: configuredVisibility
            )

            if let refreshed =
                    try? await service.loadFeed() {
                feed = scopedFeed(refreshed)
            }

            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    // Creating or accepting a challenge must never publish a feed item.
    // Explicit publication is available only for completed results.
    func publishChallenges(
        _ challenges: [ATHLTHChallenge],
        visibility: ProfileVisibility = .friends
    ) async {
        // Deliberately no-op; retained to avoid changing existing callers.
    }

    /// Only a user-confirmed, completed attempt may enter the activity log.
    /// Creating, accepting or negotiating a challenge never invokes this.
    @discardableResult
    func publishCompletedChallengeResult(
        _ challenge: ATHLTHChallenge,
        attempt: ChallengeAttempt,
        visibility: ProfileVisibility
    ) async -> Bool {
        guard let currentUserID,
              attempt.userID == currentUserID,
              attempt.isEligible,
              challenge.participants.contains(where: {
                  $0.userID == currentUserID
              })
        else { return false }

        errorMessage = nil
        do {
            var metadata: [String: String] = [
                "challenge_id": challenge.id.uuidString,
                "sport": challenge.sport.rawValue,
                "source": "athlth_challenge_result",
                "score": String(attempt.score),
                "verification": attempt.verification.rawValue
            ]
            if let workoutID = attempt.sourceWorkoutID {
                metadata["workout_id"] = workoutID.uuidString
            }

            try await service.publishActivity(
                eventKey: "challenge-\(challenge.id.uuidString)-result-\(currentUserID.uuidString)",
                kind: "workout",
                title: ATHLTHLocalization.choose(
                    english: "Challenge workout completed",
                    norwegian: "Treningsutfordring fullført"
                ),
                subtitle: "\(challenge.title) · \(attempt.detail)",
                metadata: metadata,
                visibility: visibility
            )
            if let loaded = try? await service.loadFeed() {
                feed = scopedFeed(loaded)
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func shareChallengeToCommunity(
        _ challenge: ATHLTHChallenge
    ) async -> Bool {
        do {
            var metadata: [String: String] = [
                "challenge_id": challenge.id.uuidString,
                "sport": challenge.sport.rawValue,
                "starts_at": ISO8601DateFormatter()
                    .string(from: challenge.rules.startsAt)
            ]

            if let summary = challenge.rules.summary,
               !summary.isEmpty {
                metadata["summary"] = summary
            }

            if let artwork = challenge.rules.coverArtworkName,
               !artwork.isEmpty {
                metadata["cover_artwork"] = artwork
            }

            if let imageURL = challenge.rules.coverImageURL,
               !imageURL.isEmpty {
                metadata["cover_image_url"] = imageURL
            }

            try await service.publishActivity(
                eventKey: "challenge-\(challenge.id.uuidString)-created",
                kind: "challenge",
                title: "Shared a challenge",
                subtitle: challenge.title,
                metadata: metadata,
                visibility: challenge.visibility
            )

            if let refreshed = try? await service.loadFeed() {
                feed = scopedFeed(refreshed)
            }

            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func shareCommunityEvent(
        id: UUID,
        title: String,
        activityType: CommunityEventActivity,
        startsAt: Date,
        meetingName: String,
        visibility: ProfileVisibility,
        coverArtworkName: String? = nil,
        coverImageURL: String? = nil
    ) async -> Bool {
        var metadata: [String: String] = [
            "event_id": id.uuidString,
            "activity_type":
                activityType.rawValue,
            "starts_at":
                ISO8601DateFormatter()
                    .string(from: startsAt)
        ]

        let cleanMeeting =
            meetingName.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
        if !cleanMeeting.isEmpty {
            metadata["meeting_name"] =
                cleanMeeting
        }

        if let coverArtworkName,
           !coverArtworkName.isEmpty {
            metadata["cover_artwork"] =
                coverArtworkName
        }

        if let coverImageURL,
           !coverImageURL.isEmpty {
            metadata["cover_image_url"] =
                coverImageURL
        }

        do {
            try await service.publishActivity(
                eventKey:
                    "event-\(id.uuidString)-shared",
                kind: "event",
                title: "Shared an event",
                subtitle: title,
                metadata: metadata,
                visibility: visibility
            )

            if let refreshed =
                try? await service
                    .loadFeed() {
                feed =
                    scopedFeed(
                        refreshed
                    )
            }

            return true
        } catch {
            errorMessage =
                error.localizedDescription
            return false
        }
    }

    func markTournamentInboxRead(_ tournamentID: UUID) async {
        guard inboxEvents.contains(where: {
            $0.entityType == "athlth_tournament" &&
            $0.entityID == tournamentID && $0.readAt == nil
        }) else { return }
        do {
            try await service.markTournamentInboxEventsRead(tournamentID)
            inboxEvents = try await service.loadInboxEvents()
            syncApplicationIconBadge()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func markBackendInboxRead(_ eventID: UUID) async {
        do {
            try await service.markInboxEventRead(eventID)
            inboxEvents = try await service.loadInboxEvents()
            syncApplicationIconBadge()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func markChallengeEventsRead(
        from actorID: UUID
    ) async {
        let challengeKinds:
            Set<String> = [
                "challenge_invite",
                "challenge_result",
                "challenge_accepted",
                "challenge_declined",
                "challenge_withdrawn"
            ]

        let matching =
            inboxEvents.filter {
                $0.actorID == actorID &&
                challengeKinds.contains(
                    $0.kind
                ) &&
                $0.readAt == nil
            }

        guard !matching.isEmpty else {
            return
        }

        do {
            for event in matching {
                try await service
                    .markInboxEventRead(
                        event.id
                    )
            }

            inboxEvents =
                try await service
                    .loadInboxEvents()
            syncApplicationIconBadge()
        } catch {
            errorMessage =
                error.localizedDescription
        }
    }

    func markChallengeInviteRead(
        challengeID: UUID
    ) async {
        let matching = inboxEvents.filter {
            $0.kind == "challenge_invite" &&
            $0.entityID == challengeID &&
            $0.readAt == nil
        }

        guard !matching.isEmpty else {
            return
        }

        do {
            for event in matching {
                try await service
                    .markInboxEventRead(
                        event.id
                    )
            }

            inboxEvents =
                try await service
                    .loadInboxEvents()
            syncApplicationIconBadge()
        } catch {
            errorMessage =
                error.localizedDescription
        }
    }

    func markNotificationCenterInboxRead()
        async {
        let matching =
            inboxEvents.filter {
                $0.readAt == nil &&
                !isMessageInboxOwned(
                    $0
                )
            }

        guard !matching.isEmpty else {
            syncApplicationIconBadge()
            return
        }

        do {
            for event in matching {
                try await service
                    .markInboxEventRead(
                        event.id
                    )
            }

            inboxEvents =
                try await service
                    .loadInboxEvents()
            syncApplicationIconBadge()
        } catch {
            errorMessage =
                error.localizedDescription
        }
    }

    private func isMessageInboxOwned(
        _ event: SocialInboxEvent
    ) -> Bool {
        switch event.kind
            .lowercased() {
        case "message",
             "message_request",
             "message_request_accepted",
             "workout_invite":
            return true
        default:
            return false
        }
    }

    private func syncApplicationIconBadge() {
        // ProductRootTabView owns the app-icon badge because only the root
        // sees every user-visible source (bell, messages and workout imports).
        // Keeping badge writes centralized prevents a stale backend inbox row
        // from overwriting the zero badge shown by the in-app surfaces.
    }

    private func resolveWorkoutInvite(
        _ invite: SocialWorkoutInviteDisplay,
        state: SocialWorkoutParticipantState
    ) async -> Bool {
        let id = invite.participant.id
        guard let scope = workoutLobbyRefreshScope, scope.accountID == invite.participant.userID,
              pendingInviteResponses.insert(id).inserted else { return false }
        defer { if scope.cacheGeneration == workoutLobbyCacheGeneration { pendingInviteResponses.remove(id) } }
        errorMessage = nil

        do {
            // Update both Inbox and Train Together as soon as the backend
            // confirms the same participant ID. Never create another invite.
            try await service.respondToWorkoutInvite(
                participantID: invite.participant.id,
                state: state
            )
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: false) else { return false }
            let ticket = workoutLobbyReadOrder.begin()
            _ = workoutLobbyReadOrder.accept(ticket, room: invite.session.id)
            workoutParticipants = workoutParticipants.map { record in
                guard record.id == invite.participant.id else { return record }
                var updated = record
                updated.state = state
                return updated
            }
            if state == .declined {
                workoutInvites.removeAll {
                    $0.participant.id == invite.participant.id
                }
            } else {
                workoutInvites = workoutInvites.map { current in
                    guard current.participant.id == invite.participant.id else {
                        return current
                    }
                    var updated = current.participant
                    updated.state = state
                    return SocialWorkoutInviteDisplay(
                        session: current.session,
                        participant: updated,
                        creator: current.creator
                    )
                }
            }
            // Resolve only this invitation's backend inbox event, without
            // marking unrelated messages, challenges or notifications read.
            for event in inboxEvents where
                event.kind == "workout_invite" &&
                event.entityID == invite.session.id &&
                event.readAt == nil {
                guard scope.permits(workoutLobbyRefreshScope, isCancelled: false) else { return false }
                try? await service.markInboxEventRead(event.id)
            }
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: false) else { return false }
            await refresh()
            return scope.permits(workoutLobbyRefreshScope, isCancelled: false)
        } catch {
            guard scope.permits(workoutLobbyRefreshScope, isCancelled: Task.isCancelled) else { return false }
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func applyWorkoutSessions(
        sessions: [SocialWorkoutSessionRecord],
        participants: [SocialWorkoutParticipantRecord],
        cards: [SocialProfileCard]
    ) {
        if workoutSessions != sessions {
            workoutSessions = sessions
        }
        if workoutParticipants !=
            participants {
            workoutParticipants =
                participants
        }

        guard let currentUserID else {
            if !workoutInvites.isEmpty {
                workoutInvites = []
            }
            if activeWorkoutSession != nil {
                activeWorkoutSession = nil
            }
            if !activeWorkoutParticipants.isEmpty {
                activeWorkoutParticipants = []
            }
            return
        }

        let cardsByID = Dictionary(
            cards.map { ($0.userID, $0) }, uniquingKeysWith: { first, _ in first }
        )
        let sessionsByID = Dictionary(
            sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }
        )

        let refreshedWorkoutInvites:
            [SocialWorkoutInviteDisplay] =
            participants
                .filter {
                    $0.userID == currentUserID &&
                    (
                        $0.state == .invited ||
                        (
                            $0.state == .accepted &&
                            $0.workoutStartedAt == nil &&
                            $0.launchFailedAt == nil
                        )
                    )
                }
                .compactMap { participant in
                    guard let session =
                            sessionsByID[
                                participant.sessionID
                            ],
                          session.status == .active
                    else {
                        return nil
                    }

                    return SocialWorkoutInviteDisplay(
                        session: session,
                        participant: participant,
                        creator:
                            cardsByID[
                                session.creatorID
                            ]
                    )
                }
                .sorted { lhs, rhs in
                    lhs.session.createdAt >
                        rhs.session.createdAt
                }

        if workoutInvites !=
            refreshedWorkoutInvites {
            workoutInvites =
                refreshedWorkoutInvites
        }

        let refreshedActiveWorkoutSession =
            sessions
            .filter { candidate in
                guard candidate.creatorID == currentUserID,
                      candidate.status == .active,
                      candidate.invitePayload?.workout.plannedGroupLobbyID == nil ||
                        candidate.id == coordinatedLobbySessionID ||
                        candidate.id == currentJoinedWorkoutSessionID ||
                        candidate.coordinatedStartAt != nil
                else {
                    return false
                }

                let ownParticipant =
                    participants.first {
                        $0.sessionID == candidate.id &&
                        $0.userID == currentUserID
                    }

                return ownParticipant?.workoutFinishedAt == nil &&
                    ownParticipant?.launchFailedAt == nil
            }
            .sorted {
                $0.createdAt >
                    $1.createdAt
            }
            .first

        if activeWorkoutSession !=
            refreshedActiveWorkoutSession {
            activeWorkoutSession =
                refreshedActiveWorkoutSession
        }

        let refreshedActiveParticipants:
            [SocialWorkoutParticipantRecord]
        if let refreshedActiveWorkoutSession {
            refreshedActiveParticipants =
                participants
                    .filter {
                        $0.sessionID ==
                            refreshedActiveWorkoutSession
                                .id
                    }
                    .sorted { lhs, rhs in
                        if lhs.state == .creator {
                            return true
                        }
                        if rhs.state == .creator {
                            return false
                        }
                        return lhs
                            .displayNameSnapshot <
                            rhs
                            .displayNameSnapshot
                    }
        } else {
            refreshedActiveParticipants = []
        }

        if activeWorkoutParticipants !=
            refreshedActiveParticipants {
            activeWorkoutParticipants =
                refreshedActiveParticipants
        }
    }

    private func resolve(
        _ request: SocialFriendRequestDisplay,
        status: SocialFriendRequestState
    ) async {
        errorMessage = nil

        do {
            try await service.respondToFriendRequest(
                requestID: request.id,
                status: status
            )
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applyRelationships(
        cards: [SocialProfileCard],
        requests: [SocialFriendRequestRecord]
    ) {
        guard let currentUserID else {
            if !incomingRequests.isEmpty {
                incomingRequests = []
            }
            if !outgoingRequests.isEmpty {
                outgoingRequests = []
            }
            return
        }

        let cardByID = Dictionary(
            cards.map { ($0.userID, $0) }, uniquingKeysWith: { first, _ in first }
        )

        let refreshedIncoming:
            [SocialFriendRequestDisplay] =
            requests
                .filter {
                    $0.status == .pending &&
                    $0.recipientID ==
                        currentUserID
                }
                .compactMap { request in
                    guard let profile =
                            cardByID[
                                request.senderID
                            ]
                    else {
                        return nil
                    }
                    return SocialFriendRequestDisplay(
                        request: request,
                        profile: profile,
                        isIncoming: true
                    )
                }
                .sorted { lhs, rhs in
                    lhs.request.createdAt >
                        rhs.request.createdAt
                }

        let refreshedOutgoing:
            [SocialFriendRequestDisplay] =
            requests
                .filter {
                    $0.status == .pending &&
                    $0.senderID ==
                        currentUserID
                }
                .compactMap { request in
                    guard let profile =
                            cardByID[
                                request.recipientID
                            ]
                    else {
                        return nil
                    }
                    return SocialFriendRequestDisplay(
                        request: request,
                        profile: profile,
                        isIncoming: false
                    )
                }
                .sorted { lhs, rhs in
                    lhs.request.createdAt >
                        rhs.request.createdAt
                }

        if incomingRequests !=
            refreshedIncoming {
            incomingRequests =
                refreshedIncoming
        }
        if outgoingRequests !=
            refreshedOutgoing {
            outgoingRequests =
                refreshedOutgoing
        }
    }

    private func importInboxEvents(
        into notificationStore: ATHLTHNotificationStore,
        deliverSystemAlerts: Bool
    ) {
        for event in inboxEvents {
            notificationStore.add(
                ATHLTHNotificationDraft(
                    eventKey: "social-backend-\(event.id.uuidString)",
                    kind: notificationKind(for: event),
                    title: event.localizedTitle,
                    message: event.localizedMessage,
                    createdAt: event.createdAt,
                    readAt: event.readAt,
                    challengeID: event.entityType == "challenge"
                        ? event.entityID
                        : nil,
                    backendEventID: event.id,
                    socialEventKind: event.kind,
                    socialEntityType: event.entityType,
                    socialEntityID: event.entityID,
                    groupID: event.groupID
                ),
                deliverSystemAlert:
                    deliverSystemAlerts &&
                    event.pushNotifiedAt == nil &&
                    event.kind != ATHLTHPlusGrantNotificationCopy.eventKind &&
                    event.createdAt >= activationDate
            )
        }
    }

    private func pruneHomeFeed() {
        guard !homeFriendFeed.isEmpty else { return }
        let visible = scopedHomeFeed(homeFriendFeed)
        if visible.count != homeFriendFeed.count { homeFriendFeed = visible }
    }

    private func scopedHomeFeed(_ loaded: [SocialFeedItem]) -> [SocialFeedItem] {
        let mutual = followingIDs.intersection(followerIDs)
        let excluded = mutedUserIDs.union(socialBlockedIDs)
        return scopedFeed(loaded).filter {
            ATHLTHHomeSocialFeedPolicy.includes($0.activity, owner: currentUserID,
                mutualFriends: mutual, excluded: excluded)
        }
    }

    private func scopedFeed(
        _ loaded: [SocialFeedItem]
    ) -> [SocialFeedItem] {
        guard let currentUserID else { return [] }

        let mutualIDs = ATHLTHHomeFriendsEligibility.mutualIDs(
            followers: followerIDs, following: followingIDs,
            blocked: socialBlockedIDs,
            muted: mutedUserIDs
        )
        var seen = Set<UUID>()
        return loaded.filter { item in
            let actor = item.activity.actorID
            guard !item.activity.isPrivateGoalContent, item.actor.userID == actor,
                  actor == currentUserID || (mutualIDs.contains(actor) &&
                    ["public", "friends"].contains(item.activity.visibility)) else { return false }
            return seen.insert(item.id).inserted
        }
    }

    private func notificationKind(
        for event: SocialInboxEvent
    ) -> ATHLTHNotificationKind {
        let kind = event.kind.lowercased()
        let entityType = event.entityType?.lowercased() ?? ""

        if kind == ATHLTHPlusGrantNotificationCopy.eventKind {
            return .system
        }

        if kind.contains("challenge") ||
            entityType.contains("challenge") {
            return .challenge
        }

        return .social
    }

    private func reset() {
        invalidateSocialReads()
        fullRefreshOwner = nil
        pendingInviteResponses.removeAll()
        errorMessage = nil
        workoutLobbyCacheGeneration = UUID()
        workoutLobbyReadOrder = SocialWorkoutLobbyReadOrder()
        pendingSharedRoomLaunch = nil
        quickTrainFriendIDs = []
        preparedQuickTrainFriendIDs = nil
        quickTrainDiscoveredPartners = [:]
        followerIDs = []
        followingIDs = []
        incomingRequests = []
        outgoingRequests = []
        discoverResults = []
        challengeSearchResults = []
        visibleProfiles = []
        lastHomeFeedRefreshAt = nil
        lastHomeFeedAccountID = nil
        lastHomeContextRefreshAt = nil
        lastHomeContextAccountID = nil
        lastHomeFriendsAccountID = nil
        lastHomeFriendsRefreshAt = nil
        lastHomeSocialStatusAccountID = nil
        lastHomeSocialStatusRefreshAt = nil
        isHomeSocialStatusRefreshing = false
        isHomeFriendsRefreshing = false
        feed = []
        homeFriendFeedGeneration = UUID()
        homeFriendFeedOwner = nil
        homeFriendFeedScope = []
        homeFriendFeed = []
        homeFriendFeedOffset = 0
        homeFriendFeedRefreshedAt = nil
        homeFriendFeedLoading = false
        homeFriendFeedHasMore = true
        homeFriendFeedFailed = false
        pendingReactionIDs = []
        ownPublishedWorkouts = []
        ownPublishedWorkoutsOwner = nil
        ownPublishedWorkoutsOffset = 0
        ownPublishedWorkoutsGeneration = UUID()
        ownPublishedWorkoutsLoading = false
        ownPublishedWorkoutsError = false
        ownPublishedWorkoutsHasMore = false
        blockedUsers = []
        marketplaceBlockedCreatorIDs = []
        marketplaceBlockAccountID = nil
        mutedUserIDs = []
        inboxEvents = []
        syncApplicationIconBadge()
        workoutSessions = []
        workoutParticipants = []
        workoutInvites = []
        watchLobbyLaunchClaims = []
        activeWorkoutSession = nil
        activeWorkoutParticipants = []
        coordinatedLobbySessionID = nil
        isCoordinatedLobbyMinimized = false
        currentJoinedWorkoutSessionID = nil
        minimizedPlannedLobbies = []
        presentedPlannedLobby = nil
        privacy = nil
        workoutMedia = []
        lastWorkoutMediaRefreshAt = nil
        lastWorkoutMediaUserID = nil
        lastFullRefreshAt = nil
    }

    private static func enrichWorkoutActivityMetadata(
        _ metadata: inout [String: String],
        workout: SocialPublishableWorkout,
        includeHealthData: Bool
    ) {
        if workout.isSports {
            metadata["activity_subtype"] = "sports"
            if let category = workout.sportCategory { metadata["sport_category"] = category.rawValue }
            if let name = workout.sportName { metadata["sport_name"] = name }
        }
        if let title = workout.reviewTitleOverride { metadata["custom_workout_title"] = title }
        // Share activity environment only, never a private route or coordinates.
        if let indoor = workout.isIndoor { metadata["is_indoor"] = String(indoor) }
        metadata["duration_seconds"] =
            String(
                max(
                    workout.duration,
                    0
                )
            )

        if let distance =
                workout.distanceMeters,
           distance > 0 {
            metadata["distance_meters"] =
                String(distance)
        }

        if includeHealthData,
           let calories = workout.activeEnergyKilocalories,
           calories > 0 {
            metadata["active_kcal"] =
                String(calories)
        }

        if includeHealthData,
           let heartRate = workout.strengthWorkoutAverageHeartRateBPM,
           heartRate.isFinite, heartRate > 0 {
            metadata["average_heart_rate_bpm"] = String(heartRate)
        }

        if let count =
                workout.strengthExerciseCount,
           count > 0 {
            metadata["exercise_count"] =
                String(count)
        }

        if let volume =
                workout
                    .strengthTotalVolumeKilograms,
           volume > 0 {
            metadata["volume_kg"] =
                String(volume)
        }

        if let groups =
                workout.strengthMuscleGroups,
           !groups.isEmpty {
            metadata["muscle_groups"] =
                groups
                    .prefix(8)
                    .joined(
                        separator: "|"
                    )
        }
    }

    private static func durationText(_ duration: TimeInterval) -> String {
        let totalMinutes = max(Int((duration / 60).rounded()), 0)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }

        return "\(minutes) min"
    }
}

/// Shared eligibility rule for Home's optional friend strip.
/// Status (online/training) never affects whether a mutual friend exists.
enum ATHLTHHomeFriendsEligibility {
    static func mutualIDs(
        followers: Set<UUID>,
        following: Set<UUID>,
        blocked: Set<UUID>,
        muted: Set<UUID>
    ) -> Set<UUID> {
        followers.intersection(following)
            .subtracting(blocked)
            .subtracting(muted)
    }
}

enum SocialRelationshipState: Hashable {
    case selfUser
    case none
    case outgoingPending
    case incomingPending
    case mutualFollow
    case blocked
}
