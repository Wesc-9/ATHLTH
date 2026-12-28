import XCTest
@testable import ATHLTH

final class AudioCoachCueQueueTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 10_000)

    private func cue(
        _ kind: ATHLTHCoachEventKind,
        key: String,
        priority: ATHLTHGuidancePriority,
        offset: TimeInterval = 0,
        validFor: TimeInterval = 15
    ) -> ATHLTHCoachQueuedCue {
        let event = ATHLTHCoachEvent(
            kind: kind,
            key: key,
            priority: priority,
            createdAt: origin.addingTimeInterval(offset),
            validFor: validFor
        )
        return ATHLTHCoachQueuedCue(
            event: event,
            text: "A safe test phrase"
        )
    }

    func testChangingIntervalsDropsOldSpeechButKeepsRouteAlerts() {
        var queue = ATHLTHCoachCueQueue()
        for index in 0...1 {
            let event = ATHLTHCoachEvent(
                kind: .runningStep, key: String(index), priority: .structuredStep,
                createdAt: origin, runningStepIndex: index
            )
            XCTAssertTrue(queue.enqueue(
                ATHLTHCoachQueuedCue(event: event, text: "Interval"),
                now: origin
            ))
        }
        XCTAssertTrue(queue.enqueue(
            cue(.routeAlert, key: "route", priority: .routeCritical),
            now: origin
        ))

        queue.discardObsoleteRunningSteps(currentIndex: 1)
        XCTAssertEqual(queue.popNext(now: origin)?.event.kind, .routeAlert)
        XCTAssertEqual(queue.popNext(now: origin)?.event.runningStepIndex, 1)
        XCTAssertNil(queue.popNext(now: origin))
    }

    func testRoutineUpdatesAreNeverQueued() {
        var queue = ATHLTHCoachCueQueue()
        XCTAssertFalse(queue.enqueue(
            cue(.routineMilestone, key: "1km", priority: .routineCoach),
            now: origin
        ))
        XCTAssertNil(queue.popNext(now: origin))
    }

    func testCriticalAlertsLeadStructuredInstructions() {
        var queue = ATHLTHCoachCueQueue()
        XCTAssertTrue(queue.enqueue(
            cue(.runningStep, key: "interval3", priority: .structuredStep),
            now: origin
        ))
        XCTAssertTrue(queue.enqueue(
            cue(.targetAlert, key: "pulseHigh", priority: .targetCritical, offset: 1),
            now: origin.addingTimeInterval(1)
        ))
        XCTAssertTrue(queue.enqueue(
            cue(.routeAlert, key: "offCourse", priority: .routeCritical, offset: 2),
            now: origin.addingTimeInterval(2)
        ))

        XCTAssertEqual(queue.popNext(now: origin.addingTimeInterval(3))?.event.kind, .routeAlert)
        XCTAssertEqual(queue.popNext(now: origin.addingTimeInterval(3))?.event.kind, .targetAlert)
        XCTAssertEqual(queue.popNext(now: origin.addingTimeInterval(3))?.event.kind, .runningStep)
    }

    func testImportantGhostUpdateIsQueuedButPeriodicGhostIsNot() {
        var queue = ATHLTHCoachCueQueue()
        XCTAssertFalse(queue.enqueue(
            cue(.ghostUpdate, key: "periodic", priority: .ghostPeriodic),
            now: origin
        ))
        XCTAssertTrue(queue.enqueue(
            cue(.ghostUpdate, key: "leadChange", priority: .ghostImportant),
            now: origin
        ))
        XCTAssertEqual(
            queue.popNext(now: origin)?.event.key,
            "leadChange"
        )
    }

    func testSamePriorityUsesOldestCueFirst() {
        var queue = ATHLTHCoachCueQueue()
        XCTAssertTrue(queue.enqueue(
            cue(.runningStep, key: "first", priority: .structuredStep),
            now: origin
        ))
        XCTAssertTrue(queue.enqueue(
            cue(.runningStep, key: "second", priority: .structuredStep, offset: 1),
            now: origin.addingTimeInterval(1)
        ))
        XCTAssertEqual(queue.popNext(now: origin.addingTimeInterval(2))?.event.key, "first")
        XCTAssertEqual(queue.popNext(now: origin.addingTimeInterval(2))?.event.key, "second")
    }

    func testSamePriorityAndIdenticalTimestampRetainInsertionOrder() {
        var queue = ATHLTHCoachCueQueue()
        for key in ["first", "second", "third"] {
            XCTAssertTrue(queue.enqueue(
                cue(.strengthSet, key: key, priority: .structuredStep),
                now: origin
            ))
        }
        XCTAssertEqual(queue.popNext(now: origin)?.event.key, "first")
        XCTAssertEqual(queue.popNext(now: origin)?.event.key, "second")
        XCTAssertEqual(queue.popNext(now: origin)?.event.key, "third")
    }

    func testStrengthRestQueueCoalescesToLatestState() {
        var queue = ATHLTHCoachCueQueue()
        XCTAssertTrue(queue.enqueue(
            cue(.strengthRest, key: "rest-start", priority: .structuredStep),
            now: origin
        ))
        XCTAssertTrue(queue.enqueue(
            cue(.strengthRest, key: "rest-end", priority: .structuredStep,
                offset: 1),
            now: origin.addingTimeInterval(1)
        ))
        XCTAssertEqual(queue.pending.count, 1)
        XCTAssertEqual(queue.popNext(now: origin.addingTimeInterval(1))?.event.key,
                       "rest-end")
    }

    func testCoalescesOlderTargetAlertsAndKeepsOtherKinds() {
        var queue = ATHLTHCoachCueQueue()
        XCTAssertTrue(queue.enqueue(
            cue(.targetAlert, key: "low", priority: .targetCritical),
            now: origin
        ))
        XCTAssertTrue(queue.enqueue(
            cue(.runningStep, key: "next", priority: .structuredStep),
            now: origin
        ))
        XCTAssertTrue(queue.enqueue(
            cue(.targetAlert, key: "high", priority: .targetCritical, offset: 1),
            now: origin.addingTimeInterval(1)
        ))
        XCTAssertEqual(queue.pending.count, 2)
        XCTAssertEqual(queue.popNext(now: origin.addingTimeInterval(2))?.event.key, "high")
        XCTAssertEqual(queue.popNext(now: origin.addingTimeInterval(2))?.event.key, "next")
    }

    func testDelayedOlderAlertCannotOverwriteNewerPendingState() {
        var queue = ATHLTHCoachCueQueue()
        let now = origin.addingTimeInterval(3)
        for kind in [ATHLTHCoachEventKind.targetAlert, .routeAlert, .strengthRest] {
            XCTAssertTrue(queue.enqueue(
                cue(kind, key: "new", priority: .targetCritical, offset: 2), now: now))
            XCTAssertFalse(queue.enqueue(
                cue(kind, key: "old", priority: .targetCritical, offset: 1), now: now))
            XCTAssertEqual(queue.popNext(now: now)?.event.key, "new")
        }
    }

    func testRejectsDuplicateKeysAndExpiredAlerts() {
        var queue = ATHLTHCoachCueQueue()
        let event = cue(.runningStep, key: "three", priority: .structuredStep)
        XCTAssertTrue(queue.enqueue(event, now: origin))
        XCTAssertFalse(queue.enqueue(event, now: origin.addingTimeInterval(1)))
        XCTAssertFalse(queue.enqueue(
            cue(.targetAlert, key: "old", priority: .targetCritical, validFor: 2),
            now: origin.addingTimeInterval(5)
        ))
        XCTAssertNil(queue.popNext(now: origin.addingTimeInterval(20)))
    }

    func testQueueBoundAndLowerPriorityCannotReplaceCritical() {
        var queue = ATHLTHCoachCueQueue()
        for idx in 0..<ATHLTHCoachCueQueue.maximumPending {
            XCTAssertTrue(queue.enqueue(
                cue(.runningStep, key: "stage-\(idx)", priority: .structuredStep),
                now: origin
            ))
        }
        XCTAssertFalse(queue.enqueue(
            cue(.runningStep, key: "stage-overflow", priority: .routineCoach),
            now: origin
        ))
        XCTAssertEqual(queue.pending.count, ATHLTHCoachCueQueue.maximumPending)

        XCTAssertTrue(queue.enqueue(
            cue(.routeAlert, key: "urgent", priority: .routeCritical),
            now: origin
        ))
        XCTAssertEqual(queue.pending.count, ATHLTHCoachCueQueue.maximumPending)
        XCTAssertEqual(queue.popNext(now: origin)?.event.key, "urgent")
    }

    func testResetDiscardsQueuedSpokenText() {
        var queue = ATHLTHCoachCueQueue()
        XCTAssertTrue(queue.enqueue(
            cue(.runningStep, key: "stage", priority: .structuredStep),
            now: origin
        ))
        queue.reset()
        XCTAssertTrue(queue.pending.isEmpty)
        XCTAssertNil(queue.popNext(now: origin))
    }

    func testFallbackTypeDoesNotContainRawMessageData() {
        XCTAssertEqual(
            ATHLTHCoachEventFallback.event(
                for: .routeCritical,
                at: origin
            ).kind,
            .routeAlert
        )
        XCTAssertEqual(
            ATHLTHCoachEventFallback.event(
                for: .targetCritical,
                at: origin
            ).priority,
            .targetCritical
        )
    }
    func testPauseDropsStalePaceRouteIntervalAndRestCues() {
        var queue = ATHLTHCoachCueQueue()
        let queued: [(ATHLTHCoachEventKind, ATHLTHGuidancePriority)] = [
            (.runningStep, .structuredStep),
            (.targetAlert, .targetCritical),
            (.routeAlert, .routeCritical),
            (.strengthRest, .structuredStep),
            (.workoutPause, .structuredStep),
            (.manualStatus, .structuredStep)
        ]
        for (index, item) in queued.enumerated() {
            XCTAssertTrue(queue.enqueue(
                cue(item.0, key: String(index), priority: item.1),
                now: origin
            ))
        }
        queue.discardWorkoutMotionCues()
        XCTAssertEqual(
            Set(queue.pending.map(\.event.kind)),
            Set([.workoutPause, .manualStatus])
        )
    }

    func testResumeDiscardsQueuedOldPauseAndStartInstructions() {
        var queue = ATHLTHCoachCueQueue()
        XCTAssertTrue(queue.enqueue(
            cue(.workoutPause, key: "paused", priority: .structuredStep),
            now: origin
        ))
        XCTAssertTrue(queue.enqueue(
            cue(.workoutStart, key: "started", priority: .structuredStep),
            now: origin
        ))
        XCTAssertTrue(queue.enqueue(
            cue(.workoutResume, key: "resumed", priority: .structuredStep),
            now: origin
        ))
        queue.discardPreviousPauseCues()
        XCTAssertEqual(queue.pending.count, 1)
        XCTAssertEqual(queue.popNext(now: origin)?.event.kind, .workoutResume)
    }

    func testCompletionDropsPendingCueAndNextWorkoutStartsWithEmptyQueue() {
        var queue = ATHLTHCoachCueQueue()
        XCTAssertTrue(queue.enqueue(
            cue(.strengthRest, key: "old-rest", priority: .structuredStep),
            now: origin
        ))
        queue.discardForWorkoutCompletion()
        XCTAssertNil(queue.popNext(now: origin))
        XCTAssertTrue(queue.enqueue(
            cue(.runningStep, key: "next-workout", priority: .structuredStep),
            now: origin
        ))
        XCTAssertEqual(queue.popNext(now: origin)?.event.key, "next-workout")
    }
}

extension AudioCoachCueQueueTests {
    func testBoundaryCannotCrossPauseHandoffOrCompletionEvenWhenStepIsUnchanged() {
        var queue = ATHLTHCoachCueQueue()
        let first = queue.boundary(step: 1, at: origin)
        let tick = origin.addingTimeInterval(0.65)
        XCTAssertTrue(queue.permits(first, currentStep: 1, now: tick))
        XCTAssertFalse(queue.permits(first, currentStep: nil, now: tick))
        XCTAssertFalse(queue.permits(first, currentStep: 2, now: tick))
        XCTAssertFalse(queue.permits(first, currentStep: 1, now: origin.addingTimeInterval(4.1)))
        queue.discardWorkoutMotionCues()
        queue.discardPreviousPauseCues()
        XCTAssertFalse(queue.permits(first, currentStep: 1, now: tick))
        let second = queue.boundary(step: 1, at: origin)
        queue.reset()
        XCTAssertFalse(queue.permits(second, currentStep: 1, now: tick))
        let third = queue.boundary(step: 1, at: origin)
        queue.discardForWorkoutCompletion()
        XCTAssertFalse(queue.permits(third, currentStep: 1, now: tick))
    }

    func testPauseDropsQueuedStartAndResume() {
        var queue = ATHLTHCoachCueQueue()
        for kind in [ATHLTHCoachEventKind.workoutStart, .workoutResume, .workoutPause] {
            XCTAssertTrue(queue.enqueue(cue(kind, key: kind.rawValue, priority: .structuredStep), now: origin))
        }
        queue.discardWorkoutMotionCues()
        XCTAssertEqual(queue.pending.map(\.event.kind), [.workoutPause])
    }

    func testHeldRoutineReadoutWaitsBehindInstructionsAndExpires() {
        var queue = ATHLTHCoachCueQueue()
        let split = cue(.routineMilestone, key: "1km", priority: .routineCoach, validFor: 10)
        XCTAssertTrue(queue.holdRoutine(split, now: origin))
        XCTAssertFalse(queue.holdRoutine(split, now: origin))
        XCTAssertNil(queue.popNext(now: origin))
        XCTAssertEqual(queue.popNextRoutine(now: origin.addingTimeInterval(25))?.event.key, "1km")
        XCTAssertTrue(queue.holdRoutine(split, now: origin.addingTimeInterval(25)))
        XCTAssertNil(queue.popNextRoutine(now: origin.addingTimeInterval(31)))
    }

    func testOnlyRoutineReadoutsAreHeldAndTheOldestMakesRoom() {
        var queue = ATHLTHCoachCueQueue()
        XCTAssertFalse(queue.holdRoutine(
            cue(.runningStep, key: "step", priority: .structuredStep), now: origin))
        for key in ["1", "2", "3", "4"] {
            XCTAssertTrue(queue.holdRoutine(
                cue(.routineMilestone, key: key, priority: .routineCoach), now: origin))
        }
        XCTAssertEqual(queue.heldRoutine.map(\.event.key), ["2", "3", "4"])
    }

    func testCountdownKeepsHeldReadoutButPauseAndResetDropIt() {
        var queue = ATHLTHCoachCueQueue()
        let split = cue(.routineMilestone, key: "1km", priority: .routineCoach)
        XCTAssertTrue(queue.holdRoutine(split, now: origin))
        queue.discardInstructions()
        XCTAssertEqual(queue.heldRoutine.count, 1)
        queue.discardWorkoutMotionCues()
        XCTAssertTrue(queue.heldRoutine.isEmpty)
        XCTAssertTrue(queue.holdRoutine(split, now: origin))
        queue.reset()
        XCTAssertTrue(queue.heldRoutine.isEmpty)
    }

    func testQuietPeriodHoldsRoutineReadoutsBack() {
        var gate = ATHLTHGuidancePriorityGate()
        XCTAssertTrue(gate.allowsRoutine(isSpeaking: false, now: origin))
        XCTAssertFalse(gate.allowsRoutine(isSpeaking: true, now: origin))
        _ = gate.voiceDecision(for: .structuredStep, isSpeaking: false,
                               quietPeriodSeconds: 10, now: origin)
        XCTAssertFalse(gate.allowsRoutine(isSpeaking: false, now: origin.addingTimeInterval(9)))
        XCTAssertTrue(gate.allowsRoutine(isSpeaking: false, now: origin.addingTimeInterval(10)))
    }
}
