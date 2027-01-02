import Foundation

/// Carry a cached metric snapshot only when HealthKit has reattached the
/// identical Watch workout. A newly started workout may have the same sport,
/// but must start without the previous one's pulse, distance or calories.
enum ATHLTHWorkoutMirrorContinuity {
    static func completionMetric(_ value: Double, fallback: Double = 0) -> Double {
        if value.isFinite && value >= 0 { return value }
        return fallback.isFinite && fallback >= 0 ? fallback : 0
    }

    static func completionHeartRate(_ value: Double?, fallback: Double?) -> Double? {
        if let value, value.isFinite, value > 0 { return value }
        if let fallback, fallback.isFinite, fallback > 0 { return fallback }
        return nil
    }

    /// Wire compatibility: zero means no current pulse on the live mirror.
    /// Recorded average/maximum and the original HealthKit data are separate.
    static func displayHeartRate(_ value: Double, sampledAt: Date?, now: Date) -> Double {
        ATHLTHCoachSensorFreshness.validDisplayHeartRate(value, sampledAt: sampledAt, now: now)
            ? value : 0
    }

    /// Routine telemetry is disposable: a newer sample can replace a
    /// delayed one. Explicit workout transitions must bypass this gate.
    static func maySendSnapshot(
        urgent: Bool, routineInFlight: Bool, lastSentAt: Date?,
        now: Date, interval: TimeInterval
    ) -> Bool {
        if urgent { return true }
        guard !routineInFlight else { return false }
        return lastSentAt.map { now.timeIntervalSince($0) >= interval } ?? true
    }

    /// Thin only the in-memory route preview/comparison cache. The original
    /// accepted GPS samples are still inserted into the HealthKit route.
    static func retainsRouteCacheIndex(_ index: Int, count: Int) -> Bool {
        index.isMultiple(of: 2) || index == count - 1
    }

    static func retryDelayMilliseconds(attempt: Int, lowPower: Bool) -> Int {
        let delays = [350, 3_000, 10_000, 30_000, 60_000, 120_000]
        let delay = delays[min(max(attempt, 0), delays.count - 1)]
        return lowPower && attempt >= 2 ? delay * 2 : delay
    }

    // HealthKit state changes are not duration samples. Preserve the Watch
    // builder's active time, including across a pause and a reconnect.
    static func applyingState(_ state: WatchWorkoutMirrorState, startedAt: Date?,
                              to current: WatchWorkoutLiveSnapshot) -> WatchWorkoutLiveSnapshot? {
        guard current.state != .completed, current.state != .failed,
              current.state != .ending || state == .ending,
              state != .preparing || current.state == .preparing else { return nil }
        var result = current
        result.state = state
        result.startedAt = current.startedAt ?? startedAt
        return result
    }

    // Check each packet against the established recording before comparing
    // packets within a batch. A foreign first packet must not veto a valid one.
    static func latestSnapshot(in batch: [WatchWorkoutLiveSnapshot],
                               current: WatchWorkoutLiveSnapshot?,
                               waitingForFirstSample: Bool = false) -> WatchWorkoutLiveSnapshot? {
        var baseline = current
        if waitingForFirstSample, var placeholder = current, let start = placeholder.startedAt {
            // The Watch can send before iPhone finishes attaching. The phone
            // placeholder is not a sensor sample. Allow only a short transit window.
            placeholder.capturedAt = max(start, placeholder.capturedAt.addingTimeInterval(-15))
            baseline = placeholder
        }
        var latest: WatchWorkoutLiveSnapshot?
        for candidate in batch {
            guard acceptsLiveSnapshot(previous: baseline, incoming: candidate),
                  acceptsLiveSnapshot(previous: latest, incoming: candidate) else { continue }
            latest = candidate
        }
        return latest
    }

    static func mayCarryRecordedMetrics(
        previous: WatchWorkoutLiveSnapshot?,
        newKind: WatchWorkoutKind,
        newStartedAt: Date?,
        sameHealthKitSession: Bool = false
    ) -> Bool {
        // Matching sport and wall-clock time are not sufficient evidence:
        // two successive workouts may share them. Keep cached sensor data
        // only when this is literally the same HKWorkoutSession instance.
        guard sameHealthKitSession, let previous,
              let previousStart = previous.startedAt,
              let newStartedAt,
              previous.kind == newKind,
              previous.state == .running ||
                  previous.state == .paused ||
                  previous.state == .preparing,
              abs(previousStart.timeIntervalSince(newStartedAt)) < 2
        else { return false }

        return true
    }


    /// WatchConnectivity batches are not guaranteed to be chronological.
    /// Neither a stale active sample nor a result from an earlier workout
    /// may replace the current HealthKit mirror or trigger a second coach cue.
    static func acceptsLiveSnapshot(
        previous: WatchWorkoutLiveSnapshot?,
        incoming: WatchWorkoutLiveSnapshot
    ) -> Bool {
        guard incoming.capturedAt.timeIntervalSince1970.isFinite else {
            return false
        }
        if let start = incoming.startedAt {
            guard start.timeIntervalSince1970.isFinite,
                  incoming.capturedAt >= start else { return false }
        }
        guard let previous else { return true }
        guard previous.kind == incoming.kind else { return false }
        if let owner = previous.accountOwnerID, incoming.accountOwnerID != owner { return false }
        if incoming.state == .preparing && previous.state != .preparing { return false }
        // Once Watch has proven its universal ID for this HealthKit
        // recording, late WatchConnectivity packets may not erase or
        // replace that identity, even for non-strength sports.
        if let originalID = previous.universalWorkoutID,
           incoming.universalWorkoutID != originalID {
            return false
        }
        // A snapshot that has already established an exact strength
        // identity may never be updated by an unidentifiable or different
        // strength session. Older Watch versions still work when neither
        // snapshot ever carried a stable strength ID.
        if let originalID = previous.strengthWorkoutID,
           incoming.strengthWorkoutID != originalID {
            return false
        }
        // When an active session established a start timestamp, a later
        // packet with a missing start is not proof of the same recording.
        // Keep the pending/preparing legacy path when no start was known.
        if let original = previous.startedAt {
            guard let candidate = incoming.startedAt,
                  candidate.timeIntervalSince1970.isFinite,
                  abs(original.timeIntervalSince(candidate)) < 2
            else { return false }
        }
        if previous.state == .completed || previous.state == .failed {
            return false
        }
        // Stopping HealthKit is irreversible for this session: a queued
        // running/paused update cannot restart its timer while saving.
        if previous.state == .ending &&
            (incoming.state == .running ||
             incoming.state == .paused ||
             incoming.state == .preparing) {
            return false
        }
        // Never rewind even when the new payload is a valid terminal state:
        // an already newer capture must keep ownership of the screen.
        return incoming.capturedAt >= previous.capturedAt
    }

    static func canRequestShortDiscard(snapshot: WatchWorkoutLiveSnapshot) -> Bool {
        snapshot.canDiscardShortWorkout == true &&
        (snapshot.universalWorkoutID != nil ||
            (snapshot.kind == .strength && snapshot.strengthWorkoutID != nil)) &&
        snapshot.elapsedTime.isFinite && snapshot.elapsedTime >= 0 &&
        snapshot.elapsedTime < 300 &&
        (snapshot.state == .running || snapshot.state == .paused)
    }

    /// Explicit discard is terminal without ever implying a saved workout.
    static func acceptsDiscardedWatchActivity(
        snapshot: WatchWorkoutLiveSnapshot, activity: WatchWorkoutActivityState
    ) -> Bool {
        guard !activity.isActive,
              snapshot.state != .completed, let discardedID = activity.discardedWorkoutID,
              (snapshot.kind != .strength || snapshot.strengthWorkoutID == discardedID),
              (snapshot.universalWorkoutID == discardedID ||
               (snapshot.universalWorkoutID == nil && snapshot.kind == .strength &&
                snapshot.strengthWorkoutID == discardedID)),
              let startedAt = snapshot.startedAt,
              activity.updatedAt.timeIntervalSince1970.isFinite else { return false }
        return activity.updatedAt >= startedAt
    }

    /// A watch-inactive state ends the visible timer, but it is NOT proof
    /// that HealthKit has finished saving the workout. Only the correlated
    /// terminal Watch result can move the mirrored session to completed.
    static func stateAfterInactiveWatchActivity(
        _ snapshot: WatchWorkoutLiveSnapshot
    ) -> WatchWorkoutMirrorState {
        snapshot.state == .failed ? .failed : .ending
    }

    /// A scoped durable command may not stop an unrelated recording.
    /// A legacy strength session can use its journal ID only if the
    /// original HealthKit recording has not established an identity.
    static func acceptsScopedCommand(
        requestedID: UUID, recordingID: UUID?, strengthID: UUID?
    ) -> Bool {
        if let recordingID {
            return recordingID == requestedID &&
                (strengthID == nil || strengthID == requestedID)
        }
        return strengthID == requestedID
    }

    /// Never send a mirrored END to a different live workout. The durable
    /// transport still retries when the matching mirror is unavailable.
    static func canRequestStrengthFinish(
        snapshot: WatchWorkoutLiveSnapshot,
        workoutID: UUID,
        workoutStartedAt: Date
    ) -> Bool {
        guard snapshot.kind == .strength,
              snapshot.state == .running || snapshot.state == .paused,
              let startedAt = snapshot.startedAt,
              startedAt.timeIntervalSince1970.isFinite,
              workoutStartedAt.timeIntervalSince1970.isFinite,
              abs(startedAt.timeIntervalSince(workoutStartedAt)) <= 15
        else { return false }
        return acceptsScopedCommand(
            requestedID: workoutID,
            recordingID: snapshot.universalWorkoutID,
            strengthID: snapshot.strengthWorkoutID
        )
    }

    /// Only a completed Watch-strength mirror for the same ATHLTH session
    /// may finish the iPhone's strength log. Legacy snapshots have no UUID
    /// and must match the actual Watch start closely; a missing start never
    /// grants permission to finish an unrelated recording.
    static func canFinishStrength(
        snapshot: WatchWorkoutLiveSnapshot,
        workoutID: UUID,
        workoutStartedAt: Date
    ) -> Bool {
        guard snapshot.kind == .strength,
              snapshot.state == .completed,
              let startedAt = snapshot.startedAt,
              startedAt.timeIntervalSince1970.isFinite,
              snapshot.capturedAt >= startedAt,
              abs(startedAt.timeIntervalSince(workoutStartedAt)) <= 15
        else { return false }
        if let stableID = snapshot.strengthWorkoutID {
            guard stableID == workoutID else { return false }
        }
        if let universalID = snapshot.universalWorkoutID {
            return universalID == workoutID
        }
        return true
    }

    /// An inactivity response without an explicit workout ID cannot close
    /// a newer Watch mirror snapshot. Watch sends both timestamps in the
    /// same clock domain; a status older than the last accepted snapshot
    /// is stale regardless of which HealthKit workout it describes.
    static func acceptsInactiveWatchActivity(
        snapshot: WatchWorkoutLiveSnapshot,
        activity: WatchWorkoutActivityState
    ) -> Bool {
        guard !activity.isActive,
              snapshot.state != .completed,
              snapshot.state != .failed,
              activity.updatedAt.timeIntervalSince1970.isFinite,
              snapshot.capturedAt.timeIntervalSince1970.isFinite,
              let start = snapshot.startedAt,
              start.timeIntervalSince1970.isFinite else {
            return false
        }
        return activity.updatedAt >= max(start, snapshot.capturedAt)
    }

    /// A late result from another short run must not terminate the new run.
    static func canApplyCompletion(
        snapshot: WatchWorkoutLiveSnapshot,
        kind: WatchWorkoutKind,
        startedAt: Date,
        endedAt: Date,
        strengthWorkoutID: UUID? = nil,
        universalWorkoutID: UUID? = nil
    ) -> Bool {
        guard snapshot.kind == kind,
              let currentStart = snapshot.startedAt,
              currentStart.timeIntervalSince1970.isFinite,
              startedAt.timeIntervalSince1970.isFinite,
              endedAt.timeIntervalSince1970.isFinite,
              endedAt >= startedAt,
              abs(currentStart.timeIntervalSince(startedAt)) < 2,
              currentStart <= endedAt else { return false }

        // A stable original Watch workout ID always outranks timestamps;
        // this also covers repeated same-sport starts and offline result
        // packets from the previous workout.
        if let liveID = snapshot.universalWorkoutID,
           universalWorkoutID != liveID {
            return false
        }
        // Multiple same-kind Watch workouts may have started near each
        // other. A captured stable strength ID always outranks timestamps.
        // If a modern mirror has an ID, an unidentifiable late result
        // must not close its HealthKit presentation or Audio Coach lease.
        if kind == .strength, let mirroredID = snapshot.strengthWorkoutID {
            return strengthWorkoutID == mirroredID
        }
        return true
    }

    /// Old HealthKit delegate callbacks can be delivered after a different
    /// session has attached. Never apply them to that newer session.
    static func acceptsDelegateCallback(
        activeSession: ObjectIdentifier?,
        incomingSession: ObjectIdentifier
    ) -> Bool {
        activeSession == incomingSession
    }
}

/// An explicit iPhone Finish of a Watch-owned strength log. A fresh running
/// or paused mirror must still be ended on Apple Watch. No mirror, or a
/// mirror that has stopped updating, cannot confirm the finish — leaving
/// the phone log open would count every later hour as training.
enum ATHLTHWatchOwnedStrengthPhoneFinishPolicy {
    /// Live mirrors arrive about once a second. Older than this, the sample
    /// is not evidence that Apple Watch is still recording.
    static let staleMirrorAfter: TimeInterval = 45

    static func mirrorIsLive(
        canRequestFinish: Bool,
        capturedAt: Date?,
        now: Date
    ) -> Bool {
        guard canRequestFinish,
              let capturedAt,
              capturedAt.timeIntervalSince1970.isFinite,
              now.timeIntervalSince1970.isFinite else { return false }
        return now.timeIntervalSince(capturedAt) <= staleMirrorAfter
    }

    /// Use a Watch sample only when it is this strength session. Another
    /// workout's elapsed time must never become this log's duration.
    static func confirmedDuration(
        snapshot: WatchWorkoutLiveSnapshot?,
        workoutID: UUID,
        workoutStartedAt: Date
    ) -> TimeInterval? {
        guard let snapshot,
              snapshot.kind == .strength || snapshot.kind == .functional,
              let startedAt = snapshot.startedAt,
              startedAt.timeIntervalSince1970.isFinite,
              workoutStartedAt.timeIntervalSince1970.isFinite,
              abs(startedAt.timeIntervalSince(workoutStartedAt)) <= 15
        else { return nil }
        let identified = snapshot.universalWorkoutID != nil || snapshot.strengthWorkoutID != nil
        if identified {
            guard ATHLTHWorkoutMirrorContinuity.acceptsScopedCommand(
                requestedID: workoutID,
                recordingID: snapshot.universalWorkoutID,
                strengthID: snapshot.strengthWorkoutID
            ) else { return nil }
        }
        let seconds = snapshot.confirmedActiveDuration
        guard seconds.isFinite, seconds > 0 else { return nil }
        return seconds
    }

    /// Active time stops at the last logged set or the last Watch sample.
    /// History prefers a positive duration, so an empty log is one second
    /// rather than the wall clock since it was left open. A later matching
    /// Watch result replaces this value.
    static func savedActiveDuration(
        startedAt: Date,
        now: Date,
        lastSetCompletedAt: Date?,
        confirmedWatchDuration: TimeInterval?
    ) -> TimeInterval {
        guard startedAt.timeIntervalSince1970.isFinite,
              now.timeIntervalSince1970.isFinite,
              now >= startedAt else { return 1 }
        let wall = now.timeIntervalSince(startedAt)
        var active: TimeInterval = 0
        if let lastSetCompletedAt,
           lastSetCompletedAt.timeIntervalSince1970.isFinite,
           lastSetCompletedAt >= startedAt {
            active = min(wall, lastSetCompletedAt.timeIntervalSince(startedAt))
        }
        if let confirmedWatchDuration,
           confirmedWatchDuration.isFinite,
           confirmedWatchDuration > 0 {
            active = max(active, min(wall, confirmedWatchDuration))
        }
        return max(active, 1)
    }

    /// Hours after the last evidence are not training. The phone still
    /// records Finish at the tap, and this gap is excluded from the clock.
    static func unconfirmedGap(
        startedAt: Date,
        now: Date,
        savedActiveDuration: TimeInterval
    ) -> TimeInterval {
        guard startedAt.timeIntervalSince1970.isFinite,
              now.timeIntervalSince1970.isFinite,
              now >= startedAt,
              savedActiveDuration.isFinite,
              savedActiveDuration >= 0 else { return 0 }
        return max(0, now.timeIntervalSince(startedAt) - savedActiveDuration)
    }
}

/// A phone audio configuration is a one-workout lease, never permission to
/// speak for the next Watch recording after a reconnect or rapid restart.
/// Only a newly prepared coach, after the previous mirror's latest sample,
/// may attach to a different original HealthKit workout.
enum ATHLTHMirroredAudioCoachSessionPolicy {
    static func mayAttachPreparedCoach(
        preparedAt: Date?,
        previousCapturedAt: Date?,
        isSameHealthKitSession: Bool,
        now: Date
    ) -> Bool {
        guard let preparedAt,
              preparedAt.timeIntervalSince1970.isFinite,
              now.timeIntervalSince1970.isFinite else { return false }
        let age = now.timeIntervalSince(preparedAt)
        guard age >= 0, age <= 90 else { return false }
        if !isSameHealthKitSession,
           let previousCapturedAt,
           previousCapturedAt.timeIntervalSince1970.isFinite,
           preparedAt <= previousCapturedAt {
            return false
        }
        return true
    }
}

/// Prepared Today cards have transport identity separate from the original
/// workout. A competing local/remote start must never falsely acknowledge
/// or consume a card simply because Watch happens to be recording.
enum ATHLTHWatchPreparedLaunchConfirmationPolicy {
    static func confirms(
        acknowledgedWorkoutID: UUID?,
        currentWorkoutID: UUID?,
        requestedKind: WatchWorkoutKind,
        activeKind: WatchWorkoutKind,
        isRecording: Bool
    ) -> Bool {
        guard isRecording,
              requestedKind == activeKind,
              let acknowledgedWorkoutID,
              let currentWorkoutID else { return false }
        return acknowledgedWorkoutID == currentWorkoutID
    }
}

 
/// A prepared Watch card is allowed to configure the shared workout manager
/// only when another card is not already awaiting HealthKit/phone permission.
/// This is a transient preflight lock, not a second recording owner.
enum ATHLTHWatchPreparedLaunchReservationPolicy {
    static func mayBegin(pendingID: UUID?) -> Bool {
        pendingID == nil
    }
}

 
/// Single transient Watch preflight admission shared by all HK start paths.
enum ATHLTHWatchStartPreflightAdmissionPolicy {
    /// Account setup is a durable prerequisite, not a reachability check.
    /// A previously linked Watch may record while its iPhone is unavailable.
    /// This applies only to new workouts, never to recovery or completion.
    static func hasLinkedAccount(_ owner: UUID?) -> Bool {
        owner != nil
    }

    static func sameLinkedAccount(_ expected: UUID?, current: UUID?) -> Bool {
        hasLinkedAccount(expected) && expected == current
    }

    static func prioritizesRecovery(idle: Bool, hasCheckpoint: Bool,
                                    recovering: Bool, canPrepare: Bool) -> Bool {
        idle && hasCheckpoint && (recovering || canPrepare)
    }

    static func allowsLegacyRemoteStart(observedPreparedTransfer: Bool) -> Bool {
        !observedPreparedTransfer
    }

    static func shouldProbeCheckpoint(idle: Bool, canPrepare: Bool, hasCheckpoint: Bool) -> Bool {
        idle && canPrepare && hasCheckpoint
    }

    static func canReserve(pendingID: UUID?) -> Bool {
        pendingID == nil
    }
}


/// Phone-to-Watch mutations may be delivered after a reconnect or after the
/// athlete has started another workout of the same sport. An unidentifiable
/// command must never pause, finish or overwrite the newer HealthKit session.
/// The actual HealthKit owner and workout UUID are not changed here.
enum ATHLTHWatchMirrorCommandAdmission {
    static func permits(
        _ command: WatchWorkoutMirrorCommand,
        currentStartedAt: Date?,
        currentWorkoutID: UUID?
    ) -> Bool {
        guard let requestedStart = command.workoutStartedAt,
              let currentStartedAt,
              requestedStart.timeIntervalSince1970.isFinite,
              currentStartedAt.timeIntervalSince1970.isFinite,
              abs(requestedStart.timeIntervalSince(currentStartedAt)) < 2
        else { return false }
        if let currentWorkoutID {
            return command.universalWorkoutID == currentWorkoutID
        }
        // Older restored sessions may have an unknown original UUID.
        // Permit only an equally unidentified command with an exact clock
        // match; never downgrade a known identity to the legacy fallback.
        return command.universalWorkoutID == nil
    }
}


/// A HealthKit save and route attachment may finish after a different
/// workout has recovered. Only the original builder may publish completion.
enum ATHLTHWatchFinishContinuationPolicy {
    static func mayContinue(
        originalBuilderID: ObjectIdentifier,
        activeBuilderID: ObjectIdentifier?,
        finishing: Bool
    ) -> Bool {
        finishing && ATHLTHWorkoutMirrorContinuity.acceptsDelegateCallback(
            activeSession: activeBuilderID,
            incomingSession: originalBuilderID
        )
    }
}
