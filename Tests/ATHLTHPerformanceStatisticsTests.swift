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

    func testNear120HzIntervalsAreCountedSeparatelyFrom60And80Hz() throws {
        let intervals = [1.0 / 120, 1.0 / 120, 1.0 / 80, 1.0 / 60, 0.025]
        let percent = try XCTUnwrap(ATHLTHRefreshCadenceStatistics.near120Percent(intervals))
        XCTAssertEqual(percent, 40, accuracy: 0.001)
    }

    func testNear120HzDoesNotInventMeasurements() throws {
        XCTAssertNil(ATHLTHRefreshCadenceStatistics.near120Percent([.nan, .infinity, 0, -1]))
        XCTAssertEqual(try XCTUnwrap(ATHLTHRefreshCadenceStatistics.near120Percent([1.0 / 60])), 0)
        XCTAssertEqual(try XCTUnwrap(ATHLTHRefreshCadenceStatistics.near120Percent([1.0 / 120])), 100)
    }

    func testOverlappingScrollSurfacesKeepPriorityUntilBothEnd() {
        let first = UUID()
        let second = UUID()
        var state = ATHLTHScrollPhaseState()
        XCTAssertFalse(state.isScrolling)
        state.set(source: first, active: true)
        state.set(source: first, active: true)
        state.set(source: second, active: true)
        state.set(source: first, active: false)
        XCTAssertTrue(state.isScrolling)
        state.set(source: second, active: false)
        XCTAssertFalse(state.isScrolling)
        state.set(source: second, active: false)
        XCTAssertFalse(state.isScrolling)
    }

}
