import SwiftUI

/// Set up a race against a digital pacer, over a distance or as a free run.
struct ATHLTHSoloGhostPaceSetupView: View {
    let fixedDistance: Bool
    let onStarted: () -> Void
    var initialTemplate: ATHLTHSoloGhostTemplate? = nil
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var ghostRace: GhostRaceStore
    @EnvironmentObject private var realtime: ATHLTHRealtimeSocialStore
    @State private var selectedMeters: Double = 5_000
    @State private var customDistance = ""
    @State private var pace = "5:30"
    @State private var durationMinutes = 0
    @State private var device: WorkoutCaptureDevice = .iPhone
    @State private var starting = false
    @State private var reviewing = false
    @FocusState private var customDistanceFocused: Bool
    @State private var startedSuccessfully = false
    @State private var errorMessage: String?
    @State private var templateName = ""
    @State private var namingTemplate = false
    @State private var savedTemplate = false
    @State private var appliedTemplate = false
    @State private var goal: GhostTargetGoalType = .pace
    @State private var finishTime = "27:30"
    @State private var pacePlan = ATHLTHGhostPacePlan()
    @State private var warmup = ATHLTHRouteWarmupConfiguration.disabled
    @StateObject private var countdown = ATHLTHGhostCountdownController()

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var meters: Double? {
        guard fixedDistance else { return nil }
        if selectedMeters > 0 { return selectedMeters }
        guard let km = Double(customDistance.replacingOccurrences(of: ",", with: ".")),
              km.isFinite, (0.2...100).contains(km) else { return nil }
        return km * 1_000
    }
    private var usesFinishTime: Bool { fixedDistance && goal == .finishTime }
    private var paceSeconds: Double? {
        if usesFinishTime {
            guard let meters, let time = GhostTargetTimeFormatter.parse(finishTime) else { return nil }
            let seconds = time * 1_000 / meters
            return seconds.isFinite && (120...1_800).contains(seconds) ? seconds : nil
        }
        guard let seconds = GhostTargetPaceFormatter.secondsPerKilometer(from: pace),
              seconds.isFinite, (120...1_800).contains(seconds) else { return nil }
        return seconds
    }
    private var paceText: String {
        paceSeconds.map { GhostTargetPaceFormatter.text(secondsPerKilometer: $0) } ?? "—"
    }
    /// Pace steps move the average; a finish time stays exact when typed.
    private func adjustPace(_ seconds: Double) {
        let next = min(max(((paceSeconds ?? 330) + seconds).rounded(), 120), 1_800)
        pace = GhostTargetPaceFormatter.text(secondsPerKilometer: next)
    }
    private func adjustFinishTime(_ seconds: Double) {
        guard let meters else { return }
        let shortest = max(meters / 1_000 * 120, 60), longest = min(meters / 1_000 * 1_800, 86_400)
        let current = GhostTargetTimeFormatter.parse(finishTime) ?? meters / 1_000 * 330
        finishTime = GhostTargetTimeFormatter.string(min(max(current + seconds, shortest.rounded(.up)), longest.rounded(.down)))
    }
    private var valid: Bool { paceSeconds != nil && (!fixedDistance || meters != nil) }
    private var title: String { fixedDistance ? ATHLTHLocalization.choose(english: "Fixed distance", norwegian: "Fast distanse") : ATHLTHLocalization.choose(english: "Free run", norwegian: "Fri løping") }
    private var duration: Double? { !fixedDistance && durationMinutes > 0 ? Double(durationMinutes * 60) : nil }

    private var distanceText: String? {
        guard let meters else { return nil }
        if let preset = ATHLTHSoloGhostPacePolicy.presets.first(where: { $0.meters == meters }) { return preset.title }
        return (meters / 1_000).formatted(.number.precision(.fractionLength(0...2)).locale(ATHLTHMetricText.locale)) + " km"
    }
    private var finishText: String? {
        guard let meters, let paceSeconds else { return nil }
        return GhostTargetTimeFormatter.string(meters / 1_000 * paceSeconds)
    }
    private var durationText: String {
        durationMinutes == 0 ? tr("Open", "Fri") : "\(durationMinutes) min"
    }

    /// Everything the ghost will do, in the same order on the page and in the review.
    private var metrics: [ATHLTHGhostMetric] {
        if fixedDistance {
            return [.init(title: tr("Distance", "Distanse"), value: distanceText ?? "—"),
                    .init(title: tr("Pace", "Fart"), value: paceText + " /km"),
                    .init(title: tr("Finish time", "Sluttid"), value: finishText ?? "—")]
        }
        var values: [ATHLTHGhostMetric] = [
            .init(title: tr("Pace", "Fart"), value: paceText + " /km"),
            .init(title: tr("Duration", "Varighet"), value: durationText)
        ]
        if let duration, let paceSeconds {
            values.append(.init(title: tr("The ghost covers", "Ghosten løper"),
                                value: ATHLTHMetricText.kilometers(duration / paceSeconds)))
        }
        return values
    }

    private var barSummary: String {
        fixedDistance ? (finishText ?? "—") : paceText + " /km"
    }
    private var barDetail: String {
        fixedDistance ? [distanceText ?? tr("Choose a distance", "Velg distanse"), paceText + " /km"].joined(separator: " · ")
            : durationMinutes == 0 ? tr("No time limit", "Ingen tidsgrense") : durationText
    }

    var body: some View {
        ATHLTHGhostRacePage(
            title: title,
            subtitle: fixedDistance
                ? tr("Same distance. One of you crosses the line first.", "Samme distanse. Én av dere er først i mål.")
                : tr("Run freely with a pacer beside you.", "Løp fritt med en fartsholder ved siden av deg."),
            art: fixedDistance ? .distance : .freeRun
        ) {
            VStack(alignment: .leading, spacing: 24) {
                if fixedDistance { distanceSection } else { timeSection }
                targetPanel
                if fixedDistance, let meters {
                    ATHLTHGhostEarlierRunsCard(meters: meters, onChoose: useAverage)
                }
                ATHLTHGhostPacingCard(plan: $pacePlan, averagePace: paceSeconds,
                                      targetMeters: meters, targetSeconds: duration)
                ATHLTHGhostSetupCard(
                    warmup: $warmup, device: $device,
                    watchConnected: watchConnection.isReady && !watchConnection.workoutLaunchInProgress,
                    iPhoneEnabled: phoneWorkout.active == nil && !phoneWorkout.hasPendingLaunch)
                if session.signedIn {
                    Button {
                        templateName = title + " · " + paceText + "/km"
                        namingTemplate = true
                    } label: {
                        Label(savedTemplate ? tr("Template saved", "Mal lagret") : tr("Save as template", "Lagre som mal"),
                              systemImage: savedTemplate ? "checkmark" : "bookmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!valid || starting)
                }
            }
        } action: {
            ATHLTHGhostActionBar(summary: barSummary, detail: barDetail,
                                 title: tr("Review", "Se gjennom"), enabled: valid && !starting) {
                reviewing = true
            }
        }
        .onAppear {
            guard !appliedTemplate, let template = initialTemplate else { return }
            appliedTemplate = true
            pace = GhostTargetPaceFormatter.text(secondsPerKilometer: template.paceSeconds)
            if let distance = template.distanceMeters {
                if ATHLTHSoloGhostPacePolicy.presets.contains(where: { $0.meters == distance }) {
                    selectedMeters = distance
                } else {
                    selectedMeters = 0
                    customDistance = String(distance / 1_000)
                }
            }
            durationMinutes = Int((template.durationSeconds ?? 0) / 60)
            if let plan = template.pacePlan { pacePlan = plan }
            if let saved = template.warmup { warmup = saved }
            if let distance = template.distanceMeters, template.paceSeconds != template.paceSeconds.rounded() {
                goal = .finishTime
                finishTime = GhostTargetTimeFormatter.string(distance / 1_000 * template.paceSeconds)
            }
        }
        .onChange(of: goal) { _, newGoal in
            // Carry the same target across, so switching never changes it.
            guard let meters else { return }
            if newGoal == .finishTime,
               let seconds = GhostTargetPaceFormatter.secondsPerKilometer(from: pace) {
                if let typed = GhostTargetTimeFormatter.parse(finishTime),
                   GhostTargetPaceFormatter.text(secondsPerKilometer: typed * 1_000 / meters) == pace { return }
                finishTime = GhostTargetTimeFormatter.string(seconds * meters / 1_000)
            } else if newGoal == .pace, let time = GhostTargetTimeFormatter.parse(finishTime),
                      (120...1_800).contains(time * 1_000 / meters) {
                pace = GhostTargetPaceFormatter.text(secondsPerKilometer: time * 1_000 / meters)
            }
        }
        .alert(tr("Save Ghost Race template", "Lagre Ghost Race-mal"), isPresented: $namingTemplate) {
            TextField(tr("Template name", "Navn på mal"), text: $templateName)
            Button(tr("Save", "Lagre")) { saveTemplate() }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {}
        } message: { Text(ATHLTHLocalization.choose(english: "Saves distance, target pace, pacing and any duration.", norwegian: "Lagrer distanse, målfart, fartsplan og eventuell varighet.")) }
        .sheet(isPresented: $reviewing, onDismiss: {
            if startedSuccessfully { onStarted() }
        }) { review }
        .alert("Ghost Race", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func saveTemplate() {
        guard session.signedIn, valid, let paceSeconds else { return }
        let name = String(templateName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard !name.isEmpty else { return }
        ATHLTHSoloGhostTemplateStore.save(
            .init(id: UUID(), name: name, paceSeconds: paceSeconds,
                  distanceMeters: meters, durationSeconds: duration,
                  pacePlan: pacePlan.shape == .even ? nil : pacePlan,
                  warmup: warmup.enabled ? warmup : nil),
            userID: session.profile.userID)
        savedTemplate = true
    }

    private var distanceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ATHLTHGhostSectionTitle(title: tr("Distance", "Distanse"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                ForEach(ATHLTHSoloGhostPacePolicy.presets, id: \.meters) { preset in
                    ATHLTHGhostChip(title: preset.title, selected: selectedMeters == preset.meters) {
                        selectedMeters = preset.meters
                    }
                }
            }
            if selectedMeters == 0 {
                HStack(spacing: 8) {
                    TextField(tr("Distance", "Distanse"), text: $customDistance)
                        .keyboardType(.decimalPad)
                        .focused($customDistanceFocused)
                    Text("km").foregroundStyle(ATHLTHTheme.mutedText)
                }
                .font(.title3.weight(.semibold))
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .background(ATHLTHTheme.card, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(ATHLTHTrainDesign.ink, lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
                if meters == nil {
                    Text(tr("Choose between 0.2 and 100 km.", "Velg mellom 0,2 og 100 km."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
            } else {
                ATHLTHGhostChip(title: tr("Another distance", "En annen distanse"), selected: false) {
                    selectedMeters = 0
                    customDistanceFocused = true
                }
            }
        }
    }

    private var timeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ATHLTHGhostSectionTitle(title: tr("Duration", "Varighet"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 8)], spacing: 8) {
                ForEach([0, 15, 20, 30, 45, 60, 90, 120], id: \.self) { value in
                    ATHLTHGhostChip(title: value == 0 ? tr("Open", "Fri") : "\(value) min",
                                    selected: durationMinutes == value) {
                        durationMinutes = value
                    }
                }
            }
            Text(durationMinutes == 0
                 ? tr("Run for as long as you like.", "Løp så lenge du vil.")
                 : tr("The race ends after ", "Løpet er over etter ") + "\(durationMinutes) min.")
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
        }
    }

    private var targetPanel: some View {
        ATHLTHGhostTargetPanel(title: tr("The ghost's target", "Ghostens mål"), metrics: metrics) {
            if fixedDistance {
                Picker(tr("Target", "Mål"), selection: $goal) {
                    Text(tr("Pace", "Fart")).tag(GhostTargetGoalType.pace)
                    Text(tr("Finish time", "Sluttid")).tag(GhostTargetGoalType.finishTime)
                }
                .pickerStyle(.segmented)
            }
            if usesFinishTime {
                ATHLTHGhostDial(text: $finishTime, placeholder: "27:30", unit: tr("finish time", "sluttid"),
                                accessibilityTitle: tr("Finish time", "Sluttid"),
                                slower: { adjustFinishTime(15) }, faster: { adjustFinishTime(-15) })
            } else {
                ATHLTHGhostDial(text: $pace, placeholder: "5:30", unit: "min/km",
                                accessibilityTitle: tr("Target pace", "Målfart"),
                                slower: { adjustPace(5) }, faster: { adjustPace(-5) })
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 62), spacing: 8)], spacing: 8) {
                    ForEach(["7:30", "7:00", "6:30", "6:00", "5:30", "5:00", "4:30", "4:00"], id: \.self) { option in
                        ATHLTHGhostChip(title: option, selected: pace == option, onNight: true) { pace = option }
                    }
                }
            }
            if paceSeconds == nil && (!fixedDistance || meters != nil) {
                Text(usesFinishTime
                    ? tr("Write the time as MM:SS or H:MM:SS, between 2:00 and 30:00 min/km.", "Skriv tiden som MM:SS eller T:MM:SS, mellom 2:00 og 30:00 min/km.")
                    : tr("Choose a pace between 2:00 and 30:00 min/km.", "Velg en fart mellom 2:00 og 30:00 min/km."))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHGhostPalette.gold)
            }
        }
    }

    /// Fill the field that is showing, so an earlier run always takes effect.
    private func useAverage(_ seconds: Double) {
        pace = GhostTargetPaceFormatter.text(secondsPerKilometer: seconds)
        if usesFinishTime, let meters {
            finishTime = GhostTargetTimeFormatter.string(seconds * meters / 1_000)
        }
    }

    private var pacingSummary: String {
        guard pacePlan.shape != .even, meters != nil || duration != nil else {
            return ATHLTHGhostPacePlan.Shape.even.title
        }
        return pacePlan.shape.title + " (± \(Int(pacePlan.variationSeconds)) " +
            ATHLTHLocalization.choose(english: "sec", norwegian: "sek") + ")"
    }

    private var review: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ATHLTHGhostTargetPanel(title: tr("You against the ghost", "Du mot ghosten"), metrics: metrics) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(barSummary)
                                .font(.system(.largeTitle, design: .rounded).bold())
                                .monospacedDigit()
                            Text(fixedDistance
                                 ? tr("is the time to beat", "er tiden du skal slå")
                                 : tr("is the pace to follow", "er farten du skal følge"))
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        .accessibilityElement(children: .combine)
                    }
                    ATHLTHUnifiedCard {
                        VStack(spacing: 0) {
                            reviewRow(tr("Opponent", "Motstander"), tr("Digital pacer", "Digital fartsholder"))
                            Divider()
                            reviewRow(tr("Pacing", "Fartsplan"), pacingSummary)
                            Divider()
                            reviewRow(tr("Warm-up", "Oppvarming"), ATHLTHGhostSetupCard.warmupText(warmup))
                            Divider()
                            reviewRow(tr("Audio Coach", "Audio Coach"), settings.ghostRaceAudioEnabled ? tr("On", "På") : tr("Off", "Av"))
                            Divider()
                            reviewRow(tr("Record with", "Registrer med"), device == .iPhone ? "iPhone" : "Apple Watch")
                        }
                    }
                    Text(tr("During the race you see how far ahead of or behind the ghost you are. Pause, and the ghost pauses too.",
                            "Under løpet ser du hvor langt foran eller bak ghosten du er. Tar du pause, gjør ghosten det også."))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    if device == .appleWatch && !watchConnection.isReady {
                        Label(tr("Apple Watch is not connected.", "Apple Watch er ikke tilkoblet."), systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHTheme.primaryText)
                    }
                }
                .padding(18)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ATHLTHGhostActionBar(summary: title, detail: barDetail, title: "Start", busy: starting,
                                     enabled: valid && (device == .iPhone || watchConnection.isReady)) {
                    Task { await start() }
                }
            }
            .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
            .navigationTitle("Ghost Race")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Back", "Tilbake")) { reviewing = false }.disabled(starting)
                }
            }
        }
        .interactiveDismissDisabled(starting)
        .athlthGhostCountdown(countdown)
    }

    private func reviewRow(_ title: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Text(title).foregroundStyle(ATHLTHTheme.mutedText)
            Spacer(minLength: 8)
            Text(value).fontWeight(.semibold).foregroundStyle(ATHLTHTheme.primaryText).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }

    @MainActor private func start() async {
        guard !starting, valid, let paceSeconds else { return }
        starting = true
        defer { starting = false }
        do {
            guard await countdown.run(skipping: warmup.enabled) else { return }
            try await GhostRaceStartService.startSoloPace(
                paceSeconds: paceSeconds, distanceMeters: meters, durationSeconds: duration,
                pacePlan: pacePlan, warmup: warmup,
                ghostRace: ghostRace, realtime: realtime, watchConnection: watchConnection,
                phoneWorkout: phoneWorkout, captureDevice: device, settings: settings,
                maximumHeartRateBPM: ATHLTHHeartRateZones.resolvedMaximumBPM(
                    configured: session.onboardingProfile?.maximumHeartRateBPM,
                    dateOfBirth: session.onboardingProfile?.dateOfBirth))
            startedSuccessfully = true
            reviewing = false
        } catch {
            reviewing = false
            errorMessage = error.localizedDescription
        }
    }
}
