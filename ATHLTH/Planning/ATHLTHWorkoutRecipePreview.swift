import Foundation
import SwiftUI

/// Shared UI-only titles and hints. Never changes saved sessions or the workout engine.
enum ATHLTHWorkoutStepCopy {
    static func isFourByFour(_ title: String) -> Bool {
        ATHLTHWorkoutSearch.normalized(title).contains("4x4")
    }

    static func title(for block: WorkoutTemplateBlock, workoutTitle: String, compact: Bool) -> String {
        let block = ATHLTHZonedLocalization.normalizeLegacyImportedStep(block)
        guard block.kind != .exercise else {
            return ATHLTHWorkoutNameSuggestion.displayStepTitle(block)
        }
        if let activityTitle = ATHLTHWorkoutNameSuggestion.cardioPhaseTitle(block) { return activityTitle }
        if isFourByFour(workoutTitle) && block.resolvedPhase == .main && block.kind == .run {
            let pieces = block.title.components(separatedBy: "·")
            let base = ATHLTHWorkoutSearch.normalized(pieces[0])
            if ["intervall", "interval"].contains(base), pieces.count == 2 {
                let repetition = pieces[1].trimmingCharacters(in: .whitespaces)
                if repetition.contains("/") {
                    return ATHLTHLocalization.choose(
                        english: "4x4 intervals · rep " + repetition,
                        norwegian: "4x4 intervall · drag " + repetition
                    )
                }
            }
        }
        if block.isActiveRecovery {
            let movement = ATHLTHIntervalCardioExercise(block: block).title
            return compact
                ? ATHLTHLocalization.choose(english: "Active recovery", norwegian: "Aktiv pause") + " · " + movement
                : movement
        }
        if block.kind == .rest {
            return ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause")
        }
        return block.title
    }

    /// Coach guidance only, not a measured value or modification to the prescribed workout.
    static func suggestedZones(for block: WorkoutTemplateBlock, workoutTitle: String) -> ClosedRange<Int>? {
        guard isFourByFour(workoutTitle), block.kind == .run,
              block.targetHeartRateZone == nil,
              block.targetHeartRatePercentMin == nil, block.targetHeartRatePercentMax == nil else { return nil }
        return block.resolvedPhase == .main && !block.isRestOrActiveRecovery ? 4...4 : 1...2
    }

    static func suggestedZone(for block: WorkoutTemplateBlock, workoutTitle: String) -> String? {
        guard let zones = suggestedZones(for: block, workoutTitle: workoutTitle) else { return nil }
        let isWork = zones.lowerBound == 4
        return ATHLTHLocalization.choose(
            english: isWork ? "Suggested HR zone Z4" : "Suggested HR zone Z1–Z2",
            norwegian: isWork ? "Anbefalt pulssone S4" : "Anbefalt pulssone S1–S2"
        )
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded())
        let minutes = whole / 60, remaining = whole % 60
        if minutes == 0 { return "\(remaining) s" }
        if remaining == 0 { return "\(minutes) min" }
        return "\(minutes) min \(remaining) s"
    }
}

/// Presentation-only grouping over the canonical WorkoutTemplateBlock timeline.
/// Used by both Quick Train/library previews and the shared plan/quick editor.
/// Never edits, expands, reorders or rewrites a user's saved training prescription.
/// A Basic Free Run is a single, untargeted running phase. It remains a
/// real canonical block, so scheduled plans and the Watch have one recorder,
/// while elapsed time/distance remain entirely athlete-controlled.
enum ATHLTHBasicFreeRunPolicy {
    static let calendarEstimateMinutes = 30

    static func makeOpenRunningBlock() -> WorkoutTemplateBlock {
        var block = WorkoutTemplateBlock(
            sequence: 1, kind: .run,
            title: ATHLTHLocalization.choose(
                english: "Free running", norwegian: "Fri løping"
            ),
            exerciseSlug: nil,
            distanceMeters: nil,
            repetitions: nil,
            durationSeconds: nil,
            targetWeightKilograms: nil,
            loadNote: nil,
            notes: nil,
            phase: .main
        )
        block.cardioActivity = .running
        return block
    }

    /// Only the explicit Basic placeholder can be replaced automatically.
    /// A custom open-ended single-step run may contain athlete intent and
    /// must NEVER disappear merely because the athlete selects an exercise.
    static func isFreeRunning(_ blocks: [WorkoutTemplateBlock]) -> Bool {
        guard blocks.count == 1, let block = blocks.first else {
            return false
        }
        return block.kind == .run &&
            (block.title == "Free running" || block.title == "Fri løping") &&
            block.cardioActivity == .running &&
            block.resolvedPhase == .main &&
            block.groupID == nil &&
            block.groupKind == nil &&
            // A linked route is navigation, not an exercise or target.
            // Free running must remain open-ended with or without it.
            block.exerciseID == nil &&
            block.exerciseSlug == nil &&
            block.notes == nil &&
            block.assessmentMethod == nil &&
            block.distanceMeters == nil &&
            block.durationSeconds == nil &&
            block.targetPaceSecondsPerKilometer == nil &&
            block.targetHeartRateZone == nil &&
            block.targetHeartRatePercentMin == nil &&
            block.targetHeartRatePercentMax == nil
    }

    /// A saved single-interval exercise is still structured: number of
    /// blocks is not enough to infer "Free running" on re-entry.
    static func initialMode(
        blocks: [WorkoutTemplateBlock],
        routeID: UUID?
    ) -> RunQuickStartMode {
        // A genuine open Free Run remains Free when a navigation route is
        // attached. Other route workouts retain the dedicated route mode.
        if isFreeRunning(blocks) { return .free }
        if routeID != nil { return .route }
        return blocks.isEmpty ? .free : .structured
    }

    static func restoredMode(
        blocks: [WorkoutTemplateBlock],
        routeID: UUID?,
        previouslySelected: RunQuickStartMode?
    ) -> RunQuickStartMode {
        // Preserve the athlete's deliberate empty structured draft: it may
        // mean they just removed Free Running with the delete control.
        // For non-empty recipes, real content outranks legacy saved labels.
        if blocks.isEmpty {
            return previouslySelected ?? initialMode(
                blocks: blocks, routeID: routeID
            )
        }
        return initialMode(blocks: blocks, routeID: routeID)
    }

    /// A weekly plan requires a duration for calendar layout only.
    /// The underlying .open running step must never adopt this estimate as
    /// a time target or auto-finish after 30 minutes.
    static func scheduledMinutes(
        blocks: [WorkoutTemplateBlock],
        requestedMinutes: Int?,
        basicFreeRunning: Bool
    ) -> Int? {
        basicFreeRunning && isFreeRunning(blocks)
            ? (requestedMinutes ?? calendarEstimateMinutes)
            : requestedMinutes
    }
}

/// Basic route actions must never destroy unrelated training exercises.
/// Outdoor route selection can replace the single open Free Run placeholder,
/// not append an accidental second run to the same planned workout.
enum ATHLTHBasicWorkoutRoutePolicy {
    static func clearingRoute(
        _ routeID: UUID,
        in blocks: [WorkoutTemplateBlock]
    ) -> [WorkoutTemplateBlock] {
        blocks.map { block in
            var copy = block
            if copy.routeID == routeID {
                copy.routeID = nil
            }
            return copy
        }
    }

    static func shouldClearSelectedRoute(
        routeID: UUID,
        before: [WorkoutTemplateBlock],
        after: [WorkoutTemplateBlock]
    ) -> Bool {
        before.contains { $0.routeID == routeID } &&
            !after.contains { $0.routeID == routeID }
    }
}

/// Basic uses the actual planner categories; mobility maps to a yoga step.
/// Meditation is not a planner category and must not be invented here.
/// These timeline steps do not create independent HealthKit recordings.
enum ATHLTHBasicWorkoutQuickStepPolicy {
    static func makeStep(
        for activity: ATHLTHPlannedWorkoutType?
    ) -> WorkoutTemplateBlock? {
        guard let activity else { return nil }
        let isWalking = activity == .walking
        let isCycling = activity == .cycling
        let isMobility = activity == .mobility
        guard isWalking || isCycling || isMobility else {
            return nil
        }

        let duration: TimeInterval =
            isWalking || isCycling ? 30 * 60 :
            15 * 60
        let kind: WorkoutTemplateBlockKind = isWalking ? .run : .note
        var block = WorkoutTemplateBlock(
            sequence: 0, kind: kind,
            title: activity.title,
            exerciseSlug: nil, distanceMeters: nil,
            repetitions: nil, durationSeconds: duration,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: .main
        )
        if isWalking { block.cardioActivity = .walking }
        if isCycling { block.activityTag = "cycling" }
        if isMobility { block.wellnessKind = .yoga }
        return block
    }
}

/// In the simple editor, the athlete already selected a sport. Importing
/// another sport's exercise collection as if it belonged to that sport
/// would produce a misleading HealthKit recording and live card. Mixed
/// workouts remain possible in Advanced, but not through this quick path.
enum ATHLTHBasicWorkoutImportPolicy {
    static func accepts(
        blocks: [WorkoutTemplateBlock],
        initialActivity: ATHLTHPlannedWorkoutType?
    ) -> Bool {
        guard let initialActivity else { return true }
        return blocks.allSatisfy { block in
            let category = ATHLTHWorkoutSportMode.forBlock(block)
            if category == .instructions || category == .recovery {
                return true
            }
            switch initialActivity {
            case .running: return category == .running
            case .walking: return category == .walking
            case .strength: return category == .strength
            default: return true
            }
        }
    }
}

/// Deleting an item in Basic acts on the real source blocks, never on
/// the compact preview. A grouped prescription is removed atomically.
enum ATHLTHBasicWorkoutContentsPolicy {
    static func removing(
        from blocks: [WorkoutTemplateBlock],
        startingAt index: Int,
        representedSteps: Int
    ) -> [WorkoutTemplateBlock] {
        guard blocks.indices.contains(index),
              representedSteps > 0 else { return blocks }
        let last = min(index + representedSteps, blocks.count)
        let removedGroups = Set(
            blocks[index..<last].compactMap(\.groupID)
        )
        return blocks.enumerated().compactMap { offset, block in
            if (index..<last).contains(offset) { return nil }
            if let groupID = block.groupID,
               removedGroups.contains(groupID) { return nil }
            return block
        }
    }
}

enum ATHLTHSimpleWorkoutOutline {
    struct Item: Identifiable {
        let id: Int
        let title: String
        let detail: String
        let symbol: String
        let repetitions: Int
        let representedSteps: Int
    }

    struct Stage: Identifiable {
        let id: Int
        let phase: WorkoutPhaseKind
        let sourceStepCount: Int
        let plannedSeconds: TimeInterval?
        let items: [Item]
    }

    private struct IndexedBlock {
        let index: Int
        let block: WorkoutTemplateBlock
    }

    /// Recovery belongs to the preceding main exercise for display only.
    /// The source retains its actual recovery phase and execution sequence.
    static func stages(for blocks: [WorkoutTemplateBlock], workoutTitle: String? = nil, maximumBPM: Double? = nil, includePace: Bool = false) -> [Stage] {
        var groups: [(phase: WorkoutPhaseKind, steps: [IndexedBlock])] = []
        var lastWorkPhase: WorkoutPhaseKind = .main
        for (index, block) in blocks.enumerated() {
            let phase: WorkoutPhaseKind
            if block.resolvedPhase == .recovery {
                phase = lastWorkPhase
            } else {
                phase = block.resolvedPhase
                lastWorkPhase = phase
            }
            if let last = groups.indices.last, groups[last].phase == phase {
                groups[last].steps.append(.init(index: index, block: block))
            } else {
                groups.append((phase: phase, steps: [.init(index: index, block: block)]))
            }
        }
        return groups.map { group in
            let times = group.steps.map { $0.block.durationSeconds }
            let sum = times.compactMap { $0 }.filter { $0 > 0 }.reduce(0, +)
            return Stage(
                id: group.steps[0].index,
                phase: group.phase,
                sourceStepCount: group.steps.count,
                plannedSeconds: sum > 0 ? sum : nil,
                items: compactItems(group.steps, workoutTitle: workoutTitle, maximumBPM: maximumBPM, includePace: includePace)
            )
        }
    }

    private static func compactItems(_ steps: [IndexedBlock], workoutTitle: String?, maximumBPM: Double?, includePace: Bool) -> [Item] {
        func paceText(for block: WorkoutTemplateBlock) -> String {
            // A planned pace is always shown for a timed step, whose line
            // would otherwise hold nothing but the duration.
            guard includePace || block.durationSeconds != nil,
                  let pace = block.targetPaceSecondsPerKilometer,
                  pace.isFinite, (1...3600).contains(pace) else { return "" }
            let slow = block.targetPaceMaxSecondsPerKilometer.flatMap {
                $0.isFinite && $0 > pace && $0 <= 3600 ? $0 : nil
            }
            if block.isIndoor == true && block.treadmillInclinePercent != nil {
                let unit = ATHLTHLocalization.choose(english: " km/h", norwegian: " km/t")
                let speed = String(format: "%.1f", 3600 / pace)
                return " · " + (slow.map { String(format: "%.1f", 3600 / $0) + "–" + speed } ?? speed) + unit
            }
            func minutes(_ value: Double) -> String {
                let seconds = Int(value.rounded())
                return String(format: "%d:%02d", seconds / 60, seconds % 60)
            }
            return " · " + minutes(pace) + (slow.map { "–" + minutes($0) } ?? "") + "/km"
        }
        func zoneText(for block: WorkoutTemplateBlock) -> String {
            let suggestion = workoutTitle.flatMap { ATHLTHWorkoutStepCopy.suggestedZone(for: block, workoutTitle: $0) }
            let zone = ATHLTHWorkoutStepTargetSummary.zoneLabel(for: block)
                .map { workoutTitle != nil && ATHLTHLocalization.isNorwegian ? $0.replacingOccurrences(of: "Z", with: "S") : $0 } ?? suggestion
            let pulse = ATHLTHPlannedHeartRatePreview.inlineRangeText(
                for: block, maximumBPM: maximumBPM,
                suggestedZones: workoutTitle.flatMap { ATHLTHWorkoutStepCopy.suggestedZones(for: block, workoutTitle: $0) }
            )
            if let zone { return " · " + zone + (pulse ?? "") }
            return pulse.map { " · " + ATHLTHLocalization.choose(english: "Estimated HR", norwegian: "Estimert puls") + $0 } ?? ""
        }
        // A timed step shows its duration instead of the full target line,
        // so the treadmill incline has to be added here.
        func inclineText(for block: WorkoutTemplateBlock) -> String {
            if block.durationSeconds != nil, let stairs = ATHLTHRunningLibraryExerciseAdapter.stairText(block) {
                return " · " + stairs
            }
            guard block.kind == .run, block.durationSeconds != nil,
                  let incline = block.treadmillInclinePercent ?? block.targetGradientPercent,
                  incline.isFinite, (-30...30).contains(incline),
                  incline != 0 || ATHLTHRunningLibraryExerciseAdapter.supportsIncline(block) else { return "" }
            return " · " + incline.formatted(.number.precision(.fractionLength(0...1))) +
                ATHLTHLocalization.choose(english: " % incline", norwegian: " % stigning")
        }
        var result: [Item] = []
        var cursor = 0
        while cursor < steps.count {
            let work = steps[cursor]
            // A native strength format is one display item, never a series
            // of unrelated exercises with a round pause attached to the last.
            if let group = work.block.groupID, let kind = work.block.groupKind,
               kind.isStrengthGroup {
                let members = Array(steps.dropFirst(cursor).prefix { $0.block.groupID == group })
                let recipe = members.map(\.block)
                let rounds = max(1, work.block.groupRounds ?? 1)
                result.append(Item(id: work.index, title: kind.title,
                    detail: ATHLTHStudioPhaseRenderRows.GroupExplanation.strength(kind: kind, members: recipe),
                    symbol: "repeat", repetitions: rounds, representedSteps: members.count))
                cursor += members.count
                continue
            }
            let recovery = cursor + 1 < steps.count &&
                steps[cursor + 1].block.groupID == work.block.groupID &&
                isRecovery(steps[cursor + 1].block)
                ? steps[cursor + 1] : nil
            let pairSize = recovery == nil ? 1 : 2
            var count = 1
            var consumed = pairSize

            // Collapse repeated *identical* work/recovery pairs. Different
            // targets, durations or individual variations remain distinct.
            if !isRecovery(work.block) {
                while cursor + consumed < steps.count {
                    let next = steps[cursor + consumed].block
                    guard samePrescription(work.block, next) else { break }
                    if let recovery {
                        let nextRest = cursor + consumed + 1
                        if nextRest < steps.count &&
                            samePrescription(recovery.block, steps[nextRest].block) {
                            consumed += 2
                        } else if nextRest == steps.count {
                            // Final effort may intentionally omit its recovery.
                            consumed += 1
                        } else {
                            break
                        }
                    } else {
                        consumed += 1
                    }
                    count += 1
                }
            }

            let workText = work.block.durationSeconds.map {
                ATHLTHWorkoutStepCopy.duration($0)
            } ?? work.block.targetText ?? (
                (work.block.kind == .run || work.block.kind == .rest)
                    ? (work.block.kind == .rest
                        ? ATHLTHLocalization.choose(
                            english: "Manual next", norwegian: "Fortsett manuelt")
                        : ATHLTHLocalization.choose(
                            english: "No time or distance", norwegian: "Ingen tid eller distanse"))
                    : ""
            )
            let recoveryText = recovery?.block.durationSeconds.map {
                ATHLTHWorkoutStepCopy.duration($0)
            } ?? recovery?.block.targetText

            // Compact previews must show executable targets, not only the
            // prose title. Zoned's 1-minute efforts therefore read as
            // "1 min · Z5 arbeid · 1 min · Z1 pause".
            let workZone = inclineText(for: work.block) + paceText(for: work.block) + zoneText(for: work.block)
            let recoveryZone = recovery.map { inclineText(for: $0.block) + paceText(for: $0.block) + zoneText(for: $0.block) } ?? ""
            let compactWorkText = includePace && count > 1 ? "\(count) × \(workText)" : workText
            let detail: String
            if let recoveryText {
                // "No time or distance work" would read as nonsense.
                let openWork = work.block.durationSeconds == nil && work.block.targetText == nil
                let workWord = openWork ? "" : ATHLTHLocalization.choose(english: " work", norwegian: " arbeid")
                detail = ATHLTHLocalization.choose(
                    english: "\(compactWorkText)\(workZone)\(workWord) · \(recoveryText)\(recoveryZone) recovery",
                    norwegian: "\(compactWorkText)\(workZone)\(workWord) · \(recoveryText)\(recoveryZone) pause"
                )
            } else {
                detail = compactWorkText + workZone
            }
            let itemTitle = conciseTitle(
                ATHLTHWorkoutNameSuggestion.displayStepTitle(
                    ATHLTHZonedLocalization.normalizeLegacyAllOutStep(work.block)
                )
            )
            let displayTitle = count > 1 ? "\(count) × \(itemTitle)" : itemTitle
            result.append(Item(
                id: work.index,
                title: displayTitle,
                detail: detail,
                symbol: work.block.kind.systemImage,
                repetitions: count,
                representedSteps: consumed
            ))
            cursor += consumed
        }
        return result
    }

    private static func isRecovery(_ block: WorkoutTemplateBlock) -> Bool {
        block.kind == .rest || block.resolvedPhase == .recovery
    }

    /// Drop only sequence numbers appended by imported interval previews.
    private static func conciseTitle(_ value: String) -> String {
        let parts = value.components(separatedBy: " · ")
        guard let last = parts.last,
              last.contains("/"),
              last.split(separator: "/").count == 2,
              last.split(separator: "/").allSatisfy({
                  Int(String($0).trimmingCharacters(in: .whitespaces)) != nil
              })
        else { return value }
        return parts.dropLast().joined(separator: " · ")
    }

    private static func samePrescription(
        _ a: WorkoutTemplateBlock,
        _ b: WorkoutTemplateBlock
    ) -> Bool {
        conciseTitle(a.title) == conciseTitle(b.title) &&
            a.kind == b.kind &&
            a.resolvedPhase == b.resolvedPhase &&
            a.durationSeconds == b.durationSeconds &&
            a.distanceMeters == b.distanceMeters &&
            a.repetitions == b.repetitions &&
            a.setCount == b.setCount &&
            a.targetPaceSecondsPerKilometer == b.targetPaceSecondsPerKilometer &&
            a.targetHeartRateZone == b.targetHeartRateZone &&
            a.targetWeightKilograms == b.targetWeightKilograms &&
            a.targetResistanceLevel == b.targetResistanceLevel &&
            a.treadmillInclinePercent == b.treadmillInclinePercent &&
            a.targetEffortRPE == b.targetEffortRPE &&
            a.targetHeartRatePercentMin == b.targetHeartRatePercentMin &&
            a.targetHeartRatePercentMax == b.targetHeartRatePercentMax &&
            a.sourceIntensityZoneLabel == b.sourceIntensityZoneLabel &&
            a.individualSetTargets == b.individualSetTargets &&
            a.restBetweenSetsSeconds == b.restBetweenSetsSeconds &&
            a.loadNote == b.loadNote &&
            a.exerciseID == b.exerciseID &&
            a.exerciseSnapshot == b.exerciseSnapshot &&
            a.notes == b.notes &&
            a.groupID == b.groupID &&
            a.groupKind == b.groupKind &&
            a.groupRounds == b.groupRounds &&
            a.groupClockSeconds == b.groupClockSeconds &&
            a.routeID == b.routeID &&
            a.exerciseSlug == b.exerciseSlug &&
            a.targetRepsInReserve == b.targetRepsInReserve &&
            a.targetMovementTempo == b.targetMovementTempo &&
            a.executionGroupID == b.executionGroupID &&
            a.executionGroupKind == b.executionGroupKind &&
            a.cardioActivity == b.cardioActivity &&
            a.isIndoor == b.isIndoor
    }
}

/// Compact Basic-only grouping for a complete 4×4 protocol. Work and
/// recoveries retain their exact source positions and individualized targets.
/// Unlike the generic outline, an athlete's different pace on one effort must
/// not turn a single exercise into several Basic cards.
enum ATHLTHBasicRunningExerciseOutline {
    static func items(
        for blocks: [WorkoutTemplateBlock], workoutTitle: String? = nil,
        maximumBPM: Double? = nil, includePace: Bool = false
    ) -> [ATHLTHSimpleWorkoutOutline.Item] {
        let original = ATHLTHSimpleWorkoutOutline.stages(for: blocks,
            workoutTitle: workoutTitle, maximumBPM: maximumBPM, includePace: includePace)
            .flatMap(\.items)
        let byStart = Dictionary(uniqueKeysWithValues: original.map { ($0.id, $0) })
        var result: [ATHLTHSimpleWorkoutOutline.Item] = []
        var cursor = 0
        while cursor < blocks.count {
            var grouped = false
            for count in [8, 7] where cursor + count <= blocks.count {
                let candidate = Array(blocks[cursor..<(cursor + count)])
                guard !candidate.contains(where: { $0.groupKind?.isStrengthGroup == true }),
                      candidate.enumerated().allSatisfy({ offset, block in
                    offset.isMultiple(of: 2)
                        ? (block.kind == .run && !block.isRestOrActiveRecovery)
                        : block.isRestOrActiveRecovery
                }), ATHLTHCompoundExerciseCatalog.fourByFourRecovery(
                    candidate
                ) != nil else { continue }

                let workMinutes = Int(((candidate.first?.durationSeconds ?? 0) / 60).rounded())
                let restMinutes = Int(((candidate.dropFirst().first?.durationSeconds ?? 0) / 60).rounded())
                let title = ATHLTHLocalization.choose(
                    english: "4 × 4 intervals", norwegian: "4 × 4 intervaller"
                )
                let detail = ATHLTHLocalization.choose(
                    english: "4 efforts · \(workMinutes) min work · \(restMinutes) min recovery",
                    norwegian: "4 drag · \(workMinutes) min arbeid · \(restMinutes) min pause"
                )
                result.append(.init(
                    id: cursor, title: title, detail: detail,
                    symbol: "figure.run", repetitions: 4,
                    representedSteps: count
                ))
                cursor += count
                grouped = true
                break
            }
            if grouped { continue }
            if let normal = byStart[cursor] {
                result.append(normal)
                cursor += max(1, normal.representedSteps)
            } else {
                // Defensive fallback for unusual mixed legacy recipes;
                // never silently hide an executable workout block.
                let block = blocks[cursor]
                result.append(.init(
                    id: cursor, title: block.title,
                    detail: block.durationSeconds.map {
                        ATHLTHWorkoutStepCopy.duration($0)
                    } ?? "",
                    symbol: block.kind.systemImage, repetitions: 1,
                    representedSteps: 1
                ))
                cursor += 1
            }
        }
        return result
    }
}

/// Read-only workout presentation shared by running, strength and hybrid
/// recipes. It uses the same light plan tokens and phase-oriented timeline as
/// WorkoutTemplateBuilderView, without exposing editing controls by accident.
struct ATHLTHWorkoutRecipePreview: View {
    let title: String
    let summary: String
    let category: String
    let symbol: String
    let difficulty: String?
    let durationMinutes: Int?
    let blocks: [WorkoutTemplateBlock]
    // Hide the duplicate hero/statistics when this detailed timeline is
    // embedded below an existing workout overview sheet.
    var embeddedInDetails = false
    /// Library detail owns its own hero and compact mode selector.
    var compactDetailLayout = false
    var detailAdvancedMode: Binding<Bool>? = nil
    var showEstimatedDistance = true
    var configuredMaximumOnly = false
    var onUpdateBlock: ((Int, WorkoutTemplateBlock) -> Void)? = nil
    /// Library RunningWorkoutTemplate owns its independent interval editor.
    /// A direct tap opens that existing editor, never a second engine.
    var onEditStep: ((Int) -> Void)? = nil
    var initiallyExpandedPhases = false

    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var session: AppSessionStore
    @State private var advanced = false
    @State private var selectedExercise: WorkoutTemplateBlock?
    @State private var editingStep: IndexedWorkoutStep?
    @State private var inspectedCardioStep: IndexedWorkoutStep?
    // All recipe categories start compact; each category and its steps can be
    // opened independently without losing the underlying workout prescription.
    @State private var collapsedPhases: Set<WorkoutPhaseKind> = Set(WorkoutPhaseKind.allCases)
    @State private var expandedStepIndices: Set<Int> = []
    @State private var didApplyInitialPhaseVisibility = false

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var normalizedBlocks: [WorkoutTemplateBlock] {
        blocks.recoveringLegacyStructuredTargets()
    }

    private var recipeTint: Color { ATHLTHPlanDesign.accentInk }
    private var isAdvanced: Bool { detailAdvancedMode?.wrappedValue ?? advanced }

    private var maximumHeartRateBPM: Double? {
        ATHLTHHeartRateZones.resolvedMaximumBPM(
            configured: session.onboardingProfile?.maximumHeartRateBPM,
            dateOfBirth: configuredMaximumOnly ? nil : session.onboardingProfile?.dateOfBirth
        )
    }

    private var categoryTitle: String {
        switch category {
        case "running": return tr("RUNNING", "LØPING")
        case "strength": return tr("STRENGTH", "STYRKE")
        case "hybrid": return tr("HYBRID", "HYBRID")
        case "walking": return tr("WALKING", "GÅING")
        case "mobility": return tr("MOBILITY", "MOBILITET")
        default: return tr("WORKOUT", "TRENINGSØKT")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            if !embeddedInDetails && !compactDetailLayout {
                introduction
            }
            ATHLTHWorkoutIntensityOverviewView(blocks: normalizedBlocks, title: title)
            if ATHLTHThreeMinuteAllOut.isRunningTest(
                title: title, blocks: normalizedBlocks
            ) {
                ATHLTHThreeMinuteAllOutProtocol()
            }
            // Compact mode is presented in the identity header or
            // the owning library navigation toolbar.
            if isAdvanced && !embeddedInDetails && !compactDetailLayout {
                statistics
            }
            if showEstimatedDistance, let meters = ATHLTHRunningEstimate.distanceMeters(for: normalizedBlocks),
               category == "running" || category == "walking" {
                Label(
                    tr("Estimated distance", "Estimert distanse") + " · " +
                    String(format: "%.2f km", meters / 1_000),
                    systemImage: "point.topleft.down.to.point.bottomright.curvepath"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .padding(.horizontal, 15)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 15))
                .accessibilityHint(tr(
                    "Calculated from planned speeds and distances, not a recorded result",
                    "Beregnet fra planlagte hastigheter og distanser – ikke en registrert økt"
                ))
            }
            if isAdvanced {
                expandableOutline
            } else {
                simpleOutline
            }
        }
        .onAppear {
            guard !didApplyInitialPhaseVisibility else { return }
            didApplyInitialPhaseVisibility = true
            if initiallyExpandedPhases { collapsedPhases.removeAll() }
        }
        .sheet(item: $editingStep) { item in
            ATHLTHWorkoutStepEditor(
                block: item.block,
                workoutTitle: title,
                workoutCategory: categoryTitle
            ) { updated in
                onUpdateBlock?(item.index, updated)
            }
        }
        .sheet(item: $selectedExercise) { step in
            ATHLTHLinkedExerciseDetailView(block: step)
        }
        .sheet(item: $inspectedCardioStep) { item in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 8) {
                            Label(tr("Workout timeline", "Øktens tidslinje"),
                                  systemImage: "list.number")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(recipeTint)
                            Spacer(minLength: 6)
                            Text("\(item.index + 1) / \(normalizedBlocks.count)")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 20)

                        introduction
                            .padding(.horizontal, 20)
                            .padding(.top, 16)
                        ATHLTHWorkoutStepDetails(
                            block: ATHLTHZonedLocalization
                                .normalizeLegacyAllOutStep(item.block),
                            displayTitle: localizedTitle(item.block, compact: false),
                            maximumHeartRateBPM: maximumHeartRateBPM,
                            suggestion: ATHLTHWorkoutStepCopy.suggestedZone(
                                for: item.block, workoutTitle: title
                            ),
                            suggestedZones: ATHLTHWorkoutStepCopy.suggestedZones(for: item.block, workoutTitle: title),
                            showMissingHeartRateHint: !configuredMaximumOnly,
                            recipe: normalizedBlocks
                        )

                        // Show the real next step, including a recovery after
                        // an effort. Never synthesize pace or HR targets.
                        if normalizedBlocks.indices.contains(item.index + 1) {
                            let next = normalizedBlocks[item.index + 1]
                            VStack(alignment: .leading, spacing: 9) {
                                Label(tr("Up next", "Neste øktdel"),
                                      systemImage: "arrow.right")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(recipeTint)
                                Text(localizedTitle(next, compact: true))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                                let facts = ATHLTHPlanWorkoutCardPresentation.facts(
                                    for: next, workoutTitle: title
                                )
                                if !facts.isEmpty {
                                    Text(facts.joined(separator: " · "))
                                        .font(.caption)
                                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(15)
                            .background(ATHLTHPlanDesign.selectedSurface,
                                        in: RoundedRectangle(cornerRadius: 17))
                            .padding(.horizontal, 20)
                            .padding(.bottom, 25)
                        }
                    }
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                }
                .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
                .navigationTitle(tr("Step details", "Detaljer for øktdel"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("Done", "Ferdig")) { inspectedCardioStep = nil }
                    }
                }
            }
        }
    }

    private var introduction: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(recipeTint)
                .frame(width: 55, height: 55)
                .background(ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 17))

            VStack(alignment: .leading, spacing: 7) {
                Text(categoryTitle)
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.7)
                    .foregroundStyle(recipeTint)

                Text(title)
                    .font(.system(size: 25, weight: .semibold, design: .serif))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)

                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if !embeddedInDetails && !compactDetailLayout {
                compactModePicker
            }
        }
        .padding(19)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(
            colors: [ATHLTHPlanDesign.surface, ATHLTHPlanDesign.selectedSurface],
            startPoint: .topLeading, endPoint: .bottomTrailing
        ), in: RoundedRectangle(cornerRadius: 24))
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8)
        }
    }

    private var statistics: some View {
        LazyVGrid(columns: [
            GridItem(.flexible(), spacing: 9),
            GridItem(.flexible(), spacing: 9),
            GridItem(.flexible(), spacing: 9)
        ], spacing: 9) {
            metric(
                value: "\(normalizedBlocks.count)",
                label: tr("Steps", "Deler"), icon: "square.stack"
            )
            metric(
                value: difficulty ?? tr("All levels", "Alle nivåer"),
                label: tr("Level", "Nivå"), icon: "figure.strengthtraining.traditional"
            )
            metric(
                value: durationMinutes.map { "~\($0) min" } ?? "—",
                label: tr("Duration", "Varighet"), icon: "clock"
            )
        }
    }

    private func metric(value: String, label: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(recipeTint)
            Text(value)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Text(label)
                .font(.caption2)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
        .padding(13)
        .athlthPlanCard(radius: 19)
    }

    /// Keep the detail switch at the top instead of a full-width row.
    private var compactModePicker: some View {
        Button {
            let disclosure = detailAdvancedMode ?? $advanced
            disclosure.wrappedValue.toggle()
        } label: {
            Label(isAdvanced ? tr("Hide details", "Skjul detaljer") : tr("Show details", "Vis detaljer"),
                  systemImage: isAdvanced ? "chevron.up" : "list.bullet")
                .font(.caption.weight(.semibold))
        }
        .buttonStyle(.plain)
        .tint(recipeTint)
        .accessibilityIdentifier("workout-recipe-details")
    }

    /// A quick understanding of WHAT to do, not 26 individual settings.
    /// Changing to Advanced shows the unchanged original step-by-step recipe.
    private var simpleOutline: some View {
        let items = ATHLTHBasicRunningExerciseOutline.items(for: normalizedBlocks,
            workoutTitle: configuredMaximumOnly ? title : nil,
            maximumBPM: configuredMaximumOnly ? maximumHeartRateBPM : nil,
            includePace: configuredMaximumOnly)
        return VStack(alignment: .leading, spacing: 10) {
            if !items.isEmpty {
                Text(tr("This is your workout", "Dette skal du gjøre"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
            }
            ForEach(items) { item in
                let portion = Array(normalizedBlocks.dropFirst(item.id).prefix(item.representedSteps))
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 11) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(recipeTint)
                            .frame(width: 38, height: 38)
                            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 11))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title).font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            if !item.detail.isEmpty {
                                Text(item.detail).font(.caption)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                        }
                        Spacer(minLength: 4)
                        if let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: portion,
                            defaultActivity: category == "walking" ? .walking : .running) {
                            Text(ATHLTHWorkoutDurationEstimator.conciseDuration(seconds))
                                .font(.caption.monospacedDigit()).foregroundStyle(recipeTint)
                        }
                    }
                    if let first = portion.first, first.groupKind?.isStrengthGroup == true {
                        Divider()
                        ForEach(Array(portion.enumerated()), id: \.offset) { index, block in
                            if !block.isRestOrActiveRecovery || index != portion.count - 1 || (first.groupRounds ?? 1) > 1 ||
                               (first.groupKind != .circuit && first.groupKind != .superset) {
                                let roundRest = block.isRestOrActiveRecovery && index == portion.count - 1 &&
                                    (first.groupKind == .circuit || first.groupKind == .superset)
                                HStack {
                                    Image(systemName: block.isRestOrActiveRecovery ? "pause.circle" : block.kind.systemImage)
                                        .foregroundStyle(recipeTint)
                                    Text(roundRest ? tr("Rest between rounds", "Pause mellom rundene") : block.title)
                                        .font(.caption.weight(.medium))
                                    Spacer()
                                    Text(block.durationSeconds.map { ATHLTHWorkoutDurationEstimator.conciseDuration($0) + block.perSideSuffix } ??
                                         block.repetitions.map { "\($0) reps" + block.perSideSuffix } ?? "")
                                        .font(.caption.monospacedDigit())
                                    if block.kind == .exercise {
                                        Button { selectedExercise = block } label: {
                                            Image(systemName: "info.circle").foregroundStyle(recipeTint)
                                        }.buttonStyle(.plain)
                                    }
                                }
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                            }
                        }
                    } else if let first = portion.first, first.kind == .exercise {
                        Button(tr("Exercise details", "Øvelsesdetaljer")) { selectedExercise = first }
                            .font(.caption.weight(.medium)).foregroundStyle(recipeTint)
                            .buttonStyle(.plain)
                    }
                }
                .padding(12)
                .athlthPlanCard(radius: 17)
            }
        }
    }

    private var expandableOutline: some View {
        let sections = ATHLTHWorkoutPhaseOutline.sections(for: normalizedBlocks)
        return LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(sections) { section in
                phaseDisclosure(section.phase, count: section.indices.count)
                if !collapsedPhases.contains(section.phase) {
                    ForEach(section.indices, id: \.self) { index in
                        recipeStepCard(normalizedBlocks[index], index: index)
                            .padding(.leading, 9)
                    }
                }
            }
        }
    }

    private func phaseDisclosure(
        _ phase: WorkoutPhaseKind, count: Int
    ) -> some View {
        let collapsed = collapsedPhases.contains(phase)
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                if collapsed {
                    collapsedPhases.remove(phase)
                } else {
                    collapsedPhases.insert(phase)
                }
            }
        } label: {
            HStack(spacing: 11) {
                Image(systemName: phase.symbol)
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 30, height: 30)
                    .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(phase.title.uppercased())
                        .font(.caption.weight(.bold))
                        .tracking(1.1)
                    Text(tr("Steps: ", "Øktdeler: ") + "\(count)")
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer()
                Image(systemName: collapsed ? "chevron.down" : "chevron.up")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(recipeTint)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(phase.title)
        .accessibilityValue(tr(collapsed ? "Collapsed" : "Expanded",
                               collapsed ? "Lukket" : "Utvidet"))
        .accessibilityHint(tr("Double tap to show or hide this workout section",
                               "Dobbelttrykk for å vise eller skjule øktdelen"))
    }

    private func recipeStepCard(_ block: WorkoutTemplateBlock, index: Int) -> some View {
        let expanded = expandedStepIndices.contains(index)
        let isRecovery = block.kind == .rest || block.resolvedPhase == .recovery
        // Resolve once per row, not once for the thumbnail, twice for the
        // title and again for the open-library action while scrolling.
        let linkedExercise = block.kind == .exercise
            ? ATHLTHExerciseReferenceResolver.resolve(
                block, in: exerciseLibrary.allExercises
            ) : nil
        let stepTitle: String
        if let linkedExercise {
            stepTitle = exerciseLibrary.localizedExerciseName(linkedExercise)
        } else if block.kind == .exercise {
            stepTitle = ATHLTHLocalization.isNorwegian
                ? ATHLTHExerciseNameLocalization.norwegianName(
                    for: block.exerciseSnapshot?.name ?? block.title
                ) : block.exerciseSnapshot?.name ?? block.title
        } else {
            stepTitle = localizedTitle(block, compact: true)
        }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button {
                    if block.kind == .exercise {
                        // Exercise cards retain their inline details and library link.
                        withAnimation(.easeInOut(duration: 0.18)) {
                            if expanded {
                                expandedStepIndices.remove(index)
                            } else {
                                expandedStepIndices.insert(index)
                            }
                        }
                    } else {
                        let item = IndexedWorkoutStep(
                            index: index,
                            block: ATHLTHZonedLocalization.normalizeLegacyAllOutStep(block)
                        )
                        if let onEditStep {
                            onEditStep(index)
                        } else if onUpdateBlock != nil {
                            editingStep = item
                        } else {
                            inspectedCardioStep = item
                        }
                    }
                } label: {
                    HStack(alignment: .center, spacing: 11) {
                        thumbnail(
                            for: block, compact: isRecovery, match: linkedExercise
                        )
                        VStack(alignment: .leading, spacing: 4) {
                            Text(stepTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            let facts = ATHLTHPlanWorkoutCardPresentation.facts(
                                for: block, workoutTitle: title, maximumBPM: maximumHeartRateBPM
                            )
                            if !facts.isEmpty {
                                Text(facts.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                Text(
                                    (block.kind == .run || block.kind == .rest) &&
                                    block.durationSeconds == nil &&
                                    block.distanceMeters == nil
                                        ? tr("Open-ended · continue manually",
                                             "Åpen øktdel · fortsett manuelt")
                                        : tr("Tap for step details", "Trykk for øktdetaljer")
                                )
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: block.kind == .exercise
                              ? (expanded ? "chevron.up" : "chevron.down")
                              : "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(recipeTint)
                    }
                    .frame(maxWidth: .infinity,
                           minHeight: isRecovery ? 35 : 48,
                           alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(stepTitle)
                .accessibilityHint(block.kind == .exercise
                    ? tr("Double tap to expand exercise details",
                         "Dobbelttrykk for å utvide øvelsesdetaljer")
                    : tr("Double tap to open all step targets",
                         "Dobbelttrykk for å se alle mål for øktdelen"))
                .accessibilityIdentifier("athlth-recipe-step-details-\(index)")

                if block.kind != .exercise {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            if expanded {
                                expandedStepIndices.remove(index)
                            } else {
                                expandedStepIndices.insert(index)
                            }
                        }
                    } label: {
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(recipeTint)
                            .frame(width: isRecovery ? 32 : 38,
                                   height: isRecovery ? 38 : 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tr(
                        expanded ? "Collapse step preview" : "Expand step preview",
                        expanded ? "Lukk forhåndsvisning" : "Utvid forhåndsvisning"
                    ))
                    .accessibilityIdentifier("athlth-recipe-step-expand-\(index)")
                }
            }

            if expanded {
                Divider()
                    .padding(.vertical, 11)

                let details = advancedDetails(for: block)
                if !details.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(details, id: \.self) { detail in
                            Label(detail, systemImage: "checkmark.circle")
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.bottom, 12)
                }
                if isAdvanced, let suggested = ATHLTHWorkoutStepCopy.suggestedZone(
                    for: block, workoutTitle: title
                ) {
                    Label(suggested, systemImage: "heart")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(recipeTint)
                        .padding(.bottom, 12)
                }

                if onUpdateBlock != nil {
                    Button {
                        editingStep = IndexedWorkoutStep(
                            index: index,
                            block: ATHLTHZonedLocalization.normalizeLegacyAllOutStep(block)
                        )
                    } label: {
                        Label(block.kind == .exercise
                                ? tr("Edit sets, weight and targets", "Rediger sett, vekt og mål")
                                : tr("Edit duration and targets", "Rediger varighet og mål"),
                              systemImage: "slider.horizontal.3")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.bordered)
                    .tint(recipeTint)
                }
                // Exercise identity and prescription are separate actions.
                // Always allow opening the normal library exercise card,
                // including from editable scheduled workouts.
                if block.kind == .exercise {
                    Button {
                        selectedExercise = block
                    } label: {
                        Label(
                            linkedExercise != nil
                                ? tr("Open linked library exercise",
                                     "Åpne koblet øvelse i biblioteket")
                                : tr("View exercise information (not linked)",
                                     "Se øvelsesinformasjon (ikke koblet)"),
                            systemImage: linkedExercise != nil
                                ? "checkmark.seal" : "info.circle"
                        )
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(recipeTint)
                    .accessibilityIdentifier("athlth-recipe-open-exercise-detail")
                } else if onUpdateBlock == nil {
                    Button {
                        inspectedCardioStep = IndexedWorkoutStep(
                            index: index,
                            block: ATHLTHZonedLocalization.normalizeLegacyAllOutStep(block)
                        )
                    } label: {
                        Label(tr("View step details", "Se øktdetaljer"),
                              systemImage: "info.circle")
                            .font(.subheadline.weight(.medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(recipeTint)
                }
            }
        }
        .padding(isRecovery ? 9 : 14)
        .athlthPlanCard(radius: isRecovery ? 16 : 19, warm: !isRecovery)
        .overlay(alignment: .leading) {
            if isRecovery {
                RoundedRectangle(cornerRadius: 3)
                    .fill(recipeTint.opacity(0.65))
                    .frame(width: 4)
            }
        }
    }

    @ViewBuilder
    private func thumbnail(
        for block: WorkoutTemplateBlock,
        compact: Bool = false,
        match: ExerciseLibraryEntry?
    ) -> some View {
        if let match {
            ExerciseArtwork(entry: match, size: compact ? 32 : 39)
        } else {
            Image(systemName: blockIcon(block))
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(recipeTint)
                .frame(width: compact ? 32 : 39, height: compact ? 32 : 39)
                .background(ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func localizedTitle(_ block: WorkoutTemplateBlock, compact: Bool) -> String {
        if ATHLTHFreeStrengthRecipePolicy.isFreeStrength(block) {
            return ATHLTHWorkoutNameSuggestion.displayStepTitle(block)
        }
        guard block.kind == .exercise else {
            return ATHLTHWorkoutStepCopy.title(
                for: block, workoutTitle: title, compact: compact
            )
        }
        if let match = ATHLTHExerciseReferenceResolver.resolve(
            block, in: exerciseLibrary.allExercises
        ) {
            return exerciseLibrary.localizedExerciseName(match)
        }
        if ATHLTHLocalization.isNorwegian {
            return ATHLTHExerciseNameLocalization.norwegianName(
                for: block.exerciseSnapshot?.name ?? block.title
            )
        }
        return block.exerciseSnapshot?.name ?? block.title
    }

    private func blockIcon(_ block: WorkoutTemplateBlock) -> String {
        if block.resolvedPhase == .recovery { return "pause.fill" }
        if block.kind == .run && block.cardioActivity == .walking { return "figure.walk" }
        return block.kind.systemImage
    }

    private func advancedDetails(for block: WorkoutTemplateBlock) -> [String] {
        let block = ATHLTHZonedLocalization.normalizeLegacyAllOutStep(block)
        var result: [String] = []
        if let sets = block.setCount, sets > 0, block.kind == .exercise {
            result.append("\(sets) " + tr("sets", "sett"))
        }
        if let rest = block.restBetweenSetsSeconds, rest > 0 {
            result.append(tr("Rest between sets: ", "Pause mellom sett: ") +
                          "\(Int(rest)) " + tr("sec", "sek"))
        }
        if let level = block.targetResistanceLevel {
            result.append(tr("Resistance: ", "Motstand: ") + "\(level)/10")
        }
        if let weight = block.targetWeightKilograms, weight > 0 {
            result.append(tr("Target load: ", "Målvekt: ") + "\(weight) kg")
        }
        if let pace = block.targetPaceSecondsPerKilometer, pace.isFinite, (1...3600).contains(pace) {
            let treadmill = block.isIndoor == true && block.treadmillInclinePercent != nil
            let seconds = Int(pace.rounded())
            result.append(treadmill
                ? tr("Target speed: ", "Målfart: ") + String(format: ATHLTHLocalization.choose(english: "%.1f km/h", norwegian: "%.1f km/t"), 3600 / pace)
                : tr("Target pace: ", "Måltempo: ") + String(format: "%d:%02d min/km", seconds / 60, seconds % 60))
        }
        if let group = block.groupKind {
            let rounds = block.groupRounds.map { "\($0) × " } ?? ""
            result.append(rounds + group.title)
        }
        if let load = block.loadNote, !load.isEmpty {
            result.append(load)
        }
        if let notes = block.notes, !notes.isEmpty {
            result.append(notes)
        }
        return result
    }
}

private struct IndexedWorkoutStep: Identifiable {
    let index: Int
    let block: WorkoutTemplateBlock
    var id: Int { index }
}

private struct ATHLTHWorkoutStepEditor: View {
    @Environment(\.dismiss) private var dismiss
    let block: WorkoutTemplateBlock
    let workoutTitle: String
    let workoutCategory: String
    let onSave: (WorkoutTemplateBlock) -> Void
    @State private var draft: WorkoutTemplateBlock
    @State private var showAdditionalTargets = false
    @State private var showingSpotifySongPicker = false

    init(
        block: WorkoutTemplateBlock,
        workoutTitle: String,
        workoutCategory: String,
        onSave: @escaping (WorkoutTemplateBlock) -> Void
    ) {
        self.block = block
        self.workoutTitle = workoutTitle
        self.workoutCategory = workoutCategory
        self.onSave = onSave
        _draft = State(initialValue:
            ATHLTHZonedLocalization.normalizeLegacyAllOutStep(block)
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(workoutCategory)
                            .font(.caption2.weight(.bold))
                            .tracking(1)
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        Text(workoutTitle)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(ATHLTHLocalization.choose(
                            english: "Edit this segment only",
                            norwegian: "Endringer gjelder denne øktdelen"
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .padding(.vertical, 7)
                    .accessibilityIdentifier("athlth-edit-step-workout-header")
                }
                Section(ATHLTHLocalization.choose(english: "Step", norwegian: "Øktdel")) {
                    TextField(ATHLTHLocalization.choose(english: "Name", norwegian: "Navn"),
                              text: $draft.title)
                    HStack {
                        Text(ATHLTHLocalization.choose(english: "Duration (sec)", norwegian: "Varighet (sek)"))
                        Spacer()
                        TextField("—", value: $draft.durationSeconds, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text(ATHLTHLocalization.choose(
                            english: "Distance (metres)", norwegian: "Distanse (meter)"
                        ))
                        Spacer()
                        TextField("—", value: $draft.distanceMeters, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    if let seconds = draft.durationSeconds, seconds > 0 {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Workout segment: ",
                                norwegian: "Deløkt: "
                            ) + ATHLTHWorkoutStepCopy.duration(seconds),
                            systemImage: "timer"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                    }
                    if draft.durationSeconds == nil &&
                       draft.distanceMeters == nil &&
                       (draft.kind == .run || draft.kind == .rest) {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Open-ended: use Next to finish this step.",
                                norwegian: "Åpen øktdel: bruk Neste for å avslutte delen."
                            ),
                            systemImage: "hand.tap"
                        )
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
                Section(ATHLTHLocalization.choose(english: "Targets", norwegian: "Mål")) {
                    HStack {
                        Text(ATHLTHLocalization.choose(english: "Pace (sec/km)", norwegian: "Tempo (sek/km)"))
                        Spacer()
                        TextField("—", value: $draft.targetPaceSecondsPerKilometer, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    Picker(
                        ATHLTHLocalization.choose(
                            english: "Target HR zone", norwegian: "Målpulssone"
                        ),
                        selection: Binding<Int?>(
                            get: { draft.targetHeartRateZone },
                            set: { selected in
                                draft.targetHeartRateZone = selected
                                // A personal override must not retain the
                                // source's older percentage interval/label.
                                // Otherwise the UI and Watch may disagree.
                                draft.sourceIntensityZoneLabel = nil
                                draft.targetHeartRatePercentMin = nil
                                draft.targetHeartRatePercentMax = nil
                            }
                        )
                    ) {
                        Text(ATHLTHLocalization.choose(
                            english: "No target", norwegian: "Ingen målsone"
                        ))
                        .tag(nil as Int?)
                        ForEach(1...5, id: \.self) { zone in
                            Text("Z\(zone)").tag(zone as Int?)
                        }
                    }
                    if let originalZone = ATHLTHWorkoutStepTargetSummary
                        .zoneLabel(for: draft),
                       draft.sourceIntensityZoneLabel != nil {
                        Text(ATHLTHLocalization.choose(
                            english: "Original prescription: ", norwegian: "Planlagt fra biblioteket: "
                        ) + originalZone)
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    if draft.kind == .run && draft.isIndoor == true {
                        HStack {
                            Text(ATHLTHLocalization.choose(
                                english: "Speed (km/h)", norwegian: "Fart (km/t)"
                            ))
                            Spacer()
                            TextField("—", value: Binding<Double?>(
                                get: {
                                    guard let pace = draft.targetPaceSecondsPerKilometer,
                                          pace.isFinite, pace > 0 else { return nil }
                                    return 3_600 / pace
                                },
                                set: { speed in
                                    if let speed, speed.isFinite, speed > 0 {
                                        draft.targetPaceSecondsPerKilometer = 3_600 / speed
                                    } else {
                                        draft.targetPaceSecondsPerKilometer = nil
                                    }
                                }
                            ), format: .number.precision(.fractionLength(1)))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        }
                        HStack {
                            Text(ATHLTHLocalization.choose(
                                english: "Treadmill incline (%)",
                                norwegian: "Stigning på tredemølle (%)"
                            ))
                            Spacer()
                            TextField("—", value: Binding<Double?>(
                                get: { draft.treadmillInclinePercent },
                                set: { incline in
                                    draft.treadmillInclinePercent = incline
                                    if incline != nil { draft.isIndoor = true }
                                }
                            ), format: .number.precision(.fractionLength(1)))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                        }
                    }
                    if draft.kind == .exercise {
                        HStack {
                            Text(ATHLTHLocalization.choose(
                                english: "Sets", norwegian: "Sett"
                            ))
                            Spacer()
                            TextField("—", value: $draft.setCount, format: .number)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                        }
                        HStack {
                            Text(ATHLTHLocalization.choose(
                                english: "Repetitions", norwegian: "Repetisjoner"
                            ))
                            Spacer()
                            TextField("—", value: $draft.repetitions, format: .number)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                        }
                        if draft.exerciseSnapshot?.defaultStrengthLoadKind == .resistanceLevel {
                            Stepper(value: Binding(
                                get: { draft.targetResistanceLevel ?? 5 },
                                set: { draft.targetResistanceLevel = $0; draft.targetWeightKilograms = nil }
                            ), in: 1...10) {
                                Text(ATHLTHLocalization.choose(english: "Resistance", norwegian: "Motstand") + " · \(draft.targetResistanceLevel ?? 5)/10")
                            }
                        } else {
                            HStack {
                                Text(ATHLTHLocalization.choose(
                                    english: "Personal weight (kg)",
                                    norwegian: "Personlig vekt (kg)"
                                ))
                                Spacer()
                                TextField("—", value: $draft.targetWeightKilograms, format: .number)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                            }
                        }
                    }
                    if draft.kind == .exercise || draft.kind == .run {
                        HStack {
                            Text(ATHLTHLocalization.choose(
                                english: "Target effort (RPE 1–10)",
                                norwegian: "Målintensitet (RPE 1–10)"
                            ))
                            Spacer()
                            TextField("—", value: $draft.targetEffortRPE, format: .number)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    DisclosureGroup(
                        ATHLTHLocalization.choose(
                            english: "More structured targets",
                            norwegian: "Flere egne datafelt"
                        ),
                        isExpanded: $showAdditionalTargets
                    ) {
                        VStack(alignment: .leading, spacing: 12) {
                            if draft.kind == .exercise {
                                HStack {
                                    Text(ATHLTHLocalization.choose(
                                        english: "Maximum repetitions",
                                        norwegian: "Maks repetisjoner"))
                                    Spacer()
                                    TextField("—", value: $draft.targetRepetitionsMaximum,
                                              format: .number)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.trailing)
                                }
                                HStack {
                                    Text("RIR")
                                    Spacer()
                                    TextField("—", value: $draft.targetRepsInReserve,
                                              format: .number)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.trailing)
                                }
                                TextField(
                                    ATHLTHLocalization.choose(
                                        english: "Movement tempo", norwegian: "Bevegelsestempo"),
                                    text: Binding(
                                        get: { draft.targetMovementTempo ?? "" },
                                        set: { draft.targetMovementTempo = $0.isEmpty ? nil : $0 }
                                    )
                                )
                            }
                            if draft.kind == .run || draft.kind == .note {
                                HStack {
                                    Text("VMA (%)")
                                    Spacer()
                                    TextField("—", value: $draft.targetVMAPercent,
                                              format: .number)
                                        .keyboardType(.decimalPad)
                                        .multilineTextAlignment(.trailing)
                                }
                                HStack {
                                    Text(ATHLTHLocalization.choose(
                                        english: "Elevation gain (m)",
                                        norwegian: "Høydemeter (m)"))
                                    Spacer()
                                    TextField("—", value: $draft.targetElevationGainMeters,
                                              format: .number)
                                        .keyboardType(.decimalPad)
                                        .multilineTextAlignment(.trailing)
                                }
                                HStack {
                                    Text(ATHLTHLocalization.choose(
                                        english: "Outdoor gradient (%)",
                                        norwegian: "Stigning ute (%)"))
                                    Spacer()
                                    TextField("—", value: $draft.targetGradientPercent,
                                              format: .number)
                                        .keyboardType(.decimalPad)
                                        .multilineTextAlignment(.trailing)
                                }
                                TextField(
                                    ATHLTHLocalization.choose(
                                        english: "Intensity type", norwegian: "Intensitetstype"),
                                    text: Binding(
                                        get: { draft.targetIntensityType ?? "" },
                                        set: { draft.targetIntensityType = $0.isEmpty ? nil : $0 }
                                    )
                                )
                                TextField(
                                    ATHLTHLocalization.choose(
                                        english: "Terrain type", norwegian: "Terrengtype"),
                                    text: Binding(
                                        get: { draft.targetTerrainType ?? "" },
                                        set: { draft.targetTerrainType = $0.isEmpty ? nil : $0 }
                                    )
                                )
                            }
                        }
                        .font(.subheadline)
                    }
                    .accessibilityIdentifier("athlth-step-structured-advanced-targets")

                    HStack {
                        Text(ATHLTHLocalization.choose(english: "Rest (sec)", norwegian: "Pause (sek)"))
                        Spacer()
                        TextField("—", value: $draft.restBetweenSetsSeconds, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                }
                Section("Spotify") {
                    Button {
                        showingSpotifySongPicker = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "music.note")
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(draft.spotifyTrack?.title ??
                                    ATHLTHLocalization.choose(
                                        english: "Choose song for this segment",
                                        norwegian: "Velg sang for denne øktdelen"
                                    ))
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                                if let artist = draft.spotifyTrack?.artist,
                                   !artist.isEmpty {
                                    Text(artist)
                                        .font(.caption)
                                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                        }
                    }
                    .buttonStyle(.plain)
                    if draft.spotifyTrack != nil {
                        Button(
                            ATHLTHLocalization.choose(
                                english: "Remove song", norwegian: "Fjern sang"
                            ),
                            role: .destructive
                        ) {
                            draft.spotifyTrack = nil
                        }
                    }
                    Text(ATHLTHLocalization.choose(
                        english: "Optional. Spotify is requested on iPhone when this part starts; the training timer never waits for music.",
                        norwegian: "Valgfritt. Spotify forsøkes startet på iPhone når delen begynner. Treningstimeren venter aldri på musikken."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Section(ATHLTHLocalization.choose(
                    english: "Workout instructions", norwegian: "Instruksjoner"
                )) {
                    TextEditor(text: Binding(
                        get: { draft.notes ?? "" },
                        set: { draft.notes = $0.isEmpty ? nil : $0 }
                    ))
                    .frame(minHeight: 88)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Instructions and notes",
                        norwegian: "Instruksjoner og notater"
                    ))
                }
            }
            .navigationTitle(ATHLTHLocalization.choose(english: "Edit step", norwegian: "Rediger øktdel"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Save", norwegian: "Lagre")) {
                        onSave(draft)
                        dismiss()
                    }
                    .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              (draft.durationSeconds ?? 0) < 0 ||
                              (draft.distanceMeters.map { !$0.isFinite || $0 < 0 } ?? false) ||
                              (draft.restBetweenSetsSeconds ?? 0) < 0 ||
                              (draft.targetPaceSecondsPerKilometer ?? 0) < 0 ||
                              (draft.treadmillInclinePercent.map {
                                  !$0.isFinite || !(0...20).contains($0)
                              } ?? false) ||
                              (draft.targetWeightKilograms.map { !$0.isFinite || $0 < 0 } ?? false) ||
                              (draft.targetResistanceLevel.map { !(1...10).contains($0) } ?? false) ||
                              (draft.setCount.map { !(1...100).contains($0) } ?? false) ||
                              (draft.repetitions.map { !(1...1000).contains($0) } ?? false) ||
                              (draft.targetEffortRPE.map { !(1...10).contains($0) } ?? false) ||
                              (draft.targetHeartRateZone != nil &&
                               !(1...5).contains(draft.targetHeartRateZone!)))
                }
            }
            .sheet(isPresented: $showingSpotifySongPicker) {
                ATHLTHSpotifyIntervalTrackPicker(selection: $draft.spotifyTrack)
            }
        }
    }
}

/// Convert an existing detailed running prescription into the same read-only
/// timeline as a structured workout. All reps and recovery overrides survive.
extension RunningWorkoutTemplate {
    var recipePreviewBlocks: [WorkoutTemplateBlock] {
        var steps: [WorkoutTemplateBlock] = []
        for block in blocks {
            let phase: WorkoutPhaseKind
            switch block.kind {
            case .warmup: phase = .warmup
            case .cooldown: phase = .cooldown
            case .recovery: phase = .recovery
            case .work, .steady: phase = .main
            }

            for repetition in 1...min(max(block.repetitions, 1), 60) {
                let work = block.resolvedWork(at: repetition)
                let label = block.repetitions > 1
                    ? "\(block.title) · \(repetition)/\(block.repetitions)"
                    : block.title
                var effort = previewStep(
                    title: label, target: work, phase: phase,
                    notes: block.override(for: repetition)?.notes ?? block.notes,
                    sequence: steps.count + 1
                )
                if phase == .recovery {
                    ATHLTHUnifiedWorkout.applyRecoveryActivity(recoveryActivity(for: work, in: block), to: &effort)
                }
                steps.append(effort)
                if let recovery = block.resolvedRecovery(after: repetition) {
                    var rest = previewStep(
                        title: ATHLTHLocalization.choose(
                            english: "Recovery", norwegian: "Pause"
                        ),
                        target: recovery, phase: .recovery, notes: nil,
                        sequence: steps.count + 1
                    )
                    ATHLTHUnifiedWorkout.applyRecoveryActivity(recoveryActivity(for: recovery, in: block), to: &rest)
                    steps.append(rest)
                }
            }
        }
        return steps
    }

    private func previewStep(
        title: String, target: RunningStepTarget, phase: WorkoutPhaseKind,
        notes: String?, sequence: Int
    ) -> WorkoutTemplateBlock {
        // The running recipe already carries an RPE prescription. Keep it
        // visible in the read-only detail sheet instead of showing duration
        // alone. ATHLTH's integer RPE field can represent whole values;
        // retain fractional source ratings as an exact text target.
        let sourceRPE = target.intensity.kind == .rpe ? target.intensity.rpe : nil
        let wholeRPE = sourceRPE.flatMap { value -> Int? in
            guard value.isFinite, (1...10).contains(value),
                  value.rounded() == value else { return nil }
            return Int(value)
        }
        let fractionalRPE = sourceRPE.flatMap { value -> String? in
            guard value.isFinite, (1...10).contains(value),
                  value.rounded() != value else { return nil }
            return String(format: "RPE %g", value)
        }
        var preview = WorkoutTemplateBlock(
            sequence: sequence, kind: .run, title: title,
            exerciseSlug: nil, distanceMeters: target.distanceMeters,
            repetitions: nil, durationSeconds: target.durationSeconds,
            targetWeightKilograms: nil, loadNote: nil, notes: notes,
            phase: phase,
            targetPaceSecondsPerKilometer:
                target.intensity.kind == .pace
                    ? target.intensity.paceMinSecondsPerKilometer : nil,
            targetHeartRateZone: target.intensity.heartRateZone,
            targetIntensityType: fractionalRPE,
            targetEffortRPE: wholeRPE
        )
        preview.cardioActivity = .running
        if let environment = launchRunEnvironment {
            preview.isIndoor = environment != .outdoor
            preview.treadmillInclinePercent = environment == .treadmill
                ? (target.treadmillInclinePercent ?? 0) : nil
        } else if let incline = target.treadmillInclinePercent {
            preview.isIndoor = true
            preview.treadmillInclinePercent = incline
        }
        return preview
    }
}
