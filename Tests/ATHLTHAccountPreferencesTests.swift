import XCTest
@testable import ATHLTH

final class ATHLTHAccountPreferencesTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "account-preferences-" + UUID().uuidString
        let store = UserDefaults(suiteName: name)!
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return store
    }

    func testTheAccountDecidesUntilSomethingIsChangedHere() {
        typealias Action = ATHLTHAccountPreferenceAction
        let a = ATHLTHPreferenceValue.string("a"), b = ATHLTHPreferenceValue.string("b")
        XCTAssertEqual(Action.choose(local: nil, remote: nil, acknowledged: nil), .none)
        XCTAssertEqual(Action.choose(local: a, remote: nil, acknowledged: nil), .upload)
        XCTAssertEqual(Action.choose(local: b, remote: a, acknowledged: nil), .download, "A new phone takes the account's choice")
        XCTAssertEqual(Action.choose(local: a, remote: b, acknowledged: a), .download, "Changed on another phone")
        XCTAssertEqual(Action.choose(local: b, remote: a, acknowledged: a), .upload, "Changed here")
        XCTAssertEqual(Action.choose(local: a, remote: a, acknowledged: nil), .acknowledge)
        XCTAssertEqual(Action.choose(local: a, remote: a, acknowledged: a), .none)
        XCTAssertEqual(Action.choose(local: nil, remote: a, acknowledged: a), .remove)
        XCTAssertEqual(Action.choose(local: nil, remote: b, acknowledged: a), .download)
    }

    func testStoredValuesSurviveTheTrip() throws {
        let store = defaults()
        store.set(true, forKey: "flag"); store.set(12, forKey: "whole"); store.set(1.5, forKey: "half")
        store.set("tekst", forKey: "text"); store.set(Data([1, 2, 3]), forKey: "data")
        for key in ["flag", "whole", "half", "text", "data"] {
            let value = try XCTUnwrap(ATHLTHPreferenceValue(stored: store.object(forKey: key)))
            let sent = try JSONDecoder().decode(ATHLTHPreferenceValue.self, from: JSONEncoder().encode(value))
            XCTAssertEqual(sent, value, key)
            store.set(try XCTUnwrap(sent.storable), forKey: key)
        }
        XCTAssertEqual(store.object(forKey: "flag") as? Bool, true)
        XCTAssertEqual(store.object(forKey: "whole") as? Int, 12)
        XCTAssertEqual(store.object(forKey: "half") as? Double, 1.5)
        XCTAssertEqual(store.data(forKey: "data"), Data([1, 2, 3]))
    }

    func testNothingPrivateOrTiedToThePhoneIsSynced() {
        let keys = ATHLTHAccountPreferenceKeys.account + ATHLTHAccountPreferenceKeys.phone
        XCTAssertEqual(Set(keys).count, keys.count)
        XCTAssertLessThan(keys.count, 400)
        for key in keys {
            XCTAssertNotNil(key.range(of: "^[A-Za-z0-9._-]{1,80}$", options: .regularExpression), key)
            for word in ["cycle", "health", "airpods", "watchconnected", "permission", "token", "coach"] {
                XCTAssertFalse(key.lowercased().contains(word), key)
            }
        }
    }

    @MainActor
    func testAnotherAccountOnTheSamePhoneStartsFreshAndTheFirstGetsItsChoicesBack() {
        let store = defaults(), first = UUID(), second = UUID()
        let settings = AppSettingsStore(defaults: store)
        let sync = ATHLTHAccountPreferencesStore(defaults: store)
        sync.takeOverPhone(for: first, settings: settings)
        settings.autoPublishCompletedWorkouts = true
        settings.measurementPreference = .imperial

        sync.takeOverPhone(for: second, settings: settings)
        XCTAssertFalse(settings.autoPublishCompletedWorkouts)
        XCTAssertEqual(settings.measurementPreference, .imperial)

        sync.takeOverPhone(for: first, settings: settings)
        XCTAssertTrue(settings.autoPublishCompletedWorkouts)
    }
}
