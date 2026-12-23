import XCTest

/// Base for tests that assert Norwegian wording. Visible texts follow the
/// language chosen in the app, so pin it and restore it afterwards.
class ATHLTHNorwegianTextTestCase: XCTestCase {
    private static let key = "settings.language"
    private var savedLanguage: String?

    override func setUp() {
        super.setUp()
        savedLanguage = UserDefaults.standard.string(forKey: Self.key)
        UserDefaults.standard.set("nb", forKey: Self.key)
    }

    override func tearDown() {
        if let savedLanguage {
            UserDefaults.standard.set(savedLanguage, forKey: Self.key)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.key)
        }
        super.tearDown()
    }
}
