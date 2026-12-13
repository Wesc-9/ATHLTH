import XCTest
@testable import ATHLTH

final class ATHLTHPerformanceStatisticsTests: XCTestCase {
    func testRuntimeDiagnosticsUseBoundedSamplesAndCountFailures() {
        var snapshot = ATHLTHRuntimeDiagnostics.Snapshot()
        for index in 0..<100 { snapshot.record(.history, milliseconds: Double(index)) }
        snapshot.record(.history, milliseconds: 100, failed: true)
        snapshot.record(.home, milliseconds: 300)
        snapshot.record(.history, milliseconds: .nan)
        XCTAssertEqual(snapshot.samples[.history]?.count, 32)
        XCTAssertEqual(snapshot.samples[.history]?.first, 69)
        XCTAssertEqual(snapshot.slowTransactions, 1)
        XCTAssertEqual(snapshot.failedTransactions, 1)
        XCTAssertEqual(snapshot.summary(.community), "—")
    }

    @MainActor
    func testOneAppearancePerSelectionAndNoDelayedCallbacks() {
        let timing = ATHLTHTabAppearanceTiming()
        let home = timing.begin(0)
        XCTAssertEqual(timing.begin(0), home)
        let train = timing.begin(1)
        XCTAssertNil(timing.finish(0, since: home))
        XCTAssertNotNil(timing.finish(1, since: train))
        XCTAssertNil(timing.finish(1, since: train))
        XCTAssertNil(timing.begin(1))
    }

    func testAdminSearchOnlyExposesDiagnosticsWithPermission() {
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("diagnostikk").isEmpty)
        XCTAssertEqual(ATHLTHSettingsShortcut.matches("rapport", admin: true), [.diagnostics])
    }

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

    func testReportIncludesOnlyKnownTimingNames() {
        let lines = ATHLTHPerformance.reportTimingLines([
            "LifecycleStartup": [10, 20, 30],
            "private-account-or-workout-id": [999]
        ])
        XCTAssertEqual(lines.count, 11)
        XCTAssertTrue(lines.contains("WatchNativeRequest: not measured"))
        XCTAssertTrue(lines.contains { $0.hasPrefix("LifecycleStartup:") && $0.contains("n=3") })
        XCTAssertTrue(lines.contains("PhoneWorkoutFinish: not measured"))
        XCTAssertFalse(lines.joined().contains("private-account-or-workout-id"))
        XCTAssertFalse(lines.joined().contains("999"))
    }

    func testReportRejectsInvalidSamplesAndBoundsHistory() {
        let lines = ATHLTHPerformance.reportTimingLines([
            "LifecycleStartup": Array(repeating: 10, count: 40) + [.nan, .infinity, -1],
            "PhoneWorkoutFinish": [.nan, -1]
        ])
        XCTAssertTrue(lines.contains { $0.hasPrefix("LifecycleStartup:") && $0.contains("n=32") })
        XCTAssertTrue(lines.contains("PhoneWorkoutFinish: not measured"))
    }

    func testBatchedTimingSamplesRetainBoundedHistoryAndIgnoreInvalidValues() {
        let result = ATHLTHPerformance.mergingTimingSamples([
            "WatchNativeAdmission": Array(repeating: 10, count: 32),
            "WatchNativeHandoff": [20]
        ], samples: [
            "WatchNativeAdmission": 30, "WatchNativeHandoff": 40,
            "WatchNativeRequest": .nan, "invalid": -1
        ])
        XCTAssertEqual(result["WatchNativeAdmission"]?.count, 32)
        XCTAssertEqual(result["WatchNativeAdmission"]?.last, 30)
        XCTAssertEqual(result["WatchNativeHandoff"], [20, 40])
        XCTAssertNil(result["WatchNativeRequest"])
        XCTAssertNil(result["invalid"])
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
