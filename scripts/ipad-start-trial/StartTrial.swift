import XCTest

/// Starts the installed app on an iPad, uses the menu and the messages with
/// real taps, and writes down which panels are open and where.
final class StartTrial: XCTestCase {
    private var out: String { ProcessInfo.processInfo.environment["OUT"] ?? "/tmp" }
    private var bundle: String { ProcessInfo.processInfo.environment["APP"] ?? "" }
    private var device: String { ProcessInfo.processInfo.environment["DEVICE_LABEL"] ?? "ipad" }

    override func setUp() { continueAfterFailure = true }

    @MainActor
    private func start(_ side: UIDeviceOrientation) -> XCUIApplication {
        let app = XCUIApplication(bundleIdentifier: bundle)
        app.launchArguments = [
            "--athlth-compatibility-preview", "--athlth-store-demo", "--athlth-store-menu",
            "--athlth-iphone-production-root-smoke",
            "-AppleLanguages", "(nb)", "-AppleLocale", "nb_NO", "-settings.language", "nb",
        ]
        app.terminate()
        XCUIDevice.shared.orientation = side
        sleep(2)
        app.launch()
        _ = app.scrollViews["athlth-ipad-home-scroll"].waitForExistence(timeout: 90)
        sleep(5)
        return app
    }

    /// Upright: menu and messages alone and together, several times over.
    @MainActor func test1Portrait() {
        let app = start(.portrait)
        look(app, "01-start")
        openMessages(app)
        look(app, "02-menu-and-messages")
        closeMessages(app)
        look(app, "03-messages-closed")
        openMessages(app)
        look(app, "04-messages-second-time")
        let page = app.buttons["athlth-ipad-message-backdrop"].firstMatch
        if page.exists {
            // The strip of the page that shows beside the messages.
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: window.frame.width - 440, dy: 700)).tap()
            sleep(2)
            look(app, "05-tapped-the-page")
        } else {
            note("05: the page is not covered here")
            closeMessages(app)
        }
        toggleMenu(app)
        look(app, "06-menu-closed")
        openMessages(app)
        look(app, "07-messages-without-menu")
        toggleMenu(app)
        look(app, "08-menu-opened-beside-messages")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(4)
        look(app, "09-turned-landscape")
        closeMessages(app)
        look(app, "10-landscape-messages-closed")
        XCUIDevice.shared.orientation = .portrait
        sleep(4)
        look(app, "11-turned-back")
    }

    /// On its side, then turned upright with both open.
    @MainActor func test2Landscape() {
        let app = start(.landscapeLeft)
        look(app, "20-landscape-start")
        openMessages(app)
        look(app, "21-landscape-menu-and-messages")
        toggleMenu(app)
        look(app, "22-landscape-messages-without-menu")
        toggleMenu(app)
        XCUIDevice.shared.orientation = .portrait
        sleep(4)
        look(app, "23-turned-portrait-both-open")
        closeMessages(app)
        look(app, "24-closed")
    }

    /// The menu's own row opens the messages, and a conversation stays in the panel.
    @MainActor func test3Conversation() {
        let app = start(.portrait)
        let row = app.descendants(matching: .any)["athlth-ipad-sidebar-inbox"].firstMatch
        if row.exists, row.isHittable { row.tap(); sleep(2) } else { note("30: no inbox row to tap") }
        look(app, "30-opened-from-menu")
        let coach = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'ATHLTH Coach' AND identifier != 'athlth-ipad-sidebar-coach'"))
        for index in stride(from: coach.count - 1, through: 0, by: -1) {
            let item = coach.element(boundBy: index)
            if item.isHittable, item.frame.minX > 290 { item.tap(); break }
        }
        sleep(4)
        // Coach asks about privacy before the first chat.
        let allow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tillat AI-chat'")).firstMatch
        for _ in 0..<5 where !(allow.exists && allow.isHittable) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                .press(forDuration: 0.05, thenDragTo: app.windows.firstMatch
                    .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
            sleep(1)
        }
        if allow.exists, allow.isHittable { allow.tap(); sleep(4) } else { note("31: no privacy button to tap") }
        look(app, "31-conversation")
        let write = messageField(app)
        if let write { write.tap(); sleep(3); write.typeText("Hei") } else { note("32: no text field to tap") }
        lookAtWriting(app, "32-writing")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(4)
        if !app.keyboards.firstMatch.exists { messageField(app)?.tap(); sleep(3) }
        lookAtWriting(app, "33-writing-landscape")
        // The send button stands just to the right of the field.
        if let field = messageField(app) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: field.frame.maxX + 46, dy: field.frame.midY)).tap()
            sleep(6)
        }
        lookAtWriting(app, "34-answered-landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(4)
        look(app, "35-turned-back")
    }

    @MainActor
    private func messageField(_ app: XCUIApplication) -> XCUIElement? {
        for kind in [app.textViews, app.textFields] {
            for index in 0..<kind.count {
                let field = kind.element(boundBy: index)
                // The search field of the menu lies to the left of the messages.
                if field.exists, field.isHittable, field.frame.minX > 290 { return field }
            }
        }
        return nil
    }

    @MainActor
    private func lookAtWriting(_ app: XCUIApplication, _ name: String) {
        let keyboard = app.keyboards.firstMatch
        note("\(name): keyboard \(keyboard.exists ? "\(keyboard.frame)" : "none"), field \(messageField(app).map { "\($0.frame)" } ?? "none")")
        look(app, name)
    }

    /// Messages are left open, then the app is closed completely and opened again.
    @MainActor func test4OpenedAgain() {
        let app = start(.portrait)
        openMessages(app)
        look(app, "40-messages-left-open")
        XCUIDevice.shared.press(.home)
        sleep(4)
        app.activate()
        sleep(4)
        look(app, "41-back-from-background")
        XCUIDevice.shared.press(.home)
        sleep(4)
        app.terminate()
        _ = app.wait(for: .notRunning, timeout: 30)
        sleep(3)
        app.launch()
        _ = app.scrollViews["athlth-ipad-home-scroll"].waitForExistence(timeout: 90)
        sleep(5)
        look(app, "42-opened-again")
    }

    @MainActor
    private func toggleMenu(_ app: XCUIApplication) {
        let named = app.buttons.matching(NSPredicate(
            format: "identifier == 'ToggleSidebar' OR label CONTAINS[c] 'sidebar' OR label CONTAINS[c] 'sidepanel'"
        ))
        for index in 0..<named.count {
            let button = named.element(boundBy: index)
            if button.isHittable { button.tap(); sleep(2); return }
        }
        note("no menu button to tap")
    }

    @MainActor
    private func openMessages(_ app: XCUIApplication) {
        let handle = app.buttons["athlth-ipad-message-edge"].firstMatch
        if !(handle.exists && handle.isHittable) { toggleMenu(app) }
        if handle.exists, handle.isHittable { handle.tap(); sleep(2) } else { note("no message handle to tap") }
    }

    @MainActor
    private func closeMessages(_ app: XCUIApplication) {
        let close = app.buttons["athlth-ipad-hide-inspector"].firstMatch
        if close.exists, close.isHittable { close.tap(); sleep(2) } else { note("no button that closes the messages") }
    }

    @MainActor
    private func look(_ app: XCUIApplication, _ name: String) {
        let menu = app.descendants(matching: .any)["athlth-ipad-sidebar-home"].firstMatch
        let handle = app.buttons["athlth-ipad-message-edge"].firstMatch
        let messages = app.buttons["athlth-ipad-hide-inspector"].firstMatch
        let home = app.scrollViews["athlth-ipad-home-scroll"].firstMatch
        note("\(name): menu \(menu.exists && menu.isHittable), messages \(messages.exists && messages.isHittable), covered \(app.buttons["athlth-ipad-message-backdrop"].exists), handle \(handle.exists && handle.isHittable), home \(home.exists ? "\(home.frame)" : "none"), window \(app.windows.firstMatch.frame.size)")
        let picture = XCUIScreen.main.screenshot().image
        let size = picture.size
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
