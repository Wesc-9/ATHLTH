import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHCompletedRunningPerformanceTests: ATHLTHNorwegianTextTestCase {
    func testEffortComparisonRequiresRecordedSpeedAndTarget() {
        var step = ATHLTHRecordedRunningStep(index: 1, title: "Drag", phase: "main",
            activeSeconds: 300, distanceMeters: 1000)
        XCTAssertNil(IntervalSpeedComparison.evaluate(step))
        step.targetPaceSecondsPerKilometer = 300
        XCTAssertEqual(IntervalSpeedComparison.evaluate(step), .within)
        step.distanceMeters = 1100
        XCTAssertEqual(IntervalSpeedComparison.evaluate(step), .above)
        step.distanceMeters = 900
        XCTAssertEqual(IntervalSpeedComparison.evaluate(step), .below)
        step.distanceMeters = 0
        XCTAssertNil(IntervalSpeedComparison.evaluate(step))
    }

    func testCoachPaceRejectsNonfiniteAndExtremeSpeedInsteadOfTrapping() {
        XCTAssertEqual(ATHLTHCoachRunningIntelligence.observedPaceSecondsPerKilometer(speed: 12), 300)
        for speed in [0.0, -1, .infinity, .nan, Double.leastNonzeroMagnitude, Double.greatestFiniteMagnitude] {
            XCTAssertNil(ATHLTHCoachRunningIntelligence.observedPaceSecondsPerKilometer(speed: speed))
        }
        XCTAssertNil(ATHLTHCoachRunningIntelligence.observedPaceSecondsPerKilometer(speed: nil))
    }

    func testSingleRecordedWatchEffortDoesNotBecomeAnIntervalCard() {
        let phase = ATHLTHRecordedRunningStep(
            index: 0, title: "Run", phase: "main",
            activeSeconds: 1_800, distanceMeters: 5_000,
            isUserReported: false, targetPaceSecondsPerKilometer: nil
        )
        let now = Date()
        var watch = WatchWorkoutResult(
            id: UUID(), kind: .running, healthKitWorkoutUUID: UUID(),
            startedAt: now.addingTimeInterval(-1_800), endedAt: now,
            duration: 1_800, activeCalories: 200, distanceMeters: 5_000,
            averageHeartRate: nil, maxHeartRate: nil, routePointCount: 50
        )
        watch.structuredWorkoutFullyCompleted = true
        watch.structuredWorkoutTitle = "Styrke"
        watch.recordedRunningSteps = [phase]
        let performance = ATHLTHCompletedRunningPerformance(watch: watch)
        XCTAssertNotNil(performance)
        if let performance {
            XCTAssertEqual(performance.title, "Løpeøkt")
            XCTAssertFalse(ATHLTHRunningResultPresentation.hasDetailedPhases(performance))
        }
        XCTAssertEqual(
            ATHLTHRunningResultPresentation.titleForRun("Styrke", fallback: "Løpeøkt"),
            "Løpeøkt"
        )
        XCTAssertEqual(
            ATHLTHRunningResultPresentation.titleForRun("Bakkedrag", fallback: "Løpeøkt"),
            "Bakkedrag"
        )
    }

    func testWarmupAndEffortStillQualifyForPhaseDetails() {
        let now = Date()
        var watch = WatchWorkoutResult(
            id: UUID(), kind: .running, healthKitWorkoutUUID: UUID(),
            startedAt: now.addingTimeInterval(-600), endedAt: now,
            duration: 600, activeCalories: 80, distanceMeters: 1_500,
            averageHeartRate: nil, maxHeartRate: nil, routePointCount: 20
        )
        watch.structuredWorkoutFullyCompleted = true
        watch.recordedRunningSteps = [sample(0, phase: "warmup"), sample(1)]
        let performance = ATHLTHCompletedRunningPerformance(watch: watch)
        XCTAssertNotNil(performance)
        if let performance {
            XCTAssertTrue(ATHLTHRunningResultPresentation.hasDetailedPhases(performance))
        }
    }

    private func sample(_ index: Int, phase: String = "main",
                        meters: Double = 800) -> ATHLTHRecordedRunningStep {
        ATHLTHRecordedRunningStep(
            index: index, title: "Intervall", phase: phase,
            activeSeconds: 240, distanceMeters: meters,
            isUserReported: false,
            targetPaceSecondsPerKilometer: 240
        )
    }

    func testIncompleteWorkoutsAndDuplicateSplitsNeverQualify() {
        XCTAssertFalse(ATHLTHCompletedRunningPerformance.validFullRecording(
            [sample(0)], expectedCount: 9
        ))
        XCTAssertFalse(ATHLTHCompletedRunningPerformance.validFullRecording(
            [sample(0), sample(0)], expectedCount: 2
        ))
    }

    func testRecordedSpeedIsIndependentOfTargetPace() throws {
        let steps = [
            sample(0, phase: "warmup"),
            sample(1),
            sample(2, phase: "recovery", meters: 200),
            sample(3),
            sample(4, phase: "cooldown")
        ]
        XCTAssertTrue(ATHLTHCompletedRunningPerformance.validFullRecording(
            steps, expectedCount: 5
        ))

        let now = Date()
        var result = WatchWorkoutResult(
            id: UUID(), kind: .running, healthKitWorkoutUUID: nil,
            startedAt: now.addingTimeInterval(-1200), endedAt: now,
            duration: 1200, activeCalories: 100, distanceMeters: 3500,
            averageHeartRate: nil, maxHeartRate: nil, routePointCount: 20
        )
        result.structuredWorkoutFullyCompleted = false
        result.recordedRunningSteps = steps
        XCTAssertNil(ATHLTHCompletedRunningPerformance(watch: result))

        result.structuredWorkoutFullyCompleted = true
        let actual = try XCTUnwrap(
            ATHLTHCompletedRunningPerformance(watch: result)
        )
        XCTAssertEqual(actual.workSteps.count, 2)
        XCTAssertEqual(actual.averageWorkSpeed ?? 0, 12, accuracy: 0.01)
        // Target pace is 4:00/km = 15 km/t; actual was just 12 km/t.
        XCTAssertNotEqual(actual.averageWorkSpeed, 15)
    }

    func testPlannedFieldsSurviveRecordingAndLegacyHistoryDecodes() throws {
        var phase = sample(1)
        phase.targetDurationSeconds = 240
        phase.targetHeartRateZone = 4
        phase.targetTreadmillInclinePercent = 1.5
        let encoded = try JSONEncoder().encode(phase)
        let decoded = try JSONDecoder().decode(ATHLTHRecordedRunningStep.self,
                                               from: encoded)
        XCTAssertEqual(decoded.targetDurationSeconds, 240)
        XCTAssertEqual(decoded.targetHeartRateZone, 4)
        XCTAssertEqual(decoded.targetTreadmillInclinePercent, 1.5)

        var legacy = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        legacy.removeValue(forKey: "targetDurationSeconds")
        legacy.removeValue(forKey: "targetHeartRateZone")
        legacy.removeValue(forKey: "targetTreadmillInclinePercent")
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)
        let migrated = try JSONDecoder().decode(ATHLTHRecordedRunningStep.self,
                                                from: legacyData)
        XCTAssertNil(migrated.targetDurationSeconds)
        XCTAssertNil(migrated.targetHeartRateZone)
        XCTAssertNil(migrated.targetTreadmillInclinePercent)
    }

    func testUniqueHistoricalHealthKitMatchNeverInfersAnAmbiguousWorkout() throws {
        let endedAt = Date(timeIntervalSince1970: 1_800_000_000)
        func completed(_ id: UUID, _ healthID: UUID?, _ ended: Date)
            throws -> ATHLTHCompletedRunningPerformance {
            let steps = [
                sample(0, phase: "warmup"),
                sample(1, phase: "work"),
                sample(2, phase: "recovery", meters: 150)
            ]
            var result = WatchWorkoutResult(
                id: id, kind: .running, healthKitWorkoutUUID: healthID,
                startedAt: ended.addingTimeInterval(-720), endedAt: ended,
                duration: 720, activeCalories: 90, distanceMeters: 1200,
                averageHeartRate: nil, maxHeartRate: nil, routePointCount: 0
            )
            result.structuredWorkoutFullyCompleted = true
            result.recordedRunningSteps = steps
            return try XCTUnwrap(ATHLTHCompletedRunningPerformance(watch: result))
        }

        let exactHealthID = UUID()
        let first = try completed(UUID(), exactHealthID, endedAt)
        let second = try completed(UUID(), nil, endedAt.addingTimeInterval(25))
        let unique = ATHLTHRunningPerformanceHistory.match(
            workoutID: exactHealthID, endDate: endedAt, duration: 720,
            candidates: [first, second]
        )
        XCTAssertEqual(unique?.id, first.id)

        // A different explicit HealthKit UUID cannot win a fuzzy match.
        XCTAssertNil(ATHLTHRunningPerformanceHistory.match(
            workoutID: UUID(), endDate: endedAt, duration: 720,
            candidates: [first]
        ))
        // Only an unlinked legacy result is eligible for a unique
        // time/duration fallback.
        XCTAssertEqual(ATHLTHRunningPerformanceHistory.match(
            workoutID: UUID(), endDate: endedAt, duration: 720,
            candidates: [first, second]
        )?.id, second.id)
        let third = try completed(UUID(), nil, endedAt.addingTimeInterval(10))
        let ambiguous = ATHLTHRunningPerformanceHistory.match(
            workoutID: UUID(), endDate: endedAt, duration: 720,
            candidates: [first, second, third]
        )
        XCTAssertNil(ambiguous)
        XCTAssertNil(ATHLTHRunningPerformanceHistory.match(
            workoutID: UUID(), endDate: endedAt.addingTimeInterval(3_600),
            duration: 720, candidates: [second]
        ))

        // The first snapshot may be missing its HealthKit ID; the later
        // linked snapshot for that same local ID must take priority.
        let sameLocalBackfill = try completed(first.id, exactHealthID, endedAt)
        let firstUnlinked = try completed(first.id, nil, endedAt)
        XCTAssertEqual(ATHLTHRunningPerformanceHistory.match(
            workoutID: exactHealthID, endDate: endedAt, duration: 720,
            candidates: [firstUnlinked, sameLocalBackfill]
        )?.id, first.id)
        XCTAssertNil(ATHLTHRunningPerformanceHistory.match(
            workoutID: UUID(), endDate: endedAt, duration: 720,
            candidates: [firstUnlinked, sameLocalBackfill]
        ))

        // Two local records claiming the same HK recording are ambiguous.
        let duplicateHealth = try completed(UUID(), exactHealthID, endedAt)
        XCTAssertNil(ATHLTHRunningPerformanceHistory.match(
            workoutID: exactHealthID, endDate: endedAt, duration: 720,
            candidates: [first, duplicateHealth]
        ))

        // Conflicting HealthKit UUIDs on the same local ID are also unsafe.
        let conflicted = try completed(first.id, UUID(), endedAt)
        XCTAssertNil(ATHLTHRunningPerformanceHistory.match(
            workoutID: exactHealthID, endDate: endedAt, duration: 720,
            candidates: [first, conflicted]
        ))
    }

    func testProgressionHistoryNeverDuplicatesOneHealthKitWorkout() throws {
        let finished = Date(timeIntervalSince1970: 1_900_000_000)
        let healthID = UUID()
        func sampleRecord(id: UUID, healthID: UUID?)
            throws -> ATHLTHCompletedRunningPerformance {
            var result = WatchWorkoutResult(
                id: id, kind: .running, healthKitWorkoutUUID: healthID,
                startedAt: finished.addingTimeInterval(-600),
                endedAt: finished, duration: 600, activeCalories: 80,
                distanceMeters: 1600, averageHeartRate: nil,
                maxHeartRate: nil, routePointCount: 0
            )
            result.structuredWorkoutFullyCompleted = true
            result.recordedRunningSteps = [
                sample(0, phase: "warmup"), sample(1, phase: "main")
            ]
            return try XCTUnwrap(ATHLTHCompletedRunningPerformance(watch: result))
        }

        let first = try sampleRecord(id: UUID(), healthID: healthID)
        let separateLocal = try sampleRecord(id: UUID(), healthID: healthID)
        XCTAssertNil(ATHLTHRunningPerformanceHistory.reconciledRecord(
            separateLocal, with: [first]
        ), "Two local results must not claim the same HealthKit workout")

        let delayedUnlinked = try sampleRecord(id: first.id, healthID: nil)
        XCTAssertEqual(
            ATHLTHRunningPerformanceHistory.reconciledRecord(
                delayedUnlinked, with: [first]
            )?.healthWorkoutUUID, healthID
        )

        let conflict = try sampleRecord(id: first.id, healthID: UUID())
        XCTAssertNil(ATHLTHRunningPerformanceHistory.reconciledRecord(
            conflict, with: [first]
        ))

        let unlinked = try sampleRecord(id: UUID(), healthID: nil)
        let validBackfill = try sampleRecord(id: unlinked.id, healthID: UUID())
        XCTAssertEqual(
            ATHLTHRunningPerformanceHistory.reconciledRecord(
                validBackfill, with: [unlinked]
            )?.healthWorkoutUUID,
            validBackfill.healthWorkoutUUID
        )
    }

    func testInvalidWatchCompletionCannotCreateProgressionRecord() {
        let start = Date(timeIntervalSince1970: 1_900_000_000)
        var result = WatchWorkoutResult(
            id: UUID(), kind: .running, healthKitWorkoutUUID: UUID(),
            startedAt: start, endedAt: start.addingTimeInterval(600),
            duration: .infinity, activeCalories: 80,
            distanceMeters: 1600, averageHeartRate: nil,
            maxHeartRate: nil, routePointCount: 0
        )
        result.structuredWorkoutFullyCompleted = true
        result.recordedRunningSteps = [
            sample(0, phase: "warmup"), sample(1, phase: "main")
        ]
        XCTAssertNil(ATHLTHCompletedRunningPerformance(watch: result))
        result.duration = 600
        result.endedAt = start.addingTimeInterval(-1)
        XCTAssertNil(ATHLTHCompletedRunningPerformance(watch: result))
        result.endedAt = start.addingTimeInterval(600)
        XCTAssertNotNil(ATHLTHCompletedRunningPerformance(watch: result))
    }

    func testPartialWatchIntervalsWithMeasuredMinutesDoNotBecomeCompleteSteps()
        throws {
        let now = Date(timeIntervalSince1970: 1_900_000_000)
        var result = WatchWorkoutResult(
            id: UUID(), kind: .running, healthKitWorkoutUUID: UUID(),
            startedAt: now.addingTimeInterval(-600), endedAt: now,
            duration: 600, activeCalories: 70, distanceMeters: 1_200,
            averageHeartRate: nil, maxHeartRate: nil, routePointCount: 4
        )
        result.structuredWorkoutFullyCompleted = false
        result.recordedRunningSteps = [
            sample(0, phase: "warmup"),
            sample(2, phase: "main")
        ]
        let valid = ATHLTHRecordedRunningMinute(
            stepIndex: 0, stepElapsedAtEndSeconds: 60,
            activeSeconds: 60, recordedDistanceMeters: 160,
            watchHeartRateBPM: nil,
            targetPaceSecondsPerKilometer: nil,
            targetTreadmillInclinePercent: nil,
            manuallyEnteredTreadmillInclinePercent: nil
        )
        var invalid = valid
        invalid.stepIndex = 1
        invalid.recordedDistanceMeters = .infinity
        result.recordedRunningMinutes = [valid, invalid]
        let performance = try XCTUnwrap(
            ATHLTHCompletedRunningPerformance(watch: result)
        )
        XCTAssertTrue(performance.steps.isEmpty,
                      "Incomplete intervals cannot qualify as complete PR evidence")
        XCTAssertEqual(performance.minutes?.count, 1)
        XCTAssertEqual(performance.minutes?.first?.recordedDistanceMeters, 160)
    }

    func testInvalidMinuteOnlyWatchEvidenceDoesNotCreateRunningPerformance() {
        let now = Date(timeIntervalSince1970: 1_900_000_000)
        var watch = WatchWorkoutResult(
            id: UUID(), kind: .walking, healthKitWorkoutUUID: UUID(),
            startedAt: now.addingTimeInterval(-120), endedAt: now,
            duration: 120, activeCalories: 20, distanceMeters: 300,
            averageHeartRate: nil, maxHeartRate: nil, routePointCount: 0
        )
        watch.structuredWorkoutFullyCompleted = false
        var broken = ATHLTHRecordedRunningMinute(
            stepIndex: 0, stepElapsedAtEndSeconds: 60,
            activeSeconds: 60, recordedDistanceMeters: 100,
            watchHeartRateBPM: nil,
            targetPaceSecondsPerKilometer: nil,
            targetTreadmillInclinePercent: nil,
            manuallyEnteredTreadmillInclinePercent: nil
        )
        broken.stepElapsedAtEndSeconds = .infinity
        watch.recordedRunningMinutes = [broken]
        XCTAssertNil(ATHLTHCompletedRunningPerformance(watch: watch))
    }
}

final class ATHLTHSoloGhostHistoryTests: XCTestCase {
    func testSoloResultSurvivesTransferWithoutFullIntervalRecording() throws {
        let now = Date()
        var watch = WatchWorkoutResult(id: UUID(), kind: .running, healthKitWorkoutUUID: UUID(),
            startedAt: now.addingTimeInterval(-300), endedAt: now,
            duration: 300, activeCalories: 10, distanceMeters: 1000,
            averageHeartRate: nil, maxHeartRate: nil, routePointCount: 0)
        watch.soloGhostResult = ATHLTHSoloGhostComparison.result(
            elapsed: 300, meters: 1000, pace: 330, targetMeters: nil, targetSeconds: nil)
        let decoded = try JSONDecoder().decode(WatchWorkoutResult.self, from: JSONEncoder().encode(watch))
        let record = try XCTUnwrap(ATHLTHCompletedRunningPerformance(watch: decoded))
        XCTAssertEqual(record.soloGhostResult?.outcome, .ahead)
        XCTAssertTrue(record.steps.isEmpty)
        XCTAssertEqual(record.title, "Ghost Race")
    }
}
