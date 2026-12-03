import XCTest
@testable import ATHLTH

final class HomeSocialWorkoutIdentityTests: XCTestCase {
    private func item(
        owner: UUID,
        eventKey: String?,
        metadata: [String: String]?,
        kind: String = "workout"
    ) -> SocialFeedItem {
        let activity = SocialActivityRecord(
            id: UUID(),
            actorID: owner,
            kind: kind,
            title: "Styrke",
            subtitle: nil,
            metadata: metadata,
            visibility: "friends",
            eventKey: eventKey,
            workoutSessionID: nil,
            createdAt: Date()
        )
        let profile = SocialProfileCard(
            userID: owner,
            username: nil,
            displayName: "Athlete",
            bio: nil,
            avatarURL: nil,
            profileVisibility: "public",
            createdAt: nil,
            updatedAt: nil
        )
        return SocialFeedItem(
            activity: activity, actor: profile, reactions: []
        )
    }

    func testOwnFeedIndexPreservesFirstMatchAndAccountIsolation() {
        let owner = UUID(), other = UUID(), healthID = UUID(), logID = UUID()
        let ids = HomeSocialWorkoutIdentity.allIDs(
            visibleWorkoutID: healthID, originalStrengthID: logID, originalPhoneID: nil)
        let feed = [
            item(owner: other, eventKey: "workout-\(healthID)", metadata: nil),
            item(owner: owner, eventKey: "workout-\(healthID)", metadata: nil, kind: "challenge"),
            item(owner: owner, eventKey: "strength-workout-\(logID)", metadata: nil),
            item(owner: owner, eventKey: nil, metadata: ["workout_id": healthID.uuidString])
        ]
        let index = HomeSocialWorkoutIdentity.Index(feed: feed, ownerID: owner)
        XCTAssertEqual(index.first(matching: ids, in: feed)?.id, feed[2].id)
        XCTAssertEqual(index.first(matching: ids, in: feed)?.id, feed.first {
            HomeSocialWorkoutIdentity.matches(item: $0, ownerID: owner, workoutIDs: ids)
        }?.id)
        XCTAssertNil(HomeSocialWorkoutIdentity.Index(feed: feed, ownerID: nil).first(matching: ids, in: feed))
        XCTAssertNil(index.first(matching: [UUID().uuidString.lowercased()], in: feed))
    }

    func testPublishedStrengthUsesOriginalLogIdEvenWithHealthKitID() {
        let owner = UUID(), healthID = UUID(), logID = UUID()
        let ids = HomeSocialWorkoutIdentity.allIDs(
            visibleWorkoutID: healthID,
            originalStrengthID: logID,
            originalPhoneID: nil
        )
        let post = item(owner: owner,
                        eventKey: "strength-workout-\(logID.uuidString)",
                        metadata: ["workout_id": logID.uuidString])
        XCTAssertTrue(HomeSocialWorkoutIdentity.matches(
            item: post, ownerID: owner, workoutIDs: ids
        ))
    }

    func testWatchAndPhonePublicationRemainLikable() {
        let owner = UUID(), healthID = UUID(), phoneID = UUID()
        let ids = HomeSocialWorkoutIdentity.allIDs(
            visibleWorkoutID: healthID,
            originalStrengthID: nil,
            originalPhoneID: phoneID
        )
        let post = item(
            owner: owner, eventKey: "workout-\(phoneID.uuidString)",
            metadata: nil
        )
        XCTAssertTrue(HomeSocialWorkoutIdentity.matches(
            item: post, ownerID: owner, workoutIDs: ids
        ))
    }

    func testDifferentUserAndUnrelatedPostsNeverMatch() {
        let owner = UUID(), otherOwner = UUID(), workoutID = UUID()
        let ids = HomeSocialWorkoutIdentity.allIDs(
            visibleWorkoutID: workoutID,
            originalStrengthID: nil,
            originalPhoneID: nil
        )
        let wrongOwner = item(
            owner: otherOwner,
            eventKey: "workout-\(workoutID.uuidString)",
            metadata: ["workout_id": workoutID.uuidString]
        )
        XCTAssertFalse(HomeSocialWorkoutIdentity.matches(
            item: wrongOwner, ownerID: owner, workoutIDs: ids
        ))
        let unrelated = item(
            owner: owner, eventKey: "workout-\(UUID().uuidString)",
            metadata: nil
        )
        XCTAssertFalse(HomeSocialWorkoutIdentity.matches(
            item: unrelated, ownerID: owner, workoutIDs: ids
        ))
        let nonWorkout = item(
            owner: owner, eventKey: "workout-\(workoutID.uuidString)",
            metadata: nil, kind: "challenge"
        )
        XCTAssertFalse(HomeSocialWorkoutIdentity.matches(
            item: nonWorkout, ownerID: owner, workoutIDs: ids
        ))
    }

    func testHomeFriendStripRequiresMutualFollow() {
        let friend = UUID(), followerOnly = UUID(), followingOnly = UUID()
        let result = ATHLTHHomeFriendsEligibility.mutualIDs(
            followers: [friend, followerOnly],
            following: [friend, followingOnly],
            blocked: [],
            muted: []
        )
        XCTAssertEqual(result, [friend])
    }

    func testMutedAndBlockedFriendsNeverEnterHomeStrip() {
        let visible = UUID(), blocked = UUID(), muted = UUID()
        let all = Set([visible, blocked, muted])
        let result = ATHLTHHomeFriendsEligibility.mutualIDs(
            followers: all,
            following: all,
            blocked: [blocked],
            muted: [muted]
        )
        XCTAssertEqual(result, [visible])
    }

    func testOfflineMutualFriendRemainsEligibleForHome() {
        // Online/training status is intentionally not an eligibility input.
        let friend = UUID()
        XCTAssertEqual(
            ATHLTHHomeFriendsEligibility.mutualIDs(
                followers: [friend],
                following: [friend],
                blocked: [],
                muted: []
            ),
            [friend]
        )
    }

    func testGenericSportFeedTitleUsesLocalizedSportLabel() {
        let metadata = ["kind": "other", "activity_subtype": "sports"]
        XCTAssertTrue(ATHLTHSportCategory.isSport(metadata: metadata))
        XCTAssertEqual(
            ATHLTHSportCategory.feedTitle("Workout", metadata: metadata),
            ATHLTHSportCategory.title(from: metadata)
        )
    }

    func testSportCategoryWinsOverLegacyGenericTitle() {
        let metadata = ["kind": "other", "sport_category": "cageball"]
        XCTAssertTrue(ATHLTHSportCategory.isSport(metadata: metadata))
        XCTAssertEqual(ATHLTHSportCategory.feedTitle("Workout", metadata: metadata), "Cageball")
    }

    func testFreeWorkoutIsNotAutomaticallyClassifiedAsSport() {
        let metadata = ["kind": "other"]
        XCTAssertFalse(ATHLTHSportCategory.isSport(metadata: metadata))
        XCTAssertEqual(ATHLTHSportCategory.feedTitle("Workout", metadata: metadata), "Workout")
    }

    func testCustomSportTitleIsPreserved() {
        let metadata = ["activity_subtype": "sports", "sport_category": "football",
                        "custom_workout_title": "Sunday match"]
        XCTAssertEqual(ATHLTHSportCategory.feedTitle("Workout", metadata: metadata), "Sunday match")
    }

}
