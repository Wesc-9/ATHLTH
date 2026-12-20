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
        XCTAssertEqual(name, ATHLTHPlanWorkoutArtwork.asset(for: .easyRun))
        XCTAssertNotNil(UIImage(named: name),
                        "The running fallback must ship in Assets.xcassets")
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

    func testSportsFeedUsesBundledArtworkAndStableCategory() {
        XCTAssertNotNil(UIImage(named: ATHLTHHomeSportsFeedPhoto.assetName))
        XCTAssertEqual(ATHLTHSportCategory.title(from: ["sport_category": "cageball"]), "Cageball")
        XCTAssertEqual(ATHLTHSportCategory.title(from: ["sport_name": "Padel"]), "Padel")
        XCTAssertTrue(ATHLTHSportCategory.allCases.contains(.football))
    }
}
