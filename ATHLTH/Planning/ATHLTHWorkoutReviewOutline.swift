import SwiftUI

/// The workout as an athlete reads it: one line per exercise, interval or
/// format. Built from the expanded recipe that is executed; nothing is stored.
enum ATHLTHWorkoutReviewModel {
    struct Item: Identifiable {
        enum Kind: Equatable {
            /// A strength exercise with all its sets.
            case exercise
            /// Running, walking or another activity, done once.
            case activity
            /// The same effort and pause several times.
            case repeats
            /// A format with several stations, such as a circuit.
            case group(WorkoutBlockGroupKind)
            case pause
        }

        let id: Int
        let kind: Kind
        let rows: [ATHLTHWorkoutSelectionOverview.Row]
        let rounds: Int

        var steps: [WorkoutTemplateBlock] { rows.flatMap(\.steps) }
        /// The block that names the item and owns its picture.
        var first: WorkoutTemplateBlock {
            rows.first { !$0.isPause }?.first ?? rows[0].first
        }
        /// Each station once, without the pauses between rounds.
        var stations: [ATHLTHWorkoutSelectionOverview.Row] {
            rows.filter { !$0.isPause && ($0.first.executionRound ?? 1) == 1 }
        }
        /// Efforts and pauses of one interval, however it was written down.
        var isInterval: Bool {
            kind == .repeats || kind == .group(.intervals)
        }
        /// The pause that belongs to a repeated effort.
        var pause: WorkoutTemplateBlock? { rows.first(where: \.isPause)?.first }
        var seconds: TimeInterval? {
            ATHLTHWorkoutDurationEstimator.previewSeconds(
                forExpandedSteps: steps,
                defaultActivity: first.cardioActivity == .walking ? .walking : .running
            )
        }
    }

    struct Section: Identifiable {
        let id: Int
        let phase: WorkoutPhaseKind
        var items: [Item]

        var seconds: TimeInterval? {
            let activity = items.first { $0.kind != .pause }?.first.cardioActivity
            return ATHLTHWorkoutDurationEstimator.previewSeconds(
                forExpandedSteps: items.flatMap(\.steps),
                defaultActivity: activity == .walking ? .walking : .running
            )
        }
    }

    static func items(for blocks: [WorkoutTemplateBlock]) -> [Item] {
        let rows = ATHLTHWorkoutSelectionOverview.rows(for: blocks)
        var result: [Item] = []
        var index = 0
        while index < rows.count {
            let row = rows[index]
            if let groupID = row.first.executionGroupID, let kind = row.first.executionGroupKind {
                var end = index
                while end < rows.count && rows[end].first.executionGroupID == groupID { end += 1 }
                let members = Array(rows[index..<end])
                let rounds = max(1, members.compactMap(\.first.executionTotalRounds).max() ?? 1)
                let stations = members.filter { !$0.isPause && ($0.first.executionRound ?? 1) == 1 }
                let single = kind == .intervals && stations.count == 1
                result.append(Item(id: index, kind: single ? .repeats : .group(kind), rows: members, rounds: rounds))
                index = end
                continue
            }
            let repeated = repeatedEffort(from: index, in: rows)
            if repeated.rounds > 1 {
                result.append(Item(id: index, kind: .repeats, rows: Array(rows[index..<repeated.end]), rounds: repeated.rounds))
                index = repeated.end
                continue
            }
            let kind: Item.Kind = row.isPause ? .pause : row.isExercise ? .exercise : .activity
            result.append(Item(id: index, kind: kind, rows: [row], rounds: 1))
            index += 1
        }
        return result
    }

    /// Older workouts list every effort and pause instead of one interval.
    private static func repeatedEffort(from start: Int, in rows: [ATHLTHWorkoutSelectionOverview.Row]) -> (rounds: Int, end: Int) {
        let effort = rows[start]
        guard effort.first.kind == .run, !effort.isPause, start + 1 < rows.count,
              rows[start + 1].isPause, rows[start + 1].first.executionGroupID == nil else { return (1, start + 1) }
        let pause = rows[start + 1]
        func same(_ lhs: WorkoutTemplateBlock, _ rhs: WorkoutTemplateBlock) -> Bool {
            rhs.executionGroupID == nil && lhs.kind == rhs.kind && lhs.title == rhs.title &&
                lhs.targetText == rhs.targetText && lhs.resolvedPhase == rhs.resolvedPhase &&
                lhs.routeID == rhs.routeID && lhs.notes == rhs.notes
        }
        var rounds = 1
        var end = start + 1
        while end + 1 < rows.count, same(pause.first, rows[end].first), same(effort.first, rows[end + 1].first) {
            rounds += 1
            end += 2
        }
        return (rounds, end)
    }

    /// A pause belongs to the part it follows, never to a part of its own.
    static func sections(for blocks: [WorkoutTemplateBlock]) -> [Section] {
        var result: [Section] = []
        for item in items(for: blocks) {
            let phase = item.kind == .pause ? result.last?.phase ?? item.first.resolvedPhase : item.first.resolvedPhase
            if result.last?.phase == phase {
                result[result.count - 1].items.append(item)
            } else {
                result.append(Section(id: item.id, phase: phase, items: [item]))
            }
        }
        return result
    }

    struct IntervalLine: Identifiable, Equatable {
        let id: Int
        let title: String
        let detail: String
        let isPause: Bool
    }

    /// Every effort and pause in the order they are done. A long series where
    /// all are alike is two lines until it is opened.
    static func intervalLines(for item: Item, all: Bool) -> [IntervalLine] {
        let steps = item.steps
        let efforts = steps.filter { !$0.isRestOrActiveRecovery }
        let pauses = steps.filter(\.isRestOrActiveRecovery)
        func effortDetail(_ step: WorkoutTemplateBlock) -> String { target(for: step) ?? tr("Open", "Fritt") }
        func pauseDetail(_ step: WorkoutTemplateBlock) -> String { pauseText(step) ?? tr("When you are ready", "Til du er klar") }
        if !all, steps.count > 9, let effort = efforts.first,
           efforts.allSatisfy({ effortDetail($0) == effortDetail(effort) }),
           pauses.allSatisfy({ pauseDetail($0) == pauseDetail(pauses[0]) && pauseName($0) == pauseName(pauses[0]) }) {
            var lines = [IntervalLine(id: 0, title: "\(efforts.count) × " + tr("effort", "drag"),
                                      detail: effortDetail(effort), isPause: false)]
            if let pause = pauses.first {
                lines.append(IntervalLine(id: 1, title: "\(pauses.count) × " + pauseName(pause).lowercased(),
                                          detail: pauseDetail(pause), isPause: true))
            }
            return lines
        }
        var number = 0
        return steps.enumerated().map { index, step in
            if step.isRestOrActiveRecovery {
                return IntervalLine(id: index, title: pauseName(step), detail: pauseDetail(step), isPause: true)
            }
            number += 1
            return IntervalLine(id: index, title: tr("Effort \(number)", "Drag \(number)"),
                                detail: effortDetail(step), isPause: false)
        }
    }

    /// "Aktiv pause · Gå" says what to do while the pulse comes down.
    private static func pauseName(_ step: WorkoutTemplateBlock) -> String {
        guard step.isActiveRecovery else { return title(for: step) }
        return title(for: step) + " · " + ATHLTHIntervalCardioExercise(block: step).title
    }

    static func setCount(for blocks: [WorkoutTemplateBlock]) -> Int {
        guard !blocks.exceedsExecutionLimit else { return 0 }
        return blocks.expandedForExecution().filter {
            $0.kind == .exercise && !ATHLTHFreeStrengthRecipePolicy.isFreeStrength($0)
        }.count
    }

    // MARK: Text

    private static func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    static func minutes(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < 1_000_000 else { return "–" }
        if seconds < 600 { return ATHLTHWorkoutDurationEstimator.conciseDuration(seconds) }
        let total = Int((seconds / 60).rounded())
        guard total >= 60 else { return "\(total) min" }
        return total % 60 == 0 ? "\(total / 60) " + tr("h", "t") : "\(total / 60) " + tr("h", "t") + " \(total % 60) min"
    }

    static func title(for block: WorkoutTemplateBlock) -> String {
        if block.isActiveRecovery { return tr("Active pause", "Aktiv pause") }
        if block.kind == .rest { return tr("Pause", "Pause") }
        if block.kind == .exercise { return ATHLTHWorkoutSelectionOverview.baseExerciseTitle(block) }
        // The section already says warm-up; the line says what to do.
        if let movement = ATHLTHWorkoutNameSuggestion.cardioPhaseTitle(block) { return movement }
        guard let round = block.executionRound, let total = block.executionTotalRounds else { return block.title }
        let suffix = " · \(round)/\(total)"
        return block.title.hasSuffix(suffix) ? String(block.title.dropLast(suffix.count)) : block.title
    }

    static func weight(for steps: [WorkoutTemplateBlock]) -> String? {
        let sets = steps.filter { $0.kind == .exercise }
        let values = sets.compactMap(\.targetWeightKilograms).filter { $0.isFinite && $0 > 0 }
        guard let low = values.min(), let high = values.max() else { return nil }
        func text(_ value: Double) -> String {
            value.formatted(.number.precision(.fractionLength(0...1)).locale(ATHLTHMetricText.locale))
        }
        return (low == high ? text(low) : text(low) + "–" + text(high)) + " kg"
    }

    /// One effort: length first, then the target.
    static func target(for block: WorkoutTemplateBlock) -> String? {
        var parts: [String] = []
        if let meters = block.distanceMeters, meters.isFinite, meters > 0 {
            parts.append(meters >= 1_000
                ? (meters / 1_000).formatted(.number.precision(.fractionLength(0...2)).locale(ATHLTHMetricText.locale)) + " km"
                : "\(Int(meters.rounded())) m")
        }
        if let reps = block.repetitions, reps > 0 {
            let upper = block.targetRepetitionsMaximum ?? reps
            parts.append((upper > reps ? "\(reps)–\(upper) reps" : "\(reps) reps") + block.perSideSuffix)
        }
        if let seconds = block.durationSeconds, seconds.isFinite, seconds > 0 {
            parts.append(ATHLTHWorkoutDurationEstimator.conciseDuration(seconds) + block.perSideSuffix)
        }
        if let load = weight(for: [block]) { parts.append(load) }
        if let pace = block.targetPaceSecondsPerKilometer, pace.isFinite, pace > 0, pace < 36_000 {
            let value = Int(pace.rounded())
            parts.append(String(format: "%d:%02d/km", value / 60, value % 60))
        }
        if let zone = block.targetHeartRateZone, (1...5).contains(zone) {
            parts.append(tr("zone ", "sone ") + String(zone))
        }
        if let incline = block.treadmillInclinePercent, block.isIndoor == true, incline.isFinite, incline > 0 {
            parts.append(incline.formatted(.number.precision(.fractionLength(0...1)).locale(ATHLTHMetricText.locale)) +
                tr("% incline", " % stigning"))
        }
        if let effort = block.targetEffortRPE, (1...10).contains(effort) { parts.append("RPE \(effort)") }
        if let reserve = block.targetRepsInReserve, (0...10).contains(reserve) { parts.append("RIR \(reserve)") }
        return parts.isEmpty ? block.targetText : parts.joined(separator: " · ")
    }

    static func pauseText(_ block: WorkoutTemplateBlock) -> String? {
        guard let seconds = block.durationSeconds, seconds.isFinite, seconds > 0 else {
            return block.distanceMeters == nil ? nil : target(for: block)
        }
        return ATHLTHWorkoutDurationEstimator.conciseDuration(seconds)
    }

    /// "3 × 10 reps · 40 kg · pause 1:30"
    static func exerciseDetail(_ row: ATHLTHWorkoutSelectionOverview.Row) -> String {
        guard row.sets > 1 else {
            return target(for: row.first) ?? tr("Open", "Fri")
        }
        var parts = [row.prescription]
        if let load = weight(for: row.steps) { parts.append(load) }
        let pauses = row.steps.filter { $0.kind == .rest }.compactMap(pauseText)
        if let pause = pauses.first, pauses.allSatisfy({ $0 == pause }) { parts.append(tr("pause ", "pause ") + pause) }
        return parts.joined(separator: " · ")
    }

    static func detail(for item: Item) -> String {
        switch item.kind {
        case .exercise:
            return exerciseDetail(item.rows[0])
        case .activity:
            return target(for: item.first) ?? tr("Open", "Fritt")
        case .pause:
            return pauseText(item.first) ?? tr("When you are ready", "Til du er klar")
        case .repeats:
            var text = "\(item.rounds) × " + (target(for: item.first) ?? tr("open", "fritt"))
            if let pause = item.pause.flatMap(pauseText) { text += " · " + tr("pause ", "pause ") + pause }
            return text
        case .group(.intervals):
            let pauses = item.steps.filter(\.isRestOrActiveRecovery).count
            let efforts = item.steps.count - pauses
            var parts = [ATHLTHIntervalCardioExercise(block: item.first).title,
                         "\(efforts) " + (efforts == 1 ? tr("effort", "drag") : tr("efforts", "drag"))]
            if pauses > 0 { parts.append("\(pauses) " + (pauses == 1 ? tr("pause", "pause") : tr("pauses", "pauser"))) }
            return parts.joined(separator: " · ")
        case .group(let kind):
            let exercises = item.stations.count
            let stationText = exercises == 1 ? tr("1 exercise", "1 øvelse") : tr("\(exercises) exercises", "\(exercises) øvelser")
            if kind == .amrap, let clock = item.first.executionGroupClockSeconds {
                return stationText + " · " + tr("as many rounds as possible in ", "flest mulig runder på ") + minutes(clock)
            }
            let rounds = item.rounds == 1 ? tr("1 round", "1 runde") : tr("\(item.rounds) rounds", "\(item.rounds) runder")
            return rounds + " · " + stationText
        }
    }

    /// The editor names a workout after its rounded length. The review shows
    /// the calculated length, so both would only contradict each other.
    static func reviewTitle(_ title: String) -> String {
        guard let range = title.range(of: #" [•·] \d+ min$"#, options: .regularExpression) else { return title }
        let clean = String(title[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        return clean.isEmpty ? title : clean
    }
}

/// Every part of a workout in order. Used by the review page in all workout
/// editors and by full previews of planned workouts.
struct ATHLTHWorkoutReviewOutline: View {
    @EnvironmentObject private var library: ExerciseLibraryStore
    let sections: [ATHLTHWorkoutReviewModel.Section]
    @State private var expanded: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(section.phase.title)
                            .font(ATHLTHTrainDesign.cardTitle)
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 8)
                        if let seconds = section.seconds, seconds > 0 {
                            Text("~" + ATHLTHWorkoutReviewModel.minutes(seconds))
                                .font(.subheadline.weight(.medium).monospacedDigit())
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }
                    .padding(.horizontal, 4)
                    VStack(spacing: 0) {
                        ForEach(section.items) { item in
                            if item.id != section.items.first?.id { divider }
                            if item.kind == .pause { pauseRow(item) } else { itemRow(item) }
                        }
                    }
                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8).allowsHitTesting(false)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var divider: some View {
        Rectangle().fill(ATHLTHPlanDesign.outline.opacity(0.6)).frame(height: 0.7).padding(.leading, 74)
    }

    private func name(_ block: WorkoutTemplateBlock) -> String {
        // Saved workouts can hold a half translated name from an older version.
        if block.kind == .exercise, block.exerciseID != nil || block.exerciseSlug?.isEmpty == false,
           let entry = library.entryForWorkoutArtwork(block), entry.source != .custom {
            return library.localizedExerciseName(entry)
        }
        return ATHLTHWorkoutReviewModel.title(for: block)
    }

    private func pauseRow(_ item: ATHLTHWorkoutReviewModel.Item) -> some View {
        HStack(spacing: 12) {
            Image(systemName: item.first.isActiveRecovery ? "figure.walk" : "pause.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .frame(width: 48)
                .accessibilityHidden(true)
            Text(ATHLTHWorkoutReviewModel.title(for: item.first))
            Spacer(minLength: 8)
            Text(ATHLTHWorkoutReviewModel.detail(for: item)).monospacedDigit()
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        .padding(.horizontal, 13)
        .frame(maxWidth: .infinity, minHeight: 38)
        .background(ATHLTHPlanDesign.selectedSurface.opacity(0.5))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("athlth-workout-preview-compact-pause")
    }

    private struct Line: Identifiable {
        let id: Int
        let title: String
        let detail: String
        var isPause = false
    }

    private func notes(_ item: ATHLTHWorkoutReviewModel.Item) -> String? {
        let text = item.first.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    private func lines(_ item: ATHLTHWorkoutReviewModel.Item, open: Bool) -> [Line] {
        if item.isInterval {
            return ATHLTHWorkoutReviewModel.intervalLines(for: item, all: open).map {
                Line(id: $0.id, title: $0.title, detail: $0.detail, isPause: $0.isPause)
            }
        }
        switch item.kind {
        case .exercise:
            let sets = item.steps.filter { $0.kind == .exercise }
            guard sets.count > 1 else { return [] }
            return sets.enumerated().map { index, step in
                Line(id: index, title: ATHLTHLocalization.choose(english: "Set \(index + 1)", norwegian: "Sett \(index + 1)"),
                     detail: ATHLTHWorkoutReviewModel.target(for: step) ?? "–")
            }
        case .group:
            return item.stations.enumerated().map { index, row in
                Line(id: index, title: name(row.first), detail: ATHLTHWorkoutReviewModel.target(for: row.first) ?? "–")
            }
        default:
            return []
        }
    }

    private func itemRow(_ item: ATHLTHWorkoutReviewModel.Item) -> some View {
        let open = expanded.contains(item.id)
        let details = lines(item, open: open)
        let note = notes(item)
        // The stations of a format and the pauses of an interval are always
        // shown. Sets, notes and long series open on tap.
        var isGroup = item.isInterval
        if case .group = item.kind { isGroup = true }
        let isShortened = item.isInterval && item.steps.count > lines(item, open: false).count
        let opens = (!isGroup && !details.isEmpty) || note != nil || isShortened
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                guard opens else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    if open { expanded.remove(item.id) } else { expanded.insert(item.id) }
                }
            } label: {
                header(item, chevron: opens ? (open ? "chevron.up" : "chevron.down") : nil)
            }
            .buttonStyle(.plain)
            .allowsHitTesting(opens)
            .accessibilityIdentifier("athlth-workout-preview-exercise-group")
            if (isGroup || open) && !details.isEmpty {
                VStack(spacing: 7) {
                    ForEach(details) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(line.title)
                                .foregroundStyle(line.isPause ? ATHLTHPlanDesign.secondaryInk : ATHLTHPlanDesign.ink)
                                .fontWeight(line.isPause ? .regular : .medium)
                            Spacer(minLength: 6)
                            Text(line.detail)
                                .monospacedDigit()
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                .multilineTextAlignment(.trailing)
                        }
                        .font(.caption)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.leading, 74)
                .padding(.trailing, 13)
                .padding(.bottom, 12)
            }
            if open, let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 74)
                    .padding(.trailing, 13)
                    .padding(.bottom, 12)
            }
        }
    }

    private func heading(_ item: ATHLTHWorkoutReviewModel.Item) -> String {
        if item.isInterval, item.first.executionGroupKind == .intervals {
            return ATHLTHIntervalNaming.title(executedSteps: item.steps)
        }
        if case .group(let kind) = item.kind { return kind.title }
        return name(item.first)
    }

    private func header(_ item: ATHLTHWorkoutReviewModel.Item, chevron: String?) -> some View {
        HStack(spacing: 13) {
            Group {
                if case .group(let kind) = item.kind {
                    ATHLTHWorkoutFormatArtwork(kind: kind, size: 48)
                } else {
                    ATHLTHWorkoutPreviewArtwork(block: item.first, size: 48)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Group {
                    Text(heading(item))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                Text(ATHLTHWorkoutReviewModel.detail(for: item))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .lineLimit(1)
            .truncationMode(.tail)
            Spacer(minLength: 6)
            if let seconds = item.seconds, seconds > 0 {
                Text("~" + ATHLTHWorkoutReviewModel.minutes(seconds))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .fixedSize()
            }
            if let chevron {
                Image(systemName: chevron)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
