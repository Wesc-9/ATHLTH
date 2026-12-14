import XCTest
@testable import ATHLTH

final class ATHLTHHeadMotionLabTests: XCTestCase {
    func testRejectsDuplicateAndInvalidSamples() {
        var value = ATHLTHHeadMotionLabAccumulator()
        value.ingest(timestamp: 1, pitch: 0, accelerationMagnitude: 0.1, rotationMagnitude: 0.2)
        value.ingest(timestamp: 1, pitch: 0.5, accelerationMagnitude: 0.1, rotationMagnitude: 0.2)
        value.ingest(timestamp: 2, pitch: .nan, accelerationMagnitude: 0.1, rotationMagnitude: 0.2)
        XCTAssertEqual(value.count, 1)
        XCTAssertEqual(value.accelerationRMS ?? 0, 0.1, accuracy: 0.0001)
        XCTAssertEqual(value.candidateNods, 0)
    }
    func testSingleDeliberateExcursionAndCooldown() {
        var value = ATHLTHHeadMotionLabAccumulator()
        for (time, pitch) in [(1.0, 0.0), (1.2, 0.4), (1.4, 0.0), (1.6, 0.4), (1.8, 0.0)] {
            value.ingest(timestamp: time, pitch: pitch, accelerationMagnitude: 0.2, rotationMagnitude: 0.3)
        }
        XCTAssertEqual(value.candidateNods, 1)
    }
}


final class ATHLTHMotionResponseWindowTests: XCTestCase {
    private func neutral(_ detector: inout ATHLTHMotionResponseWindow, yaw: Double = 0) {
        for tick in 0...7 {
            _ = detector.ingest(timestamp: Double(tick) * 0.1, pitch: 0, yaw: yaw, acceleration: 0.03)
        }
    }

    func testNodReturnsOneAnswerOnly() {
        var detector = ATHLTHMotionResponseWindow()
        neutral(&detector)
        XCTAssertNil(detector.ingest(timestamp: 0.8, pitch: 0.45, yaw: 0.01, acceleration: 0.03))
        XCTAssertNil(detector.ingest(timestamp: 0.9, pitch: 0.40, yaw: 0.01, acceleration: 0.03))
        XCTAssertEqual(detector.ingest(timestamp: 1.1, pitch: 0.02, yaw: 0.01, acceleration: 0.03)?.answer, .yes)
        XCTAssertNil(detector.ingest(timestamp: 1.2, pitch: 0, yaw: 0, acceleration: 0.03))
    }

    func testHeadShakeAcrossAngleWrap() {
        var detector = ATHLTHMotionResponseWindow()
        neutral(&detector, yaw: 3.10)
        XCTAssertNil(detector.ingest(timestamp: 0.8, pitch: 0, yaw: -2.72, acceleration: 0.03))
        XCTAssertEqual(detector.ingest(timestamp: 1.1, pitch: 0, yaw: 3.11, acceleration: 0.03)?.answer, .no)
    }

    func testRejectsAmbiguousMotionAndSampleGap() {
        var mixed = ATHLTHMotionResponseWindow()
        neutral(&mixed)
        XCTAssertNil(mixed.ingest(timestamp: 0.8, pitch: 0.45, yaw: 0.45, acceleration: 0.03))
        XCTAssertTrue(mixed.rejected)
        var gap = ATHLTHMotionResponseWindow()
        neutral(&gap)
        XCTAssertNil(gap.ingest(timestamp: 1.5, pitch: 0.5, yaw: 0, acceleration: 0.03))
        XCTAssertTrue(gap.rejected)
    }

    func testRequiresStableNeutralAndRejectsHighAcceleration() {
        var detector = ATHLTHMotionResponseWindow()
        _ = detector.ingest(timestamp: 0, pitch: 0, yaw: 0, acceleration: 0.03)
        XCTAssertNil(detector.ingest(timestamp: 0.1, pitch: 0.4, yaw: 0, acceleration: 0.03))
        XCTAssertTrue(detector.rejected)
        var moving = ATHLTHMotionResponseWindow()
        neutral(&moving)
        XCTAssertNil(moving.ingest(timestamp: 0.8, pitch: 0.5, yaw: 0, acceleration: 0.8))
        XCTAssertTrue(moving.rejected)
    }

    func testStillnessNeverProducesAnAnswerAndWindowExpires() {
        var detector = ATHLTHMotionResponseWindow()
        for tick in 0...61 {
            XCTAssertNil(detector.ingest(timestamp: Double(tick) * 0.1, pitch: 0, yaw: 0, acceleration: 0.02))
        }
        XCTAssertTrue(detector.rejected)
        XCTAssertNil(detector.answer)
    }

    func testCalibrationRequiresBothGestures() {
        var profile = ATHLTHMotionCalibration(owner: "local", routeUID: "route", nodPeak: 0.4)
        XCTAssertFalse(profile.ready)
        profile.shakePeak = 0.6
        XCTAssertTrue(profile.ready)
        XCTAssertEqual(profile.responseWindow().pitchThreshold, 0.26, accuracy: 0.0001)
        XCTAssertEqual(profile.responseWindow().yawThreshold, 0.39, accuracy: 0.0001)
    }
}

extension ATHLTHMotionResponseWindowTests {
    func testHeadReviewCannotActOnStaleOrUnspokenQuestion() {
        XCTAssertEqual(ATHLTHHeadReviewPolicy.action(answer: .yes, sameSet: true, sameCount: true,
            promptFinished: true, calibrated: true, mayResume: true), .acknowledge)
        XCTAssertEqual(ATHLTHHeadReviewPolicy.action(answer: .no, sameSet: true, sameCount: true,
            promptFinished: true, calibrated: true, mayResume: true), .resume)
        XCTAssertEqual(ATHLTHHeadReviewPolicy.action(answer: .no, sameSet: true, sameCount: true,
            promptFinished: true, calibrated: true, mayResume: false), .ignore)
        XCTAssertEqual(ATHLTHHeadReviewPolicy.action(answer: .yes, sameSet: false, sameCount: true,
            promptFinished: true, calibrated: true, mayResume: true), .ignore)
        XCTAssertEqual(ATHLTHHeadReviewPolicy.action(answer: .yes, sameSet: true, sameCount: false,
            promptFinished: true, calibrated: true, mayResume: true), .ignore)
        XCTAssertEqual(ATHLTHHeadReviewPolicy.action(answer: .yes, sameSet: true, sameCount: true,
            promptFinished: false, calibrated: true, mayResume: true), .ignore)
        XCTAssertEqual(ATHLTHHeadReviewPolicy.action(answer: .yes, sameSet: true, sameCount: true,
            promptFinished: true, calibrated: false, mayResume: true), .ignore)
    }
}
