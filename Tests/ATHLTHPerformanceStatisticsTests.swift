import XCTest
@testable import ATHLTH

final class ATHLTHPerformanceStatisticsTests: XCTestCase {
    func testMedianAveragesMiddleValuesForEvenCount() throws {
        let stats = try XCTUnwrap(ATHLTHPerformance.statistics([40, 10, 30, 20]))
        XCTAssertEqual(stats.median, 25)
        XCTAssertEqual(stats.p95, 40)
    }

    func testOddMedianAndNearestRankP95() throws {
        let stats = try XCTUnwrap(ATHLTHPerformance.statistics((1...21).reversed().map(Double.init)))
        XCTAssertEqual(stats.median, 11)
        XCTAssertEqual(stats.p95, 20)
    }

    func testInvalidAndEmptySamplesAreNotReportedAsZero() throws {
        XCTAssertNil(ATHLTHPerformance.statistics([]))
        XCTAssertNil(ATHLTHPerformance.statistics([.nan, .infinity, -1]))
        let stats = try XCTUnwrap(ATHLTHPerformance.statistics([.nan, 12, -.infinity, -3]))
        XCTAssertEqual(stats.median, 12)
        XCTAssertEqual(stats.p95, 12)
    }
}
