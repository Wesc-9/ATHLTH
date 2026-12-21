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
                       ["trainNow", "trainingLibrary", "trainTogether", "community", "clubs", "arena", "ghostRace"])
        let visible = ATHLTHSideMenuDestination.phoneUtilityRows + ATHLTHSideMenuDestination.phonePrimaryRows
        XCTAssertEqual(Set(visible.map(\.id)).count, 10)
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

    func testExerciseProgressIsNotASideMenuDestination() {
        XCTAssertNil(ATHLTHSideMenuDestination(rawValue: "exerciseProgress"))
    }

    func testProfileAndSettingsStayAvailable() {
        XCTAssertEqual(ATHLTHSideMenuDestination.profile.rawValue, "profile")
        XCTAssertEqual(ATHLTHSideMenuDestination.settings.rawValue, "settings")
    }
}
