import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHDirectMessageDeliveryTests: XCTestCase {
    private func message(id: UUID = UUID()) -> DirectMessageInsert {
        DirectMessageInsert(id: id, conversationID: UUID(), senderID: UUID(),
            recipientID: UUID(), body: "Hei", attachmentKind: nil,
            attachmentTitle: nil, attachmentSubtitle: nil, attachmentPayload: nil,
            shareVersion: 1, sourceObjectID: nil, sourceOwnerID: nil)
    }

    func testAuthoritativeCancellationOverridesAcceptedInvitation() {
        let past = Date(timeIntervalSince1970: 100)
        let now = Date(timeIntervalSince1970: 200)
        typealias State = PlannedWorkoutInvitationPresentationState
        XCTAssertEqual(State.resolve(start: past, decision: .accepted, organizerCancelled: false,
            snapshotCancelled: true, now: now), .cancelled)
        XCTAssertEqual(State.resolve(start: past, decision: .accepted, organizerCancelled: false,
            roomPhase: .cancelled, now: now), .cancelled)
        XCTAssertEqual(State.resolve(start: past, decision: .accepted, organizerCancelled: false,
            roomPhase: .completed, now: now), .accepted)
        XCTAssertEqual(State.resolve(start: past, decision: .accepted, organizerCancelled: false,
            now: now), .accepted)
        XCTAssertFalse(State.resolve(start: past, decision: .accepted, organizerCancelled: false,
            roomPhase: .cancelled, now: now).canRespond)
    }

    func testExplicitRetryIDIsEncodedInInsert() throws {
        let id = UUID()
        let insert = message(id: id)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(insert)) as? [String: Any])
        XCTAssertEqual((json["id"] as? String).flatMap(UUID.init(uuidString:)), id)
        XCTAssertEqual((json["conversation_id"] as? String).flatMap(UUID.init(uuidString:)), insert.conversationID)
        XCTAssertEqual((json["sender_id"] as? String).flatMap(UUID.init(uuidString:)), insert.senderID)
        XCTAssertEqual((json["recipient_id"] as? String).flatMap(UUID.init(uuidString:)), insert.recipientID)
        XCTAssertEqual(json["body"] as? String, "Hei")
    }

    func testPushInvalidatesOnlyTheExactAccountAndConversation() {
        let owner = UUID(), thread = UUID()
        var payload: [AnyHashable: Any] = [
            "athlth_entity_type": "direct_conversation",
            "athlth_recipient_id": owner.uuidString.lowercased(),
            "athlth_entity_id": thread.uuidString
        ]
        XCTAssertTrue(ATHLTHDirectMessageRefreshPolicy.matches(payload, owner: owner, conversation: thread))
        XCTAssertFalse(ATHLTHDirectMessageRefreshPolicy.matches(payload, owner: UUID(), conversation: thread))
        XCTAssertFalse(ATHLTHDirectMessageRefreshPolicy.matches(payload, owner: owner, conversation: UUID()))
        payload["athlth_entity_type"] = "community_group"
        XCTAssertFalse(ATHLTHDirectMessageRefreshPolicy.matches(payload, owner: owner, conversation: thread))
        payload["athlth_entity_type"] = "direct_conversation"
        payload.removeValue(forKey: "athlth_recipient_id")
        XCTAssertFalse(ATHLTHDirectMessageRefreshPolicy.matches(payload, owner: owner, conversation: thread))
    }

    func testRealtimePollingFallbackIsImmediateOnDisconnect() {
        XCTAssertTrue(ATHLTHDirectMessageRefreshPolicy.shouldPoll(realtimeConnected: false, elapsed: 0))
        XCTAssertFalse(ATHLTHDirectMessageRefreshPolicy.shouldPoll(realtimeConnected: true, elapsed: 4))
        XCTAssertFalse(ATHLTHDirectMessageRefreshPolicy.shouldPoll(realtimeConnected: true, elapsed: 15.9))
        XCTAssertTrue(ATHLTHDirectMessageRefreshPolicy.shouldPoll(realtimeConnected: true, elapsed: 16))
        XCTAssertTrue(ATHLTHDirectMessageRefreshPolicy.shouldPoll(realtimeConnected: true, elapsed: -1))
        XCTAssertTrue(ATHLTHDirectMessageRefreshPolicy.shouldPoll(realtimeConnected: true, elapsed: .nan))
    }

    func testInboxProjectionPreservesUnreadAndRequestRules() {
        let owner = UUID(), friend = UUID(), accepted = UUID(), pending = UUID()
        let now = Date()
        func thread(_ id: UUID, status: DirectMessageRequestStatus) -> DirectConversationRecord {
            DirectConversationRecord(id: id, userA: owner, userB: friend, createdAt: now,
                updatedAt: now, lastMessageAt: now, requestStatus: status,
                requestedBy: friend, respondedAt: nil)
        }
        func row(_ thread: UUID, offset: Double, read: Bool = false, deleted: Bool = false, outgoing: Bool = false) -> DirectMessageRecord {
            DirectMessageRecord(id: UUID(), conversationID: thread,
                senderID: outgoing ? owner : friend, recipientID: outgoing ? friend : owner,
                body: "Fixture", attachmentKindRaw: nil, attachmentTitle: nil,
                attachmentSubtitle: nil, attachmentPayload: nil, shareVersion: 1,
                sourceObjectID: nil, sourceOwnerID: nil, createdAt: now.addingTimeInterval(offset),
                readAt: read ? now : nil, deletedAt: deleted ? now : nil)
        }
        let latest = row(accepted, offset: 4, outgoing: true)
        let projection = ATHLTHInboxProjection(owner: owner,
            conversations: [thread(accepted, status: .accepted), thread(pending, status: .pending)],
            messages: [row(accepted, offset: 1), row(accepted, offset: 2, read: true),
                       row(accepted, offset: 6, deleted: true), latest, row(pending, offset: 3)])
        XCTAssertEqual(projection.unreadCount, 1)
        XCTAssertEqual(projection.unreadByConversation[pending], 1)
        XCTAssertEqual(projection.latestByConversation[accepted]?.id, latest.id)
        XCTAssertEqual(projection.requestCount, 1)
        XCTAssertEqual(projection.incoming.map(\.id), [pending])
        XCTAssertTrue(projection.outgoing.isEmpty)
    }

    func testThreadStartsWith25ItemsAndExpandsInPages() {
        XCTAssertEqual(ATHLTHDirectMessageDisplayPolicy.visibleCount(requested: 25, available: 300), 25)
        XCTAssertEqual(ATHLTHDirectMessageDisplayPolicy.visibleCount(requested: 25, available: 12), 12)
        XCTAssertEqual(ATHLTHDirectMessageDisplayPolicy.nextCount(after: 25), 50)
        XCTAssertEqual(ATHLTHDirectMessageDisplayPolicy.visibleCount(requested: 50, available: 300), 50)
    }

    func testNewMessageDoesNotInterruptReadingOlderHistory() {
        XCTAssertFalse(ATHLTHDirectMessageDisplayPolicy.shouldFollowLatest(wasNearBottom: false, ownSend: false))
        XCTAssertTrue(ATHLTHDirectMessageDisplayPolicy.shouldFollowLatest(wasNearBottom: true, ownSend: false))
        XCTAssertTrue(ATHLTHDirectMessageDisplayPolicy.shouldFollowLatest(wasNearBottom: false, ownSend: true))
    }

    func testInboxOnlyHydratesWorkoutReconciliationPayloads() {
        func row(_ kind: String?, version: Int, deleted: Bool = false) -> DirectMessageRecord {
            DirectMessageRecord(id: UUID(), conversationID: UUID(), senderID: UUID(),
                recipientID: UUID(), body: "Preview", attachmentKindRaw: kind,
                attachmentTitle: nil, attachmentSubtitle: nil, attachmentPayload: nil,
                shareVersion: version, sourceObjectID: nil, sourceOwnerID: nil,
                createdAt: Date(), readAt: nil, deletedAt: deleted ? Date() : nil)
        }
        for version in [2, 5, 6] {
            XCTAssertTrue(ATHLTHInboxPayloadPolicy.requiresPayload(row(MessageShareKind.workout.rawValue, version: version)))
        }
        XCTAssertFalse(ATHLTHInboxPayloadPolicy.requiresPayload(row(nil, version: 1)))
        XCTAssertFalse(ATHLTHInboxPayloadPolicy.requiresPayload(row(MessageShareKind.workout.rawValue, version: 1)))
        XCTAssertFalse(ATHLTHInboxPayloadPolicy.requiresPayload(row(MessageShareKind.challenge.rawValue, version: 2)))
        XCTAssertFalse(ATHLTHInboxPayloadPolicy.requiresPayload(row(MessageShareKind.workout.rawValue, version: 6, deleted: true)))
    }

    func testInboxAvatarsReusePixelBucketsWithoutUndersampling() {
        XCTAssertEqual(ATHLTHAvatarPixelPolicy.pixels(points: 56, scale: 3), 192)
        XCTAssertEqual(ATHLTHAvatarPixelPolicy.pixels(points: 58, scale: 3), 192)
        XCTAssertEqual(ATHLTHAvatarPixelPolicy.pixels(points: 60, scale: 3), 192)
        XCTAssertEqual(ATHLTHAvatarPixelPolicy.pixels(points: 60, scale: 2), 160)
        XCTAssertGreaterThanOrEqual(ATHLTHAvatarPixelPolicy.pixels(points: 96, scale: 3), 288)
    }

    func testIndependentMessageInsertsDoNotShareIdentity() {
        XCTAssertNotEqual(message().id, message().id)
    }
}


final class ATHLTHDirectMessagePresentationTests: XCTestCase {
    private func row(sender: UUID, recipient: UUID, thread: UUID, at: Date,
                     kind: String? = nil, version: Int = 1, source: UUID? = nil,
                     payload: String? = nil) -> DirectMessageRecord {
        DirectMessageRecord(id: UUID(), conversationID: thread, senderID: sender, recipientID: recipient,
            body: kind == nil ? "Hei" : nil, attachmentKindRaw: kind, attachmentTitle: nil,
            attachmentSubtitle: nil, attachmentPayload: payload, shareVersion: version,
            sourceObjectID: source, sourceOwnerID: nil, createdAt: at, readAt: nil, deletedAt: nil)
    }

    func testTextGroupsNeverCrossSenderOrTimeWindow() {
        let a = UUID(), b = UUID(), thread = UUID(), now = Date()
        let first = row(sender: a, recipient: b, thread: thread, at: now)
        XCTAssertTrue(ATHLTHDirectMessagePresentationPolicy.groups(first, row(sender: a, recipient: b, thread: thread, at: now.addingTimeInterval(30))))
        XCTAssertFalse(ATHLTHDirectMessagePresentationPolicy.groups(first, row(sender: b, recipient: a, thread: thread, at: now.addingTimeInterval(30))))
        XCTAssertFalse(ATHLTHDirectMessagePresentationPolicy.groups(first, row(sender: a, recipient: b, thread: thread, at: now.addingTimeInterval(181))))
        XCTAssertFalse(ATHLTHDirectMessagePresentationPolicy.groups(first, row(sender: a, recipient: b, thread: thread, at: now, kind: "workout")))
    }

    func testOrphanInvitationResponseRemainsVisible() throws {
        let a = UUID(), b = UUID(), source = UUID(), thread = UUID(), now = Date()
        let data = try JSONEncoder().encode(PlannedWorkoutInviteResponse(sourceWorkoutID: source, decision: .accepted))
        let response = row(sender: b, recipient: a, thread: thread, at: now, kind: "workout", version: 3,
            source: source, payload: String(decoding: data, as: UTF8.self))
        XCTAssertEqual(ATHLTHDirectMessagePresentationPolicy.visibleMessages([response]), [response])
    }

    func testReplyReferenceOnlyResolvesInsideSameConversation() {
        let a = UUID(), b = UUID(), thread = UUID(), now = Date()
        let original = row(sender: a, recipient: b, thread: thread, at: now)
        let reply = row(sender: b, recipient: a, thread: thread,
            at: now.addingTimeInterval(1), version: 2, source: original.id)
        XCTAssertEqual(reply.replyTargetID, original.id)
        XCTAssertEqual(ATHLTHDirectMessagePresentationPolicy.resolvedReply(reply, original: original), original)
        XCTAssertNil(ATHLTHDirectMessagePresentationPolicy.resolvedReply(reply, original: nil))
        let otherThread = row(sender: b, recipient: a, thread: UUID(),
            at: now.addingTimeInterval(1), version: 2, source: original.id)
        XCTAssertNil(ATHLTHDirectMessagePresentationPolicy.resolvedReply(otherThread, original: original))
        let attachment = row(sender: b, recipient: a, thread: thread,
            at: now.addingTimeInterval(1), kind: "workout", version: 2, source: original.id)
        XCTAssertNil(attachment.replyTargetID)
        XCTAssertFalse(ATHLTHDirectMessagePresentationPolicy.groups(original, reply))
    }


    func testReplyGestureRejectsVerticalDiagonalAndLeftPansBeforeRecognition() {
        let policy = ATHLTHDirectMessagePresentationPolicy.self
        XCTAssertFalse(policy.canBeginReplyPan(x: 0, y: 500))
        XCTAssertFalse(policy.canBeginReplyPan(x: 120, y: 500))
        XCTAssertFalse(policy.canBeginReplyPan(x: 120, y: 100))
        XCTAssertFalse(policy.canBeginReplyPan(x: -300, y: 0))
        XCTAssertFalse(policy.canBeginReplyPan(x: .infinity, y: 0))
        XCTAssertTrue(policy.canBeginReplyPan(x: 300, y: 30))
        XCTAssertFalse(policy.shouldCommitReplyPan(x: 50, y: 0))
        XCTAssertFalse(policy.shouldCommitReplyPan(x: 90, y: 30))
        XCTAssertTrue(policy.shouldCommitReplyPan(x: 90, y: 12))
    }

    func testPlainMessageDoesNotTriggerWorkoutReconciliation() {
        let a = UUID(), b = UUID(), thread = UUID(), now = Date()
        let first = row(sender: a, recipient: b, thread: thread, at: now)
        let second = row(sender: b, recipient: a, thread: thread, at: now.addingTimeInterval(1))
        let workout = row(sender: a, recipient: b, thread: thread, at: now, kind: "workout", version: 2)
        XCTAssertFalse(ATHLTHDirectMessagePresentationPolicy.workoutEventsChanged([first, workout], [first, workout, second]))
        XCTAssertTrue(ATHLTHDirectMessagePresentationPolicy.workoutEventsChanged([first], [first, workout]))
        XCTAssertTrue(ATHLTHDirectMessagePresentationPolicy.workoutEventsChanged([first, workout], [first]))
    }


    func testIncomingUpdatesDoNotTakeOverAnActiveScroll() {
        let policy = ATHLTHDirectMessagePresentationPolicy.self
        XCTAssertFalse(policy.shouldFollowDuringUpdate(nearBottom: true, ownSend: false, scrolling: true))
        XCTAssertFalse(policy.shouldFollowDuringUpdate(nearBottom: false, ownSend: false, scrolling: false))
        XCTAssertTrue(policy.shouldFollowDuringUpdate(nearBottom: true, ownSend: false, scrolling: false))
        XCTAssertTrue(policy.shouldFollowDuringUpdate(nearBottom: false, ownSend: true, scrolling: true))
    }

    func testTextUpdatesLeaveExistingTrainingCardProjectionValid() {
        let a = UUID(), b = UUID(), thread = UUID(), now = Date()
        let message = row(sender: a, recipient: b, thread: thread, at: now)
        let workout = row(sender: a, recipient: b, thread: thread, at: now, kind: "workout", version: 2)
        let proposal = row(sender: b, recipient: a, thread: thread, at: now, kind: "challenge", version: 3)
        XCTAssertFalse(ATHLTHDirectMessagePresentationPolicy.cardEventsChanged([workout], [message, workout]))
        XCTAssertTrue(ATHLTHDirectMessagePresentationPolicy.cardEventsChanged([workout], [workout, proposal]))
    }


    func testCachedConversationRequiresAcceptedMatchingParticipantsAndContent() {
        let a = UUID(), b = UUID(), now = Date()
        func thread(_ status: DirectMessageRequestStatus) -> DirectConversationRecord {
            DirectConversationRecord(id: UUID(), userA: a, userB: b, createdAt: now,
                updatedAt: now, lastMessageAt: now, requestStatus: status, requestedBy: a, respondedAt: now)
        }
        let policy = ATHLTHDirectMessagePresentationPolicy.self
        XCTAssertTrue(policy.canOpenCachedConversation(thread(.accepted), owner: a, friend: b, hasMessages: true))
        XCTAssertFalse(policy.canOpenCachedConversation(thread(.pending), owner: a, friend: b, hasMessages: true))
        XCTAssertFalse(policy.canOpenCachedConversation(thread(.accepted), owner: a, friend: b, hasMessages: false))
        XCTAssertFalse(policy.canOpenCachedConversation(thread(.accepted), owner: UUID(), friend: b, hasMessages: true))
    }


    func testReactionProjectionDoesNotMergeReactedMessages() {
        let a = UUID(), b = UUID(), thread = UUID(), now = Date()
        var message = row(sender: a, recipient: b, thread: thread, at: now)
        let next = row(sender: a, recipient: b, thread: thread, at: now.addingTimeInterval(2))
        XCTAssertTrue(message.supportsReactions)
        message.reactions = [.init(userID: b, emoji: DirectMessageReaction.strength.rawValue)]
        XCTAssertEqual(message.reaction(for: b), .strength)
        XCTAssertNil(message.reaction(for: a))
        XCTAssertFalse(ATHLTHDirectMessagePresentationPolicy.groups(message, next))
        XCTAssertFalse(ATHLTHDirectMessagePresentationPolicy.cardEventsChanged([message], [next]))
        XCTAssertFalse(row(sender: a, recipient: b, thread: thread, at: now, kind: "workout", version: 3).supportsReactions)
    }

}
