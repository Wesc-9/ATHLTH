import Foundation

enum SocialFriendRequestState: String, Codable, Hashable {
    case pending
    case accepted
    case declined
    case cancelled
}

struct SocialProfileCard: Identifiable, Codable, Hashable {
    var id: UUID { userID }

    let userID: UUID
    let username: String?
    let displayName: String?
    let bio: String?
    let avatarURL: String?
    var headerArtworkName: String? = nil
    var headerImageURL: String? = nil
    var headerDimStrength: Double? = nil
    let profileVisibility: String?
    let createdAt: Date?
    let updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case username
        case displayName = "display_name"
        case bio
        case avatarURL = "avatar_url"
        case headerArtworkName = "header_artwork_name"
        case headerImageURL = "header_image_url"
        case headerDimStrength = "header_dim_strength"
        case profileVisibility = "profile_visibility"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    var resolvedName: String {
        let clean = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !clean.isEmpty { return clean }
        if let username, !username.isEmpty { return "@\(username)" }
        return ATHLTHLocalization.string( "ATHLTH Athlete")
    }

    var usernameLabel: String {
        guard let username, !username.isEmpty else { return "" }
        return "@\(username)"
    }

    var isPrivateProfile: Bool {
        profileVisibility == "private"
    }

    var isPublicProfile: Bool {
        profileVisibility == "public"
    }

    var requiresFollowRequest: Bool { !isPublicProfile }
}

/// The profile audience is an upper bound; per-section server policies may
/// further restrict what a visitor can see. Unknown values fail closed.
enum ATHLTHVisitedProfilePolicy {
    static func canViewDetails(visibility: String?, isOwner: Bool, isMutual: Bool, isBlocked: Bool) -> Bool {
        guard !isBlocked else { return false }
        if isOwner { return true }
        return visibility == "public" || (visibility == "friends" && isMutual)
    }
}

struct ATHLTHVisitedProfileScope: Hashable {
    let viewer: UUID?
    let target: UUID
    let isFollowing: Bool
    let isMutual: Bool
    let isBlocked: Bool
}

struct SocialFollowOverview: Hashable {
    let followerCount: Int
    let followingCount: Int
    let followers: [SocialProfileCard]
    let following: [SocialProfileCard]

    static let empty = SocialFollowOverview(
        followerCount: 0,
        followingCount: 0,
        followers: [],
        following: []
    )
}

struct SocialProfileDetailRecord: Codable, Hashable {
    let userID: UUID
    let bio: String?
    let updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case bio
        case updatedAt = "updated_at"
    }
}

struct SocialFriendRequestRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let senderID: UUID
    let recipientID: UUID
    var status: SocialFriendRequestState
    let message: String?
    let createdAt: Date
    let respondedAt: Date?
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case senderID = "sender_id"
        case recipientID = "recipient_id"
        case status
        case message
        case createdAt = "created_at"
        case respondedAt = "responded_at"
        case updatedAt = "updated_at"
    }
}

struct SocialFriendRequestDisplay: Identifiable, Hashable {
    var id: UUID { request.id }

    let request: SocialFriendRequestRecord
    let profile: SocialProfileCard
    let isIncoming: Bool
}

struct SocialPrivacySettings: Codable, Equatable, Hashable {
    let userID: UUID
    var profileVisibility: String
    var discoverable: Bool
    var allowFriendRequests: Bool
    var allowDirectMessages: String
    var trainingFocusVisibility: String
    var trainingPresenceVisibility: String
    var performanceStatsVisibility: String
    var trophyCabinetVisibility: String
    var recentActivityVisibility: String
    var goalsVisibility: String
    var gearVisibility: String
    var runningPRsVisibility: String
    var strengthPRsVisibility: String
    var shareTrainingPresence: Bool
    var showOnlineStatus: Bool
    var shareLiveWorkoutLocation: Bool
    var shareLiveWorkoutHeartRate: Bool
    var liveLocationVisibility: String
    var sharePerformanceStats: Bool
    var shareTrophyCabinet: Bool
    var shareGoals: Bool
    var shareGear: Bool
    var shareRecentActivity: Bool
    var shareRunningPRs: Bool
    var shareStrengthPRs: Bool
    var shareWorkoutTotals: Bool
    var allowChallengeInvites: String
    let createdAt: Date?
    var updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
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
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    static func fallback(userID: UUID) -> SocialPrivacySettings {
        SocialPrivacySettings(
            userID: userID,
            profileVisibility: "public",
            discoverable: true,
            allowFriendRequests: true,
            allowDirectMessages: "requests",
            trainingFocusVisibility: "private",
            trainingPresenceVisibility: "private",
            performanceStatsVisibility: "private",
            trophyCabinetVisibility: "private",
            recentActivityVisibility: "private",
            goalsVisibility: "private",
            gearVisibility: "friends",
            runningPRsVisibility: "private",
            strengthPRsVisibility: "private",
            shareTrainingPresence: false,
            showOnlineStatus: false,
            shareLiveWorkoutLocation: false,
            shareLiveWorkoutHeartRate: false,
            liveLocationVisibility: "followers",
            sharePerformanceStats: false,
            shareTrophyCabinet: false,
            shareGoals: false,
            shareGear: true,
            shareRecentActivity: false,
            shareRunningPRs: false,
            shareStrengthPRs: false,
            shareWorkoutTotals: false,
            allowChallengeInvites: "friends",
            createdAt: nil,
            updatedAt: nil
        )
    }
}

struct SocialTrainingFocusRecord: Codable, Equatable, Hashable {
    let userID: UUID
    let focus: TrainingFocus
    var focuses: [String]? = nil
    var updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case focus
        case focuses
        case updatedAt = "updated_at"
    }
}

struct SocialPerformanceStats: Codable, Equatable, Hashable {
    let userID: UUID
    var fastest1KSeconds: Double?
    var fastest1KDate: Date?
    var fastest5KSeconds: Double?
    var fastest5KDate: Date?
    var fastestMarathonSeconds: Double?
    var fastestMarathonDate: Date?
    var longestWorkoutSeconds: Double?
    var longestWorkoutDate: Date?
    var longestWorkoutActivity: String?
    var longestDistanceMeters: Double?
    var longestDistanceDate: Date?
    var longestDistanceActivity: String?
    var longestRunMeters: Double?
    var longestRunDate: Date?
    var totalWorkoutCount: Int?
    var totalTrainingSeconds: Double?
    var totalRunningDistanceMeters: Double?
    var updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case fastest1KSeconds = "fastest_1k_seconds"
        case fastest1KDate = "fastest_1k_date"
        case fastest5KSeconds = "fastest_5k_seconds"
        case fastest5KDate = "fastest_5k_date"
        case fastestMarathonSeconds = "fastest_marathon_seconds"
        case fastestMarathonDate = "fastest_marathon_date"
        case longestWorkoutSeconds = "longest_workout_seconds"
        case longestWorkoutDate = "longest_workout_date"
        case longestWorkoutActivity = "longest_workout_activity"
        case longestDistanceMeters = "longest_distance_meters"
        case longestDistanceDate = "longest_distance_date"
        case longestDistanceActivity = "longest_distance_activity"
        case longestRunMeters = "longest_run_meters"
        case longestRunDate = "longest_run_date"
        case totalWorkoutCount = "total_workout_count"
        case totalTrainingSeconds = "total_training_seconds"
        case totalRunningDistanceMeters = "total_running_distance_meters"
        case updatedAt = "updated_at"
    }

    mutating func restrictToConsent(_ settings: SocialPrivacySettings) {
        if !settings.shareRunningPRs {
            fastest1KSeconds = nil; fastest1KDate = nil
            fastest5KSeconds = nil; fastest5KDate = nil
            fastestMarathonSeconds = nil; fastestMarathonDate = nil
            longestRunMeters = nil; longestRunDate = nil
        }
        if !settings.sharePerformanceStats {
            longestWorkoutSeconds = nil; longestWorkoutDate = nil; longestWorkoutActivity = nil
            longestDistanceMeters = nil; longestDistanceDate = nil; longestDistanceActivity = nil
        }
        if !settings.shareWorkoutTotals {
            // The owner-write table requires non-null totals. The read RPC
            // still emits nil, not misleading zeros, for non-consenting viewers.
            totalWorkoutCount = 0; totalTrainingSeconds = 0; totalRunningDistanceMeters = 0
        }
    }

    init(userID: UUID, stats: ProfilePerformanceStats) {
        self.userID = userID
        fastest1KSeconds = stats.fastestOneKilometer?.duration
        fastest1KDate = stats.fastestOneKilometer?.date
        fastest5KSeconds = stats.fastestFiveKilometers?.duration
        fastest5KDate = stats.fastestFiveKilometers?.date
        fastestMarathonSeconds = stats.fastestMarathon?.duration
        fastestMarathonDate = stats.fastestMarathon?.date
        longestWorkoutSeconds = stats.longestWorkoutDuration
        longestWorkoutDate = stats.longestWorkoutDate
        longestWorkoutActivity = stats.longestWorkoutActivity?.rawValue
        longestDistanceMeters = stats.longestWorkoutDistanceMeters
        longestDistanceDate = stats.longestWorkoutDistanceDate
        longestDistanceActivity = stats.longestWorkoutDistanceActivity?.rawValue
        longestRunMeters = stats.longestRunMeters
        longestRunDate = stats.longestRunDate
        totalWorkoutCount = stats.totalWorkoutCount
        totalTrainingSeconds = stats.totalTrainingDuration
        totalRunningDistanceMeters = stats.totalRunningDistanceMeters
        updatedAt = Date()
    }
}

struct SocialTrophyShowcaseItem: Codable, Hashable, Identifiable {
    var id: String { trophyID }

    let trophyID: String
    let title: String
    let stageLabel: String
    let rarity: String
    let category: String
    let systemImage: String
    let unlockedAt: Date?

    enum CodingKeys: String, CodingKey {
        case trophyID = "trophy_id"
        case title
        case stageLabel = "stage_label"
        case rarity
        case category
        case systemImage = "system_image"
        case unlockedAt = "unlocked_at"
    }
}

struct SocialTrophyShowcaseRecord: Codable, Hashable {
    let userID: UUID
    let items: [SocialTrophyShowcaseItem]
    let updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case items
        case updatedAt = "updated_at"
    }
}

struct SocialPresenceRecord: Codable, Hashable {
    let userID: UUID
    let state: String
    let workoutTitle: String?
    let startedAt: Date?
    let updatedAt: Date?

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case state
        case workoutTitle = "workout_title"
        case startedAt = "started_at"
        case updatedAt = "updated_at"
    }
}

enum SocialActivityReaction: String, CaseIterable, Identifiable, Codable, Hashable {
    case fire
    case strong
    case clap
    case heart

    var id: String { rawValue }

    var emoji: String {
        switch self {
        case .fire: return "🔥"
        case .strong: return "💪"
        case .clap: return "👏"
        case .heart: return "❤️"
        }
    }
}

struct SocialActivityRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let actorID: UUID
    let kind: String
    let title: String
    let subtitle: String?
    let metadata: [String: String]?
    let visibility: String
    let eventKey: String?
    let workoutSessionID: UUID?
    let createdAt: Date

    var isPrivateGoalContent: Bool {
        kind == "goal" || (kind == "trophy" && (
            metadata?["trophy_id"]?.lowercased().hasPrefix("goal.") == true ||
            eventKey?.lowercased().hasPrefix("trophy-goal.") == true
        ))
    }

    enum CodingKeys: String, CodingKey {
        case id
        case actorID = "actor_id"
        case kind
        case title
        case subtitle
        case metadata
        case visibility
        case eventKey = "event_key"
        case workoutSessionID = "workout_session_id"
        case createdAt = "created_at"
    }
}

struct SocialActivityReactionRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let activityID: UUID
    let userID: UUID
    let reaction: SocialActivityReaction
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case activityID = "activity_id"
        case userID = "user_id"
        case reaction
        case createdAt = "created_at"
    }
}

struct SocialActivityCommentRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let activityID: UUID
    let userID: UUID
    let body: String
    let createdAt: Date
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case activityID = "activity_id"
        case userID = "user_id"
        case body
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

struct SocialUserMuteRecord: Codable, Hashable {
    let muterID: UUID
    let mutedID: UUID
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case muterID = "muter_id"
        case mutedID = "muted_id"
        case createdAt = "created_at"
    }
}

struct SocialFeedItem: Identifiable, Hashable {
    var id: UUID { activity.id }

    let activity: SocialActivityRecord
    let actor: SocialProfileCard
    let reactions: [SocialActivityReactionRecord]
    let comments: [SocialActivityCommentRecord]
    let trainingPartners: [SocialWorkoutParticipantRecord]

    init(
        activity: SocialActivityRecord,
        actor: SocialProfileCard,
        reactions: [SocialActivityReactionRecord],
        comments: [SocialActivityCommentRecord] = [],
        trainingPartners: [SocialWorkoutParticipantRecord] = []
    ) {
        self.activity = activity
        self.actor = actor
        self.reactions = reactions
        self.comments = comments
        self.trainingPartners = trainingPartners
    }

    /// Identical reaction behavior for every social post category.
    /// Keep a local pending state while the same user+activity unique row
    /// is persisted via Supabase, then reconcile from the refreshed feed.
    func replacingReaction(
        from userID: UUID,
        with reaction: SocialActivityReaction?
    ) -> Self {
        var updated = reactions.filter { $0.userID != userID }
        if let reaction {
            updated.append(
                SocialActivityReactionRecord(
                    id: UUID(),
                    activityID: id,
                    userID: userID,
                    reaction: reaction,
                    createdAt: Date()
                )
            )
        }
        return Self(
            activity: activity,
            actor: actor,
            reactions: updated,
            comments: comments,
            trainingPartners: trainingPartners
        )
    }
}

struct SocialInboxEvent: Identifiable, Codable, Hashable {
    let id: UUID
    let recipientID: UUID
    let actorID: UUID?
    let kind: String
    let title: String
    let message: String
    let entityType: String?
    let entityID: UUID?
    let groupID: UUID?
    let createdAt: Date
    let readAt: Date?
    let pushNotifiedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case recipientID = "recipient_id"
        case actorID = "actor_id"
        case kind
        case title
        case message
        case entityType = "entity_type"
        case entityID = "entity_id"
        case groupID = "group_id"
        case createdAt = "created_at"
        case readAt = "read_at"
        case pushNotifiedAt = "push_notified_at"
    }

    var localizedTitle: String {
        guard ATHLTHLocalization.isNorwegian else {
            return title
        }

        switch kind.lowercased() {
        case ATHLTHPlusGrantNotificationCopy.eventKind:
            return ATHLTHPlusGrantNotificationCopy.title(norwegian: true)

        case "friend_request",
             "follow_request":
            return "Ny følgeforespørsel"

        case "friend_accepted",
             "follow_accepted":
            return "Følgeforespørsel godkjent"

        case "challenge_invite":
            return "Ny challenge"

        case "challenge_result":
            return "Nytt challenge-resultat"

        case "challenge_accepted":
            return "Challenge godtatt"

        case "challenge_declined":
            return "Challenge avslått"

        case "challenge_withdrawn":
            return "Challenge trukket tilbake"

        case "reaction":
            return "Ny reaksjon"

        case "workout_invite":
            return "Tren sammen"

        case "workout_invite_accepted":
            return title == "Workout starting"
                ? "Økten starter"
                : "Treningspartner ble med"

        case "train_together_request":
            return "Ny Train Together-forespørsel"

        case "train_together_request_accepted":
            return "Du skal være med"

        case "train_together_request_declined":
            return "Train Together-forespørsel avslått"

        case "train_together_cancelled":
            return "Train Together-økt avlyst"

        case "train_together_chat":
            return title == "Shared workout updated" ? "Fellesøkt oppdatert" : "Ny øktmelding"

        case "train_together_recap":
            return "Felles oppsummering er klar"

        case "message_request":
            let prefix = "Message request from "
            if title.hasPrefix(prefix) {
                return "Meldingsforespørsel fra " +
                    String(title.dropFirst(prefix.count))
            }
            return "Meldingsforespørsel"

        case "message_request_accepted":
            return "Meldingsforespørsel godtatt"

        case "mention":
            return "Du ble nevnt"

        case "group_update":
            let suffix = " update"
            if title.hasSuffix(suffix) {
                return "Oppdatering · " +
                    String(title.dropLast(suffix.count))
            }
            return title

        case "group_event":
            let newPrefix = "New event in "
            if title.hasPrefix(newPrefix) {
                return "Nytt event i " +
                    String(title.dropFirst(newPrefix.count))
            }

            switch title {
            case "Event cancelled":
                return entityType?
                    .lowercased() ==
                    "community_event"
                    ? "Arrangement avlyst"
                    : "Event avlyst"
            case "Event updated":
                return "Event oppdatert"
            case "You have a spot":
                return "Du har fått plass"
            default:
                return title
            }

        case "group_challenge":
            let newPrefix = "New challenge in "
            if title.hasPrefix(newPrefix) {
                return "Ny challenge i " +
                    String(title.dropFirst(newPrefix.count))
            }

            switch title {
            case "Challenge cancelled":
                return "Challenge avlyst"
            case "Challenge updated":
                return "Challenge oppdatert"
            default:
                return title
            }

        case "group_invite":
            return "Gruppeinvitasjon"

        case "group_join_request":
            return "Ny forespørsel om medlemskap"

        case "group_join_approved":
            let prefix = "You joined "
            if title.hasPrefix(prefix) {
                return "Du ble med i " +
                    String(title.dropFirst(prefix.count))
            }
            return title

        default:
            return title
        }
    }

    var localizedMessage: String {
        guard ATHLTHLocalization.isNorwegian else {
            return message
        }

        switch kind.lowercased() {
        case ATHLTHPlusGrantNotificationCopy.eventKind:
            return ATHLTHPlusGrantNotificationCopy.message(message, norwegian: true)

        case "friend_request",
             "follow_request":
            return replacingSuffix(
                in: message,
                english:
                    " wants to follow you on ATHLTH.",
                norwegian:
                    " vil følge deg på ATHLTH."
            )

        case "friend_accepted",
             "follow_accepted":
            return replacingSuffix(
                in: message,
                english:
                    " accepted your follow request.",
                norwegian:
                    " godkjente følgeforespørselen din."
            )

        case "challenge_invite":
            return message.replacingOccurrences(
                of: " challenged you: ",
                with: " utfordret deg: "
            )

        case "challenge_result":
            return localizedChallengeResultMessage

        case "challenge_accepted":
            return message.replacingOccurrences(
                of: " accepted ",
                with: " godtok "
            )

        case "challenge_declined":
            return message.replacingOccurrences(
                of: " declined ",
                with: " avslo "
            )

        case "challenge_withdrawn":
            return message.replacingOccurrences(
                of: " withdrew ",
                with: " trakk tilbake "
            )

        case "reaction":
            return replacingSuffix(
                in: message,
                english:
                    " reacted to your ATHLTH activity.",
                norwegian:
                    " reagerte på ATHLTH-aktiviteten din."
            )

        case "workout_invite":
            return message.replacingOccurrences(
                of:
                    " invited you to train together: ",
                with:
                    " inviterte deg til å trene sammen: "
            )

        case "workout_invite_accepted":
            if title == "Workout starting" {
                return "Tren sammen-økten din starter nå."
            }

            return message.replacingOccurrences(
                of: " accepted your invite for ",
                with:
                    " godtok invitasjonen din til "
            )

        case "train_together_request":
            return message
                .replacingOccurrences(
                    of: " wants to join ",
                    with: " ønsker å bli med på "
                )

        case "train_together_request_accepted":
            return message
                .replacingOccurrences(
                    of: " accepted your request for ",
                    with: " godkjente forespørselen din til "
                )

        case "train_together_request_declined":
            return message
                .replacingOccurrences(
                    of: " declined your request for ",
                    with: " avslo forespørselen din til "
                )

        case "train_together_cancelled":
            return message
                .replacingOccurrences(
                    of: " cancelled ",
                    with: " avlyste "
                )

        case "train_together_chat":
            if title == "Shared workout updated" { return "Se siste versjon av fellesøkten." }
            if title == "New shared workout message" { return "Ny melding i fellesøkten." }
            return message.replacingOccurrences(
                of: "New message in ",
                with: "Ny melding i "
            )

        case "train_together_recap":
            return message.replacingOccurrences(
                of: "The recap for ",
                with: "Oppsummeringen for "
            ).replacingOccurrences(
                of: " is ready.",
                with: " er klar."
            )

        case "message",
             "message_request":
            return message == "Shared something with you"
                ? "Delte noe med deg"
                : message

        case "message_request_accepted":
            return replacingSuffix(
                in: message,
                english:
                    " accepted your message request.",
                norwegian:
                    " godtok meldingsforespørselen din."
            )

        case "mention":
            return message
                .replacingOccurrences(
                    of:
                        " mentioned you in a message.",
                    with:
                        " nevnte deg i en melding."
                )
                .replacingOccurrences(
                    of: " mentioned you in ",
                    with: " nevnte deg i "
                )

        case "group_message",
             "group_update":
            // Group message/announcement bodies are user-authored.
            return message

        case "group_event":
            if entityType?
                .lowercased() ==
                "community_event",
               title ==
                "Event cancelled" {
                return replacingSuffix(
                    in: message,
                    english:
                        " has been cancelled.",
                    norwegian:
                        " er avlyst."
                )
            }

            let important =
                replacingSuffix(
                    in: message,
                    english:
                        " has important changes.",
                    norwegian:
                        " har viktige endringer."
                )

            let prefix = "A spot opened up for "
            let suffix = ". You are now going."
            if message.hasPrefix(prefix),
               message.hasSuffix(suffix) {
                let start =
                    message.index(
                        message.startIndex,
                        offsetBy:
                            prefix.count
                    )
                let end =
                    message.index(
                        message.endIndex,
                        offsetBy:
                            -suffix.count
                    )
                let eventTitle =
                    String(
                        message[start..<end]
                    )
                return
                    "Det ble ledig plass på \(eventTitle). Du er nå påmeldt."
            }

            return important

        case "group_challenge":
            return replacingSuffix(
                in: message,
                english:
                    " has important changes.",
                norwegian:
                    " har viktige endringer."
            )

        case "group_invite":
            let prefix = "You were invited to "
            if message.hasPrefix(prefix) {
                return "Du ble invitert til " +
                    String(
                        message.dropFirst(
                            prefix.count
                        )
                    )
            }
            return message

        case "group_join_request":
            return replacingSuffix(
                in: message,
                english:
                    " has a new membership request.",
                norwegian:
                    " har en ny forespørsel om medlemskap."
            )

        case "group_join_approved":
            return message ==
                "Your membership request was approved."
                ? "Forespørselen om medlemskap ble godkjent."
                : message

        default:
            return message
        }
    }

    private var localizedChallengeResultMessage:
        String {
        guard
            let postedRange =
                message.range(
                    of: " posted "
                ),
            let inRange =
                message.range(
                    of: " in ",
                    options: .backwards,
                    range:
                        postedRange.upperBound..<message.endIndex
                )
        else {
            return message
        }

        let athlete =
            message[
                message.startIndex..<postedRange.lowerBound
            ]
        let result =
            message[
                postedRange.upperBound..<inRange.lowerBound
            ]
        let challenge =
            message[
                inRange.upperBound..<message.endIndex
            ]

        return
            "\(athlete) registrerte \(result) i \(challenge)"
    }

    private func replacingSuffix(
        in value: String,
        english: String,
        norwegian: String
    ) -> String {
        guard value.hasSuffix(english)
        else {
            return value
        }

        return
            String(
                value.dropLast(
                    english.count
                )
            ) +
            norwegian
    }
}

/// Public pet identity only. Private pet weight, age, GPS history and
/// workout usage never belong to a visited profile.
struct SocialSharedPet: Identifiable, Codable, Hashable {
    let id: UUID
    let name: String
    let species: String
}

struct SocialFriendProfile: Hashable {
    let card: SocialProfileCard
    let canViewDetails: Bool
    let trainingFocus: TrainingFocus?
    let presence: SocialPresenceRecord?
    let performance: SocialPerformanceStats?
    let trophies: [SocialTrophyShowcaseItem]
    let gear: [ProfileGearItem]
    let workoutMedia: [WorkoutMediaRecord]
    let recentActivities: [SocialFeedItem]
    var trainingFocuses: [String] = []
    var publicPets: [SocialSharedPet] = []
    var publicClubs: [ATHLTHProfileClubRow] = []
}

struct SocialBlockedUser: Identifiable, Hashable {
    var id: UUID { profile.userID }
    let profile: SocialProfileCard
    let blockedAt: Date
}

/// Keep authoritative block IDs even when the directory cannot display a profile.
struct SocialBlockSnapshot {
    let ids: Set<UUID>
    let users: [SocialBlockedUser]

    init(owner: UUID, blocks: [BackendBlockRecord], cards: [SocialProfileCard]) {
        let owned = blocks.filter { $0.blockerID == owner }
        ids = Set(owned.map(\.blockedID))
        let cardByID = Dictionary(cards.map { ($0.userID, $0) }, uniquingKeysWith: { first, _ in first })
        users = owned.compactMap { block in
            guard let card = cardByID[block.blockedID] else { return nil }
            return SocialBlockedUser(profile: card, blockedAt: block.createdAt)
        }
    }
}

struct BackendBlockRecord: Codable, Hashable {
    let blockerID: UUID
    let blockedID: UUID
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case blockerID = "blocker_id"
        case blockedID = "blocked_id"
        case createdAt = "created_at"
    }
}

struct BackendSocialChallenge: Codable, Hashable {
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
    let updatedAt: Date?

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

struct BackendChallengeParticipant: Codable, Hashable {
    let id: UUID
    let challengeID: UUID
    let userID: UUID
    let state: String
    let invitedBy: UUID
    let invitedAt: Date
    let respondedAt: Date?
    let readyAt: Date? = nil
    let captureDevice: String? = nil
    let workoutStartedAt: Date? = nil
    let workoutFinishedAt: Date? = nil
    let launchFailedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
        case id
        case challengeID = "challenge_id"
        case userID = "user_id"
        case state
        case invitedBy = "invited_by"
        case invitedAt = "invited_at"
        case respondedAt = "responded_at"
        case readyAt = "ready_at"
        case captureDevice = "capture_device"
        case workoutStartedAt = "workout_started_at"
        case workoutFinishedAt = "workout_finished_at"
        case launchFailedAt = "launch_failed_at"
    }
}

struct BackendChallengeAttempt: Codable, Hashable {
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

struct BackendChallengeCheckIn: Codable, Hashable {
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


// The legacy session status stays compatible with previously installed
// versions. workout_phase is the authoritative recording lifecycle.
enum SocialWorkoutExecutionPhase: String, Codable, Hashable {
    case planned
    case active
    case completed
    case cancelled
}

enum SocialWorkoutSessionStatus: String, Codable, Hashable {
    case active
    case completed
    case cancelled
}

enum SocialWorkoutParticipantState: String, Codable, Hashable {
    case creator
    case invited
    case accepted
    case declined
}

enum SocialWorkoutParticipationMode:
    String,
    Codable,
    Hashable,
    CaseIterable,
    Identifiable
{
    case physical
    case remote

    var id: String { rawValue }

    var title: String {
        switch self {
        case .physical:
            return ATHLTHLocalization.choose(
                english: "Together in person",
                norwegian: "Sammen fysisk"
            )
        case .remote:
            return ATHLTHLocalization.choose(
                english: "Same workout · apart",
                norwegian: "Samme økt · hver for seg"
            )
        }
    }

    var subtitle: String {
        switch self {
        case .physical:
            return ATHLTHLocalization.choose(
                english:
                    "Meet up and use a shared start when everyone is ready.",
                norwegian:
                    "Møt hverandre og bruk felles start når alle er klare."
            )
        case .remote:
            return ATHLTHLocalization.choose(
                english:
                    "Train from different places with chat and live partner progress.",
                norwegian:
                    "Tren fra ulike steder med chat og live fremdrift fra partnerne."
            )
        }
    }

    var systemImage: String {
        switch self {
        case .physical:
            return "person.2.fill"
        case .remote:
            return "point.3.connected.trianglepath.dotted"
        }
    }
}

struct SocialWorkoutInvitePayload: Codable, Hashable {
    var version: Int = 1
    var workout: PlannedSession
    var route: TrainingRoute? = nil
    var strengthTrackingMode: StrengthTrackingMode? = nil
    var strengthAdvancedConfiguration:
        StrengthAdvancedConfiguration? = nil
    var routeAlerts:
        WatchRouteAlertConfiguration? = nil

    // Optional for backwards compatibility with workout invites created
    // before social workout modes existed.
    var participationMode:
        SocialWorkoutParticipationMode? = nil
    var maxParticipants: Int? = nil
    var groupRecipeRevision: Int? = nil
    var resolvedGroupRecipeRevision: Int { groupRecipeRevision ?? 0 }

    /// Copy only the shared recipe, keeping each athlete's personal targets,
    /// recording options and gear intact.
    func mergingGroupRecipe(into local: PlannedSession) -> PlannedSession {
        var copy = local
        copy.title = workout.title
        copy.kind = workout.kind
        copy.durationMinutes = workout.durationMinutes
        copy.targetDistanceKilometers = workout.targetDistanceKilometers
        copy.workoutCategory = workout.workoutCategory
        copy.workoutBlocks = workout.workoutBlocks
        copy.exercises = workout.exercises
        copy.runningWorkout = workout.runningWorkout
        copy.runningWorkouts = workout.runningWorkouts
        copy.audioCoachConfiguration = workout.audioCoachConfiguration
        copy.allowInviteeExercises = workout.allowInviteeExercises
        return copy
    }

    // In-person friends can choose an independent start without losing
    // their shared lobby or live workout progress.
    var startIndependently: Bool? = nil

    var resolvedStartIndependently: Bool {
        // Explicit false means a synchronized remote lobby. Legacy remote
        // invites with a missing field retain their independent-start mode.
        startIndependently ?? (resolvedParticipationMode == .remote)
    }

    var resolvedParticipationMode:
        SocialWorkoutParticipationMode {
        participationMode ?? .physical
    }

    var resolvedMaxParticipants: Int {
        min(
            max(
                maxParticipants ?? 2,
                2
            ),
            16
        )
    }

    var createdAt: Date = Date()

    /// The invited athlete chooses their own capture device, gear and music.
    /// The payload only preserves the workout itself and guidance that changes
    /// how the workout is performed.
    func recipientCopy() -> PlannedSession {
        var copy = workout
        copy.sharedSourceOwnerID = nil
        copy.sharedSourceSessionID = workout.id
        copy.gearIDs = []
        copy.spotifyPlaylist = nil
        copy.spotifyAutoplayOnStart = false
        copy.scheduledStart = nil
        return copy
    }
}

struct SocialWorkoutSessionRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let creatorID: UUID
    let title: String
    let workoutKind: String
    var status: SocialWorkoutSessionStatus
    let startedAt: Date
    var endedAt: Date?
    var sourceWorkoutID: UUID?
    let createdAt: Date
    var updatedAt: Date?
    var invitePayload: SocialWorkoutInvitePayload? = nil
    var coordinatedStartAt: Date? = nil
    var workoutPhase: SocialWorkoutExecutionPhase? = nil

    /// A ready participant or a scheduled countdown is not a started
    /// workout. The server moves this to active when recording begins.
    var resolvedWorkoutPhase: SocialWorkoutExecutionPhase {
        // A delayed phase update cannot reopen a closed invitation.
        switch status {
        case .completed: return .completed
        case .cancelled: return .cancelled
        case .active:
            if let workoutPhase { return workoutPhase }
            // Fallback for servers that have not deployed the new column.
            return coordinatedStartAt == nil ? .planned : .active
        }
    }

    var lobbyClosed: Bool {
        resolvedWorkoutPhase == .completed || resolvedWorkoutPhase == .cancelled
    }

    var acceptsGroupStart: Bool {
        resolvedWorkoutPhase == .planned && coordinatedStartAt == nil &&
            invitePayload?.startIndependently != true
    }

    /// A scheduled start or an actual independent recording freezes the
    /// recipe. Actual recording can exist without a coordinated countdown.
    func hasEnteredWorkoutExecution(participantStarted: Bool = false) -> Bool {
        coordinatedStartAt != nil || resolvedWorkoutPhase == .active ||
            resolvedWorkoutPhase == .completed || participantStarted
    }

    enum CodingKeys: String, CodingKey {
        case id
        case creatorID = "creator_id"
        case title
        case workoutKind = "workout_kind"
        case status
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case sourceWorkoutID = "source_workout_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case invitePayload = "invite_payload"
        case coordinatedStartAt = "coordinated_start_at"
        case workoutPhase = "workout_phase"
    }
}

/// Voluntary arrival status for in-person sessions. Does not use GPS.
enum SocialWorkoutArrivalStatus: String, CaseIterable, Codable {
    case onTheWay = "on_the_way"
    case here = "here"

    var label: String {
        switch self {
        case .onTheWay:
            return ATHLTHLocalization.choose(english: "On my way", norwegian: "På vei")
        case .here:
            return ATHLTHLocalization.choose(english: "I'm here", norwegian: "Jeg er her")
        }
    }

    var symbol: String {
        switch self {
        case .onTheWay: return "figure.walk"
        case .here: return "mappin.circle.fill"
        }
    }
}

struct SocialWorkoutParticipantRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let sessionID: UUID
    let userID: UUID
    let invitedBy: UUID
    var state: SocialWorkoutParticipantState
    let displayNameSnapshot: String
    let usernameSnapshot: String?
    let invitedAt: Date
    var respondedAt: Date?
    var readyAt: Date? = nil
    var captureDevice: String? = nil
    var workoutStartedAt: Date? = nil
    var workoutFinishedAt: Date? = nil
    var launchFailedAt: Date? = nil
    var arrivalStatus: SocialWorkoutArrivalStatus? = nil

    var isReady: Bool {
        readyAt != nil
    }

    var isTraining: Bool {
        workoutStartedAt != nil &&
        workoutFinishedAt == nil
    }

    enum CodingKeys: String, CodingKey {
        case id
        case sessionID = "session_id"
        case userID = "user_id"
        case invitedBy = "invited_by"
        case state
        case displayNameSnapshot = "display_name_snapshot"
        case usernameSnapshot = "username_snapshot"
        case invitedAt = "invited_at"
        case respondedAt = "responded_at"
        case readyAt = "ready_at"
        case captureDevice = "capture_device"
        case workoutStartedAt = "workout_started_at"
        case workoutFinishedAt = "workout_finished_at"
        case launchFailedAt = "launch_failed_at"
        case arrivalStatus = "arrival_status"
    }
}

struct SocialWorkoutInviteDisplay: Identifiable, Hashable {
    var id: UUID { participant.id }

    let session: SocialWorkoutSessionRecord
    let participant: SocialWorkoutParticipantRecord
    let creator: SocialProfileCard?
}

struct SocialWorkoutStartSelection: Hashable {
    let title: String
    let workoutKind: String
    let friends: [SocialProfileCard]

    var isGroupWorkout: Bool {
        !friends.isEmpty
    }
}

/// Small, explicitly shared heart-rate timeline. It contains no location,
/// timestamps or health record identifiers; the private full-resolution
/// HealthKit recording never leaves its normal storage.
enum ATHLTHSharedPulseSeries {
    struct Sample: Identifiable, Hashable {
        let progress: Double
        let bpm: Double
        var id: Int { Int((progress * 10_000).rounded()) }
    }

    static func encode(
        _ samples: [ATHLTHRunningHeartRatePoint],
        from start: Date, through end: Date
    ) -> String? {
        guard end > start else { return nil }
        let valid = ATHLTHRunningHeartRateAnalysis.validPoints(
            samples, from: start, through: end
        )
        guard valid.count >= 2 else { return nil }
        let reduced = ATHLTHRunningHeartRateAnalysis.chartPoints(valid, limit: 64)
        let total = end.timeIntervalSince(start)
        return reduced.map { sample in
            let portion = min(1, max(0, sample.date.timeIntervalSince(start) / total))
            return "\(Int((portion * 1_000).rounded())):\(Int(sample.bpm.rounded()))"
        }
        .joined(separator: "|")
    }

    static func decode(_ value: String?) -> [Sample] {
        guard let value, value.count <= 1_024 else { return [] }
        return value.split(separator: "|").prefix(64).compactMap { entry in
            let parts = entry.split(separator: ":")
            guard parts.count == 2,
                  let millesimal = Int(parts[0]), (0...1_000).contains(millesimal),
                  let beats = Int(parts[1]), (30...240).contains(beats)
            else { return nil }
            return Sample(progress: Double(millesimal) / 1_000, bpm: Double(beats))
        }
    }

    static func encodeZoneSeconds(
        _ samples: [ATHLTHRunningHeartRatePoint], maximumBPM: Double?
    ) -> String? {
        guard let maximumBPM, (100...240).contains(maximumBPM) else { return nil }
        let zones = ATHLTHRunningHeartRateAnalysis.zoneDurations(
            samples, maximumBPM: maximumBPM
        )
        guard zones.count == 5, zones.reduce(0.0, { $0 + $1.seconds }) > 0 else {
            return nil
        }
        return zones.map { String(Int($0.seconds.rounded())) }.joined(separator: "|")
    }

    static func decodeZoneSeconds(_ raw: String?) -> [Double] {
        guard let raw, raw.count <= 50 else { return [] }
        let parts = raw.split(separator: "|")
        guard parts.count == 5 else { return [] }
        let values = parts.compactMap { Double($0) }
        guard values.count == 5, values.allSatisfy({ $0.isFinite && (0...86_400).contains($0) })
        else { return [] }
        return values
    }
}

/// Presentation-only sport subtype; does not change the recorded HealthKit
/// activity, duration or evidence. Stable identifiers travel with feed posts.
enum ATHLTHSportCategory: String, CaseIterable, Identifiable, Codable {
    case football, cageball, futsal, handball, basketball, volleyball, tennis, padel, badminton, squash, floorball, hockey, golf, climbing, martialArts, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .football: return tr("Football", "Fotball")
        case .cageball: return "Cageball"
        case .futsal: return "Futsal"
        case .handball: return tr("Handball", "Håndball")
        case .basketball: return "Basketball"
        case .volleyball: return "Volleyball"
        case .tennis: return "Tennis"
        case .padel: return "Padel"
        case .badminton: return "Badminton"
        case .squash: return "Squash"
        case .floorball: return tr("Floorball", "Innebandy")
        case .hockey: return tr("Hockey", "Hockey")
        case .golf: return "Golf"
        case .climbing: return tr("Climbing", "Klatring")
        case .martialArts: return tr("Martial arts", "Kampsport")
        case .other: return tr("Other sports", "Annen idrett")
        }
    }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    static func isSport(metadata: [String: String]?) -> Bool {
        let kind = metadata?["kind"]?.lowercased() ?? ""
        let subtype = metadata?["activity_subtype"]?.lowercased() ?? ""
        return ["sports", "sport", "idrett", "play"].contains(kind) ||
            ["sports", "sport", "idrett", "play"].contains(subtype) ||
            metadata?["sport_category"].flatMap(Self.init(rawValue:)) != nil ||
            specificName(metadata?["sport_name"]) != nil
    }

    private static func specificName(_ value: String?) -> String? {
        guard let name = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty, !isGenericTitle(name) else { return nil }
        if let category = allCases.first(where: { $0.rawValue.caseInsensitiveCompare(name) == .orderedSame }) {
            return category.title
        }
        return name
    }

    static func isGenericTitle(_ title: String) -> Bool {
        ["", "workout", "workout completed", "other", "other completed", "other workout",
         "sports", "sport", "sports session", "sports workout", "sports completed", "play",
         "idrett", "idrettsøkt", "generell idrett", "økt", "trening", "fri trening", "free training"]
            .contains(title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    static func title(from metadata: [String: String]?) -> String {
        metadata?["sport_category"].flatMap(Self.init(rawValue:))?.title ??
            specificName(metadata?["sport_name"]) ??
            ATHLTHLocalization.choose(english: "Sports", norwegian: "Idrett")
    }

    static func feedTitle(_ title: String, metadata: [String: String]?) -> String {
        guard isSport(metadata: metadata) else { return title }
        if let custom = metadata?["custom_workout_title"], !custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return custom }
        if metadata?["sport_category"].flatMap(Self.init(rawValue:)) != nil || specificName(metadata?["sport_name"]) != nil {
            return Self.title(from: metadata)
        }
        return isGenericTitle(title) ? Self.title(from: metadata) : title
    }

    static func load(userID: UUID) -> [String: Self] {
        AccountLocalStorage.read([String: Self].self, name: "completedSportCategories", userID: userID, defaults: .standard) ?? [:]
    }

    static func save(_ category: Self, workoutID: UUID, userID: UUID) {
        var values = load(userID: userID)
        values[workoutID.uuidString] = category
        do {
            try AccountLocalStorage.writeChecked(values, name: "completedSportCategories", userID: userID, defaults: .standard)
            ATHLTHTrainingDataChangeSignal.post(userID: userID)
        } catch { return }
    }
}

struct SocialPublishableWorkout: Identifiable, Hashable {
    let id: UUID
    var title: String
    var isSports = false
    var sportName: String? = nil
    var sportCategory: ATHLTHSportCategory? = nil
    var reviewTitleOverride: String? = nil
    var recordedAverageHeartRate: Double? = nil
    var recordedMaximumHeartRate: Double? = nil

    var sportsActivityTitle: String {
        var metadata: [String: String] = ["activity_subtype": "sports"]
        if let sportCategory { metadata["sport_category"] = sportCategory.rawValue }
        if let sportName { metadata["sport_name"] = sportName }
        return ATHLTHSportCategory.title(from: metadata)
    }

    var feedTitle: String {
        guard isSports else { return title }
        if let reviewTitleOverride, !reviewTitleOverride.isEmpty { return reviewTitleOverride }
        return ATHLTHSportCategory.isGenericTitle(title) ? sportsActivityTitle : title
    }

    func categorizedSport(_ category: ATHLTHSportCategory) -> Self {
        var copy = self
        copy.isSports = true
        copy.sportCategory = category
        copy.sportName = category.title
        if copy.reviewTitleOverride == nil { copy.title = category.title }
        return copy
    }
    var presentationIcon: String { isSports ? "sportscourt.fill" : activity.icon }

    func renamed(_ name: String) -> Self {
        var copy = self
        copy.title = name
        copy.reviewTitleOverride = name
        return copy
    }

    let activity: WorkoutActivity
    let startDate: Date
    let endDate: Date
    private(set) var duration: TimeInterval
    private(set) var distanceMeters: Double?
    private(set) var activeEnergyKilocalories: Double?
    let isIndoor: Bool?
    let strengthMuscleGroups: [String]?
    let strengthExerciseCount: Int?
    let strengthTotalVolumeKilograms: Double?
    let strengthHeaviestWeightKilograms: Double?
    let strengthTotalReps: Int?
    let source: String
    var plannedTrainingPlaceName: String? = nil
    var strengthPerformedExerciseSummaries: [String]? = nil
    // Cardio metrics from completed movements within this strength workout.
    // Measured Watch distance and manually estimated distance are separate.
    var strengthCardioDurationSeconds: Int? = nil
    var strengthCardioMeasuredMeters: Double? = nil
    var strengthCardioEstimatedMeters: Double? = nil
    var strengthCardioExerciseCount: Int? = nil
    var strengthWorkoutAverageHeartRateBPM: Double? = nil

    /// The same completed-set breakdown is used in Replay whether the
    /// workout came from the local strength journal or a linked Health entry.
    static func performedStrengthExerciseSummaries(
        _ workout: StrengthWorkoutLog
    ) -> [String] {
        workout.exercises.compactMap { exercise in
            let sets = exercise.sets.filter(\.isCompleted)
            guard !sets.isEmpty else { return nil }
            let totalSeconds = sets.compactMap { set -> Int? in
                if let recorded = set.resolvedCompletedDurationSeconds, recorded > 0 {
                    return recorded
                }
                // Timed sets can record actual elapsed effort independently
                // of a planned duration. Never invent a missing measurement.
                guard exercise.exercise.isTimeOnlyBodyweightStrength ||
                      set.resolvedTargetKind == .time
                else { return nil }
                return set.actualSetElapsedSeconds.flatMap {
                    $0.isFinite && $0 > 0 ? Int($0.rounded()) : nil
                }
            }.reduce(0, +)
            let name = exercise.exercise.displayName
            var details = ["\(name) · \(sets.count) sett"]
            if totalSeconds > 0 {
                details.append(String(
                    format: "%d:%02d min", totalSeconds / 60, totalSeconds % 60
                ))
            }
            if exercise.exercise.isTimeOnlyBodyweightStrength {
                // Older hold records could carry an accidental weight value.
                // Show their measured duration only, not a fictional lift.
                if totalSeconds == 0 {
                    details.append(ATHLTHLocalization.choose(
                        english: "time not recorded",
                        norwegian: "tid ikke registrert"
                    ))
                }
            } else if StrengthCardioExercisePolicy.isCardio(exercise.exercise.name) {
                let measured = sets.compactMap(\.watchMeasuredDistanceMeters)
                    .reduce(0, +)
                let estimated = sets.compactMap(\.manuallyEstimatedTreadmillDistanceMeters)
                    .reduce(0, +)
                if measured > 0 {
                    details.append(String(format: "%.2f km (målt med Watch)", measured / 1000))
                } else if estimated > 0 {
                    details.append(String(format: "%.2f km (estimert)", estimated / 1000))
                }
                if sets.count == 1, let speed = sets[0].completedTreadmillSpeedKilometersPerHour {
                    details.append(String(format: "%.1f km/t manuelt", speed))
                    if let incline = sets[0].completedTreadmillInclinePercent {
                        details.append(String(format: "%.1f %% stigning", incline))
                    }
                }
                if sets.count == 1, let heartRate = sets[0].watchAverageHeartRateBPM {
                    details.append(String(format: "Øktpuls %.0f bpm (Watch)", heartRate))
                }
            } else if let weight = sets.filter({
                $0.countsTowardTrainingLoad &&
                $0.recordsWeight != false &&
                $0.resolvedTargetKind == .reps
            }).compactMap(\.completedWeightKilograms).max(), weight > 0 {
                details.append(String(format: "opptil %.1f kg", weight))
            }
            return details.joined(separator: " · ")
        }
    }

    // Preserve the local exercise/route details and enrich the display only
    // with measurements belonging to this exact HealthKit recording.
    func includingHealthMetrics(_ health: Self?) -> Self {
        guard let health, health.id == id, health.activity == activity,
              health.source == "Apple Health" else { return self }
        var result = self
        result.duration = ATHLTHWorkoutSummaryEngine.positive(health.duration) ?? duration
        result.distanceMeters = ATHLTHWorkoutSummaryEngine.positive(health.distanceMeters) ?? distanceMeters
        result.activeEnergyKilocalories = ATHLTHWorkoutSummaryEngine.positive(health.activeEnergyKilocalories)
            ?? activeEnergyKilocalories
        result.recordedAverageHeartRate = ATHLTHWorkoutSummaryEngine.positive(health.recordedAverageHeartRate)
            ?? recordedAverageHeartRate
        result.recordedMaximumHeartRate = ATHLTHWorkoutSummaryEngine.positive(health.recordedMaximumHeartRate)
            ?? recordedMaximumHeartRate
        if activity == .strength { result.strengthWorkoutAverageHeartRateBPM = result.recordedAverageHeartRate }
        return result
    }

    init(summary: WorkoutSummary) {
        id = summary.id
        isSports = summary.isSports
        sportName = summary.sportName
        recordedAverageHeartRate = summary.averageHeartRate
        recordedMaximumHeartRate = summary.maximumHeartRate
        title = summary.isSports ? ATHLTHSportCategory.title(from: summary.sportName.map { ["sport_name": $0] }) : summary.activity.rawValue
        activity = summary.activity
        startDate = summary.startDate
        endDate = summary.endDate
        duration = summary.duration
        distanceMeters = summary.distanceMeters
        activeEnergyKilocalories = summary.activeEnergyKilocalories
        isIndoor = summary.isIndoor
        strengthMuscleGroups = nil
        strengthExerciseCount = nil
        strengthTotalVolumeKilograms = nil
        strengthHeaviestWeightKilograms = nil
        strengthTotalReps = nil
        source = "Apple Health"
    }

    init(strengthWorkout: StrengthWorkoutLog) {
        strengthPerformedExerciseSummaries =
            Self.performedStrengthExerciseSummaries(strengthWorkout)
        plannedTrainingPlaceName = strengthWorkout.plannedTrainingPlace?.name
        let cardioExercises = strengthWorkout.exercises.filter {
            StrengthCardioExercisePolicy.isCardio($0.exercise.name) &&
                $0.sets.contains(where: \.isCompleted)
        }
        let cardioSets = cardioExercises.flatMap(\.sets).filter(\.isCompleted)
        let cardioSeconds = cardioSets.compactMap(\.resolvedCompletedDurationSeconds)
            .reduce(0, +)
        // Keep manual estimates on the individual set for transparency, but
        // never add a manual estimate and a Watch reading for the *same* set.
        // When only some sets have device measurements, expose both evidence
        // categories separately so the summary does not double count them.
        let watchedMeters = cardioSets.compactMap { set in
            guard let measured = set.watchMeasuredDistanceMeters,
                  measured.isFinite, measured > 0 else { return nil as Double? }
            return measured
        }.reduce(0, +)
        let estimatedMeters = cardioSets.compactMap { set in
            if let measured = set.watchMeasuredDistanceMeters,
               measured.isFinite, measured > 0 {
                return nil as Double?
            }
            guard let estimate = set.manuallyEstimatedTreadmillDistanceMeters,
                  estimate.isFinite, estimate > 0 else { return nil as Double? }
            return estimate
        }.reduce(0, +)
        strengthCardioExerciseCount = cardioExercises.isEmpty ? nil : cardioExercises.count
        strengthCardioDurationSeconds = cardioSeconds > 0 ? cardioSeconds : nil
        strengthCardioMeasuredMeters = watchedMeters > 0 ? watchedMeters : nil
        strengthCardioEstimatedMeters = estimatedMeters > 0 ? estimatedMeters : nil
        recordedAverageHeartRate = ATHLTHWorkoutSummaryEngine.positive(strengthWorkout.healthMetrics.averageHeartRate)
        recordedMaximumHeartRate = ATHLTHWorkoutSummaryEngine.positive(strengthWorkout.healthMetrics.maxHeartRate)
        strengthWorkoutAverageHeartRateBPM = recordedAverageHeartRate
        id = strengthWorkout.healthMetrics.healthKitWorkoutUUID ?? strengthWorkout.id
        title = strengthWorkout.title
        activity = .strength
        startDate = strengthWorkout.startedAt
        endDate = strengthWorkout.endedAt ?? strengthWorkout.startedAt
        duration = strengthWorkout.recordedSessionDuration
        distanceMeters = nil
        activeEnergyKilocalories = ATHLTHWorkoutSummaryEngine.positive(strengthWorkout.healthMetrics.activeCalories)
        isIndoor = true

        let performedExercises: [StrengthExerciseLog]
        if strengthWorkout.trackingMode == .advanced {
            let completedExercises = strengthWorkout.exercises.filter { exercise in
                exercise.isCompleted ||
                    exercise.sets.contains(where: { $0.isCompleted })
            }
            performedExercises = completedExercises
        } else {
            performedExercises = strengthWorkout.exercises
        }

        strengthExerciseCount = performedExercises.count

        // Warm-up and cardio sets never contribute to strength training
        // volume or heaviest-lift statistics (or personal records).
        let workingSets = performedExercises.flatMap { exercise in
            (StrengthCardioExercisePolicy.isCardio(exercise.exercise.name) ||
                exercise.exercise.isTimeOnlyBodyweightStrength)
                ? [] : exercise.sets.filter {
                    $0.countsTowardTrainingLoad &&
                    $0.recordsWeight != false &&
                    $0.resolvedTargetKind == .reps
                }
        }
        let totalVolume = workingSets.reduce(0.0) {
            $0 + $1.volumeKilograms
        }
        let heaviest = workingSets
            .compactMap(\.completedWeightKilograms)
            .filter { $0 > 0 }
            .max()
        let totalReps = workingSets
            .compactMap(\.resolvedCompletedReps)
            .reduce(0, +)

        strengthTotalVolumeKilograms =
            totalVolume > 0
                ? totalVolume
                : nil
        strengthHeaviestWeightKilograms =
            heaviest
        strengthTotalReps =
            totalReps > 0
                ? totalReps
                : nil

        // Muscle focus represents actual completed strength work, not
        // the first warm-up rower or treadmill interval in the queue.
        // Give exercises with more recorded sets priority while retaining
        // time-only core holds as legitimate strength/core work.
        let focusExercises = performedExercises.filter { exercise in
            !StrengthCardioExercisePolicy.isCardio(exercise.exercise.name) &&
            exercise.sets.contains(where: \.isCompleted)
        }.sorted {
            $0.sets.filter(\.isCompleted).count >
            $1.sets.filter(\.isCompleted).count
        }

        var muscleGroups: [String] = []
        let recordedMuscles =
            focusExercises.flatMap {
                $0.exercise.primaryMuscles +
                (
                    $0.exercise
                        .secondaryMuscles ??
                    []
                )
            }

        for rawGroup in recordedMuscles {
            let group =
                rawGroup.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
            guard !group.isEmpty else {
                continue
            }

            if !muscleGroups.contains(
                where: {
                    $0.caseInsensitiveCompare(
                        group
                    ) ==
                    .orderedSame
                }
            ) {
                muscleGroups.append(group)
            }
        }

        if muscleGroups.isEmpty {
            for exercise in focusExercises {
                for region in
                    StrengthMuscleResolver
                        .fallbackRegions(
                            forExerciseName:
                                exercise
                                    .exercise
                                    .name
                        ) {
                    let value = region.title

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

        strengthMuscleGroups =
            muscleGroups.isEmpty
                ? nil
                : muscleGroups
        source = "ATHLTH"
    }

    init(phoneWorkout: PhoneWorkout) {
        id = phoneWorkout.healthID ?? phoneWorkout.id
        title = phoneWorkout.title
        activity =
            phoneWorkout.walking
                ? .walking
                : .running
        startDate = phoneWorkout.start
        endDate =
            phoneWorkout.end ??
            phoneWorkout.lastCheckpoint

        let recordedDuration = phoneWorkout.elapsed(at: endDate)
        duration = recordedDuration.isFinite ? max(0, recordedDuration) : 0
        distanceMeters = ATHLTHWorkoutSummaryEngine.positive(phoneWorkout.distanceMeters)
        activeEnergyKilocalories = ATHLTHWorkoutSummaryEngine.positive(phoneWorkout.measuredActiveCalories)
        recordedAverageHeartRate = ATHLTHWorkoutSummaryEngine.positive(phoneWorkout.measuredAverageHeartRate)
        recordedMaximumHeartRate = ATHLTHWorkoutSummaryEngine.positive(phoneWorkout.measuredMaximumHeartRate)
        // Preserve the workout environment recorded on iPhone. Indoor runs
        // must not be rendered or interpreted as GPS/outdoor sessions.
        if phoneWorkout.runEnvironment == .indoor || phoneWorkout.runEnvironment == .treadmill {
            isIndoor = true
        } else if phoneWorkout.runEnvironment == .outdoor {
            isIndoor = false
        } else {
            isIndoor = nil
        }
        strengthMuscleGroups = nil
        strengthExerciseCount = nil
        strengthTotalVolumeKilograms = nil
        strengthHeaviestWeightKilograms = nil
        strengthTotalReps = nil
        source = "iPhone"
    }

    init(watchResult: WatchWorkoutResult) {
        id = watchResult.healthKitWorkoutUUID ?? watchResult.id
        isSports = watchResult.isSports == true
        title = isSports ? ATHLTHLocalization.choose(english: "Sports", norwegian: "Idrett") : "\(watchResult.kind.title) completed"
        recordedAverageHeartRate = watchResult.averageHeartRate
        recordedMaximumHeartRate = watchResult.maxHeartRate

        switch watchResult.kind {
        case .running:
            activity = .running
        case .walking:
            activity = .walking
        case .strength, .functional:
            activity = .strength
        case .hiit:
            activity = .hiit
        case .cycling:
            activity = .cycling
        case .rowing:
            activity = .rowing
        case .stairClimbing:
            activity = .stairClimbing
        case .yoga:
            activity = .yoga
        case .other:
            activity = .other
        }

        startDate = watchResult.startedAt
        endDate = watchResult.endedAt
        duration = watchResult.duration
        distanceMeters = watchResult.distanceMeters > 0
            ? watchResult.distanceMeters
            : nil
        activeEnergyKilocalories = watchResult.activeCalories > 0
            ? watchResult.activeCalories
            : nil

        switch watchResult.kind {
        case .running,
             .walking,
             .cycling:
            isIndoor = false
        case .strength,
             .functional,
             .hiit,
             .rowing,
             .stairClimbing,
             .yoga:
            isIndoor = true
        case .other:
            isIndoor = nil
        }

        strengthMuscleGroups = nil
        strengthExerciseCount = nil
        strengthTotalVolumeKilograms = nil
        strengthHeaviestWeightKilograms = nil
        strengthTotalReps = nil
        source = "Apple Watch"
    }

    init(wearableRecord: WearableWorkoutRecord) {
        id = UUID(uuidString: wearableRecord.id) ?? UUID()
        title = "\(wearableRecord.kind.title) completed"

        switch wearableRecord.kind {
        case .running:
            activity = .running
        case .walking:
            activity = .walking
        case .strength:
            activity = .strength
        case .mobility:
            activity = .yoga
        case .recovery, .custom:
            activity = .other
        }

        startDate = wearableRecord.startedAt
        endDate = wearableRecord.endedAt ??
            wearableRecord.startedAt.addingTimeInterval(
                wearableRecord.duration
            )
        duration = wearableRecord.duration
        distanceMeters = wearableRecord.distanceMeters
        activeEnergyKilocalories =
            wearableRecord.activeEnergyKilocalories

        switch wearableRecord.kind {
        case .running,
             .walking:
            isIndoor = false
        case .strength,
             .mobility:
            isIndoor = true
        case .recovery,
             .custom:
            isIndoor = nil
        }

        strengthMuscleGroups = nil
        strengthExerciseCount = nil
        strengthTotalVolumeKilograms = nil
        strengthHeaviestWeightKilograms = nil
        strengthTotalReps = nil
        source = wearableRecord.provider.title
    }

    var allowsTrainingPlaceCheckIn: Bool {
        activity.allowsTrainingPlaceCheckIn(
            isIndoor: isIndoor
        )
    }

    var summaryText: String {
        let minutes = max(Int((duration / 60).rounded()), 0)
        let time = minutes >= 60
            ? "\(minutes / 60)h \(minutes % 60)m"
            : "\(minutes) min"

        if let distanceMeters, distanceMeters > 0 {
            return String(format: "%.2f km · %@", distanceMeters / 1_000, time)
        }

        return time
    }
}


struct WorkoutMediaRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let userID: UUID
    let workoutID: UUID
    let imageURL: String
    let storagePath: String
    let caption: String?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case workoutID = "workout_id"
        case imageURL = "image_url"
        case storagePath = "storage_path"
        case caption
        case createdAt = "created_at"
    }
}

struct WorkoutMediaInsert: Encodable {
    let id: UUID
    let userID: UUID
    let workoutID: UUID
    let imageURL: String
    let storagePath: String
    let caption: String?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case workoutID = "workout_id"
        case imageURL = "image_url"
        case storagePath = "storage_path"
        case caption
        case createdAt = "created_at"
    }
}


struct SocialFollowRecord: Codable, Hashable {
    let followerID: UUID
    let followingID: UUID
    let createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case followerID = "follower_id"
        case followingID = "following_id"
        case createdAt = "created_at"
    }
}

struct SocialFollowInsert: Encodable {
    let followerID: UUID
    let followingID: UUID

    enum CodingKeys: String, CodingKey {
        case followerID = "follower_id"
        case followingID = "following_id"
    }
}

// Keep the controls displayed in Privacy & Visibility aligned with the
// audience fields enforced by the server. Never widen a friends-only section.
extension SocialPrivacySettings {
    var sharesAnyProfilePerformance: Bool {
        sharePerformanceStats || shareWorkoutTotals || shareRunningPRs
    }

    mutating func normalizeSectionVisibility() {
        let audience = profileVisibility
        func scope(_ enabled: Bool, _ current: String) -> String {
            PrivacyVisibilityRules.scope(enabled: enabled, current: current, profile: audience)
        }
        trainingPresenceVisibility = scope(shareTrainingPresence, trainingPresenceVisibility)
        performanceStatsVisibility = scope(sharePerformanceStats || shareWorkoutTotals, performanceStatsVisibility)
        trophyCabinetVisibility = scope(shareTrophyCabinet, trophyCabinetVisibility)
        recentActivityVisibility = scope(shareRecentActivity, recentActivityVisibility)
        shareGoals = false
        goalsVisibility = "private"
        gearVisibility = scope(shareGear, gearVisibility)
        runningPRsVisibility = scope(shareRunningPRs, runningPRsVisibility)
        strengthPRsVisibility = scope(shareStrengthPRs, strengthPRsVisibility)
        // Training focus has its own audience picker, not a sharing toggle.
        if profileVisibility == "private" { trainingFocusVisibility = "private" }
        else if profileVisibility == "friends" && trainingFocusVisibility == "public" {
            trainingFocusVisibility = "friends"
        }
    }
}


/// Review names are scoped to the original workout and account, not the plan.
enum ATHLTHCompletedWorkoutNames {
    private static let key = "completedWorkoutReviewNames"
    static func clean(_ name: String) -> String? {
        let value = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        return value.isEmpty ? nil : value
    }
    static func name(for workoutID: UUID, userID: UUID) -> String? {
        let names = AccountLocalStorage.read([String: String].self, name: key, userID: userID) ?? [:]
        return names[workoutID.uuidString]
    }
    static func save(_ name: String, for workoutID: UUID, userID: UUID) {
        guard let clean = clean(name) else { return }
        var names = AccountLocalStorage.read([String: String].self, name: key, userID: userID) ?? [:]
        names[workoutID.uuidString] = clean
        try? AccountLocalStorage.writeChecked(names, name: key, userID: userID)
    }
}
