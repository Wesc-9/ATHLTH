import SwiftUI
import UIKit
import XCTest
@testable import ATHLTH

final class ATHLTHProfileVisitorTests: XCTestCase {
    func testNoChoiceShowsTheStandardHeaderWithoutSavingItsName() {
        XCTAssertEqual(ATHLTHProfileHeaderArtwork.name(nil), ATHLTHProfileHeaderArtwork.standard)
        XCTAssertEqual(ATHLTHProfileHeaderArtwork.name(""), ATHLTHProfileHeaderArtwork.standard)
        XCTAssertEqual(ATHLTHProfileHeaderArtwork.name("GoalMountain"), "GoalMountain")
        XCTAssertNil(ATHLTHProfileHeaderArtwork.stored(ATHLTHProfileHeaderArtwork.standard))
        XCTAssertEqual(ATHLTHProfileHeaderArtwork.stored("ProfileHero"), "ProfileHero")
    }

    func testEveryHeaderChoiceExistsAndIsAcceptedByTheAccount() {
        for name in ATHLTHProfileHeaderArtwork.choices {
            XCTAssertNotNil(UIImage(named: name), name)
        }
        XCTAssertEqual(Set(ATHLTHProfileHeaderArtwork.choices.map(ATHLTHProfileHeaderArtwork.title)).count,
                       ATHLTHProfileHeaderArtwork.choices.count)
        XCTAssertFalse(ATHLTHProfileHeaderArtwork.choices.contains("HomeHero"))
    }

    func testVisitorTextUsesTheFirstNameOrTheWholeHandle() {
        XCTAssertEqual(ATHLTHProfileVisitorText.shortName("Ola Eksempel"), "Ola")
        XCTAssertEqual(ATHLTHProfileVisitorText.shortName("@ola"), "@ola")
        XCTAssertNil(ATHLTHProfileVisitorText.memberSince(nil))
        XCTAssertNotEqual(ATHLTHProfileVisitorText.followers(1), ATHLTHProfileVisitorText.followers(2))
        XCTAssertNotEqual(
            ATHLTHProfileVisitorText.friendsExplanation(name: "Ola", isFollowing: true),
            ATHLTHProfileVisitorText.friendsExplanation(name: "Ola", isFollowing: false))
    }

    @MainActor
    func testAnEmptyWideCardStaysLow() {
        let host = UIHostingController(rootView: ATHLTHProfileWideTopCard(rows: []))
        XCTAssertLessThan(host.sizeThatFits(in: CGSize(width: 361, height: 900)).height, 110)
    }

    func testFollowListShowsOnlyWhoTheServerNames() throws {
        let ola = UUID(), kari = UUID(), blocked = UUID()
        let json = """
        {"can_open": true, "follower_count": 4, "following_count": 0,
         "followers": ["\(ola.uuidString.lowercased())", "\(kari.uuidString.lowercased())", "\(blocked.uuidString.lowercased())"], "following": []}
        """
        let record = try JSONDecoder().decode(SocialFollowOverviewRecord.self, from: Data(json.utf8))
        func card(_ id: UUID, _ name: String) -> SocialProfileCard {
            SocialProfileCard(userID: id, username: nil, displayName: name, bio: nil, avatarURL: nil,
                              profileVisibility: "public", createdAt: nil, updatedAt: nil)
        }
        let overview = record.overview(cards: [card(ola, "Ola"), card(kari, "Kari"), card(blocked, "X"), card(UUID(), "Ukjent")],
                                       excluding: [blocked])
        XCTAssertTrue(overview.canOpen)
        XCTAssertEqual(overview.followerCount, 4)
        XCTAssertEqual(overview.followers.map(\.resolvedName), ["Kari", "Ola"])
        XCTAssertFalse(SocialFollowOverview.empty.canOpen)
    }

    func testAutomaticPostTitlesFollowTheReader() {
        ATHLTHLocalization.inLanguage(norwegian: true) {
            XCTAssertEqual(ATHLTHFeedPostTitle.text(kind: "workout", title: "Løp completed", metadata: nil), "Løpeøkt fullført")
            XCTAssertEqual(ATHLTHFeedPostTitle.text(kind: "personal_record", title: "New 5-rep PR · Squat",
                                                    metadata: ["reps": "5", "exercise": "Squat"]), "Ny rekord på 5 repetisjoner · Squat")
            XCTAssertTrue(ATHLTHFeedPostTitle.text(kind: "personal_record", title: "New 1 km",
                                                   metadata: ["record_kind": "fastest1K"]).hasPrefix("Ny rekord: "))
            XCTAssertEqual(ATHLTHFeedPostTitle.text(kind: "trophy", title: "Unlocked Marathon", metadata: nil), "Låste opp Marathon")
            XCTAssertEqual(ATHLTHFeedPostTitle.text(kind: "workout", title: "Tur med Malin", metadata: nil), "Tur med Malin")
        }
    }
}
