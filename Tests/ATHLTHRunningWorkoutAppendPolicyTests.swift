import XCTest
@testable import ATHLTH

final class ATHLTHRunningWorkoutAppendPolicyTests: XCTestCase {
    private func step(
        measure: WatchRunningStepMeasure = .time,
        seconds: Double? = 60,
        meters: Double? = nil
    ) -> WatchRunningWorkoutStep {
        WatchRunningWorkoutStep(
            id: UUID(),
            title: "Interval",
            measure: measure,
            distanceMeters: meters,
            durationSeconds: seconds,
            intensityText: nil
        )
    }

    func testExercisePauseIsDistinctFromTransitionAndReservesResumeSlot() {
        let pause = ATHLTHRunningWorkoutAppendPolicy.exercisePauseStage()
        XCTAssertEqual(pause.phase, "rest")
        XCTAssertEqual(pause.isLiveExercisePause, true)
        XCTAssertNotEqual(pause.isLiveExerciseTransition, true)
        XCTAssertFalse(ATHLTHRunningWorkoutAppendPolicy.canBeginLivePause(
            steps: [pause], index: 0, complete: false, awaitingStart: false))
        let free = ATHLTHRunningWorkoutAppendPolicy.freeRunningStage()
        XCTAssertTrue(ATHLTHRunningWorkoutAppendPolicy.canBeginLivePause(
            steps: [free], index: 0, complete: false, awaitingStart: false))
        XCTAssertFalse(ATHLTHRunningWorkoutAppendPolicy.canBeginLivePause(
            steps: Array(repeating: free, count: 149), index: 148, complete: false, awaitingStart: false))
    }

    func testLiveTransitionOnlyCompletesUnqueuedFreeStage() {
        let free = ATHLTHRunningWorkoutAppendPolicy.freeRunningStage()
        let rest = ATHLTHRunningWorkoutAppendPolicy.transitionStage()
        XCTAssertEqual(rest.measure, .open)
        XCTAssertEqual(rest.phase, "rest")
        XCTAssertEqual(rest.isLiveExerciseTransition, true)
        XCTAssertTrue(ATHLTHRunningWorkoutAppendPolicy.canBeginLiveTransition(
            steps: [], index: 0, complete: false, awaitingStart: false))
        XCTAssertTrue(ATHLTHRunningWorkoutAppendPolicy.canBeginLiveTransition(
            steps: [free], index: 0, complete: false, awaitingStart: false))
        for steps in [[rest], [step()], [free, step()]] {
            XCTAssertFalse(ATHLTHRunningWorkoutAppendPolicy.canBeginLiveTransition(
                steps: steps, index: 0, complete: false, awaitingStart: false))
        }
    }

    func testNewWorkoutCanStartNowWithoutInterruptingCurrentRecording() {
        XCTAssertTrue(ATHLTHRunningWorkoutAppendPolicy.canAppend(
            hasInProgressStructuredSteps: false,
            startNow: true,
            steps: [step()]
        ))
        XCTAssertTrue(ATHLTHRunningWorkoutAppendPolicy.canAppend(
            hasInProgressStructuredSteps: false,
            startNow: false,
            steps: [step()]
        ), "Selecting intervals while free running queues them for manual Next")
    }

    func testActiveIntervalsMayBeQueuedButNotOverwritten() {
        XCTAssertTrue(ATHLTHRunningWorkoutAppendPolicy.canAppend(
            hasInProgressStructuredSteps: true,
            startNow: false,
            steps: [step()]
        ))
        XCTAssertFalse(ATHLTHRunningWorkoutAppendPolicy.canAppend(
            hasInProgressStructuredSteps: true,
            startNow: true,
            steps: [step()]
        ))
    }

    func testInvalidAndMissingTargetsAreNotAppended() {
        XCTAssertFalse(ATHLTHRunningWorkoutAppendPolicy.canAppend(
            hasInProgressStructuredSteps: false,
            startNow: true,
            steps: []
        ))
        XCTAssertFalse(ATHLTHRunningWorkoutAppendPolicy.canAppend(
            hasInProgressStructuredSteps: false,
            startNow: true,
            steps: [step(seconds: .nan)]
        ))
        XCTAssertFalse(ATHLTHRunningWorkoutAppendPolicy.canAppend(
            hasInProgressStructuredSteps: false,
            startNow: true,
            steps: [step(measure: .distance, seconds: nil, meters: 0)]
        ))
        XCTAssertTrue(ATHLTHRunningWorkoutAppendPolicy.canAppend(
            hasInProgressStructuredSteps: false,
            startNow: true,
            steps: [step(measure: .distance, seconds: nil, meters: 1000)]
        ))
    }

    func testExcessiveIntervalCountIsRejected() {
        XCTAssertFalse(ATHLTHRunningWorkoutAppendPolicy.canAppend(
            hasInProgressStructuredSteps: false,
            startNow: true,
            steps: (0..<151).map { _ in step() }
        ))
    }
    func testExistingFreeRunningDropsDuplicateWarmupAndWaitsForManualAdvance() {
        let warmup = WatchRunningWorkoutStep(
            id: UUID(), title: "10 minute warmup", measure: .time,
            distanceMeters: nil, durationSeconds: 600,
            intensityText: nil, phase: "warmup"
        )
        let interval = WatchRunningWorkoutStep(
            id: UUID(), title: "4 minute interval", measure: .time,
            distanceMeters: nil, durationSeconds: 240,
            intensityText: nil, phase: "interval"
        )
        let recovery = WatchRunningWorkoutStep(
            id: UUID(), title: "2 minute recovery", measure: .time,
            distanceMeters: nil, durationSeconds: 120,
            intensityText: nil, phase: "recovery"
        )
        let prepared = ATHLTHRunningWorkoutAppendPolicy
            .stepsAfterExistingFreeRun([warmup, interval, recovery])
        XCTAssertEqual(prepared.map(\.phase), ["interval", "recovery"])
        XCTAssertTrue(ATHLTHRunningWorkoutAppendPolicy.canAppend(
            hasInProgressStructuredSteps: false,
            startNow: false,
            steps: prepared
        ))
        let free = ATHLTHRunningWorkoutAppendPolicy.freeRunningStage()
        XCTAssertEqual(free.measure, .open)
        XCTAssertEqual(free.phase, "free")
        XCTAssertFalse(ATHLTHRunningStepEngine.isCompleted(
            step: free, elapsedTime: 3600, distanceMeters: 13000,
            stepStartElapsedTime: 0, stepStartDistanceMeters: 0
        ), "Free stage must never auto-start the queued interval")
    }

    func testQueueOnlyAllowedWhenProgramAlreadyInProgress() {
        let interval = step()
        XCTAssertTrue(ATHLTHRunningWorkoutAppendPolicy.canAppend(
            hasInProgressStructuredSteps: true,
            startNow: false,
            steps: [interval]
        ))
        XCTAssertFalse(ATHLTHRunningWorkoutAppendPolicy.canAppend(
            hasInProgressStructuredSteps: true,
            startNow: true,
            steps: [interval]
        ))
        XCTAssertEqual(
            ATHLTHRunningWorkoutAppendPolicy
                .stepsAfterExistingFreeRun([interval]).count,
            1
        )
        XCTAssertTrue(
            ATHLTHRunningWorkoutAppendPolicy
                .stepsAfterExistingFreeRun([step(
                    measure: .time, seconds: 600
                )]).count == 1
        )
    }

    func testWalkingPartsHaveValidatedTargetsAndRetainWalkingActivity() {
        XCTAssertTrue(ATHLTHRunningWorkoutAppendPolicy.supportsLiveAppend(.walking))
        XCTAssertTrue(ATHLTHRunningWorkoutAppendPolicy.supportsLiveAppend(.running))
        XCTAssertFalse(ATHLTHRunningWorkoutAppendPolicy.supportsLiveAppend(.strength))
        let timed = ATHLTHRunningWorkoutAppendPolicy.walkingPart(durationSeconds: 300, distanceMeters: nil)
        XCTAssertEqual(timed?.steps.first?.measure, .time)
        XCTAssertEqual(timed?.steps.first?.durationSeconds, 300)
        let distance = ATHLTHRunningWorkoutAppendPolicy.walkingPart(durationSeconds: nil, distanceMeters: 500)
        XCTAssertEqual(distance?.steps.first?.measure, .distance)
        XCTAssertEqual(distance?.steps.first?.distanceMeters, 500)
        XCTAssertNil(ATHLTHRunningWorkoutAppendPolicy.walkingPart(durationSeconds: 300, distanceMeters: 500))
        XCTAssertNil(ATHLTHRunningWorkoutAppendPolicy.walkingPart(durationSeconds: nil, distanceMeters: nil))
        XCTAssertNil(ATHLTHRunningWorkoutAppendPolicy.walkingPart(durationSeconds: .nan, distanceMeters: nil))
        XCTAssertEqual(ATHLTHRunningWorkoutAppendPolicy.freeRunningStage(walking: true).measure, .open)
    }
}
