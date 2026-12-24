/// The app opens on Home. Only when the main screen is built again while the app
/// is running does it return to the page that was open.
@MainActor
enum ATHLTHRootOpening {
    private static var hasOpened = false

    /// True the first time it is asked after a start or a new sign-in.
    static func isFirst() -> Bool {
        defer { hasOpened = true }
        return !hasOpened
    }

    static func startOver() {
        hasOpened = false
    }
}
