import XCTest
@testable import ATHLTH

final class ATHLTHRepMotionDetectorTests: XCTestCase {
    func testCompleteSlowRotationCyclesCountButNoiseDoesNot() {
        var detector = ATHLTHRepMotionDetector()
        var t = 0.0
        detector.ingest(timestamp: t, x: 0, y: 0, z: 0)
        for _ in 0..<2 {
            for rate in Array(repeating: 1.0, count: 20) + Array(repeating: -1.0, count: 20) + Array(repeating: 0.0, count: 5) {
                t += 0.05
                detector.ingest(timestamp: t, x: rate, y: 0, z: 0)
            }
        }
        XCTAssertEqual(detector.count, 2)
        for _ in 0..<100 {
            t += 0.05
            detector.ingest(timestamp: t, x: 0.1, y: -0.1, z: 0.1)
        }
        XCTAssertEqual(detector.count, 2)
    }

    func testGapAndOneWayMotionCannotCompleteCycle() {
        var detector = ATHLTHRepMotionDetector()
        for i in 0..<25 {
            detector.ingest(timestamp: Double(i) * 0.05, x: 1, y: 0, z: 0)
        }
        XCTAssertEqual(detector.count, 0)
        for i in 0..<25 {
            detector.ingest(timestamp: 4 + Double(i) * 0.05, x: -1, y: 0, z: 0)
        }
        XCTAssertEqual(detector.count, 0)
        detector.reset()
        XCTAssertEqual(detector.count, 0)
    }
}


final class ATHLTHRepMotionCountPolicyTests: XCTestCase {
    func testManualCountingBounds() {
        XCTAssertEqual(ATHLTHRepMotionCountPolicy.increment(0), 1)
        XCTAssertEqual(ATHLTHRepMotionCountPolicy.increment(100), 100)
        XCTAssertEqual(ATHLTHRepMotionCountPolicy.decrement(0), 0)
        XCTAssertEqual(ATHLTHRepMotionCountPolicy.decrement(8), 7)
    }

    func testConfirmationCannotCrossSetsOrRestartedEfforts() {
        let id = UUID()
        let started = Date(timeIntervalSince1970: 100)
        let expected = ATHLTHRepMotionSetKey(workoutID: id, exerciseIndex: 1, setIndex: 2, effortStartedAt: started)
        XCTAssertTrue(ATHLTHRepMotionCountPolicy.canConfirm(12, expected: expected, current: expected))
        XCTAssertFalse(ATHLTHRepMotionCountPolicy.canConfirm(101, expected: expected, current: expected))
        XCTAssertFalse(ATHLTHRepMotionCountPolicy.canConfirm(12, expected: expected, current: nil))
        XCTAssertFalse(ATHLTHRepMotionCountPolicy.canConfirm(12, expected: expected,
            current: ATHLTHRepMotionSetKey(workoutID: id, exerciseIndex: 1, setIndex: 3, effortStartedAt: started)))
        XCTAssertFalse(ATHLTHRepMotionCountPolicy.canConfirm(12, expected: expected,
            current: ATHLTHRepMotionSetKey(workoutID: id, exerciseIndex: 1, setIndex: 2, effortStartedAt: started.addingTimeInterval(1))))
    }
}


final class ATHLTHRepMotionPreparationTests: XCTestCase {
    func testPreparationPreferenceAndDeadline() {
        XCTAssertEqual(ATHLTHRepMotionPreparation.duration(0), 3)
        XCTAssertEqual(ATHLTHRepMotionPreparation.duration(5), 5)
        XCTAssertEqual(ATHLTHRepMotionPreparation.duration(10), 10)
        XCTAssertEqual(ATHLTHRepMotionPreparation.remaining(deadline: 105, now: 100), 5)
        XCTAssertEqual(ATHLTHRepMotionPreparation.remaining(deadline: 105, now: 104.9), 1)
        XCTAssertEqual(ATHLTHRepMotionPreparation.remaining(deadline: 105, now: 105), 0)
    }

    func testOnlyExplicitSupportedNamesEnableAutomaticProfile() {
        XCTAssertEqual(ATHLTHRepMotionProfile.forExercise("Bicepscurl"), .curl)
        XCTAssertEqual(ATHLTHRepMotionProfile.forExercise("Dumbbell lateral raise"), .lateralRaise)
        XCTAssertNil(ATHLTHRepMotionProfile.forExercise("Benkpress"))
        XCTAssertNil(ATHLTHRepMotionProfile.forExercise("Knebøy"))
        XCTAssertNil(ATHLTHRepMotionProfile.forExercise("Custom curl variation"))
        XCTAssertNil(ATHLTHRepMotionProfile.forExercise(nil))
    }

    func testDetectorResetKeepsProfileAndDropsPartialCycle() {
        var detector = ATHLTHRepMotionDetector(profile: .curl)
        for tick in 0...20 {
            detector.ingest(timestamp: Double(tick) * 0.05, x: 1, y: 0, z: 0)
        }
        detector.reset()
        XCTAssertEqual(detector.profile, .curl)
        for tick in 21...40 {
            detector.ingest(timestamp: Double(tick) * 0.05, x: -1, y: 0, z: 0)
        }
        XCTAssertEqual(detector.count, 0)
    }
}
