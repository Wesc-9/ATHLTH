import XCTest
@testable import ATHLTH

final class ATHLTHClubLinkTests: XCTestCase {
    func testWebAndAppLinksRoundTripAndStaySeparateFromProfiles() {
        let id = UUID()
        let link = ATHLTHClubLink(id: id)
        XCTAssertEqual(ATHLTHClubLink.parse(link.url)?.id, id)
        XCTAssertEqual(ATHLTHClubLink.parse(link.appURL)?.id, id)
        XCTAssertNil(ATHLTHProfileLink.parse(link.url))
        XCTAssertNil(ATHLTHProfileLink.parse(link.appURL))
        XCTAssertNil(ATHLTHClubLink.parse(ATHLTHProfileLink(id: id).url))
        XCTAssertNil(ATHLTHClubLink.parse(URL(string: "https://example.com/p/?klubb=abc")!))
    }
}
