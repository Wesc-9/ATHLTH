import XCTest
@testable import ATHLTH

final class ATHLTHCoachPreferencesTests: XCTestCase {
    func testRememberedChoicesNeverOverrideExplicitRequest() {
        var memory = ATHLTHCoachPreferences()
        var earlier = ATHLTHCoachChatWorkoutIntake()
        earlier.focus = .back
        earlier.place = .gym
        earlier.minutes = 45
        memory.remember(earlier)
        let next = ATHLTHCoachChatWorkoutIntake.prefilled(from: "Lag en økt for meg", preferences: memory)
        XCTAssertEqual(next.focus, .back)
        XCTAssertEqual(next.minutes, 45)
        let explicit = ATHLTHCoachChatWorkoutIntake.prefilled(from: "Lag en løpeøkt ute på 30 minutter", preferences: memory)
        XCTAssertEqual(explicit.focus, .running)
        XCTAssertEqual(explicit.place, .outdoors)
        XCTAssertEqual(explicit.minutes, 30)
    }

    func testOlderTrainingProfileStillDecodes() throws {
        let old = #"{"trainingNotes":"","injuryAndLimitations":"","measurements":[],"updatedAt":0}"#
        let profile = try JSONDecoder().decode(ATHLTHTrainingProfile.self, from: Data(old.utf8))
        XCTAssertNil(profile.coachPreferences)
    }
    func testExclusionOverridesFavoriteAndCanBeUndone() throws {
        let id = UUID()
        var preferences = ATHLTHCoachPreferences()
        preferences.setExcluded(true, id: id)
        XCTAssertTrue(preferences.excludedIDs.contains(id))
        let decoded = try JSONDecoder().decode(ATHLTHCoachPreferences.self, from: JSONEncoder().encode(preferences))
        XCTAssertEqual(decoded.excludedIDs, [id])
        preferences.setExcluded(false, id: id)
        XCTAssertTrue(preferences.excludedIDs.isEmpty)
    }

    func testExplicitWorkoutMethodOverridesRememberedMethod() {
        var preferences = ATHLTHCoachPreferences()
        var prior = ATHLTHCoachChatWorkoutIntake()
        prior.method = .circuit
        preferences.remember(prior)
        XCTAssertEqual(ATHLTHCoachChatWorkoutIntake.prefilled(from: "Lag en økt", preferences: preferences).method, .circuit)
        XCTAssertEqual(ATHLTHCoachChatWorkoutIntake.prefilled(from: "Lag en EMOM-økt", preferences: preferences).method, .emom)
    }

}
