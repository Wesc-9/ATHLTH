import CoreLocation
import XCTest
@testable import ATHLTH

final class HomeActivityCenterSafetyTests: XCTestCase {
    func testHomeFriendPreviewFitsAvailableWidthAndNeverExceedsFive() {
        XCTAssertEqual(ATHLTHFriendsStripLayout.compactVisibleCount(for: 358), 5)
        XCTAssertEqual(ATHLTHFriendsStripLayout.compactVisibleCount(for: 343), 4)
        XCTAssertEqual(ATHLTHFriendsStripLayout.compactVisibleCount(for: 320), 4)
        for width in [320, 343, 358, 398, 868] as [CGFloat] {
            let count = CGFloat(ATHLTHFriendsStripLayout.compactVisibleCount(for: width))
            XCTAssertEqual(ATHLTHFriendsStripLayout.compactTileWidth(for: width) * count
                + ATHLTHFriendsStripLayout.spacing * (count - 1),
                width - 2 * ATHLTHFriendsStripLayout.compactHorizontalInset, accuracy: 0.01)
        }
        XCTAssertEqual(ATHLTHFriendsStripLayout.compactVisibleCount(for: 900), 5)
        XCTAssertEqual(ATHLTHFriendsStripLayout.compactVisibleCount(for: 0), 1)
        XCTAssertEqual(ATHLTHFriendsStripLayout.compactVisibleCount(for: .infinity), 1)
        XCTAssertGreaterThanOrEqual(ATHLTHFriendsStripLayout.compactAvatarSize, 46)
        XCTAssertLessThanOrEqual(ATHLTHFriendsStripLayout.compactTileMinHeight + 8, 76)
    }

    func testCompactFriendsStripRetainsTouchTargetsAndReducesAvatarSize() {
        XCTAssertGreaterThanOrEqual(ATHLTHFriendsStripLayout.compactTileWidth, 44)
        XCTAssertGreaterThanOrEqual(ATHLTHFriendsStripLayout.compactTileMinHeight, 44)
        XCTAssertLessThan(ATHLTHFriendsStripLayout.compactTileMinHeight, 104)
        XCTAssertLessThan(ATHLTHFriendsStripLayout.compactAvatarSize,
                          ATHLTHFriendsStripLayout.avatarSize(for: 86))
    }

    func testStrengthWithoutMuscleGroupsShowsPhotographicFallback() {
        XCTAssertTrue(
            HomeStrengthArtworkPolicy.usesFallbackPhoto(.empty)
        )
    }

    func testStrengthWithRecordedMuscleGroupsKeepsTheAnatomyMap() {
        let profile = StrengthMuscleProfile(
            activations: [
                StrengthMuscleActivation(region: .quads, score: 1)
            ]
        )
        XCTAssertFalse(
            HomeStrengthArtworkPolicy.usesFallbackPhoto(profile)
        )
    }

    func testPhotoCardHasNumbersOnlyWhenActuallyRecorded() {
        XCTAssertNil(HomeStrengthRecentCardMetrics.durationText(0))
        XCTAssertNil(HomeStrengthRecentCardMetrics.durationText(.nan))
        XCTAssertEqual(HomeStrengthRecentCardMetrics.durationText(19 * 60), "19 min")
        XCTAssertNil(HomeStrengthRecentCardMetrics.detailText(
            exerciseCount: nil, completedSetCount: nil
        ))
        XCTAssertNil(HomeStrengthRecentCardMetrics.detailText(
            exerciseCount: 0, completedSetCount: 0
        ))
        XCTAssertEqual(HomeStrengthRecentCardMetrics.detailText(
            exerciseCount: 5, completedSetCount: nil
        ), ATHLTHLocalization.choose(
            english: "5 exercises", norwegian: "5 øvelser"
        ))
        XCTAssertEqual(HomeStrengthRecentCardMetrics.detailText(
            exerciseCount: 5, completedSetCount: 14
        ), ATHLTHLocalization.choose(
            english: "5 exercises · 14 sets",
            norwegian: "5 øvelser · 14 sett"
        ))
    }

    func testNewPhotoCardRequiresNoMuscleActivations() {
        XCTAssertTrue(HomeStrengthRecentCardMetrics.showsPhoto(for: .empty))
        let workoutWithMuscles = StrengthMuscleProfile(
            activations: [
                StrengthMuscleActivation(region: .chest, score: 3),
                StrengthMuscleActivation(region: .biceps, score: 2)
            ]
        )
        XCTAssertFalse(HomeStrengthRecentCardMetrics.showsPhoto(
            for: workoutWithMuscles
        ))
    }

    func testInvalidCoordinatesAreRemovedBeforeMapKit() {
        let locations = [
            CLLocation(
                latitude: 63.4305,
                longitude: 10.3951
            ),
            CLLocation(
                latitude: .nan,
                longitude: 10.40
            ),
            CLLocation(
                latitude: 63.44,
                longitude: .infinity
            ),
            CLLocation(
                latitude: 91,
                longitude: 10
            ),
            CLLocation(
                latitude: 63.45,
                longitude: 10.41
            )
        ]

        let valid =
            HomeActivityRouteSanitizer
                .validLocations(locations)

        XCTAssertEqual(valid.count, 2)
        XCTAssertTrue(
            valid.allSatisfy {
                CLLocationCoordinate2DIsValid(
                    $0.coordinate
                )
            }
        )
    }

    func testRouteSamplingIsBoundedAndKeepsEndpoints() {
        let coordinates =
            (0..<250).map {
                index in

                CLLocationCoordinate2D(
                    latitude:
                        63.40 +
                        Double(index) * 0.0001,
                    longitude:
                        10.30 +
                        Double(index) * 0.0001
                )
            }

        let sampled =
            HomeActivityRouteSanitizer.sampled(
                coordinates,
                maximumCount: 96
            )

        XCTAssertEqual(sampled.count, 96)
        XCTAssertEqual(
            sampled.first?.latitude,
            coordinates.first?.latitude
        )
        XCTAssertEqual(
            sampled.last?.latitude,
            coordinates.last?.latitude
        )
    }
}
