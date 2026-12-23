import Foundation
import XCTest
@testable import ATHLTH

final class WorkoutFeedSafetyTests: XCTestCase {
    func testWorkoutFeedKeepsOnlyExplicitlyAllowedSummaryFields() {
        let unsafe: [String: String] = [
            "workout_id": UUID().uuidString,
            "kind": "running",
            "duration_seconds": "1800",
            "distance_meters": "5000",
            "caption": "Morning workout",
            "share_health_data": "true",
            "average_heart_rate_bpm": "153",
            "heart_rate_curve": "private_samples",
            "heart_rate_zone_seconds": "private_zones",
            "active_kcal": "350",
            "sleep_score": "72",
            "resting_heart_rate": "47",
            "medical_condition": "private",
            "unknown_extra_key": "private"
        ]

        let result = WorkoutFeedSafety.sanitizedMetadata(unsafe)

        XCTAssertEqual(result["kind"], "running")
        XCTAssertEqual(result["distance_meters"], "5000")
        XCTAssertEqual(result["caption"], "Morning workout")
        XCTAssertEqual(result["share_health_data"], "false")
        XCTAssertNil(result["average_heart_rate_bpm"])
        XCTAssertNil(result["heart_rate_curve"])
        XCTAssertNil(result["heart_rate_zone_seconds"])
        XCTAssertNil(result["active_kcal"])
        XCTAssertNil(result["sleep_score"])
        XCTAssertNil(result["resting_heart_rate"])
        XCTAssertNil(result["medical_condition"])
        XCTAssertNil(result["unknown_extra_key"])
    }

    func testEnablingPrivateProfileSectionDefaultsToFriendsNotPublic() {
        XCTAssertEqual(
            PrivacyVisibilityRules.scope(
                enabled: true, current: "private", profile: "public"
            ), "friends"
        )
        XCTAssertEqual(
            PrivacyVisibilityRules.scope(
                enabled: false, current: "public", profile: "public"
            ), "private"
        )
        XCTAssertEqual(
            PrivacyVisibilityRules.scope(
                enabled: true, current: "public", profile: "friends"
            ), "friends"
        )
    }

    func testAutomaticSharingConsentIsAccountScoped() {
        let suiteName = "WorkoutFeedSafetyTests.\\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let firstUser = UUID()
        let secondUser = UUID()

        XCTAssertFalse(
            FriendFeedSharingPreference.isEnabled(userID: firstUser, defaults: defaults)
        )
        XCTAssertFalse(
            FriendFeedSharingPreference.isEnabled(userID: secondUser, defaults: defaults)
        )

        FriendFeedSharingPreference.setEnabled(
            true, userID: firstUser, defaults: defaults
        )
        XCTAssertTrue(
            FriendFeedSharingPreference.isEnabled(userID: firstUser, defaults: defaults)
        )
        XCTAssertFalse(
            FriendFeedSharingPreference.isEnabled(userID: secondUser, defaults: defaults)
        )
        FriendFeedSharingPreference.setEnabled(
            false, userID: firstUser, defaults: defaults
        )
        XCTAssertFalse(
            FriendFeedSharingPreference.isEnabled(userID: firstUser, defaults: defaults)
        )
    }


}


final class ATHLTHProfilePublishedFeedPolicyTests: XCTestCase {
    func testOnlyOwnSharedWorkoutRecordsAreIncluded() {
        let owner = UUID()
        func row(_ actor: UUID, _ kind: String, _ visibility: String) -> SocialActivityRecord {
            .init(id: UUID(), actorID: actor, kind: kind, title: "Workout", subtitle: nil,
                metadata: nil, visibility: visibility, eventKey: nil, workoutSessionID: nil, createdAt: Date())
        }
        XCTAssertTrue(ATHLTHProfilePublishedFeedPolicy.includes(row(owner, "workout", "friends"), owner: owner))
        XCTAssertTrue(ATHLTHProfilePublishedFeedPolicy.includes(row(owner, "workout", "public"), owner: owner))
        XCTAssertFalse(ATHLTHProfilePublishedFeedPolicy.includes(row(owner, "workout", "private"), owner: owner))
        XCTAssertFalse(ATHLTHProfilePublishedFeedPolicy.includes(row(UUID(), "workout", "public"), owner: owner))
        XCTAssertFalse(ATHLTHProfilePublishedFeedPolicy.includes(row(owner, "trophy", "public"), owner: owner))
        XCTAssertFalse(ATHLTHProfilePublishedFeedPolicy.includes(row(owner, "workout", "public"), owner: nil))
    }

    func testSportsAndCustomWorkoutNameSurviveSafeSummaryFiltering() {
        let safe = WorkoutFeedSafety.sanitizedMetadata(["activity_subtype": "sports",
            "custom_workout_title": "Cageball", "average_heart_rate_bpm": "155"])
        XCTAssertEqual(safe["activity_subtype"], "sports")
        XCTAssertEqual(safe["custom_workout_title"], "Cageball")
        XCTAssertNil(safe["average_heart_rate_bpm"])
    }

    func testGhostRaceIsPostedAsARunWithItsResult() {
        let ghost = ATHLTHGhostFeedResult(outcome: .ahead, gapSeconds: 12)
        let safe = WorkoutFeedSafety.sanitizedMetadata(["kind": "Running", "activity_subtype": ghost.metadataValue])
        XCTAssertEqual(ATHLTHGhostFeedResult(metadata: safe), ghost)
        XCTAssertFalse(ATHLTHSportCategory.isSport(metadata: safe))
        XCTAssertEqual(ATHLTHFeedWorkoutNaming.title("Ghost Race", metadata: safe), ghost.title)
        XCTAssertEqual(ATHLTHFeedWorkoutNaming.title("Julaften 5 km", metadata: safe), "Julaften 5 km")
        // A run corrected to a walk is no longer a race.
        XCTAssertNil(ATHLTHGhostFeedResult(metadata: ["kind": "walking", "activity_subtype": ghost.metadataValue]))
        XCTAssertNil(ATHLTHGhostFeedResult(metadata: ["kind": "running", "activity_subtype": "sports"]))
    }
}


final class ATHLTHHomeSocialFeedPolicyTests: XCTestCase {
    func testOnlyAuthorizedOwnAndFriendActivitiesAndAchievementsAppearOnHome() {
        let owner = UUID(), friend = UUID(), stranger = UUID()
        func row(_ actor: UUID, _ kind: String, _ visibility: String = "friends") -> SocialActivityRecord {
            .init(id: UUID(), actorID: actor, kind: kind, title: "Activity", subtitle: nil,
                  metadata: nil, visibility: visibility, eventKey: nil, workoutSessionID: nil, createdAt: Date())
        }
        func includes(_ activity: SocialActivityRecord, excluded: Set<UUID> = []) -> Bool {
            ATHLTHHomeSocialFeedPolicy.includes(activity, owner: owner, mutualFriends: [friend], excluded: excluded)
        }
        for kind in ["workout", "personal_record", "trophy"] {
            XCTAssertTrue(includes(row(friend, kind)))
            XCTAssertTrue(includes(row(owner, kind)))
            XCTAssertTrue(includes(row(owner, kind, "public")))
        }
        XCTAssertFalse(includes(row(owner, "workout", "private")))
        XCTAssertFalse(includes(row(owner, "goal")))
        XCTAssertFalse(includes(row(owner, "challenge")))
        XCTAssertTrue(ATHLTHHomeSocialFeedPolicy.includes(row(owner, "workout"), owner: owner, mutualFriends: [], excluded: []))
        XCTAssertFalse(includes(row(stranger, "workout", "public")))
        XCTAssertFalse(includes(row(friend, "workout", "private")))
        XCTAssertFalse(includes(row(friend, "workout"), excluded: [friend]))
        XCTAssertFalse(includes(row(friend, "challenge")))
        XCTAssertFalse(includes(row(friend, "goal")))
        XCTAssertFalse(ATHLTHHomeSocialFeedPolicy.includes(row(friend, "workout"), owner: nil, mutualFriends: [friend], excluded: []))
    }

    func testHomeQueryIncludesOwnerEvenWithoutMutualFriends() {
        let owner = UUID(), friend = UUID(), blocked = UUID()
        XCTAssertEqual(ATHLTHHomeSocialFeedPolicy.allowedActors(owner: owner, mutualFriends: [], excluded: []), [owner])
        XCTAssertEqual(ATHLTHHomeSocialFeedPolicy.allowedActors(owner: owner, mutualFriends: [friend, blocked], excluded: [blocked]), [owner, friend])
        XCTAssertTrue(ATHLTHHomeSocialFeedPolicy.allowedActors(owner: nil, mutualFriends: [friend], excluded: []).isEmpty)
    }

    func testOnlyBooleanIndoorClassificationIsShared() {
        XCTAssertEqual(WorkoutFeedSafety.sanitizedMetadata(["is_indoor": "true"])["is_indoor"], "true")
        XCTAssertEqual(WorkoutFeedSafety.sanitizedMetadata(["is_indoor": "false"])["is_indoor"], "false")
        XCTAssertNil(WorkoutFeedSafety.sanitizedMetadata(["is_indoor": "private location"])["is_indoor"])
    }
}


final class ATHLTHSharedActivityReferenceTests: XCTestCase {
    func testReferenceContainsOnlyIdentifierAndRoundTrips() {
        let id = UUID()
        let body = ATHLTHSharedActivityReference.body(for: id)
        XCTAssertEqual(ATHLTHSharedActivityReference.parse(body), id)
        XCTAssertEqual(body, "ATHLTH-ACTIVITY:" + id.uuidString)
    }

    func testOptionalNoteRoundTripsWithinTheSameMessage() {
        let id = UUID()
        let body = ATHLTHSharedActivityReference.body(for: id, note: "  Bra økt!\nPrøv denne.  ")
        let parsed = ATHLTHSharedActivityReference.decode(body)
        XCTAssertEqual(parsed?.id, id)
        XCTAssertEqual(parsed?.note, "Bra økt!\nPrøv denne.")
        XCTAssertEqual(ATHLTHSharedActivityReference.parse(body), id)
        XCTAssertEqual(ATHLTHSharedActivityReference.body(for: id, note: "  "), ATHLTHSharedActivityReference.body(for: id))
        XCTAssertNil(ATHLTHSharedActivityReference.decode(ATHLTHSharedActivityReference.body(for: id))?.note)
        XCTAssertFalse(ATHLTHSharedActivityReference.preview(body).contains(id.uuidString))
    }

    func testRejectsMalformedOrMixedContent() {
        let body = ATHLTHSharedActivityReference.body(for: UUID())
        XCTAssertNil(ATHLTHSharedActivityReference.parse("hello " + body))
        XCTAssertNil(ATHLTHSharedActivityReference.parse(body + " more"))
        XCTAssertNil(ATHLTHSharedActivityReference.parse("ATHLTH-ACTIVITY:invalid"))
        XCTAssertNil(ATHLTHSharedActivityReference.parse(""))
    }
}

final class ATHLTHFeedWorkoutExportPolicyTests: XCTestCase {
    func testOnlyMatchingSignedInAuthorMayExportAWorkout() {
        let owner = UUID(), friend = UUID()
        func row(_ actor: UUID, _ kind: String = "workout") -> SocialActivityRecord {
            .init(id: UUID(), actorID: actor, kind: kind, title: "Activity", subtitle: nil,
                  metadata: nil, visibility: "public", eventKey: nil, workoutSessionID: nil, createdAt: Date())
        }
        XCTAssertTrue(ATHLTHFeedWorkoutExportPolicy.allows(row(owner), displayedActorID: owner, owner: owner))
        XCTAssertFalse(ATHLTHFeedWorkoutExportPolicy.allows(row(friend), displayedActorID: friend, owner: owner))
        XCTAssertFalse(ATHLTHFeedWorkoutExportPolicy.allows(row(owner), displayedActorID: friend, owner: owner))
        XCTAssertFalse(ATHLTHFeedWorkoutExportPolicy.allows(row(owner, "trophy"), displayedActorID: owner, owner: owner))
        XCTAssertFalse(ATHLTHFeedWorkoutExportPolicy.allows(row(owner), displayedActorID: owner, owner: nil))
    }
}
