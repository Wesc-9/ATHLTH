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

    func testDataPagesAreFoundDirectly() {
        for query in ["sikkerhetskopi", "gjenopprett", "backup"] {
            XCTAssertTrue(ATHLTHSettingsShortcut.matches(query).contains(.backup), query)
        }
        for query in ["ny telefon", "følger kontoen", "treningssted", "egne øvelser", "utstyr"] {
            XCTAssertTrue(ATHLTHSettingsShortcut.matches(query).contains(.accountContent), query)
        }
        XCTAssertEqual(ATHLTHSettingsShortcut.matches("eksport"), [.dataExport])
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("samtykke").contains(.aiConsent))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("apple helse").contains(.health))
    }

    func testAccountIsOnlyUpToDateWhenEveryPartIsChecked() {
        let earlier = Date(timeIntervalSince1970: 1_000)
        let later = Date(timeIntervalSince1970: 2_000)
        func state(checking: Bool = false, online: Bool = true, problem: Bool = false,
                   _ checks: [Date?]) -> ATHLTHAccountContentState {
            .overall(isChecking: checking, isOnline: online, hasProblem: problem, checks: checks)
        }
        XCTAssertEqual(state([later, earlier]), .upToDate(earlier))
        XCTAssertEqual(state([later, nil]), .waiting)
        XCTAssertEqual(state(problem: true, [later]), .waiting)
        XCTAssertEqual(state(online: false, [later]), .offline)
        XCTAssertEqual(state(checking: true, [later]), .checking)
    }

    func testDiagnosticsRemainsRoleRestricted() {
        XCTAssertFalse(ATHLTHSettingsShortcut.matches("systemdiagnostikk").contains(.diagnostics))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("systemdiagnostikk", admin: true).contains(.diagnostics))
        XCTAssertTrue(ATHLTHSettingsShortcut.matches("   ").isEmpty)
    }
}
