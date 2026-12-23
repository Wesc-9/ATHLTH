import Foundation

enum MessageShareKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case workout
    case trainingPlan = "training_plan"
    case exercise
    case runningWorkout = "running_workout"
    case route
    case challenge
    case marketplace

    var id: String { rawValue }

    var title: String {
        switch self {
        case .workout: return ATHLTHLocalization.choose(english: "Workout", norwegian: "Økt")
        case .trainingPlan: return ATHLTHLocalization.choose(english: "Training Plan", norwegian: "Treningsplan")
        case .exercise: return ATHLTHLocalization.choose(english: "Exercise", norwegian: "Øvelse")
        case .runningWorkout: return ATHLTHLocalization.choose(english: "Running Workout", norwegian: "Løpeøkt")
        case .route: return ATHLTHLocalization.choose(english: "Route", norwegian: "Rute")
        case .challenge: return ATHLTHLocalization.choose(english: "Challenge", norwegian: "Utfordring")
        case .marketplace: return ATHLTHLocalization.choose(english: "Marketplace", norwegian: "Markedsplass")
        }
    }

    var localizedTitle: String {
        switch self {
        case .workout:
            return ATHLTHLocalization.choose(english: "Workout", norwegian: "Økt")
        case .trainingPlan:
            return ATHLTHLocalization.choose(english: "Training Plan", norwegian: "Treningsplan")
        case .exercise:
            return ATHLTHLocalization.choose(english: "Exercise", norwegian: "Øvelse")
        case .runningWorkout:
            return ATHLTHLocalization.choose(english: "Running Workout", norwegian: "Løpeøkt")
        case .route:
            return ATHLTHLocalization.choose(english: "Route", norwegian: "Rute")
        case .challenge:
            return ATHLTHLocalization.choose(english: "Challenge", norwegian: "Utfordring")
        case .marketplace:
            return ATHLTHLocalization.choose(english: "Marketplace", norwegian: "Markedsplass")
        }
    }

    var systemImage: String {
        switch self {
        case .workout: return "dumbbell.fill"
        case .trainingPlan: return "calendar"
        case .exercise: return "figure.strengthtraining.traditional"
        case .runningWorkout: return "figure.run"
        case .route: return "map.fill"
        case .challenge: return "bolt.fill"
        case .marketplace: return "storefront"
        }
    }
}

enum DirectMessageRequestStatus: String, Codable, Hashable {
    case pending
    case accepted
    case declined
}

struct DirectConversationRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let userA: UUID
    let userB: UUID
    let createdAt: Date
    let updatedAt: Date
    let lastMessageAt: Date?
    let requestStatus: DirectMessageRequestStatus
    let requestedBy: UUID?
    let respondedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case userA = "user_a"
        case userB = "user_b"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case lastMessageAt = "last_message_at"
        case requestStatus = "request_status"
        case requestedBy = "requested_by"
        case respondedAt = "responded_at"
    }

    func otherUserID(for currentUserID: UUID) -> UUID? {
        if userA == currentUserID { return userB }
        if userB == currentUserID { return userA }
        return nil
    }
}

enum DirectMessageReaction: String, Codable, CaseIterable, Hashable, Sendable {
    case heart = "❤️"
    case thumbsUp = "👍"
    case strength = "💪"
    case fire = "🔥"
    case laugh = "😂"
    case clap = "👏"

    var accessibilityTitle: String {
        switch self {
        case .heart: return ATHLTHLocalization.choose(english: "Heart", norwegian: "Hjerte")
        case .thumbsUp: return ATHLTHLocalization.choose(english: "Thumbs up", norwegian: "Tommel opp")
        case .strength: return ATHLTHLocalization.choose(english: "Strong", norwegian: "Sterkt")
        case .fire: return ATHLTHLocalization.choose(english: "Fire", norwegian: "Flamme")
        case .laugh: return ATHLTHLocalization.choose(english: "Laugh", norwegian: "Latter")
        case .clap: return ATHLTHLocalization.choose(english: "Applause", norwegian: "Applaus")
        }
    }
}

struct DirectMessageReactionRecord: Codable, Hashable, Sendable {
    let userID: UUID
    let emoji: String

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case emoji
    }
}

struct DirectMessageRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let conversationID: UUID
    let senderID: UUID
    let recipientID: UUID
    let body: String?
    let attachmentKindRaw: String?
    let attachmentTitle: String?
    let attachmentSubtitle: String?
    let attachmentPayload: String?
    let shareVersion: Int
    let sourceObjectID: UUID?
    let sourceOwnerID: UUID?
    let createdAt: Date
    let readAt: Date?
    let deletedAt: Date?
    var reactions: [DirectMessageReactionRecord]? = nil

    enum CodingKeys: String, CodingKey {
        case id
        case conversationID = "conversation_id"
        case senderID = "sender_id"
        case recipientID = "recipient_id"
        case body
        case attachmentKindRaw = "attachment_kind"
        case attachmentTitle = "attachment_title"
        case attachmentSubtitle = "attachment_subtitle"
        case attachmentPayload = "attachment_payload"
        case shareVersion = "share_version"
        case sourceObjectID = "source_object_id"
        case sourceOwnerID = "source_owner_id"
        case createdAt = "created_at"
        case readAt = "read_at"
        case deletedAt = "deleted_at"
        case reactions
    }

    var supportsReactions: Bool {
        deletedAt == nil && (
            (attachmentKindRaw == nil && body?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ||
            (attachmentKind != nil && shareVersion == 1) ||
            (attachmentKind == .workout && shareVersion == 2)
        )
    }

    func reaction(for userID: UUID) -> DirectMessageReaction? {
        reactions?.first(where: { $0.userID == userID }).flatMap { DirectMessageReaction(rawValue: $0.emoji) }
    }

    /// Version 2 of an attachment-free message reserves sourceObjectID
    /// for the original message. Older clients still render ordinary text.
    /// Never use a reply reference as authority to fetch another conversation.
    var replyTargetID: UUID? {
        guard attachmentKindRaw == nil, shareVersion == 2,
              sourceOwnerID == nil, deletedAt == nil else { return nil }
        return sourceObjectID
    }

    var attachmentKind: MessageShareKind? {
        attachmentKindRaw.flatMap(MessageShareKind.init(rawValue:))
    }

    var hasAttachment: Bool {
        attachmentKind != nil && attachmentPayload != nil
    }

    func decodeSnapshot<T: Decodable>(_ type: T.Type) -> T? {
        guard let attachmentPayload,
              let data = attachmentPayload.data(using: .utf8)
        else {
            return nil
        }

        return try? JSONDecoder().decode(T.self, from: data)
    }
}

// Responses use the existing workout attachment type with shareVersion 3.
// This keeps the messaging backend and its allowed attachment types unchanged.
enum PlannedWorkoutInviteDecision: String, Codable, Hashable {
    case accepted
    case declined
}

/// A message is immutable, so a pending invitation whose scheduled workout
/// has already started is presented as cancelled on every device, including
/// for older conversations that have no explicit cancellation event.
/// An accepted/declined answer remains historical evidence of that decision.
enum PlannedWorkoutInvitationPresentationState: Equatable {
    case pending
    case accepted
    case declined
    case cancelled

    static func resolve(
        start: Date?,
        decision: PlannedWorkoutInviteDecision?,
        organizerCancelled: Bool,
        snapshotCancelled: Bool = false,
        roomPhase: SocialWorkoutExecutionPhase? = nil,
        now: Date = Date()
    ) -> Self {
        if organizerCancelled || snapshotCancelled || roomPhase == .cancelled { return .cancelled }
        switch decision {
        case .accepted: return .accepted
        case .declined: return .declined
        case .none:
            if let start, start <= now { return .cancelled }
            return .pending
        }
    }

    var canRespond: Bool { self == .pending }
}

/// A cancellation is terminal for a source/organizer/recipient tuple.
enum PlannedWorkoutWithdrawalPolicy {
    static func isOrganizerWorkout(_ workout: PlannedSession) -> Bool {
        workout.sharedSourceOwnerID == nil &&
            workout.invitedPartnerID != nil &&
            workout.trainTogetherMode != nil &&
            workout.cancelledAt == nil
    }

    static func latestDecision(
        in messages: [DirectMessageRecord], sourceID: UUID, organizerID: UUID, recipientID: UUID
    ) -> PlannedWorkoutInviteDecision? {
        messages.filter {
            $0.deletedAt == nil && $0.attachmentKind == .workout && $0.shareVersion == 3 &&
            $0.sourceObjectID == sourceID && $0.sourceOwnerID == organizerID &&
            $0.senderID == recipientID && $0.recipientID == organizerID
        }.sorted { $0.createdAt > $1.createdAt }.compactMap {
            $0.decodeSnapshot(PlannedWorkoutInviteResponse.self)
        }.first { $0.sourceWorkoutID == sourceID }?.decision
    }

    /// A scheduled start is not proof that an accepted athlete failed to arrive.
    /// Automatic expiry applies only to a shared-only, unapproved invitation.
    static func shouldCancelUnconfirmed(_ workout: PlannedSession,
        decision: PlannedWorkoutInviteDecision?, partnerApproved: Bool,
        pendingDate: Bool, now: Date = Date()) -> Bool {
        guard isOrganizerWorkout(workout), workout.trainTogetherAllowsSolo == false else { return false }
        if decision == .declined { return true }
        guard !partnerApproved, !pendingDate, let start = workout.scheduledStart else { return false }
        return start <= now
    }

    static func invitations(
        in messages: [DirectMessageRecord], sourceID: UUID, organizerID: UUID
    ) -> [DirectMessageRecord] {
        var seen = Set<UUID>()
        return messages.filter {
            $0.deletedAt == nil && $0.attachmentKind == .workout &&
            $0.shareVersion == 2 && $0.sourceObjectID == sourceID &&
            $0.sourceOwnerID == organizerID && $0.senderID == organizerID &&
            $0.recipientID != organizerID
        }.sorted { $0.createdAt > $1.createdAt }.filter {
            seen.insert($0.recipientID).inserted
        }
    }

    static func cancellation(
        in messages: [DirectMessageRecord], sourceID: UUID,
        organizerID: UUID, recipientID: UUID
    ) -> WorkoutInviteLifecycleUpdate? {
        messages.filter {
            $0.deletedAt == nil && $0.attachmentKind == .workout &&
            $0.shareVersion == 6 && $0.sourceObjectID == sourceID &&
            $0.sourceOwnerID == organizerID && $0.senderID == organizerID &&
            $0.recipientID == recipientID
        }.sorted { $0.createdAt > $1.createdAt }.compactMap {
            $0.decodeSnapshot(WorkoutInviteLifecycleUpdate.self)
        }.first {
            $0.sourceWorkoutID == sourceID && $0.organizerID == organizerID &&
            $0.kind == .cancelled
        }
    }
}

struct PlannedWorkoutInviteResponse: Codable, Hashable {
    let sourceWorkoutID: UUID
    let decision: PlannedWorkoutInviteDecision
}

/// Proposed challenge edits travel privately as version-2 challenge attachments.
/// The original challenge is not mutated until its creator approves.
struct ChallengeChangeProposal: Codable, Hashable, Identifiable {
    let id: UUID
    let challengerID: UUID
    let original: ATHLTHChallenge
    let proposed: ATHLTHChallenge
    let submittedAt: Date

    var challengeID: UUID { original.id }
    var hasChanges: Bool {
        original.title != proposed.title ||
        original.sport != proposed.sport ||
        original.rules != proposed.rules ||
        original.participants != proposed.participants
    }
}

struct ChallengeChangeProposalResponse: Codable, Hashable {
    let proposalID: UUID
    let challengeID: UUID
    let accepted: Bool
}

struct MessageShareDraft: Hashable {
    let kind: MessageShareKind
    let title: String
    let subtitle: String?
    let payload: String
    let sourceObjectID: UUID?
    let sourceOwnerID: UUID?
    let shareVersion: Int
    /// Friends-only exercises must never be sent through the normal
    /// first-contact message-request path.
    let requiresMutualFollow: Bool

    init<T: Encodable>(
        kind: MessageShareKind,
        title: String,
        subtitle: String? = nil,
        snapshot: T,
        sourceObjectID: UUID? = nil,
        sourceOwnerID: UUID? = nil,
        shareVersion: Int = 1,
        requiresMutualFollow: Bool = false
    ) throws {
        let data = try JSONEncoder().encode(snapshot)

        guard data.count <= 1_048_576 else {
            throw MessageShareError.snapshotTooLarge
        }

        guard let payload = String(data: data, encoding: .utf8) else {
            throw MessageShareError.encodingFailed
        }

        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.payload = payload
        self.sourceObjectID = sourceObjectID
        self.sourceOwnerID = sourceOwnerID
        self.shareVersion = shareVersion
        self.requiresMutualFollow = requiresMutualFollow
    }
}

enum MessageShareError: LocalizedError {
    case encodingFailed
    case snapshotTooLarge

    var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return ATHLTHLocalization.choose(english: "ATHLTH could not prepare this item for sharing.", norwegian: "ATHLTH kunne ikke klargjøre dette for deling.")
        case .snapshotTooLarge:
            return ATHLTHLocalization.choose(english: "This item is too large to send in a message. Try a shorter route or a smaller training plan.", norwegian: "Dette er for stort til å sendes i en melding. Prøv en kortere rute eller en mindre treningsplan.")
        }
    }
}

struct DirectConversationParams: Encodable {
    let otherUser: UUID

    enum CodingKeys: String, CodingKey {
        case otherUser = "other_user"
    }
}

struct DirectMessageInsert: Encodable {
    var id: UUID = UUID()
    let conversationID: UUID
    let senderID: UUID
    let recipientID: UUID
    let body: String?
    let attachmentKind: String?
    let attachmentTitle: String?
    let attachmentSubtitle: String?
    let attachmentPayload: String?
    let shareVersion: Int
    let sourceObjectID: UUID?
    let sourceOwnerID: UUID?

    enum CodingKeys: String, CodingKey {
        case id
        case conversationID = "conversation_id"
        case senderID = "sender_id"
        case recipientID = "recipient_id"
        case body
        case attachmentKind = "attachment_kind"
        case attachmentTitle = "attachment_title"
        case attachmentSubtitle = "attachment_subtitle"
        case attachmentPayload = "attachment_payload"
        case shareVersion = "share_version"
        case sourceObjectID = "source_object_id"
        case sourceOwnerID = "source_owner_id"
    }
}


struct DirectMessageRequestResponseParams: Encodable {
    let conversationID: UUID
    let acceptRequest: Bool

    enum CodingKeys: String, CodingKey {
        case conversationID = "conversation_id"
        case acceptRequest = "accept_request"
    }
}


/// Push is an invalidation hint only; authenticated REST is still the source
/// of truth for messages and private read receipts.
enum ATHLTHDirectMessageRefreshPolicy {
    /// Four-second loop remains for legacy/offline servers; a connected
    /// socket only needs a safety reconciliation every 16 seconds.
    static func shouldPoll(realtimeConnected: Bool, elapsed: TimeInterval) -> Bool {
        !realtimeConnected || !elapsed.isFinite || elapsed < 0 || elapsed >= 16
    }

    static func matches(_ payload: [AnyHashable: Any], owner: UUID, conversation: UUID) -> Bool {
        guard payload["athlth_entity_type"] as? String == "direct_conversation",
              let recipient = payload["athlth_recipient_id"] as? String,
              let entity = payload["athlth_entity_id"] as? String else { return false }
        return UUID(uuidString: recipient) == owner && UUID(uuidString: entity) == conversation
    }
}


enum ATHLTHDirectMessagePresentationPolicy {
    static func canOpenCachedConversation(_ conversation: DirectConversationRecord, owner: UUID, friend: UUID, hasMessages: Bool) -> Bool {
        hasMessages && owner != friend && conversation.requestStatus == .accepted &&
            conversation.otherUserID(for: owner) == friend
    }

    static func canBeginReplyPan(x: Double, y: Double) -> Bool {
        x.isFinite && y.isFinite && x > 0 && x > abs(y) * 2.2
    }

    static func shouldCommitReplyPan(x: Double, y: Double) -> Bool {
        canBeginReplyPan(x: x, y: y) && x >= 68 && abs(y) <= 24
    }

    static func shouldFollowDuringUpdate(nearBottom: Bool, ownSend: Bool, scrolling: Bool) -> Bool {
        ownSend || (nearBottom && !scrolling)
    }

    static func workoutEventsChanged(_ previous: [DirectMessageRecord], _ updated: [DirectMessageRecord]) -> Bool {
        let relevant: (DirectMessageRecord) -> Bool = {
            $0.attachmentKind == .workout && [2, 3, 5, 6].contains($0.shareVersion)
        }
        return signatures(previous, including: relevant) != signatures(updated, including: relevant)
    }

    static func cardEventsChanged(_ previous: [DirectMessageRecord], _ updated: [DirectMessageRecord]) -> Bool {
        let relevant: (DirectMessageRecord) -> Bool = {
            $0.attachmentKind == .workout || $0.attachmentKind == .challenge
        }
        return signatures(previous, including: relevant) != signatures(updated, including: relevant)
    }

    private static func signatures(_ messages: [DirectMessageRecord],
                                   including: (DirectMessageRecord) -> Bool) -> [CardEventSignature] {
        messages.compactMap { message in
            guard including(message) else { return nil }
            return CardEventSignature(id: message.id, conversation: message.conversationID,
                sender: message.senderID, recipient: message.recipientID, source: message.sourceObjectID,
                sourceOwner: message.sourceOwnerID, kind: message.attachmentKindRaw,
                version: message.shareVersion, createdAt: message.createdAt,
                deletedAt: message.deletedAt, payload: message.attachmentPayload)
        }
    }

    private struct CardEventSignature: Equatable {
        let id: UUID
        let conversation: UUID
        let sender: UUID
        let recipient: UUID
        let source: UUID?
        let sourceOwner: UUID?
        let kind: String?
        let version: Int
        let createdAt: Date
        let deletedAt: Date?
        let payload: String?
    }

    static func canReply(to original: DirectMessageRecord, conversation: UUID, owner: UUID, friend: UUID) -> Bool {
        original.conversationID == conversation && original.deletedAt == nil &&
            original.attachmentKindRaw == nil &&
            Set([original.senderID, original.recipientID]) == Set([owner, friend]) &&
            owner != friend &&
            original.body?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    static func resolvedReply(_ reply: DirectMessageRecord, original: DirectMessageRecord?) -> DirectMessageRecord? {
        guard let target = reply.replyTargetID, let original,
              target == original.id, target != reply.id,
              original.createdAt <= reply.createdAt,
              canReply(to: original, conversation: reply.conversationID,
                       owner: reply.senderID, friend: reply.recipientID) else { return nil }
        return original
    }

    static func replyExcerpt(_ original: DirectMessageRecord) -> String {
        String(ATHLTHSharedActivityReference.preview(original.body ?? "")
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").prefix(140))
    }

    static func canPinCompetition(_ challenge: ATHLTHChallenge, owner: UUID, friend: UUID, now: Date) -> Bool {
        guard owner != friend, [.invited, .upcoming].contains(challenge.status),
              challenge.rules.startsAt > now,
              challenge.rules.endsAt.map({ $0 > challenge.rules.startsAt }) ?? true else { return false }
        let eligible = challenge.participants.filter { $0.state == .accepted || $0.state == .creator || $0.state == .invited }
        guard challenge.creatorID == owner || challenge.creatorID == friend else { return false }
        let opponent = challenge.creatorID == owner ? friend : owner
        return eligible.contains { $0.userID == opponent && ($0.state == .accepted || $0.state == .invited) }
    }
    static func visibleMessages(_ messages: [DirectMessageRecord]) -> [DirectMessageRecord] {
        let originals = Dictionary(grouping: messages.filter {
            $0.deletedAt == nil && $0.attachmentKind == .workout && $0.shareVersion == 2 &&
            $0.sourceObjectID != nil && $0.decodeSnapshot(PlannedSession.self) != nil
        }, by: { $0.sourceObjectID })
        return messages.filter { event in
            guard event.deletedAt == nil, event.attachmentKind == .workout,
                  event.shareVersion == 3, let source = event.sourceObjectID,
                  let response = event.decodeSnapshot(PlannedWorkoutInviteResponse.self),
                  response.sourceWorkoutID == source else { return true }
            // Keep an orphan response visible until its original invitation is
            // loaded. Never collapse another sender's or conversation's event.
            return !(originals[source] ?? []).contains {
                $0.conversationID == event.conversationID &&
                $0.senderID == event.recipientID && $0.recipientID == event.senderID &&
                $0.createdAt <= event.createdAt
            }
        }
    }

    static func groups(_ first: DirectMessageRecord, _ second: DirectMessageRecord) -> Bool {
        first.senderID == second.senderID && first.conversationID == second.conversationID &&
        first.attachmentKindRaw == nil && second.attachmentKindRaw == nil &&
        first.replyTargetID == nil && second.replyTargetID == nil &&
        (first.reactions ?? []).isEmpty && (second.reactions ?? []).isEmpty &&
        first.deletedAt == nil && second.deletedAt == nil &&
        (first.readAt != nil) == (second.readAt != nil) &&
        Calendar.current.isDate(first.createdAt, inSameDayAs: second.createdAt) &&
        (0...180).contains(second.createdAt.timeIntervalSince(first.createdAt))
    }
}
