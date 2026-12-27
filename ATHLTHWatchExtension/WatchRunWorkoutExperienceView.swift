import MapKit
import SwiftUI
import AVFoundation

/// The run-first Apple Watch experience.
///
/// The workout engine remains owned by `WatchWorkoutManager`. This view is
/// intentionally presentation-only so HealthKit recording can continue even
/// when WatchConnectivity or the iPhone is unavailable.
struct WatchRunWorkoutExperienceView: View {
    @EnvironmentObject private var workoutManager:
        WatchWorkoutManager
    @Environment(\.isLuminanceReduced)
    private var isLuminanceReduced

    @State private var selectedPage = 0
    @State private var prioritizesFreeControls: Bool?

    // Free workouts prioritize controls. Structured and social workouts
    // retain their existing metric, competition and interval page order.
    private var isFreeEnduranceWorkout: Bool {
        workoutManager.simplePresentation != false &&
        workoutManager.structuredRunningWorkout?.steps.isEmpty != false &&
        workoutManager.plannedRoute == nil &&
        workoutManager.ghostRaceTitle == nil &&
        workoutManager.liveSurfaceContext.liveGhost == nil &&
        workoutManager.liveSurfaceContext.challenge == nil
    }
    @State private var beltSpeedDraft = 10.0

    private var prefersDistanceFirst: Bool {
        ATHLTHWatchDisplayPreferences.prefersDistance(
            kind: workoutManager.kind,
            configuration: workoutManager.liveSurfaceConfiguration
        )
    }


    @State private var coachOutputName: String?
    @State private var confirmingEnd = false
    @State private var showingQuickActions = false
    @State private var nativeAddContext: WatchWorkoutManager.NativeEnduranceAddContext?
    @State private var walkingDirectionsRequest: WatchWalkingDirectionsRequest?
    @State private var showingAutomaticIndoorSuggestion = false
    @State private var showingManualIndoorChoice = false
    /// Raising the wrist rebuilds the pages. The chosen page must stay.
    @State private var choseStartingPage = false

    var body: some View {
        Group {
            if isLuminanceReduced {
                WatchTrainingAlwaysOnDashboard()
                    .environmentObject(workoutManager)
            } else {
                TabView(
                    selection:
                        $selectedPage
                ) {
                    Group {
                        if workoutManager.kind == .walking &&
                           workoutManager.simplePresentation == true &&
                           workoutManager.currentStructuredRunningStep == nil {
                            simpleWalkingReferencePage
                        } else if let duel = workoutManager.ghostDuel {
                            WatchGhostDuelPage(duel: duel, onFinish: { confirmingEnd = true })
                        } else {
                            metricsPage
                        }
                    }
                    .tag(0)

                    // Pace, distance and time stay one turn of the crown away.
                    if workoutManager.isGhostRace {
                        metricsPage
                            .tag(13)
                    }

                    if prioritizesFreeControls ?? isFreeEnduranceWorkout {
                        controlsPage
                            .tag(5)
                    }

                    competitionPage
                        .tag(10)

                    planPage
                        .tag(1)

                    if workoutManager.ghostRaceTitle != nil ||
                       workoutManager.liveSurfaceContext.liveGhost != nil {
                        WatchRunGhostFocusPage()
                            .tag(9)
                    }

                    WatchRunHeartRateDetailPage()
                        .tag(7)

                    if workoutManager.audioCoachConfigured {
                        WatchRunAudioCoachDetailPage()
                            .tag(8)
                    }

                    if workoutManager
                        .treadmillInclinePercent != nil {
                        treadmillSpeedPage
                            .tag(12)
                        treadmillInclinePage
                            .tag(6)
                    }

                    WatchRunRoutePage(isSelected: selectedPage == 2)
                        .tag(2)

                    if workoutManager
                        .plannedRoute != nil {
                        WatchRunNavigationPage(isSelected: selectedPage == 3)
                            .tag(3)
                    }

                    WatchSpotifyRemotePage()
                        .tag(4)

                    if !(prioritizesFreeControls ?? isFreeEnduranceWorkout) {
                        controlsPage
                            .tag(5)
                    }

                    workoutOptionsPage
                        .tag(11)
                }
                .tabViewStyle(
                    .verticalPage
                )
            }
        }
        .background(
            Group {
                if isLuminanceReduced {
                    Color.black
                } else {
                    WatchLiveBackground()
                }
            }
            .ignoresSafeArea()
        )
        .foregroundStyle(
            WatchLiveTheme.textPrimary
        )
        // Hide the system's ambiguous close/back control during a workout;
        // the primary page and Controls page both require End confirmation.
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            // Do not reorder the crown pages in the middle of a workout
            // if a route or live comparison is added or removed.
            if prioritizesFreeControls == nil {
                prioritizesFreeControls = isFreeEnduranceWorkout
            }
            if !choseStartingPage {
                choseStartingPage = true
                selectedPage =
                    workoutManager.isGhostRace ||
                    workoutManager.structuredRunningWorkout?.deferRouteUntilMain == true &&
                    workoutManager.currentStructuredRunningStep?.phase == "warmup"
                    ? 0
                    : ATHLTHWatchDisplayPreferences.startingRunPage(
                        configuration: workoutManager.liveSurfaceConfiguration,
                        audioCoachAvailable: workoutManager.audioCoachConfigured
                    )
            }
            beltSpeedDraft = workoutManager.beltSpeedKilometersPerHour ?? 10
            coachOutputName = AVAudioSession.sharedInstance()
                .currentRoute.outputs.first?.portName
            if workoutManager.indoorSuggestionAvailable {
                showingAutomaticIndoorSuggestion = true
            }
        }
        .onChange(of: workoutManager.currentStructuredRunningStep?.phase) { _, phase in
            // Always reveal the prominent Start Main control when a saved
            // route begins in its warm-up, regardless of a preferred page.
            if phase == "warmup",
               workoutManager.structuredRunningWorkout?.deferRouteUntilMain == true {
                selectedPage = 0
            }
        }
        .onChange(of: workoutManager.indoorSuggestionAvailable) { _, available in
            if available { showingAutomaticIndoorSuggestion = true }
        }
        .onChange(of: workoutManager.liveSurfaceConfiguration.preferredRunPageRaw) { _, _ in
            selectedPage = ATHLTHWatchDisplayPreferences.startingRunPage(
                configuration: workoutManager.liveSurfaceConfiguration,
                audioCoachAvailable: workoutManager.audioCoachConfigured
            )
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: AVAudioSession.routeChangeNotification
            )
        ) { _ in
            coachOutputName = AVAudioSession.sharedInstance()
                .currentRoute.outputs.first?.portName
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Are you running indoors?", norwegian: "Trener du innendørs?"
            ),
            isPresented: $showingAutomaticIndoorSuggestion,
            titleVisibility: .visible
        ) {
            ForEach(ATHLTHIndoorRunVenue.allCases) { venue in
                Button(venue.title) {
                    _ = workoutManager.switchToIndoorRunning(venue)
                }
            }
            Button(ATHLTHLocalization.choose(
                english: "Continue outdoors", norwegian: "Fortsett utendørs"
            )) { workoutManager.dismissIndoorSuggestion() }
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "15 minutes and no more than 100 metres of GPS movement. Choose the correct environment.",
                norwegian: "15 minutter og maks 100 meter GPS-forflytning. Velg riktig treningsmiljø."
            ))
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Running environment", norwegian: "Treningsmiljø"
            ),
            isPresented: $showingManualIndoorChoice,
            titleVisibility: .visible
        ) {
            ForEach(ATHLTHIndoorRunVenue.allCases) { venue in
                Button(venue.title) {
                    _ = workoutManager.switchToIndoorRunning(venue)
                }
            }
            Button(ATHLTHLocalization.choose(
                english: "Cancel", norwegian: "Avbryt"
            ), role: .cancel) {}
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(
                english: "Workout controls", norwegian: "Øktkontroller"
            ),
            isPresented: $showingQuickActions,
            titleVisibility: .visible
        ) {
            if workoutManager.state == .paused {
                Button(ATHLTHLocalization.choose(
                    english: "Resume workout", norwegian: "Fortsett økt"
                )) { workoutManager.resume() }
            } else if workoutManager.state == .running {
                Button(ATHLTHLocalization.choose(
                    english: "Pause workout", norwegian: "Pause økt"
                )) { workoutManager.pause() }
            }
            if #available(watchOS 26.0, *),
               workoutManager.plannedRoute != nil,
               let recovery = workoutManager.walkingRecoveryDirectionsRequest() {
                Button(ATHLTHLocalization.choose(
                    english: "Find way back to route", norwegian: "Finn tilbake til ruten"
                )) { walkingDirectionsRequest = recovery }
            }
            Button(ATHLTHLocalization.choose(
                english: "Finish workout…", norwegian: "Avslutt økt …"
            ), role: .destructive) {
                confirmingEnd = true
            }
            Button(ATHLTHLocalization.choose(
                english: "Keep training", norwegian: "Fortsett å trene"
            ), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(
                english: "Finishing always requires a separate confirmation.",
                norwegian: "Avslutning må alltid bekreftes separat."
            ))
        }
        .sheet(item: $nativeAddContext) { context in
            WatchNativeEnduranceAddSheet(context: context,
                                         ownerID: WatchRouteStore.shared.companionAccountID)
                .environmentObject(workoutManager)
        }
        .sheet(item: $walkingDirectionsRequest) { request in
            if #available(watchOS 26.0, *) {
                WatchWalkingDirectionsView(request: request, isStillRelevant: {
                    workoutManager.isWalkingRecoveryRequestRelevant(request)
                })
            }
        }
        .confirmationDialog(
            ATHLTHLocalization.choose(english: "Finish workout?", norwegian: "Avslutte økten?"),
            isPresented: $confirmingEnd,
            titleVisibility: .visible
        ) {
            Button(ATHLTHLocalization.choose(english: "Finish and save", norwegian: "Avslutt og lagre")) {
                workoutManager.end()
            }
            if (workoutManager.canDiscardShortWorkout || workoutManager.canDiscardIndependentWorkout) {
                Button(ATHLTHLocalization.choose(english: "Discard workout", norwegian: "Forkast økten"), role: .destructive) {
                    workoutManager.discardFromWatchFinish()
                }
            }
            Button(ATHLTHLocalization.choose(english: "Keep going", norwegian: "Fortsett økten"), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(english: "Choose whether to save your workout.", norwegian: "Velg om du vil lagre treningsøkten."))
        }
    }


    // MARK: - Page 1: live metrics

    private var simpleWalkingReferencePage: some View {
        GeometryReader { viewport in
            let gold = Color(red: 0.83, green: 0.66, blue: 0.33)
            let zone = workoutManager.hasFreshHeartRate
                ? ATHLTHHeartRateZones.measuredZone(
                    heartRateBPM: workoutManager.heartRate,
                    maximumBPM: workoutManager.liveZoneMaximumHeartRateBPM)
                : nil
            let progress = workoutManager.currentStructuredRunningStep.flatMap { step -> Double? in
                step.measure == .open ? nil : currentStepProgress(step)
            }
            let diameter = min(viewport.size.width - 22, max(60, viewport.size.height - 54))
            VStack(spacing: 3) {
                HStack {
                    ATHLTHMarkShape()
                        .fill(gold).frame(width: 25, height: 19)
                        .accessibilityHidden(true)
                    Spacer()
                }
                Label(ATHLTHLocalization.choose(english: "Walk", norwegian: "Gåtur"),
                      systemImage: "figure.walk")
                    .font(.system(size: 12, weight: .semibold))
                ZStack {
                    Circle().trim(from: 0, to: 0.75)
                        .stroke(Color.black.opacity(0.12), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(135))
                    if let progress {
                        Circle().trim(from: 0, to: CGFloat(0.75 * progress))
                            .stroke(gold, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(135))
                    } else {
                        Circle().trim(from: 0, to: 0.75)
                            .stroke(gold.opacity(0.65), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                            .rotationEffect(.degrees(135))
                            .accessibilityHidden(true)
                    }
                    VStack(spacing: 5) {
                        Text(liveWorkoutElapsedLabel)
                            .font(.system(size: diameter * 0.25, weight: .semibold))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                        Text(zone.map { ATHLTHLocalization.choose(english: "Zone ", norwegian: "Sone ") + String($0) } ?? "—")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(gold.opacity(0.65), in: Capsule())
                    }
                    .padding(.horizontal, 10)
                }
                .frame(width: diameter, height: diameter * 0.83)
                HStack(spacing: 4) {
                    Image(systemName: "heart.fill").foregroundStyle(WatchLiveTheme.liveHeart)
                    Text(heartRateText).font(.system(size: 17, weight: .semibold)).monospacedDigit()
                    Text(ATHLTHLocalization.choose(english: "bpm", norwegian: "slag/min"))
                        .font(.system(size: 10))
                }
                if workoutManager.state == .paused || workoutManager.automaticPauseActive {
                    Text(ATHLTHLocalization.choose(english: "Paused", norwegian: "Pause"))
                        .font(.caption2.weight(.bold)).foregroundStyle(WatchLiveTheme.warning)
                }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .foregroundStyle(WatchLiveTheme.textPrimary)
        }
        .background { WatchLiveBackground() }
        .accessibilityIdentifier("athlth-watch-simple-walking-reference")
    }

    private var showsStartMain: Bool {
        !workoutManager.canStartNativeQueuedEndurancePart && workoutManager.state == .running &&
            (workoutManager.currentStructuredRunningStep?.phase == "warmup" || workoutManager.awaitingMainStart) &&
            (workoutManager.nextStructuredRunningStep != nil || workoutManager.awaitingMainStart)
    }

    /// Two large numbers fill the space that is left after everything else,
    /// so the page never needs scrolling on any Watch size.
    private var metricsPage: some View {
        GeometryReader { viewport in
            let compact = viewport.size.width < 190
            let actions = (workoutManager.canStartNativeQueuedEndurancePart ? 1 : 0) +
                (showsStartMain ? 1 : 0) + (workoutManager.isNearVerifiedRouteFinish ? 1 : 0)
            let showsRoute = workoutManager.plannedRoute != nil && actions == 0
            let showsGhost = workoutManager.currentStructuredRunningStep == nil &&
                workoutManager.liveSurfaceContext.liveGhost != nil
            let showsTitle = actions == 0 && (showsGhost || workoutManager.structuredRunningWorkout?.steps.isEmpty == false)
            let numberSize = metricSize(height: viewport.size.height, compact: compact, actions: actions,
                                        showsRoute: showsRoute, showsTitle: showsTitle)

            VStack(alignment: .leading, spacing: 4) {
                metricsHeader
                    .padding(.trailing, 60)
                    .frame(height: 26)

                if showsTitle {
                    if showsGhost {
                        liveGhostHeadline
                    } else {
                        Text(liveWorkoutStepTitle)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(WatchLiveTheme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }

                let rows = keyMetrics
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    liveHeroMetric(title: row.title, value: row.value, unit: row.unit,
                                   fontSize: index == 0 ? numberSize : numberSize * 0.78)
                }

                if showsRoute {
                    Button { selectedPage = 3 } label: {
                        WatchRouteCueLabel(large: false)
                            .padding(.horizontal, 9)
                            .frame(height: 28)
                            .background(WatchLiveTheme.planSelected, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(ATHLTHLocalization.choose(english: "Opens navigation", norwegian: "Åpner navigasjonen"))
                }

                metricsActions
                Spacer(minLength: 0)
                metricsFooter
                    // Clear of the rounded display corners.
                    .padding(.horizontal, 6)
            }
            .padding(.horizontal, compact ? 10 : 13)
            .padding(.top, compact ? 8 : 12)
            .padding(.bottom, 2)
            .frame(width: viewport.size.width, height: viewport.size.height, alignment: .topLeading)
        }
        .ignoresSafeArea(.container, edges: .top)
        .background { WatchLiveBackground() }
    }

    private func metricSize(height: CGFloat, compact: Bool, actions: Int, showsRoute: Bool, showsTitle: Bool) -> CGFloat {
        // Header, footer, margins and spacing. The numbers get all the rest.
        var used: CGFloat = 92 + CGFloat(actions) * 42
        if showsRoute { used += 32 }
        if showsTitle { used += 18 }
        // Two name lines, one full-size number and one at 78 percent.
        let available: CGFloat = (height - used - 26) / (1.78 * 0.82)
        let largest: CGFloat = compact ? 68 : 82
        return min(largest, max(26, available))
    }

    /// The two numbers that matter most right now: what is left of the
    /// interval, pace while running and distance while walking.
    private var keyMetrics: [(title: String, value: String, unit: String)] {
        let pace = paceMetric
        let distance = (title: ATHLTHLocalization.choose(english: "DISTANCE", norwegian: "DISTANSE"),
                        value: distanceKilometersText, unit: "km")
        if let step = workoutManager.currentStructuredRunningStep, let climb = step.climb,
           !workoutManager.awaitingMainStart {
            return [climbMetric(climb), goalMetric(step)]
        }
        if let step = workoutManager.currentStructuredRunningStep, step.measure != .open, !workoutManager.awaitingMainStart {
            let readout = ATHLTHRunIntervalReadout.resolve(
                step: step, elapsedSeconds: workoutManager.currentStructuredStepElapsedTime,
                distanceMeters: workoutManager.currentStructuredStepDistanceMeters)
            if let remaining = readout.remaining {
                let title = ATHLTHLocalization.choose(english: "LEFT", norwegian: "IGJEN")
                if readout.unit == .seconds {
                    let seconds = Int(remaining.rounded(.up))
                    return [(title: title, value: String(format: "%d:%02d", seconds / 60, seconds % 60), unit: "min"), pace]
                }
                let long = remaining >= 1_000
                return [(title: title, value: long ? String(format: "%.2f", remaining / 1_000) : "\(Int(remaining.rounded(.up)))",
                         unit: long ? "km" : "m"), pace]
            }
        }
        return prefersDistanceFirst ? [distance, pace] : [pace, distance]
    }

    /// Measured steps or height, with the athlete's estimate when one is set.
    private func climbMetric(_ climb: ATHLTHClimbTarget) -> (title: String, value: String, unit: String) {
        let tally = workoutManager.climbByStep[workoutManager.structuredStepIndex] ?? ATHLTHClimbTally()
        let height = Int(tally.ascentMeters.rounded())
        switch climb.kind {
        case .stairs:
            let planned = climb.steps.map { ATHLTHLocalization.choose(english: "of \($0) · ", norwegian: "av \($0) · ") } ?? ""
            let meters = ATHLTHLocalization.choose(english: "m", norwegian: "hm")
            return (ATHLTHLocalization.choose(english: "≈ STEPS", norwegian: "≈ TRINN"),
                    "\(ATHLTHClimbMath.estimatedSteps(ascentMeters: tally.ascentMeters))",
                    "\(planned)\(height) \(meters)")
        case .hill:
            let percent = ATHLTHClimbMath.gradientPercent(
                ascentMeters: tally.ascentMeters, distanceMeters: tally.uphillMeters)
            return (ATHLTHLocalization.choose(english: "CLIMB", norwegian: "STIGNING"),
                    "\(height)",
                    ATHLTHLocalization.choose(english: "m", norwegian: "hm") +
                        (percent.map { String(format: " · %.1f %%", $0) } ?? ""))
        }
    }

    /// What is left of a climb step, or the workout time when it is open.
    private func goalMetric(_ step: WatchRunningWorkoutStep) -> (title: String, value: String, unit: String) {
        if step.measure != .open {
            let readout = ATHLTHRunIntervalReadout.resolve(
                step: step, elapsedSeconds: workoutManager.currentStructuredStepElapsedTime,
                distanceMeters: workoutManager.currentStructuredStepDistanceMeters)
            if let remaining = readout.remaining {
                let title = ATHLTHLocalization.choose(english: "LEFT", norwegian: "IGJEN")
                if readout.unit == .seconds {
                    let seconds = Int(remaining.rounded(.up))
                    return (title, String(format: "%d:%02d", seconds / 60, seconds % 60), "min")
                }
                let long = remaining >= 1_000
                return (title, long ? String(format: "%.2f", remaining / 1_000) : "\(Int(remaining.rounded(.up)))",
                        long ? "km" : "m")
            }
        }
        return (ATHLTHLocalization.choose(english: "WORKOUT TIME", norwegian: "ØKTTID"),
                liveWorkoutElapsedLabel, "")
    }

    /// Stays left of the system clock.
    private var metricsHeader: some View {
        let paused = workoutManager.state == .paused || workoutManager.automaticPauseActive
        return HStack(spacing: 5) {
            Image(systemName: workoutManager.kind == .walking ? "figure.walk" : "figure.run")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(paused ? WatchLiveTheme.warning : WatchLiveTheme.accent)
            Text(workoutManager.automaticPauseActive
                ? ATHLTHLocalization.choose(english: "AUTO PAUSE", norwegian: "AUTOPAUSE")
                : paused ? ATHLTHLocalization.choose(english: "PAUSED", norwegian: "PAUSE")
                : workoutManager.kind == .walking ? ATHLTHLocalization.choose(english: "WALK", norwegian: "GÅTUR")
                : ATHLTHLocalization.choose(english: "RUN", norwegian: "LØPING"))
                .font(.system(size: 12, weight: .heavy))
                .foregroundStyle(paused ? WatchLiveTheme.warning : WatchLiveTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let zone = workoutManager.currentStructuredRunningStep?.targetHeartRateZone ??
                workoutManager.targetAlertConfiguration?.heartRateZone {
                Text(ATHLTHLocalization.choose(english: "TARGET Z", norwegian: "MÅL S") + "\(zone)")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(WatchLiveTheme.accent)
            }
            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottom) {
            if let step = workoutManager.currentStructuredRunningStep, step.measure != .open {
                WatchLiveProgress(value: currentStepProgress(step), tint: WatchLiveTheme.accent)
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Interval progress", norwegian: "Intervallfremdrift"))
            }
        }
    }

    private var paceMetric: (title: String, value: String, unit: String) {
        let title: String
        if liveDisplayedPace == nil {
            title = ATHLTHLocalization.choose(english: "WORKOUT TIME", norwegian: "ØKTTID")
        } else if workoutManager.lastKilometerPaceSecondsPerKilometer != nil {
            title = ATHLTHLocalization.choose(english: "LAST KM", norwegian: "SISTE KM")
        } else if livePaceIsAverage {
            title = ATHLTHLocalization.choose(english: "AVG PACE", norwegian: "SNITTEMPO")
        } else {
            title = ATHLTHLocalization.choose(english: "PACE", norwegian: "TEMPO")
        }
        return (title: title, value: liveDisplayedPace.map { paceText($0) } ?? liveWorkoutElapsedLabel,
                unit: liveDisplayedPace == nil ? "" : "/km")
    }

    @ViewBuilder
    private var metricsActions: some View {
        if workoutManager.canStartNativeQueuedEndurancePart {
            metricsAction(ATHLTHLocalization.choose(english: "Start next part", norwegian: "Start neste del"),
                          icon: "arrow.right.circle.fill") { workoutManager.startNativeQueuedEndurancePart() }
                .accessibilityIdentifier("athlth-watch-start-queued-endurance")
        } else if showsStartMain {
            metricsAction(ATHLTHLocalization.choose(english: "Start main section", norwegian: "Start hoveddel"),
                          icon: "arrow.right.circle.fill") { workoutManager.advanceStructuredRunningWorkoutManually() }
                .handGestureShortcut(.primaryAction)
                .accessibilityIdentifier("athlth-watch-start-main-first-page")
        }
        if workoutManager.isNearVerifiedRouteFinish {
            metricsAction(ATHLTHLocalization.choose(english: "At the finish? End workout", norwegian: "Ved mål? Avslutt økt"),
                          icon: "flag.checkered") { confirmingEnd = true }
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Requires confirmation; the workout does not end automatically",
                    norwegian: "Krever bekreftelse; økten avsluttes ikke automatisk"))
                .accessibilityIdentifier("athlth-watch-verified-route-finish")
        }
    }

    private func metricsAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(WatchLiveTheme.liveAction, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var metricsFooter: some View {
        HStack(spacing: 8) {
            Text(durationText(workoutManager.elapsedTime))
                .foregroundStyle(WatchLiveTheme.textPrimary)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Workout time", norwegian: "Økttid"))
                .accessibilityValue(durationText(workoutManager.elapsedTime))
            Spacer(minLength: 2)
            HStack(spacing: 4) {
                Image(systemName: "heart.fill").font(.system(size: 16))
                Text(heartRateText)
            }
            .foregroundStyle(WatchLiveTheme.liveHeart)
            .accessibilityElement(children: .combine)
            Button { confirmingEnd = true } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(WatchLiveTheme.danger, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(
                english: "Finish workout (confirmation required)", norwegian: "Avslutt økten (må bekreftes)"))
            .accessibilityHint(ATHLTHLocalization.choose(
                english: "Requires confirmation before ending", norwegian: "Krever bekreftelse før avslutning"))
            .accessibilityIdentifier("athlth-watch-first-page-workout-controls")
        }
        .font(.system(size: 25, weight: .bold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    /// One scan-friendly line replaces the workout subtitle during a duel.
    /// Pace and distance keep their full-size positions on compact Watches.
    private var liveGhostHeadline: some View {
        TimelineView(.periodic(from: .now, by: 5)) { timeline in
            let ghost = workoutManager.liveSurfaceContext.liveGhost
            let signal = ATHLTHLiveGhostWatchSignal.resolve(
                context: ghost,
                isPaused: workoutManager.state == .paused ||
                    workoutManager.automaticPauseActive,
                now: timeline.date
            )
            HStack(spacing: 4) {
                Image(systemName: signal == .live
                    ? "figure.run" : "wifi.exclamationmark")
                if signal == .live,
                   let gap = ghost?.distanceDeltaMeters,
                   gap.isFinite {
                    Text(abs(gap) < 8
                        ? ATHLTHLocalization.choose(
                            english: "SIDE BY SIDE", norwegian: "JEVNT LØP"
                          )
                        : (gap > 0
                            ? ATHLTHLocalization.choose(
                                english: "YOU LEAD", norwegian: "DU LEDER"
                              )
                            : ATHLTHLocalization.choose(
                                english: "RIVAL LEADS", norwegian: "MOTSTANDER LEDER"
                              )))
                    Text("\(Int(abs(gap).rounded())) m")
                        .monospacedDigit()
                } else {
                    Text(signal == .paused
                        ? ATHLTHLocalization.choose(
                            english: "DUEL PAUSED", norwegian: "DUELL PAUSET"
                          )
                        : ATHLTHLocalization.choose(
                            english: "RIVAL GPS DELAYED", norwegian: "MOTSTANDERS GPS FORSINKET"
                          ))
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(signal == .live
                ? WatchLiveTheme.accentDeep : WatchLiveTheme.warning)
            .lineLimit(1)
            .minimumScaleFactor(0.74)
        }
    }

    private var livePaceReadout: (
        secondsPerKilometer: TimeInterval?, isAverage: Bool
    ) {
        if let lastKilometer = workoutManager.lastKilometerPaceSecondsPerKilometer {
            return (secondsPerKilometer: lastKilometer, isAverage: false)
        }
        return ATHLTHRunningPace.displayPace(
            current: workoutManager.usesOutdoorGPS
                ? workoutManager.currentPaceSecondsPerKilometer : nil,
            average: workoutManager.averagePaceSecondsPerKilometer
        )
    }

    private var liveDisplayedPace: TimeInterval? {
        livePaceReadout.secondsPerKilometer
    }

    private var livePaceIsAverage: Bool {
        livePaceReadout.isAverage
    }

    private var liveWorkoutElapsedLabel: String {
        let total = max(0, Int(workoutManager.elapsedTime))
        return String(format: "%d:%02d", total / 60, total % 60)
    }


    private var liveWorkoutStepTitle: String {
        if let step = workoutManager.currentStructuredRunningStep {
            return step.title
        }
        if let title = workoutManager.structuredRunningWorkout?.title,
           !title.isEmpty {
            return title
        }
        return ATHLTHLocalization.choose(
            english: "Current workout", norwegian: "Pågående økt"
        )
    }

    /// Name and unit share one small line, so the number gets the full width.
    /// Digits have no descenders: the row can be lower than the line height.
    private func liveHeroMetric(title: String, value: String, unit: String, fontSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(title).foregroundStyle(WatchLiveTheme.accent)
                Text(unit).foregroundStyle(WatchLiveTheme.textSecondary)
            }
            .font(.system(size: 12, weight: .bold))
            .lineLimit(1)
            .frame(height: 13)
            Text(value)
                .font(.system(size: fontSize, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(WatchLiveTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: fontSize * 0.82)
        }
        .accessibilityElement(children: .combine)
    }


    /// One whole-screen, swipeable training face; no nested ScrollView.
    /// Deliberately uses larger metrics and stronger contrast than Standard.
    private var competitionPage: some View {
        GeometryReader { viewport in
            let compact = viewport.size.height < 205
            VStack(alignment: .leading, spacing: compact ? 5 : 9) {
                HStack(spacing: 7) {
                    Image(systemName: "flag.checkered")
                        .foregroundStyle(WatchLiveTheme.premiumGold)
                    Text(ATHLTHLocalization.choose(
                        english: "COMPETITION", norwegian: "KONKURRANSE"
                    ))
                    .tracking(1.2)
                    .font(.system(size: 10, weight: .bold))
                    Spacer(minLength: 0)
                    Circle()
                        .fill(workoutManager.state == .paused
                            ? WatchLiveTheme.warning : WatchLiveTheme.accent)
                        .frame(width: 7, height: 7)
                    Button {
                        confirmingEnd = true
                    } label: {
                        Image(systemName: "stop.circle")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(WatchLiveTheme.textSecondary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Finish workout (confirm)",
                        norwegian: "Avslutt økten (bekreft)"
                    ))
                }
                Text(liveDisplayedPace.map { paceText($0) } ??
                     liveWorkoutElapsedLabel)
                    .font(.system(size: compact ? 39 : 48,
                                  weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                    .foregroundStyle(WatchLiveTheme.textPrimary)
                Text(liveDisplayedPace == nil
                    ? ATHLTHLocalization.choose(
                        english: "TIME", norwegian: "TID"
                    )
                    : workoutManager.lastKilometerPaceSecondsPerKilometer != nil
                        ? ATHLTHLocalization.choose(english: "LAST KM", norwegian: "SISTE KM")
                        : livePaceIsAverage
                        ? ATHLTHLocalization.choose(
                            english: "AVG PACE /KM", norwegian: "SNITTEMPO /KM"
                        )
                        : ATHLTHLocalization.choose(
                            english: "PACE /KM", norwegian: "TEMPO /KM"
                        ))
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(WatchLiveTheme.premiumGold)

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(distanceKilometersText)
                            .font(.system(size: compact ? 22 : 27,
                                          weight: .bold, design: .rounded))
                        Text(ATHLTHLocalization.choose(
                            english: "DISTANCE KM", norwegian: "DISTANSE KM"
                        )).font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(WatchLiveTheme.muted)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 2) {
                    Text(workoutManager.hasFreshHeartRate ? "\(Int(workoutManager.heartRate.rounded()))" : "–")
                            .font(.system(size: compact ? 21 : 25,
                                          weight: .bold, design: .rounded))
                        Text(ATHLTHLocalization.choose(
                            english: "PULSE BPM", norwegian: "PULS BPM"
                        )).font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(WatchLiveTheme.muted)
                    }
                }
                Spacer(minLength: 0)
                if let delta = workoutManager.ghostDistanceDeltaMeters, delta.isFinite,
                   workoutManager.hasFixedGhostRace, let sample = workoutManager.ghostComparisonUpdatedAt,
                   abs(sample.timeIntervalSinceNow) < 15 {
                    Text(String(format: "%.0f m ", abs(delta)) + (delta >= 0
                        ? ATHLTHLocalization.choose(english: "ahead", norwegian: "foran")
                        : ATHLTHLocalization.choose(english: "behind", norwegian: "bak")))
                        .font(.caption.bold()).foregroundStyle(WatchLiveTheme.premiumGold)
                } else if workoutManager.currentStructuredRunningStep != nil {
                    Text(liveWorkoutStepTitle)
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                        .foregroundStyle(WatchLiveTheme.premiumGold)
                }
            }
            .padding(.horizontal, compact ? 8 : 10)
            .padding(.vertical, compact ? 2 : 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: .topLeading)
        }
        .accessibilityIdentifier("athlth-watch-competition-page")
    }

    // MARK: - Page 2: workout / interval plan

    @ViewBuilder
    /// No inner ScrollView: one Watch page for fast belt-speed changes.
    /// The Watch records the chosen value as user-reported at active time.
    private var treadmillSpeedPage: some View {
        GeometryReader { viewport in
            let compact = viewport.size.height < 205
            VStack(spacing: compact ? 5 : 7) {
                pageLabel(ATHLTHLocalization.choose(
                    english: "BELT SPEED", norwegian: "MØLLEFART"
                ), icon: "speedometer")

                Text(workoutManager.beltSpeedKilometersPerHour.map {
                    String(format: ATHLTHLocalization.choose(english: "%.1f km/h", norwegian: "%.1f km/t"), $0)
                } ?? ATHLTHLocalization.choose(
                    english: "No speed set", norwegian: "Ingen fart valgt"
                ))
                .font(.system(size: compact ? 18 : 22,
                              weight: .bold, design: .rounded))
                .foregroundStyle(WatchLiveTheme.premiumGold)
                .monospacedDigit()

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())],
                          spacing: compact ? 4 : 6) {
                    ForEach(Array(
                        workoutManager.quickBeltSpeedsKilometersPerHour.prefix(6)
                    ), id: \.self) { speed in
                        Button {
                            workoutManager.setBeltSpeedKilometersPerHour(speed)
                            beltSpeedDraft = speed
                        } label: {
                            Text(String(format: "%.1f", speed))
                                .font(.system(size: 12, weight: .bold))
                                .monospacedDigit()
                                .frame(maxWidth: .infinity,
                                       minHeight: compact ? 26 : 29)
                        }
                        .buttonStyle(.bordered)
                        .tint(WatchLiveTheme.premiumGold)
                    }
                }

                HStack(spacing: 5) {
                    Stepper(value: $beltSpeedDraft, in: 0.1...30, step: 0.5) {
                        Text(String(format: "%.1f", beltSpeedDraft))
                            .font(.system(size: 11, weight: .bold))
                            .monospacedDigit()
                    }
                    Button(ATHLTHLocalization.choose(
                        english: "Set", norwegian: "Bruk"
                    )) {
                        workoutManager.setBeltSpeedKilometersPerHour(
                            beltSpeedDraft
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WatchLiveTheme.liveAction)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, compact ? 2 : 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityIdentifier("athlth-watch-treadmill-speed")
    }

    private var treadmillInclinePage: some View {
        VStack(spacing: 10) {
            Text(
                ATHLTHLocalization.choose(
                    english: "Incline",
                    norwegian: "Stigning"
                )
            )
            .font(.headline)

            Text(
                String(
                    format: "%.1f%%",
                    workoutManager
                        .treadmillInclinePercent ??
                    0
                )
            )
            .font(
                .system(
                    size: 42,
                    weight: .bold,
                    design: .rounded
                )
            )
            .monospacedDigit()

            HStack(spacing: 12) {
                Button {
                    workoutManager
                        .setTreadmillInclinePercent(
                            (
                                workoutManager
                                    .treadmillInclinePercent ??
                                0
                            ) - 0.5
                        )
                } label: {
                    Image(systemName: "minus")
                        .font(.title3.bold())
                        .frame(
                            maxWidth: .infinity,
                            minHeight: 44
                        )
                }
                .buttonStyle(.bordered)

                Button {
                    workoutManager
                        .setTreadmillInclinePercent(
                            (
                                workoutManager
                                    .treadmillInclinePercent ??
                                0
                            ) + 0.5
                        )
                } label: {
                    Image(systemName: "plus")
                        .font(.title3.bold())
                        .frame(
                            maxWidth: .infinity,
                            minHeight: 44
                        )
                }
                .buttonStyle(.borderedProminent)
            }

            Text(
                ATHLTHLocalization.choose(
                    english: "Adjust in 0.5% steps while you run.",
                    norwegian: "Juster i trinn på 0,5 % mens du løper."
                )
            )
            .font(.caption2)
            .foregroundStyle(
                WatchLiveTheme.textSecondary
            )
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 10)
    }

    @ViewBuilder
    private var planPage: some View {
        if let workout =
                workoutManager
                    .structuredRunningWorkout,
           let step =
                workoutManager
                    .currentStructuredRunningStep,
           !workout.steps.isEmpty {
            WatchRunIntervalFocusPage()
                .environmentObject(workoutManager)
        } else {
            freeRunPage
        }
    }


    private var freeRunPage: some View {
        VStack(spacing: 9) {
            pageLabel(
                ATHLTHLocalization.choose(english: "FREE RUN", norwegian: "FRI LØPETUR"),
                icon: "figure.run"
            )

            VStack(spacing: 4) {
                Text(ATHLTHLocalization.choose(english: "Average pace", norwegian: "Snittempo"))
                    .font(
                        .system(
                            size: 9,
                            weight: .semibold
                        )
                    )
                    .foregroundStyle(
                        WatchLiveTheme.muted
                    )

                Text(
                    paceText(
                        workoutManager
                            .averagePaceSecondsPerKilometer
                    )
                )
                .font(
                    .system(
                        size: 28,
                        weight: .bold,
                        design: .rounded
                    )
                )
                .monospacedDigit()

                Text("/km")
                    .font(
                        .system(
                            size: 9,
                            weight: .bold
                        )
                    )
                    .foregroundStyle(
                        WatchLiveTheme.muted
                    )
            }
            .frame(
                maxWidth: .infinity
            )
            .padding(.vertical, 12)
            .watchLiveSurface(radius: 20)

            HStack(spacing: 7) {
                metricTile(
                    title: ATHLTHLocalization.choose(english: "CALORIES", norwegian: "KALORIER"),
                    value:
                        "\(Int(workoutManager.activeCalories.rounded()))",
                    suffix: "kcal",
                    icon: "flame.fill"
                )

                metricTile(
                    title: ATHLTHLocalization.choose(english: "LAP", norwegian: "RUNDE"),
                    value:
                        "\(workoutManager.lapCount + 1)",
                    suffix: "",
                    icon: "flag.fill"
                )
            }

            Text(
                ATHLTHLocalization.choose(english: "Swipe for route, Spotify and controls", norwegian: "Sveip for rute, Spotify og kontroller")
            )
            .font(
                .system(size: 8)
            )
            .foregroundStyle(
                WatchLiveTheme.muted
            )
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    // MARK: - Page 5: controls

    /// Entire page fits the Watch viewport. Vertical swipes change pages,
    /// not an inner scroll position.
    private var controlsPage: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 200
            VStack(spacing: compact ? 7 : 10) {
                pageLabel(
                    ATHLTHLocalization.choose(
                        english: "CONTROLS", norwegian: "KONTROLLER"
                    ), icon: "slider.horizontal.3"
                )
                HStack(spacing: 8) {
                    controlButton(
                        title: workoutManager.state == .paused
                            ? ATHLTHLocalization.choose(
                                english: "Resume", norwegian: "Fortsett"
                              )
                            : ATHLTHLocalization.choose(
                                english: "Pause", norwegian: "Pause"
                              ),
                        icon: workoutManager.state == .paused
                            ? "play.fill" : "pause.fill",
                        accent: true
                    ) {
                        if workoutManager.state == .paused {
                            workoutManager.resume()
                        } else {
                            workoutManager.pause()
                        }
                    }
                    controlButton(
                        title: ATHLTHLocalization.choose(
                            english: "Lap", norwegian: "Runde"
                        ),
                        icon: "flag.fill",
                        accent: false
                    ) { workoutManager.markLap() }
                    .handGestureShortcut(.primaryAction, isEnabled: workoutManager.state == .running && workoutManager.currentStructuredRunningStep == nil)
                    .disabled(workoutManager.state != .running)
                }

                HStack(spacing: 7) {
                    if let context = workoutManager.nativeEnduranceAddContext {
                        Button {
                            nativeAddContext = context
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Add", norwegian: "Legg til"
                            ), systemImage: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: compact ? 33 : 39)
                            .watchLiveSurface(radius: 12)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("athlth-watch-add-endurance")
                    } else if workoutManager.canStartNativeQueuedEndurancePart {
                        Button {
                            workoutManager.startNativeQueuedEndurancePart()
                            selectedPage = 0
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Start next", norwegian: "Start neste"
                            ), systemImage: "play.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: compact ? 33 : 39)
                            .watchLiveSurface(radius: 12)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("athlth-watch-start-queued-endurance-controls")
                    }
                    Button {
                        showingQuickActions = true
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "More actions", norwegian: "Flere valg"
                        ), systemImage: "ellipsis.circle")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: compact ? 33 : 39)
                        .watchLiveSurface(radius: 12)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)
                Button {
                    confirmingEnd = true
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "End workout", norwegian: "Avslutt økt"
                    ), systemImage: "stop.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: compact ? 42 : 48)
                    .background(WatchLiveTheme.danger,
                                in: RoundedRectangle(cornerRadius: 15))
                }
                .buttonStyle(.plain)
                .disabled(workoutManager.state == .ending)
                .accessibilityIdentifier("athlth-watch-end-workout-controls")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The optional settings are a distinct Watch page, not a scrollable
    /// extension of the critical pause/end controls.
    private var workoutOptionsPage: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 200
            VStack(spacing: compact ? 6 : 9) {
                pageLabel(ATHLTHLocalization.choose(
                    english: "OPTIONS", norwegian: "VALG"
                ), icon: "gearshape")
                WatchPetSelectionButton()
                if workoutManager.usesOutdoorGPS ||
                   workoutManager.switchedIndoorVenue != nil {
                    Button {
                        showingManualIndoorChoice = true
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Running environment",
                            norwegian: "Treningsmiljø"
                        ), systemImage: "location.circle")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .watchLiveSurface(radius: 12)
                    }
                    .buttonStyle(.plain)
                }
                if workoutManager.audioCoachConfigured {
                    Button {
                        workoutManager.setAudioCoachEnabled(
                            !workoutManager.audioCoachConfiguration.enabled
                        )
                    } label: {
                        Label(
                            workoutManager.audioCoachConfiguration.enabled
                                ? ATHLTHLocalization.choose(
                                    english: "Audio Coach on", norwegian: "Audio Coach på")
                                : ATHLTHLocalization.choose(
                                    english: "Audio Coach off", norwegian: "Audio Coach av"),
                            systemImage: "waveform"
                        )
                        .font(.system(size: 10, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .watchLiveSurface(radius: 12)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
                Text(ATHLTHLocalization.choose(
                    english: "Swipe to move between screens",
                    norwegian: "Sveip for å bytte skjerm"
                ))
                .font(.system(size: 8))
                .foregroundStyle(WatchLiveTheme.muted)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Components


    private func pageLabel(
        _ title: String,
        icon: String
    ) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(
                    WatchLiveTheme.accent
                )

            Text(title)
                .font(
                    .system(
                        size: 9,
                        weight: .bold
                    )
                )
                .tracking(1)

            Spacer()
        }
        .padding(.horizontal, 3)
    }

    private func metricTile(
        title: String,
        value: String,
        suffix: String,
        icon: String
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 2
        ) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(
                        .system(size: 8)
                    )

                Text(title)
                    .font(
                        .system(
                            size: 7,
                            weight: .bold
                        )
                    )
                    .tracking(0.6)
            }
            .foregroundStyle(
                WatchLiveTheme.muted
            )

            HStack(
                alignment: .firstTextBaseline,
                spacing: 3
            ) {
                Text(value)
                    .font(
                        .system(
                            size: 18,
                            weight: .bold,
                            design: .rounded
                        )
                    )
                    .monospacedDigit()
                    .minimumScaleFactor(0.72)
                    .lineLimit(1)

                if !suffix.isEmpty {
                    Text(suffix)
                        .font(
                            .system(
                                size: 7,
                                weight: .bold
                            )
                        )
                        .foregroundStyle(
                            WatchLiveTheme.muted
                        )
                }
            }
        }
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
        .padding(9)
        .watchLiveSurface(radius: 16)
    }

    private func controlButton(
        title: String,
        icon: String,
        accent: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(
                        .system(
                            size: 18,
                            weight: .bold
                        )
                    )

                Text(title)
                    .font(
                        .system(
                            size: 9,
                            weight: .bold
                        )
                    )
            }
            .foregroundStyle(
                accent
                    ? Color.white
                    : WatchLiveTheme
                        .textPrimary
            )
            .frame(
                maxWidth: .infinity
            )
            .frame(height: 54)
            .background(
                accent
                    ? WatchLiveTheme.liveAction
                    : WatchLiveTheme.cardRaised,
                in: RoundedRectangle(
                    cornerRadius: 17,
                    style: .continuous
                )
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Derived state


    private var distanceKilometersText:
        String {
        String(
            format: "%.2f",
            max(
                workoutManager
                    .distanceMeters,
                0
            ) / 1_000
        )
    }

    private var heartRateText: String {
        guard workoutManager.hasFreshHeartRate
        else {
            return "—"
        }

        return "\(Int(workoutManager.heartRate.rounded()))"
    }

    private func currentStepProgress(
        _ step: WatchRunningWorkoutStep
    ) -> Double {
        switch step.measure {
        case .time:
            guard let target =
                    step.durationSeconds,
                  target > 0
            else {
                return 0
            }

            return min(
                max(
                    workoutManager
                        .currentStructuredStepElapsedTime /
                        target,
                    0
                ),
                1
            )

        case .distance:
            guard let target =
                    step.distanceMeters,
                  target > 0
            else {
                return 0
            }

            return min(
                max(
                    workoutManager
                        .currentStructuredStepDistanceMeters /
                        target,
                    0
                ),
                1
            )

        case .open:
            return 0
        }
    }


    private func paceText(
        _ secondsPerKilometer:
            TimeInterval?
    ) -> String {
        guard let pace =
                secondsPerKilometer,
              pace.isFinite,
              pace > 0
        else {
            return "—:—"
        }

        let total =
            max(
                Int(pace.rounded()),
                0
            )

        return String(
            format: "%d:%02d",
            total / 60,
            total % 60
        )
    }

    private func durationText(
        _ duration: TimeInterval
    ) -> String {
        let total =
            max(
                Int(
                    duration
                        .rounded(.down)
                ),
                0
            )
        let hours = total / 3_600
        let minutes =
            (total % 3_600) / 60
        let seconds =
            total % 60

        if hours > 0 {
            return String(
                format:
                    "%d:%02d:%02d",
                hours,
                minutes,
                seconds
            )
        }

        return String(
            format:
                "%02d:%02d",
            minutes,
            seconds
        )
    }


}


/// This sheet adds a running/walking part to the Watch's active recording;
/// it never goes through the home dashboard's start-workout actions.
private struct WatchNativeEnduranceAddSheet: View {
    private struct RecentPart: Codable, Identifiable {
        let id: String
        let workout: WatchRunningWorkoutTransfer
    }

    let context: WatchWorkoutManager.NativeEnduranceAddContext
    let ownerID: UUID?
    @EnvironmentObject private var workoutManager: WatchWorkoutManager
    @ObservedObject private var routeStore = WatchRouteStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var addFailed = false
    @State private var recentParts: [RecentPart] = []

    private var recentKey: String? {
        ownerID.map { "athlth.watch.nativeEnduranceRecent.v1.\($0.uuidString).\(context.kind.rawValue)" }
    }

    private func restoreRecentParts() {
        guard routeStore.companionAccountID == ownerID, let key = recentKey,
              let data = UserDefaults.standard.data(forKey: key),
              let entries = try? JSONDecoder().decode([RecentPart].self, from: data) else { return }
        recentParts = Array(entries.prefix(5))
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var favoriteRecipes: [WatchPreparedWorkoutTransfer] {
        guard let dashboard = routeStore.homeDashboard,
              dashboard.ownerID == routeStore.companionAccountID else { return [] }
        return Array(dashboard.favorites.compactMap(\.recipe).filter { compatible($0) }.prefix(5))
    }

    private var recentlySentRecipes: [WatchPreparedWorkoutTransfer] {
        let favoriteIDs = Set(favoriteRecipes.map(\.id))
        return Array(WatchHomeSentQueue.visible(routeStore.sentWorkouts,
                                                owner: routeStore.companionAccountID)
            .filter { !favoriteIDs.contains($0.id) && compatible($0) }.prefix(5))
    }

    var body: some View {
        NavigationStack {
            List {
                Section(tr("Favorites", "Favoritter")) {
                    if favoriteRecipes.isEmpty {
                        Text(tr("No compatible favorites", "Ingen passende favoritter"))
                            .font(.caption).foregroundStyle(WatchLiveTheme.textSecondary)
                    }
                    ForEach(favoriteRecipes, id: \.id, content: recipeButton)
                }
                Section(tr("Recently used", "Sist brukt")) {
                    if recentParts.isEmpty {
                        Text(tr("No parts added yet", "Ingen deler lagt til ennå"))
                            .font(.caption).foregroundStyle(WatchLiveTheme.textSecondary)
                    }
                    ForEach(recentParts) { recent in
                        Button(recent.workout.title) {
                            queue(recent.workout, recentID: recent.id)
                        }
                    }
                }
                Section(tr("Training type", "Treningsform")) {
                    NavigationLink {
                        List {
                            NavigationLink(tr("Interval", "Intervall")) {
                                List {
                                    if context.kind == .walking {
                                        Button(tr("5 min walking", "5 min gåing")) {
                                            if let part = ATHLTHRunningWorkoutAppendPolicy.walkingPart(
                                                durationSeconds: 300, distanceMeters: nil
                                            ) { queue(part, recentID: "walking-five-minutes") }
                                        }
                                    } else {
                                        Button(tr("4 × 4 min run", "4 × 4 min løp")) {
                                            queue(fourByFour(), recentID: "running-four-by-four")
                                        }
                                    }
                                }
                                .navigationTitle(tr("Interval", "Intervall"))
                            }
                            if !recentlySentRecipes.isEmpty {
                                Section(tr("Recently sent", "Nylig sendt")) {
                                    ForEach(recentlySentRecipes, id: \.id, content: recipeButton)
                                }
                            }
                        }
                        .navigationTitle(context.kind.title)
                    } label: {
                        Label(context.kind.title, systemImage: context.kind == .walking
                              ? "figure.walk" : "figure.run")
                    }
                }
            }
            .navigationTitle(tr("Add", "Legg til"))
        }
        .onAppear(perform: restoreRecentParts)
        .onChange(of: routeStore.companionAccountID) { _, activeOwner in
            if activeOwner != ownerID { dismiss() }
        }
        .alert(tr("Could not add part", "Kunne ikke legge til del"), isPresented: $addFailed) {
            Button(tr("OK", "OK"), role: .cancel) {}
        } message: {
            Text(tr("Return to the active workout and try again.",
                    "Gå tilbake til den aktive økten og prøv igjen."))
        }
    }

    private func compatible(_ recipe: WatchPreparedWorkoutTransfer) -> Bool {
        guard recipe.kind == context.kind, recipe.routeID == nil, recipe.ghostRace == nil,
              recipe.plannedPlanID == nil, recipe.plannedSessionID == nil,
              recipe.sharedLobbySourceID == nil, recipe.strengthWorkout == nil,
              let workout = recipe.runningWorkout, workout.soloGhostRace != true,
              workout.intervalGhostConfiguration == nil,
              !workout.steps.contains(where: { $0.isLiveExerciseTransition == true ||
                  $0.isLiveExercisePause == true || $0.ghostPaceSecondsPerKilometer != nil })
        else { return false }
        return ATHLTHRunningWorkoutAppendPolicy.canAppend(
            hasInProgressStructuredSteps: false, startNow: false,
            steps: ATHLTHRunningWorkoutAppendPolicy.stepsAfterExistingFreeRun(workout.steps))
    }

    private func recipeButton(_ recipe: WatchPreparedWorkoutTransfer) -> some View {
        Button(recipe.title) {
            guard compatible(recipe), let workout = recipe.runningWorkout else { return }
            queue(workout, recentID: "recipe-\(recipe.id.uuidString)", title: recipe.title)
        }
    }

    private func freshPart(_ workout: WatchRunningWorkoutTransfer,
                           title: String? = nil) -> WatchRunningWorkoutTransfer {
        // Allocate fresh stage identities; never reuse an original workout
        // or Ghost identity from a previously transferred recipe.
        let steps = workout.steps.map { step in
            WatchRunningWorkoutStep(
                id: UUID(), title: step.title, measure: step.measure,
                distanceMeters: step.distanceMeters, durationSeconds: step.durationSeconds,
                intensityText: step.intensityText,
                targetPaceMinSecondsPerKilometer: step.targetPaceMinSecondsPerKilometer,
                targetPaceMaxSecondsPerKilometer: step.targetPaceMaxSecondsPerKilometer,
                phase: step.phase, targetHeartRateZone: step.targetHeartRateZone,
                targetHeartRatePercentMin: step.targetHeartRatePercentMin,
                targetHeartRatePercentMax: step.targetHeartRatePercentMax,
                coachBrief: step.coachBrief, intervalMotivation: step.intervalMotivation,
                recoveryStyle: step.recoveryStyle, spokenReport: step.spokenReport,
                manuallyAdvance: step.manuallyAdvance, climb: step.climb
            )
        }
        return WatchRunningWorkoutTransfer(title: title ?? workout.title, steps: steps)
    }

    private func fourByFour() -> WatchRunningWorkoutTransfer {
        var steps: [WatchRunningWorkoutStep] = []
        for round in 1...4 {
            steps.append(WatchRunningWorkoutStep(
                id: UUID(), title: tr("Effort", "Drag") + " \(round)",
                measure: .time, distanceMeters: nil, durationSeconds: 240,
                intensityText: nil, phase: "interval"
            ))
            if round < 4 {
                steps.append(WatchRunningWorkoutStep(
                    id: UUID(), title: tr("Active recovery", "Aktiv pause"),
                    measure: .time, distanceMeters: nil, durationSeconds: 180,
                    intensityText: nil, phase: "rest"
                ))
            }
        }
        return WatchRunningWorkoutTransfer(title: tr("4 × 4 min run", "4 × 4 min løp"), steps: steps)
    }

    private func queue(_ part: WatchRunningWorkoutTransfer,
                       recentID: String, title: String? = nil) {
        let fresh = freshPart(part, title: title)
        guard routeStore.companionAccountID == ownerID,
              workoutManager.queueNativeEndurancePart(fresh, for: context) else {
            addFailed = true
            return
        }
        // "Recently used" means selected and actually appended to the
        // original recording, not an unconfirmed request or a completed workout.
        if let key = recentKey {
            recentParts = Array(([RecentPart(id: recentID, workout: fresh)] +
                recentParts.filter { $0.id != recentID }).prefix(5))
            if let data = try? JSONEncoder().encode(recentParts) {
                UserDefaults.standard.set(data, forKey: key)
            }
        }
        dismiss()
    }
}
