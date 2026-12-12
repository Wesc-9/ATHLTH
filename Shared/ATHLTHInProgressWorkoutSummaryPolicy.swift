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

    struct RunningRow: Equatable {
        let index: Int
        let kind: Kind
        let title: String
        var seconds: TimeInterval
        var meters: Double
    }

    /// Merge only free stages explicitly separated by a recorder-created
    /// exercise pause. Ordinary intervals and between-exercise rest remain
    /// independent. Retain every recorded pause as its own timeline row.
    static func groupedRunningRows(
        completed: [ATHLTHRecordedRunningStep],
        transitionIndices: Set<Int>, exercisePauseIndices: Set<Int>
    ) -> [RunningRow]? {
        let ordered = completed.sorted { $0.index < $1.index }
        guard transitionIndices.isDisjoint(with: exercisePauseIndices) else { return nil }
        var rows: [RunningRow] = []
        var freeRow: Int?
        var continuation = false
        for (index, step) in ordered.enumerated() {
            guard step.index == index, step.activeSeconds.isFinite, step.activeSeconds >= 0,
                  step.distanceMeters.isFinite, step.distanceMeters >= 0 else { return nil }
            // A marker cannot turn a recorded exercise into rest.
            if transitionIndices.contains(index) && step.phase != "rest" { return nil }
            let kind: Kind = transitionIndices.contains(index) ? .betweenExercises :
                (exercisePauseIndices.contains(index) || step.phase == "rest" ? .exercisePause : .exercise)
            if exercisePauseIndices.contains(index) {
                guard step.phase == "rest", freeRow != nil, !continuation else { return nil }
                continuation = true
            } else if kind == .exercise, continuation {
                guard step.phase == "free", let row = freeRow else { return nil }
                let seconds = rows[row].seconds + step.activeSeconds
                let meters = rows[row].meters + step.distanceMeters
                guard seconds.isFinite, meters.isFinite else { return nil }
                rows[row].seconds = seconds
                rows[row].meters = meters
                continuation = false
                continue
            } else {
                continuation = false
                freeRow = kind == .exercise && step.phase == "free" ? rows.count : nil
            }
            rows.append(RunningRow(index: index, kind: kind, title: step.title,
                seconds: step.activeSeconds, meters: kind == .exercise ? step.distanceMeters : 0))
        }
        return rows
    }

    /// Current exercise projection includes verified resumed portions but
    /// excludes distance/time recorded during the open pause itself.
    static func currentFreeExercise(
        completed: [ATHLTHRecordedRunningStep], transitionIndices: Set<Int>,
        exercisePauseIndices: Set<Int>, currentIndex: Int, currentIsPaused: Bool,
        currentSeconds: TimeInterval?, currentMeters: Double?
    ) -> RunningRow? {
        guard completed.count == currentIndex,
              currentIndex >= 0, currentIndex <= 150 else { return nil }
        var steps = completed
        if !currentIsPaused {
            guard let seconds = currentSeconds, let meters = currentMeters else { return nil }
            steps.append(ATHLTHRecordedRunningStep(index: currentIndex,
                title: "", phase: "free", activeSeconds: seconds, distanceMeters: meters))
        }
        guard let rows = groupedRunningRows(completed: steps,
            transitionIndices: transitionIndices, exercisePauseIndices: exercisePauseIndices)
        else { return nil }
        return rows.last(where: { $0.kind == .exercise })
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
            if transitionIndices.contains(index) {
                guard step.phase == "rest" else { return nil }
                rest += step.activeSeconds
            }
            else if step.phase == "rest" { otherRest += step.activeSeconds }
            else { active += step.activeSeconds }
        }
        let total = active + rest + otherRest
        guard total.isFinite, abs(total - confirmedElapsed) <= 0.5 else { return nil }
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
        guard cursor == asOf, (active + exercisePause + transition).isFinite else { return nil }
        return Totals(activeSeconds: active,
                      exercisePauseSeconds: exercisePause,
                      transitionSeconds: transition)
    }
}
