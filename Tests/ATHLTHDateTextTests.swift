import XCTest
@testable import ATHLTH

final class ATHLTHDateTextTests: XCTestCase {
    /// Weekday and month names must follow the language chosen in ATHLTH at
    /// once, also when the phone itself uses another language.
    func testMonthNamesFollowTheChosenLanguage() throws {
        let key = "settings.language"
        let previous = UserDefaults.standard.string(forKey: key)
        defer {
            if let previous { UserDefaults.standard.set(previous, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        let day = try XCTUnwrap(Calendar(identifier: .gregorian).date(
            from: DateComponents(year: 2026, month: 12, day: 15, hour: 12)
        ))

        UserDefaults.standard.set("en", forKey: key)
        XCTAssertEqual(day.athlthText(.dateTime.month(.wide)), "December")

        UserDefaults.standard.set("nb", forKey: key)
        XCTAssertEqual(day.athlthText(.dateTime.month(.wide)), "desember")
    }
}
