import Foundation
import Supabase

final class SupabaseSocialService: Sendable {
    let client: SupabaseClient

    init(client: SupabaseClient = SupabaseEnvironment.client) {
        self.client = client
    }

    var currentUserID: UUID? {
        client.auth.currentUser?.id
    }

    func searchProfiles(_ query: String) async throws -> [SocialProfileCard] {
        let clean = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
            .lowercased()

        guard !clean.isEmpty else { return [] }

        async let usernameRowsTask: [SocialProfileCard] = client
            .from("social_profile_cards")
            .select()
            .ilike("username", pattern: "%\(clean)%")
            .limit(30)
            .execute()
            .value

        async let nameRowsTask: [SocialProfileCard] = client
            .from("social_profile_cards")
            .select()
            .ilike("display_name", pattern: "%\(clean)%")
            .limit(30)
            .execute()
            .value

        let usernameRows = try await usernameRowsTask
        let nameRows = try await nameRowsTask

        var seen = Set<UUID>()
        let rows = (usernameRows + nameRows)
            .filter { seen.insert($0.userID).inserted }
            .sorted {
                $0.resolvedName.localizedCaseInsensitiveCompare(
                    $1.resolvedName
                ) == .orderedAscending
            }

        guard let currentUserID else { return rows }
        return rows.filter { $0.userID != currentUserID }
    }

    func loadVisibleProfileCards() async throws -> [SocialProfileCard] {
        try await client
            .from("social_profile_cards")
            .select()
            .order("updated_at", ascending: false)
            .limit(500)
            .execute()
            .value
    }

    /// Fetch only a user's mutual-follow cards for Home. Unlike the
    /// Community directory, this must not depend on the newest 500 profiles.
    func loadProfileCards(
        for userIDs: Set<UUID>
    ) async throws -> [SocialProfileCard] {
        guard !userIDs.isEmpty else { return [] }
        return try await client
            .from("social_profile_cards")
            .select()
            .in("user_id", values: Array(userIDs))
            .execute()
            .value
    }

    /// Home can filter blocked accounts without downloading the directory.
    func loadBlockedUserIDs() async throws -> Set<UUID> {
        guard let owner = currentUserID else { throw SocialServiceError.notAuthenticated }
        let rows: [BackendBlockRecord] = try await client
            .from("user_blocks")
            .select()
            .eq("blocker_id", value: owner)
            .execute()
            .value
        guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
        return SocialBlockSnapshot(owner: owner, blocks: rows, cards: []).ids
    }

    func loadFriendRequests() async throws -> [SocialFriendRequestRecord] {
        try await client
            .from("friend_requests")
            .select()
            .execute()
            .value
    }

    func loadFollowers(for userID: UUID) async throws -> [SocialFollowRecord] {
        try await client
            .from("profile_follows")
            .select()
            .eq("following_id", value: userID)
            .execute()
            .value
    }

    func loadFollowing(for userID: UUID) async throws -> [SocialFollowRecord] {
        try await client
            .from("profile_follows")
            .select()
            .eq("follower_id", value: userID)
            .execute()
            .value
    }

    func loadFollowOverview(for userID: UUID) async throws -> SocialFollowOverviewRecord {
        try await client
            .rpc("athlth_follow_overview", params: ["target_user_id": userID.uuidString])
            .execute()
            .value
    }

    func loadProfileCards(_ ids: [UUID]) async throws -> [SocialProfileCard] {
        guard !ids.isEmpty else { return [] }
        return try await client
            .from("social_profile_cards")
            .select()
            .in("user_id", values: ids)
            .execute()
            .value
    }

    func follow(_ userID: UUID) async throws {
        guard let followerID = currentUserID,
              followerID != userID
        else {
            throw SocialServiceError.notAuthenticated
        }

        let payload = SocialFollowInsert(
            followerID: followerID,
            followingID: userID
        )

        try await client
            .from("profile_follows")
            .insert(payload)
            .execute()
    }

    func unfollow(_ userID: UUID) async throws {
        guard let followerID = currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        try await client
            .from("profile_follows")
            .delete()
            .eq("follower_id", value: followerID)
            .eq("following_id", value: userID)
            .execute()
    }

    func sendFollowRequest(to recipientID: UUID, message: String? = nil) async throws {
        guard let senderID = currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        let payload = FriendRequestInsert(
            senderID: senderID,
            recipientID: recipientID,
            message: message?.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        try await client
            .from("friend_requests")
            .insert(payload)
            .execute()
    }

    func respondToFriendRequest(
        requestID: UUID,
        status: SocialFriendRequestState
    ) async throws {
        guard status == .accepted || status == .declined || status == .cancelled else {
            throw SocialServiceError.invalidFriendRequestState
        }

        try await client
            .from("friend_requests")
            .update(["status": status.rawValue])
            .eq("id", value: requestID)
            .execute()
    }

    func loadPrivacySettings() async throws -> SocialPrivacySettings {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        var settings: SocialPrivacySettings = try await client
            .from("profile_social_settings")
            .select()
            .eq("user_id", value: currentUserID)
            .single()
            .execute()
            .value
        settings.shareGoals = false
        settings.goalsVisibility = "private"
        return settings
    }

    func updatePrivacySettings(_ settings: SocialPrivacySettings) async throws {
        guard let currentUserID, currentUserID == settings.userID else {
            throw SocialServiceError.notAuthenticated
        }

        let payload = SocialPrivacyUpdate(
            profileVisibility: settings.profileVisibility,
            discoverable: settings.discoverable,
            allowFriendRequests: settings.allowFriendRequests,
            allowDirectMessages: settings.allowDirectMessages,
            trainingFocusVisibility: settings.trainingFocusVisibility,
            trainingPresenceVisibility: settings.trainingPresenceVisibility,
            performanceStatsVisibility: settings.performanceStatsVisibility,
            trophyCabinetVisibility: settings.trophyCabinetVisibility,
            recentActivityVisibility: settings.recentActivityVisibility,
            goalsVisibility: "private",
            gearVisibility: settings.gearVisibility,
            runningPRsVisibility: settings.runningPRsVisibility,
            strengthPRsVisibility: settings.strengthPRsVisibility,
            shareTrainingPresence: settings.shareTrainingPresence,
            showOnlineStatus: settings.showOnlineStatus,
            shareLiveWorkoutLocation: settings.shareLiveWorkoutLocation,
            shareLiveWorkoutHeartRate: settings.shareLiveWorkoutHeartRate,
            liveLocationVisibility: settings.liveLocationVisibility,
            sharePerformanceStats: settings.sharePerformanceStats,
            shareTrophyCabinet: settings.shareTrophyCabinet,
            shareGoals: false,
            shareGear: settings.shareGear,
            shareRecentActivity: settings.shareRecentActivity,
            shareRunningPRs: settings.shareRunningPRs,
            shareStrengthPRs: settings.shareStrengthPRs,
            shareWorkoutTotals: settings.shareWorkoutTotals,
            allowChallengeInvites: settings.allowChallengeInvites
        )

        try await client
            .from("profile_social_settings")
            .update(payload)
            .eq("user_id", value: currentUserID)
            .execute()
    }

    func blockUser(_ userID: UUID) async throws {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        try await client
            .from("user_blocks")
            .insert(BlockInsert(blockerID: currentUserID, blockedID: userID))
            .execute()
    }

    func unblockUser(_ userID: UUID) async throws {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        try await client
            .from("user_blocks")
            .delete()
            .eq("blocker_id", value: currentUserID)
            .eq("blocked_id", value: userID)
            .execute()
    }

    func loadBlockedUsers() async throws -> SocialBlockSnapshot {
        guard let owner = currentUserID else { throw SocialServiceError.notAuthenticated }
        let blocks: [BackendBlockRecord] = try await client
            .from("user_blocks")
            .select()
            .eq("blocker_id", value: owner)
            .execute()
            .value

        guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
        // A directory card can be missing (privacy, deletion or pagination).
        // The block row, not the optional display card, decides eligibility.
        let cards = (try? await loadProfileCards(for: Set(blocks.filter { $0.blockerID == owner }.map(\.blockedID)))) ?? []
        guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
        return SocialBlockSnapshot(owner: owner, blocks: blocks, cards: cards)
    }

    func reportUser(
        _ userID: UUID,
        reason: String,
        details: String?
    ) async throws {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        try await client
            .from("user_reports")
            .insert(
                ReportInsert(
                    reporterID: currentUserID,
                    reportedID: userID,
                    reason: reason,
                    details: details?.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            )
            .execute()
    }

    func syncTrainingFocus(
        _ focus: TrainingFocus,
        focuses: [String]? = nil
    ) async throws {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        try await client
            .from("social_training_focus")
            .upsert(
                SocialTrainingFocusRecord(
                    userID: currentUserID,
                    focus: focus,
                    focuses: focuses ?? ProfileTrainingFocus.orderedIDs(
                        ProfileTrainingFocus.selections(ids: nil, fallback: focus)
                    ),
                    updatedAt: Date()
                )
            )
            .execute()
    }

    func clearTrainingFocus() async throws {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }
        try await client
            .from("social_training_focus")
            .delete()
            .eq("user_id", value: currentUserID)
            .execute()
    }

    func syncPerformanceStats(_ stats: ProfilePerformanceStats, privacy: SocialPrivacySettings) async throws {
        guard let currentUserID, privacy.userID == currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        var payload = SocialPerformanceStats(userID: currentUserID, stats: stats)
        payload.restrictToConsent(privacy)
        try await client
            .from("social_performance_stats")
            .upsert(payload)
            .execute()
    }

    func syncTrophyShowcase(_ trophies: [TrophyProgressItem]) async throws {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        let items = trophies.filter { !$0.isPrivateGoalAward }.map {
            SocialTrophyShowcaseItem(
                trophyID: $0.id,
                title: $0.title,
                stageLabel: $0.stageLabel,
                rarity: $0.displayRarity.title,
                category: $0.category.title,
                systemImage: $0.systemImage,
                unlockedAt: $0.unlockedAt
            )
        }

        try await client
            .from("social_trophy_showcases")
            .upsert(
                TrophyShowcaseWrite(
                    userID: currentUserID,
                    items: items,
                    updatedAt: Date()
                )
            )
            .execute()
    }

    func syncPresence(
        state: TrainingPresenceState,
        workoutTitle: String?,
        startedAt: Date?
    ) async throws {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        try await client
            .from("social_presence")
            .upsert(
                PresenceWrite(
                    userID: currentUserID,
                    state: state.rawValue,
                    workoutTitle: workoutTitle,
                    startedAt: startedAt,
                    updatedAt: Date()
                )
            )
            .execute()
    }

    func loadActivities(
        for userID: UUID,
        limit: Int = 250
    ) async throws -> [SocialActivityRecord] {
        try await client
            .from("social_activities")
            .select()
            .eq("actor_id", value: userID)
            .order("created_at", ascending: false)
            .limit(min(max(limit, 20), 300))
            .execute()
            .value
    }

    /// Never fall back to the old combined row. Missing RPC or denied
    /// consent means no stats are exposed, without breaking the profile.
    private func loadSharedProfilePerformance(_ userID: UUID) async -> [SocialPerformanceStats] {
        let rows: [SocialPerformanceStats]? = try? await client
            .rpc("read_shared_profile_performance", params: ["target_user_id": userID])
            .execute().value
        return (rows ?? []).filter { $0.userID == userID }
    }

    /// Only list memberships that are readable through RLS in public clubs.
    /// An inaccessible club or roster is omitted, never inferred.
    private func loadPublicProfileClubs(_ userID: UUID) async -> [ATHLTHProfileClubRow] {
        guard let owner = currentUserID else { return [] }
        do {
            let memberships: [CommunityGroupMemberRecord] = try await client
                .from("community_group_members").select()
                .eq("user_id", value: userID).limit(50).execute().value
            let ids = Array(Set(memberships.filter { $0.userID == userID }.map(\.groupID)))
            guard currentUserID == owner, !Task.isCancelled, !ids.isEmpty else { return [] }
            let groups: [CommunityGroupRecord] = try await client
                .from("community_groups").select()
                .in("id", values: ids).eq("visibility", value: "public").execute().value
            guard currentUserID == owner, !Task.isCancelled else { return [] }
            return groups.filter { $0.visibility == "public" }.compactMap { group in
                memberships.first { $0.groupID == group.id && $0.userID == userID }.map {
                    ATHLTHProfileClubRow(group: group, role: $0.role)
                }
            }.sorted { $0.group.name.localizedCaseInsensitiveCompare($1.group.name) == .orderedAscending }
        } catch { return [] }
    }

    /// Batch status query; never fetch individual chat rows separately.
    func cancelledSharedWorkoutIDs(_ sourceIDs: [UUID], friendID: UUID) async throws -> Set<UUID> {
        guard let owner = currentUserID, !sourceIDs.isEmpty else { return [] }
        struct DraftStatus: Decodable {
            let sourceID: UUID
            let ownerID: UUID
            let partnerID: UUID
            let cancelledAt: Date?
            enum CodingKeys: String, CodingKey {
                case sourceID = "source_workout_id"
                case ownerID = "owner_id"
                case partnerID = "partner_id"
                case cancelledAt = "cancelled_at"
            }
        }
        var cancelled = Set<UUID>()
        for start in stride(from: 0, to: sourceIDs.count, by: 100) {
            let batch = Array(sourceIDs[start..<min(start + 100, sourceIDs.count)])
            let rows: [DraftStatus] = try await client.from("social_workout_draft_lobbies")
                .select("source_workout_id,owner_id,partner_id,cancelled_at")
                .in("source_workout_id", values: batch).execute().value
            guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
            for row in rows where row.cancelledAt != nil &&
                Set([row.ownerID, row.partnerID]) == Set([owner, friendID]) && batch.contains(row.sourceID) {
                cancelled.insert(row.sourceID)
            }
        }
        return cancelled
    }

    func loadFriendProfile(_ userID: UUID) async throws -> SocialFriendProfile {
        guard let owner = currentUserID else { throw SocialServiceError.notAuthenticated }
        async let rawCardTask: [SocialProfileCard] = client
            .from("social_profile_cards")
            .select()
            .eq("user_id", value: userID)
            .limit(1)
            .execute()
            .value

        async let detailRowsTask: [SocialProfileDetailRecord] = client
            .from("social_profile_details")
            .select()
            .eq("user_id", value: userID)
            .execute()
            .value

        let rawCards = try await rawCardTask
        guard let rawCard = rawCards.first else { throw SocialServiceError.profileUnavailable }
        let detailRows = (try? await detailRowsTask) ?? []

        guard currentUserID == owner, !Task.isCancelled, rawCard.userID == userID else { throw CancellationError() }
        // A blocked user's directory identity can still be available to the
        // blocker for the unblock screen, but never for a visited profile.
        let ownBlocks: [BackendBlockRecord] = try await client.from("user_blocks").select()
            .eq("blocker_id", value: owner).eq("blocked_id", value: userID).execute().value
        guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
        guard ownBlocks.isEmpty else { throw SocialServiceError.profileUnavailable }
        var mutual = false
        if owner != userID, rawCard.profileVisibility == "friends" {
            async let outgoing: [SocialFollowRecord] = client.from("profile_follows").select()
                .eq("follower_id", value: owner).eq("following_id", value: userID).execute().value
            async let incoming: [SocialFollowRecord] = client.from("profile_follows").select()
                .eq("follower_id", value: userID).eq("following_id", value: owner).execute().value
            let (out, inc) = try await (outgoing, incoming)
            mutual = !out.isEmpty && !inc.isEmpty
        }
        guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
        let canView = ATHLTHVisitedProfilePolicy.canViewDetails(
            visibility: rawCard.profileVisibility, isOwner: owner == userID, isMutual: mutual, isBlocked: false)
        let card = SocialProfileCard(
            userID: rawCard.userID,
            username: rawCard.username,
            displayName: rawCard.displayName,
            bio: canView ? detailRows.first?.bio : nil,
            avatarURL: rawCard.avatarURL,
            headerArtworkName:
                rawCard.headerArtworkName,
            headerImageURL:
                rawCard.headerImageURL,
            headerDimStrength: rawCard.headerDimStrength,
            profileVisibility: rawCard.profileVisibility,
            createdAt: rawCard.createdAt,
            updatedAt: rawCard.updatedAt
        )

        guard canView else {
            return SocialFriendProfile(card: card, canViewDetails: false, trainingFocus: nil, presence: nil,
                performance: nil, trophies: [], gear: [], workoutMedia: [], recentActivities: [])
        }

        async let sharedProfileTask = ATHLTHSharedProfileService.read(target: userID)
        async let focusRowsTask: [SocialTrainingFocusRecord] = client
            .from("social_training_focus")
            .select()
            .eq("user_id", value: userID)
            .execute()
            .value

        async let presenceRowsTask: [SocialPresenceRecord] = client
            .from("social_presence")
            .select()
            .eq("user_id", value: userID)
            .execute()
            .value

        async let performanceRowsTask = loadSharedProfilePerformance(userID)

        async let trophyRowsTask: [SocialTrophyShowcaseRecord] = client
            .from("social_trophy_showcases")
            .select()
            .eq("user_id", value: userID)
            .execute()
            .value

        async let gearRowsTask: [ProfileGearItem] = client
            .from("profile_gear")
            .select()
            .eq("user_id", value: userID)
            .eq("is_featured", value: true)
            .order("is_featured", ascending: false)
            .order("updated_at", ascending: false)
            .limit(12)
            .execute()
            .value

        async let publicClubsTask = loadPublicProfileClubs(userID)

        async let publicPetsTask: [SocialSharedPet] = client
            .from("profile_pets")
            .select("id,name,species")
            .eq("user_id", value: userID)
            .eq("is_public", value: true)
            .eq("show_on_profile", value: true)
            .order("created_at", ascending: false)
            .limit(3)
            .execute()
            .value

        async let workoutMediaTask: [WorkoutMediaRecord] = client
            .from("workout_media")
            .select()
            .eq("user_id", value: userID)
            .order("created_at", ascending: false)
            .limit(12)
            .execute()
            .value

        async let activitiesTask: [SocialActivityRecord] = client
            .from("social_activities")
            .select()
            .eq("actor_id", value: userID)
            .neq("kind", value: "goal")
            .order("created_at", ascending: false)
            .limit(40)
            .execute()
            .value

        // Optional sections remain independently authorized by RLS.
        let focusRows = (try? await focusRowsTask) ?? []
        let presenceRows = (try? await presenceRowsTask) ?? []
        let performanceRows = await performanceRowsTask
        let trophyRows = (try? await trophyRowsTask) ?? []
        let gearRows = (try? await gearRowsTask) ?? []
        let workoutMedia = (try? await workoutMediaTask) ?? []
        let loadedActivities = (try? await activitiesTask) ?? []
        let publicPets = (try? await publicPetsTask) ?? []
        let publicClubs = await publicClubsTask

        // Do not load reactions/comments from every athlete in Community.
        // Only records for activities the viewer can already read.
        let activities = loadedActivities.filter { !$0.isPrivateGoalContent }
        let ids = activities.map(\.id)
        let reactions: [SocialActivityReactionRecord]
        let comments: [SocialActivityCommentRecord]
        if ids.isEmpty {
            reactions = []
            comments = []
        } else {
            async let scopedReactions: [SocialActivityReactionRecord] = client
                .from("social_activity_reactions")
                .select()
                .in("activity_id", values: ids)
                .order("created_at", ascending: false)
                .limit(800)
                .execute()
                .value
            async let scopedComments: [SocialActivityCommentRecord] = client
                .from("social_activity_comments")
                .select()
                .in("activity_id", values: ids)
                .order("created_at", ascending: true)
                .limit(400)
                .execute()
                .value
            reactions = (try? await scopedReactions) ?? []
            comments = (try? await scopedComments) ?? []
        }

        guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
        let grouped = Dictionary(grouping: reactions, by: \.activityID)
        let commentsByActivity = Dictionary(grouping: comments, by: \.activityID)
        let feed = activities.map {
            SocialFeedItem(
                activity: $0,
                actor: card,
                reactions: grouped[$0.id] ?? [],
                comments: commentsByActivity[$0.id] ?? []
            )
        }

        let sharedProfile = await sharedProfileTask
        guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
        return SocialFriendProfile(
            card: card,
            canViewDetails: true,
            trainingFocus: focusRows.first?.focus,
            presence: presenceRows.first,
            performance: performanceRows.first,
            trophies: (trophyRows.first?.items ?? []).filter { !$0.trophyID.lowercased().hasPrefix("goal.") && !["goals", "mål"].contains($0.category.lowercased()) },
            gear: ATHLTHProfileGearVisibilityPolicy.visibleItems(gearRows, limit: 12),
            workoutMedia: workoutMedia,
            recentActivities: feed,
            trainingFocuses: focusRows.first?.focuses ?? [],
            publicPets: publicPets,
            publicClubs: publicClubs,
            sharedProfile: sharedProfile
        )
    }

    struct SharedWorkoutDate: Decodable {
        let id: UUID
        let actorID: UUID
        let createdAt: Date
        enum CodingKeys: String, CodingKey {
            case id
            case actorID = "actor_id"
            case createdAt = "created_at"
        }
    }

    // Fetch only the columns needed for the graph, within the signed-in user's RLS scope.
    func sharedWorkoutDates(owner: UUID, friends: Set<UUID>, since: Date, through: Date) async throws -> [SharedWorkoutDate] {
        guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
        let allowed = friends.subtracting([owner])
        guard since <= through, !allowed.isEmpty else { return [] }
        let ids = allowed.map(\.uuidString).sorted()
        var result: [SharedWorkoutDate] = []
        var seen = Set<UUID>()
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let start = formatter.string(from: since)
        let end = formatter.string(from: through)
        for offset in stride(from: 0, to: ids.count, by: 50) {
            let batch = Array(ids.dropFirst(offset).prefix(50))
            var lower = 0
            while true {
                guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
                let rows: [SharedWorkoutDate] = try await client.from("social_activities")
                    .select("id,actor_id,created_at")
                    .eq("kind", value: "workout")
                    .in("actor_id", values: batch)
                    .in("visibility", values: ["friends", "public"])
                    .gte("created_at", value: start)
                    .lte("created_at", value: end)
                    .order("created_at", ascending: true)
                    .order("id", ascending: true)
                    .range(from: lower, to: lower + 199)
                    .execute().value
                guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
                for row in rows where allowed.contains(row.actorID) && row.createdAt >= since && row.createdAt <= through {
                    if seen.insert(row.id).inserted { result.append(row) }
                }
                if rows.count < 200 { break }
                lower += rows.count
            }
        }
        return result
    }

    func loadFeed(limit: Int = 60) async throws -> [SocialFeedItem] {
        let activities: [SocialActivityRecord] = try await client
            .from("social_activities")
            .select()
            .neq("kind", value: "goal")
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value

        return try await projectFeed(activities)
    }

    /// Query the owner's published workouts before limiting rows. Never use
    /// the friends feed, local Health history or private review entries.
    func loadOwnPublishedWorkoutFeed(limit: Int = 60, offset: Int = 0) async throws -> [SocialFeedItem] {
        guard let owner = currentUserID else { throw SocialServiceError.notAuthenticated }
        let count = min(max(limit, 1), 60)
        let start = max(0, offset)
        let activities: [SocialActivityRecord] = try await client
            .from("social_activities")
            .select()
            .eq("actor_id", value: owner)
            .eq("kind", value: "workout")
            .in("visibility", values: ["friends", "public"])
            .order("created_at", ascending: false)
            .order("id", ascending: false)
            .range(from: start, to: start + count - 1)
            .execute()
            .value
        guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
        return try await projectFeed(activities)
    }

    /// Page through RLS-visible records in stable order. Filter authorization
    /// before projecting profile cards, reactions or comments.
    func loadHomeFriendFeedPage(friends: Set<UUID>, excluded: Set<UUID>, offset: Int, limit: Int = 18)
        async throws -> (items: [SocialFeedItem], nextOffset: Int, hasMore: Bool) {
        guard let owner = currentUserID else { throw SocialServiceError.notAuthenticated }
        let count = min(max(limit, 1), 36)
        let start = max(0, offset)
        let allowedActors = ATHLTHHomeSocialFeedPolicy.allowedActors(owner: owner, mutualFriends: friends, excluded: excluded)
        let rows: [SocialActivityRecord] = try await client.from("social_activities")
            .select()
            .in("actor_id", values: allowedActors.map { $0.uuidString }.sorted())
            .in("kind", values: ["workout", "personal_record", "trophy"])
            .in("visibility", values: ["friends", "public"])
            .order("created_at", ascending: false)
            .order("id", ascending: false)
            .range(from: start, to: start + count - 1)
            .execute().value
        guard !Task.isCancelled, currentUserID == owner else { throw CancellationError() }
        let allowed = rows.filter {
            ATHLTHHomeSocialFeedPolicy.includes($0, owner: owner, mutualFriends: friends, excluded: excluded)
        }
        let items = try await projectFeed(allowed)
        guard !Task.isCancelled, currentUserID == owner else { throw CancellationError() }
        return (items, start + rows.count, rows.count == count)
    }

    func loadActivityFeedItem(id: UUID) async throws -> SocialFeedItem? {
        guard let owner = currentUserID else { throw SocialServiceError.notAuthenticated }
        let rows: [SocialActivityRecord] = try await client.from("social_activities")
            .select().eq("id", value: id).neq("kind", value: "goal").limit(1).execute().value
        guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
        let items = try await projectFeed(rows)
        guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
        return items.first
    }

    private func projectFeed(_ loaded: [SocialActivityRecord]) async throws -> [SocialFeedItem] {
        let activities = loaded.filter { !$0.isPrivateGoalContent }
        guard !activities.isEmpty else {
            return []
        }

        let activityIDs = activities.map(\.id)

        // Only actor cards are used in the feed projection below. Query the
        // exact actors rather than downloading up to 500 unrelated profiles.
        // The existing profile view and RLS remain the authorization boundary.
        async let cardsTask = loadProfileCards(for: Set(activities.map(\.actorID)))
        async let reactionsTask: [SocialActivityReactionRecord] = client
            .from("social_activity_reactions")
            .select()
            .in("activity_id", values: activityIDs)
            .order("created_at", ascending: false)
            .limit(2_000)
            .execute()
            .value
        async let commentsTask: [SocialActivityCommentRecord] = client
            .from("social_activity_comments")
            .select()
            .in("activity_id", values: activityIDs)
            .order("created_at", ascending: false)
            .limit(600)
            .execute()
            .value
        async let mutedTask = loadMutedUserIDs()

        let (cards, reactions, comments, mutedUserIDs) = try await (
            cardsTask,
            reactionsTask,
            commentsTask,
            mutedTask
        )

        let cardByID = Dictionary(
            uniqueKeysWithValues: cards.map { ($0.userID, $0) }
        )
        let reactionsByActivity = Dictionary(
            grouping: reactions,
            by: \.activityID
        )
        let visibleComments = comments.filter {
            !mutedUserIDs.contains($0.userID)
        }
        let commentsByActivity = Dictionary(
            grouping: visibleComments,
            by: \.activityID
        )

        return activities.compactMap { activity -> SocialFeedItem? in
            guard !mutedUserIDs.contains(activity.actorID),
                  let actor = cardByID[activity.actorID]
            else {
                return nil
            }

            return SocialFeedItem(
                activity: activity,
                actor: actor,
                reactions: reactionsByActivity[activity.id] ?? [],
                comments: (commentsByActivity[activity.id] ?? [])
                    .sorted { $0.createdAt < $1.createdAt }
            )
        }
    }

    func setReaction(
        activityID: UUID,
        reaction: SocialActivityReaction?
    ) async throws {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        if let reaction {
            try await client
                .from("social_activity_reactions")
                .upsert(
                    ReactionWrite(
                        activityID: activityID,
                        userID: currentUserID,
                        reaction: reaction.rawValue
                    ),
                    onConflict: "activity_id,user_id"
                )
                .execute()
        } else {
            try await client
                .from("social_activity_reactions")
                .delete()
                .eq("activity_id", value: activityID)
                .eq("user_id", value: currentUserID)
                .execute()
        }
    }

    func addComment(
        activityID: UUID,
        body: String
    ) async throws {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        let clean = body.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !clean.isEmpty else { return }

        try await client
            .from("social_activity_comments")
            .insert(
                SocialCommentInsert(
                    activityID: activityID,
                    userID: currentUserID,
                    body: String(clean.prefix(280))
                )
            )
            .execute()
    }

    func deleteComment(_ commentID: UUID) async throws {
        try await client
            .from("social_activity_comments")
            .delete()
            .eq("id", value: commentID)
            .execute()
    }

    func setActivityVisibility(_ visibility: ProfileVisibility, eventKeys: [String]) async throws {
        guard let currentUserID else { throw SocialServiceError.notAuthenticated }
        guard !eventKeys.isEmpty else { return }
        try await client
            .from("social_activities")
            .update(["visibility": visibility.rawValue])
            .eq("actor_id", value: currentUserID)
            .in("event_key", values: eventKeys)
            .execute()
    }

    func deleteActivity(_ activityID: UUID) async throws {
        guard currentUserID != nil else {
            throw SocialServiceError.notAuthenticated
        }

        try await client
            .from("social_activities")
            .delete()
            .eq("id", value: activityID)
            .execute()
    }

    func loadMutedUserIDs() async throws -> Set<UUID> {
        guard currentUserID != nil else {
            throw SocialServiceError.notAuthenticated
        }

        let rows: [SocialUserMuteRecord] = try await client
            .from("social_user_mutes")
            .select()
            .execute()
            .value

        return Set(rows.map(\.mutedID))
    }

    func setUserMuted(
        _ userID: UUID,
        muted: Bool
    ) async throws {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }
        guard userID != currentUserID else { return }

        if muted {
            try await client
                .from("social_user_mutes")
                .upsert(
                    SocialUserMuteWrite(
                        muterID: currentUserID,
                        mutedID: userID
                    )
                )
                .execute()
        } else {
            try await client
                .from("social_user_mutes")
                .delete()
                .eq("muter_id", value: currentUserID)
                .eq("muted_id", value: userID)
                .execute()
        }
    }

    func publishActivity(
        eventKey: String,
        kind: String,
        title: String,
        subtitle: String?,
        metadata: [String: String] = [:],
        visibility: ProfileVisibility = .friends
    ) async throws {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        guard kind != "goal", !(kind == "trophy" && (
            metadata["trophy_id"]?.lowercased().hasPrefix("goal.") == true ||
            eventKey.lowercased().hasPrefix("trophy-goal.")
        )) else { return }

        let existing: [SocialActivityRecord] = try await client
            .from("social_activities")
            .select()
            .eq("actor_id", value: currentUserID)
            .eq("event_key", value: eventKey)
            .execute()
            .value

        guard existing.isEmpty else { return }

        try await client
            .from("social_activities")
            .insert(
                ActivityInsert(
                    actorID: currentUserID,
                    kind: kind,
                    title: title,
                    subtitle: subtitle,
                    metadata: kind == "workout" ? WorkoutFeedSafety.sanitizedMetadata(metadata) : metadata,
                    visibility: visibility.rawValue,
                    eventKey: eventKey
                )
            )
            .execute()
    }

    func loadInboxEvents() async throws -> [SocialInboxEvent] {
        try await client
            .from("social_inbox_events")
            .select()
            .order("created_at", ascending: false)
            .limit(100)
            .execute()
            .value
    }

    /// Bulk-acknowledge only the signed-in athlete's competition notices.
    /// Direct-message events and other tournaments are not touched.
    func markTournamentInboxEventsRead(_ tournamentID: UUID) async throws {
        guard let userID = currentUserID else { return }
        try await client
            .from("social_inbox_events")
            .update(["read_at": ISO8601DateFormatter().string(from: Date())])
            .eq("recipient_id", value: userID)
            .eq("entity_type", value: "athlth_tournament")
            .eq("entity_id", value: tournamentID)
            .is("read_at", value: nil)
            .execute()
    }

    func markInboxEventRead(_ eventID: UUID) async throws {
        try await client
            .from("social_inbox_events")
            .update(["read_at": ISO8601DateFormatter().string(from: Date())])
            .eq("id", value: eventID)
            .execute()
    }

    func loadRemoteChallenges() async throws -> [ATHLTHChallenge] {
        // Newer servers expire never-accepted invitations atomically before
        // returning rows. Older deployments may not have the RPC yet; local
        // ChallengeStore still enforces the same read-only status policy.
        _ = try? await client
            .rpc("expire_unaccepted_social_challenges")
            .execute()

        let backendChallenges: [BackendSocialChallenge] = try await client
            .from("social_challenges")
            .select()
            .order("created_at", ascending: false)
            .limit(150)
            .execute()
            .value

        guard !backendChallenges.isEmpty else { return [] }

        let backendParticipants: [BackendChallengeParticipant] = try await client
            .from("social_challenge_participants")
            .select()
            .limit(1_000)
            .execute()
            .value

        let backendAttempts: [BackendChallengeAttempt] = try await client
            .from("social_challenge_attempts")
            .select()
            .order("submitted_at", ascending: false)
            .limit(1_000)
            .execute()
            .value

        let backendCheckIns: [BackendChallengeCheckIn] = try await client
            .from("social_challenge_checkins")
            .select()
            .order("checked_in_at", ascending: false)
            .limit(1_000)
            .execute()
            .value

        let cards = try await loadVisibleProfileCards()
        let cardByID = Dictionary(
            uniqueKeysWithValues:
                cards.map { ($0.userID, $0) }
        )

        return backendChallenges.compactMap { backend in
            guard let sport =
                    ATHLTHChallengeSport(
                        rawValue: backend.sport
                    ),
                  let status =
                    ATHLTHChallengeStatus(
                        rawValue: backend.status
                    ),
                  let visibility =
                    ProfileVisibility(
                        rawValue: backend.visibility
                    )
            else {
                return nil
            }

            let participants = backendParticipants
                .filter {
                    $0.challengeID == backend.id
                }
                .compactMap {
                    row -> ChallengeParticipant? in

                    guard let state =
                            ChallengeParticipantState(
                                rawValue: row.state
                            )
                    else {
                        return nil
                    }

                    let card = cardByID[row.userID]

                    return ChallengeParticipant(
                        id: row.id,
                        userID: row.userID,
                        username: card?.username,
                        displayName:
                            card?.resolvedName ??
                            "ATHLTH Athlete",
                        state: state,
                        invitedAt: row.invitedAt,
                        respondedAt: row.respondedAt
                    )
                }

            let attempts = backendAttempts
                .filter {
                    $0.challengeID == backend.id
                }
                .compactMap {
                    row -> ChallengeAttempt? in

                    guard let verification =
                            ChallengeAttemptVerification(
                                rawValue: row.verification
                            )
                    else {
                        return nil
                    }

                    return ChallengeAttempt(
                        id: row.id,
                        challengeID: row.challengeID,
                        participantID:
                            row.participantID,
                        userID: row.userID,
                        participantName:
                            row.participantName,
                        submittedAt:
                            row.submittedAt,
                        startedAt: row.startedAt,
                        endedAt: row.endedAt,
                        verification: verification,
                        sourceWorkoutID:
                            row.sourceWorkoutID,
                        durationSeconds:
                            row.durationSeconds,
                        distanceMeters:
                            row.distanceMeters,
                        weightKilograms:
                            row.weightKilograms,
                        reps: row.reps,
                        volumeKilograms:
                            row.volumeKilograms,
                        routeMatchPercent:
                            row.routeMatchPercent,
                        score: row.score,
                        detail: row.detail,
                        manualNote: row.manualNote,
                        isEligible: row.isEligible,
                        ineligibilityReason:
                            row.ineligibilityReason
                    )
                }

            let checkIns = backendCheckIns
                .filter {
                    $0.challengeID == backend.id
                }
                .map {
                    ChallengeMeetupCheckIn(
                        id: $0.id,
                        participantID:
                            $0.participantID,
                        checkedInAt:
                            $0.checkedInAt,
                        distanceFromMeetupMeters:
                            $0.distanceFromMeetupMeters,
                        verifiedNearMeetup:
                            $0.verifiedNearMeetup
                    )
                }

            return ATHLTHChallenge(
                id: backend.id,
                creatorID: backend.creatorID,
                title: backend.title,
                sport: sport,
                status: status,
                createdAt: backend.createdAt,
                participants: participants,
                rules: backend.rules,
                attempts: attempts,
                checkIns: checkIns,
                visibility: visibility,
                rulesLockedAt:
                    backend.rulesLockedAt
            )
        }
    }

    func searchRemoteChallenges(
        _ query: String,
        limit: Int = 20
    ) async throws -> [ATHLTHChallenge] {
        let clean = query.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard clean.count >= 2 else { return [] }

        let boundedLimit = min(max(limit, 8), 30)
        let pattern = "%\(clean)%"

        async let titleRows: [BackendSocialChallenge] = client
            .from("social_challenges")
            .select()
            .ilike("title", pattern: pattern)
            .limit(boundedLimit)
            .execute()
            .value

        async let sportRows: [BackendSocialChallenge] = client
            .from("social_challenges")
            .select()
            .ilike("sport", pattern: pattern)
            .limit(boundedLimit)
            .execute()
            .value

        let (titles, sports) = try await (
            titleRows,
            sportRows
        )

        var seen = Set<UUID>()
        let matches = (titles + sports)
            .filter { seen.insert($0.id).inserted }
            .prefix(boundedLimit)
            .map { $0 }

        return try await hydrateChallenges(matches)
    }

    private func hydrateChallenges(
        _ backendChallenges: [BackendSocialChallenge]
    ) async throws -> [ATHLTHChallenge] {
        guard !backendChallenges.isEmpty else { return [] }

        let challengeIDs =
            backendChallenges.map { $0.id.uuidString }

        async let participantsTask: [BackendChallengeParticipant] = client
            .from("social_challenge_participants")
            .select()
            .in("challenge_id", values: challengeIDs)
            .limit(1_000)
            .execute()
            .value

        async let attemptsTask: [BackendChallengeAttempt] = client
            .from("social_challenge_attempts")
            .select()
            .in("challenge_id", values: challengeIDs)
            .order("submitted_at", ascending: false)
            .limit(1_000)
            .execute()
            .value

        async let checkInsTask: [BackendChallengeCheckIn] = client
            .from("social_challenge_checkins")
            .select()
            .in("challenge_id", values: challengeIDs)
            .order("checked_in_at", ascending: false)
            .limit(1_000)
            .execute()
            .value

        let (
            backendParticipants,
            backendAttempts,
            backendCheckIns
        ) = try await (
            participantsTask,
            attemptsTask,
            checkInsTask
        )

        let participantUserIDs =
            Set(backendParticipants.map(\.userID))

        let cards: [SocialProfileCard]
        if participantUserIDs.isEmpty {
            cards = []
        } else {
            cards = try await client
                .from("social_profile_cards")
                .select()
                .in(
                    "user_id",
                    values: participantUserIDs.map(\.uuidString)
                )
                .execute()
                .value
        }

        let cardByID = Dictionary(
            uniqueKeysWithValues:
                cards.map { ($0.userID, $0) }
        )

        return backendChallenges.compactMap { backend in
            guard let sport =
                    ATHLTHChallengeSport(
                        rawValue: backend.sport
                    ),
                  let status =
                    ATHLTHChallengeStatus(
                        rawValue: backend.status
                    ),
                  let visibility =
                    ProfileVisibility(
                        rawValue: backend.visibility
                    )
            else {
                return nil
            }

            let participants = backendParticipants
                .filter {
                    $0.challengeID == backend.id
                }
                .compactMap {
                    row -> ChallengeParticipant? in

                    guard let state =
                            ChallengeParticipantState(
                                rawValue: row.state
                            )
                    else {
                        return nil
                    }

                    let card = cardByID[row.userID]

                    return ChallengeParticipant(
                        id: row.id,
                        userID: row.userID,
                        username: card?.username,
                        displayName:
                            card?.resolvedName ??
                            "ATHLTH Athlete",
                        state: state,
                        invitedAt: row.invitedAt,
                        respondedAt: row.respondedAt
                    )
                }

            let attempts = backendAttempts
                .filter {
                    $0.challengeID == backend.id
                }
                .compactMap {
                    row -> ChallengeAttempt? in

                    guard let verification =
                            ChallengeAttemptVerification(
                                rawValue: row.verification
                            )
                    else {
                        return nil
                    }

                    return ChallengeAttempt(
                        id: row.id,
                        challengeID: row.challengeID,
                        participantID:
                            row.participantID,
                        userID: row.userID,
                        participantName:
                            row.participantName,
                        submittedAt:
                            row.submittedAt,
                        startedAt: row.startedAt,
                        endedAt: row.endedAt,
                        verification: verification,
                        sourceWorkoutID:
                            row.sourceWorkoutID,
                        durationSeconds:
                            row.durationSeconds,
                        distanceMeters:
                            row.distanceMeters,
                        weightKilograms:
                            row.weightKilograms,
                        reps: row.reps,
                        volumeKilograms:
                            row.volumeKilograms,
                        routeMatchPercent:
                            row.routeMatchPercent,
                        score: row.score,
                        detail: row.detail,
                        manualNote: row.manualNote,
                        isEligible: row.isEligible,
                        ineligibilityReason:
                            row.ineligibilityReason
                    )
                }

            let checkIns = backendCheckIns
                .filter {
                    $0.challengeID == backend.id
                }
                .map {
                    ChallengeMeetupCheckIn(
                        id: $0.id,
                        participantID:
                            $0.participantID,
                        checkedInAt:
                            $0.checkedInAt,
                        distanceFromMeetupMeters:
                            $0.distanceFromMeetupMeters,
                        verifiedNearMeetup:
                            $0.verifiedNearMeetup
                    )
                }

            return ATHLTHChallenge(
                id: backend.id,
                creatorID: backend.creatorID,
                title: backend.title,
                sport: sport,
                status: status,
                createdAt: backend.createdAt,
                participants: participants,
                rules: backend.rules,
                attempts: attempts,
                checkIns: checkIns,
                visibility: visibility,
                rulesLockedAt:
                    backend.rulesLockedAt
            )
        }
    }

    func joinPublicChallenge(
        _ challengeID: UUID
    ) async throws {
        guard currentUserID != nil else {
            throw SocialServiceError.notAuthenticated
        }

        _ = try await client
            .rpc(
                "join_public_social_challenge",
                params:
                    JoinPublicChallengeParams(
                        challengeID:
                            challengeID
                    )
            )
            .execute()
    }

    func withdrawChallengeInvite(
        participantID: UUID
    ) async throws {
        guard currentUserID != nil else {
            throw SocialServiceError.notAuthenticated
        }

        _ = try await client
            .rpc(
                "withdraw_social_challenge_invite",
                params:
                    WithdrawChallengeInviteParams(
                        participantID:
                            participantID
                    )
            )
            .execute()
    }

    func deleteChallenge(
        challengeID: UUID
    ) async throws {
        guard currentUserID != nil else {
            throw SocialServiceError.notAuthenticated
        }

        _ = try await client
            .rpc(
                "delete_social_challenge",
                params:
                    DeleteSocialChallengeParams(
                        challengeID:
                            challengeID
                    )
            )
            .execute()
    }

    /// Keep cancelled invitations visible to both athletes instead of deleting
    /// the challenge row (deletion would erase its status from inbox cards).
    func cancelChallenge(_ challengeID: UUID) async throws {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }
        try await client
            .from("social_challenges")
            .update(["status": ATHLTHChallengeStatus.cancelled.rawValue])
            .eq("id", value: challengeID)
            .eq("creator_id", value: currentUserID)
            .execute()
    }

    // Invitation responses are independent of workout/result synchronization.
    // Confirm the exact participant row even if the write acknowledgement is lost.
    func respondToChallengeInvitation(challengeID: UUID, participantID: UUID,
                                      desired: ChallengeParticipantState) async throws -> ChallengeParticipantState {
        guard let owner = currentUserID, desired == .accepted || desired == .declined else {
            throw SocialServiceError.notAuthenticated
        }
        func readState() async throws -> ChallengeParticipantState {
            let rows: [BackendChallengeParticipant] = try await client
                .from("social_challenge_participants").select()
                .eq("challenge_id", value: challengeID).eq("id", value: participantID)
                .eq("user_id", value: owner).limit(1).execute().value
            guard currentUserID == owner, !Task.isCancelled else { throw CancellationError() }
            guard let row = rows.first, let state = ChallengeParticipantState(rawValue: row.state) else {
                throw NSError(domain: "ATHLTH.Invitation", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: ATHLTHLocalization.choose(english: "Invitation unavailable.", norwegian: "Invitasjonen er utilgjengelig.")
                ])
            }
            return state
        }
        let current = try await readState()
        guard current == .invited else { return current }
        do {
            try await client.from("social_challenge_participants")
                .update(["state": desired.rawValue])
                .eq("challenge_id", value: challengeID).eq("id", value: participantID)
                .eq("user_id", value: owner).eq("state", value: "invited").execute()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A committed write may have lost its HTTP response.
            let confirmed = try await readState()
            if confirmed != .invited { return confirmed }
            throw error
        }
        return try await readState()
    }

    func syncChallenge(_ challenge: ATHLTHChallenge) async throws {
        guard let currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        func requireCurrentOwner() throws {
            guard self.currentUserID == currentUserID, !Task.isCancelled else { throw CancellationError() }
        }
        try requireCurrentOwner()
        if challenge.creatorID == currentUserID {
            let challengeWrite = ChallengeWrite(
                id: challenge.id,
                creatorID: challenge.creatorID,
                title: challenge.title,
                sport: challenge.sport.rawValue,
                status: challenge.status.rawValue,
                rules: challenge.rules,
                visibility: challenge.visibility.rawValue,
                startsAt: challenge.rules.startsAt,
                endsAt: challenge.rules.endsAt,
                rulesLockedAt: challenge.rulesLockedAt,
                createdAt: challenge.createdAt,
                updatedAt: Date()
            )

            try await client
                .from("social_challenges")
                .upsert(challengeWrite)
                .execute()

            try requireCurrentOwner()
            let participantWrites = challenge.participants.compactMap { participant -> ChallengeParticipantWrite? in
                guard let userID = participant.userID else { return nil }

                return ChallengeParticipantWrite(
                    id: participant.id,
                    challengeID: challenge.id,
                    userID: userID,
                    state: participant.state.rawValue,
                    invitedBy: challenge.creatorID,
                    invitedAt: participant.invitedAt,
                    respondedAt: participant.respondedAt
                )
            }

            if !participantWrites.isEmpty {
                // Participant identity fields are immutable in Supabase.
                // Upserting every local snapshot rewrites invited_at and
                // can overwrite a guest's accepted/declined state. Insert
                // only genuinely new invitations; never replay transitions.
                let remote: [BackendChallengeParticipant] = try await client
                    .from("social_challenge_participants")
                    .select()
                    .eq("challenge_id", value: challenge.id)
                    .limit(200)
                    .execute()
                    .value

                try requireCurrentOwner()
                let remoteIDs = Set(remote.map(\.id))
                let remoteUserIDs = Set(remote.map(\.userID))
                let newInvitations = participantWrites.filter { candidate in
                    !remoteIDs.contains(candidate.id) &&
                    !remoteUserIDs.contains(candidate.userID) &&
                    (
                        (candidate.userID == currentUserID &&
                         candidate.state == "creator") ||
                        (candidate.userID != currentUserID &&
                         candidate.state == "invited")
                    )
                }

                if !newInvitations.isEmpty {
                    do {
                        try await client
                            .from("social_challenge_participants")
                            .insert(newInvitations)
                            .execute()
                    } catch {
                        // Two challenge sync tasks may read the same empty
                        // snapshot, then race to insert the same participant.
                        // Treat that as success ONLY when every invite is
                        // demonstrably present for this challenge/user. Do
                        // not upsert here: accepting/declining is owned by
                        // the invited athlete, and must not be reset.
                        try requireCurrentOwner()
                        let description = error.localizedDescription
                        let duplicate = description.contains(
                            "social_challenge_participants_pkey"
                        ) || description.contains(
                            "social_challenge_participants_challenge_id_user_id_key"
                        )
                        guard duplicate else { throw error }
                        let afterConflict: [BackendChallengeParticipant] =
                            try await client
                                .from("social_challenge_participants")
                                .select()
                                .eq("challenge_id", value: challenge.id)
                                .limit(200)
                                .execute()
                                .value
                        guard newInvitations.allSatisfy({ invite in
                            afterConflict.contains { existing in
                                existing.challengeID == challenge.id &&
                                existing.userID == invite.userID
                            }
                        }) else { throw error }
                    }
                }

                // Only the creator can withdraw an invitation that the
                // guest has not answered. Never reset an accepted guest.
                for remoteParticipant in remote where
                    remoteParticipant.userID != currentUserID &&
                    remoteParticipant.state == "invited"
                {
                    guard participantWrites.contains(where: {
                        $0.id == remoteParticipant.id &&
                        $0.state == "withdrawn"
                    }) else { continue }

                    try requireCurrentOwner()
                    try await client
                        .from("social_challenge_participants")
                        .update(["state": "withdrawn"])
                        .eq("id", value: remoteParticipant.id)
                        .eq("state", value: "invited")
                        .execute()
                }
            }
        } else if let mine = challenge.participants.first(
            where: { $0.userID == currentUserID }
        ) {
            if mine.state == .accepted || mine.state == .declined {
                let confirmed = try await respondToChallengeInvitation(
                    challengeID: challenge.id, participantID: mine.id, desired: mine.state)
                guard confirmed == mine.state else {
                    throw NSError(domain: "ATHLTH.Invitation", code: 2, userInfo: [
                        NSLocalizedDescriptionKey: ATHLTHLocalization.choose(english: "Invitation status changed. Refresh the competition.", norwegian: "Invitasjonsstatus er endret. Oppdater konkurransen.")
                    ])
                }
            }
        }

        try requireCurrentOwner()
        let remoteAttempts: [BackendChallengeAttempt] = try await client
            .from("social_challenge_attempts")
            .select()
            .eq("challenge_id", value: challenge.id)
            .execute()
            .value

        try requireCurrentOwner()
        let remoteAttemptIDs = Set(remoteAttempts.map(\.id))
        // Keep historical/early evidence out of the upload queue as well as
        // the leaderboard. The backend independently enforces the same gate.
        let missingAttempts = challenge.attempts
            .filter {
                $0.userID == currentUserID &&
                !remoteAttemptIDs.contains($0.id) &&
                challenge.showsAttempt($0)
            }
            .map {
                ChallengeAttemptWrite(
                    id: $0.id,
                    challengeID: $0.challengeID,
                    participantID: $0.participantID,
                    userID: currentUserID,
                    participantName: $0.participantName,
                    verification: $0.verification.rawValue,
                    sourceWorkoutID: $0.sourceWorkoutID,
                    submittedAt: $0.submittedAt,
                    startedAt: $0.startedAt,
                    endedAt: $0.endedAt,
                    durationSeconds: $0.durationSeconds,
                    distanceMeters: $0.distanceMeters,
                    weightKilograms: $0.weightKilograms,
                    reps: $0.reps,
                    volumeKilograms: $0.volumeKilograms,
                    routeMatchPercent: $0.routeMatchPercent,
                    score: $0.score,
                    detail: $0.detail,
                    manualNote: $0.manualNote,
                    isEligible: $0.isEligible,
                    ineligibilityReason: $0.ineligibilityReason
                )
            }

        if !missingAttempts.isEmpty {
            try await client
                .from("social_challenge_attempts")
                .insert(missingAttempts)
                .execute()
        }

        try requireCurrentOwner()
        if let myParticipant = challenge.participants.first(where: { $0.userID == currentUserID }),
           let checkIn = challenge.checkIns.first(where: { $0.participantID == myParticipant.id }) {
            try await client
                .from("social_challenge_checkins")
                .upsert(
                    ChallengeCheckInWrite(
                        id: checkIn.id,
                        challengeID: challenge.id,
                        participantID: checkIn.participantID,
                        userID: currentUserID,
                        checkedInAt: checkIn.checkedInAt,
                        distanceFromMeetupMeters: checkIn.distanceFromMeetupMeters,
                        verifiedNearMeetup: checkIn.verifiedNearMeetup
                    )
                )
                .execute()
        }
    }

    func uploadChallengeCover(
        challengeID: UUID,
        jpegData: Data
    ) async throws -> String {
        guard let userID = currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        guard !jpegData.isEmpty,
              jpegData.count <= 10_485_760
        else {
            throw SocialServiceError.invalidWorkoutMedia(
                "Challenge images must be smaller than 10 MB."
            )
        }

        let published =
            try await ATHLTHPublicImagePublisher
                .publish(
                    jpegData: jpegData,
                    purpose:
                        .challengeCover,
                    entityID:
                        challengeID,
                    client: client
                )

        return published.url.absoluteString
    }

    func removeChallengeCover(
        challengeID: UUID
    ) async throws {
        guard let userID = currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        let storagePath =
            "\(userID.uuidString.lowercased())/" +
            "challenge-covers/" +
            "\(challengeID.uuidString.lowercased()).jpg"

        try await client.storage
            .from("workout-media")
            .remove(paths: [storagePath])
    }

    func loadWorkoutMedia(
        for userID: UUID,
        limit: Int = 60
    ) async throws -> [WorkoutMediaRecord] {
        try await client
            .from("workout_media")
            .select()
            .eq("user_id", value: userID)
            .order("created_at", ascending: false)
            .limit(max(1, min(limit, 120)))
            .execute()
            .value
    }

    func uploadWorkoutMedia(
        workoutID: UUID,
        jpegData: Data,
        caption: String?
    ) async throws -> WorkoutMediaRecord {
        guard let userID = currentUserID else {
            throw SocialServiceError.notAuthenticated
        }

        guard !jpegData.isEmpty,
              jpegData.count <= 10_485_760
        else {
            throw SocialServiceError.invalidWorkoutMedia(
                ATHLTHLocalization.choose(english: "Workout photos must be smaller than 10 MB.", norwegian: "Bilder fra økten må være mindre enn 10 MB.")
            )
        }

        let mediaID = UUID()
        let createdAt = Date()
        let published =
            try await ATHLTHPublicImagePublisher
                .publish(
                    jpegData: jpegData,
                    purpose:
                        .workoutMedia,
                    entityID:
                        mediaID,
                    parentID:
                        workoutID,
                    client: client
                )
        let storagePath =
            published.storagePath

        let cleanCaption =
            caption?
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

        let record = WorkoutMediaRecord(
            id: mediaID,
            userID: userID,
            workoutID: workoutID,
            imageURL: published.url.absoluteString,
            storagePath: storagePath,
            caption:
                cleanCaption?.isEmpty == false
                    ? cleanCaption
                    : nil,
            createdAt: createdAt
        )

        do {
            try await client
                .from("workout_media")
                .insert(
                    WorkoutMediaInsert(
                        id: record.id,
                        userID: record.userID,
                        workoutID: record.workoutID,
                        imageURL: record.imageURL,
                        storagePath: record.storagePath,
                        caption: record.caption,
                        createdAt: record.createdAt
                    )
                )
                .execute()
        } catch {
            try? await client.storage
                .from("workout-media")
                .remove(paths: [storagePath])
            throw error
        }

        return record
    }

    func deleteWorkoutMedia(
        _ media: WorkoutMediaRecord
    ) async throws {
        guard currentUserID == media.userID else {
            throw SocialServiceError.notAuthenticated
        }

        try await client
            .from("workout_media")
            .delete()
            .eq("id", value: media.id)
            .execute()

        try? await client.storage
            .from("workout-media")
            .remove(paths: [media.storagePath])
    }

}

enum SocialServiceError: LocalizedError {
    case notAuthenticated
    case invalidFriendRequestState
    case profileUnavailable
    case invalidWorkoutMedia(String)

    var errorDescription: String? {
        switch self {
        case .notAuthenticated:
            return ATHLTHLocalization.choose(english: "Sign in to use ATHLTH social features.", norwegian: "Logg inn for å bruke de sosiale funksjonene i ATHLTH.")
        case .profileUnavailable:
            return ATHLTHLocalization.choose(english: "Profile unavailable.", norwegian: "Profilen er utilgjengelig.")
        case .invalidFriendRequestState:
            return ATHLTHLocalization.choose(english: "That friend request action is not available.", norwegian: "Du kan ikke gjøre dette med venneforespørselen.")
        case .invalidWorkoutMedia(let message):
            return message
        }
    }
}

private struct FriendRequestInsert: Encodable {
    let senderID: UUID
    let recipientID: UUID
    let message: String?

    enum CodingKeys: String, CodingKey {
        case senderID = "sender_id"
        case recipientID = "recipient_id"
        case message
    }
}

private struct SocialPrivacyUpdate: Encodable {
    let profileVisibility: String
    let discoverable: Bool
    let allowFriendRequests: Bool
    let allowDirectMessages: String
    let trainingFocusVisibility: String
    let trainingPresenceVisibility: String
    let performanceStatsVisibility: String
    let trophyCabinetVisibility: String
    let recentActivityVisibility: String
    let goalsVisibility: String
    let gearVisibility: String
    let runningPRsVisibility: String
    let strengthPRsVisibility: String
    let shareTrainingPresence: Bool
    let showOnlineStatus: Bool
    let shareLiveWorkoutLocation: Bool
    let shareLiveWorkoutHeartRate: Bool
    let liveLocationVisibility: String
    let sharePerformanceStats: Bool
    let shareTrophyCabinet: Bool
    let shareGoals: Bool
    let shareGear: Bool
    let shareRecentActivity: Bool
    let shareRunningPRs: Bool
    let shareStrengthPRs: Bool
    let shareWorkoutTotals: Bool
    let allowChallengeInvites: String

    enum CodingKeys: String, CodingKey {
        case profileVisibility = "profile_visibility"
        case discoverable
        case allowFriendRequests = "allow_friend_requests"
        case allowDirectMessages = "allow_direct_messages"
        case trainingFocusVisibility = "training_focus_visibility"
        case trainingPresenceVisibility = "training_presence_visibility"
        case performanceStatsVisibility = "performance_stats_visibility"
        case trophyCabinetVisibility = "trophy_cabinet_visibility"
        case recentActivityVisibility = "recent_activity_visibility"
        case goalsVisibility = "goals_visibility"
        case gearVisibility = "gear_visibility"
        case runningPRsVisibility = "running_prs_visibility"
        case strengthPRsVisibility = "strength_prs_visibility"
        case shareTrainingPresence = "share_training_presence"
        case showOnlineStatus = "show_online_status"
        case shareLiveWorkoutLocation = "share_live_workout_location"
        case shareLiveWorkoutHeartRate = "share_live_workout_heart_rate"
        case liveLocationVisibility = "live_location_visibility"
        case sharePerformanceStats = "share_performance_stats"
        case shareTrophyCabinet = "share_trophy_cabinet"
        case shareGoals = "share_goals"
        case shareGear = "share_gear"
        case shareRecentActivity = "share_recent_activity"
        case shareRunningPRs = "share_running_prs"
        case shareStrengthPRs = "share_strength_prs"
        case shareWorkoutTotals = "share_workout_totals"
        case allowChallengeInvites = "allow_challenge_invites"
    }
}

private struct BlockInsert: Encodable {
    let blockerID: UUID
    let blockedID: UUID

    enum CodingKeys: String, CodingKey {
        case blockerID = "blocker_id"
        case blockedID = "blocked_id"
    }
}

private struct ReportInsert: Encodable {
    let reporterID: UUID
    let reportedID: UUID
    let reason: String
    let details: String?

    enum CodingKeys: String, CodingKey {
        case reporterID = "reporter_id"
        case reportedID = "reported_id"
        case reason
        case details
    }
}

private struct TrophyShowcaseWrite: Encodable {
    let userID: UUID
    let items: [SocialTrophyShowcaseItem]
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case items
        case updatedAt = "updated_at"
    }
}

private struct PresenceWrite: Encodable {
    let userID: UUID
    let state: String
    let workoutTitle: String?
    let startedAt: Date?
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case state
        case workoutTitle = "workout_title"
        case startedAt = "started_at"
        case updatedAt = "updated_at"
    }
}

private struct ReactionWrite: Encodable {
    let activityID: UUID
    let userID: UUID
    let reaction: String

    enum CodingKeys: String, CodingKey {
        case activityID = "activity_id"
        case userID = "user_id"
        case reaction
    }
}

private struct SocialCommentInsert: Encodable {
    let activityID: UUID
    let userID: UUID
    let body: String

    enum CodingKeys: String, CodingKey {
        case activityID = "activity_id"
        case userID = "user_id"
        case body
    }
}

private struct SocialUserMuteWrite: Encodable {
    let muterID: UUID
    let mutedID: UUID

    enum CodingKeys: String, CodingKey {
        case muterID = "muter_id"
        case mutedID = "muted_id"
    }
}

private struct ActivityInsert: Encodable {
    let actorID: UUID
    let kind: String
    let title: String
    let subtitle: String?
    let metadata: [String: String]
    let visibility: String
    let eventKey: String

    enum CodingKeys: String, CodingKey {
        case actorID = "actor_id"
        case kind
        case title
        case subtitle
        case metadata
        case visibility
        case eventKey = "event_key"
    }
}

private struct ChallengeWrite: Encodable {
    let id: UUID
    let creatorID: UUID
    let title: String
    let sport: String
    let status: String
    let rules: ATHLTHChallengeRules
    let visibility: String
    let startsAt: Date
    let endsAt: Date?
    let rulesLockedAt: Date?
    let createdAt: Date
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case creatorID = "creator_id"
        case title
        case sport
        case status
        case rules
        case visibility
        case startsAt = "starts_at"
        case endsAt = "ends_at"
        case rulesLockedAt = "rules_locked_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

private struct JoinPublicChallengeParams: Encodable {
    let challengeID: UUID

    enum CodingKeys: String, CodingKey {
        case challengeID = "p_challenge_id"
    }
}

private struct DeleteSocialChallengeParams: Encodable {
    let challengeID: UUID

    enum CodingKeys: String, CodingKey {
        case challengeID = "p_challenge_id"
    }
}

private struct WithdrawChallengeInviteParams: Encodable {
    let participantID: UUID

    enum CodingKeys: String, CodingKey {
        case participantID = "p_participant_id"
    }
}

private struct ChallengeParticipantWrite: Encodable {
    let id: UUID
    let challengeID: UUID
    let userID: UUID
    let state: String
    let invitedBy: UUID
    let invitedAt: Date
    let respondedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case challengeID = "challenge_id"
        case userID = "user_id"
        case state
        case invitedBy = "invited_by"
        case invitedAt = "invited_at"
        case respondedAt = "responded_at"
    }
}

private struct ChallengeAttemptWrite: Encodable {
    let id: UUID
    let challengeID: UUID
    let participantID: UUID
    let userID: UUID
    let participantName: String
    let verification: String
    let sourceWorkoutID: UUID?
    let submittedAt: Date
    let startedAt: Date?
    let endedAt: Date?
    let durationSeconds: Double?
    let distanceMeters: Double?
    let weightKilograms: Double?
    let reps: Int?
    let volumeKilograms: Double?
    let routeMatchPercent: Double?
    let score: Double
    let detail: String
    let manualNote: String?
    let isEligible: Bool
    let ineligibilityReason: String?

    enum CodingKeys: String, CodingKey {
        case id
        case challengeID = "challenge_id"
        case participantID = "participant_id"
        case userID = "user_id"
        case participantName = "participant_name"
        case verification
        case sourceWorkoutID = "source_workout_id"
        case submittedAt = "submitted_at"
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case durationSeconds = "duration_seconds"
        case distanceMeters = "distance_meters"
        case weightKilograms = "weight_kilograms"
        case reps
        case volumeKilograms = "volume_kilograms"
        case routeMatchPercent = "route_match_percent"
        case score
        case detail
        case manualNote = "manual_note"
        case isEligible = "is_eligible"
        case ineligibilityReason = "ineligibility_reason"
    }
}

private struct ChallengeCheckInWrite: Encodable {
    let id: UUID
    let challengeID: UUID
    let participantID: UUID
    let userID: UUID
    let checkedInAt: Date
    let distanceFromMeetupMeters: Double?
    let verifiedNearMeetup: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case challengeID = "challenge_id"
        case participantID = "participant_id"
        case userID = "user_id"
        case checkedInAt = "checked_in_at"
        case distanceFromMeetupMeters = "distance_from_meetup_meters"
        case verifiedNearMeetup = "verified_near_meetup"
    }
}
