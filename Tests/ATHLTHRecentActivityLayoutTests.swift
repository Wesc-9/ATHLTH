import Foundation
import CoreGraphics
import XCTest
@testable import ATHLTH

final class ATHLTHRecentActivityLayoutTests: XCTestCase {
    func testFullHistoryHasOneMediaHeight() {
        XCTAssertEqual(ATHLTHRecentActivityLayoutPolicy.historyArtworkHeight, 156)
    }

    func testHomeFeedAndHistoryShareOneMediaHeight() {
        XCTAssertGreaterThan(ATHLTHRecentActivityLayoutPolicy.homeFeedArtworkHeight,
                             ATHLTHRecentActivityLayoutPolicy.artworkHeight(horizontal: false))
        XCTAssertEqual(ATHLTHRecentActivityLayoutPolicy.homeFeedArtworkHeight,
                       ATHLTHRecentActivityLayoutPolicy.historyArtworkHeight)
    }

    func testWideIPadArtworkIsCompactWithoutRemovingItsSideBySideLayout() {
        XCTAssertEqual(
            ATHLTHRecentActivityLayoutPolicy.artworkHeight(horizontal: true),
            158
        )
        XCTAssertLessThan(
            ATHLTHRecentActivityLayoutPolicy.artworkHeight(horizontal: false),
            ATHLTHRecentActivityLayoutPolicy.artworkHeight(horizontal: true)
        )
    }

    func testFiveFriendsFitAcrossAvailableStripWidth() {
        for width: CGFloat in [260, 292, 320, 375, 440, 820, 1200] {
            let tile = ATHLTHFriendsStripLayout.tileWidth(for: width)
            XCTAssertEqual(tile * 5 + ATHLTHFriendsStripLayout.spacing * 4, width, accuracy: 0.01)
            XCTAssertLessThanOrEqual(ATHLTHFriendsStripLayout.avatarSize(for: tile) + 10, tile)
        }
    }
}
