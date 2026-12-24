import XCTest

/// Starts the installed app on an iPad and writes down which panels are open.
/// One test for each way of showing the messages, so one failure stops only itself.
final class StartTrial: XCTestCase {
    private var out: String { ProcessInfo.processInfo.environment["OUT"] ?? "/tmp" }
    private var bundle: String { ProcessInfo.processInfo.environment["APP"] ?? "" }
    private var device: String { ProcessInfo.processInfo.environment["DEVICE_LABEL"] ?? "ipad" }

    @MainActor func test1Detail() { walk("detail") }
    @MainActor func test2DetailAuto() { walk("detailauto") }
    @MainActor func test3Closure() { walk("closure") }
    @MainActor func test4Own() { walk("own") }
    @MainActor func test5DetailOpenedAgain() { openAgain("detail") }
    @MainActor func test6OwnOpenedAgain() { openAgain("own") }

    @MainActor
    private func start(_ trial: String, _ side: UIDeviceOrientation) -> XCUIApplication {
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
        _ = app.scrollViews["athlth-ipad-home-scroll"].waitForExistence(timeout: 90)
        sleep(1)
        return app
    }

    @MainActor
    private func walk(_ trial: String) {
        continueAfterFailure = true
        var app = start(trial, .portrait)
        look(app, "\(trial)-01-portrait-start")
        sleep(5)
        look(app, "\(trial)-02-portrait-settled")
        toggleMenu(app, trial)
        look(app, "\(trial)-03-portrait-menu-tapped")
        toggleMenu(app, trial)
        look(app, "\(trial)-04-portrait-menu-tapped-again")
        openMessages(app, trial)
        look(app, "\(trial)-05-portrait-messages")
        closeMessages(app, trial)
        look(app, "\(trial)-06-portrait-messages-closed")
        openMessages(app, trial)
        look(app, "\(trial)-07-portrait-messages-second-time")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(4)
        look(app, "\(trial)-08-turned-landscape")
        closeMessages(app, trial)
        look(app, "\(trial)-09-landscape-messages-closed")
        toggleMenu(app, trial)
        look(app, "\(trial)-10-landscape-menu-tapped")
        XCUIDevice.shared.orientation = .portrait
        sleep(4)
        look(app, "\(trial)-11-turned-portrait")
        app = start(trial, .landscapeLeft)
        sleep(4)
        look(app, "\(trial)-12-landscape-start")
        XCUIDevice.shared.orientation = .portrait
    }

    /// Messages are left open, then the app is closed completely and opened again.
    @MainActor
    private func openAgain(_ trial: String) {
        continueAfterFailure = true
        let app = start(trial, .portrait)
        openMessages(app, trial)
        look(app, "\(trial)-20-messages-left-open")
        XCUIDevice.shared.press(.home)
        sleep(4)
        app.activate()
        sleep(4)
        look(app, "\(trial)-21-back-from-background")
        XCUIDevice.shared.press(.home)
        sleep(4)
        app.terminate()
        _ = app.wait(for: .notRunning, timeout: 30)
        sleep(3)
        app.launch()
        _ = app.scrollViews["athlth-ipad-home-scroll"].waitForExistence(timeout: 90)
        sleep(5)
        look(app, "\(trial)-22-opened-again")
    }

    @MainActor
    private func toggleMenu(_ app: XCUIApplication, _ trial: String) {
        let named = app.buttons.matching(NSPredicate(
            format: "identifier == 'ToggleSidebar' OR label CONTAINS[c] 'sidebar' OR label CONTAINS[c] 'sidepanel'"
        ))
        for index in 0..<named.count {
            let button = named.element(boundBy: index)
            if button.isHittable { button.tap(); sleep(2); return }
        }
        note("\(trial): no menu button to tap")
    }

    @MainActor
    private func openMessages(_ app: XCUIApplication, _ trial: String) {
        let handle = app.buttons["athlth-ipad-message-edge"].firstMatch
        if !(handle.exists && handle.isHittable) { toggleMenu(app, trial) }
        if handle.exists, handle.isHittable { handle.tap(); sleep(2) } else { note("\(trial): no message handle to tap") }
    }

    @MainActor
    private func closeMessages(_ app: XCUIApplication, _ trial: String) {
        let close = app.buttons["athlth-ipad-hide-inspector"].firstMatch
        if close.exists, close.isHittable { close.tap(); sleep(2) } else { note("\(trial): no button that closes the messages") }
    }

    @MainActor
    private func look(_ app: XCUIApplication, _ name: String) {
        let menu = app.descendants(matching: .any)["athlth-ipad-sidebar-home"].firstMatch
        let handle = app.buttons["athlth-ipad-message-edge"].firstMatch
        let messages = app.buttons["athlth-ipad-hide-inspector"].firstMatch
        let home = app.scrollViews["athlth-ipad-home-scroll"].firstMatch
        note("\(name): menu \(menu.exists && menu.isHittable), messages \(messages.exists && messages.isHittable), handle \(handle.exists && handle.isHittable), home \(home.exists ? "\(home.frame)" : "none"), window \(app.windows.firstMatch.frame.size)")
        let picture = XCUIScreen.main.screenshot().image
        let size = CGSize(width: picture.size.width / 2, height: picture.size.height / 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            picture.draw(in: CGRect(origin: .zero, size: size))
        }
        try? small.jpegData(compressionQuality: 0.8)?
            .write(to: URL(fileURLWithPath: "\(out)/trial-\(device)-\(name).jpg"))
    }

    /// Written at once, so a test that stops still leaves what it saw.
    private func note(_ line: String) {
        let path = "\(out)/trial-\(device).txt"
        let before = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        try? (before + line + "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
}
