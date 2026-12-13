import XCTest
@testable import ATHLTH

final class ATHLTHSettingsSearchTests: XCTestCase {
    func testSpecificHealthAndTrainingDestinations() {
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("makspuls").contains(.maximumHeartRate))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("pulssoner").contains(.maximumHeartRate))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("privat kontosynkronisering").contains(.healthProfile))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("stangvekt").contains(.barWeight))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("audio coach").contains(.audio))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("prioritering av varsler").contains(.guidancePriority))
    }

    func testDirectAppAndAccountChoices() {
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("språk").contains(.language))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("måleenheter").contains(.measurements))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("face id").contains(.account))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("personvernerklæring").contains(.privacyPolicy))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("home assistant").contains(.homeAssistant))
    }

    func testDiagnosticsRemainsRoleRestricted() {
        XCTAssertFalse(ATHLTHSettingsShortcut.matches("systemdiagnostikk").contains(.diagnostics))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("systemdiagnostikk", admin: true).contains(.diagnostics))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("   ").isEmpty)
    }
}
