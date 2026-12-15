import XCTest
@testable import ATHLTH

final class ATHLTHRepMotionDetectorTests: XCTestCase {
    func testPartialReturnCannotSupplyUninterruptedTiming() {
        var detector = ATHLTHRepMotionDetector()
        var t = 0.0
        detector.ingest(timestamp: t, x: 0, y: 0, z: 0)
        let full = Array(repeating: 1.0, count: 20) + Array(repeating: -1.0, count: 17)
        for rate in full + Array(repeating: 1.0, count: 20) + [-1.0, -1.0, 1.0] {
            t += 0.05
            detector.ingest(timestamp: t, x: rate, y: 0, z: 0)
        }
        XCTAssertEqual(detector.count, 1)
        XCTAssertFalse(detector.uninterrupted)
        XCTAssertNil(detector.summary.timings(confirmed: 1, uninterrupted: detector.uninterrupted))
    }

    func testInterruptedCountKeepsCorrectionWithoutTiming() throws {
        let sample = ATHLTHRepMotionEvidence(detectedReps: 6, confirmedReps: 8,
                                              cycles: nil, sensorInterrupted: true)
        let encoded = try JSONEncoder().encode(sample)
        let restored = try JSONDecoder().decode(ATHLTHRepMotionEvidence.self, from: encoded)
        XCTAssertEqual(restored.validated(against: 8)?.correction, 2)
        XCTAssertEqual(restored.sensorInterrupted, true)
        XCTAssertNil(restored.averageSeconds)
        XCTAssertNil(restored.validated(against: 6))
        let old = Data(#"{"detectedReps":6,"confirmedReps":8}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(ATHLTHRepMotionEvidence.self, from: old).sensorInterrupted)
    }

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
        let draft = ATHLTHMotionDraft(key: expected, reps: 8, detected: 7, interrupted: true)
        XCTAssertTrue(draft.matches(expected))
        XCTAssertFalse(draft.matches(nil))
        XCTAssertFalse(draft.matches(ATHLTHRepMotionSetKey(workoutID: id, exerciseIndex: 1,
            setIndex: 2, effortStartedAt: started.addingTimeInterval(1))))
        XCTAssertFalse(ATHLTHRepMotionCountPolicy.canConfirm(0, expected: expected, current: expected))
        XCTAssertTrue(ATHLTHRepMotionCountPolicy.canConfirm(1, expected: expected, current: expected))
        XCTAssertTrue(ATHLTHRepMotionCountPolicy.canConfirm(100, expected: expected, current: expected))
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


final class ATHLTHRepMotionPersonalizationTests: XCTestCase {
    func testVoiceFrequency() {
        XCTAssertTrue(ATHLTHRepMotionVoiceLevel.minimal.announcesCountdown(3))
        XCTAssertFalse(ATHLTHRepMotionVoiceLevel.minimal.announcesCountdown(5))
        XCTAssertFalse(ATHLTHRepMotionVoiceLevel.off.announcesCountdown(1))
        XCTAssertFalse(ATHLTHRepMotionVoiceLevel.minimal.announcesRep(5, target: 12))
        XCTAssertTrue(ATHLTHRepMotionVoiceLevel.milestones.announcesRep(5, target: 12))
        XCTAssertTrue(ATHLTHRepMotionVoiceLevel.milestones.announcesRep(12, target: 12))
        XCTAssertFalse(ATHLTHRepMotionVoiceLevel.milestones.announcesRep(6, target: 12))
        XCTAssertTrue(ATHLTHRepMotionVoiceLevel.everyRep.announcesRep(2, target: 12))
    }

    func testCalibrationRequiresConfirmedMatchingConsistentCycles() {
        var summary = ATHLTHRepMotionCycleSummary()
        summary.record(excursion: 0.9)
        summary.record(excursion: 0.95)
        XCTAssertNil(summary.calibration(profile: .curl, confirmed: 2))
        summary.record(excursion: 1.0)
        XCTAssertNil(summary.calibration(profile: .curl, confirmed: 4))
        let value = summary.calibration(profile: .curl, confirmed: 3)
        XCTAssertNotNil(value)
        XCTAssertEqual(value?.threshold(for: .lateralRaise), ATHLTHRepMotionProfile.lateralRaise.minimumExcursion)
        summary.record(excursion: 2.0)
        XCTAssertNil(summary.calibration(profile: .curl, confirmed: 4))
    }
}


extension ATHLTHRepMotionDetectorTests {
    func testCycleTimingAndQuietReviewAreDraftOnly() {
        var detector = ATHLTHRepMotionDetector(profile: .curl)
        var time = 0.0
        detector.ingest(timestamp: time, x: 0, y: 0, z: 0)
        for rate in Array(repeating: 1.0, count: 20) + Array(repeating: -1.0, count: 20) {
            time += 0.05
            detector.ingest(timestamp: time, x: rate, y: 0, z: 0)
        }
        XCTAssertEqual(detector.count, 1)
        let cycle = detector.summary.timings(confirmed: 1, uninterrupted: detector.uninterrupted)?.first
        XCTAssertNotNil(cycle)
        XCTAssertGreaterThan(cycle?.elapsed ?? 0, 1)
        XCTAssertLessThanOrEqual(cycle?.activeSeconds ?? 100, cycle?.elapsed ?? 0)
        XCTAssertNil(detector.summary.timings(confirmed: 2, uninterrupted: true))
        for _ in 0..<80 {
            time += 0.05
            detector.ingest(timestamp: time, x: 0, y: 0, z: 0)
        }
        XCTAssertFalse(detector.suggestsReview)
        for _ in 0..<100 {
            time += 0.05
            detector.ingest(timestamp: time, x: 0, y: 0, z: 0)
        }
        XCTAssertTrue(detector.suggestsReview)
        XCTAssertEqual(detector.count, 1)
        detector.interrupt()
        XCTAssertFalse(detector.suggestsReview)
        XCTAssertEqual(detector.count, 1)
        XCTAssertNil(detector.summary.timings(confirmed: 1, uninterrupted: detector.uninterrupted))
    }

    func testGapDoesNotSuggestReview() {
        var detector = ATHLTHRepMotionDetector()
        var time = 0.0
        detector.ingest(timestamp: time, x: 0, y: 0, z: 0)
        for rate in Array(repeating: 1.0, count: 20) + Array(repeating: -1.0, count: 20) {
            time += 0.05
            detector.ingest(timestamp: time, x: rate, y: 0, z: 0)
        }
        detector.ingest(timestamp: time + 20, x: 0, y: 0, z: 0)
        XCTAssertFalse(detector.suggestsReview)
        XCTAssertFalse(detector.uninterrupted)
    }
}

extension ATHLTHRepMotionPersonalizationTests {
    func testStableCatalogIdentityAndBoundedLearning() {
        XCTAssertEqual(ATHLTHRepMotionProfile.forLibraryExercise(UUID(uuidString: "eb73c410-e1a7-98dc-36b4-594464a34407")), .curl)
        XCTAssertEqual(ATHLTHRepMotionProfile.forLibraryExercise(UUID(uuidString: "e171cb0d-00a2-2eba-435e-aa2b88343d16")), .lateralRaise)
        XCTAssertNil(ATHLTHRepMotionProfile.forLibraryExercise(UUID()))
        XCTAssertNil(ATHLTHRepMotionProfile.forLibraryExercise(nil))
        let previous = ATHLTHRepMotionCalibration(profile: "curl", excursion: 0.65)
        let candidate = ATHLTHRepMotionCalibration(profile: "curl", excursion: 0.85)
        let merged = previous.incorporating(candidate, profile: .curl)
        XCTAssertEqual(merged.confirmedSets, 2)
        XCTAssertGreaterThan(merged.excursion, previous.excursion)
        XCTAssertLessThan(merged.excursion, 0.72)
    }
}


extension ATHLTHRepMotionDetectorTests {
    func testMotionEvidenceRoundTripAndRejectMismatchedResult() throws {
        let cycle = ATHLTHRepMotionCycle(elapsed: 2, outwardActive: 0.8, returnActive: 1, excursion: 0.9)
        var summary = ATHLTHRepMotionCycleSummary()
        summary.record(cycle: cycle)
        let evidence = try XCTUnwrap(ATHLTHRepMotionEvidence.make(summary: summary, detected: 1, confirmed: 1, uninterrupted: true))
        XCTAssertEqual(evidence.averageSeconds, 2)
        XCTAssertEqual(evidence.activeSeconds ?? 0, 1.8, accuracy: 0.001)
        XCTAssertNil(evidence.validated(against: 2))
        XCTAssertEqual(try JSONDecoder().decode(ATHLTHRepMotionEvidence.self, from: JSONEncoder().encode(evidence)), evidence)
        let corrected = ATHLTHRepMotionEvidence.make(summary: summary, detected: 1, confirmed: 2, uninterrupted: true)
        XCTAssertEqual(corrected?.correction, 1)
        XCTAssertNil(corrected?.cycles)
        XCTAssertNil(corrected?.averageSeconds)
        let bad = ATHLTHRepMotionEvidence(detectedReps: 1, confirmedReps: 1,
            cycles: [.init(elapsed: 1, outwardActive: 2, returnActive: 1, excursion: 1)])
        XCTAssertNil(bad.validated(against: 1))
    }

    func testMotionSlowerRepsRequiresEnoughEvidence() {
        let fast = ATHLTHRepMotionCycle(elapsed: 2, outwardActive: 0.8, returnActive: 0.8, excursion: 1)
        let slow = ATHLTHRepMotionCycle(elapsed: 3, outwardActive: 1.2, returnActive: 1.2, excursion: 1)
        let few = ATHLTHRepMotionEvidence(detectedReps: 2, confirmedReps: 2, cycles: [fast, slow])
        XCTAssertNil(few.finalRepsSlower)
        let many = ATHLTHRepMotionEvidence(detectedReps: 6, confirmedReps: 6,
            cycles: Array(repeating: fast, count: 3) + Array(repeating: slow, count: 3))
        XCTAssertEqual(many.finalRepsSlower, true)
    }
}


extension ATHLTHRepMotionDetectorTests {
    func testSupplementaryMovementOnlyDelaysIdleReview() {
        var detector = ATHLTHRepMotionDetector()
        var time = 0.0
        detector.ingest(timestamp: time, x: 0, y: 0, z: 0)
        for rate in Array(repeating: 1.0, count: 20) + Array(repeating: -1.0, count: 20) {
            time += 0.05
            detector.ingest(timestamp: time, x: rate, y: 0, z: 0)
        }
        for _ in 0..<200 {
            time += 0.05
            detector.ingest(timestamp: time, x: 0, y: 0, z: 0, supplementalMotion: true)
        }
        XCTAssertEqual(detector.count, 1)
        XCTAssertFalse(detector.suggestsReview)
        for _ in 0..<180 {
            time += 0.05
            detector.ingest(timestamp: time, x: 0, y: 0, z: 0)
        }
        XCTAssertTrue(detector.suggestsReview)
    }

    func testHeadContextExpiresAndCannotRequireHeadphones() {
        XCTAssertFalse(ATHLTHRepMotionContext.freshHeadMovement(movingAt: nil, receivedAt: 2))
        XCTAssertTrue(ATHLTHRepMotionContext.freshHeadMovement(movingAt: 1.8, receivedAt: 2))
        XCTAssertFalse(ATHLTHRepMotionContext.freshHeadMovement(movingAt: 1, receivedAt: 2))
        XCTAssertFalse(ATHLTHRepMotionContext.freshHeadMovement(movingAt: 3, receivedAt: 2))
        XCTAssertTrue(ATHLTHRepMotionContext.isMoving(acceleration: 0.2, rotation: 0))
        XCTAssertFalse(ATHLTHRepMotionContext.isMoving(acceleration: 0.01, rotation: 0.02))
    }
}


extension ATHLTHRepMotionPersonalizationTests {
    func testExperimentalProfilesAreExplicitlyOptIn() {
        let triceps = UUID(uuidString: "2cffdc33-b93e-7c24-10ae-81d47a8ed59f")
        XCTAssertNil(ATHLTHRepMotionProfile.forLibraryExercise(triceps))
        XCTAssertEqual(ATHLTHRepMotionProfile.forLibraryExercise(triceps, experimental: true), .triceps)
        let legPress = UUID(uuidString: "7566bf9e-e97b-cfbe-efc0-2a534d35075f")
        XCTAssertNil(ATHLTHRepMotionProfile.forLibraryExercise(legPress, experimental: true))
    }

    func testTempoOnlyAcceptsExplicitNumericNoHoldTargets() {
        XCTAssertEqual(ATHLTHRepMotionTempoTarget.seconds("3-0-2-0"), 5)
        XCTAssertEqual(ATHLTHRepMotionTempoTarget.seconds("2020"), 4)
        XCTAssertNil(ATHLTHRepMotionTempoTarget.seconds("3-1-2-0"))
        XCTAssertNil(ATHLTHRepMotionTempoTarget.seconds("3-0-X-0"))
        XCTAssertNil(ATHLTHRepMotionTempoTarget.seconds("slow"))
        let cycle = ATHLTHRepMotionCycle(elapsed: 2, outwardActive: 0.8, returnActive: 0.8, excursion: 1)
        XCTAssertTrue(ATHLTHRepMotionTempoTarget.significantlyDifferent(Array(repeating: cycle, count: 3), target: 4))
        XCTAssertFalse(ATHLTHRepMotionTempoTarget.significantlyDifferent([cycle, cycle], target: 4))
        XCTAssertFalse(ATHLTHRepMotionTempoTarget.significantlyDifferent(Array(repeating: cycle, count: 3), target: 2))
    }
}


extension ATHLTHRepMotionDetectorTests {
    func testInternalConsistencyNeverInventedForInsufficientEvidence() {
        let regular = ATHLTHRepMotionCycle(elapsed: 2, outwardActive: 0.8, returnActive: 0.8, excursion: 1)
        let small = ATHLTHRepMotionCycle(elapsed: 2, outwardActive: 0.8, returnActive: 0.8, excursion: 0.3)
        let few = ATHLTHRepMotionEvidence(detectedReps: 2, confirmedReps: 2, cycles: [regular, small])
        XCTAssertNil(few.internalConsistency)
        XCTAssertFalse(few.suggestsManualCount)
        let variable = ATHLTHRepMotionEvidence(detectedReps: 3, confirmedReps: 3, cycles: [regular, small, regular])
        XCTAssertTrue(variable.suggestsManualCount)
        let stable = ATHLTHRepMotionEvidence(detectedReps: 3, confirmedReps: 3, cycles: [regular, regular, regular])
        XCTAssertFalse(stable.suggestsManualCount)
    }
}


extension ATHLTHRepMotionDetectorTests {
    func testHandsFreeManualEntryNeverRequiresASensor() {
        XCTAssertTrue(ATHLTHRepMotionFlowPolicy.mayOpenCounting(supported: true, hasProfile: false, automatic: false, handsFree: true))
        XCTAssertTrue(ATHLTHRepMotionFlowPolicy.mayOpenCounting(supported: true, hasProfile: true, automatic: true, handsFree: false))
        XCTAssertFalse(ATHLTHRepMotionFlowPolicy.mayOpenCounting(supported: false, hasProfile: true, automatic: true, handsFree: true))
        XCTAssertFalse(ATHLTHRepMotionFlowPolicy.mayOpenCounting(supported: true, hasProfile: false, automatic: true, handsFree: false))
    }

    func testManualTargetOnlySuggestsReviewOnce() {
        XCTAssertTrue(ATHLTHRepMotionFlowPolicy.manualTargetReview(count: 10, target: 10, alreadySuggested: false, handsFree: true, autoReview: true))
        XCTAssertFalse(ATHLTHRepMotionFlowPolicy.manualTargetReview(count: 10, target: 10, alreadySuggested: true, handsFree: true, autoReview: true))
        XCTAssertFalse(ATHLTHRepMotionFlowPolicy.manualTargetReview(count: 0, target: 0, alreadySuggested: false, handsFree: true, autoReview: true))
        XCTAssertFalse(ATHLTHRepMotionFlowPolicy.manualTargetReview(count: 10, target: 10, alreadySuggested: false, handsFree: false, autoReview: true))
    }

    func testReviewGestureMustBeSeparateFromOpeningGesture() {
        XCTAssertFalse(ATHLTHRepMotionFlowPolicy.gestureCanConfirm(reviewOpenedAt: nil, now: 10))
        XCTAssertFalse(ATHLTHRepMotionFlowPolicy.gestureCanConfirm(reviewOpenedAt: 10, now: 10.5))
        XCTAssertTrue(ATHLTHRepMotionFlowPolicy.gestureCanConfirm(reviewOpenedAt: 10, now: 11))
    }

    func testSensorSilenceIsNotASetEnd() {
        XCTAssertFalse(ATHLTHRepMotionFlowPolicy.sensorIsSilent(lastSampleAt: nil, startedAt: 10, now: 12))
        XCTAssertTrue(ATHLTHRepMotionFlowPolicy.sensorIsSilent(lastSampleAt: nil, startedAt: 10, now: 13))
        XCTAssertFalse(ATHLTHRepMotionFlowPolicy.sensorIsSilent(lastSampleAt: 12.8, startedAt: 10, now: 13))
        XCTAssertTrue(ATHLTHRepMotionFlowPolicy.sensorIsSilent(lastSampleAt: 12.8, startedAt: 10, now: 16))
    }
}


extension ATHLTHRepMotionDetectorTests {
    func testQuietReviewAdaptsConservativelyToPersonalTempo() {
        XCTAssertEqual(ATHLTHRepMotionFlowPolicy.reviewQuietSeconds(typicalRepSeconds: nil), 8)
        XCTAssertEqual(ATHLTHRepMotionFlowPolicy.reviewQuietSeconds(typicalRepSeconds: 2), 8)
        XCTAssertEqual(ATHLTHRepMotionFlowPolicy.reviewQuietSeconds(typicalRepSeconds: 6), 12)
        XCTAssertEqual(ATHLTHRepMotionFlowPolicy.reviewQuietSeconds(typicalRepSeconds: 100), 15)
        XCTAssertEqual(ATHLTHRepMotionFlowPolicy.reviewQuietSeconds(typicalRepSeconds: .nan), 8)
    }

    func testSubstantialPartialRepPreventsPrematureIdleReview() {
        var detector = ATHLTHRepMotionDetector(profile: .curl)
        var time = 0.0
        detector.ingest(timestamp: time, x: 0, y: 0, z: 0)
        for rate in Array(repeating: 1.0, count: 20) +
                    Array(repeating: -1.0, count: 16) +
                    Array(repeating: 0.0, count: 3) {
            time += 0.05
            detector.ingest(timestamp: time, x: rate, y: 0, z: 0)
        }
        XCTAssertEqual(detector.count, 1)
        for _ in 0..<20 {
            time += 0.05
            detector.ingest(timestamp: time, x: 1, y: 0, z: 0)
        }
        for _ in 0..<170 {
            time += 0.05
            detector.ingest(timestamp: time, x: 0, y: 0, z: 0)
        }
        XCTAssertFalse(detector.suggestsReview)
        XCTAssertEqual(detector.count, 1)
        // Timeout discards the partial cycle; a new quiet window is needed.
        for _ in 0..<240 {
            time += 0.05
            detector.ingest(timestamp: time, x: 0, y: 0, z: 0)
        }
        XCTAssertTrue(detector.suggestsReview)
        XCTAssertFalse(detector.uninterrupted)
        XCTAssertEqual(detector.count, 1)
    }
}


extension ATHLTHRepMotionDetectorTests {
    func testRowCatalogProfilesAreOptInAndDoNotIncludeRowErg() {
        let identifiers = [
            "70ef2690-1baf-af2b-97d7-ed98d540e04c",
            "c520bc7f-27c3-093b-aed1-6b8ba7e68e97",
            "3bf0279e-0efd-07fd-ce41-b4670036d5b5",
            "e8f37b6a-c075-8755-62e3-9cca654c43d1",
            "508aff72-5864-f68d-6998-800fd2b5d3fe",
            "6dd5b273-2f82-ffb0-d7b1-2fb0a8f34ea3"
        ]
        for id in identifiers {
            XCTAssertNil(ATHLTHRepMotionProfile.forLibraryExercise(UUID(uuidString: id)))
            XCTAssertEqual(ATHLTHRepMotionProfile.forLibraryExercise(UUID(uuidString: id), experimental: true), .row)
        }
        XCTAssertNil(ATHLTHRepMotionProfile.forLibraryExercise(
            UUID(uuidString: "C2000000-0000-0000-0000-000000000005"), experimental: true))
        XCTAssertNil(ATHLTHRepMotionProfile.forExercise("Rowing"))
    }

    func testRowRequiresCompleteControlledRotationAndRejectsShortReversals() {
        var detector = ATHLTHRepMotionDetector(profile: .row)
        var time = 0.0
        detector.ingest(timestamp: time, x: 0, y: 0, z: 0)
        func samples(_ values: [Double]) {
            for rate in values {
                time += 0.05
                detector.ingest(timestamp: time, x: 0, y: rate, z: 0)
            }
        }
        // Synthetic, lower-excursion row-like rotation, not a physical validation.
        samples(Array(repeating: 0.6, count: 20))
        XCTAssertEqual(detector.count, 0)
        samples(Array(repeating: -0.6, count: 20))
        XCTAssertEqual(detector.count, 1)
        samples(Array(repeating: 0.0, count: 6))
        // A fast wrist flick is not a complete controlled row.
        samples(Array(repeating: 3.0, count: 4) + Array(repeating: -3.0, count: 4))
        XCTAssertEqual(detector.count, 1)
        // Purely translational movement cannot be counted from angular rate.
        for _ in 0..<40 {
            time += 0.05
            detector.ingest(timestamp: time, x: 0, y: 0, z: 0, supplementalMotion: true)
        }
        XCTAssertEqual(detector.count, 1)
    }
    func testInvalidMotionClockAndInterruptedEvidenceCannotClaimTiming() {
        XCTAssertTrue(ATHLTHRepMotionFlowPolicy.sensorIsSilent(lastSampleAt: 20, startedAt: 10, now: 15))
        XCTAssertTrue(ATHLTHRepMotionFlowPolicy.sensorIsSilent(lastSampleAt: 9, startedAt: 10, now: 11))
        let evidence = ATHLTHRepMotionEvidence(detectedReps: 1, confirmedReps: 1,
            cycles: [.init(elapsed: 2, outwardActive: 1, returnActive: 1, excursion: 1)],
            sensorInterrupted: true)
        XCTAssertNil(evidence.validated(against: 1))
    }
}
