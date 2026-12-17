import XCTest
@testable import ATHLTH

final class ATHLTHClubFormationTests: XCTestCase {
    func testAllSupportedTeamSizesHaveExactlyOneSlotPerAthlete() {
        for count in 2...20 {
            let rows = ATHLTHClubFormation.rows(for: count)
            XCTAssertEqual(rows.flatMap { $0 }, Array(0..<count))
            XCTAssertTrue(rows.allSatisfy { !$0.isEmpty && $0.count <= 4 })
        }
    }
    func testElevenPlayerFormation() {
        XCTAssertEqual(ATHLTHClubFormation.rows(for: 11).map { $0.count }, [3,3,4,1])
    }
}
