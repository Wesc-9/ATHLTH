import SwiftUI

/// Shared identity and setup card for Quick Train. Planned sessions can
/// supply their scheduled date; immediate sessions show a compact, read-only
/// start-now label instead of date/time pickers.
struct ATHLTHWorkoutDetailsCard<Details: View>: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    let activityTitle: String
    let symbol: String
    var routeArtwork: TrainingRoute? = nil
    var showsActivityArtwork = true
    var name: Binding<String>? = nil
    var scheduledAt: Binding<Date>? = nil
    var namePlaceholder: String? = nil
    var showsTimingLabel = true
    var scheduleEditable = false
    var dateSelectionLocked = false
    @State private var editingSchedule = false
    let details: Details

    init(
        activityTitle: String,
        symbol: String,
        routeArtwork: TrainingRoute? = nil,
        showsActivityArtwork: Bool = true,
        name: Binding<String>? = nil,
        scheduledAt: Binding<Date>? = nil,
        namePlaceholder: String? = nil,
        showsTimingLabel: Bool = true,
        scheduleEditable: Bool = false,
        dateSelectionLocked: Bool = false,
        @ViewBuilder details: () -> Details
    ) {
        self.activityTitle = activityTitle
        self.symbol = symbol
        self.routeArtwork = routeArtwork
        self.showsActivityArtwork = showsActivityArtwork
        self.name = name
        self.scheduledAt = scheduledAt
        self.namePlaceholder = namePlaceholder
        self.showsTimingLabel = showsTimingLabel
        self.scheduleEditable = scheduleEditable
        self.dateSelectionLocked = dateSelectionLocked
        self.details = details()
    }

    private var timingLabel: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text(ATHLTHLocalization.choose(
                english: scheduledAt == nil ? "NOW" : "PLANNED",
                norwegian: scheduledAt == nil ? "NÅ" : "PLANLAGT"
            ))
            .font(.system(size: 10, weight: .bold)).minimumScaleFactor(0.8)
            .tracking(0.8)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            Text(scheduledAt?.wrappedValue ?? Date.now,
                 format: .dateTime.day().month(.abbreviated).hour().minute())
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 9) {
                if let routeArtwork {
                    ATHLTHWorkoutRouteThumbnail(route: routeArtwork, size: 44)
                } else if showsActivityArtwork {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTheme.primaryText)
                    .frame(width: 44, height: 44)
                    .background(
                        ATHLTHTheme.planPaleGold,
                        in: RoundedRectangle(cornerRadius: 13)
                    )
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(ATHLTHLocalization.choose(
                        english: "WORKOUT DETAILS", norwegian: "ØKTDETALJER"
                    ))
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.8)
                    .foregroundStyle(advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHPlanDesign.secondaryInk)
                    Text(activityTitle)
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                        .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink))
                }
                Spacer(minLength: 4)
                if showsTimingLabel {
                    if scheduleEditable, let scheduledAt {
                        Button {
                            editingSchedule = true
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "calendar")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ATHLTHTheme.planGoldInk)
                                timingLabel
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(ATHLTHTheme.planGoldInk)
                            }
                            .padding(.horizontal, 9)
                            .frame(minHeight: 44)
                            .background(ATHLTHTheme.planPaleGold.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(ATHLTHTheme.planGoldRule, lineWidth: 0.7)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(ATHLTHLocalization.choose(english: "Edit planned date and time", norwegian: "Endre planlagt dato og tid"))
                        .accessibilityValue(scheduledAt.wrappedValue.formatted(.dateTime.day().month().hour().minute()))
                        .accessibilityIdentifier(dateSelectionLocked ? "athlth-focused-workout-start-time" : "athlth-workout-edit-schedule")
                        .popover(isPresented: $editingSchedule, arrowEdge: .top) {
                            VStack(alignment: .leading, spacing: 16) {
                                Text(ATHLTHLocalization.choose(english: "Planned start", norwegian: "Planlagt start"))
                                    .font(.headline)
                                if !dateSelectionLocked {
                                    DatePicker(
                                        ATHLTHLocalization.choose(english: "Date", norwegian: "Dato"),
                                        selection: scheduledAt, displayedComponents: .date
                                    )
                                    .datePickerStyle(.graphical)
                                }
                                DatePicker(
                                    ATHLTHLocalization.choose(english: "Time", norwegian: "Tid"),
                                    selection: scheduledAt, displayedComponents: .hourAndMinute
                                )
                                .datePickerStyle(.compact)
                                Button {
                                    editingSchedule = false
                                } label: {
                                    Text(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig"))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(ATHLTHTheme.onPremiumAccent)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(ATHLTHTheme.premiumGold, in: RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(18)
                            .frame(idealWidth: 310)
                            .background(ATHLTHAdvancedWorkoutPalette.canvas)
                            .tint(ATHLTHTheme.planGoldInk)
                            .presentationCompactAdaptation(.popover)
                        }
                    } else {
                        timingLabel
                    }
                }
            }

            if let name {
                TextField(
                    "", text: name,
                    prompt: Text(namePlaceholder ?? ATHLTHLocalization.choose(
                        english: "Workout name (optional)",
                        norwegian: "Øktnavn (valgfritt)"
                    ))
                    .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHPlanDesign.secondaryInk).opacity(0.90))
                )
                .font(.subheadline.weight(.medium))
                .tint((advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze))
                .textInputAutocapitalization(.sentences)
                .frame(minHeight: 43)
                .padding(.horizontal, 13)
                .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.canvas : ATHLTHPlanDesign.canvas),
                            in: RoundedRectangle(cornerRadius: 12))
            }

            details
        }
        .padding(15)
        .athlthTrainPaper()
        .accessibilityIdentifier("athlth-shared-workout-details")
    }
}

 
/// Compact read-only facts from the same recipe that the editor modifies.
/// No estimated values are presented as prescribed or measured targets.
struct ATHLTHWorkoutContentMetric: Identifiable {
    let id: String
    let label: String
    let value: String
    let symbol: String

    private static func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    static func steps(_ block: WorkoutTemplateBlock, routeDistance: Double?,
                      isRoute: Bool, zone: String?, route: TrainingRoute? = nil,
                      muscle: String? = nil, equipment: String? = nil) -> [Self] {
        var result: [Self] = []
        func add(_ id: String, _ label: String, _ value: String, _ symbol: String) {
            result.append(Self(id: id, label: label, value: value, symbol: symbol))
        }
        func positive(_ value: Double?) -> Double? {
            guard let value, value.isFinite, value > 0 else { return nil }
            return value
        }

        if block.kind == .run {
            let indoor = !isRoute && block.isIndoor == true
            add("environment", tr("Environment", "Miljø"),
                indoor ? tr("Indoor", "Inne") : tr("Outdoor", "Ute"),
                indoor ? "house" : "tree")
        }
        if let distance = positive(routeDistance) ?? positive(block.distanceMeters) {
            add("distance", tr("Distance", "Distanse"),
                ATHLTHPlannedRunStepEditor.readOnlyRouteDistance(distance),
                "point.topleft.down.to.point.bottomright.curvepath")
            if block.kind == .run, isRoute || block.durationSeconds == nil {
                let pace = positive(block.targetPaceSecondsPerKilometer)
                    ?? ATHLTHPlannedWorkoutMetrics.fallbackPaceSecondsPerKilometer(for: block, defaultActivity: block.cardioActivity ?? .running)
                let seconds = distance / 1_000 * pace
                if seconds.isFinite && seconds > 0 {
                    add("estimate", positive(block.targetPaceSecondsPerKilometer) == nil ? tr("Standard estimate", "Standardestimat") : tr("Estimated time", "Estimert tid"),
                        "≈ " + ATHLTHWorkoutDurationEstimator.conciseDuration(seconds), "clock")
                }
            }
        }
        if let route {
            if let gain = route.elevationGainMeters, gain.isFinite, gain >= 0 {
                add("elevation", tr("Elevation gain", "Høydemeter"),
                    gain.formatted(.number.precision(.fractionLength(0))) + " m", "mountain.2")
            }
            let surfaces = ATHLTHRouteDetailsPolicy.cleanedSurfaces(route.surfacePercentages ?? [:])
            let labels = ATHLTHRouteSurface.allCases.compactMap { surface -> String? in
                guard let percent = surfaces[surface.rawValue], percent > 0 else { return nil }
                return surface.title + " " + String(percent) + " %"
            }
            if !labels.isEmpty {
                let unknown = 100 - surfaces.values.reduce(0, +)
                let values = unknown > 0 ? labels + [tr("Unknown", "Ukjent") + " \(unknown) %"] : labels
                add("surface", tr("Surface", "Underlag"), values.joined(separator: " · "), "road.lanes")
            }
        }
        if !isRoute, let duration = positive(block.durationSeconds) {
            add("duration", tr("Duration", "Varighet"),
                ATHLTHWorkoutDurationEstimator.conciseDuration(duration), "clock")
        }
        if block.kind == .run, !isRoute, block.distanceMeters == nil && block.durationSeconds == nil {
            add("open", tr("Goal", "Mål"), tr("Free", "Fri"), "flag")
        }
        if block.kind == .exercise {
            let count = block.setCount ?? 1
            if count > 0 && block.groupID == nil {
                add("sets", tr("Sets", "Sett"), String(count), "square.stack")
            }
            let individual = block.individualSetTargets?.isEmpty == false
            if let reps = block.repetitions, reps > 0, !individual {
                let value = block.targetRepetitionsMaximum.flatMap { $0 > reps ? "\(reps)–\($0)" : nil } ?? String(reps)
                add("reps", block.isPerSide
                    ? tr("Reps per side", "Reps per side")
                    : tr("Repetitions", "Repetisjoner"), value, "repeat")
            }
            if let resistance = block.targetResistanceLevel {
                add("resistance", tr("Resistance", "Motstand"), "\(resistance)/10", "dial.medium")
            } else if let weight = block.targetWeightKilograms, weight.isFinite, weight > 0, !individual {
                add("weight", tr("Weight", "Vekt"), weight.formatted(.number.precision(.fractionLength(0...2))) + " kg", "dumbbell")
            }
            if let muscle, !muscle.isEmpty { add("muscle", tr("Muscle group", "Muskelgruppe"), muscle, "figure.strengthtraining.traditional") }
            if let equipment, !equipment.isEmpty { add("equipment", tr("Equipment", "Utstyr"), equipment, "dumbbell") }
            if block.groupID == nil, block.durationSeconds == nil, block.targetRepetitionsMaximum == nil,
               block.targetResistanceLevel == nil, let volume = plannedVolume(block) {
                add("volume", tr("Planned load × reps", "Planlagt vekt × reps"),
                    volume.formatted(.number.precision(.fractionLength(0...1))) + " kg", "sum")
            }
            if count > 1, block.groupID == nil, let rest = positive(block.restBetweenSetsSeconds) {
                add("rest", tr("Between sets", "Settpause"),
                    ATHLTHWorkoutDurationEstimator.conciseDuration(rest), "pause.circle")
            }
        }
        if let pace = positive(block.targetPaceSecondsPerKilometer), pace < 86_400 {
            let secs = Int(pace.rounded())
            add("pace", tr("Target pace", "Måltempo"),
                String(format: "%d:%02d /km", secs / 60, secs % 60), "speedometer")
        }
        if let incline = block.treadmillInclinePercent, incline.isFinite {
            add("incline", tr("Incline", "Stigning"),
                incline.formatted(.number.precision(.fractionLength(0...1))) + " %", "mountain.2")
        }
        if let zone, !zone.isEmpty {
            add("zone", tr("HR target", "Pulssone"), zone, "heart")
        } else if let number = block.targetHeartRateZone, (1...5).contains(number) {
            add("zone", tr("HR target", "Pulssone"), "Z\(number)", "heart")
        }
        if let effort = block.targetEffortRPE, (1...10).contains(effort) {
            add("effort", tr("Effort", "Intensitet"), "\(effort)/10", "gauge.with.dots.needle.50percent")
        }
        return result
    }

    static func plannedVolume(_ block: WorkoutTemplateBlock) -> Double? {
        guard block.kind == .exercise, block.groupID == nil, block.durationSeconds == nil,
              block.targetRepetitionsMaximum == nil, block.targetResistanceLevel == nil else { return nil }
        let targets = ATHLTHWorkoutSetExpansion.targets(for: block)
        guard !targets.isEmpty else { return nil }
        var total = 0.0
        for target in targets {
            guard let reps = target.repetitions, reps > 0,
                  let kg = target.weightKilograms, kg.isFinite, kg > 0 else { return nil }
            total += Double(reps) * kg
        }
        if block.isPerSide { total *= 2 }
        return total.isFinite && total > 0 ? total : nil
    }

    static func format(_ kind: WorkoutBlockGroupKind, members: [WorkoutTemplateBlock]) -> [Self] {
        var values: [Self] = []
        let active = members.filter { !$0.isRestOrActiveRecovery }
        if kind == .intervals {
            values.append(Self(id: "efforts", label: tr("Efforts", "Drag"),
                               value: String(active.count), symbol: "repeat"))
            values.append(Self(id: "recovery", label: tr("Recoveries", "Pauser"),
                               value: String(members.count - active.count), symbol: "pause.circle"))
        } else {
            values.append(Self(id: "exercises", label: tr("Exercises", "Øvelser"),
                               value: String(active.count), symbol: "dumbbell"))
            if kind != .amrap && kind != .dropSet, let rounds = members.first?.groupRounds, rounds > 0 {
                values.append(Self(id: "rounds", label: tr("Rounds", "Runder"),
                                   value: String(rounds), symbol: "repeat"))
            }
            if kind.usesGroupClock, let seconds = members.first?.groupClockSeconds,
               seconds.isFinite, seconds > 0 {
                values.append(Self(id: "clock", label: kind == .emom ? tr("Per station", "Per stasjon") : tr("Time limit", "Tidsramme"),
                                   value: ATHLTHWorkoutDurationEstimator.conciseDuration(seconds), symbol: "clock"))
            }
        }
        if !kind.usesGroupClock,
           let duration = ATHLTHWorkoutDurationEstimator.previewSeconds(for: members),
           duration.isFinite, duration > 0 {
            let fixedTime = kind == .intervals && members.allSatisfy {
                $0.durationSeconds.map { $0.isFinite && $0 > 0 } == true
            }
            values.append(Self(id: "duration", label: fixedTime ? tr("Duration", "Varighet") : tr("Estimated time", "Estimert tid"),
                               value: (fixedTime ? "" : "≈ ") + ATHLTHWorkoutDurationEstimator.conciseDuration(duration), symbol: "clock"))
        }
        return values
    }
}
 
/// Shared visual identity for an exercise, route or format in the workout
/// editor. Uses existing library artwork and the cached static route trace.
struct ATHLTHWorkoutContentCard<Artwork: View>: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: String
    let category: String
    var context: String? = nil
    var summary: String? = nil
    let metrics: [ATHLTHWorkoutContentMetric]
    let artwork: Artwork
    let route: TrainingRoute?
    let step: WorkoutTemplateBlock?
    let formatMembers: [WorkoutTemplateBlock]
    var titleText: Binding<String>? = nil
    /// Metrics, by id, that the athlete can change right in the card.
    var metricControls: [String: AnyView] = [:]

    init(title: String, category: String, context: String? = nil, summary: String? = nil,
         metrics: [ATHLTHWorkoutContentMetric], route: TrainingRoute? = nil,
         step: WorkoutTemplateBlock? = nil, formatMembers: [WorkoutTemplateBlock] = [],
         titleText: Binding<String>? = nil, metricControls: [String: AnyView] = [:],
         @ViewBuilder artwork: () -> Artwork) {
        self.title = title
        self.category = category
        self.context = context
        self.summary = summary
        self.metrics = metrics
        self.route = route
        self.step = step
        self.formatMembers = formatMembers
        self.titleText = titleText
        self.metricControls = metricControls
        self.artwork = artwork()
    }

    private var ink: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHPlanDesign.ink }
    private var secondary: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHPlanDesign.secondaryInk }
    private var accent: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze }

    /// Who and what belongs with the name; the numbers share one row.
    private static var headerMetricIDs: Set<String> { ["muscle", "equipment"] }
    private static var detailMetricIDs: Set<String> { ["surface", "volume"] }
    private static var maximumStripMetrics: Int { 4 }

    private var headerMetrics: [ATHLTHWorkoutContentMetric] {
        metrics.filter { Self.headerMetricIDs.contains($0.id) }
    }

    private var stripMetrics: [ATHLTHWorkoutContentMetric] {
        // Rest is a core strength number and must not be pushed out of the row.
        let numbers = metrics.filter {
            !Self.headerMetricIDs.contains($0.id) && !Self.detailMetricIDs.contains($0.id)
        }
        let core: Set<String> = ["sets", "reps", "duration", "weight", "resistance", "rest"]
        let ordered = step?.kind == .exercise
            ? numbers.filter { core.contains($0.id) } + numbers.filter { !core.contains($0.id) }
            : numbers
        return Array(ordered.prefix(Self.maximumStripMetrics))
    }

    private var detailMetrics: [ATHLTHWorkoutContentMetric] {
        let shown = Set(stripMetrics.map(\.id)).union(Self.headerMetricIDs)
        return metrics.filter { !shown.contains($0.id) }
    }

    @ViewBuilder private var metricsStrip: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(stripMetrics) { metric in
                    if let control = metricControls[metric.id] { control } else { metricLine(metric) }
                }
            }
        } else {
            HStack(spacing: 0) {
                ForEach(stripMetrics) { metric in
                    if metric.id != stripMetrics.first?.id {
                        Rectangle().fill(accent.opacity(0.22)).frame(width: 0.75, height: 32)
                    }
                    if let control = metricControls[metric.id] { control } else { metricColumn(metric) }
                }
            }
            .padding(.vertical, 12)
            .background(accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func metricColumn(_ metric: ATHLTHWorkoutContentMetric) -> some View {
        VStack(spacing: 3) {
            Text(metric.value)
                .font(.system(.title3, design: .serif).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(metric.label)
                .font(.caption)
                .foregroundStyle(secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(metric.label)
        .accessibilityValue(metric.value)
        .accessibilityIdentifier(metricIdentifier(metric))
    }

    private func metricLine(_ metric: ATHLTHWorkoutContentMetric) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(metric.label).foregroundStyle(secondary)
                Spacer(minLength: 0)
                Text(metric.value).foregroundStyle(ink)
            }
            .lineLimit(1)
            VStack(alignment: .leading, spacing: 2) {
                Text(metric.label).foregroundStyle(secondary)
                Text(metric.value).foregroundStyle(ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(metricIdentifier(metric))
    }

    private func metricIdentifier(_ metric: ATHLTHWorkoutContentMetric) -> String {
        metric.id == "zone" ? "athlth-step-heart-rate-zone" : "athlth-step-metric-" + metric.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let headerLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 13))
            headerLayout {
                artwork.accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(category)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                        .fixedSize(horizontal: false, vertical: true)
                    if let titleText {
                        HStack(spacing: 6) {
                            TextField(ATHLTHLocalization.choose(english: "Step name", norwegian: "Navn på deløkt"),
                                      text: titleText, axis: .vertical)
                                .font(.system(.title2, design: .serif).weight(.semibold))
                                .foregroundStyle(ink)
                                .lineLimit(1...3)
                                .accessibilityIdentifier("athlth-run-step-name")
                            Image(systemName: "pencil")
                                .font(.subheadline)
                                .foregroundStyle(accent)
                                .accessibilityHidden(true)
                        }
                    } else {
                        Text(title)
                            .font(.system(.title2, design: .serif).weight(.semibold))
                            .foregroundStyle(ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                    }
                    if let context, !context.isEmpty {
                        Text(context)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("athlth-step-interval-position")
                    }
                    ForEach(headerMetrics) { metric in
                        Text(metric.value)
                            .font(metric.id == "muscle" ? .subheadline.weight(.medium) : .caption)
                            .foregroundStyle(metric.id == "muscle" ? ink : secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(metric.label + ": " + metric.value)
                            .accessibilityIdentifier(metricIdentifier(metric))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let summary, !summary.isEmpty {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("athlth-step-exercise-instructions")
            }
            if let route, route.coordinates.count >= 2 {
                ATHLTHWorkoutRouteShapeLabel(route: route)
            }
            if !formatMembers.isEmpty {
                ATHLTHWorkoutFormatTimeline(members: formatMembers)
            }
            if !stripMetrics.isEmpty { metricsStrip }
            ForEach(detailMetrics) { metricLine($0) }
            if let step, step.kind == .exercise, step.individualSetTargets?.isEmpty == false {
                Divider()
                ATHLTHWorkoutIndividualSetSummary(block: step)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthTrainPaper()
        .accessibilityIdentifier("athlth-shared-workout-details")
    }
}

/// Shape classification runs only while displaying this selected route, not
/// for every target-field edit or scrolling workout row.
private struct ATHLTHWorkoutRouteShapeLabel: View {
    let route: TrainingRoute
    @State private var shapeLabel: String?
    var body: some View {
        Group {
            if let shapeLabel {
                Label(shapeLabel, systemImage: "arrow.triangle.branch")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
        .task(id: route) {
            shapeLabel = ATHLTHRouteDetailsPolicy.shape(route).label
        }
    }

    // Keep the task on the containing view: the label is omitted until ready.
}

/// A bounded, nonanimated sequence graphic. Timed interval heights represent
/// relative planned duration; mixed/open goals use equal-size stations.
private struct ATHLTHWorkoutFormatTimeline: View {
    let members: [WorkoutTemplateBlock]
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    private var accent: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze }
    private var pauseColor: Color { ATHLTHPlanDesign.secondaryInk.opacity(0.30) }
    private var shown: [WorkoutTemplateBlock] { Array(members.prefix(16)) }

    /// The square is the bar's own color, so the two can never drift apart.
    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 2.5).fill(color).frame(width: 11, height: 11)
            Text(title).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
    }

    var body: some View {
        let timed = shown.allSatisfy { $0.durationSeconds.map { $0.isFinite && $0 > 0 } == true }
        let maximum = timed ? (shown.compactMap(\.durationSeconds).max() ?? 1) : 1
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, member in
                    let fraction = timed ? min(max((member.durationSeconds ?? 0) / maximum, 0.18), 1) : 0.8
                    RoundedRectangle(cornerRadius: 3)
                        .fill(member.isRestOrActiveRecovery ? pauseColor : accent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36 * CGFloat(fraction))
                }
            }
            .frame(height: 36, alignment: .bottom)
            .accessibilityHidden(true)
            HStack(spacing: 12) {
                legend(ATHLTHLocalization.choose(english: "Work", norwegian: "Arbeid"), accent)
                if shown.contains(where: \.isRestOrActiveRecovery) {
                    legend(ATHLTHLocalization.choose(english: "Recovery", norwegian: "Pause"), pauseColor)
                }
            }
            .font(.caption)
            if members.count > shown.count {
                Text(ATHLTHLocalization.choose(english: "First \(shown.count) of \(members.count) steps", norwegian: "Første \(shown.count) av \(members.count) deløkter"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ATHLTHWorkoutIndividualSetSummary: View {
    let block: WorkoutTemplateBlock
    var body: some View {
        let targets = ATHLTHWorkoutSetExpansion.targets(for: block)
        VStack(alignment: .leading, spacing: 6) {
            Text(ATHLTHLocalization.choose(english: "Individual sets", norwegian: "Individuelle sett"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            ForEach(Array(targets.enumerated()), id: \.offset) { index, target in
                HStack(spacing: 8) {
                    Text(ATHLTHLocalization.choose(english: "Set \(index + 1)", norwegian: "Sett \(index + 1)"))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Spacer(minLength: 4)
                    if let reps = target.repetitions, reps > 0 {
                        Text("\(reps) " + ATHLTHLocalization.choose(english: "reps", norwegian: "reps")
                             + block.perSideSuffix)
                    }
                    if let kg = target.weightKilograms, kg.isFinite, kg >= 0 {
                        Text(kg.formatted(.number.precision(.fractionLength(0...2))) + " kg")
                    }
                }
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
