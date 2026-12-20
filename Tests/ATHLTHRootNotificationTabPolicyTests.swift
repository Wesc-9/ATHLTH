import XCTest
@testable import ATHLTH

final class ATHLTHRootNotificationTabPolicyTests: XCTestCase {
    func testCommunityEventsOpenCommunityDestination() {
        for kind in [
            "new_message", "FRIEND_ACCEPTED", "challenge_invite",
            "workout_reaction", "event_reminder"
        ] {
            XCTAssertEqual(ATHLTHRootNotificationTabPolicy.destination(for: kind), .community)
        }
    }

    func testUnknownButPresentNotificationDefaultsToHome() {
        XCTAssertEqual(
            ATHLTHRootNotificationTabPolicy.destination(for: "billing_update"), .home
        )
    }

    func testMissingOrWhitespaceKindDoesNotHijackCurrentTab() {
        XCTAssertNil(ATHLTHRootNotificationTabPolicy.destination(for: nil))
        XCTAssertNil(ATHLTHRootNotificationTabPolicy.destination(for: ""))
        XCTAssertNil(ATHLTHRootNotificationTabPolicy.destination(for: "  "))
    }
}
