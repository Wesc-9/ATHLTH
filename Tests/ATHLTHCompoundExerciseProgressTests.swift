import Foundation
import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHCompoundExerciseProgressTests: ATHLTHNorwegianTextTestCase {
    private func exercise() throws -> ATHLTHCompoundExercise {
        let original = try XCTUnwrap(
            RunningWorkoutLibraryStore.builtInTemplates.first {
                ["4 × 4 intervaller", "4 × 4 intervals"].contains($0.title)
            }
        )
        // The catalog is sorted by category and title and always includes
        // other presets. Never confuse the first *visible* exercise with
        // the source workout whose performed 4×4 protocol we are verifying.
        let entries = ATHLTHCompoundExerciseCatalog.build(
            running: [original], workoutCatalog: [], saved: []
        )
        return try XCTUnwrap(entries.first {
            $0.sourceIDs.contains(original.id)
        })
    }

    private func recorded() -> [ATHLTHRecordedRunningStep] {
        let protocolTimes: [(String, Double, Double)] = [
            ("work", 240, 1_000), ("recovery", 120, 150),
            ("work", 240, 1_030), ("recovery", 120, 170),
            ("work", 240, 1_010), ("recovery", 120, 160),
            ("work", 240, 1_040)
        ]
        return protocolTimes.enumerated().map { i, item in
            ATHLTHRecordedRunningStep(
                index: i, title: item.0, phase: item.0,
                activeSeconds: item.1, distanceMeters: item.2
            )
        }
    }

    private func result(
        _ steps: [ATHLTHRecordedRunningStep]
    ) throws -> ATHLTHCompoundExerciseProgress.Result? {
        ATHLTHCompoundExerciseProgress.result(
            for: try exercise(), steps: steps,
            id: UUID(), date: Date(), source: "iPhone"
        )
    }

    func testCompletedNestedFourByFourIsAttributedByActualProtocol() throws {
        let expected = try exercise()
        XCTAssertEqual(expected.blocks.filter { $0.kind == .run && !$0.isRestOrActiveRecovery }.count, 4,
                       "Expected four real running efforts: \(expected.blocks)")
        XCTAssertEqual(expected.blocks.filter { $0.isRestOrActiveRecovery }.count, 3,
                       "Expected three real recoveries: \(expected.blocks)")
        XCTAssertEqual(ATHLTHCompoundExerciseCatalog.fourByFourRecovery(expected.blocks), 120)
        var steps = recorded()
        let before = ATHLTHRecordedRunningStep(
            index: -1, title: "Other work", phase: "main",
            activeSeconds: 500, distanceMeters: 1_200
        )
        steps.insert(before, at: 0)
        let result = try XCTUnwrap(result(steps))
        XCTAssertEqual(result.protocolID, expected.protocolID)
        XCTAssertEqual(result.efforts, 4)
        XCTAssertEqual(result.workSeconds, 960, accuracy: 0.1)
        XCTAssertEqual(result.workDistanceMeters, 4080, accuracy: 0.1)
        XCTAssertFalse(result.reported)
    }

    func testOnlyMeasuredSpeedCountsNotPersonalTarget() throws {
        var steps = recorded()
        for index in steps.indices where steps[index].phase == "work" {
            steps[index].targetPaceSecondsPerKilometer = 150
        }
        let result = try XCTUnwrap(result(steps))
        XCTAssertEqual(result.averageWorkSpeedKmh, 15.3, accuracy: 0.1)
        XCTAssertNotEqual(result.averageWorkSpeedKmh, 24, accuracy: 0.1)
    }

    func testDuplicateOrMissingStepIdentityCannotCreateAnIntervalRecord() throws {
        var steps = recorded()
        steps[1].index = steps[0].index
        XCTAssertNil(try result(steps))
        steps = recorded()
        for index in 3..<steps.count { steps[index].index += 1 }
        XCTAssertNil(try result(steps))
    }

    func testIncompleteEffortCannotBeAnAchievedResult() throws {
        var steps = recorded()
        steps[4].activeSeconds = 40
        XCTAssertNil(try result(steps))
        steps = recorded()
        steps[2].distanceMeters = 0
        XCTAssertNil(try result(steps))
    }

    func testAmbiguousRepeatedProtocolsCannotCreateFabricatedRecord() throws {
        let first = recorded()
        var second = first
        for index in second.indices { second[index].index += first.count }
        XCTAssertNil(try result(first + second))
    }

    func testReportedTreadmillDataIsNotMixedWithWatchMeasuredHistory() throws {
        var steps = recorded()
        steps[0].isUserReported = true
        let reported = try XCTUnwrap(result(steps))
        let measured = try XCTUnwrap(result(recorded()))
        XCTAssertTrue(reported.reported)
        XCTAssertFalse(measured.reported)
        XCTAssertNil(ATHLTHCompoundExerciseProgress.bestMeasured([reported]))
        XCTAssertNotNil(ATHLTHCompoundExerciseProgress.bestMeasured([reported, measured]))
    }
    func testPersonalPaceUsesLatestMeasuredResultAndExcludesReported() throws {
        let exercise = try exercise()
        let older = try XCTUnwrap(ATHLTHCompoundExerciseProgress.result(
            for: exercise, steps: recorded(), id: UUID(),
            date: Date(timeIntervalSince1970: 100), source: "iPhone"))
        var slower = recorded()
        for index in slower.indices where slower[index].phase == "work" {
            slower[index].distanceMeters = 800
        }
        let latest = try XCTUnwrap(ATHLTHCompoundExerciseProgress.result(
            for: exercise, steps: slower, id: UUID(),
            date: Date(timeIntervalSince1970: 200), source: "Apple Watch"))
        slower[0].isUserReported = true
        let reported = try XCTUnwrap(ATHLTHCompoundExerciseProgress.result(
            for: exercise, steps: slower, id: UUID(),
            date: Date(timeIntervalSince1970: 300), source: "iPhone"))
        XCTAssertEqual(ATHLTHCompoundExerciseProgress.latestMeasuredPace([older, reported, latest]), 300)
        XCTAssertNil(ATHLTHCompoundExerciseProgress.latestMeasuredPace([reported]))
        XCTAssertNil(ATHLTHCompoundExerciseProgress.latestMeasuredPace([]))
    }
    func testHeartRateRequiresCoverageOfEveryEffortAndRejectsOverlap() throws {
        let exercise = try exercise()
        let steps = recorded()
        let samples = steps.filter { $0.phase == "work" }.flatMap { step in
            (1...4).map { minute in
                ATHLTHRecordedRunningMinute(
                    stepIndex: step.index, stepElapsedAtEndSeconds: Double(minute * 60),
                    activeSeconds: 60, recordedDistanceMeters: 250,
                    watchHeartRateBPM: 160, targetPaceSecondsPerKilometer: nil,
                    targetTreadmillInclinePercent: nil, manuallyEnteredTreadmillInclinePercent: nil)
            }
        }
        func evaluate(_ minutes: [ATHLTHRecordedRunningMinute]) -> Double? {
            ATHLTHCompoundExerciseProgress.result(
                for: exercise, steps: steps, id: UUID(), date: Date(),
                source: "Apple Watch", minutes: minutes)?.sampledWorkHeartRateBPM
        }
        XCTAssertEqual(evaluate(samples), 160)
        XCTAssertNil(evaluate(samples.filter { $0.stepIndex != 0 }))
        XCTAssertNil(evaluate(samples + [samples[0]]))
        XCTAssertNil(evaluate([]))
    }
}
