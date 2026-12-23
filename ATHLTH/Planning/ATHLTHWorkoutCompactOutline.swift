import SwiftUI

/// Read-only projection of the executable recipe. Never changes workouts,
/// group rounds, recoveries, exercise identities, or personal target storage.
enum ATHLTHWorkoutCompactOutline {
    enum Kind: Equatable {
        case warmup, work, recovery, cooldown
    }

    struct Row: Identifiable {
        let id: Int
        let kind: Kind
        let title: String
        let blocks: [WorkoutTemplateBlock]
        let effortIndex: Int?
        let effortTotal: Int

        /// The first real effort anchors the visible Hoveddel group heading.
        /// Recovery blocks never create additional main-section headings.
        var beginsMainSection: Bool {
            kind == .work && effortIndex == 1
        }

        var estimatedSeconds: TimeInterval? {
            guard !blocks.isEmpty,
                  blocks.allSatisfy({ ($0.durationSeconds ?? 0) > 0 }) else {
                return nil
            }
            return blocks.compactMap(\.durationSeconds).reduce(0, +)
        }
    }

    private struct Group {
        var kind: Kind
        var blocks: [WorkoutTemplateBlock]
    }

    static func rows(for source: [WorkoutTemplateBlock]) -> [Row] {
        // A group with four rounds has four real efforts, not one source
        // block. Pauses belong to the preceding effort, never to drag count.
        let executable = source.expandedForExecution()
        var groups: [Group] = []

        for block in executable {
            let kind: Kind
            if block.kind == .rest || block.resolvedPhase == .recovery {
                kind = .recovery
            } else {
                switch block.resolvedPhase {
                case .warmup: kind = .warmup
                case .main: kind = .work
                case .cooldown: kind = .cooldown
                case .recovery: kind = .recovery
                }
            }

            if let last = groups.indices.last {
                if (kind == .warmup || kind == .cooldown) &&
                   groups[last].kind == kind {
                    groups[last].blocks.append(block)
                    continue
                }
                if kind == .recovery &&
                   groups[last].kind != .recovery {
                    // Keep the exact recovery beside its preceding workout
                    // section without counting it as a new drag.
                    groups[last].blocks.append(block)
                    continue
                }
            }
            groups.append(Group(kind: kind, blocks: [block]))
        }

        let totalEfforts = groups.filter { $0.kind == .work }.count
        var effort = 0
        return groups.enumerated().map { index, group in
            let title: String
            let effortIndex: Int?
            switch group.kind {
            case .warmup:
                title = ATHLTHLocalization.choose(
                    english: "Warm-up", norwegian: "Oppvarming")
                effortIndex = nil
            case .work:
                effort += 1
                title = ATHLTHLocalization.choose(
                    english: "Part \(effort)", norwegian: "Deløkt \(effort)")
                effortIndex = effort
            case .recovery:
                title = ATHLTHLocalization.choose(
                    english: "Recovery", norwegian: "Pause")
                effortIndex = nil
            case .cooldown:
                title = ATHLTHLocalization.choose(
                    english: "Cool-down", norwegian: "Avslutning")
                effortIndex = nil
            }
            return Row(id: index, kind: group.kind, title: title,
                       blocks: group.blocks, effortIndex: effortIndex,
                       effortTotal: totalEfforts)
        }
    }

    /// Show only explicit main-effort prescriptions. Do not mistake the
    /// recovery's Z1 for the target of a Z5 interval, or invent a zone.
    static func headlineZone(for blocks: [WorkoutTemplateBlock]) -> String? {
        var zones: Set<Int> = []
        for block in blocks where block.resolvedPhase == .main &&
            block.kind != .rest {
            if let target = block.targetHeartRateZone, (1...5).contains(target) {
                zones.insert(target)
            } else if let label = block.sourceIntensityZoneLabel {
                // Legacy imported labels are often "Z5" or "Z5 (90–100%)".
                let characters = Array(label.uppercased())
                for i in characters.indices where characters[i] == "Z" {
                    let next = characters.index(after: i)
                    if next < characters.endIndex,
                       let digit = characters[next].wholeNumberValue,
                       (1...5).contains(digit) {
                        zones.insert(digit)
                    }
                }
            }
        }
        guard !zones.isEmpty else { return nil }
        let ordered = zones.sorted().map { "Z\($0)" }.joined(separator: ", ")
        return ATHLTHLocalization.choose(
            english: zones.count == 1 ? "HR zone \(ordered)" : "HR zones \(ordered)",
            norwegian: zones.count == 1 ? "Pulssone \(ordered)" : "Pulssoner \(ordered)"
        )
    }

    /// Percent-of-max is displayed only if all prescribed main efforts agree.
    static func headlineHeartRatePercent(for blocks: [WorkoutTemplateBlock]) -> String? {
        let efforts = blocks.filter { $0.resolvedPhase == .main && $0.kind != .rest }
        guard let first = efforts.first,
              let low = first.targetHeartRatePercentMin,
              let high = first.targetHeartRatePercentMax,
              low.isFinite, high.isFinite, low >= 0, high <= 100, high >= low,
              efforts.allSatisfy({
                  $0.targetHeartRatePercentMin == low &&
                  $0.targetHeartRatePercentMax == high
              }) else { return nil }
        return "\(Int(low.rounded()))–\(Int(high.rounded())) % " +
            ATHLTHLocalization.choose(english: "HR max", norwegian: "makspuls")
    }

    static func timeText(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let minutes = total / 60
        let remainder = total % 60
        if minutes == 0 { return "\(total) s" }
        if remainder == 0 { return "\(minutes) min" }
        return "\(minutes) min \(remainder) s"
    }
}


/// Overview-only projection: a stored format is always a single card,
/// even when its last effort or varied targets break a legacy repeat pattern.
enum ATHLTHBasicFormatProjection {
    struct Item: Identifiable {
        let id: Int
        let representedSteps: Int
        let title: String
        let detail: String
        let symbol: String
        // Keep source offsets for mutations; visual identity follows the
        // authored step rather than the position in the array.
        let stableID: UUID
        let previewLines: [String]

        /// The single subtitle of a format row. Strength formats also name
        /// their exercises; interval efforts are shown when it is opened.
        func formatSubtitle(_ kind: WorkoutBlockGroupKind) -> String {
            (kind.isStrengthGroup ? [detail] + previewLines : [detail])
                .filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }

    struct CacheKey: Equatable {
        let blocks: [WorkoutTemplateBlock]
        let editorIDs: [UUID]
        let norwegian: Bool
        let locale: String

        init(blocks: [WorkoutTemplateBlock]) {
            self.blocks = blocks
            // Recipe equality deliberately excludes editorDragID.
            editorIDs = blocks.map(\.editorDragID)
            norwegian = ATHLTHLocalization.isNorwegian
            locale = Locale.current.identifier
        }
    }

    static func items(for blocks: [WorkoutTemplateBlock]) -> [Item] {
        let legacy = ATHLTHBasicRunningExerciseOutline.items(for: blocks)
        let byStart = Dictionary(legacy.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [Item] = []
        var index = 0
        while index < blocks.count {
            let block = blocks[index]
            let original = byStart[index]
            if let group = block.groupID, let kind = block.groupKind {
                let count = blocks.dropFirst(index).prefix { $0.groupID == group && $0.groupKind == kind }.count
                let members = Array(blocks[index..<(index + count)])
                let summary = Summary(kind: kind, members: members)
                result.append(Item(id: index, representedSteps: count, title: summary.title,
                                   detail: summary.detail, symbol: kind.symbol,
                                   stableID: block.editorDragID, previewLines: summary.lines))
                index += count
            } else if block.kind == .exercise, block.setCount != nil {
                // A native parent already owns its sets and between-set rest.
                // Keep external recovery as a separate row; never prefix the
                // exercise name with a repetition multiplier.
                result.append(Item(id: index, representedSteps: 1,
                    title: ATHLTHWorkoutNameSuggestion.displayStepTitle(block),
                    detail: block.targetText ?? "",
                    symbol: block.kind.systemImage, stableID: block.editorDragID, previewLines: []))
                index += 1
            } else {
                let available = blocks.dropFirst(index).prefix { $0.groupID == nil }.count
                let count = max(1, min(original?.representedSteps ?? 1, available))
                result.append(Item(id: index, representedSteps: count,
                                   title: original?.title ?? block.title,
                                   detail: original?.detail ?? block.targetText ?? "",
                                   symbol: original?.symbol ?? block.kind.systemImage,
                                   stableID: block.editorDragID, previewLines: []))
                index += count
            }
        }
        return result
    }

    struct Summary {
        let title: String
        let detail: String
        let lines: [String]

        init(kind: WorkoutBlockGroupKind, members: [WorkoutTemplateBlock]) {
            func tr(_ en: String, _ no: String) -> String {
                ATHLTHLocalization.choose(english: en, norwegian: no)
            }
            func duration(_ seconds: Double) -> String {
                ATHLTHWorkoutDurationEstimator.conciseDuration(seconds)
            }
            if kind == .intervals {
                let execution = members.expandedForExecution()
                let efforts = execution.filter { $0.kind == .run && !$0.isActiveRecovery }
                let pauses = execution.filter(\.isRestOrActiveRecovery)
                if let seconds = efforts.first?.durationSeconds, !efforts.isEmpty,
                   efforts.allSatisfy({ $0.durationSeconds == seconds }) {
                    title = "\(efforts.count) × " + duration(seconds) + " " + tr("intervals", "intervall")
                } else if let meters = efforts.first?.distanceMeters, !efforts.isEmpty,
                          efforts.allSatisfy({ $0.distanceMeters == meters && $0.durationSeconds == nil }) {
                    title = "\(efforts.count) × " + ATHLTHPlannedRunStepEditor.readOnlyRouteDistance(meters)
                } else {
                    title = kind.title
                }
                var parts = ["\(efforts.count) " + tr("efforts", "drag"), "\(pauses.count) " + tr("recoveries", "pauser")]
                if let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: members) { parts.append(duration(seconds)) }
                detail = parts.joined(separator: " · ")
                func activity(_ step: WorkoutTemplateBlock) -> String {
                    if step.isRestOrActiveRecovery && !step.isActiveRecovery { return tr("Rest", "Pause uten bevegelse") }
                    let treadmill = step.treadmillInclinePercent != nil || ATHLTHRunningLibraryExerciseAdapter.isTreadmill(step)
                    if step.isActiveRecovery && !treadmill && step.cardioActivity != .walking { return tr("Easy jog", "Rolig jogg") }
                    return (treadmill ? ATHLTHCardioChoice.treadmill : .ordinary).title(walking: step.cardioActivity == .walking)
                }
                func line(_ steps: [WorkoutTemplateBlock], label: String) -> String? {
                    guard let first = steps.first else { return nil }
                    let names = steps.map(activity)
                    let name = names.allSatisfy { $0 == names.first } ? activity(first) : tr("Varied activity", "Variert aktivitet")
                    var values = [label + ": " + name]
                    if let seconds = first.durationSeconds, steps.allSatisfy({ $0.durationSeconds == seconds }) {
                        values.append(duration(seconds))
                    } else if let meters = first.distanceMeters, steps.allSatisfy({ $0.distanceMeters == meters && $0.durationSeconds == nil }) {
                        values.append(ATHLTHPlannedRunStepEditor.readOnlyRouteDistance(meters))
                    } else if steps.count > 1 {
                        values.append(tr("Varied targets", "Varierte mål"))
                    }
                    return values.joined(separator: " · ")
                }
                lines = [line(efforts, label: tr("Effort", "Drag")), line(pauses, label: tr("Recovery", "Pause"))].compactMap { $0 }
            } else {
                let stations = members.filter { !$0.isRestOrActiveRecovery }
                let rounds = members.first?.groupRounds ?? 1
                title = kind.title
                var parts = ["\(stations.count) " + (kind == .dropSet ? tr("stages", "vekttrinn") : tr("exercises", "øvelser"))]
                switch kind {
                case .amrap: parts.append(duration(members.first?.groupClockSeconds ?? 720))
                case .emom:
                    parts.append("\(rounds) " + tr("cycles", "sykluser"))
                    parts.append(duration(members.first?.groupClockSeconds ?? 60) + tr("/station", "/stasjon"))
                case .dropSet: break
                default:
                    parts.append("\(rounds) " + tr("rounds", "runder"))
                    if rounds > 1, let rest = members.last, rest.isRestOrActiveRecovery,
                       let seconds = rest.durationSeconds {
                        parts.append(tr("Rest ", "Pause ") + duration(seconds))
                    }
                }
                detail = parts.joined(separator: " · ")
                lines = stations.map { station in
                    let name = ATHLTHWorkoutSelectionOverview.baseExerciseTitle(station)
                    if kind == .dropSet {
                        let targets = [station.targetWeightKilograms.map { "\($0.formatted(.number.precision(.fractionLength(0...1)))) kg" },
                                       station.repetitions.map { "\($0) reps" }].compactMap { $0 }
                        return ([name] + targets).joined(separator: " · ")
                    }
                    return name
                }
            }
        }
    }
}

/// A collapsed format is a preview, not a second exercise list.
struct ATHLTHBasicFormatNames: View {
    let lines: [String]
    @State private var candidateMemo = ATHLTHProjectionMemo<[String], [(text: String, remaining: Int)]>()

    /// Longest complete prefix first. Keep the hidden count accurate for
    /// each candidate, including the space occupied by the count itself.
    static func previewCandidates(_ lines: [String]) -> [(text: String, remaining: Int)] {
        let names = lines.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return (0..<names.count).reversed().map { index in
            let visible = index + 1
            return (names.prefix(visible).joined(separator: " · "), names.count - visible)
        }
    }

    static func preview(_ lines: [String]) -> (text: String, remaining: Int) {
        previewCandidates(lines).first ?? ("", 0)
    }

    var body: some View {
        let candidates = candidateMemo.value(for: lines) { Self.previewCandidates(lines) }
        if let fallback = candidates.last {
            ViewThatFits(in: .horizontal) {
                ForEach(0..<max(0, candidates.count - 1), id: \.self) { index in
                    summaryRow(candidates[index], allowsTruncation: false)
                }
                // The first name alone may still exceed a very narrow
                // screen or accessibility text size. Only then truncate.
                summaryRow(fallback, allowsTruncation: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .font(.caption2)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(lines.joined(separator: ", "))
        }
    }

    private func summaryRow(_ summary: (text: String, remaining: Int), allowsTruncation: Bool) -> some View {
        HStack(spacing: 6) {
            Text(summary.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .fixedSize(horizontal: !allowsTruncation, vertical: false)
                .frame(maxWidth: .infinity, alignment: .leading)
            if summary.remaining > 0 {
                Text("+\(summary.remaining)")
                    .monospacedDigit()
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }
}

/// Read-only association of explicit preparation blocks with the first
/// unambiguous conventional main movement. Never changes execution order.
enum ATHLTHCoachPreparationProjection {
    static func byMainIndex(_ blocks: [WorkoutTemplateBlock]) -> [Int: [Int]] {
        var result: [Int: [Int]] = [:]
        let work = Dictionary(grouping: blocks.indices.filter {
            let b = blocks[$0]
            return b.kind == .exercise && b.resolvedPhase == .main && b.groupID == nil && b.exerciseID != nil
        }, by: { blocks[$0].exerciseID })
        for index in blocks.indices {
            let b = blocks[index]
            guard b.kind == .exercise, b.resolvedPhase == .warmup, b.groupID == nil,
                  b.durationSeconds == nil, (b.repetitions ?? 0) > 0,
                  let id = b.exerciseID, let candidates = work[id],
                  candidates.count == 1, let main = candidates.first, index < main else { continue }
            result[main, default: []].append(index)
        }
        return result
    }

    /// Only a contiguous preparation immediately before its work can be
    /// folded into that card without misrepresenting the execution order.
    static func inlineIndices(_ associations: [Int: [Int]]) -> Set<Int> {
        Set(associations.flatMap { main, indices in
            indices == Array((main - indices.count)..<main) ? indices : []
        })
    }
}

/// Shared read-only workout overview. The stored exercise names and targets
/// are visible in Simple form; a tap opens the executable details.
struct ATHLTHWorkoutCompactOutlineView: View {
    let blocks: [WorkoutTemplateBlock]
    let isRunning: Bool
    var showsExerciseArtwork = false
    var opensLibraryExerciseDetails = false
    var previewRoutes: [TrainingRoute] = []
    var showsPhaseLabels = false
    var showsCoachWeightSuggestions = false
    var keepsPreparationSeparate = false
    var showsOverviewHeading = true
    var expandsStrengthSetsInline = false
    var changedStepIndices: Set<Int> = []

    private struct ExerciseSelection: Identifiable {
        let id = UUID()
        let block: WorkoutTemplateBlock
    }

    @State private var inspectedGroupExercise: ExerciseSelection?

    @State private var inspectedItem: ATHLTHBasicFormatProjection.Item?
    @State private var expandedFormats: Set<UUID> = []
    @State private var expandedStrengthItems: Set<Int> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var outlineMemo = ATHLTHProjectionMemo<ATHLTHBasicFormatProjection.CacheKey, [ATHLTHBasicFormatProjection.Item]>()

    private var ink: Color { ATHLTHPlanDesign.ink }
    private var muted: Color { ATHLTHPlanDesign.secondaryInk }
    private var tint: Color { ATHLTHPlanDesign.accentInk }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        let key = ATHLTHBasicFormatProjection.CacheKey(blocks: blocks)
        let items = outlineMemo.value(for: key) {
            ATHLTHBasicFormatProjection.items(for: key.blocks)
        }
        let preparations = showsCoachWeightSuggestions && !keepsPreparationSeparate
            ? ATHLTHCoachPreparationProjection.byMainIndex(blocks) : [:]
        let inlineIndices = ATHLTHCoachPreparationProjection.inlineIndices(preparations)
        let visibleItems = items.filter { !inlineIndices.contains($0.id) }
        let phaseStarts = Self.visiblePhaseStarts(blocks: blocks, inlineIndices: inlineIndices)
        VStack(alignment: .leading, spacing: 12) {
            if showsOverviewHeading {
                Text(tr("WORKOUT OVERVIEW", "ØKTOVERSIKT"))
                    .font(.caption2.weight(.semibold))
                    .tracking(1.1)
                    .foregroundStyle(muted)
            }

            if items.isEmpty {
                Text(tr("No detailed workout steps are available.",
                        "Ingen detaljerte øktdeler er tilgjengelige."))
                    .font(.subheadline)
                    .foregroundStyle(muted)
            } else {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(visibleItems, id: \.stableID) { item in
                        if showsPhaseLabels, let phase = phaseStarts[item.id] {
                            Text(phase.title)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(muted)
                                .accessibilityAddTraits(.isHeader)
                        }
                        compactItem(item, preparation: (preparations[item.id] ?? []).map { blocks[$0] },
                            inlinePreparation: (preparations[item.id] ?? []).allSatisfy { inlineIndices.contains($0) })
                    }
                }
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.95),
                    in: RoundedRectangle(cornerRadius: 21))
        .accessibilityIdentifier("athlth-compact-workout-outline")
        .sheet(item: $inspectedGroupExercise) { selection in
            ATHLTHLinkedExerciseDetailView(block: selection.block)
                .presentationDetents([.large])
        }
        .sheet(item: $inspectedItem) { item in
            Group {
                let members = portion(item)
                if opensLibraryExerciseDetails, let first = members.first,
                   first.kind == .exercise, first.groupKind?.isStrengthGroup != true {
                    ATHLTHLinkedExerciseDetailView(block: first,
                        coachWeightSuggestion: showsCoachWeightSuggestions,
                        preparationBlocks: (preparations[item.id] ?? []).map { blocks[$0] })
                } else {
                    detailSheet(item)
                }
            }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private func portion(_ item: ATHLTHBasicFormatProjection.Item) -> [WorkoutTemplateBlock] {
        Array(blocks.dropFirst(item.id).prefix(item.representedSteps))
    }

    /// The same source-range projection used in the Simple recipe preview.
    /// Expand only the selected item after an explicit tap.
    static func visiblePhaseStarts(blocks: [WorkoutTemplateBlock], inlineIndices: Set<Int>) -> [Int: WorkoutPhaseKind] {
        var result: [Int: WorkoutPhaseKind] = [:]
        var last: WorkoutPhaseKind?
        for section in ATHLTHWorkoutPhaseOutline.sections(for: blocks) {
            guard let first = section.indices.first(where: { !inlineIndices.contains($0) }),
                  section.phase != last else { continue }
            result[first] = section.phase
            last = section.phase
        }
        return result
    }

    private func compactItem(_ item: ATHLTHBasicFormatProjection.Item,
                             preparation: [WorkoutTemplateBlock], inlinePreparation: Bool) -> some View {
        let members = portion(item)
        let strengthFormat = members.first?.groupKind?.isStrengthGroup == true
        let group = members.first?.groupID
        let expandsSets = expandsStrengthSetsInline && group == nil &&
            members.first?.kind == .exercise &&
            members.first.map { !ATHLTHFreeStrengthRecipePolicy.isFreeStrength($0) && !$0.isRestOrActiveRecovery } == true
        let expanded = expandsSets ? expandedStrengthItems.contains(item.id) :
            (group.map { expandedFormats.contains($0) } ?? false)
        let changed = (item.id..<(item.id + item.representedSteps)).contains { changedStepIndices.contains($0) }
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                if expandsSets {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                        if expanded { expandedStrengthItems.remove(item.id) }
                        else { expandedStrengthItems.insert(item.id) }
                    }
                } else if let group {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                        if expanded { expandedFormats.remove(group) }
                        else { expandedFormats.insert(group) }
                    }
                } else { inspectedItem = item }
            } label: {
                HStack(alignment: .center, spacing: 9) {
                    if let kind = members.first?.groupKind {
                        ATHLTHWorkoutFormatArtwork(kind: kind, size: ATHLTHWorkoutCompactRowMetrics.artworkSize)
                    } else if showsExerciseArtwork, !strengthFormat,
                       let first = members.first, !first.isRestOrActiveRecovery {
                        ATHLTHCompactOutlineArtwork(block: first, routes: previewRoutes)
                            .accessibilityHidden(true)
                    } else {
                        Image(systemName: item.symbol)
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(tint)
                            .frame(width: ATHLTHWorkoutCompactRowMetrics.artworkSize,
                                   height: ATHLTHWorkoutCompactRowMetrics.artworkSize)
                            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 9))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ink)
                                .fixedSize(horizontal: false, vertical: true)
                            if changed {
                                Image(systemName: "asterisk").font(.caption2.weight(.bold))
                                    .foregroundStyle(.red)
                                    .accessibilityLabel(tr("Changed", "Endret"))
                            }
                        }
                        if !preparation.isEmpty {
                            let count = preparation.reduce(0) { $0 + max(1, $1.setCount ?? 1) }
                            Text(inlinePreparation
                                ? tr("\(count) warm-up sets before work", "\(count) oppvarmingssett før arbeidssett")
                                : tr("\(count) sets in warm-up above", "\(count) sett i oppvarmingen over"))
                                .font(.caption)
                                .foregroundStyle(muted)
                        }
                        if expandsSets, let first = members.first,
                           first.individualSetTargets?.isEmpty == false {
                            Text(individualSetsHeadline(first))
                                .font(.caption)
                                .foregroundStyle(muted)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            let kind = members.first?.groupKind
                            let subtitle = kind.map { item.formatSubtitle($0) }
                                ?? rowDetail(item, members: members)
                            if !subtitle.isEmpty {
                                Text(subtitle)
                                    .italic(changed)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(muted)
                                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : (kind == nil ? 2 : 1))
                                    .minimumScaleFactor(0.85)
                            }
                        }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: group != nil || expandsSets
                          ? (expanded ? "chevron.up" : "chevron.down") : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(tint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expandsSets && expanded {
                readOnlyStrengthTimeline(members, item: item)
            } else if members.first?.groupKind != nil {
                // Closed formats have one subtitle, like every other row.
                if expanded {
                    Divider()
                    ForEach(ATHLTHWorkoutSelectionOverview.rows(for: members)) { row in
                        if row.isPause {
                            detailedPauseRow(row)
                        } else if opensLibraryExerciseDetails && row.isExercise {
                            Button {
                                inspectedGroupExercise = ExerciseSelection(block: row.first)
                            } label: {
                                HStack {
                                    exerciseRow(row)
                                    Image(systemName: "chevron.right").font(.caption)
                                }
                            }
                            .buttonStyle(.plain)
                        } else {
                            exerciseRow(row)
                        }
                    }
                }
            }
        }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: ATHLTHWorkoutCompactRowMetrics.height, alignment: .leading)
            .background(ATHLTHPlanDesign.selectedSurface.opacity(0.35),
                        in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        .accessibilityHint(expandsSets
            ? tr("Expand or collapse sets and rests", "Vis eller skjul sett og pauser")
            : (opensLibraryExerciseDetails && members.first?.kind == .exercise && !strengthFormat
               ? tr("Show exercise details", "Vis øvelsesdetaljer")
               : tr("Show detailed workout timeline", "Vis detaljert tidslinje")))
        .accessibilityIdentifier("athlth-workout-outline-item-\(item.id)")
    }

    private func individualSetsHeadline(_ block: WorkoutTemplateBlock) -> String {
        let count = ATHLTHWorkoutSetExpansion.targets(for: block).count
        var facts = [tr("\(count) sets", "\(count) sett"),
                     tr("Individual reps", "Individuelle reps")]
        if let rpe = block.targetEffortRPE { facts.append("RPE \(rpe)/10") }
        if let rir = block.targetRepsInReserve { facts.append("RIR \(rir)") }
        if let estimate = ATHLTHWorkoutDurationEstimator.previewSeconds(for: [block]) {
            facts.append("~" + ATHLTHWorkoutDurationEstimator.conciseDuration(estimate))
        }
        return facts.joined(separator: " · ")
    }

    private func readOnlyStrengthTimeline(
        _ members: [WorkoutTemplateBlock], item: ATHLTHBasicFormatProjection.Item
    ) -> some View {
        let rows = ATHLTHWorkoutSetExpansion.readOnlyTimeline(for: members)
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(rows) { row in
                readOnlySetRow(row)
            }
            if let notes = members.first?.notes, !notes.isEmpty {
                Text(notes)
                    .font(.caption2)
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 3)
            }
            if let first = members.first, opensLibraryExerciseDetails {
                Button {
                    inspectedGroupExercise = ExerciseSelection(block: first)
                } label: {
                    Label(tr("Exercise details", "Om øvelsen"), systemImage: "info.circle")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(tint)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 8)
        .accessibilityIdentifier("athlth-plan-strength-sets-\(item.id)")
    }

    private func readOnlySetRow(_ row: ATHLTHWorkoutSetExpansion.ReadOnlyRow) -> some View {
        let pause = row.block.isRestOrActiveRecovery
        let title = row.setNumber.map {
            tr("Set \($0)/\(row.totalSets)", "Sett \($0)/\(row.totalSets)")
        } ?? (pause ? tr("Rest", "Pause") : row.block.title)
        return HStack(spacing: 8) {
            Image(systemName: pause ? (row.block.isActiveRecovery ? "figure.walk" : "pause.fill") : row.block.kind.systemImage)
                .font(.system(size: pause ? 12 : 15, weight: .medium))
                .foregroundStyle(pause ? muted : ink)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(title)
                .font(.caption.weight(pause ? .medium : .semibold))
                .foregroundStyle(pause ? muted : ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Text(readOnlySetTarget(row.block))
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundStyle(ink)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: pause ? 40 : 44)
        .background(ATHLTHPlanDesign.selectedSurface.opacity(pause ? 0.65 : 0.20),
                    in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }

    private func readOnlySetTarget(_ block: WorkoutTemplateBlock) -> String {
        var facts: [String] = []
        if let seconds = block.durationSeconds, seconds.isFinite, seconds > 0 {
            facts.append(ATHLTHWorkoutDurationEstimator.conciseDuration(seconds))
        } else if let reps = block.repetitions, reps > 0 {
            if let upper = block.targetRepetitionsMaximum, upper > reps {
                facts.append("\(reps)–\(upper) reps")
            } else {
                facts.append("\(reps) reps")
            }
        }
        if block.kind == .exercise, let weight = block.targetWeightKilograms {
            facts.append(weight.formatted(.number.precision(.fractionLength(0...1))) + " kg")
        }
        return facts.isEmpty ? (block.targetText ?? "–") : facts.joined(separator: " · ")
    }

    /// Same facts as the row in the workout overview, estimated time included.
    private func rowDetail(_ item: ATHLTHBasicFormatProjection.Item,
                           members: [WorkoutTemplateBlock]) -> String {
        let detail = coachDetail(item.detail, first: members.first)
        guard members.count == 1, let first = members.first, first.kind == .exercise,
              !first.isRestOrActiveRecovery, first.durationSeconds == nil, !detail.contains("~"),
              let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: members), seconds > 0
        else { return detail }
        let time = "~" + ATHLTHWorkoutDurationEstimator.conciseDuration(seconds)
        return detail.isEmpty ? time : detail + " · " + time
    }

    private func coachDetail(_ detail: String, first: WorkoutTemplateBlock?) -> String {
        if let level = first?.targetResistanceLevel {
            let label = tr("Resistance", "Motstand")
            if !detail.contains(label) { return detail + " · " + label + " \(level)/10" }
        }
        guard showsCoachWeightSuggestions, let first,
              first.kind == .exercise, first.groupID == nil,
              let weight = first.targetWeightKilograms, weight > 0 else { return detail }
        let amount = String(format: "%.1f kg", weight)
        return detail.replacingOccurrences(of: amount, with: tr("Suggested: ", "Vektforslag: ") + amount)
    }

    private func detailSheet(_ item: ATHLTHBasicFormatProjection.Item) -> some View {
        let rows = ATHLTHWorkoutSelectionOverview.rows(for: portion(item))
        return NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text(item.detail)
                        .font(.subheadline)
                        .foregroundStyle(muted)
                        .padding(.bottom, 10)
                    ForEach(rows) { row in
                        if row.isPause {
                            detailedPauseRow(row)
                        } else if opensLibraryExerciseDetails && row.isExercise {
                            Button {
                                inspectedGroupExercise = ExerciseSelection(block: row.first)
                            } label: {
                                HStack(spacing: 4) {
                                    exerciseRow(row)
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(tint)
                                }
                            }
                            .buttonStyle(.plain)
                        } else {
                            exerciseRow(row)
                        }
                        if row.id != rows.last?.id {
                            Divider()
                                .overlay(ATHLTHPlanDesign.outline.opacity(0.35))
                                .padding(.leading, 35)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $inspectedGroupExercise) { selection in
                ATHLTHLinkedExerciseDetailView(block: selection.block)
                    .presentationDetents([.large])
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { inspectedItem = nil }
                }
            }
        }
    }

    private func detailedPauseRow(_ row: ATHLTHWorkoutSelectionOverview.Row) -> some View {
        let roundRest = row.first.executionGroupKind?.canInsertRoundPause == true
        return HStack(spacing: 8) {
            Image(systemName: row.first.isActiveRecovery ? "figure.walk" : "pause.circle")
                .foregroundStyle(tint)
            Text(roundRest ? tr("Rest between rounds", "Pause mellom rundene") :
                 row.first.isActiveRecovery ? tr("Active recovery", "Aktiv pause") : tr("Rest", "Pause"))
                .font(.caption.weight(.medium))
                .foregroundStyle(muted)
            Spacer(minLength: 6)
            Text(row.first.durationSeconds.map { ATHLTHWorkoutDurationEstimator.conciseDuration($0) } ?? row.prescription)
                .font(.caption.monospacedDigit())
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("athlth-workout-outline-pause-\(row.id)")
    }

    private func displayTitle(_ block: WorkoutTemplateBlock) -> String {
        ATHLTHWorkoutSelectionOverview.baseExerciseTitle(block)
    }

    private func setPauseDetail(_ row: ATHLTHWorkoutSelectionOverview.Row) -> String {
        let rests = row.steps.filter { ATHLTHWorkoutSelectionOverview.isBetweenSetPause($0) }
        let durations = rests.compactMap(\.durationSeconds).filter { $0.isFinite && $0 >= 0 }
        guard durations.count == rests.count, let first = durations.first else { return "" }
        if durations.allSatisfy({ $0 == first }) {
            return " · " + ATHLTHWorkoutCompactOutline.timeText(first)
        }
        return " · " + durations.map { ATHLTHWorkoutCompactOutline.timeText($0) }.joined(separator: " / ")
    }

    private func changedExerciseRow(_ row: ATHLTHWorkoutSelectionOverview.Row) -> Bool {
        guard !changedStepIndices.isEmpty else { return false }
        return changedStepIndices.contains { index in
            guard blocks.indices.contains(index) else { return false }
            let source = blocks[index]
            return row.steps.contains { step in
                if let stableID = source.measurementStepID, step.measurementStepID == stableID { return true }
                return step.editorDragID == source.editorDragID || step == source
            }
        }
    }

    private func exerciseRow(_ row: ATHLTHWorkoutSelectionOverview.Row) -> some View {
        let changed = changedExerciseRow(row)
        return HStack(alignment: .top, spacing: 9) {
            if showsExerciseArtwork && !row.isPause {
                ATHLTHCompactOutlineArtwork(block: row.first, routes: previewRoutes)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: row.isPause
                      ? (row.first.isActiveRecovery ? "figure.walk" : "pause.fill")
                      : row.first.kind.systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: 26, height: 26)
                    .background(ATHLTHPlanDesign.selectedSurface.opacity(0.55), in: Circle())
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(row.title)
                        .font(row.isPause ? .caption.weight(.medium) : .subheadline.weight(.semibold))
                        .foregroundStyle(row.isPause ? muted : ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if changed {
                        Image(systemName: "asterisk").font(.caption2.weight(.bold))
                            .foregroundStyle(.red).accessibilityLabel(tr("Changed", "Endret"))
                    }
                }
                if let round = row.first.executionRound,
                   let total = row.first.executionTotalRounds, total > 1 {
                    Text(tr("Round \(round) of \(total)", "Runde \(round) av \(total)"))
                        .font(.caption2)
                        .foregroundStyle(muted)
                }
                if row.betweenSetPauses > 0 {
                    Text(tr("Rest between sets", "Pause mellom sett") +
                         setPauseDetail(row))
                        .font(.caption2)
                        .foregroundStyle(muted)
                }
                if let notes = row.first.notes, !notes.isEmpty {
                    Text(notes)
                        .font(.caption2)
                        .foregroundStyle(muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(row.prescription)
                .italic(changed)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(row.isPause ? muted : tint)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 7)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("athlth-workout-outline-row-\(row.id)")
    }
}


/// Uses the same cached thumbnail pipeline as the exercise and route libraries.
private struct ATHLTHCompactOutlineArtwork: View {
    @EnvironmentObject private var library: ExerciseLibraryStore
    let block: WorkoutTemplateBlock
    let routes: [TrainingRoute]
    private let size = ATHLTHWorkoutCompactRowMetrics.artworkSize

    init(block: WorkoutTemplateBlock, routes: [TrainingRoute]) {
        self.block = block
        self.routes = routes
    }

    var body: some View {
        Group {
            if let id = block.routeID, let route = routes.first(where: { $0.id == id || $0.sharedSourceRouteID == id }) {
                ATHLTHWorkoutRouteThumbnail(route: route, size: size)
            } else if let id = block.exerciseID, let entry = library.entry(withID: id) {
                ExerciseArtwork(entry: entry, size: size).equatable()
            } else {
                Image(systemName: block.routeID != nil ? "map" : block.kind.systemImage)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: size, height: size)
                    .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 9))
            }
        }
    }
}
