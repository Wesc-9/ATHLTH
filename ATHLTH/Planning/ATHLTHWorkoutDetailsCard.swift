import SwiftUI

/// Shared identity and setup card for Quick Train. Planned sessions can
/// supply their scheduled date; immediate sessions show a compact, read-only
/// start-now label instead of date/time pickers.
struct ATHLTHWorkoutDetailsCard<Details: View>: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    let activityTitle: String
    let symbol: String
    var routeArtwork: TrainingRoute? = nil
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
            .font(.system(size: 9, weight: .bold))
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
                } else {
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
                      isRoute: Bool, zone: String?) -> [Self] {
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
        }
        if !isRoute, let duration = positive(block.durationSeconds) {
            add("duration", tr("Duration", "Varighet"),
                ATHLTHWorkoutDurationEstimator.conciseDuration(duration), "clock")
        }
        if block.kind == .run, !isRoute, block.distanceMeters == nil && block.durationSeconds == nil {
            add("open", tr("Goal", "Mål"), tr("No end goal", "Uten delmål"), "flag")
        }
        if block.kind == .exercise {
            let count = block.setCount ?? 1
            if count > 0 && block.groupID == nil {
                add("sets", tr("Sets", "Sett"), String(count), "square.stack")
            }
            if let reps = block.repetitions, reps > 0 {
                let value = block.targetRepetitionsMaximum.flatMap { $0 > reps ? "\(reps)–\($0)" : nil } ?? String(reps)
                add("reps", tr("Repetitions", "Repetisjoner"), value, "repeat")
            }
            if let resistance = block.targetResistanceLevel {
                add("resistance", tr("Resistance", "Motstand"), "\(resistance)/10", "dial.medium")
            } else if let weight = block.targetWeightKilograms, weight.isFinite, weight >= 0 {
                add("weight", tr("Weight", "Vekt"), weight.formatted(.number.precision(.fractionLength(0...2))) + " kg", "dumbbell")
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

    init(title: String, category: String, context: String? = nil, summary: String? = nil,
         metrics: [ATHLTHWorkoutContentMetric], @ViewBuilder artwork: () -> Artwork) {
        self.title = title
        self.category = category
        self.context = context
        self.summary = summary
        self.metrics = metrics
        self.artwork = artwork()
    }

    private var ink: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHPlanDesign.ink }
    private var secondary: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHPlanDesign.secondaryInk }
    private var accent: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze }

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
                    Text(title)
                        .font(.system(.title2, design: .serif).weight(.semibold))
                        .foregroundStyle(ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let context, !context.isEmpty {
                        Text(context)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("athlth-step-interval-position")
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
            if !metrics.isEmpty {
                Divider()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 220 : 100), spacing: 10, alignment: .leading)], alignment: .leading, spacing: 12) {
                    ForEach(metrics) { metric in
                        VStack(alignment: .leading, spacing: 5) {
                            Label(metric.label, systemImage: metric.symbol)
                                .font(.caption)
                                .foregroundStyle(secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(metric.value)
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier(metric.id == "zone" ? "athlth-step-heart-rate-zone" : "athlth-step-metric-" + metric.id)
                    }
                }
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthTrainPaper()
        .accessibilityIdentifier("athlth-shared-workout-details")
    }
}
