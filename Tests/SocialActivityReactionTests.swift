import Foundation
import XCTest
@testable import ATHLTH

final class SocialActivityReactionTests: XCTestCase {
    func testWatchClockExitCannotCancelAnotherRoomOrWorkout() throws {
        let owner = UUID(), workout = UUID(), room = UUID(), id = UUID(), now = Date()
        let started = now.addingTimeInterval(-120)
        let clock = WatchSharedClockNotice(ownerID: owner, workoutID: workout,
            startedAt: started, sentAt: now, clockID: id, startAt: now.addingTimeInterval(-8),
            endAt: now.addingTimeInterval(52), title: "Round", roomID: room)
        let request = WatchSharedClockExitRequest(ownerID: owner, workoutID: workout,
            roomID: room, clockID: id, sentAt: now)
        XCTAssertTrue(request.matches(clock, owner: owner, workout: workout, start: started, now: now))
        XCTAssertFalse(request.matches(clock, owner: UUID(), workout: workout, start: started, now: now))
        XCTAssertFalse(request.matches(clock, owner: owner, workout: UUID(), start: started, now: now))
        XCTAssertFalse(request.matches(clock, owner: owner, workout: workout, start: started, now: now.addingTimeInterval(11)))
        var otherRoom = clock
        otherRoom.roomID = UUID()
        XCTAssertFalse(request.matches(otherRoom, owner: owner, workout: workout, start: started, now: now))
        XCTAssertThrowsError(try JSONDecoder().decode(WatchSharedClockNotice.self, from: JSONEncoder().encode(request)))
    }

    func testSharedClockLeaseExpiresAndCannotCrossRecordingIdentity() {
        let owner = UUID(), workout = UUID(), now = Date()
        let started = now.addingTimeInterval(-120)
        let clock = WatchSharedClockNotice(ownerID: owner, workoutID: workout,
            startedAt: started, sentAt: now, clockID: UUID(),
            startAt: now.addingTimeInterval(8), endAt: now.addingTimeInterval(68), title: "Round")
        XCTAssertTrue(clock.matches(owner: owner, workout: workout, start: started, now: now))
        XCTAssertFalse(clock.matches(owner: owner, workout: UUID(), start: started, now: now))
        XCTAssertTrue(clock.visible(at: now.addingTimeInterval(20)))
        XCTAssertFalse(clock.visible(at: now.addingTimeInterval(26)))
        let cancelled = WatchSharedClockNotice(ownerID: owner, workoutID: workout,
            startedAt: started, sentAt: now, clockID: nil, startAt: nil, endAt: nil, title: nil)
        XCTAssertTrue(cancelled.matches(owner: owner, workout: workout, start: started, now: now))
        XCTAssertFalse(cancelled.visible(at: now))
        let reaction = WatchSharedReactionNotice(id: UUID(), ownerID: owner,
            workoutID: workout, startedAt: started, sentAt: now, emoji: "🔥")
        XCTAssertThrowsError(try JSONDecoder().decode(WatchSharedClockNotice.self, from: JSONEncoder().encode(reaction)))
    }

    func testWatchReactionNoticeIsBoundToFreshOriginalRecording() {
        let owner = UUID(), workout = UUID(), now = Date()
        let started = now.addingTimeInterval(-300)
        let notice = WatchSharedReactionNotice(id: UUID(), ownerID: owner,
            workoutID: workout, startedAt: started, sentAt: now, emoji: "👍")
        XCTAssertTrue(notice.matches(owner: owner, workout: workout, start: started, now: now))
        XCTAssertFalse(notice.matches(owner: UUID(), workout: workout, start: started, now: now))
        XCTAssertFalse(notice.matches(owner: owner, workout: UUID(), start: started, now: now))
        XCTAssertFalse(notice.matches(owner: owner, workout: workout, start: started.addingTimeInterval(6), now: now))
        XCTAssertFalse(notice.matches(owner: owner, workout: workout, start: started, now: now.addingTimeInterval(11)))
        let malformed = WatchSharedReactionNotice(id: UUID(), ownerID: owner, workoutID: workout,
            startedAt: started, sentAt: now, emoji: "not a reaction")
        XCTAssertFalse(malformed.matches(owner: owner, workout: workout, start: started, now: now))
    }

    private func feedItem(_ kind: String) -> SocialFeedItem {
        let ownerID = UUID()
        return SocialFeedItem(
            activity: SocialActivityRecord(
                id: UUID(),
                actorID: ownerID,
                kind: "workout",
                title: kind + " workout",
                subtitle: nil,
                metadata: ["kind": kind],
                visibility: "public",
                eventKey: nil,
                workoutSessionID: nil,
                createdAt: Date()
            ),
            actor: SocialProfileCard(
                userID: ownerID,
                username: nil,
                displayName: "Athlete",
                bio: nil,
                avatarURL: nil,
                profileVisibility: "public",
                createdAt: nil,
                updatedAt: nil
            ),
            reactions: []
        )
    }

    func testLikeUnlikeAndSwitchWorksForEveryWorkoutKind() {
        let kinds = [
            "Running", "Strength", "Walking", "Cycling",
            "Treadmill", "Yoga", "HIIT", "Other"
        ]
        let reactor = UUID()
        for kind in kinds {
            let original = feedItem(kind)
            let liked = original.replacingReaction(
                from: reactor, with: .heart
            )
            XCTAssertEqual(liked.reactions.count, 1, kind)
            XCTAssertEqual(liked.reactions.first?.userID, reactor)
            XCTAssertEqual(liked.reactions.first?.reaction, .heart)
            XCTAssertEqual(liked.id, original.id)

            let switched = liked.replacingReaction(
                from: reactor, with: .fire
            )
            XCTAssertEqual(switched.reactions.count, 1, kind)
            XCTAssertEqual(switched.reactions.first?.reaction, .fire)

            let unliked = switched.replacingReaction(
                from: reactor, with: nil
            )
            XCTAssertTrue(unliked.reactions.isEmpty, kind)
        }
    }

    func testAnotherAthletesLikeRemainsWhenSwitching() {
        let first = UUID()
        let second = UUID()
        let original = feedItem("Strength")
        let both = original
            .replacingReaction(from: first, with: .heart)
            .replacingReaction(from: second, with: .heart)
        XCTAssertEqual(both.reactions.count, 2)

        let updated = both.replacingReaction(from: first, with: nil)
        XCTAssertEqual(updated.reactions.count, 1)
        XCTAssertEqual(updated.reactions.first?.userID, second)
    }
}
