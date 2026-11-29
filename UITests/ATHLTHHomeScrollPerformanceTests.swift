import XCTest

final class ATHLTHHomeScrollPerformanceTests: XCTestCase {
    @MainActor
    func testHomeScrollingPerformance() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-tab=0"]
        app.launch()
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 60))
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTClockMetric(), XCTOSSignpostMetric.scrollingAndDecelerationMetric, XCTMemoryMetric(application: app), XCTCPUMetric(application: app)], options: options) {
            let deadline = ProcessInfo.processInfo.systemUptime + 60
            var cycles = 0
            repeat {
                scroll.swipeUp()
                scroll.swipeDown()
                cycles += 1
            } while ProcessInfo.processInfo.systemUptime < deadline
            XCTAssertGreaterThan(cycles, 0)
            XCTAssertEqual(app.state, .runningForeground)
            print("ATHLTH_HOME_SCROLL cycles=\(cycles)")
        }
    }
}
