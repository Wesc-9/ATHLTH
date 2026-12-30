import XCTest
import UIKit

final class ATHLTHHomeScrollPerformanceTests: XCTestCase {
    @MainActor
    func testPhoneExploreSearchIsAboveRouteShortcuts() throws {
        guard UIDevice.current.userInterfaceIdiom != .pad else {
            throw XCTSkip("Studio keeps its existing top search controls")
        }
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-tab=3"]
        app.launch()
        let search = app.textFields["athlth-explore-search"].firstMatch
        let discover = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@ OR label == %@",
            "athlth-explore-discover-route", "Discover a route", "Oppdag rute"
        )).firstMatch
        continueAfterFailure = false
        XCTAssertTrue(search.waitForExistence(timeout: 60), "Map search must be exposed")
        XCTAssertTrue(discover.waitForExistence(timeout: 15),
                      "The discover-route button must remain independently accessible")
        XCTAssertTrue(search.isHittable && discover.isHittable)
        XCTAssertLessThanOrEqual(search.frame.maxY, discover.frame.minY + 2)
        XCTAssertGreaterThanOrEqual(discover.frame.height, 44)
        let closeSearch = app.buttons["athlth-explore-search-close"].firstMatch
        // The field is exposed as the whole row, icon included, so the icon is
        // just inside its leading edge. A tap before that edge hits the map.
        XCTAssertGreaterThanOrEqual(search.frame.height, 44)
        search.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .withOffset(CGVector(dx: 23, dy: 0)).tap()
        XCTAssertTrue(closeSearch.waitForExistence(timeout: 15),
                      "The search icon did not open the search\n" + app.debugDescription)
        closeSearch.tap()
        XCTAssertTrue(closeSearch.waitForNonExistence(timeout: 15))
        search.tap()
        XCTAssertTrue(closeSearch.waitForExistence(timeout: 15),
                      "The search field did not open the search\n" + app.debugDescription)
        // The athlete writes in the field itself, and no sheet opens.
        search.typeText("qzx")
        // A slow simulator can still be writing when typeText returns. Every
        // letter must arrive, in order.
        let written = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "qzx"), object: search)
        _ = XCTWaiter.wait(for: [written], timeout: 10)
        XCTAssertEqual(search.value as? String, "qzx")
        XCTAssertTrue(app.descendants(matching: .any)["athlth-explore-search-results"].firstMatch
            .waitForExistence(timeout: 10))
        XCTAssertEqual(app.sheets.count, 0)
        closeSearch.tap()
        XCTAssertTrue(closeSearch.waitForNonExistence(timeout: 15))
        XCTAssertTrue(search.waitForExistence(timeout: 15))
    }

    @MainActor
    func testHomeScrollingPerformance() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-tab=0",
                               "--athlth-home-social-scroll-fixture"]
        app.launch()
        let scroll = UIDevice.current.userInterfaceIdiom == .pad
            ? app.scrollViews["athlth-ipad-home-scroll"]
            : app.scrollViews["athlth-home-dashboard-scroll"].firstMatch
        if UIDevice.current.userInterfaceIdiom != .pad {
            XCTAssertTrue(scroll.waitForExistence(timeout: 60))
            let feed = app.descendants(matching: .any)["athlth-home-recent-vertical-feed"].firstMatch
            for _ in 0..<10 {
                if feed.exists && feed.isHittable { break }
                scroll.swipeUp()
            }
            XCTAssertTrue(feed.exists && feed.isHittable, "Mixed social activity feed was not exercised")
            // Scrolling to the end continues the feed by itself, so the
            // button may be gone before it can be tapped. Exercise later
            // batches by scrolling, as an athlete does.
            for _ in 0..<12 { scroll.swipeUp() }
            XCTAssertEqual(app.state, .runningForeground)
            for _ in 0..<12 { scroll.swipeDown() }
        }
        try measureScrolling(app, scroll: scroll, area: "HOME")
    }

    @MainActor
    func testSettingsScrollingPerformance() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-settings"]
        app.launch()
        let root = app.scrollViews["athlth-settings-scroll"].firstMatch
        XCTAssertTrue(root.waitForExistence(timeout: 60))
        try measureScrolling(app, scroll: root, area: "SETTINGS")
        // Account & security is now at the bottom of Settings.
        let account = try revealAccountSecurity(in: app, scroll: root)
        account.tap()
        let security = app.scrollViews["athlth-account-security-scroll"].firstMatch
        XCTAssertTrue(security.waitForExistence(timeout: 30))
        // XCTest only permits one measure block per method. Exercise nested
        // navigation separately and assert the production page stays alive.
        for _ in 0..<8 {
            security.swipeUp()
            security.swipeDown()
        }
        XCTAssertEqual(app.state, .runningForeground)
    }

    @MainActor
    func testAccountSecurityScrollingPerformance() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-settings"]
        app.launch()
        let root = app.scrollViews["athlth-settings-scroll"].firstMatch
        XCTAssertTrue(root.waitForExistence(timeout: 60))
        let account = try revealAccountSecurity(in: app, scroll: root)
        account.tap()
        let security = app.scrollViews["athlth-account-security-scroll"].firstMatch
        try measureScrolling(app, scroll: security, area: "ACCOUNT_SECURITY")
    }

    @MainActor
    private func revealAccountSecurity(in app: XCUIApplication, scroll: XCUIElement) throws -> XCUIElement {
        let account = app.descendants(matching: .any)["athlth-settings-account-security"].firstMatch
        for _ in 0..<12 {
            if account.exists && account.isHittable { return account }
            scroll.swipeUp()
        }
        XCTAssertTrue(account.exists && account.isHittable,
                      "Account & security must be reachable at the bottom of Settings")
        return account
    }

    @MainActor
    func testExerciseLibraryScrollingPerformance() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-library=exercises"]
        app.launch()
        let scroll = try exerciseScroll(in: app)
        try measureScrolling(app, scroll: scroll, area: "EXERCISE_LIBRARY")
    }

    @MainActor
    func testWorkoutStudioScrollingPerformance() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-workout-studio"]
        app.launch()
        try enterWorkoutBuilder(app)
        let scroll = app.scrollViews["athlth-workout-studio-scroll"]
        XCTAssertTrue(scroll.waitForExistence(timeout: 60))
        let header = app.buttons["athlth-interval-adjust"].firstMatch
        for _ in 0..<5 {
            if header.exists && header.isHittable { break }
            scroll.swipeUp()
        }
        XCTAssertTrue(header.exists && header.isHittable)
        // The advanced canvas now shows real editable rows directly,
        // instead of the two old representative compact rows. Keep the
        // separate full-sequence and performance checks below.
        XCTAssertTrue(scroll.buttons["athlth-interval-inline-step-1"].firstMatch.exists)
        XCTAssertTrue(scroll.buttons["athlth-interval-inline-step-2"].firstMatch.exists)
        XCTAssertFalse(app.scrollViews["athlth-interval-detail-scroll"].exists)
        header.tap()
        let adjustment = app.navigationBars.matching(NSPredicate(
            format: "identifier == %@ OR identifier == %@", "Adjust interval", "Juster intervall"
        )).firstMatch
        XCTAssertTrue(adjustment.waitForExistence(timeout: 15))
        let cancelAdjustment = adjustment.buttons.matching(NSPredicate(
            format: "label == %@ OR label == %@", "Cancel", "Avbryt"
        )).firstMatch
        XCTAssertTrue(cancelAdjustment.exists && cancelAdjustment.isHittable)
        cancelAdjustment.tap()
        XCTAssertTrue(adjustment.waitForNonExistence(timeout: 15))
        let options = app.buttons["athlth-interval-options"].firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 15) && options.isHittable)
        options.tap()
        // SwiftUI native menus can expose the visible action title rather than
        // its accessibility identifier in the XCTest accessibility hierarchy.
        // Match only the same, localized menu action; still require a real tap
        // and the full seven-step editable sequence below.
        let sequence = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@ OR label == %@",
            "athlth-interval-full-sequence", "Full interval sequence", "Hele intervalloppsettet"
        )).firstMatch
        guard sequence.waitForExistence(timeout: 15), sequence.isHittable else {
            let attachment = XCTAttachment(string: app.debugDescription)
            attachment.name = "Interval overflow accessibility hierarchy"
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTFail("Full interval sequence menu action is missing or not reachable")
            return
        }
        sequence.tap()
        let detail = app.scrollViews["athlth-interval-detail-scroll"]
        XCTAssertTrue(detail.waitForExistence(timeout: 15))
        // Verify each real, editable step, not a container or a text label.
        // The fixture has four efforts and three active recoveries.
        for ordinal in 1...7 {
            let step = detail.buttons["athlth-interval-detail-step-\(ordinal)"].firstMatch
            for _ in 0..<5 {
                if step.exists && step.isHittable { break }
                detail.swipeUp()
            }
            XCTAssertTrue(step.exists && step.isHittable, "Missing or unreachable interval step \(ordinal)")
        }
        XCTAssertFalse(detail.buttons["athlth-interval-detail-step-8"].exists)
        let done = app.navigationBars.buttons.matching(NSPredicate(
            format: "label == %@ OR label == %@", "Done", "Ferdig"
        )).firstMatch
        XCTAssertTrue(done.exists)
        done.tap()
        XCTAssertTrue(scroll.waitForExistence(timeout: 15))
        try measureScrolling(app, scroll: scroll, area: "WORKOUT_STUDIO")
    }

    // Build 150 exhausted the main stack while UIKit was laying out a
    // sheet containing the real workout editor. Exercise that presentation
    // repeatedly in the optimized Release performance job, not a mock view.
    @MainActor
    func testWorkoutStudioRepeatedModalPresentation() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-workout-sheet-reopen"]
        app.launch()
        let open = app.buttons["athlth-ci-open-workout-sheet"]
        XCTAssertTrue(open.waitForExistence(timeout: 60))
        for iteration in 1...8 {
            XCTAssertTrue(open.isHittable, "Cannot open workout sheet on iteration \(iteration)")
            open.tap()
            let cancel = app.buttons["athlth-workout-studio-cancel"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 30), "Workout sheet failed on iteration \(iteration)")
            try enterWorkoutBuilder(app)
            let interval = app.buttons["athlth-interval-adjust"].firstMatch
            let scroll = app.scrollViews["athlth-workout-studio-scroll"].firstMatch
            if scroll.exists {
                for _ in 0..<5 {
                    if interval.exists && interval.isHittable { break }
                    scroll.swipeUp()
                }
                XCTAssertTrue(interval.exists && interval.isHittable, "Missing interval on iteration \(iteration)")
            } else {
                // The wide iPad workbench has separate scroll panels.
                XCTAssertTrue(app.descendants(matching: .any)["athlth-ipad-workout-workbench"].firstMatch.waitForExistence(timeout: 15))
            }
            let finishBuilder = app.buttons["athlth-workout-builder-done"].firstMatch
            XCTAssertTrue(finishBuilder.waitForExistence(timeout: 15))
            XCTAssertTrue(finishBuilder.isHittable)
            finishBuilder.tap()
            XCTAssertTrue(cancel.waitForExistence(timeout: 15))
            XCTAssertTrue(cancel.isHittable, "Cannot cancel workout on iteration \(iteration)")
            cancel.tap()

            // The populated fixture is a draft. Cancel presents a decision
            // sheet; it does not dismiss the editor until the athlete decides.
            let discardID = "athlth-plan-discard-draft"
            let discard = app.buttons[discardID].firstMatch
            XCTAssertTrue(discard.waitForExistence(timeout: 15),
                          "Missing draft decision on iteration \(iteration)")
            let decisionScroll = app.scrollViews.containing(.button, identifier: discardID).firstMatch
            if !discard.isHittable && decisionScroll.exists {
                decisionScroll.swipeUp()
            }
            XCTAssertTrue(discard.isHittable, "Cannot discard test draft on iteration \(iteration)")
            discard.tap()

            XCTAssertTrue(discard.waitForNonExistence(timeout: 15),
                          "Draft decision stayed open on iteration \(iteration)")
            XCTAssertTrue(cancel.waitForNonExistence(timeout: 15),
                          "Workout editor stayed open on iteration \(iteration)")
            let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: open)
            XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 15), .completed,
                           "Workout launcher did not recover on iteration \(iteration)")
            XCTAssertEqual(app.state, .runningForeground)
        }
    }

    // The production setup now starts in the overview. Exercise the same
    // explicit transition the athlete uses, rather than relying on a retired
    // initial Simple/Advanced preference in the fixture.
    @MainActor
    private func enterWorkoutBuilder(_ app: XCUIApplication) throws {
        let openBuilder = app.buttons["athlth-workout-builder-open"].firstMatch
        XCTAssertTrue(openBuilder.waitForExistence(timeout: 30), "Missing workout overview builder action")
        XCTAssertTrue(openBuilder.isHittable)
        openBuilder.tap()
        let finishBuilder = app.buttons["athlth-workout-builder-done"].firstMatch
        XCTAssertTrue(finishBuilder.waitForExistence(timeout: 15), "Builder failed to open")
    }

    // Exact build 153 symbolication identified ChallengeCreationView.
    // Exercise the actual editor repeatedly, including sport-specific rules.
    @MainActor
    func testChallengeEditorRepeatedPresentation() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-challenge-editor"]
        app.launch()
        for sport in ["running", "strength", "walking", "running", "strength", "walking"] {
            let open = app.buttons["athlth-ci-challenge-" + sport]
            XCTAssertTrue(open.waitForExistence(timeout: 60))
            XCTAssertTrue(open.isHittable)
            open.tap()
            let scroll = app.scrollViews["athlth-challenge-editor-scroll"]
            XCTAssertTrue(scroll.waitForExistence(timeout: 30), "Editor failed for " + sport)
            scroll.swipeUp()
            scroll.swipeDown()
            XCTAssertEqual(app.state, .runningForeground)
            let cancel = app.buttons["athlth-challenge-editor-cancel"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 15))
            XCTAssertTrue(cancel.isHittable)
            cancel.tap()
            XCTAssertTrue(cancel.waitForNonExistence(timeout: 15))
            XCTAssertEqual(app.state, .runningForeground)
        }
    }

    // Build 167 exhausted the main stack in the actual MapReader route
    // preview while Swift instantiated ChallengeCreationView. Exercise that
    // path with an owned in-memory route, not a standalone mock card.
    @MainActor
    func testExploreRoutePreviewRepeatedColdLaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview",
                               "--athlth-compatibility-tab=3",
                               "--athlth-explore-route-preview-smoke"]
        for iteration in 1...3 {
            app.launch()
            let title = app.staticTexts.matching(NSPredicate(
                format: "label == %@", "ATHLTH route preview regression"
            )).firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 60),
                          "Route preview did not render on launch \(iteration)")
            if iteration == 1 {
                let size = app.descendants(matching: .any)["athlth-explore-route-preview-size"].firstMatch
                XCTAssertTrue(size.waitForExistence(timeout: 15) && size.isHittable)
                // Standard -> expanded -> compact -> standard. Only the
                // header resize button owns the gesture, not the scroll content.
                for _ in 0..<3 {
                    XCTAssertTrue(size.isHittable)
                    size.tap()
                    XCTAssertEqual(app.state, .runningForeground)
                }
                // The browse dock and search row are intentionally hidden
                // while a route preview owns the map's bottom surface.
                XCTAssertTrue(title.exists)
                let search = app.textFields["athlth-explore-search"].firstMatch
                XCTAssertFalse(search.exists && search.isHittable)
            }
            // Challenges are in the expanded card, one step up from standard.
            let expand = app.descendants(matching: .any)["athlth-explore-route-preview-size"].firstMatch
            XCTAssertTrue(expand.waitForExistence(timeout: 15) && expand.isHittable)
            expand.tap()
            let challenge = app.buttons.matching(NSPredicate(
                format: "identifier == %@ OR label == %@",
                "athlth-explore-route-challenge", "Utfordre venner"
            )).firstMatch
            XCTAssertTrue(challenge.waitForExistence(timeout: 15))
            if !challenge.isHittable {
                let preview = app.scrollViews.firstMatch
                for _ in 0..<4 {
                    if challenge.isHittable || !preview.exists { break }
                    preview.swipeUp()
                }
            }
            XCTAssertTrue(challenge.isHittable, "Route challenge link is unreachable")
            challenge.tap()
            let editor = app.scrollViews["athlth-challenge-editor-scroll"].firstMatch
            XCTAssertTrue(editor.waitForExistence(timeout: 30),
                          "Route challenge destination failed on launch \(iteration)")
            XCTAssertEqual(app.state, .runningForeground)
            app.terminate()
        }
    }

    @MainActor
    func testExploreBrowsingControlsFollowTopAndBottomOrder() {
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-tab=3"]
        app.launch()
        let filters = app.descendants(matching: .any)["athlth-explore-category-picker"].firstMatch
        let dock = app.descendants(matching: .any)["athlth-explore-bottom-actions"].firstMatch
        let search = app.textFields["athlth-explore-search"].firstMatch
        XCTAssertTrue(filters.waitForExistence(timeout: 60))
        XCTAssertTrue(dock.waitForExistence(timeout: 15))
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        XCTAssertLessThan(filters.frame.midY, dock.frame.midY)
        // Search is the top row inside the one bottom card.
        XCTAssertGreaterThanOrEqual(search.frame.minY, dock.frame.minY - 1)
        XCTAssertLessThan(search.frame.midY, dock.frame.midY)
        let visibleSearch = app.buttons["athlth-explore-search-visible-area"].firstMatch
        if visibleSearch.exists {
            XCTAssertLessThan(filters.frame.midY, visibleSearch.frame.midY)
            XCTAssertLessThan(visibleSearch.frame.midY, dock.frame.midY)
        }
    }

    @MainActor
    func testExploreMapPanAndZoomPerformance() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--athlth-compatibility-preview", "--athlth-compatibility-tab=3"]
        app.launch()
        let permissionMonitor = addUIInterruptionMonitor(withDescription: "Map location permission") { alert in
            let buttons = alert.buttons
            for label in ["Allow While Using App", "Tillat mens appen er i bruk", "Allow Once", "Tillat én gang", "Don't Allow", "Ikke tillat"] {
                if buttons[label].exists { buttons[label].tap(); return true }
            }
            return false
        }
        defer { removeUIInterruptionMonitor(permissionMonitor) }
        let identified = app.descendants(matching: .any)["athlth-explore-map"].firstMatch
        let map = identified.waitForExistence(timeout: 30) ? identified : app.maps.firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 60))
        // Resolve an optional location permission before taking measurements.
        map.tap()
        XCTAssertTrue(map.isHittable)
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(application: app),
                          XCTMemoryMetric(application: app)], options: options) {
            map.swipeLeft()
            map.swipeRight()
            map.pinch(withScale: 1.25, velocity: 1)
            map.pinch(withScale: 0.8, velocity: -1)
        }
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertTrue(map.exists)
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
        }
        app.terminate()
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
        let scroll = try exerciseScroll(in: app)
        try runProfileWorkload(app, scroll: scroll, area: "LIBRARY")
    }

    @MainActor
    private func exerciseScroll(in app: XCUIApplication) throws -> XCUIElement {
        let scroll = app.scrollViews["athlth-exercise-library-scroll"]
        if !scroll.waitForExistence(timeout: 20), UIDevice.current.userInterfaceIdiom == .pad {
            // Exercise actual Studio navigation; never measure a substitute scroll view.
            let library = app.buttons["athlth-ipad-training-library-open"]
            if library.waitForExistence(timeout: 10), library.isHittable {
                library.tap()
            }
            let exercises = app.buttons["athlth-ipad-library-nav-exercises"]
            if exercises.waitForExistence(timeout: 10), exercises.isHittable {
                exercises.tap()
            }
        }
        guard scroll.waitForExistence(timeout: 60), scroll.isHittable else {
            let attachment = XCTAttachment(string: app.debugDescription)
            attachment.name = "Exercise library accessibility hierarchy"
            attachment.lifetime = .keepAlways
            add(attachment)
            throw NSError(domain: "ATHLTHPerformance", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Expected exercise library scroll view is missing or not hittable."
            ])
        }
        return scroll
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
