import XCTest
@testable import ATHLTH

final class ATHLTHEvenGridTests: XCTestCase {
    func testPhoneShowsTwoCardsSideBySideAndLargeTextOne() {
        XCTAssertEqual(ATHLTHEvenGrid.columns(width: 361, minimum: 145, spacing: 9), 2)
        XCTAssertEqual(ATHLTHEvenGrid.columns(width: 288, minimum: 145, spacing: 9), 1)
        XCTAssertEqual(ATHLTHEvenGrid.columns(width: 361, minimum: 280, spacing: 9), 1)
    }

    func testWideWindowsFitMoreAndOddWidthsAreSafe() {
        XCTAssertEqual(ATHLTHEvenGrid.columns(width: 688, minimum: 145, spacing: 9), 4)
        XCTAssertEqual(ATHLTHEvenGrid.columns(width: 0, minimum: 145, spacing: 9), 1)
        XCTAssertEqual(ATHLTHEvenGrid.columns(width: .infinity, minimum: 145, spacing: 9), 1)
    }
}
