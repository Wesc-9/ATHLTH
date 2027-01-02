import XCTest
@testable import ATHLTH

final class ATHLTHLiveActivityDisplayPolicyTests: XCTestCase {
    func testRunningAndWalkingUseDifferentHeadlineMetrics() {
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.resolve(
                kindRaw: "running", phase: "running",
                hasStrengthExercise: false, restEndsAt: nil,
                hasTimedSetCountdown: false, hasRunningStep: false
            ), .running
        )
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.resolve(
                kindRaw: "walking", phase: "running",
                hasStrengthExercise: false, restEndsAt: nil,
                hasTimedSetCountdown: false, hasRunningStep: false
            ), .walking
        )
    }

    func testRunningStepOverridesFreePaceInBothSports() {
        for kind in ["running", "walking"] {
            XCTAssertEqual(
                ATHLTHLiveActivityDisplayPolicy.resolve(
                    kindRaw: kind, phase: "running",
                    hasStrengthExercise: false, restEndsAt: nil,
                    hasTimedSetCountdown: false, hasRunningStep: true
                ), .runningInterval
            )
        }
    }

    func testStrengthRestOverridesTimedSetAndReps() {
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.resolve(
                kindRaw: "strength", phase: "running",
                hasStrengthExercise: true,
                restEndsAt: Date(timeIntervalSince1970: 100),
                hasTimedSetCountdown: true, hasRunningStep: false
            ), .strengthRest
        )
    }

    func testWorkoutPauseCannotPretendStrengthOrIntervalIsActive() {
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.resolve(
                kindRaw: "strength", phase: "paused",
                hasStrengthExercise: true, restEndsAt: nil,
                hasTimedSetCountdown: true, hasRunningStep: false
            ), .paused
        )
    }

    func testStrengthTimedSetIsNotReps() {
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.resolve(
                kindRaw: "strength", phase: "running",
                hasStrengthExercise: true, restEndsAt: nil,
                hasTimedSetCountdown: true, hasRunningStep: false
            ), .strengthTimedSet
        )
    }

    func testMissingMetricDoesNotBecomeNaNOrOutOfRange() {
        XCTAssertNil(ATHLTHLiveActivityDisplayPolicy.safeProgress(.nan))
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.safeProgress(-1), 0)
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.safeProgress(2), 1)
    }

    func testDisconnectedSnapshotIsNotClaimedAsLive() {
        let now = Date(timeIntervalSince1970: 1000)
        XCTAssertTrue(
            ATHLTHLiveActivityDisplayPolicy.isRecent(
                updatedAt: now.addingTimeInterval(-4), now: now
            )
        )
        XCTAssertFalse(
            ATHLTHLiveActivityDisplayPolicy.isRecent(
                updatedAt: now.addingTimeInterval(-35), now: now
            )
        )
    }

    func testSetCountdownStopsAtZeroAndPauseKeepsTime() {
        let start = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.remainingTimedSet(
                secondsAtSnapshot: 75, resumedAt: start,
                now: start.addingTimeInterval(30)
            ), 45
        )
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.remainingTimedSet(
                secondsAtSnapshot: 75, resumedAt: nil,
                now: start.addingTimeInterval(300)
            ), 75
        )
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.remainingTimedSet(
                secondsAtSnapshot: 75, resumedAt: start,
                now: start.addingTimeInterval(120)
            ), 0
        )
    }
    func testCyclingNeedsMeasuredDistanceForPrimaryMetric() {
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.resolve(
                kindRaw: "cycling", phase: "running",
                hasStrengthExercise: false, restEndsAt: nil,
                hasTimedSetCountdown: false, hasRunningStep: false,
                recordedDistanceMeters: 3250
            ), .cycling
        )
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.resolve(
                kindRaw: "cycling", phase: "running",
                hasStrengthExercise: false, restEndsAt: nil,
                hasTimedSetCountdown: false, hasRunningStep: false,
                recordedDistanceMeters: 0
            ), .elapsed
        )
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.resolve(
                kindRaw: "cycling", phase: "running",
                hasStrengthExercise: false, restEndsAt: nil,
                hasTimedSetCountdown: false, hasRunningStep: false,
                recordedDistanceMeters: .nan
            ), .elapsed
        )
    }


    func testCompactIslandRepetitionsDoNotShowLongUnitText() {
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.compactRepetitions(8), "8×")
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.compactRepetitions(12), "12×")
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.compactRepetitions(nil), "—")
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.compactRepetitions(-1), "—")
    }

    func testCompactIslandDistanceKeepsKmUnitAlongsideMusic() {
        // The iOS 27 narrow Dynamic Island must not replace "km" with "k".
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.compactDistance(500), "500m")
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.compactDistance(1_800), "1.8 km")
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.compactDistance(2_400), "2.4 km")
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.compactDistance(12_300), "12.3 km")
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.compactDistance(.nan), "—")
    }

    func testCompactIslandLongSessionsUseShortDuration() {
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.compactDuration(300), "5:00")
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.compactDuration(3_905), "1h05")
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.compactDuration(.infinity), "—")
    }

    func testDynamicIslandShowsBrandOnlyDuringTransitions() {
        for phase in ["idle", "preparing", "ending", "completed", "failed"] {
            XCTAssertTrue(ATHLTHLiveActivityDisplayPolicy.showsBrandMark(phase: phase))
        }
        for phase in ["running", "paused"] {
            XCTAssertFalse(ATHLTHLiveActivityDisplayPolicy.showsBrandMark(phase: phase))
        }
    }

    func testStrengthCompactIslandPrioritizesElapsedTime() {
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.compactMetric(focus: .strengthSet),
            .elapsed
        )
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.compactMetric(focus: .strengthRest),
            .strengthRest
        )
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.compactMetric(focus: .strengthTimedSet),
            .strengthTimedSet
        )
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.compactMetric(focus: .paused),
            .paused
        )
    }

    func testRunningCompactIslandPrioritizesDistanceOrTime() {
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.compactMetric(
                focus: .running, pace: 310, distanceMeters: 2400
            ), .distance
        )
        let invalidPaces: [TimeInterval?] = [nil, .nan, 0, 2_000]
        for pace in invalidPaces {
            XCTAssertEqual(
                ATHLTHLiveActivityDisplayPolicy.compactMetric(
                    focus: .running, pace: pace
                ), .elapsed
            )
        }
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.compactMetric(
                focus: .runningInterval
            ), .runningInterval
        )
    }

    func testWalkingAndCyclingOnlyUseValidRecordedDistance() {
        for sport in [
            ATHLTHLiveActivityDisplayFocus.walking,
            ATHLTHLiveActivityDisplayFocus.cycling
        ] {
            XCTAssertEqual(
                ATHLTHLiveActivityDisplayPolicy.compactMetric(
                    focus: sport, distanceMeters: 4100
                ), .distance
            )
            XCTAssertEqual(
                ATHLTHLiveActivityDisplayPolicy.compactMetric(
                    focus: sport, distanceMeters: 0
                ), .elapsed
            )
            XCTAssertEqual(
                ATHLTHLiveActivityDisplayPolicy.compactMetric(
                    focus: sport, distanceMeters: .nan
                ), .elapsed
            )
        }
    }

    func testIntervalTransitionKeyChangesImmediatelyForTheNextEffort() {
        func key(
            ordinal: Int = 1, recovery: Bool = false,
            title: String = "Work", awaiting: Bool = false
        ) -> String? {
            ATHLTHLiveActivityDisplayPolicy.runningTransitionKey(
                kindRaw: "running", stepIndex: ordinal,
                stepTitle: title, nextStepTitle: "Recovery",
                intervalOrdinal: ordinal, intervalTotal: 4,
                isRecovery: recovery, awaitingMainStart: awaiting
            )
        }
        XCTAssertNotNil(key())
        XCTAssertNotEqual(key(), key(ordinal: 2))
        XCTAssertNotEqual(key(), key(recovery: true))
        XCTAssertNotEqual(key(), key(title: "Recovery"))
        XCTAssertNotEqual(key(), key(awaiting: true))
    }

    func testFreeRunningUsesStableKeyAndOtherSportsDoNotBorrowIntervals() {
        let first = ATHLTHLiveActivityDisplayPolicy.runningTransitionKey(
            kindRaw: "running", stepIndex: nil,
            stepTitle: nil, nextStepTitle: nil,
            intervalOrdinal: nil, intervalTotal: nil,
            isRecovery: nil, awaitingMainStart: nil
        )
        XCTAssertEqual(first, ATHLTHLiveActivityDisplayPolicy.runningTransitionKey(
            kindRaw: "running", stepIndex: nil,
            stepTitle: nil, nextStepTitle: nil,
            intervalOrdinal: nil, intervalTotal: nil,
            isRecovery: nil, awaitingMainStart: nil
        ))
        XCTAssertNil(ATHLTHLiveActivityDisplayPolicy.runningTransitionKey(
            kindRaw: "strength", stepIndex: 1,
            stepTitle: "Set", nextStepTitle: "Rest",
            intervalOrdinal: 1, intervalTotal: 4,
            isRecovery: false, awaitingMainStart: false
        ))
    }

    func testStaleRunningPacketCannotCreateFreshActivityAfterReconnection() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(ATHLTHLiveActivityDisplayPolicy.acceptsActivityCapture(
            updatedAt: now.addingTimeInterval(-20),
            isTerminal: false, now: now
        ))
        XCTAssertFalse(ATHLTHLiveActivityDisplayPolicy.acceptsActivityCapture(
            updatedAt: now.addingTimeInterval(-100),
            isTerminal: false, now: now
        ))
        XCTAssertFalse(ATHLTHLiveActivityDisplayPolicy.acceptsActivityCapture(
            updatedAt: now.addingTimeInterval(15),
            isTerminal: false, now: now
        ))
        XCTAssertTrue(ATHLTHLiveActivityDisplayPolicy.acceptsActivityCapture(
            updatedAt: now.addingTimeInterval(-1_200),
            isTerminal: true, now: now
        ))
        XCTAssertFalse(ATHLTHLiveActivityDisplayPolicy.acceptsActivityCapture(
            updatedAt: Date(timeIntervalSince1970: .infinity),
            isTerminal: true, now: now
        ))
    }


    func testOpenCardioHasNoProgressGoal() {
        XCTAssertFalse(ATHLTHLiveActivityDisplayPolicy.hasCardioEndGoal(remainingSeconds: nil, remainingMeters: nil))
        XCTAssertFalse(ATHLTHLiveActivityDisplayPolicy.hasCardioEndGoal(remainingSeconds: .nan, remainingMeters: -1))
        XCTAssertTrue(ATHLTHLiveActivityDisplayPolicy.hasCardioEndGoal(remainingSeconds: 0, remainingMeters: nil))
        XCTAssertTrue(ATHLTHLiveActivityDisplayPolicy.hasCardioEndGoal(remainingSeconds: nil, remainingMeters: 500))
    }

    func testCompactPillChangesWithTheSportAndDropsTheClockWhenNeeded() {
        let run = ATHLTHLiveActivityDisplayPolicy.compactPill(
            focus: .running, pace: 312, distanceMeters: 4_200
        )
        XCTAssertEqual(run.primary, .pace)
        XCTAssertTrue(run.wideCompanionIsElapsed)
        XCTAssertEqual(run.caption, .pace)
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.compactPace(312), "5:12")

        let runWithoutPace = ATHLTHLiveActivityDisplayPolicy.compactPill(
            focus: .running, pace: nil, distanceMeters: 4_200
        )
        XCTAssertEqual(runWithoutPace.primary, .distance)
        XCTAssertEqual(runWithoutPace.caption, .none)
        XCTAssertTrue(runWithoutPace.wideCompanionIsElapsed)

        let earlyRun = ATHLTHLiveActivityDisplayPolicy.compactPill(
            focus: .running, pace: 312, distanceMeters: 0
        )
        XCTAssertEqual(earlyRun.primary, .pace)
        XCTAssertEqual(earlyRun.caption, .pace)

        let walk = ATHLTHLiveActivityDisplayPolicy.compactPill(
            focus: .walking, pace: 312, distanceMeters: 4_200
        )
        XCTAssertEqual(walk.primary, .distance)
        XCTAssertEqual(walk.caption, .none)
        let walkWithoutDistance = ATHLTHLiveActivityDisplayPolicy.compactPill(
            focus: .walking, pace: 312, distanceMeters: 0
        )
        XCTAssertEqual(walkWithoutDistance.primary, .elapsed)

        let ride = ATHLTHLiveActivityDisplayPolicy.compactPill(
            focus: .cycling, pace: 312, distanceMeters: 1_200
        )
        XCTAssertEqual(ride.primary, .distance)
        XCTAssertEqual(ride.caption, .none)

        let strength = ATHLTHLiveActivityDisplayPolicy.compactPill(
            focus: .strengthSet, setIndex: 2, setCount: 5, reps: 8
        )
        XCTAssertEqual(strength.primary, .setFraction)
        XCTAssertTrue(strength.wideCompanionIsElapsed)
        XCTAssertEqual(strength.caption, .set)
        XCTAssertEqual(ATHLTHLiveActivityDisplayPolicy.compactSetFraction(index: 2, count: 5), "2/5")

        let repsOnly = ATHLTHLiveActivityDisplayPolicy.compactPill(
            focus: .strengthSet, reps: 8
        )
        XCTAssertEqual(repsOnly.primary, .repetitions)
        XCTAssertEqual(repsOnly.caption, .set)

        let rest = ATHLTHLiveActivityDisplayPolicy.compactPill(focus: .strengthRest)
        XCTAssertEqual(rest.primary, .restCountdown)
        XCTAssertFalse(rest.wideCompanionIsElapsed)
        XCTAssertEqual(rest.caption, .rest)
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.compactPill(focus: .strengthTimedSet).primary,
            .timedSetCountdown
        )
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.compactPill(focus: .runningInterval).primary,
            .intervalRemaining
        )
        XCTAssertFalse(
            ATHLTHLiveActivityDisplayPolicy.compactPill(focus: .runningInterval).wideCompanionIsElapsed
        )
        let paused = ATHLTHLiveActivityDisplayPolicy.compactPill(focus: .paused)
        XCTAssertEqual(paused.primary, .paused)
        XCTAssertEqual(paused.caption, .none)
        XCTAssertTrue(paused.wideCompanionIsElapsed)
        XCTAssertNil(ATHLTHLiveActivityDisplayPolicy.compactPace(0))
        XCTAssertNil(ATHLTHLiveActivityDisplayPolicy.compactPace(nil))
        XCTAssertNil(ATHLTHLiveActivityDisplayPolicy.compactSetFraction(index: nil, count: 4))
    }

    func testOtherSportsDoNotBorrowARunningPace() {
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.resolve(
                kindRaw: "functional", phase: "running",
                hasStrengthExercise: true, restEndsAt: nil,
                hasTimedSetCountdown: false, hasRunningStep: false
            ), .strengthSet
        )
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.resolve(
                kindRaw: "hiit", phase: "running",
                hasStrengthExercise: false, restEndsAt: nil,
                hasTimedSetCountdown: false, hasRunningStep: false
            ), .elapsed
        )
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.resolve(
                kindRaw: "rowing", phase: "running",
                hasStrengthExercise: false, restEndsAt: nil,
                hasTimedSetCountdown: false, hasRunningStep: false,
                recordedDistanceMeters: 2_000
            ), .elapsed
        )
        XCTAssertEqual(
            ATHLTHLiveActivityDisplayPolicy.resolve(
                kindRaw: "yoga", phase: "running",
                hasStrengthExercise: false, restEndsAt: nil,
                hasTimedSetCountdown: false, hasRunningStep: false
            ), .elapsed
        )
        let borrowed = ATHLTHLiveActivityDisplayPolicy.compactPill(
            focus: .elapsed, pace: 312, distanceMeters: 2_000
        )
        XCTAssertEqual(borrowed.primary, .elapsed)
    }
}
