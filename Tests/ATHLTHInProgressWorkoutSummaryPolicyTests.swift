import XCTest
@testable import ATHLTH

final class ATHLTHInProgressWorkoutSummaryPolicyTests: XCTestCase {
    private typealias Policy = ATHLTHInProgressWorkoutSummaryPolicy
    private func at(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSinceReferenceDate: 1000 + seconds)
    }

    func testMergedFreeExerciseRejectsOverflowingMeasuredValues() {
        let huge = Double.greatestFiniteMagnitude
        let steps: [ATHLTHRecordedRunningStep] = [
            .init(index: 0, title: "Run", phase: "free", activeSeconds: huge, distanceMeters: huge),
            .init(index: 1, title: "Pause", phase: "rest", activeSeconds: 60, distanceMeters: 0),
            .init(index: 2, title: "Run", phase: "free", activeSeconds: huge, distanceMeters: huge)
        ]
        XCTAssertNil(Policy.groupedRunningRows(
            completed: steps, transitionIndices: [], exercisePauseIndices: [1]))
    }

    func testResumeGroupsFreeExerciseButKeepsPauseAndTransitionSeparate() throws {
        let steps: [ATHLTHRecordedRunningStep] = [
            .init(index: 0, title: "Run", phase: "free", activeSeconds: 300, distanceMeters: 1000),
            .init(index: 1, title: "Pause", phase: "rest", activeSeconds: 60, distanceMeters: 15),
            .init(index: 2, title: "Run", phase: "free", activeSeconds: 300, distanceMeters: 1000),
            .init(index: 3, title: "Transition", phase: "rest", activeSeconds: 120, distanceMeters: 25),
            .init(index: 4, title: "Run", phase: "free", activeSeconds: 180, distanceMeters: 600)
        ]
        let rows = try XCTUnwrap(Policy.groupedRunningRows(
            completed: steps, transitionIndices: [3], exercisePauseIndices: [1]))
        XCTAssertEqual(rows.map(\.kind), [.exercise, .exercisePause, .betweenExercises, .exercise])
        XCTAssertEqual(rows[0].seconds, 600)
        XCTAssertEqual(rows[0].meters, 2000)
        XCTAssertEqual(rows[1].seconds, 60)
        XCTAssertEqual(rows[1].meters, 0)
        let active = try XCTUnwrap(Policy.currentFreeExercise(
            completed: Array(steps.prefix(2)), transitionIndices: [],
            exercisePauseIndices: [1], currentIndex: 2, currentIsPaused: false,
            currentSeconds: 30, currentMeters: 100))
        XCTAssertEqual(active.seconds, 330)
        XCTAssertEqual(active.meters, 1100)
    }

    func testManualRecordingPauseFreezesTransitionAndTotalUntilResume() throws {
        let run = ATHLTHRecordedRunningStep(index: 0, title: "Run", phase: "free",
            activeSeconds: 1800, distanceMeters: 5000)
        // 30 minutes exercise + 5 minutes transition. A manual pause
        // for another 5 minutes is excluded by the original recorder.
        let pausedElapsed = ATHLTHWorkoutSessionClock.elapsed(
            startedAt: at(0), pausedAt: at(2100), excludedPauseSeconds: 0,
            at: at(2400))
        let paused = try XCTUnwrap(Policy.confirmedRunningTotals(
            completed: [run], transitionIndices: [1],
            currentTransitionIndex: 1, currentTransitionSeconds: pausedElapsed - 1800,
            confirmedElapsed: pausedElapsed))
        XCTAssertEqual(paused.totalSeconds, 2100)
        XCTAssertEqual(paused.transitionSeconds, 300)
        let resumedElapsed = ATHLTHWorkoutSessionClock.elapsed(
            startedAt: at(0), pausedAt: nil, excludedPauseSeconds: 300,
            at: at(2460))
        let resumed = try XCTUnwrap(Policy.confirmedRunningTotals(
            completed: [run], transitionIndices: [1],
            currentTransitionIndex: 1, currentTransitionSeconds: resumedElapsed - 1800,
            confirmedElapsed: resumedElapsed))
        XCTAssertEqual(resumed.totalSeconds, 2160)
        XCTAssertEqual(resumed.transitionSeconds, 360)
        XCTAssertEqual(resumed.activeSeconds, 1800)
    }

    func testWatchTransitionUsesRecordedTimeNotPlanTargets() throws {
        let recorded = ATHLTHRecordedRunningStep(index: 0, title: "Run", phase: "free",
            activeSeconds: 2113, distanceMeters: 3940)
        let totals = try XCTUnwrap(Policy.confirmedRunningTotals(
            completed: [recorded], transitionIndices: [1],
            currentTransitionIndex: 1, currentTransitionSeconds: 180, confirmedElapsed: 2293))
        XCTAssertEqual(totals.activeSeconds, 2113)
        XCTAssertEqual(totals.transitionSeconds, 180)
        XCTAssertEqual(totals.totalSeconds, 2293)
        XCTAssertNil(Policy.confirmedRunningTotals(
            completed: [recorded], transitionIndices: [1],
            currentTransitionIndex: 1, currentTransitionSeconds: 180, confirmedElapsed: 2300))
    }

    func testRunningThenTransitionThenStrengthThenOpenTransition() throws {
        let segments: [Policy.Segment] = [
            .init(kind: .exercise, startedAt: at(0), endedAt: at(2113)),
            .init(kind: .betweenExercises, startedAt: at(2113), endedAt: at(2293)),
            .init(kind: .exercise, startedAt: at(2293), endedAt: at(2713)),
            .init(kind: .betweenExercises, startedAt: at(2713), endedAt: nil)
        ]
        let totals = try XCTUnwrap(Policy.totals(startedAt: at(0), segments: segments, asOf: at(2856)))
        XCTAssertEqual(totals.activeSeconds, 2533)
        XCTAssertEqual(totals.pauseSeconds, 323)
        XCTAssertEqual(totals.totalSeconds, 2856)
        let later = try XCTUnwrap(Policy.totals(startedAt: at(0), segments: segments, asOf: at(2866)))
        XCTAssertEqual(later.activeSeconds, totals.activeSeconds)
        XCTAssertEqual(later.transitionSeconds, totals.transitionSeconds + 10)
    }

    func testPauseInsideExerciseIsDistinctFromTransition() throws {
        let segments: [Policy.Segment] = [
            .init(kind: .exercise, startedAt: at(0), endedAt: at(60)),
            .init(kind: .exercisePause, startedAt: at(60), endedAt: at(70)),
            .init(kind: .exercise, startedAt: at(70), endedAt: at(100)),
            .init(kind: .betweenExercises, startedAt: at(100), endedAt: at(120))
        ]
        let totals = try XCTUnwrap(Policy.totals(startedAt: at(0), segments: segments, asOf: at(120)))
        XCTAssertEqual(totals.activeSeconds, 90)
        XCTAssertEqual(totals.exercisePauseSeconds, 10)
        XCTAssertEqual(totals.transitionSeconds, 20)
        XCTAssertEqual(totals.totalSeconds, 120)
        XCTAssertNil(Policy.totals(startedAt: at(0), segments: segments, asOf: at(121)))
    }

    func testTransitionMarkerCannotReclassifyRecordedRunningAsRest() {
        let step = ATHLTHRecordedRunningStep(index: 0, title: "Run", phase: "free",
            activeSeconds: 60, distanceMeters: 200)
        XCTAssertNil(Policy.groupedRunningRows(
            completed: [step], transitionIndices: [0], exercisePauseIndices: []))
        XCTAssertNil(Policy.confirmedRunningTotals(
            completed: [step], transitionIndices: [0, 1],
            currentTransitionIndex: 1, currentTransitionSeconds: 30,
            confirmedElapsed: 90))
    }

    func testMissingOrOverlappingEvidenceIsRejected() {
        for secondStart in [at(59), at(61)] {
            XCTAssertNil(Policy.totals(startedAt: at(0), segments: [
                .init(kind: .exercise, startedAt: at(0), endedAt: at(60)),
                .init(kind: .betweenExercises, startedAt: secondStart, endedAt: nil)
            ], asOf: at(90)))
        }
        XCTAssertNil(Policy.totals(startedAt: at(0), segments: [
            .init(kind: .exercise, startedAt: at(0), endedAt: nil),
            .init(kind: .betweenExercises, startedAt: at(60), endedAt: nil)
        ], asOf: at(90)))
        XCTAssertNil(Policy.totals(startedAt: at(0), segments: [
            .init(kind: .exercise, startedAt: at(0), endedAt: at(100))
        ], asOf: at(90)))
    }
}

extension ATHLTHInProgressWorkoutSummaryPolicyTests {
    func testNativePhoneFreeRunKeepsOriginalRecordingAndJournalAcrossRestore() throws {
        let start = at(0)
        var workout = PhoneWorkout(walking: false, start: start, resumedAt: start,
                                   lastCheckpoint: start, distanceMeters: 1200)
        let id = workout.id

        XCTAssertTrue(workout.beginLiveExerciseTransition(at: at(300)))
        let transition = try XCTUnwrap(workout.currentLiveExerciseTransition)
        XCTAssertEqual(workout.id, id)
        XCTAssertEqual(workout.resumedAt, start)
        XCTAssertNil(workout.end)
        XCTAssertEqual(workout.structuredStepIndex, 1)
        XCTAssertEqual(workout.structuredStepStartElapsedTime, 300)
        XCTAssertEqual(workout.structuredStepStartDistanceMeters, 1200)
        XCTAssertEqual(workout.recordedRunningSteps?.first?.distanceMeters, 1200)
        XCTAssertFalse(workout.beginLiveExerciseTransition(at: at(301)))

        let encoded = try JSONEncoder().encode(workout)
        var restored = try JSONDecoder().decode(PhoneWorkout.self, from: encoded)
        XCTAssertEqual(restored.id, id)
        XCTAssertEqual(restored.currentLiveExerciseTransition?.id, transition.id)

        // Existing whole-workout pause freezes the authoritative clock.
        restored.accumulatedSeconds = restored.elapsed(at: at(330))
        restored.resumedAt = nil
        XCTAssertFalse(restored.queueFreeExerciseAfterLiveTransition())
        let frozen = restored.elapsed(at: at(450))
        let totals = try XCTUnwrap(Policy.confirmedRunningTotals(
            completed: try XCTUnwrap(restored.recordedRunningSteps),
            transitionIndices: [1], currentTransitionIndex: 1,
            currentTransitionSeconds: frozen - 300, confirmedElapsed: frozen))
        XCTAssertEqual(totals.activeSeconds, 300)
        XCTAssertEqual(totals.transitionSeconds, 30)
        XCTAssertEqual(totals.totalSeconds, 330)

        restored.resumedAt = at(450)
        XCTAssertTrue(restored.queueFreeExerciseAfterLiveTransition())
        XCTAssertFalse(restored.queueFreeExerciseAfterLiveTransition())
        XCTAssertEqual(restored.structuredRunningWorkout?.steps.last?.phase, "free")
        XCTAssertEqual(restored.structuredStepIndex, 1, "Queuing must not start the next activity")
        XCTAssertEqual(restored.elapsed(at: at(460)), 340)
        XCTAssertEqual(restored.recordedRunningSteps, workout.recordedRunningSteps)
    }

    func testNativePhoneTransitionDoesNotChangePrescribedRouteOrPausedWorkout() {
        let start = at(0)
        var workout = PhoneWorkout(walking: true, start: start, resumedAt: start,
                                   lastCheckpoint: start)
        workout.plannedRouteID = UUID()
        XCTAssertFalse(workout.beginLiveExerciseTransition(at: at(60)))
        XCTAssertNil(workout.structuredRunningWorkout)

        workout.plannedRouteID = nil
        workout.structuredRunningWorkout = WatchRunningWorkoutTransfer(
            title: "Queued", steps: [ATHLTHRunningWorkoutAppendPolicy.freeRunningStage(walking: true),
                                     ATHLTHRunningWorkoutAppendPolicy.freeRunningStage(walking: true)])
        workout.structuredStepIndex = 0
        XCTAssertFalse(workout.beginLiveExerciseTransition(at: at(60)))
        XCTAssertEqual(workout.structuredRunningWorkout?.steps.count, 2)

        workout.structuredRunningWorkout = nil
        workout.resumedAt = nil
        XCTAssertFalse(workout.beginLiveExerciseTransition(at: at(60)))
        XCTAssertNil(workout.recordedRunningSteps)
    }
}
