import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHActiveWorkoutExtrasTests: XCTestCase {
    private func active(chosen: Bool, enabled: Bool, follows: Bool, settings: Bool) -> Bool {
        ATHLTHActiveWorkoutExtraPolicy.isActive(
            chosen: chosen, enabled: enabled, followsSettings: follows, settingsEnabled: settings)
    }

    func testQuickStartRunsOnlyWhatWasChosen() {
        XCTAssertFalse(active(chosen: false, enabled: true, follows: false, settings: true))
        XCTAssertTrue(active(chosen: true, enabled: true, follows: false, settings: false))
        XCTAssertFalse(active(chosen: true, enabled: false, follows: false, settings: true))
    }

    func testAddOnsChosenBeforeTheFirstExerciseAreShown() {
        XCTAssertTrue(ATHLTHActiveWorkoutExtraPolicy.showsCard(workoutIsEmpty: true, hasActive: true))
        XCTAssertFalse(ATHLTHActiveWorkoutExtraPolicy.showsCard(workoutIsEmpty: true, hasActive: false))
        XCTAssertFalse(ATHLTHActiveWorkoutExtraPolicy.showsCard(workoutIsEmpty: false, hasActive: false))
    }

    func testPlannedWorkoutWithoutItsOwnChoiceFollowsSettings() {
        XCTAssertTrue(active(chosen: false, enabled: false, follows: true, settings: true))
        XCTAssertFalse(active(chosen: false, enabled: true, follows: true, settings: false))
        XCTAssertFalse(active(chosen: true, enabled: false, follows: true, settings: true))
    }
}
