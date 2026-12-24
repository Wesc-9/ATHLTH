import XCTest
@testable import ATHLTH

final class ATHLTHAchievementShowcaseTests: XCTestCase {
    func testMixedSelectionSurvivesAccountRoundTripInOrder() {
        let selection: [ATHLTHShowcaseItem] = [
            .record(.fastest1K), .award("run.medal"), .record(.longestRun), .award("signature.marathon")
        ]
        let raw = ATHLTHShowcaseItem.encode(selection)
        let stored = ATHLTHShowcaseItem.serverKeys(raw)
        XCTAssertEqual(stored.count, 4)
        XCTAssertEqual(ATHLTHShowcaseItem.decode(ATHLTHShowcaseItem.fromServer(stored)), selection)
    }

    func testLegacyRecordsAndTrophiesAreReadWithoutMutatingEither() {
        let old = ProfileFeaturedRecordKind.encodedSelection([.fastest1K, .longestRun])
        let items = ATHLTHShowcaseItem.decode(old, legacyAwards: ["medal", "cup", "extra"])
        XCTAssertEqual(items, [.record(.fastest1K), .record(.longestRun), .award("medal"), .award("cup")])
        XCTAssertEqual(ATHLTHShowcaseItem.serverKeys(old), ["fastest1K", "longestRun"])
    }

    func testExplicitEmptyDoesNotRestoreLegacyTrophiesAfterLogin() {
        let raw = ATHLTHShowcaseItem.encode([])
        let readBack = ATHLTHShowcaseItem.fromServer(ATHLTHShowcaseItem.serverKeys(raw))
        XCTAssertTrue(ATHLTHShowcaseItem.isUnified(readBack))
        XCTAssertEqual(ATHLTHShowcaseItem.decode(readBack, legacyAwards: ["old"]), [])
    }

    func testFourSlotLimitAndRemovingOnlySelectedAward() {
        let items: [ATHLTHShowcaseItem] = [.record(.fastest1K), .award("a"), .award("b"), .record(.longestRun)]
        XCTAssertEqual(ATHLTHShowcaseItem.toggled(.award("c"), in: items), items)
        XCTAssertEqual(ATHLTHShowcaseItem.toggled(.award("a"), in: items), [.record(.fastest1K), .award("b"), .record(.longestRun)])
        XCTAssertEqual(ATHLTHShowcaseItem.decode(ATHLTHShowcaseItem.encode(items + items)), items)
    }

    func testSwappingKeepsThePlaceAndNeverShowsTheSameTwice() {
        let items: [ATHLTHShowcaseItem] = [.record(.fastest1K), .award("a"), .record(.longestRun)]
        XCTAssertEqual(ATHLTHShowcaseItem.replacing(.award("a"), with: .award("b"), in: items),
                       [.record(.fastest1K), .award("b"), .record(.longestRun)])
        XCTAssertEqual(ATHLTHShowcaseItem.replacing(.award("a"), with: .record(.fastest1K), in: items),
                       [.award("a"), .record(.fastest1K), .record(.longestRun)])
        XCTAssertEqual(ATHLTHShowcaseItem.replacing(.award("missing"), with: .award("b"), in: items), items)
    }

    func testLegacyRecordEditorRetainsAwards() {
        let items: [ATHLTHShowcaseItem] = [.award("a"), .record(.fastest1K), .award("b")]
        let updated = ATHLTHShowcaseItem.replacingRecords([.fastest5K, .fastest10K, .longestRun], in: items)
        XCTAssertEqual(updated, [.award("a"), .record(.fastest5K), .award("b"), .record(.fastest10K)])
        XCTAssertEqual(ProfileFeaturedRecordKind.decodedSelection(from: ATHLTHShowcaseItem.encode(updated)), [.fastest5K, .fastest10K])
    }
}
