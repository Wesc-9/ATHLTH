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
}
