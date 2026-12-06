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

    /// Free walking is an executable step, but it has no planned duration.
    /// Only exclude ordinary open walking, never a timed group or recovery.
    static func isOpenWalking(_ block: WorkoutTemplateBlock) -> Bool {
        block.kind == .run && block.cardioActivity == .walking &&
            !block.isRestOrActiveRecovery &&
            block.groupID == nil && block.executionGroupID == nil &&
            block.durationSeconds == nil && block.distanceMeters == nil
    }

    static func hasOpenWalking(in blocks: [WorkoutTemplateBlock]) -> Bool {
        blocks.contains(where: isOpenWalking)
    }

    /// Known subtotal for the planner, not a prediction of the whole session.
    /// A free-walking-only recipe still returns nil rather than zero minutes.
    static func knownPreviewSeconds(
        for blocks: [WorkoutTemplateBlock],
        defaultActivity: WorkoutCardioActivity = .running
    ) -> TimeInterval? {
        previewSeconds(for: blocks.filter { !isOpenWalking($0) },
                       defaultActivity: defaultActivity)
    }

    static func knownPreviewMinutes(
        for blocks: [WorkoutTemplateBlock],
        defaultActivity: WorkoutCardioActivity = .running
    ) -> Int? {
        guard hasOpenWalking(in: blocks) else {
            return previewMinutes(for: blocks, defaultActivity: defaultActivity)
        }
        return knownPreviewSeconds(for: blocks, defaultActivity: defaultActivity)
            .map { max(1, Int(ceil($0 / 60))) }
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

    /// Planning range only: time-targeted intervals are fixed, while
    /// distance-targeted cardio is uncertain even at a chosen goal pace.
    /// For missing pace, a wider ±25% assumption (capped at ±10 min) is
    /// shown. Specified pace narrows it to ±8%, never inventing a deadline.
    static func previewDurationRange(
        for blocks: [WorkoutTemplateBlock],
        defaultActivity: WorkoutCardioActivity = .running
    ) -> ClosedRange<TimeInterval>? {
        guard let expected = previewSeconds(
            for: blocks, defaultActivity: defaultActivity
        ) else { return nil }
        let steps = blocks.expandedForExecution()
        guard !steps.isEmpty, steps.count <= 1_000 else { return nil }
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
        guard seconds.isFinite, seconds >= 0 else { return "–" }
        let value = Int(seconds.rounded())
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
        defaultActivity: WorkoutCardioActivity = .running
    ) -> TimeInterval? {
        guard !blocks.isEmpty else { return nil }
        let steps = blocks.expandedForExecution()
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
                if let time = block.durationSeconds, time.isFinite, time > 0 {
                    seconds += time
                } else if let reps = block.repetitions,
                          (1...10_000).contains(reps) {
                    // An approximate four seconds per repetition plus setup.
                    seconds += Double(reps) * 4 + 15
                } else {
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
                    // Open-ended distance/time is never given a fake estimate.
                    return nil
                }
            case .rest:
                // A pause without a time target is unbounded. Silently
                // treating it as zero understates the entire workout.
                guard let time = block.durationSeconds,
                      time.isFinite, time >= 0 else { return nil }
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
                    // Timed cycling and wellness must never silently become
                    // zero-duration workouts when the time target is missing.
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
