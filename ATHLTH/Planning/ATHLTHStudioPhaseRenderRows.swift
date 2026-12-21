import Foundation

/// Linear-time presentation plan for a single workout phase. Keeping group
/// deduplication outside SwiftUI's ForEach avoids repeatedly walking earlier
/// rows (and recomputing interval group summaries) on every scroll update.
/// This is UI-only: exercise identities, order, and the executable recipe
/// never change.
enum ATHLTHStudioPhaseRenderRows {
    enum Kind: Equatable {
        case strengthGroup(UUID)
        case intervalGroup(UUID)
        case strengthSets
        case step
    }

    struct Item: Identifiable {
        let block: WorkoutTemplateBlock
        let position: Int
        let kind: Kind

        var id: UUID { block.editorDragID }
    }

    // Recipe equality deliberately excludes editorDragID. The presentation
    // cache must include it so restored or replaced equal recipes never
    // leave rows with stale edit/delete/reorder identities.
    struct ProjectionKey: Equatable {
        let blocks: [WorkoutTemplateBlock]
        let dragIDs: [UUID]
        let visiblePhases: Set<WorkoutPhaseKind>
        let phase: WorkoutPhaseKind
        let expanded: Bool
        let walking: Bool
        let norwegian: Bool
        let localeIdentifier: String

        init(blocks: [WorkoutTemplateBlock], visiblePhases: Set<WorkoutPhaseKind>,
             phase: WorkoutPhaseKind, expanded: Bool, walking: Bool) {
            self.blocks = blocks
            self.dragIDs = blocks.map(\.editorDragID)
            self.visiblePhases = visiblePhases
            self.phase = phase
            self.expanded = expanded
            self.walking = walking
            self.norwegian = ATHLTHLocalization.isNorwegian
            self.localeIdentifier = Locale.current.identifier
        }
    }

    /// Classify the recipe once per edit, not once per row or phase. Identity
    /// is part of the key even when two restored blocks compare equal.
    struct PhaseIndexKey: Equatable {
        let blocks: [WorkoutTemplateBlock]
        let dragIDs: [UUID]
        let visiblePhases: Set<WorkoutPhaseKind>

        init(blocks: [WorkoutTemplateBlock], visiblePhases: Set<WorkoutPhaseKind>) {
            self.blocks = blocks
            self.dragIDs = blocks.map(\.editorDragID)
            self.visiblePhases = visiblePhases
        }
    }

    struct PhaseIndex {
        let phases: [WorkoutPhaseKind]
        let rows: [WorkoutPhaseKind: [WorkoutTemplateBlock]]
        let phaseByID: [UUID: WorkoutPhaseKind]

        init(key: PhaseIndexKey) {
            let classified = ATHLTHWorkoutPhaseDeletionPolicy.presentedPhases(
                for: key.blocks, visiblePhases: key.visiblePhases)
            phases = ATHLTHWorkoutPhaseDeletionPolicy.orderedVisiblePhases(
                for: key.blocks, visiblePhases: key.visiblePhases, classified: classified)
            var grouped: [WorkoutPhaseKind: [WorkoutTemplateBlock]] = [:]
            var identities: [UUID: WorkoutPhaseKind] = [:]
            for (block, phase) in zip(key.blocks, classified) {
                grouped[phase, default: []].append(block)
                if identities[block.editorDragID] == nil {
                    identities[block.editorDragID] = phase
                }
            }
            rows = grouped
            phaseByID = identities
        }
    }

    /// One source-order index per rendered phase, shared by group headers,
    /// interval validity checks and member rows. Positions are phase-local.
    struct GroupIndex {
        struct Member {
            let offset: Int
            let element: WorkoutTemplateBlock
        }

        let members: [UUID: [Member]]
        private let intervalSummaries: [UUID: ATHLTHIntervalRecipeEditing.Summary]
        private let compactIntervals: [UUID: CompactInterval]
        private let strengthExplanations: [UUID: String]

        init(_ blocks: [WorkoutTemplateBlock], includesCompactIntervals: Bool = true) {
            var groups: [UUID: [Member]] = [:]
            for (offset, block) in blocks.enumerated() {
                if let id = block.groupID {
                    groups[id, default: []].append(Member(offset: offset, element: block))
                }
            }
            members = groups
            var summaries: [UUID: ATHLTHIntervalRecipeEditing.Summary] = [:]
            var compact: [UUID: CompactInterval] = [:]
            var explanations: [UUID: String] = [:]
            for (id, group) in groups {
                if let kind = group.first?.element.groupKind, kind.isStrengthGroup {
                    explanations[id] = GroupExplanation.strength(
                        kind: kind, members: group.map(\.element).filter { $0.groupKind == kind })
                }
                guard let first = group.first, let last = group.last,
                      first.element.groupKind == .intervals,
                      group.count == last.offset - first.offset + 1 else { continue }
                let recipe = group.map(\.element)
                guard let summary = ATHLTHIntervalRecipeEditing.summary(for: id, in: recipe)
                else { continue }
                summaries[id] = summary
                if includesCompactIntervals {
                    compact[id] = CompactInterval(summary: summary, members: recipe)
                }
            }
            intervalSummaries = summaries
            compactIntervals = compact
            strengthExplanations = explanations
        }

        func strengthExplanation(_ id: UUID) -> String {
            strengthExplanations[id] ?? ""
        }

        func intervalSummary(_ id: UUID) -> ATHLTHIntervalRecipeEditing.Summary? {
            intervalSummaries[id]
        }

        func compactInterval(_ id: UUID) -> CompactInterval? {
            compactIntervals[id]
        }
    }

    /// Compact display of an explicit interval sequence. No recipe rows
    /// are merged, synthesized or changed by this projection.
    struct CompactInterval {
        enum Target<Value: Equatable>: Equatable {
            case unset, varied, value(Value)

            init(_ values: [Value?]) {
                guard values.contains(where: { $0 != nil }) else {
                    self = .unset
                    return
                }
                if let first = values.first ?? nil,
                   values.allSatisfy({ $0 == first }) {
                    self = .value(first)
                } else {
                    self = .varied
                }
            }

            var isSet: Bool { self != .unset }
        }

        struct RowTargets {
            let zone: Target<String>
            let pace: Target<Double>
            let rpe: Target<Int>
            let incline: Target<Double>
            let treadmill: Bool
            let activeRecoveryActivity: Target<WorkoutCardioActivity>

            init(_ items: [WorkoutTemplateBlock]) {
                zone = Target(items.map { block in
                    guard block.kind == .run else { return nil }
                    if let label = ATHLTHWorkoutStepTargetSummary.zoneLabel(for: block) {
                        return label
                    }
                    // Only explicit heart-rate percentages, not inferred zones.
                    if block.targetHeartRatePercentMin != nil,
                       block.targetHeartRatePercentMax != nil,
                       let range = ATHLTHWorkoutStepTargetSummary.percentRange(for: block) {
                        return "\(range.lowerBound)–\(range.upperBound)%"
                    }
                    return nil
                })
                pace = Target(items.map {
                    guard $0.kind == .run, let value = $0.targetPaceSecondsPerKilometer,
                          value.isFinite, value > 0, value <= 86_400 else { return nil }
                    return value
                })
                rpe = Target(items.map {
                    guard $0.kind == .run, let value = $0.targetEffortRPE,
                          (1...10).contains(value) else { return nil }
                    return value
                })
                incline = Target(items.map {
                    guard $0.kind == .run else { return nil }
                    // Preserve outdoor gradients (including downhill) and
                    // legacy unbound incline steps, without presenting a
                    // gradient on an explicitly flat treadmill exercise.
                    let choice = ATHLTHIntervalCardioExercise(block: $0)
                    let value = choice.treadmill
                        ? (choice.inclined ? $0.treadmillInclinePercent : nil)
                        : $0.targetGradientPercent
                    guard let value, value.isFinite else { return nil }
                    return value
                })
                treadmill = !items.isEmpty && items.allSatisfy {
                    $0.kind == .run && $0.treadmillInclinePercent != nil
                }
                activeRecoveryActivity = Target(items.map {
                    $0.isActiveRecovery ? ($0.cardioActivity ?? .walking) : nil
                })
            }
        }

        let title: String
        let effort: String
        let recovery: String
        let recoveryTitle: String
        let hasRecovery: Bool
        let effortTargets: RowTargets
        let recoveryTargets: RowTargets
        let effortTitle: String
        // A uniform activity may use its actual library artwork; never
        // portray a mixed sequence as one specific exercise.
        let effortExercise: ATHLTHIntervalCardioExercise?
        let recoveryExercise: ATHLTHIntervalCardioExercise?
        let effortReference: WorkoutTemplateBlock?
        let recoveryReference: WorkoutTemplateBlock?

        init(summary: ATHLTHIntervalRecipeEditing.Summary, members: [WorkoutTemplateBlock]) {
            let efforts = members.filter { $0.kind == .run && !$0.isActiveRecovery }
            let rests = members.filter(\.isRestOrActiveRecovery)
            let effortChoices = Set(efforts.map { ATHLTHIntervalCardioExercise(block: $0) })
            let recoveryChoices = Set(rests.filter(\.isActiveRecovery).map { ATHLTHIntervalCardioExercise(block: $0) })
            effortExercise = effortChoices.count == 1 ? effortChoices.first : nil
            recoveryExercise = recoveryChoices.count == 1 && rests.allSatisfy(\.isActiveRecovery) ? recoveryChoices.first : nil
            effortReference = effortExercise == nil ? nil : efforts.first.map(ATHLTHIntervalCardioExercise.addingMissingReference)
            recoveryReference = recoveryExercise == nil ? nil : rests.first.map(ATHLTHIntervalCardioExercise.addingMissingReference)
            let effortSeconds = Self.uniform(efforts.map(\.durationSeconds))
            let restSeconds = Self.uniform(rests.map(\.durationSeconds))
            if efforts.count == 4 && effortSeconds == 240 {
                title = "4 × 4"
            } else if effortSeconds == 30 && restSeconds == 30 {
                title = "30/30"
            } else if effortSeconds == 45 && restSeconds == 15 {
                title = "45/15"
            } else if efforts.count > 1, let effortSeconds {
                title = "\(efforts.count) × " + Self.time(effortSeconds)
            } else if efforts.count > 1,
                      let meters = Self.uniform(efforts.map(\.distanceMeters)),
                      effortSeconds == nil, efforts.allSatisfy({ $0.durationSeconds == nil }) {
                title = "\(efforts.count) × " + Self.distance(meters)
            } else {
                title = Self.tr("Intervals", "Intervaller")
            }
            effort = Self.line(efforts)
            effortTargets = RowTargets(efforts)
            recoveryTargets = RowTargets(rests)
            effortTitle = !efforts.isEmpty && efforts.allSatisfy { $0.cardioActivity == .walking }
                ? Self.tr("Walking interval", "Gåintervall")
                : Self.tr("Effort", "Drag")
            hasRecovery = !rests.isEmpty
            recovery = rests.isEmpty ? Self.tr("None", "Ingen") : Self.line(rests)
            if !rests.isEmpty && rests.allSatisfy(\.isActiveRecovery) {
                recoveryTitle = Self.tr("Active recovery", "Aktiv pause")
            } else if rests.contains(where: \.isActiveRecovery) {
                recoveryTitle = Self.tr("Mixed recovery", "Variert pause")
            } else {
                recoveryTitle = Self.tr("Recovery", "Pause")
            }
        }

        private static func tr(_ en: String, _ no: String) -> String {
            ATHLTHLocalization.choose(english: en, norwegian: no)
        }

        private static func uniform(_ values: [Double?]) -> Double? {
            guard let first = values.first ?? nil,
                  first.isFinite, first > 0, first <= 1_000_000,
                  values.allSatisfy({ $0 == first }) else { return nil }
            return first
        }

        private static func time(_ seconds: Double) -> String {
            let n = max(1, Int(seconds.rounded()))
            if n.isMultiple(of: 60) { return "\(n / 60) min" }
            if n < 60 { return "\(n) " + tr("sec", "sek") }
            return String(format: "%d:%02d", n / 60, n % 60)
        }

        private static func distance(_ meters: Double) -> String {
            if meters >= 1_000 {
                return (meters / 1_000).formatted(.number.precision(.fractionLength(0...2))) + " km"
            }
            return "\(Int(meters.rounded())) m"
        }

        private static func line(_ items: [WorkoutTemplateBlock]) -> String {
            let measures: String
            if let seconds = uniform(items.map(\.durationSeconds)) {
                measures = time(seconds)
            } else if items.allSatisfy({ $0.durationSeconds == nil }),
                      let meters = uniform(items.map(\.distanceMeters)) {
                measures = distance(meters)
            } else if items.allSatisfy({ $0.durationSeconds == nil && $0.distanceMeters == nil }) {
                measures = tr("Manual", "Manuell")
            } else {
                measures = tr("Varied", "Varierer")
            }
            return "\(items.count) × " + measures
        }

        var displayTitle: String {
            title == "4 × 4" || title == "30/30" || title == "45/15"
                ? title + " " + Self.tr("intervals", "intervaller") : title
        }
    }

    /// Presentation only. Use the actual recipe, including the final
    /// recovery flag, rather than describing a synthetic repeat template.
    /// Display-only annotation for the detailed format connector. Never
    /// interprets recovery count as effort count or adds a repetition target.
    enum FlowAnnotation {
        static func strength(kind: WorkoutBlockGroupKind, rounds: Int,
                             clockSeconds: TimeInterval?) -> String? {
            switch kind {
            case .circuit, .superset, .emom:
                return "\(min(max(rounds, 1), 20))×"
            case .amrap:
                let seconds = clockSeconds ?? 720
                guard seconds.isFinite, seconds > 0, seconds <= 86_400 else { return nil }
                return ATHLTHWorkoutDurationEstimator.conciseDuration(seconds)
            case .intervals, .dropSet:
                return nil
            }
        }

        static func interval(efforts: Int) -> String? {
            guard efforts > 0 else { return nil }
            return "\(efforts)×"
        }
    }

    enum GroupExplanation {
        private static func tr(_ en: String, _ no: String) -> String {
            ATHLTHLocalization.choose(english: en, norwegian: no)
        }

        static func interval(_ summary: ATHLTHIntervalRecipeEditing.Summary,
                             showsPosition: Bool = true) -> String {
            let count = summary.rounds
            if count == 1 {
                return summary.hasFinalRecovery
                    ? tr("Complete the effort, then the recovery.", "Gjennomfør draget, og avslutt med den planlagte pausen.")
                    : tr("Complete one effort without a final recovery.", "Gjennomfør ett drag uten avsluttende pause.")
            }
            if !showsPosition {
                if summary.hasFinalRecovery {
                    return tr(
                        "Complete \(count) efforts with recovery after each effort, including the last.",
                        "Gjennomfør \(count) drag med pause etter hvert drag, også det siste."
                    )
                }
                return tr(
                    "Complete \(count) efforts with recovery between efforts. Finish after the last effort, without a final recovery.",
                    "Gjennomfør \(count) drag med pause mellom dragene. Avslutt etter siste drag, uten avsluttende pause."
                )
            }
            if summary.hasFinalRecovery {
                return tr(
                    "Complete \(count) efforts (1) with recovery (2) after each effort, including the last.",
                    "Gjennomfør \(count) drag (1) med pause (2) etter hvert drag, også det siste."
                )
            }
            return tr(
                "Complete \(count) efforts (1) with recovery (2) between efforts. Finish after the last effort, without a final recovery.",
                "Gjennomfør \(count) drag (1) med pause (2) mellom dragene. Avslutt etter siste drag, uten avsluttende pause."
            )
        }

        private static func duration(_ seconds: TimeInterval) -> String? {
            guard seconds.isFinite, seconds > 0, seconds <= 86_400 else { return nil }
            let value = max(1, Int(seconds.rounded()))
            if value.isMultiple(of: 60) { return "\(value / 60) min" }
            return "\(value) " + tr("sec", "sek")
        }

        static func strength(kind: WorkoutBlockGroupKind, members: [WorkoutTemplateBlock]) -> String {
            let stations = members.filter { $0.kind == .exercise }.count
            let rounds = min(max(members.first?.groupRounds ?? 1, 1), 20)
            if stations < kind.minimumStrengthExercises {
                return tr("Add the remaining exercises to complete the group.",
                          "Legg til de resterende øvelsene for å fullføre gruppen.")
            }
            switch kind {
            case .superset, .circuit:
                let transition = duration(members.first?.restBetweenSetsSeconds ?? 0)
                let rest = members.last.flatMap { $0.isRestOrActiveRecovery ? $0 : nil }
                let restText = rest?.durationSeconds.flatMap { duration($0) }
                var result = tr(
                    "Complete all \(stations) exercises in order",
                    "Gjennomfør alle \(stations) øvelsene i rekkefølge"
                )
                if let transition {
                    result += tr(" with \(transition) between exercises.", " med \(transition) pause ved øvelsesbytte.")
                } else {
                    result += tr(" consecutively.", " rett etter hverandre.")
                }
                if rounds > 1 {
                    if let restText {
                        result += tr(" Rest for \(restText) between rounds.", " Hvil i \(restText) mellom rundene.")
                    } else if rest != nil {
                        result += tr(" Take the planned recovery between rounds.", " Ta den planlagte pausen mellom rundene.")
                    }
                    result += tr(" Complete \(rounds) rounds in total.", " Gjennomfør totalt \(rounds) runder.")
                } else {
                    result += tr(" Complete one round.", " Gjennomfør én runde.")
                }
                return result
            case .dropSet:
                return tr(
                    "Complete each of the \(stations) stages in order without rest. Reduce the weight at each stage; tap a stage to adjust reps and load.",
                    "Gjennomfør de \(stations) vekttrinnene uten pause. Reduser vekten for hvert trinn. Trykk på et trinn for å justere repetisjoner og belastning."
                )
            case .emom:
                let clock = duration(members.first?.groupClockSeconds ?? 60) ?? "1 min"
                return tr(
                    "Start a station every \(clock). Use the remaining time for recovery. Complete \(rounds) cycles.",
                    "Start en stasjon hvert \(clock). Bruk tiden som gjenstår til pause. Gjennomfør \(rounds) sykluser."
                )
            case .amrap:
                let clock = duration(members.first?.groupClockSeconds ?? 720) ?? "12 min"
                return tr(
                    "Complete as many rounds of the \(stations) exercises as possible within \(clock).",
                    "Gjennomfør så mange runder av de \(stations) øvelsene som mulig i løpet av \(clock)."
                )
            case .intervals:
                return tr("Complete the efforts and recoveries in the displayed order.",
                          "Gjennomfør dragene og pausene i den viste rekkefølgen.")
            }
        }
    }

    struct Projection {
        let rows: [WorkoutTemplateBlock]
        let durationSeconds: TimeInterval?
        let displayRows: [Item]
        let groups: GroupIndex
    }

    static func projection(for key: ProjectionKey) -> Projection {
        let index = PhaseIndex(key: PhaseIndexKey(blocks: key.blocks, visiblePhases: key.visiblePhases))
        return projection(for: key, phaseIndex: index)
    }

    static func projection(for key: ProjectionKey, phaseIndex: PhaseIndex) -> Projection {
        let rows = phaseIndex.rows[key.phase] ?? []
        // The detailed builder uses individual rows, not compact interval
        // artwork and aggregate target labels.
        let groups = GroupIndex(key.expanded ? rows : [], includesCompactIntervals: false)
        return Projection(
            rows: rows,
            durationSeconds: ATHLTHWorkoutDurationEstimator.previewSeconds(
                for: rows, defaultActivity: key.walking ? .walking : .running
            ),
            displayRows: key.expanded ? make(from: rows, groups: groups) : [],
            groups: groups
        )
    }

    static func make(from blocks: [WorkoutTemplateBlock]) -> [Item] {
        make(from: blocks, groups: GroupIndex(blocks))
    }

    private static func make(from blocks: [WorkoutTemplateBlock], groups: GroupIndex) -> [Item] {
        var result: [Item] = []
        result.reserveCapacity(blocks.count)

        var seenStrengthGroups = Set<UUID>()
        var seenIntervalGroups = Set<UUID>()
        var intervalValidity: [UUID: Bool] = [:]

        for (position, block) in blocks.enumerated() {
            if let groupID = block.groupID,
               block.groupKind?.isStrengthGroup == true {
                if seenStrengthGroups.insert(groupID).inserted {
                    result.append(Item(
                        block: block,
                        position: position,
                        kind: .strengthGroup(groupID)
                    ))
                }
                continue
            }

            if let groupID = block.groupID {
                let valid: Bool
                if let cached = intervalValidity[groupID] {
                    valid = cached
                } else {
                    valid = groups.intervalSummary(groupID) != nil
                    intervalValidity[groupID] = valid
                }
                if valid {
                    if seenIntervalGroups.insert(groupID).inserted {
                        result.append(Item(
                            block: block,
                            position: position,
                            kind: .intervalGroup(groupID)
                        ))
                    }
                    continue
                }
            }

            let kind: Kind = block.kind == .exercise &&
                block.groupID == nil &&
                (block.setCount ?? 1) > 1 ? .strengthSets : .step
            result.append(Item(
                block: block,
                position: position,
                kind: kind
            ))
        }
        return result
    }
}
