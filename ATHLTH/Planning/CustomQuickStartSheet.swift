import SwiftUI

enum CustomQuickWorkoutActivity: String, CaseIterable, Identifiable, Hashable, Codable {
    case hiit
    case circuit
    case functional
    case cycling
    case rowing
    case stairClimber
    case mobility
    case yoga
    case sports
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hiit: return "HIIT"
        case .circuit: return "Circuit"
        case .functional: return ATHLTHLocalization.choose(english: "Functional", norwegian: "Funksjonell")
        case .cycling: return ATHLTHLocalization.choose(english: "Cycling", norwegian: "Sykling")
        case .rowing: return ATHLTHLocalization.choose(english: "Rowing", norwegian: "Roing")
        case .stairClimber: return ATHLTHLocalization.choose(english: "Stairs", norwegian: "Trapper")
        case .mobility: return ATHLTHLocalization.choose(english: "Mobility", norwegian: "Mobilitet")
        case .yoga: return "Yoga"
        case .sports: return "Sports"
        case .other: return ATHLTHLocalization.choose(english: "Other", norwegian: "Annet")
        }
    }

    var subtitle: String {
        switch self {
        case .hiit: return "High intensity"
        case .circuit: return "Stations"
        case .functional: return "Mixed movement"
        case .cycling: return "Indoor / outdoor"
        case .rowing: return "Erg / water"
        case .stairClimber: return "Stepper"
        case .mobility: return "Move better"
        case .yoga: return "Flow"
        case .sports: return "Game / practice"
        case .other: return "Anything else"
        }
    }

    var systemImage: String {
        switch self {
        case .hiit: return "figure.highintensity.intervaltraining"
        case .circuit: return "arrow.trianglehead.2.clockwise.rotate.90"
        case .functional: return "figure.cross.training"
        case .cycling: return "figure.outdoor.cycle"
        case .rowing: return "figure.rower"
        case .stairClimber: return "figure.stair.stepper"
        case .mobility: return "figure.flexibility"
        case .yoga: return "figure.yoga"
        case .sports: return "sportscourt.fill"
        case .other: return "figure.mixed.cardio"
        }
    }

    var localizedTitle: String {
        switch self {
        case .hiit: return "HIIT"
        case .circuit: return tr("Circuit", "Sirkeltrening")
        case .functional: return tr("Functional", "Funksjonell")
        case .cycling: return tr("Cycling", "Sykling")
        case .rowing: return tr("Rowing", "Roing")
        case .stairClimber: return tr("Stairs", "Trapper")
        case .mobility: return tr("Mobility", "Mobilitet")
        case .yoga: return "Yoga"
        case .sports: return tr("Sports", "Idrett")
        case .other: return tr("Other", "Annet")
        }
    }

    var localizedSubtitle: String {
        switch self {
        case .hiit: return tr("High intensity", "Høy intensitet")
        case .circuit: return tr("Stations", "Flere stasjoner")
        case .functional: return tr("Mixed movement", "Variert trening")
        case .cycling: return tr("Indoor / outdoor", "Inne eller ute")
        case .rowing: return tr("Erg / water", "Maskin eller vann")
        case .stairClimber: return tr("Stair machine", "Trapper eller stepper")
        case .mobility: return tr("Move better", "Bevegelighet")
        case .yoga: return tr("Flow", "Flyt og kontroll")
        case .sports: return tr("Game / practice", "Kamp eller trening")
        case .other: return tr("Anything else", "Andre aktiviteter")
        }
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var watchKind: WatchWorkoutKind {
        switch self {
        case .hiit: return .hiit
        case .circuit, .functional: return .functional
        case .cycling: return .cycling
        case .rowing: return .rowing
        case .stairClimber: return .stairClimbing
        case .mobility: return .other
        case .yoga: return .yoga
        case .sports, .other: return .other
        }
    }
}

enum CustomQuickWorkoutMethod: String, CaseIterable, Identifiable, Hashable, Codable {
    case open
    case intervals
    case emom
    case amrap
    case tabata
    case forTime

    var id: String { rawValue }

    var title: String {
        switch self {
        case .open: return ATHLTHLocalization.choose(english: "Open", norwegian: "Åpen")
        case .intervals: return ATHLTHLocalization.choose(english: "Intervals", norwegian: "Intervaller")
        case .emom: return "EMOM"
        case .amrap: return "AMRAP"
        case .tabata: return "Tabata"
        case .forTime: return ATHLTHLocalization.choose(english: "For Time", norwegian: "På tid")
        }
    }

    var subtitle: String {
        switch self {
        case .open: return ATHLTHLocalization.choose(english: "Stop when done", norwegian: "Stopp når du er ferdig")
        case .intervals: return ATHLTHLocalization.choose(english: "Work + rest", norwegian: "Arbeid + hvile")
        case .emom: return "Every minute"
        case .amrap: return ATHLTHLocalization.choose(english: "Max rounds", norwegian: "Flest runder")
        case .tabata: return "20 / 10"
        case .forTime: return ATHLTHLocalization.choose(english: "Beat the clock", norwegian: "Slå klokken")
        }
    }

    var localizedTitle: String {
        switch self {
        case .open: return tr("Open", "Fri økt")
        case .intervals: return tr("Intervals", "Intervaller")
        case .emom: return "EMOM"
        case .amrap: return "AMRAP"
        case .tabata: return "Tabata"
        case .forTime: return tr("For Time", "På tid")
        }
    }

    var localizedSubtitle: String {
        switch self {
        case .open: return tr("Stop when done", "Stopp når du er ferdig")
        case .intervals: return tr("Work and rest", "Drag og pause")
        case .emom: return tr("Every minute", "Hvert minutt")
        case .amrap: return tr("As many rounds as possible", "Flest mulig runder")
        case .tabata: return "20 / 10"
        case .forTime: return tr("Beat the clock", "Mot klokken")
        }
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var systemImage: String {
        switch self {
        case .open: return "play.fill"
        case .intervals: return "timer"
        case .emom: return "clock.arrow.circlepath"
        case .amrap: return "repeat"
        case .tabata: return "bolt.fill"
        case .forTime: return "stopwatch.fill"
        }
    }
}

/// The second Basic screen only exposes modes meaningful for the activity
/// chosen on the first screen. The policy is shared with tests and the setup
/// guard, not merely a visual filter.
enum ATHLTHBasicCustomActivityModePolicy {
    static func methods(
        for activity: CustomQuickWorkoutActivity
    ) -> [CustomQuickWorkoutMethod] {
        switch activity {
        case .hiit, .circuit, .functional:
            return CustomQuickWorkoutMethod.allCases
        case .cycling, .rowing, .stairClimber:
            return [.open, .intervals, .forTime]
        case .mobility, .yoga, .sports, .other:
            return [.open, .forTime]
        }
    }

    static func isAvailable(
        _ method: CustomQuickWorkoutMethod,
        for activity: CustomQuickWorkoutActivity
    ) -> Bool {
        methods(for: activity).contains(method)
    }
}

struct CustomQuickWorkoutConfiguration: Hashable {
    var activity: CustomQuickWorkoutActivity
    var method: CustomQuickWorkoutMethod
    var durationMinutes: Int
    var workSeconds: Int
    var restSeconds: Int
    var rounds: Int
    /// Optional presentation label for universal free sessions. The real
    /// recording category and its Watch activity stay unchanged.
    var titleOverride: String? = nil
    var sportCategory: ATHLTHSportCategory? = nil
    var audioCoach: WatchAudioCoachConfiguration = .disabled
    var selectedFriendIDs: Set<UUID> = []
    var socialMode: SocialWorkoutParticipationMode = .physical

    var title: String {
        if let titleOverride, !titleOverride.isEmpty { return titleOverride }
        return method == .open
            ? activity.localizedTitle
            : "\(activity.localizedTitle) · \(method.localizedTitle)"
    }

    var detail: String {
        switch method {
        case .open:
            return ATHLTHLocalization.choose(english: "Open workout", norwegian: "Åpen økt")
        case .intervals:
            return ATHLTHLocalization.choose(english: "\(rounds) rounds · \(workSeconds)s work / \(restSeconds)s rest", norwegian: "\(rounds) runder · \(workSeconds) s arbeid / \(restSeconds) s hvile")
        case .emom:
            return "\(durationMinutes) min · every minute"
        case .amrap:
            return ATHLTHLocalization.choose(english: "\(durationMinutes) min · as many rounds as possible", norwegian: "\(durationMinutes) min · så mange runder som mulig")
        case .tabata:
            return ATHLTHLocalization.choose(english: "\(rounds) rounds · 20s work / 10s rest", norwegian: "\(rounds) runder · 20 s arbeid / 10 s hvile")
        case .forTime:
            return ATHLTHLocalization.choose(english: "For time · \(durationMinutes) min cap", norwegian: "På tid · maks \(durationMinutes) min")
        }
    }
}

extension CustomQuickWorkoutConfiguration {
    static func openTimed(activity: CustomQuickWorkoutActivity = .other, sportCategory: ATHLTHSportCategory? = nil) -> Self {
        .init(activity: activity, method: .open, durationMinutes: 45,
              workSeconds: 40, restSeconds: 20, rounds: 8,
              titleOverride: activity == .sports ? (sportCategory?.title ?? activity.localizedTitle) :
                ATHLTHLocalization.choose(english: "Free training", norwegian: "Fri trening"),
              sportCategory: activity == .sports ? sportCategory : nil)
    }

    var trainTogetherInvitePayload: SocialWorkoutInvitePayload {
        let snapshot = PlannedSession(
            id: UUID(),
            title: title,
            kind: .custom,
            scheduledStart: nil,
            durationMinutes: method == .open ? nil : durationMinutes,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil,
            exercises: [],
            notes: detail
        )
        return SocialWorkoutInvitePayload(
            workout: snapshot,
            participationMode: socialMode,
            maxParticipants: min(6, max(2, selectedFriendIDs.count + 1))
        )
    }
}

enum CustomQuickStartDestination {
    case watch
    case phoneTimer
    case retrospective
}

struct CustomQuickStartSheet: View {
    @EnvironmentObject private var liveSharing: ATHLTHCrossDeviceWorkoutStore
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore

    let trainingDeviceProvider: TrainingDeviceProvider
    let watchConnected: Bool
    let onStart: (CustomQuickWorkoutConfiguration, CustomQuickStartDestination) -> Void
    /// Free Training and Sports reuse the compact, zero-planning view.
    /// Custom / Egendefinert keeps the complete activity and method editor.
    let simpleFreeTraining: Bool

    @State private var shareThisWorkoutOnIPad = false
    @State private var activity: CustomQuickWorkoutActivity = .hiit
    @State private var sportCategory: ATHLTHSportCategory = .other
    @State private var showingOtherActivities = false
    @State private var method: CustomQuickWorkoutMethod = .open
    @State private var durationMinutes = 20
    @State private var workSeconds = 40
    @State private var restSeconds = 20
    @State private var rounds = 8
    @State private var audioCoachDraft = AudioCoachDraft()
    @State private var audioCoachLoaded = false
    @State private var selectedFriendIDs: Set<UUID> = []
    @State private var socialMode: SocialWorkoutParticipationMode = .physical

    init(
        trainingDeviceProvider: TrainingDeviceProvider,
        watchConnected: Bool,
        initialActivity: CustomQuickWorkoutActivity = .hiit,
        simpleFreeTraining: Bool = false,
        onStart: @escaping (CustomQuickWorkoutConfiguration,
                            CustomQuickStartDestination) -> Void
    ) {
        self.trainingDeviceProvider = trainingDeviceProvider
        self.watchConnected = watchConnected
        self.onStart = onStart
        self.simpleFreeTraining = simpleFreeTraining
        _activity = State(initialValue: simpleFreeTraining && initialActivity != .sports ? .other : initialActivity)
    }

    private let ink = ATHLTHTheme.primaryText
    private let muted = ATHLTHTheme.mutedText
    private let accent = ATHLTHTheme.accentDeep
    private let columns = [
        GridItem(.flexible(), spacing: 9),
        GridItem(.flexible(), spacing: 9)
    ]

    private var canUseWatch: Bool {
        trainingDeviceProvider == .appleWatch && watchConnected
    }

    private var recordedWorkouts: [CustomQuickWorkoutRecord] {
        Array(CustomQuickWorkoutJournal.load(
            userID: session.profile.userID
        ).prefix(3))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    if simpleFreeTraining {
                        freeTrainingIntro
                        if activity == .sports { sportDisciplinePicker }
                    } else {
                    ATHLTHSimpleWorkoutIdentityCard(
                        title: previewConfiguration.title,
                        summary: method.localizedSubtitle,
                        symbol: activity.systemImage
                    )

                    if method != .open {
                        Button {
                            method = .open
                        } label: {
                            Label(tr("Return to free training", "Tilbake til fri trening"),
                                  systemImage: "arrow.uturn.backward")
                                .font(.subheadline.weight(.medium))
                                .frame(minHeight: 44)
                        }
                        .tint(ATHLTHTrainDesign.bronze)
                    }

                    sectionTitle(tr("Other ways to train", "Andre måter å trene på"))
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(availableMethods.filter { $0 != .open }) { option in
                            ATHLTHBasicActivityModeTile(
                                title: option.localizedTitle,
                                subtitle: option.localizedSubtitle,
                                symbol: option.systemImage,
                                selected: method == option
                            ) {
                                method = option
                            }
                        }
                    }

                    DisclosureGroup(isExpanded: $showingOtherActivities) {
                        LazyVGrid(columns: columns, spacing: 9) {
                            ForEach(CustomQuickWorkoutActivity.allCases) { kind in
                                activityTile(kind)
                            }
                        }
                        .padding(.top, 8)
                    } label: {
                        Label(
                            tr("Activity · \(activity.localizedTitle)",
                               "Aktivitet · \(activity.localizedTitle)"),
                            systemImage: "slider.horizontal.3"
                        )
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                        .frame(minHeight: 44)
                    }
                    .tint(ATHLTHTrainDesign.bronze)
                    .padding(12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))

                    configurationControls

                    ATHLTHPlanSurface(ghost: false, density: .compact) {
                        VStack(alignment: .leading, spacing: 10) {
                            WorkoutFriendPicker(
                                selectedFriendIDs: $selectedFriendIDs
                            )
                            if !selectedFriendIDs.isEmpty {
                                Divider()
                                WorkoutSocialModePicker(mode: $socialMode)
                            }
                        }
                    }

                    if canUseWatch {
                        DisclosureGroup(tr("Audio Coach (optional)", "Audio Coach (valgfritt)")) {
                            AudioCoachSetupCard(
                                draft: $audioCoachDraft,
                                showRouteOptions: false,
                                showStructuredOptions: false
                            )
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(14)
                        .background(.white, in: RoundedRectangle(cornerRadius: 17))
                    }

                    if !recordedWorkouts.isEmpty {
                        recentRecordings
                    }
                    }
                }
                .padding(20)
                .padding(.bottom, 110)
            }
            .athlthCoachAddBar()
            .background(ATHLTHTheme.canvasTop.ignoresSafeArea())
            .navigationTitle(simpleFreeTraining
                ? (activity == .sports ? activity.localizedTitle : tr("Free training", "Fri trening"))
                : tr("Custom workout", "Egendefinert økt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 5) {
                    if !simpleFreeTraining {
                        ATHLTHLiveWorkoutPrestartToggle(isOn: $shareThisWorkoutOnIPad)
                    }
                    if simpleFreeTraining {
                        ATHLTHSimpleDeviceStartBar(
                            watchAvailable: canUseWatch, starting: false,
                            preferWatch: canUseWatch && !ATHLTHDeviceRole.isIPad
                        ) { device in
                            liveSharing.prepareOneWorkoutSharing(shareThisWorkoutOnIPad)
                            onStart(previewConfiguration, device == .appleWatch ? .watch : .phoneTimer)
                            dismiss()
                        }
                    } else {
                    ATHLTHQuickStartDeviceLaunchBar(
                        watchAvailable: canUseWatch,
                        onIPhone: {
                            liveSharing.prepareOneWorkoutSharing(
                                shareThisWorkoutOnIPad
                            )
                            onStart(previewConfiguration, .phoneTimer)
                            dismiss()
                        },
                        onAppleWatch: {
                            guard canUseWatch else { return }
                            liveSharing.prepareOneWorkoutSharing(
                                shareThisWorkoutOnIPad
                            )
                            onStart(previewConfiguration, .watch)
                            dismiss()
                        },
                        preferAppleWatch: canUseWatch && !ATHLTHDeviceRole.isIPad,
                        supportingText: canUseWatch && method != .open
                            ? tr(
                                "Custom intervals are not transferred to Watch yet.",
                                "Egendefinerte drag og pauser overføres ennå ikke til klokken."
                            )
                            : nil
                    )
                    }

                    if !simpleFreeTraining {
                    Button {
                        onStart(previewConfiguration, .retrospective)
                        dismiss()
                    } label: {
                        Label(
                            tr("Log a completed workout", "Registrer økt i etterkant"),
                            systemImage: "square.and.pencil"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(minHeight: 44)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .disabled(!selectedFriendIDs.isEmpty)
                    .padding(.horizontal, 16)

                    if !selectedFriendIDs.isEmpty {
                        Text(tr(
                            "Train Together invitations require a live workout, not a retrospective entry.",
                            "Tren sammen-invitasjoner krever en aktiv økt, ikke registrering i etterkant."
                        ))
                        .font(.caption2)
                        .foregroundStyle(muted)
                        .padding(.horizontal, 20)
                    }
                    }
                }
                .background(.regularMaterial)
            }
        }
        .onChange(of: activity) { _, _ in
            // Preserve the correct recording category but never carry an
            // EMOM/AMRAP option into cycling, yoga or other activities.
            if !availableMethods.contains(method) { method = .open }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task {
            if !simpleFreeTraining {
                if let invited = social.takePreparedQuickTrainFriends() {
                    selectedFriendIDs = invited
                }
                if !audioCoachLoaded {
                    audioCoachDraft.load(from: settings)
                    audioCoachLoaded = true
                }
                if social.trainingPartners.isEmpty {
                    await social.refresh()
                }
            }
            // Paired does not mean the athlete brought the Watch.
            watchConnection.connect()
        }
    }

    private var freeTrainingIntro: some View {
        ATHLTHSimpleWorkoutIdentityCard(
            title: activity == .sports ? sportCategory.title : tr("Free training", "Fri trening"),
            summary: activity == .sports
                ? tr("Play or practice. iPhone measures time; Apple Watch can also record heart rate and calories when available.",
                     "Kamp eller trening. iPhone måler tid; Apple Watch kan også registrere puls og kalorier når tilgjengelig.")
                : tr("No plan or targets. Start training and stop whenever you are done.",
                     "Ingen plan eller mål. Start treningen og avslutt når du er ferdig."),
            symbol: activity == .sports ? sportCategory.systemImage : "figure.cross.training"
        )
        .accessibilityIdentifier("athlth-free-training-quick-start")
    }

    private var sportDisciplinePicker: some View {
        Menu {
            Picker(tr("Sport", "Sportsgren"), selection: $sportCategory) {
                ForEach(ATHLTHSportCategory.allCases) { sport in
                    Label(sport.title, systemImage: sport.systemImage).tag(sport)
                }
            }
        } label: {
            HStack(spacing: 13) {
                Image(systemName: sportCategory.systemImage)
                    .font(.title2.weight(.semibold))
                    .frame(width: 46, height: 46)
                    .background(ATHLTHTheme.accentSoft, in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Sport", "Sportsgren")).font(.caption).foregroundStyle(muted)
                    Text(sportCategory.title).font(.headline).foregroundStyle(ink)
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.subheadline)
            }
            .foregroundStyle(accent)
            .padding(14).frame(maxWidth: .infinity, minHeight: 64)
            .background(.white, in: RoundedRectangle(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(ATHLTHTheme.border, lineWidth: 0.7) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Choose sport", "Velg sportsgren"))
        .accessibilityValue(sportCategory.title)
    }

    private var availableMethods: [CustomQuickWorkoutMethod] {
        ATHLTHBasicCustomActivityModePolicy.methods(for: activity)
    }

    private func activityTile(_ kind: CustomQuickWorkoutActivity) -> some View {
        let selected = activity == kind
        return Button {
            activity = kind
        } label: {
            HStack(spacing: 9) {
                Image(systemName: kind.systemImage)
                    .font(.system(size: 18))
                    .foregroundStyle(selected ? accent : muted)
                    .frame(width: 33, height: 33)
                    .background(
                        selected ? ATHLTHTheme.accentSoft : ATHLTHTheme.canvasTop,
                        in: RoundedRectangle(cornerRadius: 11)
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text(kind.localizedTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(kind.localizedSubtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(accent)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 63)
            .background(
                selected ? ATHLTHTheme.accentSoft.opacity(0.55) : .white,
                in: RoundedRectangle(cornerRadius: 17)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 17)
                    .strokeBorder(selected ? accent.opacity(0.32)
                                           : ATHLTHTheme.border, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private var previewConfiguration: CustomQuickWorkoutConfiguration {
        if simpleFreeTraining { return .openTimed(activity: activity, sportCategory: activity == .sports ? sportCategory : nil) }
        return CustomQuickWorkoutConfiguration(
            activity: activity,
            method: method,
            durationMinutes: durationMinutes,
            workSeconds: workSeconds,
            restSeconds: restSeconds,
            rounds: rounds,
            titleOverride: simpleFreeTraining
                ? tr("Free training", "Fri trening") : nil,
            audioCoach: simpleFreeTraining
                ? .disabled : audioCoachDraft.configuration(),
            selectedFriendIDs: selectedFriendIDs,
            socialMode: socialMode
        )
    }

    @ViewBuilder
    private var configurationControls: some View {
        if method != .open {
            VStack(alignment: .leading, spacing: 11) {
                sectionTitle(tr("Details", "Detaljer"))
                switch method {
                case .open:
                    EmptyView()
                case .intervals:
                    stepperRow(tr("Rounds", "Drag"), value: $rounds, range: 1...30)
                    stepperRow(tr("Work", "Arbeid"), value: $workSeconds,
                               range: 10...300, suffix: ATHLTHLocalization.choose(english: " sec", norwegian: " sek"), step: 5)
                    stepperRow(tr("Rest", "Pause"), value: $restSeconds,
                               range: 5...180, suffix: ATHLTHLocalization.choose(english: " sec", norwegian: " sek"), step: 5)
                case .emom, .amrap:
                    stepperRow(tr("Duration", "Varighet"), value: $durationMinutes,
                               range: 5...60, suffix: " min", step: 5)
                case .tabata:
                    stepperRow(tr("Rounds", "Drag"), value: $rounds, range: 4...20)
                    Text(tr("20 seconds work / 10 seconds rest",
                            "20 sekunder arbeid / 10 sekunder pause"))
                        .font(.caption)
                        .foregroundStyle(muted)
                case .forTime:
                    stepperRow(tr("Time cap", "Tidsgrense"), value: $durationMinutes,
                               range: 5...120, suffix: " min", step: 5)
                }
            }
            .padding(15)
            .background(.white, in: RoundedRectangle(cornerRadius: 20))
        }
    }

    private var recentRecordings: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("RECENTLY LOGGED", "SIST REGISTRERT"))
            ForEach(recordedWorkouts) { workout in
                HStack(spacing: 10) {
                    Image(systemName: workout.activity.systemImage)
                        .foregroundStyle(accent)
                        .frame(width: 33, height: 33)
                        .background(ATHLTHTheme.accentSoft,
                                    in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(workout.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ink)
                        Text(workout.evidence.label)
                            .font(.caption2)
                            .foregroundStyle(muted)
                    }
                    Spacer()
                    Text("\(Int(workout.durationSeconds / 60)) min")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(muted)
                }
                .padding(11)
                .background(.white, in: RoundedRectangle(cornerRadius: 16))
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption2.weight(.bold))
            .tracking(1.1)
            .foregroundStyle(muted)
    }

    private func stepperRow(
        _ title: String, value: Binding<Int>,
        range: ClosedRange<Int>, suffix: String = "", step: Int = 1
    ) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.medium))
            Spacer()
            Text("\(value.wrappedValue)\(suffix)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(muted)
            Stepper("", value: value, in: range, step: step)
                .labelsHidden()
                .tint(accent)
        }
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}
