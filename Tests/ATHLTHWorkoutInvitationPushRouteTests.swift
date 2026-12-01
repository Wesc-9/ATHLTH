import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHWorkoutInvitationPushRouteTests: XCTestCase {
    @MainActor
    func testPushManagerStartsWithUnconfirmedSystemRegistrationEvenWithCachedToken() throws {
        let suite = "athlth.tests.push-startup.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let empty = APNsPushManager(defaults: defaults)
        XCTAssertFalse(empty.hasDeviceToken)
        XCTAssertFalse(empty.isSystemRegistered)
        XCTAssertFalse(empty.isRegisteredWithBackend)

        defaults.set("aabbccdd", forKey: "athlth.apns.deviceToken.v1")
        let cached = APNsPushManager(defaults: defaults)
        XCTAssertTrue(cached.hasDeviceToken)
        XCTAssertFalse(cached.isSystemRegistered,
                       "A cached token cannot establish current-process APNs registration.")
        XCTAssertFalse(cached.isRegisteredWithBackend)
    }

    func testRemoteWorkoutInviteResolvesInboxWithAccountAndSession() {
        let sessionID = UUID()
        let recipientID = UUID()
        let eventID = UUID()
        let payload: [AnyHashable: Any] = [
            "athlth_kind": "workout_invite",
            "athlth_entity_type": "workout_session",
            "athlth_entity_id": sessionID.uuidString,
            "athlth_recipient_id": recipientID.uuidString,
            "athlth_event_id": eventID.uuidString
        ]
        let route = ATHLTHWorkoutInviteNotificationRoute.resolve(userInfo: payload)
        XCTAssertEqual(route?.workoutSessionID, sessionID)
        XCTAssertEqual(route?.recipientID, recipientID)
        XCTAssertEqual(route?.backendEventID, eventID)
        XCTAssertEqual(route?.isForAccount(recipientID), true)
        XCTAssertEqual(route?.isForAccount(UUID()), false)
    }

    func testLegacyWorkoutInviteWithoutRecipientStillOpensOwnInbox() {
        let sessionID = UUID()
        let route = ATHLTHWorkoutInviteNotificationRoute.resolve(userInfo: [
            "athlth_kind": "workout_invite",
            "athlth_entity_type": "workout_session",
            "athlth_entity_id": sessionID.uuidString
        ])
        XCTAssertEqual(route?.workoutSessionID, sessionID)
        XCTAssertNil(route?.recipientID)
    }

    func testOtherKindsNeverNavigateToWorkoutInvitation() {
        let sessionID = UUID().uuidString
        for kind in ["workout_invite_accepted", "message", "challenge_invite"] {
            XCTAssertNil(ATHLTHWorkoutInviteNotificationRoute.resolve(userInfo: [
                "athlth_kind": kind,
                "athlth_entity_type": "workout_session",
                "athlth_entity_id": sessionID
            ]))
        }
    }

    func testMalformedSessionOrEntityTypeDoesNotNavigate() {
        let id = UUID().uuidString
        XCTAssertNil(ATHLTHWorkoutInviteNotificationRoute.resolve(userInfo: [
            "athlth_kind": "workout_invite",
            "athlth_entity_type": "workout_session",
            "athlth_entity_id": "invalid"
        ]))
        XCTAssertNil(ATHLTHWorkoutInviteNotificationRoute.resolve(userInfo: [
            "athlth_kind": "workout_invite",
            "athlth_entity_type": "community_event",
            "athlth_entity_id": id
        ]))
    }
}
