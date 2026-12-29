import SwiftUI

/// A read-only summary of the workout that iPhone and Watch will run, shared
/// by every workout editor. Never writes, changes, or starts a workout.
struct ATHLTHWorkoutReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var library: ExerciseLibraryStore

    let title: String
    let blocks: [WorkoutTemplateBlock]
    let routeTitle: String?
    let fallbackDurationMinutes: Int?

    private struct Metric: Identifiable {
        let title: String
        let value: String
        var id: String { title }
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        let sections = ATHLTHWorkoutReviewModel.sections(for: blocks)
        let distance = ATHLTHPlannedWorkoutMetrics.previewDistance(for: blocks)
        let duration = ATHLTHWorkoutDurationEstimator.overviewDuration(for: blocks)
        let movements = ATHLTHPlannedWorkoutMetrics.authoredMovementCount(for: blocks)
        let warnings = notices(sections: sections)
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    heading
                    overviewCard(metrics(duration: duration, movements: movements, distance: distance), sections: sections)
                    if !warnings.isEmpty { noticeCard(warnings) }
                    ATHLTHWorkoutReviewOutline(sections: sections)
                    Text(footnote(distance: distance, partial: duration?.isPartial == true))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Review workout", "Se gjennom økten"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { dismiss() }
                }
            }
        }
    }

    // MARK: Heading

    private var location: String? {
        switch ATHLTHPlannedWorkoutMetrics.runningLocation(for: blocks) {
        case .outdoor: return tr("Outdoor", "Ute")
        case .indoor: return tr("Indoor", "Inne")
        case .treadmill: return tr("Treadmill", "Tredemølle")
        case .mixed: return tr("Outdoor and indoor", "Ute og inne")
        case nil: return nil
        }
    }

    private var heading: some View {
        let place = [location, routeTitle].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 5) {
            Text(ATHLTHWorkoutReviewModel.reviewTitle(title))
                .font(ATHLTHTrainDesign.sectionHeading)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if !place.isEmpty {
                Label(place, systemImage: routeTitle == nil ? "location" : "map")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Overview

    private func durationText(_ duration: ATHLTHWorkoutDurationEstimator.OverviewDuration?) -> String {
        if let range = ATHLTHWorkoutDurationEstimator.previewDurationRange(for: blocks) {
            let low = Int((range.lowerBound / 60).rounded()), high = Int((range.upperBound / 60).rounded())
            if low < high { return "\(low)–\(high) min" }
        }
        if let duration {
            return "~" + ATHLTHWorkoutReviewModel.minutes(duration.seconds) + (duration.isPartial ? "+" : "")
        }
        return fallbackDurationMinutes.map { "~\($0) min" } ?? tr("Open", "Fri")
    }

    /// Only what this workout has. An empty field says nothing.
    private func metrics(duration: ATHLTHWorkoutDurationEstimator.OverviewDuration?, movements: Int,
                         distance: ATHLTHPlannedWorkoutMetrics.DistancePreview?) -> [Metric] {
        var result = [Metric(title: tr("Duration", "Varighet"), value: durationText(duration))]
        if movements > 0 { result.append(Metric(title: tr("Exercises", "Øvelser"), value: String(movements))) }
        let sets = ATHLTHWorkoutReviewModel.setCount(for: blocks)
        if sets > 0 { result.append(Metric(title: tr("Sets", "Sett"), value: String(sets))) }
        if let distance, distance.kilometers > 0 {
            result.append(Metric(title: tr("Distance", "Distanse"),
                value: (distance.usesEstimatedDistance ? "~" : "") + ATHLTHMetricText.kilometers(distance.kilometers)))
        }
        if let zone = ATHLTHPlannedWorkoutMetrics.overviewHeartRateZone(for: blocks) {
            let letter = ATHLTHLocalization.isNorwegian ? "S" : "Z"
            let range = zone.range
            result.append(Metric(title: tr("Heart rate", "Puls"), value: (zone.isEstimated ? "~" : "") + letter + String(range.lowerBound) +
                (range.lowerBound == range.upperBound ? "" : "–" + String(range.upperBound))))
        }
        return result
    }

    private func overviewCard(_ metrics: [Metric], sections: [ATHLTHWorkoutReviewModel.Section]) -> some View {
        let rest = ATHLTHWorkoutSelectionOverview.metrics(for: blocks)
        let muscles = muscleText, equipment = equipmentText
        let hasTimes = (rest.activeSeconds ?? 0) > 0 && (rest.restSeconds ?? 0) > 0
        return VStack(alignment: .leading, spacing: 15) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            layout {
                ForEach(metrics) { metric in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(metric.value)
                            .font(.system(.title3, design: .serif).weight(.semibold).monospacedDigit())
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .minimumScaleFactor(0.6)
                        Text(metric.title)
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .minimumScaleFactor(0.75)
                    }
                    .lineLimit(1)
                    // Up to three share the row equally. With more, the length
                    // is the widest text and keeps its own width.
                    .frame(maxWidth: metrics.count > 3 && metric.id == metrics.first?.id ? nil : .infinity, alignment: .leading)
                    .layoutPriority(metric.id == metrics.first?.id ? 1 : 0)
                    .accessibilityElement(children: .combine)
                }
            }
            phaseBar(sections)
            if hasTimes || !muscles.isEmpty || !equipment.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                if let active = rest.activeSeconds, let pause = rest.restSeconds, pause > 0, active > 0 {
                    fact("timer", tr("Time", "Tid"),
                         ATHLTHWorkoutReviewModel.minutes(active) + tr(" active · ", " aktiv · ") +
                            ATHLTHWorkoutReviewModel.minutes(pause) + tr(" pause", " pause"))
                }
                if !muscles.isEmpty { fact("figure.strengthtraining.traditional", tr("Trains", "Trener"), muscles) }
                if !equipment.isEmpty { fact("dumbbell", tr("Equipment", "Utstyr"), equipment) }
            }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8).allowsHitTesting(false)
        }
    }

    private func fact(_ symbol: String, _ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: symbol)
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(title).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Spacer(minLength: 10)
            Text(value)
                .fontWeight(.medium)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
    }

    private func phaseOpacity(_ phase: WorkoutPhaseKind) -> Double {
        switch phase {
        case .warmup: return 0.4
        case .main: return 1
        case .recovery: return 0.18
        case .cooldown: return 0.25
        }
    }

    /// How the time is divided, only when every part has a known length.
    @ViewBuilder
    private func phaseBar(_ sections: [ATHLTHWorkoutReviewModel.Section]) -> some View {
        let lengths = sections.map { $0.seconds ?? 0 }
        let total = lengths.reduce(0, +)
        if sections.count > 1, total > 0, lengths.allSatisfy({ $0 > 0 }) {
            GeometryReader { proxy in
                let gap: CGFloat = 3
                let width = max(0, proxy.size.width - gap * CGFloat(sections.count - 1))
                HStack(spacing: gap) {
                    ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                        Capsule()
                            .fill(ATHLTHPlanDesign.accentInk.opacity(phaseOpacity(section.phase)))
                            .frame(width: width * lengths[index] / total)
                    }
                }
            }
            .frame(height: 7)
            .accessibilityHidden(true)
        }
    }

    // MARK: Muscles and equipment

    private var strengthBlocks: [WorkoutTemplateBlock] {
        blocks.filter { $0.kind == .exercise && !ATHLTHFreeStrengthRecipePolicy.isFreeStrength($0) }
    }

    private func unique(_ values: [String], limit: Int) -> String {
        var seen = Set<String>()
        let result = values.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        return result.prefix(limit).joined(separator: ", ") + (result.count > limit ? " +\(result.count - limit)" : "")
    }

    private func equipment(for block: WorkoutTemplateBlock) -> [String] {
        let values = library.entryForWorkoutArtwork(block).map(ExerciseLibraryStore.browseEquipment)
            ?? block.exerciseSnapshot?.equipment ?? []
        return values.filter { !["bodyweight", "body weight", "none", "no equipment"].contains($0.lowercased()) }
    }

    private var muscleText: String {
        unique(strengthBlocks.flatMap { block -> [String] in
            library.entryForWorkoutArtwork(block)?.exercise.primaryMuscles ?? block.exerciseSnapshot?.primaryMuscles ?? []
        }.map(library.localizedBodyPartTitle), limit: 5)
    }

    private var equipmentText: String {
        unique(strengthBlocks.flatMap(equipment).map(library.localizedEquipmentTitle), limit: 4)
    }

    // MARK: Worth checking

    private func notices(sections: [ATHLTHWorkoutReviewModel.Section]) -> [String] {
        var result: [String] = []
        if blocks.exceedsExecutionLimit { return [[WorkoutTemplateBlock].executionLimitMessage] }
        if let first = sections.first, !sections.contains(where: { $0.phase == .main }) {
            result.append(sections.count == 1
                ? tr("Everything is placed under \(first.phase.title). The workout has no main set.",
                     "Alt ligger under \(first.phase.title). Økten har ingen hoveddel.")
                : tr("The workout has no main set.", "Økten har ingen hoveddel."))
        }
        let missing = strengthBlocks.filter { block in
            let weights = [block.targetWeightKilograms] + (block.individualSetTargets ?? []).map(\.weightKilograms)
            return !weights.contains { ($0 ?? 0) > 0 } && (block.loadNote ?? "").isEmpty &&
                block.targetResistanceLevel == nil && block.durationSeconds == nil && !equipment(for: block).isEmpty
        }.count
        if missing > 0 {
            result.append(missing == 1
                ? tr("One exercise with equipment has no weight.", "Én øvelse med utstyr mangler vekt.")
                : tr("\(missing) exercises with equipment have no weight.", "\(missing) øvelser med utstyr mangler vekt."))
        }
        return result
    }

    private func noticeCard(_ notices: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Worth checking", "Verdt å sjekke"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            ForEach(notices, id: \.self) { notice in
                Label(notice, systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityIdentifier("athlth-workout-review-notices")
    }

    private func footnote(distance: ATHLTHPlannedWorkoutMetrics.DistancePreview?, partial: Bool) -> String {
        if distance?.usesAssumedPace == true {
            return tr("Time and distance are estimates until you set a target pace.",
                      "Tid og distanse er anslag til du setter måltempo.")
        }
        return partial
            ? tr("Parts without a fixed length are not included in the time.", "Deler uten fast lengde er ikke med i tiden.")
            : tr("The times are estimates. The actual time is recorded during the workout.",
                 "Tidene er anslag. Faktisk tid registreres under økten.")
    }
}
