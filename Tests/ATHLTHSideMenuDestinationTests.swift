import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHSideMenuDestinationTests: XCTestCase {
    func testPhoneUtilityRowsAreStaticAndOrdered() {
        XCTAssertEqual(ATHLTHSideMenuDestination.phoneUtilityRows.map(\.rawValue),
                       ["search", "notifications", "inbox"])
    }

    func testPhonePrimaryRowsAreStaticAndOrdered() {
        XCTAssertEqual(ATHLTHSideMenuDestination.phonePrimaryRows.map(\.rawValue),
                       ["trainingLibrary", "trainTogether", "community", "clubs", "arena", "ghostRace"])
        let visible = ATHLTHSideMenuDestination.phoneUtilityRows + ATHLTHSideMenuDestination.phonePrimaryRows
        XCTAssertEqual(Set(visible.map(\.id)).count, 9)
        XCTAssertFalse(visible.contains(.trainNow))
        XCTAssertFalse(visible.contains(.home))
        XCTAssertFalse(visible.contains(.myExercises))
        XCTAssertEqual(visible.filter { $0 == .trainTogether }.count, 1)
        XCTAssertFalse(visible.contains(.challenges))
    }

    func testGhostRaceFollowsCompetitionWithoutDuplicatingOtherEntries() {
        let rows = ATHLTHSideMenuDestination.phonePrimaryRows
        XCTAssertEqual(Array(rows.suffix(2)), [.arena, .ghostRace])
        XCTAssertEqual(rows.filter { $0 == .ghostRace }.count, 1)
    }

    func testPersonalContentRowsAreSeparateFromPrimaryRows() {
        XCTAssertEqual(ATHLTHSideMenuDestination.phonePersonalRows,
                       [.myWorkouts, .myTrainingPlans, .myRoutes, .myExercises])
        XCTAssertTrue(Set(ATHLTHSideMenuDestination.phonePersonalRows)
            .isDisjoint(with: ATHLTHSideMenuDestination.phonePrimaryRows))
    }

    func testRecentSearchesPersistPerAccount() throws {
        let suite = "athlth.tests.recentSearch"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let user = UUID()
        var searches = ATHLTHRecentSearchStore.adding(" Oslo ", to: [])
        searches = ATHLTHRecentSearchStore.adding("j", to: searches)
        searches = ATHLTHRecentSearchStore.adding("Klubb", to: searches)
        searches = ATHLTHRecentSearchStore.adding("oslo", to: searches)
        XCTAssertEqual(searches, ["oslo", "Klubb"])
        ATHLTHRecentSearchStore.save(searches, for: user, defaults: defaults)
        XCTAssertEqual(ATHLTHRecentSearchStore.load(for: user, defaults: defaults), searches)
        XCTAssertEqual(ATHLTHRecentSearchStore.load(for: UUID(), defaults: defaults), [])
        ATHLTHRecentSearchStore.save([], for: user, defaults: defaults)
        XCTAssertEqual(ATHLTHRecentSearchStore.load(for: user, defaults: defaults), [])
    }

    func testExerciseProgressIsNotASideMenuDestination() {
        XCTAssertNil(ATHLTHSideMenuDestination(rawValue: "exerciseProgress"))
    }

    func testProfileAndSettingsStayAvailable() {
        XCTAssertEqual(ATHLTHSideMenuDestination.profile.rawValue, "profile")
        XCTAssertEqual(ATHLTHSideMenuDestination.settings.rawValue, "settings")
    }
}
