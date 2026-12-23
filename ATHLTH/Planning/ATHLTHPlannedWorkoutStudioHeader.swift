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
    @ScaledMetric(relativeTo: .subheadline) private var metricIconHeight: CGFloat = 22
    @ScaledMetric(relativeTo: .subheadline) private var metricValueHeight: CGFloat = 21
    @ScaledMetric(relativeTo: .caption2) private var metricLabelHeight: CGFloat = 15
    /// Present only for a direct, mutually followed training partner.
    /// The editor remains the single source of truth for the workout.
    let trainingPartnerName: String?
    let trainingPartnerID: UUID?
    let trainingPartnerProfile: SocialProfileCard?
    @State private var showingTrainingPartnerProfile = false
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
        trainingPartnerID: UUID? = nil,
        trainingPartnerProfile: SocialProfileCard? = nil,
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
        self.trainingPartnerID = trainingPartnerID
        self.trainingPartnerProfile = trainingPartnerProfile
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
        let duration: ATHLTHWorkoutDurationEstimator.OverviewDuration?
        let distance: ATHLTHPlannedWorkoutMetrics.DistancePreview?
        let location: ATHLTHPlannedWorkoutMetrics.RunningLocation?
        let pace: Double?
        let variablePace: Bool
        let zone: ATHLTHPlannedWorkoutMetrics.OverviewZone?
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
            let zone = ATHLTHPlannedWorkoutMetrics.overviewHeartRateZone(for: blocks)
            return Metrics(
                durationRange: range,
                duration: ATHLTHWorkoutDurationEstimator.overviewDuration(
                    for: blocks, defaultActivity: defaultCardioActivity),
                distance: ATHLTHPlannedWorkoutMetrics.overviewDistance(
                    for: blocks, defaultActivity: defaultCardioActivity),
                location: ATHLTHPlannedWorkoutMetrics.runningLocation(for: blocks, sharedEnvironment: sharedTrainingEnvironment),
                pace: ATHLTHPlannedWorkoutMetrics.commonPaceSecondsPerKilometer(for: blocks),
                variablePace: ATHLTHPlannedWorkoutMetrics.hasVariablePace(for: blocks),
                zone: zone,
                legacyFourByFour: zone == nil && ATHLTHCompoundExerciseCatalog.fourByFourRecovery(blocks) != nil,
                incline: ATHLTHPlannedWorkoutMetrics.overviewInclineRange(for: blocks)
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
        if let estimate = metrics.duration {
            return "~ " + ATHLTHWorkoutDurationEstimator.conciseDuration(estimate.seconds) +
                (estimate.isPartial ? " +" : "")
        }
        // A calendar slot is not an exercise target for free training.
        return blocks.isEmpty && readOnly ? (durationMinutes.map { "~ \($0) min" } ?? "–") : "–"
    }

    private func distanceText(_ previewDistance: ATHLTHPlannedWorkoutMetrics.DistancePreview?) -> String {
        guard let previewDistance else { return "–" }
        let kilometers = previewDistance.kilometers
        let number = kilometers.formatted(
            .number.precision(.fractionLength(1)).locale(locale)
        )
        return (previewDistance.usesEstimatedDistance ? "~ " : "") + number + " km" +
            (previewDistance.isPartial ? " +" : "")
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
                english: "Indoor + outdoor", norwegian: "Inne og ute"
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
        let letter = ATHLTHLocalization.isNorwegian ? "S" : "Z"
        if let zone = metrics.zone {
            let range = zone.range
            return (zone.isEstimated ? "~ " : "") + (range.lowerBound == range.upperBound
                ? "\(letter)\(range.lowerBound)"
                : "\(letter)\(range.lowerBound)–\(letter)\(range.upperBound)")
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
            showsActivityArtwork: false,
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
                    Group {
                        if trainingPartnerID != nil {
                            Button { showingTrainingPartnerProfile = true } label: {
                                partnerRow(name: trainingPartnerName, showsChevron: true)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint(ATHLTHLocalization.choose(english: "Opens profile", norwegian: "Åpner profilen"))
                        } else {
                            partnerRow(name: trainingPartnerName, showsChevron: false)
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
                adaptiveMetrics(location: runningLocation, duration: plannedDurationText,
                    distance: distanceText, pace: paceValue, incline: inclineText, zone: zoneText)
                if ATHLTHThreeMinuteAllOut.isRunningTest(
                    title: workoutName, blocks: blocks
                ) {
                    ATHLTHThreeMinuteAllOutProtocol()
                }

            }
        }
        .accessibilityIdentifier("athlth-planned-shared-workout-details")
        .sheet(isPresented: $showingTrainingPartnerProfile) {
            if let trainingPartnerID {
                NavigationStack {
                    FriendProfileView(userID: trainingPartnerID)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) {
                                    showingTrainingPartnerProfile = false
                                }
                            }
                        }
                }
            }
        }
    }

    private func partnerRow(name: String, showsChevron: Bool) -> some View {
        HStack(spacing: 10) {
            if let trainingPartnerProfile {
                SocialAvatar(profile: trainingPartnerProfile, size: 44)
                    .accessibilityHidden(true)
            } else {
                Text(String(name.prefix(1)).uppercased())
                    .font(.headline.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .foregroundStyle(bronze)
                    .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(ATHLTHLocalization.choose(english: "Training with", norwegian: "Trener sammen med"))
                    .font(.caption).foregroundStyle(.secondary)
                Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)
                if collaborationInviteSent {
                    Label(ATHLTHLocalization.choose(english: "Invited", norwegian: "Invitert"),
                          systemImage: "checkmark.circle.fill")
                        .font(.caption2.weight(.medium)).foregroundStyle(bronze)
                }
            }
            Spacer(minLength: 4)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// Count authored exercise rows once, not expanded sets, rounds or pauses.
    private var exerciseCount: Int {
        ATHLTHPlannedWorkoutMetrics.authoredMovementCount(for: blocks)
    }

    private func adaptiveMetrics(location: ATHLTHPlannedWorkoutMetrics.RunningLocation?,
        duration: String, distance: String, pace: String, incline: String, zone: String) -> some View {
        basicMetricLayout {
                if !readOnly, let runningEnvironment {
                    compactEnvironmentMenu(runningEnvironment)
                } else if let location {
                    metric(runningLocationSymbol(location),
                        ATHLTHLocalization.choose(english: "Setting", norwegian: "Miljø"),
                        shortLocationTitle(location))
                }
                metric("clock", ATHLTHLocalization.choose(english: "Duration", norwegian: "Varighet"), duration)
                if exerciseCount > 0 {
                    metric("dumbbell", ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser"), String(exerciseCount))
                }
                if showsCardioMetrics {
                    metric("point.topleft.down.to.point.bottomright.curvepath",
                        ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse"), distance)
                }
                if showsCardioMetrics && (!simpleMetrics || pace != "–") {
                    metric("speedometer", ATHLTHLocalization.choose(english: "Pace", norwegian: "Tempo"), pace)
                }
                if incline != "–" {
                    metric("mountain.2", ATHLTHLocalization.choose(english: "Incline", norwegian: "Stigning"), incline)
                }
                if zone != "–" {
                    metric("heart", ATHLTHLocalization.choose(english: "Zone", norwegian: "Sone"), zone)
                }
        }
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier(simpleMetrics ? "athlth-basic-workout-metrics" : "athlth-advanced-workout-metrics")
    }

    @ViewBuilder
    private func basicMetricLayout<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let row = content()
        if dynamicTypeSize.isAccessibilitySize {
            // The largest text sizes cannot be compressed and stay readable.
            ViewThatFits(in: .horizontal) {
                ATHLTHWorkoutMetricRow(compresses: false) { row }
                    .frame(maxWidth: .infinity)
                ScrollView(.horizontal, showsIndicators: false) {
                    ATHLTHWorkoutMetricRow(compresses: false) { row }
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        } else {
            // Always one fixed line. A new metric makes the others narrower.
            ATHLTHWorkoutMetricRow(compresses: true) { row }
                .frame(maxWidth: .infinity)
        }
    }

    private func shortLocationTitle(_ value: ATHLTHPlannedWorkoutMetrics.RunningLocation) -> String {
        if value == .indoor { return ATHLTHLocalization.choose(english: "Indoor", norwegian: "Inne") }
        return runningLocationText(value) ?? "–"
    }

    private func environmentTitle(_ value: RunEnvironment) -> String {
        switch value {
        case .outdoor: return ATHLTHLocalization.choose(english: "Outdoor", norwegian: "Ute")
        case .indoor, .treadmill: return ATHLTHLocalization.choose(english: "Indoor", norwegian: "Innendørs")
        }
    }

    private func environmentIcon(_ value: RunEnvironment) -> String {
        switch value {
        case .outdoor: return "tree"
        case .indoor, .treadmill: return "house"
        }
    }

    private func compactEnvironmentMenu(_ environment: Binding<RunEnvironment>) -> some View {
        let location = ATHLTHPlannedWorkoutMetrics.workoutLocation(for: blocks, defaultIndoor: environment.wrappedValue != .outdoor)
        return Menu {
            ForEach([RunEnvironment.outdoor, .indoor], id: \.self) { value in
                Button {
                    environment.wrappedValue = value
                } label: {
                    HStack {
                        Label(environmentTitle(value), systemImage: environmentIcon(value))
                        if (location == .outdoor && value == .outdoor) || (location == .indoor && value == .indoor) {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            metric(runningLocationSymbol(location),
                   ATHLTHLocalization.choose(english: "Setting", norwegian: "Miljø") + " ⌄",
                   shortLocationTitle(location))
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Workout environment", norwegian: "Miljø for økten"))
        .accessibilityValue(runningLocationText(location) ?? "–")
        .accessibilityIdentifier("athlth-workout-running-environment")
    }

    private var showsCardioMetrics: Bool {
        // Once content exists, the authored recipe wins over the entry type.
        if !blocks.isEmpty {
            return blocks.contains { $0.kind == .run && !$0.isRestOrActiveRecovery }
        }
        return activity == .running || activity == .walking
    }

    private func metric(
        _ symbol: String, _ title: String, _ value: String
    ) -> some View {
        VStack(alignment: .center, spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundStyle(bronze)
                .frame(height: metricIconHeight, alignment: .center)
                .accessibilityHidden(true)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(height: metricValueHeight, alignment: .center)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .frame(height: metricLabelHeight, alignment: .center)
        }
        .frame(minWidth: 32, alignment: .top)
        .padding(.horizontal, 1)
        .accessibilityElement(children: .combine)
        .accessibilityHint(value.hasSuffix("+") ? ATHLTHLocalization.choose(
            english: "Additional open-ended activity is not included in the estimate.",
            norwegian: "Aktivitet uten sluttmål kommer i tillegg til estimatet.") : "")
    }
}


/// Metrics share one line. Columns are equal while everything fits, follow
/// their own text when space is short, and finally shrink by the same share.
private struct ATHLTHWorkoutMetricRow: Layout {
    let compresses: Bool

    private func spacing(_ count: Int) -> CGFloat { compresses && count > 4 ? 4 : 8 }

    private func columns(_ subviews: Subviews, width: CGFloat?) -> [CGFloat] {
        let natural = subviews.map { max(44, $0.sizeThatFits(.unspecified).width.rounded(.up)) }
        let widest = natural.max() ?? 44
        let equal = natural.map { _ in widest }
        guard let width else { return equal }
        let count = CGFloat(natural.count)
        let available = max(0, width - spacing(natural.count) * (count - 1))
        if widest * count <= available || !compresses {
            return natural.map { _ in max(widest, available / count) }
        }
        let total = natural.reduce(0, +)
        if total <= available {
            let extra = (available - total) / count
            return natural.map { $0 + extra }
        }
        return natural.map { $0 * available / total }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                      cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let proposed = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let widths = columns(subviews, width: proposed)
        let height = zip(subviews, widths).map { view, width in
            view.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }.max() ?? 0
        return CGSize(
            width: widths.reduce(0, +) + spacing(widths.count) * CGFloat(widths.count - 1),
            height: height
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let widths = columns(subviews, width: bounds.width)
        var x = bounds.minX
        for (view, width) in zip(subviews, widths) {
            view.place(at: CGPoint(x: x + width / 2, y: bounds.minY), anchor: .top,
                       proposal: ProposedViewSize(width: width, height: nil))
            x += width + spacing(widths.count)
        }
    }
}
