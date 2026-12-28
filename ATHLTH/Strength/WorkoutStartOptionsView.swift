import SwiftUI

struct WorkoutStartOptionsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    @EnvironmentObject private var appSession: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var spotify: SpotifyPlaybackStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var strengthWorkout: StrengthWorkoutStore
    @EnvironmentObject private var liveSharing: ATHLTHCrossDeviceWorkoutStore

    let session: PlannedSession
    let trainingDeviceProvider: TrainingDeviceProvider
    let watchConnected: Bool
    let onStart: (
        PlannedSession,
        WorkoutCaptureDevice,
        StrengthTrackingMode,
        [SocialProfileCard],
        SocialWorkoutParticipationMode,
        WatchAudioCoachConfiguration,
        StrengthAdvancedConfiguration
    ) async -> String?

    @State private var trackingMode: StrengthTrackingMode
    @State private var selectedFriendIDs: Set<UUID> = []
    @State private var socialMode:
        SocialWorkoutParticipationMode =
            .physical
    @State private var audioCoachDraft = AudioCoachDraft()
    @State private var audioCoachLoaded = false
    @State private var audioCoachSimpleMode = false
    @State private var restCues =
        StrengthRestCueConfiguration()
    @State private var selectedSpotifyPlaylist:
        SpotifyPlaylistReference?
    @State private var spotifyAutoplay = false
    @State private var keepScreenAwake = false
    @State private var inputMode:
        WatchStrengthInputMode = .both
    @State private var effortMetric:
        StrengthEffortMetric = .off
    @State private var configuredExercises:
        [PlannedExercise]
    @State private var showingExerciseLibrary = false
    @State private var showingAIExercisePlanner = false
    @State private var exerciseBeingEdited:
        PlannedExercise?
    @State private var pendingTreadmillSetup: PlannedExercise?
    @State private var selectedTrainingPlace: ATHLTHTrainingPlace?
    @State private var showingTrainingPlacePicker = false
    @State private var launchInProgress = false
    @State private var inlineLaunchError: String?

    @State private var showingSpotifyPicker = false
    @State private var didLoadSpotifySelection = false
    @State private var showingAudioCoachSettings = false
    @State private var showingRestCueSettings = false

    @State private var showingDisplayControls = false
    @State private var targetHeartRateZone: Int?
    @State private var startType: ATHLTHQuickStartType = .free
    @State private var chosenStrengthTemplate: PlannedSession?
    @State private var showingStrengthWorkoutLibrary = false
    @State private var showingAllStrengthTypes = false
    @State private var showingStrengthBuilder = false
    @State private var customStrength = false
    @State private var strengthDraftID = UUID()
    @State private var selectedGearIDs: Set<UUID> = []
    @EnvironmentObject private var gear: ProfileGearStore
    /// A session without its own gear choice starts with the standard gear.
    private let fillsInStandardGear: Bool
    @State private var showOnIPad = false
    @StateObject private var registeredIPad = ATHLTHRegisteredIPadAvailability()


    init(
        session: PlannedSession,
        trainingDeviceProvider: TrainingDeviceProvider,
        watchConnected: Bool,
        defaultCapture: WorkoutCapturePreference,
        defaultTracking: StrengthTrackingPreference,
        initialStartType: ATHLTHQuickStartType? = nil,
        onStart: @escaping (
            PlannedSession,
            WorkoutCaptureDevice,
            StrengthTrackingMode,
            [SocialProfileCard],
            SocialWorkoutParticipationMode,
            WatchAudioCoachConfiguration,
            StrengthAdvancedConfiguration
    ) async -> String?
    ) {
        self.session = session
        self.trainingDeviceProvider = trainingDeviceProvider
        self.watchConnected = watchConnected
        self.onStart = onStart

        let savedAdvanced =
            StrengthAdvancedConfiguration
                .savedDefaults()

        _trackingMode = State(
            initialValue: defaultTracking == .advanced ? .advanced : .simple
        )
        _configuredExercises = State(
            initialValue: session.exercises
        )
        _startType = State(initialValue:
            ATHLTHStrengthQuickStartEntryPolicy.initialType(
                requested: initialStartType,
                hasStructuredBlocks: session.workoutBlocks?.contains(where: {
                    $0.kind == .exercise
                }) == true,
                hasExercises: !session.exercises.isEmpty
            )
        )
        _selectedGearIDs = State(initialValue: Set(session.gearIDs ?? []))
        fillsInStandardGear = session.gearIDs == nil
        _targetHeartRateZone = State(
            initialValue: session.targetAlertConfiguration?.heartRateZone
        )
        _selectedTrainingPlace = State(initialValue: session.plannedTrainingPlace)
        _selectedSpotifyPlaylist = State(
            initialValue:
                session.spotifyPlaylist ??
                savedAdvanced.spotifyPlaylist
        )
        _spotifyAutoplay = State(
            initialValue:
                session.spotifyAutoplayOnStart ??
                (
                    session.spotifyPlaylist != nil
                        ? true
                        : savedAdvanced.spotifyAutoplay
                )
        )
        // Respect the athlete's explicitly chosen global default for voice
        // coaching. Quick sessions can still override this before launch.
        _restCues = State(
            initialValue:
                savedAdvanced.restCues
        )
        _keepScreenAwake = State(
            initialValue:
                savedAdvanced.keepScreenAwake
        )
        // Each new session starts with Watch and iPhone both editable.
        // A previously saved iPhone-only choice must not silently disable
        // set registration on Apple Watch in the next workout.
        _inputMode = State(initialValue: .both)
        _effortMetric = State(
            initialValue:
                savedAdvanced.effortMetric ??
                .off
        )
    }

    private var appleWatchSelectable: Bool {
        ATHLTHDeviceRole.isIPad ||
            watchConnected
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if trackingMode == .advanced {
                        strengthIntroCard
                    } else {
                        ATHLTHQuickStartSimpleDetailsCard(
                            activity: .strength,
                            summary: chosenStrengthTemplate?.title ?? (
                                startType == .free
                                    ? ATHLTHLocalization.choose(
                                        english: "Ready for free strength training",
                                        norwegian: "Klar for fri styrketrening"
                                    )
                                    : session.title
                            )
                        )
                    }

                    if trackingMode == .simple && startType == .free {
                        simpleStrengthFavorites
                    }
                    strengthTypeSelector
                    ATHLTHQuickStartBuildButton(title: startType == .free
                        ? ATHLTHLocalization.choose(english: "Build your own workout", norwegian: "Bygg egen økt")
                        : ATHLTHLocalization.choose(english: "Customize workout", norwegian: "Tilpass økten")) {
                        showingStrengthBuilder = true
                    }

                    if startType == .exercises {
                        exerciseSelectionCard
                    } else if startType == .workout {
                        ATHLTHPlanSurface(density: .compact) {
                            HStack(spacing: 12) {
                                Image(systemName: "list.bullet.clipboard")
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(trackingMode == .simple
                                         ? ATHLTHLocalization.choose(english: "Selected workout", norwegian: "Valgt økt")
                                         : (chosenStrengthTemplate?.title ?? session.title))
                                        .font(.subheadline.weight(.semibold))
                                    Text(ATHLTHLocalization.choose(
                                        english: "Uses the workout's saved exercises and sets",
                                        norwegian: "Bruker lagrede øvelser og sett"
                                    ))
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                }
                                Spacer()
                                Button(ATHLTHLocalization.choose(
                                    english: "Change", norwegian: "Endre"
                                )) {
                                    if customStrength { showingStrengthBuilder = true }
                                    else { showingStrengthWorkoutLibrary = true }
                                }
                                .font(.caption.weight(.semibold))
                            }
                        }
                    }

                    if trackingMode == .simple {
                        strengthSetupToolsRow
                    }

                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 18)
                .animation(
                    .easeInOut(duration: 0.18),
                    value: trackingMode
                )
            }
            .safeAreaInset(
                edge: .bottom,
                spacing: 0
            ) {
                strengthStickyStartBar
            }
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english: "Start Workout",
                    norwegian: "Start økt"
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .task {
                if let invited = social.takePreparedQuickTrainFriends() {
                    selectedFriendIDs = invited
                }
                if !audioCoachLoaded {
                    audioCoachDraft.load(
                        from: settings, standardActivity: ATHLTHCoachStandardActivity.resolve(for: session) ?? .strength,
                        usingPreferred: true
                    )
                    if let saved = session.audioCoachConfiguration {
                        audioCoachDraft.load(configuration: saved)
                    }
                    audioCoachLoaded = true
                }

                if !didLoadSpotifySelection {
                    if session.spotifyAutoplayOnStart == nil,
                       selectedSpotifyPlaylist == nil,
                       let inherited =
                            WorkoutLaunchCoordinator
                                .resolvedSpotifyPlaylist(
                                    workout: session,
                                    session: appSession
                                ) {
                        selectedSpotifyPlaylist =
                            inherited
                        spotifyAutoplay = true
                    } else if
                        session.spotifyAutoplayOnStart == nil,
                        selectedSpotifyPlaylist == nil,
                        let defaultPlaylist =
                            settings.spotifyDefaultPlaylist {
                        selectedSpotifyPlaylist =
                            defaultPlaylist
                        spotifyAutoplay =
                            settings
                                .spotifyAutoplayLinkedPlaylists
                    }
                    didLoadSpotifySelection = true
                }

                if spotify.isConnected &&
                    spotify.playlists.isEmpty {
                    await spotify.refreshPlaylists()
                }

                if social.trainingPartners.isEmpty {
                    await social.refresh()
                }

                await registeredIPad.refresh(for: appSession.profile.userID)
                await exerciseLibrary.refresh()
            }
            .sheet(isPresented: $showingStrengthBuilder) {
                WorkoutTemplateBuilderView(
                    initialTitle: startType == .free ? "" : configuredSession.title,
                    initialBlocks: startType == .free ? [] : ATHLTHUnifiedWorkout.editorBlocks(from: configuredSession),
                    draftContext: "quick-strength-compose-\(strengthDraftID.uuidString)",
                    initialActivity: .strength,
                    initialStudioAdvanced: trackingMode == .advanced,
                    onAddStandalone: { workout in
                        chosenStrengthTemplate = workout
                        customStrength = true
                        startType = .workout
                        showingAllStrengthTypes = false
                        return true
                    },
                    onValidateSave: { workout in
                        workout.kind == .strength ? nil : ATHLTHLocalization.choose(
                            english: "Choose a strength workout.", norwegian: "Velg en styrkeøkt.")
                    },
                    saveButtonTitle: ATHLTHLocalization.choose(english: "Use in Quick Train", norwegian: "Bruk i Quick Train")
                )
                .presentationDetents([.large])
            }
            .sheet(isPresented: $showingStrengthWorkoutLibrary) {
                NavigationStack {
                    List {
                        Section(ATHLTHLocalization.choose(
                            english: "My workouts", norwegian: "Mine økter"
                        )) {
                            ForEach(appSession.savedWorkoutTemplates.filter { workout in
                                workout.kind == .strength &&
                                    (workout.resolvedWorkoutBlocks.contains {
                                        $0.kind == .exercise
                                    } || !workout.exercises.isEmpty)
                            }) { template in
                                Button {
                                    chosenStrengthTemplate = template
                                    customStrength = false
                                    showingAllStrengthTypes = false
                                    startType = .workout
                                    showingStrengthWorkoutLibrary = false
                                } label: {
                                    Label(template.title, systemImage: "dumbbell")
                                        .font(.subheadline.weight(.medium))
                                        .frame(minHeight: 45,
                                               alignment: .leading)
                                }
                            }
                        }
                        Section("ATHLTH") {
                            ForEach(
                                Array((
                                    ATHLTHCuratedStrengthWorkouts.entries +
                                    ATHLTHPremiumStrengthSessions.entries
                                ).prefix(50))
                            ) { entry in
                                Button {
                                    chosenStrengthTemplate = entry.plannedSession()
                                    customStrength = false
                                    showingAllStrengthTypes = false
                                    startType = .workout
                                    showingStrengthWorkoutLibrary = false
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "dumbbell")
                                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(entry.title)
                                                .font(.subheadline.weight(.semibold))
                                            Text(entry.summary)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                    }
                                    .frame(minHeight: 48)
                                }
                            }
                        }
                    }
                    .navigationTitle(ATHLTHLocalization.choose(
                        english: "Choose workout", norwegian: "Velg treningsøkt"
                    ))
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(ATHLTHLocalization.choose(
                                english: "Close", norwegian: "Lukk"
                            )) { showingStrengthWorkoutLibrary = false }
                        }
                    }
                }
            }
            .sheet(
                isPresented: $showingExerciseLibrary
            ) {
                NavigationStack {
                    ExerciseLibraryView(
                        selectionTitle:
                            ATHLTHLocalization.choose(
                                english: "Add to Workout",
                                norwegian: "Legg til i økten"
                            )
                    ) { entry in
                        addExercise(entry.exercise)
                        showingExerciseLibrary = false
                    }
                }
            }
            .sheet(
                isPresented:
                    $showingAIExercisePlanner
            ) {
                StrengthAIExercisePlannerView(
                    existingExercises:
                        configuredExercises,
                    recentWorkouts:
                        strengthWorkout
                            .workoutHistory
                ) {
                    additions in

                    configuredExercises
                        .append(
                            contentsOf:
                                additions
                        )
                }
            }
            .sheet(isPresented: $showingTrainingPlacePicker) {
                ATHLTHPlanTrainingPlacePicker(initial: selectedTrainingPlace) {
                    selectedTrainingPlace = $0
                }
                .environmentObject(appSession)
            }
            .sheet(item: $pendingTreadmillSetup) { exercise in
                PlannedExerciseEditorView(
                    exercise: exercise,
                    advancedMode: trackingMode == .advanced
                ) { updated in
                    configuredExercises.append(updated)
                    pendingTreadmillSetup = nil
                }
            }
            .sheet(item: $exerciseBeingEdited) { exercise in
                PlannedExerciseEditorView(
                    exercise: exercise,
                    advancedMode:
                        trackingMode == .advanced
                ) { updated in
                    if let index =
                        configuredExercises
                            .firstIndex(
                                where: {
                                    $0.id == updated.id
                                }
                            ) {
                        configuredExercises[index] =
                            updated
                    }
                    exerciseBeingEdited = nil
                }
            }
            .sheet(
                isPresented: $showingSpotifyPicker
            ) {
                SpotifyPlaylistPickerView(
                    title:
                        ATHLTHLocalization.choose(
                            english: "Strength Playlist",
                            norwegian: "Spilleliste for styrke"
                        ),
                    selection:
                        $selectedSpotifyPlaylist
                )
                .onDisappear {
                    spotifyAutoplay =
                        selectedSpotifyPlaylist != nil
                }
            }
            .sheet(
                isPresented:
                    $showingAudioCoachSettings
            ) {
                NavigationStack {
                    ScrollView {
                        VStack(spacing: 14) {
                            Picker("Audio Coach", selection: $audioCoachSimpleMode) {
                                Text(ATHLTHLocalization.choose(english: "Basic", norwegian: "Enkel")).tag(true)
                                Text(ATHLTHLocalization.choose(english: "Advanced", norwegian: "Avansert")).tag(false)
                            }.pickerStyle(.segmented)
                            ATHLTHAudioCoachSessionStudio(
                                draft: $audioCoachDraft,
                                showRouteOptions: audioCoachDraft.standardActivity == .hybrid,
                                showStructuredOptions: true,
                                triggerAvailability: audioCoachDraft.standardActivity?.availability ?? .global,
                                simpleMode: audioCoachSimpleMode
                            )
                            .environment(\.athlthAudioCoachSaveAndClose, { showingAudioCoachSettings = false })
                        }
                        .padding(16)
                    }
                    .athlthCoachAddBar()
                    .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
                    .navigationTitle("Audio Coach")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        if audioCoachSimpleMode {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(ATHLTHLocalization.choose(english: "Save", norwegian: "Lagre")) {
                                    showingAudioCoachSettings = false
                                }
                            }
                        }
                    }
                }
            }
            .sheet(
                isPresented:
                    $showingRestCueSettings
            ) {
                StrengthRestCueSettingsView(
                    configuration:
                        $restCues
                )
            }
            .sheet(
                isPresented:
                    $showingDisplayControls
            ) {
                StrengthDisplayControlSettingsView(
                    keepScreenAwake:
                        $keepScreenAwake,
                    inputMode:
                        $inputMode,
                    effortMetric:
                        $effortMetric,
                    watchAvailable:
                        appleWatchSelectable &&
                        !ATHLTHDeviceRole.isIPad
                )
            }
            .toolbar {
                ToolbarItem(
                    placement:
                        .cancellationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Cancel",
                            norwegian: "Avbryt"
                        )
                    ) {
                        dismiss()
                    }
                }

                ToolbarItem(
                    placement:
                        .confirmationAction
                ) {
                    HStack(spacing: 2) {
                        NavigationLink {
                            ScrollView {
                                strengthSetupToolsRow.padding()
                            }
                            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
                            .navigationTitle(ATHLTHLocalization.choose(
                                english: "Workout settings", norwegian: "Øktinnstillinger"))
                            .navigationBarTitleDisplayMode(.inline)
                        } label: {
                            ATHLTHWorkoutHeaderSettingsLabel()
                        }
                        .accessibilityLabel(ATHLTHLocalization.choose(
                            english: "Workout settings", norwegian: "Øktinnstillinger"))
                        .accessibilityIdentifier("athlth-quick-strength-settings")
                        trackingModeButton
                    }
                }
            }
        }
    }

    private var strengthSetupToolsRow: some View {
        ATHLTHQuickStartToolsRow(
            activity: .strength,
            advanced: trackingMode == .advanced,
            showOnIPad: $showOnIPad,
            iPadAvailable: ATHLTHDeviceRole.isIPhone && registeredIPad.hasRegisteredIPad,
            activeTools: simpleActiveStrengthTools,
            detail: { tool in strengthStartToolDetail(tool) }
        )
    }

    private var strengthStickyStartBar: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let inlineLaunchError {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.circle")
                        .accessibilityHidden(true)
                    Text(compactWatchStartMessage(inlineLaunchError))
                        .lineLimit(1)
                        .minimumScaleFactor(0.83)
                        .accessibilityLabel(inlineLaunchError)
                    Spacer(minLength: 0)
                    Button { self.inlineLaunchError = nil } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 24, height: 24)
                    }
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Dismiss message", norwegian: "Lukk meldingen"
                    ))
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .padding(.horizontal, 18)
                .frame(height: 27)
            }
            if launchInProgress {
                HStack(spacing: 8) {
                    ProgressView().tint(ATHLTHTrainDesign.bronze)
                    Text(ATHLTHLocalization.choose(
                        english: "Starting workout…", norwegian: "Starter treningsøkten…"
                    ))
                    .font(.caption)
                }
                .padding(.horizontal, 18)
            }
            if trackingMode == .simple {
                ATHLTHSimpleDeviceStartBar(
                    watchAvailable: appleWatchSelectable,
                    starting: launchInProgress,
                    preferWatch: watchConnected && !ATHLTHDeviceRole.isIPad,
                    supportingText: ATHLTHDeviceRole.isIPad
                        ? ATHLTHLocalization.choose(
                            english: "Starts via your signed-in iPhone.",
                            norwegian: "Startes via din innloggede iPhone.")
                        : nil,
                    onStart: { startStrength(using: $0) }
                )
            } else {
            ATHLTHQuickStartDeviceLaunchBar(
                watchAvailable: appleWatchSelectable,
                onIPhone: { startStrength(using: .iPhone) },
                onAppleWatch: { startStrength(using: .appleWatch) },
                preferAppleWatch: watchConnected && !ATHLTHDeviceRole.isIPad,
                supportingText: ATHLTHDeviceRole.isIPad
                    ? ATHLTHLocalization.choose(
                        english: "Starts via your signed-in iPhone.",
                        norwegian: "Startes via din innloggede iPhone."
                    )
                    : nil
            )
            .allowsHitTesting(!launchInProgress)
            .opacity(launchInProgress ? 0.65 : 1)
            }
        }
    }

    private func compactWatchStartMessage(_ message: String) -> String {
        let normalized = message.lowercased()
        if normalized.contains("locked") || normalized.contains("unlock")
            || normalized.contains("låst") || normalized.contains("lås opp") {
            return ATHLTHLocalization.choose(
                english: "Unlock Apple Watch and try again.",
                norwegian: "Lås opp Apple Watch og prøv igjen."
            )
        }
        return message
    }

    private func startStrength(using device: WorkoutCaptureDevice) {
        guard !launchInProgress else { return }
        guard device == .iPhone || appleWatchSelectable else {
            inlineLaunchError = ATHLTHLocalization.choose(
                english: "Apple Watch is not connected. Use iPhone or check the connection.",
                norwegian: "Apple Watch er ikke tilkoblet. Velg iPhone eller kontroller forbindelsen."
            )
            return
        }
        inlineLaunchError = nil
    let selectedFriends = social.resolvedQuickTrainPartners(selectedFriendIDs)

    let advancedConfiguration =
        StrengthAdvancedConfiguration(
            // Music chosen in Basic's collapsed settings is equally valid.
            spotifyPlaylist: spotify.isConnected ? selectedSpotifyPlaylist : nil,
            spotifyAutoplay: spotify.isConnected &&
                selectedSpotifyPlaylist != nil && spotifyAutoplay,
            audioCoach:
                .fromSharedCoach(audioCoachDraft.configuration()),
            restCues:
                restCues,
            keepScreenAwake:
                trackingMode == .advanced &&
                keepScreenAwake,
            inputMode:
                device == .appleWatch
                    ? inputMode
                    : .iPhone,
            effortMetric:
                effortMetric
        )


    var watchAudioCoach = settings.applyingFuelVoice(to: audioCoachDraft.configuration())
    watchAudioCoach
        .strengthHapticsEnabled =
        restCues.hapticsEnabled

    // Wait for Watch confirmation. On failure, retain all selected exercises,
    // weights, settings and this entire sheet instead of navigating home.
    launchInProgress = true
    Task { @MainActor in
        if showOnIPad && registeredIPad.hasRegisteredIPad {
            liveSharing.prepareOneWorkoutSharing(true)
        }
        let failure = await onStart(
            configuredSession,
            device,
            trackingMode,
            selectedFriends,
            socialMode,
            watchAudioCoach,
            advancedConfiguration
        )
        launchInProgress = false
        if let failure {
            inlineLaunchError = failure
        } else {
            if trackingMode == .advanced {
                advancedConfiguration.saveAsDefaults()
            }
            dismiss()
        }
    }

    }

    private var spotifySummary: String {
        guard spotifyAutoplay,
              let selectedSpotifyPlaylist
        else {
            return ATHLTHLocalization.choose(
                english: "Off",
                norwegian: "Av"
            )
        }

        return selectedSpotifyPlaylist.name
    }

    private var restCueSummary: String {
        guard restCues.automaticRestTimer else {
            return ATHLTHLocalization.choose(
                english: "Timer off",
                norwegian: "Timer av"
            )
        }

        let hapticText =
            restCues.hapticsEnabled
                ? ATHLTHLocalization.choose(
                    english: "haptics",
                    norwegian: "haptikk"
                )
                : ATHLTHLocalization.choose(
                    english: "no haptics",
                    norwegian: "uten haptikk"
                )

        let autoText = restCues.autoContinue == true
            ? " · " + ATHLTHLocalization.choose(english: "automatic", norwegian: "automatisk")
            : ""
        return "\(restCues.defaultRestSeconds) s · \(hapticText)\(autoText)"
    }

    private var displayControlSummary: String {
        let screen =
            keepScreenAwake
                ? ATHLTHLocalization.choose(
                    english: "Screen on",
                    norwegian: "Skjerm på"
                )
                : ATHLTHLocalization.choose(
                    english: "Auto-lock",
                    norwegian: "Autolås"
                )

        return "\(screen) · \(inputMode.title)"
    }

    private func advancedOptionButton(
        title: String,
        subtitle: String,
        icon: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(
                        .system(
                            size: 15,
                            weight: .semibold
                        )
                    )
                    .foregroundStyle(tint)
                    .frame(
                        width: 36,
                        height: 36
                    )
                    .background(
                        tint.opacity(0.10),
                        in: RoundedRectangle(
                            cornerRadius: 11,
                            style: .continuous
                        )
                    )

                VStack(
                    alignment: .leading,
                    spacing: 2
                ) {
                    Text(title)
                        .font(
                            .subheadline.weight(
                                .semibold
                            )
                        )
                        .foregroundStyle(
                            ATHLTHTheme.primaryText
                        )

                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 13)
            .frame(height: 58)
            .background(
                Color.white.opacity(0.92),
                in: RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
                .stroke(
                    Color.black.opacity(0.05),
                    lineWidth: 0.8
                )
            }
        }
        .buttonStyle(.plain)
    }

    /// Existing option screens are reused inside the shared tools panel.
    /// Basic stays one-tap; Advanced exposes the full settings on demand.
    @ViewBuilder
    private func strengthStartToolDetail(
        _ tool: ATHLTHQuickStartTool
    ) -> some View {
        switch tool {
        case .spotify:
            advancedOptionButton(
                title: ATHLTHLocalization.choose(
                    english: "Choose playlist", norwegian: "Velg spilleliste"
                ),
                subtitle: spotifySummary,
                icon: "music.note",
                tint: ATHLTHPlanDesign.accentInk
            ) { showingSpotifyPicker = true }
            Toggle(
                ATHLTHLocalization.choose(
                    english: "Start playlist with workout",
                    norwegian: "Start spillelisten med økten"
                ),
                isOn: $spotifyAutoplay
            )
            .tint(ATHLTHPlanDesign.accentInk)
            .disabled(selectedSpotifyPlaylist == nil)
        case .guidance:
            if trackingMode == .simple {
                Toggle(
                    "Audio Coach",
                    isOn: $audioCoachDraft.enabled
                )
                .font(.subheadline.weight(.semibold))
                .tint(ATHLTHPlanDesign.accentInk)
                .accessibilityIdentifier("athlth-strength-basic-audio-coach")
                if audioCoachDraft.enabled {
                    Button { showingAudioCoachSettings = true } label: {
                        Label(ATHLTHLocalization.choose(english: "Choose what to hear", norwegian: "Velg hva du vil høre"), systemImage: "waveform")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                advancedOptionButton(
                    title: "Audio Coach",
                    subtitle: audioCoachDraft.enabled
                        ? ATHLTHLocalization.choose(
                            english: "On · adjust", norwegian: "På · juster")
                        : ATHLTHLocalization.choose(
                            english: "Off · tap to enable",
                            norwegian: "Av · trykk for å aktivere"),
                    icon: "waveform",
                    tint: ATHLTHPlanDesign.accentInk
                ) { showingAudioCoachSettings = true }
                advancedOptionButton(
                    title: ATHLTHLocalization.choose(
                        english: "Rest and reminders", norwegian: "Hvile og varsler"
                    ),
                    subtitle: restCueSummary,
                    icon: "timer",
                    tint: ATHLTHPlanDesign.accentInk
                ) { showingRestCueSettings = true }
                advancedOptionButton(
                    title: ATHLTHLocalization.choose(
                        english: "Screen and registration",
                        norwegian: "Skjerm og registrering"
                    ),
                    subtitle: displayControlSummary,
                    icon: "rectangle.and.hand.point.up.left",
                    tint: ATHLTHPlanDesign.accentInk
                ) { showingDisplayControls = true }
                HStack {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Target heart-rate zone",
                            norwegian: "Målpulssone"
                        ),
                        systemImage: "heart.text.square"
                    )
                    .font(.subheadline)
                    Spacer()
                    Menu {
                        Button(ATHLTHLocalization.choose(
                            english: "No target", norwegian: "Ingen mål"
                        )) { targetHeartRateZone = nil }
                        ForEach(1...5, id: \.self) { zone in
                            Button(ATHLTHLocalization.choose(english: "Zone \(zone)", norwegian: "Sone \(zone)")) {
                                targetHeartRateZone = zone
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(targetHeartRateZone.map {
                                ATHLTHLocalization.choose(english: "Zone \($0)", norwegian: "Sone \($0)")
                            } ?? ATHLTHLocalization.choose(
                                english: "No target", norwegian: "Ingen mål"
                            ))
                            Image(systemName: "chevron.down")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    }
                }
                .frame(minHeight: 44)
            }
        case .equipment:
            WorkoutGearSelectionCard(
                selectedGearIDs: $selectedGearIDs,
                activity: .strength
            )
            .onChange(of: gear.items, initial: true) { _, _ in
                guard fillsInStandardGear, selectedGearIDs.isEmpty else { return }
                selectedGearIDs = gear.initialGearSelection(for: .strength)
            }
            advancedOptionButton(
                title: ATHLTHLocalization.choose(
                    english: "Training location",
                    norwegian: "Treningssted"
                ),
                subtitle: selectedTrainingPlace?.name ??
                    ATHLTHLocalization.choose(
                        english: "Optional", norwegian: "Valgfritt"
                    ),
                icon: "mappin.and.ellipse",
                tint: ATHLTHPlanDesign.accentInk
            ) { showingTrainingPlacePicker = true }
        case .partner:
            WorkoutFriendPicker(
                selectedFriendIDs: $selectedFriendIDs
            )
            if !selectedFriendIDs.isEmpty {
                WorkoutSocialModePicker(mode: $socialMode)
            }
        case .companion, .iPad:
            EmptyView()
        }
    }

    private var simpleActiveStrengthTools: Set<ATHLTHQuickStartTool> {
        var tools: Set<ATHLTHQuickStartTool> = []
        if audioCoachDraft.enabled { tools.insert(.guidance) }
        if spotify.isConnected && selectedSpotifyPlaylist != nil { tools.insert(.spotify) }
        if !selectedGearIDs.isEmpty || selectedTrainingPlace != nil { tools.insert(.equipment) }
        if !selectedFriendIDs.isEmpty { tools.insert(.partner) }
        return tools
    }

    @ViewBuilder
    private var simpleStrengthFavorites: some View {
        let records = favorites.favorites.filter {
            $0.userID == appSession.profile.userID && $0.itemType == .workout
        }
        let templates = records.compactMap { record in
            UUID(uuidString: record.itemID).flatMap { id in
                appSession.savedWorkoutTemplates.first {
                    $0.id == id && $0.kind == .strength
                }
            }
        }
        if !templates.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(ATHLTHLocalization.choose(
                    english: "Your favorites", norwegian: "Dine favoritter"))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(templates.prefix(3))) { template in
                    Button {
                        chosenStrengthTemplate = template
                        customStrength = false
                        showingAllStrengthTypes = false
                        startType = .workout
                    } label: {
                        HStack {
                            Label(template.title, systemImage: "dumbbell")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .padding(12)
                        .frame(minHeight: 48)
                        .athlthTrainPaper()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var strengthTypeSelector: some View {
        if trackingMode == .advanced && startType != .free && !showingAllStrengthTypes {
            ATHLTHQuickStartChosenTypeRow(
                title: customStrength
                    ? ATHLTHLocalization.choose(english: "Custom strength workout", norwegian: "Egen styrkeøkt")
                    : startType.title(for: .strength),
                symbol: startType.symbol
            ) { showingAllStrengthTypes = true }
        } else {
            ATHLTHQuickStartTypeSelector(
                activity: .strength, advanced: trackingMode == .advanced,
                selection: Binding(get: { startType }, set: { _ in })
            ) { type in
                switch type {
                case .free:
                    startType = .free
                    chosenStrengthTemplate = nil
                    customStrength = false
                    showingAllStrengthTypes = false
                case .workout:
                    showingStrengthWorkoutLibrary = true
                case .exercises:
                    startType = .exercises
                    chosenStrengthTemplate = nil
                    customStrength = false
                    showingAllStrengthTypes = false
                case .competition, .route: break
                }
            }
            if trackingMode == .advanced && startType != .free {
                Button(ATHLTHLocalization.choose(english: "Keep current type", norwegian: "Behold valgt type")) {
                    showingAllStrengthTypes = false
                }
                .font(.caption.weight(.semibold))
                .tint(ATHLTHPlanDesign.accentInk)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    private var configuredSession:
        PlannedSession {
        var configured = session
        switch startType {
        case .free:
            configured.exercises = []
            configured.workoutBlocks = nil
            configured.runningWorkout = nil
            configured.runningWorkouts = nil
        case .exercises:
            configured.exercises = configuredExercises
            // Directly chosen exercises replace, rather than duplicate,
            // any older parallel block-based strength recipe.
            configured.workoutBlocks = nil
        case .workout:
            if let chosenStrengthTemplate {
                configured.title = chosenStrengthTemplate.title
                configured.durationMinutes = chosenStrengthTemplate.durationMinutes
                configured.workoutBlocks = ATHLTHUniversalWorkoutExecutionRecipe(
                    workout: chosenStrengthTemplate
                ).blocks
                configured.exercises = chosenStrengthTemplate.exercises
                configured.kind = .strength
                configured.workoutCategory = chosenStrengthTemplate.workoutCategory ?? "strength"
                configured.runningWorkout = nil
                configured.runningWorkouts = nil
            }
        case .route, .competition:
            // Neither route nor competition is offered in strength Quick Train.
            break
        }
        configured.gearIDs = Array(selectedGearIDs)
        configured.plannedTrainingPlace = selectedTrainingPlace
        if trackingMode == .simple {
            // Explicit per-workout choice, including opting out of inherited autoplay.
            configured.spotifyPlaylist = spotify.isConnected ? selectedSpotifyPlaylist : nil
            configured.spotifyAutoplayOnStart = spotify.isConnected &&
                selectedSpotifyPlaylist != nil && spotifyAutoplay
        }
        // A target selected before the workout is preserved for the Watch and
        // the strength log. Measured zones are computed only from actual HR.
        if targetHeartRateZone != session.targetAlertConfiguration?.heartRateZone {
            var alerts = configured.targetAlertConfiguration ??
                WatchWorkoutTargetAlertConfiguration(
                    heartRateEnabled: false,
                    heartRateZone: nil,
                    heartRateMinimumBPM: nil,
                    heartRateMaximumBPM: nil,
                    paceAlertsEnabled: false,
                    paceToleranceSecondsPerKilometer: 15,
                    graceSeconds: 15,
                    repeatSeconds: 120,
                    delivery: .haptic,
                    announceBackInTarget: false
                )
            alerts.heartRateZone = targetHeartRateZone
            alerts.heartRateEnabled = targetHeartRateZone != nil
            configured.targetAlertConfiguration = alerts
        }
        return configured
    }

    private var exerciseSelectionCard:
        some View {
        ATHLTHPlanSurface(density: .compact) {
            HStack(spacing: 8) {
                RoundedRectangle(
                    cornerRadius: 2,
                    style: .continuous
                )
                .fill(
                    ATHLTHTheme
                        .premiumGold
                )
                .frame(
                    width: 4,
                    height: 26
                )

                Text(
                    ATHLTHLocalization.choose(
                        english: "Exercises",
                        norwegian: "Øvelser"
                    )
                )
                .font(
                    .title3.weight(.bold)
                )

                Spacer()

                if !configuredExercises
                    .isEmpty {
                    Text(
                        "\(configuredExercises.count)"
                    )
                    .font(
                        .caption
                            .weight(.bold)
                    )
                    .foregroundStyle(
                        ATHLTHTheme
                            .mutedText
                    )
                    .padding(
                        .horizontal,
                        9
                    )
                    .frame(height: 26)
                    .background(
                        Color.primary
                            .opacity(0.05),
                        in: Capsule()
                    )
                }
            }

            if configuredExercises
                .isEmpty {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "No exercises selected yet. Add exercises now, or start freestyle and add them during the workout.",
                        norwegian:
                            "Ingen øvelser er valgt ennå. Legg dem til nå, eller start freestyle og legg dem til under økten."
                    )
                )
                .font(.caption)
                .foregroundStyle(
                    .secondary
                )
                .frame(
                    maxWidth: .infinity,
                    alignment: .leading
                )
                .padding(.top, 4)
            } else {
                VStack(spacing: 8) {
                    ForEach(
                        Array(
                            configuredExercises
                                .enumerated()
                        ),
                        id: \.element.id
                    ) { index, exercise in
                        HStack(spacing: 10) {
                            Button {
                                exerciseBeingEdited =
                                    exercise
                            } label: {
                                HStack(spacing: 10) {
                                    Text(
                                        "\(index + 1)"
                                    )
                                    .font(
                                        .caption
                                            .bold()
                                    )
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .accent
                                    )
                                    .frame(
                                        width: 28,
                                        height: 28
                                    )
                                    .background(
                                        ATHLTHTheme
                                            .accentSoft,
                                        in: Circle()
                                    )

                                    VStack(
                                        alignment:
                                            .leading,
                                        spacing: 2
                                    ) {
                                        Text(
                                            exercise
                                                .embeddedExercise
                                                .name
                                        )
                                        .font(
                                            .subheadline
                                                .weight(
                                                    .semibold
                                                )
                                        )
                                        .foregroundStyle(
                                            ATHLTHTheme
                                                .primaryText
                                        )
                                        .lineLimit(1)

                                        Text(
                                            exerciseSummary(
                                                exercise
                                            )
                                        )
                                        .font(.caption2)
                                        .foregroundStyle(
                                            .secondary
                                        )
                                    }

                                    Spacer()

                                    Image(
                                        systemName:
                                            "chevron.right"
                                    )
                                    .font(.caption)
                                    .foregroundStyle(
                                        .tertiary
                                    )
                                }
                                .contentShape(
                                    Rectangle()
                                )
                            }
                            .buttonStyle(.plain)

                            Button(
                                role: .destructive
                            ) {
                                configuredExercises
                                    .remove(
                                        at: index
                                    )
                            } label: {
                                Image(
                                    systemName:
                                        "trash"
                                )
                                .font(
                                    .system(
                                        size: 14,
                                        weight:
                                            .semibold
                                    )
                                )
                                .frame(
                                    width: 34,
                                    height: 34
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(
                            .vertical,
                            2
                        )
                    }
                }
                .padding(.top, 6)
            }

            Button {
                showingExerciseLibrary =
                    true
            } label: {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Add exercise",
                        norwegian: "Legg til øvelse"
                    ),
                    systemImage:
                        "plus.circle.fill"
                )
                .font(
                    .subheadline
                        .weight(.semibold)
                )
                .frame(
                    maxWidth: .infinity
                )
                .frame(height: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(
                ATHLTHTheme.accent
            )
            .background(
                ATHLTHTheme
                    .accentSoft,
                in:
                    RoundedRectangle(
                        cornerRadius: 14,
                        style:
                            .continuous
                    )
            )
            .padding(.top, 8)

            Button {
                showingAIExercisePlanner =
                    true
            } label: {
                HStack(spacing: 9) {
                    Image(
                        systemName:
                            "sparkles"
                    )
                    .font(
                        .system(
                            size: 15,
                            weight:
                                .semibold
                        )
                    )

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "AI choose for me",
                            norwegian:
                                "AI velg for meg"
                        )
                    )
                    .font(
                        .subheadline
                            .weight(
                                .semibold
                            )
                    )

                    Spacer()

                    Text("ATHLTH+")
                        .font(
                            .caption2
                                .weight(
                                    .bold
                                )
                        )
                        .padding(
                            .horizontal,
                            7
                        )
                        .frame(height: 23)
                        .background(
                            Color.white
                                .opacity(0.72),
                            in: Capsule()
                        )
                }
                .foregroundStyle(
                    ATHLTHTheme
                        .accentDeep
                )
                .padding(
                    .horizontal,
                    14
                )
                .frame(
                    maxWidth:
                        .infinity
                )
                .frame(height: 46)
                .background(
                    LinearGradient(
                        colors: [
                            ATHLTHTheme
                                .premiumGold
                                .opacity(
                                    0.16
                                ),
                            ATHLTHTheme
                                .vitality
                                .opacity(
                                    0.10
                                )
                        ],
                        startPoint:
                            .leading,
                        endPoint:
                            .trailing
                    ),
                    in:
                        RoundedRectangle(
                            cornerRadius: 14,
                            style:
                                .continuous
                        )
                )
                .overlay {
                    RoundedRectangle(
                        cornerRadius: 14,
                        style:
                            .continuous
                    )
                    .stroke(
                        ATHLTHTheme
                            .premiumGold
                            .opacity(0.30),
                        lineWidth: 0.8
                    )
                }
            }
            .buttonStyle(.plain)
            .padding(.top, 7)
        }
    }

    private func addExercise(_ exercise: Exercise) {
        let draft = StrengthTreadmillWarmUpDefaults.plannedExercise(
            for: exercise
        )
        if StrengthTreadmillWarmUpDefaults.isTreadmill(exercise.snapshot.name) ||
            StrengthTreadmillWarmUpDefaults.isTreadmill(exercise.snapshot.displayName) {
            // A treadmill warm-up is not silently committed as 3 × 5 min.
            // Confirm (or customize) the one-set, ten-minute suggestion.
            pendingTreadmillSetup = draft
        } else {
            configuredExercises.append(draft)
        }
    }

    private func exerciseSummary(
        _ exercise:
            PlannedExercise
    ) -> String {
        var parts = [
            exercise.compactTargetSummary
        ]

        if let load =
                exercise.compactLoadSummary {
            parts.append(load)
        }

        if let rpe =
            exercise.targetRPE {
            parts.append(
                String(
                    format: "RPE %.1f",
                    rpe
                )
            )
        }

        if let rest =
            exercise.restSeconds {
            parts.append(
                ATHLTHLocalization.format(
                    english: "%d s rest",
                    norwegian: "%d s hvile",
                    rest
                )
            )
        }

        return parts.joined(
            separator: " · "
        )
    }

    private var strengthIntroCard: some View {
        ATHLTHPlanSurface(density: .compact) {
            HStack(alignment: .top, spacing: 13) {
                Image(systemName: "dumbbell")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(width: 48, height: 48)
                    .background(
                        ATHLTHTrainDesign.paleGold.opacity(0.42),
                        in: RoundedRectangle(cornerRadius: 14)
                    )
                VStack(alignment: .leading, spacing: 5) {
                    Text(session.title)
                        .font(.system(size: 22, weight: .semibold, design: .serif))
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(ATHLTHLocalization.choose(
                        english: trackingMode == .advanced
                            ? "Adjust sets, coaching and workout details."
                            : "Ready to train. Exercises and sets can be added as you go.",
                        norwegian: trackingMode == .advanced
                            ? "Juster sett, veiledning og øktdetaljer."
                            : "Klar til trening. Øvelser og sett kan legges til underveis."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainDesign.ink.opacity(0.72))
                    .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var trackingModeButton: some View {
        ATHLTHQuickStartSetupModeButton(advanced: trackingMode == .advanced) {
            let next: StrengthTrackingMode =
                trackingMode == .advanced ? .simple : .advanced
            withAnimation(.easeInOut(duration: 0.2)) {
                trackingMode = next
            }
            settings.recordAdvancedSetup(next == .advanced, for: .strength)
        }
    }

}

/// The workout-scoped Audio Coach editor for strength sessions only.
/// Running, walking and other sports use their existing session editors.
struct StrengthAudioCoachSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var configuration: StrengthAudioCoachConfiguration
    var simpleMode = false
    @State private var showingVoiceChoices = false

    private var liveSuggestionsBinding: Binding<Bool> {
        Binding(get: { configuration.shouldOfferLiveSuggestions },
                set: { configuration.liveSuggestionsEnabled = $0 })
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        NavigationStack {
            if simpleMode {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 16) {
                            Toggle("Audio Coach", isOn: $configuration.enabled).font(.title3.weight(.semibold))
                            Toggle(tr("Live Coach suggestions", "Live Coach-forslag"), isOn: liveSuggestionsBinding)
                                .accessibilityIdentifier("athlth-live-coach-session-toggle")
                            if configuration.enabled {
                                Divider()
                                Text(tr("What do you want to hear?", "Hva vil du høre?")).font(.headline)
                                Toggle(tr("When I finish a set", "Når jeg er ferdig med et sett"), isOn: $configuration.announceSetComplete)
                                Toggle(tr("What exercise comes next", "Hvilken øvelse som kommer neste"), isOn: $configuration.announceNextExercise)
                                Toggle(tr("When my rest is over", "Når hvilepausen er ferdig"), isOn: $configuration.announceRestComplete)
                                Toggle(tr("Reminder before rest ends", "Beskjed før pausen er ferdig"), isOn: $configuration.announceRestCountdown)
                                if configuration.announceRestCountdown {
                                    Picker(tr("Time left", "Tid igjen"), selection: $configuration.restCountdownSeconds) {
                                        ForEach(Array(Set([5, 10, 15, 30, configuration.restCountdownSeconds])).sorted(), id: \.self) { Text("\($0) s").tag($0) }
                                    }
                                }
                            }
                        }.padding(18).background(.white, in: RoundedRectangle(cornerRadius: 20))
                        if configuration.enabled {
                            DisclosureGroup(tr("Want another reminder?", "Ønsker du en annen beskjed?")) { strengthRequestCard }
                        }
                    }.padding(16).frame(maxWidth: 680).frame(maxWidth: .infinity)
                }.background(ATHLTHPlanDesign.canvas)
                    .tint(ATHLTHPlanDesign.accentInk)
                    .navigationTitle("Audio Coach")
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Done", "Ferdig")) { dismiss() } } }
            } else {
            Form {
                if configuration.enabled { Section { strengthRequestCard } }
                Section {
                    Toggle("Audio Coach", isOn: $configuration.enabled)
                        .tint(ATHLTHTheme.premiumGold)
                    Toggle(tr("Live Coach suggestions", "Live Coach-forslag"), isOn: liveSuggestionsBinding)
                        .tint(ATHLTHTheme.premiumGold)
                        .accessibilityIdentifier("athlth-live-coach-session-toggle")
                    Text(tr("Suggestions can be turned off without turning off normal cues. Voice requires Audio Coach.",
                            "Forslag kan slås av uten å slå av vanlige beskjeder. Tale krever Audio Coach."))
                        .font(.caption).foregroundStyle(.secondary)
                } footer: {
                    Text(tr(
                        "These controls are available only for strength workouts, including supersets, circuits, EMOM, AMRAP and drop sets. Other sports keep their own Audio Coach options.",
                        "Disse valgene gjelder bare styrketrening, også supersett, sirkeltrening, EMOM, AMRAP og dropsett. Andre treningsformer beholder sine egne Audio Coach-valg."
                    ))
                }

                Section {
                    Toggle(tr("Completed set: reps and weight", "Fullført sett: reps og vekt"),
                           isOn: $configuration.announceSetComplete)
                    Toggle(tr("When an exercise is finished", "Når en øvelse er fullført"),
                           isOn: Binding(
                               get: { configuration.shouldAnnounceExerciseComplete },
                               set: { configuration.announceExerciseComplete = $0 }
                           ))
                    Toggle(tr("Next exercise and its target", "Neste øvelse og målet"),
                           isOn: $configuration.announceNextExercise)
                    Toggle(tr("Next set: reps, weight or time", "Neste sett: reps, vekt eller tid"),
                           isOn: Binding(
                               get: { configuration.shouldAnnounceNextSetDetails },
                               set: { configuration.announceNextSetDetails = $0 }
                           ))
                    Toggle(tr("Progress through the exercise list", "Fremdrift i øvelseslisten"),
                           isOn: Binding(
                               get: { configuration.shouldAnnounceExerciseProgress },
                               set: { configuration.announceExerciseProgress = $0 }
                           ))
                } header: {
                    Label(tr("Sets and exercises", "Sett og øvelser"), systemImage: "dumbbell")
                } footer: {
                    Text(tr(
                        "Targets are taken from the actual exercise and set. Time-based sets and machine resistance are read when available.",
                        "Målene hentes fra den aktuelle øvelsen og settet. Tid og apparatmotstand leses opp når det er oppgitt."
                    ))
                }
                .disabled(!configuration.enabled)

                Section {
                    Toggle(tr("When rest starts", "Når pausen starter"),
                           isOn: $configuration.announceRestStarted)
                    Toggle(tr("One spoken time-left reminder", "Én påminnelse om gjenværende tid"),
                           isOn: $configuration.announceRestCountdown)
                    if configuration.announceRestCountdown && configuration.resolvedCountdownFromRest == nil {
                        Picker(tr("Announce with time left", "Varsle når det gjenstår"),
                               selection: $configuration.restCountdownSeconds) {
                            ForEach([3, 5, 10, 15, 20, 30], id: \.self) { seconds in
                                Text("\(seconds) s").tag(seconds)
                            }
                        }
                    }
                    Toggle(tr("When rest is finished", "Når pausen er ferdig"),
                           isOn: $configuration.announceRestComplete)

                    Toggle(tr("Count aloud before rest begins", "Tell høyt ned til pause"),
                           isOn: Binding(
                               get: { configuration.resolvedCountdownToRest != nil },
                               set: { configuration.spokenCountdownToRestSeconds = $0 ? 10 : nil }
                           ))
                    if configuration.resolvedCountdownToRest != nil {
                        Picker(tr("Count from", "Start nedtelling fra"),
                               selection: Binding(
                                   get: { configuration.resolvedCountdownToRest ?? 10 },
                                   set: { configuration.spokenCountdownToRestSeconds = $0 }
                               )) {
                            ForEach(ATHLTHCoachSecondCountdown.offeredLengths, id: \.self) { seconds in
                                Text("\(seconds) s").tag(seconds)
                            }
                        }
                        Picker(tr("After countdown", "Etter nedtelling"),
                               selection: Binding(
                                   get: { configuration.afterCountdownToRest ?? .shortAlert },
                                   set: { configuration.afterCountdownToRest = $0 }
                               )) {
                            ForEach(ATHLTHCoachCountdownAfter.allCases) { value in
                                Text(value.title).tag(value)
                            }
                        }
                    }

                    Toggle(tr("Count aloud until rest is over", "Tell høyt ned til pausen er over"),
                           isOn: Binding(
                               get: { configuration.resolvedCountdownFromRest != nil },
                               set: { enabled in
                                   configuration.spokenCountdownFromRestSeconds = enabled ? 10 : nil
                                   if enabled { configuration.announceRestCountdown = false }
                               }
                           ))
                    if configuration.resolvedCountdownFromRest != nil {
                        Picker(tr("Count from", "Start nedtelling fra"),
                               selection: Binding(
                                   get: { configuration.resolvedCountdownFromRest ?? 10 },
                                   set: { configuration.spokenCountdownFromRestSeconds = $0 }
                               )) {
                            ForEach(ATHLTHCoachSecondCountdown.offeredLengths, id: \.self) { seconds in
                                Text("\(seconds) s").tag(seconds)
                            }
                        }
                        Picker(tr("After countdown", "Etter nedtelling"),
                               selection: Binding(
                                   get: { configuration.afterCountdownFromRest ?? .nextStep },
                                   set: { configuration.afterCountdownFromRest = $0 }
                               )) {
                            ForEach(ATHLTHCoachCountdownAfter.allCases) { value in
                                Text(value.title).tag(value)
                            }
                        }
                    }
                } header: {
                    Label(tr("Rest and recovery", "Pause og hvile"), systemImage: "timer")
                } footer: {
                    Text(tr(
                        "Uses the existing rest timer. Voice is optional and never replaces Watch haptics.",
                        "Bruker den eksisterende hviletimeren. Tale er valgfritt og erstatter aldri haptikk på klokken."
                    ))
                }
                .disabled(!configuration.enabled)

                Section {
                    ATHLTHScopedCountdownRulesEditor(
                        rules: $configuration.boundaryCountdownRules,
                        strengthOnly: true
                    )
                } header: {
                    Label(tr("Custom countdowns", "Egendefinerte nedtellinger"), systemImage: "timer")
                }
                .disabled(!configuration.enabled)

                Section {
                    Toggle(tr("Motivation after completed sets", "Motivasjon etter fullførte sett"),
                           isOn: Binding(
                               get: { configuration.resolvedMotivationEveryCompletedSets != nil },
                               set: { configuration.motivationEveryCompletedSets = $0 ? 3 : nil }
                           ))
                    if configuration.resolvedMotivationEveryCompletedSets != nil {
                        Picker(tr("Every", "Etter hvert"),
                               selection: Binding(
                                   get: { configuration.resolvedMotivationEveryCompletedSets ?? 3 },
                                   set: { configuration.motivationEveryCompletedSets = $0 }
                               )) {
                            ForEach([1, 2, 3, 5, 10], id: \.self) { count in
                                Text(tr("\(count) completed sets", "\(count) fullførte sett"))
                                    .tag(count)
                            }
                        }
                        TextField(
                            tr("Optional personal coaching sentence", "Valgfri egen coach-setning"),
                            text: Binding(
                                get: { configuration.personalMotivationPhrase ?? "" },
                                set: { configuration.personalMotivationPhrase = String($0.prefix(180)) }
                            ),
                            axis: .vertical
                        )
                        .lineLimit(2...4)
                        Text(tr(
                            "Leave the sentence empty for varied praise and encouragement. A personal sentence is spoken only at the chosen set milestones.",
                            "La feltet stå tomt for varierte skryt- og motivasjonsmeldinger. En egen setning leses kun ved antall sett du har valgt."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                } header: {
                    Label(tr("Your strength motivation", "Din styrkemotivasjon"),
                          systemImage: "sparkles")
                }
                .disabled(!configuration.enabled)

                Section {
                    Toggle(tr("Training progress summary", "Oppsummer øktfremdrift"),
                           isOn: $configuration.announceWorkoutStatus)
                    if configuration.announceWorkoutStatus {
                        Picker(tr("Every", "Hvert"),
                               selection: $configuration.workoutStatusIntervalMinutes) {
                            ForEach([5, 10, 15, 30], id: \.self) { minutes in
                                Text("\(minutes) min").tag(minutes)
                            }
                        }
                    }
                    HStack(spacing: 7) {
                        ForEach(ATHLTHCoachExperiencePreset.allCases) { preset in
                            Button {
                                applyExperience(preset)
                            } label: {
                                VStack(spacing: 4) {
                                    Text(preset.title)
                                        .font(.subheadline.weight(.semibold))
                                    Text(preset.subtitle)
                                        .font(.caption2)
                                        .multilineTextAlignment(.center)
                                        .lineLimit(2)
                                }
                                .frame(maxWidth: .infinity, minHeight: 60)
                                .foregroundStyle(selectedExperience == preset
                                    ? Color.white : ATHLTHTheme.primaryText)
                                .background(selectedExperience == preset
                                    ? ATHLTHTheme.accentDeep : ATHLTHTheme.accentSoft,
                                    in: RoundedRectangle(cornerRadius: 13))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Label(tr("Coaching frequency", "Hyppighet"), systemImage: "waveform")
                }
                .disabled(!configuration.enabled)

                Section {
                    Picker(tr("Language", "Språk"), selection: $configuration.language) {
                        ForEach(WatchAudioCoachLanguage.allCases, id: \.rawValue) { language in
                            Text(language.title).tag(language)
                        }
                    }
                    .onChange(of: configuration.language) { _, _ in
                        configuration.voiceIdentifier = nil
                    }

                    DisclosureGroup(
                        isExpanded: $showingVoiceChoices
                    ) {
                        ATHLTHCoachVoiceChoices(
                            selectedIdentifier: $configuration.voiceIdentifier,
                            language: configuration.language,
                            speechRate: configuration.speechRate,
                            speechVolume: configuration.speechVolume,
                            duckOtherAudio: configuration.duckOtherAudio,
                            speechStyle: configuration.speechStyle ?? .balanced
                        )
                    } label: {
                        Label(tr("Choose and test voice", "Velg og test stemme"),
                              systemImage: "speaker.wave.2")
                    }
                    Picker(tr("Speaking style", "Talemåte"),
                           selection: Binding(
                               get: { configuration.speechStyle ?? .balanced },
                               set: { configuration.speechStyle = $0 }
                           )) {
                        ForEach(ATHLTHCoachSpeechStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    HStack {
                        Text(tr("Voice speed", "Stemmehastighet"))
                        Spacer()
                        Text(configuration.speechRate.formatted(.number.precision(.fractionLength(2))))
                            .monospacedDigit()
                    }
                    Slider(value: $configuration.speechRate, in: 0.35...0.65, step: 0.01)
                    HStack {
                        Text(tr("Voice volume", "Stemmevolum"))
                        Spacer()
                        Text("\(Int((configuration.speechVolume * 100).rounded())) %")
                            .monospacedDigit()
                    }
                    Slider(value: $configuration.speechVolume, in: 0.2...1, step: 0.05)
                    Toggle(tr("Lower music while Coach speaks", "Demp musikk når coachen snakker"),
                           isOn: $configuration.duckOtherAudio)
                } header: {
                    Label(tr("Voice and music", "Stemme og musikk"), systemImage: "speaker.wave.2")
                }
                .disabled(!configuration.enabled)
            }
            .navigationTitle(tr("Audio Coach · Strength", "Audio Coach · Styrke"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Done", "Ferdig")) { dismiss() }
                }
            }
            }
        }
    }

    private var strengthRequestCard: some View {
        ATHLTHCoachRequestView(rules: Binding(
            get: { configuration.customStrengthEventRules ?? [] },
            set: { configuration.customStrengthEventRules = $0 }
        ), availability: .basicCoach(activity: .strength, hasRoute: false, structured: true), showSaved: true)
    }

    private var selectedExperience: ATHLTHCoachExperiencePreset? {
        ATHLTHCoachExperiencePreset.allCases.first { preset in
            let expected = configurationForPreset(preset)
            return configuration.announceSetComplete == expected.announceSetComplete
                && configuration.announceRestStarted == expected.announceRestStarted
                && configuration.announceRestCountdown == expected.announceRestCountdown
                && configuration.announceRestComplete == expected.announceRestComplete
                && configuration.announceNextExercise == expected.announceNextExercise
                && configuration.shouldAnnounceNextSetDetails == expected.shouldAnnounceNextSetDetails
                && configuration.shouldAnnounceExerciseProgress == expected.shouldAnnounceExerciseProgress
                && configuration.announceWorkoutStatus == expected.announceWorkoutStatus
        }
    }

    private func applyExperience(_ preset: ATHLTHCoachExperiencePreset) {
        configuration = configurationForPreset(preset)
    }

    private func configurationForPreset(
        _ preset: ATHLTHCoachExperiencePreset
    ) -> StrengthAudioCoachConfiguration {
        var value = configuration
        value.enabled = true
        value.announceRestComplete = true
        value.announceNextExercise = true
        switch preset {
        case .calm:
            value.announceSetComplete = false
            value.announceRestStarted = false
            value.announceRestCountdown = false
            value.announceNextSetDetails = false
            value.announceExerciseProgress = false
            value.announceWorkoutStatus = false
        case .balanced:
            value.announceSetComplete = true
            value.announceRestStarted = false
            value.announceRestCountdown = true
            value.announceNextSetDetails = true
            value.announceExerciseProgress = false
            value.announceWorkoutStatus = false
        case .active:
            value.announceSetComplete = true
            value.announceRestStarted = true
            value.announceRestCountdown = true
            value.announceNextSetDetails = true
            value.announceExerciseProgress = true
            value.announceWorkoutStatus = true
            value.workoutStatusIntervalMinutes = 15
        }
        return value
    }
}

private struct StrengthRestCueSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var configuration:
        StrengthRestCueConfiguration

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(
                        ATHLTHLocalization.choose(
                            english: "Automatic rest timer",
                            norwegian: "Automatisk hviletimer"
                        ),
                        isOn:
                            $configuration
                                .automaticRestTimer
                    )

                    Stepper(
                        value:
                            $configuration
                                .defaultRestSeconds,
                        in: 0...600,
                        step: 15
                    ) {
                        HStack {
                            Text(
                                ATHLTHLocalization.choose(
                                    english: "Default rest",
                                    norwegian: "Standard hvile"
                                )
                            )
                            Spacer()
                            Text(
                                "\(configuration.defaultRestSeconds) s"
                            )
                            .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(
                        !configuration
                            .automaticRestTimer
                    )

                    Toggle(
                        ATHLTHLocalization.choose(
                            english: "Start the next set automatically",
                            norwegian: "Start neste sett automatisk"
                        ),
                        isOn: Binding(
                            get: { configuration.autoContinue ?? false },
                            set: { configuration.autoContinue = $0 }
                        )
                    )
                    .disabled(
                        !configuration
                            .automaticRestTimer
                    )

                    Toggle(
                        ATHLTHLocalization.choose(
                            english: "Haptic when rest ends",
                            norwegian: "Haptikk når hvilen er ferdig"
                        ),
                        isOn:
                            $configuration
                                .hapticsEnabled
                    )
                }

                Section {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Exercise-specific rest times still take priority. The default is used when an exercise has no rest target.",
                            norwegian:
                                "Hviletid på den enkelte øvelsen har fortsatt prioritet. Standardverdien brukes når øvelsen ikke har egen hviletid."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english: "Rest & Cues",
                    norwegian: "Hvile & varsler"
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(
                    placement: .confirmationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Done",
                            norwegian: "Ferdig"
                        )
                    ) {
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct StrengthDisplayControlSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var keepScreenAwake: Bool
    @Binding var inputMode:
        WatchStrengthInputMode
    @Binding var effortMetric:
        StrengthEffortMetric
    let watchAvailable: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(
                        ATHLTHLocalization.choose(
                            english: "Keep iPhone screen awake",
                            norwegian: "Hold iPhone-skjermen aktiv"
                        ),
                        isOn: $keepScreenAwake
                    )
                }

                Section(
                    ATHLTHLocalization.choose(
                        english: "Set logging",
                        norwegian: "Registrering av sett"
                    )
                ) {
                    Picker(
                        ATHLTHLocalization.choose(
                            english: "Enter reps and weight on",
                            norwegian: "Registrer reps og vekt på"
                        ),
                        selection: $inputMode
                    ) {
                        Text(
                            WatchStrengthInputMode
                                .both.title
                        )
                        .tag(
                            WatchStrengthInputMode
                                .both
                        )

                        Text("iPhone")
                            .tag(
                                WatchStrengthInputMode
                                    .iPhone
                            )

                        if watchAvailable {
                            Text("Apple Watch")
                                .tag(
                                    WatchStrengthInputMode
                                        .appleWatch
                                )
                        }
                    }
                }

                Section(
                    ATHLTHLocalization.choose(
                        english: "Effort after each set",
                        norwegian: "Anstrengelse etter hvert sett"
                    )
                ) {
                    Picker(
                        ATHLTHLocalization.choose(
                            english: "Effort metric",
                            norwegian: "Anstrengelsesmåling"
                        ),
                        selection:
                            $effortMetric
                    ) {
                        ForEach(
                            StrengthEffortMetric.allCases
                        ) { metric in
                            Text(metric.title)
                                .tag(metric)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "RPE rates overall effort from 1–10. RIR records how many repetitions you felt you had left. Off keeps set logging faster.",
                            norwegian:
                                "RPE angir total anstrengelse fra 1–10. RIR registrerer hvor mange repetisjoner du følte du hadde igjen. Av gjør settregistreringen raskere."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Section {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Both keeps iPhone and Apple Watch synchronized. Choosing one device makes the other a read-only workout companion.",
                            norwegian:
                                "Begge holder iPhone og Apple Watch synkronisert. Velger du én enhet blir den andre en skrivebeskyttet treningspartner."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(
                ATHLTHLocalization.choose(
                    english: "Display & Input",
                    norwegian: "Skjerm & registrering"
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(
                    placement: .confirmationAction
                ) {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "Done",
                            norwegian: "Ferdig"
                        )
                    ) {
                        dismiss()
                    }
                }
            }
        }
    }
}


// Session-local voice countdowns. Rules are snapshots for this workout;
 // editing them must never mutate the athlete's global Audio Coach defaults.
private struct ATHLTHScopedCountdownRulesEditor: View {
    @Binding var rules: [ATHLTHCoachBoundaryCountdownRule]?
    let strengthOnly: Bool

    private func field<Value>(
        _ rule: ATHLTHCoachBoundaryCountdownRule,
        _ path: WritableKeyPath<ATHLTHCoachBoundaryCountdownRule, Value>
    ) -> Binding<Value> {
        Binding(
            get: {
                (rules ?? []).first(where: { $0.id == rule.id })?[keyPath: path]
                    ?? rule[keyPath: path]
            },
            set: { newValue in
                var updated = rules ?? []
                guard let index = updated.firstIndex(where: { $0.id == rule.id }) else {
                    return
                }
                updated[index][keyPath: path] = newValue
                rules = updated
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(rules ?? []) { rule in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Toggle(
                            ATHLTHLocalization.choose(english: "Enabled", norwegian: "Aktiv"),
                            isOn: field(rule, \.enabled)
                        )
                        Spacer(minLength: 8)
                        Button(role: .destructive) {
                            let remaining = (rules ?? []).filter { $0.id != rule.id }
                            rules = remaining.isEmpty ? nil : remaining
                        } label: {
                            Image(systemName: "trash")
                        }
                        .accessibilityLabel(
                            ATHLTHLocalization.choose(
                                english: "Remove countdown",
                                norwegian: "Fjern nedtelling"
                            )
                        )
                    }

                    Picker(
                        ATHLTHLocalization.choose(english: "Scope", norwegian: "Gjelder"),
                        selection: field(rule, \.scope)
                    ) {
                        ForEach(ATHLTHCoachBoundaryCountdownRule.Scope.allCases) { scope in
                            Text(scope.title).tag(scope)
                        }
                    }

                    Picker(
                        ATHLTHLocalization.choose(english: "When", norwegian: "Når"),
                        selection: field(rule, \.boundary)
                    ) {
                        ForEach(ATHLTHCoachBoundaryCountdownRule.Boundary.allCases) { boundary in
                            Text(boundary.title).tag(boundary)
                        }
                    }

                    Picker(
                        ATHLTHLocalization.choose(english: "Count from", norwegian: "Tell ned fra"),
                        selection: field(rule, \.seconds)
                    ) {
                        ForEach(ATHLTHCoachSecondCountdown.offeredLengths, id: \.self) { seconds in
                            Text("\(seconds) s").tag(seconds)
                        }
                    }

                    Picker(
                        ATHLTHLocalization.choose(english: "After countdown", norwegian: "Etter nedtelling"),
                        selection: field(rule, \.after)
                    ) {
                        ForEach(ATHLTHCoachCountdownAfter.allCases) { action in
                            Text(action.title).tag(action)
                        }
                    }
                }
                .padding(12)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
            }

            Button {
                var updated = rules ?? []
                guard updated.count < 20 else { return }
                updated.append(ATHLTHCoachBoundaryCountdownRule())
                rules = updated
            } label: {
                Label(
                    ATHLTHLocalization.choose(
                        english: "Add countdown",
                        norwegian: "Legg til nedtelling"
                    ),
                    systemImage: "plus.circle"
                )
            }
            .disabled((rules ?? []).count >= 20)

            if strengthOnly {
                Text(ATHLTHLocalization.choose(
                    english: "Spoken countdowns require an actual timed set, rest or group.",
                    norwegian: "Talt nedtelling krever et tidsbestemt sett, en pause eller en gruppe."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }
}
