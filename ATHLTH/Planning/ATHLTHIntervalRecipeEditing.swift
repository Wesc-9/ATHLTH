import Foundation

/// An explicit interval sequence is a set of independently editable work and
/// recovery steps, not a compact repeat instruction. A single round of grouped
/// metadata gives the editor a stable accordion without repeating or deleting
/// a final recovery during Watch execution.
enum ATHLTHIntervalRecipeEditing {
    // One interval limit for imported, compact and individually edited recipes.
    static let maximumRounds = 60
    static let maximumEditableBlocks = 200

    static func maximumRounds(availableBlocks: Int, finalRecovery: Bool) -> Int {
        guard availableBlocks > 0 else { return 0 }
        return min(maximumRounds, (availableBlocks + (finalRecovery ? 0 : 1)) / 2)
    }

    @MainActor
    static func newSeed(in phase: WorkoutPhaseKind, walking: Bool,
                        activeRecovery: Bool, entries: [ExerciseLibraryEntry]) -> [WorkoutTemplateBlock] {
        let id = UUID()
        var effort = WorkoutTemplateBlock(
            sequence: 0, kind: .run,
            title: ATHLTHLocalization.choose(english: walking ? "Walk interval" : "Run interval",
                norwegian: walking ? "Gåintervall" : "Løpeintervall"),
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: 240, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: phase)
        effort.groupID = id
        effort.groupKind = .intervals
        effort.groupRounds = 4
        effort.cardioActivity = walking ? .walking : .running
        var rest = WorkoutTemplateBlock(
            sequence: 1, kind: .rest,
            title: ATHLTHLocalization.choose(english: "Recovery", norwegian: "Pause"),
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: 60, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: phase)
        rest.groupID = id
        rest.groupKind = .intervals
        rest.groupRounds = 4
        if activeRecovery {
            rest = ATHLTHActiveRecovery.convert(rest, active: true)
            rest = ATHLTHIntervalCardioExercise(walking: true, treadmill: false).applying(to: rest, entries: entries)
        }
        return ATHLTHIntervalCardioExercise.bindingMissingReferences([effort, rest], entries: entries)
    }

    struct Summary: Equatable {
        let groupID: UUID
        let displayName: String
        let rounds: Int
        let hasFinalRecovery: Bool
        let recoveryCount: Int
        let exactSeconds: TimeInterval?
    }

    static func summary(for groupID: UUID, in blocks: [WorkoutTemplateBlock]) -> Summary? {
        guard let range = contiguousRange(for: groupID, in: blocks) else {
            return nil
        }
        let items = Array(blocks[range])
        guard items.first?.groupKind == .intervals,
              items.first?.groupRounds == 1 else { return nil }
        let efforts = items.filter { $0.kind == .run && !$0.isActiveRecovery }
        guard efforts.count >= 1, efforts.count <= maximumRounds else { return nil }
        // Respect individually edited targets without ever synthesizing rounds.
        let recovering = items.filter(\.isRestOrActiveRecovery)
        guard recovering.count == efforts.count ||
              recovering.count == efforts.count - 1 else { return nil }
        for (index, item) in items.enumerated() {
            if index.isMultiple(of: 2) {
                guard item.kind == .run && !item.isActiveRecovery else { return nil }
            } else {
                guard item.isRestOrActiveRecovery else { return nil }
            }
        }
        let total: TimeInterval? = items.allSatisfy({
            guard let seconds = $0.durationSeconds else { return false }
            return seconds.isFinite && seconds >= 0
        }) ? items.reduce(0) { $0 + ($1.durationSeconds ?? 0) } : nil
        return Summary(
            groupID: groupID,
            displayName: suggestedName(for: items),
            rounds: efforts.count,
            hasFinalRecovery: items.last?.isRestOrActiveRecovery == true,
            recoveryCount: recovering.count,
            exactSeconds: total.flatMap { $0.isFinite ? $0 : nil }
        )
    }

    /// Changing the repeat count keeps every existing customized interval.
    /// Only newly added efforts/recoveries copy the first pair as a template.
    static func changing(
        _ source: [WorkoutTemplateBlock],
        groupID: UUID,
        rounds: Int,
        finalRecovery: Bool
    ) -> [WorkoutTemplateBlock]? {
        guard let range = contiguousRange(for: groupID, in: source),
              summary(for: groupID, in: source) != nil,
              (1...maximumRounds).contains(rounds) else { return nil }
        let existing = Array(source[range])
        let efforts = existing.filter { $0.kind == .run && !$0.isActiveRecovery }
        let rests = existing.filter(\.isRestOrActiveRecovery)
        guard let firstEffort = efforts.first else { return nil }
        let firstRest = rests.first ?? defaultRecovery(
            groupID: groupID, phase: firstEffort.resolvedPhase
        )
        var replaced: [WorkoutTemplateBlock] = []
        for index in 0..<rounds {
            var effort = index < efforts.count ? efforts[index] : firstEffort
            if index >= efforts.count {
                effort.editorDragID = UUID()
                // A copied effort is not a second copy of the same measurement.
                effort.measurementStepID = nil
                effort.assessmentMethod = nil
                effort.assessmentScope = nil
            }
            if let automatic = automaticEffortBase(effort.title) {
                effort.title = "\(automatic) · \(index + 1)/\(rounds)"
            } else if index >= efforts.count {
                effort.title = numberedTitle(firstEffort.title, round: index + 1)
            }
            replaced.append(effort)
            if index < rounds - 1 || finalRecovery {
                var rest = index < rests.count ? rests[index] : firstRest
                if index >= rests.count {
                    rest.editorDragID = UUID()
                }
                if let automatic = automaticRecoveryBase(rest.title) {
                    rest.title = "\(automatic) · \(index + 1)/\(rounds)"
                } else if index >= rests.count {
                    rest.title = numberedTitle(firstRest.title, round: index + 1)
                }
                replaced.append(rest)
            }
        }
        guard source.count - existing.count + replaced.count <= maximumEditableBlocks else {
            return nil
        }
        var updated = source
        updated.replaceSubrange(range, with: replaced)
        return renumbered(updated)
    }

    /// One explicit apply operation for the whole interval. Changing only the
    /// count or final recovery preserves every existing individual override.
    /// Supplying shared work or recovery targets intentionally updates that
    /// type of step, including previously customized steps, but never replaces
    /// sequence identities, custom titles or unrelated phases.
    static func adjusting(
        _ source: [WorkoutTemplateBlock],
        groupID: UUID,
        rounds: Int,
        finalRecovery: Bool,
        sharedWork: WorkoutTemplateBlock?,
        sharedRecovery: WorkoutTemplateBlock?
    ) -> [WorkoutTemplateBlock]? {
        guard sharedWork == nil ||
                (sharedWork?.kind == .run && sharedWork?.isActiveRecovery == false),
              sharedRecovery == nil || sharedRecovery?.isRestOrActiveRecovery == true,
              var updated = changing(
                source, groupID: groupID, rounds: rounds,
                finalRecovery: finalRecovery
              ) else { return nil }

        var recoveryOrdinal = 0
        for index in updated.indices where updated[index].groupID == groupID {
            if updated[index].kind == .run && !updated[index].isActiveRecovery {
                guard let sharedWork else { continue }
                updated[index].durationSeconds = sharedWork.durationSeconds
                updated[index].distanceMeters = sharedWork.distanceMeters
                updated[index].targetPaceSecondsPerKilometer =
                    sharedWork.targetPaceSecondsPerKilometer
                updated[index].targetPaceMaxSecondsPerKilometer = sharedWork.targetPaceMaxSecondsPerKilometer
                updated[index].manuallyAdvance = sharedWork.manuallyAdvance
                updated[index].targetHeartRateZone = sharedWork.targetHeartRateZone
                updated[index].targetHeartRatePercentMin = sharedWork.targetHeartRatePercentMin
                updated[index].targetHeartRatePercentMax = sharedWork.targetHeartRatePercentMax
                updated[index].sourceIntensityZoneLabel = sharedWork.sourceIntensityZoneLabel
                updated[index].targetEffortRPE = sharedWork.targetEffortRPE
                updated[index].treadmillInclinePercent = sharedWork.treadmillInclinePercent
                updated[index].isIndoor = sharedWork.isIndoor
                if sharedWork.isIndoor == true ||
                    ATHLTHRunningLibraryExerciseAdapter.isTreadmill(sharedWork) {
                    updated[index].routeID = nil
                }
                updated[index].cardioActivity = sharedWork.cardioActivity
                if ATHLTHIntervalCardioExercise(block: updated[index]) != ATHLTHIntervalCardioExercise(block: sharedWork) ||
                    ATHLTHRunningLibraryExerciseAdapter.isTreadmill(updated[index]) != ATHLTHRunningLibraryExerciseAdapter.isTreadmill(sharedWork) {
                    updated[index].title = sharedWork.title
                }
                updated[index].exerciseSlug = sharedWork.exerciseSlug
                updated[index].exerciseID = sharedWork.exerciseID
                updated[index].exerciseSnapshot = sharedWork.exerciseSnapshot
                updated[index].notes = sharedWork.notes
            } else if updated[index].isRestOrActiveRecovery {
                recoveryOrdinal += 1
                guard let sharedRecovery else { continue }
                let active = sharedRecovery.isActiveRecovery
                if automaticRecoveryBase(updated[index].title) != nil {
                    let label = active
                        ? ATHLTHLocalization.choose(
                            english: "Active recovery", norwegian: "Aktiv pause"
                          )
                        : ATHLTHLocalization.choose(
                            english: "Recovery", norwegian: "Pause"
                          )
                    updated[index].title = "\(label) · \(recoveryOrdinal)/\(rounds)"
                }
                updated[index].kind = active ? .run : .rest
                updated[index].activityTag = active ? "active_recovery" : nil
                updated[index].cardioActivity =
                    active ? (sharedRecovery.cardioActivity ?? .walking) : nil
                updated[index].exerciseSlug = active ? sharedRecovery.exerciseSlug : nil
                updated[index].exerciseID = active ? sharedRecovery.exerciseID : nil
                updated[index].exerciseSnapshot = active ? sharedRecovery.exerciseSnapshot : nil
                updated[index].durationSeconds = sharedRecovery.durationSeconds
                updated[index].distanceMeters =
                    active ? sharedRecovery.distanceMeters : nil
                updated[index].targetPaceSecondsPerKilometer =
                    active ? sharedRecovery.targetPaceSecondsPerKilometer : nil
                updated[index].targetPaceMaxSecondsPerKilometer = active ? sharedRecovery.targetPaceMaxSecondsPerKilometer : nil
                updated[index].manuallyAdvance = active ? sharedRecovery.manuallyAdvance : nil
                updated[index].targetHeartRateZone =
                    active ? sharedRecovery.targetHeartRateZone : nil
                updated[index].targetHeartRatePercentMin =
                    active ? sharedRecovery.targetHeartRatePercentMin : nil
                updated[index].targetHeartRatePercentMax =
                    active ? sharedRecovery.targetHeartRatePercentMax : nil
                updated[index].sourceIntensityZoneLabel =
                    active ? sharedRecovery.sourceIntensityZoneLabel : nil
                updated[index].targetEffortRPE =
                    active ? sharedRecovery.targetEffortRPE : nil
                updated[index].treadmillInclinePercent =
                    active ? sharedRecovery.treadmillInclinePercent : nil
                updated[index].isIndoor = active ? sharedRecovery.isIndoor : nil
                if !active || sharedRecovery.isIndoor == true ||
                    ATHLTHRunningLibraryExerciseAdapter.isTreadmill(sharedRecovery) {
                    updated[index].routeID = nil
                }
                updated[index].notes = sharedRecovery.notes
            }
        }
        return updated
    }

    /// Commit a validated local edit transaction without touching other groups.
    static func replacingGroup(
        _ source: [WorkoutTemplateBlock], groupID: UUID,
        with replacement: [WorkoutTemplateBlock]
    ) -> [WorkoutTemplateBlock]? {
        guard let range = contiguousRange(for: groupID, in: source),
              !replacement.isEmpty,
              replacement.allSatisfy({ $0.groupID == groupID }),
              summary(for: groupID, in: replacement) != nil,
              Set(replacement.map(\.editorDragID)).count == replacement.count,
              source.count - range.count + replacement.count <= maximumEditableBlocks else { return nil }
        var updated = source
        updated.replaceSubrange(range, with: replacement)
        return renumbered(updated)
    }

    /// Explicit user choice, not a hidden intensity recommendation.
    /// A shared target never overwrites independently edited recovery jogs.
    static func copyingFirstEffortTargets(
        in source: [WorkoutTemplateBlock], groupID: UUID
    ) -> [WorkoutTemplateBlock]? {
        guard let range = contiguousRange(for: groupID, in: source),
              summary(for: groupID, in: source) != nil,
              let first = source[range].first(where: {
                  $0.kind == .run && !$0.isActiveRecovery
              }) else { return nil }
        var result = source
        // Active recovery is still part of the same indoor/treadmill
        // environment, but deliberately keeps its own easy pace.
        for index in range where result[index].isActiveRecovery {
            result[index].isIndoor = first.isIndoor
            if first.treadmillInclinePercent == nil {
                result[index].treadmillInclinePercent = nil
            } else if !ATHLTHRunningLibraryExerciseAdapter.supportsIncline(result[index]) {
                result[index].treadmillInclinePercent = 0
            }
        }
        for index in range where result[index].kind == .run &&
                              !result[index].isActiveRecovery {
            result[index].targetPaceSecondsPerKilometer =
                first.targetPaceSecondsPerKilometer
            result[index].targetHeartRateZone = first.targetHeartRateZone
            result[index].treadmillInclinePercent = first.treadmillInclinePercent
            result[index].isIndoor = first.isIndoor
            result[index].sourceIntensityZoneLabel = first.sourceIntensityZoneLabel
            result[index].targetHeartRatePercentMin = first.targetHeartRatePercentMin
            result[index].targetHeartRatePercentMax = first.targetHeartRatePercentMax
        }
        for index in range where result[index].kind == .run {
            let before = ATHLTHIntervalCardioExercise(block: source[index])
            // Legacy titles may themselves contain "treadmill". The copied
            // environment is authoritative for this explicit copy command.
            let treadmill = first.treadmillInclinePercent != nil ||
                ATHLTHRunningLibraryExerciseAdapter.isTreadmill(first)
            let walking = before.walking
            let after = ATHLTHIntervalCardioExercise(walking: walking, treadmill: treadmill,
                inclined: source[index].isActiveRecovery ? (treadmill && before.inclined) : ATHLTHIntervalCardioExercise(block: first).inclined)
            guard before != after, source[index].routeID == nil,
                  source[index].exerciseSnapshot == nil ||
                    source[index].exerciseSlug == before.slug else { continue }
            result[index].exerciseID = nil
            result[index].exerciseSnapshot = nil
            result[index].exerciseSlug = after.slug
            if before != after && !source[index].isActiveRecovery {
                result[index].title = result[index].isActiveRecovery
                    ? ATHLTHLocalization.choose(english: "Active recovery", norwegian: "Aktiv pause")
                    : after.title
            }
        }
        return result
    }

    /// Remove the entire explicit interval sequence in one atomic operation,
    /// without deleting surrounding warm-up, main-set or cooldown steps.
    /// Invalid/non-contiguous or missing groups must never delete anything.
    static func removing(
        _ source: [WorkoutTemplateBlock], groupID: UUID
    ) -> [WorkoutTemplateBlock]? {
        guard let range = contiguousRange(for: groupID, in: source),
              summary(for: groupID, in: source) != nil else { return nil }
        var remaining = source
        remaining.removeSubrange(range)
        return renumbered(remaining)
    }

    static func ungrouping(
        _ source: [WorkoutTemplateBlock], groupID: UUID
    ) -> [WorkoutTemplateBlock] {
        var result = source
        for index in result.indices where result[index].groupID == groupID {
            result[index].groupID = nil
            result[index].groupKind = nil
            result[index].groupRounds = nil
        }
        return result
    }

    /// Older compact recipes need expansion; the new explicit single-round
    /// groups must retain their group IDs so they stay collapsible on reuse.
    static func forEditing(_ blocks: [WorkoutTemplateBlock]) -> [WorkoutTemplateBlock] {
        var result: [WorkoutTemplateBlock] = []
        var index = 0
        while index < blocks.count {
            let current = blocks[index]
            if let id = current.groupID, current.groupKind == .intervals {
                let begin = index
                while index < blocks.count && blocks[index].groupID == id {
                    index += 1
                }
                let members = Array(blocks[begin..<index])
                if current.groupRounds ?? 1 > 1 {
                    // Legacy repeat groups get one editable row per actual
                    // effort/recovery and a single-round UI grouping. Their
                    // historic missing final recovery stays missing.
                    var expanded = members.expandedForExecution()
                    for item in expanded.indices {
                        expanded[item].groupID = id
                        expanded[item].groupKind = .intervals
                        expanded[item].groupRounds = 1
                    }
                    result.append(contentsOf: expanded)
                } else {
                    result.append(contentsOf: members)
                }
            } else {
                result.append(current)
                index += 1
            }
        }
        return renumbered(result)
    }

    private static func suggestedName(
        for steps: [WorkoutTemplateBlock]
    ) -> String {
        guard let first = steps.first(where: {
            $0.kind == .run && !$0.isActiveRecovery
        }) else {
            return ATHLTHLocalization.choose(
                english: "Interval sequence", norwegian: "Intervallrekke"
            )
        }
        let easy = steps.first(where: \.isRestOrActiveRecovery)
        // Naming is presentation only. Never trap on imported non-finite
        // or unrepresentable durations, even when the summary has no total.
        func wholeSeconds(_ value: TimeInterval?) -> Int? {
            guard let value, value.isFinite, value >= 0 else { return nil }
            return Int(exactly: value.rounded())
        }
        let seconds = wholeSeconds(first.durationSeconds)
        let recoverySeconds = wholeSeconds(easy?.durationSeconds)
        if seconds == 30 && recoverySeconds == 30 { return "30/30" }
        if seconds == 45 && recoverySeconds == 15 { return "45/15" }
        if seconds == 240 && recoverySeconds == 180 { return "4 × 4" }
        if let automatic = automaticEffortBase(first.title) {
            return automatic
        }
        let cleaned = first.title.replacingOccurrences(
            of: #"\s+\d+$"#, with: "", options: .regularExpression
        )
        if ["drag", "effort", "run interval", "løpeintervall"].contains(
            cleaned.lowercased()
        ) {
            return ATHLTHLocalization.choose(
                english: "Interval sequence", norwegian: "Intervallrekke"
            )
        }
        return cleaned
    }

    private static func contiguousRange(
        for id: UUID, in blocks: [WorkoutTemplateBlock]
    ) -> ClosedRange<Int>? {
        let indices = blocks.indices.filter { blocks[$0].groupID == id }
        guard let first = indices.first, let last = indices.last,
              indices.count == last - first + 1 else { return nil }
        return first...last
    }

    private static func defaultRecovery(
        groupID: UUID, phase: WorkoutPhaseKind
    ) -> WorkoutTemplateBlock {
        var rest = WorkoutTemplateBlock(
            sequence: 0, kind: .rest, title: ATHLTHLocalization.choose(
                english: "Recovery", norwegian: "Pause"
            ),
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: 60, targetWeightKilograms: nil,
            loadNote: nil, notes: nil, phase: phase
        )
        rest = ATHLTHActiveRecovery.convert(rest, active: true)
        rest.cardioActivity = .walking
        rest.exerciseSlug = "walking"
        rest.groupID = groupID
        rest.groupKind = .intervals
        rest.groupRounds = 1
        return rest
    }

    // The legacy expansion stored titles such as "Løpeintervall · 1/4".
    // Increasing to 10 used to append " 5" to that stale denominator.
    // Only normalize known generated labels; respect custom step names.
    private static func automaticEffortBase(_ title: String) -> String? {
        let base = strippingGeneratedCounter(title)
        switch base.lowercased() {
        case "run interval", "running interval", "løpeintervall",
             "effort", "drag":
            return ATHLTHLocalization.choose(
                english: "Run interval", norwegian: "Løpeintervall"
            )
        case "walking interval", "gåintervall":
            return ATHLTHLocalization.choose(
                english: "Walking interval", norwegian: "Gåintervall"
            )
        default:
            return nil
        }
    }

    private static func automaticRecoveryBase(_ title: String) -> String? {
        let base = strippingGeneratedCounter(title)
        switch base.lowercased() {
        case "recovery", "rest", "pause":
            return ATHLTHLocalization.choose(
                english: "Recovery", norwegian: "Pause"
            )
        case "active recovery", "active recovery · easy jog",
             "aktiv pause", "aktiv pause · rolig jogg":
            return ATHLTHLocalization.choose(
                english: "Active recovery", norwegian: "Aktiv pause"
            )
        default:
            return nil
        }
    }

    private static func strippingGeneratedCounter(_ title: String) -> String {
        title.replacingOccurrences(
            of: #"\s*·\s*\d+/\d+(?:\s+\d+)?$"#,
            with: "", options: .regularExpression
        )
        .replacingOccurrences(
            of: #"\s+\d+$"#, with: "", options: .regularExpression
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func numberedTitle(_ title: String, round: Int) -> String {
        let base = title.replacingOccurrences(
            of: #"\s+\d+$"#, with: "", options: .regularExpression
        )
        return base + " \(round)"
    }

    private static func renumbered(
        _ blocks: [WorkoutTemplateBlock]
    ) -> [WorkoutTemplateBlock] {
        blocks.enumerated().map {
            ATHLTHWorkoutPhasePlacement.renumbered(
                $0.element, sequence: $0.offset + 1
            )
        }
    }
}

/// One name for the same interval everywhere: "4 × 4 intervaller",
/// "20 × 30 sek intervaller" or "6 × 400 m intervaller".
enum ATHLTHIntervalNaming {
    static func title(for members: [WorkoutTemplateBlock]) -> String {
        title(executedSteps: members.expandedForExecution())
    }

    static func title(executedSteps: [WorkoutTemplateBlock]) -> String {
        let efforts = executedSteps.filter { !$0.isRestOrActiveRecovery }
        let word = ATHLTHLocalization.choose(english: "intervals", norwegian: "intervaller")
        guard let first = efforts.first else { return WorkoutBlockGroupKind.intervals.title }
        if let seconds = first.durationSeconds, seconds.isFinite, seconds > 0,
           efforts.allSatisfy({ $0.durationSeconds == seconds }) {
            // The one everybody knows by its short name.
            let length = efforts.count == 4 && Int(seconds.rounded()) == 240
                ? "4" : ATHLTHWorkoutDurationEstimator.conciseDuration(seconds)
            return "\(efforts.count) × " + length + " " + word
        }
        if let meters = first.distanceMeters, meters.isFinite, meters > 0,
           efforts.allSatisfy({ $0.distanceMeters == meters && $0.durationSeconds == nil }) {
            return "\(efforts.count) × " + ATHLTHPlannedRunStepEditor.readOnlyRouteDistance(meters) + " " + word
        }
        return "\(efforts.count) " + word
    }
}
