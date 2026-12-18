import XCTest
@testable import ATHLTH

final class ATHLTHClubFormationTests: XCTestCase {
    func testOnlyUnadjustedTotalTimeUsesAutomaticHandicap() {
        XCTAssertEqual(ClubAgreementRules.policy("normal", metric: "time", aggregation: "total"), "handicap")
        XCTAssertEqual(ClubAgreementRules.policy("cancel", metric: "time", aggregation: "total"), "cancel")
        XCTAssertEqual(ClubAgreementRules.policy("normal", metric: "time", aggregation: "average"), "normal")
        XCTAssertEqual(ClubAgreementRules.policy("normal", metric: "distance", aggregation: "total"), "normal")
    }

    func testClubSeasonTurnsAtOsloMidnight() throws {
        let instant = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-31T23:00:00Z"))
        XCTAssertEqual(ClubAgreementRules.season(instant.addingTimeInterval(-1)), 2026)
        XCTAssertEqual(ClubAgreementRules.season(instant), 2027)
    }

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
    func testClubAggregationRequiresCompleteTeamAndUsesCorrectDirection() {
        XCTAssertEqual(ATHLTHClubScoringRule.aggregate([10, 20, 30], teamSize: 3, mode: "average", metric: "repetitions"), 20)
        XCTAssertEqual(ATHLTHClubScoringRule.aggregate([10, 20, 30], teamSize: 3, mode: "total", metric: "repetitions"), 60)
        XCTAssertEqual(ATHLTHClubScoringRule.aggregate([10, 20, 30], teamSize: 3, mode: "best", metric: "repetitions"), 30)
        XCTAssertEqual(ATHLTHClubScoringRule.aggregate([10, 20, 30], teamSize: 3, mode: "best", metric: "time"), 10)
        XCTAssertNil(ATHLTHClubScoringRule.aggregate([10, 20], teamSize: 3, mode: "average", metric: "time"))
        XCTAssertNil(ATHLTHClubScoringRule.aggregate([0, 20, 30], teamSize: 3, mode: "best", metric: "time"))
        XCTAssertNil(ATHLTHClubScoringRule.aggregate([.nan, 20, 30], teamSize: 3, mode: "best", metric: "repetitions"))
    }
    func testAccessibilityFormationHasAtMostTwoPlayersPerRow() {
        for count in 2...20 {
            let rows = ATHLTHClubFormation.rows(for: count, maxColumns: 2)
            XCTAssertEqual(rows.flatMap { $0 }, Array(0..<count))
            XCTAssertTrue(rows.allSatisfy { !$0.isEmpty && $0.count <= 2 })
        }
    }
}
