import XCTest
@testable import ATHLTH

final class ATHLTHBodyMeasurementChartProjectionTests: XCTestCase {
    private func readings(_ count: Int) -> [ATHLTHBodyMeasurement] {
        (0..<count).map { index in
            ATHLTHBodyMeasurement(metric: .waist, value: Double(75 + index % 7), date: Date(timeIntervalSince1970: Double(index) * 86_400))
        }
    }

    func testSmallHistoryIsNotChanged() {
        let values = readings(10)
        XCTAssertEqual(ATHLTHBodyMeasurementChartProjection.sample(values), values)
    }

    func testLargeChartKeepsBoundsChronologyAndExtremes() {
        var values = readings(1_000)
        values[170].value = 130
        values[834].value = 42
        let chart = ATHLTHBodyMeasurementChartProjection.sample(values, limit: 80)
        XCTAssertLessThanOrEqual(chart.count, 80)
        XCTAssertEqual(chart.first, values.first)
        XCTAssertEqual(chart.last, values.last)
        XCTAssertTrue(chart.contains(values[170]))
        XCTAssertTrue(chart.contains(values[834]))
        XCTAssertEqual(chart.map(\.date), chart.map(\.date).sorted())
        XCTAssertEqual(values.count, 1_000)
    }

    func testEmptyAndSmallLimitsAreSafe() {
        let values = readings(10)
        XCTAssertTrue(ATHLTHBodyMeasurementChartProjection.sample([], limit: 2).isEmpty)
        XCTAssertTrue(ATHLTHBodyMeasurementChartProjection.sample(values, limit: 0).isEmpty)
        XCTAssertEqual(ATHLTHBodyMeasurementChartProjection.sample(values, limit: 1), Array(values.suffix(1)))
        XCTAssertEqual(ATHLTHBodyMeasurementChartProjection.sample(values, limit: 2), [values[0], values[9]])
    }
}
