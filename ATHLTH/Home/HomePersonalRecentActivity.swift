import CoreLocation
import Charts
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
            byID[workout.id] = workout.includingHealthMetrics(byID[workout.id])
        }

        let local = strengthHistory.filter { log in
            guard let end = log.endedAt, end >= log.startedAt else { return false }
            return !excludedIDs.contains(log.id) &&
                log.healthMetrics.healthKitWorkoutUUID.map(excludedIDs.contains) != true
        }
        let matches = ATHLTHStrengthHistoryMatch.legacyMatches(
            health: excludedIDs.isEmpty ? healthSummaries : healthSummaries.filter { !excludedIDs.contains($0.id) },
            logs: local)
        for log in local {
            if let matched = matches[log.id] { byID.removeValue(forKey: matched) }
            let workout = SocialPublishableWorkout(strengthWorkout: log)
            byID[workout.id] = workout.includingHealthMetrics(byID[workout.id])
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
        for workout: SocialPublishableWorkout,
        in history: [StrengthWorkoutLog]
    ) -> StrengthWorkoutLog? {
        guard workout.activity == .strength else { return nil }
        if let exact = history.first(where: {
            $0.isFinished && ($0.id == workout.id ||
                $0.healthMetrics.healthKitWorkoutUUID == workout.id)
        }) {
            return exact
        }

        // Never attach a different explicitly linked recording's sets to
        // this workout. A legacy time match must also agree on duration;
        // if there is more than one plausible log, omit local detail.
        guard workout.duration.isFinite, workout.duration > 0 else { return nil }
        let candidates = history.filter {
            $0.isFinished && $0.healthMetrics.healthKitWorkoutUUID == nil &&
                $0.recordedSessionDuration.isFinite && $0.recordedSessionDuration > 0 &&
                abs($0.startedAt.timeIntervalSince(workout.startDate)) < 120 &&
                abs($0.recordedSessionDuration - workout.duration) < 120
        }
        guard let candidate = candidates.first,
              candidates.allSatisfy({ $0.id == candidate.id }) else { return nil }
        return candidate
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

// Small, low-cost Home presence strip. Uses the same server-authorized
// mutual-follow status and avatar indicators as the rest of ATHLTH.
enum ATHLTHFriendsStripLayout {
    static let visibleCount = 5
    static let spacing: CGFloat = 6
    // Home is a small preview, not a horizontally scrolling directory.
    static let compactMaximumCount = 5
    /// The narrowest comfortable tile. Smaller iPhones show four friends.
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

    /// Five friends (four on smaller iPhones) fill the row. Fewer keep the same places from the left.
    static func compactTileWidth(for availableWidth: CGFloat) -> CGFloat {
        guard availableWidth.isFinite, availableWidth > 0 else { return compactTileWidth }
        let count = CGFloat(compactVisibleCount(for: availableWidth))
        let usable = availableWidth - 2 * compactHorizontalInset
        return max(compactTileWidth, (usable - (count - 1) * spacing) / count)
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
    @MainActor private static var checkedResumeMarker = false

    /// After a cold launch, continue the Train Together workout that was open
    /// when iOS ended the app. Checked once per launch.
    private func resumeTrainTogetherIfNeeded() async {
        guard compactHome, isActive, scenePhase == .active, !Self.checkedResumeMarker,
              let userID = social.currentUserID, !social.mutualFollows.isEmpty else { return }
        Self.checkedResumeMarker = true
        guard let partnerID = ATHLTHTrainTogetherResumeMarker.take(userID: userID),
              let friend = social.mutualFollows.first(where: { $0.userID == partnerID }) else { return }
        // Let Home finish its first transition before presenting.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled, trainTogetherFriend == nil, challengeFriend == nil,
              destination == nil, shareRequest == nil else { return }
        trainTogetherFriend = friend
    }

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
                        friendTile(friend, width: ATHLTHFriendsStripLayout.compactTileWidth(for: compactStripWidth))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, ATHLTHFriendsStripLayout.compactHorizontalInset)
        .padding(.vertical, 4)
        // The width on offer, never the width of the friends themselves. The
        // row otherwise measures its own size and stays wider than its place.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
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
            .task(id: "\(isActive)-\(scenePhase == .active)-\(social.mutualFollows.isEmpty)") {
                await resumeTrainTogetherIfNeeded()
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

    private struct FriendNumbers {
        var workouts: Int?
        var followers: Int?
        var following: Int?
    }

    /// Last numbers shown, per signed-in account and friend, for this launch.
    @MainActor private static var remembered: [String: FriendNumbers] = [:]

    @State private var numbers = FriendNumbers()
    @State private var loadingWorkouts = true
    @State private var loadingFollows = true

    private var rememberedKey: String {
        "\(social.currentUserID?.uuidString ?? "")-\(friend.userID.uuidString)"
    }

    private func loadWorkouts(key: String) async {
        let result = await social.loadFriendProfileResult(friend.userID)
        guard !Task.isCancelled else { return }
        switch result {
        case let .loaded(profile): numbers.workouts = profile.performance?.totalWorkoutCount
        case .unavailable: numbers.workouts = nil
        case .retry: break
        }
        loadingWorkouts = false
        Self.remembered[key] = numbers
    }

    private func loadFollows(key: String) async {
        let overview = await social.loadFollowOverview(for: friend.userID)
        guard !Task.isCancelled else { return }
        // A friend always has a follower; an empty result is a failed load.
        if overview != .empty {
            numbers.followers = overview.followerCount
            numbers.following = overview.followingCount
        }
        loadingFollows = false
        Self.remembered[key] = numbers
    }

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

            // Always in place, so the card keeps its size while numbers load.
            HStack(spacing: 0) {
                stat(numbers.workouts, isLoading: loadingWorkouts,
                     title: tr("Workouts", "Økter"))
                statDivider
                stat(numbers.followers, isLoading: loadingFollows,
                     title: tr("Followers", "Følgere"))
                statDivider
                stat(numbers.following, isLoading: loadingFollows,
                     title: tr("Following", "Følger"))
            }
            .padding(.vertical, 3)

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
            let key = rememberedKey
            numbers = Self.remembered[key] ?? FriendNumbers()
            loadingWorkouts = true
            loadingFollows = true
            // Each number appears as soon as it is ready.
            async let workouts: Void = loadWorkouts(key: key)
            async let follows: Void = loadFollows(key: key)
            _ = await (workouts, follows)
        }
    }

    private var statDivider: some View {
        Rectangle()
            .fill(ATHLTHPlanDesign.accentInk.opacity(0.14))
            .frame(width: 0.5, height: 28)
    }

    private func stat(_ value: Int?, isLoading: Bool, title: String) -> some View {
        let waiting = value == nil && isLoading
        return VStack(spacing: 2) {
            Text(waiting ? "00" : value.map { $0.formatted() } ?? "—")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1)
                .redacted(reason: waiting ? .placeholder : [])
                .accessibilityLabel(waiting
                    ? tr("Loading", "Laster")
                    : value.map { $0.formatted() } ?? tr("Not available", "Ikke tilgjengelig"))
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
                    .font(.system(size: 10, weight: .medium))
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

enum ATHLTHHomeSocialFeedPolicy {
    static func allowedActors(owner: UUID?, mutualFriends: Set<UUID>, excluded: Set<UUID>) -> Set<UUID> {
        guard let owner else { return [] }
        return mutualFriends.subtracting(excluded).union([owner])
    }

    static func includes(_ activity: SocialActivityRecord, owner: UUID?,
                         mutualFriends: Set<UUID>, excluded: Set<UUID>) -> Bool {
        guard let owner, !activity.isPrivateGoalContent,
              activity.actorID == owner || (mutualFriends.contains(activity.actorID) && !excluded.contains(activity.actorID)),
              ["friends", "public"].contains(activity.visibility) else { return false }
        return ["workout", "personal_record", "trophy"].contains(activity.kind)
    }
}

/// Home shows the authorized social feed, not the user's private workout history.
struct HomePersonalRecentActivitySection: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var visibleLimit = 6
    @State private var scopeRefreshTask: Task<Void, Never>?
    @State private var needsScopeRefresh = false
    var isActive = true
    var parentOwnsInitialRefresh = false
    var ownWorkoutSummaries: [WorkoutSummary] = []
    var onOpenWorkout: ((SocialFeedItem) -> Void)? = nil
    @State private var fallbackWorkout: SocialFeedItem?
    @State private var rememberedEnvironments: [UUID: Bool] = [:]

    // Explicit simulator preview flag only. No backend reads or actions are
    // performed for this deterministic mixed feed performance workload.
    private var usesScrollFixture: Bool {
        session.previewModeEnabled && ProcessInfo.processInfo.arguments.contains("--athlth-home-social-scroll-fixture")
    }

    private static let scrollFixture: [SocialFeedItem] = (0..<24).map { index in
        let actorID = UUID()
        let actor = SocialProfileCard(userID: actorID, username: "fixture\(index)",
            displayName: "Test Athlete \(index + 1)", bio: nil, avatarURL: nil,
            profileVisibility: "friends", createdAt: nil, updatedAt: nil)
        let type = index % 4
        let kind = type == 0 ? "strength" : type == 3 ? "walking" : "running"
        var metadata = ["kind": kind, "duration_seconds": "1800"]
        if type == 0 {
            metadata["muscle_groups"] = index % 8 == 0 ? "chest|triceps" : "quadriceps|glutes"
            metadata["exercise_count"] = "5"
        } else {
            metadata["distance_meters"] = "4000"
            if type == 2 { metadata["is_indoor"] = "true" }
        }
        let activity = SocialActivityRecord(id: UUID(), actorID: actorID, kind: "workout",
            title: kind.capitalized, subtitle: nil, metadata: metadata, visibility: "friends",
            eventKey: nil, workoutSessionID: nil, createdAt: Date(timeIntervalSince1970: 1_780_000_000 - Double(index * 3600)))
        return SocialFeedItem(activity: activity, actor: actor, reactions: [])
    }

    private var accountID: UUID? {
        session.signedIn && social.currentUserID == session.profile.userID ? session.profile.userID : nil
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        let mutual = social.followingIDs.intersection(social.followerIDs)
        let excluded = social.mutedUserIDs.union(social.blockedUsers.map { $0.profile.userID })
        let authorized = usesScrollFixture ? Self.scrollFixture : social.homeFriendFeedSnapshot(for: accountID).filter {
            $0.actor.userID == $0.activity.actorID &&
            ATHLTHHomeSocialFeedPolicy.includes($0.activity, owner: accountID, mutualFriends: mutual, excluded: excluded)
        }
        let currentEnvironments: [UUID: Bool] = accountID == nil
            ? [:] : ATHLTHHomeRunningFeedPolicy.environments(ownWorkoutSummaries)
        let ownEnvironments = rememberedEnvironments.merging(currentEnvironments) { _, new in new }
        return LazyVStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tr("Activity feed", "Aktivitetsfeed"))
                    .font(.headline.weight(.bold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                Spacer()
            }
            if authorized.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "person.2")
                        .font(.title3)
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("No shared activities yet", "Ingen delte aktiviteter ennå"))
                            .font(.subheadline.weight(.semibold))
                        Text(tr("Your and your friends' shared workouts and achievements appear here.",
                                "Dine og vennenes delte økter og prestasjoner vises her."))
                            .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 19))
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(Array(authorized.prefix(visibleLimit))) { item in
                        HomeSocialActivityCard(item: item, viewerID: accountID,
                            isIndoor: ATHLTHHomeRunningFeedPolicy.environment(for: item, owner: accountID, ownEnvironments: ownEnvironments),
                            onOpenWorkout: {
                            if let onOpenWorkout { onOpenWorkout(item) }
                            else { fallbackWorkout = item }
                        })
                            .equatable()
                            .allowsHitTesting(!usesScrollFixture)
                    }
                }
                .accessibilityIdentifier("athlth-home-recent-vertical-feed")
            }
            if !usesScrollFixture && social.homeFriendFeedLoading {
                ProgressView().frame(maxWidth: .infinity, minHeight: 44)
            } else if authorized.count > visibleLimit ||
                        (!usesScrollFixture && accountID != nil &&
                         (social.homeFriendFeedHasMore || social.homeFriendFeedFailed)) {
                Button {
                    showOlderActivities(authorizedCount: authorized.count)
                } label: {
                    Label(tr("Load older activities", "Last inn eldre aktiviteter"),
                          systemImage: "chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(ATHLTHTheme.accentDeep)
                .accessibilityIdentifier("athlth-home-feed-show-more")
                // Scrolling to the end continues the feed. The button stays
                // for VoiceOver and for retrying after a failed page.
                .onScrollVisibilityChange(threshold: 0.1) { visible in
                    guard visible, ATHLTHHomeFeedPagingPolicy.continuesAutomatically(
                        isActive: isActive, shownCount: authorized.count,
                        failed: social.homeFriendFeedFailed) else { return }
                    showOlderActivities(authorizedCount: authorized.count)
                }
                // A new page is a new end of the feed, also when it is short
                // enough to leave this row on screen. Only this button gets a
                // new identity; no text field is inside it.
                .id("feed-end-\(visibleLimit)")
            }
        }
        .task(id: "\(isActive)|\(accountID?.uuidString ?? "")") {
            guard isActive, !parentOwnsInitialRefresh, !session.previewModeEnabled, accountID != nil else { return }
            await social.refreshHomeFriendsAndFeed()
        }
        .onChange(of: currentEnvironments, initial: true) { _, current in
            rememberEnvironments(current)
        }
        .onChange(of: accountID) { _, _ in
            rememberEnvironments(ATHLTHHomeRunningFeedPolicy.environments(ownWorkoutSummaries))
            visibleLimit = 6
            fallbackWorkout = nil
            scopeRefreshTask?.cancel()
        }
        .sheet(item: $fallbackWorkout) { item in
            NavigationStack { HomeFollowingWorkoutDetailView(item: item) }
        }
        // Privacy is enforced immediately by the authorized projection above.
        // Coalesce relationship/mute/block changes that arrive in one refresh.
        .onChange(of: mutual.subtracting(excluded)) { _, _ in
            needsScopeRefresh = true
            scheduleScopeRefresh()
        }
        .onChange(of: isActive) { _, active in
            if !active { scopeRefreshTask?.cancel() }
            else if needsScopeRefresh { scheduleScopeRefresh() }
        }
        .onDisappear { scopeRefreshTask?.cancel() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, isActive, !session.previewModeEnabled, accountID != nil else { return }
            scopeRefreshTask?.cancel()
            scopeRefreshTask = Task { @MainActor in
                await social.refreshHomeFriendsAndFeed()
            }
        }
    }

    private func rememberEnvironments(_ current: [UUID: Bool]) {
        guard let accountID, !session.previewModeEnabled else {
            rememberedEnvironments = [:]
            return
        }
        let environments = ATHLTHRunEnvironmentMemory.remember(current, userID: accountID)
        rememberedEnvironments = environments
        Task { @MainActor in
            await social.completeOwnTreadmillPosts(environments: environments)
        }
    }

    private func showOlderActivities(authorizedCount: Int) {
        if authorizedCount > visibleLimit {
            visibleLimit += 6
        } else if let owner = accountID {
            Task { @MainActor in
                guard accountID == owner, !social.homeFriendFeedLoading else { return }
                if social.homeFriendFeedHasMore {
                    await social.refreshHomeFriendFeed(loadMore: true)
                } else {
                    await social.refreshHomeFriendFeed(force: true)
                }
                guard accountID == owner, !social.homeFriendFeedFailed else { return }
                // Keep the first successful page at six; reveal another
                // six only after an older page has been loaded.
                if authorizedCount > 0 { visibleLimit += 6 }
            }
        }
    }

    private func scheduleScopeRefresh() {
        scopeRefreshTask?.cancel()
        guard isActive, !session.previewModeEnabled, let owner = accountID else { return }
        scopeRefreshTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            guard !Task.isCancelled, social.currentUserID == owner else { return }
            // A changed scope invalidates the store's cache automatically.
            await social.refreshHomeFriendFeed()
            if !Task.isCancelled, social.currentUserID == owner { needsScopeRefresh = false }
        }
    }

    private struct HomeSocialActivityCard: View, Equatable {
        let item: SocialFeedItem
        let viewerID: UUID?
        let isIndoor: Bool?
        let onOpenWorkout: () -> Void
        @EnvironmentObject private var social: SocialStore
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var showingAuthor = false
        @State private var likeInFlight = false
        @State private var heartPulse = 0
        @State private var showingHeart = false
        @State private var askingAboutWalk = false
        @State private var answeredWalkQuestion = false
        @State private var savingWalk = false
        nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.item == rhs.item && lhs.viewerID == rhs.viewerID && lhs.isIndoor == rhs.isIndoor
        }
        private var isWorkout: Bool { item.activity.kind == "workout" }
        private var activity: WorkoutActivity { HomeFollowingWorkoutPresentation.activity(for: item) }
        /// Only the athlete's own runs at walking pace, and only until answered.
        private var asksAboutWalk: Bool {
            guard let viewerID, isWorkout, !answeredWalkQuestion,
                  item.actor.userID == viewerID, activity == .running,
                  !ATHLTHSportCategory.isSport(metadata: item.activity.metadata),
                  ATHLTHWalkingPaceQuestion.isWalkingPace(
                    duration: HomeRecentCardFormat.number(item, key: "duration_seconds"),
                    distanceMeters: HomeRecentCardFormat.number(item, key: "distance_meters"))
            else { return false }
            return !ATHLTHActivityCorrectionStore.isConfirmedRun(item.id, for: viewerID)
        }

        private func changeToWalk() {
            guard let viewerID, !savingWalk else { return }
            savingWalk = true
            Task { @MainActor in
                if await social.changeOwnRunToWalk(activityID: item.id), social.currentUserID == viewerID {
                    ATHLTHActivityCorrectionStore.markWalk(
                        ATHLTHActivityCorrectionStore.workoutIDs(in: item.activity), for: viewerID)
                    answeredWalkQuestion = true
                }
                savingWalk = false
            }
        }

        private var walkQuestionButton: some View {
            Button { askingAboutWalk = true } label: {
                Text(ATHLTHLocalization.choose(english: "Was this a walk?", norwegian: "Var dette en gåtur?"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .lineLimit(1)
                    .contentShape(Rectangle().inset(by: -12))
            }
            .buttonStyle(.plain)
            .disabled(savingWalk)
            .accessibilityIdentifier("athlth-home-feed-walk-question")
            .confirmationDialog(
                ATHLTHLocalization.choose(english: "Was this a walk?", norwegian: "Var dette en gåtur?"),
                isPresented: $askingAboutWalk, titleVisibility: .visible
            ) {
                Button(ATHLTHLocalization.choose(english: "Change to walk", norwegian: "Endre til gåtur")) {
                    changeToWalk()
                }
                Button(ATHLTHLocalization.choose(english: "It was a run", norwegian: "Det var løping")) {
                    guard let viewerID else { return }
                    ATHLTHActivityCorrectionStore.confirmRun(item.id, for: viewerID)
                    answeredWalkQuestion = true
                }
                Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
            } message: {
                Text(ATHLTHLocalization.choose(
                    english: "The pace matches walking. The change applies in ATHLTH, also for friends who can see the post. Apple Health is not changed.",
                    norwegian: "Farten tilsvarer gange. Endringen gjelder i ATHLTH, også for venner som kan se innlegget. Apple Health endres ikke."))
            }
        }

        private var caption: String? {
            guard let value = item.activity.metadata?["caption"] ?? item.activity.metadata?["note"],
                  !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return value
        }

        private func likeIfNeeded() {
            guard let viewerID, social.currentUserID == viewerID,
                  item.actor.userID == viewerID || (social.isMutualFollow(item.actor.userID) &&
                    !social.isMuted(item.actor.userID) &&
                    !social.blockedUsers.contains(where: { $0.profile.userID == item.actor.userID })),
                  !likeInFlight, !social.pendingReactionIDs.contains(item.id) else { return }
            let current = social.homeFriendFeedSnapshot(for: viewerID).first { $0.id == item.id } ?? item
            guard !current.reactions.contains(where: { $0.userID == viewerID && $0.reaction == .heart }) else { return }
            likeInFlight = true
            showingHeart = true
            heartPulse += 1
            Task { @MainActor in
                await social.setReaction(activityID: item.id, reaction: .heart)
                likeInFlight = false
            }
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    guard let viewerID, social.currentUserID == viewerID else { return }
                    showingAuthor = true
                } label: {
                    HomeRecentAuthorLine(
                        avatar: SocialAvatar(profile: item.actor, size: 34),
                        username: item.actor.usernameLabel,
                        displayName: item.actor.resolvedName,
                        partnerNames: item.activity.metadata?["with_names"],
                        partnerUsernames: item.activity.metadata?["with_usernames"],
                        date: item.activity.createdAt
                    )
                    .padding(.horizontal, 13).padding(.vertical, 9)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Open profile", norwegian: "Åpne profil") + ": " + item.actor.resolvedName)
                .accessibilityIdentifier("athlth-home-feed-open-profile")
                .sheet(isPresented: $showingAuthor) {
                    HomeFeedAuthorProfileSheet(authorID: item.actor.userID, viewerID: viewerID)
                        .presentationDetents([.large])
                }

                if isWorkout {
                    HomeFollowingWorkoutArtwork(item: item, activity: activity,
                        height: ATHLTHRecentActivityLayoutPolicy.homeFeedArtworkHeight,
                        embeddedInFeedCard: true, summaryOnly: true, resolvedIndoor: isIndoor)
                        .equatable()
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .overlay {
                            if showingHeart {
                                Image(systemName: "heart.fill")
                                    .font(.system(size: 54, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.32), radius: 8, y: 3)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                        // Exclusive recognition delays the single tap until
                        // a double tap has failed; neither claims a drag.
                        .gesture(TapGesture(count: 2).exclusively(before: TapGesture())
                            .onEnded { result in
                                switch result {
                                case .first: likeIfNeeded()
                                case .second: onOpenWorkout()
                                }
                            })
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { onOpenWorkout() }
                        .accessibilityAction(named: Text(ATHLTHLocalization.choose(english: "Like activity", norwegian: "Lik aktivitet"))) {
                            likeIfNeeded()
                        }
                        .accessibilityIdentifier("athlth-home-feed-workout-artwork")
                        .task(id: heartPulse) {
                            guard showingHeart else { return }
                            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                                showingHeart = false
                            }
                        }
                }

                VStack(alignment: .leading, spacing: 8) {
                    if isWorkout {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(ATHLTHFeedWorkoutNaming.title(item.activity.title, metadata: item.activity.metadata))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHTheme.primaryText)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) { likeIfNeeded() }
                            if asksAboutWalk { walkQuestionButton }
                        }
                        if let caption {
                            Text(caption).font(.subheadline).lineLimit(3)
                                .foregroundStyle(ATHLTHTheme.primaryText)
                        }
                    } else {
                        HStack(spacing: 10) {
                            Image(systemName: item.activity.kind == "personal_record" ? "medal" : "trophy")
                                .font(.title2.weight(.medium))
                                .foregroundStyle(ATHLTHTrainDesign.bronze)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(ATHLTHFeedPostTitle.text(for: item.activity)).font(.subheadline.weight(.semibold))
                                if let detail = item.activity.subtitle, !detail.isEmpty {
                                    Text(detail).font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(ATHLTHTheme.primaryText)
                    }
                    HomeCompactActivityEngagementRow(item: item, snapshotOnly: true)
                }
                .padding(.horizontal, 13).padding(.vertical, 9)
            }
            .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 19))
            .clipShape(RoundedRectangle(cornerRadius: 19))
            .overlay {
                RoundedRectangle(cornerRadius: 19)
                    .strokeBorder(ATHLTHTrainDesign.rule.opacity(0.35), lineWidth: 0.8)
                    .allowsHitTesting(false)
            }
            .accessibilityIdentifier("athlth-home-recent-following-card")
            .sensoryFeedback(.impact(weight: .light), trigger: heartPulse)
        }
    }

    private struct HomeFeedAuthorProfileSheet: View {
        @Environment(\.dismiss) private var dismiss
        @EnvironmentObject private var social: SocialStore
        let authorID: UUID
        let viewerID: UUID?

        var body: some View {
            NavigationStack {
                if let viewerID, social.currentUserID == viewerID {
                    if authorID == viewerID {
                        ATHLTHProfileView(onClose: { dismiss() })
                    } else {
                        FriendProfileView(userID: authorID)
                            .toolbar {
                                ToolbarItem(placement: .topBarLeading) {
                                    Button { dismiss() } label: {
                                        Image(systemName: "xmark")
                                            .accessibilityLabel(ATHLTHLocalization.choose(english: "Close profile", norwegian: "Lukk profil"))
                                    }
                                    .tint(.white)
                                }
                            }
                    }
                } else {
                    ContentUnavailableView(ATHLTHLocalization.choose(english: "Profile unavailable", norwegian: "Profil utilgjengelig"), systemImage: "person.crop.circle")
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) { dismiss() }
                            }
                        }
                }
            }
        }
    }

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
                    .font(.system(size: 10, weight: .medium))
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
    var snapshotOnly = false

    @State private var showingComments = false
    @State private var pendingLiked: Bool?
    @State private var isSendingLike = false

    private var currentItem:
        SocialFeedItem? {
        guard let item else {
            return nil
        }

        if snapshotOnly { return item }
        return social.ownPublishedWorkouts.first { $0.id == item.id } ??
            social.homeFriendFeedSnapshot(for: social.currentUserID).first { $0.id == item.id } ??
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
                    // Same size as send and share on the other side.
                    .font(.system(size: 16, weight: .medium))

                    if displayedLikeCount > 0 {
                        Text("\(displayedLikeCount)")
                            .font(.system(size: 13, weight: .semibold))
                            .monospacedDigit()
                    }
                }
                .foregroundStyle(
                    displayedLiked
                        ? Color.red
                        : ATHLTHTheme
                            .mutedText
                )
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(current == nil || isSendingLike)
            .sensoryFeedback(.impact(weight: .light), trigger: pendingLiked) { _, new in new == true }
            .accessibilityLabel(displayedLiked
                ? ATHLTHLocalization.choose(english: "Remove like", norwegian: "Fjern liker")
                : ATHLTHLocalization.choose(english: "Like", norwegian: "Lik"))
            .accessibilityValue("\(displayedLikeCount)")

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
                    .font(.system(size: 16, weight: .medium))

                    if commentCount > 0 {
                        Text("\(commentCount)")
                            .font(.system(size: 13, weight: .semibold))
                            .monospacedDigit()
                    }
                }
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(current == nil)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Comments", norwegian: "Kommentarer"))
            .accessibilityValue("\(commentCount)")

            Spacer(minLength: 0)
            if snapshotOnly, let current {
                HStack(spacing: 0) {
                    ATHLTHSharedPostSendButton(item: current)
                    ATHLTHOwnWorkoutShareButton(item: current)
                }
            }
        }
        .font(
            .system(
                size: 10,
                weight: .semibold
            )
        )
        .frame(minHeight: 25)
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

/// A reference and optional sender-authored note; never copy workout details,
/// health information, names or route metadata into a recipient's permanent chat.
enum ATHLTHSharedActivityReference {
    private static let prefix = "ATHLTH-ACTIVITY:"
    struct Content: Equatable {
        let id: UUID
        let note: String?
    }

    static func body(for id: UUID, note: String = "") -> String {
        let clean = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return prefix + id.uuidString + (clean.isEmpty ? "" : "\n" + clean)
    }

    static func decode(_ body: String) -> Content? {
        guard body.hasPrefix(prefix) else { return nil }
        let value = body.dropFirst(prefix.count)
        let parts = value.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        guard let first = parts.first, first.count == 36,
              let id = UUID(uuidString: String(first)) else { return nil }
        let note = parts.count == 2 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return Content(id: id, note: note.isEmpty ? nil : note)
    }

    static func parse(_ body: String) -> UUID? { decode(body)?.id }

    static func preview(_ body: String) -> String {
        guard let content = decode(body) else { return body }
        let label = ATHLTHLocalization.choose(english: "Shared activity", norwegian: "Delt aktivitet")
        return content.note.map { label + ": " + $0 } ?? label
    }

    @MainActor
    static func authorized(_ item: SocialFeedItem, social: SocialStore, owner: UUID) -> Bool {
        guard social.currentUserID == owner, item.actor.userID == item.activity.actorID,
              ["friends", "public"].contains(item.activity.visibility),
              !social.isMuted(item.actor.userID),
              !social.blockedUsers.contains(where: { $0.profile.userID == item.actor.userID })
        else { return false }
        return item.actor.userID == owner || item.activity.visibility == "public" ||
            social.isMutualFollow(item.actor.userID)
    }
}

/// Only the author can forward their own published workout. Viewing an
/// authorized incoming reference remains independent of forwarding.
struct ATHLTHSharedPostSendButton: View {
    let item: SocialFeedItem
    @State private var showing = false
    @EnvironmentObject private var social: SocialStore

    var body: some View {
        if let owner = social.currentUserID,
           ATHLTHFeedWorkoutExportPolicy.allows(item.activity, displayedActorID: item.actor.userID, owner: owner),
           ATHLTHSharedActivityReference.authorized(item, social: social, owner: owner) {
            Button { showing = true } label: {
                Image(systemName: "paperplane")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Send activity", norwegian: "Send aktivitet"))
            .accessibilityIdentifier("athlth-home-feed-send-activity")
            .sheet(isPresented: $showing) {
                ATHLTHActivityForwardSheet(activityID: item.id, expectedOwnerID: owner)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
    }
}

/// Share the athlete's own workout as a picture outside ATHLTH. It uses the
/// same composer and the same private lookup as the workout page.
struct ATHLTHOwnWorkoutShareButton: View {
    let item: SocialFeedItem
    @State private var showing = false
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore

    private var isOwn: Bool {
        guard session.signedIn, let owner = social.currentUserID, owner == session.profile.userID else { return false }
        return ATHLTHFeedWorkoutExportPolicy.allows(item.activity, displayedActorID: item.actor.userID, owner: owner) &&
            HomeFollowingWorkoutDetailView.workoutID(for: item) != nil
    }

    var body: some View {
        if isOwn {
            Button { showing = true } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Share workout", norwegian: "Del økt"))
            .accessibilityIdentifier("athlth-home-feed-share-workout")
            .sheet(isPresented: $showing) {
                HomeFollowingWorkoutDetailView(item: item, showsShareComposerOnly: true)
            }
        }
    }
}

struct ATHLTHActivityForwardSheet: View {
    let activityID: UUID
    var expectedOwnerID: UUID? = nil
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var messaging: MessagingStore
    @State private var recipientID: UUID?
    @State private var query = ""
    @State private var note = ""
    @State private var sending = false
    @State private var error: String?
    @State private var sent = false
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }

    private func canSend(to id: UUID, owner: UUID) -> Bool {
        social.currentUserID == owner && messaging.currentUserID == owner &&
        (expectedOwnerID == nil || expectedOwnerID == owner) && id != owner &&
        social.isMutualFollow(id) && !social.isMuted(id) &&
        !social.blockedUsers.contains(where: { $0.profile.userID == id })
    }

    private var friends: [SocialProfileCard] {
        guard let owner = social.currentUserID else { return [] }
        return social.mutualFollows.filter { canSend(to: $0.userID, owner: owner) }
    }

    private var filteredFriends: [SocialProfileCard] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !search.isEmpty else { return friends }
        return friends.filter {
            $0.resolvedName.localizedCaseInsensitiveContains(search) ||
            $0.usernameLabel.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if sent {
                        Label(tr("Activity sent", "Aktivitet sendt"), systemImage: "checkmark.circle.fill")
                            .font(.headline)
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 16))
                    } else {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass").foregroundStyle(ATHLTHTheme.mutedText)
                            TextField(tr("Search friends", "Søk etter venner"), text: $query)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        .padding(12)
                        .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 14))
                        if filteredFriends.isEmpty {
                            Text(friends.isEmpty ? tr("No available friends", "Ingen tilgjengelige venner") :
                                    tr("No matching friends", "Ingen venner funnet"))
                                .font(.subheadline).foregroundStyle(ATHLTHTheme.mutedText)
                                .padding(.vertical, 12)
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(filteredFriends) { friend in
                                    Button {
                                        recipientID = friend.userID
                                    } label: {
                                        HStack(spacing: 10) {
                                            SocialAvatar(profile: friend, size: 38)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(friend.resolvedName).font(.subheadline.weight(.semibold))
                                                Text(friend.usernameLabel).font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                                            }
                                            Spacer(minLength: 0)
                                            Image(systemName: recipientID == friend.userID ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(ATHLTHTheme.accentDeep)
                                        }
                                        .padding(10)
                                        .contentShape(Rectangle())
                                        .foregroundStyle(ATHLTHTheme.primaryText)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(recipientID == friend.userID ? .isSelected : [])
                                    .disabled(sending)
                                }
                            }
                            .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 16))
                        }
                        TextField(tr("Write a message (optional)", "Skriv en melding (valgfritt)"), text: $note, axis: .vertical)
                            .lineLimit(2...4)
                            .padding(12)
                            .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 14))
                            .disabled(sending)
                        Text(tr("Only friends with access to the original can open it.",
                                "Kun venner med tilgang til originalen kan åpne aktiviteten."))
                            .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                    }
                    if let error { Text(error).font(.caption).foregroundStyle(.red) }
                }
                .padding(16)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Send activity", "Send aktivitet"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }.disabled(sending)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    if sent { dismiss() } else { Task { await send() } }
                } label: {
                    HStack(spacing: 8) {
                        if sending { ProgressView().tint(.white) }
                        else { Image(systemName: sent ? "checkmark" : "paperplane.fill") }
                        Text(sent ? tr("Done", "Ferdig") : tr("Send", "Send"))
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTheme.accentDeep)
                .disabled(!sent && (sending || !friends.contains { $0.userID == recipientID }))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.regularMaterial)
            }
            .interactiveDismissDisabled(sending)
        }
    }

    private func send() async {
        guard !sending, !sent, let owner = social.currentUserID,
              let recipientID, canSend(to: recipientID, owner: owner) else { return }
        let message = ATHLTHSharedActivityReference.body(for: activityID, note: note)
        sending = true; error = nil
        defer { sending = false }
        do {
            guard let item = try await SupabaseSocialService().loadActivityFeedItem(id: activityID),
                  ATHLTHFeedWorkoutExportPolicy.allows(item.activity, displayedActorID: item.actor.userID, owner: owner),
                  ATHLTHSharedActivityReference.authorized(item, social: social, owner: owner) else {
                error = tr("This activity is no longer available.", "Aktiviteten er ikke lenger tilgjengelig.")
                return
            }
            guard canSend(to: recipientID, owner: owner) else { return }
            let conversation = try await messaging.openConversation(with: recipientID)
            guard canSend(to: recipientID, owner: owner) else { return }
            sent = await messaging.send(to: recipientID, conversationID: conversation, body: message)
            if !sent { error = messaging.errorMessage ?? tr("Could not send.", "Kunne ikke sende.") }
        } catch { self.error = error.localizedDescription }
    }
}

/// Used only when a shared activity message is opened. The recipient's
/// credentials and RLS resolve the reference, not the sender's snapshot.
struct ATHLTHSharedActivityMessageLink: View {
    let activityID: UUID
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 9) {
                Image(systemName: "figure.run.circle")
                    .font(.title2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(english: "Shared activity", norwegian: "Delt aktivitet"))
                        .font(.subheadline.weight(.semibold))
                    Text(ATHLTHLocalization.choose(english: "Open original", norwegian: "Åpne original"))
                        .font(.caption)
                }
                Spacer(minLength: 5)
                Image(systemName: "chevron.right").font(.caption)
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showing) { ATHLTHSharedActivityReferenceSheet(activityID: activityID) }
    }
}

private struct ATHLTHSharedActivityReferenceSheet: View {
    let activityID: UUID
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var session: AppSessionStore
    @State private var item: SocialFeedItem?
    @State private var loading = true
    @State private var error = false

    var body: some View {
        NavigationStack {
            Group {
                if let item, let owner = social.currentUserID, session.signedIn,
                   session.profile.userID == owner,
                   ATHLTHSharedActivityReference.authorized(item, social: social, owner: owner) {
                    if item.activity.kind == "workout" {
                        AnyView(HomeFollowingWorkoutDetailView(item: item))
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "medal").font(.largeTitle)
                            Text(ATHLTHFeedPostTitle.text(for: item.activity)).font(.headline)
                            if let subtitle = item.activity.subtitle { Text(subtitle).font(.subheadline) }
                            HomeCompactActivityEngagementRow(item: item)
                        }.padding()
                    }
                } else if loading {
                    ProgressView()
                } else {
                    Text(ATHLTHLocalization.choose(english: "This activity is unavailable or you do not have access.",
                        norwegian: "Aktiviteten er utilgjengelig, eller du har ikke tilgang."))
                        .multilineTextAlignment(.center).padding()
                    if error { Button(ATHLTHLocalization.choose(english: "Try again", norwegian: "Prøv igjen")) { Task { await load() } } }
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) {
                Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) { dismiss() }
            } }
            .task(id: session.profile.userID) { await load() }
            .onChange(of: session.signedIn) { _, signedIn in if !signedIn { item = nil; dismiss() } }
        }
    }

    private func load() async {
        item = nil; loading = true; error = false
        defer { loading = false }
        guard let owner = social.currentUserID, session.signedIn, session.profile.userID == owner else { return }
        do {
            let resolved = try await SupabaseSocialService().loadActivityFeedItem(id: activityID)
            guard !Task.isCancelled, social.currentUserID == owner,
                  let resolved, ATHLTHSharedActivityReference.authorized(resolved, social: social, owner: owner)
            else { return }
            item = resolved
        } catch is CancellationError { } catch { self.error = true }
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
            ? ATHLTHMetricText.compactDuration(minutes: total)
            : "\(total) min"
    }

    static func distance(_ meters: Double?) -> String {
        guard let meters, meters.isFinite, meters > 0 else { return "—" }
        return ATHLTHMetricText.kilometers(meters / 1_000)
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
            ? ATHLTHMetricText.decimal(kilograms / 1_000, digits: 1) + " t"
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
            prefix = date.formatted(.dateTime.day().month(.abbreviated).locale(ATHLTHMetricText.locale))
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

        return ATHLTHMetricText.kilometers(meters / 1_000, digits: 2)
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
            return ATHLTHMetricText.compactDuration(minutes: minutes)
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
            return ATHLTHMetricText.decimal(value / 1_000, digits: 1) + " t"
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
/// Reaching the end of Home's feed loads the next page. An empty feed never
/// pages by itself, and a failed page waits for the athlete to tap.
enum ATHLTHHomeFeedPagingPolicy {
    static func continuesAutomatically(isActive: Bool, shownCount: Int, failed: Bool) -> Bool {
        isActive && shownCount > 0 && !failed
    }
}

enum ATHLTHHomeFeedFallbackPolicy {
    /// One outdoor runner above a fjord. Training plans keep their own photos.
    static let outdoorRunningImageName = "GoalSprint"

    static func imageName(for activity: WorkoutActivity) -> String? {
        guard activity == .running else { return nil }
        return outdoorRunningImageName
    }

    /// A calm bundled photo for activities without their own artwork.
    @MainActor
    static func otherImageName(for activity: WorkoutActivity) -> String {
        switch activity {
        case .other, .strength, .coreTraining, .hiit:
            return ATHLTHStrengthCompletedHeroCard.feedBackgroundAssetName
        default:
            return "TrainHero"
        }
    }
}

/// Norwegian/English names for the artwork badge and generic post titles.
enum ATHLTHFeedWorkoutNaming {
    static func label(for activity: WorkoutActivity, metadata: [String: String]?) -> String {
        label(for: activity,
              exerciseCount: metadata?["exercise_count"].flatMap(Int.init),
              hasMuscles: !(metadata?["muscle_groups"] ?? "").isEmpty)
    }

    static func label(for activity: WorkoutActivity, exerciseCount: Int? = nil,
                      hasMuscles: Bool = false, hasRunning: Bool = false) -> String {
        func tr(_ en: String, _ no: String) -> String {
            ATHLTHLocalization.choose(english: en, norwegian: no)
        }
        // Unknown types are only called strength when the post says so.
        let isStrength = activity == .strength || activity == .coreTraining ||
            (activity == .other && ((exerciseCount ?? 0) > 0 || hasMuscles))
        if isStrength && hasRunning { return tr("Strength and running", "Styrke og løping") }
        if isStrength { return tr("Strength training", "Styrketrening") }
        switch activity {
        case .running: return tr("Running", "Løping")
        case .walking: return tr("Walking", "Gåtur")
        case .hiking: return tr("Hiking", "Fottur")
        case .cycling: return tr("Cycling", "Sykling")
        case .swimming: return tr("Swimming", "Svømming")
        case .rowing: return tr("Rowing", "Roing")
        case .elliptical: return tr("Elliptical", "Ellipsemaskin")
        case .stairClimbing: return tr("Stair climbing", "Trappetrening")
        case .hiit: return "HIIT"
        case .yoga: return "Yoga"
        default: return tr("Workout", "Treningsøkt")
        }
    }

    /// A strength session with explicit running intervals and other exercises.
    static func isStrengthAndRunning(_ log: StrengthWorkoutLog) -> Bool {
        func done(_ exercise: StrengthExerciseLog) -> Bool { exercise.sets.contains(where: \.isCompleted) }
        return log.exercises.contains { $0.isEmbeddedRunningInterval == true && done($0) } &&
            log.exercises.contains {
                $0.isEmbeddedRunningInterval != true && done($0) &&
                !StrengthCardioExercisePolicy.isCardio($0.exercise.name)
            }
    }

    /// Automatic titles were saved in the author's language. Show them in the
    /// reader's language, and follow a run that was corrected to a walk.
    private static func automaticTitle(_ title: String, kind: String?) -> String? {
        var base = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if base != "workout" {
            guard let suffix = [" completed", " fullført"].first(where: { base.hasSuffix($0) }) else { return nil }
            base.removeLast(suffix.count)
        }
        func tr(_ en: String, _ no: String) -> String {
            ATHLTHLocalization.choose(english: en, norwegian: no)
        }
        let isWalk = ["walk", "walking"].contains(kind?.lowercased() ?? "")
        switch base {
        case "run", "running", "løp", "løping", "løpeøkt":
            return isWalk ? tr("Walk completed", "Gåtur fullført") : tr("Run completed", "Løpeøkt fullført")
        case "walk", "walking", "gå", "gåing", "gåtur", "gåøkt":
            return tr("Walk completed", "Gåtur fullført")
        case "strength", "strength workout", "strength training", "styrke", "styrkeøkt", "styrketrening":
            return tr("Strength workout completed", "Styrkeøkt fullført")
        case "workout", "økt", "treningsøkt", "other":
            return tr("Workout completed", "Treningsøkt fullført")
        default:
            return nil
        }
    }

    /// Replaces automatic titles; custom names are kept.
    static func title(_ title: String, metadata: [String: String]?) -> String {
        if let ghost = ATHLTHGhostFeedResult(metadata: metadata),
           automaticTitle(title, kind: "running") != nil || title.lowercased().hasPrefix("ghost race") {
            return ghost.title
        }
        if !ATHLTHSportCategory.isSport(metadata: metadata),
           let localized = automaticTitle(title, kind: metadata?["kind"]) {
            return localized
        }
        return ATHLTHSportCategory.feedTitle(title, metadata: metadata)
    }
}

/// Home uses the treadmill photograph as its running editorial artwork,
/// even where older posts have no GPS preview or environment metadata.
/// The photograph never changes the recorded activity classification.
enum ATHLTHHomeRunningFeedPolicy {
    static func environments(_ workouts: [WorkoutSummary]) -> [UUID: Bool] {
        var values: [UUID: Bool] = [:]
        for workout in workouts where workout.activity == .running {
            if let indoor = workout.isIndoor { values[workout.id] = indoor }
        }
        return values
    }

    static func environment(for item: SocialFeedItem, owner: UUID?, ownEnvironments: [UUID: Bool]) -> Bool? {
        // Only the viewer's own exact workout IDs can provide private
        // local context. Never enrich another athlete's activity.
        if let owner, item.activity.kind == "workout", item.actor.userID == owner, item.activity.actorID == owner {
            if let raw = item.activity.metadata?["workout_id"], let id = UUID(uuidString: raw),
               let indoor = ownEnvironments[id] { return indoor }
            if let key = item.activity.eventKey?.lowercased(), key.hasPrefix("workout-"),
               let id = UUID(uuidString: String(key.dropFirst("workout-".count))),
               let indoor = ownEnvironments[id] { return indoor }
        }
        switch item.activity.metadata?["is_indoor"] {
        case "true": return true
        case "false": return false
        default: return nil
        }
    }
}

/// Older posts do not say whether a run was on a treadmill; only the phone's
/// own history does. Remember it, so that a feed shown before Apple Health is
/// read, or for runs older than that read, keeps the right picture.
enum ATHLTHRunEnvironmentMemory {
    private static let storageName = "runEnvironments"
    static let limit = 2_000

    static func load(userID: UUID, defaults: UserDefaults = .standard) -> [UUID: Bool] {
        let stored = AccountLocalStorage.read([String: Bool].self, name: storageName, userID: userID,
                                              defaults: defaults) ?? [:]
        var values: [UUID: Bool] = [:]
        for (key, indoor) in stored {
            if let id = UUID(uuidString: key) { values[id] = indoor }
        }
        return values
    }

    /// What is known now always wins over what was remembered.
    static func remember(_ current: [UUID: Bool], userID: UUID, defaults: UserDefaults = .standard) -> [UUID: Bool] {
        let known = load(userID: userID, defaults: defaults)
        let merged = known.merging(current) { _, new in new }
        guard merged != known else { return known }
        let kept = merged.count > limit ? current : merged
        var stored: [String: Bool] = [:]
        for (id, indoor) in kept { stored[id.uuidString] = indoor }
        AccountLocalStorage.write(stored, name: storageName, userID: userID, defaults: defaults)
        return kept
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
            Image(ATHLTHHomeFeedFallbackPolicy.outdoorRunningImageName)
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

/// The five latest published workouts with the same pictures as Home.
/// Everything else is one tap away, so the profile stays short and light.
struct ATHLTHProfilePublishedWorkoutFeed: View {
    static let visibleCount = 5

    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @Environment(\.scenePhase) private var scenePhase
    /// Indoor or outdoor for the athlete's own runs, resolved exactly as on Home.
    let environments: [UUID: Bool]

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        let owner = session.signedIn ? session.profile.userID : nil
        // The store keeps this list filtered, sorted and unique.
        let items = social.ownPublishedWorkouts
            .filter { ATHLTHProfilePublishedFeedPolicy.includes($0.activity, owner: owner) }
            .prefix(Self.visibleCount)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(tr("Published workouts", "Publiserte økter"))
                    .font(.athlthProfileCardTitle)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer()
                if !items.isEmpty {
                    NavigationLink {
                        ATHLTHProfilePublishedWorkoutHistory(environments: environments)
                    } label: {
                        HStack(spacing: 4) {
                            Text(tr("See all", "Se alle"))
                            Image(systemName: "chevron.right")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            if items.isEmpty {
                if social.ownPublishedWorkoutsLoading {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 54)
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
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(items) { item in
                            ATHLTHProfileWorkoutTile(
                                item: item,
                                isIndoor: ATHLTHHomeRunningFeedPolicy.environment(
                                    for: item, owner: owner, ownEnvironments: environments)
                            )
                            .equatable()
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .task(id: "\(session.profile.userID)-\(session.signedIn)-\(scenePhase == .active)") {
            guard session.signedIn, scenePhase == .active, !session.previewModeEnabled else { return }
            await social.refreshOwnPublishedWorkoutsIfNeeded()
        }
        .accessibilityIdentifier("athlth-profile-published-workouts")
    }
}

/// Picture, name and date only. Likes and comments are on the workout page.
private struct ATHLTHProfileWorkoutTile: View, Equatable {
    let item: SocialFeedItem
    let isIndoor: Bool?

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.isIndoor == rhs.isIndoor && lhs.item.activity == rhs.item.activity
    }

    var body: some View {
        NavigationLink {
            HomeFollowingWorkoutDetailView(item: item)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HomeFollowingWorkoutArtwork(
                    item: item, activity: HomeFollowingWorkoutPresentation.activity(for: item),
                    height: 104, embeddedInFeedCard: true, summaryOnly: true, resolvedIndoor: isIndoor
                )
                .equatable()
                VStack(alignment: .leading, spacing: 2) {
                    Text(ATHLTHFeedWorkoutNaming.title(item.activity.title, metadata: item.activity.metadata))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                    Text(HomeRecentCardFormat.date(item.activity.createdAt))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .frame(width: 176, alignment: .leading)
            .background(ATHLTHTrainDesign.paper)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(ATHLTHTrainDesign.rule.opacity(0.35), lineWidth: 0.8)
            }
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

private struct ATHLTHProfilePublishedWorkoutHistory: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    /// Indoor or outdoor for the athlete's own runs, resolved exactly as on Home.
    let environments: [UUID: Bool]

    var body: some View {
        let owner = session.signedIn ? session.profile.userID : nil
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12)], spacing: 12) {
                ForEach(social.ownPublishedWorkouts.filter {
                    ATHLTHProfilePublishedFeedPolicy.includes($0.activity, owner: owner)
                }) { item in
                    ATHLTHProfilePublishedWorkoutCard(
                        item: item,
                        isIndoor: ATHLTHHomeRunningFeedPolicy.environment(
                            for: item, owner: owner, ownEnvironments: environments)
                    )
                }
                if social.ownPublishedWorkoutsHasMore {
                    Button {
                        Task { await social.refreshOwnPublishedWorkouts(loadMore: true) }
                    } label: {
                        Group {
                            if social.ownPublishedWorkoutsLoading {
                                ProgressView()
                            } else {
                                Text(ATHLTHLocalization.choose(english: "Show 20 more", norwegian: "Vis 20 til"))
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                    }.disabled(social.ownPublishedWorkoutsLoading)
                }
            }.padding(14)
            if social.ownPublishedWorkoutsError {
                Button(ATHLTHLocalization.choose(english: "Retry", norwegian: "Prøv igjen")) {
                    Task { await social.refreshOwnPublishedWorkouts() }
                }
            }
        }
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .refreshable { await social.refreshOwnPublishedWorkouts() }
        .navigationTitle(ATHLTHLocalization.choose(english: "Published workouts", norwegian: "Publiserte økter"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ATHLTHProfilePublishedWorkoutCard: View {
    let item: SocialFeedItem
    let isIndoor: Bool?
    private var activity: WorkoutActivity { HomeFollowingWorkoutPresentation.activity(for: item) }
    private var activityTitle: String {
        if ATHLTHSportCategory.isSport(metadata: item.activity.metadata) {
            return ATHLTHSportCategory.title(from: item.activity.metadata)
        }
        if ATHLTHGhostFeedResult(metadata: item.activity.metadata) != nil { return "Ghost Race" }
        return HomeRecentCardFormat.activity(activity)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink {
                HomeFollowingWorkoutDetailView(item: item)
            } label: {
                HomeFollowingWorkoutArtwork(item: item, activity: activity, height: ATHLTHRecentActivityLayoutPolicy.feedArtworkHeight, embeddedInFeedCard: true, summaryOnly: true, resolvedIndoor: isIndoor)
                    .equatable()
            }.buttonStyle(.plain)

            NavigationLink {
                HomeFollowingWorkoutDetailView(item: item)
            } label: {
                HStack(spacing: 8) {
                    SocialAvatar(profile: item.actor, size: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHFeedWorkoutNaming.title(item.activity.title, metadata: item.activity.metadata))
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
    var resolvedIndoor: Bool? = nil
    @State private var sharedRouteImage: UIImage?

    // Reactions/comments are not artwork inputs. Keep the same rendered
    // route and anatomy when only social engagement changes.
    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.activity == rhs.activity &&
        lhs.height == rhs.height &&
        lhs.embeddedInFeedCard == rhs.embeddedInFeedCard &&
        lhs.summaryOnly == rhs.summaryOnly &&
        lhs.resolvedIndoor == rhs.resolvedIndoor &&
        lhs.item.activity.metadata == rhs.item.activity.metadata
    }

    private var ghostResult: ATHLTHGhostFeedResult? { ATHLTHGhostFeedResult(metadata: item.activity.metadata) }

    private var usesTreadmillPhoto: Bool {
        !ATHLTHSportCategory.isSport(metadata: item.activity.metadata) && ghostResult == nil &&
        HomeTreadmillRecentArtwork.usesTreadmillPhoto(
            for: activity, isIndoor: resolvedIndoor ?? (item.activity.metadata?["is_indoor"] == "true"))
    }

    private var artworkTitle: String {
        if ATHLTHSportCategory.isSport(metadata: item.activity.metadata) {
            return ATHLTHSportCategory.title(from: item.activity.metadata)
        }
        if ghostResult != nil { return "Ghost Race" }
        return usesTreadmillPhoto ? HomeTreadmillRecentArtwork.artworkTitle
            : ATHLTHFeedWorkoutNaming.label(for: activity, metadata: item.activity.metadata)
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
            standardArtwork.frame(height: height)
        }
        .clipped()
        .task(id: summaryOnly ? nil : item.activity.metadata?["route_preview"]) {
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

    @ViewBuilder private var standardArtwork: some View {
            if embeddedInFeedCard {
                ATHLTHFeedArtworkOverlay(
                    title: artworkTitle, icon: ATHLTHSportCategory.isSport(metadata: item.activity.metadata) ? "sportscourt.fill" : ghostResult != nil ? "flag.checkered" : activity.icon, height: height,
                    metrics: .init(
                        duration: HomeRecentCardFormat.number(item, key: "duration_seconds"),
                        distanceMeters: HomeRecentCardFormat.number(item, key: "distance_meters"),
                        exerciseCount: HomeRecentCardFormat.integer(item, key: "exercise_count"),
                        volumeKilograms: HomeRecentCardFormat.number(item, key: "volume_kg"),
                        strength: activity == .strength,
                        showsPace: activity == .running || activity == .walking || activity == .hiking
                    ),
                    badge: ghostResult?.gapText
                ) { backgroundArtwork }
            } else {
                backgroundArtwork
            }
    }

    @ViewBuilder private var backgroundArtwork: some View {
        if ATHLTHSportCategory.isSport(metadata: item.activity.metadata) {
            ATHLTHHomeSportsFeedPhoto(height: height)
        } else if ghostResult != nil {
            ATHLTHGhostFeedPhoto(height: height)
        } else if activity == .strength && summaryOnly {
            HomeFeedStrengthSummaryArtwork(height: height)
                .overlay(alignment: .trailing) {
                    HomeCachedMuscleThumbnail(groups: item.activity.metadata?["muscle_groups"])
                        .frame(width: min(150, height * 1.1), height: height - 12)
                        .padding(.trailing, 8)
                }
        } else if usesTreadmillPhoto {
            HomeTreadmillRecentPhoto(height: height)
        } else if summaryOnly && (activity == .walking || activity == .hiking) {
            HomeFeedBundledPhoto(name: "GoalWalking", height: height)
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
        } else if summaryOnly {
            HomeFeedBundledPhoto(name: ATHLTHHomeFeedFallbackPolicy.otherImageName(for: activity), height: height)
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
        // The personal-only scope must not build or sort the social feed.
        let local: [HomeActivityStreamItem]
        if showOnlyMine || scope == .mine {
            local = myWorkouts.map { HomeActivityStreamItem(source: .mine($0)) }
                .sorted { $0.date > $1.date }
        } else {
            local = HomeActivityStreamBuilder.make(mine: myWorkouts, social: social)
        }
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
        // The empty-state and lazy rows consume the same projection.
        let visibleItems = filtered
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
                    } else if visibleItems.isEmpty {
                        emptyHistory
                    } else {
                        ForEach(visibleItems) {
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
            let strengthLog = strengthWorkout(for: workout)
            NavigationLink {
                HomePersonalActivityDestination(
                    workout: workout,
                    strengthWorkout: strengthLog
                )
            } label: {
                HomePersonalHistoryCard(
                    workout: workout,
                    strengthWorkout: strengthLog,
                    phoneWorkout: localPhoneWorkout(for: workout)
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
            await health.refreshAfterUserRequest()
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
                                size: 10,
                                weight: .bold
                            )
                        ).minimumScaleFactor(0.8)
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
                        size: 10,
                        weight: .bold
                    )
                ).minimumScaleFactor(0.8)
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
            return ATHLTHMetricText.compactDuration(minutes: minutes)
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

        return ATHLTHMetricText.kilometers(meters / 1_000, digits: 2)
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
                Text(ATHLTHFeedWorkoutNaming.title(item.activity.title, metadata: item.activity.metadata))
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
    @State private var sending = false

    private var canRead: Bool {
        guard let owner = social.currentUserID, item.activity.actorID == item.actor.userID else { return false }
        let actor = item.actor.userID
        if actor == owner { return true }
        guard !social.mutedUserIDs.contains(actor),
              !social.blockedUsers.contains(where: { $0.profile.userID == actor }) else { return false }
        return item.activity.visibility == "public" ||
            (item.activity.visibility == "friends" && social.followingIDs.contains(actor) &&
                social.followerIDs.contains(actor))
    }

    private var currentItem: SocialFeedItem {
        social.ownPublishedWorkouts.first(where: { $0.id == item.id }) ??
        social.homeFriendFeedSnapshot(for: social.currentUserID).first(where: { $0.id == item.id }) ??
        social.feed.first(where: { $0.id == item.id }) ?? item
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(canRead ? currentItem.comments : []) { comment in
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
                    guard !sending, canRead, !body.isEmpty, let owner = social.currentUserID else { return }
                    let draft = text
                    sending = true
                    Task {
                        defer { sending = false }
                        guard social.currentUserID == owner, canRead else { return }
                        let posted = await social.addComment(activityID: item.id, body: body)
                        if posted && social.currentUserID == owner && text == draft { text = "" }
                    }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                    .buttonStyle(.plain)
                .disabled(sending || !canRead)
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
        .onChange(of: canRead, initial: true) { _, allowed in if !allowed { dismiss() } }
        .onChange(of: social.currentUserID) { _, _ in text = ""; dismiss() }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Following history card

/// Empty muscle data should never render an inactive two-body atlas.
/// Shared by personal workouts and workouts in the activity feed.
enum HomeStrengthArtworkPolicy {
    static func usesFallbackPhoto(
        _ profile: StrengthMuscleProfile
    ) -> Bool {
        profile.activations.isEmpty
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

// Home must never render anatomy or create a map merely because a card
// becomes visible. Reuse the existing bundled gym photo behind the metric overlay.
/// Feed muscle illustrations are small raster previews, keyed only by
/// the already shared muscle groups. No exercise, account or health record
/// is stored in this bounded, in-memory cache.
@MainActor
private struct HomeCachedMuscleThumbnail: View {
    let groups: String?
    @State private var rendered: UIImage?
    @State private var renderedKey: String?

    private var key: String {
        (groups ?? "").split(separator: "|").prefix(8).map(String.init).sorted().joined(separator: "|")
    }

    var body: some View {
        Group {
            if renderedKey == key, let rendered {
                Image(uiImage: rendered).resizable().scaledToFit()
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .task(id: key) {
            let requested = key
            rendered = nil
            renderedKey = nil
            guard !requested.isEmpty else { return }
            // No rasterization while the scroll surface is interactive.
            // The task cancels on disappearing or a changed recipe.
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            while ATHLTHOptionalScrollWork.isScrolling {
                guard !Task.isCancelled else { return }
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            }
            guard !Task.isCancelled, key == requested else { return }
            let image = ATHLTHShareMusclePreview.image(groups: requested.split(separator: "|").map(String.init))
            guard !Task.isCancelled, key == requested else { return }
            rendered = image; renderedKey = requested
        }
    }
}

private struct HomeFeedBundledPhoto: View {
    let name: String
    let height: CGFloat
    var body: some View {
        GeometryReader { geometry in
            Image(name).resizable().scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

private struct HomeFeedStrengthSummaryArtwork: View {
    let height: CGFloat

    var body: some View {
        // Dedicated panoramic strength photo, without starting the full
        // anatomy renderer during feed scrolling. Muscle thumbnails stay native.
        HomeFeedBundledPhoto(name: ATHLTHStrengthCompletedHeroCard.feedBackgroundAssetName, height: height)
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
    @State private var ghostResult: ATHLTHGhostFeedResult?
    @EnvironmentObject private var session: AppSessionStore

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
                (ghostResult != nil || !(workout.activity == .running && workout.isIndoor == true)) {
                ATHLTHFeedArtworkOverlay(
                    title: ghostResult != nil ? "Ghost Race" : workout.isSports ? workout.sportsActivityTitle : ATHLTHFeedWorkoutNaming.label(
                        for: workout.activity,
                        exerciseCount: workout.strengthExerciseCount ?? strengthWorkout?.exercises.count,
                        hasRunning: strengthWorkout.map(ATHLTHFeedWorkoutNaming.isStrengthAndRunning) ?? false),
                    icon: ghostResult != nil ? "flag.checkered" : workout.presentationIcon, height: height,
                    metrics: .init(
                        duration: workout.duration, distanceMeters: workout.distanceMeters,
                        exerciseCount: workout.strengthExerciseCount ?? strengthWorkout?.exercises.count,
                        volumeKilograms: workout.strengthTotalVolumeKilograms ?? strengthWorkout?.totalVolumeKilograms,
                        strength: workout.activity == .strength,
                        showsPace: workout.activity == .running || workout.activity == .walking || workout.activity == .hiking
                    ),
                    averageHeartRate: workout.isSports ? workout.recordedAverageHeartRate : workout.strengthWorkoutAverageHeartRateBPM,
                    badge: ghostResult?.gapText
                ) { background }
            } else {
                background
            }
        }
            .frame(height: height)
            .clipped()
            .task(id: workout.id) {
                ghostResult = workout.activity == .running && !workout.isSports && session.signedIn
                    ? ATHLTHGhostFeedResultStore.result(workoutID: workout.id, userID: session.profile.userID) : nil
                guard !summaryOnly else { return }
                await loadRoutePreviewIfNeeded()
            }
    }

    @ViewBuilder
    private var background:
        some View {
        if workout.isSports {
            ATHLTHHomeSportsFeedPhoto(height: height)
        } else if ghostResult != nil {
            ATHLTHGhostFeedPhoto(height: height)
        } else if workout.activity == .running,
           workout.isIndoor == true {
            HomeTreadmillRecentArtwork(
                workout: workout,
                averageHeartRate: workout.recordedAverageHeartRate,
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

/// The feed has one detail surface for the author's own workout and a
/// friend's published workout. Private HealthKit detail is only resolved on
/// the signed-in author's device, by exact recording identity.
struct HomeFollowingWorkoutDetailView: View {
    let item: SocialFeedItem
    /// Opened from the share icon in the feed: prepare the same export data,
    /// then go straight to the composer.
    var showsShareComposerOnly = false
    @State private var shareReady = false
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var phone: IPhoneWorkoutStore

    @State private var ghostReport: ATHLTHGhostRaceReport?
    @State private var ownWorkout: SocialPublishableWorkout?
    @State private var loadedOwner: UUID?
    @State private var loadedWorkoutID: UUID?
    @State private var pulseProjection = ATHLTHSummaryPulseProjection(samples: [], maximumBPM: nil)
    @State private var strengthProjection: ATHLTHSummaryStrengthProjection?
    @State private var splits: [ATHLTHRunningResultInsights.KilometerSplit] = []
    @State private var elevation: [ATHLTHRunningResultInsights.ElevationPoint] = []
    @State private var healthDistance = false
    @State private var publishedRoute: [CLLocationCoordinate2D] = []
    @State private var privateRoute: [CLLocationCoordinate2D] = []
    @State private var privateShareRoute: ATHLTHShareRoute?
    @State private var loadingPrivate = false

    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }
    private var activity: WorkoutActivity { HomeFollowingWorkoutPresentation.activity(for: item) }
    private var owner: UUID? {
        guard session.signedIn, let id = social.currentUserID, id == session.profile.userID,
              ATHLTHFeedWorkoutExportPolicy.allows(item.activity, displayedActorID: item.actor.userID, owner: id) else { return nil }
        return id
    }
    private var workoutID: UUID? { Self.workoutID(for: item) }

    static func workoutID(for item: SocialFeedItem) -> UUID? {
        if let raw = item.activity.metadata?["workout_id"], let id = UUID(uuidString: raw) { return id }
        guard let key = item.activity.eventKey?.lowercased() else { return nil }
        for prefix in ["strength-workout-", "workout-"] where key.hasPrefix(prefix) {
            if let id = UUID(uuidString: String(key.dropFirst(prefix.count))) { return id }
        }
        return nil
    }
    private var privateWorkout: SocialPublishableWorkout? {
        guard let owner, owner == loadedOwner, workoutID == loadedWorkoutID else { return nil }
        return ownWorkout
    }
    private var hasPrivateData: Bool { owner != nil && owner == loadedOwner && workoutID == loadedWorkoutID }
    private var routeCoordinates: [CLLocationCoordinate2D] {
        guard environmentIndoor != true else { return [] }
        return hasPrivateData && privateRoute.count >= 2 ? privateRoute : publishedRoute
    }
    private func number(_ key: String) -> Double? { HomeRecentCardFormat.number(item, key: key) }
    private var duration: Double? { ATHLTHWorkoutSummaryEngine.positive(privateWorkout?.duration) ?? number("duration_seconds") }
    private var distance: Double? { ATHLTHWorkoutSummaryEngine.positive(privateWorkout?.distanceMeters) ?? number("distance_meters") }
    private var pace: Double? {
        guard let duration, let distance, distance > 0 else { return nil }
        return ATHLTHWorkoutSummaryEngine.positive(duration * 1000 / distance)
    }
    private var speed: String? {
        guard let duration, let distance, duration > 0 else { return nil }
        let value = distance / duration * 3.6
        guard value.isFinite, value > 0 else { return nil }
        return ATHLTHWorkoutSummaryEngine.speedText(value)
    }
    private var averagePulse: Double? {
        ATHLTHWorkoutSummaryEngine.positive(privateWorkout?.recordedAverageHeartRate) ??
        ATHLTHWorkoutSummaryEngine.positive(privateWorkout?.strengthWorkoutAverageHeartRateBPM) ??
        (hasPrivateData ? pulseProjection.average : nil)
    }
    private var maximumPulse: Double? {
        ATHLTHWorkoutSummaryEngine.positive(privateWorkout?.recordedMaximumHeartRate) ??
        (hasPrivateData ? pulseProjection.maximum : nil)
    }
    // Only a locally resolved own workout can contribute private values. An
    // old own post can still export its deliberately published summary.
    private var sharePayload: ATHLTHWorkoutSharePayload? {
        guard owner != nil, let workoutID else { return nil }
        if let privateWorkout {
            return .init(workout: privateWorkout, averageHeartRate: averagePulse,
                completedSets: strengthProjection?.rows.reduce(0) { $0 + $1.sets },
                route: routeCoordinates, shareRoute: privateRoute.count >= 2 ? privateShareRoute : ATHLTHShareRoute(published: publishedRoute), elevationGain: elevation.count >= 5 ? zip(elevation, elevation.dropFirst()).reduce(0.0) { $0 + max(0, $1.1.altitudeMeters - $1.0.altitudeMeters) } : nil,
                bestKilometer: splits.map(\.durationSeconds).min(), partners: social.acceptedTrainingPartnerNames(for: workoutID), maximumHeartRate: maximumPulse)
        }
        var metrics: [ATHLTHWorkoutSharePayload.Field: String] = [:]
        if let duration { metrics[.duration] = ATHLTHWorkoutSummaryEngine.durationText(duration) }
        if let distance { metrics[.distance] = ATHLTHMetricText.kilometers(distance / 1000, digits: 2) }
        if let pace, [.running, .walking, .hiking].contains(activity) {
            metrics[.pace] = ATHLTHWorkoutSummaryEngine.paceText(pace)
        }
        if let count = HomeRecentCardFormat.integer(item, key: "exercise_count") { metrics[.exercises] = String(count) }
        if let volume = HomeFollowingWorkoutPresentation.volumeText(for: item) { metrics[.volume] = volume }
        if let partnerNames = item.activity.metadata?["with_names"], !partnerNames.isEmpty { metrics[.partners] = String(partnerNames.prefix(100)) }
        let artwork: String
        switch activity {
        case .running where ghostResult != nil: artwork = "GhostRaceHero"
        case .running: artwork = item.activity.metadata?["is_indoor"] == "true" ? "StrengthFeedGym" : "GoalRunning"
        case .walking, .hiking: artwork = "GoalWalking"
        case .strength: artwork = "StrengthQuickHero"
        default: artwork = "TrainHero"
        }
        return .init(publishedWorkoutID: workoutID,
                     title: ATHLTHFeedWorkoutNaming.title(item.activity.title, metadata: item.activity.metadata),
                     artwork: artwork, metrics: metrics, publishedRoute: routeCoordinates)
    }

    var body: some View {
        if showsShareComposerOnly { shareContent } else { detailContent }
    }

    private var shareContent: some View {
        Group {
            if shareReady, let sharePayload {
                ATHLTHWorkoutShareComposer(payload: sharePayload)
            } else if shareReady {
                ContentUnavailableView(tr("This workout cannot be shared", "Denne økten kan ikke deles"),
                                       systemImage: "square.and.arrow.up")
            } else {
                ProgressView(tr("Preparing workout…", "Gjør klar økten …"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task(id: owner) {
            shareReady = false
            publishedRoute = WorkoutRouteSharing.decode(item.activity.metadata?["route_preview"]).map(\.coordinate)
            await loadOwnWorkout()
            guard !Task.isCancelled else { return }
            shareReady = true
        }
    }

    private var detailContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ATHLTHWorkoutSummaryHero(
                    title: ATHLTHFeedWorkoutNaming.title(item.activity.title, metadata: item.activity.metadata),
                    subtitle: item.actor.resolvedName + " · " +
                        (privateWorkout?.startDate ?? item.activity.createdAt).formatted(date: .abbreviated, time: .shortened),
                    category: ATHLTHSportCategory.isSport(metadata: item.activity.metadata)
                        ? ATHLTHSportCategory.title(from: item.activity.metadata)
                        : ghostResult != nil ? "Ghost Race" : HomeRecentCardFormat.activity(activity),
                    icon: activity.icon, coordinates: routeCoordinates,
                    routeIdentity: item.activity.id.uuidString + "|" + (hasPrivateData ? owner?.uuidString ?? "" : "published"))
                ATHLTHSummaryMetricsCard(metrics: overviewMetrics)
                // Detailed comparisons stay on the athlete's own device.
                if owner != nil, let ghostReport { ATHLTHGhostRaceReportView(report: ghostReport, allowsRematch: true) }
                if owner != nil {
                    if hasPrivateData {
                        ATHLTHSummaryPulseCard(projection: pulseProjection, average: averagePulse, maximum: maximumPulse)
                        if let strengthProjection {
                            ATHLTHSummaryStrengthCard(projection: strengthProjection)
                        }
                        if !splits.isEmpty || !elevation.isEmpty {
                            ATHLTHSummaryRunCard(splits: splits, elevation: elevation, healthDistance: healthDistance)
                        }
                    } else if loadingPrivate {
                        ProgressView().frame(maxWidth: .infinity).padding()
                    }
                }
                extraDetails
                HomeCompactActivityEngagementRow(item: item, snapshotOnly: false)
                    .padding(14)
                    .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 20))
                if owner == nil {
                    NavigationLink {
                        FriendProfileView(userID: item.actor.userID)
                    } label: {
                        HStack {
                            SocialAvatar(profile: item.actor, size: 35)
                            Text(item.actor.resolvedName).font(.subheadline.weight(.semibold))
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                        }.padding(14).background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 20))
                    }.buttonStyle(.plain)
                }
            }
            .padding(16).frame(maxWidth: 760).frame(maxWidth: .infinity)
            .containerRelativeFrame(.horizontal)
        }
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .navigationTitle(tr("Workout details", "Øktdetaljer"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let sharePayload, owner != nil {
                    ATHLTHWorkoutShareButton(payload: sharePayload, requiredOwnerID: owner)
                }
            }
        }
        .task(id: item.activity.metadata?["route_preview"]) {
            publishedRoute = WorkoutRouteSharing.decode(item.activity.metadata?["route_preview"]).map(\.coordinate)
        }
        .task(id: (owner?.uuidString ?? "public") + "|" + (workoutID?.uuidString ?? item.activity.id.uuidString)) { await loadOwnWorkout() }
    }

    private var ghostResult: ATHLTHGhostFeedResult? { ATHLTHGhostFeedResult(metadata: item.activity.metadata) }

    private var overviewMetrics: [ATHLTHWorkoutDisplayMetric] {
        var metrics = [ATHLTHWorkoutDisplayMetric(icon: "clock", label: tr("Duration", "Varighet"),
                                                value: ATHLTHWorkoutSummaryEngine.durationText(duration))]
        if let distance {
            metrics.append(.init(icon: "ruler", label: tr("Distance", "Distanse"), value: ATHLTHWorkoutSummaryEngine.distanceText(distance)))
        }
        if let gap = ghostResult?.gapText {
            metrics.append(.init(icon: "flag.checkered", label: tr("Against the ghost", "Mot ghosten"), value: gap))
        }
        if let pace, [.running, .walking, .hiking].contains(activity) {
            metrics.append(.init(icon: "speedometer", label: tr("Average pace", "Snittempo"), value: ATHLTHWorkoutSummaryEngine.paceText(pace)))
        }
        if let speed, [.running, .walking, .hiking, .cycling].contains(activity) {
            metrics.append(.init(icon: "gauge.with.dots.needle.50percent", label: tr("Average speed", "Snittfart"), value: speed))
        }
        if activity == .strength {
            if let count = privateWorkout?.strengthExerciseCount ?? HomeRecentCardFormat.integer(item, key: "exercise_count") {
                metrics.append(.init(icon: "dumbbell", label: tr("Exercises", "Øvelser"), value: String(count)))
            }
            if let volume = HomeFollowingWorkoutPresentation.volumeText(for: item) {
                metrics.append(.init(icon: "scalemass", label: tr("Volume", "Volum"), value: volume))
            }
            if let strengthProjection, hasPrivateData {
                metrics.append(.init(icon: "square.stack.3d.up", label: tr("Sets", "Sett"), value: String(strengthProjection.rows.reduce(0) { $0 + $1.sets })))
            }
        }
        if let calories = ATHLTHWorkoutSummaryEngine.positive(privateWorkout?.activeEnergyKilocalories) {
            metrics.append(.init(icon: "flame", label: tr("Active energy", "Aktiv energi"), value: ATHLTHWorkoutSummaryEngine.calorieText(calories)))
        }
        return metrics
    }

    private var environmentIndoor: Bool? {
        if let indoor = privateWorkout?.isIndoor { return indoor }
        switch item.activity.metadata?["is_indoor"] {
        case "true": return true
        case "false": return false
        default: return nil
        }
    }

    @ViewBuilder private var extraDetails: some View {
        let caption = item.activity.metadata?["caption"]
        let muscle = activity == .strength ? HomeFollowingWorkoutPresentation.strengthDetailText(for: item) : nil
        let indoor = environmentIndoor
        if caption != nil || muscle != nil || indoor != nil ||
            item.activity.metadata?["with_names"] != nil || item.activity.metadata?["source"] != nil {
            VStack(alignment: .leading, spacing: 12) {
                Text(tr("More about the workout", "Mer om økten")).font(.title3.weight(.semibold))
                if let caption, !caption.isEmpty { Text(caption).font(.subheadline) }
                if let indoor { detailRow(tr("Environment", "Treningssted"), indoor ? tr("Indoor", "Innendørs") : tr("Outdoor", "Utendørs"), "location") }
                if let muscle { detailRow(tr("Muscle groups", "Muskelgrupper"), muscle, "figure.strengthtraining.traditional") }
                if let partners = item.activity.metadata?["with_names"], !partners.isEmpty {
                    detailRow(tr("Trained with", "Trente med"), partners, "person.2")
                }
                if let source = privateWorkout?.source ?? item.activity.metadata?["source"] {
                    detailRow(tr("Recorded with", "Registrert med"), source, "applewatch")
                }
                if let results = privateWorkout?.strengthPerformedExerciseSummaries, !results.isEmpty {
                    ForEach(Array(results.enumerated()), id: \.offset) { _, text in
                        Text(text).font(.subheadline).foregroundStyle(ATHLTHTheme.primaryText)
                    }
                }
            }.padding(16).background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 22))
        }
    }

    private func detailRow(_ title: String, _ value: String, _ icon: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).frame(width: 22).foregroundStyle(ATHLTHTheme.mutedText)
            Text(title).foregroundStyle(ATHLTHTheme.mutedText)
            Spacer()
            Text(value).fontWeight(.medium).multilineTextAlignment(.trailing)
        }.font(.subheadline)
    }

    @MainActor private func loadOwnWorkout() async {
        ghostReport = nil
        if let owner, let workoutID, ghostResult != nil {
            ghostReport = ATHLTHGhostRaceReportStore.report(workoutID: workoutID, userID: owner)
        }
        ownWorkout = nil; loadedOwner = nil; loadedWorkoutID = nil
        pulseProjection = .init(samples: [], maximumBPM: nil)
        strengthProjection = nil; privateRoute = []; privateShareRoute = nil; splits = []; elevation = []; healthDistance = false
        guard let owner, let id = workoutID else { loadingPrivate = false; return }
        loadingPrivate = true
        defer { if self.owner == owner { loadingPrivate = false } }
        let hidden = HomeActivityVisibilityStore.hiddenWorkoutIDs(userID: owner)
        guard !hidden.contains(id) else { return }
        let logs = strength.isLoaded(for: owner) ? strength.workoutHistory.filter {
            $0.id == id || $0.healthMetrics.healthKitWorkoutUUID == id
        } : []
        let recordings = phone.recordingAccountID == owner ? phone.history.filter {
            $0.id == id || $0.healthID == id
        } : []
        let healthID = logs.first?.healthMetrics.healthKitWorkoutUUID ?? recordings.first?.healthID ?? id
        var summaries = health.workouts.filter { $0.id == healthID }
        if summaries.isEmpty, logs.isEmpty, recordings.isEmpty, health.hasRequestedAuthorization,
           let history = try? await health.workoutHistory() {
            summaries = history.filter { $0.id == healthID }
        }
        guard !Task.isCancelled, self.owner == owner, self.workoutID == id else { return }
        let catalog = HomePersonalWorkoutCatalog.merge(healthSummaries: summaries,
            strengthHistory: logs, phoneHistory: recordings, excludedIDs: hidden)
        guard let local = catalog.first(where: { $0.id == id || $0.id == healthID }) else { return }
        ownWorkout = local
        loadedOwner = owner
        loadedWorkoutID = id
        if let log = logs.first { strengthProjection = .init(workout: log) }

        async let measured = health.runningHeartRateTimeline(for: healthID)
        let foot = [.running, .walking, .hiking].contains(local.activity)
        if local.isIndoor != true {
            let recorded = recordings.first?.points.map(\.location) ?? []
            let route: [CLLocation]
            if recorded.count >= 2 { route = recorded }
            else { route = await health.workoutRoute(for: healthID) }
            guard !Task.isCancelled, self.owner == owner, loadedOwner == owner, self.workoutID == id else { return }
            let valid = route.filter { CLLocationCoordinate2DIsValid($0.coordinate) &&
                ($0.horizontalAccuracy < 0 || $0.horizontalAccuracy <= 65) }
                .sorted { $0.timestamp < $1.timestamp }
            privateRoute = WorkoutRouteSharing.preview(valid, hideStartAndEnd: false).map(\.coordinate)
            privateShareRoute = privateRoute.count >= 2 ? ATHLTHShareRoute(valid) : nil
            if foot {
                elevation = ATHLTHRunningResultInsights.elevationProfile(from: valid)
                splits = ATHLTHRunningResultInsights.kilometerSplits(from: valid, reportedDistanceMeters: local.distanceMeters)
            }
        }
        if foot {
            let measuredSplits = await health.runningDistanceKilometerSplits(for: healthID)
            guard !Task.isCancelled, self.owner == owner, loadedOwner == owner else { return }
            if !measuredSplits.isEmpty { splits = measuredSplits; healthDistance = true }
        }
        let samples = await measured
        guard !Task.isCancelled, self.owner == owner, loadedOwner == owner else { return }
        pulseProjection = .init(samples: ATHLTHRunningHeartRateAnalysis.validPoints(samples, from: local.startDate, through: local.endDate),
                                maximumBPM: session.onboardingProfile?.maximumHeartRateBPM.map(Double.init))
    }
}
