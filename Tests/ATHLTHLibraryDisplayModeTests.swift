import Foundation
import SwiftUI
import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHLibraryDisplayModeTests: XCTestCase {
    func testListIsDefaultForNewAccounts() {
        let userID = UUID()
        XCTAssertEqual(ATHLTHLibraryDisplayMode.load(userID: userID), .list)
    }

    func testPreviousAutomaticGridPreferenceResetsOnceAndNewChoicePersists() {
        let userID = UUID()
        AccountLocalStorage.write(ATHLTHLibraryDisplayMode.grid,
            name: "libraryDisplayModeV1", userID: userID)
        XCTAssertEqual(ATHLTHLibraryDisplayMode.load(userID: userID), .list)
        ATHLTHLibraryDisplayMode.grid.save(userID: userID)
        XCTAssertEqual(ATHLTHLibraryDisplayMode.load(userID: userID), .grid)
    }

    func testLastSelectedModeSurvivesViewRecreation() {
        let userID = UUID()
        ATHLTHLibraryDisplayMode.grid.save(userID: userID)
        XCTAssertEqual(ATHLTHLibraryDisplayMode.load(userID: userID), .grid)

        ATHLTHLibraryDisplayMode.list.save(userID: userID)
        XCTAssertEqual(ATHLTHLibraryDisplayMode.load(userID: userID), .list)
    }

    func testDisplayModeIsAccountScoped() {
        let first = UUID()
        let second = UUID()
        ATHLTHLibraryDisplayMode.grid.save(userID: first)
        XCTAssertEqual(ATHLTHLibraryDisplayMode.load(userID: first), .grid)
        XCTAssertEqual(ATHLTHLibraryDisplayMode.load(userID: second), .list)
    }

    func testColumnChoiceIsSharedByLibraryPagesButScopedToAccount() {
        let first = UUID()
        let second = UUID()
        XCTAssertEqual(ATHLTHLibraryColumnPreference.load(userID: first), 0)
        ATHLTHLibraryColumnPreference.save(3, userID: first)
        XCTAssertEqual(ATHLTHLibraryColumnPreference.load(userID: first), 3)
        XCTAssertEqual(ATHLTHLibraryColumnPreference.load(userID: second), 0)
        ATHLTHLibraryColumnPreference.save(5, userID: second)
        XCTAssertEqual(ATHLTHLibraryColumnPreference.load(userID: second), 5)
        ATHLTHLibraryColumnPreference.save(99, userID: first)
        XCTAssertEqual(ATHLTHLibraryColumnPreference.load(userID: first), 5)
    }

    func testSharedCollectionBarFitsCompactPhoneWidth() {
        for width in [320.0, 390.0, 768.0] {
            let bar = ATHLTHLibraryCollectionBar(
                countLabel: "0 favoritter", searchLabel: "Søk i favoritter",
                searchExpanded: .constant(false), mode: .constant(.list),
                columns: .constant(0)
            )
            let host = UIHostingController(rootView: bar)
            host.loadViewIfNeeded()
            let size = host.sizeThatFits(in: CGSize(width: width - 36, height: 110))
            XCTAssertLessThanOrEqual(size.width, width - 35)
            XCTAssertGreaterThanOrEqual(size.height, 44)
        }
    }

    func testIconsAndCasesCoverBothLayouts() {
        XCTAssertEqual(ATHLTHLibraryDisplayMode.allCases, [.list, .grid])
        XCTAssertEqual(ATHLTHLibraryDisplayMode.list.symbol, "list.bullet")
        XCTAssertEqual(ATHLTHLibraryDisplayMode.grid.symbol, "square.grid.2x2")
    }
    func testGridUsesThreeColumnsOnlyWhenTheyFit() {
        XCTAssertEqual(
            ATHLTHLibraryGridColumns.make(
                mode: .grid, width: 390,
                reservedHorizontalSpace: 50
            ).count, 3
        )
        XCTAssertEqual(
            ATHLTHLibraryGridColumns.make(
                mode: .grid, width: 355,
                reservedHorizontalSpace: 50
            ).count, 2
        )
        XCTAssertEqual(
            ATHLTHLibraryGridColumns.make(
                mode: .grid, width: 390,
                reservedHorizontalSpace: 50,
                accessibilityText: true
            ).count, 2
        )
        XCTAssertEqual(
            ATHLTHLibraryGridColumns.make(
                mode: .grid, width: 320,
                reservedHorizontalSpace: 50,
                accessibilityText: true
            ).count, 1
        )
        XCTAssertEqual(
            ATHLTHLibraryGridColumns.make(
                mode: .list, width: 1000
            ).count, 1
        )
    }

}
