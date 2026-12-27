import XCTest
@testable import ATHLTH

final class ATHLTHCompetitionCardioTargetTests: XCTestCase {
    func testStoredTreadmillTargetIsReadBack() {
        var detail = ATHLTHTournamentExerciseSearchResult(id: UUID(), name: "Løping på tredemølle · 30 min",
            isActivityTemplate: true, metric: "duration", activity: .running, targetValue: 1_800)
        detail.slug = "custom-running-treadmill-duration-1800"
        XCTAssertEqual(ATHLTHCompetitionCardioTarget(detail),
                       ATHLTHCompetitionCardioTarget(activity: .running, treadmill: true))
    }

    func testLimitsAndStrengthRows() {
        XCTAssertFalse(ATHLTHCompetitionCardioTarget(activity: .running, treadmill: false, value: 10).isValid)
        XCTAssertFalse(ATHLTHCompetitionCardioTarget(activity: .walking, treadmill: false,
                                                     metric: .distance, value: 200_000).isValid)
        XCTAssertNil(ATHLTHCompetitionCardioTarget(
            ATHLTHTournamentExerciseSearchResult(id: UUID(), name: "Dips", isActivityTemplate: false)))
    }
}
