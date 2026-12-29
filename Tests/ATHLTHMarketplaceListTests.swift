import XCTest
@testable import ATHLTH

final class ATHLTHMarketplaceListTests: XCTestCase {
    private func listing(kind: String = "route", source: String = "community_route",
                         summary: String = "7.5 km", creator: String = "stian") throws -> ATHLTHMarketplaceListing {
        let json = """
        {"id":"\(UUID().uuidString)","owner_id":"\(UUID().uuidString)","kind":"\(kind)","source_type":"\(source)",
        "title":"Test","summary":"\(summary)","creator_username":"\(creator)","visibility":"public",
        "download_count":0,"rating_count":0,"average_rating":null,"has_update":false,"review_version":1}
        """
        return try JSONDecoder().decode(ATHLTHMarketplaceListing.self, from: Data(json.utf8))
    }

    func testTheLineUnderTheTitleSaysWhatAndWho() throws {
        XCTAssertEqual(try listing().listSubtitle, ATHLTHMetricText.kilometers(7.5) + " · @stian")
        XCTAssertEqual(try listing(kind: "plan", source: "social_plan", summary: "Eight weeks", creator: "").listSubtitle, "Eight weeks")
        XCTAssertEqual(try listing(kind: "workout", source: "publication", summary: "").listSubtitle, "@stian")
    }

    func testTheMarketplaceAndFavoritesShareColoursAndPictures() {
        XCTAssertEqual(ATHLTHMarketplaceKind.exercise.tint, LibraryFavoriteKind.exercise.tint)
        XCTAssertEqual(ATHLTHMarketplaceKind.route.symbol, LibraryFavoriteKind.route.systemImage)
        XCTAssertEqual(LibraryFavoriteKind.exercise.tint, ATHLTHTheme.accent, "ATHLTH blue, not purple")
    }

    func testMyContentCounts() {
        XCTAssertTrue(ATHLTHMyContentCopy.amount(1, of: .workout).hasPrefix("1 "))
        XCTAssertNotEqual(ATHLTHMyContentCopy.amount(1, of: .route).dropFirst(2),
                          ATHLTHMyContentCopy.amount(2, of: .route).dropFirst(2))
        XCTAssertFalse(ATHLTHMyContentCopy.amount(0, of: .plan).contains("0"))
    }

    @MainActor
    func testEveryDownloadSaysWhereItWent() {
        for kind in ATHLTHMarketplaceKind.allCases {
            XCTAssertFalse(ATHLTHMarketplaceDownloads.savedText(kind).isEmpty)
        }
    }
}
