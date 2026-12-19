import CoreGraphics
import XCTest
@testable import ATHLTH

final class ATHLTHHomeToolbarDragPolicyTests: XCTestCase {
    func testPullLeftExpandsCollapsedToolbar() {
        XCTAssertTrue(ATHLTHHomeToolbarDragPolicy.expanded(
            currentlyExpanded: false,
            translation: CGSize(width: -70, height: 4)
        ))
    }

    func testPushRightCollapsesExpandedToolbar() {
        XCTAssertFalse(ATHLTHHomeToolbarDragPolicy.expanded(
            currentlyExpanded: true,
            translation: CGSize(width: 65, height: 2)
        ))
    }

    func testSmallAndVerticalDragsDoNotToggleOrInterceptScroll() {
        XCTAssertTrue(ATHLTHHomeToolbarDragPolicy.expanded(
            currentlyExpanded: true,
            translation: CGSize(width: -22, height: 1)
        ))
        XCTAssertFalse(ATHLTHHomeToolbarDragPolicy.expanded(
            currentlyExpanded: false,
            translation: CGSize(width: -42, height: 75)
        ))
        XCTAssertTrue(ATHLTHHomeToolbarDragPolicy.expanded(
            currentlyExpanded: true,
            translation: CGSize(width: 40, height: 40)
        ))
    }
}

final class ATHLTHHomePullRefreshPolicyTests: XCTestCase {
    func testOnlyDeliberateUpwardPullRefreshes() {
        XCTAssertTrue(ATHLTHHomePullRefreshPolicy.shouldRefresh(translation: CGSize(width: 0, height: -44)))
        XCTAssertTrue(ATHLTHHomePullRefreshPolicy.shouldRefresh(translation: CGSize(width: 10, height: -70)))
        XCTAssertFalse(ATHLTHHomePullRefreshPolicy.shouldRefresh(translation: CGSize(width: 0, height: -43)))
        XCTAssertFalse(ATHLTHHomePullRefreshPolicy.shouldRefresh(translation: CGSize(width: 0, height: 80)))
        XCTAssertFalse(ATHLTHHomePullRefreshPolicy.shouldRefresh(translation: CGSize(width: 70, height: -45)))
        XCTAssertFalse(ATHLTHHomePullRefreshPolicy.shouldRefresh(translation: .zero))
    }
}
