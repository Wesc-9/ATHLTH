import XCTest
@testable import ATHLTH

final class ATHLTHiPadLibraryNavigationTests: XCTestCase {
    @MainActor
    func testEachSidebarCollectionMapsToItsCanonicalFullSizeLibrary() {
        XCTAssertEqual(
            ATHLTHPersonalLibrarySection.exercises.studioLibraryPage,
            .exercises
        )
        XCTAssertEqual(
            ATHLTHPersonalLibrarySection.workouts.studioLibraryPage,
            .workouts
        )
        XCTAssertEqual(
            ATHLTHPersonalLibrarySection.trainingPlans.studioLibraryPage,
            .trainingPlans
        )
        XCTAssertEqual(
            ATHLTHPersonalLibrarySection.routes.studioLibraryPage,
            .routes
        )
    }

    @MainActor
    func testLibraryPagesAreDistinctAndAccessibleFromStudio() {
        XCTAssertEqual(ATHLTHStudioLibraryPage.allCases.count, 5)
        XCTAssertEqual(
            Set(ATHLTHStudioLibraryPage.allCases.map(\.id)).count,
            5
        )
        for page in ATHLTHStudioLibraryPage.allCases {
            XCTAssertFalse(page.title.isEmpty)
            XCTAssertFalse(page.symbol.isEmpty)
            XCTAssertFalse(page.detail.isEmpty)
        }
    }

    @MainActor
    func testLibraryPageOrderStartsWithUnifiedHub() {
        XCTAssertEqual(ATHLTHStudioLibraryPage.allCases.first, .overview)
        XCTAssertTrue(ATHLTHStudioLibraryPage.allCases.contains(.exercises))
        XCTAssertTrue(ATHLTHStudioLibraryPage.allCases.contains(.routes))
        XCTAssertTrue(ATHLTHStudioLibraryPage.allCases.contains(.workouts))
        XCTAssertTrue(ATHLTHStudioLibraryPage.allCases.contains(.trainingPlans))
    }
    @MainActor
    func testGhostAndProfileHaveDedicatedStudioDestinationPages() {
        let ghost = ATHLTHiPadSidebarPageView(
            destination: .ghostRace, onBack: {}
        )
        let profile = ATHLTHiPadSidebarPageView(
            destination: .profile, onBack: {}
        )
        let arena = ATHLTHiPadSidebarPageView(
            destination: .arena, onBack: {}
        )
        XCTAssertEqual(ghost.title, "Ghost Race")
        XCTAssertEqual(arena.title, ATHLTHLocalization.choose(
            english: "Competition", norwegian: "Konkurranse"
        ))
        XCTAssertFalse(profile.title.isEmpty)
        XCTAssertNotEqual(profile.title, ghost.title)
    }


    func testExerciseInspectorUsesActualAvailableWidth() {
        XCTAssertNil(ATHLTHStudioLibraryInspectorPolicy.width(availableWidth: 899, accessibility: false))
        XCTAssertNil(ATHLTHStudioLibraryInspectorPolicy.width(availableWidth: 1200, accessibility: true))
        XCTAssertNil(ATHLTHStudioLibraryInspectorPolicy.width(availableWidth: .infinity, accessibility: false))
        XCTAssertEqual(ATHLTHStudioLibraryInspectorPolicy.width(availableWidth: 900, accessibility: false), 360)
        XCTAssertEqual(ATHLTHStudioLibraryInspectorPolicy.width(availableWidth: 1500, accessibility: false), 440)
    }

    @MainActor
    func testLibraryFocusCollapsesStudioSidebarOnlyInsideCategories() {
        XCTAssertFalse(ATHLTHStudioLibraryLayoutPolicy.focusesLibrary(nil))
        XCTAssertFalse(ATHLTHStudioLibraryLayoutPolicy.focusesLibrary(.overview))
        for page in ATHLTHStudioLibraryPage.allCases where page != .overview {
            XCTAssertTrue(ATHLTHStudioLibraryLayoutPolicy.focusesLibrary(page))
            XCTAssertNotNil(page.artwork)
        }
    }

    @MainActor
    func testLibraryRailAdaptsToAvailableWindowWidth() {
        XCTAssertFalse(ATHLTHStudioLibraryLayoutPolicy.usesRail(page: .overview, availableWidth: 1200, accessibility: false))
        XCTAssertTrue(ATHLTHStudioLibraryLayoutPolicy.usesRail(page: .exercises, availableWidth: 1200, accessibility: false))
        XCTAssertFalse(ATHLTHStudioLibraryLayoutPolicy.usesRail(page: .exercises, availableWidth: 600, accessibility: false))
        XCTAssertFalse(ATHLTHStudioLibraryLayoutPolicy.usesRail(page: .routes, availableWidth: 1200, accessibility: true))
    }

    func testLibraryOverviewNeverLeavesAnOrphanedFourthCard() {
        XCTAssertEqual(ATHLTHStudioLibraryLayoutPolicy.overviewColumns(availableWidth: 1200, accessibility: false), 2)
        XCTAssertEqual(ATHLTHStudioLibraryLayoutPolicy.overviewColumns(availableWidth: 500, accessibility: false), 1)
        XCTAssertEqual(ATHLTHStudioLibraryLayoutPolicy.overviewColumns(availableWidth: 1200, accessibility: true), 1)
    }

}
