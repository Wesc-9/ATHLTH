import Foundation

/// Planning-only estimate, never recorded as measured workout time.
/// Includes expanded interval rounds and between-set rests. A partial or
/// unbounded prescription must not appear as a complete workout duration.
enum ATHLTHWorkoutDurationEstimator {
    /// Exact-target estimate remains strict for recorded/executed workouts.
    static func minutes(for blocks: [WorkoutTemplateBlock]) -> Int? {
        calculateMinutes(for: blocks, fallbackPace: false)
    }

    /// Preview-only estimate when a distance-based run or walk lacks a
    /// personal pace target. These are assumptions, not measured performance:
    /// 6:00 min/km for running and 12:00 min/km for walking.
    static func previewMinutes(
        for blocks: [WorkoutTemplateBlock],
        defaultActivity: WorkoutCardioActivity = .running
    ) -> Int? {
        calculateMinutes(
            for: blocks, fallbackPace: true,
            defaultActivity: defaultActivity
        )
    }

    private static func calculateMinutes(
        for blocks: [WorkoutTemplateBlock],
        fallbackPace: Bool,
        defaultActivity: WorkoutCardioActivity = .running
    ) -> Int? {
        guard let seconds = calculateSeconds(
            for: blocks, fallbackPace: fallbackPace, defaultActivity: defaultActivity
        ) else { return nil }
        return max(Int(ceil(seconds / 300)) * 5, 5)
    }

    /// Precise seconds for the editor. Scheduling may still round to five
    /// minutes, but a 28:30 workout must never be presented as 30:00.
    static func previewSeconds(
        for blocks: [WorkoutTemplateBlock],
        defaultActivity: WorkoutCardioActivity = .running
    ) -> TimeInterval? {
        calculateSeconds(for: blocks, fallbackPace: true,
                         defaultActivity: defaultActivity)
    }

    struct OverviewDuration: Equatable {
        let seconds: TimeInterval
        let isPartial: Bool
    }

    /// Unlike strict scheduling, the overview may show the estimated
    /// subtotal of bounded steps when an open-ended activity is also present.
    static func overviewDuration(
        for blocks: [WorkoutTemplateBlock],
        defaultActivity: WorkoutCardioActivity = .running
    ) -> OverviewDuration? {
        guard !blocks.isEmpty, !blocks.exceedsExecutionLimit else { return nil }
        let steps = blocks.expandedForExecution()
        if let total = previewSeconds(forExpandedSteps: steps, defaultActivity: defaultActivity) {
            return OverviewDuration(seconds: total, isPartial: false)
        }
        guard let subtotal = calculateExpandedSeconds(for: steps, fallbackPace: true,
                                               defaultActivity: defaultActivity, allowPartial: true) else { return nil }
        return OverviewDuration(seconds: subtotal, isPartial: true)
    }

    /// Planning range only: time-targeted intervals are fixed, while
    /// distance-targeted cardio is uncertain even at a chosen goal pace.
    /// For missing pace, a wider ±25% assumption (capped at ±10 min) is
    /// shown. Specified pace narrows it to ±8%, never inventing a deadline.
    static func previewDurationRange(
        for blocks: [WorkoutTemplateBlock],
        defaultActivity: WorkoutCardioActivity = .running
    ) -> ClosedRange<TimeInterval>? {
        guard !blocks.isEmpty, !blocks.exceedsExecutionLimit else { return nil }
        let steps = blocks.expandedForExecution()
        guard let expected = previewSeconds(
            forExpandedSteps: steps, defaultActivity: defaultActivity
        ) else { return nil }
        var variation = 0.0
        for step in steps where step.kind == .run && step.durationSeconds == nil {
            guard let meters = step.distanceMeters,
                  meters.isFinite, meters > 0 else { return nil }
            let pace: Double
            let uncertainty: Double
            if let target = step.targetPaceSecondsPerKilometer {
                guard target.isFinite, target > 0 else { return nil }
                pace = target
                uncertainty = 0.08
            } else {
                pace = ATHLTHPlannedWorkoutMetrics.fallbackPaceSecondsPerKilometer(
                    for: step, defaultActivity: defaultActivity
                )
                uncertainty = 0.25
            }
            variation += meters / 1_000 * pace * uncertainty
        }
        guard variation > 0 else { return nil }
        // Don't widen fixed-time warm-up, recovery or intervals just
        // because a separate, distance-based part is uncertain.
        let margin = min(variation, 10 * 60)
        return max(0, expected - margin)...(expected + margin)
    }

    /// Compact precise duration used in the workout builder and review.
    /// Display never rounds an interval up to a fictitious five-minute target.
    static func conciseDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0,
              let value = Int(exactly: seconds.rounded()) else { return "–" }
        let hours = value / 3_600
        let minutes = (value / 60) % 60
        let remainder = value % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainder)
        }
        if value < 60 {
            return "\(value) " + ATHLTHLocalization.choose(
                english: "sec", norwegian: "sek"
            )
        }
        if remainder > 0 { return String(format: "%d:%02d", minutes, remainder) }
        return "\(minutes) min"
    }

    private static func calculateSeconds(
        for blocks: [WorkoutTemplateBlock],
        fallbackPace: Bool,
        defaultActivity: WorkoutCardioActivity = .running,
        allowPartial: Bool = false
    ) -> TimeInterval? {
        guard !blocks.isEmpty, !blocks.exceedsExecutionLimit else { return nil }
        return calculateExpandedSeconds(
            for: blocks.expandedForExecution(), fallbackPace: fallbackPace,
            defaultActivity: defaultActivity, allowPartial: allowPartial
        )
    }

    /// For callers that already validated and expanded the canonical recipe.
    /// Avoid allocating the same sets, intervals and snapshots a second time.
    static func previewSeconds(
        forExpandedSteps steps: [WorkoutTemplateBlock],
        defaultActivity: WorkoutCardioActivity = .running
    ) -> TimeInterval? {
        calculateExpandedSeconds(for: steps, fallbackPace: true, defaultActivity: defaultActivity)
    }

    private static func calculateExpandedSeconds(
        for steps: [WorkoutTemplateBlock],
        fallbackPace: Bool,
        defaultActivity: WorkoutCardioActivity,
        allowPartial: Bool = false
    ) -> TimeInterval? {
        guard !steps.isEmpty, steps.count <= 1_000 else { return nil }
        var seconds = 0.0
        var hasActivity = false
        var countedTimedGroups = Set<UUID>()

        for block in steps {
            // EMOM has a fixed clock for each station; AMRAP has one fixed
            // workout cap. Repetition targets are *not* additional time.
            if let kind = block.executionGroupKind,
               kind.usesGroupClock,
               let id = block.executionGroupID {
                if countedTimedGroups.insert(id).inserted {
                    let allotted: TimeInterval
                    if kind == .emom {
                        allotted = (block.executionGroupClockSeconds ?? 60) *
                            Double(block.executionStationCount ?? 1) *
                            Double(block.executionTotalRounds ?? 1)
                    } else {
                        allotted = block.executionGroupClockSeconds ?? 720
                    }
                    guard allotted.isFinite && allotted > 0 else { return nil }
                    seconds += allotted
                    hasActivity = true
                }
                continue
            }
            switch block.kind {
            case .exercise:
                hasActivity = true
                // One side at a time means the work is done twice.
                let sides: Double = block.isPerSide ? 2 : 1
                if let time = block.durationSeconds, time.isFinite, time > 0 {
                    seconds += time * sides
                } else if let reps = block.repetitions,
                          (1...10_000).contains(reps) {
                    // An approximate four seconds per repetition plus setup.
                    seconds += Double(reps) * 4 * sides + 15
                } else {
                    if allowPartial && block.durationSeconds == nil && block.repetitions == nil { continue }
                    return nil
                }
            case .run:
                hasActivity = true
                if let time = block.durationSeconds, time.isFinite, time > 0 {
                    seconds += time
                } else if let meters = block.distanceMeters,
                          meters.isFinite, meters > 0 {
                    let pace = block.targetPaceSecondsPerKilometer ??
                        (fallbackPace
                            ? ATHLTHPlannedWorkoutMetrics.fallbackPaceSecondsPerKilometer(
                                for: block, defaultActivity: defaultActivity
                            )
                            : nil)
                    guard let pace, pace.isFinite, pace > 0 else {
                        return nil
                    }
                    seconds += meters / 1_000 * pace
                } else {
                    // Do not invent a duration for an open step. An overview
                    // may still show the subtotal of the remaining steps.
                    if allowPartial && block.durationSeconds == nil && block.distanceMeters == nil { continue }
                    return nil
                }
            case .rest:
                // A pause without a time target is unbounded. Silently
                // treating it as zero understates the entire workout.
                guard let time = block.durationSeconds else {
                    if allowPartial { continue }
                    return nil
                }
                guard time.isFinite, time >= 0 else { return nil }
                seconds += time
            case .note:
                // A note with an explicit duration is a REAL timed phase:
                // curated/premium strength warm-ups are represented this way.
                // Omitting it understated 51 bundled strength workouts.
                // Untimed guidance (including between-session instructions)
                // is non-executable and intentionally adds no duration.
                if let time = block.durationSeconds {
                    guard time.isFinite, time > 0 else { return nil }
                    seconds += time
                    // Timed notes such as a strength warm-up contribute to
                    // real workouts, but an instruction-only "workout" is not
                    // an activity by itself.
                    if block.wellnessKind != nil ||
                       ATHLTHWorkoutActivityTagPolicy.activity(for: block) != nil {
                        hasActivity = true
                    }
                } else if block.wellnessKind != nil ||
                            ATHLTHWorkoutActivityTagPolicy.activity(for: block) != nil {
                    // Unknown timed activity is excluded only from a marked
                    // overview subtotal, never treated as zero in scheduling.
                    if allowPartial { continue }
                    return nil
                }
            }
            guard seconds.isFinite, seconds >= 0 else { return nil }
        }

        // The existing plan model permits at most 240 minutes. Do not
        // misrepresent an over-limit timeline as exactly four hours.
        guard hasActivity, seconds > 0, seconds <= 240 * 60 else { return nil }
        return seconds
    }
}
