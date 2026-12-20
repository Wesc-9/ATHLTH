import SwiftUI

/// A location-only change must never count as a completed training day.
/// Both the guided Next button and its action use the same policy.
enum ATHLTHGuidedPlanDayPolicy {
    static func isSuggestedTraining(
        weekday: Int, week: Int, selectedDays: Set<Int>, varyWeekdays: Bool
    ) -> Bool {
        guard (1...7).contains(weekday), week >= 0 else { return false }
        let shift = varyWeekdays && week % 2 == 1 ? 1 : 0
        let originalWeekday = (weekday - 1 - shift + 7) % 7 + 1
        return selectedDays.contains(originalWeekday)
    }

    static func isPlanned(_ edit: ATHLTHPlanWeekDayEdit?) -> Bool {
        guard let edit else { return false }
        return edit.isRestDay == true ||
            edit.detailedWorkout?.isValid == true ||
            (edit.additionalDetailedWorkouts ?? []).contains(where: \.isValid)
    }
}

struct ATHLTHTrainingPlanBuilderFlow: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var widthClass
    private var planContentWidth: CGFloat { widthClass == .regular ? .infinity : 720 }
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.athlthStudioFullscreenEditing) private var studioFullscreenEditing
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var goalStore: GoalStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var coachFavorites: LibraryFavoritesStore
    @EnvironmentObject private var coachStrengthStore: StrengthWorkoutStore
    @EnvironmentObject private var coachHealthStore: HealthKitManager

    let startsAtSourceChoice: Bool
    let initialAdvanced: Bool
    /// Only explicit "Continue draft" actions may resume at a later step.
    let resumesDraftOnAppear: Bool
    /// New plans use their own checkpoint; old and completed plans are safe.
    let draftID: UUID?
    let editingPlan: TrainingPlan?
    let editingReusablePlan: Bool
    @State private var initialEditDays: [Int: ATHLTHPlanWeekDayEdit] = [:]
    @State private var originalEditAnchor = Date()
    @State private var editableProfile: TrainingPlanBuilderProfile?
    @State private var showingEditDiscard = false
    private var isEditingExisting: Bool { editingPlan != nil }
    var onCreated: ((UUID) -> Void)? = nil

    @State private var step: BuilderStep
    @State private var mode: TrainingPlanBuilderMode
    @State private var selectedSource: SourceOption = .scratch
    @State private var sourceRoute: [ExistingPlanDestination] = []

    @State private var title = ""

    // Simple plans use a neutral title unless the user enters one.
    // Advanced retains its existing goal-based naming.
    private var defaultPlanTitle: String {
        if mode == .basic {
            return ATHLTHLocalization.choose(
                english: "My training plan", norwegian: "Min treningsplan")
        }
        if let linked = goalStore.activeGoals.first(where: {
            $0.status == .active && selectedGoalIDs.contains($0.id)
        }) {
            return String(linked.title.prefix(40))
        }
        let activities = Set(selectedDays.map { resolvedWorkoutKind(for: $0) })
        if activities.contains(.strength) && activities.contains(.running) {
            return ATHLTHLocalization.choose(
                english: "Strength & running", norwegian: "Styrke og løping")
        }
        if activities.contains(.strength) {
            return ATHLTHLocalization.choose(
                english: "Strength training", norwegian: "Styrketrening")
        }
        if activities.contains(.running) {
            return ATHLTHLocalization.choose(
                english: "Running plan", norwegian: "Løpeplan")
        }
        if activities.contains(.walking) {
            return ATHLTHLocalization.choose(
                english: "Walking plan", norwegian: "Gåprogram")
        }
        return selectedGoalArea.title
    }
    private var resolvedPlanTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultPlanTitle : trimmed
    }
    @State private var weekCount = 4
    @State private var simpleDurationUnspecified = true
    @State private var startDate =
        ATHLTHTrainingPlanBuilderFlow.defaultStartDate()
    // A conflict can be resolved only by an explicit choice from the athlete.
    // Never deactivate a saved program merely by changing dates in a draft.
    @State private var approvedPlanReplacementID: UUID?

    @State private var focus: TrainingPlanFocus = .running
    @State private var selectedGoalArea: ATHLTHPlanGoalArea = .running
    @State private var selectedGoalChoice = ""
    @State private var inlineGoalDraft: Data?
    @State private var isCreatingPlan = false
    @State private var usesScopedWorkoutDrafts = true
    private var workoutDraftContextPrefix: String {
        if let editingPlan { return "edit-program-\(editingPlan.id.uuidString)-\(draftID?.uuidString ?? "session")" }
        return usesScopedWorkoutDrafts ? "new-program-\(draftID?.uuidString ?? "legacy")" : "new-program"
    }
    @State private var secondaryFocus: TrainingPlanFocus?
    @State private var focusWeight = 70
    @State private var goal: TrainingPlanGoalType = .improveFitness
    @State private var goalDetail = ""
    @State private var planSummary = ""
    @State private var isPlanDescriptionExpanded = false

    @State private var injuryFree = true
    @State private var injuriesOrLimitations = ""
    @State private var selectedMuscles: Set<String> = []
    @State private var primaryMuscle: String?

    @State private var sessionsPerWeek = 3
    @State private var selectedDays: Set<Int> = [1, 3, 5]
    @State private var workoutKindOverridesByDay:
        [Int: WorkoutKind] = [:]
    @State private var workoutTitleOverridesByDay: [Int: String] = [:]
    @State private var workoutMinutesByDay: [Int: Int] = [:]
    @State private var editingWeekDay: WeekDayEditorSelection?
    @State private var composingAdvancedDay: WeekDayEditorSelection?
    @State private var structuredWorkoutsByDay:
        [Int: ATHLTHPlanStructuredWorkoutBlueprint] = [:]
    @State private var selectedPlanWeekIndex = 0
    @State private var selectedAdvancedWeekDay: Int?
    /// Keys use weekIndex * 7 + weekday, so different weeks expand independently.
    @State private var expandedWeekPreviewDays: Set<Int> = []
    @State private var guidedTrainingPlaceExpanded = false
    @State private var weekDayEdits: [Int: ATHLTHPlanWeekDayEdit] = [:]
    // New advanced plans default to Dagsplan, matching the former method
    // selector. Restored drafts still keep their explicitly saved choice.
    @State private var weekPlanningApproach: ATHLTHPlanWeekPlanningApproach? = .quick
    @State private var advancedAddDestination: AdvancedAddDestination?

    private struct AdvancedAddDestination: Identifiable {
        let id = UUID()
        let day: Int
        let week: Int
        let phase: WorkoutPhaseKind
        let kind: ATHLTHAdvancedPlanAddContentView.Kind
        var workoutIndex: Int = 0
    }
    @State private var guidedDayCursor = 0
    @State private var guidedTargetDays: Set<Int>?
    @State private var reviewingGuidedDay = false
    @State private var showingGuidedFinishOptions = false
    @State private var selectingCoachDays = false
    @State private var coachSelectedKeys: Set<Int> = []
    @State private var coachFillScope: Set<Int>?
    private enum CoachPlanScope: Equatable { case selected, remaining, entire }
    @State private var coachPlanScope: CoachPlanScope = .selected
    @State private var coachSessionFocus: ATHLTHCoachSessionFocus = .automatic
    @State private var coachSessionGoal = ""
    @State private var coachModeWeights: [ATHLTHCoachMode: Int] = [:]
    @State private var coachBikeEquipmentConfirmed = false
    @State private var coachShowsAllModes = false
    @State private var coachReturnToReview = false
    @State private var firstGuidedWeekDecisionMade = false
    /// Index of the completed week awaiting a repeat/continue decision.
    /// Nil while the athlete is freely navigating already-planned days.
    @State private var guidedWeekAwaitingDecision: Int?
    @State private var repeatWeekCount = 1
    @State private var selectingLibraryDay: WeekDayEditorSelection?
    @State private var pendingLibraryDay: WeekDayEditorSelection?
    @State private var pendingStudioDay: WeekDayEditorSelection?
    @State private var pendingTrainingPlaceDay: WeekDayEditorSelection?
    @State private var editingTrainingPlaceDay: WeekDayEditorSelection?
    @State private var reopenDayAfterPlace: WeekDayEditorSelection?
    @State private var quickStudioOption: QuickDayOption?
    // Advanced Plan uses the same exercise picker and timeline editor as
    // Planlegg økt -> Avansert; no parallel strength configuration flow.
    @State private var studioInitialQuickAdd: String?
    @State private var studioInitialPhase: WorkoutPhaseKind?
    // Keep an open content picker across temporary scene deactivation.
    @State private var addingExtraWorkout = false
    @State private var editingWorkoutIndex = 0
    @State private var editingFocusedBlockIndex: Int?
    @State private var previousGuidedEdits: [Int: ATHLTHPlanWeekDayEdit]?
    @State private var planUndoHistory: [[Int: ATHLTHPlanWeekDayEdit]] = []
    @State private var planRedoHistory: [[Int: ATHLTHPlanWeekDayEdit]] = []
    @State private var historyReplayTarget: [Int: ATHLTHPlanWeekDayEdit]?
    private func observePlanEdits(_ old: [Int: ATHLTHPlanWeekDayEdit], _ new: [Int: ATHLTHPlanWeekDayEdit]) {
        defer { schedulePlanCheckpoint() }
        if let target = historyReplayTarget {
            historyReplayTarget = nil
            if target == new { return }
        }
        guard didApplySuggestedStartDate, !isHydratingPlanDraft, old != new,
              step == .week || step == .review else { return }
        planUndoHistory.append(old)
        if planUndoHistory.count > 20 { planUndoHistory.removeFirst() }
        planRedoHistory.removeAll()
    }
    private func replayPlanEdits(undo: Bool) {
        guard historyReplayTarget == nil else { return }
        if undo {
            guard let target = planUndoHistory.popLast() else { return }
            planRedoHistory.append(weekDayEdits)
            historyReplayTarget = target
            weekDayEdits = target
        } else {
            guard let target = planRedoHistory.popLast() else { return }
            planUndoHistory.append(weekDayEdits)
            historyReplayTarget = target
            weekDayEdits = target
        }
        saveResumableDraft()
    }
    @State private var planDragScope = UUID().uuidString
    @State private var pendingClearDay: Int?
    @State private var selectingExtraFromLibrary = false

    @EnvironmentObject private var runningLibrary: RunningWorkoutLibraryStore

    private struct WeekDayEditorSelection: Identifiable, Equatable {
        let id: Int
    }

    private enum QuickDayOption: String, CaseIterable, Identifiable {
        case strength, run, walk, mobility, stretching, meditation, yoga
        var id: String { rawValue }

        var title: String {
            switch self {
            case .strength: return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
            case .run: return ATHLTHLocalization.choose(english: "Run", norwegian: "Løp")
            case .walk: return ATHLTHLocalization.choose(english: "Walk", norwegian: "Gåtur")
            case .mobility: return ATHLTHLocalization.choose(english: "Mobility", norwegian: "Mobilitet")
            case .stretching: return ATHLTHLocalization.choose(english: "Stretching", norwegian: "Uttøying")
            case .meditation: return ATHLTHLocalization.choose(english: "Meditation", norwegian: "Meditasjon")
            case .yoga: return "Yoga"
            }
        }

        var symbol: String {
            switch self {
            case .strength: return "dumbbell.fill"
            case .run: return "figure.run"
            case .walk: return "figure.walk"
            case .mobility: return "figure.cooldown"
            case .stretching: return "figure.flexibility"
            case .meditation: return "sparkles"
            case .yoga: return "figure.yoga"
            }
        }
    }

    @State private var equipment: EquipmentContext = .gym
    @State private var weeklyTimeBudgetMinutes = 240
    @State private var advancedSessionMinutes = 45
    @State private var hasCompetitionDate = false
    @State private var competitionDate =
        Calendar.current.date(
            byAdding: .weekOfYear,
            value: 12,
            to: Date()
        ) ?? Date()
    @State private var visibility: ProfileVisibility = .privateOnly

    @State private var selectedGoalIDs: Set<UUID> = []
    @State private var planSleepTargetMinutes: Int?
    @State private var showingNewGoalFromPlan = false
    @State private var goalIDsBeforeCreation: Set<UUID> = []
    @State private var varyWeekdays = false
    @State private var creationError: String?
    @State private var createdPlanID: UUID?
    @State private var showingCreatedPlan = false
    @State private var showingAIBuilder = false
    @State private var prefersAIPlanBuild = false
    @State private var showingGuidedAIConsent = false
    @State private var isGuidedAIFilling = false
    @State private var guidedAIError: String?
    @State private var guidedAIFillPreview: GuidedAIFillPreview?

    @State private var aiPlanAction = "fill"
    @State private var aiAdjustmentInstruction = ""
    @State private var aiAdjustmentDate: Date?
    private struct GuidedAIFillPreview: Identifiable {
        let id = UUID()
        let draft: AIProgramDraft
        let proposal: ATHLTHGuidedPlanAutofill.Proposal
        let originalEdits: [Int: ATHLTHPlanWeekDayEdit]
        let originalTemplates: [Int: ATHLTHPlanStructuredWorkoutBlueprint]
        let originalPreferredDays: Set<Int>
        let replacingKeys: Set<Int>?
        let ownerID: UUID
        let planStart: Date
        let weekCount: Int
    }

    private let guidedAIService = AIProgramService()
    @State private var didApplySuggestedStartDate = false
    @State private var showingPlanDesignLab = false
    @State private var isHydratingPlanDraft = false
    @State private var completedPlanCreation = false
    @State private var showingPlanExitSheet = false
    @State private var planDiscardError: String?
    @State private var deliberatelyDiscardedPlanDraft = false

    @State private var pendingPlanCheckpoint: Task<Void, Never>?

    private struct ConfigurationCheckpoint: Codable, Equatable {
        var saveToLibrary: Bool?
        var customTitle: String?
        var workoutTitles: [Int: String]?
        var workoutMinutes: [Int: Int]?
        var goalDetail: String
        var summary: String
        var injuryFree: Bool
        var limitations: String
        var muscles: Set<String>
        var primaryMuscle: String?
        var secondaryFocus: TrainingPlanFocus?
        var focusWeight: Int
        var hasCompetitionDate: Bool
        var competitionDate: Date
        var visibility: ProfileVisibility
        var selectedDay: Int?
        var aiInstruction: String
        var guidedTargetDays: Set<Int>? = nil
        var reviewingGuidedDay: Bool? = nil
        var buildWithCoach: Bool? = nil
        var simpleDurationUnspecified: Bool? = nil
        var planSleepTargetMinutes: Int? = nil
    }
    private var checkpointConfiguration: ConfigurationCheckpoint {
        ConfigurationCheckpoint(
            saveToLibrary: true, customTitle: title, workoutTitles: workoutTitleOverridesByDay,
            workoutMinutes: workoutMinutesByDay,
            goalDetail: goalDetail, summary: planSummary,
            injuryFree: injuryFree, limitations: injuriesOrLimitations,
            muscles: selectedMuscles, primaryMuscle: primaryMuscle,
            secondaryFocus: secondaryFocus, focusWeight: focusWeight,
            hasCompetitionDate: hasCompetitionDate, competitionDate: competitionDate,
            visibility: visibility, selectedDay: selectedAdvancedWeekDay,
            aiInstruction: aiAdjustmentInstruction,
            guidedTargetDays: guidedTargetDays, reviewingGuidedDay: reviewingGuidedDay,
            buildWithCoach: prefersAIPlanBuild,
            simpleDurationUnspecified: simpleDurationUnspecified,
            planSleepTargetMinutes: planSleepTargetMinutes)
    }

    private var configurationCheckpoint: Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(checkpointConfiguration)
    }

    private let draftStore = ATHLTHPlanCreationDraftStore()

    // Layout preference belongs to this account on this device, not to the
    // manual/Coach selection. A resumed draft always retains its own layout.
    private var planLayoutPreferenceKey: String {
        "athlth.plan.preferredCalendarLayout.\(session.profile.userID)"
    }

    private func rememberPlanLayout(_ layout: ATHLTHPlanWeekPlanningApproach) {
        UserDefaults.standard.set(layout.rawValue, forKey: planLayoutPreferenceKey)
    }

    init(
        startsAtSourceChoice: Bool,
        initialAdvanced: Bool,
        resumesDraftOnAppear: Bool = false,
        draftID: UUID? = nil,
        editingPlan: TrainingPlan? = nil,
        editingReusablePlan: Bool = false,
        onCreated: ((UUID) -> Void)? = nil
    ) {
        self.editingPlan = editingPlan
        self.editingReusablePlan = editingReusablePlan
        self.resumesDraftOnAppear = resumesDraftOnAppear
        self.draftID = draftID
        self.onCreated = onCreated
        self.startsAtSourceChoice =
            startsAtSourceChoice
        self.initialAdvanced =
            initialAdvanced
        // The goal is the only entry point. Retain the legacy initializer
        // argument for existing call sites and stored-plan compatibility.
        _step = State(initialValue: editingPlan == nil ? .goal : .week)
        _mode = State(initialValue: .advanced)
    }

    private typealias BuilderStep = ATHLTHPlanJourneyStep

    private enum SourceOption: String, CaseIterable, Identifiable {
        case scratch
        case library
        case saved

        var id: String { rawValue }

        var title: String {
            switch self {
            case .scratch:
                return ATHLTHLocalization.choose(
                    english: "Start from scratch",
                    norwegian: "Start fra scratch"
                )
            case .library:
                return ATHLTHLocalization.choose(
                    english: "From the library",
                    norwegian: "Hent fra bibliotek"
                )
            case .saved:
                return ATHLTHLocalization.choose(
                    english: "Your saved plans",
                    norwegian: "Dine lagrede"
                )
            }
        }

        var subtitle: String {
            switch self {
            case .scratch:
                return ATHLTHLocalization.choose(
                    english: "Build your plan from the ground up.",
                    norwegian: "Bygg treningsplanen helt fra bunnen av."
                )
            case .library:
                return ATHLTHLocalization.choose(
                    english: "Choose a ready-made plan and make it yours.",
                    norwegian: "Velg en mal eller ferdig plan og gjør den til din."
                )
            case .saved:
                return ATHLTHLocalization.choose(
                    english: "Continue with a plan you've saved.",
                    norwegian: "Fortsett med en plan du allerede har lagret."
                )
            }
        }

        var symbol: String {
            switch self {
            case .scratch: return "pencil"
            case .library: return "book.closed"
            case .saved: return "folder"
            }
        }

        var image: String {
            switch self {
            case .scratch: return "GoalStrength"
            case .library: return "GoalMountain"
            case .saved: return "GoalProgress"
            }
        }
    }

    private enum EquipmentContext: String, CaseIterable, Identifiable {
        case gym
        case home
        case both

        var id: String { rawValue }

        var title: String {
            switch self {
            case .gym:
                return ATHLTHLocalization.choose(
                    english: "Gym",
                    norwegian: "Treningssenter"
                )
            case .home:
                return ATHLTHLocalization.choose(
                    english: "Home",
                    norwegian: "Hjemme"
                )
            case .both:
                return ATHLTHLocalization.choose(
                    english: "Both",
                    norwegian: "Begge"
                )
            }
        }

        var icon: String {
            switch self {
            case .gym:
                return "dumbbell.fill"
            case .home:
                return "house.fill"
            case .both:
                return "arrow.left.arrow.right"
            }
        }
    }

    private struct MuscleOption: Identifiable {
        let id: String
        let english: String
        let norwegian: String

        var title: String {
            ATHLTHLocalization.choose(
                english: english,
                norwegian: norwegian
            )
        }
    }

    private static let muscleOptions: [MuscleOption] = [
        .init(
            id: "chest",
            english: "Chest",
            norwegian: "Bryst"
        ),
        .init(
            id: "back",
            english: "Back",
            norwegian: "Rygg"
        ),
        .init(
            id: "shoulders",
            english: "Shoulders",
            norwegian: "Skuldre"
        ),
        .init(
            id: "biceps",
            english: "Biceps",
            norwegian: "Biceps"
        ),
        .init(
            id: "triceps",
            english: "Triceps",
            norwegian: "Triceps"
        ),
        .init(
            id: "forearms",
            english: "Forearms",
            norwegian: "Underarmer"
        ),
        .init(
            id: "quads",
            english: "Quadriceps",
            norwegian: "Forside lår"
        ),
        .init(
            id: "hamstrings",
            english: "Hamstrings",
            norwegian: "Bakside lår"
        ),
        .init(
            id: "glutes",
            english: "Glutes",
            norwegian: "Sete"
        ),
        .init(
            id: "calves",
            english: "Calves",
            norwegian: "Legger"
        ),
        .init(
            id: "core",
            english: "Core",
            norwegian: "Kjerne"
        )
    ]

    private static func defaultStartDate() -> Date {
        let calendar = Calendar.current
        let today =
            calendar.startOfDay(for: Date())

        return calendar.nextDate(
            after: today,
            matching:
                DateComponents(weekday: 2),
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .forward
        ) ?? today
    }

    var body: some View {
        // Bound metadata decoding for the full plan wizard; an unbounded
        // SwiftUI generic chain exhausted the iPhone main-thread stack.
        AnyView(planWizardPresentationRoot)
        .tint(ATHLTHTrainDesign.bronze)
        .interactiveDismissDisabled(!completedPlanCreation)
        .confirmationDialog(ATHLTHLocalization.choose(english: "Discard unsaved changes?", norwegian: "Forkaste ulagrede endringer?"), isPresented: $showingEditDiscard, titleVisibility: .visible) {
            Button(ATHLTHLocalization.choose(english: "Discard changes", norwegian: "Forkast endringer"), role: .destructive) { dismiss() }
            Button(ATHLTHLocalization.choose(english: "Keep editing", norwegian: "Fortsett redigering"), role: .cancel) {}
        }
    }

    private var planWizardCanvas: some View {
        ZStack {
            AnyView(planPresentations)
                .allowsHitTesting(!showingPlanExitSheet)
                .accessibilityHidden(showingPlanExitSheet)
            if showingPlanExitSheet {
                AnyView(planExitOverlay).zIndex(1)
            }
        }
    }

    @ViewBuilder
    private var planWizardPresentationRoot: some View {
        if studioFullscreenEditing {
            // Sole iPad plan sheet host, outside the changing plan canvas.
            planWizardCanvas
                .sheet(item: $studioPresentedSheet.keepingPresentedItemWhenInactive(scenePhase), onDismiss: finishStudioSheetDismissal) { route in
                    studioSheetContent(route).id(route.id)
                }
                .onAppear { reconcileStudioSheet() }
                .onChange(of: requestedStudioSheet?.id) { _, _ in reconcileStudioSheet() }
        } else {
            planWizardCanvas
        }
    }

    // Footer buttons belong to the *plan* column. The workout editor
    // owns its own sticky Save action in the right-hand column.
    private var planCanvasWithActions: some View {
            ZStack {
                ATHLTHPremiumCanvas(
                    accent:
                        mode == .advanced
                            ? ATHLTHTheme.premiumGold
                                .opacity(0.34)
                            : ATHLTHTrainDesign.bronze
                                .opacity(0.28)
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                AnyView(content)
            }
            .safeAreaInset(edge: .bottom) {
                if !showingCreatedPlan {
                    if step == .mode {
                        EmptyView()
                    } else if step == .goal || step == .goalDetails {
                        AnyView(goalContinueBar)
                    } else if step == .basics {
                        AnyView(goalContinueBar)
                    } else if step == .approach {
                        AnyView(buildApproachContinueBar)
                    } else if step == .source {
                        AnyView(sourceContinueBar)
                    } else {
                        AnyView(bottomActionBar)
                    }
                }
            }
    }

    private func inlineWorkoutPanel(
        for selection: WeekDayEditorSelection
    ) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "square.and.pencil")
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ATHLTHLocalization.format(
                        english: "Week %d · Day %d",
                        norwegian: "Uke %d · Dag %d",
                        selectedPlanWeekIndex + 1, selection.id
                    ))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHStudioStyle.ink)
                    Text(ATHLTHLocalization.choose(
                        english: "Editing this workout",
                        norwegian: "Redigerer denne økten"
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button {
                    // An explicit close leaves the recoverable workout draft;
                    // the shared builder persists it on disappearance.
                    closeInlineWorkoutBuilder()
                } label: {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Close (keep draft)",
                            norwegian: "Lukk (behold utkast)"
                        ),
                        systemImage: "xmark"
                    )
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Return to the plan without deleting the workout draft",
                    norwegian: "Gå tilbake til planen uten å slette øktutkastet"
                ))
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 65)
            .background(.regularMaterial)

            Divider()

            plannedWorkoutBuilder(
                for: selection,
                onClose: { closeInlineWorkoutBuilder() }
            )
            .id("\(selectedPlanWeekIndex)-\(selection.id)")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(ATHLTHTrainDesign.canvas)
    }

    private var planNavigation: some View {
        NavigationStack(path: $sourceRoute) {
            Group {
                if studioFullscreenEditing, step == .week,
                   let selection = composingAdvancedDay {
                    // Keep the plan draft and selection intact, but dedicate
                    // the entire iPad workspace to the selected workout.
                    AnyView(inlineWorkoutPanel(for: selection))
                } else {
                    AnyView(planCanvasWithActions)
                }
            }
            .navigationTitle(isEditingExisting
                ? ATHLTHLocalization.choose(english: "Edit training plan", norwegian: "Rediger treningsplan")
                : ATHLTHLocalization.choose(english: "New training plan", norwegian: "Ny treningsplan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(step == .source || step == .mode || step == .goal ||
                     step == .goalDetails || step == .basics || step == .approach ||
                     step == .week ? .hidden : .visible,
                     for: .navigationBar)
            .toolbar {
                #if DEBUG
                if step != .source && step != .mode && step != .goal &&
                   step != .goalDetails && step != .basics && step != .approach {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showingPlanDesignLab = true } label: {
                            Image(systemName: "paintpalette")
                        }
                        .accessibilityLabel("Plan Design Lab")
                    }
                }
                #endif
                if step != .source && step != .mode && step != .goal &&
                    step != .goalDetails && step != .basics && step != .approach && step != .week {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) {
                            requestClosePlanCreation()
                        }
                    }
                }
            }
            .navigationDestination(
                for: ExistingPlanDestination.self
            ) { destination in
                switch destination {
                case .library:
                    TrainingPlanLibraryView {
                        dismiss()
                    }
                case .mine:
                    MyTrainingPlansLibraryView()
                }
            }
            .navigationDestination(
                isPresented: $showingCreatedPlan
            ) {
                createdPlanReviewDestination
            }
        }
    }

    private var planLifecycle: some View {
        AnyView(planNavigation)
        .onAppear {
            if let editingPlan {
                guard !didApplySuggestedStartDate else { return }
                didApplySuggestedStartDate = true
                hydrateExistingPlan(editingPlan)
                return
            }
            // Read before setting the editing marker. SwiftUI can recreate a
            // sheet host after a quick app switch even while its original
            // TrainProgramCreationLaunch still says resumesDraftOnAppear=false.
            // The very same UUID must recover its protected checkpoint, not
            // restart at the mode selector. A genuinely new UUID cannot read
            // another plan's checkpoint.
            let existing = draftStore.load(
                userID: session.profile.userID, draftID: draftID
            )
            draftStore.setEditing(true, userID: session.profile.userID, draftID: draftID)
            guard !didApplySuggestedStartDate else { return }
            didApplySuggestedStartDate = true

            if !resumesDraftOnAppear && existing == nil {
                step = .goal
                mode = .advanced
                sourceRoute.removeAll()
                selectedSource = .scratch
                isHydratingPlanDraft = false
            }

            if let unfinished = existing {
                isHydratingPlanDraft = true
                restorePlanDraft(unfinished)
                // SwiftUI sheets should be presented after the navigation and
                // all of its fields have been restored to the view hierarchy.
                Task { @MainActor in
                    await Task.yield()
                    isHydratingPlanDraft = false
                    if step == .week, let day = unfinished.editorDay {
                        let selection = WeekDayEditorSelection(id: day)
                        switch unfinished.editorKind {
                        case "studio": composingAdvancedDay = selection
                        case "library": selectingLibraryDay = selection
                        case "day": editingWeekDay = selection
                        case "exercise", "workout", "stretching":
                            if let kind = ATHLTHAdvancedPlanAddContentView.Kind(
                                rawValue: unfinished.editorKind ?? ""
                            ) {
                                advancedAddDestination = AdvancedAddDestination(
                                    day: day,
                                    week: unfinished.selectedPlanWeekIndex ?? guidedCurrentWeek,
                                    phase: WorkoutPhaseKind(
                                        rawValue: unfinished.editorPhase ?? ""
                                    ) ?? .main,
                                    kind: kind,
                                    workoutIndex: unfinished.editorWorkoutIndex ?? 0
                                )
                            }
                        default: break
                        }
                    }
                    saveResumableDraft()
                }
                return
            }

            // Today must remain available even if a scheduled program
            // starts soon. The athlete resolves any overlap explicitly.
            startDate = Calendar.current.startOfDay(for: .now)
        }
        .onDisappear {
            // A sheet can disappear because iOS suspended or evicted the
            // process, NOT because the athlete chose to leave. Always keep
            // its editing marker until explicit Save Draft, Discard or Save.
            // Clearing that marker here previously reopened the wizard at
            // its first screen after returning to the app.
            if !deliberatelyDiscardedPlanDraft {
                saveResumableDraft()
            }
        }
    }

    private var planCheckpointObservers: some View {
        AnyView(planLifecycle)
        .onChange(of: title) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: checkpointConfiguration) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: inlineGoalDraft) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: approvedPlanReplacementID) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: advancedAddDestination?.id) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: weekCount) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: startDate) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: mode) { _, _ in schedulePlanCheckpoint() }
    }

    private var planGoalObservers: some View {
        AnyView(planCheckpointObservers)
        .onChange(of: focus) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: goal) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: selectedGoalArea) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: selectedGoalChoice) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: selectedGoalIDs) { _, selected in
            if !isHydratingPlanDraft,
               (mode == .basic || selectedGoalChoice.isEmpty || selectedGoalChoice == "area"),
               let linked = goalStore.activeGoals.first(where: {
                selected.contains($0.id) && $0.status == .active
            }) {
                applyExistingGoalFocus(linked)
            }
            schedulePlanCheckpoint()
        }
        .onChange(of: varyWeekdays) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: selectedSource) { _, _ in schedulePlanCheckpoint() }
    }

    private var planPrimaryObservers: some View {
        AnyView(planGoalObservers)
        .onChange(of: workoutKindOverridesByDay) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: workoutTitleOverridesByDay) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: workoutMinutesByDay) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: structuredWorkoutsByDay) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: weekDayEdits) { old, new in observePlanEdits(old, new) }
        .onChange(of: weekPlanningApproach) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: prefersAIPlanBuild) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: guidedDayCursor) { _, _ in
            selectedPlanWeekIndex = guidedCurrentWeek
            guidedTrainingPlaceExpanded = false
            expandedWeekPreviewDays.insert(
                weekDayKey(guidedCurrentWeekday, weekIndex: guidedCurrentWeek)
            )
            schedulePlanCheckpoint()
        }
        .onChange(of: firstGuidedWeekDecisionMade) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: guidedWeekAwaitingDecision) { _, _ in schedulePlanCheckpoint() }
    }

    private var planSecondaryObservers: some View {
        AnyView(planPrimaryObservers)
        .onChange(of: weekCount) { _, value in
            // History tracks dated workout content, not a different plan length.
            planUndoHistory.removeAll()
            planRedoHistory.removeAll()
            historyReplayTarget = nil
            selectedPlanWeekIndex = min(selectedPlanWeekIndex, max(0, value - 1))
            guidedDayCursor = min(guidedDayCursor, value * 7)
            repeatWeekCount = min(repeatWeekCount, max(1, value - 1))
            if let pending = guidedWeekAwaitingDecision, pending >= value - 1 {
                guidedWeekAwaitingDecision = nil
            }
        }
        .onChange(of: selectedDays) { _, _ in
            // Simple and Advanced share the chosen weekdays. Do not erase
            // Advanced workout details just because a day was toggled in Simple.
            // Advanced edits remain in their original positions when returning.
            sessionsPerWeek = selectedDays.count
            schedulePlanCheckpoint()
        }
        .onChange(of: equipment) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: weeklyTimeBudgetMinutes) { _, newValue in
            if mode == .advanced {
                let perSession = Double(newValue) / Double(max(1, selectedDays.count))
                advancedSessionMinutes = min(180, max(5, Int((perSession / 5).rounded()) * 5))
            }
            schedulePlanCheckpoint()
        }
        .onChange(of: step) { _, next in
            if studioFullscreenEditing, next != .week,
               composingAdvancedDay != nil {
                closeInlineWorkoutBuilder()
            }
            schedulePlanCheckpoint()
        }
        .onChange(of: selectedPlanWeekIndex) { old, new in
            // A day number is only unique *within its week*. Never let an
            // open inspector save day 3 into a newly selected week.
            if studioFullscreenEditing, old != new,
               composingAdvancedDay != nil {
                closeInlineWorkoutBuilder()
            }
            schedulePlanCheckpoint()
        }
        .onChange(of: simpleMinutes) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: simpleActivities) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: editingWeekDay) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: composingAdvancedDay) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: selectingLibraryDay) { _, _ in schedulePlanCheckpoint() }
        .onChange(of: scenePhase) { _, _ in
            saveResumableDraft()
        }
        .onChange(
            of: sessionsPerWeek
        ) { _, newValue in
            let suggested =
                balancedDays(
                    count: newValue
                )
            if selectedDays.count !=
                newValue {
                selectedDays = suggested
            }
        }
    }

    // One presentation owner for the exit decision. A nested sheet can be
    // dropped by the iPad sheet host when other builder presentations are
    // registered. This local modal layer is independent of UIKit routing.
    private var planExitOverlay: some View {
        GeometryReader { viewport in
            ZStack {
                Color.black.opacity(0.32)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                    .onTapGesture { } // Block taps to the editor.
                ATHLTHDiscardDraftSheet(
                    kind: .trainingPlan,
                    onKeepEditing: {
                        planDiscardError = nil
                        showingPlanExitSheet = false
                    },
                    onSaveDraftAndClose: {
                        planDiscardError = nil
                        guard saveResumableDraft() else {
                            planDiscardError = creationError ??
                                ATHLTHLocalization.choose(
                                    english: "Could not save the draft. Your plan is still open.",
                                    norwegian: "Kunne ikke lagre utkastet. Planen er fortsatt åpen."
                                )
                            creationError = nil
                            return
                        }
                        draftStore.setEditing(false,
                            userID: session.profile.userID, draftID: draftID)
                        showingPlanExitSheet = false
                        dismiss()
                    },
                    onDiscard: {
                        planDiscardError = nil
                        guard draftStore.deleteDraft(
                            userID: session.profile.userID, draftID: draftID
                        ) else {
                            planDiscardError = ATHLTHLocalization.choose(
                                english: "The draft could not be deleted. Nothing was discarded.",
                                norwegian: "Utkastet kunne ikke slettes. Ingenting ble forkastet."
                            )
                            return
                        }
                        deliberatelyDiscardedPlanDraft = true
                        pendingPlanCheckpoint?.cancel()
                        showingPlanExitSheet = false
                        dismiss()
                    },
                    errorMessage: planDiscardError,
                    embedded: true
                )
                .frame(width: min(460, max(0, viewport.size.width - 32)),
                       height: min(500, max(0, viewport.size.height - 32)))
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 24, y: 10)
                .accessibilityAddTraits(.isModal)
                .accessibilityIdentifier("athlth-plan-exit-decision")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // A stable identity is held until the native dismissal callback arrives.
    // A second request cannot re-present an already dismissing iPad sheet.
    private enum StudioPlanSheet: Identifiable {
        case goal, design, coach, consent
        case preview(GuidedAIFillPreview)
        case day(WeekDayEditorSelection)
        case place(WeekDayEditorSelection)
        case add(AdvancedAddDestination)
        case library(WeekDayEditorSelection)

        var id: String {
            switch self {
            case .goal: return "goal"
            case .design: return "design"
            case .coach: return "coach"
            case .consent: return "consent"
            case .preview(let item): return "preview-" + item.id.uuidString
            case .day(let item): return "day-" + String(item.id)
            case .place(let item): return "place-" + String(item.id)
            case .add(let item): return "add-" + item.id.uuidString
            case .library(let item): return "library-" + String(item.id)
            }
        }
    }

    @State private var studioPresentedSheet: StudioPlanSheet?
    @State private var studioSheetInFlight: StudioPlanSheet?

    private var requestedStudioSheet: StudioPlanSheet? {
        guard studioFullscreenEditing else { return nil }
        if showingNewGoalFromPlan { return .goal }
        if showingPlanDesignLab { return .design }
        if showingAIBuilder { return .coach }
        if showingGuidedAIConsent { return .consent }
        if let guidedAIFillPreview { return .preview(guidedAIFillPreview) }
        if let editingWeekDay { return .day(editingWeekDay) }
        if let editingTrainingPlaceDay { return .place(editingTrainingPlaceDay) }
        if let advancedAddDestination { return .add(advancedAddDestination) }
        if let selectingLibraryDay { return .library(selectingLibraryDay) }
        return nil
    }

    private func reconcileStudioSheet() {
        guard studioFullscreenEditing else { return }
        let requested = requestedStudioSheet
        switch ATHLTHPlanModalTransitionPolicy.action(
            requestedID: requested?.id, inFlightID: studioSheetInFlight?.id,
            isPresented: studioPresentedSheet != nil
        ) {
        case .present:
            studioSheetInFlight = requested
            studioPresentedSheet = requested
        case .dismiss:
            studioPresentedSheet = nil
        case .none:
            break
        }
    }

    private func finishStudioSheetDismissal() {
        guard let dismissed = studioSheetInFlight else { return }
        // Accept native dismissal unconditionally. A transient inactive
        // phase during iPad presentation is not a reason to re-open it.
        studioPresentedSheet = nil
        switch dismissed {
        case .goal:
            showingNewGoalFromPlan = false
            // Link the actual newly created goal, not an illustrated preset.
            if let newGoal = goalStore.activeGoals.first(where: {
                $0.status == .active && !goalIDsBeforeCreation.contains($0.id)
            }) {
                selectedGoalIDs = [newGoal.id]
            }
            goalIDsBeforeCreation.removeAll()
        case .design:
            showingPlanDesignLab = false
        case .coach:
            showingAIBuilder = false
            // Coach-created plans use exactly the same persisted preview
            // and navigation flow as manually created plans.
            if createdPlanID != nil {
                showingCreatedPlan = true
            }
        case .consent:
            showingGuidedAIConsent = false
        case .preview(let item):
            if guidedAIFillPreview?.id == item.id { guidedAIFillPreview = nil }
        case .day(let selection):
            if editingWeekDay?.id == selection.id { editingWeekDay = nil }
            if let pendingTrainingPlaceDay {
                self.pendingTrainingPlaceDay = nil
                editingTrainingPlaceDay = pendingTrainingPlaceDay
            } else if let pendingStudioDay {
                self.pendingStudioDay = nil
                composingAdvancedDay = pendingStudioDay
            } else if let pendingLibraryDay {
                self.pendingLibraryDay = nil
                selectingLibraryDay = pendingLibraryDay
            }
        case .place(let selection):
            if editingTrainingPlaceDay?.id == selection.id { editingTrainingPlaceDay = nil }
            if let reopenDayAfterPlace {
                self.reopenDayAfterPlace = nil
                editingWeekDay = reopenDayAfterPlace
            }
        case .add(let destination):
            if advancedAddDestination?.id == destination.id { advancedAddDestination = nil }
        case .library(let selection):
            if selectingLibraryDay?.id == selection.id {
                selectingLibraryDay = nil
                selectingExtraFromLibrary = false
            }
        }
        studioSheetInFlight = nil
        schedulePlanCheckpoint()
        Task { @MainActor in
            await Task.yield()
            reconcileStudioSheet()
        }
    }

    // Bound SwiftUI metadata for the large wizard and its nine routes.
    private func studioSheetContent(_ route: StudioPlanSheet) -> AnyView {
        switch route {
        case .goal:
            return AnyView(GoalCreationView())
        case .design:
            return AnyView(ATHLTHPlanDesignLabView())
        case .coach:
            return AnyView(studioCoachBuilderSheet)
        case .consent:
            return AnyView(studioCoachConsentSheet)
        case .preview(let preview):
            return AnyView(guidedAIFillReview(preview))
        case .day(let selection):
            return AnyView(planDayActionsSheet(for: selection.id))
        case .place(let selection):
            return AnyView(ATHLTHPlanTrainingPlacePicker(
                initial: weekDayEdits[weekDayKey(selection.id)]?.trainingPlace
            ) { place in
                updateWeekDay(selection.id) { edit in
                    edit.trainingPlace = place
                }
                editingTrainingPlaceDay = nil
            })
        case .add(let destination):
            return AnyView(advancedPlanAddSheet(destination))
        case .library(let selection):
            return AnyView(ATHLTHPlanWorkoutLibraryPicker { workout in
                assignLibraryWorkout(workout, to: selection.id, asExtra: selectingExtraFromLibrary)
                selectingExtraFromLibrary = false
                selectingLibraryDay = nil
            })
        }
    }

    private var studioCoachBuilderSheet: some View {
            AIProgramBuilderView(
                mode: .generate,
                // Coach selected on the start screen must collect its own
                // intake. Seeded AI for legacy drafts keeps its wizard values.
                seed: aiBuilderSeed,
                onProgramCreatedPlanID: { id in
                    createdPlanID = id
                    completedPlanCreation = true
                    draftStore.clear(userID: session.profile.userID, draftID: draftID)
                }
            )
    }

    private var coachEditableKeys: Set<Int> {
        guard weekCount > 0 else { return [] }
        let keys = Set(1...(weekCount * 7))
        guard isEditingExisting, !editingReusablePlan else { return keys }
        let today = Calendar.current.startOfDay(for: Date())
        return Set(keys.filter { key in
            dateForWeekDay((key - 1) % 7 + 1, weekIndex: (key - 1) / 7) >= today
        })
    }

    private var coachRemainingKeys: Set<Int> {
        let editable = coachEditableKeys
        return Set((0..<weekCount).flatMap { week in
            advancedWeekItems(for: week).compactMap { day -> Int? in
                let key = weekDayKey(day.weekday, weekIndex: week)
                guard editable.contains(key), day.workouts.isEmpty,
                      weekDayEdits[key]?.isRestDay != true else { return nil }
                return key
            }
        })
    }

    private var coachReplacementKeys: Set<Int> {
        switch coachPlanScope {
        case .selected: return (coachFillScope ?? []).intersection(coachEditableKeys)
        case .remaining: return coachRemainingKeys
        case .entire: return coachEditableKeys
        }
    }

    private func coachScopeRow(_ scope: CoachPlanScope, title: String,
                               detail: String, icon: String, enabled: Bool = true) -> some View {
        Button { coachPlanScope = scope } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(width: 42, height: 42)
                    .background(ATHLTHTrainDesign.paleGold, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                    Text(detail).font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                Image(systemName: coachPlanScope == scope ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(coachPlanScope == scope ? ATHLTHTrainDesign.bronze : ATHLTHTrainDesign.secondary)
                    .font(.system(size: 20))
                    .accessibilityHidden(true)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(coachPlanScope == scope ? ATHLTHPlanDesign.selectedSurface : ATHLTHPlanDesign.surface,
                        in: RoundedRectangle(cornerRadius: 15))
            .overlay {
                RoundedRectangle(cornerRadius: 15)
                    .strokeBorder(coachPlanScope == scope ? ATHLTHTrainDesign.bronze : ATHLTHTrainDesign.rule.opacity(0.45), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityAddTraits(coachPlanScope == scope ? .isSelected : [])
    }

    private var inheritedCoachMix: (mix: ATHLTHCoachActivityMix, percent: Int) {
        func kind(_ focus: TrainingPlanFocus) -> WorkoutKind? {
            switch focus {
            case .strength, .hypertrophy: return .strength
            case .running, .endurance: return .running
            default: return nil
            }
        }
        if let secondaryFocus, let primary = kind(focus), let secondary = kind(secondaryFocus),
           primary != secondary {
            return (.strengthRunning, primary == .strength ? focusWeight : 100 - focusWeight)
        }
        if focus == .hybrid { return (.strengthRunning, 50) }
        switch kind(focus) {
        case .strength?: return (.strength, 100)
        case .running?: return (.running, 100)
        default: return (.inherit, 50)
        }
    }

    private var coachMultiDate: Bool {
        coachPlanScope != .selected || (coachFillScope?.count ?? 0) > 1
    }

    private var inheritedModeWeights: [ATHLTHCoachMode: Int] {
        let mix = inheritedCoachMix
        return Dictionary(uniqueKeysWithValues: mix.mix.weights(primaryPercent: mix.percent).compactMap { pair in
            ATHLTHCoachMode(rawValue: pair.key.rawValue).map { ($0, pair.value) }
        })
    }

    private var effectiveCoachModes: [ATHLTHCoachMode: Int] {
        coachModeWeights.isEmpty ? inheritedModeWeights : coachModeWeights
    }

    private var availableCoachSessionFocuses: [ATHLTHCoachSessionFocus] {
        guard !coachModeWeights.isEmpty else { return ATHLTHCoachSessionFocus.allCases }
        guard coachModeWeights.count == 1, let mode = coachModeWeights.keys.first else { return [.automatic] }
        return ATHLTHCoachSessionFocus.allCases.filter {
            if $0 == .automatic { return true }
            let focus = $0.resolvedFocus(aiTrainingFocus)
            switch mode {
            case .strength: return focus == .strength
            case .running: return focus == .running
            case .walking: return focus == .walking
            default: return false
            }
        }
    }

    private func coachModeTile(_ mode: ATHLTHCoachMode) -> some View {
        let chosen = coachModeWeights[mode] != nil
        return Button {
            if coachMultiDate {
                coachModeWeights = ATHLTHCoachModeAllocation.toggle(mode, in: coachModeWeights)
            } else {
                coachModeWeights = chosen ? [:] : [mode: 100]
            }
            coachSessionFocus = .automatic
        } label: {
            HStack(spacing: 8) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(width: 23)
                Text(mode.title)
                    .font(.subheadline.weight(chosen ? .semibold : .regular))
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if chosen {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .background(chosen ? ATHLTHTrainDesign.paleGold.opacity(0.65) : ATHLTHTrainDesign.canvas,
                        in: RoundedRectangle(cornerRadius: 11))
            .overlay {
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(chosen ? ATHLTHTrainDesign.bronze : Color.clear, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func coachBalanceColor(_ index: Int) -> Color {
        [ATHLTHTrainDesign.bronze, Color(red: 0.69, green: 0.58, blue: 0.38),
         Color(red: 0.82, green: 0.75, blue: 0.60), Color(red: 0.44, green: 0.40, blue: 0.34),
         Color(red: 0.88, green: 0.82, blue: 0.70)][index % 5]
    }

    private func coachBalanceButton(_ mode: ATHLTHCoachMode, delta: Int) -> some View {
        let current = coachModeWeights[mode, default: 1]
        let limit = 100 - (coachModeWeights.count - 1) * 5
        return Button {
            coachModeWeights = ATHLTHCoachModeAllocation.setting(mode, percent: current + delta, in: coachModeWeights)
        } label: {
            Image(systemName: delta < 0 ? "minus" : "plus")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(width: 44, height: 44)
                .background(ATHLTHTrainDesign.canvas, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(delta < 0 ? current <= 5 : current >= limit)
        .accessibilityLabel(ATHLTHLocalization.choose(
            english: delta < 0 ? "Decrease " + mode.title : "Increase " + mode.title,
            norwegian: delta < 0 ? "Reduser " + mode.title : "Øk " + mode.title))
    }

    private var coachMixControls: some View {
        let primary: [ATHLTHCoachMode] = [.strength, .running, .walking, .cycling, .mobility, .circuit]
        let visible = coachShowsAllModes ? ATHLTHCoachMode.allCases :
            primary + ATHLTHCoachMode.allCases.filter { !primary.contains($0) && coachModeWeights[$0] != nil }
        let ordered = ATHLTHCoachMode.allCases.filter { coachModeWeights[$0] != nil }
        let count = max(0, guidedWeeklyTarget * weekCount)
        let totals = ATHLTHCoachModeAllocation.targets(weights: coachModeWeights, total: count)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(ATHLTHLocalization.choose(english: "Training", norwegian: "Treningsinnhold"))
                    .font(.system(size: 23, weight: .semibold, design: .serif))
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                Spacer()
                if !ordered.isEmpty {
                    Button(ATHLTHLocalization.choose(english: "Reset", norwegian: "Nullstill")) {
                        coachModeWeights = [:]
                        coachSessionFocus = .automatic
                    }
                    .font(.caption.weight(.medium)).tint(ATHLTHTrainDesign.bronze)
                }
            }
            Button {
                coachModeWeights = [:]
                coachSessionFocus = .automatic
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles").foregroundStyle(ATHLTHTrainDesign.bronze)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(english: "Recommended for me", norwegian: "Anbefalt for meg"))
                            .font(.subheadline.weight(.semibold))
                        Text(ATHLTHLocalization.choose(english: "Coach uses your goals and plan preferences.", norwegian: "Coach bruker målene og valgene i planen."))
                            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: ordered.isEmpty ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                }
                .padding(12)
                .background(ordered.isEmpty ? ATHLTHTrainDesign.paleGold.opacity(0.52) : ATHLTHTrainDesign.canvas,
                            in: RoundedRectangle(cornerRadius: 13))
            }
            .buttonStyle(.plain)
            Text(ATHLTHLocalization.choose(english: "Or select your activities", norwegian: "Eller velg treningsformer"))
                .font(.caption.weight(.medium)).foregroundStyle(ATHLTHTrainDesign.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 7)], spacing: 7) {
                ForEach(visible) { mode in coachModeTile(mode) }
            }
            Button {
                coachShowsAllModes.toggle()
            } label: {
                HStack(spacing: 5) {
                    Text(coachShowsAllModes
                         ? ATHLTHLocalization.choose(english: "Show fewer", norwegian: "Vis færre")
                         : ATHLTHLocalization.choose(english: "All activities", norwegian: "Alle treningsformer"))
                    Image(systemName: coachShowsAllModes ? "chevron.up" : "chevron.down")
                        .font(.caption2)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
            if coachMultiDate && ordered.count > 1 {
                Divider()
                HStack {
                    Text(ATHLTHLocalization.choose(english: "Training balance", norwegian: "Treningsbalanse"))
                        .font(.headline)
                    Spacer()
                    Button(ATHLTHLocalization.choose(english: "Equal", norwegian: "Lik fordeling")) {
                        coachModeWeights = ATHLTHCoachModeAllocation.normalized(
                            Dictionary(uniqueKeysWithValues: ordered.map { ($0, 1) }))
                    }
                    .font(.caption.weight(.medium)).tint(ATHLTHTrainDesign.bronze)
                }
                GeometryReader { proxy in
                    HStack(spacing: 2) {
                        ForEach(Array(ordered.enumerated()), id: \.element) { pair in
                            Rectangle()
                                .fill(coachBalanceColor(pair.offset))
                                .frame(width: max(0, proxy.size.width - CGFloat(ordered.count - 1) * 2)
                                    * CGFloat(coachModeWeights[pair.element, default: 0]) / 100)
                        }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 10)
                .accessibilityHidden(true)
                ForEach(Array(ordered.enumerated()), id: \.element) { pair in
                    let mode = pair.element
                    HStack(spacing: 8) {
                        Circle().fill(coachBalanceColor(pair.offset)).frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(mode.title).font(.subheadline.weight(.medium))
                            Text(ATHLTHLocalization.choose(
                                english: "About \(totals[mode, default: 0]) of \(count) sessions",
                                norwegian: "Ca. \(totals[mode, default: 0]) av \(count) økter"))
                                .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                        }
                        Spacer(minLength: 2)
                        coachBalanceButton(mode, delta: -5)
                        Text("\(coachModeWeights[mode, default: 0])%")
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                            .frame(minWidth: 39)
                        coachBalanceButton(mode, delta: 5)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityAdjustableAction { direction in
                        let current = coachModeWeights[mode, default: 1]
                        switch direction {
                        case .increment: coachModeWeights = ATHLTHCoachModeAllocation.setting(mode, percent: current + 5, in: coachModeWeights)
                        case .decrement: coachModeWeights = ATHLTHCoachModeAllocation.setting(mode, percent: current - 5, in: coachModeWeights)
                        @unknown default: break
                        }
                    }
                }
                Text(ATHLTHLocalization.choose(english: "100% of planned sessions. Coach accounts for existing workouts and rounding.", norwegian: "100 % av øktene. Coach tar hensyn til eksisterende økter og avrunding."))
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
            if ordered.contains(.hiit) {
                Toggle(isOn: $coachBikeEquipmentConfirmed) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ATHLTHLocalization.choose(english: "I have access to a stationary bike", norwegian: "Jeg har tilgang til ergometersykkel"))
                            .font(.subheadline.weight(.medium))
                        Text(ATHLTHLocalization.choose(english: "Coach may create controlled bike intervals if your recent cycling history supports them.", norwegian: "Coach kan sette sammen kontrollerte sykkelintervaller hvis nylig sykkeltrening gir grunnlag for det."))
                            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                }
                .tint(ATHLTHTrainDesign.bronze)
            }
            if ordered.contains(where: \.requiresLibraryRecipe) {
                Text(ATHLTHLocalization.choose(english: "Some sport-specific modes need a compatible library workout.", norwegian: "Enkelte idrettsspesifikke treningsformer trenger en egnet økt fra biblioteket."))
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 15))
    }

    private var studioCoachConsentSheet: some View {
        let selected = (coachFillScope ?? []).intersection(coachEditableKeys)
        let remaining = coachRemainingKeys
        let editable = coachEditableKeys
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    Text("ATHLTH / COACH")
                        .font(.caption2.weight(.semibold)).tracking(2)
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                    Text(ATHLTHLocalization.choose(english: "What should Coach plan?", norwegian: "Hva skal Coach planlegge?"))
                        .font(.system(size: 27, weight: .semibold, design: .serif))
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                    Text(ATHLTHLocalization.choose(english: "Based on your goals, equipment and \(guidedWeeklyTarget) workouts per week.", norwegian: "Basert på målene dine, utstyret ditt og \(guidedWeeklyTarget) økter i uken."))
                        .font(.subheadline).foregroundStyle(ATHLTHTrainDesign.secondary)
                    if !selected.isEmpty {
                        coachScopeRow(.selected,
                            title: selected.count == 1
                                ? ATHLTHLocalization.choose(english: "This day", norwegian: "Denne dagen")
                                : ATHLTHLocalization.choose(english: "Selected days", norwegian: "Valgte dager"),
                            detail: ATHLTHLocalization.choose(english: "Plan only the selected dates.", norwegian: "Planlegg kun valgte datoer. Behold resten."),
                            icon: "calendar")
                    }
                    coachScopeRow(.remaining,
                        title: ATHLTHLocalization.choose(english: "Fill the rest of the plan", norwegian: "Fyll ut resten av planen"),
                        detail: remaining.isEmpty
                            ? ATHLTHLocalization.choose(english: "No empty dates remain.", norwegian: "Ingen tomme dager igjen.")
                            : ATHLTHLocalization.choose(english: "Keep existing workouts and rest days. Complete the weekly target.", norwegian: "Behold øktene og hviledagene dine. Fyll opp til ukemålet."),
                        icon: "calendar.badge.plus", enabled: !remaining.isEmpty)
                    coachScopeRow(.entire,
                        title: ATHLTHLocalization.choose(english: "Rebuild the whole plan", norwegian: "Lag hele planen på nytt"),
                        detail: ATHLTHLocalization.choose(english: "New workouts and rest days, including already planned dates.", norwegian: "Nye økter og hviledager, også på dager du allerede har planlagt."),
                        icon: "arrow.clockwise", enabled: !editable.isEmpty)
                    coachMixControls
                    VStack(alignment: .leading, spacing: 9) {
                        Text(ATHLTHLocalization.choose(english: "Training focus", norwegian: "Hva vil du trene?"))
                            .font(.subheadline.weight(.semibold))
                        Picker(ATHLTHLocalization.choose(english: "Focus", norwegian: "Fokus"), selection: $coachSessionFocus) {
                            ForEach(availableCoachSessionFocuses) { option in
                                Text(option.title).tag(option)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(ATHLTHTrainDesign.bronze)
                        .disabled(availableCoachSessionFocuses.count <= 1)
                        .onChange(of: coachPlanScope) { _, _ in
                            if !coachMultiDate && coachModeWeights.count > 1 { coachModeWeights = [:] }
                            if !availableCoachSessionFocuses.contains(coachSessionFocus) { coachSessionFocus = .automatic }
                        }
                        Divider()
                        Text(ATHLTHLocalization.choose(english: "What do you want to improve?", norwegian: "Hva vil du bli bedre på?"))
                            .font(.subheadline.weight(.semibold))
                        TextField(ATHLTHLocalization.choose(english: "E.g. stronger squat, better 5 km time", norwegian: "F.eks. sterkere knebøy, bedre tid på 5 km"), text: $coachSessionGoal, axis: .vertical)
                            .font(.subheadline)
                            .lineLimit(2...4)
                            .onChange(of: coachSessionGoal) { _, value in
                                if value.count > 500 { coachSessionGoal = String(value.prefix(500)) }
                            }
                        Text(ATHLTHLocalization.choose(english: "Optional. Coach uses this together with your plan and available equipment.", norwegian: "Valgfritt. Coach bruker dette sammen med planen og tilgjengelig utstyr."))
                            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 15))
                    if coachPlanScope == .entire {
                        Label(ATHLTHLocalization.choose(english: "Existing planned workouts may be replaced after approval.", norwegian: "Eksisterende planlagte økter kan erstattes etter godkjenning."),
                              systemImage: "exclamationmark.circle")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                    }
                    Text(ATHLTHLocalization.choose(english: "Your goal, plan and equipment are processed on this device. Review suggestions before applying.", norwegian: "Mål, plan og utstyr behandles lokalt på enheten. Se gjennom forslag før du tar dem i bruk."))
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    if isEditingExisting && !editingReusablePlan {
                        Text(ATHLTHLocalization.choose(english: "Past dates are excluded.", norwegian: "Tidligere datoer er utelatt."))
                            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                }
                .padding(20)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) {
                        showingGuidedAIConsent = false
                        coachFillScope = nil
                        coachReturnToReview = false
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    showingGuidedAIConsent = false
                    Task { await generateGuidedAISuggestions() }
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Prepare suggestions", norwegian: "Lag forslag"), systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHPlanDesign.accentInk)
                .disabled(isGuidedAIFilling || coachReplacementKeys.isEmpty)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(ATHLTHPlanDesign.canvas)
            }
        }
        .presentationDetents([.large])
        .tint(ATHLTHPlanDesign.accentInk)
    }

    @ViewBuilder
    private func advancedPlanAddSheet(_ destination: AdvancedAddDestination) -> some View {
            if destination.kind == .stretching {
                ATHLTHAdvancedStretchingPickerView(
                    phase: destination.phase,
                    onClose: { advancedAddDestination = nil }
                ) { blocks in
                    insertGuidedLibraryExercise(
                        blocks, day: destination.day, week: destination.week,
                        workoutIndex: destination.workoutIndex
                    )
                    advancedAddDestination = nil
                }
            } else {
                ATHLTHAdvancedPlanAddContentView(
                    initialKind: destination.kind,
                    phase: destination.phase,
                    onClose: { advancedAddDestination = nil },
                    onExercise: { blocks in
                        insertGuidedLibraryExercise(
                            blocks, day: destination.day, week: destination.week,
                            workoutIndex: destination.workoutIndex)
                        advancedAddDestination = nil
                    },
                    onWorkout: { workout in
                        insertGuidedLibraryWorkout(
                            workout, day: destination.day, week: destination.week)
                        advancedAddDestination = nil
                    }
                )
            }
    }

    @ViewBuilder
    private var planPresentations: some View {
        if studioFullscreenEditing {
            AnyView(studioPlanAlerts)
        } else {
            AnyView(phonePlanPresentations)
        }
    }

    private var studioPlanAlerts: some View {
        AnyView(planSecondaryObservers)
        .alert(
            ATHLTHLocalization.choose(
                english: "Could not create plan",
                norwegian: "Kunne ikke opprette planen"
            ),
            isPresented:
                Binding(
                    get: {
                        creationError != nil
                    },
                    set: { shown in
                        if !shown {
                            creationError = nil
                        }
                    }
                )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(creationError ?? "")
        }
        .alert(ATHLTHLocalization.choose(english: "Clear planned day?", norwegian: "Slette planleggingen for dagen?"),
               isPresented: Binding(get: { pendingClearDay != nil }, set: { if !$0 { pendingClearDay = nil } })) {
            Button(ATHLTHLocalization.choose(english: "Delete", norwegian: "Slett"), role: .destructive) {
                if let key = pendingClearDay { writePlanWorkouts([], key: key); saveResumableDraft() }
                pendingClearDay = nil
            }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) { pendingClearDay = nil }
        } message: {
            Text(ATHLTHLocalization.choose(english: "The date stays in the plan. Its workouts and rest-day designation are removed.", norwegian: "Datoen beholdes i planen, men øktene og eventuell hviledag fjernes."))
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Unfinished weeks", norwegian: "Uker som ikke er ferdig"), isPresented: $showingGuidedFinishOptions, titleVisibility: .visible) {
            if firstCompletedGuidedWeek != nil {
                Button(ATHLTHLocalization.choose(english: "Copy first completed week", norwegian: "Kopier første utfylte uke")) { copyFirstGuidedWeekAndReview() }
            }
            Button(ATHLTHLocalization.choose(english: "Ask ATHLTH Coach to fill remaining dates", norwegian: "Be ATHLTH Coach fylle ut resten")) { startCoachRemaining(returnToReview: true) }
            Button(ATHLTHLocalization.choose(english: "Go to summary anyway", norwegian: "Gå til sammendrag")) { openGuidedSummary() }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(english: "Some weeks contain fewer planned workouts than your original target.", norwegian: "Noen uker har færre planlagte økter enn du valgte i oppsettet."))
        }
        .alert(
            ATHLTHLocalization.choose(
                english: "Automatic plan fill", norwegian: "Automatisk utfylling"),
            isPresented: Binding(
                get: { guidedAIError != nil },
                set: { if !$0 { guidedAIError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { guidedAIError = nil }
        } message: {
            Text(guidedAIError ?? "")
        }
    }

    private var phonePlanPresentations: some View {
        AnyView(planSecondaryObservers)
        .alert(
            ATHLTHLocalization.choose(
                english: "Could not create plan",
                norwegian: "Kunne ikke opprette planen"
            ),
            isPresented:
                Binding(
                    get: {
                        creationError != nil
                    },
                    set: { shown in
                        if !shown {
                            creationError = nil
                        }
                    }
                )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(creationError ?? "")
        }
        .sheet(isPresented: $showingNewGoalFromPlan.keepingPresentedWhenInactive(scenePhase), onDismiss: {
            // Link the actual newly created goal, not an illustrated preset.
            if let newGoal = goalStore.activeGoals.first(where: {
                $0.status == .active && !goalIDsBeforeCreation.contains($0.id)
            }) {
                selectedGoalIDs = [newGoal.id]
            }
            goalIDsBeforeCreation.removeAll()
        }) {
            GoalCreationView()
        }
        .sheet(isPresented: $showingPlanDesignLab.keepingPresentedWhenInactive(scenePhase)) {
            ATHLTHPlanDesignLabView()
        }
        .fullScreenCover(isPresented: $showingAIBuilder.keepingPresentedWhenInactive(scenePhase), onDismiss: {
            // Coach-created plans use exactly the same persisted preview
            // and navigation flow as manually created plans.
            if createdPlanID != nil {
                showingCreatedPlan = true
            }
        }) {
            studioCoachBuilderSheet
        }
        .alert(ATHLTHLocalization.choose(english: "Clear planned day?", norwegian: "Slette planleggingen for dagen?"),
               isPresented: Binding(get: { pendingClearDay != nil }, set: { if !$0 { pendingClearDay = nil } })) {
            Button(ATHLTHLocalization.choose(english: "Delete", norwegian: "Slett"), role: .destructive) {
                if let key = pendingClearDay { writePlanWorkouts([], key: key); saveResumableDraft() }
                pendingClearDay = nil
            }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) { pendingClearDay = nil }
        } message: {
            Text(ATHLTHLocalization.choose(english: "The date stays in the plan. Its workouts and rest-day designation are removed.", norwegian: "Datoen beholdes i planen, men øktene og eventuell hviledag fjernes."))
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Unfinished weeks", norwegian: "Uker som ikke er ferdig"), isPresented: $showingGuidedFinishOptions, titleVisibility: .visible) {
            if firstCompletedGuidedWeek != nil {
                Button(ATHLTHLocalization.choose(english: "Copy first completed week", norwegian: "Kopier første utfylte uke")) { copyFirstGuidedWeekAndReview() }
            }
            Button(ATHLTHLocalization.choose(english: "Ask ATHLTH Coach to fill remaining dates", norwegian: "Be ATHLTH Coach fylle ut resten")) { startCoachRemaining(returnToReview: true) }
            Button(ATHLTHLocalization.choose(english: "Go to summary anyway", norwegian: "Gå til sammendrag")) { openGuidedSummary() }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(english: "Some weeks contain fewer planned workouts than your original target.", norwegian: "Noen uker har færre planlagte økter enn du valgte i oppsettet."))
        }
        .sheet(isPresented: $showingGuidedAIConsent.keepingPresentedWhenInactive(scenePhase)) {
            studioCoachConsentSheet
        }
        .sheet(item: $guidedAIFillPreview.keepingPresentedItemWhenInactive(scenePhase)) { preview in
            guidedAIFillReview(preview)
        }
        .alert(
            ATHLTHLocalization.choose(
                english: "Automatic plan fill", norwegian: "Automatisk utfylling"),
            isPresented: Binding(
                get: { guidedAIError != nil },
                set: { if !$0 { guidedAIError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { guidedAIError = nil }
        } message: {
            Text(guidedAIError ?? "")
        }
        .sheet(item: $editingWeekDay.keepingPresentedItemWhenInactive(scenePhase), onDismiss: {
            if let pendingTrainingPlaceDay {
                self.pendingTrainingPlaceDay = nil
                editingTrainingPlaceDay = pendingTrainingPlaceDay
            } else if let pendingStudioDay {
                self.pendingStudioDay = nil
                composingAdvancedDay = pendingStudioDay
            } else if let pendingLibraryDay {
                self.pendingLibraryDay = nil
                selectingLibraryDay = pendingLibraryDay
            }
        }) { selection in
            planDayActionsSheet(for: selection.id)
        }
        .sheet(item: $editingTrainingPlaceDay.keepingPresentedItemWhenInactive(scenePhase), onDismiss: {
            if let reopenDayAfterPlace {
                self.reopenDayAfterPlace = nil
                editingWeekDay = reopenDayAfterPlace
            }
        }) { selection in
            ATHLTHPlanTrainingPlacePicker(
                initial: weekDayEdits[weekDayKey(selection.id)]?.trainingPlace
            ) { place in
                updateWeekDay(selection.id) { edit in
                    edit.trainingPlace = place
                }
                editingTrainingPlaceDay = nil
            }
        }
        .sheet(item: $advancedAddDestination.keepingPresentedItemWhenInactive(scenePhase)) { destination in
            advancedPlanAddSheet(destination)
        }
        .sheet(item: $selectingLibraryDay.keepingPresentedItemWhenInactive(scenePhase)) { selection in
            ATHLTHPlanWorkoutLibraryPicker { workout in
                assignLibraryWorkout(workout, to: selection.id, asExtra: selectingExtraFromLibrary)
                selectingExtraFromLibrary = false
                selectingLibraryDay = nil
            }
        }
        // iPhone retains the original modal presentation. On iPad Studio,
        // the identical workout builder is embedded in the right-hand pane.
        .sheet(item: Binding(
            get: { studioFullscreenEditing ? nil : composingAdvancedDay },
            set: { destination in
                // UIKit may write nil when a sheet host is suspended. This
                // is NOT an athlete's request to close or go back a step.
                // Keep the exact day/workout editor binding alive.
                if ATHLTHPlanEditorContinuityPolicy.shouldKeepNestedEditor(
                    sceneIsActive: scenePhase == .active,
                    incomingSelectionIsNil: destination == nil
                ) {
                    return
                }
                composingAdvancedDay = destination
            }
        ), onDismiss: {
            // Do not reset the editor's selected phase, focused block or
            // quick-add context in the middle of a background transition.
            if scenePhase == .active {
                resetWorkoutComposerContext()
            }
        }) { selection in
            plannedWorkoutBuilder(for: selection)
                .interactiveDismissDisabled()
        }
    }

    private func resetWorkoutComposerContext() {
        quickStudioOption = nil
        studioInitialQuickAdd = nil
        studioInitialPhase = nil
        editingFocusedBlockIndex = nil
        addingExtraWorkout = false
    }

    private func closeInlineWorkoutBuilder() {
        // Only close the inline panel; never dismiss the parent plan or
        // discard its week/day selections.
        composingAdvancedDay = nil
        resetWorkoutComposerContext()
    }

    /// The *same* iPhone workout builder, including block validation, shared
    /// exercise catalog, template copy, and draft persistence.
    private func plannedWorkoutBuilder(
        for selection: WeekDayEditorSelection,
        onClose: (() -> Void)? = nil
    ) -> some View {
            WorkoutTemplateBuilderView(
                initialTitle: quickStudioOption?.title ??
                    (addingExtraWorkout ? "" : (selectedWorkoutForEditor(day: selection.id)?.title ?? "")),
                initialBlocks: quickStudioOption.map { quickDaySeed($0) } ??
                    (addingExtraWorkout ? [] : (selectedWorkoutForEditor(day: selection.id)?.blocks ?? [])),
                initialRouteID: addingExtraWorkout ? nil : selectedWorkoutForEditor(day: selection.id)?.routeID,
                initialQuickAdd: studioInitialQuickAdd,
                initialPhase: studioInitialPhase,
                initialFocusedBlockIndex: addingExtraWorkout ? nil : editingFocusedBlockIndex,
                openFocusedStepEditor: !addingExtraWorkout && editingFocusedBlockIndex != nil,
                initialExtras: ATHLTHWorkoutPlannerExtras(
                    gearIDs: addingExtraWorkout ? nil : selectedWorkoutForEditor(day: selection.id)?.gearIDs,
                    spotifyPlaylist: addingExtraWorkout ? nil : selectedWorkoutForEditor(day: selection.id)?.spotifyPlaylist,
                    spotifyAutoplayOnStart: addingExtraWorkout ? nil : selectedWorkoutForEditor(day: selection.id)?.spotifyAutoplayOnStart,
                    spotifyIntervalTrack: addingExtraWorkout ? nil : selectedWorkoutForEditor(day: selection.id)?.spotifyIntervalTrack,
                    audioCoachConfiguration: addingExtraWorkout ? nil : selectedWorkoutForEditor(day: selection.id)?.audioCoachConfiguration,
                    routeAlertConfiguration: addingExtraWorkout ? nil : selectedWorkoutForEditor(day: selection.id)?.routeAlertConfiguration,
                    ghostTargetDurationSeconds: addingExtraWorkout ? nil : selectedWorkoutForEditor(day: selection.id)?.ghostTargetDurationSeconds,
                    ghostUpdates: addingExtraWorkout ? nil : selectedWorkoutForEditor(day: selection.id)?.ghostUpdates
                ),
                draftContext: "\(workoutDraftContextPrefix)-week-\(selectedPlanWeekIndex)-day-\(selection.id)-workout-\(addingExtraWorkout ? "new" : String(editingWorkoutIndex))",
                plannedDate: dateForWeekDay(selection.id, weekIndex: selectedPlanWeekIndex),
                planCopyDays: planCopyDayOptions(
                    excluding: selection.id, sourceWeekIndex: selectedPlanWeekIndex
                ),
                initialCopyWeekIndex: selectedPlanWeekIndex,
                onCopyToPlan: { name, blocks, routeID, minutes, keys, extras in
                    copyComposedWorkout(
                        name: name, blocks: blocks, routeID: routeID,
                        duration: minutes, targets: keys,
                        extras: extras,
                        sourceDay: selection.id, sourceWeek: selectedPlanWeekIndex
                    )
                },
                onSaveToPlan: { name, blocks, routeID, minutes, _, extras in
                    guard let minutes, (1...240).contains(minutes) else { return false }
                    var proposed = ATHLTHPlanStructuredWorkoutBlueprint(
                        title: name,
                        kind: workoutKind(for: blocks),
                        durationMinutes: minutes,
                        routeID: routeID,
                        blocks: blocks
                    )
                    proposed.gearIDs = extras.gearIDs
                    proposed.spotifyPlaylist = extras.spotifyPlaylist
                    proposed.spotifyAutoplayOnStart = extras.spotifyAutoplayOnStart
                    proposed.spotifyIntervalTrack = extras.spotifyIntervalTrack
        proposed.audioCoachConfiguration = extras.audioCoachConfiguration
        proposed.routeAlertConfiguration = extras.routeAlertConfiguration
        proposed.ghostTargetDurationSeconds = extras.ghostTargetDurationSeconds
        proposed.ghostUpdates = extras.ghostUpdates
                    if isEditingExisting && !addingExtraWorkout,
                       let previous = selectedWorkoutForEditor(day: selection.id) {
                        proposed.sourceSessionID = previous.sourceSessionID
                        proposed.startMinuteOfDay = previous.startMinuteOfDay
                    }
                    guard proposed.isValid else { return false }
                    updateWeekDay(selection.id) { edit in
                        edit.isRestDay = false
                        edit.removeAllWorkouts = false
                        if addingExtraWorkout {
                            // Keep a weekly blueprint as the first workout
                            // even when it has not yet been copied into this
                            // date's override. Adding another must append.
                            let hasExistingTemplate = !edit.removeTemplateDetail &&
                                structuredWorkoutsByDay[selection.id]?.isValid == true
                            if edit.detailedWorkout != nil || hasExistingTemplate {
                                edit.additionalDetailedWorkouts =
                                    (edit.additionalDetailedWorkouts ?? []) + [proposed]
                            } else {
                                edit.detailedWorkout = proposed
                                edit.kind = proposed.kind
                                edit.title = proposed.title
                                edit.durationMinutes = proposed.durationMinutes
                            }
                        } else if editingWorkoutIndex > 0,
                                  var extras = edit.additionalDetailedWorkouts,
                                  extras.indices.contains(editingWorkoutIndex - 1) {
                            extras[editingWorkoutIndex - 1] = proposed
                            edit.additionalDetailedWorkouts = extras
                        } else {
                            edit.detailedWorkout = proposed
                            edit.kind = proposed.kind
                            edit.title = name
                            edit.durationMinutes = proposed.durationMinutes
                        }
                        edit.removeTemplateDetail = false
                    }
                    addingExtraWorkout = false
                    return true
                },
                onCloseInline: onClose,
                compactPlanWorkoutSettings: onClose != nil
            )
    }

    // Kept separate from the main navigation body to avoid excessive
    // SwiftUI generic type-checking in the plan creation flow.
    @ViewBuilder
    private var createdPlanReviewDestination: some View {
        // Simple skips Advanced's method chooser and lands straight in
        // the actual Plan week view, without an extra success/question card.
        if mode == .basic, let createdPlanID {
            ScrollView {
                ATHLTHTrainPlanPremiumView(highlightedPlanID: createdPlanID)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 14)
            }
            .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Your training week", norwegian: "Din treningsuke"))
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                Button {
                    onCreated?(createdPlanID)
                    dismiss()
                } label: {
                    HStack {
                        Text(ATHLTHLocalization.choose(
                            english: "Done · Open Plan", norwegian: "Ferdig · Åpne Plan"))
                        Spacer()
                        Image(systemName: "arrow.right")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(16)
                    .background(ATHLTHTrainDesign.bronze.gradient,
                                in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(ATHLTHTrainDesign.canvas.opacity(0.98))
            }
        } else if let createdPlanID,
                   let savedPlan = session.trainingPlan(withID: createdPlanID) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Your plan has been saved",
                                    norwegian: "Treningsplanen er lagret"
                                ),
                                systemImage: "checkmark.seal.fill"
                            )
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)

                            Text(savedPlan.title)
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .foregroundStyle(ATHLTHPlanDesign.ink)

                            HStack(spacing: 12) {
                                Label("\(savedPlan.weeks.count) " +
                                      ATHLTHLocalization.choose(english: "weeks", norwegian: "uker"),
                                      systemImage: "calendar")
                                Label("\(savedPlan.weeks.first?.days.flatMap(\.sessions).count ?? 0) " +
                                      ATHLTHLocalization.choose(english: "sessions/week", norwegian: "økter/uke"),
                                      systemImage: "figure.run")
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.mutedText)

                            Text(ATHLTHLocalization.choose(
                                english: "You can review your workouts below. The entire plan is available under Train → Plan.",
                                norwegian: "Se gjennom øktene nedenfor. Hele planen finner du under Tren → Plan."
                            ))
                            .font(.subheadline)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(ATHLTHPlanDesign.surface,
                                    in: RoundedRectangle(cornerRadius: 22))
                        .padding(.horizontal, 18)
                        .padding(.top, 14)

                        ATHLTHTrainPlanPremiumView(highlightedPlanID: createdPlanID)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 14)
                    }
                    .background(
                        ATHLTHPremiumCanvas(
                            accent: ATHLTHTheme.accent.opacity(0.30)
                        )
                    )
                    .navigationTitle(
                        ATHLTHLocalization.choose(
                            english: "Review your plan",
                            norwegian: "Se over planen din"
                        )
                    )
                    .navigationBarTitleDisplayMode(.inline)
                    .safeAreaInset(edge: .bottom) {
                        Button {
                            onCreated?(createdPlanID)
                            dismiss()
                        } label: {
                            HStack {
                                Text(ATHLTHLocalization.choose(english: "Open in Plan", norwegian: "Åpne i Plan"))
                                    .font(.headline)
                                Spacer(minLength: 8)
                                Image(systemName: "arrow.right")
                            }
                            .foregroundStyle(.white)
                            .padding(18)
                            .frame(maxWidth: .infinity, minHeight: 58)
                            .background(ATHLTHTrainDesign.bronze.gradient, in: RoundedRectangle(cornerRadius: 18))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(.ultraThinMaterial)
                    }
                }
    }

    private enum ExistingPlanDestination: Hashable {
        case library
        case mine
    }

    // Keep each step behind a stable type boundary. The TestFlight 1.8.7
    // crash symbolicates to a giant wizardScroll<ConditionalContent<...>>
    // instantiation; even when a wizard is not visible, SwiftUI can request
    // its generic metadata during unrelated tab layout updates.
    @ViewBuilder
    private var content: some View {
        switch step {
        case .mode: // legacy checkpoint only
            AnyView(goalChoice)
        case .goal:
            AnyView(goalChoice)
        case .goalDetails:
            AnyView(goalDetailsStep)
        case .source:
            AnyView(sourceChoice)
        case .basics:
            AnyView(advancedScheduleStep)
        case .profile:
            AnyView(wizardScroll(AnyView(profileStep))) // legacy only
        case .approach:
            AnyView(buildApproachChoice)
        case .week:
            AnyView(wizardScroll(AnyView(advancedWeekBuilderStep
                .id("advanced-week-overview"))))
        case .review:
            AnyView(wizardScroll(AnyView(reviewStep)))
        }
    }

    // This must NOT be generic. A generic ScrollView over nested wizard
    // steps recreates the deeply mangled runtime metadata from build 94.
    private func wizardScroll(_ page: AnyView) -> some View {
        ScrollView {
            LazyVStack(
                alignment: .leading,
                spacing: 16
            ) {
                if step == .week && (mode == .advanced || isEditingExisting) {
                    AnyView(sourceChoiceHeader)
                } else if !isEditingExisting {
                    AnyView(progressHeader)
                }
                page
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 118)
            .frame(maxWidth: planContentWidth)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    private let sourceInk = ATHLTHTrainDesign.ink
    private let sourceMuted = ATHLTHTrainDesign.secondary
    private let sourceGold = ATHLTHTrainDesign.bronze
    private let sourceCanvas = ATHLTHTrainDesign.canvas

    private var stepDisplayTotal: Int {
        // Mode is an entry selector rather than one of the visible plan steps.
        // Display goal selection → goal creation → plan details in order.
        max(1, ATHLTHPlanJourney.displayedCount(advanced: mode == .advanced))
    }

    private var stepDisplayNumber: Int {
        max(1, ATHLTHPlanJourney.position(of: step, advanced: mode == .advanced) ?? 1)
    }

    private func applyExistingGoalFocus(_ linked: ATHLTHGoal) {
        switch linked.category {
        case .strength:
            focus = .strength
            goal = .getStronger
            selectedGoalArea = .strength
            selectedGoalChoice = "power"
            if mode == .basic { simpleActivities = [.strength] }
        case .event:
            focus = .running
            goal = .raceReady
            selectedGoalArea = .specific
            selectedGoalChoice = "event"
            if mode == .basic { simpleActivities = [.running] }
            if let deadline = linked.deadline,
               deadline >= Calendar.current.startOfDay(for: .now) {
                hasCompetitionDate = true
                competitionDate = deadline
            }
        case .endurance:
            focus = .running
            goal = .improveFitness
            selectedGoalArea = .running
            selectedGoalChoice = "fitness"
            if mode == .basic { simpleActivities = [.running] }
        case .recovery:
            focus = .generalFitness
            goal = .improveFitness
            selectedGoalArea = .general
            selectedGoalChoice = "wellness"
            if mode == .basic { simpleActivities = [.walking] }
        case .consistency, .body, .custom:
            focus = .generalFitness
            goal = .improveFitness
            selectedGoalArea = .general
            selectedGoalChoice = "fitness"
        }
        if mode == .basic { setSimpleKinds() }
    }


    // A dedicated reference-inspired goal screen, kept behind a stable
    // AnyView boundary just like the other stages in this large wizard.
    private var goalChoice: some View {
        VStack(spacing: 0) {
            referenceGoalProgressHeader
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 12)
                .frame(maxWidth: planContentWidth)
                .frame(maxWidth: .infinity)
                .background(ATHLTHTrainDesign.canvas)
                .zIndex(1)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ATHLTHPlanGoalEntryView(
                    area: selectedGoalArea,
                    selectedChoice: selectedGoalChoice,
                    onChooseArea: { newArea in
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.17)) {
                            selectGoalArea(newArea)
                        }
                    },
                    onChooseGoal: { option in
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.17)) {
                            selectGoalOption(option)
                        }
                    },
                    onChooseNoGoal: {
                        selectedGoalChoice = "none"
                        goalDetail = ""
                        hasCompetitionDate = false
                        selectedGoalIDs.removeAll()
                        inlineGoalDraft = nil
                        focus = .generalFitness
                        goal = .improveFitness
                    }
                )
                    // Direction is selected here. The following standalone
                    // step creates or links the goal before plan setup begins.
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 26)
                .frame(maxWidth: planContentWidth)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
    }

    // Dedicated goal-creation page. The previous implementation embedded
    // GoalCreationView in the schedule form, so goal and plan appeared as
    // one long card on iPad. Keeping this in its own wizard step makes the
    // title, cover, target date and metric decisions precede plan scheduling.
    // GoalCreationView still checkpoints its draft and links the saved goal.
    private var goalDetailsStep: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                sourceChoiceHeader

                VStack(alignment: .leading, spacing: 7) {
                    Text(ATHLTHLocalization.choose(
                        english: "Build your goal first",
                        norwegian: "Opprett målet ditt først"
                    ))
                    .font(.system(size: 27, weight: .regular, design: .serif))
                    .foregroundStyle(sourceInk)
                    Text(ATHLTHLocalization.choose(
                        english: "Set the details of your goal before choosing dates and workouts for the training plan.",
                        norwegian: "Gi målet et navn og tilpass detaljene før du setter opp treningsplanen."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(sourceMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 5)

                if selectedGoalChoice == "none" {
                    builderPanel {
                        Label(ATHLTHLocalization.choose(
                            english: "No specific goal is linked to this plan.",
                            norwegian: "Ingen spesifikt mål er knyttet til denne planen."
                        ), systemImage: "checkmark.circle")
                        .font(.subheadline)
                    }
                } else {
                    inlineGoalLinkFields
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 24)
            .frame(maxWidth: planContentWidth)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
    }

    // Goal selection is the first actual plan-building screen; the preceding
    // simple/advanced chooser is an entry route rather than a plan detail.
    // Keep the canonical journey untouched while matching the approved 1/5
    // visual on this step, including the Cancel action and five-step bar.
    private var referenceGoalProgressHeader: some View {
        VStack(spacing: 13) {
            HStack(spacing: 8) {
                Button {
                    requestClosePlanCreation()
                } label: {
                    Text(ATHLTHLocalization.choose(
                        english: "Cancel", norwegian: "Avbryt"
                    ))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(sourceInk)
                    .padding(.horizontal, 13)
                    .frame(minHeight: 44)
                    .background(
                        .white.opacity(0.84),
                        in: Capsule()
                    )
                    .overlay {
                        Capsule()
                            .strokeBorder(sourceGold.opacity(0.12), lineWidth: 0.7)
                            .allowsHitTesting(false)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-plan-cancel")
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Cancel plan creation",
                    norwegian: "Avbryt planopprettelse"
                ))

                Spacer(minLength: 0)

                Text("ATHLTH / PLAN")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(2.6)
                    .foregroundStyle(sourceInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: 0)

                Text("1 / \(stepDisplayTotal)")
                    .font(.system(size: 14, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(sourceInk)
                    .frame(width: 49, alignment: .trailing)
                    .accessibilityLabel(ATHLTHLocalization.choose(
                        english: "Step 1 of \(stepDisplayTotal)", norwegian: "Steg 1 av \(stepDisplayTotal)"
                    ))
            }

            HStack(spacing: 4) {
                ForEach(0..<stepDisplayTotal, id: \.self) { index in
                    Capsule()
                        .fill(index == 0 ? sourceGold :
                              Color(red: 0.87, green: 0.85, blue: 0.82))
                        .frame(height: 3)
                }
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
        }
        .padding(.top, 4)
    }

    private var inlineGoalCategory: GoalCategory {
        ATHLTHPlanGoalOption.linkedCategory(
            for: selectedGoalArea, choice: selectedGoalChoice
        )
    }

    /// Translate the detailed muscle atlas to the plan's priority IDs,
    /// so the goal can guide workouts as well as the goal title.
    private func applyPlanGoalMuscle(_ region: String?) {
        guard let region else {
            primaryMuscle = nil
            selectedMuscles.removeAll()
            return
        }
        let planMuscle: String
        switch region {
        case "frontDelts", "sideDelts", "rearDelts":
            planMuscle = "shoulders"
        case "traps", "lats", "upperBack", "lowerBack":
            planMuscle = "back"
        case "abs", "obliques", "serratus":
            planMuscle = "core"
        case "outerHip", "hipFlexors":
            planMuscle = "glutes"
        case "innerThigh", "shins":
            planMuscle = "quads"
        default:
            planMuscle = region
        }
        guard Self.muscleOptions.contains(where: { $0.id == planMuscle }) else {
            return
        }
        primaryMuscle = planMuscle
        selectedMuscles = [planMuscle]
    }

    private var inlineGoalLinkFields: some View {
        builderPanel {
            VStack(alignment: .leading, spacing: 14) {
                Label(ATHLTHLocalization.choose(
                    english: "Goal linked to training plan",
                    norwegian: "Mål knyttet til treningsplan"
                ), systemImage: "target")
                    .font(.headline)
                ForEach(goalStore.activeGoals.filter { $0.status == .active && $0.category == inlineGoalCategory && $0.isPlanSleepGoal != true }) { linked in
                    Button {
                        selectedGoalIDs = [linked.id]
                    } label: {
                        Label(linked.title, systemImage: selectedGoalIDs.contains(linked.id) ? "checkmark.circle.fill" : "circle")
                    }
                    .buttonStyle(.bordered)
                }
                if selectedGoalIDs.isEmpty {
                    GoalCreationView(
                        initialCategory: inlineGoalCategory,
                        initialTitle: ATHLTHPlanGoalOption.options(for: selectedGoalArea).first { $0.id == selectedGoalChoice }?.title ?? "",
                        embeddedInPlan: true,
                        planGoalChoice: selectedGoalChoice,
                        onMuscleChanged: { region in
                            applyPlanGoalMuscle(region)
                        },
                        checkpoint: $inlineGoalDraft
                    ) { id in
                        selectedGoalIDs = [id]
                        inlineGoalDraft = nil
                        saveResumableDraft()
                    }
                    .id(selectedGoalArea.rawValue + selectedGoalChoice)
                } else if let selected = goalStore.activeGoals.first(where: {
                    selectedGoalIDs.contains($0.id)
                }) {
                    VStack(alignment: .leading, spacing: 0) {
                        ZStack(alignment: .bottomLeading) {
                            GoalCoverView(goal: selected, showsDecorativeSymbol: false)
                                .frame(height: 146)
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.58)],
                                startPoint: .center, endPoint: .bottom
                            )
                            VStack(alignment: .leading, spacing: 4) {
                                Text(ATHLTHLocalization.choose(
                                    english: "LINKED GOAL", norwegian: "TILKNYTTET MÅL"
                                ))
                                .font(.system(size: 10, weight: .semibold))
                                .tracking(1.3)
                                Text(selected.title)
                                    .font(.system(size: 21, weight: .medium,
                                                  design: .serif))
                                    .lineLimit(2)
                            }
                            .foregroundStyle(.white)
                            .padding(15)
                        }
                        .frame(height: 146)
                        Button {
                            selectedGoalIDs.removeAll()
                        } label: {
                            HStack {
                                Label(ATHLTHLocalization.choose(
                                    english: "Choose another goal",
                                    norwegian: "Velg et annet mål"
                                ), systemImage: "arrow.triangle.2.circlepath")
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .padding(.horizontal, 15)
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay {
                        RoundedRectangle(cornerRadius: 18)
                            .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.75)
                    }
                }
            }
        }
    }

    private func selectGoalArea(_ newArea: ATHLTHPlanGoalArea) {
        selectedGoalArea = newArea
        selectedGoalChoice = "area"
        selectedGoalIDs.removeAll()
        inlineGoalDraft = nil
        primaryMuscle = nil
        selectedMuscles.removeAll()
    }

    private func selectGoalOption(_ option: ATHLTHPlanGoalOption) {
        if selectedGoalChoice != option.id {
            inlineGoalDraft = nil
            selectedGoalIDs.removeAll()
            primaryMuscle = nil
            selectedMuscles.removeAll()
        }
        selectedGoalChoice = option.id
        focus = option.focus
        goal = option.goal
        // A visible user-selected objective is not silently replaced by a
        // stale free-text note from another selection.
        if option.id == "distance" {
            goalDetail = ATHLTHLocalization.choose(
                english: "Improve running distance", norwegian: "Løpe lenger"
            )
        } else if goalDetail == "Løpe lenger" ||
                    goalDetail == "Improve running distance" {
            goalDetail = ""
        }

        // Simple plans cycle through chosen activity types. Keep that
        // existing source of truth aligned with the category selected here.
        if mode == .basic {
            switch option.focus {
            case .running, .endurance:
                simpleActivities = [.running]
            case .strength, .hypertrophy:
                simpleActivities = [.strength]
            case .hybrid:
                simpleActivities = [.running, .strength]
            case .generalFitness, .mobilityRehab:
                simpleActivities = [.walking, .running]
            }
            setSimpleKinds()
        }
    }

    private var advancedSetupSummary: String {
        let method = prefersAIPlanBuild
            ? ATHLTHLocalization.choose(english: "ATHLTH Coach", norwegian: "ATHLTH Coach")
            : ATHLTHLocalization.choose(english: "Build yourself", norwegian: "Bygg selv")
        let weeks = ATHLTHLocalization.choose(
            english: "\(weekCount) weeks", norwegian: "\(weekCount) uker"
        )
        let count = selectedDays.count
        let days = ATHLTHLocalization.choose(
            english: "\(count) training \(count == 1 ? "day" : "days")",
            norwegian: "\(count) trenings\(count == 1 ? "dag" : "dager")"
        )
        return [method, weeks, days].joined(separator: " · ")
    }

    private var goalContinueBar: some View {
        VStack(spacing: 7) {
            if step == .basics && mode == .advanced {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .accessibilityHidden(true)
                    Text(advancedSetupSummary)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4)
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: 10) {
                if step != .mode { planBackButton }
                Button {
                guard canContinue else { return }
                goForward()
            } label: {
                HStack(spacing: 12) {
                    Spacer(minLength: 12)
                    Text(step == .basics && mode == .advanced && prefersAIPlanBuild
                         ? ATHLTHLocalization.choose(english: "Continue with ATHLTH Coach", norwegian: "Fortsett med ATHLTH Coach")
                         : ATHLTHLocalization.choose(english: "Next", norwegian: "Neste"))
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.right")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, minHeight: 55)
                .background(
                    LinearGradient(
                        colors: [ATHLTHTrainDesign.bronze,
                                 Color(red: 0.70, green: 0.52, blue: 0.30)],
                        startPoint: .leading, endPoint: .trailing
                    ),
                    in: RoundedRectangle(cornerRadius: 22)
                )
            }
            .buttonStyle(.plain)
            .disabled(!canContinue)
            .opacity(canContinue ? 1 : 0.50)
        }
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 9)
        .background(ATHLTHTrainDesign.canvas.opacity(0.98))
    }

    // Advanced-only fourth step. Three real destinations share the same plan
    // data. Simple plans are created from their setup and open the week view.
    private var selectedBuildMethod: ATHLTHPlanBuildMethod {
        if prefersAIPlanBuild { return .ai }
        return .dayByDay
    }

    private func selectBuildMethod(_ method: ATHLTHPlanBuildMethod) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
            switch method {
            case .dayByDay:
                prefersAIPlanBuild = false
                weekPlanningApproach = .quick
            case .weekByWeek:
                prefersAIPlanBuild = false
                weekPlanningApproach = .quick
            case .ai:
                prefersAIPlanBuild = true
            }
        }
    }

    private var buildApproachChoice: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 11) {
                sourceChoiceHeader
                ATHLTHPlanBuildMethodEntryView(
                    selected: selectedBuildMethod,
                    onSelect: selectBuildMethod,
                    onOpenLibrary: { sourceRoute.append(.library) },
                    onOpenMyPlans: { sourceRoute.append(.mine) }
                )
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 24)
            .frame(maxWidth: planContentWidth)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
    }

    private var buildApproachContinueBar: some View {
        HStack(spacing: 10) {
                planBackButton
                Button {
            guard mode == .advanced, canContinue else { return }
            switch selectedBuildMethod {
            case .ai:
                showingAIBuilder = true
            case .dayByDay:
                selectBuildMethod(.dayByDay)
                goForward()
            case .weekByWeek:
                selectBuildMethod(.weekByWeek)
                goForward()
            }
        } label: {
            HStack(spacing: 10) {
                Spacer(minLength: 12)
                if selectedBuildMethod == .ai {
                    Image(systemName: "sparkles")
                }
                Text(selectedBuildMethod == .ai
                     ? ATHLTHLocalization.choose(
                        english: "Continue with ATHLTH Coach",
                        norwegian: "Fortsett med ATHLTH Coach")
                     : ATHLTHLocalization.choose(
                        english: "Choose and continue",
                        norwegian: "Velg og fortsett"))
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 12)
                Image(systemName: "arrow.right")
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 55)
            .background(
                LinearGradient(
                    colors: [ATHLTHTrainDesign.bronze,
                             Color(red: 0.69, green: 0.51, blue: 0.31)],
                    startPoint: .leading, endPoint: .trailing
                ),
                in: RoundedRectangle(cornerRadius: 19)
            )
        }
        .buttonStyle(.plain)
        .disabled(mode != .advanced || !canContinue)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(ATHLTHTrainDesign.canvas.opacity(0.98))
    }

    private var sourceChoice: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                sourceChoiceHeader
                    .padding(.bottom, 30)

                Text(
                    ATHLTHLocalization.choose(
                        english: "Choose how to start",
                        norwegian: "Velg hvordan du vil starte"
                    )
                )
                .font(.system(size: 33, weight: .regular, design: .serif))
                .foregroundStyle(sourceInk)
                .lineLimit(2)
                .minimumScaleFactor(0.80)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)

                Text(
                    ATHLTHLocalization.choose(
                        english: "Every great plan starts somewhere. Choose what fits you, and make it yours along the way.",
                        norwegian: "Alle gode planer starter et sted. Velg det som passer deg best, så tilpasser vi resten underveis."
                    )
                )
                .font(.subheadline)
                .foregroundStyle(sourceMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
                .padding(.bottom, 18)
                .padding(.horizontal, 10)

                VStack(spacing: 12) {
                    ForEach(SourceOption.allCases) { option in
                        ATHLTHPlanSelectionCard(
                            title: option.title,
                            subtitle: option.subtitle,
                            symbol: option.symbol,
                            selected: selectedSource == option
                        ) {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                selectedSource = option
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 15)
            .padding(.bottom, 24)
            .frame(maxWidth: planContentWidth)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(sourceCanvas.ignoresSafeArea())
    }

    private var sourceChoiceHeader: some View {
        if isEditingExisting && step == .week {
            return AnyView(existingPlanDayHeader)
        }
        return AnyView(VStack(spacing: step == .mode ? 12 : 22) {
            HStack(spacing: 8) {
                Button(action: requestClosePlanCreation) {
                    Text(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"))
                        .font(.subheadline)
                        .foregroundStyle(sourceInk)
                        .padding(.horizontal, 15)
                        .frame(minHeight: 44)
                        .background(ATHLTHPlanDesign.surface, in: Capsule())
                        .overlay {
                            Capsule()
                                .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.8)
                                .allowsHitTesting(false)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-plan-cancel")
                .accessibilityLabel(ATHLTHLocalization.choose(
                    english: "Cancel plan creation", norwegian: "Avbryt planopprettelse"))

                Spacer(minLength: 0)

                Text("ATHLTH / PLAN")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(2.8)
                    .foregroundStyle(sourceInk)

                Spacer(minLength: 0)

                Text("\(stepDisplayNumber) / \(stepDisplayTotal)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(sourceInk)
                    .frame(minWidth: 42, alignment: .trailing)
            }

            HStack(spacing: 5) {
                ForEach(1...stepDisplayTotal, id: \.self) { index in
                    Capsule()
                        .fill(
                            index <= stepDisplayNumber
                                ? sourceGold
                                : Color(red: 0.87, green: 0.85, blue: 0.82)
                        )
                        .frame(height: 3)
                }
            }
            .accessibilityHidden(true)
        })
    }

    private var existingPlanDayHeader: some View {
        HStack(spacing: 10) {
            Button(action: requestClosePlanCreation) {
                Text(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"))
                    .font(.subheadline)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(ATHLTHPlanDesign.surface, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-plan-cancel")
            Spacer(minLength: 0)
            Text(resolvedPlanTitle)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Spacer(minLength: 0)
            Button {
                openGuidedSummary()
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(ATHLTHPlanDesign.surface, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Plan settings and overview", norwegian: "Planinnstillinger og oversikt"))
            .accessibilityIdentifier("athlth-edit-plan-settings")
        }
        .foregroundStyle(sourceInk)
    }

    private var sourceContinueBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                planBackButton
                Button {
                switch selectedSource {
                case .scratch:
                    goForward()
                case .library:
                    sourceRoute.append(.library)
                case .saved:
                    sourceRoute.append(.mine)
                }
            } label: {
                HStack(spacing: 10) {
                    Spacer(minLength: 22)

                    Text(
                        ATHLTHLocalization.choose(
                            english: "Continue",
                            norwegian: "Fortsett"
                        )
                    )
                    .font(.subheadline.weight(.semibold))

                    Spacer()

                    Image(systemName: "arrow.right")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .frame(height: 52)
                .background(
                    sourceInk,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            }
        .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity)
        .background(sourceCanvas.opacity(0.98))
    }



    private var progressHeader: some View {
        VStack(
            alignment: .leading,
            spacing: 10
        ) {
            HStack {
                Text(
                    ATHLTHLocalization.choose(
                        english:
                            "STEP \(stepDisplayNumber) OF \(stepDisplayTotal)",
                        norwegian:
                            "STEG \(stepDisplayNumber) AV \(stepDisplayTotal)"
                    )
                )
                .font(.system(size: 9, weight: .bold))
                .tracking(1.55)
                .foregroundStyle(
                    ATHLTHTheme.mutedText
                )

                Spacer()

                Text(stepTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(
                        ATHLTHTrainDesign.bronze
                    )
            }

            HStack(spacing: 6) {
                ForEach(1...stepDisplayTotal, id: \.self) {
                    index in
                    Capsule()
                        .fill(
                            index <= stepDisplayNumber
                                ? ATHLTHTrainDesign.bronze
                                : ATHLTHTrainDesign.bronze
                                    .opacity(0.10)
                        )
                        .frame(height: 5)
                }
            }
        }
    }

    private var stepTitle: String {
        switch step {
        case .mode:
            return ATHLTHLocalization.choose(english: "Planning mode", norwegian: "Detaljnivå")
        case .goal:
            return ATHLTHLocalization.choose(english: "Your main goal", norwegian: "Hovedmålet ditt")
        case .goalDetails:
            return ATHLTHLocalization.choose(english: "Set up your goal", norwegian: "Opprett mål")
        case .source:
            return ATHLTHLocalization.choose(
                english: "Choose a starting point",
                norwegian: "Velg startmåte"
            )
        case .basics:
            return ATHLTHLocalization.choose(
                english: "Plan basics",
                norwegian: "Grunninfo"
            )
        case .profile:
            return ATHLTHLocalization.choose(english: "Goal & needs", norwegian: "Mål og behov")
        case .approach:
            return ATHLTHLocalization.choose(english: "Build method", norwegian: "Slik bygger du")
        case .week:
            return ATHLTHLocalization.choose(
                english: "Training week",
                norwegian: "Treningsuken"
            )
        case .review:
            return ATHLTHLocalization.choose(
                english: "Review",
                norwegian: "Oppsummering"
            )
        }
    }




    // The simple route keeps technical settings out of the primary questions.
    // Advanced keeps the full profile and detailed week wizard.
    @State private var simpleMinutes = 30
    @State private var simpleActivities: Set<WorkoutKind> = [.walking]
    @State private var showingSimpleDays = false
    @State private var showingSimpleDuration = false

    private var orderedSimpleActivities: [WorkoutKind] {
        [.walking, .running, .strength].filter { simpleActivities.contains($0) }
    }


        private func openGoalCreationFromPlan() {
        goalIDsBeforeCreation = Set(goalStore.goals.map(\.id))
        showingNewGoalFromPlan = true
    }

    private func setSimpleKinds() {
        // Resolved Simple suggestions are computed separately, so switching
        // modes never overwrites Advanced's per-day exercise selection or
        // its training-time budget.
        sessionsPerWeek = selectedDays.count
    }



    // Only advanced planning uses the new reference-led schedule screen.
    // Basic's original short step intentionally stays unchanged.
    private var advancedScheduleFields: some View {
        ATHLTHPlanAdvancedScheduleEntryView(
                    title: $title,
                    startDate: $startDate,
                    weekCount: $weekCount,
                    varyWeekdays: $varyWeekdays,
                    buildWithCoach: prefersAIPlanBuild,
                    onChooseCoach: { choice in
                        prefersAIPlanBuild = choice
                    },
                    selectedDays: selectedDays,
                    suggestedName: defaultPlanTitle,
                    onToggleDay: { day in
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                            toggleAdvancedTrainingDay(day)
                        }
                    }
                )
    }

    private var advancedScheduleStep: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 11) {
                sourceChoiceHeader
                if widthClass == .regular {
                    adaptivePlanPair(AnyView(advancedScheduleFields), AnyView(scheduleWeekPreview))
                } else {
                    advancedScheduleFields
                }
                if !editingReusablePlan { planSleepGoalPanel }
                if let conflictingPlan, approvedPlanReplacementID != conflictingPlan.id {
                    conflictCard(conflictingPlan)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 22)
            .frame(maxWidth: planContentWidth)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
    }

    private var planSleepGoalPanel: some View {
        builderPanel {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Label(ATHLTHLocalization.choose(english: "Sleep goal", norwegian: "Søvnmål"), systemImage: "moon.stars")
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 8)
                    Picker(ATHLTHLocalization.choose(english: "Sleep goal", norwegian: "Søvnmål"), selection: $planSleepTargetMinutes) {
                        Text(ATHLTHLocalization.choose(english: "No goal", norwegian: "Ingen søvnmål")).tag(nil as Int?)
                        ForEach(Array(stride(from: 30, through: 1440, by: 30)), id: \.self) { minutes in
                            Text((Double(minutes) / 60).formatted(.number.precision(.fractionLength(0...1))) + " " + ATHLTHLocalization.choose(english: "h", norwegian: "t"))
                                .tag(Optional(minutes))
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
                Text(ATHLTHLocalization.choose(
                    english: "Optional nightly target for the plan period. Only visible to you.",
                    norwegian: "Valgfritt mål per natt i planperioden. Kun synlig for deg."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func selectAdvancedFrequency(_ count: Int) {
        guard (1...7).contains(count) else { return }
        if selectedDays.count != count {
            selectedDays = balancedDays(count: count)
        }
        sessionsPerWeek = count
        weeklyTimeBudgetMinutes = advancedSessionMinutes * count
    }

    private func toggleAdvancedTrainingDay(_ day: Int) {
        guard (1...7).contains(day) else { return }
        if selectedDays.contains(day) {
            guard selectedDays.count > 1 else { return }
            selectedDays.remove(day)
        } else {
            selectedDays.insert(day)
        }
        sessionsPerWeek = selectedDays.count
        weeklyTimeBudgetMinutes = advancedSessionMinutes * selectedDays.count
    }




    private var profileStep: some View {
        VStack(
            alignment: .leading,
            spacing: 16
        ) {
            stepIntro(
                eyebrow:
                    ATHLTHLocalization.choose(
                        english: "02 · GOAL & NEEDS",
                        norwegian: "02 · MÅL OG BEHOV"
                    ),
                title:
                    ATHLTHLocalization.choose(
                        english: "What should this plan do for you?",
                        norwegian: "Hva skal planen gjøre for deg?"
                    ),
                subtitle:
                    ATHLTHLocalization.choose(
                        english:
                            "These answers shape the week. You can change them later.",
                        norwegian:
                            "Svarene former treningsuken. Alt kan endres senere."
                    ),
                icon: "scope"
            )

            builderPanel {
                VStack(
                    alignment: .leading,
                    spacing: 12
                ) {
                    fieldLabel(
                        ATHLTHLocalization.choose(
                            english: "Main focus",
                            norwegian: "Hovedfokus"
                        )
                    )

                    focusGrid

                    if mode == .advanced {
                        Divider()

                        advancedFocusControls
                    }
                }
            }

            builderPanel {
                VStack(
                    alignment: .leading,
                    spacing: 12
                ) {
                    fieldLabel(
                        ATHLTHLocalization.choose(
                            english: "Main goal",
                            norwegian: "Hva ønsker du å oppnå?"
                        )
                    )

                    goalGrid

                    if mode == .advanced {
                        Divider()

                        TextField(
                            ATHLTHLocalization.choose(
                                english:
                                    "Concrete target, e.g. 5K in 20:00 or squat 150 kg",
                                norwegian:
                                    "Konkret mål, f.eks. 5 km på 20:00 eller 150 kg i knebøy"
                            ),
                            text: $goalDetail,
                            axis: .vertical
                        )
                        .lineLimit(2...4)
                        .textFieldStyle(.plain)
                        .padding(12)
                        .background(
                            Color.black.opacity(0.026),
                            in: RoundedRectangle(
                                cornerRadius: 13,
                                style: .continuous
                            )
                        )
                    }
                }
            }

            if showMusclePriorities {
                builderPanel {
                    VStack(
                        alignment: .leading,
                        spacing: 10
                    ) {
                        fieldLabel(
                            ATHLTHLocalization.choose(
                                english:
                                    "Muscles you want to prioritise",
                                norwegian:
                                    "Muskler du vil prioritere"
                            )
                        )

                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "Optional. Choose one or more areas you want the plan to emphasise.",
                                norwegian:
                                    "Valgfritt. Velg ett eller flere områder planen skal prioritere."
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )

                        muscleGrid

                        if selectedMuscles.count > 1 {
                            HStack {
                                Text(
                                    ATHLTHLocalization.choose(
                                        english: "Primary muscle",
                                        norwegian: "Hovedmuskel"
                                    )
                                )
                                .font(.subheadline.weight(.semibold))

                                Spacer()

                                Picker(
                                    ATHLTHLocalization.choose(
                                        english: "Primary muscle",
                                        norwegian: "Hovedmuskel"
                                    ),
                                    selection: Binding(
                                        get: {
                                            primaryMuscle ??
                                                selectedMuscles.sorted().first ??
                                                ""
                                        },
                                        set: { primaryMuscle = $0 }
                                    )
                                ) {
                                    ForEach(
                                        Self.muscleOptions.filter {
                                            selectedMuscles.contains($0.id)
                                        }
                                    ) { muscle in
                                        Text(muscle.title).tag(muscle.id)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                            }
                        }

                        if !selectedMuscles.isEmpty {
                            Text(
                                ATHLTHLocalization.choose(
                                    english: "Editable exercise suggestions can be included in the proposed strength days. You choose the final programme.",
                                    norwegian: "Redigerbare øvelsesforslag kan legges i styrkeøktene. Du bestemmer det endelige programmet."
                                )
                            )
                            .font(.caption2)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                    }
                }
            }

            builderPanel {
                VStack(
                    alignment: .leading,
                    spacing: 12
                ) {
                    fieldLabel(
                        ATHLTHLocalization.choose(
                            english:
                                "Injuries or limitations",
                            norwegian:
                                "Skader eller begrensninger"
                        )
                    )

                    HStack(spacing: 8) {
                        choicePill(
                            title:
                                ATHLTHLocalization.choose(
                                    english:
                                        "No known issues",
                                    norwegian:
                                        "Ingen kjente"
                                ),
                            icon:
                                "checkmark.circle.fill",
                            selected: injuryFree
                        ) {
                            injuryFree = true
                        }

                        choicePill(
                            title:
                                ATHLTHLocalization.choose(
                                    english:
                                        "I have something to consider",
                                    norwegian:
                                        "Har skade / hensyn"
                                ),
                            icon:
                                "cross.case.fill",
                            selected: !injuryFree
                        ) {
                            injuryFree = false
                        }
                    }

                    if !injuryFree {
                        TextField(
                            ATHLTHLocalization.choose(
                                english:
                                    "Describe what the plan should account for",
                                norwegian:
                                    "Beskriv hva planen skal ta hensyn til"
                            ),
                            text:
                                $injuriesOrLimitations,
                            axis: .vertical
                        )
                        .lineLimit(2...5)
                        .textFieldStyle(.plain)
                        .padding(12)
                        .background(
                            ATHLTHTheme
                                .premiumGoldSoft
                                .opacity(0.50),
                            in: RoundedRectangle(
                                cornerRadius: 13,
                                style: .continuous
                            )
                        )

                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "ATHLTH treats this as planning context, not medical advice.",
                                norwegian:
                                    "ATHLTH bruker dette som planleggingsinformasjon, ikke som medisinsk rådgivning."
                            )
                        )
                        .font(.caption2)
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )
                    }
                }
            }

            if mode == .advanced {
                builderPanel {
                    VStack(spacing: 12) {
                        Toggle(
                            ATHLTHLocalization.choose(
                                english:
                                    "Competition / target date",
                                norwegian:
                                    "Konkurranse / måldato"
                            ),
                            isOn:
                                $hasCompetitionDate
                        )

                        if hasCompetitionDate {
                            DatePicker(
                                ATHLTHLocalization.choose(
                                    english: "Target date",
                                    norwegian: "Måldato"
                                ),
                                selection:
                                    $competitionDate,
                                in: startDate...,
                                displayedComponents:
                                    .date
                            )
                        }
                    }
                }
            }
        }
    }

    private var focusGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8)
            ],
            spacing: 8
        ) {
            ForEach(
                TrainingPlanFocus.allCases
            ) { item in
                Button {
                    focus = item

                    if secondaryFocus == item {
                        secondaryFocus = nil
                    }
                } label: {
                    HStack(spacing: 9) {
                        Image(
                            systemName:
                                item.systemImage
                        )
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 28)

                        Text(item.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(
                        focus == item
                            ? Color.white
                            : ATHLTHTheme.primaryText
                    )
                    .padding(.horizontal, 11)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: 48
                    )
                    .background(
                        focus == item
                            ? ATHLTHTrainDesign.bronze
                            : Color.white.opacity(0.72),
                        in: RoundedRectangle(
                            cornerRadius: 14,
                            style: .continuous
                        )
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var advancedFocusControls: some View {
        VStack(
            alignment: .leading,
            spacing: 11
        ) {
            HStack {
                VStack(
                    alignment: .leading,
                    spacing: 2
                ) {
                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Secondary focus",
                            norwegian:
                                "Sekundærfokus"
                        )
                    )
                    .font(.subheadline.weight(.semibold))

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Optional for hybrid goals",
                            norwegian:
                                "Valgfritt ved kombinerte mål"
                        )
                    )
                    .font(.caption2)
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
                }

                Spacer()

                Menu {
                    Button(
                        ATHLTHLocalization.choose(
                            english: "None",
                            norwegian: "Ingen"
                        )
                    ) {
                        secondaryFocus = nil
                    }

                    ForEach(
                        TrainingPlanFocus.allCases
                            .filter {
                                $0 != focus
                            }
                    ) { item in
                        Button(item.title) {
                            secondaryFocus = item
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(
                            secondaryFocus?.title ??
                            ATHLTHLocalization.choose(
                                english: "None",
                                norwegian: "Ingen"
                            )
                        )
                        .lineLimit(1)

                        Image(
                            systemName:
                                "chevron.down"
                        )
                        .font(.caption2.bold())
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(
                        ATHLTHTrainDesign.bronze
                    )
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(
                        ATHLTHTrainDesign.paleGold,
                        in: Capsule()
                    )
                }
            }

            if let secondaryFocus {
                HStack {
                    Text(focus.title)
                        .font(.caption.weight(.semibold))

                    Spacer()

                    Text(
                        "\(focusWeight) / \(100 - focusWeight)"
                    )
                    .font(
                        .caption.monospacedDigit()
                            .weight(.bold)
                    )
                    .foregroundStyle(
                        ATHLTHTrainDesign.bronze
                    )

                    Spacer()

                    Text(secondaryFocus.title)
                        .font(.caption.weight(.semibold))
                }

                Slider(
                    value:
                        Binding(
                            get: {
                                Double(focusWeight)
                            },
                            set: {
                                focusWeight =
                                    Int($0)
                            }
                        ),
                    in: 50...90,
                    step: 5
                )
                .tint(ATHLTHTrainDesign.bronze)
            }
        }
    }

    private var goalGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8)
            ],
            spacing: 8
        ) {
            ForEach(
                TrainingPlanGoalType.allCases
            ) { item in
                Button {
                    goal = item
                } label: {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(
                                goal == item
                                    ? Color.white
                                    : ATHLTHTheme
                                        .accent
                                        .opacity(0.12)
                            )
                            .frame(width: 23, height: 23)
                            .overlay {
                                if goal == item {
                                    Image(
                                        systemName:
                                            "checkmark"
                                    )
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(
                                        ATHLTHTrainDesign.bronze
                                    )
                                }
                            }

                        Text(item.title)
                            .font(.caption.weight(.semibold))
                            .multilineTextAlignment(.leading)

                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(
                        goal == item
                            ? Color.white
                            : ATHLTHTheme.primaryText
                    )
                    .padding(.horizontal, 10)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: 48
                    )
                    .background(
                        goal == item
                            ? ATHLTHTrainDesign.bronze
                            : Color.white.opacity(0.72),
                        in: RoundedRectangle(
                            cornerRadius: 14,
                            style: .continuous
                        )
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var showMusclePriorities: Bool {
        focus == .hypertrophy ||
        focus == .strength ||
        goal == .buildMuscle ||
        goal == .getStronger
    }

    private var muscleGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.adaptive(minimum: 86), spacing: 8)
            ],
            spacing: 8
        ) {
            ForEach(
                Self.muscleOptions
            ) { muscle in
                let selected =
                    selectedMuscles
                        .contains(muscle.id)

                Button {
                    if selected {
                        selectedMuscles.remove(muscle.id)
                        if primaryMuscle == muscle.id {
                            primaryMuscle = selectedMuscles.sorted().first
                        }
                    } else {
                        selectedMuscles.insert(muscle.id)
                        if primaryMuscle == nil {
                            primaryMuscle = muscle.id
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if selected {
                            Image(
                                systemName: primaryMuscle == muscle.id
                                    ? "star.fill"
                                    : "checkmark"
                            )
                            .font(.system(size: 10, weight: .bold))
                        }
                        Text(muscle.title)
                            .font(.caption.weight(.semibold))
                    }
                        .foregroundStyle(
                            selected
                                ? Color.white
                                : ATHLTHTheme.primaryText
                        )
                        .frame(
                            maxWidth: .infinity,
                            minHeight: 39
                        )
                        .background(
                            selected
                                ? ATHLTHTrainDesign.bronze
                                : ATHLTHTrainDesign.paleGold,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .contextMenu {
                    if selected && primaryMuscle != muscle.id {
                        Button {
                            primaryMuscle = muscle.id
                        } label: {
                            Label(
                                ATHLTHLocalization.choose(
                                    english: "Set as primary focus",
                                    norwegian: "Velg som hovedfokus"
                                ),
                                systemImage: "star.fill"
                            )
                        }
                    }
                }
            }
        }
    }

    private func choicePill(
        title: String,
        icon: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))

                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(2)
            }
            .foregroundStyle(
                selected
                    ? Color.white
                    : ATHLTHTheme.primaryText
            )
            .padding(.horizontal, 10)
            .frame(
                maxWidth: .infinity,
                minHeight: 44
            )
            .background(
                selected
                    ? ATHLTHTrainDesign.bronze
                    : Color.white.opacity(0.72),
                in: RoundedRectangle(
                    cornerRadius: 14,
                    style: .continuous
                )
            )
        }
        .buttonStyle(.plain)
    }



    // Reuse the saved goal records as planning inputs. These are targets,
    // not measurements or proof of readiness.
    private var planAIGoalContext: String {
        let linkedGoals = goalStore.activeGoals
            .filter { selectedGoalIDs.contains($0.id) && $0.status == .active }
            .sorted {
                if $0.isPrimary != $1.isPrimary { return $0.isPrimary }
                return $0.createdAt < $1.createdAt
            }
        guard !linkedGoals.isEmpty else {
            return "No linked measurable goal. Respect the athlete's chosen focus."
        }
        return linkedGoals.enumerated().map { index, linked in
            var parts = [
                "Priority \(index + 1) (" + (index == 0 ? "main" : "secondary") + "): " + linked.title
            ]
            if let target = linked.target {
                parts.append("Metric: \(target.metric.rawValue)")
                parts.append("Target: \(target.targetValue) \(target.unit)")
                if let baseline = target.baselineValue, baseline.isFinite {
                    parts.append("Recorded baseline: \(baseline) \(target.unit)")
                } else {
                    parts.append("Baseline not provided; do not invent one")
                }
                if let activity = target.activity {
                    parts.append("Activity: \(activity.rawValue)")
                }
                if let exercise = target.exerciseName, !exercise.isEmpty {
                    parts.append("Exercise: \(exercise)")
                }
            } else {
                parts.append("No numeric target; use milestones or qualitative focus")
            }
            if let deadline = linked.deadline {
                parts.append("Deadline: " + ISO8601DateFormatter().string(from: deadline))
            } else {
                parts.append("No deadline; do not invent one")
            }
            return parts.joined(separator: "; ")
        }.joined(separator: " | ")
    }

    private func aiProposal(
        _ draft: AIProgramDraft, replacing keys: Set<Int>?, minutes: Int
    ) throws -> ATHLTHGuidedPlanAutofill.Proposal {
        guard let keys else {
            return try ATHLTHGuidedPlanAutofill.propose(
                draft, existing: weekDayEdits,
                protectedWeekdays: Set(structuredWorkoutsByDay.keys),
                weekCount: weekCount, defaultSessionMinutes: minutes)
        }
        // Outside the explicitly chosen scope even empty dates are protected.
        var base = weekDayEdits
        for key in 1...(weekCount * 7) {
            if keys.contains(key) { base.removeValue(forKey: key) }
            else if base[key] == nil {
                var placeholder = ATHLTHPlanWeekDayEdit()
                placeholder.isRestDay = true
                base[key] = placeholder
            }
        }
        let generated = try ATHLTHGuidedPlanAutofill.propose(
            draft, existing: base, protectedWeekdays: [],
            weekCount: weekCount, defaultSessionMinutes: minutes)
        var merged = weekDayEdits
        for key in keys {
            guard let fresh = generated.edits[key] else { continue }
            var edit = merged[key] ?? ATHLTHPlanWeekDayEdit()
            edit.isRestDay = fresh.isRestDay
            edit.kind = fresh.kind
            edit.title = fresh.title
            edit.durationMinutes = fresh.durationMinutes
            edit.detailedWorkout = fresh.detailedWorkout
            edit.additionalDetailedWorkouts = fresh.additionalDetailedWorkouts
            edit.removeTemplateDetail = true
            edit.removeAllWorkouts = false
            merged[key] = edit
        }
        return ATHLTHGuidedPlanAutofill.Proposal(
            edits: merged, filledDays: keys.count,
            addedWorkouts: keys.reduce(0) { total, key in
                total + (merged[key]?.detailedWorkout == nil ? 0 : 1) + (merged[key]?.additionalDetailedWorkouts?.count ?? 0)
            }, restDays: keys.filter { merged[$0]?.isRestDay == true }.count)
    }

    // Quick week planning and day-by-day planning share one persisted date model.
    private var guidedCurrentWeek: Int { min(guidedDayCursor / 7, max(0, weekCount - 1)) }

    private var guidedCurrentDate: Date {
        Calendar.current.date(
            byAdding: .day, value: min(guidedDayCursor, weekCount * 7 - 1),
            to: Calendar.current.startOfDay(for: startDate)
        ) ?? startDate
    }

    private var guidedCurrentWeekday: Int {
        let weekday = Calendar.current.component(.weekday, from: guidedCurrentDate)
        return (weekday + 5) % 7 + 1
    }

    private var guidedChosenDays: Set<Int> {
        Set(weekDayEdits.compactMap { key, edit in
            edit.isRestDay == true || edit.detailedWorkout?.isValid != true
                ? nil : ((key - 1) % 7 + 1)
        })
    }

    private func adaptivePlanPair(_ leading: AnyView, _ trailing: AnyView) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 24) {
                leading.frame(minWidth: 270, maxWidth: 440)
                trailing.frame(minWidth: 420, maxWidth: .infinity)
            }
            VStack(alignment: .leading, spacing: 18) { leading; trailing }
        }
    }

    /// A non-binding suggestion shared by setup and the dated day editor.
    /// Keep the first week's chosen rhythm; alternate by one weekday when
    /// variation is enabled. Never create, remove or overwrite an actual edit.
    private func isSuggestedTrainingDay(_ weekday: Int, week: Int) -> Bool {
        ATHLTHGuidedPlanDayPolicy.isSuggestedTraining(
            weekday: weekday, week: week, selectedDays: step == .basics ? selectedDays : (guidedTargetDays ?? selectedDays),
            varyWeekdays: varyWeekdays
        )
    }

    private var scheduleWeekPreview: some View {
        builderPanel {
            VStack(alignment: .leading, spacing: 14) {
                Label(ATHLTHLocalization.choose(english: "Your training weeks", norwegian: "Treningsukene dine"), systemImage: "calendar")
                    .font(.title3.weight(.semibold))
                Text(ATHLTHLocalization.choose(english: "Suggested training and rest days · can be adjusted", norwegian: "Forslag til trenings- og hviledager · kan tilpasses"))
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                ForEach(0..<weekCount, id: \.self) { week in
                    VStack(alignment: .leading, spacing: 8) {
                        let from = calendarDate(for: week, offset: 0)
                        let to = calendarDate(for: week, offset: 6)
                        Text(ATHLTHLocalization.choose(english: "Week", norwegian: "Uke") + " \(week + 1) · " + from.formatted(.dateTime.day().month(.abbreviated)) + " – " + to.formatted(.dateTime.day().month(.abbreviated)))
                            .font(.subheadline.weight(.semibold))
                        HStack(spacing: 6) {
                            ForEach(0..<7, id: \.self) { index in
                                let date = calendarDate(for: week, offset: index)
                                let weekday = (Calendar.current.component(.weekday, from: date) + 5) % 7 + 1
                                let training = isSuggestedTrainingDay(weekday, week: week)
                                VStack(spacing: 6) {
                                    Text(date.formatted(.dateTime.weekday(.abbreviated)))
                                    Image(systemName: training ? "figure.strengthtraining.traditional" : "moon.stars")
                                    Text(date.formatted(.dateTime.day()))
                                }
                                .font(.caption2)
                                .frame(maxWidth: .infinity, minHeight: 65)
                                .foregroundStyle(training ? ATHLTHTrainDesign.bronze : ATHLTHTrainDesign.secondary)
                                .background(training ? ATHLTHTrainDesign.paleGold.opacity(0.5) : ATHLTHTrainDesign.canvas, in: RoundedRectangle(cornerRadius: 10))
                                .accessibilityLabel(date.formatted(date: .complete, time: .omitted) + ": " + ATHLTHLocalization.choose(english: training ? "Training" : "Rest", norwegian: training ? "Trening" : "Hvile"))
                            }
                        }
                    }
                }
            }
        }
    }

    private var usesPinnedGuidedDayLayout: Bool {
        ATHLTHDeviceRole.isIPad && widthClass == .regular &&
            step == .week && (mode == .advanced || isEditingExisting) &&
            weekPlanningApproach == .guided &&
            guidedDayCursor < weekCount * 7 && guidedWeekDecisionSource == nil
    }

    private var pinnedGuidedDayPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            AnyView(sourceChoiceHeader)
            AnyView(guidedWeekStep)
                .id("advanced-guided-day")
                .frame(maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func dailyDateSidebar(rowHeight: CGFloat? = nil) -> some View {
        let weekItems = advancedWeekItems(for: guidedCurrentWeek)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button { guidedDayCursor = max(0, guidedDayCursor - 7) } label: { Image(systemName: "chevron.left") }
                    .disabled(guidedCurrentWeek == 0)
                Spacer()
                Text(ATHLTHLocalization.choose(english: "Week", norwegian: "Uke") + " \(guidedCurrentWeek + 1) / \(weekCount)")
                Spacer()
                Button { guidedDayCursor = min(weekCount * 7 - 1, guidedDayCursor + 7) } label: { Image(systemName: "chevron.right") }
                    .disabled(guidedCurrentWeek == weekCount - 1)
            }
            .font(.subheadline.weight(.semibold))
            ForEach(0..<7, id: \.self) { index in
                let position = guidedCurrentWeek * 7 + index
                let date = Calendar.current.date(byAdding: .day, value: position, to: startDate) ?? startDate
                let edit = weekDayEdits[guidedDateKey(at: position)]
                let weekday = (Calendar.current.component(.weekday, from: date) + 5) % 7 + 1
                let suggestedTraining = isSuggestedTrainingDay(weekday, week: guidedCurrentWeek)
                let dayWorkouts = weekItems
                    .first(where: { $0.weekday == weekday })?.workouts ?? []
                let isRest = edit?.isRestDay == true
                let isPlanned = isRest || dayWorkouts.contains(where: \.isValid)
                Button {
                    guidedWeekAwaitingDecision = nil
                    guidedDayCursor = position
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(date.formatted(.dateTime.weekday(.wide)))
                                .font(.subheadline.weight(.semibold))
                            Text(date.formatted(.dateTime.day().month()))
                                .font(.caption)
                        }
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 3) {
                            if isRest {
                                Text(ATHLTHLocalization.choose(english: "Rest day", norwegian: "Hviledag"))
                            } else if !dayWorkouts.isEmpty {
                                ForEach(Array(dayWorkouts.prefix(2).enumerated()), id: \.offset) { item in
                                    Text(item.element.title).lineLimit(1)
                                }
                                if dayWorkouts.count > 2 {
                                    Text("+\(dayWorkouts.count - 2)")
                                }
                            } else {
                                Text(ATHLTHLocalization.choose(
                                    english: suggestedTraining ? "Suggested training" : "Suggested rest",
                                    norwegian: suggestedTraining ? "Foreslått trening" : "Foreslått hvile"))
                            }
                        }
                        .font(.caption)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(isPlanned || suggestedTraining
                            ? ATHLTHTrainDesign.bronze : ATHLTHTrainDesign.secondary)
                        Image(systemName: isRest ? "moon.stars.fill" :
                            dayWorkouts.first?.kind.systemImage ??
                                (suggestedTraining ? "figure.run" : "moon.stars"))
                            .foregroundStyle(isPlanned || suggestedTraining
                                ? ATHLTHTrainDesign.bronze : ATHLTHTrainDesign.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, rowHeight == nil ? 14 : 6)
                    .frame(maxWidth: .infinity, minHeight: rowHeight,
                           alignment: .leading)
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .background(guidedDayCursor == position ? ATHLTHPlanDesign.selectedSurface : ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(guidedDayCursor == position ? .isSelected : [])
                .contextMenu {
                    if isRest || !dayWorkouts.isEmpty {
                        Button(role: .destructive) {
                            pendingClearDay = guidedDateKey(at: position)
                        } label: {
                            Label(ATHLTHLocalization.choose(english: "Clear day", norwegian: "Slett planlegging for dagen"), systemImage: "trash")
                        }
                    }
                }
                .dropDestination(for: String.self) { items, _ in
                    guard let item = items.first else { return false }
                    return movePlanDrag(item, to: guidedDateKey(at: position), workout: nil, phase: nil, before: nil)
                }
            }
        }
    }

    private var guidedWeekStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(ATHLTHLocalization.choose(english: "DAY-BY-DAY PLAN", norwegian: "DAG-FOR-DAG-PLAN"))
                    .font(.caption2.weight(.bold))
                    .tracking(1.5)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Spacer()
                if !reviewingGuidedDay {
                Button(ATHLTHLocalization.choose(english: "Switch to week view", norwegian: "Bytt til ukeoversikt")) {
                    selectedPlanWeekIndex = guidedCurrentWeek
                    selectedAdvancedWeekDay = nil
                    // Layout is independent of authorship and never resets the draft.
                    guidedWeekAwaitingDecision = nil
                    weekPlanningApproach = .quick
                    rememberPlanLayout(.quick)
                    saveResumableDraft()
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-plan-switch-to-week")
                }
            }
            if guidedDayCursor >= weekCount * 7 {
                builderPanel {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(ATHLTHLocalization.choose(english: "Your plan is ready", norwegian: "Planen er klar"),
                              systemImage: "checkmark.seal.fill")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(ATHLTHLocalization.choose(
                            english: "Review the planned workouts before you save the complete period.",
                            norwegian: "Se gjennom øktene før du lagrer hele treningsperioden."
                        ))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
            } else if let finishedWeek = guidedWeekDecisionSource {
                guidedCompletedWeekDecision(sourceWeek: finishedWeek)
            } else {
                if usesPinnedGuidedDayLayout {
                    GeometryReader { geometry in
                        HStack(alignment: .top, spacing: 24) {
                            ScrollView {
                                dailyDateSidebar(
                                    rowHeight: max(74, (geometry.size.height - 34 - 70) / 7)
                                )
                            }
                            .scrollIndicators(.hidden)
                            .frame(width: min(440, max(210, geometry.size.width * 0.33)))
                            AnyView(guidedCurrentDayCard)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else if widthClass == .regular {
                    adaptivePlanPair(AnyView(dailyDateSidebar()), AnyView(guidedCurrentDayCard))
                } else {
                    guidedCurrentDayCard
                }
            }
        }
    }


    private func setGuidedWorkoutStart(index: Int, minute: Int?) {
        let key = weekDayKey(guidedCurrentWeekday, weekIndex: guidedCurrentWeek)
        guard var edit = weekDayEdits[key], let primary = edit.detailedWorkout else { return }
        var workouts = [primary] + (edit.additionalDetailedWorkouts ?? [])
        guard workouts.indices.contains(index) else { return }
        workouts[index].startMinuteOfDay = minute
        edit.detailedWorkout = workouts[0]
        edit.additionalDetailedWorkouts = Array(workouts.dropFirst())
        weekDayEdits[key] = edit
    }

    private func planCopyDayOptions(
        excluding sourceDay: Int, sourceWeekIndex: Int
    ) -> [ATHLTHPlanCopyDay] {
        let sourceKey = weekDayKey(sourceDay, weekIndex: sourceWeekIndex)
        return (0..<weekCount).flatMap { week in
            (1...7).map { weekday in
                let key = weekDayKey(weekday, weekIndex: week)
                let edit = weekDayEdits[key]
                return ATHLTHPlanCopyDay(
                    weekIndex: week,
                    weekday: weekday,
                    date: dateForWeekDay(weekday, weekIndex: week),
                    hasWorkout: edit?.detailedWorkout != nil ||
                        !(edit?.additionalDetailedWorkouts ?? []).isEmpty ||
                        (selectedDays.contains(weekday) && edit?.isRestDay != true),
                    isSource: key == sourceKey
                )
            }
        }
    }

    private func copyComposedWorkout(
        name: String,
        blocks: [WorkoutTemplateBlock],
        routeID: UUID?,
        duration: Int?,
        targets: [Int],
        extras: ATHLTHWorkoutPlannerExtras,
        sourceDay: Int,
        sourceWeek: Int
    ) -> Bool {
        guard !targets.isEmpty,
              let duration, (1...240).contains(duration) else { return false }
        var proposed = ATHLTHPlanStructuredWorkoutBlueprint(
            title: name,
            kind: workoutKind(for: blocks),
            durationMinutes: duration,
            routeID: routeID,
            blocks: blocks
        )
        proposed.gearIDs = extras.gearIDs
        proposed.spotifyPlaylist = extras.spotifyPlaylist
        proposed.spotifyAutoplayOnStart = extras.spotifyAutoplayOnStart
        proposed.spotifyIntervalTrack = extras.spotifyIntervalTrack
        proposed.audioCoachConfiguration = extras.audioCoachConfiguration
        proposed.routeAlertConfiguration = extras.routeAlertConfiguration
        proposed.ghostTargetDurationSeconds = extras.ghostTargetDurationSeconds
        proposed.ghostUpdates = extras.ghostUpdates
        guard proposed.isValid else { return false }
        let sourceKey = weekDayKey(sourceDay, weekIndex: sourceWeek)
        guard targets.allSatisfy({
            $0 != sourceKey && $0 >= 1 && $0 <= weekCount * 7
        }) else { return false }

        // Do not replace a planned session. Every destination keeps its own
        // workout when it already has one, and copies can span plan weeks.
        for key in targets {
            let weekday = (key - 1) % 7 + 1
            var edit = weekDayEdits[key] ?? ATHLTHPlanWeekDayEdit()
            // Preferred weekdays may already contain a generated session even
            // before a specific day edit exists. Append rather than overwrite it.
            let hasOriginal = selectedDays.contains(weekday) &&
                edit.isRestDay != true && edit.removeAllWorkouts != true
            let hasDetailedWorkout = edit.detailedWorkout != nil
            edit.isRestDay = false
            edit.removeTemplateDetail = false
            edit.removeAllWorkouts = false
            if hasDetailedWorkout || hasOriginal {
                edit.additionalDetailedWorkouts =
                    (edit.additionalDetailedWorkouts ?? []) + [proposed]
            } else {
                edit.detailedWorkout = proposed
                edit.kind = proposed.kind
                edit.title = proposed.title
                edit.durationMinutes = proposed.durationMinutes
            }
            weekDayEdits[key] = edit
        }
        saveResumableDraft()
        return true
    }

    private func selectedWorkoutForEditor(day: Int) -> ATHLTHPlanStructuredWorkoutBlueprint? {
        let key = weekDayKey(day, weekIndex: selectedPlanWeekIndex)
        guard let edit = weekDayEdits[key], let primary = edit.detailedWorkout else {
            return effectiveDetailedWorkout(for: day)
        }
        let workouts = [primary] + (edit.additionalDetailedWorkouts ?? [])
        return workouts.indices.contains(editingWorkoutIndex)
            ? workouts[editingWorkoutIndex] : primary
    }

    private func moveGuidedWorkout(from index: Int, by offset: Int) {
        let key = weekDayKey(guidedCurrentWeekday, weekIndex: guidedCurrentWeek)
        guard var edit = weekDayEdits[key], let primary = edit.detailedWorkout else { return }
        var workouts = [primary] + (edit.additionalDetailedWorkouts ?? [])
        let destination = index + offset
        guard workouts.indices.contains(index), workouts.indices.contains(destination) else { return }
        workouts.swapAt(index, destination)
        edit.detailedWorkout = workouts[0]
        edit.additionalDetailedWorkouts = Array(workouts.dropFirst())
        edit.kind = workouts[0].kind
        edit.title = workouts[0].title
        edit.durationMinutes = workouts[0].durationMinutes
        weekDayEdits[key] = edit
    }

    private func moveGuidedWorkout(to destinationDay: Int, index: Int) {
        let sourceKey = weekDayKey(guidedCurrentWeekday, weekIndex: guidedCurrentWeek)
        let destinationKey = weekDayKey(destinationDay, weekIndex: guidedCurrentWeek)
        guard sourceKey != destinationKey,
              var source = weekDayEdits[sourceKey],
              let primary = source.detailedWorkout else { return }
        var sourceWorkouts = [primary] + (source.additionalDetailedWorkouts ?? [])
        guard sourceWorkouts.indices.contains(index) else { return }
        let moving = sourceWorkouts.remove(at: index)
        if let next = sourceWorkouts.first {
            source.detailedWorkout = next
            source.additionalDetailedWorkouts = Array(sourceWorkouts.dropFirst())
            source.kind = next.kind
            source.title = next.title
            source.durationMinutes = next.durationMinutes
        } else {
            // Explicitly mark the emptied date as rest. Otherwise the legacy
            // scheduler would manufacture a default 45-minute workout.
            source.detailedWorkout = nil
            source.additionalDetailedWorkouts = nil
            source.kind = nil
            source.title = nil
            source.durationMinutes = nil
            source.isRestDay = true
            source.removeTemplateDetail = true
        }
        weekDayEdits[sourceKey] = source

        var destination = weekDayEdits[destinationKey] ?? ATHLTHPlanWeekDayEdit()
        destination.isRestDay = false
        destination.removeTemplateDetail = false
        if destination.detailedWorkout == nil {
            destination.detailedWorkout = moving
            destination.kind = moving.kind
            destination.title = moving.title
            destination.durationMinutes = moving.durationMinutes
        } else {
            destination.additionalDetailedWorkouts =
                (destination.additionalDetailedWorkouts ?? []) + [moving]
        }
        weekDayEdits[destinationKey] = destination
    }

    // Move one independent block between existing sessions without dropping either
    // workout. Reject moves that would invalidate the source or destination.
    private func moveGuidedBlock(
        from sourceIndex: Int,
        blockIndex: Int,
        copy: Bool = false,
        to destinationDay: Int,
        workoutIndex: Int
    ) {
        let sourceKey = weekDayKey(guidedCurrentWeekday, weekIndex: guidedCurrentWeek)
        let targetKey = weekDayKey(destinationDay, weekIndex: guidedCurrentWeek)
        guard let sourceEdit = weekDayEdits[sourceKey],
              let sourcePrimary = sourceEdit.detailedWorkout,
              let targetEdit = weekDayEdits[targetKey],
              let targetPrimary = targetEdit.detailedWorkout else { return }

        var sourceWorkouts = [sourcePrimary] + (sourceEdit.additionalDetailedWorkouts ?? [])
        var targetWorkouts = [targetPrimary] + (targetEdit.additionalDetailedWorkouts ?? [])
        guard sourceWorkouts.indices.contains(sourceIndex),
              targetWorkouts.indices.contains(workoutIndex),
              sourceWorkouts[sourceIndex].blocks.indices.contains(blockIndex),
              sourceKey != targetKey || sourceIndex != workoutIndex else { return }

        let selected = sourceWorkouts[sourceIndex].blocks[blockIndex]
        let sourceBlocks = sourceWorkouts[sourceIndex].blocks
        // Move a complete linked group together, retaining its internal order.
        // Unlinked blocks move individually.
        let movingIndices = sourceBlocks.indices.filter { candidate in
            if let group = selected.groupID {
                return sourceBlocks[candidate].groupID == group
            }
            return candidate == blockIndex
        }
        let movingBlocks = movingIndices.map { sourceBlocks[$0] }
        var updatedSource = sourceWorkouts[sourceIndex]
        if !copy {
            updatedSource.blocks = sourceBlocks.enumerated().compactMap {
                movingIndices.contains($0.offset) ? nil : $0.element
            }
        }
        var updatedTarget = targetWorkouts[workoutIndex]
        updatedTarget.blocks.append(contentsOf: movingBlocks)
        // An empty or otherwise invalid source requires explicit session
        // deletion instead; never silently lose a workout or break a superset.
        guard updatedSource.isValid, updatedTarget.isValid else { return }
        previousGuidedEdits = weekDayEdits
        // A move changes the recipe. Recalculate only when the estimator has
        // enough information; never replace a known duration with a guess.
        if let minutes = ATHLTHWorkoutDurationEstimator.minutes(for: updatedSource.blocks) {
            updatedSource.durationMinutes = minutes
        }
        if let minutes = ATHLTHWorkoutDurationEstimator.minutes(for: updatedTarget.blocks) {
            updatedTarget.durationMinutes = minutes
        }
        updatedSource.kind = workoutKind(for: updatedSource.blocks)
        updatedTarget.kind = workoutKind(for: updatedTarget.blocks)
        if updatedSource.kind != .running { updatedSource.routeID = nil }
        if updatedTarget.kind != .running { updatedTarget.routeID = nil }

        if sourceKey == targetKey {
            sourceWorkouts[sourceIndex] = updatedSource
            sourceWorkouts[workoutIndex] = updatedTarget
            var edit = sourceEdit
            edit.detailedWorkout = sourceWorkouts[0]
            edit.additionalDetailedWorkouts = Array(sourceWorkouts.dropFirst())
            edit.kind = sourceWorkouts[0].kind
            edit.title = sourceWorkouts[0].title
            edit.durationMinutes = sourceWorkouts[0].durationMinutes
            weekDayEdits[sourceKey] = edit
        } else {
            sourceWorkouts[sourceIndex] = updatedSource
            targetWorkouts[workoutIndex] = updatedTarget
            var source = sourceEdit
            source.detailedWorkout = sourceWorkouts[0]
            source.additionalDetailedWorkouts = Array(sourceWorkouts.dropFirst())
            source.kind = sourceWorkouts[0].kind
            source.title = sourceWorkouts[0].title
            source.durationMinutes = sourceWorkouts[0].durationMinutes
            var target = targetEdit
            target.detailedWorkout = targetWorkouts[0]
            target.additionalDetailedWorkouts = Array(targetWorkouts.dropFirst())
            target.kind = targetWorkouts[0].kind
            target.title = targetWorkouts[0].title
            target.durationMinutes = targetWorkouts[0].durationMinutes
            weekDayEdits[sourceKey] = source
            weekDayEdits[targetKey] = target
        }
    }


    /// Guided mode and quick week mode render exactly the same expandable
    /// workout card and phase-detail engine. Only navigation and creation
    /// actions differ: guided mode advances one explicitly planned day at a time.
    // Single authoritative advanced day screen, replacing the legacy
    // week-preview card while preserving the existing dated edit store.
    private var guidedCurrentDayCard: some View {
        ATHLTHAdvancedGuidedDayView(
            date: guidedCurrentDate,
            weekNumber: guidedCurrentWeek + 1,
            totalWeeks: weekCount,
            dayIndex: guidedDayCursor % 7,
            startDate: startDate,
            workouts: previewWorkouts(for: guidedCurrentWeekday),
            isRestDay: weekDayEdits[
                weekDayKey(guidedCurrentWeekday, weekIndex: guidedCurrentWeek)
            ]?.isRestDay == true,
            suggestedTraining: isSuggestedTrainingDay(guidedCurrentWeekday, week: guidedCurrentWeek),
            pinsDayActions: usesPinnedGuidedDayLayout,
            dragScope: planDragScope,
            dateKey: guidedDateKey(at: guidedDayCursor),
            onDropItem: { item, workout, phase, before in
                movePlanDrag(item, to: guidedDateKey(at: guidedDayCursor), workout: workout, phase: phase, before: before)
            },
            onDeleteBlock: { workout, block in
                deletePlanBlock(key: guidedDateKey(at: guidedDayCursor), workout: workout, block: block)
            },
            onClearDay: { pendingClearDay = guidedDateKey(at: guidedDayCursor) },
            onSelectDay: { absoluteDay in
                // The grouped menu spans all plan weeks, not just this week.
                guidedDayCursor = min(max(0, absoluteDay), weekCount * 7 - 1)
            },
            onAddExercise: { phase, workoutIndex in
                openPlanStudioExercise(
                    day: guidedCurrentWeekday, week: guidedCurrentWeek,
                    phase: phase, workoutIndex: workoutIndex
                )
            },
            onAddWorkout: {
                advancedAddDestination = AdvancedAddDestination(
                    day: guidedCurrentWeekday, week: guidedCurrentWeek,
                    phase: .main, kind: .workout)
            },
            onQuick: { quick in
                addAdvancedQuickContent(quick)
            },
            onEditWorkout: { index in
                selectedPlanWeekIndex = guidedCurrentWeek
                editPreviewWorkout(guidedCurrentWeekday, index: index)
            },
            onEditBlock: { workoutIndex, blockIndex in
                selectedPlanWeekIndex = guidedCurrentWeek
                editPreviewWorkout(
                    guidedCurrentWeekday, index: workoutIndex,
                    focusedBlockIndex: blockIndex
                )
            },
            onDeleteWorkout: { index in
                removeGuidedWorkout(day: guidedCurrentWeekday,
                                    week: guidedCurrentWeek, index: index)
            },
            onCoachFill: {
                coachFillScope = [guidedDateKey(at: guidedDayCursor)]
                coachPlanScope = .selected
                coachSessionFocus = .automatic
                coachSessionGoal = ""
                coachModeWeights = [:]
                coachBikeEquipmentConfirmed = false
                coachReturnToReview = reviewingGuidedDay
                aiPlanAction = "fill"
                showingGuidedAIConsent = true
            },
            onRestDay: {
                selectedPlanWeekIndex = guidedCurrentWeek
                toggleRestDay(guidedCurrentWeekday)
            }
        )
    }

    private func openPlanStudioExercise(
        day: Int, week: Int, phase: WorkoutPhaseKind, workoutIndex: Int
    ) {
        // The advanced workout editor owns reps/sets, pauses, intervals,
        // phase placement and exercise-library selection in both contexts.
        selectedPlanWeekIndex = week
        editingWorkoutIndex = workoutIndex
        addingExtraWorkout = false
        quickStudioOption = nil
        studioInitialPhase = phase
        studioInitialQuickAdd = "exercise"
        composingAdvancedDay = WeekDayEditorSelection(id: day)
    }

    private func insertGuidedLibraryExercise(
        _ blocks: [WorkoutTemplateBlock], day: Int, week: Int,
        workoutIndex: Int
    ) {
        guard !blocks.isEmpty else { return }
        let key = weekDayKey(day, weekIndex: week)
        var edit = weekDayEdits[key] ?? ATHLTHPlanWeekDayEdit()
        let extras = edit.additionalDetailedWorkouts ?? []
        let editingExtra = workoutIndex > 0 && extras.indices.contains(workoutIndex - 1)
        let stretchingOnly = blocks.allSatisfy { $0.wellnessKind == .stretching }
        let selectedPrimary = edit.detailedWorkout ??
            (edit.removeTemplateDetail ? nil : structuredWorkoutsByDay[day])
        var workout = (editingExtra ? extras[workoutIndex - 1] : selectedPrimary) ??
            ATHLTHPlanStructuredWorkoutBlueprint(
                title: stretchingOnly
                    ? ATHLTHLocalization.choose(english: "Stretching", norwegian: "Uttøyning")
                    : ATHLTHLocalization.choose(
                        english: "Strength workout", norwegian: "Styrkeøkt"),
                kind: stretchingOnly ? .mobility : .strength,
                durationMinutes: 30, routeID: nil, blocks: [])
        for block in blocks {
            var next = WorkoutTemplateBlock(
                sequence: (workout.blocks.map(\.sequence).max() ?? 0) + 1,
                kind: block.kind, title: block.title,
                exerciseSlug: block.exerciseSlug,
                distanceMeters: block.distanceMeters,
                repetitions: block.repetitions,
                durationSeconds: block.durationSeconds,
                targetWeightKilograms: block.targetWeightKilograms,
                loadNote: block.loadNote, notes: block.notes,
                phase: block.phase
            )
            next.setCount = block.setCount
            next.restBetweenSetsSeconds = block.restBetweenSetsSeconds
            next.exerciseID = block.exerciseID
            next.exerciseSnapshot = block.exerciseSnapshot
            // Preserve the shared Studio block taxonomy; wellness is not
            // a strength exercise and must remain runnable after saving.
            next.wellnessKind = block.wellnessKind
            next.activityTag = block.activityTag
            next.cardioActivity = block.cardioActivity
            next.routeID = block.routeID
            workout.blocks.append(next)
        }
        workout.kind = workoutKind(for: workout.blocks)
        if let estimate = ATHLTHWorkoutDurationEstimator.minutes(for: workout.blocks) {
            workout.durationMinutes = estimate
        }
        if editingExtra {
            var copies = extras
            copies[workoutIndex - 1] = workout
            edit.additionalDetailedWorkouts = copies
        } else {
            edit.detailedWorkout = workout
            edit.title = workout.title
            edit.kind = workout.kind
            edit.durationMinutes = workout.durationMinutes
        }
        edit.isRestDay = false
        edit.removeTemplateDetail = false
        edit.removeAllWorkouts = false
        weekDayEdits[key] = edit
        selectedDays.insert(day)
        sessionsPerWeek = selectedDays.count
    }

    private func insertGuidedLibraryWorkout(
        _ workout: PlannedSession, day: Int, week: Int
    ) {
        // Preserve the complete existing workout, including its extras, using
        // the same native snapshot bridge as editing an existing plan.
        var blueprint = ATHLTHPlanStructuredWorkoutBlueprint.editingSnapshot(workout)
        blueprint.sourceSessionID = nil
        guard blueprint.isValid else {
            creationError = ATHLTHLocalization.choose(
                english: "This workout has no editable exercise or running steps.",
                norwegian: "Denne økten mangler øvelser eller løpesteg som kan planlegges.")
            return
        }
        selectedPlanWeekIndex = week
        let key = weekDayKey(day, weekIndex: week)
        let existing = planWorkouts(key: key)
        previousGuidedEdits = weekDayEdits
        writePlanWorkouts(existing + [blueprint], key: key)
        selectedDays.insert(day)
        sessionsPerWeek = selectedDays.count
        saveResumableDraft()
    }

    /// Inline interval/superset insertion uses the same dated override
    /// as library workouts and the Studio. Only complete, executable groups
    /// are committed. Never replace an unrelated existing workout.
    private func insertAdvancedInlineGroup(
        _ steps: [WorkoutTemplateBlock], kind: WorkoutKind,
        day: Int, week: Int
    ) {
        guard !steps.isEmpty, steps.count <= 200,
              steps.contains(where: { $0.kind == .run || $0.kind == .exercise })
        else { return }
        let groupIDs = Set(steps.compactMap(\.groupID))
        guard groupIDs.count == 1,
              steps.allSatisfy({ $0.groupID == steps.first?.groupID }) else {
            return
        }
        selectedPlanWeekIndex = week
        let key = weekDayKey(day, weekIndex: week)
        var edit = weekDayEdits[key] ?? ATHLTHPlanWeekDayEdit()
        let base = edit.removeTemplateDetail ? nil :
            (edit.detailedWorkout ?? structuredWorkoutsByDay[day])
        let first = steps.first
        let title = first?.groupKind == .superset
            ? ATHLTHLocalization.choose(
                english: "Superset workout", norwegian: "Supersett"
            )
            : ATHLTHLocalization.choose(
                english: "Interval workout", norwegian: "Intervalløkt"
            )
        var blueprint = ATHLTHPlanStructuredWorkoutBlueprint(
            title: title, kind: kind,
            durationMinutes: ATHLTHWorkoutDurationEstimator.minutes(
                for: steps
            ) ?? 30, routeID: nil, blocks: steps
        )
        guard blueprint.isValid else { return }

        var appendAsExtra = false
        if var existing = base, existing.isValid {
            if existing.kind == kind &&
               existing.blocks.count + steps.count <= 200 {
                existing.blocks += steps
                existing.blocks = existing.blocks.enumerated().map {
                    ATHLTHWorkoutPhasePlacement.renumbered(
                        $0.element, sequence: $0.offset + 1
                    )
                }
                if let minutes = ATHLTHWorkoutDurationEstimator.minutes(
                    for: existing.blocks
                ) {
                    existing.durationMinutes = minutes
                }
                if existing.isValid {
                    blueprint = existing
                } else {
                    appendAsExtra = true
                }
            } else {
                appendAsExtra = true
            }
        }
        if appendAsExtra {
            // Never replace a complete workout when merging would exceed
            // playback limits or the activity type differs.
            edit.additionalDetailedWorkouts =
                (edit.additionalDetailedWorkouts ?? []) + [blueprint]
            edit.isRestDay = false
            edit.removeTemplateDetail = false
            edit.removeAllWorkouts = false
            weekDayEdits[key] = edit
            selectedDays.insert(day)
            sessionsPerWeek = selectedDays.count
            saveResumableDraft()
            return
        }

        edit.detailedWorkout = blueprint
        edit.title = blueprint.title
        edit.kind = blueprint.kind
        edit.durationMinutes = blueprint.durationMinutes
        edit.isRestDay = false
        edit.removeTemplateDetail = false
        edit.removeAllWorkouts = false
        weekDayEdits[key] = edit
        selectedDays.insert(day)
        sessionsPerWeek = selectedDays.count
        saveResumableDraft()
    }

    /// A quick chip inserts a real executable block immediately, without
    /// presenting Workout Studio. Exercise and complete-workout library
    /// selections remain pickers (never a second workout editing engine).
    private func addAdvancedQuickContent(_ choice: String) {
        let day = guidedCurrentWeekday
        let week = guidedCurrentWeek
        selectedPlanWeekIndex = week
        switch choice {
        case "workout":
            advancedAddDestination = AdvancedAddDestination(
                day: day, week: week, phase: .main, kind: .workout)
        case "exercise":
            advancedAddDestination = AdvancedAddDestination(
                day: day, week: week, phase: .main, kind: .exercise)
        default:
            guard let block = guidedQuickBlock(for: choice) else { return }
            appendGuidedQuickBlock(block, on: day, week: week)
        }
    }

    private func guidedQuickBlock(for choice: String) -> WorkoutTemplateBlock? {
        var block: WorkoutTemplateBlock
        let title: String
        let seconds: TimeInterval
        switch choice {
        case "walking", "running", "active-rest":
            title = choice == "walking"
                ? ATHLTHLocalization.choose(english: "Walk", norwegian: "Gå")
                : choice == "running"
                    ? ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
                    : ATHLTHLocalization.choose(english: "Active recovery", norwegian: "Aktiv pause")
            seconds = choice == "walking" ? 1_800 : choice == "running" ? 1_200 : 120
            block = WorkoutTemplateBlock(
                sequence: 1, kind: .run, title: title,
                exerciseSlug: nil, distanceMeters: nil,
                repetitions: nil, durationSeconds: seconds,
                targetWeightKilograms: nil, loadNote: nil, notes: nil,
                phase: .main
            )
            block.cardioActivity = choice == "running" ? .running : .walking
            if choice == "active-rest" {
                block.activityTag = "active_recovery"
                block.cardioActivity = .running
                block.phase = .recovery
            }
            return block
        case "strength":
            title = ATHLTHLocalization.choose(
                english: "Free strength training", norwegian: "Fri styrketrening"
            )
            // Same library exercise slug used by the native free-strength mode.
            return WorkoutTemplateBlock(
                sequence: 1, kind: .exercise, title: title,
                exerciseSlug: "athlth-native-free-strength-training",
                distanceMeters: nil, repetitions: nil, durationSeconds: nil,
                targetWeightKilograms: nil, loadNote: nil, notes: nil,
                phase: .main
            )
        case "cycling", "yoga", "meditation", "stretching":
            title = choice == "cycling"
                ? ATHLTHLocalization.choose(english: "Cycling", norwegian: "Sykling")
                : choice == "yoga" ? "Yoga"
                : choice == "meditation"
                    ? ATHLTHLocalization.choose(english: "Meditation", norwegian: "Meditasjon")
                    : ATHLTHLocalization.choose(english: "Stretching", norwegian: "Uttøying")
            seconds = choice == "cycling" ? 1_800 : choice == "yoga" ? 900
                : choice == "meditation" ? 300 : 600
            block = WorkoutTemplateBlock(
                sequence: 1, kind: .note, title: title,
                exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                durationSeconds: seconds, targetWeightKilograms: nil,
                loadNote: nil, notes: nil,
                phase: choice == "stretching" ? .cooldown :
                    choice == "meditation" ? .recovery : .main
            )
            switch choice {
            case "cycling": block.activityTag = "cycling"
            case "yoga": block.wellnessKind = .yoga
            case "meditation": block.wellnessKind = .meditation
            default: block.wellnessKind = .stretching
            }
            return block
        case "rest":
            return WorkoutTemplateBlock(
                sequence: 1, kind: .rest,
                title: ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause"),
                exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                durationSeconds: 90, targetWeightKilograms: nil,
                loadNote: nil, notes: nil, phase: .main
            )
        default:
            return nil
        }
    }

    /// Every selected date owns an ordered list of separate workouts.
    /// Quick chips append to its primary workout; the gold new-workout action
    /// always creates a distinct entry. Unrelated entries are not touched.
    private func appendGuidedQuickBlock(
        _ block: WorkoutTemplateBlock, on day: Int, week: Int
    ) {
        let key = weekDayKey(day, weekIndex: week)
        var edit = weekDayEdits[key] ?? ATHLTHPlanWeekDayEdit()
        var current = edit.detailedWorkout ??
            (edit.removeTemplateDetail || edit.removeAllWorkouts == true
                ? nil : structuredWorkoutsByDay[day])
        let next = ATHLTHWorkoutPhasePlacement.renumbered(
            block, sequence: (current?.blocks.map(\.sequence).max() ?? 0) + 1
        )
        if var workout = current {
            guard workout.blocks.count < 200 else { return }
            workout.blocks.append(next)
            workout.kind = workoutKind(for: workout.blocks)
            workout.durationMinutes = ATHLTHWorkoutDurationEstimator.minutes(
                for: workout.blocks
            ) ?? max(5, workout.durationMinutes)
            current = workout
        } else {
            let blocks = [next]
            current = ATHLTHPlanStructuredWorkoutBlueprint(
                title: next.title, kind: workoutKind(for: blocks),
                durationMinutes: ATHLTHWorkoutDurationEstimator.minutes(
                    for: blocks
                ) ?? max(5, Int((next.durationSeconds ?? 600) / 60)),
                routeID: nil, blocks: blocks
            )
        }
        guard let current, current.isValid else { return }
        edit.detailedWorkout = current
        edit.title = current.title
        edit.kind = current.kind
        edit.durationMinutes = current.durationMinutes
        edit.isRestDay = false
        edit.removeTemplateDetail = false
        edit.removeAllWorkouts = false
        weekDayEdits[key] = edit
        selectedDays.insert(day)
        sessionsPerWeek = selectedDays.count
        saveResumableDraft()
    }

    private func planWorkouts(key: Int) -> [ATHLTHPlanStructuredWorkoutBlueprint] {
        guard (1...weekCount * 7).contains(key) else { return [] }
        return advancedWeekItems(for: (key - 1) / 7)
            .first { $0.weekday == (key - 1) % 7 + 1 }?.workouts ?? []
    }

    private func writePlanWorkouts(_ workouts: [ATHLTHPlanStructuredWorkoutBlueprint], key: Int) {
        var edit = weekDayEdits[key] ?? ATHLTHPlanWeekDayEdit()
        edit.detailedWorkout = workouts.first
        edit.additionalDetailedWorkouts = Array(workouts.dropFirst())
        edit.title = workouts.first?.title
        edit.kind = workouts.first?.kind
        edit.durationMinutes = workouts.first?.durationMinutes
        edit.isRestDay = false
        edit.removeTemplateDetail = true
        edit.removeAllWorkouts = workouts.isEmpty
        weekDayEdits[key] = edit
    }

    private func revisedPlanWorkout(_ workout: ATHLTHPlanStructuredWorkoutBlueprint,
                                    blocks: [WorkoutTemplateBlock]) -> ATHLTHPlanStructuredWorkoutBlueprint {
        var result = workout
        result.blocks = blocks.enumerated().map {
            ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1)
        }
        result.kind = workoutKind(for: result.blocks)
        if result.kind != .running { result.routeID = nil }
        if let duration = ATHLTHWorkoutDurationEstimator.minutes(for: result.blocks) {
            result.durationMinutes = duration
        }
        return result
    }

    private func deletePlanBlock(key: Int, workout: Int, block: UUID) {
        var workouts = planWorkouts(key: key)
        guard workouts.indices.contains(workout),
              let selected = workouts[workout].blocks.first(where: { $0.editorDragID == block }) else { return }
        let remaining = workouts[workout].blocks.filter {
            if let group = selected.groupID { return $0.groupID != group }
            return $0.editorDragID != block
        }
        if remaining.isEmpty { workouts.remove(at: workout) }
        else {
            let updated = revisedPlanWorkout(workouts[workout], blocks: remaining)
            guard updated.isValid else { return }
            workouts[workout] = updated
        }
        previousGuidedEdits = weekDayEdits
        writePlanWorkouts(workouts, key: key)
        saveResumableDraft()
    }

    private func movePlanDrag(_ item: String, to targetKey: Int, workout targetIndex: Int?,
                              phase: WorkoutPhaseKind?, before: UUID?) -> Bool {
        guard let drag = ATHLTHPlanDragPayload.decode(item, scope: planDragScope),
              (1...weekCount * 7).contains(drag.dateKey),
              (1...weekCount * 7).contains(targetKey) else { return false }
        var source = planWorkouts(key: drag.dateKey)
        guard source.indices.contains(drag.workout) else { return false }
        var target = drag.dateKey == targetKey ? source : planWorkouts(key: targetKey)
        if let id = drag.block {
            guard let targetIndex, target.indices.contains(targetIndex), let phase,
                  let selected = source[drag.workout].blocks.first(where: { $0.editorDragID == id }) else { return false }
            let original = source[drag.workout].blocks
            func belongs(_ block: WorkoutTemplateBlock) -> Bool {
                if let group = selected.groupID { return block.groupID == group }
                return block.editorDragID == id
            }
            let moving = original.filter(belongs)
            let remaining = original.filter { !belongs($0) }
            if let before, moving.contains(where: { $0.editorDragID == before }),
               drag.dateKey == targetKey && drag.workout == targetIndex { return false }
            let sameWorkout = drag.dateKey == targetKey && drag.workout == targetIndex
            let destination = sameWorkout ? remaining : target[targetIndex].blocks
            var inserted = destination
            if let before, let position = inserted.firstIndex(where: { $0.editorDragID == before }) {
                var boundary = position
                if let group = inserted[position].groupID {
                    while boundary > 0 && inserted[boundary - 1].groupID == group { boundary -= 1 }
                }
                let members = ATHLTHWorkoutPhasePlacement.insertingRecipe(moving, into: [], destination: phase)
                inserted.insert(contentsOf: members, at: boundary)
            } else {
                inserted = ATHLTHWorkoutPhasePlacement.insertingRecipe(moving, into: destination, destination: phase)
            }
            let revisedTarget = revisedPlanWorkout(target[targetIndex], blocks: inserted)
            guard revisedTarget.isValid else { return false }
            if sameWorkout {
                source[drag.workout] = revisedTarget
            } else {
                // Moving the last block transfers the entire remaining content;
                // remove the emptied workout rather than leave a phantom session.
                if !remaining.isEmpty {
                    let revisedSource = revisedPlanWorkout(source[drag.workout], blocks: remaining)
                    guard revisedSource.isValid else { return false }
                    source[drag.workout] = revisedSource
                }
                if drag.dateKey == targetKey {
                    source[targetIndex] = revisedTarget
                } else {
                    target[targetIndex] = revisedTarget
                }
                if remaining.isEmpty { source.remove(at: drag.workout) }
            }
        } else {
            // A complete workout belongs between workout cards or on a
            // date, never inside another workout's exercise/phase target.
            guard phase == nil, before == nil else { return false }
            let moving = source.remove(at: drag.workout)
            if drag.dateKey == targetKey {
                guard let targetIndex else { return false }
                guard let insertion = ATHLTHPlanDragPayload.insertionIndex(
                    from: drag.workout, before: targetIndex, count: source.count + 1)
                else { return false }
                source.insert(moving, at: insertion)
            } else {
                target.insert(moving, at: min(targetIndex ?? target.count, target.count))
            }
        }
        previousGuidedEdits = weekDayEdits
        writePlanWorkouts(source, key: drag.dateKey)
        if drag.dateKey != targetKey { writePlanWorkouts(target, key: targetKey) }
        saveResumableDraft()
        return true
    }

    /// Delete by the position in the visible day's workout list. Promoting
    /// the next workout retains its full recipe, extras, and planned time.
    private func removeGuidedWorkout(day: Int, week: Int, index: Int) {
        selectedPlanWeekIndex = week
        let key = weekDayKey(day, weekIndex: week)
        let current = previewWorkouts(for: day)
        guard current.indices.contains(index) else { return }
        var remaining = current
        remaining.remove(at: index)
        previousGuidedEdits = weekDayEdits
        var edit = weekDayEdits[key] ?? ATHLTHPlanWeekDayEdit()
        if let first = remaining.first {
            edit.detailedWorkout = first
            edit.additionalDetailedWorkouts = Array(remaining.dropFirst())
            edit.title = first.title
            edit.kind = first.kind
            edit.durationMinutes = first.durationMinutes
            edit.removeAllWorkouts = false
            edit.removeTemplateDetail = false
        } else {
            edit.detailedWorkout = nil
            edit.additionalDetailedWorkouts = nil
            edit.title = nil
            edit.kind = nil
            edit.durationMinutes = nil
            edit.removeTemplateDetail = true
            edit.removeAllWorkouts = true
        }
        edit.isRestDay = false
        weekDayEdits[key] = edit
        saveResumableDraft()
    }

    /// Calls the same Supabase Coach generator used by the full AI plan flow.
    /// No HealthKit history or injury notes are sent from this shortcut.
    /// The request is explicitly consent-gated and never saves automatically.
    @MainActor
    private func generateGuidedAISuggestions() async {
        guard !isGuidedAIFilling, !completedPlanCreation, session.signedIn,
              (step == .week || step == .review), mode == .advanced else { return }

        guard session.hasPaidAccess else {
            guidedAIError = AIProgramError.premiumRequired.localizedDescription
            return
        }
        isGuidedAIFilling = true
        defer { isGuidedAIFilling = false }

        let athleteID = session.profile.userID
        let requestedStart = startDate
        let requestedWeeks = weekCount
        let originalEdits = weekDayEdits
        let originalTemplates = structuredWorkoutsByDay
        let originalPreferredDays = selectedDays
        let scope = coachPlanScope
        let requestedFocus = coachSessionFocus
        let requestedGoal = coachSessionGoal
        let activityWeights = requestedFocus == .automatic || !coachModeWeights.isEmpty
            ? effectiveCoachModes : [:]
        let generatorFocus: ATHLTHCoachSessionFocus = activityWeights.count > 1 || !availableCoachSessionFocuses.contains(requestedFocus) ? .automatic : requestedFocus
        let resolvedFocus = activityWeights.count > 1 ? TrainingFocus.hybrid : generatorFocus.resolvedFocus(aiTrainingFocus)
        let requestedScope = coachReplacementKeys
        guard !requestedScope.isEmpty else { return }
        let preferred = guidedTargetDays ?? selectedDays
        let trainingKeys: Set<Int>
        switch scope {
        case .selected: trainingKeys = requestedScope
        case .remaining: trainingKeys = remainingGuidedCoachKeys.intersection(requestedScope)
        case .entire:
            trainingKeys = ATHLTHGuidedPlanAutofill.rebuildTrainingKeys(
                weeks: requestedWeeks, preferredDays: preferred, eligibleKeys: requestedScope)
        }
        let replacingKeys: Set<Int>? = requestedScope
        var availableDays = preferred.isEmpty ? Set([1, 3, 5]) : preferred
        availableDays.formUnion(trainingKeys.map { ($0 - 1) % 7 + 1 })
        let scopeNotes: String
        switch scope {
        case .selected: scopeNotes = "Plan workouts on explicitly selected dates only."
        case .remaining: scopeNotes = "Keep existing workouts and rest days. Complete the original weekly target."
        case .entire: scopeNotes = "Rebuild the plan using the original training frequency and recovery days."
        }
        let planningWeeks = (0..<weekCount).map { advancedWeekItems(for: $0) }
        var plannedMuscles: [Int: Set<String>] = [:]
        var plannedModes: [Int: [ATHLTHCoachMode]] = [:]
        var plannedDemandingKeys: Set<Int> = []
        for (week, days) in planningWeeks.enumerated() {
            for day in days {
                let key = week * 7 + day.weekday
                plannedMuscles[key] = ATHLTHCoachScheduleVariety.muscleKeys(day.workouts.flatMap(\.blocks))
                plannedModes[key] = day.workouts.map { ATHLTHCoachMode.classify(blocks: $0.blocks, kind: $0.kind) }
                if day.workouts.contains(where: { ATHLTHUniversalCoachPolicy.isDemanding($0.blocks) }) {
                    plannedDemandingKeys.insert(key)
                }
            }
        }
        // Read already-available history only on a Coach request and only
        // with the existing Coach History permission. No HealthKit refresh,
        // background polling or modification of the Home health cards.
        let historyAllowed = CoachHistoryPermission.isEnabled(userID: athleteID)
        let strengthEvidence = historyAllowed ? ATHLTHCoachStrengthIntelligence.snapshot(from: coachStrengthStore.workoutHistory) : nil
        let calendar = Calendar.current
        let cutoff = Date().addingTimeInterval(-28 * 86_400)
        let anchor = calendar.startOfDay(for: requestedStart)
        var recentSessions: [(position: Int, sessions: [String])] = []
        var recentMuscles: [Int: Set<String>] = [:]
        var historyNotes = ""
        var recentLongestByMode: [ATHLTHCoachMode: Int] = [:]
        var aerobicEvidence: [ATHLTHCoachMode: ATHLTHUniversalCoachPolicy.AerobicEvidence] = [:]
        if historyAllowed {
            let dated = ATHLTHUniversalCoachPolicy.datedStrengthEvidence(
                history: coachStrengthStore.workoutHistory, anchor: anchor)
            recentSessions = dated.sessions
            recentMuscles = dated.muscles
            let workouts = coachHealthStore.workouts.filter { $0.startDate >= cutoff && $0.endDate <= Date() && $0.duration.isFinite && $0.duration > 0 }
            aerobicEvidence = ATHLTHUniversalCoachPolicy.aerobicEvidence(workouts: workouts)
            recentLongestByMode = aerobicEvidence.mapValues(\.longestMinutes)
            let minutes = Int(workouts.reduce(0.0) { $0 + $1.duration } / 60)
            let kilometers = workouts.reduce(0.0) { $0 + ($1.distanceMeters ?? 0) } / 1000
            historyNotes = "Available 28-day recorded workouts: \(workouts.count), \(minutes) minutes, \(kilometers) km. " + (strengthEvidence?.summary ?? "")
        }
        let contextDays = planningWeeks.enumerated().flatMap { week, days in
            days.map { day in
                AIProgramExistingDay(weekNumber: week + 1, dayIndex: day.weekday,
                    dayTitle: day.title, existingSessions: day.workouts.map { workout in
                        workout.title + ": " + workout.blocks.map { block in
                            block.title + " [sets=\(block.setCount ?? 1), reps=\(block.repetitions ?? 0), seconds=\(block.durationSeconds ?? 0), kg=\(block.targetWeightKilograms ?? 0), rest=\(block.restBetweenSetsSeconds ?? 0)]"
                        }.joined(separator: ", ")
                    })
            }
        }
        let minutes = min(max(advancedSessionMinutes, 5), 180)
        let maximumGenerated = max(1, Dictionary(grouping: trainingKeys, by: { ($0 - 1) / 7 }).values.map(\.count).max() ?? 0)
        let request = AIProgramRequest(
            mode: AIProgramGenerationMode.generate.rawValue,
            startDate: ISO8601DateFormatter().string(from: requestedStart),
            weekCount: requestedWeeks,
            sessionsPerWeek: maximumGenerated,
            aiChoosesFrequency: false,
            preferredDays: availableDays.sorted(),
            sessionDurationMinutes: minutes,
            userNotes: "Activity: \(resolvedFocus.title). Goal: \(goal.title). " +
                "Requested workout focus: \(requestedFocus.title). Athlete's specific goal: \(requestedGoal). " +
                "Equipment: \(equipment.rawValue). Plan progressive, editable training " +
                "on the selected weekdays; keep recovery days and realistic intensity. " +
                "Use recorded history only when available; missing history is not inactivity. " + historyNotes +
                " Session-count distribution: " + activityWeights.map { "\($0.key.rawValue) \($0.value)%" }.sorted().joined(separator: ", ") + ". " + scopeNotes +
                " Selected measurable goals: " + planAIGoalContext +
                " Requested changes: " + String(aiAdjustmentInstruction.prefix(2000)),
            injurySafetyNotes: injuryFree
                ? editableProfile?.injuriesOrLimitations
                : injuriesOrLimitations,
            coachStrengthContext: strengthEvidence,
            goals: [AIProgramGoalInput(focus: resolvedFocus)] + goalStore.activeGoals.filter { selectedGoalIDs.contains($0.id) }.map { AIProgramGoalInput(goal: $0) },
            existingDays: contextDays
        )

        do {
            let draft: AIProgramDraft
            if trainingKeys.isEmpty {
                draft = ATHLTHGuidedPlanAutofill.restOnlyDraft(weeks: requestedWeeks)
            } else {
                if exerciseLibrary.allExercises.isEmpty { await exerciseLibrary.refresh() }
                guard !exerciseLibrary.allExercises.isEmpty else {
                    guidedAIError = ATHLTHLocalization.choose(
                        english: "The exercise library could not be loaded. No dates were changed.",
                        norwegian: "Øvelsesbiblioteket kunne ikke lastes inn. Ingen datoer ble endret.")
                    return
                }
                draft = try await guidedAIService.generate(request,
                    library: exerciseLibrary.allExercises,
                    savedWorkouts: session.savedWorkoutTemplates,
                    focus: resolvedFocus, gymAvailable: equipment != .home,
                    selectedDateKeys: trainingKeys, sessionFocus: generatorFocus,
                    replacingDateKeys: requestedScope,
                    plannedMusclesByDate: plannedMuscles, sessionGoal: requestedGoal,
                    recentCompletedSessions: recentSessions, recentCompletedMuscles: recentMuscles,
                    modeWeights: activityWeights, plannedModesByDate: plannedModes,
                    trainingGoal: goal.title + " " + planAIGoalContext,
                    recentLongestByMode: recentLongestByMode, plannedDemandingKeys: plannedDemandingKeys,
                    verifiedDropSetLoads: historyAllowed
                        ? ATHLTHUniversalCoachPolicy.dropSetEvidence(history: coachStrengthStore.workoutHistory)
                        : [:],
                    aerobicEvidence: aerobicEvidence,
                    bikeEquipmentConfirmed: coachBikeEquipmentConfirmed,
                    favoriteExerciseIDs: coachFavorites.coachExerciseIDs(for: session.profile.userID),
                    excludedExerciseIDs: ATHLTHCoachPreferences.excludedIDs(for: session.profile.userID),
                    strengthHistory: historyAllowed ? coachStrengthStore.workoutHistory : [])
            }
            guard !completedPlanCreation, (step == .week || step == .review),
                  session.signedIn, session.profile.userID == athleteID,
                  startDate == requestedStart, weekCount == requestedWeeks,
                  weekDayEdits == originalEdits, structuredWorkoutsByDay == originalTemplates,
                  selectedDays == originalPreferredDays else {
                // Never apply a response to a changed account or date range.
                return
            }

            let issues = ATHLTHPlanDraftValidator.issues(
                in: draft,
                expectedWeeks: requestedWeeks,
                allowedDayIndexes: availableDays,
                maximumSessionsPerWeek: maximumGenerated,
                lockedDayKeys: [],
                requireFullWeeks: true,
                allowRestOnly: trainingKeys.isEmpty
            )
            guard issues.isEmpty else {
                guidedAIError = ATHLTHLocalization.choose(
                    english: "ATHLTH Coach returned an incomplete or incompatible plan. No dates were changed. Please retry.",
                    norwegian: "ATHLTH Coach leverte en ufullstendig plan eller økter som ikke passer valgene dine. Ingen datoer ble endret. Prøv igjen."
                )
                return
            }

            let proposal = try aiProposal(draft, replacing: replacingKeys, minutes: minutes)
            if !trainingKeys.allSatisfy({ key in
                let edit = proposal.edits[key]
                return edit?.isRestDay != true &&
                    (edit?.detailedWorkout?.isValid == true ||
                     (edit?.additionalDetailedWorkouts ?? []).contains(where: \.isValid))
            }) {
                guidedAIError = ATHLTHLocalization.choose(
                    english: "ATHLTH Coach did not provide a workout for every selected date. Your plan is unchanged.",
                    norwegian: "ATHLTH Coach foreslo ikke en økt på alle valgte datoer. Planen din er uendret.")
                return
            }
            guard proposal.hasChanges else {
                guidedAIError = ATHLTHLocalization.choose(
                    english: "Every date is already planned. ATHLTH Coach will not replace workouts or rest days.",
                    norwegian: "Alle dagene er allerede planlagt. ATHLTH Coach erstatter ikke økter eller hviledager."
                )
                return
            }
            guidedAIFillPreview = GuidedAIFillPreview(
                draft: draft, proposal: proposal,
                originalEdits: originalEdits, originalTemplates: originalTemplates,
                originalPreferredDays: originalPreferredDays,
                replacingKeys: replacingKeys,
                ownerID: athleteID, planStart: requestedStart, weekCount: requestedWeeks
            )
        } catch {
            // Do not hide actionable generator/validation errors behind one
            // generic message. The plan is still untouched.
            if error is CancellationError { return }
            guidedAIError = error.localizedDescription + "\n\n" + ATHLTHLocalization.choose(
                english: "Your plan is unchanged.", norwegian: "Planen din er uendret.")
        }
    }

    @MainActor
    private func applyGuidedAISuggestions(_ preview: GuidedAIFillPreview) {
        guard !completedPlanCreation, session.signedIn, session.profile.userID == preview.ownerID,
              startDate == preview.planStart, weekCount == preview.weekCount,
              weekDayEdits == preview.originalEdits,
              structuredWorkoutsByDay == preview.originalTemplates,
              selectedDays == preview.originalPreferredDays else {
            guidedAIFillPreview = nil
            return
        }
        do {
            let proposal = try aiProposal(
                preview.draft, replacing: preview.replacingKeys,
                minutes: min(max(advancedSessionMinutes, 5), 180))
            guard proposal.hasChanges else {
                guidedAIFillPreview = nil
                return
            }
            previousGuidedEdits = weekDayEdits
            weekDayEdits = proposal.edits
            firstGuidedWeekDecisionMade = true
            guidedWeekAwaitingDecision = nil
            if coachReturnToReview { openGuidedSummary() }
            coachFillScope = nil
            coachReturnToReview = false
            guidedAIFillPreview = nil
            saveResumableDraft()
        } catch {
            guidedAIFillPreview = nil
            guidedAIError = ATHLTHLocalization.choose(
                english: "ATHLTH Coach could not prepare suggestions. Your plan is unchanged. Please try again shortly.",
                norwegian: "ATHLTH Coach kunne ikke lage forslag. Planen din er bevart. Prøv igjen om litt."
            )
        }
    }

    private func coachPreviewWorkout(_ workout: ATHLTHPlanStructuredWorkoutBlueprint, reason: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(workout.title, systemImage: workout.kind.systemImage)
                .font(.system(size: 18, weight: .semibold, design: .serif))
                .foregroundStyle(ATHLTHTrainDesign.ink)
            Text(ATHLTHLocalization.choose(english: "Estimated \(workout.durationMinutes) min", norwegian: "Estimert \(workout.durationMinutes) min"))
                .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            ATHLTHCoachWorkoutRationale(blocks: workout.blocks, kind: workout.kind, reason: reason)
            ForEach(ATHLTHWorkoutTimelinePresentation.sections(for: workout.blocks)) { section in
                Label(section.phase.title, systemImage: section.phase.symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                ForEach(Array(section.blocks.enumerated()), id: \.offset) { pair in
                    VStack(alignment: .leading, spacing: 4) {
                        if let method = pair.element.groupKind,
                           pair.offset == 0 || section.blocks[pair.offset - 1].groupID != pair.element.groupID {
                            HStack(spacing: 5) {
                                Image(systemName: method.symbol)
                                Text(method.title)
                                if let clock = pair.element.groupClockSeconds, method.usesGroupClock {
                                    if method == .emom {
                                        Text("· \(Int(clock)) " + ATHLTHLocalization.choose(english: "sec/station", norwegian: "sek/stasjon"))
                                        if let rounds = pair.element.groupRounds {
                                            Text("· \(rounds) " + ATHLTHLocalization.choose(english: "rounds", norwegian: "runder"))
                                        }
                                    } else {
                                        Text("· " + ATHLTHWorkoutDurationEstimator.conciseDuration(clock) + " " + ATHLTHLocalization.choose(english: "total", norwegian: "totalt"))
                                    }
                                } else if let rounds = pair.element.groupRounds {
                                    Text("· \(rounds) " + ATHLTHLocalization.choose(english: "rounds", norwegian: "runder"))
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                        }
                        Text(pair.element.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ATHLTHTrainDesign.ink)
                        if let target = pair.element.targetText, !target.isEmpty {
                            Text(target).font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                        }
                        if let rest = pair.element.restBetweenSetsSeconds, rest > 0 {
                            Text(ATHLTHLocalization.choose(english: "Rest between sets: \(Int(rest)) sec", norwegian: "Pause mellom sett: \(Int(rest)) sek"))
                                .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(9)
                    .background(ATHLTHTrainDesign.canvas, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private func guidedAIFillReview(_ preview: GuidedAIFillPreview) -> some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    Text(ATHLTHLocalization.choose(
                        english: "Review ATHLTH Coach's suggestions",
                        norwegian: "Se gjennom forslagene fra ATHLTH Coach"
                    ))
                    .font(.system(size: 25, weight: .semibold, design: .serif))
                    .foregroundStyle(ATHLTHTrainDesign.ink)

                    Text(ATHLTHLocalization.choose(
                        english: "\(preview.proposal.addedWorkouts) new workouts · \(preview.proposal.restDays) rest days. Only the changes shown below will be applied.",
                        norwegian: "\(preview.proposal.addedWorkouts) nye økter · \(preview.proposal.restDays) hviledager. Bare endringene nedenfor blir brukt."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)

                    ForEach(Array(preview.draft.weeks.enumerated()), id: \.offset) { pair in
                        let changedDays = pair.element.days.filter { day in
                            let key = pair.offset * 7 + day.dayIndex
                            return preview.replacingKeys?.contains(key) ?? (preview.originalEdits[key] == nil && preview.originalTemplates[day.dayIndex] == nil)
                        }.sorted {
                            dateForWeekDay($0.dayIndex, weekIndex: pair.offset) <
                            dateForWeekDay($1.dayIndex, weekIndex: pair.offset)
                        }
                        if !changedDays.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(ATHLTHLocalization.choose(english: "WEEK", norwegian: "UKE") + " \(pair.offset + 1)")
                                    .font(.caption.weight(.bold)).tracking(1.4)
                                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                                ForEach(changedDays, id: \.dayIndex) { day in
                                    let key = pair.offset * 7 + day.dayIndex
                                    let edit = preview.proposal.edits[key]
                                    let workouts = (edit?.detailedWorkout.map { [$0] } ?? []) + (edit?.additionalDetailedWorkouts ?? [])
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(dateForWeekDay(day.dayIndex, weekIndex: pair.offset).formatted(.dateTime.weekday(.wide).day().month(.wide)))
                                            .font(.headline)
                                        if workouts.isEmpty {
                                            Label(ATHLTHLocalization.choose(english: "Rest day", norwegian: "Hviledag"), systemImage: "moon.stars")
                                                .font(.subheadline).foregroundStyle(ATHLTHTrainDesign.secondary)
                                        }
                                        ForEach(Array(workouts.enumerated()), id: \.offset) { item in
                                            coachPreviewWorkout(item.element, reason: day.sessions.indices.contains(item.offset) ? day.sessions[item.offset].coachReason : nil)
                                        }
                                    }
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 14))
                                }
                            }
                            .padding(.bottom, 6)
                        }
                    }
                    Text(ATHLTHLocalization.choose(english: "Dates not shown remain unchanged.", norwegian: "Datoer som ikke vises, beholdes uendret."))
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                }
                .padding(18)
            }
            .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(
                english: "ATHLTH Coach suggestions", norwegian: "Forslag fra ATHLTH Coach"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) {
                        guidedAIFillPreview = nil
                        coachFillScope = nil
                        coachReturnToReview = false
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    applyGuidedAISuggestions(preview)
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Apply suggestions", norwegian: "Bruk forslagene"),
                          systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 51)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTrainDesign.bronze)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(.regularMaterial)
            }
        }
        .presentationDetents([.large])
    }

    private var guidedWeekDecisionSource: Int? {
        if reviewingGuidedDay { return nil }
        if let pending = guidedWeekAwaitingDecision, pending < weekCount - 1 {
            return pending
        }
        // A pre-2.1.2 saved draft could already be at the first-week decision.
        if guidedDayCursor == 7 && !firstGuidedWeekDecisionMade &&
           weekCount > 1 && (1...7).allSatisfy({
               ATHLTHGuidedPlanDayPolicy.isPlanned(
                   weekDayEdits[weekDayKey($0, weekIndex: 0)]
               )
           }) {
            return 0
        }
        return nil
    }

    private func guidedCompletedWeekDecision(sourceWeek: Int) -> some View {
        let remaining = max(0, weekCount - sourceWeek - 1)
        let trainingDays = (1...7).filter { day in
            let edit = weekDayEdits[weekDayKey(day, weekIndex: sourceWeek)]
            return edit?.isRestDay != true && edit?.detailedWorkout?.isValid == true
        }.count
        let workouts = (1...7).reduce(0) { total, day in
            guard let edit = weekDayEdits[weekDayKey(day, weekIndex: sourceWeek)],
                  edit.isRestDay != true, edit.detailedWorkout?.isValid == true else {
                return total
            }
            return total + 1 + (edit.additionalDetailedWorkouts?.count ?? 0)
        }
        return VStack(alignment: .leading, spacing: 15) {
            stepIntro(
                eyebrow: ATHLTHLocalization.choose(
                    english: "WEEK \(sourceWeek + 1) COMPLETE",
                    norwegian: "UKE \(sourceWeek + 1) ER FERDIG"),
                title: ATHLTHLocalization.choose(
                    english: "How will you plan the rest?",
                    norwegian: "Hvordan planlegger vi resten?"),
                subtitle: ATHLTHLocalization.choose(
                    english: "Copy this week's workouts to the remaining weeks, or continue date by date.",
                    norwegian: "Kopier ukens økter videre, eller fortsett dag for dag."),
                icon: "checkmark.seal"
            )
            builderPanel {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(workouts) " + ATHLTHLocalization.choose(
                        english: "workouts", norwegian: "økter") +
                        " · \(7 - trainingDays) " + ATHLTHLocalization.choose(
                            english: "rest days", norwegian: "hviledager"))
                        .font(.headline)
                    Text(ATHLTHLocalization.choose(
                        english: "Copies are independent; dates you have already planned remain unchanged.",
                        norwegian: "Uker kan redigeres hver for seg. Dager du allerede har fylt ut, beholdes."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            ATHLTHPlanWeekApproachCard(
                icon: "rectangle.on.rectangle",
                title: ATHLTHLocalization.choose(
                    english: "Copy to all remaining weeks",
                    norwegian: "Kopier til alle resterende uker"),
                subtitle: ATHLTHLocalization.choose(
                    english: "Use this week as the starting point for the rest of the plan.",
                    norwegian: "Bruk denne uken som utgangspunkt for resten av planen.")
            ) {
                completeGuidedWeekDecision(sourceWeek: sourceWeek, copies: remaining)
            }
            if remaining > 1 {
                builderPanel {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(ATHLTHLocalization.choose(
                            english: "Copy to a chosen number of weeks",
                            norwegian: "Kopier til et antall uker"
                        ))
                        .font(.subheadline.weight(.semibold))
                        Stepper(
                            "\(min(repeatWeekCount, remaining)) " +
                                ATHLTHLocalization.choose(english: "weeks", norwegian: "uker"),
                            value: $repeatWeekCount, in: 1...remaining
                        )
                        Button(ATHLTHLocalization.choose(
                            english: "Copy and continue", norwegian: "Kopier og fortsett"
                        )) {
                            completeGuidedWeekDecision(
                                sourceWeek: sourceWeek,
                                copies: min(repeatWeekCount, remaining)
                            )
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                }
            }
            ATHLTHPlanWeekApproachCard(
                icon: "arrow.right",
                title: ATHLTHLocalization.choose(
                    english: "Continue day by day", norwegian: "Fortsett dag for dag"),
                subtitle: ATHLTHLocalization.choose(
                    english: "Move to the next week without copying.",
                    norwegian: "Gå til neste uke uten å kopiere noe.")
            ) {
                completeGuidedWeekDecision(sourceWeek: sourceWeek, copies: 0)
            }
            ATHLTHPlanWeekApproachCard(
                icon: "calendar",
                title: ATHLTHLocalization.choose(
                    english: "Switch to week overview", norwegian: "Bytt til ukeoversikt"),
                subtitle: ATHLTHLocalization.choose(
                    english: "Keep this week's work and continue in the calendar.",
                    norwegian: "Behold ukens økter og fortsett i ukeoversikten.")
            ) {
                completeGuidedWeekDecision(sourceWeek: sourceWeek, copies: 0)
                selectBuildMethod(.weekByWeek)
            }
        }
    }

    private func completeGuidedWeekDecision(sourceWeek: Int, copies: Int) {
        if copies > 0 {
            weekDayEdits = ATHLTHGuidedPlanAutofill.copy(
                from: sourceWeek, into: weekDayEdits,
                numberOfWeeks: copies, totalWeeks: weekCount
            )
        }
        if sourceWeek == 0 { firstGuidedWeekDecisionMade = true }
        guidedWeekAwaitingDecision = nil
        guidedDayCursor = min((sourceWeek + 1 + max(0, copies)) * 7, weekCount * 7)
        selectedPlanWeekIndex = guidedCurrentWeek
        saveResumableDraft()
    }

    private func guidedDateKey(at position: Int) -> Int {
        let date = Calendar.current.date(
            byAdding: .day, value: position,
            to: Calendar.current.startOfDay(for: startDate)
        ) ?? startDate
        let weekday = (Calendar.current.component(.weekday, from: date) + 5) % 7 + 1
        return weekDayKey(weekday, weekIndex: position / 7)
    }

    private func advanceGuidedDay() {
        guard guidedDayCursor < weekCount * 7 else { return }
        if (0..<weekCount).allSatisfy({ guidedWorkoutCount(week: $0) >= guidedWeeklyTarget }) {
            openGuidedSummary()
        } else if guidedDayCursor + 1 >= weekCount * 7 {
            requestGuidedSummary()
        } else {
            guidedWeekAwaitingDecision = nil
            firstGuidedWeekDecisionMade = true
            guidedDayCursor += 1
        }
        saveResumableDraft()
    }

    private func quickDaySeed(_ option: QuickDayOption) -> [WorkoutTemplateBlock] {
        if option == .strength { return [] }
        if option == .run || option == .walk {
            var run = WorkoutTemplateBlock(
                sequence: 1, kind: .run, title: option.title,
                exerciseSlug: nil, distanceMeters: nil,
                repetitions: nil,
                durationSeconds: option == .run ? 1_200 : 1_800,
                targetWeightKilograms: nil, loadNote: nil,
                notes: nil, phase: .main
            )
            run.cardioActivity = option == .run ? .running : .walking
            return [run]
        }
        let wellness: WorkoutWellnessKind = {
            switch option {
            case .meditation: return .meditation
            case .stretching: return .stretching
            case .yoga: return .yoga
            default: return .mobility
            }
        }()
        var block = WorkoutTemplateBlock(
            sequence: 1, kind: .note, title: option.title,
            exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
            durationSeconds: wellness == .meditation ? 300 :
                wellness == .yoga ? 900 : 600,
            targetWeightKilograms: nil, loadNote: nil,
            notes: nil, phase: wellness == .meditation ? .recovery : .main
        )
        block.wellnessKind = wellness
        return [block]
    }

    private func chooseQuickWorkout(_ option: QuickDayOption, on day: Int) {
        quickStudioOption = option
        addingExtraWorkout = false
        editingWorkoutIndex = 0
        if editingWeekDay != nil {
            pendingStudioDay = WeekDayEditorSelection(id: day)
            editingWeekDay = nil
        } else {
            if weekPlanningApproach == .guided { selectedPlanWeekIndex = guidedCurrentWeek }
            composingAdvancedDay = WeekDayEditorSelection(id: day)
        }
    }

    private func quickDayChoiceGrid(for day: Int) -> some View {
        ATHLTHPlanSurface {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(ATHLTHLocalization.choose(
                        english: "Quick choice", norwegian: "Hurtigvalg"))
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(ATHLTHLocalization.choose(
                        english: "Edit freely afterwards", norwegian: "Rediger etterpå"))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3),
                          spacing: 8) {
                    ForEach(QuickDayOption.allCases) { option in
                        Button {
                            chooseQuickWorkout(option, on: day)
                        } label: {
                            VStack(spacing: 5) {
                                Image(systemName: option.symbol)
                                    .font(.system(size: 18, weight: .medium))
                                Text(option.title)
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .frame(maxWidth: .infinity, minHeight: 61)
                            .background(ATHLTHPlanDesign.selectedSurface,
                                in: RoundedRectangle(cornerRadius: 12))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(ATHLTHPlanDesign.outline, lineWidth: 0.8)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// Reopening a rest day keeps the date empty and does not resurrect a
    /// previously removed template workout.
    private func toggleRestDay(_ day: Int) {
        let key = weekDayKey(day)
        let currentlyResting = weekDayEdits[key]?.isRestDay == true ||
            advancedWeekItems(for: selectedPlanWeekIndex)
                .first(where: { $0.weekday == day })?.isRestDay == true
        if currentlyResting {
            updateWeekDay(day) { edit in
                edit.isRestDay = false
                edit.removeTemplateDetail = true
            }
        } else {
            setRestDay(day)
        }
    }

    private func setRestDay(_ day: Int) {
        updateWeekDay(day) { edit in
            edit.isRestDay = true
            edit.detailedWorkout = nil
            edit.title = nil
            edit.kind = nil
            edit.durationMinutes = nil
            edit.removeTemplateDetail = true
            edit.removeAllWorkouts = false
            edit.additionalDetailedWorkouts = nil
            edit.trainingPlace = nil
        }
    }

    private func workoutKind(for blocks: [WorkoutTemplateBlock]) -> WorkoutKind {
        let runs = blocks.filter { $0.kind == .run }
        let hasStrength = blocks.contains { $0.kind == .exercise }
        let hasRunning = runs.contains { $0.cardioActivity != .walking }
        let hasWalking = runs.contains { $0.cardioActivity == .walking }
        let hasCycling = blocks.contains { $0.activityTag == "cycling" }
        let hasWellness = blocks.contains { $0.wellnessKind != nil }
        if [hasRunning, hasWalking, hasStrength, hasCycling, hasWellness]
            .filter({ $0 }).count > 1 {
            return .custom
        }
        if hasRunning { return .running }
        if hasWalking { return .walking }
        if !blocks.isEmpty && blocks.allSatisfy({ $0.kind == .rest }) {
            return .recovery
        }
        // Cycling has its own category, but WorkoutKind has no cycling case.
        // Never label a cycling-only session as strength.
        if blocks.contains(where: { $0.activityTag == "cycling" }) {
            return .custom
        }
        let wellness = blocks.compactMap(\.wellnessKind)
        if !wellness.isEmpty {
            return wellness.allSatisfy { $0 == .meditation } ? .recovery : .mobility
        }
        return .strength
    }

    private func assignLibraryWorkout(_ workout: PlannedSession, to day: Int, asExtra: Bool) {
        let blocks = ATHLTHUnifiedWorkout.editorBlocks(from: workout)
        let blueprint = ATHLTHPlanStructuredWorkoutBlueprint(
            title: workout.title,
            kind: workoutKind(for: blocks),
            durationMinutes: workout.durationMinutes ?? 45,
            routeID: workout.routeID,
            blocks: blocks
        )
        guard blueprint.isValid else {
            creationError = ATHLTHLocalization.choose(
                english: "This workout has no editable exercise or running steps.",
                norwegian: "Denne økten mangler øvelser eller løpesteg som kan planlegges."
            )
            return
        }
        updateWeekDay(day) { edit in
            edit.isRestDay = false
            edit.removeAllWorkouts = false
            if asExtra {
                edit.additionalDetailedWorkouts = (edit.additionalDetailedWorkouts ?? []) + [blueprint]
            } else {
                edit.detailedWorkout = blueprint
                edit.kind = blueprint.kind
                edit.title = blueprint.title
                edit.durationMinutes = blueprint.durationMinutes
            }
            edit.removeTemplateDetail = false
        }
    }

    private func planDayActionsSheet(for day: Int) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    ATHLTHPlanSectionIntro(
                        eyebrow: dateForWeekDay(day, weekIndex: selectedPlanWeekIndex)
                            .formatted(.dateTime.weekday(.wide).day().month(.wide)),
                        title: ATHLTHLocalization.choose(
                            english: "Plan this day", norwegian: "Planlegg denne dagen"
                        ),
                        subtitle: ATHLTHLocalization.choose(
                            english: "Choose a full workout, build your own or set a rest day.",
                            norwegian: "Velg en komplett økt, bygg en egen eller legg inn hviledag."
                        ),
                        icon: "calendar.day.timeline.left"
                    )
                    if let edit = weekDayEdits[weekDayKey(day)] {
                        Text(edit.isRestDay == true
                             ? ATHLTHLocalization.choose(english: "Rest day", norwegian: "Hviledag")
                             : (edit.detailedWorkout?.title ?? effectiveWorkoutTitle(for: day)))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    if weekDayEdits[weekDayKey(day)]?.detailedWorkout == nil {
                        quickDayChoiceGrid(for: day)
                    }
                    ATHLTHPlanWeekApproachCard(
                        icon: "mappin.and.ellipse",
                        title: weekDayEdits[weekDayKey(day)]?.trainingPlace?.name ??
                            ATHLTHLocalization.choose(
                                english: "Training place (optional)",
                                norwegian: "Treningssted (valgfritt)"),
                        subtitle: weekDayEdits[weekDayKey(day)]?.trainingPlace?.address
                            .isEmpty == false
                            ? (weekDayEdits[weekDayKey(day)]?.trainingPlace?.address ?? "")
                            : ATHLTHLocalization.choose(
                                english: "Address, gym, hotel, sports ground or favorites.",
                                norwegian: "Adresse, senter, hotell, idrettsanlegg eller favoritter.")
                    ) {
                        reopenDayAfterPlace = WeekDayEditorSelection(id: day)
                        pendingTrainingPlaceDay = WeekDayEditorSelection(id: day)
                        editingWeekDay = nil
                    }
                    if let dayEdit = weekDayEdits[weekDayKey(day)],
                       dayEdit.isRestDay != true, let primary = dayEdit.detailedWorkout {
                        ATHLTHPlanSurface {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(ATHLTHLocalization.choose(
                                    english: "PLANNED WORKOUT", norwegian: "PLANLAGT ØKT"))
                                    .font(.caption2.weight(.bold))
                                    .tracking(1.2)
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                ForEach(Array(([primary] +
                                    (dayEdit.additionalDetailedWorkouts ?? [])).enumerated()),
                                        id: \.offset) { entry in
                                    let index = entry.offset
                                    let workout = entry.element
                                    Button {
                                        editingWorkoutIndex = index
                                        addingExtraWorkout = false
                                        pendingStudioDay = WeekDayEditorSelection(id: day)
                                        editingWeekDay = nil
                                    } label: {
                                        VStack(alignment: .leading, spacing: 8) {
                                            HStack {
                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(workout.title)
                                                        .font(.headline)
                                                    Text("\(workout.durationMinutes) min · \(workout.blocks.count) " +
                                                         ATHLTHLocalization.choose(
                                                            english: "steps", norwegian: "steg"))
                                                        .font(.caption)
                                                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                                }
                                                Spacer()
                                                Image(systemName: "square.and.pencil")
                                            }
                                            ForEach(WorkoutPhaseKind.allCases) { phase in
                                                let count = workout.blocks.filter {
                                                    $0.resolvedPhase == phase
                                                }.count
                                                if count > 0 {
                                                    Label(phase.title + " · \(count)",
                                                          systemImage: phase.symbol)
                                                        .font(.caption)
                                                }
                                            }
                                            Text(ATHLTHLocalization.choose(
                                                english: "Tap to edit exercises, warm-up, intervals, pace and heart-rate zones.",
                                                norwegian: "Trykk for å redigere øvelser, oppvarming, intervaller, tempo og pulssoner."))
                                                .font(.caption2)
                                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                        }
                                        .foregroundStyle(ATHLTHPlanDesign.ink)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    ATHLTHPlanWeekApproachCard(
                        icon: "plus.circle",
                        title: ATHLTHLocalization.choose(english: "Build planned workout", norwegian: "Bygg planlagt økt"),
                        subtitle: ATHLTHLocalization.choose(
                            english: "Create a detailed workout in ATHLTH Studio.",
                            norwegian: "Lag en detaljert treningsøkt i ATHLTH Studio."
                        )
                    ) {
                        addingExtraWorkout = false
                        pendingStudioDay = WeekDayEditorSelection(id: day)
                        editingWeekDay = nil
                    }
                    ATHLTHPlanWeekApproachCard(
                        icon: "books.vertical",
                        title: ATHLTHLocalization.choose(english: "Choose complete workout", norwegian: "Velg komplett treningsøkt"),
                        subtitle: ATHLTHLocalization.choose(
                            english: "Find saved workouts with all exercises and intervals.",
                            norwegian: "Hent lagrede økter med alle øvelser og intervaller."
                        )
                    ) {
                        selectingExtraFromLibrary = false
                        pendingLibraryDay = WeekDayEditorSelection(id: day)
                        editingWeekDay = nil
                    }
                    if weekDayEdits[weekDayKey(day)]?.detailedWorkout != nil {
                        ATHLTHPlanWeekApproachCard(
                            icon: "plus.square.on.square",
                            title: ATHLTHLocalization.choose(english: "Add another workout", norwegian: "Legg til en ekstra økt"),
                            subtitle: ATHLTHLocalization.choose(
                                english: "Create a second workout on this day.",
                                norwegian: "Bygg en ny økt samme dag."
                            )
                        ) {
                            addingExtraWorkout = true
                            pendingStudioDay = WeekDayEditorSelection(id: day)
                            editingWeekDay = nil
                        }
                        ATHLTHPlanWeekApproachCard(
                            icon: "books.vertical",
                            title: ATHLTHLocalization.choose(english: "Add another from library", norwegian: "Legg til en ekstra økt fra bibliotek"),
                            subtitle: ATHLTHLocalization.choose(
                                english: "Choose an existing full workout.",
                                norwegian: "Velg en eksisterende komplett økt."
                            )
                        ) {
                            selectingExtraFromLibrary = true
                            pendingLibraryDay = WeekDayEditorSelection(id: day)
                            editingWeekDay = nil
                        }
                    }
                    ATHLTHPlanWeekApproachCard(
                        icon: "moon.stars",
                        title: ATHLTHLocalization.choose(english: "Rest day", norwegian: "Hviledag"),
                        subtitle: ATHLTHLocalization.choose(
                            english: "Leave this date empty.",
                            norwegian: "La denne dagen være uten treningsøkt."
                        )
                    ) {
                        setRestDay(day)
                        editingWeekDay = nil
                    }
                }
                .padding(18)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(english: "Planned day", norwegian: "Planlagt dag"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) {
                        editingWeekDay = nil
                    }
                }
            }
        }
    }

    // Advanced → Week-by-week is a new single surface. The original
    // weekStep is retained exclusively for the Simple/legacy route.
    private var advancedWeekBuilderStep: some View {
        // Build each week's lightweight projection once per render instead
        // of traversing the same 52-week plan separately for each metric.
        let weeks = (0..<weekCount).map { advancedWeekItems(for: $0) }
        let current = weeks.indices.contains(selectedPlanWeekIndex) ? weeks[selectedPlanWeekIndex] : []
        return VStack(alignment: .leading, spacing: 18) {
        ATHLTHAdvancedWeekBuilderView(
            selectedWeek: $selectedPlanWeekIndex,
            selectedDay: $selectedAdvancedWeekDay,
            weekCount: $weekCount,
            startDate: startDate,
            days: current,
            workoutsPerWeek: weeks.map { $0.reduce(0) { $0 + $1.workouts.count } },
            weekSymbols: weeks.map { items in
                items.sorted(by: { $0.date < $1.date })
                    .map { day in
                        day.isRestDay ? "moon.stars" :
                        day.kind?.systemImage ?? (day.planned ? "plus.circle" : "moon.stars")
                    }
            },
            onEditWorkout: { day, workoutIndex in
                editPreviewWorkout(day, index: workoutIndex)
            },
            onSaveQuickWorkout: { day, choice, name, minutes in
                saveInlineQuickWorkout(day: day, choice: choice, name: name, minutes: minutes)
            },
            canUndo: !planUndoHistory.isEmpty,
            canRedo: !planRedoHistory.isEmpty,
            onUndo: { replayPlanEdits(undo: true) },
            onRedo: { replayPlanEdits(undo: false) },
            onTransferWorkout: { day, index, targets, move in
                transferPlanWorkout(day: day, index: index, targets: targets, move: move)
            },
            onReviewWithCoach: { startCoachRemaining(returnToReview: false) },
            onSaveWorkoutToLibrary: { day, index in
                let workouts = planWorkouts(key: weekDayKey(day))
                guard workouts.indices.contains(index), workouts[index].isValid, session.signedIn else { return false }
                _ = session.saveSharedWorkout(workouts[index].applying(to: nil))
                return true
            },
            onEditBlock: { day, workoutIndex, blockIndex in
                editPreviewWorkout(
                    day, index: workoutIndex, focusedBlockIndex: blockIndex
                )
            },
            onAddExercise: { day, workoutIndex, phase in
                openPlanStudioExercise(
                    day: day, week: selectedPlanWeekIndex,
                    phase: phase, workoutIndex: workoutIndex
                )
            },
            onAddWorkout: { day in
                advancedAddDestination = AdvancedAddDestination(
                    day: day, week: selectedPlanWeekIndex,
                    phase: .main, kind: .workout)
            },
            onMarkRest: { day in
                toggleRestDay(day)
            },
            onQuick: { day, choice in
                addAdvancedWeekQuickContent(day: day, choice: choice)
            },
            onAddGroup: { day, blocks, kind in
                insertAdvancedInlineGroup(
                    blocks, kind: kind,
                    day: day, week: selectedPlanWeekIndex
                )
            },
            onCopyWeek: { source, destinations, overwrite in
                copyAdvancedWeek(from: source, to: destinations, overwrite: overwrite)
            },
            onMakeRecoveryWeek: { week in
                let current = selectedPlanWeekIndex
                selectedPlanWeekIndex = week
                for day in 1...7 { setRestDay(day) }
                selectedPlanWeekIndex = current
            },
            dragScope: planDragScope,
            onDropItem: { item, day, workout, phase, before in
                movePlanDrag(item, to: weekDayKey(day), workout: workout, phase: phase, before: before)
            },
            onDeleteWorkout: { day, index in
                removeGuidedWorkout(day: day, week: selectedPlanWeekIndex, index: index)
            },
            onDeleteBlock: { day, workout, block in
                deletePlanBlock(key: weekDayKey(day), workout: workout, block: block)
            },
            onClearDay: { day in pendingClearDay = weekDayKey(day) }
        )
            if selectedPlanWeekIndex < weekCount - 1 {
                HStack(spacing: 12) {
                    Button(ATHLTHLocalization.choose(english: "Next week", norwegian: "Neste uke")) {
                        selectedPlanWeekIndex += 1
                        selectedAdvancedWeekDay = nil
                        saveResumableDraft()
                    }
                    Button(ATHLTHLocalization.choose(english: "Copy to remaining weeks and review", norwegian: "Kopier til resten og se over")) {
                        copyAdvancedWeek(from: selectedPlanWeekIndex,
                            to: Array((selectedPlanWeekIndex + 1)..<weekCount), overwrite: false)
                        step = .review
                    }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func advancedWeekItems(for week: Int) -> [ATHLTHAdvancedWeekBuilderView.Day] {
        (1...7).map { weekday in
            let edit = weekDayEdits[weekDayKey(weekday, weekIndex: week)]
            let primary = edit?.removeAllWorkouts == true ? nil : (edit?.detailedWorkout ??
                (edit?.removeTemplateDetail == true
                    ? nil : structuredWorkoutsByDay[weekday]))
            let extras = edit?.removeAllWorkouts == true ? [] : (edit?.additionalDetailedWorkouts ?? [])
            let planned = selectedDays.contains(weekday) ||
                edit?.isRestDay == false ||
                edit?.kind != nil || edit?.title != nil ||
                primary != nil || !extras.isEmpty
            let isRest = edit?.isRestDay == true
            return ATHLTHAdvancedWeekBuilderView.Day(
                weekday: weekday,
                date: dateForWeekDay(weekday, weekIndex: week),
                isRestDay: isRest,
                workouts: isRest ? [] : ([primary].compactMap { $0 } + extras),
                suggestedTitle: edit?.title ?? workoutTitleOverridesByDay[weekday],
                planned: planned
            )
        }
    }

    private func copyAdvancedWeek(from source: Int, to destinations: [Int],
                                  overwrite: Bool) {
        guard (0..<weekCount).contains(source) else { return }
        let targets = Set(destinations).filter {
            (0..<weekCount).contains($0) && $0 != source
        }
        for week in targets {
            for weekday in 1...7 {
                let fromKey = weekDayKey(weekday, weekIndex: source)
                let toKey = weekDayKey(weekday, weekIndex: week)
                if !overwrite && (weekDayEdits[toKey] != nil || structuredWorkoutsByDay[weekday] != nil) {
                    // Protect each individually edited destination day.
                    continue
                }
                if var sourceEdit = weekDayEdits[fromKey] {
                    sourceEdit.detailedWorkout?.sourceSessionID = nil
                    sourceEdit.additionalDetailedWorkouts = sourceEdit.additionalDetailedWorkouts?.map {
                        var copy = $0
                        copy.sourceSessionID = nil
                        return copy
                    }
                    weekDayEdits[toKey] = sourceEdit
                } else if overwrite {
                    // Remove its override to restore the unchanged base
                    // pattern; do not accidentally fabricate a workout.
                    weekDayEdits.removeValue(forKey: toKey)
                }
            }
        }
        saveResumableDraft()
    }

    // The quick form writes the same native workout blueprint as the full
    // editor, and appends rather than replacing any existing workout.
    private func transferPlanWorkout(day: Int, index: Int, targets: Set<Int>, move: Bool) -> Bool {
        let source = weekDayKey(day)
        guard (1...7).contains(day), (0..<weekCount).contains(selectedPlanWeekIndex),
              !targets.isEmpty, !targets.contains(source),
              targets.allSatisfy({ (1...weekCount * 7).contains($0) }),
              !move || targets.count == 1 else { return false }
        var original = planWorkouts(key: source)
        guard original.indices.contains(index), original[index].isValid else { return false }
        var workout = original[index]
        // Copies are new occurrences. A move keeps the original occurrence ID.
        if !move { workout.sourceSessionID = nil }
        if isEditingExisting && !editingReusablePlan {
            let today = Calendar.current.startOfDay(for: Date())
            if move && dateForWeekDay(day, weekIndex: selectedPlanWeekIndex) < today { return false }
            guard targets.allSatisfy({
                dateForWeekDay(($0 - 1) % 7 + 1, weekIndex: ($0 - 1) / 7) >= today
            }) else { return false }
        }
        // Append to each destination; never overwrite an existing workout.
        // The saved plan's existing version/history guard still applies.
        for target in targets.sorted() {
            writePlanWorkouts(planWorkouts(key: target) + [workout], key: target)
        }
        if move {
            original.remove(at: index)
            writePlanWorkouts(original, key: source)
        }
        saveResumableDraft()
        return true
    }

    private func saveInlineQuickWorkout(day: Int, choice: String, name: String, minutes: Int) -> Bool {
        guard (1...7).contains(day), (0..<weekCount).contains(selectedPlanWeekIndex),
              (5...180).contains(minutes), var block = guidedQuickBlock(for: choice) else { return false }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if choice != "strength" { block.durationSeconds = Double(minutes * 60) }
        let blueprint = ATHLTHPlanStructuredWorkoutBlueprint(
            title: cleanName.isEmpty ? block.title : cleanName,
            kind: workoutKind(for: [block]), durationMinutes: minutes, routeID: nil, blocks: [block])
        guard blueprint.isValid else { return false }
        let key = weekDayKey(day)
        previousGuidedEdits = weekDayEdits
        writePlanWorkouts(planWorkouts(key: key) + [blueprint], key: key)
        selectedDays.insert(day)
        sessionsPerWeek = selectedDays.count
        saveResumableDraft()
        return true
    }

    private func addAdvancedWeekQuickContent(day: Int, choice: String) {
        switch choice {
        case "running": chooseQuickWorkout(.run, on: day)
        case "walking": chooseQuickWorkout(.walk, on: day)
        case "yoga": chooseQuickWorkout(.yoga, on: day)
        case "meditation": chooseQuickWorkout(.meditation, on: day)
        case "cycling":
            quickStudioOption = nil
            editingWorkoutIndex = 0
            addingExtraWorkout = !previewWorkouts(for: day).isEmpty
            composingAdvancedDay = WeekDayEditorSelection(id: day)
        case "interval", "superset":
            // Inline in the selected week/day, never a separate Studio card.
            break
        case "stretching":
            advancedAddDestination = AdvancedAddDestination(
                day: day, week: selectedPlanWeekIndex,
                phase: .cooldown, kind: .stretching)
        case "rest":
            let key = weekDayKey(day)
            guard var edit = weekDayEdits[key],
                  var workout = edit.detailedWorkout else {
                composingAdvancedDay = WeekDayEditorSelection(id: day)
                return
            }
            workout.blocks.append(WorkoutTemplateBlock(
                sequence: (workout.blocks.map(\.sequence).max() ?? 0) + 1,
                kind: .rest,
                title: ATHLTHLocalization.choose(english: "Rest", norwegian: "Pause"),
                exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                durationSeconds: 90, targetWeightKilograms: nil,
                loadNote: nil, notes: nil, phase: .main
            ))
            edit.detailedWorkout = workout
            weekDayEdits[key] = edit
        default:
            advancedAddDestination = AdvancedAddDestination(
                day: day, week: selectedPlanWeekIndex,
                phase: .main, kind: .exercise)
        }
    }

    private var weekStep: some View {
        VStack(
            alignment: .leading,
            spacing: 16
        ) {
            stepIntro(
                eyebrow:
                    ATHLTHLocalization.choose(
                        english: "03 · TRAINING WEEK",
                        norwegian: "03 · TRENINGSUKEN"
                    ),
                title:
                    ATHLTHLocalization.choose(
                        english: "Choose when you train",
                        norwegian: "Velg når du vil trene"
                    ),
                subtitle:
                    mode == .basic
                    ? ATHLTHLocalization.choose(
                        english:
                            "Pick the number of sessions. ATHLTH spreads them across the week and keeps the other days as rest.",
                        norwegian:
                            "Velg antall økter. ATHLTH fordeler dem gjennom uken og lar resten være hviledager."
                    )
                    : ATHLTHLocalization.choose(
                        english:
                            "Choose the exact training days and define the practical limits around the week.",
                        norwegian:
                            "Velg eksakte treningsdager og legg inn rammene rundt treningsuken."
                    ),
                icon:
                    "calendar.day.timeline.left"
            )

            builderPanel {
                VStack(
                    alignment: .leading,
                    spacing: 14
                ) {
                    HStack {
                        VStack(
                            alignment: .leading,
                            spacing: 2
                        ) {
                            fieldLabel(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Sessions per week",
                                    norwegian:
                                        "Økter per uke"
                                )
                            )

                            Text(
                                ATHLTHLocalization.choose(
                                    english:
                                        "Rest days stay visible in the plan.",
                                    norwegian:
                                        "Hviledager vises tydelig i planen."
                                )
                            )
                            .font(.caption2)
                            .foregroundStyle(
                                ATHLTHTheme.mutedText
                            )
                        }

                        Spacer()

                        HStack(spacing: 8) {
                            Button {
                                sessionsPerWeek =
                                    max(
                                        sessionsPerWeek - 1,
                                        1
                                    )
                            } label: {
                                Image(
                                    systemName:
                                        "minus"
                                )
                                .font(.caption.bold())
                                .frame(
                                    width: 34,
                                    height: 34
                                )
                                .background(
                                    ATHLTHTrainDesign.paleGold,
                                    in: Circle()
                                )
                            }
                            .buttonStyle(.plain)

                            Text(
                                "\(sessionsPerWeek)"
                            )
                            .font(
                                .system(
                                    size: 22,
                                    weight: .bold,
                                    design: .rounded
                                )
                            )
                            .frame(width: 30)

                            Button {
                                sessionsPerWeek =
                                    min(
                                        sessionsPerWeek + 1,
                                        7
                                    )
                            } label: {
                                Image(
                                    systemName:
                                        "plus"
                                )
                                .font(.caption.bold())
                                .frame(
                                    width: 34,
                                    height: 34
                                )
                                .background(
                                    ATHLTHTrainDesign.bronze,
                                    in: Circle()
                                )
                                .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Divider()

                    fieldLabel(
                        ATHLTHLocalization.choose(
                            english: "Training days",
                            norwegian: "Treningsdager"
                        )
                    )

                    dayPicker

                    HStack(spacing: 8) {
                        Image(
                            systemName:
                                "moon.stars.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme.recoveryBlue
                        )

                        Text(
                            ATHLTHLocalization.choose(
                                english:
                                    "\(7 - selectedDays.count) rest day\(7 - selectedDays.count == 1 ? "" : "s") in the week",
                                norwegian:
                                    "\(7 - selectedDays.count) hviledag\(7 - selectedDays.count == 1 ? "" : "er") i uken"
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(
                            ATHLTHTheme.mutedText
                        )
                    }
                }
            }

            builderPanel {
                VStack(
                    alignment: .leading,
                    spacing: 11
                ) {
                    fieldLabel(
                        ATHLTHLocalization.choose(
                            english: "Week setup",
                            norwegian: "Ukeoppsett"
                        )
                    )

                    weeklyPreview

                    Text(
                        ATHLTHLocalization.choose(
                            english:
                                "Tap a workout type to change it. This is only the starting structure and every session remains editable.",
                            norwegian:
                                "Trykk på økttypen for å endre den. Dette er bare startstrukturen, og alle økter kan redigeres senere."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )
                }
            }

            if mode == .advanced {
                builderPanel {
                    VStack(spacing: 13) {
                        Stepper(
                            value:
                                $weeklyTimeBudgetMinutes,
                            in: 60...1_200,
                            step: 30
                        ) {
                            VStack(
                                alignment: .leading,
                                spacing: 2
                            ) {
                                Text(
                                    ATHLTHLocalization.choose(
                                        english:
                                            "Weekly time budget",
                                        norwegian:
                                            "Tidsbudsjett per uke"
                                    )
                                )
                                .font(.subheadline.weight(.semibold))

                                Text(
                                    durationText(
                                        weeklyTimeBudgetMinutes
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    ATHLTHTheme.mutedText
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    private var dayPicker: some View {
        HStack(spacing: 6) {
            ForEach(1...7, id: \.self) {
                dayIndex in
                let selected =
                    selectedDays
                        .contains(dayIndex)

                Button {
                    toggleDay(dayIndex)
                } label: {
                    VStack(spacing: 5) {
                        Text(
                            shortDayName(
                                dayIndex
                            )
                        )
                        .font(.system(size: 9, weight: .bold))

                        Image(
                            systemName:
                                selected
                                    ? "checkmark"
                                    : "moon.fill"
                        )
                        .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(
                        selected
                            ? Color.white
                            : ATHLTHTheme.mutedText
                    )
                    .frame(
                        maxWidth: .infinity,
                        minHeight: 50
                    )
                    .background(
                        selected
                            ? ATHLTHTrainDesign.bronze
                            : ATHLTHTheme.recoveryBlueSoft,
                        in: RoundedRectangle(
                            cornerRadius: 13,
                            style: .continuous
                        )
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func weekDayKey(_ day: Int, weekIndex: Int? = nil) -> Int {
        (weekIndex ?? selectedPlanWeekIndex) * 7 + day
    }

    private func calendarDate(for week: Int, offset: Int) -> Date {
        Calendar.current.date(
            byAdding: .day, value: week * 7 + offset,
            to: Calendar.current.startOfDay(for: startDate)
        ) ?? startDate
    }

    private func dateForWeekDay(_ day: Int, weekIndex: Int) -> Date {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: startDate)
        let startWeekday = (calendar.component(.weekday, from: start) + 5) % 7 + 1
        let dayOffset = (day - startWeekday + 7) % 7 + weekIndex * 7
        return calendar.date(byAdding: .day, value: dayOffset, to: start) ?? start
    }

    private func updateWeekDay(
        _ day: Int, change: (inout ATHLTHPlanWeekDayEdit) -> Void
    ) {
        let key = weekDayKey(day)
        var edit = weekDayEdits[key] ?? ATHLTHPlanWeekDayEdit()
        change(&edit)
        weekDayEdits[key] = edit
    }

    private func effectiveWorkoutKind(for day: Int) -> WorkoutKind {
        weekDayEdits[weekDayKey(day)]?.detailedWorkout?.kind ??
        weekDayEdits[weekDayKey(day)]?.kind ??
        resolvedWorkoutKind(for: day)
    }

    private func effectiveWorkoutTitle(for day: Int) -> String {
        weekDayEdits[weekDayKey(day)]?.detailedWorkout?.title ??
        weekDayEdits[weekDayKey(day)]?.title ??
        resolvedWorkoutTitle(for: day)
    }

    private func effectiveWorkoutMinutes(for day: Int) -> Int {
        weekDayEdits[weekDayKey(day)]?.detailedWorkout?.durationMinutes ??
        weekDayEdits[weekDayKey(day)]?.durationMinutes ??
        resolvedWorkoutMinutes(for: day)
    }

    private func effectiveDetailedWorkout(for day: Int) -> ATHLTHPlanStructuredWorkoutBlueprint? {
        if let edit = weekDayEdits[weekDayKey(day)] {
            if edit.removeAllWorkouts == true { return nil }
            if let detailed = edit.detailedWorkout { return detailed }
            if edit.removeTemplateDetail { return nil }
        }
        return structuredWorkoutsByDay[day]
    }

    private var weekSelector: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(ATHLTHLocalization.choose(
                    english: "Week", norwegian: "Uke"
                ) + " \(selectedPlanWeekIndex + 1) / \(weekCount)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer(minLength: 6)
                Text(calendarDate(for: selectedPlanWeekIndex, offset: 0)
                    .formatted(.dateTime.day().month(.abbreviated)) + " – " +
                     calendarDate(for: selectedPlanWeekIndex, offset: 6)
                    .formatted(.dateTime.day().month(.abbreviated)))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(0..<weekCount, id: \.self) { week in
                            Button {
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    selectedPlanWeekIndex = week
                                }
                            } label: {
                                VStack(spacing: 4) {
                                    Text(ATHLTHLocalization.choose(
                                        english: "WEEK", norwegian: "UKE"
                                    ))
                                        .font(.system(size: 9, weight: .bold))
                                        .tracking(0.7)
                                    Text("\(week + 1)")
                                        .font(.system(size: 19, weight: .bold, design: .rounded))
                                    Circle()
                                        .fill(week == selectedPlanWeekIndex
                                            ? Color.white.opacity(0.88)
                                            : ATHLTHTrainDesign.bronze.opacity(0.65))
                                        .frame(width: 4, height: 4)
                                        .opacity(weekDayEdits.keys.contains(where: {
                                            ($0 - 1) / 7 == week
                                        }) ? 1 : 0)
                                }
                                .foregroundStyle(week == selectedPlanWeekIndex
                                    ? .white : ATHLTHPlanDesign.ink)
                                .frame(width: 65, height: 64)
                                .background(
                                    week == selectedPlanWeekIndex
                                        ? ATHLTHTrainDesign.bronze
                                        : ATHLTHPlanDesign.selectedSurface,
                                    in: RoundedRectangle(cornerRadius: 13,
                                                         style: .continuous)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 13,
                                                     style: .continuous)
                                        .strokeBorder(
                                            week == selectedPlanWeekIndex
                                                ? Color.clear : ATHLTHPlanDesign.warmDivider,
                                            lineWidth: 0.8
                                        )
                                }
                                .contentShape(RoundedRectangle(cornerRadius: 13))
                            }
                            .buttonStyle(.plain)
                            .id(week)
                            .accessibilityLabel(ATHLTHLocalization.choose(
                                english: "Week", norwegian: "Uke"
                            ) + " \(week + 1)")
                            .accessibilityAddTraits(
                                week == selectedPlanWeekIndex ? .isSelected : []
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onChange(of: selectedPlanWeekIndex) { _, week in
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(week, anchor: .center)
                    }
                }
            }
            Text(ATHLTHLocalization.choose(
                english: "Weeks follow the template until you edit a workout.",
                norwegian: "Ukene følger grunnmønsteret til du endrer en økt."
            ))
                .font(.caption2)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
    }

    /// A summary represents contiguous phases, preserving the real sequence
    /// (e.g. work → pause → work in intervals rather than collecting all pauses).
    private struct WeekWorkoutPreviewPhase: Identifiable {
        let id: Int
        let phase: WorkoutPhaseKind
        var blocks: [WorkoutTemplateBlock]
    }

    private func previewPhases(
        for blocks: [WorkoutTemplateBlock]
    ) -> [WeekWorkoutPreviewPhase] {
        var sections: [WeekWorkoutPreviewPhase] = []
        for block in blocks {
            if let last = sections.indices.last,
               sections[last].phase == block.resolvedPhase {
                sections[last].blocks.append(block)
            } else {
                sections.append(WeekWorkoutPreviewPhase(
                    id: sections.count, phase: block.resolvedPhase, blocks: [block]
                ))
            }
        }
        return sections
    }

    private func previewWorkouts(for day: Int) -> [ATHLTHPlanStructuredWorkoutBlueprint] {
        let edit = weekDayEdits[weekDayKey(day)]
        guard edit?.isRestDay != true && edit?.removeAllWorkouts != true else {
            return []
        }
        let primary = effectiveDetailedWorkout(for: day)
        return (primary.map { [$0] } ?? []) + (edit?.additionalDetailedWorkouts ?? [])
    }

    private func isPreviewRestDay(_ day: Int) -> Bool {
        let edit = weekDayEdits[weekDayKey(day)]
        if edit?.isRestDay == true { return true }
        return !selectedDays.contains(day) &&
            edit?.detailedWorkout == nil &&
            edit?.kind == nil &&
            edit?.title == nil &&
            (edit?.additionalDetailedWorkouts ?? []).isEmpty &&
            structuredWorkoutsByDay[day] == nil
    }

    private func togglePreviewDay(_ day: Int) {
        let key = weekDayKey(day)
        withAnimation(.easeInOut(duration: 0.24)) {
            if expandedWeekPreviewDays.contains(key) {
                expandedWeekPreviewDays.remove(key)
            } else {
                expandedWeekPreviewDays.insert(key)
            }
        }
    }

    private func openPreviewDayActions(_ day: Int) {
        editingWeekDay = WeekDayEditorSelection(id: day)
    }

    private func editPreviewWorkout(
        _ day: Int, index: Int, focusedBlockIndex: Int? = nil
    ) {
        editingWorkoutIndex = index
        editingFocusedBlockIndex = focusedBlockIndex
        addingExtraWorkout = false
        quickStudioOption = nil
        composingAdvancedDay = WeekDayEditorSelection(id: day)
    }

    private func addPreviewWorkout(_ day: Int) {
        guard !isPreviewRestDay(day),
              !previewWorkouts(for: day).isEmpty else {
            // A rest day needs an explicit activity choice; preserve the
            // existing plan-day sheet with quick choices and library access.
            openPreviewDayActions(day)
            return
        }
        // The new workout must be appended, never overwrite the first one.
        quickStudioOption = nil
        editingWorkoutIndex = 0
        editingFocusedBlockIndex = nil
        addingExtraWorkout = true
        composingAdvancedDay = WeekDayEditorSelection(id: day)
    }

    private var weeklyPreviewSummary: some View {
        let days = Array(1...7)
        let activeDays = days.filter { !isPreviewRestDay($0) }
        let workouts = activeDays.reduce(0) { count, day in
            let details = previewWorkouts(for: day)
            // The default weekly program may have an existing workout
            // before the athlete edits its individual blocks.
            return count + max(details.count, 1)
        }
        let minutes = activeDays.reduce(0) { total, day in
            let details = previewWorkouts(for: day)
            return total + (details.isEmpty
                ? effectiveWorkoutMinutes(for: day)
                : details.reduce(0) { $0 + $1.durationMinutes })
        }
        let restDays = days.count - activeDays.count

        return HStack(spacing: 7) {
            weekSummaryMetric("\(workouts) " + ATHLTHLocalization.choose(
                english: "workouts", norwegian: "økter"
            ), symbol: "figure.run")
            weekSummaryMetric("\(minutes) " + ATHLTHLocalization.choose(
                english: "min", norwegian: "min"
            ), symbol: "clock")
            weekSummaryMetric("\(restDays) " + ATHLTHLocalization.choose(
                english: "rest days", norwegian: "hviledager"
            ), symbol: "moon.stars")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func weekSummaryMetric(_ value: String, symbol: String) -> some View {
        Label(value, systemImage: symbol)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(ATHLTHPlanDesign.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(ATHLTHPlanDesign.selectedSurface,
                        in: RoundedRectangle(cornerRadius: 10))
    }

    private var weeklyPreview: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(ATHLTHLocalization.choose(
                    english: "Your week, your workouts", norwegian: "Din uke, dine økter"
                ))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if !workoutKindOverridesByDay.isEmpty ||
                   !workoutTitleOverridesByDay.isEmpty ||
                   !workoutMinutesByDay.isEmpty {
                    Button(ATHLTHLocalization.choose(
                        english: "Restore suggestions", norwegian: "Nullstill forslag"
                    )) {
                        workoutKindOverridesByDay.removeAll()
                        workoutTitleOverridesByDay.removeAll()
                        workoutMinutesByDay.removeAll()
                    }
                    .font(.caption.weight(.semibold))
                }
            }
            .padding(.bottom, 3)

            weekSelector
            weeklyPreviewSummary

            ForEach(Array(1...7).sorted {
                dateForWeekDay($0, weekIndex: selectedPlanWeekIndex) <
                dateForWeekDay($1, weekIndex: selectedPlanWeekIndex)
            }, id: \.self) { day in
                weeklyPreviewDayCard(day)
            }
        }
    }

    private func weeklyPreviewDayCard(_ day: Int, guided: Bool = false) -> some View {
        let edit = weekDayEdits[weekDayKey(day)]
        let unplanned = guided &&
            edit?.isRestDay != true &&
            edit?.detailedWorkout?.isValid != true &&
            !(edit?.additionalDetailedWorkouts?.contains(where: \.isValid) ?? false)
        let restDay = guided ? edit?.isRestDay == true : isPreviewRestDay(day)
        let expanded = expandedWeekPreviewDays.contains(weekDayKey(day))
        let workouts = unplanned ? [] : previewWorkouts(for: day)

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                togglePreviewDay(day)
            } label: {
                HStack(spacing: 12) {
                    if !unplanned {
                        Image(systemName: restDay
                            ? "moon.stars.fill" : effectiveWorkoutKind(for: day).systemImage)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(restDay
                                ? ATHLTHTheme.recoveryBlue : ATHLTHTrainDesign.bronze)
                            .frame(width: 48, height: 48)
                            .background(restDay
                                ? ATHLTHTheme.recoveryBlueSoft : ATHLTHTrainDesign.paleGold,
                                in: RoundedRectangle(cornerRadius: 14))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(fullDayName(day) + " · " +
                             dateForWeekDay(day, weekIndex: selectedPlanWeekIndex)
                                 .formatted(.dateTime.day().month(.abbreviated).year()))
                            .font(unplanned
                                ? .system(size: 18, weight: .semibold)
                                : .caption.weight(.semibold))
                            .foregroundStyle(unplanned
                                ? ATHLTHPlanDesign.ink : ATHLTHPlanDesign.secondaryInk)
                            .lineLimit(2)

                        if !unplanned {
                            Text(restDay
                                ? ATHLTHLocalization.choose(
                                    english: "Rest day", norwegian: "Hviledag")
                                : effectiveWorkoutTitle(for: day))
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                                .lineLimit(2)
                        }

                        if !unplanned && !restDay {
                            Text(effectiveWorkoutKind(for: day).title + " · " +
                                 "\(effectiveWorkoutMinutes(for: day)) min")
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            if workouts.count > 1 {
                                Text("\(workouts.count) " + ATHLTHLocalization.choose(
                                    english: "workouts", norwegian: "økter"))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                            } else if let first = workouts.first {
                                Text("\(first.blocks.count) " + ATHLTHLocalization.choose(
                                    english: "blocks", norwegian: "øktblokker"))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .frame(width: 36, height: 36)
                        .background(ATHLTHPlanDesign.selectedSurface, in: Circle())
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                fullDayName(day) + ", " +
                (unplanned ? ATHLTHLocalization.choose(
                    english: "Not planned yet", norwegian: "Ikke planlagt"
                ) : restDay
                    ? ATHLTHLocalization.choose(english: "Rest day", norwegian: "Hviledag")
                    : effectiveWorkoutTitle(for: day))
            )
            .accessibilityHint(ATHLTHLocalization.choose(
                english: expanded ? "Collapse workout details" : "Expand workout details",
                norwegian: expanded ? "Skjul øktinnhold" : "Vis øktinnhold"
            ))

            if expanded {
                Divider()
                    .overlay(ATHLTHPlanDesign.warmDivider)
                    .padding(.horizontal, 14)
                weeklyPreviewDayDetails(
                    day, restDay: restDay, workouts: workouts,
                    guided: guided, unplanned: unplanned
                )
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 14)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthPlanCard(radius: 20)
    }

    private func weeklyPreviewDayDetails(
        _ day: Int, restDay: Bool, workouts: [ATHLTHPlanStructuredWorkoutBlueprint],
        guided: Bool = false, unplanned: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if unplanned {
                Label(ATHLTHLocalization.choose(
                    english: "Choose an activity, build a workout or use a saved one.",
                    norwegian: "Velg en aktivitet, bygg en økt eller hent en lagret økt."
                ), systemImage: "calendar.badge.plus")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else if restDay {
                Label(ATHLTHLocalization.choose(
                    english: "No workout planned for this date.",
                    norwegian: "Ingen treningsøkt er planlagt denne dagen."
                ), systemImage: "moon.stars")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else if workouts.isEmpty {
                Label(ATHLTHLocalization.choose(
                    english: "Add exercises and phases to see the entire workout here.",
                    norwegian: "Legg til øvelser og deler for å se hele økten her."
                ), systemImage: "list.bullet.rectangle")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else {
                // A template-generated session remains visible alongside any
                // detailed workouts copied into the same date.
                let edit = weekDayEdits[weekDayKey(day)]
                if selectedDays.contains(day), edit?.detailedWorkout == nil {
                    Label(
                        effectiveWorkoutTitle(for: day) + " · " +
                            "\(effectiveWorkoutMinutes(for: day)) min",
                        systemImage: effectiveWorkoutKind(for: day).systemImage
                    )
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .padding(.bottom, 4)
                }
                ForEach(Array(workouts.enumerated()), id: \.offset) { entry in
                    weeklyPreviewWorkoutDetail(
                        entry.element, day: day, index: entry.offset,
                        guided: guided, totalCount: workouts.count
                    )
                }
            }
            if guided {
                guidedDayPlanningActions(day, unplanned: unplanned, restDay: restDay,
                                         hasWorkout: !workouts.isEmpty)
            } else {
            HStack(spacing: 9) {
                if !restDay {
                    Button {
                        if workouts.isEmpty {
                            openPreviewDayActions(day)
                        } else {
                            editPreviewWorkout(day, index: 0)
                        }
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Edit workout", norwegian: "Rediger økt"
                        ), systemImage: "square.and.pencil")
                            .frame(maxWidth: .infinity, minHeight: 42)
                    }
                    .buttonStyle(.bordered)
                    .tint(ATHLTHPlanDesign.ink)
                }
                Button {
                    addPreviewWorkout(day)
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Add workout", norwegian: "Legg til økt"
                    ), systemImage: "plus.circle")
                        .frame(maxWidth: .infinity, minHeight: 42)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTrainDesign.bronze)
            }
            }
        }
    }

    private func weeklyPreviewWorkoutDetail(
        _ workout: ATHLTHPlanStructuredWorkoutBlueprint, day: Int, index: Int,
        guided: Bool = false, totalCount: Int = 1
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if index > 0 {
                Divider()
                    .padding(.vertical, 4)
            }
            HStack {
                Text(workout.title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer()
                Text("\(workout.durationMinutes) min")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            if workout.blocks.isEmpty {
                Text(ATHLTHLocalization.choose(
                    english: "Workout details not yet entered.",
                    norwegian: "Øktinnholdet er ikke lagt inn ennå."
                ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            } else {
                ForEach(previewPhases(for: workout.blocks)) { phase in
                    weeklyPreviewPhaseDetail(
                        phase, guided: guided, sourceWorkoutIndex: index,
                        originalBlocks: workout.blocks
                    )
                }
            }
            if guided {
                guidedSessionControls(workout: workout, day: day, index: index,
                                      totalCount: totalCount)
            }
            if index > 0 && !guided {
                Button {
                    editPreviewWorkout(day, index: index)
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Edit this workout", norwegian: "Rediger denne økten"
                    ), systemImage: "square.and.pencil")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(ATHLTHTrainDesign.bronze)
            }
        }
    }

    /// Guided-only controls live inside the same expandable card the week
    /// overview uses. Quick choices no longer duplicate an entire page.
    private func guidedDayPlanningActions(
        _ day: Int, unplanned: Bool, restDay: Bool, hasWorkout: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if unplanned {
                VStack(alignment: .leading, spacing: 7) {
                    Text(ATHLTHLocalization.choose(
                        english: "Quick choice", norwegian: "Hurtigvalg"
                    ))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(QuickDayOption.allCases) { option in
                                Button {
                                    selectedPlanWeekIndex = guidedCurrentWeek
                                    chooseQuickWorkout(option, on: day)
                                } label: {
                                    Label(option.title, systemImage: option.symbol)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(ATHLTHPlanDesign.ink)
                                        .padding(.horizontal, 11)
                                        .frame(height: 38)
                                        .background(ATHLTHPlanDesign.selectedSurface,
                                                    in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                Button {
                    selectedPlanWeekIndex = guidedCurrentWeek
                    quickStudioOption = nil
                    editingWorkoutIndex = 0
                    addingExtraWorkout = hasWorkout
                    composingAdvancedDay = WeekDayEditorSelection(id: day)
                } label: {
                    Label(hasWorkout
                        ? ATHLTHLocalization.choose(
                            english: "Add workout", norwegian: "Legg til økt")
                        : ATHLTHLocalization.choose(
                            english: "Build workout", norwegian: "Bygg økt"),
                          systemImage: hasWorkout ? "plus.circle" : "plus.square.on.square")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTrainDesign.bronze)

                Button {
                    selectedPlanWeekIndex = guidedCurrentWeek
                    selectingExtraFromLibrary = hasWorkout
                    selectingLibraryDay = WeekDayEditorSelection(id: day)
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "My workouts", norwegian: "Mine økter"),
                          systemImage: "books.vertical")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(ATHLTHPlanDesign.ink)
            }
            HStack {
                if unplanned {
                    Button {
                        selectedPlanWeekIndex = guidedCurrentWeek
                        setRestDay(day)
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "Rest day", norwegian: "Hviledag"),
                            systemImage: "moon.stars")
                    }
                } else {
                    Button {
                        selectedPlanWeekIndex = guidedCurrentWeek
                        openPreviewDayActions(day)
                    } label: {
                        Label(ATHLTHLocalization.choose(
                            english: "More day options", norwegian: "Flere dagsvalg"),
                            systemImage: "ellipsis.circle")
                    }
                }
                Spacer()
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            .buttonStyle(.plain)
        }
    }


    private func guidedSessionControls(
        workout: ATHLTHPlanStructuredWorkoutBlueprint,
        day: Int, index: Int, totalCount: Int
    ) -> some View {
        HStack(spacing: 9) {
            Menu {
                Button(ATHLTHLocalization.choose(
                    english: "No fixed start time", norwegian: "Uten fast starttid"
                )) {
                    setGuidedWorkoutStart(index: index, minute: nil)
                }
                ForEach(0..<48, id: \.self) { slot in
                    let minute = slot * 30
                    Button(String(format: "%02d:%02d", minute / 60, minute % 60)) {
                        setGuidedWorkoutStart(index: index, minute: minute)
                    }
                }
            } label: {
                Label(workout.startMinuteOfDay.map {
                    String(format: "%02d:%02d", $0 / 60, $0 % 60)
                } ?? ATHLTHLocalization.choose(
                    english: "Start time", norwegian: "Starttid"
                ), systemImage: "clock")
            }
            .buttonStyle(.bordered)
            .tint(ATHLTHPlanDesign.ink)

            Menu {
                Button {
                    moveGuidedWorkout(from: index, by: -1)
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Move up", norwegian: "Flytt opp"),
                        systemImage: "arrow.up")
                }
                .disabled(index == 0)
                Button {
                    moveGuidedWorkout(from: index, by: 1)
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Move down", norwegian: "Flytt ned"),
                        systemImage: "arrow.down")
                }
                .disabled(index >= totalCount - 1)
                Divider()
                ForEach(1...7, id: \.self) { destination in
                    if destination != day {
                        Button {
                            moveGuidedWorkout(to: destination, index: index)
                        } label: {
                            Label(fullDayName(destination), systemImage: "calendar")
                        }
                    }
                }
            } label: {
                Label(ATHLTHLocalization.choose(
                    english: "Move", norwegian: "Flytt"),
                    systemImage: "arrow.up.arrow.down")
            }
            .buttonStyle(.bordered)
            .tint(ATHLTHPlanDesign.ink)

            Spacer(minLength: 0)

            Button {
                selectedPlanWeekIndex = guidedCurrentWeek
                editPreviewWorkout(day, index: index)
            } label: {
                Label(ATHLTHLocalization.choose(
                    english: "Edit", norwegian: "Rediger"),
                    systemImage: "square.and.pencil")
            }
            .buttonStyle(.bordered)
            .tint(ATHLTHTrainDesign.bronze)
        }
        .font(.caption2.weight(.semibold))
    }

    @ViewBuilder
    private func guidedBlockMoveActions(
        sourceWorkoutIndex: Int, blockIndex: Int
    ) -> some View {
        ForEach(1...7, id: \.self) { targetDay in
            let key = weekDayKey(targetDay, weekIndex: guidedCurrentWeek)
            if let target = weekDayEdits[key],
               let primary = target.detailedWorkout {
                ForEach(Array(([primary] +
                    (target.additionalDetailedWorkouts ?? [])).enumerated()),
                    id: \.offset) { targetIndex, targetWorkout in
                    if targetDay != guidedCurrentWeekday ||
                        targetIndex != sourceWorkoutIndex {
                        Button {
                            moveGuidedBlock(
                                from: sourceWorkoutIndex, blockIndex: blockIndex,
                                to: targetDay, workoutIndex: targetIndex
                            )
                        } label: {
                            Label(targetWorkout.title, systemImage: "arrow.right")
                        }
                        Button {
                            moveGuidedBlock(
                                from: sourceWorkoutIndex, blockIndex: blockIndex,
                                copy: true, to: targetDay, workoutIndex: targetIndex
                            )
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Copy to ", norwegian: "Kopier til "
                            ) + targetWorkout.title, systemImage: "doc.on.doc")
                        }
                    }
                }
            }
        }
    }

    private func weeklyPreviewPhaseDetail(
        _ section: WeekWorkoutPreviewPhase,
        guided: Bool = false,
        sourceWorkoutIndex: Int = 0,
        originalBlocks: [WorkoutTemplateBlock] = []
    ) -> some View {
        let phaseStartIndex = previewPhases(for: originalBlocks)
            .prefix(section.id)
            .reduce(0) { $0 + $1.blocks.count }
        return VStack(alignment: .leading, spacing: 7) {
            Label(section.phase.title, systemImage: section.phase.symbol)
                .font(.caption.weight(.bold))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
            ForEach(Array(section.blocks.enumerated()), id: \.offset) { entry in
                let block = entry.element
                let originalIndex = phaseStartIndex + entry.offset
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: block.kind == .rest
                        ? "pause.fill" : block.kind == .exercise
                        ? "dumbbell" : block.kind == .run
                        ? (block.cardioActivity == .walking ? "figure.walk" : "figure.run")
                        : (block.wellnessKind?.symbol ??
                            (block.activityTag == "cycling" ? "bicycle" : "leaf")))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .frame(width: 20, height: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(block.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        if let details = block.targetText {
                            Text(details)
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let kind = block.groupKind,
                           originalIndex == 0 ||
                           (originalBlocks.indices.contains(originalIndex - 1) &&
                            originalBlocks[originalIndex - 1].groupID != block.groupID) {
                            Text(kind.title + " · " + "\(block.groupRounds ?? 1) " +
                                 ATHLTHLocalization.choose(
                                    english: "rounds", norwegian: "runder"
                                 ))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(ATHLTHTrainDesign.bronze)
                        }
                        if let seconds = block.restBetweenSetsSeconds, seconds > 0 {
                            Label("\(Int(seconds)) " + ATHLTHLocalization.choose(
                                english: "sec rest between sets",
                                norwegian: "sek pause mellom sett"
                            ), systemImage: "pause.circle")
                                .font(.caption2)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 9)
                .contextMenu {
                    if guided {
                        guidedBlockMoveActions(sourceWorkoutIndex: sourceWorkoutIndex,
                                               blockIndex: originalIndex)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHPlanDesign.selectedSurface,
                    in: RoundedRectangle(cornerRadius: 13))
    }

    private func resolvedWorkoutTitle(for day: Int) -> String {
        if mode == .advanced,
           let chosen = workoutTitleOverridesByDay[day],
           !chosen.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return chosen
        }
        return suggestedWorkoutTitle(
            kind: resolvedWorkoutKind(for: day),
            slot: trainingSlot(for: day)
        )
    }

    private func resolvedWorkoutMinutes(for day: Int) -> Int {
        if mode == .basic { return simpleMinutes }
        if let chosen = workoutMinutesByDay[day] { return chosen }
        return max(20, min(180, weeklyTimeBudgetMinutes / max(selectedDays.count, 1)))
    }

    private func subtypeTitles(for kind: WorkoutKind) -> [String] {
        switch kind {
        case .strength:
            return ["Helkropp", "Overkropp", "Underkropp", "Push", "Pull", "Bein", "Kjernestyrke", "Egendefinert"]
        case .running:
            return ["Rolig løp", "Intervaller", "Langtur", "Tempoøkt", "Bakkeintervaller", "Tredemølle", "Egendefinert"]
        case .walking:
            return ["Rolig gåtur", "Rask gange", "Tur i terrenget", "Egendefinert"]
        case .mobility:
            return ["Mobilitet", "Tøying", "Yoga", "Egendefinert"]
        case .recovery:
            return ["Aktiv restitusjon", "Lett bevegelse", "Egendefinert"]
        case .custom:
            return ["Hybridøkt", "Sirkeltrening", "Egendefinert"]
        }
    }

    private func trainingSlot(
        for dayIndex: Int
    ) -> Int {
        selectedDays
            .sorted()
            .firstIndex(
                of: dayIndex
            ) ?? 0
    }

    private func resolvedWorkoutKind(
        for dayIndex: Int
    ) -> WorkoutKind {
        if mode == .basic {
            let activities = orderedSimpleActivities
            if !activities.isEmpty {
                return activities[trainingSlot(for: dayIndex) % activities.count]
            }
        }
        if let override = workoutKindOverridesByDay[dayIndex] {
            return override
        }
        return suggestedKind(slot: trainingSlot(for: dayIndex))
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(ATHLTHLocalization.choose(english: "Review your plan", norwegian: "Se over treningsplanen"))
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(ATHLTHLocalization.choose(
                    english: "Tap a day to edit its workouts before saving.",
                    norwegian: "Trykk på en dag for å endre øktene før du lagrer."))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isEditingExisting {
                AnyView(existingPlanEditFields)
                AnyView(guidedSummaryWeeks)
            } else if mode == .advanced {
                AnyView(guidedSummaryWeeks)
                reviewSummaryPanel
            } else {
                adaptivePlanPair(AnyView(reviewSummaryPanel), AnyView(reviewWeeksPanel))
            }

            if !editingReusablePlan { planSleepGoalPanel }

            if goalStore.goals.contains(where: { $0.isPlanSleepGoal != true }) && !editingReusablePlan {
                builderPanel {
                    VStack(
                        alignment: .leading,
                        spacing: 9
                    ) {
                        fieldLabel(
                            ATHLTHLocalization.choose(
                                english:
                                    "Connect to goals in Progress",
                                norwegian:
                                    "Koble til mål i Progress"
                            )
                        )

                        ForEach(
                            goalStore.goals.filter { $0.isPlanSleepGoal != true }.prefix(5)
                        ) { appGoal in
                            Toggle(
                                isOn:
                                    Binding(
                                        get: {
                                            selectedGoalIDs
                                                .contains(
                                                    appGoal.id
                                                )
                                        },
                                        set: {
                                            enabled in
                                            if enabled {
                                                selectedGoalIDs
                                                    .insert(
                                                        appGoal.id
                                                    )
                                            } else {
                                                selectedGoalIDs
                                                    .remove(
                                                        appGoal.id
                                                    )
                                            }
                                        }
                                    )
                            ) {
                                Text(appGoal.title)
                                    .font(.subheadline)
                            }
                        }
                    }
                }
            }

            if let conflict = conflictingPlan, approvedPlanReplacementID != conflict.id {
                if isEditingExisting {
                    Text(ATHLTHLocalization.choose(english: "Choose dates that do not overlap another plan: ", norwegian: "Velg datoer som ikke overlapper en annen plan: ") + conflict.title)
                        .font(.caption).foregroundStyle(.secondary)
                } else { conflictCard(conflict) }
            }

        }
    }

    private var existingPlanEditFields: some View {
        builderPanel {
            VStack(alignment: .leading, spacing: 12) {
                TextField(ATHLTHLocalization.choose(english: "Plan name", norwegian: "Navn på planen"), text: $title)
                    .font(.headline)
                TextField(ATHLTHLocalization.choose(english: "Description", norwegian: "Beskrivelse"), text: $planSummary, axis: .vertical)
                    .lineLimit(2...5)
                Stepper(ATHLTHLocalization.format(english: "%d weeks", norwegian: "%d uker", weekCount), value: $weekCount, in: 1...52)
                if !editingReusablePlan {
                    DatePicker(ATHLTHLocalization.choose(english: "Start date", norwegian: "Startdato"), selection: $startDate, displayedComponents: .date)
                } else {
                    Text(ATHLTHLocalization.choose(english: "Saved plan · not scheduled", norwegian: "Lagret plan · ikke lagt i kalenderen"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Picker(ATHLTHLocalization.choose(english: "Visibility", norwegian: "Synlighet"), selection: $visibility) {
                    ForEach(ProfileVisibility.allCases) { value in
                        Text(value.title).tag(value)
                    }
                }
                Picker(ATHLTHLocalization.choose(english: "Focus", norwegian: "Fokus"), selection: $focus) {
                    ForEach(TrainingPlanFocus.allCases) { value in Text(value.title).tag(value) }
                }
                Picker(ATHLTHLocalization.choose(english: "Goal", norwegian: "Mål"), selection: $goal) {
                    ForEach(TrainingPlanGoalType.allCases) { value in Text(value.title).tag(value) }
                }
                Text(ATHLTHLocalization.choose(english: "Changes update this plan. Completed and past workouts are protected.", norwegian: "Endringene oppdaterer denne planen. Gjennomførte og tidligere økter er beskyttet."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var guidedWeeklyTarget: Int { max(1, (guidedTargetDays ?? selectedDays).count) }

    private func guidedWorkoutCount(week: Int) -> Int {
        advancedWeekItems(for: week).reduce(0) { $0 + $1.workouts.filter(\.isValid).count }
    }

    private var firstCompletedGuidedWeek: Int? {
        (0..<weekCount).first { guidedWorkoutCount(week: $0) >= guidedWeeklyTarget }
    }

    private var remainingGuidedCoachKeys: Set<Int> {
        let editable = coachEditableKeys
        var keys: Set<Int> = []
        for week in 0..<weekCount {
            let existingCount = guidedWorkoutCount(week: week)
            let available = advancedWeekItems(for: week)
                .filter { day in
                    let key = weekDayKey(day.weekday, weekIndex: week)
                    return editable.contains(key) && day.workouts.isEmpty && weekDayEdits[key]?.isRestDay != true
                }
                .sorted { a, b in
                    let aPreferred = isSuggestedTrainingDay(a.weekday, week: week)
                    let bPreferred = isSuggestedTrainingDay(b.weekday, week: week)
                    return aPreferred == bPreferred ? a.date < b.date : aPreferred
                }
            keys.formUnion(ATHLTHGuidedPlanAutofill.remainingTrainingKeys(target: guidedWeeklyTarget, existing: existingCount, orderedEmptyKeys: available.map { weekDayKey($0.weekday, weekIndex: week) }))
        }
        return keys
    }

    private func startCoachRemaining(returnToReview: Bool) {
        coachFillScope = nil
        coachPlanScope = coachRemainingKeys.isEmpty ? .entire : .remaining
        coachSessionFocus = .automatic
        coachSessionGoal = ""
        coachModeWeights = [:]
        coachBikeEquipmentConfirmed = false
        coachReturnToReview = returnToReview
        aiPlanAction = "fill"
        showingGuidedAIConsent = true
    }

    private func requestGuidedSummary() {
        if (0..<weekCount).allSatisfy({ guidedWorkoutCount(week: $0) >= guidedWeeklyTarget }) {
            openGuidedSummary()
        } else {
            showingGuidedFinishOptions = true
        }
    }

    private func openGuidedSummary() {
        reviewingGuidedDay = false
        guidedWeekAwaitingDecision = nil
        firstGuidedWeekDecisionMade = true
        step = .review
        saveResumableDraft()
    }

    private func copyFirstGuidedWeekAndReview() {
        guard let source = firstCompletedGuidedWeek else { return }
        for week in 0..<weekCount where week != source && guidedWorkoutCount(week: week) < guidedWeeklyTarget {
            copyAdvancedWeek(from: source, to: [week], overwrite: false)
        }
        openGuidedSummary()
    }

    private func openSummaryDate(week: Int, date: Date) {
        let offset = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: startDate),
            to: Calendar.current.startOfDay(for: date)).day ?? 0
        reviewingGuidedDay = true
        weekPlanningApproach = .quick
        guidedWeekAwaitingDecision = nil
        firstGuidedWeekDecisionMade = true
        selectedPlanWeekIndex = week
        selectedAdvancedWeekDay = (Calendar.current.component(.weekday, from: date) + 5) % 7 + 1
        guidedDayCursor = min(max(0, offset), weekCount * 7 - 1)
        step = .week
        saveResumableDraft()
    }

    private func planReviewDuration(_ minutes: Int) -> String {
        let hours = minutes / 60
        let remaining = minutes % 60
        if hours == 0 { return "\(remaining) min" }
        let unit = ATHLTHLocalization.choose(english: "h", norwegian: "t")
        return remaining == 0 ? "\(hours) \(unit)" : "\(hours) \(unit) \(remaining) min"
    }

    private func planReviewMetric(_ value: String, label: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .accessibilityHidden(true)
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(.caption)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var guidedSummaryWeeks: some View {
        let weeks = (0..<weekCount).map { advancedWeekItems(for: $0).sorted { $0.date < $1.date } }
        let validWorkouts = weeks.flatMap { $0 }.flatMap(\.workouts).filter(\.isValid)
        let totalMinutes = validWorkouts.reduce(0) { $0 + $1.durationMinutes }
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                Text(resolvedPlanTitle)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(calendarDate(for: 0, offset: 0).formatted(.dateTime.day().month(.abbreviated)) + " – " +
                     calendarDate(for: max(0, weekCount - 1), offset: 6).formatted(.dateTime.day().month(.abbreviated).year()))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                Divider()
                HStack(alignment: .top, spacing: 10) {
                    planReviewMetric("\(weekCount)", label: ATHLTHLocalization.choose(english: "Weeks", norwegian: "Uker"), symbol: "calendar")
                    planReviewMetric("\(validWorkouts.count)", label: ATHLTHLocalization.choose(english: "Workouts", norwegian: "Økter"), symbol: "figure.mixed.cardio")
                    planReviewMetric(planReviewDuration(totalMinutes), label: ATHLTHLocalization.choose(english: "Training time", norwegian: "Treningstid"), symbol: "clock")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 17))

            HStack(alignment: .center, spacing: 8) {
                Text(ATHLTHLocalization.choose(english: "Training weeks", norwegian: "Treningsuker"))
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button {
                    selectingCoachDays.toggle()
                    coachSelectedKeys.removeAll()
                } label: {
                    Label(selectingCoachDays
                          ? ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")
                          : "Coach", systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .background(ATHLTHTrainDesign.paleGold, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(selectingCoachDays
                    ? ATHLTHLocalization.choose(english: "Cancel selection", norwegian: "Avbryt valg")
                    : ATHLTHLocalization.choose(english: "Ask ATHLTH Coach", norwegian: "Be ATHLTH Coach hjelpe"))
            }
            if selectingCoachDays {
                VStack(alignment: .leading, spacing: 8) {
                    Text(ATHLTHLocalization.choose(english: "Select days for Coach. Existing workouts are replaced only after approval.", norwegian: "Velg dager for Coach. Eksisterende økter erstattes bare etter godkjenning."))
                        .font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    Button {
                        coachFillScope = coachSelectedKeys
                        coachPlanScope = .selected
                        coachSessionFocus = .automatic
                        coachSessionGoal = ""
                        coachModeWeights = [:]
                        coachBikeEquipmentConfirmed = false
                        coachReturnToReview = true
                        aiPlanAction = "fill"
                        selectingCoachDays = false
                        showingGuidedAIConsent = true
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Fill selected days", norwegian: "Fyll ut valgte dager") + " (\(coachSelectedKeys.count))", systemImage: "sparkles")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(coachSelectedKeys.isEmpty || isGuidedAIFilling)
                }
            }
            LazyVStack(spacing: 12) {
                ForEach(weeks.indices, id: \.self) { week in
                    guidedSummaryWeekCard(week, days: weeks[week])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func guidedSummaryWeekCard(_ week: Int, days: [ATHLTHAdvancedWeekBuilderView.Day]) -> some View {
        let valid = days.flatMap(\.workouts).filter(\.isValid)
        let minutes = valid.reduce(0) { $0 + $1.durationMinutes }
        let restDays = days.filter { $0.isRestDay }.count
        let missing = max(0, guidedWeeklyTarget - valid.count)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ATHLTHLocalization.choose(english: "Week", norwegian: "Uke") + " \(week + 1)")
                        .font(.headline)
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                    Text(calendarDate(for: week, offset: 0).formatted(.dateTime.day().month(.abbreviated)) + " – " +
                         calendarDate(for: week, offset: 6).formatted(.dateTime.day().month(.abbreviated)))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(valid.count) / \(guidedWeeklyTarget) " + ATHLTHLocalization.choose(english: "workouts", norwegian: "økter"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                    Text(planReviewDuration(minutes) + " · " + "\(restDays) " + ATHLTHLocalization.choose(english: "rest days", norwegian: "hviledager"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            ProgressView(value: Double(min(valid.count, guidedWeeklyTarget)), total: Double(guidedWeeklyTarget))
                .tint(ATHLTHTrainDesign.bronze)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Planned workouts", norwegian: "Planlagte økter"))
            if missing > 0 {
                Text(ATHLTHLocalization.choose(english: "\(missing) more workouts to reach the weekly target", norwegian: "\(missing) økter mangler for å nå ukesmålet"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }

            VStack(spacing: 0) {
                ForEach(days, id: \.weekday) { day in
                    let key = weekDayKey(day.weekday, weekIndex: week)
                    let selected = selectingCoachDays && coachSelectedKeys.contains(key)
                    Button {
                        if selectingCoachDays {
                            if coachSelectedKeys.contains(key) { coachSelectedKeys.remove(key) }
                            else { coachSelectedKeys.insert(key) }
                        } else { openSummaryDate(week: week, date: day.date) }
                    } label: {
                        HStack(alignment: .top, spacing: 11) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(day.date.formatted(.dateTime.weekday(.abbreviated)))
                                    .font(.caption.weight(.semibold))
                                Text(day.date.formatted(.dateTime.day().month(.abbreviated)))
                                    .font(.caption2)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                            .frame(width: 57, alignment: .leading)
                            VStack(alignment: .leading, spacing: 7) {
                                if day.workouts.isEmpty {
                                    Label(day.isRestDay ? ATHLTHLocalization.choose(english: "Rest day", norwegian: "Hviledag") :
                                        ATHLTHLocalization.choose(english: "Add workout", norwegian: "Legg til økt"),
                                          systemImage: day.isRestDay ? "moon.stars" : "plus.circle")
                                        .font(.subheadline)
                                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                } else {
                                    ForEach(Array(day.workouts.enumerated()), id: \.offset) { item in
                                        HStack(alignment: .top, spacing: 8) {
                                            Image(systemName: item.element.kind.systemImage)
                                                .font(.subheadline)
                                                .foregroundStyle(ATHLTHTrainDesign.bronze)
                                                .frame(width: 18)
                                                .accessibilityHidden(true)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(item.element.title)
                                                    .font(.subheadline.weight(.medium))
                                                    .fixedSize(horizontal: false, vertical: true)
                                                Text(item.element.isValid ? planReviewDuration(item.element.durationMinutes) :
                                                    ATHLTHLocalization.choose(english: "Needs review", norwegian: "Må sjekkes"))
                                                    .font(.caption)
                                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                            }
                                        }
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: selectingCoachDays ? (selected ? "checkmark.circle.fill" : "circle") : "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(selected ? ATHLTHTrainDesign.bronze : ATHLTHPlanDesign.secondaryInk)
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .background(selected ? ATHLTHTrainDesign.paleGold : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .contextMenu {
                        if !selectingCoachDays {
                            Button { appendSummaryQuickWorkout("walking", day: day.weekday, week: week) } label: {
                                Label(ATHLTHLocalization.choose(english: "Add walk", norwegian: "Legg til gåøkt"), systemImage: "figure.walk")
                            }
                            Button { appendSummaryQuickWorkout("running", day: day.weekday, week: week) } label: {
                                Label(ATHLTHLocalization.choose(english: "Add run", norwegian: "Legg til løpeøkt"), systemImage: "figure.run")
                            }
                            Button { appendSummaryQuickWorkout("strength", day: day.weekday, week: week) } label: {
                                Label(ATHLTHLocalization.choose(english: "Add strength workout", norwegian: "Legg til styrkeøkt"), systemImage: "dumbbell")
                            }
                        }
                    }
                    if day.weekday != days.last?.weekday { Divider().padding(.leading, 76) }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 17))
    }

    private func appendSummaryQuickWorkout(_ choice: String, day: Int, week: Int) {
        guard let block = guidedQuickBlock(for: choice) else { return }
        let blueprint = ATHLTHPlanStructuredWorkoutBlueprint(
            title: block.title, kind: workoutKind(for: [block]),
            durationMinutes: max(5, Int((block.durationSeconds ?? 2700) / 60)),
            routeID: nil, blocks: [block]
        )
        guard blueprint.isValid else { return }
        let key = weekDayKey(day, weekIndex: week)
        let existing = advancedWeekItems(for: week).first { $0.weekday == day }?.workouts ?? []
        var edit = weekDayEdits[key] ?? ATHLTHPlanWeekDayEdit()
        let all = existing + [blueprint]
        edit.detailedWorkout = all[0]
        edit.additionalDetailedWorkouts = Array(all.dropFirst())
        edit.title = all[0].title
        edit.kind = all[0].kind
        edit.durationMinutes = all[0].durationMinutes
        edit.isRestDay = false
        edit.removeAllWorkouts = false
        edit.removeTemplateDetail = true
        weekDayEdits[key] = edit
        saveResumableDraft()
    }

    private var reviewSummaryPanel: some View {
            builderPanel {
                VStack(spacing: 0) {
                    reviewRow(
                        icon: "textformat",
                        title:
                            ATHLTHLocalization.choose(
                                english: "Plan",
                                norwegian: "Plan"
                            ),
                        value:
                            resolvedPlanTitle
                    )

                    reviewDivider

                    reviewRow(
                        icon: "calendar",
                        title:
                            ATHLTHLocalization.choose(
                                english: "Period",
                                norwegian: "Periode"
                            ),
                        value:
                            ATHLTHLocalization.choose(
                                english:
                                    "\(weekCount) weeks · \(startDate.formatted(date: .abbreviated, time: .omitted))",
                                norwegian:
                                    "\(weekCount) uker · \(startDate.formatted(date: .abbreviated, time: .omitted))"
                            )
                    )

                    reviewDivider

                    reviewRow(
                        icon:
                            focus.systemImage,
                        title:
                            ATHLTHLocalization.choose(
                                english: "Focus",
                                norwegian: "Fokus"
                            ),
                        value:
                            focusSummary
                    )

                    reviewDivider

                    reviewRow(
                        icon: "scope",
                        title:
                            ATHLTHLocalization.choose(
                                english: "Goal",
                                norwegian: "Mål"
                            ),
                        value: selectedGoalChoice == "none"
                            ? ATHLTHLocalization.choose(english: "No specific goal", norwegian: "Ingen spesifikke mål") : goal.title
                    )

                    reviewDivider

                    reviewRow(
                        icon:
                            "calendar.day.timeline.left",
                        title:
                            ATHLTHLocalization.choose(
                                english: "Week",
                                norwegian: "Uke"
                            ),
                        value:
                            trainingWeekSummary
                    )

                    reviewDivider

                    reviewRow(
                        icon:
                            injuryFree
                                ? "checkmark.shield.fill"
                                : "cross.case.fill",
                        title:
                            ATHLTHLocalization.choose(
                                english: "Limitations",
                                norwegian: "Hensyn"
                            ),
                        value:
                            injuryFree
                                ? ATHLTHLocalization.choose(
                                    english:
                                        "No known issues",
                                    norwegian:
                                        "Ingen kjente"
                                )
                                : injuriesOrLimitations
                                    .trimmingCharacters(
                                        in:
                                            .whitespacesAndNewlines
                                    )
                                    .isEmpty
                                    ? ATHLTHLocalization.choose(
                                        english:
                                            "Marked for consideration",
                                        norwegian:
                                            "Markert for hensyn"
                                    )
                                    : injuriesOrLimitations
                    )

                    if !selectedMuscles.isEmpty {
                        reviewDivider

                        reviewRow(
                            icon:
                                "figure.strengthtraining.traditional",
                            title:
                                ATHLTHLocalization.choose(
                                    english:
                                        "Muscle priority",
                                    norwegian:
                                        "Muskelprioritet"
                                ),
                            value:
                                selectedMuscleTitles
                        )
                    }
                }
            }

    }

    private var reviewWeeksPanel: some View {
            builderPanel {
                VStack(alignment: .leading, spacing: 11) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Review every week",
                            norwegian: "Se gjennom og rediger alle ukene"
                        ),
                        systemImage: "calendar.badge.checkmark"
                    )
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    weeklyPreview
                }
            }

    }

    private func reviewRow(
        icon: String,
        title: String,
        value: String
    ) -> some View {
        HStack(
            alignment: .top,
            spacing: 11
        ) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(
                    ATHLTHTrainDesign.bronze
                )
                .frame(width: 30, height: 30)
                .background(
                    ATHLTHTrainDesign.paleGold,
                    in: RoundedRectangle(
                        cornerRadius: 9,
                        style: .continuous
                    )
                )

            VStack(
                alignment: .leading,
                spacing: 2
            ) {
                Text(title)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(
                        ATHLTHTheme.mutedText
                    )

                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(
                        ATHLTHTheme.primaryText
                    )
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
            }

            Spacer()
        }
        .padding(.vertical, 8)
    }

    private var reviewDivider: some View {
        Divider()
            .padding(.leading, 41)
    }


    private func stepIntro(
        eyebrow: String,
        title: String,
        subtitle: String,
        icon: String
    ) -> some View {
        ATHLTHPlanSectionIntro(
            eyebrow: eyebrow,
            title: title,
            subtitle: subtitle,
            icon: icon
        )
    }

    private func builderPanel<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        ATHLTHPlanSurface {
            content()
        }
    }

    private func fieldLabel(
        _ title: String
    ) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(
                ATHLTHTheme.primaryText
            )
            .frame(
                maxWidth: .infinity,
                alignment: .leading
            )
    }

    /// Internal navigation only. Cancel is deliberately owned by the top bar.
    private var planBackButton: some View {
        Button {
            goBackInPlanBuilder()
            saveResumableDraft()
        } label: {
            Image(systemName: "chevron.left")
                .font(.subheadline.bold())
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(width: 48, height: 48)
                .background(ATHLTHTrainDesign.paleGold,
                            in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("athlth-plan-previous")
        .accessibilityLabel(
            isEditingExisting && step == .review
                ? ATHLTHLocalization.choose(english: "Back to day editor", norwegian: "Til dagsplanen")
                : reviewingGuidedDay && step == .week
                ? ATHLTHLocalization.choose(english: "Back to summary", norwegian: "Til sammendraget")
                : step == .week && mode == .advanced && weekPlanningApproach == .guided && guidedDayCursor > 0
                    ? ATHLTHLocalization.choose(english: "Previous day", norwegian: "Forrige dag")
                    : ATHLTHLocalization.choose(english: "Back", norwegian: "Tilbake")
        )
    }

    private var bottomActionBar: some View {
        if isEditingExisting && step == .week {
            return AnyView(existingPlanDayActions)
        }
        return AnyView(VStack(spacing: 0) {
            Divider()
                .opacity(0.35)

            HStack(spacing: 10) {
                if step != .mode {
                    planBackButton
                }

                if step != .review {
                    Button {
                        if step == .basics && mode == .basic {
                            createPlan(seedSuggestedWeek: true)
                        } else if step == .week && (mode == .advanced || isEditingExisting) &&
                                  weekPlanningApproach == .guided &&
                                  guidedDayCursor < weekCount * 7 {
                            if reviewingGuidedDay { openGuidedSummary() }
                            else { advanceGuidedDay() }
                        } else if step == .week && mode == .advanced {
                            requestGuidedSummary()
                        } else {
                            goForward()
                        }
                    } label: {
                        HStack {
                            Text(
                                reviewingGuidedDay && step == .week
                                ? ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")
                                : step == .basics && mode == .basic
                                ? ATHLTHLocalization.choose(english: "Create my plan", norwegian: "Lag planen min")
                                : (step == .week && weekPlanningApproach == .guided
                                    ? (guidedDayCursor >= weekCount * 7
                                        ? ATHLTHLocalization.choose(
                                            english: "Review plan", norwegian: "Se over planen")
                                        : ATHLTHLocalization.choose(
                                            english: "Next day", norwegian: "Neste dag"))
                                    : step == .week && mode == .advanced
                                        ? ATHLTHLocalization.choose(english: "Finish · Summary", norwegian: "Ferdig · Sammendrag")
                                        : ATHLTHLocalization.choose(english: "Next", norwegian: "Neste"))
                            )
                            .font(.subheadline.weight(.bold))

                            Spacer()

                            Image(
                                systemName:
                                    "arrow.right"
                            )
                            .font(.subheadline.bold())
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(
                            maxWidth: .infinity
                        )
                        .frame(height: 48)
                        .background(
                            step == .week && mode == .advanced &&
                                weekPlanningApproach == .guided
                                ? ATHLTHTrainDesign.bronze
                                : ATHLTHTrainDesign.bronze,
                            in: RoundedRectangle(
                                cornerRadius: 15,
                                style: .continuous
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canContinue && !reviewingGuidedDay)
                    .opacity(canContinue || reviewingGuidedDay ? 1 : 0.38)
                    if step == .week && mode == .advanced && weekPlanningApproach == .guided &&
                        !reviewingGuidedDay {
                        Button(action: requestGuidedSummary) {
                            Label(ATHLTHLocalization.choose(english: "Finish · Summary", norwegian: "Ferdig · Sammendrag"),
                                  systemImage: "checkmark.circle")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHTrainDesign.bronze)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 48)
                                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 15))
                        }
                        .buttonStyle(.plain)
                        .disabled(isGuidedAIFilling)
                    }
                } else {
                    Button {
                        createPlan(seedSuggestedWeek: mode == .basic)
                    } label: {
                        Label(isEditingExisting ? ATHLTHLocalization.choose(english: "Save changes", norwegian: "Lagre endringer") : ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig"), systemImage: "checkmark.seal.fill")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(ATHLTHTrainDesign.bronze.gradient, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canCreatePlan || isCreatingPlan || isGuidedAIFilling)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background(
                .ultraThinMaterial
            )
        })
    }

    private var existingPlanDayActions: some View {
        HStack(spacing: 10) {
            Button { guidedDayCursor = max(0, guidedDayCursor - 1) } label: {
                Image(systemName: "chevron.left")
                    .font(.subheadline.bold())
                    .frame(width: 48, height: 48)
                    .background(ATHLTHTrainDesign.paleGold, in: RoundedRectangle(cornerRadius: 15))
            }
            .buttonStyle(.plain)
            .disabled(guidedDayCursor == 0)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Previous day", norwegian: "Forrige dag"))

            Button { createPlan(seedSuggestedWeek: false) } label: {
                Label(ATHLTHLocalization.choose(english: "Save changes", norwegian: "Lagre endringer"), systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(ATHLTHTrainDesign.bronze.gradient, in: RoundedRectangle(cornerRadius: 15))
            }
            .buttonStyle(.plain)
            .disabled(!canCreatePlan || isCreatingPlan || isGuidedAIFilling)
            .accessibilityIdentifier("athlth-edit-plan-save")

            Button { guidedDayCursor = min(weekCount * 7 - 1, guidedDayCursor + 1) } label: {
                Image(systemName: "chevron.right")
                    .font(.subheadline.bold())
                    .frame(width: 48, height: 48)
                    .background(ATHLTHTrainDesign.paleGold, in: RoundedRectangle(cornerRadius: 15))
            }
            .buttonStyle(.plain)
            .disabled(guidedDayCursor >= weekCount * 7 - 1)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Next day", norwegian: "Neste dag"))
        }
        .foregroundStyle(ATHLTHTrainDesign.bronze)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }


    private var canContinue: Bool {
        switch step {
        case .mode:
            return true
        case .goal:
            // The selectable goal is complete once a direction is chosen.
            // Linking and personalizing it happens on the following page.
            return selectedGoalChoice == "none" ||
                ATHLTHPlanGoalOption.options(for: selectedGoalArea)
                    .contains { $0.id == selectedGoalChoice }
        case .goalDetails:
            // The athlete must save or select an actual goal before the
            // training-plan setup. Explicitly choosing no goal skips this.
            return selectedGoalChoice == "none" || !selectedGoalIDs.isEmpty
        case .source:
            return true
        case .approach:
            return true
        case .basics:
            let goalIsLinked = selectedGoalChoice == "none" ||
                selectedGoalChoice.isEmpty || !selectedGoalIDs.isEmpty
            return conflictIsResolved && goalIsLinked &&
                (mode != .advanced || !selectedDays.isEmpty)
        case .profile:
            return
                injuryFree ||
                !injuriesOrLimitations
                    .trimmingCharacters(
                        in: .whitespacesAndNewlines
                    )
                    .isEmpty
        case .week:
            return !selectedDays.isEmpty && !isGuidedAIFilling
        case .review:
            return false
        }
    }

    private var canCreatePlan: Bool {
        if isEditingExisting { return conflictIsResolved && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return !selectedDays.isEmpty &&
        conflictIsResolved &&
        (
            mode == .basic || injuryFree ||
            !injuriesOrLimitations
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                .isEmpty
        )
    }

    private var effectivePlanWeekCount: Int {
        !isEditingExisting && mode == .basic && simpleDurationUnspecified ? 4 : weekCount
    }

    private var resolvedEndDate: Date {
        if let editingPlan, let end = editingPlan.endDate,
           weekCount == editingPlan.weeks.count,
           Calendar.current.isDate(startDate, inSameDayAs: originalEditAnchor) { return end }
        return Calendar.current.date(
            byAdding: .day,
            value:
                max(
                    effectivePlanWeekCount * 7 - 1,
                    0
                ),
            to:
                Calendar.current
                    .startOfDay(
                        for: startDate
                    )
        ) ?? startDate
    }

    private var conflictingPlan: TrainingPlan? {
        if editingReusablePlan { return nil }
        if let editingPlan, session.isTrainingPlanPaused(editingPlan.id) || session.isTrainingPlanDeactivated(editingPlan.id) { return nil }
        return session.trainingPlanConflict(
            startDate: startDate,
            endDate: resolvedEndDate,
            excludingPlanID: editingPlan?.id
        )
    }

    private var conflictIsResolved: Bool {
        guard let conflictingPlan else { return true }
        if isEditingExisting { return false }
        return approvedPlanReplacementID == conflictingPlan.id
    }

    private var focusSummary: String {
        guard
            mode == .advanced,
            let secondaryFocus
        else {
            return focus.title
        }

        return
            "\(focusWeight)% \(focus.title) · " +
            "\(100 - focusWeight)% \(secondaryFocus.title)"
    }

    private var orderedPriorityMuscles: [String] {
        let others = selectedMuscles.sorted()
        guard let primaryMuscle,
              selectedMuscles.contains(primaryMuscle)
        else {
            return others
        }
        return [primaryMuscle] + others.filter { $0 != primaryMuscle }
    }

    private var selectedMuscleTitles: String {
        orderedPriorityMuscles.compactMap { id in
            Self.muscleOptions.first { $0.id == id }?.title
        }
        .joined(separator: ", ")
    }

    /// Restore the last editing position without an alert. The checkpoint is
    /// account-scoped checkpoint includes entered text and workout configuration.
    private func hydrateExistingPlan(_ plan: TrainingPlan) {
        isHydratingPlanDraft = true
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let weekday = (calendar.component(.weekday, from: today) + 5) % 7 + 1
        let monday = calendar.date(byAdding: .day, value: 1 - weekday, to: today) ?? today
        originalEditAnchor = calendar.startOfDay(for: plan.startDate ?? monday)
        startDate = originalEditAnchor
        title = plan.title
        planSummary = plan.summary
        visibility = plan.visibility
        weekCount = max(1, plan.weeks.count)
        simpleDurationUnspecified = false
        editableProfile = plan.builderProfile
        mode = .advanced
        focus = plan.builderProfile?.primaryFocus ?? .generalFitness
        goal = plan.builderProfile?.goal ?? .improveFitness
        selectedGoalChoice = "none"
        selectedGoalIDs = Set(goalStore.goals.filter { $0.linkedTrainingPlanID == plan.id && $0.isPlanSleepGoal != true }.map(\.id))
        planSleepTargetMinutes = goalStore.planSleepTargetMinutes(for: plan.id, ownerID: session.profile.userID)
        let startWeekday = (calendar.component(.weekday, from: originalEditAnchor) + 5) % 7 + 1
        var edits: [Int: ATHLTHPlanWeekDayEdit] = [:]
        var actualDays: Set<Int> = []
        for (weekIndex, week) in plan.weeks.enumerated() {
            for day in week.days {
                let weekday = (startWeekday + day.dayIndex - 2) % 7 + 1
                let key = weekIndex * 7 + weekday
                let workouts = day.sessions.filter { !$0.isExplicitRestDay }
                let blueprints = workouts.map(ATHLTHPlanStructuredWorkoutBlueprint.editingSnapshot)
                var edit = ATHLTHPlanWeekDayEdit()
                edit.detailedWorkout = blueprints.first
                edit.additionalDetailedWorkouts = Array(blueprints.dropFirst())
                edit.title = blueprints.first?.title
                edit.kind = blueprints.first?.kind
                edit.durationMinutes = blueprints.first?.durationMinutes
                edit.trainingPlace = workouts.first?.plannedTrainingPlace
                edit.isRestDay = day.sessions.contains(where: { $0.isExplicitRestDay })
                edit.removeTemplateDetail = true
                edit.removeAllWorkouts = blueprints.isEmpty
                if !blueprints.isEmpty { actualDays.insert(weekday) }
                edits[key] = edit
            }
        }
        selectedDays = Set(plan.builderProfile?.preferredDayIndexes ?? Array(actualDays))
        if selectedDays.isEmpty { selectedDays = [1, 3, 5] }
        guidedTargetDays = selectedDays
        sessionsPerWeek = selectedDays.count
        initialEditDays = edits
        weekDayEdits = edits
        weekPlanningApproach = .quick
        firstGuidedWeekDecisionMade = true
        reviewingGuidedDay = false
        // Existing schedules open on today when it is inside the plan.
        // Reusable, future and ended plans start on their first date.
        let offset = calendar.dateComponents([.day], from: originalEditAnchor, to: today).day ?? 0
        let withinPlan = !editingReusablePlan && offset >= 0 && offset < weekCount * 7 &&
            (plan.endDate.map { today <= calendar.startOfDay(for: $0) } ?? true)
        guidedDayCursor = withinPlan ? offset : 0
        selectedPlanWeekIndex = guidedDayCursor / 7
        step = .week
        Task { @MainActor in
            await Task.yield()
            isHydratingPlanDraft = false
        }
    }

    private func restorePlanDraft(_ draft: ATHLTHPlanCreationDraft) {
        // Old drafts retain their data but resume in the unified editor.
        mode = .advanced
        title = draft.usedDefaultTitle == true ? "" : draft.title
        weekCount = draft.weekCount
        startDate = draft.startDate
        if let data = draft.configuration,
           let saved = try? JSONDecoder().decode(ConfigurationCheckpoint.self, from: data) {
            simpleDurationUnspecified = saved.simpleDurationUnspecified ?? (draft.weekCount == 4)
            title = saved.customTitle ?? title
            goalDetail = saved.goalDetail
            planSleepTargetMinutes = saved.planSleepTargetMinutes
            planSummary = saved.summary
            injuryFree = saved.injuryFree
            injuriesOrLimitations = saved.limitations
            selectedMuscles = saved.muscles
            primaryMuscle = saved.primaryMuscle
            secondaryFocus = saved.secondaryFocus
            focusWeight = saved.focusWeight
            hasCompetitionDate = saved.hasCompetitionDate
            competitionDate = saved.competitionDate
            visibility = saved.visibility
            selectedAdvancedWeekDay = saved.selectedDay
            aiAdjustmentInstruction = saved.aiInstruction
        }
        usesScopedWorkoutDrafts = draft.workoutDraftContextVersion == 2
        inlineGoalDraft = draft.inlineGoalDraft
        approvedPlanReplacementID = draft.approvedReplacementID
        if let savedArea = draft.entryGoalArea.flatMap(ATHLTHPlanGoalArea.init(rawValue:)) {
            selectedGoalArea = savedArea
        }
        if let savedChoice = draft.entryGoalChoice,
           (["", "none", "area"].contains(savedChoice) || ATHLTHPlanGoalOption.options(for: selectedGoalArea)
                .contains(where: { $0.id == savedChoice })) {
            selectedGoalChoice = savedChoice
        }
        if let savedFocus = draft.entryPlanFocus.flatMap(TrainingPlanFocus.init(rawValue:)) {
            focus = savedFocus
        }
        if let savedGoal = draft.entryPlanGoal.flatMap(TrainingPlanGoalType.init(rawValue:)) {
            goal = savedGoal
        }
        if selectedGoalChoice == "distance", selectedGoalArea == .running ||
            selectedGoalArea == .specific {
            goalDetail = ATHLTHLocalization.choose(
                english: "Improve running distance", norwegian: "Løpe lenger"
            )
        }
        switch draft.source {
        case "library": selectedSource = .library
        case "saved": selectedSource = .saved
        default: selectedSource = .scratch
        }
        // Activity days are structural plan data and safe to restore for
        // both modes; do not reset a simple plan back to three days.
        if let days = draft.preferredDayIndexes, !days.isEmpty {
            selectedDays = Set(days)
            sessionsPerWeek = days.count
        }
        // Restore both Simple and Advanced structural preferences regardless
        // of which mode was shown when this draft was last saved.
        if let equipmentValue = draft.equipmentContext,
           let restored = EquipmentContext(rawValue: equipmentValue) {
            equipment = restored
        }
        if let minutes = draft.weeklyTimeBudgetMinutes {
            weeklyTimeBudgetMinutes = minutes
            let perSession = Double(minutes) / Double(max(1, selectedDays.count))
            advancedSessionMinutes = min(180, max(5, Int((perSession / 5).rounded()) * 5))
        }
        workoutKindOverridesByDay = (draft.workoutKindsByDay ?? [:])
            .compactMapValues(WorkoutKind.init(rawValue:))
        workoutTitleOverridesByDay = draft.workoutPresetsByDay ?? [:]
        workoutMinutesByDay = draft.workoutMinutesByDay ?? [:]
        structuredWorkoutsByDay = draft.structuredWorkoutsByDay ?? [:]
        if let data = draft.configuration,
           let saved = try? JSONDecoder().decode(ConfigurationCheckpoint.self, from: data) {
            workoutTitleOverridesByDay = saved.workoutTitles ?? workoutTitleOverridesByDay
            workoutMinutesByDay = saved.workoutMinutes ?? workoutMinutesByDay
            guidedTargetDays = saved.guidedTargetDays
            reviewingGuidedDay = saved.reviewingGuidedDay ?? false
            prefersAIPlanBuild = saved.buildWithCoach ?? false
        }
        weekDayEdits = draft.weekDayEdits ?? [:]
        // Old daily checkpoints retain their content; map their cursor
        // onto the same dated day in the single week workspace.
        weekPlanningApproach = .quick
        guidedDayCursor = min(max(0, draft.guidedDayCursor ?? 0), weekCount * 7)
        firstGuidedWeekDecisionMade = draft.firstGuidedWeekDecisionMade ?? false
        guidedWeekAwaitingDecision = draft.guidedWeekAwaitingDecision
        selectedPlanWeekIndex = min(max(0, draft.selectedPlanWeekIndex ?? 0), weekCount - 1)
        simpleMinutes = draft.simpleMinutes ?? simpleMinutes
        if let kinds = draft.simpleActivityKinds {
            let restored = Set(kinds.compactMap(WorkoutKind.init(rawValue:)))
            if !restored.isEmpty { simpleActivities = restored }
        }
        varyWeekdays = draft.varyWeekdays ?? false
        selectedGoalIDs = Set(draft.linkedGoalIDs ?? []).intersection(
            Set(goalStore.activeGoals.filter { $0.status == .active && $0.isPlanSleepGoal != true }.map(\.id))
        )
        step = ATHLTHPlanJourney.restoredStep(draft.stage, advanced: true)
        // Older 2.2.1 drafts could contain an unfinished goal embedded inside
        // the schedule step. Restore that work on the new dedicated goal page,
        // otherwise the athlete would see a disabled Next button without
        // access to the goal fields they had already started editing.
        if step == .basics && selectedGoalChoice != "none" &&
            (inlineGoalDraft != nil ||
             (!selectedGoalChoice.isEmpty &&
              selectedGoalChoice != "area" &&
              selectedGoalIDs.isEmpty)) {
            step = .goalDetails
        }
        if draft.planningApproach == "guided", step == .week {
            let offset = min(max(0, guidedDayCursor), weekCount * 7 - 1)
            selectedPlanWeekIndex = offset / 7
            let date = Calendar.current.date(byAdding: .day, value: offset, to: startDate) ?? startDate
            selectedAdvancedWeekDay = (Calendar.current.component(.weekday, from: date) + 5) % 7 + 1
        }
        guidedWeekAwaitingDecision = nil
    }

    private func schedulePlanCheckpoint() {
        pendingPlanCheckpoint?.cancel()
        guard !isEditingExisting, didApplySuggestedStartDate, !completedPlanCreation,
              !deliberatelyDiscardedPlanDraft, !isHydratingPlanDraft else { return }
        let owner = session.profile.userID
        pendingPlanCheckpoint = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(280)) } catch { return }
            guard !Task.isCancelled, session.profile.userID == owner else { return }
            saveResumableDraft()
        }
    }

    @discardableResult
    private func saveResumableDraft() -> Bool {
        pendingPlanCheckpoint?.cancel()
        pendingPlanCheckpoint = nil
        guard !isEditingExisting, didApplySuggestedStartDate,
              !completedPlanCreation,
              !deliberatelyDiscardedPlanDraft,
              !isHydratingPlanDraft else {
            return true
        }
        let signpost = ATHLTHPerformance.begin("PlanDraftCheckpoint")
        defer { ATHLTHPerformance.end("PlanDraftCheckpoint", id: signpost) }
        let draft = ATHLTHPlanCreationDraft(
            title: resolvedPlanTitle,
            weekCount: weekCount,
            usedDefaultTitle: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            startDate: startDate,
            advanced: mode == .advanced,
            source: selectedSource.rawValue,
            stage: String(describing: step),
            entryGoalArea: selectedGoalArea.rawValue,
            entryGoalChoice: selectedGoalChoice,
            entryPlanFocus: focus.rawValue,
            entryPlanGoal: goal.rawValue,
            preferredDayIndexes: selectedDays.sorted(),
            // Both modes write their safe structural settings into the same
            // draft; the visible mode must never remove the other mode's data.
            varyWeekdays: varyWeekdays,
            linkedGoalIDs: Array(selectedGoalIDs),
            equipmentContext: equipment.rawValue,
            weeklyTimeBudgetMinutes: weeklyTimeBudgetMinutes,
            workoutKindsByDay: workoutKindOverridesByDay.mapValues(\.rawValue),
            workoutPresetsByDay: workoutTitleOverridesByDay.filter { day, title in
                let chosenKind = workoutKindOverridesByDay[day] ??
                    suggestedKind(slot: trainingSlot(for: day))
                return subtypeTitles(for: chosenKind).contains(title)
            },
            workoutMinutesByDay: workoutMinutesByDay,
            structuredWorkoutsByDay: structuredWorkoutsByDay,
            weekDayEdits: weekDayEdits,
            planningApproach: weekPlanningApproach?.rawValue,
            guidedDayCursor: guidedDayCursor,
            firstGuidedWeekDecisionMade: firstGuidedWeekDecisionMade,
            guidedWeekAwaitingDecision: guidedWeekAwaitingDecision,
            selectedPlanWeekIndex: selectedPlanWeekIndex,
            editorDay: mode == .advanced
                ? (advancedAddDestination?.day ?? composingAdvancedDay?.id ??
                   selectingLibraryDay?.id ?? editingWeekDay?.id)
                : nil,
            editorKind: mode != .advanced ? nil
                : advancedAddDestination?.kind.rawValue
                ?? (composingAdvancedDay != nil ? "studio"
                    : selectingLibraryDay != nil ? "library"
                    : editingWeekDay != nil ? "day" : nil),
            editorPhase: advancedAddDestination?.phase.rawValue,
            editorWorkoutIndex: advancedAddDestination?.workoutIndex,
            workoutDraftContextVersion: usesScopedWorkoutDrafts ? 2 : 1,
            simpleMinutes: simpleMinutes,
            simpleActivityKinds: simpleActivities.map(\.rawValue).sorted(),
            configuration: configurationCheckpoint,
            inlineGoalDraft: inlineGoalDraft,
            approvedReplacementID: approvedPlanReplacementID
        )
        if !draftStore.save(draft, userID: session.profile.userID, draftID: draftID) {
            creationError = ATHLTHLocalization.choose(
                english: "The draft could not be saved. Keep the builder open and try again.",
                norwegian: "Utkastet kunne ikke lagres. Hold planbyggeren åpen og prøv igjen.")
            return false
        }
        return true
    }

    private func requestClosePlanCreation() {
        if isEditingExisting && !completedPlanCreation {
            showingEditDiscard = true
            return
        }
        if completedPlanCreation {
            dismiss()
            return
        }
        // An untouched goal screen with no checkpoint needs no warning.
        if step == .goal && draftStore.load(
            userID: session.profile.userID, draftID: draftID
        ) == nil {
            dismiss()
            return
        }
        planDiscardError = nil
        showingPlanExitSheet = true
    }

    private func goForward() {
        if step == .basics && mode == .advanced {
            guidedTargetDays = selectedDays
            if weekPlanningApproach == nil { weekPlanningApproach = .quick }
            if prefersAIPlanBuild {
                step = .week
                startCoachRemaining(returnToReview: true)
                saveResumableDraft()
                return
            }
        }
        // An explicit "No specific goal" goes straight to plan scheduling.
        // Other choices must complete the separate goal-creation page.
        if step == .goal && selectedGoalChoice == "none" {
            withAnimation(.easeInOut(duration: 0.18)) { step = .basics }
            return
        }
        guard let next = ATHLTHPlanJourney.next(
            after: step, advanced: mode == .advanced
        ) else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            step = next
        }
    }

    /// Day detail is an internal route, not an instruction to leave the plan.
    private func goBackInPlanBuilder() {
        if isEditingExisting && step == .review {
            guidedDayCursor = min(max(0, guidedDayCursor), weekCount * 7 - 1)
            selectedPlanWeekIndex = guidedDayCursor / 7
            reviewingGuidedDay = false
            weekPlanningApproach = .quick
            step = .week
            return
        }
        if reviewingGuidedDay && step == .week {
            openGuidedSummary()
            return
        }
        if step == .week && mode == .advanced {
            if weekPlanningApproach == .quick, selectedAdvancedWeekDay != nil {
                selectedAdvancedWeekDay = nil
                return
            }
            if weekPlanningApproach == .guided && guidedDayCursor > 0 {
                guidedDayCursor -= 1
                return
            }
        }
        if step == .source || step == .profile {
            // Legacy checkpoints have no canonical predecessor; return to setup,
            // not the exit dialog.
            step = .basics
            return
        }
        goBack()
    }

    private func goBack() {
        if step == .basics {
            // Return to the dedicated goal editor if a goal is linked.
            // For "No goal" return directly to goal selection.
            withAnimation(.easeInOut(duration: 0.18)) {
                step = selectedGoalChoice == "none" ? .goal : .goalDetails
            }
            return
        }
        if step == .approach {
            withAnimation(.easeInOut(duration: 0.18)) { step = .basics }
            return
        }
        guard let previous = ATHLTHPlanJourney.previous(
            before: step, advanced: mode == .advanced
        ) else {
            requestClosePlanCreation()
            return
        }
        withAnimation(.easeInOut(duration: 0.18)) {
            step = previous
        }
    }

    private func toggleDay(
        _ dayIndex: Int
    ) {
        if selectedDays.contains(dayIndex) {
            guard selectedDays.count > 1
            else {
                return
            }

            selectedDays.remove(dayIndex)
        } else {
            selectedDays.insert(dayIndex)
        }

        sessionsPerWeek =
            selectedDays.count
    }

    private func balancedDays(
        count: Int
    ) -> Set<Int> {
        switch count {
        case 1:
            return [3]
        case 2:
            return [2, 5]
        case 3:
            return [1, 3, 5]
        case 4:
            return [1, 2, 4, 6]
        case 5:
            return [1, 2, 3, 5, 6]
        case 6:
            return [1, 2, 3, 4, 5, 6]
        default:
            return [1, 2, 3, 4, 5, 6, 7]
        }
    }

    private func suggestedKind(
        slot: Int
    ) -> WorkoutKind {
        let pattern =
            focus.suggestedWorkoutPattern

        guard !pattern.isEmpty else {
            return .custom
        }

        return pattern[
            slot % pattern.count
        ]
    }

    private func suggestedWorkoutTitle(
        kind: WorkoutKind,
        slot: Int
    ) -> String {
        switch kind {
        case .strength:
            if focus == .hypertrophy {
                let titles = [
                    ATHLTHLocalization.choose(
                        english: "Upper body",
                        norwegian: "Overkropp"
                    ),
                    ATHLTHLocalization.choose(
                        english: "Lower body",
                        norwegian: "Underkropp"
                    ),
                    ATHLTHLocalization.choose(
                        english: "Full body",
                        norwegian: "Helkropp"
                    )
                ]
                return titles[
                    slot % titles.count
                ]
            }

            return ATHLTHLocalization.choose(
                english: "Strength",
                norwegian: "Styrke"
            )

        case .running:
            let titles = [
                ATHLTHLocalization.choose(
                    english: "Easy run",
                    norwegian: "Rolig løp"
                ),
                ATHLTHLocalization.choose(
                    english: "Intervals",
                    norwegian: "Intervaller"
                ),
                ATHLTHLocalization.choose(
                    english: "Long run",
                    norwegian: "Langtur"
                )
            ]
            return titles[
                slot % titles.count
            ]

        case .walking:
            return ATHLTHLocalization.choose(
                english: "Walk",
                norwegian: "Gåtur"
            )

        case .mobility:
            return ATHLTHLocalization.choose(
                english: "Mobility",
                norwegian: "Mobilitet"
            )

        case .recovery:
            return ATHLTHLocalization.choose(
                english: "Recovery",
                norwegian: "Restitusjon"
            )

        case .custom:
            return ATHLTHLocalization.choose(
                english: "Workout",
                norwegian: "Økt"
            )
        }
    }

    private func shortDayName(
        _ dayIndex: Int
    ) -> String {
        let norwegian = [
            "M", "T", "O", "T", "F", "L", "S"
        ]
        let english = [
            "M", "T", "W", "T", "F", "S", "S"
        ]
        let index =
            min(
                max(dayIndex - 1, 0),
                6
            )

        return ATHLTHLocalization.choose(
            english: english[index],
            norwegian: norwegian[index]
        )
    }

    private func fullDayName(
        _ dayIndex: Int
    ) -> String {
        let norwegian = [
            "Mandag",
            "Tirsdag",
            "Onsdag",
            "Torsdag",
            "Fredag",
            "Lørdag",
            "Søndag"
        ]
        let english = [
            "Monday",
            "Tuesday",
            "Wednesday",
            "Thursday",
            "Friday",
            "Saturday",
            "Sunday"
        ]
        let index =
            min(
                max(dayIndex - 1, 0),
                6
            )

        return ATHLTHLocalization.choose(
            english: english[index],
            norwegian: norwegian[index]
        )
    }

    private var trainingWeekSummary:
        String {
        selectedDays
            .sorted()
            .map { dayIndex in
                let kind =
                    resolvedWorkoutKind(
                        for: dayIndex
                    )

                return
                    "\(fullDayName(dayIndex)): \(kind.title)"
            }
            .joined(separator: " · ")
    }

    private func durationText(
        _ minutes: Int
    ) -> String {
        let hours = minutes / 60
        let remainder = minutes % 60

        if hours == 0 {
            return "\(minutes) min"
        }

        if remainder == 0 {
            return ATHLTHLocalization.choose(
                english:
                    "\(hours) h",
                norwegian:
                    "\(hours) t"
            )
        }

        return ATHLTHLocalization.choose(
            english:
                "\(hours) h \(remainder) min",
            norwegian:
                "\(hours) t \(remainder) min"
        )
    }

    private func conflictCard(
        _ conflict: TrainingPlan
    ) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: "calendar.badge.exclamationmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.premiumGold)
                    .frame(width: 38, height: 38)
                    .background(ATHLTHTheme.premiumGoldSoft,
                                in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 5) {
                    Text(ATHLTHLocalization.choose(
                        english: "Overlaps with \(conflict.title)",
                        norwegian: "Overlapper med \(conflict.title)"
                    ))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)

                    Text(ATHLTHLocalization.choose(
                        english: "Choose new dates or deactivate the other plan when this one is created.",
                        norwegian: "Velg andre datoer, eller deaktiver den andre planen når den nye opprettes."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }
                Spacer(minLength: 0)
            }
            Toggle(isOn: Binding(
                get: { approvedPlanReplacementID == conflict.id },
                set: { approvedPlanReplacementID = $0 ? conflict.id : nil }
            )) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(
                        english: "Deactivate \(conflict.title) when saving",
                        norwegian: "Deaktiver \(conflict.title) ved lagring"
                    ))
                    .font(.subheadline.weight(.medium))
                    Text(ATHLTHLocalization.choose(
                        english: "The original plan is kept under My plans, including its workouts.",
                        norwegian: "Den opprinnelige planen beholdes under Mine planer, med øktene sine."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }
            }
            .tint(ATHLTHTheme.premiumGold)
        }
        .padding(14)
        .background(ATHLTHTheme.premiumGoldSoft.opacity(0.54),
                    in: RoundedRectangle(cornerRadius: 18))
    }

    private var aiBuilderSeed:
        AIProgramBuilderSeed {
        let cleanLimitations =
            injuryFree
                ? ""
                : injuriesOrLimitations
                    .trimmingCharacters(
                        in: .whitespacesAndNewlines
                    )
        let detail =
            goalDetail
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

        var focusNotes: [String] = [
            ATHLTHLocalization.choose(
                english:
                    "Primary goal: \(goal.title).",
                norwegian:
                    "Hovedmål: \(goal.title)."
            )
        ]

        if !detail.isEmpty {
            focusNotes.append(
                ATHLTHLocalization.choose(
                    english:
                        "Concrete target: \(detail).",
                    norwegian:
                        "Konkret mål: \(detail)."
                )
            )
        }

        if !selectedGoalIDs.isEmpty {
            focusNotes.append(
                "Linked ATHLTH goals (priority ordered): " + planAIGoalContext +
                ". Use these goals to guide session selection, weekly progression and " +
                "recovery within the athlete's chosen training days and limits. " +
                "Do not fabricate current performance or promise goal attainment. " +
                "Keep the plan editable; propose material adjustments for athlete approval."
            )
        }

        if !selectedMuscles.isEmpty {
            focusNotes.append(
                ATHLTHLocalization.choose(
                    english:
                        "Prioritise these muscle groups: \(selectedMuscleTitles).",
                    norwegian:
                        "Prioriter disse muskelgruppene: \(selectedMuscleTitles)."
                )
            )
        }

        focusNotes.append(
            ATHLTHLocalization.choose(
                english:
                    "Preferred week: \(trainingWeekSummary).",
                norwegian:
                    "Ønsket treningsuke: \(trainingWeekSummary)."
            )
        )
        let exactSessions = selectedDays.sorted().map { day in
            "\(fullDayName(day)): \(resolvedWorkoutKind(for: day).title) – " +
            "\(resolvedWorkoutTitle(for: day)), \(resolvedWorkoutMinutes(for: day)) min"
        }
        focusNotes.append(
            "Respect the athlete's selected weekly workout structure and subtypes: " +
            exactSessions.joined(separator: "; ") +
            ". Do not ask the athlete to select days or workout count again."
        )

        if mode == .advanced,
           let secondaryFocus {
            focusNotes.append(
                ATHLTHLocalization.choose(
                    english:
                        "Focus split: \(focusWeight)% \(focus.title), \(100 - focusWeight)% \(secondaryFocus.title).",
                    norwegian:
                        "Fokusfordeling: \(focusWeight)% \(focus.title), \(100 - focusWeight)% \(secondaryFocus.title)."
                )
            )
        }

        if hasCompetitionDate &&
            mode == .advanced {
            focusNotes.append(
                ATHLTHLocalization.choose(
                    english:
                        "Target date: \(competitionDate.formatted(date: .abbreviated, time: .omitted)).",
                    norwegian:
                        "Måldato: \(competitionDate.formatted(date: .abbreviated, time: .omitted))."
                )
            )
        }

        let sessionMinutes: Int
        if mode == .advanced {
            sessionMinutes =
                max(
                    weeklyTimeBudgetMinutes /
                    max(selectedDays.count, 1),
                    20
                )
        } else {
            sessionMinutes = 60
        }

        // Location and equipment access are now chosen per day, not guessed
        // from a plan-wide selector. Do not seed gym access as "Yes".
        let seededGymAccess: String? = nil

        return AIProgramBuilderSeed(
            preferredTitle:
                title.trimmingCharacters(
                    in: .whitespacesAndNewlines
                ),
            startDate: startDate,
            weekCount: weekCount,
            sessionsPerWeek:
                selectedDays.count,
            sessionDurationMinutes:
                min(sessionMinutes, 180),
            availableDays:
                selectedDays,
            trainingFocus:
                aiTrainingFocus,
            gymAccess:
                seededGymAccess,
            limitations:
                cleanLimitations,
            coachFocusNotes:
                focusNotes.joined(
                    separator: " "
                ),
            selectedGoalIDs: selectedGoalIDs,
            structuredWorkoutsByDay: mode == .advanced
                ? structuredWorkoutsByDay : [:],
            preferredWorkoutsByDay: mode == .advanced
                ? Dictionary(uniqueKeysWithValues: selectedDays.sorted().map { day in
                    (day, ATHLTHPlanDayPreference(
                        title: resolvedWorkoutTitle(for: day),
                        kind: resolvedWorkoutKind(for: day),
                        durationMinutes: resolvedWorkoutMinutes(for: day)
                    ))
                }) : [:],
            builderProfile: currentPlanBuilderProfile,
            planVisibility: visibility,
            planSummary: planSummary,
            saveToLibrary: true
        )
    }

    private var aiTrainingFocus:
        TrainingFocus {
        switch focus {
        case .generalFitness:
            return .generalFitness
        case .strength,
             .hypertrophy:
            return .strength
        case .running,
             .endurance:
            return .running
        case .hybrid:
            return .hybrid
        case .mobilityRehab:
            return .recovery
        }
    }

    /// One authoritative set of plan preferences for both standard saving
    /// and AI-assisted advanced plan creation.
    private var currentPlanBuilderProfile: TrainingPlanBuilderProfile {
        let cleanLimitations =
            injuriesOrLimitations
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
        let cleanGoalDetail =
            goalDetail
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

        return
            TrainingPlanBuilderProfile(
                mode: mode,
                primaryFocus: focus,
                secondaryFocus: secondaryFocus,
                primaryFocusWeightPercent:
                    secondaryFocus != nil ? focusWeight : nil,
                goal: goal,
                goalDetail:
                    cleanGoalDetail.isEmpty
                        ? nil
                        : cleanGoalDetail,
                competitionDate:
                    hasCompetitionDate ? competitionDate : nil,
                sessionsPerWeek:
                    selectedDays.count,
                preferredDayIndexes:
                    selectedDays.sorted(),
                injuriesOrLimitations:
                    injuryFree ||
                    cleanLimitations.isEmpty
                        ? nil
                        : cleanLimitations,
                priorityMuscles:
                    orderedPriorityMuscles,
                equipmentContext: nil,
                // Basic no longer asks for a duration. Let each activity
                // receive an editable suggestion from the workout builder
                // instead of forcing an unseen 30-minute time budget.
                weeklyTimeBudgetMinutes: nil,
                simpleWorkoutKinds: mode == .basic ? orderedSimpleActivities : nil,
                preferredWorkoutKindsByDay:
                    mode == .advanced ? Dictionary(
                        uniqueKeysWithValues:
                            selectedDays.sorted().map {
                                ($0, resolvedWorkoutKind(for: $0))
                            }
                    ) : nil,
                preferredWorkoutTitlesByDay:
                    mode == .advanced ? Dictionary(
                        uniqueKeysWithValues:
                            selectedDays.sorted().map {
                                ($0, resolvedWorkoutTitle(for: $0))
                            }
                    ) : nil,
                preferredWorkoutMinutesByDay: mode == .advanced && !workoutMinutesByDay.isEmpty
                    ? workoutMinutesByDay : nil
            )

    }

    private func saveExistingPlan(_ plan: TrainingPlan) {
        isCreatingPlan = true
        defer { isCreatingPlan = false }
        var profile = editableProfile
        if profile == nil && (mode != .advanced || focus != .generalFitness || goal != .improveFitness) {
            profile = currentPlanBuilderProfile
        }
        if var existing = profile {
            // Keep legacy persisted metadata when editing an existing plan.
            // The unified editor does not depend on that old detail level.
            if focus != (editableProfile?.primaryFocus ?? .generalFitness) { existing.primaryFocus = focus }
            if goal != (editableProfile?.goal ?? .improveFitness) { existing.goal = goal }
            profile = existing
        }
        guard session.saveEditedTrainingPlan(
            original: plan, reusable: editingReusablePlan,
            originalAnchor: originalEditAnchor, title: resolvedPlanTitle,
            summary: planSummary, visibility: visibility, startDate: startDate,
            weekCount: weekCount, builderProfile: profile,
            initialEdits: initialEditDays, edits: weekDayEdits
        ) else {
            creationError = ATHLTHLocalization.choose(
                english: "Could not save. Check overlapping dates, past workouts, removed weeks or changes made on another device.",
                norwegian: "Kunne ikke lagre. Kontroller overlappende datoer, tidligere økter, fjernede uker eller endringer fra en annen enhet.")
            return
        }
        if !editingReusablePlan {
            goalStore.setLinkedPlan(plan.id, goalIDs: selectedGoalIDs)
            goalStore.setPlanSleepTarget(minutes: planSleepTargetMinutes, for: plan.id,
                                         ownerID: session.profile.userID,
                                         startDate: startDate, deadline: resolvedEndDate)
        }
        completedPlanCreation = true
        onCreated?(plan.id)
        dismiss()
    }

    private func validateChangedPlanWorkouts() -> Bool {
        let changed = weekDayEdits.filter { key, edit in
            (1...weekCount * 7).contains(key) && edit != initialEditDays[key] &&
                edit.isRestDay != true && edit.removeAllWorkouts != true
        }
        let invalid = changed.values.contains { edit in
            ([edit.detailedWorkout].compactMap { $0 } + (edit.additionalDetailedWorkouts ?? [])).contains {
                !$0.isValid || !(5...240).contains($0.durationMinutes) ||
                    !ATHLTHPlanDraftValidator.nativeBlockIssues($0.blocks).isEmpty
            }
        }
        if invalid {
            creationError = ATHLTHLocalization.choose(
                english: "A changed workout contains invalid training targets. Open the workout and review its settings before saving.",
                norwegian: "En endret økt har ugyldige treningsmål. Åpne økten og kontroller innstillingene før du lagrer.")
        }
        return !invalid
    }

    private func createPlan(
        seedSuggestedWeek: Bool
    ) {
        guard canCreatePlan, !isCreatingPlan, !completedPlanCreation,
              validateChangedPlanWorkouts() else {
            return
        }
        if let editingPlan {
            saveExistingPlan(editingPlan)
            return
        }

        isCreatingPlan = true
        defer { isCreatingPlan = false }
        if mode == .basic {
            // The activity mix is derived from the goal step. Rebuild day
            // suggestions without replacing the selected goal focus, e.g.
            // Endurance or General Fitness, with an inferred category.
            setSimpleKinds()
        }

        let profile = currentPlanBuilderProfile

        // Persisted plans are changed only at the moment the new plan is
        // saved, never while choosing dates or editing an unfinished draft.
        let replacedPlan = conflictingPlan
        if let replacedPlan {
            guard approvedPlanReplacementID == replacedPlan.id,
                  session.deactivateTrainingPlan(replacedPlan.id) else {
                creationError = ATHLTHLocalization.choose(
                    english: "Could not deactivate the overlapping plan.",
                    norwegian: "Kunne ikke deaktivere den overlappende planen."
                )
                return
            }
        }

        let created =
            session
                .createConfiguredTrainingPlan(
                    title: resolvedPlanTitle,
                    summary: planSummary,
                    weekCount: effectivePlanWeekCount,
                    startDate: startDate,
                    endDate: resolvedEndDate,
                    visibility: visibility,
                    builderProfile: profile,
                    seedSuggestedWeek: seedSuggestedWeek,
                    structuredWorkoutsByDay: mode == .advanced
                        ? structuredWorkoutsByDay : [:],
                    weekDayEdits: mode == .advanced ? weekDayEdits : [:],
                    saveToLibrary: true
                )

        guard let created else {
            if let replacedPlan {
                // Creation failed: leave the old plan as it was.
                _ = session.resumeTrainingPlan(replacedPlan.id)
            }
            if let conflict =
                conflictingPlan {
                creationError =
                    ATHLTHLocalization.choose(
                        english:
                            "This period overlaps with \(conflict.title). Adjust the dates and try again.",
                        norwegian:
                            "Perioden overlapper med \(conflict.title). Endre datoene og prøv igjen."
                    )
            } else {
                creationError =
                    ATHLTHLocalization.choose(
                        english:
                            "ATHLTH could not create the plan. Check the details and try again.",
                        norwegian:
                            "ATHLTH kunne ikke opprette planen. Kontroller oppsettet og prøv igjen."
                    )
            }
            return
        }

        if !selectedGoalIDs.isEmpty {
            goalStore.setLinkedPlan(
                created.id,
                goalIDs: selectedGoalIDs
            )
        }

        goalStore.setPlanSleepTarget(minutes: planSleepTargetMinutes, for: created.id,
                                     ownerID: session.profile.userID,
                                     startDate: startDate, deadline: resolvedEndDate)

        // Do not retain permission to replace a plan after this creation.
        approvedPlanReplacementID = nil
        // Open the real day-by-day planner directly after saving so the
        // user can immediately add exercises, edit days and review the week.
        createdPlanID = created.id
        completedPlanCreation = true
        draftStore.clear(userID: session.profile.userID, draftID: draftID)
        showingCreatedPlan = true
    }
}

