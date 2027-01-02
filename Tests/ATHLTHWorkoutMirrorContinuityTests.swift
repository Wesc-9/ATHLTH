import Foundation
import HealthKit
import XCTest
@testable import ATHLTH

final class ATHLTHWorkoutMirrorContinuityTests: XCTestCase {
    private let startedAt = Date(timeIntervalSince1970: 1_700_000_000)

    private func snapshot(
        kind: WatchWorkoutKind = .running,
        state: WatchWorkoutMirrorState = .running
    ) -> WatchWorkoutLiveSnapshot {
        .init(
            kind: kind,
            state: state,
            startedAt: startedAt,
            capturedAt: startedAt.addingTimeInterval(180),
            elapsedTime: 180,
            heartRate: 151,
            activeCalories: 90,
            distanceMeters: 660,
            averageHeartRate: 145,
            maxHeartRate: 153,
            routePointCount: 24
        )
    }

    func testFinalPartialStageRetainsEvidenceWithoutClaimingFullCompletion() {
        let first = ATHLTHRecordedRunningStep(
            index: 0, title: "Warm-up", phase: "warmup", activeSeconds: 300, distanceMeters: 500)
        let partial = ATHLTHRecordedRunningStep(
            index: 1, title: "Interval", phase: "interval", activeSeconds: 45, distanceMeters: 180)
        let rows = ATHLTHWatchFinalRunningEvidence.appendingPartial(
            partial, to: [first], expectedCount: 3)
        XCTAssertEqual(rows, [first, partial])
        XCTAssertEqual(ATHLTHWatchFinalRunningEvidence.appendingPartial(
            partial, to: rows, expectedCount: 3), rows)
        XCTAssertFalse(ATHLTHWatchFinalRunningEvidence.isComplete(
            declaredComplete: false, recorded: rows, expectedCount: 2))
        XCTAssertFalse(ATHLTHWatchFinalRunningEvidence.isComplete(
            declaredComplete: true, recorded: rows, expectedCount: 3))
        XCTAssertTrue(ATHLTHWatchFinalRunningEvidence.isComplete(
            declaredComplete: true, recorded: rows, expectedCount: 2))
        var invalid = partial
        invalid.activeSeconds = 0
        XCTAssertEqual(ATHLTHWatchFinalRunningEvidence.appendingPartial(
            invalid, to: [first], expectedCount: 3), [first])
    }

    func testRoutineMirrorBackpressureNeverBlocksExplicitTransitions() {
        let now = startedAt.addingTimeInterval(180)
        func permits(urgent: Bool = false, busy: Bool = false,
                     last: Date? = nil) -> Bool {
            ATHLTHWorkoutMirrorContinuity.maySendSnapshot(
                urgent: urgent, routineInFlight: busy,
                lastSentAt: last, now: now, interval: 2)
        }
        XCTAssertTrue(permits())
        XCTAssertFalse(permits(busy: true))
        XCTAssertFalse(permits(last: now.addingTimeInterval(-1)))
        XCTAssertTrue(permits(last: now.addingTimeInterval(-2)))
        XCTAssertTrue(permits(urgent: true, busy: true, last: now))
    }

    func testRouteCacheThinningAlwaysRetainsLatestPoint() {
        for count in [241, 6001, 6002] {
            let kept = (0..<count).filter {
                ATHLTHWorkoutMirrorContinuity.retainsRouteCacheIndex($0, count: count)
            }
            XCTAssertEqual(kept.first, 0)
            XCTAssertEqual(kept.last, count - 1)
            XCTAssertLessThanOrEqual(kept.count, count / 2 + 1)
        }
    }

    func testMirrorPulseUsesSensorTimestampRatherThanTransportTimestamp() {
        let now = startedAt.addingTimeInterval(180)
        XCTAssertEqual(ATHLTHWorkoutMirrorContinuity.displayHeartRate(
            151, sampledAt: now.addingTimeInterval(-30), now: now), 151)
        XCTAssertEqual(ATHLTHWorkoutMirrorContinuity.displayHeartRate(
            151, sampledAt: now.addingTimeInterval(-46), now: now), 0)
        XCTAssertEqual(ATHLTHWorkoutMirrorContinuity.displayHeartRate(
            151, sampledAt: nil, now: now), 0)
        XCTAssertEqual(ATHLTHWorkoutMirrorContinuity.displayHeartRate(
            .nan, sampledAt: now, now: now), 0)
        XCTAssertEqual(ATHLTHWorkoutMirrorContinuity.displayHeartRate(
            151, sampledAt: now.addingTimeInterval(3), now: now), 0)
    }

    func testFirstMirrorPacketCannotPrecedeItsOwnStart() {
        var invalid = snapshot()
        invalid.startedAt = invalid.capturedAt.addingTimeInterval(1)
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: nil, incoming: invalid))
        invalid.startedAt = Date(timeIntervalSince1970: .infinity)
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: nil, incoming: invalid))
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: nil, incoming: snapshot()))
    }

    func testRecordedLiveStageEvidenceRoundTripsWithoutInventingLegacyResults() throws {
        var live = snapshot()
        live.recordedLiveRunningSteps = [
            ATHLTHRecordedRunningStep(
                index: 0, title: "Run", phase: "interval",
                activeSeconds: 120, distanceMeters: 420
            )
        ]
        let encoded = try JSONEncoder().encode(live)
        let decoded = try JSONDecoder().decode(WatchWorkoutLiveSnapshot.self, from: encoded)
        XCTAssertEqual(decoded.recordedLiveRunningSteps, live.recordedLiveRunningSteps)

        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacy.removeValue(forKey: "recordedLiveRunningSteps")
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)
        let old = try JSONDecoder().decode(WatchWorkoutLiveSnapshot.self, from: legacyData)
        XCTAssertNil(old.recordedLiveRunningSteps)
        XCTAssertEqual(old.confirmedActiveDuration, 180)
    }

    func testHealthKitSessionEndDoesNotPretendWorkoutWasSaved() {
        XCTAssertEqual(ATHLTHWorkoutMirrorStatePolicy.state(for: .stopped), .ending)
        XCTAssertEqual(ATHLTHWorkoutMirrorStatePolicy.state(for: .ended), .ending)
        XCTAssertEqual(ATHLTHWorkoutMirrorStatePolicy.state(for: .running), .running)
        XCTAssertEqual(ATHLTHWorkoutMirrorStatePolicy.state(for: .paused), .paused)
        XCTAssertNotEqual(ATHLTHWorkoutMirrorStatePolicy.state(for: .ended), .completed)
    }

    func testCompletionBelongsToExactWorkoutRatherThanAnotherNearbyRun() {
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.canApplyCompletion(
            snapshot: snapshot(), kind: .running, startedAt: startedAt,
            endedAt: startedAt.addingTimeInterval(60)
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canApplyCompletion(
            snapshot: snapshot(), kind: .running, startedAt: startedAt.addingTimeInterval(-15),
            endedAt: startedAt.addingTimeInterval(-5)
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canApplyCompletion(
            snapshot: snapshot(), kind: .running, startedAt: startedAt.addingTimeInterval(-15),
            endedAt: startedAt.addingTimeInterval(5)
        ))
    }

    func testWatchStrengthCompletionMustMatchStableMirroredIdentity() {
        let original = UUID()
        var mirrored = snapshot(kind: .strength)
        mirrored.strengthWorkoutID = original
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.canApplyCompletion(
            snapshot: mirrored, kind: .strength,
            startedAt: startedAt,
            endedAt: startedAt.addingTimeInterval(60),
            strengthWorkoutID: original
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canApplyCompletion(
            snapshot: mirrored, kind: .strength,
            startedAt: startedAt,
            endedAt: startedAt.addingTimeInterval(60),
            strengthWorkoutID: UUID()
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canApplyCompletion(
            snapshot: mirrored, kind: .strength,
            startedAt: startedAt,
            endedAt: startedAt.addingTimeInterval(60)
        ), "A result missing the strength ID must not end a newer mirror")
        mirrored.strengthWorkoutID = nil
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.canApplyCompletion(
            snapshot: mirrored, kind: .strength,
            startedAt: startedAt,
            endedAt: startedAt.addingTimeInterval(60)
        ), "Legacy Watch snapshots without stable IDs retain the time guard")
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canApplyCompletion(
            snapshot: mirrored, kind: .strength,
            startedAt: startedAt,
            endedAt: startedAt.addingTimeInterval(-1)
        ), "A result cannot finish before its own start")
    }

    func testDiscardProofBelongsOnlyToExactUnsavedNonStrengthRecording() {
        let id = UUID()
        var live = snapshot()
        live.universalWorkoutID = id
        let proof = WatchWorkoutActivityState(
            isActive: false, title: nil, updatedAt: startedAt.addingTimeInterval(190),
            discardedWorkoutID: id
        )
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.acceptsDiscardedWatchActivity(snapshot: live, activity: proof))
        var another = live
        another.universalWorkoutID = UUID()
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsDiscardedWatchActivity(snapshot: another, activity: proof))
        var completed = live
        completed.state = .completed
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsDiscardedWatchActivity(snapshot: completed, activity: proof))
        var linkedStrength = snapshot(kind: .strength)
        linkedStrength.universalWorkoutID = id
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsDiscardedWatchActivity(snapshot: linkedStrength, activity: proof))
        linkedStrength.strengthWorkoutID = id
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.acceptsDiscardedWatchActivity(snapshot: linkedStrength, activity: proof))
        linkedStrength.strengthWorkoutID = UUID()
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsDiscardedWatchActivity(snapshot: linkedStrength, activity: proof))
        let legacy = WatchWorkoutActivityState(isActive: false, title: nil, updatedAt: proof.updatedAt)
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsDiscardedWatchActivity(snapshot: live, activity: legacy))
    }

    func testShortDiscardRequiresRecorderCapabilityAndStrictFiveMinuteBoundary() {
        var live = snapshot()
        live.universalWorkoutID = UUID()
        live.state = .running
        live.elapsedTime = 299
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canRequestShortDiscard(snapshot: live))
        live.canDiscardShortWorkout = true
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.canRequestShortDiscard(snapshot: live))
        live.elapsedTime = 300
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canRequestShortDiscard(snapshot: live))
        live.elapsedTime = .nan
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canRequestShortDiscard(snapshot: live))
        live.elapsedTime = 10
        live.state = .ending
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canRequestShortDiscard(snapshot: live))
    }

    func testOldInactiveWatchResponseCannotEndNewerMirror() {
        let live = snapshot(kind: .running)
        let oldInactive = WatchWorkoutActivityState(
            isActive: false, title: nil,
            updatedAt: live.capturedAt.addingTimeInterval(-15)
        )
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsInactiveWatchActivity(
            snapshot: live, activity: oldInactive
        ), "A late status from the previous workout cannot close newer live data")

        let confirmedInactive = WatchWorkoutActivityState(
            isActive: false, title: nil,
            updatedAt: live.capturedAt.addingTimeInterval(1)
        )
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.acceptsInactiveWatchActivity(
            snapshot: live, activity: confirmedInactive
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsInactiveWatchActivity(
            snapshot: live,
            activity: WatchWorkoutActivityState(
                isActive: true, title: nil,
                updatedAt: live.capturedAt.addingTimeInterval(1)
            )
        ))
        var completed = live
        completed.state = .completed
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsInactiveWatchActivity(
            snapshot: completed, activity: confirmedInactive
        ))
        var missingStart = live
        missingStart.startedAt = nil
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsInactiveWatchActivity(
            snapshot: missingStart, activity: confirmedInactive
        ))
    }

    func testReattachingSameWatchWorkoutCanRetainMetrics() {
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.mayCarryRecordedMetrics(
            previous: snapshot(),
            newKind: .running,
            newStartedAt: startedAt,
            sameHealthKitSession: true
        ))
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.mayCarryRecordedMetrics(
            previous: snapshot(state: .paused),
            newKind: .running,
            newStartedAt: startedAt,
            sameHealthKitSession: true
        ))
    }

    func testNewWorkoutCannotInheritPreviousPulseOrDistance() {
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.mayCarryRecordedMetrics(
            previous: snapshot(),
            newKind: .running,
            newStartedAt: startedAt.addingTimeInterval(15)
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.mayCarryRecordedMetrics(
            previous: snapshot(),
            newKind: .walking,
            newStartedAt: startedAt
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.mayCarryRecordedMetrics(
            previous: snapshot(state: .completed),
            newKind: .running,
            newStartedAt: startedAt
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.mayCarryRecordedMetrics(
            previous: snapshot(),
            newKind: .running,
            newStartedAt: nil
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.mayCarryRecordedMetrics(
            previous: nil,
            newKind: .running,
            newStartedAt: startedAt
        ))
    }

    func testStrengthFinishCommandRequiresMatchingOriginalRecording() {
        let id = UUID()
        var live = snapshot(kind: .strength)
        live.universalWorkoutID = id
        live.strengthWorkoutID = id
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.canRequestStrengthFinish(
            snapshot: live, workoutID: id, workoutStartedAt: startedAt))
        live.state = .paused
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.canRequestStrengthFinish(
            snapshot: live, workoutID: id, workoutStartedAt: startedAt))
        live.state = .completed
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canRequestStrengthFinish(
            snapshot: live, workoutID: id, workoutStartedAt: startedAt))
        live.state = .running
        live.strengthWorkoutID = UUID()
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canRequestStrengthFinish(
            snapshot: live, workoutID: id, workoutStartedAt: startedAt))
        live.strengthWorkoutID = id
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canRequestStrengthFinish(
            snapshot: live, workoutID: UUID(), workoutStartedAt: startedAt))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canRequestStrengthFinish(
            snapshot: live, workoutID: id,
            workoutStartedAt: startedAt.addingTimeInterval(120)))
    }

    func testDurableEndCannotStopAnotherWorkoutAfterReconnect() {
        let id = UUID()
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.acceptsScopedCommand(
            requestedID: id, recordingID: id, strengthID: nil))
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.acceptsScopedCommand(
            requestedID: id, recordingID: nil, strengthID: id))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsScopedCommand(
            requestedID: id, recordingID: UUID(), strengthID: id))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsScopedCommand(
            requestedID: id, recordingID: id, strengthID: UUID()))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsScopedCommand(
            requestedID: id, recordingID: nil, strengthID: nil))
    }

    func testWatchStrengthMirrorFinishesOnlyMatchingSession() {
        let id = UUID()
        var completed = snapshot(kind: .strength, state: .completed)
        completed.strengthWorkoutID = id

        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.canFinishStrength(
            snapshot: completed, workoutID: id,
            workoutStartedAt: startedAt
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canFinishStrength(
            snapshot: completed, workoutID: UUID(),
            workoutStartedAt: startedAt
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canFinishStrength(
            snapshot: completed, workoutID: id,
            workoutStartedAt: startedAt.addingTimeInterval(120)
        ))
        completed.strengthWorkoutID = nil
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.canFinishStrength(
            snapshot: completed, workoutID: id,
            workoutStartedAt: startedAt.addingTimeInterval(5)
        ), "An older Watch without stable IDs can still finish when clocks agree")
        completed.startedAt = nil
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canFinishStrength(
            snapshot: completed, workoutID: id,
            workoutStartedAt: startedAt
        ))
    }

    func testWatchMirrorRejectsDifferentStrengthIDsEvenWhenTimestampsAgree() {
        var original = snapshot(kind: .strength)
        original.strengthWorkoutID = UUID()
        var incoming = original
        incoming.capturedAt = original.capturedAt.addingTimeInterval(5)
        incoming.strengthWorkoutID = UUID()
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: original, incoming: incoming
        ))
    }

    func testWatchMirrorRejectsOlderBatchAndOtherWorkouts() {
        let current = snapshot()
        var older = snapshot()
        older.capturedAt = current.capturedAt.addingTimeInterval(-5)
        older.state = .paused
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: current, incoming: older
        ))

        var later = snapshot()
        later.capturedAt = current.capturedAt.addingTimeInterval(1)
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: current, incoming: later
        ))

        later.startedAt = startedAt.addingTimeInterval(25)
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: current, incoming: later
        ))
        later.startedAt = startedAt
        later.kind = .walking
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: current, incoming: later
        ))
    }

    func testWatchMirrorCannotReenterRunningAfterEnding() {
        let ending = snapshot(state: .ending)
        var late = snapshot(state: .running)
        late.capturedAt = ending.capturedAt.addingTimeInterval(1)
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: ending, incoming: late
        ))
        late.state = .completed
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: ending, incoming: late
        ))
    }

    func testWatchMirrorCannotResurrectCompletedSession() {
        let completed = snapshot(state: .completed)
        var late = snapshot()
        late.capturedAt = completed.capturedAt.addingTimeInterval(10)
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: completed, incoming: late
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: nil, incoming: lateWithInvalidClock(late)
        ))
    }

    private func lateWithInvalidClock(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) -> WatchWorkoutLiveSnapshot {
        var copy = snapshot
        copy.capturedAt = Date(timeIntervalSince1970: .infinity)
        return copy
    }

    func testOldHealthKitCallbacksCannotModifyNewMirroringSession() {
        let oldSession = NSObject()
        let newSession = NSObject()
        let oldID = ObjectIdentifier(oldSession)
        let newID = ObjectIdentifier(newSession)
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
            activeSession: newID, incomingSession: newID
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
            activeSession: newID, incomingSession: oldID
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
            activeSession: nil, incomingSession: oldID
        ))
    }

    func testInactiveWatchStatusEndsPresentationWithoutClaimingSavedResult() {
        let run = snapshot(kind: .running)
        let strength = snapshot(kind: .strength)
        let pending = snapshot(kind: .strength, state: .ending)
        XCTAssertEqual(
            ATHLTHWorkoutMirrorContinuity.stateAfterInactiveWatchActivity(run),
            .ending
        )
        XCTAssertEqual(
            ATHLTHWorkoutMirrorContinuity.stateAfterInactiveWatchActivity(strength),
            .ending
        )
        XCTAssertEqual(
            ATHLTHWorkoutMirrorContinuity.stateAfterInactiveWatchActivity(pending),
            .ending
        )
        XCTAssertNotEqual(
            ATHLTHWorkoutMirrorContinuity.stateAfterInactiveWatchActivity(strength),
            .completed,
            "Watch inactive is not evidence that its HealthKit result was saved"
        )
        // A later, correlated persisted Watch result can still finish the
        // same session after the inactive indicator stopped the live UI.
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.canApplyCompletion(
            snapshot: pending, kind: .strength,
            startedAt: startedAt,
            endedAt: startedAt.addingTimeInterval(181)
        ))
    }

    func testKnownStrengthIdentityRejectsUnidentifiedLaterLiveSnapshot() {
        var original = snapshot(kind: .strength)
        original.strengthWorkoutID = UUID()
        var late = original
        late.strengthWorkoutID = nil
        late.capturedAt = original.capturedAt.addingTimeInterval(1)
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: original, incoming: late
        ))
        late.strengthWorkoutID = original.strengthWorkoutID
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: original, incoming: late
        ))
    }

    func testActiveMirrorRejectsLaterPacketWithoutWorkoutStart() {
        let original = snapshot(kind: .walking)
        var missingStart = original
        missingStart.startedAt = nil
        missingStart.capturedAt = original.capturedAt.addingTimeInterval(2)
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: original, incoming: missingStart
        ))
        // A legacy preparing session, before any start time is known, may
        // still move into its first recorded start.
        var preparing = snapshot(state: .preparing)
        preparing.startedAt = nil
        var first = preparing
        first.startedAt = startedAt
        first.state = .running
        first.capturedAt = preparing.capturedAt.addingTimeInterval(1)
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
            previous: preparing, incoming: first
        ))
    }

    func testWatchUniversalIdentityRejectsCrossWorkoutLiveReplayForEverySport() {
        for kind: WatchWorkoutKind in [
            .running, .walking, .cycling, .rowing, .stairClimbing,
            .hiit, .functional, .yoga, .other
        ] {
            var previous = snapshot(kind: kind)
            previous.universalWorkoutID = UUID()
            var incoming = previous
            incoming.capturedAt = previous.capturedAt.addingTimeInterval(1)
            XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
                previous: previous, incoming: incoming
            ))
            incoming.universalWorkoutID = UUID()
            XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
                previous: previous, incoming: incoming
            ))
            incoming.universalWorkoutID = nil
            XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsLiveSnapshot(
                previous: previous, incoming: incoming
            ))
        }
    }

    func testWatchCompletionRequiresSameOriginalUniversalWorkoutID() {
        var original = snapshot(kind: .cycling)
        original.universalWorkoutID = UUID()
        let end = startedAt.addingTimeInterval(201)
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canApplyCompletion(
            snapshot: original, kind: .cycling,
            startedAt: startedAt, endedAt: end
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canApplyCompletion(
            snapshot: original, kind: .cycling,
            startedAt: startedAt, endedAt: end,
            universalWorkoutID: UUID()
        ))
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.canApplyCompletion(
            snapshot: original, kind: .cycling,
            startedAt: startedAt, endedAt: end,
            universalWorkoutID: original.universalWorkoutID
        ))
        var old = snapshot(kind: .cycling)
        old.universalWorkoutID = nil
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.canApplyCompletion(
            snapshot: old, kind: .cycling,
            startedAt: startedAt, endedAt: end
        ), "Older Watch snapshots keep their existing time-gated fallback")
    }

    func testStrengthUniversalIDMustAgreeWithOriginalStrengthLog() {
        var original = snapshot(kind: .strength, state: .completed)
        original.strengthWorkoutID = UUID()
        original.universalWorkoutID = UUID()
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.canFinishStrength(
            snapshot: original, workoutID: original.strengthWorkoutID!,
            workoutStartedAt: startedAt
        ))
        original.universalWorkoutID = original.strengthWorkoutID
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.canFinishStrength(
            snapshot: original, workoutID: original.strengthWorkoutID!,
            workoutStartedAt: startedAt
        ))
    }


    func testWatchDelegateAndBuilderCallbacksRequireTheOriginalSession() {
        // Events are queued between HealthKit's delegate queue and MainActor.
        // Session A must not stop/alter B after a restart or recovery.
        let old = NSObject(), current = NSObject()
        for incoming: ObjectIdentifier? in [
            ObjectIdentifier(old), nil
        ] {
            XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
                activeSession: ObjectIdentifier(current),
                incomingSession: incoming ?? ObjectIdentifier(old)
            ))
        }
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
            activeSession: ObjectIdentifier(current),
            incomingSession: ObjectIdentifier(current)
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
            activeSession: nil,
            incomingSession: ObjectIdentifier(current)
        ))
    }

    func testPreparedWatchLaunchPreflightIsExclusiveUntilReleased() {
        XCTAssertTrue(ATHLTHWatchPreparedLaunchReservationPolicy.mayBegin(
            pendingID: nil
        ))
        for kind in WatchWorkoutKind.allCases {
            XCTAssertFalse(ATHLTHWatchPreparedLaunchReservationPolicy.mayBegin(
                pendingID: UUID()
            ), "Concurrent prepared launch must be rejected: \\(kind.rawValue)")
        }
        // After the originating async launch returns, that reservation can
        // be released even on denied authorization or failed HealthKit start.
        XCTAssertTrue(ATHLTHWatchPreparedLaunchReservationPolicy.mayBegin(
            pendingID: nil
        ))
    }

    func testCheckpointRecoveryTakesPriorityOverHomeBeforeAndDuringProbe() {
        XCTAssertTrue(ATHLTHWatchStartPreflightAdmissionPolicy.prioritizesRecovery(
            idle: true, hasCheckpoint: true, recovering: false, canPrepare: true))
        XCTAssertTrue(ATHLTHWatchStartPreflightAdmissionPolicy.prioritizesRecovery(
            idle: true, hasCheckpoint: true, recovering: true, canPrepare: false))
        XCTAssertFalse(ATHLTHWatchStartPreflightAdmissionPolicy.prioritizesRecovery(
            idle: true, hasCheckpoint: false, recovering: true, canPrepare: false))
        XCTAssertFalse(ATHLTHWatchStartPreflightAdmissionPolicy.prioritizesRecovery(
            idle: false, hasCheckpoint: true, recovering: true, canPrepare: false))
        XCTAssertFalse(ATHLTHWatchStartPreflightAdmissionPolicy.prioritizesRecovery(
            idle: true, hasCheckpoint: true, recovering: false, canPrepare: false))
    }

    func testMissingPreparedRouteCannotFallBackToFreeRun() {
        XCTAssertFalse(ATHLTHWatchStartPreflightAdmissionPolicy.allowsLegacyRemoteStart(
            observedPreparedTransfer: true))
        XCTAssertTrue(ATHLTHWatchStartPreflightAdmissionPolicy.allowsLegacyRemoteStart(
            observedPreparedTransfer: false))
    }

    func testCheckpointProbeRequiresIdleWatchWithNoPendingStartAndSavedState() {
        for idle in [false, true] {
            for canPrepare in [false, true] {
                for saved in [false, true] {
                    let allowed = ATHLTHWatchStartPreflightAdmissionPolicy.shouldProbeCheckpoint(
                        idle: idle, canPrepare: canPrepare, hasCheckpoint: saved
                    )
                    XCTAssertEqual(allowed, [idle, canPrepare, saved] == [true, true, true])
                }
            }
        }
    }

    func testNewWatchWorkoutRequiresPriorAccountSetupNotLiveReachability() {
        let owner = UUID()
        XCTAssertFalse(ATHLTHWatchStartPreflightAdmissionPolicy.hasLinkedAccount(nil))
        XCTAssertTrue(ATHLTHWatchStartPreflightAdmissionPolicy.hasLinkedAccount(owner))
        XCTAssertTrue(ATHLTHWatchStartPreflightAdmissionPolicy.sameLinkedAccount(owner, current: owner))
        XCTAssertFalse(ATHLTHWatchStartPreflightAdmissionPolicy.sameLinkedAccount(owner, current: nil))
        XCTAssertFalse(ATHLTHWatchStartPreflightAdmissionPolicy.sameLinkedAccount(owner, current: UUID()))
        XCTAssertFalse(ATHLTHWatchStartPreflightAdmissionPolicy.sameLinkedAccount(nil, current: nil))
    }

    func testEveryWatchHealthKitStartPathSharesTransientPreflightAdmission() {
        XCTAssertTrue(ATHLTHWatchStartPreflightAdmissionPolicy.canReserve(
            pendingID: nil
        ))
        let existing = UUID()
        for _ in WatchWorkoutKind.allCases {
            XCTAssertFalse(ATHLTHWatchStartPreflightAdmissionPolicy.canReserve(
                pendingID: existing
            ), "Concurrent manual, prepared and remote Watch starts must be rejected")
        }
        XCTAssertTrue(ATHLTHWatchStartPreflightAdmissionPolicy.canReserve(
            pendingID: nil
        ), "Admission must be released after all async start outcomes")
    }

    func testWatchMirrorMutationsRequireOriginalIDAndMatchingStart() throws {
        let originalID = UUID()
        let start = Date(timeIntervalSince1970: 1_900_000_000)
        for type: WatchWorkoutCommand in [
            .pause, .resume, .end, .discardShort, .setTreadmillIncline,
            .setTreadmillTargetPace, .setTreadmillBeltSpeed,
            .returnToStart, .advanceRunningStep, .appendRunningWorkout
        ] {
            var command = WatchWorkoutMirrorCommand(
                command: type, workoutStartedAt: start,
                universalWorkoutID: originalID
            )
            XCTAssertTrue(ATHLTHWatchMirrorCommandAdmission.permits(
                command, currentStartedAt: start,
                currentWorkoutID: originalID
            ), "Valid current command: \\(type.rawValue)")
            command.universalWorkoutID = UUID()
            XCTAssertFalse(ATHLTHWatchMirrorCommandAdmission.permits(
                command, currentStartedAt: start,
                currentWorkoutID: originalID
            ))
            command.universalWorkoutID = nil
            XCTAssertFalse(ATHLTHWatchMirrorCommandAdmission.permits(
                command, currentStartedAt: start,
                currentWorkoutID: originalID
            ), "Missing ID must not downgrade a known recorder")
            command.universalWorkoutID = originalID
            command.workoutStartedAt = start.addingTimeInterval(-15)
            XCTAssertFalse(ATHLTHWatchMirrorCommandAdmission.permits(
                command, currentStartedAt: start,
                currentWorkoutID: originalID
            ), "Queued command from an older workout must not change this one")
            command.workoutStartedAt = nil
            XCTAssertFalse(ATHLTHWatchMirrorCommandAdmission.permits(
                command, currentStartedAt: start,
                currentWorkoutID: originalID
            ))
        }
    }

    func testMirroredMutationRoundTripKeepsOriginalIdentity() throws {
        let originalID = UUID()
        let startedAt = Date(timeIntervalSince1970: 1_900_000_000)
        let command = WatchWorkoutMirrorCommand(
            command: .end, workoutStartedAt: startedAt,
            universalWorkoutID: originalID
        )
        let decoded = try JSONDecoder().decode(
            WatchWorkoutMirrorCommand.self,
            from: JSONEncoder().encode(command)
        )
        XCTAssertEqual(decoded.universalWorkoutID, originalID)
        XCTAssertTrue(ATHLTHWatchMirrorCommandAdmission.permits(
            decoded, currentStartedAt: startedAt,
            currentWorkoutID: originalID
        ))
        // Legacy commands remain decodable but cannot mutate a modern
        // session without its original identity and start.
        let legacy = try JSONDecoder().decode(
            WatchWorkoutMirrorCommand.self,
            from: JSONEncoder().encode(
                WatchWorkoutMirrorCommand(command: .end)
            )
        )
        XCTAssertNil(legacy.universalWorkoutID)
        XCTAssertFalse(ATHLTHWatchMirrorCommandAdmission.permits(
            legacy, currentStartedAt: startedAt,
            currentWorkoutID: originalID
        ))
        let legacyStartOnly = WatchWorkoutMirrorCommand(
            command: .pause, workoutStartedAt: startedAt
        )
        XCTAssertTrue(ATHLTHWatchMirrorCommandAdmission.permits(
            legacyStartOnly, currentStartedAt: startedAt,
            currentWorkoutID: nil
        ), "Unidentified restored legacy session uses strict clock fallback")
        XCTAssertFalse(ATHLTHWatchMirrorCommandAdmission.permits(
            command, currentStartedAt: startedAt,
            currentWorkoutID: nil
        ), "Never downgrade a known sender to an unknown receiver")
    }

    func testReconnectedSessionNeverInheritsUnverifiedWatchSensorValues() {
        let previous = snapshot()
        // Two newly created HealthKit sessions can start in the same
        // second and report the same sport. Time similarity is not proof
        // that old pulse, calories or distance belong to the new workout.
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.mayCarryRecordedMetrics(
            previous: previous, newKind: .running,
            newStartedAt: startedAt, sameHealthKitSession: false
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.mayCarryRecordedMetrics(
            previous: previous, newKind: .running,
            newStartedAt: startedAt
        ))
        XCTAssertTrue(ATHLTHWorkoutMirrorContinuity.mayCarryRecordedMetrics(
            previous: previous, newKind: .running,
            newStartedAt: startedAt, sameHealthKitSession: true
        ))
        XCTAssertFalse(ATHLTHWorkoutMirrorContinuity.mayCarryRecordedMetrics(
            previous: previous, newKind: .walking,
            newStartedAt: startedAt, sameHealthKitSession: true
        ))
    }

    func testWatchFinishCollectionSaveAndGPSRouteOwnOriginalBuilder() {
        let original = NSObject(), replacement = NSObject()
        let originalID = ObjectIdentifier(original)
        XCTAssertTrue(ATHLTHWatchFinishContinuationPolicy.mayContinue(
            originalBuilderID: originalID, activeBuilderID: originalID,
            finishing: true
        ))
        XCTAssertFalse(ATHLTHWatchFinishContinuationPolicy.mayContinue(
            originalBuilderID: originalID,
            activeBuilderID: ObjectIdentifier(replacement), finishing: true
        ), "Late finish/route callbacks cannot finalize another workout")
        XCTAssertFalse(ATHLTHWatchFinishContinuationPolicy.mayContinue(
            originalBuilderID: originalID, activeBuilderID: nil, finishing: true
        ))
        XCTAssertFalse(ATHLTHWatchFinishContinuationPolicy.mayContinue(
            originalBuilderID: originalID, activeBuilderID: originalID,
            finishing: false
        ))
    }

    func testNewMirrorCannotInheritPreviousWorkoutsPreparedAudioCoach() {
        let now = startedAt.addingTimeInterval(250)
        let previousSample = startedAt.addingTimeInterval(200)
        XCTAssertFalse(ATHLTHMirroredAudioCoachSessionPolicy
            .mayAttachPreparedCoach(
                preparedAt: previousSample.addingTimeInterval(-10),
                previousCapturedAt: previousSample,
                isSameHealthKitSession: false, now: now
            ), "Old phone speech cannot attach to a new Watch workout")
        XCTAssertTrue(ATHLTHMirroredAudioCoachSessionPolicy
            .mayAttachPreparedCoach(
                preparedAt: previousSample.addingTimeInterval(5),
                previousCapturedAt: previousSample,
                isSameHealthKitSession: false, now: now
            ), "Freshly prepared phone speech may attach to its next workout")
        XCTAssertTrue(ATHLTHMirroredAudioCoachSessionPolicy
            .mayAttachPreparedCoach(
                preparedAt: previousSample.addingTimeInterval(-10),
                previousCapturedAt: previousSample,
                isSameHealthKitSession: true, now: now
            ), "Reattaching the identical original session can keep preparation")
    }

    func testMirroredAudioCoachRejectsExpiredOrFuturePreparation() {
        let now = startedAt.addingTimeInterval(200)
        XCTAssertFalse(ATHLTHMirroredAudioCoachSessionPolicy
            .mayAttachPreparedCoach(
                preparedAt: nil, previousCapturedAt: nil,
                isSameHealthKitSession: false, now: now
            ))
        XCTAssertFalse(ATHLTHMirroredAudioCoachSessionPolicy
            .mayAttachPreparedCoach(
                preparedAt: now.addingTimeInterval(-91),
                previousCapturedAt: nil,
                isSameHealthKitSession: false, now: now
            ))
        XCTAssertFalse(ATHLTHMirroredAudioCoachSessionPolicy
            .mayAttachPreparedCoach(
                preparedAt: now.addingTimeInterval(10),
                previousCapturedAt: nil,
                isSameHealthKitSession: false, now: now
            ))
        XCTAssertTrue(ATHLTHMirroredAudioCoachSessionPolicy
            .mayAttachPreparedCoach(
                preparedAt: now.addingTimeInterval(-3),
                previousCapturedAt: nil,
                isSameHealthKitSession: false, now: now
            ))
    }

}

extension ATHLTHWorkoutMirrorContinuityTests {
    func testMixedBatchCannotLoseValidMetricsOrReplaceOwner() {
        var current = snapshot()
        current.universalWorkoutID = UUID()
        current.accountOwnerID = UUID()
        var valid = current
        valid.capturedAt = current.capturedAt.addingTimeInterval(3)
        valid.heartRate = 166
        var foreign = valid
        foreign.universalWorkoutID = UUID()
        foreign.capturedAt = valid.capturedAt.addingTimeInterval(1)
        var wrongOwner = valid
        wrongOwner.accountOwnerID = UUID()
        var missingOwner = valid
        missingOwner.accountOwnerID = nil
        for batch in [[foreign, valid], [valid, foreign], [wrongOwner, valid, missingOwner]] {
            XCTAssertEqual(ATHLTHWorkoutMirrorContinuity.latestSnapshot(in: batch, current: current), valid)
        }
        XCTAssertNil(ATHLTHWorkoutMirrorContinuity.latestSnapshot(
            in: [wrongOwner, foreign, missingOwner], current: current))
    }

    func testFirstWatchSampleMayPrecedePhoneAttachmentButNeverRewindRealMetrics() {
        let current = snapshot()
        var earlier = current
        earlier.capturedAt = current.capturedAt.addingTimeInterval(-3)
        XCTAssertEqual(ATHLTHWorkoutMirrorContinuity.latestSnapshot(
            in: [earlier], current: current, waitingForFirstSample: true), earlier)
        XCTAssertNil(ATHLTHWorkoutMirrorContinuity.latestSnapshot(in: [earlier], current: current))
        earlier.capturedAt = current.capturedAt.addingTimeInterval(-16)
        XCTAssertNil(ATHLTHWorkoutMirrorContinuity.latestSnapshot(
            in: [earlier], current: current, waitingForFirstSample: true))
    }

    func testHealthKitCallbacksPreserveActiveTimeAndOriginalIdentity() throws {
        var live = snapshot()
        live.elapsedTime = 35
        live.accountOwnerID = UUID()
        live.universalWorkoutID = UUID()
        let paused = try XCTUnwrap(ATHLTHWorkoutMirrorContinuity.applyingState(.paused, startedAt: nil, to: live))
        XCTAssertEqual(paused.elapsedTime, 35)
        XCTAssertEqual(ATHLTHWorkoutMirrorContinuity.applyingState(.running, startedAt: startedAt, to: paused), live)
        let ending = try XCTUnwrap(ATHLTHWorkoutMirrorContinuity.applyingState(.ending, startedAt: nil, to: paused))
        XCTAssertEqual(ending.elapsedTime, 35)
        XCTAssertNil(ATHLTHWorkoutMirrorContinuity.applyingState(.running, startedAt: startedAt, to: ending))
    }

    func testWatchMirrorRetriesBackOffAndRespectLowPower() {
        let delays = (0...7).map { ATHLTHWorkoutMirrorContinuity.retryDelayMilliseconds(attempt: $0, lowPower: false) }
        XCTAssertEqual(delays, [350, 3000, 10000, 30000, 60000, 120000, 120000, 120000])
        XCTAssertEqual(ATHLTHWorkoutMirrorContinuity.retryDelayMilliseconds(attempt: 2, lowPower: true), 20000)
    }

    func testInvalidCompletionMetricsCannotReplaceValidLiveValues() {
        XCTAssertEqual(ATHLTHWorkoutMirrorContinuity.completionMetric(.nan, fallback: 180), 180)
        XCTAssertEqual(ATHLTHWorkoutMirrorContinuity.completionMetric(-1, fallback: 660), 660)
        XCTAssertEqual(ATHLTHWorkoutMirrorContinuity.completionMetric(.infinity, fallback: .nan), 0)
        XCTAssertEqual(ATHLTHWorkoutMirrorContinuity.completionMetric(0, fallback: 180), 0)
        XCTAssertEqual(ATHLTHWorkoutMirrorContinuity.completionHeartRate(.nan, fallback: 145), 145)
        XCTAssertNil(ATHLTHWorkoutMirrorContinuity.completionHeartRate(0, fallback: -1))
    }

    func testPhoneFinishOfAQuietWatchDoesNotCountTheHoursTheLogStayedOpen() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let now = start.addingTimeInterval((26 * 60 * 60) + (38 * 60) + 40)
        let empty = ATHLTHWatchOwnedStrengthPhoneFinishPolicy.savedActiveDuration(
            startedAt: start, now: now, lastSetCompletedAt: nil, confirmedWatchDuration: nil)
        XCTAssertEqual(empty, 1, accuracy: 0.001)
        XCTAssertEqual(
            ATHLTHWatchOwnedStrengthPhoneFinishPolicy.unconfirmedGap(
                startedAt: start, now: now, savedActiveDuration: empty),
            now.timeIntervalSince(start) - 1,
            accuracy: 0.001
        )

        let lastSet = start.addingTimeInterval(20 * 60)
        XCTAssertEqual(
            ATHLTHWatchOwnedStrengthPhoneFinishPolicy.savedActiveDuration(
                startedAt: start, now: now, lastSetCompletedAt: lastSet,
                confirmedWatchDuration: nil),
            20 * 60,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ATHLTHWatchOwnedStrengthPhoneFinishPolicy.savedActiveDuration(
                startedAt: start, now: now, lastSetCompletedAt: lastSet,
                confirmedWatchDuration: 45 * 60),
            45 * 60,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ATHLTHWatchOwnedStrengthPhoneFinishPolicy.savedActiveDuration(
                startedAt: start, now: start.addingTimeInterval(30),
                lastSetCompletedAt: nil, confirmedWatchDuration: 45 * 60),
            30,
            accuracy: 0.001
        )

        XCTAssertFalse(ATHLTHWatchLateFinishPolicy.ranOn(
            resultEnd: start.addingTimeInterval(45 * 60), savedEnd: now))
        XCTAssertFalse(ATHLTHWatchOwnedStrengthPhoneFinishPolicy.mirrorIsLive(
            canRequestFinish: false, capturedAt: now, now: now))
        XCTAssertTrue(ATHLTHWatchOwnedStrengthPhoneFinishPolicy.mirrorIsLive(
            canRequestFinish: true, capturedAt: now.addingTimeInterval(-2), now: now))
        XCTAssertFalse(ATHLTHWatchOwnedStrengthPhoneFinishPolicy.mirrorIsLive(
            canRequestFinish: true, capturedAt: now.addingTimeInterval(-90), now: now))
    }

    func testQuietWatchDurationIgnoresAnotherWorkoutsSample() {
        let id = UUID()
        var other = snapshot(kind: .strength, state: .ending)
        other.strengthWorkoutID = UUID()
        other.universalWorkoutID = other.strengthWorkoutID
        other.elapsedTime = 2_400
        XCTAssertNil(ATHLTHWatchOwnedStrengthPhoneFinishPolicy.confirmedDuration(
            snapshot: other, workoutID: id, workoutStartedAt: startedAt))

        var mine = other
        mine.strengthWorkoutID = id
        mine.universalWorkoutID = id
        XCTAssertEqual(
            ATHLTHWatchOwnedStrengthPhoneFinishPolicy.confirmedDuration(
                snapshot: mine, workoutID: id, workoutStartedAt: startedAt),
            2_400
        )
        XCTAssertNotEqual(mine.state, .completed)
    }
}
