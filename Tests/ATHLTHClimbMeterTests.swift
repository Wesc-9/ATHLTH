import XCTest
@testable import ATHLTH

/// Stair and hill steps are measured from barometric height changes.
final class ATHLTHClimbMeterTests: XCTestCase {
    private func total(_ samples: [(Double, Double)]) -> ATHLTHClimbTally {
        var accumulator = ATHLTHClimbAccumulator()
        var tally = ATHLTHClimbTally()
        for (altitude, distance) in samples {
            tally.add(accumulator.observe(altitude: altitude, distanceMeters: distance))
        }
        return tally
    }

    func testRepeatedClimbsCountUpwardsOnly() {
        let tally = total([(0, 0), (2, 10), (5, 20), (0, 40), (5, 60), (0, 80)])
        XCTAssertEqual(tally.ascentMeters, 10, accuracy: 0.001)
        XCTAssertEqual(tally.uphillMeters, 40, accuracy: 0.001)
    }

    func testSensorNoiseIsNotAClimb() {
        let tally = total([(0, 0), (0.3, 5), (-0.2, 10), (0.4, 15), (0.1, 20), (0.5, 25)])
        XCTAssertEqual(tally.ascentMeters, 0, accuracy: 0.001)
    }

    func testFlatApproachIsNotPartOfTheGradient() {
        let tally = total([(0, 0), (0.1, 100), (0, 200), (5, 250), (10, 300)])
        XCTAssertEqual(tally.ascentMeters, 10, accuracy: 0.001)
        XCTAssertEqual(tally.uphillMeters, 100, accuracy: 0.001)
        XCTAssertEqual(ATHLTHClimbMath.gradientPercent(
            ascentMeters: tally.ascentMeters, distanceMeters: tally.uphillMeters) ?? 0,
            10, accuracy: 0.001)
    }

    func testAPauseDoesNotCountTheHeightChangeDuringIt() {
        var accumulator = ATHLTHClimbAccumulator()
        _ = accumulator.observe(altitude: 0, distanceMeters: 0)
        accumulator.rebase()
        XCTAssertEqual(accumulator.observe(altitude: 20, distanceMeters: 0).ascentMeters, 0)
    }

    func testStepEstimateComesFromHeight() {
        XCTAssertEqual(ATHLTHClimbMath.estimatedSteps(ascentMeters: 17), 100)
        XCTAssertEqual(ATHLTHClimbMath.estimatedSteps(ascentMeters: 0), 0)
        XCTAssertNil(ATHLTHClimbMath.gradientPercent(ascentMeters: 3, distanceMeters: 10))
    }

    @MainActor
    func testAnOpenStairStepKeepsItsClimbTarget() {
        let source = WorkoutTemplateBlock(sequence: 1, kind: .exercise, title: "Stair Running",
            exerciseSlug: "athlth-native-stair-running", distanceMeters: nil,
            repetitions: 10, durationSeconds: nil, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: .main)
        let block = ATHLTHRunningLibraryExerciseAdapter.adapt(source)

        let steps = PlannedWorkoutWatchBuilder.runningStepsFromEditedBlocks([block])

        XCTAssertEqual(steps.first?.measure, .open)
        XCTAssertEqual(steps.first?.climb, ATHLTHClimbTarget(kind: .stairs))
        XCTAssertFalse(ATHLTHQuickRunTimelineAdapter.isFreeStep(steps))
    }

    func testStepsSavedWithoutClimbStillDecode() throws {
        let json = #"{"index":0,"title":"Run","activeSeconds":60,"distanceMeters":200,"isUserReported":false}"#
        let step = try JSONDecoder().decode(ATHLTHRecordedRunningStep.self, from: Data(json.utf8))
        XCTAssertNil(step.climb)
        XCTAssertNil(step.ascentMeters)
    }
}
