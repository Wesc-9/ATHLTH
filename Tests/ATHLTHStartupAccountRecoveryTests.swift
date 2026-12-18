import Foundation
import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHStartupAccountRecoveryTests: XCTestCase {
    func testSocialResponsesRespectSignOutCancellationAndAccountChanges() {
        let owner = UUID(), generation = UUID()
        let initial = SocialWorkoutLobbyRefreshScope(accountID: owner, cacheGeneration: generation, authenticationToken: "first")
        XCTAssertTrue(initial.permits(initial, isCancelled: false))
        XCTAssertFalse(initial.permits(nil, isCancelled: false))
        XCTAssertFalse(initial.permits(initial, isCancelled: true))
        XCTAssertFalse(initial.permits(.init(accountID: UUID(), cacheGeneration: generation, authenticationToken: "first"), isCancelled: false))
        XCTAssertFalse(initial.permits(.init(accountID: owner, cacheGeneration: UUID(), authenticationToken: "first"), isCancelled: false))
    }

    func testInviteResponsePreventsStaleLobbyRefresh() {
        var order = SocialWorkoutLobbyReadOrder()
        let stale = order.begin()
        let accepted = order.begin()
        XCTAssertTrue(order.accept(accepted, room: UUID()))
        XCTAssertFalse(order.accept(stale))
        let fresh = order.begin()
        XCTAssertTrue(order.accept(fresh))
    }

    func testHomeActivityRequiresMutualUnblockedAndUnmutedFriend() {
        let friend = UUID(), outgoing = UUID(), incoming = UUID(), muted = UUID(), blocked = UUID()
        let visible = ATHLTHHomeFriendsEligibility.mutualIDs(
            followers: [friend, incoming, muted, blocked], following: [friend, outgoing, muted, blocked],
            blocked: [blocked], muted: [muted])
        XCTAssertEqual(visible, [friend])
    }

    func testBlockIDsSurviveMissingProfileCardsAndExcludeOtherAccounts() {
        let owner = UUID(), otherOwner = UUID(), blocked = UUID(), unrelated = UUID()
        let records = [
            BackendBlockRecord(blockerID: owner, blockedID: blocked, createdAt: .now),
            BackendBlockRecord(blockerID: otherOwner, blockedID: unrelated, createdAt: .now)
        ]
        let snapshot = SocialBlockSnapshot(owner: owner, blocks: records, cards: [])
        XCTAssertEqual(snapshot.ids, [blocked])
        XCTAssertTrue(snapshot.users.isEmpty)
        XCTAssertEqual(ATHLTHHomeFriendsEligibility.mutualIDs(
            followers: [blocked, unrelated], following: [blocked, unrelated],
            blocked: snapshot.ids, muted: []
        ), [unrelated])
    }

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let name = "ATHLTH.StartupRecovery.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    private func cacheVerifiedAccount(_ defaults: UserDefaults) throws -> UUID {
        var profile = AppSessionStore(defaults: defaults).profile
        let owner = UUID()
        profile.userID = owner
        profile.username = "startup-fixture"
        profile.displayName = "Startup fixture"
        defaults.set(try JSONEncoder().encode(profile), forKey: "session.verifiedOfflineProfile.v1")
        defaults.set(true, forKey: "session.signedIn")
        defaults.set(true, forKey: "session.onboardingCompleted")
        return owner
    }

    func testColdOfflineLaunchRestoresVerifiedOwnerWithoutNetwork() throws {
        try withDefaults { defaults in
            let owner = try cacheVerifiedAccount(defaults)
            let first = AppSessionStore(defaults: defaults)
            XCTAssertTrue(first.signedIn)
            XCTAssertTrue(first.onboardingCompleted)
            XCTAssertEqual(first.profile.userID, owner)
            XCTAssertTrue(first.restoreOfflineAccount(persistedAuthUserID: nil))
            let plan = try XCTUnwrap(first.createTrainingPlan(
                title: "Startup fixture", summary: "", weekCount: 1, startDate: .now
            ))
            XCTAssertTrue(first.checkpointTrainingContent())

            let second = AppSessionStore(defaults: defaults)
            XCTAssertTrue(second.restoreOfflineAccount(persistedAuthUserID: owner))
            XCTAssertEqual(second.profile.userID, owner)
            XCTAssertNotNil(second.trainingPlan(withID: plan.id))
        }
    }

    func testMismatchedKeychainOwnerNeverContinuesPreviousAccount() throws {
        try withDefaults { defaults in
            let owner = try cacheVerifiedAccount(defaults)
            let store = AppSessionStore(defaults: defaults)
            XCTAssertEqual(store.profile.userID, owner)
            XCTAssertFalse(store.restoreOfflineAccount(persistedAuthUserID: UUID()))
            XCTAssertFalse(store.signedIn)
            XCTAssertNil(store.activePlan)
        }
    }

    func testUnverifiedLegacySignInRequiresVerifiedIdentity() throws {
        try withDefaults { defaults in
            defaults.set(true, forKey: "session.signedIn")
            let store = AppSessionStore(defaults: defaults)
            XCTAssertFalse(store.restoreOfflineAccount(persistedAuthUserID: nil))
            let owner = UUID()
            XCTAssertTrue(store.restoreOfflineAccount(persistedAuthUserID: owner))
            XCTAssertEqual(store.profile.userID, owner)
        }
    }

    func testCorruptTrainingSnapshotIsProtectedOnColdLaunch() throws {
        try withDefaults { defaults in
            let owner = try cacheVerifiedAccount(defaults)
            let key = AccountLocalStorage.key("training", userID: owner)
            let original = Data("invalid-training-snapshot".utf8)
            defaults.set(original, forKey: key)
            let store = AppSessionStore(defaults: defaults)
            XCTAssertTrue(store.restoreOfflineAccount(persistedAuthUserID: owner))
            XCTAssertTrue(store.trainingStorageRequiresRecovery)
            XCTAssertNotNil(store.trainingStorageError)
            _ = store.checkpointTrainingContent()
            XCTAssertEqual(defaults.data(forKey: key), original)
        }
    }
}
