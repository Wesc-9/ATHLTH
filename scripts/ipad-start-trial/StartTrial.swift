import XCTest

/// Starts the installed app on an iPad and writes down which panels are open.
final class StartTrial: XCTestCase {
    private var out: String { ProcessInfo.processInfo.environment["OUT"] ?? "/tmp" }
    private var bundle: String { ProcessInfo.processInfo.environment["APP"] ?? "" }
    private var notes = ""

    @MainActor
    func testStart() throws {
        continueAfterFailure = true
        for (name, side) in [("portrait", UIDeviceOrientation.portrait), ("landscape", .landscapeLeft)] {
            for trial in ["today", "double", "automatic"] {
                let app = XCUIApplication(bundleIdentifier: bundle)
                app.launchArguments = [
                    "--athlth-compatibility-preview", "--athlth-store-demo",
                    "--athlth-iphone-production-root-smoke", "--athlth-ipad-start=\(trial)",
                    "-AppleLanguages", "(nb)", "-AppleLocale", "nb_NO", "-settings.language", "nb",
                ]
                app.terminate()
                XCUIDevice.shared.orientation = side
                sleep(2)
                app.launch()
                let label = "\(name)-\(trial)"
                _ = app.scrollViews["athlth-ipad-home-scroll"].waitForExistence(timeout: 90)
                sleep(1)
                look(app, "\(label)-1-start")
                sleep(6)
                look(app, "\(label)-2-settled")
                toggleMenu(app)
                look(app, "\(label)-3-menu-tapped")
                toggleMenu(app)
                look(app, "\(label)-4-menu-tapped-again")
                let handle = app.buttons["athlth-ipad-message-edge"].firstMatch
                if handle.exists, handle.isHittable {
                    handle.tap()
                    sleep(3)
                    look(app, "\(label)-5-messages-tapped")
                } else {
                    notes += "\(label): no message handle to tap\n"
                }
                if trial != "today" {
                    // Closed and opened again.
                    XCUIDevice.shared.press(.home)
                    sleep(3)
                    app.terminate()
                    sleep(1)
                    app.launch()
                    _ = app.scrollViews["athlth-ipad-home-scroll"].waitForExistence(timeout: 90)
                    sleep(6)
                    look(app, "\(label)-6-opened-again")
                }
                try? notes.write(toFile: "\(out)/ipad-start.txt", atomically: true, encoding: .utf8)
            }
        }
    }

    @MainActor
    private func toggleMenu(_ app: XCUIApplication) {
        let named = app.buttons.matching(NSPredicate(
            format: "identifier == 'ToggleSidebar' OR label CONTAINS[c] 'sidebar' OR label CONTAINS[c] 'sidestolpe' OR label CONTAINS[c] 'sidepanel' OR label CONTAINS[c] 'sidefelt' OR label CONTAINS[c] 'sidemeny'"
        ))
        for index in 0..<named.count {
            let button = named.element(boundBy: index)
            if button.isHittable { button.tap(); sleep(3); return }
        }
        notes += "no menu button; buttons: \(app.buttons.allElementsBoundByIndex.prefix(30).map { "\($0.identifier)|\($0.label)" })\n"
    }

    @MainActor
    private func look(_ app: XCUIApplication, _ name: String) {
        let menu = app.descendants(matching: .any)["athlth-ipad-sidebar-home"].firstMatch
        let handle = app.buttons["athlth-ipad-message-edge"].firstMatch
        let messages = app.staticTexts["Meldinger"].firstMatch
        notes += "\(name): menu \(menu.exists && menu.isHittable), messages \(messages.exists && messages.isHittable), handle \(handle.exists && handle.isHittable), window \(app.windows.firstMatch.frame.size)\n"
        let picture = XCUIScreen.main.screenshot().image
        let size = CGSize(width: picture.size.width / 2, height: picture.size.height / 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            picture.draw(in: CGRect(origin: .zero, size: size))
        }
        try? small.jpegData(compressionQuality: 0.8)?
            .write(to: URL(fileURLWithPath: "\(out)/ipad-start-\(name).jpg"))
    }
}
