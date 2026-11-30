import XCTest
import UIKit

final class ATHLTHHomeScrollPerformanceTests: XCTestCase {
    @MainActor
    func testHomeScrollingPerformance() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-tab=0"]
        app.launch()
        let scroll = UIDevice.current.userInterfaceIdiom == .pad
            ? app.scrollViews["athlth-ipad-home-scroll"]
            : app.scrollViews.firstMatch
        try measureScrolling(app, scroll: scroll, area: "HOME")
    }

    @MainActor
    func testExerciseLibraryScrollingPerformance() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-library=exercises"]
        app.launch()
        let scroll = app.scrollViews["athlth-exercise-library-scroll"]
        try measureScrolling(app, scroll: scroll, area: "EXERCISE_LIBRARY")
    }

    @MainActor
    func testHomeLaunchPerformance() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-tab=0"]
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTApplicationLaunchMetric()], options: options) {
            app.launch()
            app.terminate()
        }
    }

    // Separate workload for Instruments. Do not mix profiler overhead into
    // the baseline measure() results. Timestamps are UTC Unix seconds.
    @MainActor
    func testInstrumentsHomeWorkload() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-tab=0"]
        app.launch()
        let scroll = UIDevice.current.userInterfaceIdiom == .pad
            ? app.scrollViews["athlth-ipad-home-scroll"]
            : app.scrollViews.firstMatch
        try runProfileWorkload(app, scroll: scroll, area: "HOME")
    }

    @MainActor
    func testInstrumentsLibraryWorkload() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-library=exercises"]
        app.launch()
        try runProfileWorkload(app, scroll: app.scrollViews["athlth-exercise-library-scroll"], area: "LIBRARY")
    }

    @MainActor
    private func runProfileWorkload(_ app: XCUIApplication, scroll: XCUIElement, area: String) throws {
        XCTAssertTrue(scroll.waitForExistence(timeout: 60))
        XCTAssertTrue(scroll.isHittable)
        let started = Date().timeIntervalSince1970
        print("ATHLTH_PROFILE_BEGIN \(area) \(started)")
        let deadline = ProcessInfo.processInfo.systemUptime + 90
        var cycles = 0
        repeat {
            scroll.swipeUp()
            scroll.swipeDown()
            cycles += 1
        } while ProcessInfo.processInfo.systemUptime < deadline
        print("ATHLTH_PROFILE_END \(area) \(Date().timeIntervalSince1970) cycles=\(cycles)")
        XCTAssertGreaterThan(cycles, 0)
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    private func measureScrolling(_ app: XCUIApplication, scroll: XCUIElement, area: String) throws {
        XCTAssertTrue(scroll.waitForExistence(timeout: 60))
        XCTAssertTrue(scroll.isHittable)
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
            print("ATHLTH_\(area)_SCROLL cycles=\(cycles)")
        }
    }
}
