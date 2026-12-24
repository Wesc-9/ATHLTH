import XCTest
@testable import ATHLTH

final class ATHLTHInitialLanguageTests: XCTestCase {
    func testNorwegianPhoneStartsInNorwegian() {
        for phone in ["nb-NO", "nn-NO", "no"] {
            XCTAssertEqual(AppLanguage.initial(stored: nil, preferredLanguages: [phone, "en"]), .norwegian)
            XCTAssertEqual(AppLanguage.initial(stored: .system, preferredLanguages: [phone]), .norwegian)
        }
    }

    func testOtherPhonesStartInEnglish() {
        XCTAssertEqual(AppLanguage.initial(stored: nil, preferredLanguages: ["de-DE", "nb-NO"]), .english)
        XCTAssertEqual(AppLanguage.initial(stored: nil, preferredLanguages: []), .english)
    }

    func testSavedChoiceIsKept() {
        XCTAssertEqual(AppLanguage.initial(stored: .english, preferredLanguages: ["nb-NO"]), .english)
        XCTAssertEqual(AppLanguage.initial(stored: .norwegian, preferredLanguages: ["en-US"]), .norwegian)
    }
}
