import SwiftUI

/// The Plan tab is a workspace, not a second workout engine.
/// It operates directly on existing TrainingPlan / PlannedSession records.
struct ATHLTHTrainPlanPremiumView: View {
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.athlthStudioFullscreenEditing) private var studioFullscreenEditing
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var goalStore: GoalStore

    // Optional deep link from "I dag" or the rebuilt library.
    var highlightedPlanID: UUID? = nil
    // The owning Train tab supplies its existing iPhone/Watch launch flow.
    // Embedded plan previews without that owner remain read-only for launch.
    var onStartWorkout: ((UUID, PlannedSession) -> Void)? = nil
    @State private var focusedPlanID: UUID?
    @State private var showingPlanTools = false

    // Legacy rendering paths use the full workspace; no plan type switch.
    private let advanced = true
    @State private var selectedWeekIndex: Int?
    @State private var selectedDetailSection: PlanDetailSection = .structure
    @State private var showingEntirePlan = false
    @State private var showingWorkoutLibrary = false
    @State private var showingCopyDay = false
    @State private var copyingSourceDayID: UUID?
    @State private var copyingSourceWorkoutID: UUID?
    @State private var copyTargetWeekIndex = 0
    @State private var copyTargetDayIDs: Set<UUID> = []
    @State private var copyFeedback: String?
    private enum PlanDetailSection: String, CaseIterable, Identifiable {
        case structure, details, route, coach, history
        var id: Self { self }
        var title: String {
            switch self {
            case .structure: return ATHLTHLocalization.choose(english: "Structure", norwegian: "Øktstruktur")
            case .details: return ATHLTHLocalization.choose(english: "Details", norwegian: "Detaljer")
            case .route: return ATHLTHLocalization.choose(english: "Route", norwegian: "Rute")
            case .coach: return ATHLTHLocalization.choose(english: "Coach notes", norwegian: "Trenertips")
            case .history: return ATHLTHLocalization.choose(english: "History", norwegian: "Historikk")
            }
        }
    }
    @State private var showingCreation = false
    @State private var creationDraftID: UUID?
    @State private var creationResumesDraft = true
    @State private var unfinishedPlanDrafts: [ATHLTHPlanDraftRecord] = []
    @State private var activeDraftMenuID: UUID?
    @State private var showingDeletePlanDraftConfirmation = false
    @State private var draftPendingDeletionID: UUID?
    @State private var planDraftDeletionError: String?
    private let unfinishedDraftStore = ATHLTHPlanCreationDraftStore()
    @State private var pendingCreatedPlanID: UUID?
    @State private var showingMyPlans = false
    @State private var showingPlanDetails = false
    @State private var showingDayDetails = false
    @State private var planDetailTab = 1
    @State private var myPlansTab = 0
    @State private var showingOriginalPlanManager = false
    @State private var browsingMyPlans = false
    @State private var showingTemplates = false
    @State private var showingFavoritePlans = false
    @State private var showingEditor = false
    @State private var showingProgress = false
    @State private var showingGoals = false
    @State private var showingCoach = false
    @State private var showingRecoveryAdvice = false
    @State private var showingAIHelp = false
    private enum WorkspacePerspective: String, CaseIterable, Identifiable {
        case overview, schedule, development
        var id: Self { self }
        var title: String {
            switch self {
            case .overview: return ATHLTHLocalization.choose(english: "Overview", norwegian: "Oversikt")
            case .schedule: return ATHLTHLocalization.choose(english: "Plan", norwegian: "Plan")
            case .development: return ATHLTHLocalization.choose(english: "Progress", norwegian: "Utvikling")
            }
        }
    }
    @State private var workspacePerspective: WorkspacePerspective = .overview
    private struct BlockDestination: Identifiable {
        let id = UUID()
        let planID: UUID
        let weekCount: Int
        let block: TrainingPlanBlock?
        let startingWeek: Int
    }
    @State private var editingBlock: BlockDestination?
    @State private var coachRequestNotes = ""
    @State private var coachRequestWorkoutID: UUID?
    @State private var coachRequestPlanID: UUID?
    @State private var showingGoalReview = false
    @State private var showingAICreation = false
    @State private var pendingDayWorkoutEdit: WorkoutEditDestination?
    @State private var pendingPlanDetailsFromLibrary = false
    @State private var pendingPlanMetadataEdit: TrainingPlan?
    @State private var pendingNewPlanFromLibrary = false
    private struct WorkoutEditDestination: Identifiable {
        let planID: UUID
        let dayID: UUID
        let version: Int
        let workout: PlannedSession?
        var quickAdd: String? = nil
        var quickPhase: WorkoutPhaseKind? = nil
        var focusedBlockIndex: Int? = nil
        var focusedExecutionStepIndex: Int? = nil
        var id: UUID { workout?.id ?? dayID }
    }
    @State private var editingWorkout: WorkoutEditDestination?
    private struct WorkoutDestination: Identifiable {
        let planID: UUID
        let workout: PlannedSession
        var id: UUID { workout.id }
    }
    @State private var openingWorkout: WorkoutDestination?
    @State private var editingTrainingPlaceWorkout: WorkoutDestination?
    @State private var showPlanWeekOverview = true
    @State private var selectedDayID: UUID?
    @State private var selectedWorkoutID: UUID?
    @State private var collapsedWorkoutCards: Set<UUID> = []
    @State private var collapsedWorkoutPhases: Set<String> = []
    @State private var queuedLaunchPlanID: UUID?
    @State private var queuedLaunchWorkout: PlannedSession?
    @State private var deletingWorkout: PlannedSession?
    @State private var deletingPlanID: UUID?
    @State private var deletingDayID: UUID?
    @State private var deletingPlanVersion: Int?
    @State private var deleteError: String?
    @State private var movingWorkout: PlannedSession?
    @State private var movingPlanID: UUID?
    @State private var movingPlanVersion: Int?
    @State private var moveTargetDate = Date()
    @State private var editingPlan: TrainingPlan?
    @State private var trainingPlanPendingDeletion: TrainingPlan?
    @State private var trainingPlanPendingActivation: TrainingPlan?
    @State private var planManagementError: String?

    @ScaledMetric(relativeTo: .body) private var metricWidth: CGFloat = 110
    private let graphite = ATHLTHTrainDesign.ink
    private let secondaryInk = ATHLTHTrainDesign.secondary
    private let warmGold = ATHLTHTrainDesign.bronze
    private let line = ATHLTHTrainDesign.rule
    private let paper = ATHLTHTrainDesign.canvas
    private let soft = ATHLTHTrainDesign.paleGold.opacity(0.25)

    private var plan: TrainingPlan? {
        if let id = focusedPlanID ?? highlightedPlanID,
           let selected = session.trainingPlans.first(where: { $0.id == id }) {
            return selected
        }
        // Show the next enabled upcoming plan as a preview when no plan
        // is running. Never mistake a paused, disabled or historical plan
        // for the user's active plan.
        return session.activePlan ?? session.nextTrainingPlan
    }

    private var selectedWeek: TrainingPlanWeek? {
        guard let plan, !plan.weeks.isEmpty else { return nil }
        let index = min(max(selectedWeekIndex ?? currentWeekIndex(plan), 0),
                        plan.weeks.count - 1)
        return plan.weeks[index]
    }

    var body: some View {
        // Erase the deeply nested planner presentation type before SwiftUI
        // decodes it when switching between Train, Community and Inbox.
        AnyView(editingSheets)
    }

    private func beginMovingWorkout(
        _ workout: PlannedSession, day: TrainingPlanDay, plan: TrainingPlan
    ) {
        moveTargetDate = planDayDate(day.dayIndex, plan: plan)
        movingPlanID = plan.id
        movingPlanVersion = plan.version
        movingWorkout = workout
    }

    // A single Plan Studio entry, backed by the existing plan records and editors.
    // Simple and advanced change the amount of visible detail, not the data.
    private var planContent: some View {
        VStack(alignment: .leading, spacing: ATHLTHTrainDesign.cardSpacing) {
            referencePageIntro
            // Plan overview is the default; switch views from the compact header icon.

            // The true active-plan state is the source of truth. Never show an
            // archived or saved plan as active simply because it exists.
            if browsingMyPlans {
                savedPlansOverview
            } else if let plan {
                studioPlanWorkspace(plan)
            } else {
                studioEmptyState
            }

            ForEach(unfinishedPlanDrafts) { checkpoint in
                continuePlanDraftCard(checkpoint)
            }

            if showingPlanTools {
                studioEntryPoints
                    .padding(12)
                    .athlthTrainPaper()
            }
        }
        .foregroundStyle(graphite)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            refreshUnfinishedPlanDraft()
            // Train root already owns day refresh; avoid a second plan-graph
            // reconciliation each time the user switches to Plan.
            resumeInterruptedDraftIfNeeded()
        }
        .onChange(of: plan?.id) { _, _ in
            selectedWeekIndex = nil
            selectedDayID = nil
            selectedWorkoutID = nil
            selectedDetailSection = .structure
        }
        .onChange(of: selectedWeekIndex) { _, _ in
            if let selectedDayID,
               selectedWeek?.days.contains(where: { $0.id == selectedDayID }) != true {
                self.selectedDayID = nil
            }
            selectedWorkoutID = nil
            selectedDetailSection = .structure
        }
        .onChange(of: showingCreation) { _, showing in
            if !showing { refreshUnfinishedPlanDraft() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            refreshUnfinishedPlanDraft()
            resumeInterruptedDraftIfNeeded()
        }
        .onChange(of: highlightedPlanID) { _, next in
            focusedPlanID = next
            if next != nil { browsingMyPlans = false }
        }
    }

    /// Reopen only the plan that was actually being edited when the app
    /// left the foreground. Saved-but-closed drafts remain in My Plans.
    /// This handles both cold launches and sheet loss on scene suspension.
    private func resumeInterruptedDraftIfNeeded() {
        guard !showingCreation, !showingAICreation, !completedPlanPendingDisplay else { return }
        guard let checkpoint = unfinishedPlanDrafts.first(where: {
            unfinishedDraftStore.wasEditing(
                userID: session.profile.userID,
                draftID: $0.draftID
            ) && Date().timeIntervalSince($0.draft.savedAt) < 24 * 60 * 60
        }) else { return }
        Task { @MainActor in
            await Task.yield()
            guard !showingCreation, !showingAICreation,
                  unfinishedDraftStore.wasEditing(
                      userID: session.profile.userID,
                      draftID: checkpoint.draftID
                  ) else { return }
            openDraft(checkpoint)
        }
    }

    private var completedPlanPendingDisplay: Bool {
        pendingCreatedPlanID != nil
    }

    private var studioEntryPoints: some View {
        VStack(alignment: .leading, spacing: 11) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 148, maximum: 370), spacing: 9)],
                spacing: 9
            ) {
                Button {
                    if let draft = unfinishedPlanDrafts.first {
                        openDraft(draft)
                    } else {
                        beginNewPlanCreation()
                    }
                } label: {
                    Label(
                        unfinishedPlanDrafts.isEmpty
                            ? tr("Build new plan", "Bygg ny plan")
                            : tr("Continue draft", "Fortsett utkast"),
                        systemImage: unfinishedPlanDrafts.isEmpty
                            ? "plus" : "arrow.uturn.forward"
                    )
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.80)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(.white)
                    .background(graphite, in: RoundedRectangle(cornerRadius: 15))
                }
                Button {
                    browsingMyPlans.toggle()
                } label: {
                    Label(
                        browsingMyPlans
                            ? tr("Show plan", "Se planen")
                            : tr("My plans", "Mine planer"),
                        systemImage: browsingMyPlans ? "calendar" : "square.stack"
                    )
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.80)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(graphite)
                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 15))
                    .overlay {
                        RoundedRectangle(cornerRadius: 15)
                            .strokeBorder(line.opacity(0.8), lineWidth: 1)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func studioModeChoice(
        title: String, subtitle: String, symbol: String,
        selected: Bool, onSelect: @escaping () -> Void
    ) -> some View {
        Button(action: onSelect) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(warmGold)
                    .frame(width: 33, height: 33)
                    .background(soft, in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(ATHLTHTrainDesign.rowTitle)
                        .foregroundStyle(graphite)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(warmGold)
            }
            .padding(11)
            .frame(maxWidth: .infinity, minHeight: 70)
            .athlthTrainEditorialCard(compact: true, selected: selected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var studioEmptyState: some View {
        VStack(alignment: .leading, spacing: 15) {
            VStack(spacing: 0) {
                // A scaled-to-fill image must receive a *concrete* width.
                // Otherwise its aspect-ratio ideal width expands the entire
                // Plan tab (including the heading and cards) beyond the phone.
                GeometryReader { bounds in
                    Image("PlanGoalHero")
                        .resizable()
                        .scaledToFill()
                            .athlthBoundedFill()
                        .frame(width: bounds.size.width, height: 224)
                        .clipped()
                        .accessibilityHidden(true)
                }
                .frame(height: 224)

                VStack(spacing: 12) {
                    Image(systemName: "dumbbell")
                        .font(.system(size: 23, weight: .light))
                        .foregroundStyle(.white)
                        .frame(width: 58, height: 58)
                        .background(warmGold.gradient, in: Circle())
                        .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                        .padding(.top, -42)
                    Text(session.trainingPlans.isEmpty
                         ? tr("No training plan", "Ingen treningsplan")
                         : tr("No active or upcoming plan",
                              "Ingen aktiv eller kommende plan"))
                        .font(.system(size: 24, weight: .semibold, design: .serif))
                        .foregroundStyle(graphite)
                    Text(tr(
                        "Build a plan made for you and get structure, progression and better results.",
                        "Bygg en plan som passer deg, og få struktur, progresjon og bedre resultater."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(secondaryInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    Button(action: beginNewPlanCreation) {
                        HStack {
                            Spacer()
                            Text(tr("Create new plan", "Lag ny plan"))
                            Image(systemName: "arrow.right")
                            Spacer()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(height: 48)
                        .background(warmGold.gradient,
                                    in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 108, maximum: 220), spacing: 9)],
                        spacing: 9
                    ) {
                        referenceEmptyAction(tr("Plans", "Planer"),
                                             caption: tr("Browse plans", "Utforsk planer"),
                                             symbol: "books.vertical") {
                            showingTemplates = true
                        }
                        referenceEmptyAction(tr("Favorites", "Favoritter"),
                                             caption: tr("Saved plans", "Lagrede planer"),
                                             symbol: "star") {
                            showingFavoritePlans = true
                        }
                        referenceEmptyAction(tr("ATHLTH Coach", "ATHLTH Coach"),
                                             caption: tr("Personal guidance", "Personlig hjelp"),
                                             symbol: "sparkles") {
                            showingAICreation = true
                        }
                    }
                    .padding(.top, 9)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity)
                .background(
                    ATHLTHTrainDesign.canvas,
                    in: RoundedRectangle(cornerRadius: 22)
                )
                .padding(.horizontal, 7)
                .padding(.top, -17)
            }
            .clipShape(RoundedRectangle(cornerRadius: 23))

            HStack {
                Text(tr("Popular templates", "Populære maler"))
                    .font(ATHLTHTrainDesign.cardTitle)
                Spacer()
                Button(tr("See all", "Vis alle")) { showingTemplates = true }
                    .font(.caption)
                    .foregroundStyle(warmGold)
            }
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 108, maximum: 220), spacing: 9)],
                spacing: 9
            ) {
                referenceTemplateCard("GoalStrength",
                                      title: tr("Strength", "Styrke"),
                                      detail: tr("Strength templates", "Styrkemaler"))
                referenceTemplateCard("GoalRunning",
                                      title: tr("Running", "Løping"),
                                      detail: tr("Running templates", "Løpemaler"))
                referenceTemplateCard("StrengthQuickHero",
                                      title: tr("Whole body", "Helkropp"),
                                      detail: tr("Explore templates", "Utforsk maler"))
            }
            if !session.trainingPlans.isEmpty {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        browsingMyPlans = true
                    }
                } label: {
                    Label(tr("Use an existing plan", "Bruk en eksisterende plan"),
                          systemImage: "square.stack")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityHint(tr(
                    "Shows your active, upcoming and previous training plans.",
                    "Viser aktive, kommende og tidligere treningsplaner."
                ))
            }
        }
    }

    private func referenceEmptyAction(
        _ title: String, caption: String, symbol: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(warmGold)
                    .frame(height: 27)
                Text(title)
                    .font(ATHLTHTrainDesign.compactTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(caption)
                    .font(.system(size: 10))
                    .foregroundStyle(secondaryInk)
                    .lineLimit(2)
                    .frame(height: 27, alignment: .top)
            }
            .foregroundStyle(graphite)
            .frame(maxWidth: .infinity, minHeight: 88)
            .padding(.vertical, 9)
            .athlthTrainEditorialCard(compact: true)
        }
        .buttonStyle(.plain)
    }

    private func referenceTemplateCard(
        _ asset: String, title: String, detail: String
    ) -> some View {
        Button { showingTemplates = true } label: {
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { bounds in
                    Image(asset)
                        .resizable()
                        .scaledToFill()
                            .athlthBoundedFill()
                        .frame(width: bounds.size.width, height: 91)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 11))
                }
                .frame(height: 91)
                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .serif))
                    .foregroundStyle(graphite)
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: 9))
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    // Reference-inspired Plan:

        // Reference-inspired Plan: a compact current plan, seven-day selector and
    // expanded selected day. All values come from persisted plan records.
    private func studioPlanWorkspace(_ plan: TrainingPlan) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let active = session.activePlan, active.id != plan.id {
                Button {
                    focusedPlanID = active.id
                    selectedWeekIndex = nil
                    selectedDayID = nil
                    selectedWorkoutID = nil
                    workspacePerspective = .overview
                } label: {
                    Label(tr("Return to active program", "Tilbake til aktivt program"), systemImage: "arrow.uturn.backward")
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }.buttonStyle(.plain).foregroundStyle(warmGold)
            }
            programDashboard(plan)
            if session.isTrainingPlanPaused(plan.id) || session.isTrainingPlanDeactivated(plan.id) {
                HStack {
                    Label(session.isTrainingPlanPaused(plan.id) ? tr("Paused plan", "Plan på pause") : tr("Deactivated plan", "Deaktivert plan"), systemImage: "pause.circle")
                        .font(.subheadline)
                    Spacer()
                    Button(tr("Reactivate", "Reaktiver")) {
                        if session.resumeTrainingPlan(plan.id) { selectedWeekIndex = nil }
                    }.buttonStyle(.borderedProminent).tint(ATHLTHTheme.primaryAction)
                }.padding(12).athlthTrainPaper()
            }
            Picker(tr("Program view", "Programvisning"), selection: $workspacePerspective) {
                ForEach(WorkspacePerspective.allCases) { item in Text(item.title).tag(item) }
            }.pickerStyle(.segmented)
            switch workspacePerspective {
            case .overview:
                if programHasEnded(plan) {
                    programClosingCard(plan)
                } else if let next = nextProgramWorkout(plan) {
                    nextWorkoutCard(next, plan: plan)
                }
                programPeriods(plan)
                programGoalSummary(plan)
            case .schedule:
                if !plan.weeks.isEmpty {
                    let index = min(max(selectedWeekIndex ?? currentWeekIndex(plan), 0), plan.weeks.count - 1)
                    let week = plan.weeks[index]
                    referenceWeekNavigator(plan, weekIndex: index)
                    if showPlanWeekOverview {
                        referenceFullWeekOverview(week, plan: plan)
                    } else {
                        premiumWeekDayStrip(week, plan: plan)
                        if let day = premiumSelectedDay(in: week, plan: plan) {
                            referenceDayWorkspace(day, plan: plan)
                        }
                    }
                    referenceWeekPulse(plan, week: week)
                } else {
                    Button { showingEditor = true } label: {
                        Label(tr("Build your first week", "Bygg din første uke"), systemImage: "calendar.badge.plus")
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }.buttonStyle(ATHLTHTrainPrimaryButtonStyle())
                }
            case .development:
                programGoalSummary(plan)
                if programHasEnded(plan) { programClosingCard(plan) }
                if plan.weeks.indices.contains(currentWeekIndex(plan)) {
                    let week = plan.weeks[currentWeekIndex(plan)]
                    referenceWeekPulse(plan, week: week)
                }
                Button { showingProgress = true } label: {
                    Label(tr("Recorded progress and training history", "Registrert fremgang og treningshistorikk"), systemImage: "chart.xyaxis.line")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }.buttonStyle(.bordered).tint(warmGold)
                Button { showingCoach = true } label: {
                    Label(tr("Progression suggestions", "Progresjonsforslag"), systemImage: "arrow.up.right")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }.buttonStyle(.bordered).tint(warmGold)
                Button { openProgramCoach(plan, notes: "") } label: {
                    Label(tr("Review changes with Coach", "Vurder endringer med Coach"), systemImage: "sparkles")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }.buttonStyle(.bordered).tint(warmGold)
            }
        }
        .onChange(of: plan.id) { _, _ in
            workspacePerspective = .overview
        }
    }

    private struct ProgramWorkout {
        let week: Int
        let day: TrainingPlanDay
        let workout: PlannedSession
        let date: Date
    }

    private func programHasEnded(_ plan: TrainingPlan) -> Bool {
        guard let start = plan.startDate, !plan.weeks.isEmpty else { return false }
        let calendar = Calendar.current
        let end = plan.endDate ?? calendar.date(byAdding: .day, value: plan.weeks.count * 7 - 1, to: start) ?? start
        return calendar.startOfDay(for: end) < calendar.startOfDay(for: Date())
    }

    private func nextProgramWorkout(_ plan: TrainingPlan) -> ProgramWorkout? {
        guard let start = plan.startDate,
              !session.isTrainingPlanPaused(plan.id), !session.isTrainingPlanDeactivated(plan.id) else { return nil }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        for (weekIndex, week) in plan.weeks.enumerated() {
            for day in week.days.sorted(by: { $0.dayIndex < $1.dayIndex }) {
                guard let date = calendar.date(byAdding: .day, value: weekIndex * 7 + day.dayIndex - 1, to: calendar.startOfDay(for: start)),
                      date >= today, plan.endDate.map({ date <= calendar.startOfDay(for: $0) }) ?? true else { continue }
                for workout in day.sessions.sorted(by: { ($0.scheduledStart ?? date) < ($1.scheduledStart ?? date) }) {
                    guard !workout.isExplicitRestDay, workout.cancelledAt == nil,
                          !session.isPlanSessionSkipped(planID: plan.id, sessionID: workout.id),
                          !isPremiumPlanWorkoutCompleted(workout, plan: plan) else { continue }
                    return ProgramWorkout(week: weekIndex, day: day, workout: workout, date: workout.scheduledStart ?? date)
                }
            }
        }
        return nil
    }

    private func openProgramCoach(_ plan: TrainingPlan, notes: String, workoutID: UUID? = nil) {
        coachRequestNotes = notes
        coachRequestWorkoutID = workoutID
        coachRequestPlanID = plan.id
        showingAIHelp = true
    }

    private func programDashboard(_ plan: TrainingPlan) -> some View {
        let progress = session.trainingPlanProgress(plan, healthWorkouts: health.workouts, strengthHistory: strength.workoutHistory)
        let index = currentWeekIndex(plan)
        let ended = programHasEnded(plan)
        let linked = goalStore.goals.filter { $0.linkedTrainingPlanID == plan.id }
            .sorted { $0.isPrimary != $1.isPrimary ? $0.isPrimary : $0.createdAt < $1.createdAt }
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(planLibraryStatus(plan).uppercased())
                    .font(.caption2.weight(.semibold)).tracking(1.4).foregroundStyle(warmGold)
                Spacer()
                Menu {
                    Button { editingPlan = plan } label: { Label(tr("Edit program", "Rediger program"), systemImage: "pencil") }
                    Button { showingPlanDetails = true } label: { Label(tr("Full program", "Hele programmet"), systemImage: "list.bullet.rectangle") }
                    Button { showingEditor = true } label: { Label(tr("Edit schedule", "Rediger planen"), systemImage: "calendar") }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }.buttonStyle(.plain).foregroundStyle(warmGold)
            }
            Text(plan.title).font(.system(.largeTitle, design: .serif).weight(.medium))
                .foregroundStyle(graphite).fixedSize(horizontal: false, vertical: true)
            if let goal = linked.first {
                Label(goal.title, systemImage: "target").font(.subheadline).foregroundStyle(secondaryInk)
            }
            Text(ended ? tr("Program period ended", "Programperioden er avsluttet") :
                tr("Week \(index + 1) of \(plan.weeks.count)", "Uke \(index + 1) av \(plan.weeks.count)"))
                .font(.headline).foregroundStyle(graphite)
            if !plan.weeks.isEmpty {
                HStack(spacing: 3) {
                    ForEach(plan.weeks.indices, id: \.self) { week in
                        Capsule().fill(ended || week < index ? warmGold :
                            week == index ? warmGold.opacity(0.55) : line)
                            .frame(height: week == index && !ended ? 8 : 5)
                    }
                }.accessibilityHidden(true)
            }
            Divider()
            HStack(alignment: .top, spacing: 12) {
                programMetric("\(progress.completedSessions)/\(progress.totalSessions)", tr("Completed", "Gjennomført"))
                programMetric("\(ended ? 0 : max(0, plan.weeks.count - index - 1))", tr("Weeks after this", "Uker etter denne"))
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 22))
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(line, lineWidth: 0.7).allowsHitTesting(false) }
    }

    private func programMetric(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.title2.weight(.semibold).monospacedDigit()).foregroundStyle(graphite)
            Text(title).font(.caption).foregroundStyle(secondaryInk)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func nextWorkoutCard(_ item: ProgramWorkout, plan: TrainingPlan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("NEXT WORKOUT", "NESTE ØKT")).font(.caption2.weight(.bold)).tracking(1.3).foregroundStyle(warmGold)
            Button {
                selectedWeekIndex = item.week
                selectedDayID = item.day.id
                selectedWorkoutID = item.workout.id
                workspacePerspective = .schedule
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: item.workout.kind.systemImage).font(.title2).foregroundStyle(warmGold)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.workout.title).font(.headline).foregroundStyle(graphite)
                        Text(item.date.formatted(.dateTime.weekday(.wide).day().month()) +
                            (item.workout.durationMinutes.map { " · \($0) min" } ?? ""))
                            .font(.caption).foregroundStyle(secondaryInk)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(secondaryInk)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain)
            if session.activePlan?.id == plan.id, Calendar.current.isDateInToday(item.date), let onStartWorkout {
                Button {
                    guard let freshPlan = session.trainingPlan(withID: plan.id),
                          let fresh = freshPlan.weeks.flatMap(\.days).flatMap(\.sessions).first(where: { $0.id == item.workout.id }),
                          fresh.cancelledAt == nil, !session.isPlanSessionSkipped(planID: plan.id, sessionID: fresh.id),
                          !isPremiumPlanWorkoutCompleted(fresh, plan: freshPlan) else { return }
                    onStartWorkout(plan.id, fresh)
                } label: {
                    Label(tr("Start workout", "Start økt"), systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 46)
                }.buttonStyle(ATHLTHTrainPrimaryButtonStyle())
            }
            Divider()
            Menu {
                Button { openProgramCoach(plan, notes: tr("I have less time for this workout. Review a shorter duration without adding training elsewhere.", "Jeg har mindre tid til denne økten. Vurder kortere varighet uten å legge til trening andre steder."), workoutID: item.workout.id) } label: {
                    Label(tr("I have less time", "Jeg har mindre tid"), systemImage: "clock")
                }
                Button { showingRecoveryAdvice = true } label: {
                    Label(tr("I have low energy", "Jeg har lite overskudd"), systemImage: "battery.25percent")
                }
                Button {
                    selectedWeekIndex = item.week
                    beginMovingWorkout(item.workout, day: item.day, plan: plan)
                } label: { Label(tr("Move workout", "Flytt økten"), systemImage: "calendar") }
                Button {
                    editingWorkout = WorkoutEditDestination(planID: plan.id, dayID: item.day.id, version: plan.version, workout: item.workout)
                } label: { Label(tr("Different equipment — edit workout", "Annet utstyr – rediger økt"), systemImage: "dumbbell") }
            } label: {
                Label(tr("Plans changed?", "Har planene endret seg?"), systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }.foregroundStyle(warmGold)
        }.padding(16).background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 20))
    }

    private func programPeriods(_ plan: TrainingPlan) -> some View {
        let blocks = (plan.trainingBlocks ?? []).sorted { $0.startWeek < $1.startWeek }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tr("Training journey", "Din treningsreise")).font(.headline)
                Spacer()
                if plan.ownerID == session.profile.userID && !plan.weeks.isEmpty {
                    Button {
                        editingBlock = BlockDestination(planID: plan.id, weekCount: plan.weeks.count, block: nil,
                            startingWeek: currentWeekIndex(plan) + 1)
                    } label: { Image(systemName: "plus").frame(width: 44, height: 44) }
                    .buttonStyle(.plain).foregroundStyle(warmGold).accessibilityLabel(tr("Add training period", "Legg til treningsperiode"))
                }
            }
            if blocks.isEmpty {
                Text(tr("Optional periods give different weeks a purpose. Your existing workouts are unchanged.", "Valgfrie treningsperioder gir ukene en tydelig hensikt. Eksisterende økter endres ikke."))
                    .font(.caption).foregroundStyle(secondaryInk)
            }
            ForEach(blocks) { block in
                Button {
                    editingBlock = BlockDestination(planID: plan.id, weekCount: plan.weeks.count, block: block, startingWeek: block.startWeek)
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Circle().fill(block.contains(week: currentWeekIndex(plan) + 1) && !programHasEnded(plan) ? warmGold : line)
                            .frame(width: 10, height: 10).padding(.top, 5)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(block.title).font(.subheadline.weight(.semibold)).foregroundStyle(graphite)
                            Text(tr("Weeks \(block.startWeek)–\(block.endWeek)", "Uke \(block.startWeek)–\(block.endWeek)"))
                                .font(.caption).foregroundStyle(secondaryInk)
                            if !block.goal.isEmpty { Text(block.goal).font(.caption).foregroundStyle(secondaryInk) }
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(secondaryInk)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                }.buttonStyle(.plain).disabled(plan.ownerID != session.profile.userID)
            }
        }.padding(16).foregroundStyle(graphite)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 20))
    }

    private func programGoalSummary(_ plan: TrainingPlan) -> some View {
        let goals = goalStore.goals.filter { $0.linkedTrainingPlanID == plan.id }
            .sorted { $0.isPrimary != $1.isPrimary ? $0.isPrimary : $0.createdAt < $1.createdAt }
        let completed = Set(plan.weeks.flatMap(\.days).flatMap(\.sessions).filter {
            !$0.isExplicitRestDay && $0.cancelledAt == nil && isPremiumPlanWorkoutCompleted($0, plan: plan)
        }.map(\.id))
        return VStack(alignment: .leading, spacing: 12) {
            Text(tr("Your goals", "Dine mål")).font(.headline)
            if goals.isEmpty {
                Text(tr("Link a goal to follow actual progress, not just completed sessions.", "Knytt til et mål for å følge faktisk fremgang, ikke bare fullførte økter."))
                    .font(.caption).foregroundStyle(secondaryInk)
            }
            ForEach(Array(goals.prefix(3))) { goal in
                let evidence = ATHLTHTrainGoalEvidence.evaluate(goal: goal, plan: plan, strengthHistory: strength.workoutHistory, completedSessionIDs: completed)
                VStack(alignment: .leading, spacing: 6) {
                    Text(goal.title).font(.subheadline.weight(.medium))
                    if let value = evidence.observed {
                        HStack {
                            programMetric(value.formatted(.number.precision(.fractionLength(0...1))) + " " + (evidence.unit ?? ""), tr("Recorded", "Registrert"))
                            if let target = evidence.target {
                                programMetric(target.formatted(.number.precision(.fractionLength(0...1))) + " " + (evidence.unit ?? ""), tr("Target", "Mål"))
                            }
                        }
                    } else { Text(tr("Awaiting verified results", "Venter på dokumenterte resultater")).font(.caption).foregroundStyle(secondaryInk) }
                    if let fraction = evidence.completionFraction { ProgressView(value: fraction).tint(warmGold) }
                }
            }
            Button { showingGoals = true } label: {
                Label(tr("Goals and evidence", "Mål og dokumentert fremgang"), systemImage: "target")
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }.buttonStyle(.plain).foregroundStyle(warmGold)
        }.padding(16).foregroundStyle(graphite)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 20))
    }

    private func programClosingCard(_ plan: TrainingPlan) -> some View {
        let progress = session.trainingPlanProgress(plan, healthWorkouts: health.workouts, strengthHistory: strength.workoutHistory)
        return VStack(alignment: .leading, spacing: 12) {
            Label(tr("Your program review", "Din programrapport"), systemImage: "flag.checkered")
                .font(.headline).foregroundStyle(graphite)
            programMetric("\(progress.completedSessions)/\(progress.totalSessions)", tr("Completed workouts", "Fullførte økter"))
            Text(tr("The scheduled period has ended. Review your recorded results and decide what comes next.", "Den planlagte perioden er avsluttet. Se over registrerte resultater og velg veien videre."))
                .font(.caption).foregroundStyle(secondaryInk)
            Button { showingProgress = true } label: {
                Label(tr("Review results", "Se resultatene"), systemImage: "chart.xyaxis.line").frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.bordered).tint(warmGold)
            Button { showingAICreation = true } label: {
                Label(tr("Create next period with Coach", "Lag neste periode med Coach"), systemImage: "sparkles").frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.bordered).tint(warmGold)
        }.padding(16).background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 20))
    }

    /// Keep Plan navigation within the parent viewport on narrow iPhones.
    /// Long localizations use an icon-only My plans button automatically.
    private var referencePageIntro: some View {
        VStack(alignment: .leading, spacing: 7) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 8) {
                    ATHLTHTrainPageTitle(title: "Plan").fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 4)
                    HStack(spacing: 7) {
                        referenceMyPlansShortcut(compact: false)
                        referenceViewSelector
                    }.fixedSize(horizontal: true, vertical: false)
                }
                HStack(alignment: .center, spacing: 8) {
                    ATHLTHTrainPageTitle(title: "Plan").fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 4)
                    HStack(spacing: 7) {
                        referenceMyPlansShortcut(compact: true)
                        referenceViewSelector
                    }.fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 8) {
                    ATHLTHTrainPageTitle(title: "Plan")
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 7) {
                            referenceMyPlansShortcut(compact: false)
                            referenceViewSelector
                        }
                        HStack(spacing: 7) {
                            referenceMyPlansShortcut(compact: true)
                            referenceViewSelector
                        }
                    }
                }
            }
            Text(plan == nil
                ? (session.trainingPlans.isEmpty
                    ? tr("Build your first plan and reach your goals.",
                         "Lag din første treningsplan og nå dine mål.")
                    : tr("Choose a saved plan or create a new one.",
                         "Velg en lagret plan eller opprett en ny."))
                : tr("Build week by week, with structure and flow.",
                     "Bygg uke for uke, med struktur og flyt."))
                .font(ATHLTHTrainDesign.pageSubtitle)
                .foregroundStyle(ATHLTHTrainDesign.ink.opacity(0.73))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 2)
    }

    private func referenceMyPlansShortcut(compact: Bool) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                browsingMyPlans.toggle()
            }
        } label: {
            Group {
                if compact {
                    Image(systemName: browsingMyPlans ? "calendar" : "square.stack")
                        .font(.system(size: 17, weight: .medium))
                        .frame(width: 44, height: 44)
                } else {
                    Label(
                        browsingMyPlans
                            ? tr("Plan overview", "Planoversikt")
                            : tr("My plans", "Mine planer"),
                        systemImage: browsingMyPlans ? "calendar" : "square.stack"
                    )
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                }
            }
            .background(ATHLTHPlanDesign.surface, in: Capsule())
            .overlay {
                Capsule().strokeBorder(line.opacity(0.55), lineWidth: 0.6)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(graphite)
        .accessibilityLabel(
            browsingMyPlans
                ? tr("Show plan overview", "Vis planoversikt")
                : tr("Open My plans", "Åpne Mine planer")
        )
    }

    @ViewBuilder
    private var referenceViewSelector: some View {
        if plan != nil && !browsingMyPlans {
            Menu {
                Button {
                    showPlanWeekOverview = true
                } label: {
                    Label(tr("Whole week", "Hele uken"),
                          systemImage: showPlanWeekOverview ? "checkmark" : "calendar")
                }
                Button {
                    showPlanWeekOverview = false
                } label: {
                    Label(tr("One day", "Én dag"),
                          systemImage: !showPlanWeekOverview
                              ? "checkmark" : "calendar.day.timeline.left")
                }
                Divider()
                Button {
                    planDetailTab = 1
                    showingPlanDetails = true
                } label: {
                    Label(tr("View full plan", "Se hele planen"),
                          systemImage: "list.bullet.rectangle")
                }
            } label: {
                Image(systemName: "rectangle.grid.1x2")
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 44, height: 44)
                    .background(ATHLTHPlanDesign.surface, in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(graphite)
            .accessibilityLabel(tr("Change plan view", "Endre planvisning"))
            .accessibilityHint(tr("Choose day, week or entire plan",
                                  "Velg dag, uke eller hele planen"))
        }
    }

    private func referencePlanSummary(
        _ plan: TrainingPlan, isActive: Bool
    ) -> some View {
        let progress = session.trainingPlanProgress(
            plan, healthWorkouts: health.workouts,
            strengthHistory: strength.workoutHistory
        )
        let fraction = min(max(progress.completionFraction, 0), 1)
        let week = currentWeekIndex(plan)
        let weeklyCount = plan.weeks.indices.contains(week)
            ? plan.weeks[week].days.reduce(into: 0) { count, day in
                for workout in day.sessions where !workout.isExplicitRestDay {
                    count += 1
                }
            } : 0
        return Button {
            focusedPlanID = plan.id
            browsingMyPlans = false
            planDetailTab = 1
            showingPlanDetails = true
        } label: {
            HStack(spacing: 11) {
                Image(premiumPlanHeroArt(plan))
                    .resizable()
                    .scaledToFill()
                            .athlthBoundedFill()
                    .frame(width: 69, height: 69)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(isActive ? tr("ACTIVE PLAN", "AKTIV PLAN")
                                  : planLibraryStatus(plan).uppercased())
                        .font(ATHLTHTrainDesign.cardEyebrow)
                        .tracking(1.2)
                        .foregroundStyle(warmGold)
                    Text(plan.title)
                        .font(ATHLTHTrainDesign.cardTitle)
                        .foregroundStyle(graphite)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                    if isActive {
                        Text(tr("Week \(week + 1) of \(plan.weeks.count) · \(weeklyCount) workouts this week",
                                "Uke \(week + 1) av \(plan.weeks.count) · \(weeklyCount) økter denne uken"))
                            .font(ATHLTHTrainDesign.cardDetail)
                            .foregroundStyle(secondaryInk)
                            .lineLimit(2)
                        ProgressView(value: fraction)
                            .tint(warmGold)
                    } else if let start = plan.startDate {
                        Text(tr("Starts ", "Starter ") +
                             start.formatted(.dateTime.day().month(.abbreviated).year()))
                            .font(.system(size: 11))
                            .foregroundStyle(secondaryInk)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
                Spacer(minLength: 0)
                VStack {
                    Image(systemName: "chevron.right")
                        .foregroundStyle(warmGold)
                    Spacer()
                    Text("\(Int((fraction * 100).rounded())) %")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(secondaryInk)
                }
            }
            .padding(ATHLTHTrainDesign.cardPadding)
            .frame(maxWidth: .infinity, minHeight: 93, alignment: .leading)
            .athlthTrainEditorialCard()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(plan.title + " · " + planLibraryStatus(plan))
    }

        private func referenceWeekNavigator(
        _ plan: TrainingPlan, weekIndex: Int
    ) -> some View {
        let from = planDayDate(1, plan: plan)
        let through = planDayDate(7, plan: plan)
        return HStack(spacing: 9) {
            Button {
                selectPremiumPlanWeek(max(0, weekIndex - 1))
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 44, height: 44)
                    .background(soft, in: Circle())
            }
            .disabled(weekIndex == 0)
            .accessibilityLabel(tr("Previous week", "Forrige uke"))
            Spacer(minLength: 0)
            VStack(spacing: 2) {
                Text(tr("Week", "Uke") + " \(weekIndex + 1)")
                    .font(.system(size: 20, weight: .semibold, design: .serif))
                    .foregroundStyle(graphite)
                Text(from.formatted(.dateTime.day().month(.abbreviated)) + " – " +
                     through.formatted(.dateTime.day().month(.abbreviated)))
                    .font(.caption)
                    .foregroundStyle(secondaryInk)
            }
            Spacer(minLength: 0)
            Button {
                selectPremiumPlanWeek(min(weekIndex + 1, plan.weeks.count - 1))
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 44, height: 44)
                    .background(soft, in: Circle())
            }
            .disabled(weekIndex >= plan.weeks.count - 1)
            .accessibilityLabel(tr("Next week", "Neste uke"))
        }
        .foregroundStyle(warmGold)
        .buttonStyle(.plain)
    }

    // Plan is a seven-day overview. Individual day timelines belong to
    // Today / the day detail sheet, not the main Plan landing screen.
    private func referenceFullWeekOverview(
        _ week: TrainingPlanWeek, plan: TrainingPlan
    ) -> some View {
        ATHLTHPlanWeekOverview(
            week: week,
            plan: plan,
            weekday: { weekday($0, plan: plan) },
            planDayDate: { planDayDate($0, plan: plan) },
            isCompleted: { isPremiumPlanWorkoutCompleted($0, plan: plan) },
            onSelectDay: { dayID in
                selectedDayID = dayID
                showingDayDetails = true
            }
        )
    }

    private func referenceDayWorkspace(
        _ day: TrainingPlanDay, plan: TrainingPlan
    ) -> some View {
        let workouts = day.sessions.filter { !$0.isExplicitRestDay }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    selectedDayID = day.id
                    showingDayDetails = true
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(planDayDate(day.dayIndex, plan: plan)
                            .formatted(.dateTime.weekday(.wide).day().month(.wide)))
                            .font(ATHLTHTrainDesign.cardTitle)
                            .foregroundStyle(graphite)
                            .multilineTextAlignment(.leading)
                        Text("\(workouts.count) " + tr("workouts", "økter") +
                             (workouts.first.map { " · " + $0.kind.title } ?? ""))
                            .font(.caption)
                            .foregroundStyle(secondaryInk)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
                Button { showingEditor = true } label: {
                    Label(tr("Edit day", "Rediger dag"), systemImage: "pencil")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(warmGold)
                        .padding(.horizontal, 9)
                        .frame(minHeight: 35)
                        .background(soft, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            if workouts.isEmpty {
                VStack(spacing: 11) {
                    Label(
                        day.sessions.contains(where: \.isExplicitRestDay)
                            ? tr("Rest and recovery", "Hvile og restitusjon")
                            : tr("No workouts planned", "Ingen økter planlagt"),
                        systemImage: "leaf"
                    )
                    .font(.subheadline)
                    .foregroundStyle(secondaryInk)
                    Button {
                        editingWorkout = WorkoutEditDestination(
                            planID: plan.id, dayID: day.id,
                            version: plan.version, workout: nil
                        )
                    } label: {
                        Label(tr("Add workout", "Legg til økt"), systemImage: "plus")
                    }
                    .buttonStyle(ATHLTHTrainPrimaryButtonStyle())
                }
                .frame(maxWidth: .infinity, minHeight: 90)
            } else {
                ForEach(workouts) { workout in
                    referenceSessionCard(workout, day: day, plan: plan)
                }
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 142, maximum: 400), spacing: 9)],
                    spacing: 9
                ) {
                    Button {
                        selectedDayID = day.id
                        showingDayDetails = true
                    } label: {
                        Label(tr("See day details", "Se dagsvisning"),
                              systemImage: "list.bullet")
                            .font(.caption.weight(.medium))
                            .frame(maxWidth: .infinity, minHeight: 43)
                    }
                    .buttonStyle(.bordered)
                    Button {
                        editingWorkout = WorkoutEditDestination(
                            planID: plan.id, dayID: day.id,
                            version: plan.version, workout: nil
                        )
                    } label: {
                        Label(tr("Add workout", "Legg til økt"),
                              systemImage: "plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 43)
                            .background(warmGold.gradient,
                                        in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(ATHLTHTrainDesign.cardPadding)
        .athlthTrainEditorialCard()
    }

    private func referenceSessionCard(
        _ workout: PlannedSession, day: TrainingPlanDay, plan: TrainingPlan
    ) -> some View {
        ATHLTHPlanWorkoutExpandableCard(
            workout: workout,
            completed: isPremiumPlanWorkoutCompleted(workout, plan: plan),
            skipped: session.isPlanSessionSkipped(
                planID: plan.id, sessionID: workout.id
            ),
            onEditBlock: { sourceIndex, executionStepIndex in
                let date = planDayDate(day.dayIndex, plan: plan)
                if Calendar.current.startOfDay(for: date) <
                    Calendar.current.startOfDay(for: Date()) {
                    // Past history is immutable. Offer a future-dated copy
                    // rather than opening an editor that cannot save.
                    preparePlanDayCopy(day, plan: plan)
                    copyingSourceWorkoutID = workout.id
                } else {
                    editingWorkout = WorkoutEditDestination(
                        planID: plan.id, dayID: day.id,
                        version: plan.version, workout: workout,
                        focusedBlockIndex: sourceIndex,
                        focusedExecutionStepIndex: executionStepIndex
                    )
                }
            }
        )
    }

    private func referenceWeekPulse(
        _ plan: TrainingPlan, week: TrainingPlanWeek
    ) -> some View {
        var seen = Set<UUID>()
        let planned = week.days.flatMap(\.sessions)
            .filter { !$0.isExplicitRestDay && $0.cancelledAt == nil && seen.insert($0.id).inserted }
        let finished = planned.filter { isPremiumPlanWorkoutCompleted($0, plan: plan) }
        let completed = finished.count
        let skipped = planned.filter { session.isPlanSessionSkipped(planID: plan.id, sessionID: $0.id) }.count
        let knownMinutes = planned.compactMap { $0.durationMinutes }.filter { $0 > 0 }
        let plannedMinutes = knownMinutes.reduce(0, +)
        let healthByID = Dictionary(health.workouts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let strengthBySession = Dictionary(grouping: strength.workoutHistory.filter { $0.isFinished && $0.plannedSessionID != nil },
            by: { $0.plannedSessionID! })
        var usedHealthIDs = Set<UUID>()
        var actualSeconds: Double = 0
        var timedSessions = 0
        for workout in finished {
            if let id = session.linkedHealthWorkoutID(planID: plan.id, sessionID: workout.id),
               let record = healthByID[id], record.duration.isFinite, record.duration > 0,
               usedHealthIDs.insert(id).inserted {
                actualSeconds += record.duration
                timedSessions += 1
            } else if let log = strengthBySession[workout.id]?.max(by: { $0.startedAt < $1.startedAt }),
                      log.recordedSessionDuration.isFinite, log.recordedSessionDuration > 0 {
                actualSeconds += log.recordedSessionDuration
                timedSessions += 1
            }
        }
        let stats = VStack(alignment: .leading, spacing: 4) {
            Text("\(completed)/\(planned.count)")
                .font(ATHLTHTrainDesign.metricValue)
            Text(tr("Workouts completed", "Økter fullført"))
                .font(.system(size: 10))
                .foregroundStyle(secondaryInk)
        }
        let dayBars = HStack(alignment: .bottom, spacing: 7) {
            ForEach(week.days.sorted(by: { $0.dayIndex < $1.dayIndex })) { day in
                let count = day.sessions.filter { !$0.isExplicitRestDay }.count
                let done = day.sessions.filter {
                    !$0.isExplicitRestDay &&
                    isPremiumPlanWorkoutCompleted($0, plan: plan)
                }.count
                VStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(done > 0 ? warmGold :
                              (count > 0 ? warmGold.opacity(0.34) : line))
                        .frame(width: 12,
                               height: CGFloat(count > 0 ? 17 + count * 8 : 11))
                    Text(weekday(day.dayIndex, plan: plan).prefix(1))
                        .font(.system(size: 9))
                        .foregroundStyle(secondaryInk)
                }
                .frame(width: 17, height: 57, alignment: .bottom)
            }
        }
        return VStack(alignment: .leading, spacing: 13) {
            Text(tr("This week", "Denne uken"))
                .font(ATHLTHTrainDesign.cardTitle)
                .foregroundStyle(graphite)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    stats
                    Spacer(minLength: 0)
                    dayBars
                }
                VStack(alignment: .leading, spacing: 12) {
                    stats
                    dayBars
                }
            }
            Divider()
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text((knownMinutes.count == planned.count ? "" : "≥ ") + "\(plannedMinutes) min")
                        .font(.title3.weight(.semibold).monospacedDigit())
                    Text(tr("Planned time", "Planlagt tid")).font(.caption).foregroundStyle(secondaryInk)
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    Text(timedSessions > 0 ? "\(Int(actualSeconds / 60)) min" : "–")
                        .font(.title3.weight(.semibold).monospacedDigit())
                    Text(tr("Recorded time", "Registrert tid")).font(.caption).foregroundStyle(secondaryInk)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if timedSessions < completed {
                Text(tr("Recorded duration is available for \(timedSessions) of \(completed) completed workouts.",
                        "Registrert varighet finnes for \(timedSessions) av \(completed) fullførte økter."))
                    .font(.caption2).foregroundStyle(secondaryInk)
            }
            if skipped > 0 {
                Text(tr("\(skipped) skipped workouts", "\(skipped) økter hoppet over"))
                    .font(.caption).foregroundStyle(secondaryInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(ATHLTHTrainDesign.cardPadding)
        .athlthTrainEditorialCard()
    }

    // Removed old phase-only workout presentation. Both Plan and Day
    // details now use ATHLTHPlanWorkoutExpandableCard.

    private func referenceDayDetails(
        _ day: TrainingPlanDay, plan: TrainingPlan
    ) -> some View {
        let workouts = day.sessions.filter { !$0.isExplicitRestDay }
        let primaryWorkout = workouts.first(where: { $0.id == selectedWorkoutID }) ??
            workouts.first
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    Text(tr("Week \((selectedWeekIndex ?? currentWeekIndex(plan)) + 1) of \(plan.weeks.count) · \(plan.title)",
                            "Uke \((selectedWeekIndex ?? currentWeekIndex(plan)) + 1) av \(plan.weeks.count) · \(plan.title)"))
                        .font(.caption)
                        .foregroundStyle(secondaryInk)
                    if let workout = primaryWorkout {
                        ZStack(alignment: .bottomLeading) {
                            Image(premiumPlanHeroArt(plan))
                                .resizable()
                                .scaledToFill()
                            .athlthBoundedFill()
                                .frame(height: 210)
                                .frame(maxWidth: .infinity)
                                .clipped()
                            LinearGradient(colors: [.clear, .black.opacity(0.86)],
                                           startPoint: .center, endPoint: .bottom)
                            VStack(alignment: .leading, spacing: 8) {
                                Text(workout.title)
                                    .font(.system(size: 26, weight: .semibold, design: .serif))
                                HStack(spacing: 5) {
                                    if let duration = ATHLTHPlannedWorkoutPresentation.duration(for: workout) {
                                        Text(duration)
                                    }
                                    Text("·")
                                    Text(workout.kind.title)
                                }
                                .font(.caption)
                                if onStartWorkout != nil &&
                                   !isPremiumPlanWorkoutCompleted(workout, plan: plan) &&
                                   !session.isPlanSessionSkipped(
                                       planID: plan.id, sessionID: workout.id
                                   ) {
                                    Button {
                                        queuedLaunchPlanID = plan.id
                                        queuedLaunchWorkout = workout
                                        showingDayDetails = false
                                    } label: {
                                        HStack {
                                            Spacer()
                                            Text(tr("Start workout", "Start økt"))
                                            Image(systemName: "arrow.right")
                                            Spacer()
                                        }
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(height: 42)
                                        .background(warmGold.gradient,
                                                    in: RoundedRectangle(cornerRadius: 12))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .foregroundStyle(.white)
                            .padding(15)
                        }
                        .frame(height: 210)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                    }

                    if workouts.isEmpty {
                        ContentUnavailableView(
                            tr("Rest day", "Hviledag"), systemImage: "leaf",
                            description: Text(tr("No workouts scheduled for today.",
                                                 "Ingen treningsøkter planlagt denne dagen."))
                        )
                    }

                    ForEach(workouts) { workout in
                        VStack(alignment: .leading, spacing: 13) {
                            HStack {
                                Image(systemName: workout.kind.systemImage)
                                    .foregroundStyle(warmGold)
                                Text(workout.title)
                                    .font(ATHLTHTrainDesign.cardTitle)
                                Spacer()
                                Menu {
                                    Button {
                                        pendingDayWorkoutEdit = WorkoutEditDestination(
                                            planID: plan.id, dayID: day.id,
                                            version: plan.version, workout: workout
                                        )
                                        showingDayDetails = false
                                    } label: {
                                        Label(tr("Edit workout", "Rediger økt"),
                                              systemImage: "pencil")
                                    }
                                    Button {
                                        beginMovingWorkout(workout, day: day, plan: plan)
                                        showingDayDetails = false
                                    } label: {
                                        Label(tr("Move workout", "Flytt økt"),
                                              systemImage: "arrow.left.arrow.right")
                                    }
                                    if session.isPlanSessionSkipped(planID: plan.id, sessionID: workout.id) {
                                        Button {
                                            session.setPlanSessionSkipped(planID: plan.id, sessionID: workout.id, skipped: false)
                                        } label: {
                                            Label(tr("Restore workout", "Gjenopprett økt"), systemImage: "arrow.uturn.backward")
                                        }
                                    } else if !isPremiumPlanWorkoutCompleted(workout, plan: plan) && workout.cancelledAt == nil {
                                        Button {
                                            session.setPlanSessionSkipped(planID: plan.id, sessionID: workout.id, skipped: true)
                                        } label: {
                                            Label(tr("Skip workout", "Hopp over økt"), systemImage: "forward.end")
                                        }
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .foregroundStyle(secondaryInk)
                                        .frame(width: 38, height: 38)
                                }
                            }
                            // Day details use the same chronological timeline
                            // as the Plan card, never the legacy phase-only list.
                            ATHLTHPlanWorkoutExpandableCard(
                                workout: workout,
                                completed: isPremiumPlanWorkoutCompleted(workout, plan: plan),
                                skipped: session.isPlanSessionSkipped(
                                    planID: plan.id, sessionID: workout.id
                                ),
                                onEditBlock: { sourceIndex, executionStepIndex in
                                    if Calendar.current.startOfDay(
                                        for: planDayDate(day.dayIndex, plan: plan)
                                    ) < Calendar.current.startOfDay(for: Date()) {
                                        preparePlanDayCopy(day, plan: plan)
                                        copyingSourceWorkoutID = workout.id
                                    } else {
                                        pendingDayWorkoutEdit = WorkoutEditDestination(
                                            planID: plan.id, dayID: day.id,
                                            version: plan.version, workout: workout,
                                            focusedBlockIndex: sourceIndex,
                                            focusedExecutionStepIndex: executionStepIndex
                                        )
                                    }
                                    showingDayDetails = false
                                }
                            )
                            Button {
                                pendingDayWorkoutEdit = WorkoutEditDestination(
                                    planID: plan.id, dayID: day.id,
                                    version: plan.version, workout: workout,
                                    quickAdd: "picker", quickPhase: .main
                                )
                                showingDayDetails = false
                            } label: {
                                Label(tr("Add block", "Legg til blokk"), systemImage: "plus")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(warmGold)
                                    .frame(maxWidth: .infinity, minHeight: 42)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(13)
                        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18))
                    }
                }
                .padding(16)
            }
            .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
            .navigationTitle(planDayDate(day.dayIndex, plan: plan)
                .formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingDayDetails = false
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                }
            }
        }
    }

    // Full plan overview with live week/day progress and no fictional metrics.
    private func referencePlanDetails(_ plan: TrainingPlan) -> some View {
        let progress = session.trainingPlanProgress(
            plan, healthWorkouts: health.workouts,
            strengthHistory: strength.workoutHistory
        )
        // Traverse scheduled sessions once instead of flattening the whole
        // plan twice and allocating intermediate arrays for both counts.
        var total = 0
        var completed = 0
        for week in plan.weeks {
            for day in week.days {
                for workout in day.sessions where !workout.isExplicitRestDay {
                    total += 1
                    if isPremiumPlanWorkoutCompleted(workout, plan: plan) {
                        completed += 1
                    }
                }
            }
        }
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ZStack(alignment: .bottomLeading) {
                        Image(premiumPlanHeroArt(plan))
                            .resizable()
                            .scaledToFill()
                            .athlthBoundedFill()
                            .frame(height: 196)
                            .frame(maxWidth: .infinity)
                            .clipped()
                        LinearGradient(colors: [.clear, .black.opacity(0.81)],
                                       startPoint: .center, endPoint: .bottom)
                        VStack(alignment: .leading, spacing: 9) {
                            Text(session.activePlan?.id == plan.id ?
                                 tr("Active plan", "Aktiv plan") :
                                 tr("Saved plan", "Lagret plan"))
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .foregroundStyle(graphite)
                                .background(ATHLTHTrainDesign.paleGold,
                                            in: Capsule())
                            Spacer()
                            Text(plan.title)
                                .font(.system(size: 26, weight: .semibold, design: .serif))
                                .foregroundStyle(.white)
                            Text(tr("Your structure, your progress.",
                                    "Din struktur og din progresjon."))
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.89))
                        }
                        .padding(14)
                    }
                    .frame(height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    VStack(spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(plan.weeks.count) " + tr("weeks", "uker"))
                            Text("·").foregroundStyle(secondaryInk)
                            Text("\(total) " + tr("workouts", "økter"))
                            Spacer(minLength: 4)
                            Text("\(Int((min(max(progress.completionFraction, 0), 1) * 100).rounded())) %")
                                .foregroundStyle(warmGold)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(graphite)
                        ProgressView(value: min(max(progress.completionFraction, 0), 1))
                            .tint(warmGold)
                        HStack {
                            Text("\(completed)/\(total) " + tr("completed", "fullført"))
                            Spacer()
                            Text(tr("Total progress", "Total fremdrift"))
                        }
                        .font(.caption2)
                        .foregroundStyle(secondaryInk)
                    }
                    .padding(13)
                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 16))
                    HStack(spacing: 2) {
                        ForEach(0..<4, id: \.self) { index in
                            let title = [
                                tr("Overview", "Oversikt"),
                                tr("Weeks", "Uker"),
                                tr("Workouts", "Økter"),
                                tr("Statistics", "Statistikk")
                            ][index]
                            Button { planDetailTab = index } label: {
                                Text(title)
                                    .font(.system(size: 11,
                                                  weight: planDetailTab == index ? .semibold : .regular))
                                    .foregroundStyle(graphite)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .frame(maxWidth: .infinity, minHeight: 35)
                                    .background(planDetailTab == index ? ATHLTHPlanDesign.surface : .clear,
                                                in: RoundedRectangle(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(planDetailTab == index ? .isSelected : [])
                        }
                    }
                    .padding(3)
                    .background(soft, in: RoundedRectangle(cornerRadius: 13))
                    if planDetailTab == 1 {
                        ForEach(Array(plan.weeks.enumerated()), id: \.element.id) { item in
                            referencePlanWeekDetail(item.element, index: item.offset, plan: plan)
                        }
                    } else if planDetailTab == 2 {
                        planWorkoutLibrary(plan)
                    } else {
                        VStack(alignment: .leading, spacing: 13) {
                            Text(planDetailTab == 3 ?
                                 tr("Progress based on completed workouts",
                                    "Fremdrift basert på fullførte økter") :
                                 tr("Your plan at a glance", "Planen din i korte trekk"))
                                .font(ATHLTHTrainDesign.metricValue)
                            Text(tr("\(completed) of \(total) workouts completed across \(plan.weeks.count) weeks.",
                                    "\(completed) av \(total) økter fullført over \(plan.weeks.count) uker."))
                                .font(.subheadline)
                                .foregroundStyle(secondaryInk)
                            ForEach(Array(plan.weeks.enumerated()), id: \.element.id) { item in
                                referencePlanWeekDetail(item.element, index: item.offset, plan: plan)
                            }
                        }
                    }
                }
                .padding(15)
            }
            .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
            .navigationTitle(plan.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showingPlanDetails = false } label: {
                        Image(systemName: "chevron.left")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingPlanDetails = false
                        showingMyPlans = true
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                }
            }
        }
    }

    // A compact workout library, grouped by week instead of repeating
    // the week number on every workout card.
    private func planWorkoutLibrary(_ plan: TrainingPlan) -> some View {
        ATHLTHPlanWorkoutLibrary(
            plan: plan,
            weekday: { weekday($0, plan: plan) },
            isCompleted: { isPremiumPlanWorkoutCompleted($0, plan: plan) },
            onSelectWorkout: { weekIndex, dayID, workoutID in
                selectPremiumPlanWeek(weekIndex)
                selectedDayID = dayID
                selectedWorkoutID = workoutID
                showingPlanDetails = false
            }
        )
    }

    private func referencePlanWeekDetail(
        _ week: TrainingPlanWeek, index: Int, plan: TrainingPlan
    ) -> some View {
        let all = week.days.flatMap(\.sessions).filter { !$0.isExplicitRestDay }
        let done = all.filter { isPremiumPlanWorkoutCompleted($0, plan: plan) }.count
        return VStack(alignment: .leading, spacing: 9) {
            Button {
                selectPremiumPlanWeek(index)
                showingPlanDetails = false
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: done == all.count && !all.isEmpty ?
                          "checkmark.circle.fill" : "circle.dotted")
                        .foregroundStyle(done == all.count && !all.isEmpty ?
                                         Color.green : warmGold)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Week \(index + 1)", "Uke \(index + 1)"))
                            .font(.system(size: 15, weight: .semibold, design: .serif))
                        Text("\(done)/\(all.count) " + tr("workouts", "økter"))
                            .font(.caption2)
                            .foregroundStyle(secondaryInk)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(warmGold)
                }
            }
            .buttonStyle(.plain)
            if planDetailTab == 1 || planDetailTab == 0 {
                ForEach(week.days.sorted(by: { $0.dayIndex < $1.dayIndex })) { day in
                    Button {
                        selectPremiumPlanWeek(index)
                        selectedDayID = day.id
                        showingPlanDetails = false
                    } label: {
                        HStack(spacing: 10) {
                            Text(weekday(day.dayIndex, plan: plan))
                                .font(.system(size: 10))
                                .frame(width: 27, alignment: .leading)
                            Image(systemName: day.sessions.first(where: { !$0.isExplicitRestDay })?
                                  .kind.systemImage ?? "leaf")
                                .foregroundStyle(warmGold)
                                .frame(width: 21)
                            Text(day.sessions.first(where: { !$0.isExplicitRestDay })?.title ??
                                 tr("Rest", "Hvile"))
                                .font(.system(size: 12))
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                        }
                        .foregroundStyle(graphite)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(line.opacity(0.6))
                }
            }
        }
        .padding(13)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 16))
    }

        // Personal plan collection. Status comes from the real plan library and
    // draft store; the legacy manager remains available for lifecycle actions.
    private var referenceMyPlansSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    HStack(spacing: 6) {
                        ForEach(0..<4, id: \.self) { index in
                            let title = [
                                tr("Active", "Aktiv"),
                                tr("Drafts", "Utkast"),
                                tr("Saved", "Lagrede"),
                                tr("Archive", "Arkiv")
                            ][index]
                            Button { myPlansTab = index } label: {
                                Text(title)
                                    .font(.system(size: 11,
                                                  weight: index == myPlansTab ? .semibold : .medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .foregroundStyle(index == myPlansTab ? Color.white : graphite)
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(index == myPlansTab ? warmGold : ATHLTHPlanDesign.surface,
                                                in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(index == myPlansTab ? .isSelected : [])
                        }
                    }
                    .padding(4)
                    .background(soft, in: RoundedRectangle(cornerRadius: 16))

                    if myPlansTab == 0 {
                        if let active = session.activePlan {
                            Button {
                                focusedPlanID = active.id
                                browsingMyPlans = false
                                selectedWeekIndex = nil
                                showingMyPlans = false
                            } label: {
                                ZStack(alignment: .bottomLeading) {
                                    Image(premiumPlanHeroArt(active))
                                        .resizable()
                                        .scaledToFill()
                            .athlthBoundedFill()
                                        .frame(height: 180)
                                        .frame(maxWidth: .infinity)
                                        .clipped()
                                    LinearGradient(colors: [.clear, .black.opacity(0.87)],
                                                   startPoint: .center, endPoint: .bottom)
                                    VStack(alignment: .leading, spacing: 7) {
                                        Text(tr("Active plan", "Aktiv plan"))
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(graphite)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(ATHLTHTrainDesign.paleGold,
                                                        in: Capsule())
                                        Spacer(minLength: 0)
                                        Text(active.title)
                                            .font(.system(size: 24, weight: .semibold, design: .serif))
                                            .foregroundStyle(.white)
                                        Text(tr("\(active.weeks.count) weeks",
                                                "\(active.weeks.count) uker"))
                                            .font(.caption)
                                            .foregroundStyle(.white.opacity(0.85))
                                    }
                                    .padding(14)
                                }
                                .frame(height: 180)
                                .clipShape(RoundedRectangle(cornerRadius: 18))
                            }
                            .buttonStyle(.plain)

                            VStack(spacing: 0) {
                                referenceManagementAction(
                                    tr("See entire plan", "Se hele planen"),
                                    symbol: "calendar") {
                                        focusedPlanID = active.id
                                        planDetailTab = 1
                                        pendingPlanDetailsFromLibrary = true
                                        showingMyPlans = false
                                    }
                                referenceManagementAction(
                                    tr("Edit plan", "Rediger plan"),
                                    symbol: "pencil") {
                                        pendingPlanMetadataEdit = active
                                        showingMyPlans = false
                                    }
                                referenceManagementAction(
                                    tr("Pause plan", "Sett planen på pause"),
                                    symbol: "pause.circle") {
                                        if session.pauseTrainingPlan(active.id) {
                                            focusedPlanID = nil
                                            showingMyPlans = false
                                        }
                                    }
                                referenceManagementAction(
                                    tr("Deactivate plan", "Deaktiver planen"),
                                    symbol: "stop.circle") {
                                        if session.deactivateTrainingPlan(active.id) {
                                            focusedPlanID = nil
                                            showingMyPlans = false
                                        }
                                    }
                                referenceManagementAction(
                                    tr("Change active plan", "Bytt aktiv plan"),
                                    symbol: "arrow.left.arrow.right") {
                                        showingOriginalPlanManager = true
                                    }
                            }
                            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 16))
                        } else {
                            referencePlanCollectionEmpty(
                                tr("No active plan", "Ingen aktiv plan"),
                                tr("Choose a saved plan or build your first one.",
                                   "Velg en lagret plan eller opprett din første.")
                            )
                        }
                    } else if myPlansTab == 1 {
                        if unfinishedPlanDrafts.isEmpty {
                            referencePlanCollectionEmpty(
                                tr("No drafts", "Ingen utkast"),
                                tr("Unfinished plans appear here.",
                                   "Uferdige planer vises her.")
                            )
                        } else {
                            ForEach(unfinishedPlanDrafts) { draft in
                                continuePlanDraftCard(draft)
                            }
                        }
                    } else {
                        let items = session.trainingPlans.filter { item in
                            if myPlansTab == 3 { return planLibraryPriority(item) == 3 }
                            return item.id != session.activePlan?.id &&
                                   planLibraryPriority(item) != 3
                        }
                        if items.isEmpty {
                            referencePlanCollectionEmpty(
                                tr("No plans here yet", "Ingen planer her ennå"),
                                tr("Your programs will be stored here.",
                                   "Treningsplanene dine blir lagret her.")
                            )
                        } else {
                            ForEach(items) { item in
                                Button {
                                    focusedPlanID = item.id
                                    browsingMyPlans = false
                                    selectedWeekIndex = nil
                                    showingMyPlans = false
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(premiumPlanHeroArt(item))
                                            .resizable()
                                            .scaledToFill()
                            .athlthBoundedFill()
                                            .frame(width: 71, height: 66)
                                            .clipped()
                                            .clipShape(RoundedRectangle(cornerRadius: 12))
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text(item.title)
                                                .font(.system(size: 16,
                                                              weight: .semibold,
                                                              design: .serif))
                                            Text(tr("\(item.weeks.count) weeks",
                                                    "\(item.weeks.count) uker")
                                                 + " · " + planLibraryStatus(item))
                                                .font(.caption2)
                                                .foregroundStyle(secondaryInk)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .foregroundStyle(warmGold)
                                    }
                                    .foregroundStyle(graphite)
                                    .padding(9)
                                    .background(ATHLTHPlanDesign.surface,
                                                in: RoundedRectangle(cornerRadius: 15))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Button {
                        showingOriginalPlanManager = true
                    } label: {
                        Label(tr("Manage plans", "Administrer planer"),
                              systemImage: "slider.horizontal.3")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 45)
                    }
                    .buttonStyle(.bordered)
                }
                .padding(15)
            }
            .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
            .navigationTitle(tr("My plans", "Mine planer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingMyPlans = false
                    } label: {
                        Image(systemName: "xmark")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        pendingNewPlanFromLibrary = true
                        showingMyPlans = false
                    } label: {
                        Image(systemName: "plus")
                            .foregroundStyle(warmGold)
                    }
                }
            }
            .sheet(isPresented: $showingOriginalPlanManager) {
                MyTrainingPlansLibraryView()
            }
        }
    }

    private func referenceManagementAction(
        _ title: String, symbol: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(warmGold)
                    .frame(width: 23)
                Text(title)
                    .font(.subheadline)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(secondaryInk)
            }
            .foregroundStyle(graphite)
            .padding(.horizontal, 15)
            .frame(minHeight: 50)
        }
        .buttonStyle(.plain)
    }

    private func referencePlanCollectionEmpty(
        _ title: String, _ explanation: String
    ) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "calendar")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(warmGold)
            Text(title)
                .font(ATHLTHTrainDesign.metricValue)
            Text(explanation)
                .font(.subheadline)
                .foregroundStyle(secondaryInk)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 160)
        .padding(ATHLTHTrainDesign.cardPadding)
        .athlthTrainEditorialCard()
    }

    // Compact seven-day navigator from the approved Plan reference.
    // Selects an existing day without creating another planning model.
    private func premiumWeekDayStrip(
        _ week: TrainingPlanWeek, plan: TrainingPlan
    ) -> some View {
        HStack(spacing: 4) {
            ForEach(week.days.sorted(by: { $0.dayIndex < $1.dayIndex })) { day in
                let date = planDayDate(day.dayIndex, plan: plan)
                let selected = premiumSelectedDay(in: week, plan: plan)?.id == day.id
                let count = day.sessions.filter { !$0.isExplicitRestDay }.count
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        selectedDayID = day.id
                        selectedWorkoutID = nil
                        selectedDetailSection = .structure
                    }
                } label: {
                    VStack(spacing: 6) {
                        Text(weekday(day.dayIndex, plan: plan))
                            .font(.system(size: 10, weight: .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(date.formatted(.dateTime.day()))
                            .font(.system(size: 16, weight: .semibold, design: .serif))
                            .monospacedDigit()
                        Circle()
                            .fill(count > 0
                                ? (selected ? Color.white : warmGold)
                                : (selected ? Color.white.opacity(0.55) : line))
                            .frame(width: 5, height: 5)
                    }
                    .foregroundStyle(selected ? Color.white : graphite)
                    .frame(maxWidth: .infinity, minHeight: 67)
                    .background(
                        selected ? warmGold : ATHLTHPlanDesign.surface,
                        in: RoundedRectangle(cornerRadius: 12)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(selected ? Color.clear : line.opacity(0.55), lineWidth: 0.7)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    date.formatted(date: .complete, time: .omitted) +
                    " · \(count) " + tr("workouts", "økter")
                )
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(5)
        .background(soft, in: RoundedRectangle(cornerRadius: 17))
    }

    private var programSheets: some View {
        AnyView(planContent)
        .sheet(isPresented: $showingDeletePlanDraftConfirmation) {
            ATHLTHDiscardDraftSheet(
                kind: .savedTrainingPlanDraft,
                onKeepEditing: {
                    showingDeletePlanDraftConfirmation = false
                    draftPendingDeletionID = nil
                    planDraftDeletionError = nil
                },
                onSaveDraftAndClose: nil,
                onDiscard: {
                    if unfinishedDraftStore.deleteDraft(
                        userID: session.profile.userID,
                        draftID: draftPendingDeletionID
                    ) {
                        refreshUnfinishedPlanDraft()
                        planDraftDeletionError = nil
                        draftPendingDeletionID = nil
                        showingDeletePlanDraftConfirmation = false
                    } else {
                        planDraftDeletionError = tr(
                            "The draft could not be deleted. Please try again.",
                            "Utkastet kunne ikke slettes. Prøv på nytt."
                        )
                        refreshUnfinishedPlanDraft()
                    }
                },
                errorMessage: planDraftDeletionError
            )
        }
        .sheet(isPresented: $showingCreation.keepingPresentedWhenInactive(scenePhase), onDismiss: {
            if let planID = pendingCreatedPlanID {
                focusedPlanID = planID
                browsingMyPlans = false
                selectedWeekIndex = 0
                pendingCreatedPlanID = nil
            }
        }) {
            ATHLTHTrainProgramComposerView(
                resumesDraftOnAppear: creationResumesDraft,
                draftID: creationDraftID
            ) { planID in
                pendingCreatedPlanID = planID
            }
        }
        .sheet(isPresented: $showingMyPlans, onDismiss: {
            if pendingPlanDetailsFromLibrary {
                pendingPlanDetailsFromLibrary = false
                showingPlanDetails = true
            } else if let item = pendingPlanMetadataEdit {
                pendingPlanMetadataEdit = nil
                editingPlan = item
            } else if pendingNewPlanFromLibrary {
                pendingNewPlanFromLibrary = false
                beginNewPlanCreation()
            }
        }) {
            referenceMyPlansSheet
        }
        .sheet(isPresented: $showingAICreation.keepingPresentedWhenInactive(scenePhase), onDismiss: {
            if let planID = pendingCreatedPlanID {
                focusedPlanID = planID
                browsingMyPlans = false
                selectedWeekIndex = 0
                selectedDayID = nil
                pendingCreatedPlanID = nil
            }
        }) {
            AIProgramBuilderView(
                mode: .generate,
                onProgramCreatedPlanID: { planID in
                    pendingCreatedPlanID = planID
                }
            )
        }
        .sheet(isPresented: $showingPlanDetails) {
            if let plan {
                referencePlanDetails(plan)
            }
        }
        .sheet(isPresented: $showingDayDetails, onDismiss: {
            if let destination = pendingDayWorkoutEdit {
                pendingDayWorkoutEdit = nil
                editingWorkout = destination
            }
            if let planID = queuedLaunchPlanID,
               let workout = queuedLaunchWorkout {
                queuedLaunchPlanID = nil
                queuedLaunchWorkout = nil
                if let fresh = session.trainingPlan(withID: planID)?
                    .weeks.flatMap(\.days).flatMap(\.sessions)
                    .first(where: { $0.id == workout.id }),
                   !session.isPlanSessionSkipped(
                       planID: planID, sessionID: fresh.id
                   ),
                   !session.isPlanSessionCompleted(
                       planID: planID, sessionID: fresh.id,
                       healthWorkouts: health.workouts,
                       strengthHistory: strength.workoutHistory
                   ) {
                    onStartWorkout?(planID, fresh)
                }
            }
        }) {
            if let plan, let selectedWeek,
               let day = premiumSelectedDay(in: selectedWeek, plan: plan) {
                referenceDayDetails(day, plan: plan)
            }
        }
        .sheet(isPresented: $showingWorkoutLibrary) {
            NavigationStack {
                ScrollView {
                    ATHLTHTrainLibraryPremiumView(
                        onOpenPlan: { showingWorkoutLibrary = false },
                        onOpenSelectedPlan: { planID in
                            focusedPlanID = planID
                            browsingMyPlans = false
                            selectedWeekIndex = nil
                            selectedDayID = nil
                            selectedWorkoutID = nil
                            showingWorkoutLibrary = false
                        },
                        startWithWorkouts: true
                    )
                    .padding(16)
                }
                .background(ATHLTHPlanDesign.warmCanvas.ignoresSafeArea())
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Close", "Lukk")) {
                            showingWorkoutLibrary = false
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingCopyDay) {
            if let plan, let copyingSourceDayID {
                planCopyDaySheet(plan: plan, sourceDayID: copyingSourceDayID)
            }
        }
        .alert(tr("Copy workout", "Kopier økt"),
               isPresented: Binding(
                   get: { copyFeedback != nil },
                   set: { if !$0 { copyFeedback = nil } }
               )) {
            Button("OK") { copyFeedback = nil }
        } message: {
            Text(copyFeedback ?? "")
        }
        .sheet(isPresented: $showingTemplates) {
            TrainingPlanLibrarySheet(onOpenSavedPlan: { planID in
                focusedPlanID = planID
                browsingMyPlans = false
                selectedWeekIndex = nil
                selectedDayID = nil
                selectedWorkoutID = nil
                showingTemplates = false
            })
        }
        .sheet(isPresented: $showingFavoritePlans) {
            TrainingPlanLibrarySheet(favoritePlansOnly: true)
        }
        .sheet(isPresented: $showingProgress) {
            if let plan {
                TrainingPlanProgressDetailView(planID: plan.id)
            }
        }
    }

    private var insightsSheets: some View {
        AnyView(programSheets)
        .sheet(isPresented: $showingGoals) {
            if let plan {
                ATHLTHTrainGoalHubView(planID: plan.id)
            }
        }
        .sheet(isPresented: $showingCoach) {
            if let plan {
                ATHLTHTrainProgressionCoachView(planID: plan.id)
            }
        }
        .sheet(isPresented: $showingRecoveryAdvice) {
            if let plan {
                ATHLTHTrainRecoveryAdviceView(planID: plan.id)
            }
        }
    }

    private var editingSheets: some View {
        AnyView(insightsSheets)
        .athlthStudioEditor(isPresented: $showingEditor, useFullScreen: studioFullscreenEditing) {
            if let plan {
                ATHLTHTrainWeekBuilderView(
                    planID: plan.id,
                    initialWeekIndex: selectedWeekIndex ?? currentWeekIndex(plan),
                    initialDayID: selectedDayID ??
                        selectedWeek.flatMap { premiumSelectedDay(in: $0, plan: plan)?.id }
                )
            }
        }
        .sheet(item: $editingPlan) { item in
            PlanMetadataEditorView(plan: item)
        }
        .sheet(item: $openingWorkout, onDismiss: {
            // Start only after dismissing details so iOS does not try to
            // present two workout sheets at the same time.
            if let launchPlanID = queuedLaunchPlanID,
               let launchWorkout = queuedLaunchWorkout {
                queuedLaunchPlanID = nil
                queuedLaunchWorkout = nil
                // Resolve the current record again after the detail sheet
                // closes. A plan may have changed while the sheet was open.
                if let sourcePlan = session.trainingPlan(withID: launchPlanID),
                   let current = sourcePlan.weeks
                        .flatMap(\.days).flatMap(\.sessions)
                        .first(where: { $0.id == launchWorkout.id }),
                   !session.isPlanSessionSkipped(
                        planID: launchPlanID, sessionID: current.id
                   ),
                   !session.isPlanSessionCompleted(
                        planID: launchPlanID,
                        sessionID: current.id,
                        healthWorkouts: health.workouts,
                        strengthHistory: strength.workoutHistory
                   ) {
                    onStartWorkout?(launchPlanID, current)
                }
            }
        }) { destination in
            let workout = destination.workout
            if let plan = session.trainingPlan(withID: destination.planID),
               let dayID = workoutDayID(workout, plan: plan) {
                if advanced {
                    ATHLTHTrainWorkoutBuilderView(
                        planID: plan.id,
                        dayID: dayID,
                        expectedPlanVersion: plan.version,
                        existingWorkout: workout
                    )
                } else {
                    PlannedWorkoutDetailView(
                        planID: plan.id,
                        workout: workout,
                        isHealthCompleted: session.isPlanSessionCompleted(
                            planID: plan.id,
                            sessionID: workout.id,
                            healthWorkouts: health.workouts,
                            strengthHistory: strength.workoutHistory
                        ),
                        simplePresentation: true
                        // The Plan tab is for reading and editing. Starting a
                        // session remains a deliberate action from I dag.
                    )
                }
            } else {
                VStack(spacing: 12) {
                    Text(tr("This workout is no longer in the plan.", "Denne økten finnes ikke lenger i planen."))
                        .font(.headline)
                    Button(tr("Close", "Lukk")) { openingWorkout = nil }
                        .buttonStyle(.borderedProminent)
                }
                .padding(24)
            }
        }
        .confirmationDialog(
            tr("Remove planned workout?", "Fjerne planlagt økt?"),
            isPresented: Binding(
                get: { deletingWorkout != nil },
                set: { if !$0 { clearPendingDeletion() } }
            ),
            titleVisibility: .visible
        ) {
            Button(tr("Remove workout", "Fjern økten"), role: .destructive) {
                if let workout = deletingWorkout,
                   let planID = deletingPlanID,
                   let dayID = deletingDayID,
                   let version = deletingPlanVersion {
                    let removed = session.removePlanStudioWorkout(
                        planID: planID,
                        workoutID: workout.id,
                        dayID: dayID,
                        expectedVersion: version,
                        healthWorkouts: health.workouts,
                        strengthHistory: strength.workoutHistory
                    )
                    if !removed {
                        deleteError = tr(
                            "The workout could not be removed. The plan may have changed.",
                            "Økten kunne ikke fjernes. Planen kan ha blitt endret."
                        )
                    }
                }
                clearPendingDeletion()
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {
                clearPendingDeletion()
            }
        } message: {
            Text(tr(
                "Only the planned workout is removed. Recorded training history is not deleted.",
                "Bare den planlagte økten fjernes. Registrert treningshistorikk slettes ikke."
            ))
        }
        .alert(
            tr("Could not remove workout", "Kunne ikke fjerne økten"),
            isPresented: Binding(
                get: { deleteError != nil },
                set: { if !$0 { deleteError = nil } }
            )
        ) {
            Button("OK") { deleteError = nil }
        } message: {
            Text(deleteError ?? "")
        }
        .sheet(item: $movingWorkout, onDismiss: {
            movingPlanID = nil
            movingPlanVersion = nil
        }) { workout in
            if let movingPlanID,
               let plan = session.trainingPlan(withID: movingPlanID) {
                ATHLTHTrainMoveWorkoutSheet(
                    plan: plan,
                    workout: workout,
                    expectedVersion: movingPlanVersion ?? -1,
                    initialDate: moveTargetDate,
                    advanced: advanced,
                    onSaved: { targetDate in
                        if let start = plan.startDate {
                            let days = Calendar.current.dateComponents(
                                [.day],
                                from: Calendar.current.startOfDay(for: start),
                                to: Calendar.current.startOfDay(for: targetDate)
                            ).day ?? 0
                            selectedWeekIndex = max(0, days / 7)
                            selectedDayID = nil
                        }
                        movingWorkout = nil
                    },
                    onCancel: { movingWorkout = nil }
                )
            } else {
                ContentUnavailableView(
                    tr("Plan unavailable", "Planen er utilgjengelig"),
                    systemImage: "calendar.badge.exclamationmark"
                )
            }
        }
        .sheet(isPresented: $showingAIHelp.keepingPresentedWhenInactive(scenePhase)) {
            CoachPlanAdaptationView(initialNotes: coachRequestNotes, planID: coachRequestPlanID ?? plan?.id,
                workoutID: coachRequestWorkoutID)
        }
        .sheet(item: $editingBlock.keepingPresentedItemWhenInactive(scenePhase)) { item in
            ATHLTHTrainBlockEditorView(planID: item.planID, weekCount: item.weekCount,
                existingBlock: item.block, startingWeek: item.startingWeek)
        }
        .athlthStudioEditor(item: $editingWorkout, useFullScreen: studioFullscreenEditing) { destination in
            ATHLTHTrainWorkoutBuilderView(
                planID: destination.planID,
                dayID: destination.dayID,
                expectedPlanVersion: destination.version,
                existingWorkout: destination.workout,
                initialQuickAdd: destination.quickAdd,
                initialPhase: destination.quickPhase,
                initialFocusedBlockIndex: destination.focusedBlockIndex,
                initialFocusedExecutionStepIndex: destination.focusedExecutionStepIndex
            )
        }
        .sheet(item: $editingTrainingPlaceWorkout) { destination in
            ATHLTHPlanTrainingPlacePicker(initial: destination.workout.plannedTrainingPlace) { place in
                guard let day = session.trainingPlan(withID: destination.planID)?
                    .weeks.flatMap(\.days)
                    .first(where: { $0.sessions.contains {
                        $0.id == destination.workout.id
                    } }) else { return }
                // A place is selected for the DATE. Keep every unfinished
                // workout on that day aligned without rewriting workout history.
                for workout in day.sessions {
                    guard !session.isPlanSessionSkipped(
                            planID: destination.planID, sessionID: workout.id),
                          !session.isPlanSessionCompleted(
                            planID: destination.planID, sessionID: workout.id,
                            healthWorkouts: health.workouts,
                            strengthHistory: strength.workoutHistory)
                    else { continue }
                    var updated = workout
                    updated.plannedTrainingPlace = place
                    session.updateSession(updated, inPlan: destination.planID)
                }
                editingTrainingPlaceWorkout = nil
            }
        }
        .confirmationDialog(
            trainingPlanPendingDeletion.map {
                tr("Delete \($0.title)?", "Slette \($0.title)?")
            } ?? tr("Delete training plan?", "Slette treningsplan?"),
            isPresented: Binding(
                get: { trainingPlanPendingDeletion != nil },
                set: { if !$0 { trainingPlanPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(tr("Delete training plan", "Slett treningsplan"), role: .destructive) {
                guard let selected = trainingPlanPendingDeletion else { return }
                trainingPlanPendingDeletion = nil
                // Resolve again to avoid deleting a plan removed elsewhere.
                guard session.trainingPlan(withID: selected.id) != nil else { return }
                goalStore.setLinkedPlan(selected.id, goalIDs: [])
                session.deleteTrainingPlan(selected.id)
                focusedPlanID = nil
                selectedWeekIndex = nil
                selectedDayID = nil
                if let currentPlan = plan {
                }
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {
                trainingPlanPendingDeletion = nil
            }
        } message: {
            Text(tr(
                "The training plan and its remaining schedule will be permanently deleted. Recorded workout history is kept.",
                "Treningsplanen og de gjenstående planlagte øktene slettes permanent. Registrerte treningsøkter i historikken beholdes."
            ))
        }
        .confirmationDialog(
            trainingPlanPendingActivation.map {
                tr("Activate \($0.title) today?", "Aktivere \($0.title) i dag?")
            } ?? tr("Activate training plan?", "Aktivere treningsplan?"),
            isPresented: Binding(
                get: { trainingPlanPendingActivation != nil },
                set: { if !$0 { trainingPlanPendingActivation = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(tr("Activate today", "Aktiver i dag")) {
                guard let selected = trainingPlanPendingActivation else { return }
                trainingPlanPendingActivation = nil
                activatePlanFromLibrary(selected)
            }
            Button(tr("Cancel", "Avbryt"), role: .cancel) {
                trainingPlanPendingActivation = nil
            }
        } message: {
            Text(tr(
                "The plan's start date will be moved to today. Its workouts and weeks are kept.",
                "Planens startdato flyttes til i dag. Øktene og ukene beholdes."
            ))
        }
        .alert(
            tr("Could not change plan", "Kunne ikke endre planen"),
            isPresented: Binding(
                get: { planManagementError != nil },
                set: { if !$0 { planManagementError = nil } }
            )
        ) {
            Button("OK") { planManagementError = nil }
        } message: {
            Text(planManagementError ?? "")
        }
    }

    private func clearPendingDeletion() {
        deletingWorkout = nil
        deletingPlanID = nil
        deletingDayID = nil
        deletingPlanVersion = nil
    }

    private func workoutDayID(_ workout: PlannedSession, plan: TrainingPlan) -> UUID? {
        for week in plan.weeks {
            for day in week.days where day.sessions.contains(where: { $0.id == workout.id }) {
                return day.id
            }
        }
        return nil
    }

    private func beginNewPlanCreation() {
        planDraftDeletionError = nil
        creationDraftID = UUID()
        creationResumesDraft = false
        showingCreation = true
    }

    private func openDraft(_ checkpoint: ATHLTHPlanDraftRecord) {
        creationDraftID = checkpoint.draftID
        creationResumesDraft = true
        showingCreation = true
    }

    private func refreshUnfinishedPlanDraft() {
        unfinishedPlanDrafts = unfinishedDraftStore.records(
            userID: session.profile.userID
        ).filter { $0.draft.stage != "mode" }
    }

    private func draftLocation(_ draft: ATHLTHPlanCreationDraft) -> String {
        switch draft.stage {
        case "week":
            if draft.planningApproach == "guided", let cursor = draft.guidedDayCursor {
                let week = min(cursor / 7 + 1, draft.weekCount)
                let day = cursor % 7 + 1
                return tr("Week \(week) · day \(day)", "Uke \(week) · dag \(day)")
            }
            return tr("Week \((draft.selectedPlanWeekIndex ?? 0) + 1)",
                      "Uke \((draft.selectedPlanWeekIndex ?? 0) + 1)")
        case "profile": return tr("Goals and needs", "Mål og behov")
        case "review": return tr("Review plan", "Oppsummering")
        case "basics": return tr("Plan basics", "Grunninfo")
        default: return tr("Planning in progress", "Påbegynt planlegging")
        }
    }

    private func continuePlanDraftCard(_ checkpoint: ATHLTHPlanDraftRecord) -> some View {
        let draft = checkpoint.draft
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .frame(width: 46, height: 46)
                    .background(ATHLTHPlanDesign.selectedSurface,
                                in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text(draft.title)
                        .font(ATHLTHTrainDesign.sectionTitle)
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(draftLocation(draft) + " · " +
                         draft.savedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer(minLength: 0)
                Button {
                    activeDraftMenuID = checkpoint.draftID
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Draft options", "Valg for utkast"))
                .accessibilityHint(tr(
                    "Continue, start a new plan or delete this draft",
                    "Fortsett, start en ny plan eller slett utkastet"
                ))
                .popover(
                    isPresented: Binding(
                        get: { activeDraftMenuID == checkpoint.draftID },
                        set: { shown in
                            if !shown && activeDraftMenuID == checkpoint.draftID {
                                activeDraftMenuID = nil
                            }
                        }
                    ),
                    attachmentAnchor: .rect(.bounds),
                    arrowEdge: .bottom
                ) {
                    ATHLTHPlanDraftActionsPopover(
                        onContinue: {
                            activeDraftMenuID = nil
                            openDraft(checkpoint)
                        },
                        onStartNew: {
                            activeDraftMenuID = nil
                            beginNewPlanCreation()
                        },
                        onDelete: {
                            activeDraftMenuID = nil
                            draftPendingDeletionID = checkpoint.draftID
                            showingDeletePlanDraftConfirmation = true
                        }
                    )
                    .presentationCompactAdaptation(.popover)
                    .presentationBackground(.clear)
                }
            }

            if let planDraftDeletionError {
                Label(planDraftDeletionError, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityAddTraits(.isStaticText)
            }

            Button {
                openDraft(checkpoint)
            } label: {
                HStack {
                    Label(tr("Resume my plan", "Fortsett på planen"), systemImage: "arrow.uturn.forward")
                    Spacer()
                    Image(systemName: "arrow.right")
                }
            }
            .buttonStyle(ATHLTHTrainPrimaryButtonStyle())
            .accessibilityHint(tr(
                "Opens your unfinished plan at the last editing position.",
                "Åpner utkastet der du avsluttet redigeringen."
            ))

            Label(tr("Saved on this iPhone", "Utkast lagret på iPhone"),
                  systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .padding(20)
        .athlthTrainPaper()
    }

    private func planLibraryPriority(_ item: TrainingPlan) -> Int {
        if item.id == session.activePlan?.id { return 0 }
        guard let start = item.startDate else { return 2 }
        let today = Calendar.current.startOfDay(for: Date())
        let planStart = Calendar.current.startOfDay(for: start)
        if planStart > today { return 1 }
        let endExclusive = Calendar.current.date(
            byAdding: .day, value: max(item.weeks.count * 7, 0),
            to: planStart
        ) ?? planStart
        return endExclusive <= today ? 3 : 2
    }

    private func planLibraryStatus(_ item: TrainingPlan) -> String {
        if session.isTrainingPlanPaused(item.id) {
            return tr("Paused", "På pause")
        }
        if session.isTrainingPlanDeactivated(item.id) {
            return tr("Deactivated", "Deaktivert")
        }
        switch planLibraryPriority(item) {
        case 0: return tr("Active", "Aktiv")
        case 1: return tr("Upcoming", "Kommende")
        case 3: return tr("Previous", "Tidligere")
        default: return tr("Saved", "Lagret")
        }
    }

    private func activatePlanFromLibrary(_ selected: TrainingPlan) {
        // Activation is explicit: bring the selected program's first week
        // to today. Saved workout structure and history are preserved.
        guard let item = session.trainingPlan(withID: selected.id) else { return }
        let today = Calendar.current.startOfDay(for: Date())
        if let conflict = session.trainingPlanConflict(
            startDate: today,
            weekCount: max(item.weeks.count, 1),
            excludingPlanID: item.id
        ) {
            planManagementError = tr(
                "Deactivate \(conflict.title) first, or choose dates that do not overlap.",
                "Deaktiver \(conflict.title) først, eller velg datoer som ikke overlapper."
            )
            return
        }
        guard session.updateTrainingPlan(
            planID: item.id,
            title: item.title,
            summary: item.summary,
            visibility: item.visibility,
            tags: item.tags,
            startDate: today,
            weekCount: max(item.weeks.count, 1)
        ) else {
            planManagementError = tr(
                "The plan could not be activated. Check its dates.",
                "Planen kunne ikke aktiveres. Kontroller datoene."
            )
            return
        }
        if session.isTrainingPlanPaused(item.id) ||
           session.isTrainingPlanDeactivated(item.id) {
            guard session.resumeTrainingPlan(item.id) else {
                planManagementError = tr(
                    "The plan could not be reactivated.",
                    "Planen kunne ikke reaktiveres."
                )
                return
            }
        }
        session.refreshActivePlanForToday()
        focusedPlanID = item.id
        browsingMyPlans = false
        selectedWeekIndex = nil
        selectedDayID = nil
    }

    private var savedPlansOverview: some View {
        let plans = session.trainingPlans.sorted { lhs, rhs in
            let firstPriority = planLibraryPriority(lhs)
            let secondPriority = planLibraryPriority(rhs)
            if firstPriority != secondPriority { return firstPriority < secondPriority }
            if firstPriority == 1 {
                return (lhs.startDate ?? .distantFuture) <
                    (rhs.startDate ?? .distantFuture)
            }
            return (lhs.startDate ?? lhs.createdAt) >
                (rhs.startDate ?? rhs.createdAt)
        }
        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Text(tr("My training plans", "Mine treningsplaner"))
                    .font(.system(size: 23, weight: .regular, design: .serif))
                    .lineLimit(2)
                    .minimumScaleFactor(0.82)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(plans.count) " + tr("plans", "planer"))
                    .font(.caption)
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            if plans.isEmpty {
                Text(tr("No plans yet. Create your first plan to get started.",
                        "Ingen planer ennå. Opprett en plan for å komme i gang."))
                    .font(.subheadline)
                    .foregroundStyle(secondaryInk)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .surface(line: line)
            }
            ForEach(plans) { item in
                let selected = item.id == plan?.id
                let priority = planLibraryPriority(item)
                HStack(spacing: 6) {
                    Button {
                        focusedPlanID = item.id
                        browsingMyPlans = false
                        selectedWeekIndex = nil
                        selectedDayID = nil
                    } label: {
                        HStack(alignment: .center, spacing: 12) {
                            Image(systemName: priority == 0
                                  ? "checkmark.circle.fill" : "calendar")
                                .foregroundStyle(warmGold)
                                .frame(width: 27)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(2)
                                if let start = item.startDate,
                                   let end = session.trainingPlanEndDate(item) {
                                    Text(start.formatted(.dateTime.day().month(.abbreviated).year()) +
                                         " – " +
                                         end.formatted(.dateTime.day().month(.abbreviated).year()))
                                        .font(.caption)
                                        .foregroundStyle(secondaryInk)
                                        .lineLimit(2)
                                } else {
                                    Text(tr("Dates not set", "Datoer ikke satt"))
                                        .font(.caption)
                                        .foregroundStyle(secondaryInk)
                                }
                                HStack(spacing: 7) {
                                    Text(planLibraryStatus(item))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(priority == 0 ? .white : warmGold)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(priority == 0 ? graphite : soft,
                                                    in: Capsule())
                                    Text("\(item.weeks.count) " + tr("weeks", "uker"))
                                        .font(.caption2)
                                        .foregroundStyle(secondaryInk)
                                }
                            }
                            Spacer(minLength: 2)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(secondaryInk)
                        }
                        .foregroundStyle(graphite)
                        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Menu {
                        if priority != 0 {
                            Button {
                                trainingPlanPendingActivation = item
                            } label: {
                                Label(tr("Activate now", "Aktiver nå"),
                                      systemImage: "play.circle")
                            }
                        }
                        if !session.isTrainingPlanDeactivated(item.id) {
                            Button {
                                _ = session.deactivateTrainingPlan(item.id)
                                if focusedPlanID == item.id { focusedPlanID = nil }
                            } label: {
                                Label(tr("Deactivate", "Deaktiver"),
                                      systemImage: "pause.circle")
                            }
                        }
                        Button(role: .destructive) {
                            trainingPlanPendingDeletion = item
                        } label: {
                            Label(tr("Delete plan", "Slett planen"), systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(graphite)
                            .frame(width: 38, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(
                        tr("Manage ", "Administrer ") + item.title
                    )
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(selected ? soft : ATHLTHPlanDesign.surface,
                            in: RoundedRectangle(cornerRadius: 17))
            }
        }
    }


    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("YOUR PROGRAM", "DITT PROGRAM"))
                        .font(.caption2.weight(.semibold))
                        .tracking(2.2)
                        .foregroundStyle(warmGold)
                    Text(tr("Training plan", "Treningsplan"))
                        .font(.system(size: 34, weight: .regular, design: .serif))
                }
                Spacer()
                Button {
                    beginNewPlanCreation()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 43, height: 43)
                        .background(graphite, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Create training plan", "Opprett treningsplan"))
            }

            Text(tr("Your goals, weeks and workouts — in one place.", "Dine mål, uker og økter – samlet på ett sted."))
                .font(.subheadline)
                .foregroundStyle(secondaryInk)
        }
    }

    // MARK: - Premium plan overview (same visual language as Train / I dag)

    private func premiumPlanHeroArt(_ plan: TrainingPlan) -> String {
        let kinds = plan.weeks.flatMap(\.days)
            .flatMap(\.sessions).filter { !$0.isExplicitRestDay }.map(\.kind)
        let running = kinds.filter { $0 == .running }.count
        let strengthSessions = kinds.filter { $0 == .strength }.count
        if running > 0 && running >= strengthSessions { return "GoalRunning" }
        if strengthSessions > 0 { return "StrengthQuickHero" }
        if kinds.contains(.walking) { return "GoalWalking" }
        return "GoalMountain"
    }





    private func selectPremiumPlanWeek(_ index: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.21)) {
            selectedWeekIndex = index
            selectedDayID = nil
            selectedWorkoutID = nil
            selectedDetailSection = .structure
        }
    }


    private func isPremiumPlanWorkoutCompleted(
        _ workout: PlannedSession, plan: TrainingPlan
    ) -> Bool {
        session.isPlanSessionCompleted(
            planID: plan.id, sessionID: workout.id,
            healthWorkouts: health.workouts,
            strengthHistory: strength.workoutHistory
        )
    }

    private func premiumSelectedDay(in week: TrainingPlanWeek, plan: TrainingPlan)
    -> TrainingPlanDay? {
        if let selectedDayID,
           let found = week.days.first(where: { $0.id == selectedDayID }) {
            return found
        }
        let current = week.days.first {
            Calendar.current.isDate(planDayDate($0.dayIndex, plan: plan),
                                    inSameDayAs: Date())
        }
        return current ?? week.days.first(where: {
            $0.sessions.contains(where: { !$0.isExplicitRestDay })
        }) ?? week.days.sorted(by: { $0.dayIndex < $1.dayIndex }).first
    }








    // MARK: - Copy a complete day without discarding scheduled sessions

    private func preparePlanDayCopy(
        _ day: TrainingPlanDay, plan: TrainingPlan
    ) {
        guard day.sessions.contains(where: { !$0.isExplicitRestDay }) else { return }
        copyingSourceDayID = day.id
        copyingSourceWorkoutID = nil
        copyTargetDayIDs = []
        copyTargetWeekIndex = selectedWeekIndex ?? currentWeekIndex(plan)
        showingCopyDay = true
    }

    private func planCopyDaySheet(
        plan: TrainingPlan, sourceDayID: UUID
    ) -> some View {
        NavigationStack {
            VStack(spacing: 16) {
                HStack {
                    Button {
                        copyTargetWeekIndex = max(copyTargetWeekIndex - 1, 0)
                    } label: {
                        Image(systemName: "chevron.left")
                            .frame(width: 44, height: 44)
                    }
                    .disabled(copyTargetWeekIndex == 0)
                    Spacer()
                    Text(tr("Week", "Uke") + " \(copyTargetWeekIndex + 1) " +
                         tr("of", "av") + " \(plan.weeks.count)")
                        .font(.headline)
                    Spacer()
                    Button {
                        copyTargetWeekIndex = min(
                            copyTargetWeekIndex + 1, plan.weeks.count - 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .frame(width: 44, height: 44)
                    }
                    .disabled(copyTargetWeekIndex == plan.weeks.count - 1)
                }
                .buttonStyle(.plain)
                .foregroundStyle(graphite)
                .padding(.horizontal, 12)

                if plan.weeks.indices.contains(copyTargetWeekIndex) {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(plan.weeks[copyTargetWeekIndex].days.sorted(
                                by: { $0.dayIndex < $1.dayIndex }
                            )) { day in
                                let date = copyPlanDate(
                                    day.dayIndex, week: copyTargetWeekIndex,
                                    plan: plan)
                                let disabled = (day.id == sourceDayID && copyingSourceWorkoutID == nil) ||
                                    date < Calendar.current.startOfDay(for: Date())
                                let selected = copyTargetDayIDs.contains(day.id)
                                Button {
                                    if selected {
                                        copyTargetDayIDs.remove(day.id)
                                    } else {
                                        copyTargetDayIDs.insert(day.id)
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName:
                                            selected ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(date.formatted(
                                                .dateTime.weekday(.wide).day().month(.wide)))
                                                .font(.subheadline.weight(.semibold))
                                            Text(day.id == sourceDayID
                                                ? tr("Original day", "Originaldag")
                                                : day.sessions.isEmpty
                                                ? tr("No workout scheduled", "Ingen økt planlagt")
                                                : tr("Existing workouts are kept",
                                                     "Eksisterende økter beholdes"))
                                                .font(.caption)
                                                .foregroundStyle(secondaryInk)
                                        }
                                        Spacer()
                                    }
                                    .foregroundStyle(graphite)
                                    .padding(14)
                                    .background(selected ? ATHLTHPlanDesign.selectedSurface :
                                                ATHLTHPlanDesign.surface,
                                                in: RoundedRectangle(cornerRadius: 14))
                                }
                                .buttonStyle(.plain)
                                .disabled(disabled)
                                .opacity(disabled ? 0.42 : 1)
                            }
                        }
                        .padding(.horizontal, 15)
                    }
                }

                Text(tr("Selected dates can span several weeks. Existing workouts are kept.",
                        "Du kan velge dager i flere uker. Eksisterende økter beholdes."))
                    .font(.caption)
                    .foregroundStyle(secondaryInk)
                    .padding(.horizontal, 15)

                Button {
                    applyPlanDayCopy(planID: plan.id, sourceDayID: sourceDayID)
                } label: {
                    Text(tr("Copy to selected days", "Kopier til valgte dager") +
                         " (\(copyTargetDayIDs.count))")
                        .frame(maxWidth: .infinity, minHeight: 51)
                }
                .buttonStyle(.borderedProminent)
                .tint(graphite)
                .disabled(copyTargetDayIDs.isEmpty)
                .padding(.horizontal, 15)
                .padding(.bottom, 12)
            }
            .background(paper.ignoresSafeArea())
            .navigationTitle(copyingSourceWorkoutID == nil
                ? tr("Copy day", "Kopier dag") : tr("Copy workout", "Kopier økt"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("Close", "Lukk")) { showingCopyDay = false }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func copyPlanDate(
        _ dayIndex: Int, week: Int, plan: TrainingPlan
    ) -> Date {
        let start = Calendar.current.startOfDay(for: plan.startDate ?? Date())
        return Calendar.current.date(
            byAdding: .day, value: week * 7 + dayIndex - 1, to: start
        ) ?? start
    }

    private func applyPlanDayCopy(planID: UUID, sourceDayID: UUID) {
        guard let current = session.trainingPlan(withID: planID),
              let source = current.weeks.flatMap(\.days)
                .first(where: { $0.id == sourceDayID })
        else { return }
        let workouts = source.sessions.filter {
            !$0.isExplicitRestDay &&
                (copyingSourceWorkoutID == nil || $0.id == copyingSourceWorkoutID)
        }
        guard !workouts.isEmpty else { return }
        var copiedCount = 0
        var errors = 0

        // Resolve the latest version before each copy. The storage API
        // checks future dates and generates independent IDs for every copy.
        for dayID in copyTargetDayIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
            for workout in workouts {
                guard let latest = session.trainingPlan(withID: planID) else {
                    errors += 1
                    continue
                }
                if session.copyPlanStudioWorkout(
                    planID: planID,
                    sourceWorkoutID: workout.id,
                    targetDayID: dayID,
                    expectedVersion: latest.version
                ) {
                    copiedCount += 1
                } else {
                    errors += 1
                }
            }
        }
        showingCopyDay = false
        copyTargetDayIDs = []
        copyFeedback = errors == 0
            ? tr("\(copiedCount) workout copies were added.",
                 "\(copiedCount) øktkopier ble lagt til.")
            : tr("\(copiedCount) copied, \(errors) could not be copied.",
                 "\(copiedCount) kopiert, \(errors) kunne ikke kopieres.")
    }

    private func overview(_ plan: TrainingPlan) -> some View {
        let progress = session.trainingPlanProgress(
            plan,
            healthWorkouts: health.workouts,
            strengthHistory: strength.workoutHistory
        )
        let total = max(progress.totalSessions, 0)
        let completed = min(max(progress.completedSessions, 0), total)
        let weeks = max(plan.weeks.count, 1)
        let current = min(currentWeekIndex(plan) + 1, weeks)
        let summary = plan.summary.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(tr("TRAINING PROGRAM", "TRENINGSPROGRAM"))
                        .font(.caption2.weight(.bold))
                        .tracking(1.7)
                        .foregroundStyle(warmGold)
                    Text(plan.title)
                        .font(.system(size: 26, weight: .regular, design: .serif))
                        .lineLimit(2)
                    if advanced && !summary.isEmpty {
                        Text(summary)
                            .font(.caption)
                            .foregroundStyle(secondaryInk)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 5)
                Menu {
                    Button {
                        editingPlan = plan
                    } label: {
                        Label(tr("Edit details", "Rediger program"), systemImage: "slider.horizontal.3")
                    }
                    if advanced {
                    Button {
                        showingGoals = true
                    } label: {
                        Label(tr("Goals and progress", "Mål og fremgang"), systemImage: "target")
                    }
                    Button {
                        showingCoach = true
                    } label: {
                        Label(tr("Progression suggestions", "Progresjonsforslag"), systemImage: "arrow.up.forward")
                    }
                    Button {
                        showingRecoveryAdvice = true
                    } label: {
                        Label(tr("Recovery suggestions", "Restitusjonsforslag"), systemImage: "leaf")
                    }
                    Button {
                        showingProgress = true
                    } label: {
                        Label(tr("Analyze", "Analyser"), systemImage: "chart.xyaxis.line")
                    }
                    }
                    Divider()
                    Button(role: .destructive) {
                        trainingPlanPendingDeletion = plan
                    } label: {
                        Label(tr("Delete training plan", "Slett treningsplan"), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(graphite)
                        .frame(width: 35, height: 35)
                        .background(soft, in: Circle())
                }
                .accessibilityLabel(tr("Plan options", "Planvalg"))
            }

            if !advanced {
                Text(tr(
                    "Your plan is ready. Choose a day below to see your workout.",
                    "Planen din er klar. Velg en dag nedenfor for å se økten din."
                ))
                .font(.subheadline)
                .foregroundStyle(secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
            }

            if advanced {
            HStack(spacing: 0) {
                metric("\(current) / \(weeks)", tr("WEEKS", "UKER"))
                Rectangle().fill(line).frame(width: 1, height: 35)
                metric("\(completed) / \(total)", tr("COMPLETED", "FERDIGE"))
                Rectangle().fill(line).frame(width: 1, height: 35)
                metric("\(Int((progress.completionFraction * 100).rounded())) %",
                       tr("SESSIONS", "ØKTER"))
            }

            } else {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle")
                        .font(.title2)
                        .foregroundStyle(warmGold)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Your progress", "Din fremgang"))
                            .font(.subheadline.weight(.semibold))
                        Text(tr(
                            "\(completed) of \(total) workouts completed",
                            "\(completed) av \(total) økter gjennomført"
                        ))
                        .font(.subheadline)
                        .foregroundStyle(secondaryInk)
                    }
                    Spacer(minLength: 0)
                }
                .padding(13)
                .background(soft, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityElement(children: .combine)

                GeometryReader { geometry in
                    Capsule()
                        .fill(line.opacity(0.55))
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(warmGold)
                                .frame(
                                    width: geometry.size.width *
                                        min(max(progress.completionFraction, 0), 1)
                                )
                        }
                }
                .frame(height: 5)
                .accessibilityLabel(tr("Plan progress", "Fremdrift i planen"))
                .accessibilityValue("\(Int((progress.completionFraction * 100).rounded())) %")
            }

            if advanced {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(tr("Workout completion", "Gjennomførte økter"))
                    Spacer()
                    Text("\(completed) av \(total)")
                }
                .font(.caption)
                .foregroundStyle(secondaryInk)

                GeometryReader { geo in
                    Capsule().fill(line.opacity(0.5))
                        .overlay(alignment: .leading) {
                            Capsule().fill(warmGold)
                                .frame(width: geo.size.width *
                                       min(max(progress.completionFraction, 0), 1))
                        }
                }
                .frame(height: 5)
            }

            actionButton(
                title: tr("Edit your training week", "Rediger treningsuken"),
                icon: "arrow.right"
            ) {
                showingEditor = true
            }
            }
        }
        .padding(17)
        .surface(line: line)
    }






    private func metric(_ value: String, _ title: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 18, weight: .medium, design: .rounded))
                .monospacedDigit()
            Text(title)
                .font(.caption2.weight(.semibold))
                .tracking(0.8)
                .foregroundStyle(secondaryInk)
        }
        .frame(maxWidth: .infinity)
    }

    private func actionButton(
        title: String, icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Spacer(minLength: 0)
                Text(title).lineLimit(1).minimumScaleFactor(0.86)
                Spacer(minLength: 0)
                Image(systemName: icon)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 45)
            .background(
                graphite,
                in: RoundedRectangle(cornerRadius: 11)
            )
        }
        .buttonStyle(.plain)
    }

    private func currentWeekIndex(_ plan: TrainingPlan) -> Int {
        guard let startDate = plan.startDate, !plan.weeks.isEmpty else {
            return 0
        }
        let calendar = Calendar.current
        let first = calendar.startOfDay(for: startDate)
        let today = calendar.startOfDay(for: Date())
        let days = calendar.dateComponents([.day], from: first, to: today).day ?? 0
        return min(max(days / 7, 0), plan.weeks.count - 1)
    }

    private func planDayDate(
        _ dayIndex: Int,
        plan: TrainingPlan
    ) -> Date {
        let calendar = Calendar.current
        let fallback = calendar.startOfDay(for: Date())
        let first = calendar.startOfDay(for: plan.startDate ?? fallback)
        let weekIndex = min(
            max(selectedWeekIndex ?? currentWeekIndex(plan), 0),
            max(plan.weeks.count - 1, 0)
        )
        // Planned sessions are persisted relative to the program's actual
        // start date, not the Monday of its calendar week.
        return calendar.date(
            byAdding: .day,
            value: weekIndex * 7 + min(max(dayIndex - 1, 0), 6),
            to: first
        ) ?? first
    }


    private func weekday(_ dayIndex: Int, plan: TrainingPlan) -> String {
        let norwegian = ["Man", "Tir", "Ons", "Tor", "Fre", "Lør", "Søn"]
        let english = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        let calendarWeekday = Calendar.current.component(
            .weekday, from: planDayDate(dayIndex, plan: plan)
        )
        let mondayBasedIndex = (calendarWeekday + 5) % 7
        return tr(english[mondayBasedIndex], norwegian[mondayBasedIndex])
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}

private extension View {
    func surface(line: Color) -> some View {
        athlthTrainPaper()
    }
}
