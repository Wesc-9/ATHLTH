import UIKit
import XCTest
@testable import ATHLTH

final class ATHLTHHomeFeedArtworkTests: XCTestCase {
    func testSharedArtworkDisplaysRecordedRunMetrics() {
        let metrics = ATHLTHFeedArtworkMetrics(duration: 1500, distanceMeters: 5000)
        XCTAssertEqual(metrics.primary, "5.00 km")
        XCTAssertEqual(metrics.secondary, "25 min · 5:00 /km")
    }

    func testStrengthArtworkUsesActualDurationAndOmitsMissingMetrics() {
        let metrics = ATHLTHFeedArtworkMetrics(duration: 60, strength: true)
        XCTAssertEqual(metrics.primary, "1 min")
        XCTAssertTrue(metrics.secondary.isEmpty)
        let empty = ATHLTHFeedArtworkMetrics(duration: .nan, distanceMeters: 0, strength: true)
        XCTAssertNil(empty.primary)
        XCTAssertTrue(empty.secondary.isEmpty)
    }

    func testCyclingDoesNotShowRunningPace() {
        let metrics = ATHLTHFeedArtworkMetrics(duration: 1800, distanceMeters: 12000, showsPace: false)
        XCTAssertEqual(metrics.primary, "12.00 km")
        XCTAssertEqual(metrics.secondary, "30 min")
    }

    func testRunningWithoutGPSUsesExistingOfflineArtwork() throws {
        let name = try XCTUnwrap(ATHLTHHomeFeedFallbackPolicy.imageName(for: .running))
        XCTAssertEqual(name, ATHLTHHomeFeedFallbackPolicy.outdoorRunningImageName)
        XCTAssertNotEqual(name, HomeTreadmillRecentArtwork.backgroundAssetName)
        XCTAssertNotNil(UIImage(named: name),
                        "The running fallback must ship in Assets.xcassets")
    }

    func testFeedContinuesAtItsEndButNeverRetriesFailuresByItself() {
        XCTAssertTrue(ATHLTHHomeFeedPagingPolicy.continuesAutomatically(isActive: true, shownCount: 6, failed: false))
        XCTAssertFalse(ATHLTHHomeFeedPagingPolicy.continuesAutomatically(isActive: true, shownCount: 6, failed: true))
        XCTAssertFalse(ATHLTHHomeFeedPagingPolicy.continuesAutomatically(isActive: true, shownCount: 0, failed: false))
        XCTAssertFalse(ATHLTHHomeFeedPagingPolicy.continuesAutomatically(isActive: false, shownCount: 6, failed: false))
    }

    func testNonRunningActivitiesDoNotReplaceTheirExistingArtwork() {
        XCTAssertNil(ATHLTHHomeFeedFallbackPolicy.imageName(for: .strength))
        XCTAssertNil(ATHLTHHomeFeedFallbackPolicy.imageName(for: .walking))
        XCTAssertNil(ATHLTHHomeFeedFallbackPolicy.imageName(for: .cycling))
    }

    func testStrengthFeedUsesDedicatedHighResolutionBundledPhoto() throws {
        XCTAssertEqual(ATHLTHStrengthCompletedHeroCard.backgroundAssetName, "StrengthQuickHero")
        XCTAssertNotNil(UIImage(named: ATHLTHStrengthCompletedHeroCard.backgroundAssetName))
        let name = ATHLTHStrengthCompletedHeroCard.feedBackgroundAssetName
        XCTAssertNotEqual(name, ATHLTHStrengthCompletedHeroCard.backgroundAssetName)
        let photo = try XCTUnwrap(UIImage(named: name)?.cgImage)
        XCTAssertGreaterThanOrEqual(photo.width, 2100)
        XCTAssertGreaterThanOrEqual(photo.height, 700)
        XCTAssertEqual(Double(photo.width) / Double(photo.height), 3, accuracy: 0.05)
    }

    func testTreadmillPhotoSelectionKeepsOutdoorRunningDistinct() {
        XCTAssertTrue(HomeTreadmillRecentArtwork.usesTreadmillPhoto(for: .running, isIndoor: true))
        XCTAssertFalse(HomeTreadmillRecentArtwork.usesTreadmillPhoto(for: .running, isIndoor: false))
        XCTAssertFalse(HomeTreadmillRecentArtwork.usesTreadmillPhoto(for: .strength, isIndoor: true))
    }

    @MainActor
    func testMuscleFigureIsReadyOnceDrawnWhateverTheOrder() {
        XCTAssertNotNil(ATHLTHShareMusclePreview.image(groups: ["triceps", "chest"]))
        XCTAssertNotNil(ATHLTHShareMusclePreview.cached(groups: ["chest", "triceps", ""]))
        XCTAssertNil(ATHLTHShareMusclePreview.cached(groups: []))
    }

    func testEveryFeedCardSharesOneArtworkHeight() {
        XCTAssertEqual(ATHLTHRecentActivityLayoutPolicy.homeFeedArtworkHeight,
                       ATHLTHRecentActivityLayoutPolicy.historyArtworkHeight)
    }

    func testBadgeNamesStrengthHybridAndUnknownWorkouts() {
        let strength = ATHLTHFeedWorkoutNaming.label(for: .strength)
        XCTAssertEqual(ATHLTHFeedWorkoutNaming.label(for: .other, metadata: ["exercise_count": "4"]), strength)
        XCTAssertNotEqual(ATHLTHFeedWorkoutNaming.label(for: .other, metadata: nil), strength)
        XCTAssertNotEqual(ATHLTHFeedWorkoutNaming.label(for: .strength, hasRunning: true), strength)
    }

    func testLegacyIndoorMetadataOnlyUsesExactOwnWorkout() {
        let owner = UUID(), other = UUID(), workout = UUID()
        func item(actor: UUID, metadata: [String: String]) -> SocialFeedItem {
            let profile = SocialProfileCard(userID: actor, username: nil, displayName: "Athlete",
                bio: nil, avatarURL: nil, profileVisibility: "public", createdAt: nil, updatedAt: nil)
            let activity = SocialActivityRecord(id: UUID(), actorID: actor, kind: "workout",
                title: "Running", subtitle: nil, metadata: metadata, visibility: "friends",
                eventKey: nil, workoutSessionID: nil, createdAt: Date())
            return SocialFeedItem(activity: activity, actor: profile, reactions: [])
        }
        let older = ["kind": "running", "workout_id": workout.uuidString]
        XCTAssertEqual(ATHLTHHomeRunningFeedPolicy.environment(for: item(actor: owner, metadata: older),
            owner: owner, ownEnvironments: [workout: true]), true)
        XCTAssertNil(ATHLTHHomeRunningFeedPolicy.environment(for: item(actor: other, metadata: older),
            owner: owner, ownEnvironments: [workout: true]))
        XCTAssertEqual(ATHLTHHomeRunningFeedPolicy.environment(for: item(actor: other, metadata: ["is_indoor": "false"]),
            owner: owner, ownEnvironments: [workout: true]), false)
    }

    func testTreadmillRunsAreRememberedWhenHealthIsNotRead() throws {
        let suite = "run-environment-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let owner = UUID(), treadmill = UUID(), outside = UUID()
        _ = ATHLTHRunEnvironmentMemory.remember([treadmill: true, outside: false], userID: owner, defaults: defaults)
        XCTAssertEqual(ATHLTHRunEnvironmentMemory.remember([:], userID: owner, defaults: defaults),
                       [treadmill: true, outside: false], "An empty Health read forgets nothing")
        XCTAssertEqual(ATHLTHRunEnvironmentMemory.remember([outside: true], userID: owner, defaults: defaults)[outside], true)
        XCTAssertTrue(ATHLTHRunEnvironmentMemory.load(userID: UUID(), defaults: defaults).isEmpty)
    }

    func testOnlyOwnOlderTreadmillPostsAreCompleted() {
        let owner = UUID(), other = UUID(), treadmill = UUID(), outside = UUID()
        func needs(actor: UUID, workout: UUID, kind: String = "Running", indoor: String? = nil) -> Bool {
            var metadata = ["kind": kind, "workout_id": workout.uuidString]
            metadata["is_indoor"] = indoor
            let post = SocialActivityRecord(id: UUID(), actorID: actor, kind: "workout",
                title: "Running", subtitle: nil, metadata: metadata, visibility: "friends",
                eventKey: nil, workoutSessionID: nil, createdAt: Date())
            return ATHLTHActivityCorrectionStore.needsTreadmill(post, owner: owner, treadmillRuns: [treadmill])
        }
        XCTAssertTrue(needs(actor: owner, workout: treadmill))
        XCTAssertTrue(needs(actor: owner, workout: treadmill, kind: "running"))
        XCTAssertFalse(needs(actor: other, workout: treadmill), "Never another athlete's post")
        XCTAssertFalse(needs(actor: owner, workout: outside))
        XCTAssertFalse(needs(actor: owner, workout: treadmill, kind: "Walking"), "Corrected to a walk")
        XCTAssertFalse(needs(actor: owner, workout: treadmill, indoor: "false"), "An answer is never changed")
    }

    func testSportsFeedUsesBundledArtworkAndStableCategory() {
        XCTAssertNotNil(UIImage(named: ATHLTHHomeSportsFeedPhoto.assetName))
        XCTAssertEqual(ATHLTHSportCategory.title(from: ["sport_category": "cageball"]), "Cageball")
        XCTAssertEqual(ATHLTHSportCategory.title(from: ["sport_name": "Padel"]), "Padel")
        XCTAssertTrue(ATHLTHSportCategory.allCases.contains(.football))
    }
}
