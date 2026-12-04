import SwiftUI

/// Train-style workout identity and editable schedule in one compact surface.
/// The timeline remains the source of truth for duration and intensity.
struct ATHLTHPlannedWorkoutStudioHeader: View {
    @Environment(\.athlthAdvancedWorkoutColors) private var advancedColors
    @Environment(\.locale) private var locale
    @Binding var workoutName: String
    let activity: ATHLTHPlannedWorkoutType?
    let blocks: [WorkoutTemplateBlock]
    let durationMinutes: Int?
    let route: TrainingRoute?
    let scheduledAt: Binding<Date>?
    let dateSelectionLocked: Bool
    let readOnly: Bool
    let scheduleReadOnly: Bool
    let compactScheduleEditing: Bool
    let simpleMetrics: Bool
    /// Only supplied for running workouts. Other activities never expose
    /// the running environment selector.
    let runningEnvironment: Binding<RunEnvironment>?
    let sharedTrainingEnvironment: RunEnvironment?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Present only for a direct, mutually followed training partner.
    /// The editor remains the single source of truth for the workout.
    let trainingPartnerName: String?
    let collaborationInviteSent: Bool
    let collaborationInviteSending: Bool
    let onInviteToBuild: (() -> Void)?

    init(
        workoutName: Binding<String>,
        activity: ATHLTHPlannedWorkoutType?,
        blocks: [WorkoutTemplateBlock],
        durationMinutes: Int?,
        route: TrainingRoute?,
        scheduledAt: Binding<Date>?,
        dateSelectionLocked: Bool = false,
        readOnly: Bool = false,
        scheduleReadOnly: Bool = false,
        compactScheduleEditing: Bool = false,
        simpleMetrics: Bool = false,
        runningEnvironment: Binding<RunEnvironment>? = nil,
        sharedTrainingEnvironment: RunEnvironment? = nil,
        trainingPartnerName: String? = nil,
        collaborationInviteSent: Bool = false,
        collaborationInviteSending: Bool = false,
        onInviteToBuild: (() -> Void)? = nil
    ) {
        _workoutName = workoutName
        self.activity = activity
        self.blocks = blocks
        self.durationMinutes = durationMinutes
        self.route = route
        self.scheduledAt = scheduledAt
        self.dateSelectionLocked = dateSelectionLocked
        self.readOnly = readOnly
        self.scheduleReadOnly = scheduleReadOnly
        self.compactScheduleEditing = compactScheduleEditing
        self.simpleMetrics = simpleMetrics
        self.runningEnvironment = runningEnvironment
        self.sharedTrainingEnvironment = sharedTrainingEnvironment
        self.trainingPartnerName = trainingPartnerName
        self.collaborationInviteSent = collaborationInviteSent
        self.collaborationInviteSending = collaborationInviteSending
        self.onInviteToBuild = onInviteToBuild
    }

    private struct MetricsKey: Equatable {
        let blocks: [WorkoutTemplateBlock]
        let walking: Bool
        let sharedEnvironment: RunEnvironment?
    }

    private struct Metrics {
        let durationRange: ClosedRange<TimeInterval>?
        let seconds: TimeInterval?
        let distance: ATHLTHPlannedWorkoutMetrics.DistancePreview?
        let location: ATHLTHPlannedWorkoutMetrics.RunningLocation?
        let pace: Double?
        let variablePace: Bool
        let zone: ClosedRange<Int>?
        let legacyFourByFour: Bool
        let incline: ClosedRange<Double>?
    }

    // One view-local, non-publishing entry. No live sensor or execution data
    // is cached. Text remains formatted using the current locale.
    @State private var metricsMemo = ATHLTHProjectionMemo<MetricsKey, Metrics>()

    private var headerMetrics: Metrics {
        let key = MetricsKey(blocks: blocks, walking: activity == .walking, sharedEnvironment: sharedTrainingEnvironment)
        return metricsMemo.value(for: key) {
            let signpost = ATHLTHPerformance.begin("WorkoutStudioHeaderMetrics")
            defer { ATHLTHPerformance.end("WorkoutStudioHeaderMetrics", id: signpost) }
            let range = ATHLTHWorkoutDurationEstimator.previewDurationRange(
                for: blocks, defaultActivity: defaultCardioActivity)
            let efforts = blocks.filter { $0.kind == .run && !$0.isRestOrActiveRecovery }
            let zone = ATHLTHPlannedWorkoutMetrics.plannedHeartRateZoneRange(
                for: efforts.isEmpty ? blocks : efforts)
            return Metrics(
                durationRange: range,
                seconds: ATHLTHWorkoutDurationEstimator.previewSeconds(
                    for: blocks, defaultActivity: defaultCardioActivity),
                distance: ATHLTHPlannedWorkoutMetrics.previewDistance(
                    for: blocks, defaultActivity: defaultCardioActivity),
                location: ATHLTHPlannedWorkoutMetrics.runningLocation(for: blocks, sharedEnvironment: sharedTrainingEnvironment),
                pace: ATHLTHPlannedWorkoutMetrics.commonPaceSecondsPerKilometer(for: blocks),
                variablePace: ATHLTHPlannedWorkoutMetrics.hasVariablePace(for: blocks),
                zone: zone,
                legacyFourByFour: zone == nil && ATHLTHCompoundExerciseCatalog.fourByFourRecovery(blocks) != nil,
                incline: ATHLTHPlannedWorkoutMetrics.treadmillInclineRange(for: blocks)
            )
        }
    }

    private var ink: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : ATHLTHTrainDesign.ink }
    private var bronze: Color { advancedColors ? ATHLTHAdvancedWorkoutPalette.accentInk : ATHLTHTrainDesign.bronze }

    private var defaultCardioActivity: WorkoutCardioActivity {
        activity == .walking ? .walking : .running
    }

    private func plannedDurationText(_ metrics: Metrics) -> String {
        if let uncertainty = metrics.durationRange {
            let lower = Int((uncertainty.lowerBound / 60).rounded())
            let upper = Int((uncertainty.upperBound / 60).rounded())
            if lower < upper {
                return "~ \(lower)–\(upper) min"
            }
        }
        if let seconds = metrics.seconds {
            return "~ " + ATHLTHWorkoutDurationEstimator.conciseDuration(seconds)
        }
        return durationMinutes.map { "~ \($0) min" } ?? "–"
    }

    private func distanceText(_ previewDistance: ATHLTHPlannedWorkoutMetrics.DistancePreview?) -> String {
        guard let previewDistance else { return "–" }
        let kilometers = previewDistance.kilometers
        let number = kilometers.formatted(
            .number.precision(.fractionLength(1)).locale(locale)
        )
        return (previewDistance.usesEstimatedDistance ? "~ " : "") + number + " km"
    }

     /// Never display an inferred average as the athlete's target tempo.
    /// Estimation may use duration, distance and intensity in the background,
    /// but this metric reflects only an explicitly configured pace.
    private func paceText(_ commonPace: Double?) -> String {
        guard let pace = commonPace, pace.isFinite, pace > 0 else {
            return "–"
        }
        let rounded = Int(pace.rounded())
        let seconds = rounded % 60
        return "\(rounded / 60):" + (seconds < 10 ? "0" : "") + "\(seconds)"
    }

    private func treadmillSpeedText(_ commonPace: Double?) -> String? {
        guard let commonPace else { return nil }
        let value = 3_600 / commonPace
        return value.formatted(
            .number.precision(.fractionLength(1)).locale(locale)
        ) + (ATHLTHLocalization.isNorwegian ? " km/t" : " km/h")
    }

    private func runningLocationText(_ runningLocation: ATHLTHPlannedWorkoutMetrics.RunningLocation?) -> String? {
        guard let runningLocation else { return nil }
        switch runningLocation {
        case .outdoor:
            return ATHLTHLocalization.choose(english: "Outdoor", norwegian: "Ute")
        case .indoor:
            return ATHLTHLocalization.choose(english: "Indoor", norwegian: "Innendørs")
        case .treadmill:
            return ATHLTHLocalization.choose(english: "Treadmill", norwegian: "Tredemølle")
        case .mixed:
            return ATHLTHLocalization.choose(
                english: "Indoor + outdoor", norwegian: "Ute + inne"
            )
        }
    }

    private func runningLocationSymbol(_ runningLocation: ATHLTHPlannedWorkoutMetrics.RunningLocation?) -> String {
        switch runningLocation {
        case .treadmill: return "figure.run.treadmill"
        case .indoor: return "house"
        case .outdoor: return "tree"
        case .mixed, .none: return "figure.mixed.cardio"
        }
    }

    private func zoneText(_ metrics: Metrics) -> String {
        let range = metrics.zone
        let letter = ATHLTHLocalization.isNorwegian ? "S" : "Z"
        if let range {
            return range.lowerBound == range.upperBound
                ? "\(letter)\(range.lowerBound)"
                : "\(letter)\(range.lowerBound)–\(letter)\(range.upperBound)"
        }
        // Older 4×4 library recipes may have duration but no zone metadata.
        // This is estimated protocol guidance, never measured heart rate.
        if metrics.legacyFourByFour {
            return "\(letter)4–\(letter)5"
        }
        return "–"
    }

    private func inclineText(_ metrics: Metrics) -> String {
        guard let range = metrics.incline else { return "–" }
        func format(_ value: Double) -> String {
            value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
        }
        if range.upperBound - range.lowerBound < 0.01 {
            return format(range.lowerBound) + " %"
        }
        return format(range.lowerBound) + "–" + format(range.upperBound) + " %"
    }

    var body: some View {
        let metrics = headerMetrics
        let previewDistance = metrics.distance
        let runningLocation = metrics.location
        let paceText = self.paceText(metrics.pace)
        let plannedDurationText = self.plannedDurationText(metrics)
        let distanceText = self.distanceText(previewDistance)
        let zoneText = self.zoneText(metrics)
        let inclineText = self.inclineText(metrics)
        let detected = ATHLTHUnifiedActivityProfile.detected(
            blocks: blocks, fallbackKind: activity?.scratchWorkoutKind ?? .custom)
        // Explicit quick starts and saved read-only sessions may have no
        // authored blocks; preserve their known activity. New planned
        // workouts stay neutral until an actual movement is added.
        let knownActivity = readOnly || scheduledAt == nil ? activity : nil
        // Planlegg økt and Quick Run now render the same shared
        // workout-details card. The planned date is editable, whereas
        // Quick Run continues to show a read-only start-now timestamp.
        return ATHLTHWorkoutDetailsCard(
            activityTitle: detected?.displayTitle ?? knownActivity?.title ?? ATHLTHLocalization.choose(
                english: "Your workout", norwegian: "Din økt"
            ),
            symbol: detected?.displaySymbol ?? knownActivity?.symbol ?? "list.bullet.rectangle",
            name: readOnly ? nil : $workoutName,
            scheduledAt: scheduledAt,
            namePlaceholder: detected == nil && knownActivity == nil
                ? ATHLTHLocalization.choose(english: "Workout name (optional)", norwegian: "Øktnavn (valgfritt)")
                : ATHLTHWorkoutNameSuggestion.suggested(
                    activity: activity,
                    blocks: blocks,
                    durationMinutes: durationMinutes,
                    routeTitle: route?.title
                ),
            showsTimingLabel: scheduledAt != nil,
            scheduleEditable: !readOnly && !scheduleReadOnly,
            dateSelectionLocked: dateSelectionLocked
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if readOnly {
                    Text(workoutName)
                        .font(.system(.title3, design: .serif, weight: .semibold))
                        .foregroundStyle(ink)
                }
                if let trainingPartnerName {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: "person.2.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(bronze)
                            .frame(width: 38, height: 38)
                            .background(
                                (advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface),
                                in: RoundedRectangle(cornerRadius: 12)
                            )

                        VStack(alignment: .leading, spacing: 3) {
                            Text(ATHLTHLocalization.choose(
                                english: "TRAINING WITH",
                                norwegian: "TRENER SAMMEN MED"
                            ))
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.0)
                            .foregroundStyle(.secondary)
                            Text(trainingPartnerName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ink)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if collaborationInviteSent {
                            Label(ATHLTHLocalization.choose(
                                english: "Invited",
                                norwegian: "Invitert"
                            ), systemImage: "checkmark.circle.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(bronze)
                        }
                    }
                    .accessibilityIdentifier("athlth-workout-partner-in-details")

                    if let onInviteToBuild {
                        Button(action: onInviteToBuild) {
                            HStack(spacing: 8) {
                                if collaborationInviteSending {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: collaborationInviteSent
                                          ? "checkmark.circle.fill" : "paperplane")
                                }
                                Text(collaborationInviteSent
                                     ? ATHLTHLocalization.choose(
                                        english: "Invitation sent · build together",
                                        norwegian: "Invitasjon sendt · bygg sammen")
                                     : ATHLTHLocalization.choose(
                                        english: "Invite to build workout together",
                                        norwegian: "Inviter til å bygge økt sammen"))
                                    .lineLimit(2)
                                Spacer(minLength: 0)
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(collaborationInviteSent
                                             ? bronze : (advancedColors ? ATHLTHAdvancedWorkoutPalette.ink : .white))
                            .padding(.horizontal, 13)
                            .frame(maxWidth: .infinity, minHeight: 45)
                            .background(
                                collaborationInviteSent
                                    ? (advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface)
                                    : (advancedColors ? ATHLTHAdvancedWorkoutPalette.gold : bronze),
                                in: RoundedRectangle(cornerRadius: 12)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(collaborationInviteSent || collaborationInviteSending)
                        .accessibilityIdentifier("athlth-invite-to-build-workout")

                        Text(ATHLTHLocalization.choose(
                            english: "Your friend can add exercises and suggest changes before the workout starts. You approve changes in Messages.",
                            norwegian: "Vennen kan legge til øvelser og foreslå endringer før økten starter. Du godkjenner forslag i Meldinger."
                        ))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                    Divider().overlay((advancedColors ? ATHLTHAdvancedWorkoutPalette.rule : ATHLTHPlanDesign.outline).opacity(0.5))
                }
                let paceValue = metrics.variablePace
                    ? ATHLTHLocalization.choose(english: "Varied", norwegian: "Varierer")
                    : (paceText == "–" ? "–" : paceText + " /km")
                if simpleMetrics && !readOnly {
                    basicMetrics(location: runningLocation, duration: plannedDurationText,
                        distance: distanceText, pace: paceValue, incline: inclineText, zone: zoneText)
                } else if (dateSelectionLocked || readOnly) && !showsCardioMetrics {
                    HStack(spacing: 4) {
                        if let runningLocation {
                            metric(self.runningLocationSymbol(runningLocation),
                                ATHLTHLocalization.choose(english: "Setting", norwegian: "Miljø"),
                                shortLocationTitle(runningLocation))
                        }
                        metric("clock", ATHLTHLocalization.choose(
                            english: "Duration", norwegian: "Varighet"
                        ), plannedDurationText)
                        metric("list.bullet", ATHLTHLocalization.choose(
                            english: "Steps", norwegian: "Deløkter"
                        ), String(blocks.count))
                    }
                    .padding(10)
                    .background((advancedColors ? ATHLTHAdvancedWorkoutPalette.paleGold : ATHLTHPlanDesign.selectedSurface).opacity(0.65),
                                in: RoundedRectangle(cornerRadius: 12))
                } else {
                    let showEnvironment = runningLocation != nil || (!readOnly && runningEnvironment != nil)
                    ViewThatFits(in: .horizontal) {
                        if !dynamicTypeSize.isAccessibilitySize {
                            HStack(alignment: .top, spacing: 2) {
                                workoutMetricsRow(location: runningLocation, duration: plannedDurationText,
                                    distance: distanceText, pace: paceValue, incline: inclineText, zone: zoneText)
                            }
                            .frame(minWidth: showEnvironment ? 270 : 225, maxWidth: .infinity)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top),
                            count: dynamicTypeSize.isAccessibilitySize ? 2 : 3), spacing: 10) {
                            workoutMetricsRow(location: runningLocation, duration: plannedDurationText,
                                distance: distanceText, pace: paceValue, incline: inclineText, zone: zoneText)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                if ATHLTHThreeMinuteAllOut.isRunningTest(
                    title: workoutName, blocks: blocks
                ) {
                    ATHLTHThreeMinuteAllOutProtocol()
                }

                if previewDistance?.usesAssumedPace == true {
                    Text(ATHLTHLocalization.choose(
                        english: "Distance is estimated from the available duration and intensity. Pace is shown only when you set a target.",
                        norwegian: "Distanse estimeres fra tilgjengelig tid og intensitet. Tempo vises først når du setter et måltempo."
                    ))
                    .font(.system(size: 10))
                    .foregroundStyle((advancedColors ? ATHLTHAdvancedWorkoutPalette.secondary : ATHLTHPlanDesign.secondaryInk))
                }


            }
        }
        .accessibilityIdentifier("athlth-planned-shared-workout-details")
    }

    /// Basic gives the shared training environment, time and distance equal
    /// width. Real additional targets get a separate full-width row rather
    /// than squeezing six columns into the phone's compact card.
    private func basicMetrics(location: ATHLTHPlannedWorkoutMetrics.RunningLocation?,
        duration: String, distance: String, pace: String, incline: String, zone: String) -> some View {
        VStack(spacing: 12) {
            basicMetricLayout {
                if let runningEnvironment {
                    compactEnvironmentMenu(runningEnvironment)
                        .frame(maxWidth: .infinity, alignment: .top)
                } else if let location {
                    metric(runningLocationSymbol(location),
                        ATHLTHLocalization.choose(english: "Setting", norwegian: "Miljø"),
                        shortLocationTitle(location))
                }
                metric("clock", ATHLTHLocalization.choose(english: "Duration", norwegian: "Varighet"), duration)
                if showsCardioMetrics || distance != "–" || compactScheduleEditing {
                    metric("point.topleft.down.to.point.bottomright.curvepath",
                        ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"), distance)
                } else {
                    metric("list.bullet", ATHLTHLocalization.choose(english: "Steps", norwegian: "Deløkter"),
                        String(blocks.count))
                }
            }
            if pace != "–" || incline != "–" || zone != "–" {
                basicMetricLayout {
                    if pace != "–" {
                        metric("speedometer", ATHLTHLocalization.choose(english: "Pace", norwegian: "Tempo"), pace)
                    }
                    if incline != "–" {
                        metric("mountain.2", ATHLTHLocalization.choose(english: "Incline", norwegian: "Stigning"), incline)
                    }
                    if zone != "–" {
                        metric("heart", ATHLTHLocalization.choose(english: "Zone", norwegian: "Sone"), zone)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("athlth-basic-workout-metrics")
    }

    private func basicMetricLayout<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        // Keep columns equal and centered; switch to vertical presentation
        // only for narrow windows or accessibility text sizes.
        let row = content()
        return ViewThatFits(in: .horizontal) {
            if !dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 8) { row }
                    .frame(maxWidth: .infinity)
            }
            VStack(spacing: 10) { row }
                .frame(maxWidth: .infinity)
        }
    }

    private func shortLocationTitle(_ value: ATHLTHPlannedWorkoutMetrics.RunningLocation) -> String {
        if value == .indoor { return ATHLTHLocalization.choose(english: "Indoor", norwegian: "Inne") }
        return runningLocationText(value) ?? "–"
    }

    @ViewBuilder
    private func workoutMetricsRow(location: ATHLTHPlannedWorkoutMetrics.RunningLocation?,
        duration: String, distance: String, pace: String, incline: String, zone: String) -> some View {
        if !readOnly, let runningEnvironment {
            compactEnvironmentMenu(runningEnvironment)
                .frame(maxWidth: .infinity)
        } else if let location {
            metric(runningLocationSymbol(location),
                   ATHLTHLocalization.choose(english: "Setting", norwegian: "Miljø"),
                   shortLocationTitle(location))
        }
        metric("clock", ATHLTHLocalization.choose(english: "Duration", norwegian: "Varighet"), duration)
        metric("point.topleft.down.to.point.bottomright.curvepath",
               ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"), distance)
        metric("speedometer", ATHLTHLocalization.choose(english: "Pace", norwegian: "Tempo"), pace)
        metric("mountain.2", ATHLTHLocalization.choose(english: "Incline", norwegian: "Stigning"), incline)
        metric("heart", ATHLTHLocalization.choose(english: "Zone", norwegian: "Sone"), zone)
    }

    private func environmentTitle(_ value: RunEnvironment) -> String {
        switch value {
        case .outdoor: return ATHLTHLocalization.choose(english: "Outdoor", norwegian: "Ute")
        case .indoor: return ATHLTHLocalization.choose(english: "Indoor", norwegian: "Inne")
        case .treadmill: return ATHLTHLocalization.choose(english: "Treadmill", norwegian: "Tredemølle")
        }
    }

    private func environmentIcon(_ value: RunEnvironment) -> String {
        switch value {
        case .outdoor: return "tree"
        case .indoor: return "house"
        case .treadmill: return "figure.run.treadmill"
        }
    }

    private func compactEnvironmentMenu(_ environment: Binding<RunEnvironment>) -> some View {
        Menu {
            ForEach([RunEnvironment.outdoor, .indoor, .treadmill], id: \.self) { value in
                Button {
                    environment.wrappedValue = value
                } label: {
                    HStack {
                        Label(environmentTitle(value), systemImage: environmentIcon(value))
                        if environment.wrappedValue == value {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            metric(environmentIcon(environment.wrappedValue),
                   ATHLTHLocalization.choose(english: "Setting", norwegian: "Miljø") + " ⌄",
                   environmentTitle(environment.wrappedValue))
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Running environment", norwegian: "Løpemiljø"))
        .accessibilityValue(environmentTitle(environment.wrappedValue))
        .accessibilityIdentifier("athlth-workout-running-environment")
    }

    private var showsCardioMetrics: Bool {
        activity == .running || activity == .walking || activity == .cycling ||
            blocks.contains { $0.kind == .run }
    }

    private func metric(
        _ symbol: String, _ title: String, _ value: String
    ) -> some View {
        VStack(alignment: .center, spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundStyle(bronze)
                .accessibilityHidden(true)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(minWidth: 43, maxWidth: .infinity, alignment: .top)
        .padding(.horizontal, 1)
        .accessibilityElement(children: .combine)
    }
}
