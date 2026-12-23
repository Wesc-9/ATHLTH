import SwiftUI

/// Shared first step for personal planning. The recovery entry opens the
/// same recovery/rest-day planner used by the Library and Plan Studio.
struct WorkoutPlanningSourceCard: View {
    let context: String
    let onCreateNew: () -> Void
    let onUsePlanned: () -> Void
    let onResumeDraft: (() -> Void)?
    let onRecoveryRest: (() -> Void)?
    let onRestDay: (() -> Void)?
    let embedded: Bool
    let restDayEnabled: Bool

    init(
        context: String,
        onCreateNew: @escaping () -> Void,
        onUsePlanned: @escaping () -> Void,
        onResumeDraft: (() -> Void)? = nil,
        onRecoveryRest: (() -> Void)? = nil,
        onRestDay: (() -> Void)? = nil,
        embedded: Bool = false,
        restDayEnabled: Bool = true
    ) {
        self.context = context
        self.onCreateNew = onCreateNew
        self.onUsePlanned = onUsePlanned
        self.onResumeDraft = onResumeDraft
        self.onRecoveryRest = onRecoveryRest
        self.onRestDay = onRestDay
        self.embedded = embedded
        self.restDayEnabled = restDayEnabled
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            VStack(alignment: .leading, spacing: 8) {
                if !embedded {
                    Text("ATHLTH · PLAN")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(2.2)
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                }

                Text(ATHLTHLocalization.choose(
                    english: "How do you want to start?",
                    norwegian: "Hvordan vil du starte?"
                ))
                .font(.system(size: embedded ? 21 : 25, weight: .bold, design: .rounded))
                .foregroundStyle(ATHLTHTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)

                if !context.isEmpty {
                    Text(context)
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.bottom, 1)

            if let onResumeDraft {
                Button(action: onResumeDraft) {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.counterclockwise.circle.fill")
                            .font(.title3)
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ATHLTHLocalization.choose(
                                english: "Continue saved draft",
                                norwegian: "Fortsett lagret utkast"
                            ))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            Text(ATHLTHLocalization.choose(
                                english: "Pick up where you left off.",
                                norwegian: "Fortsett der du avsluttet sist."
                            ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(ATHLTHTheme.surfaceStone.opacity(0.7),
                                in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
            }

            HStack(alignment: .top, spacing: 12) {
                sourceTile(
                    title: ATHLTHLocalization.choose(
                        english: "Start from scratch",
                        norwegian: "Fra bunnen av"
                    ),
                    subtitle: ATHLTHLocalization.choose(
                        english: "Build a new workout with all the planning options.",
                        norwegian: "Bygg en ny økt med alle planleggingsvalgene."
                    ),
                    icon: "plus.circle.fill",
                    imageName: "GoalRunning",
                    tint: ATHLTHTheme.vitality,
                    action: onCreateNew
                )
                .accessibilityIdentifier("athlth-plan-source-scratch")

                sourceTile(
                    title: ATHLTHLocalization.choose(
                        english: "Choose workout",
                        norwegian: "Velg treningsøkt"
                    ),
                    subtitle: ATHLTHLocalization.choose(
                        english: "Choose and adapt a workout from the library.",
                        norwegian: "Velg og tilpass en økt fra biblioteket."
                    ),
                    icon: "calendar",
                    imageName: "GoalStrength",
                    tint: ATHLTHTheme.accentDeep,
                    action: onUsePlanned
                )
                .accessibilityIdentifier("athlth-plan-source-library")
            }

            if let onRecoveryRest {
                ATHLTHRecoveryRestEntryCard(action: onRecoveryRest)
                    .accessibilityIdentifier("athlth-plan-source-recovery")
            }
            if let onRestDay {
                ATHLTHCompactPlanActionCard(
                    title: ATHLTHLocalization.choose(
                        english: "Rest day", norwegian: "Hviledag"
                    ),
                    subtitle: ATHLTHLocalization.choose(
                        english: "Mark the selected date as a training-free day.",
                        norwegian: "Marker valgt dato som treningsfri i kalenderen."
                    ),
                    symbol: "moon.stars.fill",
                    action: onRestDay
                )
                .disabled(!restDayEnabled)
                .opacity(restDayEnabled ? 1 : 0.55)
                .accessibilityIdentifier(embedded ? "athlth-ipad-add-rest-day" : "athlth-plan-source-rest-day")
                .accessibilityHint(restDayEnabled ? "" : ATHLTHLocalization.choose(
                    english: "Remove existing workouts before marking a rest day.",
                    norwegian: "Fjern eksisterende økter før du markerer hviledag."
                ))
            }

            if !embedded {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "lightbulb")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .frame(width: 21)

                Text(ATHLTHLocalization.choose(
                    english: "Tip: You can change the type, time, exercises and other details in the next step.",
                    norwegian: "Tips: Du kan endre type, tid, øvelser og andre detaljer i neste steg."
                ))
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ATHLTHTheme.surfaceStone.opacity(0.7),
                in: RoundedRectangle(cornerRadius: 18)
            )
            }
        }
        .padding(.horizontal, 2)
    }

    /// Full-bleed portrait photo cards matching the selected start design.
    /// The bright upper gradient keeps titles legible over any goal artwork,
    /// while the lower image stays visible all the way to the rounded edges.
    private func sourceTile(
        title: String,
        subtitle: String,
        icon: String,
        imageName: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            GeometryReader { geometry in
                ZStack(alignment: .topLeading) {
                    Image(imageName)
                        .resizable()
                        .scaledToFill()
                        .frame(
                            width: geometry.size.width,
                            height: geometry.size.height
                        )
                        .clipped()

                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.94), location: 0),
                            .init(color: Color.white.opacity(0.91), location: 0.25),
                            .init(color: Color.white.opacity(0.78), location: 0.44),
                            .init(color: Color.white.opacity(0.26), location: 0.66),
                            .init(color: Color.clear, location: 0.84)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )

                    LinearGradient(
                        colors: [
                            tint.opacity(0.07),
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )

                    VStack(alignment: .leading, spacing: 0) {
                        Image(systemName: icon)
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .frame(width: 43, height: 43)
                            .background(Color.white.opacity(0.94), in: Circle())

                        Text(title)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                            .multilineTextAlignment(.leading)
                            .padding(.top, 17)

                        Text(subtitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(ATHLTHTheme.primaryText.opacity(0.78))
                            .lineLimit(4)
                            .minimumScaleFactor(0.86)
                            .multilineTextAlignment(.leading)
                            .padding(.top, 6)

                        Spacer(minLength: 12)

                        Image(systemName: "arrow.right")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .frame(width: 43, height: 43)
                            .background(
                                Color.white.opacity(0.97),
                                in: Circle()
                            )
                            .overlay {
                                Circle()
                                    .stroke(Color.white.opacity(0.8), lineWidth: 1)
                            }
                    }
                    .padding(15)
                    .frame(
                        width: geometry.size.width,
                        height: geometry.size.height,
                        alignment: .topLeading
                    )
                }
                .frame(
                    width: geometry.size.width,
                    height: geometry.size.height
                )
                .clipShape(
                    RoundedRectangle(cornerRadius: 23, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 23, style: .continuous)
                        .stroke(Color.white.opacity(0.75), lineWidth: 1)
                }
            }
            .frame(height: embedded ? 260 : 315)
            .contentShape(
                RoundedRectangle(cornerRadius: 23, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). \(subtitle)")
        .frame(maxWidth: .infinity)
    }
}


/// One reusable compact card on the extra-workout start, Library and Plan Studio.
struct ATHLTHRecoveryRestEntryCard: View {
    let action: () -> Void

    var body: some View {
        ATHLTHCompactPlanActionCard(
            title: ATHLTHLocalization.choose(
                english: "Recovery & wellbeing",
                norwegian: "Restitusjon og velvære"
            ),
            subtitle: ATHLTHLocalization.choose(
                english: "Breathing, stretching and active recovery.",
                norwegian: "Pust, tøying og aktiv restitusjon."
            ),
            symbol: "leaf.fill",
            action: action
        )
    }
}

/// Matching compact choices for rest and recovery use one surface, icon
/// treatment, text hierarchy and tap target on iPhone and iPad.
private struct ATHLTHCompactPlanActionCard: View {
    let title: String
    let subtitle: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .frame(width: 48, height: 48)
                    .background(
                        ATHLTHPlanDesign.selectedSurface,
                        in: RoundedRectangle(cornerRadius: 15, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
            .background(
                Color.white.opacity(0.92),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(ATHLTHTheme.border.opacity(0.65), lineWidth: 0.8)
            }
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). \(subtitle)")
    }
}

/// Shared planner for an easy recovery session or a genuine rest day.
/// Works without Apple Watch and does not create a completed workout.
struct ATHLTHRecoveryRestPlanningSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session: AppSessionStore

    enum Mode: String, CaseIterable, Identifiable {
        case zen, stretching, mobility, recovery, massage, combined, rest
        var id: String { rawValue }
        var title: String {
            switch self {
            case .zen: return ATHLTHLocalization.choose(
                english: "Breathing & relaxation", norwegian: "Pust og avspenning")
            case .stretching: return ATHLTHLocalization.choose(
                english: "Stretching", norwegian: "Utstrekking")
            case .recovery: return ATHLTHLocalization.choose(
                english: "Active recovery", norwegian: "Aktiv restitusjon")
            case .mobility: return ATHLTHLocalization.choose(english: "Mobility", norwegian: "Mobilitet")
            case .massage: return ATHLTHLocalization.choose(english: "Massage & foam rolling", norwegian: "Massasje og foam rolling")
            case .combined: return ATHLTHLocalization.choose(english: "Combined recovery", norwegian: "Kombinert restitusjon")
            case .rest: return ATHLTHLocalization.choose(
                english: "Rest day", norwegian: "Hviledag")
            }
        }
        var explanation: String {
            switch self {
            case .zen: return ATHLTHLocalization.choose(
                english: "Gentle breathing with a guided timer.",
                norwegian: "Pusteøvelser med forklaring og nedtelling.")
            case .stretching: return ATHLTHLocalization.choose(
                english: "Gentle stretches with guidance and a timer.",
                norwegian: "Tøyeøvelser med forklaring og nedtelling.")
            case .recovery: return ATHLTHLocalization.choose(
                english: "Light movement, mobility or recovery without a hard training target.",
                norwegian: "Rolig bevegelse, mobilitet eller restitusjon uten harde treningsmål.")
            case .mobility: return ATHLTHLocalization.choose(english: "Gentle dynamic movement for joints.", norwegian: "Rolige dynamiske bevegelser for ledd.")
            case .massage: return ATHLTHLocalization.choose(english: "Light self-massage, with or without equipment.", norwegian: "Lett egenmassasje med eller uten utstyr.")
            case .combined: return ATHLTHLocalization.choose(english: "Combine activities in one workout.", norwegian: "Kombiner flere former i samme økt.")
            case .rest: return ATHLTHLocalization.choose(
                english: "A planned day off. No workout, watch, training load or completion required.",
                norwegian: "En planlagt treningsfri dag. Ingen økt, klokke, belastning eller fullføring kreves.")
            }
        }
        var symbol: String {
            switch self {
            case .zen: return "wind"
            case .stretching: return "figure.flexibility"
            case .recovery: return "leaf.fill"
            case .mobility: return "figure.cooldown"
            case .massage: return "hand.raised"
            case .combined: return "square.stack"
            case .rest: return "moon.stars.fill"
            }
        }
    }

    private struct PlanDay: Identifiable {
        let planID: UUID
        let dayID: UUID
        let title: String
        let date: Date?
        let hasWorkouts: Bool
        var id: UUID { dayID }
    }

    private let fixedPlanID: UUID?
    private let allowPlanSelection: Bool
    private let includesRestDay: Bool
    private let fixedDayID: UUID?
    private let onSaved: (() -> Void)?
    private let onSaveWorkout: ((PlannedSession) -> Bool)?
    private let lockedDate: Date?
    @State private var selectedPlanID: UUID?
    @State private var selectedDayID: UUID?
    @State private var date: Date
    @State private var mode: Mode = .recovery
    @State private var selectedGuideID = "calm-46"
    @State private var durationMinutes = 20
    @State private var recipeSteps: [ATHLTHRecoveryRecipeStep] = []
    @State private var recipeTitle: String?
    @State private var measuredRecoveryWalk = false
    @State private var recoveryWalkZone = 0
    @State private var showingGuideLibrary = false
    @State private var showingRecoveryCoach = false
    @State private var pendingMode: Mode?
    @State private var confirmingModeChange = false
    @State private var notes = ""
    @State private var errorMessage: String?
    @State private var hasRestoredCheckpoint = false
    @State private var recoveryCheckpointFinalized = false

    private struct RecoveryCheckpoint: Codable {
        let mode: String
        let date: Date
        let guideID: String
        let durationMinutes: Int
        let notes: String
        let savedAt: Date
        var steps: [ATHLTHRecoveryRecipeStep]? = nil
        var title: String? = nil
        var measuredWalk: Bool? = nil
        var walkZone: Int? = nil
    }

    private var checkpointsStandaloneHome: Bool {
        onSaveWorkout == nil && !allowPlanSelection && fixedPlanID == nil && fixedDayID == nil
    }

    private var recoveryCheckpointKey: String {
        "athlth.home.recoveryDraft.v1.\(session.profile.userID.uuidString)"
    }

    private func restoreRecoveryCheckpoint() {
        guard !hasRestoredCheckpoint else { return }
        hasRestoredCheckpoint = true
        guard checkpointsStandaloneHome,
              ATHLTHStandaloneWorkoutDraftStore.navigationStage(
                  for: session.profile.userID
              ) == .recoveryRestPlanner,
              let data = UserDefaults.standard.data(forKey: recoveryCheckpointKey),
              let record = try? JSONDecoder().decode(
                  RecoveryCheckpoint.self, from: data
              ),
              record.savedAt <= Date().addingTimeInterval(300),
              Date().timeIntervalSince(record.savedAt) < 14 * 86_400,
              let savedMode = Mode(rawValue: record.mode)
        else { return }
        mode = savedMode
        date = record.date
        selectedGuideID = record.guideID
        durationMinutes = min(max(record.durationMinutes, 5), 180)
        notes = record.notes
        recipeSteps = record.steps ?? []
        recipeTitle = record.title
        measuredRecoveryWalk = record.measuredWalk ?? false
        recoveryWalkZone = min(2, max(0, record.walkZone ?? 0))
    }

    private func persistRecoveryCheckpoint() {
        guard checkpointsStandaloneHome, hasRestoredCheckpoint,
              !recoveryCheckpointFinalized else { return }
        let record = RecoveryCheckpoint(
            mode: mode.rawValue,
            date: date,
            guideID: selectedGuideID,
            durationMinutes: durationMinutes,
            notes: notes,
            savedAt: Date(), steps: recipeSteps, title: recipeTitle,
            measuredWalk: measuredRecoveryWalk, walkZone: recoveryWalkZone
        )
        if let data = try? JSONEncoder().encode(record) {
            UserDefaults.standard.set(data, forKey: recoveryCheckpointKey)
        }
    }

    private func clearRecoveryCheckpoint() {
        recoveryCheckpointFinalized = true
        guard checkpointsStandaloneHome else { return }
        UserDefaults.standard.removeObject(forKey: recoveryCheckpointKey)
    }

    init(
        date: Date = Date(),
        planID: UUID? = nil,
        dayID: UUID? = nil,
        allowPlanSelection: Bool = true,
        includesRestDay: Bool = true,
        initialMode: Mode = .recovery,
        initialRecipe: ATHLTHRecoveryRecipe? = nil,
        lockedDate: Date? = nil,
        onSaveWorkout: ((PlannedSession) -> Bool)? = nil,
        onSaved: (() -> Void)? = nil
    ) {
        fixedPlanID = planID
        self.allowPlanSelection = allowPlanSelection
        self.includesRestDay = includesRestDay
        _mode = State(initialValue: initialRecipe == nil ? initialMode : .combined)
        _recipeSteps = State(initialValue: initialRecipe?.steps ?? [])
        _recipeTitle = State(initialValue: initialRecipe?.title)
        fixedDayID = dayID
        self.onSaved = onSaved
        self.onSaveWorkout = onSaveWorkout
        self.lockedDate = lockedDate
        _selectedPlanID = State(initialValue: planID)
        _selectedDayID = State(initialValue: dayID)
        _date = State(initialValue: date)
    }

    private var selectedPlan: TrainingPlan? {
        guard let selectedPlanID else { return nil }
        return session.trainingPlan(withID: selectedPlanID)
    }

    private var availableDays: [PlanDay] {
        guard let plan = selectedPlan else { return [] }
        let calendar = Calendar.current
        return plan.weeks.enumerated().flatMap { weekIndex, week in
            week.days.sorted(by: { $0.dayIndex < $1.dayIndex }).map { day in
                let dayDate = plan.startDate.flatMap {
                    calendar.date(
                        byAdding: .day,
                        value: weekIndex * 7 + day.dayIndex - 1,
                        to: calendar.startOfDay(for: $0)
                    )
                }
                let label = ATHLTHLocalization.format(
                    english: "Week %d · Day %d",
                    norwegian: "Uke %d · Dag %d",
                    weekIndex + 1, day.dayIndex
                )
                return PlanDay(
                    planID: plan.id,
                    dayID: day.id,
                    title: dayDate.map {
                        label + " · " + $0.formatted(date: .abbreviated, time: .omitted)
                    } ?? label,
                    date: dayDate,
                    hasWorkouts: day.sessions.contains { !$0.isExplicitRestDay }
                )
            }
        }
    }

    private var selectedDay: PlanDay? {
        availableDays.first { $0.dayID == selectedDayID }
    }

    private var guides: [ATHLTHWellnessGuide] {
        let category: ATHLTHWellnessGuide.Category?
        switch mode {
        case .zen: category = .zen
        case .stretching: category = .stretching
        case .mobility: category = .mobility
        case .recovery: category = .active
        case .massage: category = .massage
        case .combined, .rest: category = nil
        }
        return ATHLTHWellnessGuide.all.filter { category == nil || $0.category == category }
    }

    private var totalSeconds: Int { recipeSteps.reduce(0) { $0 + $1.seconds } }

    private var canMeasureRecoveryWalk: Bool {
        mode == .recovery && recipeSteps.count == 1 && recipeSteps.first?.guideID == "easy-walk"
    }

    private func selectMode(_ choice: Mode) {
        guard choice != mode else { return }
        if choice == .rest || choice == .combined {
            mode = choice
            recipeTitle = nil
            errorMessage = nil
            return
        }
        if !recipeSteps.isEmpty {
            pendingMode = choice
            confirmingModeChange = true
            return
        }
        applyMode(choice)
    }

    private func applyMode(_ choice: Mode) {
        mode = choice
        recipeTitle = nil
        errorMessage = nil
        recipeSteps = []
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var canSchedule: Bool {
        if allowPlanSelection && selectedPlanID != nil && selectedDay == nil { return false }
        if mode == .rest { return selectedDay?.hasWorkouts != true }
        return !recipeSteps.isEmpty && recipeSteps.allSatisfy { $0.guide != nil && $0.seconds > 0 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if mode != .rest { contentCard }
                    scheduleCard
                    sectionHeader(tr("Recovery type", "Restitusjonsform"),
                                  subtitle: tr("Choose how you want to recover.", "Velg hvordan du vil hente deg inn."))
                    VStack(spacing: 8) {
                        ForEach(Mode.allCases.filter { includesRestDay || $0 != .rest }) { choice in
                            modeRow(choice)
                        }
                    }
                    notesCard
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    Label(
                        mode == .rest
                            ? tr("A rest day is saved in your calendar without a workout.", "Hviledagen legges i kalenderen uten en treningsøkt.")
                            : tr("Your workout is saved in the calendar. Start it from the scheduled workout when you're ready.", "Økten legges i kalenderen. Start den fra den planlagte økten når du er klar."),
                        systemImage: mode == .rest ? "moon.stars" : "calendar.badge.checkmark"
                    )
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                }
                .padding(18)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("Recovery & wellbeing", "Restitusjon og velvære"))
            .navigationBarTitleDisplayMode(.inline)
            .tint(ATHLTHPlanDesign.accentInk)
            .onAppear { restoreRecoveryCheckpoint() }
            .onChange(of: mode) { _, _ in
                if !canMeasureRecoveryWalk { measuredRecoveryWalk = false }
                persistRecoveryCheckpoint()
            }
            .onChange(of: recipeSteps) { _, _ in
                if !canMeasureRecoveryWalk { measuredRecoveryWalk = false }
                persistRecoveryCheckpoint()
            }
            .onChange(of: measuredRecoveryWalk) { _, _ in persistRecoveryCheckpoint() }
            .onChange(of: recoveryWalkZone) { _, _ in persistRecoveryCheckpoint() }
            .onChange(of: recipeTitle) { _, _ in persistRecoveryCheckpoint() }
            .confirmationDialog(tr("Change recovery type?", "Bytte restitusjonsform?"),
                                isPresented: $confirmingModeChange, titleVisibility: .visible) {
                Button(tr("Keep exercises and combine", "Behold øvelsene og kombiner")) {
                    mode = .combined
                    pendingMode = nil
                }
                Button(tr("Replace workout content", "Bytt ut øktinnhold"), role: .destructive) {
                    if let pendingMode { applyMode(pendingMode) }
                    pendingMode = nil
                }
                Button(tr("Cancel", "Avbryt"), role: .cancel) { pendingMode = nil }
            }
            .sheet(isPresented: $showingRecoveryCoach) {
                ATHLTHRecoveryCoachComposer(
                    modeTitle: mode.title, guides: guides, replacing: !recipeSteps.isEmpty
                ) { steps in
                    recipeTitle = tr("Coach suggestion", "Coach-forslag")
                    recipeSteps = steps
                    errorMessage = nil
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingGuideLibrary) {
                NavigationStack {
                    ATHLTHRecoveryWellnessLibraryView(
                        onAdd: { guide in
                            recipeSteps.append(ATHLTHRecoveryRecipeStep(guideID: guide.id, seconds: guide.seconds))
                        },
                        onClose: { showingGuideLibrary = false },
                        planningOnly: true,
                        allowedGuideIDs: Set(guides.map(\.id))
                    )
                }
            }
            .onChange(of: selectedGuideID) { _, _ in persistRecoveryCheckpoint() }
            .onChange(of: durationMinutes) { _, _ in persistRecoveryCheckpoint() }
            .onChange(of: date) { _, _ in persistRecoveryCheckpoint() }
            .onChange(of: notes) { _, _ in persistRecoveryCheckpoint() }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { persistRecoveryCheckpoint() }
            }
            .onDisappear { persistRecoveryCheckpoint() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Cancel", norwegian: "Avbryt"
                    )) {
                        clearRecoveryCheckpoint()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Schedule", norwegian: "Planlegg"
                    )) { save() }
                    .fontWeight(.semibold)
                    .disabled(!canSchedule)
                }
            }
        }
    }


    private func sectionHeader(_ title: String, subtitle: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(.title3, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var scheduleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if allowPlanSelection && fixedPlanID == nil {
                Picker(
                    ATHLTHLocalization.choose(
                        english: "Add to", norwegian: "Legg til i"
                    ),
                    selection: $selectedPlanID
                ) {
                    Text(ATHLTHLocalization.choose(
                        english: "Extra calendar entry",
                        norwegian: "Ekstra i kalenderen"
                    ))
                    .tag(nil as UUID?)

                    ForEach(session.trainingPlans) { plan in
                        Text(plan.title).tag(plan.id as UUID?)
                    }
                }
                .onChange(of: selectedPlanID) { _, _ in
                    selectedDayID = nil
                    errorMessage = nil
                }
            }

            if allowPlanSelection && selectedPlanID != nil {
                if fixedDayID == nil {
                    Picker(
                        ATHLTHLocalization.choose(
                            english: "Choose plan day",
                            norwegian: "Velg dag i treningsplanen"
                        ),
                        selection: $selectedDayID
                    ) {
                        Text(ATHLTHLocalization.choose(
                            english: "Select day", norwegian: "Velg dag"
                        ))
                        .tag(nil as UUID?)
                        ForEach(availableDays) { day in
                            Text(day.title).tag(day.dayID as UUID?)
                        }
                    }
                } else if let selectedDay {
                    Label(selectedDay.title, systemImage: "calendar")
                        .font(.subheadline)
                }

                if mode != .rest && selectedDay != nil {
                    DatePicker(
                        ATHLTHLocalization.choose(
                            english: "Time", norwegian: "Tidspunkt"
                        ),
                        selection: $date,
                        displayedComponents: .hourAndMinute
                    )
                }

                if mode == .rest && selectedDay?.hasWorkouts == true {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "This day already has training. Remove those sessions before marking the day as rest.",
                            norwegian: "Dagen har allerede trening. Fjern øktene før du markerer den som hviledag."
                        ),
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                }
            } else if let lockedDate {
                Label(lockedDate.formatted(.dateTime.weekday(.wide).day().month(.wide)), systemImage: "calendar")
                    .font(.subheadline.weight(.medium))
                if mode != .rest {
                    DatePicker(tr("Time", "Tidspunkt"), selection: $date, displayedComponents: .hourAndMinute)
                }
            } else {
                DatePicker(
                    ATHLTHLocalization.choose(
                        english: "Date", norwegian: "Dato"
                    ),
                    selection: $date,
                    in: Calendar.current.startOfDay(for: Date())...,
                    displayedComponents: mode == .rest
                        ? [.date] : [.date, .hourAndMinute]
                )
            }


        }
        .padding(16)
        .foregroundStyle(ATHLTHPlanDesign.ink)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8) }
    }

    private func modeRow(_ choice: Mode) -> some View {
        let selected = mode == choice
        return Button {
            selectMode(choice)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: choice.symbol)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 44, height: 44)
                    .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text(choice.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(choice.explanation)
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.secondaryInk)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? ATHLTHPlanDesign.selectedSurface : ATHLTHPlanDesign.surface,
                        in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(
                selected ? ATHLTHPlanDesign.accentInk : ATHLTHPlanDesign.outline,
                lineWidth: selected ? 1.3 : 0.8) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("athlth-recovery-mode-" + choice.rawValue)
    }

    private var contentCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionHeader(tr("Workout content", "Øktinnhold"),
                              subtitle: "\(recipeSteps.count) " + tr("steps", "deløkter") + " · " + durationLabel(totalSeconds))
                Menu {
                    ForEach(ATHLTHRecoveryRecipe.all) { recipe in
                        Button(recipe.title + " · \(recipe.minutes) min") {
                            mode = .combined
                            recipeTitle = recipe.title
                            recipeSteps = recipe.steps
                        }
                    }
                } label: {
                    Label(tr("Templates", "Ferdige økter"), systemImage: "rectangle.stack")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
            }
            if recipeSteps.isEmpty {
                Text(tr("No exercises selected", "Ingen øvelser lagt til"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            if let recipeTitle {
                Text(recipeTitle).font(.headline).foregroundStyle(ATHLTHPlanDesign.ink)
            }
            ForEach(recipeSteps) { step in
                if let guide = step.guide {
                    HStack(alignment: .center, spacing: 9) {
                        Image(systemName: guide.icon)
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .frame(width: 35, height: 35)
                            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 11))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(guide.title).font(.subheadline.weight(.semibold))
                            Text(durationLabel(step.seconds)).font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        Spacer(minLength: 3)
                        Menu {
                            Button(tr("Shorter", "Kortere"), systemImage: "minus") { adjust(step.id, by: -15) }
                            Button(tr("Longer", "Lengre"), systemImage: "plus") { adjust(step.id, by: 15) }
                            ForEach([30, 60, 120, 180, 300, 600, 900, 1200, 1800], id: \.self) { seconds in
                                Button(durationLabel(seconds)) { setDuration(step.id, seconds: seconds) }
                            }
                            Divider()
                            Button(tr("Move up", "Flytt opp"), systemImage: "arrow.up") { move(step.id, by: -1) }
                            Button(tr("Move down", "Flytt ned"), systemImage: "arrow.down") { move(step.id, by: 1) }
                            Button(tr("Duplicate", "Dupliser"), systemImage: "plus.square.on.square") {
                                recipeSteps.append(ATHLTHRecoveryRecipeStep(guideID: step.guideID, seconds: step.seconds))
                            }
                            Button(tr("Remove", "Fjern"), systemImage: "trash", role: .destructive) {
                                recipeSteps.removeAll { $0.id == step.id }
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.headline)
                                .frame(width: 44, height: 44)
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        }
                        .accessibilityLabel(tr("Edit exercise", "Rediger øvelse") + ": " + guide.title)
                    }
                    .padding(9)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .background(ATHLTHPlanDesign.selectedSurface.opacity(0.65), in: RoundedRectangle(cornerRadius: 14))
                }
            }
            Button {
                showingGuideLibrary = true
            } label: {
                Label(tr("Add exercise", "Legg til øvelse"), systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            Button {
                showingRecoveryCoach = true
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .frame(width: 33, height: 33)
                        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("ATHLTH Coach", "ATHLTH Coach"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(tr("Create a gentle recovery session", "Lag en tilpasset restitusjonsøkt"))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                }
                .padding(9)
                .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-recovery-coach")
            if canMeasureRecoveryWalk {
                Divider()
                Toggle(isOn: $measuredRecoveryWalk) {
                    Label(tr("Record outdoor walk", "Registrer gåtur utendørs"), systemImage: "location")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                }
                .tint(ATHLTHPlanDesign.accentInk)
                if measuredRecoveryWalk {
                    Picker(tr("Target heart rate zone", "Ønsket pulssone"), selection: $recoveryWalkZone) {
                        Text(tr("No target", "Uten mål")).tag(0)
                        Text(tr("Zone 1", "Sone 1")).tag(1)
                        Text(tr("Zone 2", "Sone 2")).tag(2)
                    }
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(tr("Uses the normal walking recorder on iPhone or Apple Watch, including distance and available heart-rate measurements. Keep the pace comfortable.",
                            "Bruker vanlig gåøkt på iPhone eller Apple Watch, med distanse og tilgjengelige pulsmålinger. Hold tempoet behagelig."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            Text(tr("Choose comfortable movements. Stop if you experience pain or dizziness.",
                    "Velg behagelige bevegelser. Stopp ved smerte eller svimmelhet."))
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8) }
    }

    private func durationLabel(_ seconds: Int) -> String {
        let minutes = seconds / 60, remainder = seconds % 60
        return remainder == 0 ? "\(minutes) min" : ATHLTHLocalization.choose(english: "\(minutes) min \(remainder) sec", norwegian: "\(minutes) min \(remainder) sek")
    }

    private func setDuration(_ id: UUID, seconds: Int) {
        guard let index = recipeSteps.firstIndex(where: { $0.id == id }) else { return }
        recipeSteps[index].seconds = max(15, min(10_800, seconds))
    }

    private func adjust(_ id: UUID, by delta: Int) {
        guard let step = recipeSteps.first(where: { $0.id == id }) else { return }
        setDuration(id, seconds: step.seconds + delta)
    }

    private func move(_ id: UUID, by delta: Int) {
        guard let index = recipeSteps.firstIndex(where: { $0.id == id }),
              recipeSteps.indices.contains(index + delta) else { return }
        recipeSteps.swapAt(index, index + delta)
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(tr("Notes", "Notater"))
            TextField(tr("Optional notes", "Legg til notater (valgfritt)"), text: $notes, axis: .vertical)
                .font(.subheadline)
                .lineLimit(2...4)
                .foregroundStyle(ATHLTHPlanDesign.ink)
        }
        .padding(16)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8) }
    }

    private func save() {
        let destinationDay = allowPlanSelection ? selectedDay : nil
        if allowPlanSelection && selectedPlanID != nil && destinationDay == nil {
            errorMessage = ATHLTHLocalization.choose(
                english: "Select a day in the training plan.",
                norwegian: "Velg en dag i treningsplanen."
            )
            return
        }
        guard mode != .rest || destinationDay?.hasWorkouts != true else {
            errorMessage = ATHLTHLocalization.choose(
                english: "Remove the existing workouts first.",
                norwegian: "Fjern de eksisterende øktene først."
            )
            return
        }
        if let destinationDay, let plan = selectedPlan {
            let existing = plan.weeks.flatMap(\.days)
                .first(where: { $0.id == destinationDay.dayID })?.sessions ?? []
            guard !existing.contains(where: { $0.isExplicitRestDay }) else {
                errorMessage = ATHLTHLocalization.choose(
                    english: "This day is already marked as rest. Remove it before adding another entry.",
                    norwegian: "Denne dagen er allerede hviledag. Fjern markeringen før du legger til noe nytt."
                )
                return
            }
        }

        let isRest = mode == .rest
        guard isRest || canSchedule else {
            errorMessage = ATHLTHLocalization.choose(
                english: "Choose an exercise first.", norwegian: "Velg en øvelse først."
            )
            return
        }
        let sessionDate = lockedDate ?? destinationDay?.date ?? date
        let calendar = Calendar.current
        let plannedStart: Date
        if isRest {
            plannedStart = calendar.startOfDay(for: sessionDate)
        } else if let planDate = lockedDate ?? destinationDay?.date {
            let components = calendar.dateComponents([.hour, .minute], from: date)
            plannedStart = calendar.date(
                bySettingHour: components.hour ?? 18,
                minute: components.minute ?? 0,
                second: 0,
                of: planDate
            ) ?? planDate
        } else {
            plannedStart = date
        }
        let planned = (canMeasureRecoveryWalk && measuredRecoveryWalk
            ? ATHLTHRecoveryPlannedWorkoutFactory.measuredWalk(
                steps: recipeSteps, date: plannedStart, zone: recoveryWalkZone, notes: notes
            ) : nil) ?? ATHLTHRecoveryPlannedWorkoutFactory.make(
                mode: mode, steps: recipeSteps, date: plannedStart,
                title: recipeTitle, notes: notes
            )

        if let onSaveWorkout {
            guard onSaveWorkout(planned) else {
                errorMessage = tr("The workout could not be saved on this date. Check the day and try again.",
                                  "Økten kunne ikke lagres på denne datoen. Kontroller dagen og prøv igjen.")
                return
            }
        } else if allowPlanSelection, let selectedPlanID, let destinationDay {
            session.addSession(planned, toDay: destinationDay.dayID, inPlan: selectedPlanID)
        } else {
            session.addStandalonePlannedSession(planned)
        }
        clearRecoveryCheckpoint()
        onSaved?()
        dismiss()
    }
}


/// The planner and calendar use an ordinary persisted PlannedSession with
/// executable wellness blocks. Rest days intentionally contain no blocks.
enum ATHLTHRecoveryPlannedWorkoutFactory {
    /// A measured recovery walk uses the real walking recorder.
    /// Mixed recipes remain in their full guided player.
    static func measuredWalk(
        steps: [ATHLTHRecoveryRecipeStep], date: Date, zone: Int, notes: String
    ) -> PlannedSession? {
        guard steps.count == 1, let step = steps.first, step.guideID == "easy-walk",
              let guide = step.guide, (15...10_800).contains(step.seconds),
              (0...2).contains(zone) else { return nil }
        var block = WorkoutTemplateBlock(
            sequence: 1, kind: .run, title: guide.title,
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: Double(step.seconds), targetWeightKilograms: nil,
            loadNote: nil, notes: guide.instructions, phase: .main
        )
        block.cardioActivity = .walking
        block.isIndoor = false
        block.manuallyAdvance = false
        block.targetHeartRateZone = zone == 0 ? nil : zone
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        var workout = PlannedSession(
            id: UUID(),
            title: ATHLTHLocalization.choose(english: "Active recovery – walking", norwegian: "Aktiv restitusjon – gåing"),
            kind: .walking, scheduledStart: date,
            durationMinutes: Int(ceil(Double(step.seconds) / 60)),
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: trimmed.isEmpty ? nil : trimmed,
            workoutCategory: "walking"
        )
        workout.workoutBlocks = [block]
        return workout
    }

    static func make(
        mode: ATHLTHRecoveryRestPlanningSheet.Mode,
        steps: [ATHLTHRecoveryRecipeStep], date: Date, title: String?, notes: String
    ) -> PlannedSession {
        if mode == .rest { return make(mode: mode, guide: nil, date: date, durationMinutes: 0, notes: notes) }
        let blocks = steps.enumerated().compactMap { $0.element.block(sequence: $0.offset + 1) }
        let seconds = blocks.compactMap(\.durationSeconds).reduce(0, +)
        let cleanNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let mobilityOnly = !steps.isEmpty && steps.allSatisfy {
            $0.guide?.category == .stretching || $0.guide?.category == .mobility
        }
        var workout = PlannedSession(
            id: UUID(), title: title ?? (steps.count == 1 ? steps.first?.guide?.title : nil) ?? mode.title,
            kind: mobilityOnly ? .mobility : .recovery, scheduledStart: date,
            durationMinutes: Int(ceil(seconds / 60)),
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: cleanNotes.isEmpty ? nil : cleanNotes,
            workoutCategory: "recovery"
        )
        workout.workoutBlocks = blocks
        return workout
    }

    static func make(
        mode: ATHLTHRecoveryRestPlanningSheet.Mode,
        guide: ATHLTHWellnessGuide?, date: Date, durationMinutes: Int, notes: String
    ) -> PlannedSession {
        let isRest = mode == .rest
        let guided = (mode == .zen || mode == .stretching) ? guide : nil
        let minutes = max(5, min(180, durationMinutes))
        let cleanNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        var planned = PlannedSession(
            id: UUID(), title: guided?.title ?? mode.title,
            kind: mode == .stretching ? .mobility : .recovery,
            scheduledStart: isRest ? Calendar.current.startOfDay(for: date) : date,
            durationMinutes: isRest ? nil : (guided.map { Int(ceil(Double($0.seconds) / 60)) } ?? minutes),
            targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: cleanNotes.isEmpty ? nil : cleanNotes,
            workoutCategory: isRest ? "rest_day" : (guided.map { "wellness." + $0.id } ?? "recovery")
        )
        if let guided {
            planned.workoutBlocks = [ATHLTHWellnessBlockFactory.block(for: guided, phase: .main)]
        } else if !isRest {
            var block = WorkoutTemplateBlock(
                sequence: 1, kind: .note, title: mode.title,
                exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                durationSeconds: Double(minutes * 60), targetWeightKilograms: nil,
                loadNote: nil, notes: ATHLTHLocalization.choose(
                    english: "Keep the movement light and comfortable.",
                    norwegian: "Hold bevegelsen rolig og behagelig."
                ), phase: .main
            )
            block.wellnessKind = .mobility
            planned.workoutBlocks = [block]
        }
        return planned
    }
}

/// Creates the exact same persisted rest-day model as the full recovery planner,
/// without opening a second sheet when the athlete has already picked a date.
enum ATHLTHRestDayQuickScheduling {
    static func session(for date: Date, calendar: Calendar = .current) -> PlannedSession {
        PlannedSession(
            id: UUID(),
            title: ATHLTHLocalization.choose(
                english: "Rest day", norwegian: "Hviledag"
            ),
            kind: .recovery,
            scheduledStart: calendar.startOfDay(for: date),
            durationMinutes: nil,
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil,
            exercises: [],
            notes: nil,
            workoutCategory: "rest_day"
        )
    }

    static func isAlreadyScheduled(
        on date: Date,
        among sessions: [PlannedSession],
        calendar: Calendar = .current
    ) -> Bool {
        sessions.contains { entry in
            guard entry.isExplicitRestDay, let start = entry.scheduledStart else {
                return false
            }
            return calendar.isDate(start, inSameDayAs: date)
        }
    }
}


/// Explicit, local-only generation. No health data or account identifier is
/// sent to the model. The athlete approves a validated list before editing.
private struct ATHLTHRecoveryCoachComposer: View {
    @Environment(\.dismiss) private var dismiss
    let modeTitle: String
    let guides: [ATHLTHWellnessGuide]
    let replacing: Bool
    let onApply: ([ATHLTHRecoveryRecipeStep]) -> Void

    @State private var minutes = 10
    @State private var focus = "all"
    @State private var request = ""
    @State private var hasEquipment = false
    @State private var preview: [ATHLTHRecoveryRecipeStep] = []
    @State private var usedAI = false
    @State private var generating = false
    @State private var generation: Task<Void, Never>?

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private var focusChoices: [(String, String)] {
        [("all", tr("General", "Generelt")), ("legs", tr("Legs", "Bein")),
         ("hips", tr("Hips & glutes", "Hofte og sete")), ("back", tr("Back", "Rygg")),
         ("upper", tr("Upper body", "Overkropp")), ("calm", tr("Calm", "Ro"))]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Label(modeTitle, systemImage: "sparkles")
                        .font(.headline)
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    VStack(alignment: .leading, spacing: 12) {
                        Picker(tr("Maximum duration", "Maks varighet"), selection: $minutes) {
                            ForEach([5, 10, 15, 20, 30], id: \.self) { Text("\($0) min").tag($0) }
                        }
                        Picker(tr("Focus", "Fokus"), selection: $focus) {
                            ForEach(focusChoices.indices, id: \.self) { index in
                                Text(focusChoices[index].1).tag(focusChoices[index].0)
                            }
                        }
                        if guides.contains(where: { ATHLTHRecoveryCoachSelection.requiresEquipment($0) }) {
                            Toggle(tr("Have roller or bike available", "Har foam roller eller sykkel"), isOn: $hasEquipment)
                        }
                        TextField(tr("Anything else? (optional)", "Noe spesielt? (valgfritt)"),
                                  text: $request, axis: .vertical)
                            .lineLimit(2...4)
                            .font(.subheadline)
                        Text(tr("Uses Apple AI on this device when available. No health data is sent. Suggestions use only existing recovery exercises.",
                                "Bruker Apple AI på enheten når tilgjengelig. Ingen helsedata sendes. Forslag bruker kun eksisterende restitusjonsøvelser."))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .disabled(generating)
                    .padding(14)
                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18))

                    Button { generate() } label: {
                        HStack {
                            if generating { ProgressView() } else { Image(systemName: "sparkles") }
                            Text(generating ? tr("Creating suggestion", "Lager forslag") :
                                    tr("Create suggestion", "Lag forslag"))
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .disabled(generating)
                    .accessibilityIdentifier("athlth-recovery-coach-generate")

                    if !preview.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(usedAI ? tr("Coach suggestion", "Coach-forslag") :
                                    tr("Local library suggestion", "Lokalt bibliotekforslag"))
                                .font(.headline)
                            Text(tr("Total", "Totalt") + " · " +
                                 String(format: "%.1f", Double(preview.reduce(0) { $0 + $1.seconds }) / 60) + " min")
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            if !usedAI {
                                Text(tr("Apple AI was unavailable or did not return a valid choice. This suggestion uses the selected focus and duration, not your free text.",
                                        "Apple AI var utilgjengelig eller ga ikke et gyldig valg. Forslaget bruker valgt fokus og varighet, ikke friteksten."))
                                    .font(.caption)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                            ForEach(preview) { step in
                                if let guide = step.guide {
                                    HStack {
                                        Label(guide.title, systemImage: guide.icon)
                                        Spacer()
                                        Text("\(step.seconds / 60):" + String(format: "%02d", step.seconds % 60))
                                            .monospacedDigit()
                                    }
                                    .font(.subheadline)
                                }
                            }
                            Text(tr("Keep movements comfortable. Rest instead if you feel unwell, and stop if you experience pain or dizziness.",
                                    "Hold bevegelsene behagelige. Hvil heller hvis du føler deg dårlig, og stopp ved smerte eller svimmelhet."))
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            Button {
                                onApply(preview)
                                dismiss()
                            } label: {
                                Text(replacing ? tr("Replace workout content", "Erstatt øktinnhold") :
                                        tr("Add to workout", "Legg til i økten"))
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 46)
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                    .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("athlth-recovery-coach-apply")
                        }
                        .padding(14)
                        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18))
                    }
                }
                .padding(18)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .tint(ATHLTHPlanDesign.accentInk)
            .navigationTitle("ATHLTH Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Cancel", "Avbryt")) { dismiss() }
                }
            }
            .onChange(of: minutes) { _, _ in preview = [] }
            .onChange(of: focus) { _, _ in preview = [] }
            .onChange(of: request) { _, _ in preview = [] }
            .onChange(of: hasEquipment) { _, _ in preview = [] }
            .onDisappear { generation?.cancel() }
        }
    }

    private func generate() {
        generation?.cancel()
        preview = []
        generating = true
        usedAI = false
        let candidates = ATHLTHRecoveryCoachSelection.candidates(
            guides: guides, focus: focus, hasEquipment: hasEquipment
        )
        let budget = minutes
        let context = "Gentle optional recovery, mode: \(modeTitle), focus: \(focus), maximum \(budget) minutes. Athlete request: " + String(request.prefix(400))
        generation = Task { @MainActor in
            let order = try? await ATHLTHIntelligenceEngine.localPlanningOrder(
                options: candidates.map { $0.title + " | " + $0.focusKey }, context: context
            )
            guard !Task.isCancelled else { return }
            let ranked = ATHLTHRecoveryCoachSelection.steps(candidates: candidates, order: order, minutes: budget)
            usedAI = order != nil
            preview = ranked
            generating = false
        }
    }
}
