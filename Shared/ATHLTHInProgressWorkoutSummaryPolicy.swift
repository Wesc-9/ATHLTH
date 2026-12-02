import Foundation

/// A read-only projection of timestamped segments supplied by the original
/// recording owner. It is not another recorder or an independently running clock.
/// Missing, overlapping or out-of-order evidence must not become invented rest.
enum ATHLTHInProgressWorkoutSummaryPolicy {
    enum Kind: Equatable {
        case exercise
        case exercisePause
        case betweenExercises
    }

    struct Segment: Equatable {
        let kind: Kind
        let startedAt: Date
        let endedAt: Date?
    }

    struct Totals: Equatable {
        let activeSeconds: TimeInterval
        let exercisePauseSeconds: TimeInterval
        let transitionSeconds: TimeInterval

        var pauseSeconds: TimeInterval { exercisePauseSeconds + transitionSeconds }
        var totalSeconds: TimeInterval { activeSeconds + pauseSeconds }
    }

    /// The original Watch journal supplies all elapsed offsets.
    static func confirmedRunningTotals(
        completed: [ATHLTHRecordedRunningStep], transitionIndices: Set<Int>,
        currentTransitionIndex: Int, currentTransitionSeconds: TimeInterval,
        confirmedElapsed: TimeInterval
    ) -> Totals? {
        guard currentTransitionIndex > 0, currentTransitionIndex <= 150,
              transitionIndices.contains(currentTransitionIndex),
              completed.count == currentTransitionIndex,
              currentTransitionSeconds.isFinite, currentTransitionSeconds >= 0,
              confirmedElapsed.isFinite, confirmedElapsed >= 0 else { return nil }
        var active: TimeInterval = 0, rest: TimeInterval = currentTransitionSeconds
        var otherRest: TimeInterval = 0
        for (index, step) in completed.sorted(by: { $0.index < $1.index }).enumerated() {
            guard step.index == index, step.activeSeconds.isFinite, step.activeSeconds >= 0,
                  step.distanceMeters.isFinite, step.distanceMeters >= 0 else { return nil }
            if transitionIndices.contains(index) { rest += step.activeSeconds }
            else if step.phase == "rest" { otherRest += step.activeSeconds }
            else { active += step.activeSeconds }
        }
        guard abs(active + rest + otherRest - confirmedElapsed) <= 0.5 else { return nil }
        return Totals(activeSeconds: active, exercisePauseSeconds: otherRest, transitionSeconds: rest)
    }

    /// Only the final segment may still be open. Use the owner-provided end
    /// timestamp after completion, not the time at which the UI is rendered.
    static func totals(
        startedAt: Date,
        segments: [Segment],
        asOf: Date
    ) -> Totals? {
        guard startedAt.timeIntervalSinceReferenceDate.isFinite,
              asOf.timeIntervalSinceReferenceDate.isFinite,
              asOf >= startedAt,
              !segments.isEmpty else { return nil }
        var cursor = startedAt
        var active: TimeInterval = 0
        var exercisePause: TimeInterval = 0
        var transition: TimeInterval = 0
        for (index, segment) in segments.enumerated() {
            guard segment.startedAt == cursor,
                  segment.endedAt != nil || index == segments.count - 1
            else { return nil }
            let end = segment.endedAt ?? asOf
            guard end >= cursor, end <= asOf else { return nil }
            let duration = end.timeIntervalSince(cursor)
            guard duration.isFinite else { return nil }
            switch segment.kind {
            case .exercise: active += duration
            case .exercisePause: exercisePause += duration
            case .betweenExercises: transition += duration
            }
            cursor = end
        }
        guard cursor == asOf else { return nil }
        return Totals(activeSeconds: active,
                      exercisePauseSeconds: exercisePause,
                      transitionSeconds: transition)
    }
}
