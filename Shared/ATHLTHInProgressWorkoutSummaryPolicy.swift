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
