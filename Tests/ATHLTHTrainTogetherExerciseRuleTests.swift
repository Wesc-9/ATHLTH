import XCTest
@testable import ATHLTH

final class ATHLTHTrainTogetherExerciseRuleTests: XCTestCase {
    private func steps(_ done: [Bool], groups: [UUID?]? = nil) -> [TrainTogetherExerciseStep] {
        done.enumerated().map {
            TrainTogetherExerciseStep(index: $0.offset, groupID: groups?[$0.offset] ?? nil, done: $0.element)
        }
    }

    private func partner(_ done: [Bool], current: Int) -> TrainTogetherPartnerSteps {
        TrainTogetherPartnerSteps(userID: UUID(), name: "Kari", currentIndex: current, steps: steps(done))
    }

    func testWaitsOnlyAfterMyExerciseAndUntilThePartnerFinishesIt() {
        let behind = partner([false, false], current: 0)
        XCTAssertTrue(TrainTogetherExerciseRule.partnersStillWorking(
            mine: steps([false, false]), currentIndex: 0, partners: [behind]).isEmpty)
        XCTAssertEqual(TrainTogetherExerciseRule.partnersStillWorking(
            mine: steps([true, false]), currentIndex: 0, partners: [behind]).count, 1)
        XCTAssertTrue(TrainTogetherExerciseRule.partnersStillWorking(
            mine: steps([true, false]), currentIndex: 0, partners: [partner([true, false], current: 0)]).isEmpty)
        XCTAssertTrue(TrainTogetherExerciseRule.partnersStillWorking(
            mine: steps([true, false]), currentIndex: 0, partners: [partner([false, false], current: 1)]).isEmpty)
    }

    func testSupersetIsOneStepAndAFinishedWorkoutNeverWaits() {
        let group = UUID()
        let mine = steps([true, true, false], groups: [group, group, nil])
        XCTAssertEqual(TrainTogetherExerciseRule.partnersStillWorking(
            mine: mine, currentIndex: 1, partners: [partner([true, false, false], current: 1)]).count, 1)
        XCTAssertTrue(TrainTogetherExerciseRule.partnersStillWorking(
            mine: steps([true, true]), currentIndex: 1, partners: [partner([false, false], current: 0)]).isEmpty)
    }
}
