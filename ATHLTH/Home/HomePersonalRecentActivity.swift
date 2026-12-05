import CoreLocation
import Combine
import SwiftUI
import UIKit

// MARK: - Home activity stream

private enum HomeActivityScopeFilter:
    String,
    CaseIterable,
    Identifiable {
    case all
    case mine
    case following

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all:
            return ATHLTHLocalization.choose(
                english: "All",
                norwegian: "Alle"
            )
        case .mine:
            return ATHLTHLocalization.choose(
                english: "Mine",
                norwegian: "Mine"
            )
        case .following:
            return ATHLTHLocalization.choose(
                english: "Following",
                norwegian: "Følger"
            )
        }
    }
}

private enum HomeActivityTypeFilter:
    String,
    CaseIterable,
    Identifiable {
    case all
    case running
    case strength
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all:
            return ATHLTHLocalization.choose(
                english: "All types",
                norwegian: "Alle typer"
            )
        case .running:
            return ATHLTHLocalization.choose(
                english: "Run",
                norwegian: "Løp"
            )
        case .strength:
            return ATHLTHLocalization.choose(
                english: "Strength",
                norwegian: "Styrke"
            )
        case .other:
            return ATHLTHLocalization.choose(
                english: "Other",
                norwegian: "Annet"
            )
        }
    }

    var systemImage: String {
        switch self {
        case .all:
            return "square.grid.2x2.fill"
        case .running:
            return "figure.run"
        case .strength:
            return "dumbbell.fill"
        case .other:
            return "ellipsis"
        }
    }

    func includes(
        _ activity: WorkoutActivity?
    ) -> Bool {
        guard let activity else {
            return self == .all ||
                self == .other
        }

        switch self {
        case .all:
            return true
        case .running:
            return activity == .running ||
                activity == .walking ||
                activity == .hiking
        case .strength:
            return activity == .strength
        case .other:
            return ![
                WorkoutActivity.running,
                .walking,
                .hiking,
                .strength
            ].contains(activity)
        }
    }
}

private enum HomeActivityStreamSource: Equatable {
    case mine(SocialPublishableWorkout)
    case following(SocialFeedItem)
    case garmin(account: UUID, activity: GarminImportedActivity)
}

private struct HomeActivityStreamItem:
    Identifiable, Equatable {
    let source: HomeActivityStreamSource

    var id: String {
        switch source {
        case .mine(let workout):
            return "mine-\(workout.id.uuidString)"
        case .following(let item):
            return "following-\(item.id.uuidString)"
        case .garmin(let account, let activity):
            return account.uuidString + ":" + activity.workout.id
        }
    }

    var date: Date {
        switch source {
        case .mine(let workout):
            return workout.startDate
        case .following(let item):
            return item.activity.createdAt
        case .garmin(_, let activity):
            return activity.workout.startedAt
        }
    }

    var activity: WorkoutActivity? {
        switch source {
        case .mine(let workout):
            return workout.activity
        case .following(let item):
            return Self.resolveActivity(
                item.activity
                    .metadata?["kind"]
            )
        case .garmin(_, let activity):
            return GarminHistoryMatchPolicy.activity(for: activity)
        }
    }

    var isMine: Bool {
        switch source {
        case .mine, .garmin: return true
        case .following: return false
        }
    }

    private static func resolveActivity(
        _ raw: String?
    ) -> WorkoutActivity? {
        guard let raw else {
            return nil
        }

        if let exact =
                WorkoutActivity(
                    rawValue: raw
                ) {
            return exact
        }

        switch raw
            .trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            .lowercased() {
        case "run",
             "running":
            return .running
        case "walk",
             "walking":
            return .walking
        case "hike",
             "hiking":
            return .hiking
        case "strength",
             "functional":
            return .strength
        case "cycling",
             "cycle":
            return .cycling
        case "hiit":
            return .hiit
        case "rowing":
            return .rowing
        case "yoga":
            return .yoga
        case "stairclimbing",
             "stair climbing":
            return .stairClimbing
        default:
            return .other
        }
    }
}

private enum HomeActivityVisibilityStore {
    static let changed =
        Notification.Name(
            "athlth.homeActivityVisibility.changed"
        )

    private static let storageName =
        "homeHiddenWorkoutIDs"

    static func hiddenWorkoutIDs(
        userID: UUID?
    ) -> Set<UUID> {
        guard let userID else {
            return []
        }

        let key =
            AccountLocalStorage.key(
                storageName,
                userID: userID
            )

        return Set(
            UserDefaults.standard
                .stringArray(
                    forKey: key
                )?
                .compactMap(UUID.init(uuidString:)) ??
            []
        )
    }

    static func hide(
        _ workoutIDs: Set<UUID>,
        userID: UUID?
    ) {
        guard let userID,
              !workoutIDs.isEmpty
        else {
            return
        }

        var hidden =
            hiddenWorkoutIDs(
                userID: userID
            )
        hidden.formUnion(workoutIDs)

        let key =
            AccountLocalStorage.key(
                storageName,
                userID: userID
            )
        UserDefaults.standard.set(
            hidden
                .map(\.uuidString)
                .sorted(),
            forKey: key
        )

        NotificationCenter.default.post(
            name: changed,
            object: nil
        )
    }
}

/// A completed personal recording can appear in Today's Calendar without
/// turning into a new planned session. Match actual start times to suppress
/// duplicate planned/completed rows; never infer completion from a title.
enum HomeTodayRecordedWorkoutPolicy {
    static func shouldShow(
        startedAt: Date,
        endedAt: Date,
        plannedRecordedStarts: [Date],
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard endedAt >= startedAt,
              calendar.isDate(endedAt, inSameDayAs: today) else { return false }
        return !plannedRecordedStarts.contains {
            abs($0.timeIntervalSince(startedAt)) <= 180
        }
    }
}

/// Shared between Home recent activity and Today's Calendar so the latter
/// cannot silently omit valid recorded workouts.
@MainActor
enum HomePersonalWorkoutCatalog {
    static func merge(
        healthSummaries: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog],
        phoneHistory: [PhoneWorkout],
        excludedIDs: Set<UUID> = []
    ) -> [SocialPublishableWorkout] {
        var byID: [UUID: SocialPublishableWorkout] =
            [:]

        for summary in healthSummaries
        where !excludedIDs.contains(summary.id) {
            let workout =
                SocialPublishableWorkout(
                    summary: summary
                )
            byID[workout.id] = workout
        }

        for phoneWorkout in phoneHistory
        where phoneWorkout.end != nil &&
              !excludedIDs.contains(phoneWorkout.id) &&
              phoneWorkout.healthID.map(excludedIDs.contains) != true {
            let workout =
                SocialPublishableWorkout(
                    phoneWorkout:
                        phoneWorkout
                )
            byID[workout.id] = workout
        }

        // ATHLTH strength logs deliberately win over HealthKit summaries:
        // they contain exercise names, set data and muscle metadata. Older or
        // interrupted logs may not yet have the HealthKit UUID, so remove a
        // near-identical Health summary by time before inserting the richer log.
        for strengthWorkout in
            strengthHistory
            .filter(\.isFinished)
        where !excludedIDs.contains(strengthWorkout.id) &&
              strengthWorkout.healthMetrics
                .healthKitWorkoutUUID
                .map(excludedIDs.contains) != true {
            let workout =
                SocialPublishableWorkout(
                    strengthWorkout:
                        strengthWorkout
                )

            // A linked HealthKit ID is authoritative; only unlinked legacy
            // recordings require the nearest-time fallback.
            if strengthWorkout.healthMetrics.healthKitWorkoutUUID == nil,
               let candidate = byID.values.lazy.filter({
                   $0.activity == .strength && $0.source == "Apple Health"
               }).min(by: {
                   abs($0.startDate.timeIntervalSince(strengthWorkout.startedAt)) <
                   abs($1.startDate.timeIntervalSince(strengthWorkout.startedAt))
               }),
               abs(
                    candidate.startDate
                        .timeIntervalSince(
                            strengthWorkout
                                .startedAt
                        )
               ) <= 120 {
                byID.removeValue(
                    forKey:
                        candidate.id
                )
            }

            byID[workout.id] =
                workout
        }

        return byID.values.sorted {
            $0.startDate > $1.startDate
        }
    }

    static func mergeRecent(
        healthSummaries: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog],
        phoneHistory: [PhoneWorkout],
        excludedIDs: Set<UUID> = [],
        limitPerSource: Int = 24
    ) -> [SocialPublishableWorkout] {
        let limit = max(limitPerSource, 6)

        return merge(
            healthSummaries:
                Array(
                    healthSummaries
                        .prefix(limit)
                ),
            strengthHistory:
                Array(
                    strengthHistory
                        .lazy
                        .filter(\.isFinished)
                        .prefix(limit)
                ),
            phoneHistory:
                Array(
                    phoneHistory
                        .lazy
                        .filter {
                            $0.end != nil
                        }
                        .prefix(limit)
                ),
            excludedIDs:
                excludedIDs
        )
    }

    static func strengthWorkout(
        for workout:
            SocialPublishableWorkout,
        in history:
            [StrengthWorkoutLog]
    ) -> StrengthWorkoutLog? {
        if let exact =
                history.first(
                    where: {
                        (
                            $0.healthMetrics
                                .healthKitWorkoutUUID ??
                            $0.id
                        ) ==
                            workout.id
                    }
                ) {
            return exact
        }

        guard workout.activity ==
                .strength
        else {
            return nil
        }

        return history
            .filter(\.isFinished)
            .min {
                abs(
                    $0.startedAt
                        .timeIntervalSince(
                            workout.startDate
                        )
                ) <
                abs(
                    $1.startedAt
                        .timeIntervalSince(
                            workout.startDate
                        )
                )
            }
            .flatMap {
                abs(
                    $0.startedAt
                        .timeIntervalSince(
                            workout.startDate
                        )
                ) <= 120
                    ? $0
                    : nil
            }
    }

    static func phoneWorkout(
        for workout:
            SocialPublishableWorkout,
        in history:
            [PhoneWorkout]
    ) -> PhoneWorkout? {
        history.first {
            (
                $0.healthID ??
                $0.id
            ) == workout.id
        }
    }
}

// Only immutable identifiers and timestamps leave the main actor. No
// SocialStore, HealthKit objects or private route artwork cross this boundary.
struct HomeRecentFollowingCandidate: Sendable {
    let index: Int
    let date: Date
    let sessionID: UUID?
}

enum HomeRecentFollowingSelection {
    static func indices(
        _ candidates: [HomeRecentFollowingCandidate],
        excluding ownSessionIDs: Set<UUID>,
        limit: Int
    ) -> [Int] {
        guard limit > 0 else { return [] }
        var seen = ownSessionIDs
        var selected: [Int] = []
        // Original feed order breaks ties, as in the stable newest-first sort.
        let ordered = candidates.sorted {
            $0.date == $1.date ? $0.index < $1.index : $0.date > $1.date
        }
        for candidate in ordered {
            if let sessionID = candidate.sessionID,
               !seen.insert(sessionID).inserted { continue }
            selected.append(candidate.index)
            if selected.count == limit { break }
        }
        return selected
    }
}

@MainActor
private enum HomeActivityStreamBuilder {
    /// Group by the authoritative shared session ID, never by approximate
    /// start times or matching GPS positions. One invitation = one feed tile.
    /// The underlying athlete recordings remain separate and unchanged.
    private static func uniqueFollowingFeed(
        mine: [SocialPublishableWorkout],
        social: SocialStore,
        feed: [SocialFeedItem]? = nil
    ) -> [SocialFeedItem] {
        let localWorkoutIDs = Set(mine.map(\.id))
        let ownSessionIDs = Set(
            social.workoutSessions.compactMap { session -> UUID? in
                guard session.creatorID == social.currentUserID,
                      let workoutID = session.sourceWorkoutID,
                      localWorkoutIDs.contains(workoutID)
                else { return nil }
                return session.id
            }
        )
        var seenSessions = ownSessionIDs
        return (feed ?? social.feed)
            .filter {
                $0.activity.kind == "workout" &&
                $0.actor.userID != social.currentUserID
            }
            .sorted { $0.activity.createdAt > $1.activity.createdAt }
            .filter { item in
                guard let sharedID = item.activity.workoutSessionID else {
                    return true
                }
                return seenSessions.insert(sharedID).inserted
            }
    }
    /// Capture the authorized in-memory feed on the main actor, then sort
    /// and deduplicate only the small, value-only projection off the UI thread.
    static func recentFollowing(
        mine: [SocialPublishableWorkout],
        social: SocialStore,
        feed: [SocialFeedItem],
        limit: Int = 6
    ) async -> [SocialFeedItem] {
        let owner = social.currentUserID
        let localIDs = Set(mine.map(\.id))
        let ownSessionIDs = Set(social.workoutSessions.compactMap { session -> UUID? in
            guard session.creatorID == owner,
                  let sourceID = session.sourceWorkoutID,
                  localIDs.contains(sourceID) else { return nil }
            return session.id
        })
        let candidates = feed.enumerated().compactMap { index, item -> HomeRecentFollowingCandidate? in
            guard item.activity.kind == "workout", item.actor.userID != owner else { return nil }
            return HomeRecentFollowingCandidate(index: index, date: item.activity.createdAt,
                                                sessionID: item.activity.workoutSessionID)
        }
        let worker = Task.detached(priority: .utility) {
            HomeRecentFollowingSelection.indices(candidates, excluding: ownSessionIDs, limit: limit)
        }
        let indices = await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
        guard !Task.isCancelled, social.currentUserID == owner else { return [] }
        return indices.map { feed[$0] }
    }

    /// Bounded newest-first insertion; at most six following candidates are
    /// needed to preserve the opposite-scope rule and fill the preview.
    static func recentPreview(
        mine: [SocialPublishableWorkout],
        following: [SocialFeedItem],
        maximumCount: Int = 6,
        privateGarmin: [HomeActivityStreamItem] = []
    ) -> [HomeActivityStreamItem] {
        let limit = max(0, maximumCount)
        guard limit > 0 else { return [] }

        var newest: [HomeActivityStreamItem] = []
        var newestMine: HomeActivityStreamItem?
        var newestFollowing: HomeActivityStreamItem?

        func consider(_ item: HomeActivityStreamItem) {
            if item.isMine {
                if newestMine == nil || item.date > newestMine!.date {
                    newestMine = item
                }
            } else if newestFollowing == nil || item.date > newestFollowing!.date {
                newestFollowing = item
            }

            if newest.count == limit, let last = newest.last,
               item.date <= last.date { return }
            let position = newest.firstIndex { $0.date < item.date } ?? newest.endIndex
            newest.insert(item, at: position)
            if newest.count > limit { newest.removeLast() }
        }

        for workout in mine {
            consider(HomeActivityStreamItem(source: .mine(workout)))
        }
        for item in privateGarmin { consider(item) }
        for item in following {
            consider(HomeActivityStreamItem(source: .following(item)))
        }

        guard let first = newest.first else { return [] }
        var result = [first]
        // Preserve the existing contract: show at least one own activity
        // and one mutual-follow activity when both sources contain entries.
        if first.isMine, let opposite = newestFollowing {
            result.append(opposite)
        } else if !first.isMine, let opposite = newestMine {
            result.append(opposite)
        }
        for item in newest where result.count < limit &&
            !result.contains(where: { $0.id == item.id }) {
            result.append(item)
        }
        return result
    }

    static func make(
        mine:
            [SocialPublishableWorkout],
        social: SocialStore
    ) -> [HomeActivityStreamItem] {
        let mineItems =
            mine.map {
                HomeActivityStreamItem(
                    source: .mine($0)
                )
            }

        let followingItems =
            uniqueFollowingFeed(mine: mine, social: social)
                .map {
                    HomeActivityStreamItem(
                        source: .following($0)
                    )
                }

        return (
            mineItems +
            followingItems
        )
        .sorted {
            $0.date > $1.date
        }
    }
}

// MARK: - Home section

private struct HomeRecentActivityRevision:
    Hashable {
    let strengthCount: Int
    let strengthFirstID: UUID?
    let strengthFirstEnd: Date?
    let phoneCount: Int
    let phoneFirstID: UUID?
    let phoneFirstEnd: Date?
}

// Small, low-cost Home presence strip. Uses the same server-authorized
// mutual-follow status and avatar indicators as the rest of ATHLTH.
enum ATHLTHFriendsStripLayout {
    static let visibleCount = 5
    static let spacing: CGFloat = 6
    // Home is a small preview, not a horizontally scrolling directory.
    static let compactMaximumCount = 5
    static let compactTileWidth: CGFloat = 60
    static let compactAvatarSize: CGFloat = 46
    static let compactTileMinHeight: CGFloat = 68
    static let compactHorizontalInset: CGFloat = 10

    static func compactVisibleCount(for availableWidth: CGFloat) -> Int {
        guard availableWidth.isFinite, availableWidth > 0 else { return 1 }
        let usable = max(0, availableWidth - 2 * compactHorizontalInset)
        let fitting = min(CGFloat(compactMaximumCount),
                          (usable + spacing) / (compactTileWidth + spacing))
        return max(1, Int(fitting.rounded(.down)))
    }

    static func tileWidth(for availableWidth: CGFloat) -> CGFloat {
        max(1, (availableWidth - CGFloat(visibleCount - 1) * spacing) / CGFloat(visibleCount))
    }

    static func avatarSize(for tileWidth: CGFloat) -> CGFloat {
        max(1, min(57, tileWidth - 10))
    }
}

struct HomeActiveFriendsStrip: View {
    var isActive: Bool = true
    var showsAll: Bool = false
    var showsFriendsOnlyHeading: Bool = false
    var compactHome: Bool = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var realtime: ATHLTHRealtimeSocialStore
    @EnvironmentObject private var messaging: MessagingStore
    @Environment(\.scenePhase) private var scenePhase

    @State private var stripWidth: CGFloat = 300
    @State private var compactStripWidth: CGFloat = 300
    @State private var lastKnownFriends: [SocialProfileCard] = []
    @State private var cachedForUserID: UUID?
    @State private var selectedFriendID: UUID?
    @State private var destination: FriendQuickDestination?
    @State private var challengeFriend: SocialProfileCard?
    @State private var trainTogetherFriend: SocialProfileCard?
    @State private var shareRequest: ATHLTHFriendQuickShareRequest?

    private enum FriendQuickDestination: Hashable {
        case message(SocialProfileCard)
        case profile(UUID)
    }

    private enum FriendQuickAction {
        case message(SocialProfileCard)
        case challenge(SocialProfileCard)
        case trainTogether(SocialProfileCard)
        case share(SocialProfileCard, ATHLTHFriendQuickShareKind)
        case profile(UUID)
    }

    private func openAction(_ action: FriendQuickAction) {
        // Dismiss the anchored popover before presenting another destination
        // so iOS never attempts to present two layers at the same time.
        selectedFriendID = nil
        Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(180))
            } catch {
                return
            }
            switch action {
            case .message(let friend):
                destination = .message(friend)
            case .challenge(let friend):
                challengeFriend = friend
            case .trainTogether(let friend):
                trainTogetherFriend = friend
            case .share(let friend, let kind):
                shareRequest = ATHLTHFriendQuickShareRequest(
                    friend: friend, kind: kind
                )
            case .profile(let userID):
                destination = .profile(userID)
            }
        }
    }

    private struct FriendRankingKey: Equatable {
        let owner: UUID?
        let messagingOwner: UUID?
        let profiles: [SocialProfileCard]
        let online: Set<UUID>
        let training: Set<UUID>
        let conversations: [DirectConversationRecord]
        let pinned: Set<UUID>
        let messages: [DirectMessageRecord]
        let feed: [SocialFeedItem]
        let minute: Int
    }

    @State private var friendRankingMemo = ATHLTHProjectionMemo<FriendRankingKey, [SocialProfileCard]>()

    private struct RankedFriend {
        let profile: SocialProfileCard
        let training: Bool
        let online: Bool
        let affinity: Int
    }

    private var visibleFriends: [SocialProfileCard] {
        let current = orderedFriends
        if !current.isEmpty { return current }
        // Keep existing avatars in place during a transient social refresh.
        // Never reuse them across accounts or after a completed empty refresh.
        if (social.isRefreshing || social.isHomeFriendsRefreshing) &&
           cachedForUserID == social.currentUserID {
            return lastKnownFriends.filter {
                social.isMutualFollow($0.userID) && !social.isMuted($0.userID)
            }
        }
        return []
    }

    private var orderedFriends: [SocialProfileCard] {
        let profiles = social.mutualFollows.filter { !social.isMuted($0.userID) }
        let now = Date()
        let key = FriendRankingKey(
            owner: social.currentUserID,
            messagingOwner: messaging.currentUserID,
            profiles: profiles,
            online: realtime.onlineUserIDs,
            training: realtime.trainingNowUserIDs,
            conversations: messaging.conversations,
            pinned: messaging.pinnedConversationIDs,
            messages: messaging.recentMessages,
            feed: Array(social.feed.prefix(80)),
            minute: Int(now.timeIntervalSince1970 / 60)
        )
        return friendRankingMemo.value(for: key) {
            let signpost = ATHLTHPerformance.begin("HomeFriendRanking")
            defer { ATHLTHPerformance.end("HomeFriendRanking", id: signpost) }
            guard !key.profiles.isEmpty else { return [] }
            let eligible = Set(key.profiles.map(\.userID))
            let cutoff = now.addingTimeInterval(-14 * 86_400)
            var counts: [UUID: Int] = [:]
            var fresh: Set<UUID> = []
            var engagement: [UUID: Int] = [:]
            var firstConversation: [UUID: UUID] = [:]

            // Index each source once rather than scanning every message
            // and feed item separately for every friend.
            if let owner = key.messagingOwner {
                for conversation in key.conversations {
                    guard let other = conversation.otherUserID(for: owner),
                          eligible.contains(other), firstConversation[other] == nil else { continue }
                    firstConversation[other] = conversation.id
                }
            }
            for message in key.messages where message.deletedAt == nil {
                if eligible.contains(message.senderID) {
                    counts[message.senderID, default: 0] += 1
                    if message.createdAt >= cutoff { fresh.insert(message.senderID) }
                }
                if message.recipientID != message.senderID && eligible.contains(message.recipientID) {
                    counts[message.recipientID, default: 0] += 1
                    if message.createdAt >= cutoff { fresh.insert(message.recipientID) }
                }
            }
            for item in key.feed where eligible.contains(item.actor.userID) {
                if item.reactions.contains(where: { $0.userID == key.owner }) ||
                   item.comments.contains(where: { $0.userID == key.owner }) {
                    engagement[item.actor.userID, default: 0] += 1
                }
            }
            return key.profiles.map { friend in
                let id = friend.userID
                let pinned = firstConversation[id].map(key.pinned.contains) ?? false
                let score = (pinned ? 50 : 0) + min(counts[id, default: 0], 30) * 2
                    + (fresh.contains(id) ? 8 : 0) + min(engagement[id, default: 0], 10) * 3
                return RankedFriend(profile: friend, training: key.training.contains(id),
                                    online: key.online.contains(id), affinity: score)
            }.sorted { lhs, rhs in
                if lhs.training != rhs.training { return lhs.training }
                if lhs.online != rhs.online { return lhs.online }
                if lhs.affinity != rhs.affinity { return lhs.affinity > rhs.affinity }
                return lhs.profile.resolvedName.localizedStandardCompare(
                    rhs.profile.resolvedName
                ) == .orderedAscending
            }.map(\.profile)
        }
    }

    private var activeSessionID: UUID? {
        guard isActive && scenePhase == .active else { return nil }
        return social.currentUserID
    }

    private var usesCompactLayout: Bool {
        compactHome && !showsAll
    }

    private func compactRow(friends: [SocialProfileCard]) -> some View {
        let count = dynamicTypeSize.isAccessibilitySize
            ? ATHLTHFriendsStripLayout.compactMaximumCount
            : ATHLTHFriendsStripLayout.compactVisibleCount(for: compactStripWidth)
        let preview = Array(friends.prefix(count))
        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                // Preserve larger accessible labels on narrow screens.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: ATHLTHFriendsStripLayout.spacing) {
                        ForEach(preview) { friend in
                            friendTile(friend, width: 86)
                        }
                    }
                }
            } else {
                HStack(alignment: .top, spacing: ATHLTHFriendsStripLayout.spacing) {
                    ForEach(preview) { friend in
                        friendTile(friend, width: ATHLTHFriendsStripLayout.compactTileWidth)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, ATHLTHFriendsStripLayout.compactHorizontalInset)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { geometry in
            geometry.size.width
        } action: { width in
            if width > 0 && abs(compactStripWidth - width) >= 0.5 {
                compactStripWidth = width
            }
        }
        .accessibilityIdentifier("athlth-home-friends-strip")
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 15))
        .overlay {
            RoundedRectangle(cornerRadius: 15)
                .strokeBorder(compactHome ? Color.primary.opacity(0.055) : ATHLTHPlanDesign.outline, lineWidth: 0.7)
                .allowsHitTesting(false)
        }
    }

    private var compactEmptyRow: some View {
        NavigationLink {
            SocialHubView(initialTab: .discover)
        } label: {
            HStack(spacing: 10) {
                Label(ATHLTHLocalization.choose(english: "Add a friend", norwegian: "Legg til en venn"),
                      systemImage: "person.badge.plus")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 15))
        .overlay {
            RoundedRectangle(cornerRadius: 15)
                .strokeBorder(compactHome ? Color.primary.opacity(0.055) : ATHLTHPlanDesign.outline, lineWidth: 0.7)
                .allowsHitTesting(false)
        }
        .accessibilityIdentifier("athlth-home-add-friend")
    }

    var body: some View {
        // Keep the owner mounted even before relationship data arrives.
        // Previously all refresh work lived inside the nonempty branch,
        // which could never run when the strip was initially empty.
        let friends = visibleFriends
        VStack(alignment: .leading, spacing: 0) {
        if !friends.isEmpty {
            Group {
                if usesCompactLayout {
                    compactRow(friends: friends)
                } else {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(showsFriendsOnlyHeading
                        ? ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")
                        : ATHLTHLocalization.choose(english: "Activity center", norwegian: "Aktivitetssenter"))
                        .font(.headline)
                        .foregroundStyle(ATHLTHTheme.primaryText)
                    Spacer(minLength: 0)
                    if !showsAll {
                        NavigationLink {
                            AnyView(
                                ScrollView {
                                    HomeActiveFriendsStrip(isActive: isActive, showsAll: true, showsFriendsOnlyHeading: showsFriendsOnlyHeading)
                                        .padding(16)
                                }
                                .navigationTitle(ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner"))
                                .navigationBarTitleDisplayMode(.inline)
                                .toolbar(.visible, for: .navigationBar)
                            )
                        } label: {
                            Label(ATHLTHLocalization.choose(english: "See all", norwegian: "Se alle"), systemImage: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        }.buttonStyle(.plain)
                    }
                }
                if !showsFriendsOnlyHeading {
                    Text(ATHLTHLocalization.choose(english: "Friends right now", norwegian: "Venner akkurat nå"))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
                if showsAll {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 86), spacing: 10)], spacing: 12) {
                        ForEach(friends) { friend in friendTile(friend) }
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: ATHLTHFriendsStripLayout.spacing) {
                            ForEach(friends) { friend in
                                friendTile(friend, width: ATHLTHFriendsStripLayout.tileWidth(for: stripWidth))
                            }
                        }
                        .padding(.vertical, 3)
                    }
                    .onGeometryChange(for: CGFloat.self) { geometry in
                        geometry.size.width
                    } action: { width in
                        if width > 0 && abs(stripWidth - width) >= 0.25 {
                            stripWidth = width
                        }
                    }
                    .accessibilityIdentifier("athlth-community-friends-strip")
                }
            }
                }
            }
            .padding(.top, usesCompactLayout ? 0 : 2)
            .onAppear { rememberFriends() }
            .onChange(of: social.mutualFollows.map(\.userID)) { _, _ in
                rememberFriends()
            }
            .navigationDestination(item: $destination) { destination in
        switch destination {
        case .message(let friend):
            DirectMessageThreadView(friend: friend)
        case .profile(let userID):
            FriendProfileView(userID: userID)
        }
    }
            .sheet(item: $challengeFriend) { friend in
                // This Home quick action previously mounted the legacy
                // 11k-line ChallengeCreationView directly beneath the
                // large Friends strip. On iOS 27.3 (2.2.7 / 135) the
                // resulting generic metadata evaluation overflowed the
                // main-thread stack. Route through the same small modern
                // sport/format chooser used by the friend profile instead.
                // Type erasure keeps the heavy competition editor out of
                // Home's generic view type.
                AnyView(ATHLTHCompetitionEntryView(
                    preselectedFriend: friend
                ))
            }
            .sheet(item: $trainTogetherFriend) { friend in
                // Reuse Plan's real invitation editor. Its send action
                // creates a version-2 workout invite with the partner fixed.
                SessionEditorView(
                    standaloneDate: Date(),
                    partnerID: friend.userID,
                    physicalMeetup: true
                )
            }
            .sheet(item: $shareRequest) { request in
                ATHLTHFriendQuickShareFlow(request: request)
            }
        } else if social.isRefreshing || social.isHomeFriendsRefreshing {
            HStack(spacing: 8) {
                if !usesCompactLayout {
                    Text(ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner"))
                        .font(.system(size: 14, weight: .bold))
                }
                Spacer(minLength: 0)
                ProgressView().controlSize(.small)
                if usesCompactLayout { Spacer(minLength: 0) }
            }
            .foregroundStyle(ATHLTHTheme.mutedText)
            .frame(height: usesCompactLayout ? 44 : 75, alignment: .center)
            .padding(.top, usesCompactLayout ? 0 : 2)
        } else if usesCompactLayout {
            compactEmptyRow
        } else {
            VStack(alignment: .leading, spacing: 9) {
                Text(showsFriendsOnlyHeading
                        ? ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")
                        : ATHLTHLocalization.choose(english: "Activity center", norwegian: "Aktivitetssenter"))
                    .font(.headline)
                Text(ATHLTHLocalization.choose(english: "Friends you connect with appear here.", norwegian: "Venner du knytter kontakt med, vises her."))
                    .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                NavigationLink {
                    SocialHubView(initialTab: .discover)
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Find friends", norwegian: "Finn venner"), systemImage: "person.badge.plus")
                        .font(.subheadline.weight(.semibold))
                }.buttonStyle(.plain)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        }
        .task(id: activeSessionID) {
            guard activeSessionID != nil else { return }
            // Refresh mutual-follow cards even if there are no friends
            // displayed yet. The service applies privacy and RLS rules.
            while !Task.isCancelled {
                await social.refreshHomeFriends()
                guard !Task.isCancelled else { return }
                if !visibleFriends.isEmpty {
                    await realtime.refreshOnlineUsers()
                    await realtime.refreshTrainingNowUsers()
                }
                do {
                    try await Task.sleep(for: .seconds(125))
                } catch {
                    break
                }
            }
        }
        .onChange(of: social.currentUserID) { _, _ in
            friendRankingMemo.clear()
            lastKnownFriends = []
            cachedForUserID = nil
        }
        .onChange(of: social.isHomeFriendsRefreshing) { _, refreshing in
            if !refreshing { rememberFriends() }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: .athlthFriendQuickShareDidSucceed
        )) { notification in
            // All four Home friend actions share the same sheet. Release its
            // owning presentation state after confirmed delivery, so the
            // user returns to Home instead of a lingering share screen.
            guard let kind = notification.object as? ATHLTHFriendQuickShareKind,
                  shareRequest?.kind == kind else { return }
            shareRequest = nil
            selectedFriendID = nil
        }
    }

    private func statusLabel(_ friend: SocialProfileCard) -> some View {
        let mutual = social.isMutualFollow(friend.userID)
        let training = mutual && realtime.isTrainingNow(friend.userID)
        let online = mutual && realtime.isOnline(friend.userID)
        let label = training
            ? ATHLTHLocalization.choose(english: "Training now", norwegian: "Trener nå")
            : online ? ATHLTHLocalization.choose(english: "Online", norwegian: "Pålogget")
            : ATHLTHLocalization.choose(english: "No live status", norwegian: "Ingen status")
        let tint: Color = training ? .orange : online ? .green : ATHLTHTheme.mutedText
        return HStack(spacing: 3) {
            Circle().fill(tint).frame(width: 5, height: 5)
            Text(label).font(.system(size: 10, weight: .medium))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
        .foregroundStyle(tint)
        .frame(minHeight: 24)
        .accessibilityElement(children: .combine)
    }

    private func friendTile(_ friend: SocialProfileCard, width: CGFloat = 86) -> some View {
        let compact = usesCompactLayout
        let avatarSize = compact ? ATHLTHFriendsStripLayout.compactAvatarSize
            : ATHLTHFriendsStripLayout.avatarSize(for: width)
        return Button {
            selectedFriendID = friend.userID
        } label: {
            VStack(spacing: 3) {
                ATHLTHSocialStatusAvatar(
                    profile: friend, size: avatarSize
                )
                .frame(width: avatarSize + 10, height: avatarSize + 10)
                // Only the shared live-status avatar draws a ring.
                // Offline friends have no decorative outline.

                if !compact {
                    statusLabel(friend)
                }
                Text(friend.resolvedName
                    .components(separatedBy: " ")
                    .first ?? friend.resolvedName)
                    .font((compact ? Font.caption2 : Font.caption).weight(.medium))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .lineLimit(1)
            }
            .frame(width: width)
            .frame(minHeight: compact ? ATHLTHFriendsStripLayout.compactTileMinHeight : 104, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(ATHLTHLocalization.choose(
            english: "Show quick actions",
            norwegian: "Vis hurtighandlinger"
        ))
        .popover(
            isPresented: Binding(
                get: {
                    selectedFriendID == friend.userID
                },
                set: { presented in
                    if !presented &&
                       selectedFriendID == friend.userID {
                        selectedFriendID = nil
                    }
                }
            ),
            attachmentAnchor: .rect(.bounds),
            arrowEdge: .bottom
        ) {
            HomeFriendQuickActionsPopover(
                friend: friend,
                isTraining: social.isMutualFollow(friend.userID) && realtime.isTrainingNow(friend.userID),
                isOnline: social.isMutualFollow(friend.userID) && realtime.isOnline(friend.userID),
                onMessage: {
                    openAction(.message(friend))
                },
                onChallenge: {
                    openAction(.challenge(friend))
                },
                onProfile: {
                    openAction(.profile(friend.userID))
                },
                onTrainTogether: {
                    openAction(.trainTogether(friend))
                },
                onShare: { kind in
                    openAction(.share(friend, kind))
                }
            )
            .presentationCompactAdaptation(.popover)
        }
    }

    private func rememberFriends() {
        let current = orderedFriends
        if !current.isEmpty {
            lastKnownFriends = current
            cachedForUserID = social.currentUserID
        } else if !social.isRefreshing && !social.isHomeFriendsRefreshing {
            lastKnownFriends = []
            cachedForUserID = nil
        }
    }
}

/// An anchored, compact friend card; secondary actions launch existing
/// invitation and messaging flows rather than expanding this popover.
private struct HomeFriendQuickActionsPopover: View {
    @EnvironmentObject private var social: SocialStore

    let friend: SocialProfileCard
    let isTraining: Bool
    let isOnline: Bool
    let onMessage: () -> Void
    let onChallenge: () -> Void
    let onProfile: () -> Void
    let onTrainTogether: () -> Void
    let onShare: (ATHLTHFriendQuickShareKind) -> Void

    @State private var performance: SocialPerformanceStats?
    @State private var followOverview: SocialFollowOverview?

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var status: String {
        if isTraining { return tr("Training now", "Trener nå") }
        if isOnline { return tr("Online", "Pålogget") }
        return tr("No live status", "Ingen status")
    }

    private var statusColor: Color {
        if isTraining { return .orange }
        if isOnline { return .green }
        return ATHLTHTheme.mutedText
    }

    var body: some View {
        VStack(spacing: 12) {
            // Name AND portrait lead directly to the athlete's real profile.
            Button(action: onProfile) {
                HStack(spacing: 10) {
                    ATHLTHSocialStatusAvatar(profile: friend, size: 48)
                        .frame(width: 52, height: 52)

                    VStack(alignment: .leading, spacing: 5) {
                        Text(friend.resolvedName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                        HStack(spacing: 5) {
                            Circle()
                                .fill(statusColor)
                                .frame(width: 6, height: 6)
                            Text(status)
                                .font(.system(size: 11))
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        if !friend.usernameLabel.isEmpty {
                            Text(friend.usernameLabel)
                                .font(.caption2)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                tr("Open profile for", "Åpne profilen til") + " " + friend.resolvedName
            )

            if performance != nil || followOverview != nil {
                HStack(spacing: 0) {
                    stat(
                        performance.map { $0.totalWorkoutCount.formatted() } ?? "—",
                        title: tr("Workouts", "Økter")
                    )
                    statDivider
                    stat(
                        followOverview.map { $0.followerCount.formatted() } ?? "—",
                        title: tr("Followers", "Følgere")
                    )
                    statDivider
                    stat(
                        followOverview.map { $0.followingCount.formatted() } ?? "—",
                        title: tr("Following", "Følger")
                    )
                }
                .padding(.vertical, 3)
            }

            Rectangle()
                .fill(ATHLTHPlanDesign.accentInk.opacity(0.12))
                .frame(height: 0.5)

            HStack(spacing: 8) {
                mainAction(tr("Message", "Melding"),
                           icon: "bubble.left", action: onMessage)
                mainAction(tr("Challenge", "Utfordre"),
                           icon: "trophy", action: onChallenge)
                mainAction(tr("Train Together", "Tren sammen"),
                           icon: "figure.run", action: onTrainTogether)
            }

            Rectangle()
                .fill(ATHLTHPlanDesign.accentInk.opacity(0.12))
                .frame(height: 0.5)

            HStack(spacing: 6) {
                shareAction(tr("Send plan", "Send plan"),
                            icon: "calendar") { onShare(.plan) }
                shareAction(tr("Send workout", "Send treningsøkt"),
                            icon: "dumbbell") { onShare(.workout) }
                shareAction(tr("Send route", "Send rute"),
                            icon: "point.topleft.down.to.point.bottomright.curvepath") {
                    onShare(.route)
                }
                shareAction(tr("Send exercise", "Send øvelse"),
                            icon: "figure.strengthtraining.traditional") {
                    onShare(.exercise)
                }
            }
        }
        .padding(14)
        .frame(width: 328)
        .background(
            Color(red: 0.995, green: 0.99, blue: 0.978),
            in: RoundedRectangle(cornerRadius: 25, style: .continuous)
        )
        .presentationBackground(.clear)
        .task(id: friend.userID) {
            async let loadedProfile = social.loadFriendProfile(friend.userID)
            async let loadedFollows = social.loadFollowOverview(for: friend.userID)
            let loaded = await loadedProfile
            let follows = await loadedFollows
            guard !Task.isCancelled else { return }
            performance = loaded?.performance
            followOverview = follows
        }
    }

    private var statDivider: some View {
        Rectangle()
            .fill(ATHLTHPlanDesign.accentInk.opacity(0.14))
            .frame(width: 0.5, height: 28)
    }

    private func stat(_ value: String, title: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1)
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func mainAction(
        _ title: String,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 33, height: 33)
                    .background(
                        ATHLTHPlanDesign.selectedSurface,
                        in: RoundedRectangle(cornerRadius: 11)
                    )
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 69)
            .background(.white, in: RoundedRectangle(cornerRadius: 15))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func shareAction(
        _ title: String,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 15))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(title)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, minHeight: 63)
            .background(
                ATHLTHPlanDesign.selectedSurface.opacity(0.75),
                in: RoundedRectangle(cornerRadius: 13)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

struct HomePersonalRecentActivitySection:
    View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var health:
        HealthKitManager
    @EnvironmentObject private var strength:
        StrengthWorkoutStore
    @EnvironmentObject private var phoneWorkout:
        IPhoneWorkoutStore
    @EnvironmentObject private var social:
        SocialStore

    @State private var myWorkouts:
        [SocialPublishableWorkout] = []
    #if ATHLTH_GARMIN_PERSONAL && (DEBUG || ATHLTH_GARMIN_INTERNAL_TEST)
    @ObservedObject private var garminStore = GarminPersonalLocalStore.shared
    private var garminAccount: UUID? {
        scenePhase == .active && session.signedIn && !session.previewModeEnabled &&
            session.currentRole.canAccessControlCenter
            ? session.profile.userID : nil
    }
    private var privateGarminItems: [HomeActivityStreamItem] {
        guard let account = garminAccount, let snapshot = garminStore.snapshot(for: account) else { return [] }
        return GarminHistoryMatchPolicy.unmatchedForDisplay(snapshot.workouts, local: myWorkouts)
            .map { HomeActivityStreamItem(source: .garmin(account: account, activity: $0)) }
    }
    #endif
    // A snapshot changes only when actual workout/feed sources publish.
    // Do not sort the social feed from SwiftUI's scrolling/body path.
    #if ATHLTH_GARMIN_PERSONAL && (DEBUG || ATHLTH_GARMIN_INTERNAL_TEST)
    @State private var visibleGarminItems: [HomeActivityStreamItem] = []
    @State private var visibleGarminOwner: UUID?
    private var garminFeedRevision: String {
        let owner = garminAccount
        let available = owner.flatMap { garminStore.snapshot(for: $0) } != nil
        return "\(owner?.uuidString ?? "")|\(available)|\(garminStore.lastRefresh?.timeIntervalSince1970 ?? 0)"
    }
    #endif
    @State private var visibleItems: [HomeActivityStreamItem] = []
    private struct OwnFeedIndexKey: Equatable {
        let owner: UUID?
        let feed: [SocialFeedItem]
    }
    @State private var ownFeedIndexMemo = ATHLTHProjectionMemo<OwnFeedIndexKey, HomeSocialWorkoutIdentity.Index>()
    @State private var previewTask: Task<Void, Never>?
    @State private var recentRebuildTask: Task<Void, Never>?
    @State private var previewGeneration = UUID()
    @State private var visibleAccountScope = ""

    private var accountScope: String {
        "\(session.profile.userID)|\(session.signedIn)|\(social.currentUserID?.uuidString ?? "local")"
    }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var availableFeedWidth: CGFloat = 0
    @State private var showingAllActivities = false

    private var isWideRecentLayout: Bool {
        ATHLTHRecentActivityLayoutPolicy.isHorizontal(
            availableWidth: availableFeedWidth,
            accessibilityText: dynamicTypeSize.isAccessibilitySize
        )
    }

    private var recentArtworkHeight: CGFloat {
        // Match the exact media slot; no centered, shorter image inside it.
        ATHLTHRecentActivityLayoutPolicy.artworkHeight(
            horizontal: isWideRecentLayout
        )
    }

    private var recentRevision:
        HomeRecentActivityRevision {
        HomeRecentActivityRevision(
            strengthCount:
                strength.workoutHistory.count,
            strengthFirstID:
                strength.workoutHistory.first?.id,
            strengthFirstEnd:
                strength.workoutHistory
                    .first?
                    .endedAt,
            phoneCount:
                phoneWorkout.history.count,
            phoneFirstID:
                phoneWorkout.history.first?.id,
            phoneFirstEnd:
                phoneWorkout.history.first?.end
        )
    }

    var body: some View {
        #if ATHLTH_GARMIN_PERSONAL && (DEBUG || ATHLTH_GARMIN_INTERNAL_TEST)
        let cached = visibleGarminOwner == garminAccount &&
            garminAccount.flatMap({ garminStore.snapshot(for: $0) }) != nil &&
            !visibleGarminItems.isEmpty ? visibleGarminItems : visibleItems
        #else
        let cached = visibleItems
        #endif
        let recent = visibleAccountScope == accountScope ? cached : []
        return VStack(
            alignment: .leading,
            spacing: 12
        ) {
            // Keep See all above workout artwork links in the hit-test stack.
            header
                .zIndex(1)

            if recent.isEmpty {
                emptyState
            } else {
                // Only the six visible rows are materialized; the history screen
                // still retains its full, independently sorted activity feed.
                LazyVStack(spacing: 12) {
                    ForEach(recent) { item in
                        // Every lazy row has a single stable layout root.
                        VStack(spacing: 0) { verticalItem(item) }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.width
                } action: { width in
                    if abs(availableFeedWidth - width) >= 0.5 {
                        availableFeedWidth = width
                    }
                }
                .accessibilityIdentifier("athlth-home-recent-vertical-feed")
                .zIndex(0)
            }
        }
        .navigationDestination(isPresented: $showingAllActivities) {
            HomePersonalActivityHistoryView()
        }
        #if ATHLTH_GARMIN_PERSONAL && (DEBUG || ATHLTH_GARMIN_INTERNAL_TEST)
        .onChange(of: garminFeedRevision) { _, _ in
            rebuildVisibleItems(feed: social.feed)
        }
        #endif
        .onChange(of: recentRevision) { _, _ in
            scheduleRecentWorkoutRebuild()
        }
        .onAppear {
            rebuildRecentWorkouts()
            rebuildVisibleItems(feed: social.feed)
            // One initial/returning refresh is sufficient. The former
            // additional .task also launched this HealthKit query when Home
            // mounted, creating duplicate work on first display.
            Task { await refreshRecentWorkouts() }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task { await refreshRecentWorkouts() }
        }
        .onChange(of: accountScope) { _, _ in
            recentRebuildTask?.cancel()
            recentRebuildTask = nil
            ownFeedIndexMemo.clear()
            previewTask?.cancel()
            previewGeneration = UUID()
            visibleItems = []
            myWorkouts = []
            #if ATHLTH_GARMIN_PERSONAL && (DEBUG || ATHLTH_GARMIN_INTERNAL_TEST)
            visibleGarminItems = []
            visibleGarminOwner = nil
            #endif
            rebuildRecentWorkouts()
            rebuildVisibleItems(feed: social.feed)
        }
        .onDisappear {
            recentRebuildTask?.cancel()
            recentRebuildTask = nil
            previewTask?.cancel()
            previewGeneration = UUID()
        }
        .onReceive(
            social.$feed.removeDuplicates()
                .combineLatest(social.$workoutSessions.removeDuplicates())
                .receive(on: DispatchQueue.main)
        ) { _ in
            // @Published emits before assignment. Read both committed values
            // after delivery so shared-session grouping cannot use stale data.
            rebuildVisibleItems(feed: social.feed)
        }
        .onReceive(health.$workouts.removeDuplicates()) { _ in
            // Also observes edits that retain the same workout ID and count.
            // Health refresh and strength/phone revisions no longer both
            // rebuild for the same HealthKit publication.
            scheduleRecentWorkoutRebuild()
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: .athlthTrainingDataDidChange
            )
        ) { _ in
            scheduleRecentWorkoutRebuild()
            Task { await refreshRecentWorkouts(force: true) }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for:
                    HomeActivityVisibilityStore
                        .changed
            )
            .receive(on: DispatchQueue.main)
        ) { _ in
            scheduleRecentWorkoutRebuild()
        }
    }

    @MainActor
    private func scheduleRecentWorkoutRebuild() {
        guard recentRebuildTask == nil else { return }
        let scope = accountScope
        recentRebuildTask = Task { @MainActor in
            // Batch publications from HealthKit, phone history and strength.
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            recentRebuildTask = nil
            guard !Task.isCancelled, accountScope == scope else { return }
            rebuildRecentWorkouts()
        }
    }

    @MainActor
    private func refreshRecentWorkouts(force: Bool = false) async {
        guard scenePhase == .active else { return }
        // A narrow workout-only Health query is much cheaper than
        // refreshAll(), which also fetches sleep, readiness, HRV, etc.
        _ = await health.refreshRecentWorkoutsForHome(force: force)
        // HealthKit's published workout collection drives the rebuild.
        // A no-change refresh must not reconstruct all six cards.
    }

    private func rebuildRecentWorkouts() {
        let signpost = ATHLTHPerformance.begin("HomeRecentWorkoutProjection")
        defer { ATHLTHPerformance.end("HomeRecentWorkoutProjection", id: signpost) }
        let sportCategories = ATHLTHSportCategory.load(userID: session.profile.userID)
        let refreshed =
            HomePersonalWorkoutCatalog
                .mergeRecent(
                    healthSummaries:
                        health.workouts,
                    strengthHistory:
                        strength
                            .workoutHistory,
                    phoneHistory:
                        phoneWorkout
                            .history,
                    excludedIDs:
                        HomeActivityVisibilityStore
                            .hiddenWorkoutIDs(
                                userID:
                                    social.currentUserID
                            )
                )

        .map { workout in
            sportCategories[workout.id.uuidString].map { workout.categorizedSport($0) } ?? workout
        }

        if refreshed != myWorkouts {
            myWorkouts = refreshed
            rebuildVisibleItems(mine: refreshed, feed: social.feed)
        }
    }

    private func rebuildVisibleItems(
        mine: [SocialPublishableWorkout]? = nil,
        feed: [SocialFeedItem]
    ) {
        previewTask?.cancel()
        let generation = UUID()
        previewGeneration = generation
        let scope = accountScope
        let local = mine ?? myWorkouts
        previewTask = Task { @MainActor in
            // Coalesce consecutive store publications before doing the work.
            await Task.yield()
            guard !Task.isCancelled, previewGeneration == generation else { return }
            let following = await HomeActivityStreamBuilder.recentFollowing(
                mine: local, social: social, feed: feed
            )
            guard !Task.isCancelled, previewGeneration == generation,
                  accountScope == scope else { return }
            let refreshed = HomeActivityStreamBuilder.recentPreview(
                mine: local, following: following
            )
            if visibleItems != refreshed { visibleItems = refreshed }
            #if ATHLTH_GARMIN_PERSONAL && (DEBUG || ATHLTH_GARMIN_INTERNAL_TEST)
            let garminItems = privateGarminItems
            let owner = garminAccount
            let garminPreview = garminItems.isEmpty ? [] : HomeActivityStreamBuilder.recentPreview(
                mine: local, following: following,
                privateGarmin: Array(garminItems.prefix(6))
            )
            if visibleGarminOwner != owner { visibleGarminOwner = owner }
            if visibleGarminItems != garminPreview { visibleGarminItems = garminPreview }
            #endif
            if visibleAccountScope != scope { visibleAccountScope = scope }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(
                ATHLTHLocalization.choose(
                    english: "Recent activity",
                    norwegian: "Siste aktivitet"
                )
            )
            .font(.headline.weight(.bold))
            .foregroundStyle(ATHLTHTheme.primaryText)

            Spacer()

            Button {
                showingAllActivities = true
            } label: {
                HStack(spacing: 5) {
                    Text(
                        ATHLTHLocalization.choose(
                            english: "See all",
                            norwegian: "Se alle"
                        )
                    )

                    Image(
                        systemName:
                            "chevron.right"
                    )
                    .font(
                        .system(
                            size: 10,
                            weight: .bold
                        )
                    )
                }
                .font(
                    .caption.weight(
                        .semibold
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme.accentDeep
                )
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(
                    ATHLTHTheme.accentSoft,
                    in: Capsule()
                )
                // Keep the visible capsule compact without shrinking
                // the accessible touch target.
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-home-recent-see-all")
            .accessibilityHint(ATHLTHLocalization.choose(
                english: "Open full activity history",
                norwegian: "Åpne hele aktivitetshistorikken"
            ))
        }
    }

    // Same lightweight author and metric hierarchy for my workouts and
    // friends' workouts. Do not duplicate either the feed data or route image.
    @ViewBuilder
    private func verticalItem(_ item: HomeActivityStreamItem) -> some View {
        switch item.source {
        case .mine(let workout):
            let strengthLog = strengthWorkout(for: workout)
            let phoneLog = localPhoneWorkout(for: workout)
            ATHLTHRecentActivityCardLayout(
                availableWidth: availableFeedWidth
            ) {
                NavigationLink {
                    HomePersonalActivityDestination(
                        workout: workout,
                        strengthWorkout: strengthLog,
                        phoneWorkout: phoneLog
                    )
                } label: {
                    HomePersonalWorkoutVisual(
                        health: health,
                        workout: workout,
                        strengthWorkout: strengthLog,
                        phoneWorkout: phoneLog,
                        height: recentArtworkHeight,
                        recentActivityStrip: true,
                        summaryOnly: true
                    )
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } details: {
                VStack(alignment: .leading, spacing: 7) {
                    HomeRecentActivityMetricLine(
                        title: ATHLTHCompletedWorkoutNames.name(for: workout.id, userID: session.profile.userID).map { workout.isSports && ATHLTHSportCategory.isGenericTitle($0) ? workout.feedTitle : $0 } ?? workout.feedTitle,
                        activity: workout.activity,
                        distanceMeters: workout.distanceMeters,
                        durationSeconds: workout.duration,
                        exerciseCount: workout.strengthExerciseCount,
                        volumeKilograms: workout.strengthTotalVolumeKilograms
                    )

                    NavigationLink {
                        ATHLTHProfileView()
                    } label: {
                        HomeRecentAuthorLine(
                            avatar: ownRecentAvatar,
                            username: session.profile.username.isEmpty
                                ? (session.profile.displayName.isEmpty
                                    ? ATHLTHLocalization.choose(
                                        english: "My activity", norwegian: "Min aktivitet"
                                      )
                                    : session.profile.displayName)
                                : "@\(session.profile.username)",
                            displayName: session.profile.displayName,
                            partnerNames: social.acceptedTrainingPartnerNames(for: workout.id)
                                .joined(separator: ", "),
                            partnerUsernames: homePartnerUsernames(for: workout.id),
                            date: workout.endDate
                        )
                    }
                    .buttonStyle(.plain)

                    HomeCompactActivityEngagementRow(
                        item: socialFeedItem(
                            for: workout, strengthLog: strengthLog, phoneLog: phoneLog
                        )
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("athlth-home-recent-own-card")

        case .garmin(let account, let activity):
            #if ATHLTH_GARMIN_PERSONAL && (DEBUG || ATHLTH_GARMIN_INTERNAL_TEST)
            if garminAccount == account {
                NavigationLink {
                    GarminReadOnlyWorkoutDetail(accountID: account, activityID: activity.workout.id)
                } label: {
                    ATHLTHRecentActivityCardLayout(availableWidth: availableFeedWidth) {
                        Image(systemName: GarminHistoryMatchPolicy.activity(for: activity).icon)
                            .font(.system(size: 34, weight: .medium))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .frame(maxWidth: .infinity)
                            .frame(height: recentArtworkHeight)
                            .background(ATHLTHTheme.accentSoft)
                    } details: {
                        VStack(alignment: .leading, spacing: 7) {
                            HomeRecentActivityMetricLine(
                                title: activity.originalActivityType.replacingOccurrences(of: "_", with: " ").capitalized,
                                activity: GarminHistoryMatchPolicy.activity(for: activity),
                                distanceMeters: activity.workout.distanceMeters,
                                durationSeconds: activity.workout.duration,
                                exerciseCount: nil, volumeKilograms: nil
                            )
                            Text("Garmin · " + activity.workout.startedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .buttonStyle(.plain)
            }
            #else
            EmptyView()
            #endif
        case .following(let feedItem):
            ATHLTHRecentActivityCardLayout(
                availableWidth: availableFeedWidth
            ) {
                NavigationLink {
                    HomeFollowingWorkoutDetailView(item: feedItem)
                } label: {
                    HomeFollowingWorkoutArtwork(
                        item: feedItem,
                        activity: HomeFollowingWorkoutPresentation.activity(for: feedItem),
                        height: recentArtworkHeight,
                        embeddedInFeedCard: true,
                        summaryOnly: true
                    )
                    .equatable()
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } details: {
                VStack(alignment: .leading, spacing: 7) {
                    HomeRecentActivityMetricLine(
                        title: ATHLTHSportCategory.feedTitle(feedItem.activity.title, metadata: feedItem.activity.metadata),
                        activity: HomeFollowingWorkoutPresentation.activity(for: feedItem),
                        distanceMeters: HomeRecentCardFormat.number(
                            feedItem, key: "distance_meters"
                        ),
                        durationSeconds: HomeRecentCardFormat.number(
                            feedItem, key: "duration_seconds"
                        ),
                        exerciseCount: HomeRecentCardFormat.integer(
                            feedItem, key: "exercise_count"
                        ),
                        volumeKilograms: HomeRecentCardFormat.number(
                            feedItem, key: "volume_kg"
                        )
                    )

                    NavigationLink {
                        FriendProfileView(userID: feedItem.actor.userID)
                    } label: {
                        HomeRecentAuthorLine(
                            avatar: SocialAvatar(profile: feedItem.actor, size: 30),
                            username: feedItem.actor.usernameLabel.isEmpty
                                ? feedItem.actor.resolvedName
                                : feedItem.actor.usernameLabel,
                            displayName: feedItem.actor.resolvedName,
                            partnerNames: feedItem.activity.metadata?["with_names"],
                            partnerUsernames: feedItem.activity.metadata?["with_usernames"],
                            date: feedItem.activity.createdAt
                        )
                    }
                    .buttonStyle(.plain)

                    HomeCompactActivityEngagementRow(item: feedItem)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("athlth-home-recent-following-card")
        }
    }

    // Resolve only handles we actually have permission to see. A partner's
    // display name is never guessed into a username.
    private func homePartnerUsernames(for workoutID: UUID) -> String? {
        guard let sessionID = social.workoutSessions.first(where: {
            $0.creatorID == social.currentUserID &&
            $0.sourceWorkoutID == workoutID
        })?.id else { return nil }

        let handles = social.workoutParticipants.compactMap { participant -> String? in
            guard participant.sessionID == sessionID,
                  participant.userID != social.currentUserID,
                  participant.state == .accepted,
                  let profile = social.profile(for: participant.userID),
                  !profile.usernameLabel.isEmpty
            else { return nil }
            return profile.usernameLabel
        }
        return handles.isEmpty ? nil : handles.joined(separator: " · ")
    }

    // The account avatar comes from the same verified profile image source
    // used elsewhere in ATHLTH. A missing image never leaves an empty circle.
    private var ownRecentAvatar: some View {
        Group {
            if let url = session.profile.avatarURL {
                ATHLTHStorageImage(url: url, maxPixelSize: 160) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        ownRecentAvatarFallback
                    }
                }
            } else {
                ownRecentAvatarFallback
            }
        }
        .frame(width: 30, height: 30)
        .clipShape(Circle())
        .overlay {
            Circle()
                .strokeBorder(ATHLTHTrainDesign.rule.opacity(0.38), lineWidth: 0.65)
        }
    }

    private var ownRecentAvatarFallback: some View {
        Circle()
            .fill(ATHLTHTheme.accent.opacity(0.10))
            .overlay {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
            }
    }

    /// Use two readable name lines, genuine handles, and a compact timestamp.
    /// The whole author area remains a single profile navigation target.
    private struct HomeRecentAuthorLine<Avatar: View>: View {
        let avatar: Avatar
        let username: String
        let displayName: String?
        let partnerNames: String?
        let partnerUsernames: String?
        let date: Date

        private var authorName: String {
            guard let displayName, !displayName.isEmpty else { return username }
            return displayName
        }

        private var shownHandles: String {
            let handles = [username, partnerUsernames]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .map { handle in
                    handle.hasPrefix("@") ? handle : "@\(handle)"
                }
            return handles.joined(separator: " · ")
        }

        var body: some View {
            HStack(alignment: .center, spacing: 8) {
                avatar
                    .frame(width: 30, height: 30)

                VStack(alignment: .leading, spacing: 2) {
                    Text(authorName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    if let partnerNames, !partnerNames.isEmpty {
                        Text(
                            ATHLTHLocalization.choose(
                                english: "with ", norwegian: "sammen med "
                            ) + partnerNames
                        )
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    if !shownHandles.isEmpty && shownHandles != authorName {
                        Text(shownHandles)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(ATHLTHTheme.mutedText)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(HomeRecentCardFormat.date(date))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(minHeight: 30, alignment: .center)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
    }

    /// Activity stays left; actual recorded metrics move to the right.
    /// The same information layout is used for my posts and friends' posts.
    private struct HomeRecentActivityMetricLine: View {
        let title: String
        let activity: WorkoutActivity
        let distanceMeters: Double?
        let durationSeconds: TimeInterval?
        let exerciseCount: Int?
        let volumeKilograms: Double?

        var body: some View {
            VStack(alignment: .trailing, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                         ? HomeRecentCardFormat.activity(activity) : title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)

                    Spacer(minLength: 4)

                    HStack(spacing: 9) {
                        if let distanceMeters, distanceMeters > 0,
                           distanceMeters.isFinite {
                            metric(
                                HomeRecentCardFormat.distance(distanceMeters),
                                symbol: "point.topleft.down.to.point.bottomright.curvepath"
                            )
                        }
                        if let exerciseCount, exerciseCount > 0,
                           activity == .strength {
                            metric(
                                "\(exerciseCount) " + ATHLTHLocalization.choose(
                                    english: "exercises", norwegian: "øvelser"
                                ),
                                symbol: "dumbbell"
                            )
                        }
                        if let durationSeconds, durationSeconds > 0,
                           durationSeconds.isFinite {
                            metric(
                                HomeRecentCardFormat.duration(durationSeconds),
                                symbol: "clock"
                            )
                        }
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                }

                if activity == .strength,
                   let volumeKilograms, volumeKilograms > 0,
                   volumeKilograms.isFinite {
                    metric(
                        HomeRecentCardFormat.volume(volumeKilograms),
                        symbol: "scalemass"
                    )
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }
                // Do not append the free-form summary: it repeats distance
                // and duration already shown in the structured metric row.
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }

        private func metric(_ value: String, symbol: String) -> some View {
            Label(value, systemImage: symbol)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityElement(children: .combine)
        }
    }



    private var emptyState: some View {
        HStack(spacing: 13) {
            Image(
                systemName:
                    "figure.run.circle.fill"
            )
            .font(.title2)
            .foregroundStyle(
                ATHLTHTheme.accentDeep
            )
            .frame(
                width: 48,
                height: 48
            )
            .background(
                ATHLTHTheme.accentSoft,
                in:
                    RoundedRectangle(
                        cornerRadius: 15,
                        style: .continuous
                    )
            )

            VStack(
                alignment: .leading,
                spacing: 3
            ) {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "No recent workouts yet",
                        norwegian:
                            "Ingen nye økter ennå"
                    )
                )
                .font(
                    .subheadline.weight(
                        .semibold
                    )
                )

                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Your workouts and shared workouts from people you follow will appear here.",
                        norwegian:
                            "Dine økter og delte økter fra de du følger vises her."
                    )
                )
                .font(.caption)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
            }

            Spacer()
        }
        .padding(14)
        .background(
            Color.white.opacity(0.88),
            in:
                RoundedRectangle(
                    cornerRadius: 22,
                    style: .continuous
                )
        )
    }

    private func strengthWorkout(
        for workout:
            SocialPublishableWorkout
    ) -> StrengthWorkoutLog? {
        HomePersonalWorkoutCatalog
            .strengthWorkout(
                for: workout,
                in:
                    Array(
                        strength
                            .workoutHistory
                            .prefix(32)
                    )
            )
    }

    private func localPhoneWorkout(
        for workout:
            SocialPublishableWorkout
    ) -> PhoneWorkout? {
        HomePersonalWorkoutCatalog
            .phoneWorkout(
                for: workout,
                in:
                    Array(
                        phoneWorkout
                            .history
                            .prefix(32)
                    )
            )
    }

    private func socialFeedItem(
        for workout: SocialPublishableWorkout,
        strengthLog: StrengthWorkoutLog?,
        phoneLog: PhoneWorkout?
    ) -> SocialFeedItem? {
        // The social strength publisher posts StrengthWorkoutLog.id,
        // while the personal history prefers its HealthKit UUID. Include
        // both IDs: otherwise the published strength post looks unlikable.
        let IDs = HomeSocialWorkoutIdentity.allIDs(
            visibleWorkoutID: workout.id,
            originalStrengthID: strengthLog?.id,
            originalPhoneID: phoneLog?.id
        )

        let key = OwnFeedIndexKey(owner: social.currentUserID, feed: social.feed)
        let index = ownFeedIndexMemo.value(for: key) {
            let signpost = ATHLTHPerformance.begin("HomeOwnFeedIndex")
            defer { ATHLTHPerformance.end("HomeOwnFeedIndex", id: signpost) }
            return HomeSocialWorkoutIdentity.Index(feed: key.feed, ownerID: key.owner)
        }
        return index.first(matching: IDs, in: key.feed)
    }
}

/// Published workout IDs do not necessarily equal HealthKit UUIDs.
/// Keep this mapping shared across running, strength and phone recording.
enum HomeSocialWorkoutIdentity {
    /// Build once for the current authorized feed; store only positions,
    /// not another copy of every post, image, comment or reaction.
    struct Index {
        private var positions: [String: Int] = [:]

        init(feed: [SocialFeedItem], ownerID: UUID?) {
            guard let ownerID else { return }
            for (offset, item) in feed.enumerated()
            where item.activity.actorID == ownerID && item.activity.kind == "workout" {
                if let metadataID = item.activity.metadata?["workout_id"]?.lowercased(),
                   positions[metadataID] == nil {
                    positions[metadataID] = offset
                }
                if let key = item.activity.eventKey?.lowercased() {
                    let prefix = key.hasPrefix("strength-workout-") ? "strength-workout-" : "workout-"
                    if key.hasPrefix(prefix) {
                        let id = String(key.dropFirst(prefix.count))
                        if positions[id] == nil { positions[id] = offset }
                    }
                }
            }
        }

        func first(matching workoutIDs: Set<String>, in feed: [SocialFeedItem]) -> SocialFeedItem? {
            guard let position = workoutIDs.compactMap({ positions[$0] }).min(),
                  feed.indices.contains(position) else { return nil }
            return feed[position]
        }
    }

    static func allIDs(
        visibleWorkoutID: UUID,
        originalStrengthID: UUID?,
        originalPhoneID: UUID?
    ) -> Set<String> {
        Set([visibleWorkoutID, originalStrengthID, originalPhoneID]
            .compactMap { $0?.uuidString.lowercased() })
    }

    static func matches(
        item: SocialFeedItem,
        ownerID: UUID?,
        workoutIDs: Set<String>
    ) -> Bool {
        guard item.activity.actorID == ownerID,
              item.activity.kind == "workout" else { return false }
        if let metadataID = item.activity.metadata?["workout_id"]?.lowercased(),
           workoutIDs.contains(metadataID) { return true }
        guard let eventKey = item.activity.eventKey?.lowercased() else {
            return false
        }
        return workoutIDs.contains {
            eventKey == "workout-\($0)" ||
            eventKey == "strength-workout-\($0)"
        }
    }
}



private struct HomeCompactActivityEngagementRow:
    View {
    @EnvironmentObject private var social:
        SocialStore

    let item: SocialFeedItem?

    @State private var showingComments = false
    @State private var pendingLiked: Bool?
    @State private var isSendingLike = false

    private var currentItem:
        SocialFeedItem? {
        guard let item else {
            return nil
        }

        return social.ownPublishedWorkouts.first { $0.id == item.id } ??
            social.feed.first { $0.id == item.id } ?? item
    }

    private func liked(_ item: SocialFeedItem?) -> Bool {
        guard let item, let userID = social.currentUserID else { return false }
        return item.reactions.contains { $0.userID == userID && $0.reaction == .heart }
    }

    var body: some View {
        // Resolve the live post once per render, not once for every count,
        // button state, color and reaction label.
        let current = currentItem
        let isLiked = liked(current)
        let likeCount = current?.reactions.count ?? 0
        let displayedLiked = pendingLiked ?? isLiked
        let alreadyReacted = current?.reactions.contains {
            $0.userID == social.currentUserID
        } ?? false
        let displayedLikeCount = pendingLiked.map { pending in
            pending == isLiked ? likeCount : max(0, likeCount + (pending
                ? (alreadyReacted ? 0 : 1) : -1))
        } ?? likeCount
        let commentCount = current?.comments.count ?? 0
        return HStack(spacing: 14) {
            Button {
                guard let currentItem, !isSendingLike else {
                    return
                }
                let shouldLike = !(pendingLiked ?? liked(currentItem))
                pendingLiked = shouldLike
                isSendingLike = true
                Task {
                    await social.setReaction(
                        activityID: currentItem.id,
                        reaction: shouldLike ? .heart : nil
                    )
                    // The shared social feed is the source of truth. A failed
                    // request restores the prior heart instead of inventing a like.
                    pendingLiked = nil
                    isSendingLike = false
                }
            } label: {
                HStack(spacing: 4) {
                    Image(
                        systemName:
                            displayedLiked
                                ? "heart.fill"
                                : "heart"
                    )

                    Text("\(displayedLikeCount)")
                        .monospacedDigit()
                }
                .foregroundStyle(
                    displayedLiked
                        ? Color.red
                        : ATHLTHTheme
                            .mutedText
                )
            }
            .buttonStyle(.plain)
            .frame(
                minWidth: 44,
                minHeight: 38
            )
            .contentShape(Rectangle())
            .disabled(current == nil || isSendingLike)

            Button {
                guard currentItem != nil else {
                    return
                }

                showingComments = true
            } label: {
                HStack(spacing: 4) {
                    Image(
                        systemName:
                            "bubble.left"
                    )

                    Text("\(commentCount)")
                        .monospacedDigit()
                }
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
            }
            .buttonStyle(.plain)
            .frame(
                minWidth: 44,
                minHeight: 38
            )
            .contentShape(Rectangle())
            .disabled(current == nil)

            Spacer(minLength: 0)
        }
        .font(
            .system(
                size: 10,
                weight: .semibold
            )
        )
        .frame(height: 25)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(
                    Color.black
                        .opacity(0.055)
                )
                .frame(height: 0.5)
        }
        .sheet(
            isPresented:
                $showingComments
        ) {
            if let currentItem {
                HomeActivityCommentsSheet(
                    item: currentItem
                )
            }
        }
        .accessibilityElement(
            children: .contain
        )
    }
}

// MARK: - Own workout cards

// Shared typography, truthfully sourced metrics and date treatment for the
// compact activity cards. Values are intentionally omitted if not recorded.
private enum HomeRecentCardFormat {
    static func duration(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds.isFinite, seconds > 0 else { return "—" }
        let total = max(1, Int((seconds / 60).rounded()))
        return total >= 60
            ? "\(total / 60)t \(total % 60)m"
            : "\(total) min"
    }

    static func distance(_ meters: Double?) -> String {
        guard let meters, meters.isFinite, meters > 0 else { return "—" }
        return String(format: "%.1f km", meters / 1_000)
    }

    static func pace(seconds: TimeInterval?, meters: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds > 0,
              let meters, meters.isFinite, meters > 0 else { return "—" }
        let secondsPerKilometer = seconds * 1_000 / meters
        guard secondsPerKilometer.isFinite,
              secondsPerKilometer > 0,
              secondsPerKilometer < 3_600 else { return "—" }
        let pace = Int(secondsPerKilometer.rounded())
        return String(format: "%d:%02d", pace / 60, pace % 60)
    }

    static func volume(_ kilograms: Double?) -> String {
        guard let kilograms, kilograms.isFinite, kilograms > 0 else { return "—" }
        return kilograms >= 1_000
            ? String(format: "%.1f t", kilograms / 1_000)
            : String(format: "%.0f kg", kilograms)
    }

    static func count(_ value: Int?) -> String {
        guard let value, value > 0 else { return "—" }
        return "\(value)"
    }

    static func energy(_ kilocalories: Double?) -> String {
        guard let kilocalories, kilocalories.isFinite, kilocalories > 0 else { return "—" }
        return "\(Int(kilocalories.rounded())) kcal"
    }

    static func date(_ date: Date) -> String {
        let prefix: String
        if Calendar.current.isDateInToday(date) {
            prefix = ATHLTHLocalization.choose(english: "Today", norwegian: "I dag")
        } else if Calendar.current.isDateInYesterday(date) {
            prefix = ATHLTHLocalization.choose(english: "Yesterday", norwegian: "I går")
        } else {
            prefix = date.formatted(.dateTime.day().month(.abbreviated))
        }
        return prefix + " · " + date.formatted(date: .omitted, time: .shortened)
    }

    static func activity(_ kind: WorkoutActivity) -> String {
        switch kind {
        case .running:
            return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case .walking:
            return ATHLTHLocalization.choose(english: "Walking", norwegian: "Gåtur")
        case .strength:
            return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        default:
            return kind.rawValue
        }
    }

    static func number(_ item: SocialFeedItem, key: String) -> Double? {
        guard let raw = item.activity.metadata?[key],
              let value = Double(raw),
              value.isFinite, value > 0 else { return nil }
        return value
    }

    static func integer(_ item: SocialFeedItem, key: String) -> Int? {
        guard let raw = item.activity.metadata?[key],
              let value = Int(raw), value > 0 else { return nil }
        return value
    }
}

private struct HomeRecentCardMetric: View {
    let icon: String
    let value: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .medium))
                Text(value)
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.77)
            }
            .foregroundStyle(ATHLTHTheme.primaryText)
            Text(title)
                .font(.system(size: 9, weight: .regular))
                .foregroundStyle(ATHLTHTheme.mutedText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}



// MARK: - Following cards



private enum HomeFollowingWorkoutPresentation {
    static func activity(
        for item: SocialFeedItem
    ) -> WorkoutActivity {
        let raw =
            item.activity
                .metadata?["kind"] ??
            ""

        if let exact =
                WorkoutActivity(
                    rawValue: raw
                ) {
            return exact
        }

        switch raw.lowercased() {
        case "run",
             "running":
            return .running
        case "walk",
             "walking":
            return .walking
        case "hike",
             "hiking":
            return .hiking
        case "strength",
             "functional":
            return .strength
        case "cycling",
             "cycle":
            return .cycling
        case "hiit":
            return .hiit
        case "rowing":
            return .rowing
        case "yoga":
            return .yoga
        default:
            return .other
        }
    }

    static func distanceText(
        for item: SocialFeedItem
    ) -> String? {
        guard let raw =
                item.activity
                    .metadata?[
                        "distance_meters"
                    ],
              let meters =
                Double(raw),
              meters > 0
        else {
            return nil
        }

        return String(
            format: "%.2f km",
            meters / 1_000
        )
    }

    static func durationText(
        for item: SocialFeedItem
    ) -> String? {
        guard let raw =
                item.activity
                    .metadata?[
                        "duration_seconds"
                    ],
              let seconds =
                Double(raw),
              seconds > 0
        else {
            return nil
        }

        let minutes =
            Int(
                (
                    seconds / 60
                )
                .rounded()
            )

        if minutes >= 60 {
            return "\(minutes / 60)h \(minutes % 60)m"
        }

        return "\(minutes) min"
    }

    static func strengthDetailText(
        for item: SocialFeedItem
    ) -> String? {
        let metadata =
            item.activity.metadata

        if let groups =
                metadata?["muscle_groups"],
           !groups.isEmpty {
            var titles: [String] = []

            for raw in
                groups
                    .split(
                        separator: "|"
                    )
                    .map(String.init) {
                let regions =
                    StrengthMuscleResolver
                        .regions(
                            for: raw
                        )

                if regions.isEmpty {
                    let clean =
                        raw.trimmingCharacters(
                            in:
                                .whitespacesAndNewlines
                        )

                    if !clean.isEmpty,
                       !titles.contains(clean) {
                        titles.append(clean)
                    }
                } else {
                    for region in regions {
                        let title =
                            region
                                .activityDisplayTitle

                        if !titles.contains(
                            title
                        ) {
                            titles.append(
                                title
                            )
                        }
                    }
                }

                if titles.count >= 4 {
                    break
                }
            }

            if !titles.isEmpty {
                return titles
                    .prefix(4)
                    .joined(
                        separator: " · "
                    )
            }
        }

        if let raw =
                metadata?["exercise_count"],
           let count = Int(raw),
           count > 0 {
            return ATHLTHLocalization
                .counted(
                    count,
                    englishSingular:
                        "exercise",
                    englishPlural:
                        "exercises",
                    norwegianSingular:
                        "øvelse",
                    norwegianPlural:
                        "øvelser"
                )
        }

        return nil
    }

    static func volumeText(
        for item: SocialFeedItem
    ) -> String? {
        guard let raw =
                item.activity
                    .metadata?[
                        "volume_kg"
                    ],
              let value =
                Double(raw),
              value > 0
        else {
            return nil
        }

        if value >= 1_000 {
            return String(
                format: "%.1f t",
                value / 1_000
            )
        }

        return String(
            format: "%.0f kg",
            value
        )
    }
}

/// A single, already bundled ATHLTH running photo for feed workouts
/// without a usable GPS map or attached media. No network fetch, bitmap
/// resizing or additional image assets are needed.
enum ATHLTHHomeFeedFallbackPolicy {
    static func imageName(for activity: WorkoutActivity) -> String? {
        guard activity == .running else { return nil }
        return ATHLTHPlanWorkoutArtwork.asset(for: .easyRun)
    }
}

struct ATHLTHHomeSportsFeedPhoto: View {
    static let assetName = "ConversationStadiumHero"
    let height: CGFloat

    var body: some View {
        GeometryReader { geometry in
            Image(Self.assetName)
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .overlay {
                    LinearGradient(colors: [.black.opacity(0.24), .clear, .black.opacity(0.38)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct ATHLTHHomeRunningFeedPhoto: View {
    let height: CGFloat

    var body: some View {
        GeometryReader { geometry in
            Image(ATHLTHPlanWorkoutArtwork.asset(for: .easyRun))
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .overlay {
                    LinearGradient(
                        colors: [.clear, Color.black.opacity(0.15)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// The 1.9.7 horizontal feed layout, now driven exclusively by published
/// activity records and the current shared feed artwork/engagement views.
struct ATHLTHProfilePublishedWorkoutFeed: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @Environment(\.scenePhase) private var scenePhase

    private var items: [SocialFeedItem] {
        guard session.signedIn else { return [] }
        return ATHLTHProfilePublishedFeedPolicy.items(social.ownPublishedWorkouts, owner: session.profile.userID)
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tr("Published workouts", "Publiserte økter"))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                Spacer()
                if !items.isEmpty {
                    NavigationLink {
                        ATHLTHProfilePublishedWorkoutHistory()
                    } label: {
                        Label(tr("See all", "Se alle"), systemImage: "chevron.right")
                            .labelStyle(.titleAndIcon)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(ATHLTHTheme.accentSoft, in: Capsule())
                    }.buttonStyle(.plain)
                }
            }
            if items.isEmpty {
                if social.ownPublishedWorkoutsLoading {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 64)
                } else if social.ownPublishedWorkoutsError {
                    Button {
                        Task { await social.refreshOwnPublishedWorkouts() }
                    } label: {
                        Label(tr("Could not load. Retry", "Kunne ikke laste. Prøv igjen"), systemImage: "arrow.clockwise")
                            .font(.caption.weight(.medium))
                    }.frame(maxWidth: .infinity, minHeight: 54)
                } else {
                    Text(tr("Only workouts you share appear here.", "Her vises bare økter du har publisert."))
                        .font(.subheadline).foregroundStyle(ATHLTHTheme.mutedText)
                        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                }
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(Array(items.prefix(12))) { item in
                            ATHLTHProfilePublishedWorkoutCard(item: item)
                                .frame(width: 224)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
            }
        }
        .task(id: "\(session.profile.userID)-\(session.signedIn)-\(scenePhase == .active)") {
            guard session.signedIn, scenePhase == .active, !session.previewModeEnabled else { return }
            await social.refreshOwnPublishedWorkouts()
        }
        .accessibilityIdentifier("athlth-profile-published-workouts")
    }
}

private struct ATHLTHProfilePublishedWorkoutHistory: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12)], spacing: 12) {
                ForEach(ATHLTHProfilePublishedFeedPolicy.items(social.ownPublishedWorkouts, owner: session.signedIn ? session.profile.userID : nil)) { item in
                    ATHLTHProfilePublishedWorkoutCard(item: item)
                }
                if social.ownPublishedWorkoutsHasMore {
                    Button {
                        Task { await social.refreshOwnPublishedWorkouts(loadMore: true) }
                    } label: {
                        Text(ATHLTHLocalization.choose(english: "Load more", norwegian: "Vis flere"))
                            .font(.subheadline.weight(.semibold)).padding(14)
                    }.disabled(social.ownPublishedWorkoutsLoading)
                }
            }.padding(14)
            if social.ownPublishedWorkoutsError {
                Button(ATHLTHLocalization.choose(english: "Retry", norwegian: "Prøv igjen")) {
                    Task { await social.refreshOwnPublishedWorkouts() }
                }
            }
        }
        .refreshable { await social.refreshOwnPublishedWorkouts() }
        .navigationTitle(ATHLTHLocalization.choose(english: "Published workouts", norwegian: "Publiserte økter"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ATHLTHProfilePublishedWorkoutCard: View {
    let item: SocialFeedItem
    private var activity: WorkoutActivity { HomeFollowingWorkoutPresentation.activity(for: item) }
    private var activityTitle: String {
        if ATHLTHSportCategory.isSport(metadata: item.activity.metadata) {
            return ATHLTHSportCategory.title(from: item.activity.metadata)
        }
        return HomeRecentCardFormat.activity(activity)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink {
                HomeFollowingWorkoutDetailView(item: item)
            } label: {
                HomeFollowingWorkoutArtwork(item: item, activity: activity, height: 122, embeddedInFeedCard: true)
                    .equatable()
            }.buttonStyle(.plain)

            NavigationLink {
                HomeFollowingWorkoutDetailView(item: item)
            } label: {
                HStack(spacing: 8) {
                    SocialAvatar(profile: item.actor, size: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHSportCategory.feedTitle(item.activity.title, metadata: item.activity.metadata))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            .lineLimit(1)
                        Text(activityTitle + " · " + HomeRecentCardFormat.date(item.activity.createdAt))
                            .font(.caption2).foregroundStyle(ATHLTHTheme.mutedText).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(ATHLTHTheme.mutedText)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
            HomeCompactActivityEngagementRow(item: item)
                .padding(.horizontal, 10).padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.98), in: RoundedRectangle(cornerRadius: 20))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(Color.black.opacity(0.05), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
    }
}

private struct HomeFollowingWorkoutArtwork:
    View, Equatable {
    let item: SocialFeedItem
    let activity: WorkoutActivity
    let height: CGFloat

    var embeddedInFeedCard = false
    // Home uses bundled artwork and recorded summary values only.
    var summaryOnly = false
    @State private var sharedRouteImage: UIImage?

    // Reactions/comments are not artwork inputs. Keep the same rendered
    // route and anatomy when only social engagement changes.
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.activity == rhs.activity &&
        lhs.height == rhs.height &&
        lhs.embeddedInFeedCard == rhs.embeddedInFeedCard &&
        lhs.summaryOnly == rhs.summaryOnly &&
        lhs.item.activity.metadata == rhs.item.activity.metadata
    }

    private var strengthMuscleProfile:
        StrengthMuscleProfile {
        guard activity == .strength,
              let raw =
                item.activity
                    .metadata?["muscle_groups"],
              !raw.isEmpty
        else {
            return .empty
        }

        var scores:
            [StrengthMuscleRegion: Double] =
                [:]

        for muscle in
            raw.split(separator: "|") {
            let regions =
                StrengthMuscleResolver
                    .regions(
                        for:
                            String(muscle)
                    )

            for region in regions {
                scores[
                    region,
                    default: 0
                ] += 1
            }
        }

        return StrengthMuscleProfile(
            activations:
                scores.map {
                    StrengthMuscleActivation(
                        region: $0.key,
                        score: $0.value
                    )
                }
        )
    }

    var body: some View {
        Group {
            if embeddedInFeedCard {
                ATHLTHFeedArtworkOverlay(
                    title: ATHLTHSportCategory.isSport(metadata: item.activity.metadata) ? ATHLTHSportCategory.title(from: item.activity.metadata) : HomeRecentCardFormat.activity(activity), icon: ATHLTHSportCategory.isSport(metadata: item.activity.metadata) ? "sportscourt.fill" : activity.icon, height: height,
                    metrics: .init(
                        duration: HomeRecentCardFormat.number(item, key: "duration_seconds"),
                        distanceMeters: HomeRecentCardFormat.number(item, key: "distance_meters"),
                        exerciseCount: HomeRecentCardFormat.integer(item, key: "exercise_count"),
                        volumeKilograms: HomeRecentCardFormat.number(item, key: "volume_kg"),
                        strength: activity == .strength,
                        showsPace: activity == .running || activity == .walking || activity == .hiking
                    )
                ) { backgroundArtwork }
            } else {
                backgroundArtwork
            }
        }
        .frame(height: height)
        .clipped()
        .task(id: item.activity.metadata?["route_preview"]) {
            guard embeddedInFeedCard, !summaryOnly else { return }
            sharedRouteImage = nil
            guard activity == .running || activity == .walking || activity == .hiking || activity == .cycling else { return }
            // Never request another athlete's private route. Only the
            // already privacy-filtered preview attached to the feed item.
            let shared = WorkoutRouteSharing.decode(item.activity.metadata?["route_preview"])
            guard shared.count >= 2 else { return }
            let locations = shared.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
            let coordinates = HomeActivityRouteSanitizer.sampledCoordinates(from: locations, maximumCount: 96)
            guard coordinates.count >= 2 else { return }
            let rendered = await HomeActivityRouteSnapshotRendererV2.shared.image(coordinates: coordinates)
            guard !Task.isCancelled else { return }
            sharedRouteImage = rendered
        }
    }

    @ViewBuilder private var backgroundArtwork: some View {
        if ATHLTHSportCategory.isSport(metadata: item.activity.metadata) {
            ATHLTHHomeSportsFeedPhoto(height: height)
        } else if activity == .strength && summaryOnly {
            HomeFeedStrengthSummaryArtwork(height: height)
        } else if activity == .strength {
            ATHLTHStrengthCompletedHeroCard(
                profile: strengthMuscleProfile,
                duration: HomeRecentCardFormat.number(item, key: "duration_seconds") ?? 0,
                exerciseCount: HomeRecentCardFormat.integer(item, key: "exercise_count"),
                volumeKilograms: HomeRecentCardFormat.number(item, key: "volume_kg"),
                height: height, compact: true, showsCompletionLabel: false,
                cornerRadius: embeddedInFeedCard ? 0 : nil,
                recentActivityStrip: embeddedInFeedCard && height < 170,
                feedBackgroundOnly: embeddedInFeedCard
            )
        } else if !summaryOnly, let sharedRouteImage {
            Image(uiImage: sharedRouteImage).resizable().scaledToFill().athlthBoundedFill()
        } else if ATHLTHHomeFeedFallbackPolicy.imageName(for: activity) != nil {
            ATHLTHHomeRunningFeedPhoto(height: height)
        } else {
            genericArtwork
        }
    }

    private var genericArtwork:
        some View {
        ZStack {
            LinearGradient(
                colors: artworkColors,
                startPoint:
                    .topLeading,
                endPoint:
                    .bottomTrailing
            )

            Image(
                systemName:
                    activity.icon
            )
            .font(
                .system(
                    size:
                        min(
                            height * 0.68,
                            104
                        ),
                    weight: .medium
                )
            )
            .symbolRenderingMode(
                .hierarchical
            )
            .foregroundStyle(
                Color.white.opacity(
                    0.16
                )
            )
            .offset(x: 92)

            LinearGradient(
                colors: [
                    Color.black.opacity(
                        0.02
                    ),
                    Color.black.opacity(
                        0.30
                    )
                ],
                startPoint:
                    .top,
                endPoint:
                    .bottom
            )
        }
    }

    private var artworkColors:
        [Color] {
        [
            ATHLTHTheme.accentDeep,
            Color(
                red: 0.05,
                green: 0.13,
                blue: 0.12
            )
        ]
    }
}


// MARK: - See all

struct HomePersonalActivityHistoryView:
    View {
    #if ATHLTH_GARMIN_PERSONAL && (DEBUG || ATHLTH_GARMIN_INTERNAL_TEST)
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var garminStore = GarminPersonalLocalStore.shared
    private var garminAccount: UUID? {
        scenePhase == .active && session.signedIn && !session.previewModeEnabled &&
            session.currentRole.canAccessControlCenter
            ? session.profile.userID : nil
    }
    private var privateGarminItems: [HomeActivityStreamItem] {
        guard let account = garminAccount, let snapshot = garminStore.snapshot(for: account) else { return [] }
        return GarminHistoryMatchPolicy.unmatchedForDisplay(snapshot.workouts, local: myWorkouts)
            .map { HomeActivityStreamItem(source: .garmin(account: account, activity: $0)) }
    }
    #endif
    @EnvironmentObject private var health:
        HealthKitManager
    @EnvironmentObject private var strength:
        StrengthWorkoutStore
    @EnvironmentObject private var phoneWorkout:
        IPhoneWorkoutStore
    @EnvironmentObject private var social:
        SocialStore

    @State private var myWorkouts:
        [SocialPublishableWorkout] = []
    @State private var scope:
        HomeActivityScopeFilter
    @State private var type:
        HomeActivityTypeFilter = .all
    @State private var loading = false
    private let showOnlyMine: Bool

    init(
        showOnlyMine: Bool = false
    ) {
        self.showOnlyMine = showOnlyMine
        _scope = State(
            initialValue:
                showOnlyMine
                    ? .mine
                    : .all
        )
    }

    private var allItems:
        [HomeActivityStreamItem] {
        let local = HomeActivityStreamBuilder.make(
            mine: myWorkouts,
            social: social
        )
        #if ATHLTH_GARMIN_PERSONAL && (DEBUG || ATHLTH_GARMIN_INTERNAL_TEST)
        return (local + privateGarminItems).sorted { $0.date > $1.date }
        #else
        return local
        #endif
    }

    private var filtered:
        [HomeActivityStreamItem] {
        allItems.filter { item in
            let scopeMatch: Bool

            if showOnlyMine {
                scopeMatch = item.isMine
            } else {
                switch scope {
                case .all:
                    scopeMatch = true
                case .mine:
                    scopeMatch =
                        item.isMine
                case .following:
                    scopeMatch =
                        !item.isMine
                }
            }

            return scopeMatch &&
                type.includes(
                    item.activity
                )
        }
    }

    var body: some View {
        ZStack {
            ATHLTHPremiumCanvas(
                accent:
                    ATHLTHTheme
                        .vitality
                        .opacity(0.17)
            )
            .ignoresSafeArea()

            ScrollView {
                LazyVStack(
                    spacing: 14
                ) {
                    if !showOnlyMine {
                        scopeBar
                    }
                    typeBar

                    if loading &&
                        myWorkouts.isEmpty {
                        ProgressView()
                            .padding(
                                .vertical,
                                60
                            )
                    } else if filtered.isEmpty {
                        emptyHistory
                    } else {
                        ForEach(filtered) {
                            item in
                            historyItem(item)
                        }
                    }
                }
                .padding(
                    .horizontal,
                    16
                )
                .padding(
                    .top,
                    10
                )
                .padding(
                    .bottom,
                    28
                )
                .frame(maxWidth: 820)
                .frame(
                    maxWidth: .infinity
                )
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle(
            ATHLTHLocalization.choose(
                english:
                    "Activity Log",
                norwegian:
                    "Aktivitetslogg"
            )
        )
        .navigationBarTitleDisplayMode(
            .inline
        )
        .toolbarBackground(
            .hidden,
            for: .navigationBar
        )
        .task {
            await load()

            if !showOnlyMine {
                await social
                    .refreshActivityHistoryFeed()
            }
        }
        .refreshable {
            await load(
                forceRefresh: true
            )

            if !showOnlyMine {
                await social
                    .refreshActivityHistoryFeed()
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for:
                    HomeActivityVisibilityStore
                        .changed
            )
            .receive(on: DispatchQueue.main)
        ) { _ in
            Task {
                await load()
            }
        }
    }

    @ViewBuilder
    private func historyItem(
        _ item:
            HomeActivityStreamItem
    ) -> some View {
        switch item.source {
        case .mine(let workout):
            NavigationLink {
                HomePersonalActivityDestination(
                    workout: workout,
                    strengthWorkout:
                        strengthWorkout(
                            for: workout
                        )
                )
            } label: {
                HomePersonalHistoryCard(
                    workout: workout,
                    strengthWorkout:
                        strengthWorkout(
                            for: workout
                        ),
                    phoneWorkout:
                        localPhoneWorkout(
                            for: workout
                        )
                )
            }
            .buttonStyle(.plain)

        case .garmin(let account, let activity):
            #if ATHLTH_GARMIN_PERSONAL && (DEBUG || ATHLTH_GARMIN_INTERNAL_TEST)
            if garminAccount == account {
                NavigationLink {
                    GarminReadOnlyWorkoutDetail(accountID: account, activityID: activity.workout.id)
                } label: {
                    GarminExistingWorkoutRow(item: activity, possibleDuplicate: false)
                        .padding(12)
                        .background(ATHLTHUnifiedDesign.surface, in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
            }
            #else
            EmptyView()
            #endif
        case .following(let socialItem):
            HomeFollowingSocialFeedCard(
                item: socialItem
            )
        }
    }

    private var summaryHeader:
        some View {
        VStack(
            alignment: .leading,
            spacing: 14
        ) {
            HStack {
                VStack(
                    alignment: .leading,
                    spacing: 4
                ) {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "ACTIVITY",
                            norwegian:
                                "AKTIVITET"
                        )
                    )
                    .font(
                        .caption2.weight(
                            .bold
                        )
                    )
                    .tracking(1.7)
                    .foregroundStyle(
                        ATHLTHTheme
                            .mutedText
                    )

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Your training circle",
                            norwegian:
                                "Din treningssirkel"
                        )
                    )
                    .font(
                        .title2.weight(
                            .bold
                        )
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .primaryText
                    )

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Your workouts plus shared sessions from people you follow.",
                            norwegian:
                                "Dine økter pluss delte økter fra de du følger."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme
                            .mutedText
                    )
                }

                Spacer()

                Image(
                    systemName:
                        "figure.run.circle.fill"
                )
                .font(.title2)
                .foregroundStyle(
                    ATHLTHTheme.accentDeep
                )
                .frame(
                    width: 48,
                    height: 48
                )
                .background(
                    ATHLTHTheme.accentSoft,
                    in: Circle()
                )
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible()),
                    GridItem(.flexible()),
                    GridItem(.flexible())
                ],
                spacing: 9
            ) {
                summaryMetric(
                    "\(allItems.count)",
                    ATHLTHLocalization.choose(
                        english: "Activity",
                        norwegian: "Aktivitet"
                    )
                )

                summaryMetric(
                    "\(myWorkouts.count)",
                    ATHLTHLocalization.choose(
                        english: "Mine",
                        norwegian: "Mine"
                    )
                )

                summaryMetric(
                    "\(followingCount)",
                    ATHLTHLocalization.choose(
                        english: "Following",
                        norwegian: "Følger"
                    )
                )
            }
        }
        .padding(17)
        .background(
            LinearGradient(
                colors: [
                    Color.white.opacity(
                        0.96
                    ),
                    ATHLTHTheme.accentSoft
                        .opacity(0.56)
                ],
                startPoint:
                    .topLeading,
                endPoint:
                    .bottomTrailing
            ),
            in:
                RoundedRectangle(
                    cornerRadius: 28,
                    style: .continuous
                )
        )
    }

    private var scopeBar:
        some View {
        HStack(spacing: 8) {
            ForEach(
                HomeActivityScopeFilter
                    .allCases
            ) { option in
                Button {
                    withAnimation(
                        .snappy(
                            duration: 0.22
                        )
                    ) {
                        scope = option
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(
                            systemName:
                                scopeIcon(
                                    option
                                )
                        )
                        .font(.caption)

                        Text(option.title)
                    }
                    .font(
                        .caption.weight(
                            .semibold
                        )
                    )
                    .foregroundStyle(
                        scope == option
                            ? Color.white
                            : ATHLTHTheme
                                .primaryText
                    )
                    .frame(
                        maxWidth:
                            .infinity
                    )
                    .frame(height: 38)
                    .background(
                        scope == option
                            ? ATHLTHTheme
                                .accentDeep
                            : Color.white
                                .opacity(
                                    0.74
                                ),
                        in: Capsule()
                    )
                    .overlay {
                        Capsule()
                            .stroke(
                                scope == option
                                    ? Color.clear
                                    : Color.black
                                        .opacity(
                                            0.045
                                        ),
                                lineWidth:
                                    0.8
                            )
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(
            Color.white.opacity(
                0.54
            ),
            in:
                RoundedRectangle(
                    cornerRadius: 24,
                    style: .continuous
                )
        )
    }

    private var typeBar:
        some View {
        ScrollView(
            .horizontal,
            showsIndicators: false
        ) {
            HStack(spacing: 8) {
                ForEach(
                    HomeActivityTypeFilter
                        .allCases
                ) { option in
                    Button {
                        withAnimation(
                            .snappy(
                                duration: 0.22
                            )
                        ) {
                            type = option
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(
                                systemName:
                                    option
                                        .systemImage
                            )
                            .font(.caption)

                            Text(option.title)
                        }
                        .font(
                            .caption.weight(
                                .semibold
                            )
                        )
                        .foregroundStyle(
                            type == option
                                ? Color.white
                                : ATHLTHTheme
                                    .primaryText
                        )
                        .padding(
                            .horizontal,
                            13
                        )
                        .frame(height: 36)
                        .background(
                            type == option
                                ? ATHLTHTheme
                                    .accentDeep
                                : Color.white
                                    .opacity(
                                        0.80
                                    ),
                            in: Capsule()
                        )
                        .overlay {
                            Capsule()
                                .stroke(
                                    type == option
                                        ? Color.clear
                                        : Color.black
                                            .opacity(
                                                0.045
                                            ),
                                    lineWidth:
                                        0.8
                                )
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(
                .horizontal,
                2
            )
        }
    }

    private func scopeIcon(
        _ option:
            HomeActivityScopeFilter
    ) -> String {
        switch option {
        case .all:
            return "square.stack.3d.up.fill"
        case .mine:
            return "person.crop.circle.fill"
        case .following:
            return "person.2.fill"
        }
    }

    private var emptyHistory:
        some View {
        ContentUnavailableView(
            ATHLTHLocalization.choose(
                english:
                    "No workouts here",
                norwegian:
                    "Ingen økter her"
            ),
            systemImage:
                "figure.run.circle",
            description:
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "Try another filter, or complete a workout.",
                        norwegian:
                            "Prøv et annet filter, eller fullfør en økt."
                    )
                )
        )
        .padding(
            .vertical,
            48
        )
    }

    @MainActor
    private func load(
        forceRefresh: Bool = false
    ) async {
        loading = true
        defer {
            loading = false
        }

        if forceRefresh &&
            health
                .hasRequestedAuthorization {
            await health.refreshAll()
        }

        let healthSummaries:
            [WorkoutSummary]

        if health
            .hasRequestedAuthorization,
           let fetched =
                try? await health
                    .workoutHistory() {
            healthSummaries = fetched
        } else {
            healthSummaries =
                health.workouts
        }

        myWorkouts =
            HomePersonalWorkoutCatalog
                .merge(
                    healthSummaries:
                        healthSummaries,
                    strengthHistory:
                        strength
                            .workoutHistory,
                    phoneHistory:
                        phoneWorkout
                            .history,
                    excludedIDs:
                        HomeActivityVisibilityStore
                            .hiddenWorkoutIDs(
                                userID:
                                    social.currentUserID
                            )
                )
    }

    private func summaryMetric(
        _ value: String,
        _ title: String
    ) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(
                    .headline.weight(
                        .bold
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme
                        .primaryText
                )

            Text(title)
                .font(.caption2)
                .foregroundStyle(
                    ATHLTHTheme
                        .mutedText
                )
        }
        .frame(
            maxWidth: .infinity
        )
        .padding(
            .vertical,
            10
        )
        .background(
            Color.white.opacity(
                0.64
            ),
            in:
                RoundedRectangle(
                    cornerRadius: 15,
                    style: .continuous
                )
        )
    }

    private var followingCount:
        Int {
        allItems.filter {
            !$0.isMine
        }
        .count
    }

    private func strengthWorkout(
        for workout:
            SocialPublishableWorkout
    ) -> StrengthWorkoutLog? {
        HomePersonalWorkoutCatalog
            .strengthWorkout(
                for: workout,
                in:
                    strength
                        .workoutHistory
            )
    }

    private func localPhoneWorkout(
        for workout:
            SocialPublishableWorkout
    ) -> PhoneWorkout? {
        HomePersonalWorkoutCatalog
            .phoneWorkout(
                for: workout,
                in:
                    phoneWorkout
                        .history
            )
    }
}

// MARK: - Own history card

private struct HomePersonalHistoryCard:
    View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var health: HealthKitManager
    let workout: SocialPublishableWorkout
    let strengthWorkout: StrengthWorkoutLog?
    let phoneWorkout: PhoneWorkout?

    var body: some View {
        VStack(
            alignment: .leading,
            spacing: 0
        ) {
            HomePersonalWorkoutVisual(
                health: health,
                workout: workout,
                strengthWorkout:
                    strengthWorkout,
                phoneWorkout:
                    phoneWorkout,
                height: ATHLTHRecentActivityLayoutPolicy.historyArtworkHeight,
                embeddedInFeedCard: true
            )

            VStack(
                alignment: .leading,
                spacing: 10
            ) {
                HStack(
                    alignment:
                        .firstTextBaseline
                ) {
                    VStack(
                        alignment: .leading,
                        spacing: 3
                    ) {
                        Text(
                            ATHLTHLocalization.choose(
                                english: "YOUR WORKOUT",
                                norwegian: "DIN ØKT"
                            )
                        )
                        .font(
                            .system(
                                size: 9,
                                weight: .bold
                            )
                        )
                        .tracking(1.1)
                        .foregroundStyle(
                            ATHLTHTheme
                                .accentDeep
                        )

                        Text(ATHLTHCompletedWorkoutNames.name(for: workout.id, userID: session.profile.userID).map { workout.isSports && ATHLTHSportCategory.isGenericTitle($0) ? workout.feedTitle : $0 } ?? workout.feedTitle)
                            .font(
                                .title3.weight(
                                    .bold
                                )
                            )
                            .foregroundStyle(
                                ATHLTHTheme
                                    .primaryText
                            )

                        Text(
                            workout.startDate
                                .formatted(
                                    date:
                                        .abbreviated,
                                    time:
                                        .shortened
                                )
                        )
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )
                    }

                    Spacer()

                    Text(workout.source)
                        .font(
                            .caption2.weight(
                                .semibold
                            )
                        )
                        .foregroundStyle(
                            ATHLTHTheme
                                .accentDeep
                        )
                        .padding(
                            .horizontal,
                            9
                        )
                        .frame(height: 27)
                        .background(
                            ATHLTHTheme
                                .accentSoft
                                .opacity(
                                    0.75
                                ),
                            in: Capsule()
                        )
                }

                metricRow

                HStack(spacing: 9) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 23, weight: .medium))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .frame(width: 30, height: 30)
                    Text(
                        session.profile.displayName.isEmpty
                            ? ATHLTHLocalization.choose(
                                english: "My profile", norwegian: "Min profil"
                            )
                            : session.profile.displayName
                    )
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .accessibilityIdentifier("athlth-history-activity-username")


                if let strengthWorkout {
                    let names =
                        strengthWorkout
                            .exercises
                            .filter {
                                $0.isCompleted ||
                                $0.sets.contains(
                                    where: {
                                        $0.isCompleted
                                    }
                                )
                            }
                            .prefix(5)
                            .map {
                                $0.exercise.name
                            }

                    if !names.isEmpty {
                        Text(
                            names.joined(
                                separator: " · "
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )
                        .lineLimit(2)
                    }
                }
            }
            .padding(
                .horizontal,
                15
            )
            .padding(
                .vertical,
                14
            )
        }
        .background(
            LinearGradient(
                colors: [
                    Color.white.opacity(
                        0.96
                    ),
                    ATHLTHTheme
                        .surfaceSage
                        .opacity(0.78)
                ],
                startPoint:
                    .topLeading,
                endPoint:
                    .bottomTrailing
            ),
            in:
                RoundedRectangle(
                    cornerRadius: 24,
                    style: .continuous
                )
        )
        .clipShape(
            RoundedRectangle(
                cornerRadius: 24,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 24,
                style: .continuous
            )
            .stroke(
                ATHLTHTheme
                    .vitality
                    .opacity(
                        0.07
                    ),
                lineWidth: 0.8
            )
        }
        .shadow(
            color:
                Color.black.opacity(
                    0.035
                ),
            radius: 12,
            y: 5
        )
    }

    private var metricRow:
        some View {
        HStack(spacing: 0) {
            historyMetric(
                ATHLTHLocalization.choose(
                    english: "Time",
                    norwegian: "Tid"
                ),
                durationText
            )

            divider

            if workout.activity ==
                .strength {
                historyMetric(
                    ATHLTHLocalization.choose(
                        english: "Exercises",
                        norwegian: "Øvelser"
                    ),
                    workout
                        .strengthExerciseCount
                        .map(String.init) ??
                    "—"
                )
            } else {
                historyMetric(
                    ATHLTHLocalization.choose(
                        english: "Distance",
                        norwegian: "Distanse"
                    ),
                    distanceText
                )
            }

            divider

            historyMetric(
                workout.activity ==
                    .strength
                    ? ATHLTHLocalization
                        .choose(
                            english: "Volume",
                            norwegian: "Volum"
                        )
                    : ATHLTHLocalization
                        .choose(
                            english: "Energy",
                            norwegian: "Energi"
                        ),
                tertiaryMetricText
            )
        }
    }

    private func historyMetric(
        _ title: String,
        _ value: String
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 2
        ) {
            Text(title.uppercased())
                .font(
                    .system(
                        size: 8.5,
                        weight: .bold
                    )
                )
                .tracking(0.8)
                .foregroundStyle(
                    ATHLTHTheme
                        .mutedText
                )

            Text(value)
                .font(
                    .caption.weight(
                        .semibold
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme
                        .primaryText
                )
                .lineLimit(1)
        }
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
    }

    private var divider:
        some View {
        Rectangle()
            .fill(
                ATHLTHTheme
                    .divider
                    .opacity(0.65)
            )
            .frame(
                width: 1,
                height: 28
            )
            .padding(
                .horizontal,
                10
            )
    }

    private var durationText:
        String {
        let minutes =
            max(
                Int(
                    (
                        workout.duration /
                        60
                    )
                    .rounded()
                ),
                0
            )

        if minutes >= 60 {
            return "\(minutes / 60)h \(minutes % 60)m"
        }

        return "\(minutes) min"
    }

    private var distanceText:
        String {
        guard let meters =
                workout.distanceMeters,
              meters > 0
        else {
            return "—"
        }

        return String(
            format: "%.2f km",
            meters / 1_000
        )
    }

    private var tertiaryMetricText:
        String {
        if workout.activity ==
            .strength,
           let volume =
                workout
                    .strengthTotalVolumeKilograms,
           volume > 0 {
            return volume >= 1_000
                ? String(
                    format: "%.1f t",
                    volume / 1_000
                )
                : String(
                    format: "%.0f kg",
                    volume
                )
        }

        if let calories =
                workout
                    .activeEnergyKilocalories,
           calories > 0 {
            return "\(Int(calories.rounded())) kcal"
        }

        return "—"
    }
}

// MARK: - Social activity feed card

private struct HomeFollowingSocialFeedCard: View {
    @EnvironmentObject private var social: SocialStore

    let item: SocialFeedItem

    @State private var commentText = ""
    @State private var showingComments = false

    private var activity: WorkoutActivity {
        HomeFollowingWorkoutPresentation
            .activity(for: item)
    }

    private var isLiked: Bool {
        guard let userID = social.currentUserID else {
            return false
        }
        return item.reactions.contains {
            $0.userID == userID &&
            $0.reaction == .heart
        }
    }

    private var caption: String? {
        let value =
            item.activity.metadata?["caption"] ??
            item.activity.metadata?["note"] ??
            item.activity.subtitle
        guard let value,
              !value.trimmingCharacters(
                in: .whitespacesAndNewlines
              ).isEmpty else {
            return nil
        }
        return value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink {
                HomeFollowingWorkoutDetailView(
                    item: item
                )
            } label: {
                HomeFollowingWorkoutArtwork(
                    item: item,
                    activity: activity,
                    height: ATHLTHRecentActivityLayoutPolicy.historyArtworkHeight,
                    embeddedInFeedCard: true
                )
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 11) {
                Text(ATHLTHSportCategory.feedTitle(item.activity.title, metadata: item.activity.metadata))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(ATHLTHTheme.primaryText)

                metrics

                HStack(spacing: 10) {
                    NavigationLink {
                        FriendProfileView(
                            userID: item.actor.userID
                        )
                    } label: {
                        SocialAvatar(
                            profile: item.actor,
                            size: 30
                        )
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.actor.resolvedName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.primaryText)

                        if !item.actor.usernameLabel.isEmpty {
                            Text(item.actor.usernameLabel)
                                .font(.caption2)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                    }

                    Spacer()

                    Text(HomeRecentCardFormat.date(item.activity.createdAt))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }


                if let caption {
                    Text(caption)
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .lineLimit(3)
                }

                if item.reactions.count > 0 ||
                    item.comments.count > 0 {
                    HStack {
                        if item.reactions.count > 0 {
                            Text(
                                "\(item.reactions.count) " +
                                ATHLTHLocalization.choose(
                                    english: "likes",
                                    norwegian: "liker"
                                )
                            )
                        }

                        Spacer()

                        if item.comments.count > 0 {
                            Button {
                                showingComments = true
                            } label: {
                                Text(
                                    "\(item.comments.count) " +
                                    ATHLTHLocalization.choose(
                                        english: "comments",
                                        norwegian: "kommentarer"
                                    )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }

                Divider().opacity(0.55)

                HStack(spacing: 8) {
                    Button {
                        Task {
                            await social.setReaction(
                                activityID: item.id,
                                reaction:
                                    isLiked ? nil : .heart
                            )
                        }
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Like",
                                norwegian: "Lik"
                            ),
                            systemImage:
                                isLiked
                                ? "heart.fill"
                                : "heart"
                        )
                        .foregroundStyle(
                            isLiked
                            ? Color.red
                            : ATHLTHTheme.primaryText
                        )
                    }

                    Button {
                        showingComments = true
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Comment",
                                norwegian: "Kommenter"
                            ),
                            systemImage: "bubble.left"
                        )
                    }

                    Spacer()

                    ShareLink(
                        item: ATHLTHSportCategory.feedTitle(item.activity.title, metadata: item.activity.metadata)
                    ) {
                        Image(
                            systemName:
                                "square.and.arrow.up"
                        )
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)
                .buttonStyle(.plain)
            }
            .padding(14)
        }
        .background(
            Color.white.opacity(0.97),
            in: RoundedRectangle(
                cornerRadius: 26,
                style: .continuous
            )
        )
        .clipShape(
            RoundedRectangle(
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
                Color.black.opacity(0.045),
                lineWidth: 0.8
            )
        }
        .shadow(
            color: Color.black.opacity(0.04),
            radius: 14,
            y: 6
        )
        .sheet(isPresented: $showingComments) {
            HomeActivityCommentsSheet(
                item: item
            )
        }
    }

    @ViewBuilder
    private var metrics: some View {
        HStack(spacing: 14) {
            if let distance =
                    HomeFollowingWorkoutPresentation
                        .distanceText(for: item) {
                Label(distance, systemImage: "ruler")
            }

            if let duration =
                    HomeFollowingWorkoutPresentation
                        .durationText(for: item) {
                Label(duration, systemImage: "clock")
            }

            if activity == .strength,
               let volume =
                    HomeFollowingWorkoutPresentation
                        .volumeText(for: item) {
                Label(volume, systemImage: "scalemass.fill")
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(ATHLTHTheme.primaryText)
    }

}

private struct HomeActivityCommentsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var social: SocialStore

    let item: SocialFeedItem
    @State private var text = ""

    private var currentItem: SocialFeedItem {
        social.ownPublishedWorkouts.first(where: { $0.id == item.id }) ??
        social.feed.first(where: { $0.id == item.id }) ?? item
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(currentItem.comments) { comment in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "person.crop.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(ATHLTHTheme.mutedText)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(comment.body)
                                        .font(.subheadline)
                                        .foregroundStyle(ATHLTHTheme.primaryText)

                                    Text(
                                        comment.createdAt,
                                        style: .relative
                                    )
                                    .font(.caption2)
                                    .foregroundStyle(ATHLTHTheme.mutedText)
                                }

                                Spacer()
                            }
                            .padding(12)
                            .background(
                                Color.black.opacity(0.025),
                                in: RoundedRectangle(
                                    cornerRadius: 16,
                                    style: .continuous
                                )
                            )
                        }
                    }
                    .padding(16)
                }

                HStack(spacing: 10) {
                    TextField(
                        ATHLTHLocalization.choose(
                            english: "Write a comment…",
                            norwegian: "Skriv en kommentar…"
                        ),
                        text: $text
                    )
                    .textFieldStyle(.plain)

                    Button {
                        let body =
                            text.trimmingCharacters(
                                in: .whitespacesAndNewlines
                            )
                        guard !body.isEmpty else { return }
                        text = ""
                        Task {
                            await social.addComment(
                                activityID: item.id,
                                body: body
                            )
                        }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .background(.ultraThinMaterial)
            }
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english: "Comments",
                    norwegian: "Kommentarer"
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Done",
                            norwegian: "Ferdig"
                        )
                    ) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Following history card

private struct HomeFollowingHistoryCard:
    View {
    let item: SocialFeedItem

    private var activity:
        WorkoutActivity {
        HomeFollowingWorkoutPresentation
            .activity(for: item)
    }

    var body: some View {
        VStack(
            alignment: .leading,
            spacing: 0
        ) {
            HomeFollowingWorkoutArtwork(
                item: item,
                activity: activity,
                height: ATHLTHRecentActivityLayoutPolicy.historyArtworkHeight,
                embeddedInFeedCard: true
            )
            .overlay(
                alignment:
                    .bottomLeading
            ) {
                HStack(spacing: 10) {
                    SocialAvatar(
                        profile: item.actor,
                        size: 38
                    )

                    VStack(
                        alignment: .leading,
                        spacing: 2
                    ) {
                        Text(
                            item.actor
                                .resolvedName
                        )
                        .font(
                            .subheadline
                                .weight(
                                    .bold
                                )
                        )
                        .foregroundStyle(.white)

                        Text(
                            item.activity
                                .createdAt,
                            style: .relative
                        )
                        .font(.caption2)
                        .foregroundStyle(
                            Color.white.opacity(
                                0.75
                            )
                        )
                    }
                }
                .padding(14)
            }

            VStack(
                alignment: .leading,
                spacing: 11
            ) {
                Text(
                    ATHLTHSportCategory.feedTitle(item.activity.title, metadata: item.activity.metadata)
                )
                .font(
                    .title3.weight(
                        .bold
                    )
                )
                .foregroundStyle(
                    ATHLTHTheme.primaryText
                )

                HStack(spacing: 8) {
                    if let distance =
                            HomeFollowingWorkoutPresentation
                                .distanceText(
                                    for: item
                                ) {
                        socialMetric(
                            distance,
                            icon:
                                "ruler"
                        )
                    }

                    if let duration =
                            HomeFollowingWorkoutPresentation
                                .durationText(
                                    for: item
                                ) {
                        socialMetric(
                            duration,
                            icon:
                                "clock"
                        )
                    }

                    if activity == .strength,
                       let volume =
                            HomeFollowingWorkoutPresentation
                                .volumeText(
                                    for: item
                                ) {
                        socialMetric(
                            volume,
                            icon:
                                "scalemass.fill"
                        )
                    } else if let subtitle =
                                item.activity
                                    .subtitle,
                              !subtitle.isEmpty,
                              HomeFollowingWorkoutPresentation
                                .distanceText(
                                    for: item
                                ) == nil {
                        socialMetric(
                            subtitle,
                            icon:
                                activity.icon
                        )
                    }
                }

                if activity == .strength,
                   let strengthText =
                        HomeFollowingWorkoutPresentation
                            .strengthDetailText(
                                for: item
                            ) {
                    Text(strengthText)
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme
                                .mutedText
                        )
                        .lineLimit(2)
                }
            }
            .padding(16)
        }
        .background(
            Color.white.opacity(0.96),
            in:
                RoundedRectangle(
                    cornerRadius: 28,
                    style: .continuous
                )
        )
        .clipShape(
            RoundedRectangle(
                cornerRadius: 28,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 28,
                style: .continuous
            )
            .stroke(
                Color.black.opacity(
                    0.04
                ),
                lineWidth: 0.8
            )
        }
    }

    private func socialMetric(
        _ text: String,
        icon: String
    ) -> some View {
        Label(
            text,
            systemImage: icon
        )
        .font(
            .caption.weight(
                .semibold
            )
        )
        .foregroundStyle(
            ATHLTHTheme.primaryText
        )
        .padding(
            .horizontal,
            9
        )
        .frame(height: 30)
        .background(
            Color.black.opacity(
                0.035
            ),
            in: Capsule()
        )
        .lineLimit(1)
    }
}

/// Empty muscle data should never render an inactive two-body atlas.
/// Shared by personal workouts and workouts in the activity feed.
enum HomeStrengthArtworkPolicy {
    static func usesFallbackPhoto(
        _ profile: StrengthMuscleProfile
    ) -> Bool {
        profile.activations.isEmpty
    }
}

/// Reusable premium background for strength cards in the activity log.
/// Uses the already bundled high-resolution strength artwork rather than
/// the tiny legacy 2.8 KB empty-workout image (which pixelated on iPhone).
/// No network request or per-card image loading is needed.
private struct HomePremiumStrengthStudioBackground: View {
    let height: CGFloat
    let preservesMuscleContrast: Bool

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Image("StrengthFeedGym")
                    .resizable()
                    .scaledToFill()
                    .frame(
                        width: proxy.size.width,
                        height: proxy.size.height
                    )
                    .clipped()
                    .saturation(0.78)
                    .contrast(0.86)

                // Light, sun-drenched photographic grade that preserves
                // details at the edges while the anatomy floats above it.
                LinearGradient(
                    stops: [
                        .init(color: Color(red: 0.99, green: 0.96, blue: 0.90)
                            .opacity(preservesMuscleContrast ? 0.24 : 0.12),
                              location: 0),
                        .init(color: Color.white
                            .opacity(preservesMuscleContrast ? 0.21 : 0.08),
                              location: 0.50),
                        .init(color: Color(red: 0.96, green: 0.94, blue: 0.91)
                            .opacity(preservesMuscleContrast ? 0.20 : 0.10),
                              location: 1)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )

                LinearGradient(
                    colors: [
                        Color.white.opacity(0.27),
                        Color.clear,
                        Color.black.opacity(0.10)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .frame(height: height)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct HomeStrengthMuscleArtwork:
    View {
    let profile: StrengthMuscleProfile
    let height: CGFloat

    private let activationTint =
        Color(
            red: 0.93,
            green: 0.32,
            blue: 0.22
        )

    var body: some View {
        GeometryReader { proxy in
            Group {
                if HomeStrengthArtworkPolicy.usesFallbackPhoto(profile) {
                    // No recorded muscle groups: show the selected premium
                    // strength photo instead of two inactive body diagrams.
                    // Workout time remains live in the existing activity card.
                    HomePremiumStrengthStudioBackground(
                        height: height,
                        preservesMuscleContrast: false
                    )
                    .accessibilityLabel(
                        ATHLTHLocalization.choose(
                            english: "Premium strength studio",
                            norwegian: "Styrkestudio"
                        )
                    )
                } else {
                    muscleMapArtwork
                }
            }
            .frame(
                width: proxy.size.width,
                height: height
            )
            .clipped()
        }
        .frame(height: height)
    }

    private var muscleMapArtwork: some View {
        GeometryReader { proxy in
            ZStack {
                // Premium studio photography replaces the old flat atlas
                // gradient. The anatomical map and its geometry stay intact.
                HomePremiumStrengthStudioBackground(
                    height: height,
                    preservesMuscleContrast: true
                )

                // Soft center scrim makes fine anatomical lines legible
                // without hiding the sunlit studio around the figures.
                RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .fill(Color.white.opacity(0.46))
                    .frame(
                        width: min(max(height * 1.82, 204),
                                   max(proxy.size.width - 28, 1)),
                        height: max(height - 8, 1)
                    )
                    .blur(radius: 17)
                    .allowsHitTesting(false)

                HStack(spacing: 0) {
                    figureGlow
                    figureGlow
                }
                .frame(
                    width:
                        min(
                            proxy.size.width,
                            260
                        ),
                    height:
                        max(
                            height,
                            118
                        )
                )

                Rectangle()
                    .fill(
                        Color.black.opacity(
                            0.045
                        )
                    )
                    .frame(
                        width: 0.7,
                        height:
                            max(
                                height - 32,
                                80
                            )
                    )

                StrengthMuscleMapView(
                    profile: profile,
                    compact: true,
                    style: .activation,
                    presentation: .home,
                    activationTint:
                        activationTint
                )
                // Full-length figures with readable muscle detail.
                // Keep the lower feet clear of the front/back caption pills.
                .frame(
                    width: min(
                        max(height * 1.68, 184),
                        max(proxy.size.width - 12, 1)
                    ),
                    height: max(height - 26, 80)
                )
                .offset(y: -9)

                VStack {
                    Spacer()

                    HStack {
                        atlasLabel(
                            ATHLTHLocalization.choose(
                                english: "FRONT",
                                norwegian: "FORSIDE"
                            )
                        )

                        Spacer()

                        atlasLabel(
                            ATHLTHLocalization.choose(
                                english: "BACK",
                                norwegian: "BAKSIDE"
                            )
                        )
                    }
                    .frame(
                        width:
                            min(
                                proxy.size.width -
                                    64,
                                154
                            )
                    )
                    .padding(.bottom, 7)
                }

                LinearGradient(
                    colors: [
                        Color.white.opacity(
                            0.24
                        ),
                        Color.clear,
                        Color.black.opacity(
                            0.028
                        )
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
            }
            .frame(
                width: proxy.size.width,
                height: proxy.size.height
            )
            .clipped()
        }
        .frame(height: height)
        .clipped()
        .accessibilityHidden(true)
    }

    private var figureGlow:
        some View {
        RadialGradient(
            colors: [
                activationTint.opacity(
                    0.14
                ),
                activationTint.opacity(
                    0.045
                ),
                Color.clear
            ],
            center: .center,
            startRadius: 3,
            endRadius: 76
        )
    }

    private func atlasLabel(
        _ text: String
    ) -> some View {
        Text(text)
            .font(
                .system(
                    size: 7.5,
                    weight: .bold
                )
            )
            .tracking(0.7)
            .foregroundStyle(
                ATHLTHTheme
                    .mutedText
                    .opacity(0.78)
            )
            .padding(
                .horizontal,
                7
            )
            .frame(height: 17)
            .background(
                Color.white.opacity(
                    0.74
                ),
                in: Capsule()
            )
    }
}

// MARK: - Strength visual without recorded muscle groups

/// The photographic strength card is an empty-muscle-data state only.
/// When there are resolved muscle activations we keep the original muscle
/// atlas, including its colors, labels and workout-specific highlights.
enum HomeStrengthRecentCardMetrics {
    static func showsPhoto(for profile: StrengthMuscleProfile) -> Bool {
        HomeStrengthArtworkPolicy.usesFallbackPhoto(profile)
    }

    static func durationText(_ seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds > 0 else { return nil }
        let minutes = max(1, Int((seconds / 60).rounded()))
        return "\(minutes) min"
    }

    static func detailText(
        exerciseCount: Int?, completedSetCount: Int?
    ) -> String? {
        let exercises = exerciseCount.flatMap { $0 > 0 ? $0 : nil }
        let sets = completedSetCount.flatMap { $0 > 0 ? $0 : nil }

        let exerciseText = exercises.map {
            ATHLTHLocalization.format(
                english: "%d exercises",
                norwegian: "%d øvelser",
                $0
            )
        }
        let setText = sets.map {
            ATHLTHLocalization.format(
                english: "%d sets", norwegian: "%d sett", $0
            )
        }
        let values = [exerciseText, setText].compactMap { $0 }
        return values.isEmpty ? nil : values.joined(separator: " · ")
    }
}

private struct HomeStrengthRecentPhotoArtwork: View {
    let duration: TimeInterval
    let exerciseCount: Int?
    let completedSetCount: Int?
    let height: CGFloat

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottomLeading) {
                Image("StrengthFeedGym")
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .saturation(0.85)
                    .contrast(0.90)

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black.opacity(0.14), location: 0.38),
                        .init(color: .black.opacity(0.76), location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 3) {
                    if let main = HomeStrengthRecentCardMetrics.durationText(duration) {
                        Text(main)
                            .font(.system(size: min(height * 0.24, 30),
                                          weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }

                    if let detail = HomeStrengthRecentCardMetrics.detailText(
                        exerciseCount: exerciseCount,
                        completedSetCount: completedSetCount
                    ) {
                        Text(detail)
                            .font(.system(size: min(height * 0.105, 15),
                                          weight: .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                    }
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
                .padding(.horizontal, 13)
                .padding(.bottom, 11)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .frame(height: height)
        .accessibilityElement(children: .combine)
    }
}

// Home must never render anatomy or create a map merely because a card
// becomes visible. Reuse the existing bundled gym photo behind the metric overlay.
private struct HomeFeedStrengthSummaryArtwork: View {
    let height: CGFloat

    var body: some View {
        GeometryReader { geometry in
            Image("StrengthFeedGym")
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .overlay {
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.30)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - Rich own-workout visual

private struct HomePersonalWorkoutVisual:
    View {
    // The artwork is data-backed but must not observe every live HealthKit
    // metric; the parent handles workout-list invalidation explicitly.
    let health: HealthKitManager
    let workout: SocialPublishableWorkout
    let strengthWorkout: StrengthWorkoutLog?
    let phoneWorkout: PhoneWorkout?
    let height: CGFloat
    var recentActivityStrip = false
    var embeddedInFeedCard = false
    var summaryOnly = false

    @State private var hasLoadedRoute = false
    @State private var routePreviewImage: UIImage?
    @State private var treadmillAverageHeartRate: Double?

    private var hasLocalRoute:
        Bool {
        (phoneWorkout?
            .points
            .count ?? 0) >= 2
    }

    private var muscleProfile:
        StrengthMuscleProfile {
        if let strengthWorkout {
            let actual = StrengthMuscleProfileBuilder.make(
                workout: strengthWorkout,
                library: []
            ).profile
            if !actual.activations.isEmpty {
                return actual
            }
        }

        guard let groups =
                workout
                    .strengthMuscleGroups,
              !groups.isEmpty
        else {
            return .empty
        }

        var scores:
            [StrengthMuscleRegion: Double] =
                [:]

        for raw in groups {
            for region in
                StrengthMuscleResolver
                    .regions(
                        for: raw
                    ) {
                scores[
                    region,
                    default: 0
                ] += 1
            }
        }

        return StrengthMuscleProfile(
            activations:
                scores.map {
                    StrengthMuscleActivation(
                        region: $0.key,
                        score: $0.value
                    )
                }
        )
    }

    var body: some View {
        Group {
            if (recentActivityStrip || embeddedInFeedCard) &&
                !(workout.activity == .running && workout.isIndoor == true) {
                ATHLTHFeedArtworkOverlay(
                    title: workout.isSports ? workout.sportsActivityTitle : HomeRecentCardFormat.activity(workout.activity),
                    icon: workout.presentationIcon, height: height,
                    metrics: .init(
                        duration: workout.duration, distanceMeters: workout.distanceMeters,
                        exerciseCount: workout.strengthExerciseCount ?? strengthWorkout?.exercises.count,
                        volumeKilograms: workout.strengthTotalVolumeKilograms ?? strengthWorkout?.totalVolumeKilograms,
                        strength: workout.activity == .strength,
                        showsPace: workout.activity == .running || workout.activity == .walking || workout.activity == .hiking
                    ),
                    averageHeartRate: workout.isSports ? workout.recordedAverageHeartRate : workout.strengthWorkoutAverageHeartRateBPM
                ) { background }
            } else {
                background
            }
        }
            .frame(height: height)
            .clipped()
            .task(id: workout.id) {
                guard !summaryOnly else { return }
                await loadRoutePreviewIfNeeded()
                await loadTreadmillHeartRateIfNeeded()
            }
    }

    @ViewBuilder
    private var background:
        some View {
        if workout.isSports {
            ATHLTHHomeSportsFeedPhoto(height: height)
        } else if workout.activity == .running,
           workout.isIndoor == true {
            HomeTreadmillRecentArtwork(
                workout: workout,
                averageHeartRate: summaryOnly ? workout.recordedAverageHeartRate : treadmillAverageHeartRate,
                height: height
            )
        } else if workout.activity == .strength && summaryOnly {
            HomeFeedStrengthSummaryArtwork(height: height)
        } else if workout.activity ==
            .strength {
            strengthBackground
        } else if !summaryOnly, isOutdoorActivity,
                  (hasLocalRoute ||
                   hasLoadedRoute) {
            routeMap
        } else {
            genericBackground
        }
    }

    private var strengthBackground: some View {
        ATHLTHStrengthCompletedHeroCard(
            profile: muscleProfile,
            duration: workout.duration,
            exerciseCount: workout.strengthExerciseCount
                ?? strengthWorkout?.exercises.count,
            volumeKilograms: workout.strengthTotalVolumeKilograms
                ?? strengthWorkout?.totalVolumeKilograms,
            height: height,
            compact: height < 250,
            showsCompletionLabel: height >= 220,
            cornerRadius: (recentActivityStrip || embeddedInFeedCard) ? 0 : nil,
            recentActivityStrip: recentActivityStrip,
            feedBackgroundOnly: recentActivityStrip || embeddedInFeedCard
        )
    }

    private var routeMap:
        some View {
        ZStack {
            if let routePreviewImage {
                Image(uiImage: routePreviewImage)
                    .resizable()
                    .scaledToFill()
                    .athlthBoundedFill()
            } else {
                // The GPS route may be available while its map snapshot is
                // still loading or could not render. Never show the dark
                // generic banner for a run in that state.
                genericBackground
            }
        }
        .overlay {
            LinearGradient(
                colors: [
                    Color.black.opacity(0.08),
                    Color.clear,
                    Color.black.opacity(0.18)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    @ViewBuilder
    private var genericBackground:
        some View {
        if ATHLTHHomeFeedFallbackPolicy.imageName(for: workout.activity) != nil {
            ATHLTHHomeRunningFeedPhoto(height: height)
        } else {
            ZStack {
                LinearGradient(
                    colors: [
                        visualAccent.opacity(
                        0.88
                    ),
                    Color(
                        red: 0.07,
                        green: 0.08,
                        blue: 0.10
                    )
                ],
                startPoint:
                    .topLeading,
                endPoint:
                    .bottomTrailing
            )

            Image(
                systemName:
                    workout.activity.icon
            )
            .font(
                .system(
                    size:
                        min(
                            height * 0.56,
                            96
                        ),
                    weight: .medium
                )
            )
            .symbolRenderingMode(
                .hierarchical
            )
            .foregroundStyle(
                Color.white.opacity(
                    0.13
                )
            )
            .offset(x: 94)
            }
        }
    }

    @MainActor
    private func loadRoutePreviewIfNeeded()
        async {
        guard isOutdoorActivity else {
            return
        }

        let route: [CLLocation]
        if let points =
                phoneWorkout?
                    .points,
           points.count >= 2 {
            route =
                points.map(\.location)
        } else {
            route = await health.workoutRoute(
                for: workout.id
            )
        }

        guard !Task.isCancelled else {
            return
        }

        hasLoadedRoute =
            route.count >= 2

        let coordinates =
            HomeActivityRouteSanitizer
                .sampledCoordinates(
                    from: route,
                    maximumCount: 96
                )

        guard coordinates.count >= 2 else {
            return
        }

        let rendered =
            await HomeActivityRouteSnapshotRendererV2
                .shared
                .image(
                    coordinates: coordinates
                )

        guard !Task.isCancelled else {
            return
        }

        routePreviewImage = rendered
    }

    @MainActor
    private func loadTreadmillHeartRateIfNeeded() async {
        guard workout.activity == .running,
              workout.isIndoor == true else {
            treadmillAverageHeartRate = nil
            return
        }
        // Optional: show a heart-rate value only when HealthKit has one.
        // Never substitute the numbers from the design illustration.
        let detail = await health.workoutDetail(for: workout.id)
        guard !Task.isCancelled else { return }
        let value = detail.averageHeartRate
        treadmillAverageHeartRate =
            (value?.isFinite == true && (value ?? 0) > 0)
                ? value
                : nil
    }

    private var isOutdoorActivity:
        Bool {
        guard workout.isIndoor != true else { return false }
        switch workout.activity {
        case .running,
             .walking,
             .cycling,
             .hiking:
            return true
        default:
            return false
        }
    }

    private var visualAccent:
        Color {
        switch workout.activity {
        case .running,
             .walking,
             .hiking:
            return ATHLTHTheme.premiumGold
        case .strength:
            return ATHLTHTheme.premiumGold
        default:
            return ATHLTHTheme.accentDeep
        }
    }


}

// MARK: - Destinations

private struct HomePersonalActivityDestination:
    View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var strength:
        StrengthWorkoutStore
    @EnvironmentObject private var phoneWorkoutStore:
        IPhoneWorkoutStore
    @EnvironmentObject private var social:
        SocialStore

    let workout: SocialPublishableWorkout
    let strengthWorkout: StrengthWorkoutLog?
    var phoneWorkout: PhoneWorkout? = nil

    @State private var showingDeleteConfirmation =
        false

    var body: some View {
        Group {
            switch workout.activity {
            case .running,
                 .walking,
                 .hiking:
                HomeActivityRunDetailView(
                    workout: workout,
                    initialDetail: nil,
                    initialAIInsight:
                        nil,
                    onRequestRemoveFromATHLTH: {
                        showingDeleteConfirmation = true
                    }
                )

            case .strength:
                HomeActivityStrengthDetailView(
                    workout: workout,
                    strengthWorkout:
                        strengthWorkout
                )

            default:
                WorkoutHistoryDetailView(
                    workout: workout
                )
            }
        }
        .toolbar {
            // The running detail owns the unified menu, including removal.
            // Strength and other activity screens retain their own action.
            if workout.activity != .running &&
                workout.activity != .walking &&
                workout.activity != .hiking {
                ToolbarItem(
                placement:
                    .topBarTrailing
            ) {
                Menu {
                    Button(
                        role: .destructive
                    ) {
                        showingDeleteConfirmation =
                            true
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english:
                                    "Remove from ATHLTH",
                                norwegian:
                                    "Fjern fra ATHLTH"
                            ),
                            systemImage:
                                "trash"
                        )
                    }
                } label: {
                    Image(
                        systemName:
                            "ellipsis.circle"
                    )
                }
                .accessibilityLabel(
                    ATHLTHLocalization.choose(
                        english:
                            "Workout options",
                        norwegian:
                            "Valg for økten"
                    )
                )
            }
            }
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english:
                    "Remove this workout from ATHLTH?",
                norwegian:
                    "Fjerne denne økten fra ATHLTH?"
            ),
            isPresented:
                $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(
                ATHLTHLocalization.choose(
                    english:
                        "Remove from ATHLTH",
                    norwegian:
                        "Fjern fra ATHLTH"
                ),
                role: .destructive
            ) {
                removeFromATHLTH()
            }

            Button(
                ATHLTHLocalization.choose(
                    english: "Cancel",
                    norwegian: "Avbryt"
                ),
                role: .cancel
            ) {}
        } message: {
            Text(
                ATHLTHLocalization.choose(
                    english:
                        "The workout disappears from ATHLTH. Apple Health data is not deleted.",
                    norwegian:
                        "Økten forsvinner fra ATHLTH. Data i Apple Health blir ikke slettet."
                )
            )
        }
    }

    private var relatedWorkoutIDs:
        Set<UUID> {
        var ids: Set<UUID> = [
            workout.id
        ]

        if let strengthWorkout {
            ids.insert(
                strengthWorkout.id
            )
            if let healthID =
                    strengthWorkout
                        .healthMetrics
                        .healthKitWorkoutUUID {
                ids.insert(healthID)
            }
        }

        if let phoneWorkout {
            ids.insert(
                phoneWorkout.id
            )
            if let healthID =
                    phoneWorkout.healthID {
                ids.insert(healthID)
            }
        }

        return ids
    }

    private func removeFromATHLTH() {
        let ids = relatedWorkoutIDs

        HomeActivityVisibilityStore.hide(
            ids,
            userID:
                social.currentUserID
        )

        strength.removeWorkoutFromHistory(
            matching: ids
        )
        phoneWorkoutStore
            .removeWorkoutFromHistory(
                matching: ids
            )

        Task {
            await social
                .deleteWorkoutActivities(
                    matching: ids
                )
        }

        dismiss()
    }
}

private struct HomeFollowingWorkoutDetailView:
    View {
    let item: SocialFeedItem

    private var activity:
        WorkoutActivity {
        HomeFollowingWorkoutPresentation
            .activity(for: item)
    }

    var body: some View {
        ZStack {
            ATHLTHPremiumCanvas(
                accent:
                    ATHLTHTheme.accent
                        .opacity(0.12)
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 14) {
                    HomeFollowingWorkoutArtwork(
                        item: item,
                        activity: activity,
                        height: 210
                    )
                    .clipShape(
                        RoundedRectangle(
                            cornerRadius: 28,
                            style:
                                .continuous
                        )
                    )
                    .overlay(
                        alignment:
                            .bottomLeading
                    ) {
                        HStack(spacing: 11) {
                            SocialAvatar(
                                profile:
                                    item.actor,
                                size: 46
                            )

                            VStack(
                                alignment:
                                    .leading,
                                spacing: 2
                            ) {
                                Text(
                                    item.actor
                                        .resolvedName
                                )
                                .font(
                                    .headline
                                        .weight(
                                            .bold
                                        )
                                )
                                .foregroundStyle(
                                    .white
                                )

                                Text(
                                    item.activity
                                        .createdAt,
                                    style:
                                        .relative
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    Color.white
                                        .opacity(
                                            0.76
                                        )
                                )
                            }
                        }
                        .padding(16)
                    }

                    ATHLTHCard {
                        VStack(
                            alignment: .leading,
                            spacing: 12
                        ) {
                            Label(
                                activity.rawValue,
                                systemImage:
                                    activity.icon
                            )
                            .font(
                                .caption.weight(
                                    .semibold
                                )
                            )
                            .foregroundStyle(
                                ATHLTHTheme
                                    .accentDeep
                            )

                            Text(
                                ATHLTHSportCategory.feedTitle(item.activity.title, metadata: item.activity.metadata)
                            )
                            .font(
                                .title2.weight(
                                    .bold
                                )
                            )

                            if let subtitle =
                                    item.activity
                                        .subtitle,
                               !subtitle.isEmpty {
                                Text(subtitle)
                                    .font(
                                        .subheadline
                                    )
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .mutedText
                                    )
                            }

                            HStack(spacing: 10) {
                                if let distance =
                                        HomeFollowingWorkoutPresentation
                                            .distanceText(
                                                for:
                                                    item
                                            ) {
                                    detailMetric(
                                        distance,
                                        icon:
                                            "ruler"
                                    )
                                }

                                if let duration =
                                        HomeFollowingWorkoutPresentation
                                            .durationText(
                                                for:
                                                    item
                                            ) {
                                    detailMetric(
                                        duration,
                                        icon:
                                            "clock"
                                    )
                                }

                                if activity == .strength,
                                   let volume =
                                        HomeFollowingWorkoutPresentation
                                            .volumeText(
                                                for:
                                                    item
                                            ) {
                                    detailMetric(
                                        volume,
                                        icon:
                                            "scalemass.fill"
                                    )
                                }
                            }

                            if activity == .strength,
                               let strengthText =
                                    HomeFollowingWorkoutPresentation
                                        .strengthDetailText(
                                            for: item
                                        ) {
                                Text(strengthText)
                                    .font(
                                        .subheadline
                                            .weight(
                                                .medium
                                            )
                                    )
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .mutedText
                                    )
                            }
                        }
                    }

                    ATHLTHCard {
                        HStack(spacing: 12) {
                            Image(
                                systemName:
                                    activity ==
                                    .running
                                    ? "map.fill"
                                    : "person.crop.circle"
                            )
                            .font(.title3)
                            .foregroundStyle(
                                ATHLTHTheme
                                    .accentDeep
                            )

                            VStack(
                                alignment: .leading,
                                spacing: 3
                            ) {
                                Text(
                                    activity ==
                                    .running
                                    ? ATHLTHLocalization.choose(
                                        english:
                                            "Route privacy",
                                        norwegian:
                                            "Rutepersonvern"
                                    )
                                    : ATHLTHLocalization.choose(
                                        english:
                                            "Shared workout",
                                        norwegian:
                                            "Delt økt"
                                    )
                                )
                                .font(
                                    .subheadline
                                        .weight(
                                            .semibold
                                        )
                                )

                                Text(
                                    ATHLTHLocalization.choose(
                                        english:
                                            "Only workout data this athlete chose to publish is shown here.",
                                        norwegian:
                                            "Her vises bare treningsdata brukeren har valgt å dele."
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .mutedText
                                )
                            }

                            Spacer()
                        }
                    }

                    let sharedRoute = WorkoutRouteSharing.decode(item.activity.metadata?["route_preview"])
                    if !sharedRoute.isEmpty {
                        WorkoutRouteSharePreview(coordinates: sharedRoute)
                    }

                    NavigationLink {
                        FriendProfileView(
                            userID:
                                item.actor
                                    .userID
                        )
                    } label: {
                        Label(
                            ATHLTHLocalization.choose(
                                english:
                                    "Open profile",
                                norwegian:
                                    "Åpne profil"
                            ),
                            systemImage:
                                "person.crop.circle"
                        )
                        .font(
                            .headline.weight(
                                .semibold
                            )
                        )
                        .frame(
                            maxWidth:
                                .infinity
                        )
                    }
                    .buttonStyle(
                        .borderedProminent
                    )
                    .tint(
                        ATHLTHTheme.accentDeep
                    )
                }
                .padding(16)
                .frame(maxWidth: 760)
                .frame(
                    maxWidth: .infinity
                )
            }
        }
        .navigationTitle(
            ATHLTHLocalization.choose(
                english: "Workout",
                norwegian: "Økt"
            )
        )
        .navigationBarTitleDisplayMode(
            .inline
        )
    }

    private func detailMetric(
        _ text: String,
        icon: String
    ) -> some View {
        Label(
            text,
            systemImage: icon
        )
        .font(
            .caption.weight(
                .semibold
            )
        )
        .padding(
            .horizontal,
            10
        )
        .frame(height: 32)
        .background(
            ATHLTHTheme.accentSoft,
            in: Capsule()
        )
    }
}