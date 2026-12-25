import XCTest
@testable import ATHLTH

final class CommunityDiscoveryAndRefreshSearchTests: XCTestCase {
    func testCaseInsensitiveAndNorwegianDiacriticInsensitiveSearch() {
        XCTAssertTrue(ATHLTHCommunityDiscoveryPolicy.matches(
            "trening", in: ["Tréningsklubben", "Tur i fjellet"]
        ))
        XCTAssertTrue(ATHLTHCommunityDiscoveryPolicy.matches(
            "KVELD", in: ["Løping på kvelden"]
        ))
    }

    func testSearchMatchesAllWordsAcrossFields() {
        XCTAssertTrue(ATHLTHCommunityDiscoveryPolicy.matches(
            "Bodø løpetur", in: ["Løpetur", "Bodø sentrum"]
        ))
        XCTAssertFalse(ATHLTHCommunityDiscoveryPolicy.matches(
            "Bodø styrke", in: ["Løpetur", "Bodø sentrum"]
        ))
    }

    func testEmptySearchMatchesPublicRecords() {
        XCTAssertTrue(ATHLTHCommunityDiscoveryPolicy.matches("   ", in: []))
    }
}

