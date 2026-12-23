import SwiftUI
import OSLog

private enum AIProgramTimelineMode: String, CaseIterable, Identifiable {
    case weeks
    case endDate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weeks: return "Weeks"
        case .endDate: return ATHLTHLocalization.choose(english: "End date", norwegian: "Sluttdato")
        }
    }
}

/// What the athlete already chose for a weekday. AI can fill
/// exercises and running targets, but must not replace these decisions.
struct ATHLTHPlanDayPreference: Hashable {
    let title: String
    let kind: WorkoutKind
    let durationMinutes: Int
}

struct AIProgramBuilderSeed: Hashable {
    var preferredTitle: String
    var startDate: Date
    var weekCount: Int
    var sessionsPerWeek: Int
    var sessionDurationMinutes: Int
    var availableDays: Set<Int>
    var trainingFocus: TrainingFocus
    var gymAccess: String?
    var limitations: String
    var coachFocusNotes: String
    var selectedGoalIDs: Set<UUID>
    /// Advanced, user-authored sessions are authoritative and are applied
    /// to every week after AI generation. Basic always leaves this empty.
    var structuredWorkoutsByDay: [Int: ATHLTHPlanStructuredWorkoutBlueprint] = [:]
    var preferredWorkoutsByDay: [Int: ATHLTHPlanDayPreference] = [:]
    /// Retain the original wizard mode, focus and per-day choices. Without
    /// this metadata, AI-generated advanced plans can reopen as Basic.
    var builderProfile: TrainingPlanBuilderProfile? = nil
    var planVisibility: ProfileVisibility? = nil
    var planSummary: String? = nil
    var saveToLibrary: Bool = true

    func applyWizardMetadata(to plan: inout TrainingPlan) {
        guard let builderProfile else { return }
        plan.builderProfile = builderProfile
        if let planVisibility {
            plan.visibility = planVisibility
        }
        // Preserve Coach's specific explanation when it exists. The
        // wizard summary is a fallback, not permission to discard AI insight.
        if plan.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let planSummary,
           !planSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            plan.summary = planSummary
        }
    }
}

private struct CoachIntakePreferences: Codable, Equatable {
    var experience: String
    var trainingFocus: TrainingFocus
    var gymAccess: String
    var homeEquipment: Set<String>
    var otherEquipment: String
    var limitations: String
    var coachFocusNotes: String?
    var currentSessionsPerWeek: Int
    var useProfileInterests: Bool
    var sessionsPerWeek: Int
    var sessionDurationMinutes: Int
    var availableDays: Set<Int>
}

struct AIProgramBuilderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var goalStore: GoalStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @EnvironmentObject private var coachFavorites: LibraryFavoritesStore
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore

    let mode: AIProgramGenerationMode
    let seed: AIProgramBuilderSeed?
    let singleWorkoutDate: Date?
    let onSingleWorkoutSelected: ((PlannedSession) -> Void)?
    let onSingleWorkoutClosed: (() -> Void)?
    let onProgramCreated: (() -> Void)?
    let onProgramCreatedPlanID: ((UUID) -> Void)?
    /// Coach's save icon creates a reusable plan template only; unlike
    /// "Add", it may not activate, schedule or replace any live plan.
    let saveAsTemplateOnly: Bool

    init(
        mode: AIProgramGenerationMode,
        seed: AIProgramBuilderSeed? = nil,
        saveAsTemplateOnly: Bool = false,
        singleWorkoutDate: Date? = nil,
        onSingleWorkoutSelected: ((PlannedSession) -> Void)? = nil,
        onSingleWorkoutClosed: (() -> Void)? = nil,
        onProgramCreated: (() -> Void)? = nil,
        onProgramCreatedPlanID: ((UUID) -> Void)? = nil
    ) {
        self._saveToLibrary = State(initialValue: seed?.saveToLibrary ?? true)
        self._planUsesReadiness = State(initialValue: mode == .generate && seed == nil && singleWorkoutDate != nil)
        self.mode = mode
        self.seed = seed
        self.saveAsTemplateOnly = saveAsTemplateOnly
        self.singleWorkoutDate = singleWorkoutDate
        self.onSingleWorkoutSelected = onSingleWorkoutSelected
        self.onSingleWorkoutClosed = onSingleWorkoutClosed
        self.onProgramCreated = onProgramCreated
        self.onProgramCreatedPlanID = onProgramCreatedPlanID
    }

    @State private var saveToLibrary: Bool
    @State private var selectedGoalIDs: Set<UUID> = []
    @State private var timelineMode: AIProgramTimelineMode = .weeks
    @State private var startDate = Calendar.current.startOfDay(for: Date())
    @State private var weekCount = 8
    @State private var endDate = Calendar.current.date(
        byAdding: .weekOfYear,
        value: 8,
        to: Calendar.current.startOfDay(for: Date())
    ) ?? Date()
    @State private var sessionsPerWeek = 4
    @State private var aiChoosesFrequency = false
    @State private var sessionDurationMinutes = 60
    @State private var availableDays: Set<Int> = Set(1...7)
    @State private var userNotes = ""
    @State private var coachFocusNotes = ""
    @State private var showingQuestions = true
    @State private var experience = ""
    @State private var trainingFocus: TrainingFocus = .generalFitness
    @State private var gymAccess = ""
    @State private var homeEquipment: Set<String> = []
    @State private var otherEquipment = ""
    @State private var limitations = ""
    @State private var shareLimitationsWithAI = false
    @State private var currentSessionsPerWeek = 0
    @State private var useProfileInterests = true
    @State private var standaloneIntake = ATHLTHAIProgramIntake()
    @State private var standaloneShowsAllModes = false
    @State private var expandedPlanSections: Set<String> = ["figure.mixed.cardio"]
    @State private var confirmsCurrentWeeklySessions = false
    @State private var planExtraRecovery = false
    @State private var planUsesReadiness = false
    @State private var planHasTargetDate = false
    @State private var planTargetDate = Calendar.current.date(byAdding: .day, value: 56, to: Date()) ?? Date()
    @State private var primaryPlanOutcome: ATHLTHAIProgramIntake.Outcome?
    private enum CompactCoachSection: String, Equatable {
        case goal, muscles, format, duration, experience, location, homeEquipment, exclusions, injuries, warmup, finish, intensity, weightSuggestions, exercisePreference, variation, readiness, notes
    }
    @State private var expandedCompactSection: CompactCoachSection?
    @State private var compactOptionsExpanded = false
    @State private var showCoachHistoryDetails = false
    @State private var showEquipmentExclusions = false
    @State private var showInjuryDetails = false
    @State private var endurancePreference: ATHLTHUniversalCoachPolicy.EndurancePreference = .automatic
    @State private var singleIntensity: ATHLTHUniversalCoachPolicy.SessionIntensity = .automatic
    @State private var singleExercisePreference: ATHLTHUniversalCoachPolicy.ExercisePreference = .balanced
    @State private var singleVariation: ATHLTHUniversalCoachPolicy.SessionVariation = .automatic
    @State private var singleFlexibleDuration = false
    @State private var singleTrainingPlace: ATHLTHTrainingPlace?
    @State private var singleGymEquipment: Set<String> = []
    @State private var showingSinglePlacePicker = false
    private enum WarmupChoice: String, CaseIterable, Hashable, Codable {
        case yes, no, automatic
        var title: String {
            switch self {
            case .yes: return ATHLTHLocalization.choose(english: "Yes", norwegian: "Ja")
            case .no: return ATHLTHLocalization.choose(english: "No", norwegian: "Nei")
            case .automatic: return ATHLTHLocalization.choose(english: "Up to Coach", norwegian: "Opp til Coach")
            }
        }
    }
    @State private var warmupChoice: WarmupChoice = .yes
    @State private var finishChoice: WarmupChoice = .automatic
    @State private var singleCoachWeightSuggestions = true
    @State private var singleCoachAlternativeUnavailable = false
    @State private var coachTextPrefillMessage: String?
    @State private var showingCoachAlternatives = false
    @State private var showingResetCoachChoices = false

    // Account-local, activity-scoped convenience settings only.
    // Injury notes, health evidence, exact locations and sharing consent
    // deliberately remain outside these persisted preferences.
    private struct SingleCoachActivityPreferences: Codable {
        var warmup: WarmupChoice
        var finish: WarmupChoice
        var suggestWeights: Bool
        var intensity: String
        var exercisePreference: String
        var variation: String
        var endurance: String
        var traditionalOnly: Bool
        var duration: Int?
        var automaticDuration: Bool
        var flexibleDuration: Bool
    }

    private func loadSingleCoachActivityPreferences(_ mode: ATHLTHCoachMode) {
        guard session.signedIn else { return }
        let saved = AccountLocalStorage.read(SingleCoachActivityPreferences.self,
            name: "single-coach-activity-" + mode.rawValue, userID: session.profile.userID)
        warmupChoice = saved?.warmup ?? .yes
        finishChoice = saved?.finish ?? .automatic
        singleCoachWeightSuggestions = saved?.suggestWeights ?? true
        singleIntensity = saved.flatMap { ATHLTHUniversalCoachPolicy.SessionIntensity(rawValue: $0.intensity) } ?? .automatic
        singleExercisePreference = saved.flatMap { ATHLTHUniversalCoachPolicy.ExercisePreference(rawValue: $0.exercisePreference) } ?? .balanced
        singleVariation = saved.flatMap { ATHLTHUniversalCoachPolicy.SessionVariation(rawValue: $0.variation) } ?? .automatic
        endurancePreference = saved.flatMap { ATHLTHUniversalCoachPolicy.EndurancePreference(rawValue: $0.endurance) } ?? .automatic
        standaloneIntake.method = mode == .strength && saved?.traditionalOnly == true ? .traditional : nil
        includeCooldownJog = false
        includeStretching = false
        if let saved {
            standaloneIntake.coachChoosesDuration = saved.automaticDuration
            standaloneIntake.sessionDurationMinutes = saved.automaticDuration ? nil : saved.duration.flatMap { (10...180).contains($0) ? $0 : nil }
            singleFlexibleDuration = saved.flexibleDuration && !saved.automaticDuration
        } else {
            singleFlexibleDuration = false
        }
    }

    private func resetSingleCoachChoices() {
        // Preserve goals, activity, location, equipment and explicit safety
        // restrictions. Only reset optional session-building preferences.
        warmupChoice = .yes
        finishChoice = .automatic
        singleCoachWeightSuggestions = true
        singleIntensity = .automatic
        singleExercisePreference = .balanced
        singleVariation = .automatic
        endurancePreference = .automatic
        standaloneIntake.method = nil
        singleFlexibleDuration = false
        includeCooldownJog = false
        includeStretching = false
        expandedCompactSection = nil
        rememberSingleCoachActivityPreferences()
    }

    private func applyCoachTextPrefill() {
        let parsed = ATHLTHSingleCoachTextPrefill.parse(coachFocusNotes)
        var changed = false
        if let mode = parsed.activity, standaloneIntake.modeWeights[mode] == nil {
            standaloneIntake.selectMode(mode, singleWorkout: true)
            standaloneIntake.outcomes.formIntersection(Set(availableSingleWorkoutOutcomes))
            if !standaloneIntake.outcomes.contains(.stronger) {
                standaloneIntake.targetExerciseName = ""
                standaloneIntake.targetLiftKilograms = nil
            }
            loadSingleCoachActivityPreferences(mode)
            changed = true
        }
        if let minutes = parsed.minutes {
            standaloneIntake.sessionDurationMinutes = minutes
            standaloneIntake.coachChoosesDuration = false
            singleFlexibleDuration = false
            changed = true
        }
        if standaloneIntake.hasStrengthSelection, !parsed.muscles.isEmpty {
            standaloneIntake.muscleGroups = parsed.muscles
            changed = true
        }
        if standaloneIntake.hasStrengthSelection, parsed.muscleGrowth {
            standaloneIntake.outcomes.insert(.buildMuscle)
            changed = true
        }
        if let place = parsed.location, !standaloneIntake.locations.contains(place) {
            toggleStandaloneLocation(place)
            changed = true
        }
        if !parsed.exclusions.isEmpty {
            standaloneIntake.unavailableEquipment.formUnion(parsed.exclusions)
            standaloneIntake.equipment.subtract(parsed.exclusions)
            singleGymEquipment.subtract(parsed.exclusions)
            changed = true
        }
        coachTextPrefillMessage = changed
            ? ATHLTHLocalization.choose(english: "Review the updated choices above before generating.", norwegian: "Se over de oppdaterte valgene før du planlegger.")
            : ATHLTHLocalization.choose(english: "No unambiguous choices found. Your text is retained as a request.", norwegian: "Fant ingen entydige valg. Teksten beholdes som et ønske.")
    }

    private func rememberSingleCoachActivityPreferences() {
        guard isSingleWorkout, session.signedIn, let mode = standaloneIntake.modeWeights.keys.first else { return }
        AccountLocalStorage.write(SingleCoachActivityPreferences(
            warmup: warmupChoice, finish: finishChoice, suggestWeights: singleCoachWeightSuggestions,
            intensity: singleIntensity.rawValue, exercisePreference: singleExercisePreference.rawValue,
            variation: singleVariation.rawValue, endurance: endurancePreference.rawValue,
            traditionalOnly: standaloneIntake.method == .traditional,
            duration: standaloneIntake.sessionDurationMinutes, automaticDuration: standaloneIntake.coachChoosesDuration,
            flexibleDuration: singleFlexibleDuration),
            name: "single-coach-activity-" + mode.rawValue, userID: session.profile.userID)
    }
    @State private var includeCooldownJog = false
    @State private var includeStretching = false
    @State private var standaloneBikeConfirmed = false
    @State private var showingCoachExitConfirmation = false
    @State private var coachDateEdited = false
    @State private var savedProfileInjuryNotes = ""
    @State private var savedProfileTrainingNotes = ""
    // Compute the optional local strength preview once per presentation,
    // not during every layout pass of the long, scrollable intake.
    @State private var coachStrengthSummary: String?


    private let equipmentOptions = [
        "Bodyweight / no equipment", "Dumbbells", "Kettlebells",
        "Resistance bands", "Barbell & plates", "Bench", "Squat rack",
        "Pull-up bar", "Treadmill", "Exercise bike"
    ]
    private let muscleGroupOptions = [
        "Full body", "Legs", "Glutes", "Chest", "Back",
        "Shoulders", "Arms", "Biceps", "Triceps", "Core"
    ]
    private let injuryAreaOptions = [
        "Knees", "Feet / ankles", "Hips", "Back", "Shoulders",
        "Elbows", "Wrists / hands", "Neck", "Other"
    ]

    @State private var preview: AIProgramDraft?
    @State private var expandedPreviewWeeks: Set<Int> = []
    @State private var editingDraftWorkout: ATHLTHPlanDraftWorkoutSelection?
    @State private var isGenerating = false
    @State private var confirmingCloudBuilder = false
    @State private var previewCloudRankingMessage: String?
    @State private var errorMessage: String?
    @State private var canRetryCoachError = false
    @State private var coachRetryUntil: Date?
    @State private var didLoadDefaults = false
    @State private var completingPlanID: UUID?
    @State private var completingPlanVersion: Int?
    private enum CoachJourneyStage: Hashable {
        case welcome, intake, generating, preview, ready
    }
    @State private var coachJourneyStage: CoachJourneyStage = .welcome
    // Deterministic simulator rendering fixtures, never enabled on devices.
    private var simulatorCoachStage: String? {
        #if targetEnvironment(simulator)
        guard session.previewModeEnabled else { return nil }
        return ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--athlth-coach-stage=") })
            .map { String($0.dropFirst("--athlth-coach-stage=".count)) }
        #else
        return nil
        #endif
    }

    private func installSimulatorCoachStage(_ stage: String) {
        didLoadDefaults = true
        switch stage {
        case "generating":
            isGenerating = true
            coachJourneyStage = .generating
        case "preview":
            let step = AIProgramDraftStep(
                title: "Easy run", kind: "run", phase: "main",
                durationSeconds: 1800, distanceMeters: nil, repetitions: nil,
                targetPaceSecondsPerKilometer: nil, treadmillInclinePercent: nil,
                targetHeartRateZone: nil, targetEffortRPE: nil, notes: nil
            )
            let workout = AIProgramDraftSession(
                title: "Coach smoke workout", kind: "running", durationMinutes: 30,
                targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                notes: nil, exercises: [], blocks: [step]
            )
            preview = AIProgramDraft(title: "Coach smoke draft", summary: "Local rendering fixture", weeks: [
                AIProgramDraftWeek(weekNumber: 1, title: "Week 1", days: [
                    AIProgramDraftDay(dayIndex: 1, title: "Day 1", sessions: [workout])
                ])
            ])
            coachJourneyStage = .preview
        default:
            coachJourneyStage = .intake
        }
    }

    @State private var coachPreviewWeek = 1
    @State private var coachSavedPlan: TrainingPlan?
    @State private var showingCoachGoalCreator = false
    @State private var coachGoalIDsBeforeCreation: Set<UUID> = []
    private var isStandaloneCoachJourney: Bool {
        mode == .generate && seed == nil
    }

    private var isSingleWorkout: Bool { singleWorkoutDate != nil && isStandaloneCoachJourney }

    private var canRequestCloudBuilder: Bool {
        isStandaloneCoachJourney && session.signedIn && session.hasPaidAccess &&
        ATHLTHIntelligenceRoutingPolicy.supportsCloudPlanningModes(Set(standaloneIntake.modeWeights.keys)) &&
        !CoachHistoryPermission.isEnabled(userID: session.profile.userID) &&
        !standaloneIntake.healthSharingAuthorized && standaloneIntake.injuryStatus != .considerations &&
        selectedGoalIDs.isEmpty && standaloneIntake.targetExerciseName.isEmpty &&
        !confirmsCurrentWeeklySessions && !planUsesReadiness &&
        coachFocusNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        userNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        limitations.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        ATHLTHIntelligenceEngine.isCloudAvailable
    }

    // Scene-level routing is saved by Home. Keep the active answers and
    // preview in memory, including private injury choices, rather than
    // writing sensitive health text into scene storage or UserDefaults.
    private struct SingleCoachCheckpoint: Equatable {
        let intake: ATHLTHAIProgramIntake
        let notes: String
        let goalIDs: Set<UUID>
        let stage: CoachJourneyStage
        let preview: AIProgramDraft?
        let endurancePreference: ATHLTHUniversalCoachPolicy.EndurancePreference
        let intensity: ATHLTHUniversalCoachPolicy.SessionIntensity
        let exercisePreference: ATHLTHUniversalCoachPolicy.ExercisePreference
        let variation: ATHLTHUniversalCoachPolicy.SessionVariation
        let flexibleDuration: Bool
        let trainingPlace: ATHLTHTrainingPlace?
        let gymEquipment: Set<String>
        let warmup: WarmupChoice
        let finish: WarmupChoice
        let weightSuggestions: Bool
        let cooldownJog: Bool
        let stretching: Bool
        let equipmentExpanded: Bool
        let injuryExpanded: Bool
        let compactSection: CompactCoachSection?
        let compactOptionsExpanded: Bool
        let historyExpanded: Bool
        let usesReadiness: Bool
        let extraRecovery: Bool
    }

    @MainActor private static var singleCoachCheckpoints: [String: SingleCoachCheckpoint] = [:]
    @State private var singleCoachClosed = false
    @State private var restoringSingleCoach = false
    private struct PlanCoachCheckpoint: Equatable {
        let intake: ATHLTHAIProgramIntake
        let stage: CoachJourneyStage
        let notes: String
        let goalIDs: Set<UUID>
        let start: Date
        let dateEdited: Bool
        let sections: Set<String>
        let allModes: Bool
        let confirmsFrequency: Bool
        let currentFrequency: Int
        let recovery: Bool
        let readiness: Bool
        let hasTarget: Bool
        let target: Date
        let priority: ATHLTHAIProgramIntake.Outcome?
        let bike: Bool
        let preview: AIProgramDraft?
        let previewWeek: Int
        let expandedWeeks: Set<Int>
        let scrollAnchor: String?
    }
    @MainActor private static var planCoachCheckpoints: [String: PlanCoachCheckpoint] = [:]
    @State private var planCoachClosed = false
    @State private var planScrollAnchor: String?
    private var planCoachKey: String? {
        guard isStandaloneCoachJourney, !isSingleWorkout, session.signedIn else { return nil }
        return "\(singleCoachSceneID).\(session.profile.userID.uuidString).plan.\(saveAsTemplateOnly)"
    }
    private var planCoachCheckpoint: PlanCoachCheckpoint? {
        guard planCoachKey != nil, coachJourneyStage != .ready else { return nil }
        return PlanCoachCheckpoint(intake: standaloneIntake,
            stage: coachJourneyStage == .generating ? .intake : coachJourneyStage,
            notes: coachFocusNotes, goalIDs: selectedGoalIDs, start: startDate,
            dateEdited: coachDateEdited, sections: expandedPlanSections, allModes: standaloneShowsAllModes,
            confirmsFrequency: confirmsCurrentWeeklySessions, currentFrequency: currentSessionsPerWeek,
            recovery: planExtraRecovery, readiness: planUsesReadiness, hasTarget: planHasTargetDate,
            target: planTargetDate, priority: primaryPlanOutcome, bike: standaloneBikeConfirmed,
            preview: preview, previewWeek: coachPreviewWeek, expandedWeeks: expandedPreviewWeeks,
            scrollAnchor: planScrollAnchor)
    }
    private func checkpointPlanCoach() {
        guard didLoadDefaults, !planCoachClosed, !restoringSingleCoach,
              let key = planCoachKey, let value = planCoachCheckpoint else { return }
        Self.planCoachCheckpoints[key] = value
    }
    private func restorePlanCoach() {
        guard let key = planCoachKey, let saved = Self.planCoachCheckpoints[key] else { return }
        restoringSingleCoach = true
        standaloneIntake = saved.intake
        coachFocusNotes = saved.notes
        selectedGoalIDs = saved.goalIDs
        startDate = saved.start
        coachDateEdited = saved.dateEdited
        expandedPlanSections = saved.sections
        standaloneShowsAllModes = saved.allModes
        confirmsCurrentWeeklySessions = saved.confirmsFrequency
        currentSessionsPerWeek = saved.currentFrequency
        planExtraRecovery = saved.recovery
        planUsesReadiness = saved.readiness
        planHasTargetDate = saved.hasTarget
        planTargetDate = saved.target
        primaryPlanOutcome = saved.priority
        standaloneBikeConfirmed = saved.bike
        if standaloneIntake.isComplete { applyStandaloneIntakeToRequest() }
        preview = saved.preview
        coachPreviewWeek = saved.previewWeek
        expandedPreviewWeeks = saved.expandedWeeks
        coachJourneyStage = saved.stage == .preview && saved.preview == nil ? .intake : saved.stage
        planScrollAnchor = saved.scrollAnchor
        Task { @MainActor in
            await Task.yield()
            planScrollAnchor = saved.scrollAnchor
            restoringSingleCoach = false
        }
    }
    private func clearPlanCoachCheckpoint() {
        guard let key = planCoachKey else { return }
        planCoachClosed = true
        Self.planCoachCheckpoints.removeValue(forKey: key)
    }
    @SceneStorage("athlth.home.singleCoach.sceneID") private var singleCoachSceneID = UUID().uuidString

    private var singleCoachKey: String? {
        guard isSingleWorkout, let date = singleWorkoutDate, session.signedIn else { return nil }
        return "\(singleCoachSceneID).\(session.profile.userID.uuidString).\(Calendar.current.startOfDay(for: date).timeIntervalSince1970)"
    }

    private var singleCoachCheckpoint: SingleCoachCheckpoint? {
        guard isSingleWorkout else { return nil }
        return SingleCoachCheckpoint(intake: standaloneIntake, notes: coachFocusNotes,
            goalIDs: selectedGoalIDs, stage: coachJourneyStage == .generating ? .intake : coachJourneyStage,
            preview: preview, endurancePreference: endurancePreference,
            intensity: singleIntensity, exercisePreference: singleExercisePreference, variation: singleVariation,
            flexibleDuration: singleFlexibleDuration, trainingPlace: singleTrainingPlace, gymEquipment: singleGymEquipment, warmup: warmupChoice, finish: finishChoice, weightSuggestions: singleCoachWeightSuggestions, cooldownJog: includeCooldownJog, stretching: includeStretching,
            equipmentExpanded: showEquipmentExclusions, injuryExpanded: showInjuryDetails,
            compactSection: expandedCompactSection, compactOptionsExpanded: compactOptionsExpanded,
            historyExpanded: showCoachHistoryDetails, usesReadiness: planUsesReadiness,
            extraRecovery: planExtraRecovery)
    }

    private func checkpointSingleCoach() {
        guard didLoadDefaults, !singleCoachClosed, !restoringSingleCoach,
              let key = singleCoachKey, let checkpoint = singleCoachCheckpoint else { return }
        Self.singleCoachCheckpoints[key] = checkpoint
    }

    private func restoreSingleCoach() {
        guard let key = singleCoachKey, let saved = Self.singleCoachCheckpoints[key] else { return }
        restoringSingleCoach = true
        standaloneIntake = saved.intake
        coachFocusNotes = saved.notes
        selectedGoalIDs = saved.goalIDs
        endurancePreference = saved.endurancePreference
        singleIntensity = saved.intensity
        singleExercisePreference = saved.exercisePreference
        singleVariation = saved.variation
        singleFlexibleDuration = saved.flexibleDuration
        singleTrainingPlace = saved.trainingPlace
        singleGymEquipment = saved.gymEquipment
        warmupChoice = saved.warmup
        finishChoice = saved.finish
        singleCoachWeightSuggestions = saved.weightSuggestions
        includeCooldownJog = saved.cooldownJog
        includeStretching = saved.stretching
        showEquipmentExclusions = saved.equipmentExpanded
        showInjuryDetails = saved.injuryExpanded
        expandedCompactSection = saved.compactSection
        compactOptionsExpanded = saved.compactOptionsExpanded
        showCoachHistoryDetails = saved.historyExpanded
        planUsesReadiness = saved.usesReadiness
        planExtraRecovery = saved.extraRecovery
        if standaloneIntake.isComplete { applyStandaloneIntakeToRequest() }
        preview = saved.preview
        coachJourneyStage = saved.stage == .preview && saved.preview == nil ? .intake : saved.stage
        Task { @MainActor in
            await Task.yield()
            restoringSingleCoach = false
        }
    }

    private func clearSingleCoachCheckpoint() {
        guard isSingleWorkout else { return }
        singleCoachClosed = true
        if let key = singleCoachKey { Self.singleCoachCheckpoints.removeValue(forKey: key) }
    }

    private func closeCoachExplicitly() {
        clearSingleCoachCheckpoint()
        clearPlanCoachCheckpoint()
        if isSingleWorkout, let onSingleWorkoutClosed {
            onSingleWorkoutClosed()
        } else {
            dismiss()
        }
    }

    private let service = AIProgramService()
    private let dayNames = ["M", "T", "W", "T", "F", "S", "S"]

    private var selectedGoals: [ATHLTHGoal] {
        goalStore.goals.filter { selectedGoalIDs.contains($0.id) }
    }

    private var resolvedWeeks: Int {
        switch timelineMode {
        case .weeks:
            return min(max(weekCount, 1), 52)
        case .endDate:
            let calendar = Calendar.current
            let start = calendar.startOfDay(for: startDate)
            let end = calendar.startOfDay(for: max(endDate, startDate))
            let days = max(
                calendar.dateComponents([.day], from: start, to: end).day ?? 0,
                0
            )
            return min(max(Int(ceil(Double(days + 1) / 7.0)), 1), 52)
        }
    }

    private var resolvedEndDate: Date {
        Calendar.current.date(
            byAdding: .day,
            value: max(resolvedWeeks * 7 - 1, 0),
            to: Calendar.current.startOfDay(for: startDate)
        ) ?? startDate
    }

    private func draftValidationIssues(_ draft: AIProgramDraft) -> [String] {
        let lockedDays: Set<String>
        if mode == .complete {
            lockedDays = Set(
                existingDays
                    .filter { !$0.existingSessions.isEmpty }
                    .map { "\($0.weekNumber):\($0.dayIndex)" }
            )
        } else {
            lockedDays = []
        }
        let limit = aiChoosesFrequency && mode == .generate
            ? availableDays.count
            : sessionsPerWeek
        var issues = ATHLTHPlanDraftValidator.issues(
            in: draft,
            expectedWeeks: resolvedWeeks,
            allowedDayIndexes: availableDays,
            maximumSessionsPerWeek: limit,
            lockedDayKeys: lockedDays,
            requireFullWeeks: true,
            requireExecutableWorkouts: true
        )
        if isSingleWorkout && draft.sessionCount != 1 { issues.append("single_workout_count") }
        if isStandaloneCoachJourney && !isSingleWorkout {
            issues += ATHLTHCoachGoalStrategy.qualityIssues(draft,
                ceiling: standaloneIntake.coachChoosesDuration ? nil : standaloneIntake.sessionDurationMinutes,
                targets: standaloneIntake.muscleGroups.subtracting(["Full body"]),
                exclusive: !standaloneIntake.includesComplementaryTraining && !standaloneIntake.muscleGroups.contains("Full body"),
                primary: effectiveGoal, selected: Set(standaloneIntake.sharedModeWeights.keys))
        }
        if isStandaloneCoachJourney && !isSingleWorkout && planHasTargetDate {
            let calendar = Calendar.current
            let start = calendar.startOfDay(for: startDate)
            let deadline = calendar.startOfDay(for: planTargetDate)
            let weekday = (calendar.component(.weekday, from: start) + 5) % 7 + 1
            for week in draft.weeks {
                for day in week.days where !day.sessions.isEmpty {
                    let offset = ATHLTHCoachScheduleVariety.position(
                        key: (week.weekNumber - 1) * 7 + day.dayIndex, startWeekday: weekday)
                    if let date = calendar.date(byAdding: .day, value: offset, to: start), date > deadline {
                        issues.append("target_date_exceeded")
                    }
                }
            }
        }
        if isStandaloneCoachJourney &&
           standaloneIntake.injuryStatus == .considerations {
            issues += ATHLTHAIInjurySafetyValidator.violations(
                in: draft,
                excludedMovements: standaloneIntake.excludedExerciseNames,
                avoidLowerBody: standaloneIntake.avoidLowerBodyTraining
            ).map { "excludedExercise:\($0)" }
        }
        return issues
    }

    /// A sheet drag must never discard filled Coach answers. The
    /// confirmation is limited to explicit Close; before any choices,
    /// the sheet may still be dismissed normally.
    private var hasCoachIntakeChanges: Bool {
        var intake = standaloneIntake
        if isSingleWorkout {
            // Ignore internally fixed schedule fields when deciding whether
            // an untouched intake needs a discard confirmation.
            intake.durationWeeks = nil
            intake.sessionsPerWeek = nil
            intake.availableDays = []
            intake.varyWeeks = true
        }
        return !intake.modeWeights.isEmpty || !intake.trainingTypes.isEmpty || intake.includesCycling ||
            !intake.outcomes.isEmpty || !intake.muscleGroups.isEmpty ||
            intake.experience != nil || intake.durationWeeks != nil ||
            intake.sessionsPerWeek != nil || intake.coachChoosesFrequency ||
            !intake.availableDays.isEmpty || intake.sessionDurationMinutes != nil ||
            intake.coachChoosesDuration || !intake.varyWeeks || !intake.locations.isEmpty ||
            !intake.equipment.isEmpty || !intake.unavailableEquipment.isEmpty ||
            intake.method != nil || endurancePreference != .automatic || warmupChoice != .yes || finishChoice != .automatic || !singleCoachWeightSuggestions || includeCooldownJog || includeStretching ||
            !intake.injuries.isEmpty || intake.injuryStatus != nil ||
            !intake.injuryNotes.isEmpty || !intake.excludedMovements.isEmpty ||
            !coachFocusNotes.isEmpty || !selectedGoalIDs.isEmpty ||
            confirmsCurrentWeeklySessions || planExtraRecovery || (isSingleWorkout ? !planUsesReadiness : planUsesReadiness) || singleIntensity != .automatic || singleExercisePreference != .balanced || singleVariation != .automatic || singleFlexibleDuration || singleTrainingPlace != nil || !singleGymEquipment.isEmpty || planHasTargetDate || primaryPlanOutcome != nil ||
            !intake.targetExerciseName.isEmpty ||
            intake.targetLiftKilograms != nil || currentSessionsPerWeek > 0 ||
            coachDateEdited || preview != nil
    }

    private func requestCloseCoach() {
        // Only an explicit close of the root journey may discard its draft.
        guard editingDraftWorkout == nil else { return }
        guard isStandaloneCoachJourney, hasCoachIntakeChanges,
              coachJourneyStage != .ready else {
            closeCoachExplicitly()
            return
        }
        showingCoachExitConfirmation = true
    }

    private var canGenerate: Bool {
        if let coachRetryUntil, Date() < coachRetryUntil { return false }
        if isStandaloneCoachJourney {
            return standaloneIntake.isComplete && !isGenerating
        }
        return (seed != nil || questionsAnswered) &&
            !availableDays.isEmpty &&
            sessionsPerWeek >= 1 &&
            !isGenerating
    }

    // Actual type-erasure boundaries cap SwiftUI runtime metadata depth.
    // Opaque return types alone do not prevent stack-guard crashes.
    private var coachScrollSurface: some View {
        AnyView(ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    // Do not expose the generic types of inactive journey
                    // branches to the Swift runtime's tuple metadata.
                    if isStandaloneCoachJourney {
                        makeStandaloneCoachContent()
                            .onAppear {
                                if let stage = simulatorCoachStage,
                                   (stage == "intake" && coachJourneyStage == .intake) ||
                                   (stage == "generating" && coachJourneyStage == .generating) ||
                                   (stage == "preview" && coachJourneyStage == .preview) {
                                    Logger(subsystem: "com.wesc9.athlth", category: "CoachSmoke")
                                        .notice("Coach stage appeared: \(stage, privacy: .public)")
                                }
                            }
                    } else {
                        AnyView(coachHero)
                        if seed != nil && mode == .generate {
                            AnyView(seededPlanSummary)
                            if preview == nil {
                                AnyView(seededCoachFineTuning)
                            }
                            makeCoachPreviewOrGenerate()
                        } else if showingQuestions {
                            AnyView(coachQuestions)
                        } else {
                            AnyView(coachSummary)
                            AnyView(goalsSection)
                            AnyView(timelineSection.disabled(mode == .complete))
                            AnyView(availabilitySection)
                            AnyView(preferencesSection)
                            makeCoachPreviewOrGenerate()
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 36)
                .frame(maxWidth: isSingleWorkout && coachJourneyStage == .intake ? 1000 : 760)
                .frame(maxWidth: .infinity)
            }
            // Each journey stage has a different content height. Keeping the
            // intake's bottom scroll offset can leave the shorter loading or
            // preview screen entirely outside the visible viewport.
            .id(isStandaloneCoachJourney ? coachJourneyStage : .welcome)
            .scrollPosition(id: Binding(
                get: { isStandaloneCoachJourney && !isSingleWorkout && coachJourneyStage == .intake ? planScrollAnchor : nil },
                set: { if isStandaloneCoachJourney && !isSingleWorkout && coachJourneyStage == .intake { planScrollAnchor = $0 } }
            ), anchor: .top)
            .background(
                ATHLTHPremiumCanvas(
                    accent: ATHLTHTheme.champagne.opacity(0.20)
                )
            )
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isSingleWorkout && (coachJourneyStage == .intake ||
                    (coachJourneyStage == .preview && preview == nil)) {
                    AnyView(compactCoachFooter)
                } else if isSingleWorkout && coachJourneyStage == .preview, let draft = preview {
                    AnyView(compactCoachPreviewFooter(draft))
                } else if isStandaloneCoachJourney && !isSingleWorkout && coachJourneyStage == .preview, let draft = preview {
                    AnyView(ATHLTHCoachPlanActionDock(
                        onRegenerate: { Task { await generatePreview() } },
                        onApprove: { applyPreview(draft) }
                    ))
                } else if isStandaloneCoachJourney && !isSingleWorkout &&
                    (coachJourneyStage == .intake || (coachJourneyStage == .preview && preview == nil)) {
                    AnyView(planIntakeFooter)
                }
            }
            .disabled(isGenerating))
    }

    private var coachObservedSurface: some View {
        AnyView(coachScrollSurface
            // Standalone Coach already watches the intake itself below.
            // Avoid rebuilding its full AI request text on every view update.
            .onChange(of: isStandaloneCoachJourney ? "" : coachContext) { _, _ in
                if coachJourneyStage != .ready { preview = nil }
            }
            .onChange(of: coachFocusNotes) { _, _ in
                if isStandaloneCoachJourney, !restoringSingleCoach, preview != nil {
                    preview = nil
                    coachJourneyStage = .intake
                }
            }
            .onChange(of: selectedGoalIDs) { _, _ in
                if isStandaloneCoachJourney, !restoringSingleCoach, preview != nil {
                    preview = nil
                    coachJourneyStage = .intake
                }
            }
            .onChange(of: startDate) { _, _ in
                if didLoadDefaults && !isSingleWorkout { coachDateEdited = true }
            }
            .onChange(of: standaloneIntake) { _, _ in
                if let primaryPlanOutcome, !standaloneIntake.outcomes.contains(primaryPlanOutcome) {
                    self.primaryPlanOutcome = nil
                }
                // The consented injury details are intentionally NOT in
                // coachContext. Invalidate an old AI draft whenever the
                // athlete changes injury notes, forbidden movements, or
                // consent, so old suggestions cannot be accepted unchanged.
                if isStandaloneCoachJourney, !restoringSingleCoach, preview != nil {
                    preview = nil
                    coachJourneyStage = .intake
                }
            })
    }

    private var coachCheckpointSurface: some View {
        AnyView(coachObservedSurface
            .onChange(of: endurancePreference) { _, _ in
                if isSingleWorkout && !restoringSingleCoach && preview != nil {
                    preview = nil
                    coachJourneyStage = .intake
                }
            }
            .onChange(of: warmupChoice) { _, _ in
                if isSingleWorkout && !restoringSingleCoach && preview != nil {
                    preview = nil
                    coachJourneyStage = .intake
                }
            }
            .onChange(of: includeCooldownJog) { _, _ in
                if isSingleWorkout && !restoringSingleCoach && preview != nil {
                    preview = nil
                    coachJourneyStage = .intake
                }
            }
            .onChange(of: includeStretching) { _, _ in
                if isSingleWorkout && !restoringSingleCoach && preview != nil {
                    preview = nil
                    coachJourneyStage = .intake
                }
            }
            .onChange(of: singleCoachCheckpoint) { old, new in
                if let old, let new, !restoringSingleCoach, preview != nil,
                   old.finish != new.finish || old.weightSuggestions != new.weightSuggestions || old.intensity != new.intensity || old.exercisePreference != new.exercisePreference || old.variation != new.variation || old.flexibleDuration != new.flexibleDuration || old.trainingPlace != new.trainingPlace || old.gymEquipment != new.gymEquipment || old.usesReadiness != new.usesReadiness || old.extraRecovery != new.extraRecovery {
                    preview = nil; coachJourneyStage = .intake
                }
                checkpointSingleCoach()
            }
            .onChange(of: planCoachCheckpoint) { _, _ in checkpointPlanCoach() }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { checkpointSingleCoach(); checkpointPlanCoach() }
            })
    }

    private var coachAccountSurface: some View {
        AnyView(coachCheckpointSurface
            .onChange(of: coachJourneyStage) { _, stage in
                Logger(subsystem: "com.wesc9.athlth", category: "Navigation")
                    .notice("Coach stage: \(String(describing: stage), privacy: .public)")
            }
            .onChange(of: session.profile.userID) { old, _ in
                if isStandaloneCoachJourney {
                    Self.singleCoachCheckpoints = Self.singleCoachCheckpoints.filter { !$0.key.contains(old.uuidString) }
                    Self.planCoachCheckpoints = Self.planCoachCheckpoints.filter { !$0.key.contains(old.uuidString) }
                    singleCoachClosed = true
                    planCoachClosed = true
                    if isSingleWorkout, let onSingleWorkoutClosed { onSingleWorkoutClosed() } else { dismiss() }
                }
            }
            .onChange(of: session.signedIn) { _, signedIn in
                if isStandaloneCoachJourney && !signedIn {
                    Self.singleCoachCheckpoints.removeAll()
                    Self.planCoachCheckpoints.removeAll()
                    singleCoachClosed = true
                    planCoachClosed = true
                    if isSingleWorkout, let onSingleWorkoutClosed { onSingleWorkoutClosed() } else { dismiss() }
                }
            }
            .onChange(of: intakePreferences) { _, value in
                guard didLoadDefaults, session.signedIn, !isSingleWorkout else { return }
                AccountLocalStorage.write(
                    value,
                    name: "coach",
                    userID: session.profile.userID
                )
            })
    }

    private var coachNavigationSurface: some View {
        AnyView(coachAccountSurface
            .navigationTitle("ATHLTH Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Close", norwegian: "Lukk"
                    )) {
                        requestCloseCoach()
                    }
                }
                if isStandaloneCoachJourney && !isSingleWorkout && coachJourneyStage == .preview &&
                    preview != nil && mode == .generate && !saveAsTemplateOnly {
                    ToolbarItem(placement: .primaryAction) {
                        Button { saveToLibrary.toggle() } label: {
                            Image(systemName: saveToLibrary ? "bookmark.fill" : "bookmark")
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        }
                        .accessibilityLabel(ATHLTHLocalization.choose(english: "Save to My plans", norwegian: "Lagre i Mine planer"))
                        .accessibilityAddTraits(saveToLibrary ? .isSelected : [])
                        .accessibilityIdentifier("athlth-coach-save-to-library")
                    }
                }
            }
            .task {
                if let stage = simulatorCoachStage {
                    if !didLoadDefaults { installSimulatorCoachStage(stage) }
                    return
                }
                let firstLoad = !didLoadDefaults
                loadDefaultsIfNeeded()
                if firstLoad && isSingleWorkout {
                    coachJourneyStage = .intake
                    restoreSingleCoach()
                } else if firstLoad && isStandaloneCoachJourney {
                    restorePlanCoach()
                }
                if isStandaloneCoachJourney {
                    coachStrengthSummary = coachStrengthSnapshot?.summary
                }
            }
            .task(id: coachRetryUntil) {
                guard let until = coachRetryUntil else { return }
                let seconds = max(0, until.timeIntervalSinceNow)
                if seconds > 0 {
                    try? await Task.sleep(
                        nanoseconds: UInt64(ceil(seconds * 1_000_000_000))
                    )
                }
                if !Task.isCancelled && coachRetryUntil == until {
                    coachRetryUntil = nil
                }
            })
    }

    private var coachAlertSurface: some View {
        AnyView(coachNavigationSurface
            .alert(
                "ATHLTH Coach",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { shown in
                        if !shown {
                            errorMessage = nil
                            canRetryCoachError = false
                        }
                    }
                )
            ) {
                if canRetryCoachError {
                    Button(ATHLTHLocalization.choose(
                        english: "Try again", norwegian: "Prøv igjen"
                    )) {
                        canRetryCoachError = false
                        errorMessage = nil
                        Task { await generatePreview() }
                    }
                }
                Button(ATHLTHLocalization.choose(
                    english: "Back to choices", norwegian: "Tilbake til valgene"
                ), role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            })
    }

    var body: some View {
        NavigationStack {
            coachAlertSurface
        }
        .onDisappear { checkpointPlanCoach() }
        .interactiveDismissDisabled(isSingleWorkout || (isStandaloneCoachJourney &&
                                    hasCoachIntakeChanges))
        .overlay {
            if showingCoachExitConfirmation {
                ATHLTHCoachPlanExitDecision(
                    singleWorkout: isSingleWorkout,
                    onKeepEditing: { showingCoachExitConfirmation = false },
                    onDiscard: {
                        showingCoachExitConfirmation = false
                        closeCoachExplicitly()
                    }
                )
            }
        }
        .sheet(isPresented: $showingSinglePlacePicker) {
            ATHLTHPlanTrainingPlacePicker(initial: singleTrainingPlace) { place in
                if singleTrainingPlace != place { singleGymEquipment = [] }
                singleTrainingPlace = place
            }.environmentObject(session)
        }
        .sheet(isPresented: $showingCoachGoalCreator, onDismiss: {
            if let created = goalStore.activeGoals.first(where: {
                !coachGoalIDsBeforeCreation.contains($0.id) && $0.status == .active
            }) {
                selectedGoalIDs.insert(created.id)
            }
            coachGoalIDsBeforeCreation.removeAll()
        }) {
            GoalCreationView()
        }
        .sheet(item: $editingDraftWorkout.keepingPresentedItemWhenInactive(scenePhase)) { selection in
            if let draft = preview,
               let workout = ATHLTHPlanDraftEditing.workout(in: draft, selection: selection) {
                ATHLTHPlanDraftWorkoutEditor(
                    workout: workout, selection: selection
                ) { modifiedWorkout in
                    guard let changed = ATHLTHPlanDraftEditing.replacing(
                        in: draft, selection: selection, with: modifiedWorkout
                    ), draftValidationIssues(changed).isEmpty else {
                        errorMessage = ATHLTHLocalization.choose(
                            english: "This change is not valid. The draft was not modified.",
                            norwegian: "Endringen er ugyldig. Utkastet ble ikke endret."
                        )
                        return false
                    }
                    preview = changed
                    return true
                }
            }
        }
    }

    // The standalone Coach journey uses real AIProgramService drafts.
    // The legacy completion flow and seeded Wizard Coach stay untouched.
    @inline(never)
    private func makeCoachPreviewOrGenerate() -> AnyView {
        if let preview { return AnyView(previewSection(preview)) }
        return AnyView(generateCard)
    }

    @inline(never)
    private func makeCoachIntake() -> AnyView {
        if isSingleWorkout { return AnyView(compactSingleCoachIntake) }
        return AnyView(coachPlanIntake)
    }

    @inline(never)
    private func makeStandaloneCoachContent() -> AnyView {
        switch coachJourneyStage {
        case .welcome:
            return AnyView(ATHLTHCoachPlanWelcomeScreen(singleWorkout: isSingleWorkout) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    coachJourneyStage = .intake
                }
            })
        case .intake:
            return makeCoachIntake()
        case .generating:
            if isGenerating {
                return AnyView(ATHLTHCoachPlanGeneratingScreen(singleWorkout: isSingleWorkout))
            }
            return makeCoachIntake()
        case .preview:
            if let preview, isSingleWorkout {
                return AnyView(singleWorkoutPreview(preview))
            } else if let preview {
                return AnyView(ATHLTHCoachPlanDraftScreen(
                    draft: preview,
                    startDate: startDate,
                    selectedWeek: $coachPreviewWeek,
                    goalAdvice: planGoalAdvice(preview),
                    onReviewChoices: {
                        self.preview = nil
                        coachJourneyStage = .intake
                        expandedPlanSections.insert("calendar")
                        planScrollAnchor = "calendar"
                    },
                    onEditWorkout: { week, day, index in
                        editingDraftWorkout = ATHLTHPlanDraftWorkoutSelection(
                            weekNumber: week, dayIndex: day, sessionIndex: index
                        )
                    }
                )
                .safeAreaInset(edge: .top, spacing: 0) {
                    if let previewCloudRankingMessage {
                        Label(previewCloudRankingMessage, systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            .padding(8)
                    }
                })
            }
            return makeCoachIntake()
        case .ready:
            if let coachSavedPlan {
                return AnyView(ATHLTHCoachPlanReadyScreen(plan: coachSavedPlan) {
                    dismiss()
                })
            }
            return makeCoachIntake()
        }
    }

    @ViewBuilder
    private func singleWorkoutPreview(_ draft: AIProgramDraft) -> some View {
        if let week = draft.weeks.first,
           let day = week.days.first(where: { !$0.sessions.isEmpty }),
           let proposed = day.sessions.first,
           let date = singleWorkoutDate {
            let workout = proposed.makePlannedSession(exerciseLibrary: exerciseLibrary.allExercises)
            VStack(alignment: .leading, spacing: 15) {
                Text(ATHLTHLocalization.choose(english: "COACH WORKOUT", norwegian: "ØKT FRA COACH"))
                    .font(.caption.weight(.bold)).tracking(1.6)
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                Text(date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.subheadline).foregroundStyle(ATHLTHTrainDesign.secondary)
                Text(workout.title)
                    .font(.system(.largeTitle, design: .serif, weight: .semibold))
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                if let minutes = workout.durationMinutes {
                    let requested = standaloneIntake.sessionDurationMinutes
                    VStack(alignment: .leading, spacing: 4) {
                        Label("\(minutes) min", systemImage: "clock")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHTrainDesign.ink)
                        if !standaloneIntake.coachChoosesDuration, let requested, abs(requested - minutes) > 5 {
                            Text(ATHLTHLocalization.choose(english: "Requested \(requested) min · estimated \(minutes) min",
                                norwegian: "Ønsket \(requested) min · estimert \(minutes) min"))
                                .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                        }
                    }
                }
                if !draft.summary.isEmpty {
                    Text(draft.summary).font(.subheadline)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                }
                if let previewCloudRankingMessage {
                    Label(previewCloudRankingMessage, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                }
                AnyView(ATHLTHCoachWorkoutRationale(blocks: workout.resolvedWorkoutBlocks, kind: workout.kind, reason: proposed.coachReason))
                AnyView(ATHLTHWorkoutCompactOutlineView(
                    blocks: ATHLTHUnifiedWorkout.editorBlocks(from: workout),
                    isRunning: workout.kind == .running || workout.kind == .walking,
                    showsExerciseArtwork: true,
                    opensLibraryExerciseDetails: true,
                    showsPhaseLabels: true,
                    showsCoachWeightSuggestions: true,
                    keepsPreparationSeparate: false))
                if singleCoachAlternativeUnavailable {
                    Text(ATHLTHLocalization.choose(english: "No different validated workout fits these choices. Adjust the setup for more options.", norwegian: "Ingen annen kvalitetssikret økt passer disse valgene. Juster oppsettet for flere alternativer."))
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                }
            }
        }
    }

    private func compactCoachPreviewFooter(_ draft: AIProgramDraft) -> some View {
        VStack(spacing: 4) {
            Button {
                applyPreview(draft)
            } label: {
                Text(ATHLTHLocalization.choose(english: "Choose this workout", norwegian: "Velg denne økten"))
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(ATHLTHTrainDesign.bronze.gradient, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-coach-choose-single-workout")
            Button {
                showingCoachAlternatives = true
            } label: {
                Text(ATHLTHLocalization.choose(english: "New suggestion", norwegian: "Nytt forslag"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("athlth-coach-new-single-workout")
            .confirmationDialog(ATHLTHLocalization.choose(english: "What would you like to change?", norwegian: "Hva ønsker du annerledes?"),
                isPresented: $showingCoachAlternatives, titleVisibility: .visible) {
                Button(ATHLTHLocalization.choose(english: "Another workout", norwegian: "Annen økt")) {
                    let title = draft.weeks.flatMap(\.days).flatMap(\.sessions).first?.title
                    Task { await generatePreview(previousTitle: title) }
                }
                Button(ATHLTHLocalization.choose(english: "Shorter workout", norwegian: "Kortere økt")) {
                    reviseCoachWorkout(draft, minuteDelta: -10, intensity: nil)
                }
                Button(ATHLTHLocalization.choose(english: "Longer workout", norwegian: "Lengre økt")) {
                    reviseCoachWorkout(draft, minuteDelta: 10, intensity: nil)
                }
                Button(ATHLTHLocalization.choose(english: "Easier workout", norwegian: "Roligere økt")) {
                    reviseCoachWorkout(draft, minuteDelta: 0, intensity: .easy)
                }
                Button(ATHLTHLocalization.choose(english: "More demanding workout", norwegian: "Mer krevende økt")) {
                    reviseCoachWorkout(draft, minuteDelta: 0, intensity: .demanding)
                }
                Button(ATHLTHLocalization.choose(english: "Adjust preferences", norwegian: "Tilpass valgene")) {
                    reviseCoachWorkout(draft, minuteDelta: 0, intensity: nil)
                }
                Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }

    private func reviseCoachWorkout(_ draft: AIProgramDraft, minuteDelta: Int,
                                    intensity: ATHLTHUniversalCoachPolicy.SessionIntensity?) {
        // Return to the same intake for review. Never silently exceed the
        // athlete's earlier time limit or overwrite equipment restrictions.
        if minuteDelta != 0 {
            let current = draft.weeks.flatMap(\.days).flatMap(\.sessions).first?.durationMinutes
                ?? standaloneIntake.sessionDurationMinutes ?? 30
            standaloneIntake.sessionDurationMinutes = min(180, max(10, current + minuteDelta))
            standaloneIntake.coachChoosesDuration = false
            singleFlexibleDuration = false
        }
        if let intensity { singleIntensity = intensity }
        preview = nil
        coachJourneyStage = .intake
        compactOptionsExpanded = intensity != nil
        expandedCompactSection = minuteDelta != 0 ? .duration : (intensity != nil ? .intensity : .notes)
    }

    // Single-session layout: visible values first, only one inline editor
    // at a time. Reuses the exact intake state and generation/consent gates.
    private var compactSingleCoachIntake: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(ATHLTHLocalization.choose(english: "YOUR TRAINING", norwegian: "DIN TRENING"))
                    .font(.caption2.weight(.semibold)).tracking(2.2)
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                Text(ATHLTHLocalization.choose(english: "Shape your session", norwegian: "Din neste økt."))
                    .font(.system(.largeTitle, design: .serif, weight: .medium))
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                Text(ATHLTHLocalization.choose(english: "Make a few choices. Coach builds the rest.", norwegian: "Velg det som betyr noe. Coach bygger resten."))
                    .font(.subheadline).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
            .padding(.horizontal, 4)
            compactCoachActivity
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    compactCoachPrimaryChoices.frame(minWidth: 350, maxWidth: .infinity)
                    compactCoachSecondaryChoices.frame(minWidth: 350, maxWidth: .infinity)
                }
                VStack(alignment: .leading, spacing: 14) {
                    compactCoachPrimaryChoices
                    compactCoachSecondaryChoices
                }
            }
            singleCoachEvidenceHeader
        }
        .accessibilityIdentifier("athlth-coach-compact-intake")
    }

    private var compactCoachPrimaryChoices: some View {
            compactCoachSurface {
                compactCoachRow(.goal, icon: "target", title: ATHLTHLocalization.choose(english: "Workout goal", norwegian: "Mål med økten"),
                    value: compactGoalSummary, missing: standaloneIntake.outcomes.isEmpty ||
                        standaloneIntake.validationIssues.contains("targetExerciseName") ||
                        standaloneIntake.validationIssues.contains("targetLiftKilograms")) {
                    compactCoachGoals
                }
                if standaloneIntake.hasStrengthSelection {
                    compactCoachRule
                    compactCoachRow(.muscles, icon: "figure.strengthtraining.functional", title: ATHLTHLocalization.choose(english: "Muscle groups", norwegian: "Muskelgrupper"),
                        value: compactMuscleSummary, missing: standaloneIntake.muscleGroups.isEmpty) {
                        singleWorkoutMusclePicker
                    }
                }
                if !standaloneIntake.modeWeights.isEmpty {
                    compactCoachRule
                    compactCoachRow(.format, icon: "slider.horizontal.3", title: ATHLTHLocalization.choose(english: "Workout format", norwegian: "Treningsformat"),
                        value: compactFormatSummary) {
                        compactCoachFormat
                    }
                }
                compactCoachRule
                compactCoachRow(.duration, icon: "clock", title: ATHLTHLocalization.choose(english: "Duration", norwegian: "Varighet"),
                    value: compactDurationSummary, missing: !standaloneIntake.coachChoosesDuration && standaloneIntake.sessionDurationMinutes == nil) {
                    singleWorkoutDurationControl
                    if !standaloneIntake.coachChoosesDuration && standaloneIntake.sessionDurationMinutes != nil {
                        Toggle(ATHLTHLocalization.choose(english: "Approximate duration", norwegian: "Omtrentlig varighet"), isOn: $singleFlexibleDuration)
                            .font(.subheadline)
                        Text(singleFlexibleDuration ? ATHLTHLocalization.choose(english: "Coach can use up to 10% extra (max 5 min).", norwegian: "Coach kan bruke opptil 10 % ekstra (maks 5 min).") : ATHLTHLocalization.choose(english: "The selected time is an upper limit, including warm-up and cool-down.", norwegian: "Valgt tid er en øvre grense, inkludert oppvarming og avslutning."))
                            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                    Button {
                        standaloneIntake.coachChoosesDuration = true
                        standaloneIntake.sessionDurationMinutes = nil
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Let Coach decide", norwegian: "La Coach bestemme"), systemImage: "sparkles")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }.buttonStyle(.plain)
                }
                compactCoachRule
                compactCoachRow(.location, icon: "location", title: ATHLTHLocalization.choose(english: "Training location", norwegian: "Treningssted"),
                    value: (standaloneIntake.locations.contains(.gym) ? singleTrainingPlace?.name : nil) ?? standaloneIntake.locations.first?.title ?? compactChoose, missing: standaloneIntake.locations.isEmpty) {
                    ForEach(ATHLTHAIProgramIntake.Location.allCases) { location in
                        coachEditorialRow(location.title, detail: locationDetail(location),
                            icon: location == .gym ? "dumbbell" : location == .home ? "house" : "tree",
                            selected: standaloneIntake.locations.contains(location)) {
                            if !standaloneIntake.locations.contains(location) { toggleStandaloneLocation(location) }
                            expandedCompactSection = location == .home ? .homeEquipment : location == .gym ? .location : nil
                        }
                    }
                }
                if standaloneIntake.locations.contains(.gym) {
                    compactCoachRule
                    compactCoachRow(.homeEquipment, icon: "dumbbell", title: ATHLTHLocalization.choose(english: "Gym and equipment", norwegian: "Treningssenter og utstyr"), value: singleTrainingPlace?.name ?? ATHLTHLocalization.choose(english: "Optional", norwegian: "Valgfritt")) {
                        Button { showingSinglePlacePicker = true } label: {
                            Label(singleTrainingPlace?.name ?? ATHLTHLocalization.choose(english: "Choose a specific gym", norwegian: "Velg et konkret treningssenter"), systemImage: "mappin.and.ellipse")
                                .font(.subheadline).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }.buttonStyle(.plain)
                        Text("Bekreft tilgjengelig utstyr hvis du kjenner det. Coach kjenner ikke automatisk utstyrslisten på senteret.")
                            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                        coachChoiceGrid {
                            ForEach(equipmentOptions, id: \.self) { gear in
                                coachToggleOption(localizedEquipment(gear), selected: singleGymEquipment.contains(gear)) {
                                    standaloneIntake.unavailableEquipment.remove(gear)
                                    toggle(gear, in: &singleGymEquipment)
                                }
                            }
                        }
                    }
                }
                if standaloneIntake.locations.contains(.home) {
                    compactCoachRule
                    compactCoachRow(.homeEquipment, icon: "dumbbell", title: ATHLTHLocalization.choose(english: "Home equipment", norwegian: "Utstyr hjemme"),
                        value: standaloneIntake.equipment.isEmpty
                            ? ATHLTHLocalization.choose(english: "Bodyweight", norwegian: "Kroppsvekt")
                            : standaloneIntake.equipment.sorted().map { localizedEquipment($0) }.joined(separator: ", ")) {
                        coachChoiceGrid {
                            ForEach(equipmentOptions, id: \.self) { gear in
                                coachToggleOption(localizedEquipment(gear), selected: standaloneIntake.equipment.contains(gear)) {
                                    standaloneIntake.unavailableEquipment.remove(gear)
                                    toggle(gear, in: &standaloneIntake.equipment)
                                }
                            }
                        }
                    }
                }
                compactCoachRule
                compactCoachRow(.experience, icon: "chart.bar", title: ATHLTHLocalization.choose(english: "Experience", norwegian: "Erfaring"),
                    value: standaloneIntake.experience?.title ?? compactChoose, missing: standaloneIntake.experience == nil) {
                    ForEach(ATHLTHAIProgramIntake.Experience.allCases) { level in
                        coachEditorialRow(level.title, detail: experienceDetail(level),
                            icon: level == .beginner ? "figure.walk" : level == .regular ? "chart.bar" : "chart.line.uptrend.xyaxis",
                            selected: standaloneIntake.experience == level) {
                            standaloneIntake.experience = level
                            expandedCompactSection = nil
                        }
                    }
                }
                compactCoachRule
                compactCoachRow(.warmup, icon: "figure.walk", title: ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"),
                    value: warmupChoice.title) {
                    singleCoachWarmupChoices
                }
                compactCoachRule
                compactCoachRow(.finish, icon: "figure.cooldown", title: ATHLTHLocalization.choose(english: "Finish", norwegian: "Avslutning"),
                    value: finishChoice.title) {
                    compactCoachFinishChoices
                }
            }
    }

    private var compactCoachSecondaryChoices: some View {
        VStack(alignment: .leading, spacing: 14) {
            compactCoachSurface {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        compactOptionsExpanded.toggle()
                        if !compactOptionsExpanded,
                           let section = expandedCompactSection,
                           [.exclusions, .injuries, .intensity, .weightSuggestions, .exercisePreference, .variation, .readiness].contains(section) {
                            expandedCompactSection = nil
                        }
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(ATHLTHTrainDesign.bronze).frame(width: 22)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ATHLTHLocalization.choose(english: "Fine-tune", norwegian: "Tilpasninger"))
                                .font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHTrainDesign.ink)
                            Text(ATHLTHLocalization.choose(english: "Intensity, equipment, limitations", norwegian: "Intensitet, utstyr, begrensninger"))
                                .font(.caption2).foregroundStyle(ATHLTHTrainDesign.secondary)
                        }
                        Spacer(minLength: 5)
                        if compactOptionCount > 0 {
                            Text("\(compactOptionCount)")
                                .font(.caption.weight(.semibold)).foregroundStyle(ATHLTHTrainDesign.bronze)
                        }
                        Image(systemName: compactOptionsExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                    }
                    .frame(minHeight: 52).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityIdentifier("athlth-coach-compact-options")
                if compactOptionsExpanded || standaloneIntake.validationIssues.contains("injuryEntries") {
                compactCoachRule
                compactCoachRow(.exclusions, icon: "minus.circle", title: ATHLTHLocalization.choose(english: "Unavailable equipment", norwegian: "Utilgjengelig utstyr"),
                    value: standaloneIntake.unavailableEquipment.isEmpty ? compactNone :
                        standaloneIntake.unavailableEquipment.sorted().map { localizedEquipment($0) }.joined(separator: ", ")) {
                    coachEquipmentExclusionMenu
                }
                compactCoachRule
                compactCoachRow(.injuries, icon: "cross.case", title: ATHLTHLocalization.choose(english: "Injuries and limitations", norwegian: "Skader og begrensninger"),
                    value: standaloneIntake.injuryStatus?.title ?? ATHLTHLocalization.choose(english: "Not specified", norwegian: "Ikke oppgitt"),
                    missing: standaloneIntake.validationIssues.contains("injuryEntries")) {
                    coachInjuryContent
                }
                compactCoachRule
                compactCoachRow(.intensity, icon: "gauge.with.dots.needle.50percent", title: ATHLTHLocalization.choose(english: "Intensity", norwegian: "Intensitet"), value: singleIntensity.title) {
                    coachChoiceGrid {
                        ForEach(ATHLTHUniversalCoachPolicy.SessionIntensity.allCases) { choice in
                            coachToggleOption(choice.title, selected: singleIntensity == choice) { singleIntensity = choice }
                        }
                    }
                    Text("Coach tilpasser intensiteten til erfaring, historikk og dagsform.").font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                }
                compactCoachRule
                compactCoachRow(.readiness, icon: "heart.text.square", title: ATHLTHLocalization.choose(english: "Daily form", norwegian: "Dagsform"), value: singleReadinessSummary) {
                    Toggle("Bruk eksisterende restitusjonsdata", isOn: $planUsesReadiness).font(.subheadline)
                    Text(singleReadinessExplanation).font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    Toggle("Ekstra rom for restitusjon", isOn: $planExtraRecovery).font(.subheadline)
                }
                if standaloneIntake.hasStrengthSelection {
                    compactCoachRule
                    compactCoachRow(.weightSuggestions, icon: "scalemass", title: ATHLTHLocalization.choose(english: "Weight suggestions", norwegian: "Vektforslag"),
                        value: singleCoachWeightSuggestions ? WarmupChoice.yes.title : WarmupChoice.no.title) {
                        Picker(ATHLTHLocalization.choose(english: "Weight suggestions", norwegian: "Vektforslag"), selection: $singleCoachWeightSuggestions) {
                            Text(WarmupChoice.yes.title).tag(true)
                            Text(WarmupChoice.no.title).tag(false)
                        }
                        .pickerStyle(.segmented).labelsHidden()
                        Text(ATHLTHLocalization.choose(english: "Only comparable logged loads are suggested. You choose the actual load.", norwegian: "Kun sammenlignbare, registrerte vekter foreslås. Du velger selv belastningen."))
                            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                    compactCoachRule
                    compactCoachRow(.exercisePreference, icon: "heart", title: ATHLTHLocalization.choose(english: "Exercise preferences", norwegian: "Øvelsespreferanser"), value: singleExercisePreference.title) {
                        coachChoiceGrid {
                            ForEach(ATHLTHUniversalCoachPolicy.ExercisePreference.allCases) { choice in
                                coachToggleOption(choice.title, selected: singleExercisePreference == choice) { singleExercisePreference = choice }
                            }
                        }
                        Text("Favoritter og treningshistorikk påvirker rangering, men ikke krav om egnet utstyr og mål.").font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                    compactCoachRule
                    compactCoachRow(.variation, icon: "repeat", title: ATHLTHLocalization.choose(english: "Variation", norwegian: "Variasjon"), value: singleVariation.title) {
                        coachChoiceGrid {
                            ForEach(ATHLTHUniversalCoachPolicy.SessionVariation.allCases) { choice in
                                coachToggleOption(choice.title, selected: singleVariation == choice) { singleVariation = choice }
                            }
                        }
                        Text("Progresjon og variasjon baseres på tilgjengelig treningshistorikk.").font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                }
                }
            }
            compactCoachSurface {
                compactCoachRow(.notes, icon: "text.alignleft", title: ATHLTHLocalization.choose(english: "Other preferences", norwegian: "Andre ønsker"),
                    value: coachFocusNotes.isEmpty && selectedGoalIDs.isEmpty ? compactNone :
                        ATHLTHLocalization.choose(english: "Added", norwegian: "Lagt til")) {
                    compactCoachNotes
                }
            }
            HStack {
                Spacer()
                Button(ATHLTHLocalization.choose(english: "Reset preferences", norwegian: "Tilbakestill tilpasninger")) {
                    showingResetCoachChoices = true
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(ATHLTHTrainDesign.secondary)
                .frame(minHeight: 44)
                .confirmationDialog(ATHLTHLocalization.choose(english: "Restore default workout preferences?", norwegian: "Gjenopprett standardvalg?"),
                    isPresented: $showingResetCoachChoices, titleVisibility: .visible) {
                    Button(ATHLTHLocalization.choose(english: "Reset", norwegian: "Tilbakestill")) { resetSingleCoachChoices() }
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
                } message: {
                    Text(ATHLTHLocalization.choose(english: "Your goal, duration, equipment and restrictions are retained.", norwegian: "Mål, varighet, utstyr og begrensninger beholdes."))
                }
            }
        }
    }

    private var singleReadinessSummary: String {
        guard planUsesReadiness else { return ATHLTHLocalization.choose(english: "Off", norwegian: "Av") }
        guard let date = singleWorkoutDate, Calendar.current.isDateInToday(date) else { return ATHLTHLocalization.choose(english: "Today's workout only", norwegian: "Kun dagens økt") }
        guard let readiness = planFreshReadiness else { return ATHLTHLocalization.choose(english: "Not enough recent data", norwegian: "Ikke nok ferske data") }
        let score = readiness.score.map { "\($0)/100 · " } ?? ""
        return score + (readiness.state == .recover || readiness.state == .takeItEasy ? ATHLTHLocalization.choose(english: "Take it easier", norwegian: "Ta det roligere") : ATHLTHLocalization.choose(english: "Data available", norwegian: "Data tilgjengelig"))
    }

    private var singleReadinessExplanation: String {
        guard planUsesReadiness else { return ATHLTHLocalization.choose(english: "Coach doesn't use daily form data when this is off.", norwegian: "Coach bruker ikke dagsformdata når dette er avslått.") }
        guard let date = singleWorkoutDate, Calendar.current.isDateInToday(date) else { return ATHLTHLocalization.choose(english: "Today's measurements are not used to predict future form.", norwegian: "Dagens målinger brukes ikke til å anslå fremtidig dagsform.") }
        guard planFreshReadiness != nil else { return ATHLTHLocalization.choose(english: "Not enough recent sleep, HRV and resting heart rate measurements. Coach doesn't guess.", norwegian: "Ikke nok ferske målinger av søvn, HRV og hvilepuls. Coach gjetter ikke.") }
        return ATHLTHLocalization.choose(english: "Coach uses existing recovery measurements on this device. Low form can give an easier workout. A high score doesn't automatically increase the load.", norwegian: "Coach bruker eksisterende restitusjonsmålinger lokalt. Lav dagsform kan gi en roligere økt. Høy score gir ikke automatisk økt belastning.")
    }

    private var compactOptionCount: Int {
        let finish = includeStretching || (standaloneIntake.modeWeights[.running] != nil && includeCooldownJog)
        return [finish && finishChoice == .automatic, !singleCoachWeightSuggestions && standaloneIntake.hasStrengthSelection, !standaloneIntake.unavailableEquipment.isEmpty,
            standaloneIntake.injuryStatus == .considerations,
            !coachFocusNotes.isEmpty || !selectedGoalIDs.isEmpty,
            planExtraRecovery, singleIntensity != .automatic, singleExercisePreference != .balanced,
            singleVariation != .automatic, singleFlexibleDuration, singleTrainingPlace != nil].filter { $0 }.count
    }

    private var compactChoose: String {
        ATHLTHLocalization.choose(english: "Choose", norwegian: "Velg")
    }
    private var compactNone: String {
        ATHLTHLocalization.choose(english: "None selected", norwegian: "Ingen valgt")
    }
    private var compactGoalSummary: String {
        let labels = availableSingleWorkoutOutcomes.filter { standaloneIntake.outcomes.contains($0) }.map { outcome in
            outcome == .stronger ? ATHLTHLocalization.choose(english: "Increase strength", norwegian: "Øke styrken") : outcome.title
        }
        return labels.isEmpty ? compactChoose : labels.joined(separator: ", ")
    }
    private var compactMuscleSummary: String {
        let labels = muscleGroupOptions.filter { standaloneIntake.muscleGroups.contains($0) }.map { localizedMuscleGroup($0) }
        return labels.isEmpty ? compactChoose : labels.joined(separator: ", ")
    }
    private var compactFormatSummary: String {
        if standaloneIntake.hasStrengthSelection {
            return standaloneIntake.method == .traditional
                ? ATHLTHLocalization.choose(english: "Standard", norwegian: "Standard")
                : ATHLTHLocalization.choose(english: "Up to Coach", norwegian: "Opp til Coach")
        }
        return endurancePreference.title
    }
    private var compactDurationSummary: String {
        if standaloneIntake.coachChoosesDuration {
            return ATHLTHLocalization.choose(english: "Coach chooses", norwegian: "Coach velger")
        }
        return standaloneIntake.sessionDurationMinutes.map { "\($0) min" } ?? compactChoose
    }
    private var singleCoachWarmupChoices: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), selection: $warmupChoice) {
                ForEach(WarmupChoice.allCases, id: \.self) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"))
            if warmupChoice == .no {
                Text(ATHLTHLocalization.choose(english: "Choose this if you are already prepared. Warm up before heavy or intense work.", norwegian: "Velg dette hvis du allerede er klar. Varm opp før tung eller intensiv trening."))
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
        }
    }

    private var compactCoachFinishChoices: some View {
        Picker(ATHLTHLocalization.choose(english: "Finish", norwegian: "Avslutning"), selection: Binding(
            get: { finishChoice },
            set: { choice in
                finishChoice = choice
                includeCooldownJog = choice == .yes && standaloneIntake.modeWeights[.running] != nil
                includeStretching = choice == .yes && standaloneIntake.modeWeights[.running] == nil
            })) {
            ForEach(WarmupChoice.allCases, id: \.self) { choice in
                Text(choice.title).tag(choice)
            }
        }
        .pickerStyle(.segmented).labelsHidden()
    }

    private var compactFinishSummary: String {
        var values: [String] = []
        if standaloneIntake.modeWeights[.running] != nil && includeCooldownJog {
            values.append(ATHLTHLocalization.choose(english: "Cooldown jog", norwegian: "Nedjogging"))
        }
        if includeStretching { values.append(ATHLTHLocalization.choose(english: "Stretching", norwegian: "Uttøying")) }
        return values.isEmpty ? compactNone : values.joined(separator: " · ")
    }

    private var compactCoachActivity: some View {
        HStack(spacing: 8) {
            ForEach(ATHLTHAIProgramIntake.singleWorkoutActivityChoices) { mode in
                let chosen = standaloneIntake.modeWeights[mode] != nil
                Button {
                    guard !chosen else { return }
                    standaloneIntake.selectMode(mode, singleWorkout: true)
                    standaloneIntake.outcomes.formIntersection(Set(availableSingleWorkoutOutcomes))
                    if !standaloneIntake.outcomes.contains(.stronger) {
                        standaloneIntake.targetExerciseName = ""
                        standaloneIntake.targetLiftKilograms = nil
                    }
                    loadSingleCoachActivityPreferences(mode)
                    expandedCompactSection = standaloneIntake.outcomes.isEmpty ? .goal : nil
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: mode.symbol).font(.system(size: 23, weight: .medium))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                        Text(mode == .walking ? ATHLTHLocalization.choose(english: "Walk", norwegian: "Gå") : mode.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainDesign.ink)
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .background(chosen ? ATHLTHTrainDesign.paleGold.opacity(0.65) : ATHLTHTrainDesign.canvas, in: RoundedRectangle(cornerRadius: 15))
                    .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(ATHLTHTrainDesign.bronze.opacity(chosen ? 0.7 : 0.15), lineWidth: 0.8) }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Activity", norwegian: "Treningsform"))
    }

    private func compactCoachSurface<Content: View>(@ViewBuilder content: () -> Content) -> AnyView {
        AnyView(VStack(alignment: .leading, spacing: 0) { AnyView(content()) }
            .padding(.horizontal, 14).padding(.vertical, 4)
            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 21))
            .overlay { RoundedRectangle(cornerRadius: 21).strokeBorder(ATHLTHPlanDesign.outline.opacity(0.65), lineWidth: 0.7) })
    }

    private var compactCoachRule: some View {
        Divider().opacity(0.45).padding(.leading, 30)
    }

    private func compactCoachRow<Content: View>(_ section: CompactCoachSection, icon: String, title: String,
        value: String, missing: Bool = false, @ViewBuilder content: () -> Content) -> AnyView {
        let expanded = expandedCompactSection == section
        return AnyView(VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    expandedCompactSection = expanded ? nil : section
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: icon).font(.system(size: 15, weight: .medium))
                        .foregroundStyle(ATHLTHTrainDesign.bronze).frame(width: 22)
                    Text(title).font(.subheadline.weight(.medium)).foregroundStyle(ATHLTHTrainDesign.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                    Spacer(minLength: 6)
                    Text(value).font(.subheadline.weight(missing ? .semibold : .regular))
                        .foregroundStyle(missing ? ATHLTHTrainDesign.bronze : ATHLTHTrainDesign.secondary)
                        .lineLimit(2).multilineTextAlignment(.trailing)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ATHLTHTrainDesign.bronze.opacity(0.8))
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(value)
            .accessibilityIdentifier("athlth-coach-compact-" + section.rawValue)
            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    AnyView(content())
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { expandedCompactSection = nil }
                    } label: {
                        Text(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig"))
                            .font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHTrainDesign.bronze)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                    }.buttonStyle(.plain)
                }
                .padding(.leading, 4).padding(.bottom, 6)
            }
        })
    }

    private var compactCoachGoals: some View {
        VStack(alignment: .leading, spacing: 8) {
            if availableSingleWorkoutOutcomes.isEmpty {
                Text(ATHLTHLocalization.choose(english: "Choose an activity first.", norwegian: "Velg treningsform først."))
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            } else {
                coachChoiceGrid {
                    ForEach(availableSingleWorkoutOutcomes) { outcome in
                        coachToggleOption(outcome == .stronger ? ATHLTHLocalization.choose(english: "Increase strength", norwegian: "Øke styrken") : outcome.title,
                            selected: standaloneIntake.outcomes.contains(outcome)) {
                            toggle(outcome, in: &standaloneIntake.outcomes)
                        }
                    }
                }
                if standaloneIntake.outcomes.contains(.stronger) {
                    TextField(ATHLTHLocalization.choose(english: "Exercise, e.g. bench press", norwegian: "Øvelse, f.eks. benkpress"),
                        text: $standaloneIntake.targetExerciseName).textFieldStyle(.roundedBorder)
                    ATHLTHCoachNumberInput(label: ATHLTHLocalization.choose(english: "Target weight", norwegian: "Målvekt"),
                        unit: "kg", value: $standaloneIntake.targetLiftKilograms, range: 1...600, step: 5)
                }
            }
        }
    }

    private var compactCoachFormat: some View {
        VStack(spacing: 0) {
            if standaloneIntake.hasStrengthSelection {
                Picker(ATHLTHLocalization.choose(english: "Workout format", norwegian: "Treningsformat"), selection: Binding(
                    get: { standaloneIntake.method == .traditional },
                    set: { standard in
                        standaloneIntake.method = standard ? .traditional : nil
                        expandedCompactSection = nil
                    })) {
                    Text(ATHLTHLocalization.choose(english: "Standard", norwegian: "Standard")).tag(true)
                    Text(ATHLTHLocalization.choose(english: "Up to Coach", norwegian: "Opp til Coach")).tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Workout format", norwegian: "Treningsformat"))
            } else {
                ForEach(ATHLTHUniversalCoachPolicy.EndurancePreference.choices(running: standaloneIntake.modeWeights[.running] != nil, outdoors: standaloneIntake.locations == [.outdoors])) { preference in
                    coachEditorialRow(preference.title, detail: enduranceDetail(preference), icon: preference.symbol,
                        selected: endurancePreference == preference) {
                        endurancePreference = preference
                        expandedCompactSection = nil
                    }
                    if preference != .intervals { Divider().opacity(0.4) }
                }
            }
        }
    }

    private var compactCoachNotes: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(goalStore.activeGoals) { goal in
                Button {
                    selectedGoalIDs = selectedGoalIDs.contains(goal.id) ? [] : [goal.id]
                } label: {
                    Label(goal.title, systemImage: selectedGoalIDs.contains(goal.id) ? "checkmark.circle.fill" : "circle")
                        .font(.subheadline).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }.buttonStyle(.plain).foregroundStyle(ATHLTHTrainDesign.bronze)
            }
            TextField(ATHLTHLocalization.choose(english: "Other wishes for this workout", norwegian: "Andre ønsker for økten"),
                text: $coachFocusNotes, axis: .vertical).lineLimit(2...5).textFieldStyle(.roundedBorder)
            if !coachFocusNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    applyCoachTextPrefill()
                } label: {
                    Label(ATHLTHLocalization.choose(english: "Apply wishes to choices", norwegian: "Bruk ønskene i valgene"), systemImage: "sparkles")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
            if let coachTextPrefillMessage {
                Text(coachTextPrefillMessage).font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
            if !savedProfileTrainingNotes.isEmpty {
                Button(ATHLTHLocalization.choose(english: "Use profile notes", norwegian: "Bruk profilnotater")) {
                    coachFocusNotes = ATHLTHCoachProfileNotesPolicy.coachContext(
                        profileNotes: savedProfileTrainingNotes, selectedByAthlete: true)
                }.font(.caption.weight(.semibold))
            }
        }
    }

    private var compactCoachFooter: some View {
        VStack(spacing: 7) {
            if let issue = standaloneIntake.validationIssues.first {
                Text(localizedMissingRequirement(issue))
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    .multilineTextAlignment(.center)
            }
            Button {
                applyStandaloneIntakeToRequest()
                Task { await generatePreview() }
            } label: {
                HStack {
                    Image(systemName: "sparkles")
                    Spacer()
                    Text(ATHLTHLocalization.choose(english: "Plan my workout", norwegian: "Planlegg økten min"))
                    Spacer()
                    Image(systemName: "arrow.right")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 17)
                .frame(minHeight: 50)
                .background(ATHLTHTrainDesign.bronze.gradient, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain).disabled(!canGenerate).opacity(canGenerate ? 1 : 0.55)
            .accessibilityIdentifier("athlth-coach-compact-generate")
            cloudBuilderButton
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }

    @ViewBuilder
    private var cloudBuilderButton: some View {
        if canRequestCloudBuilder {
            Button {
                confirmingCloudBuilder = true
            } label: {
                Label(ATHLTHLocalization.choose(
                    english: isSingleWorkout ? "Build with Apple PCC" : "Plan with Apple PCC",
                    norwegian: isSingleWorkout ? "Bygg med Apple PCC" : "Planlegg med Apple PCC"),
                    systemImage: "cloud")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(ATHLTHTrainDesign.bronze)
            .disabled(!canGenerate || isGenerating || ATHLTHIntelligenceEngine.cloudQuotaStatus == .limitReached)
            .accessibilityIdentifier(isSingleWorkout ? "athlth-coach-compact-generate-pcc" : "athlth-coach-plan-generate-pcc")
            .confirmationDialog(ATHLTHLocalization.choose(
                english: "Use Apple Private Cloud Compute?", norwegian: "Bruke Apple Private Cloud Compute?"),
                isPresented: $confirmingCloudBuilder, titleVisibility: .visible) {
                Button(ATHLTHLocalization.choose(english: "Compare workout options", norwegian: "Sammenlign øktalternativer")) {
                    applyStandaloneIntakeToRequest()
                    Task { await generatePreview(preferCloud: true) }
                }
                Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
            } message: {
                Text(ATHLTHLocalization.choose(
                    english: "Apple can receive the chosen duration, activity categories, workout structure and official exercise names in eligible options for this request. No notes, routes, dates, health data or training history are sent. If unavailable, Coach uses local planning.",
                    norwegian: "Apple kan motta valgt varighet, aktivitetstyper, øktstruktur og offisielle øvelsesnavn i aktuelle alternativer for denne forespørselen. Ingen notater, ruter, datoer, helsedata eller treningshistorikk sendes. Ved behov bruker Coach lokal planlegging."))
            }
            if ATHLTHIntelligenceEngine.cloudQuotaStatus == .limitReached {
                Text(ATHLTHLocalization.choose(english: "PCC daily limit reached. Local planning is still available.",
                                               norwegian: "PCC-dagskvoten er brukt opp. Lokal planlegging er fortsatt tilgjengelig."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var coachPlanIntake: some View {
        // The outer scroll view has only one intake child. Make the cards
        // themselves lazy so off-screen sections do not all layout at once.
        LazyVStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("ATHLTH COACH", systemImage: "sparkles")
                        .font(.caption2.weight(.heavy)).tracking(1.5)
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                    Spacer()
                    Text(ATHLTHLocalization.choose(english: "Personal plan", norwegian: "Personlig plan"))
                        .font(.caption2.weight(.medium)).foregroundStyle(ATHLTHTrainDesign.secondary)
                }
                Text(ATHLTHLocalization.choose(english: "Train with purpose.", norwegian: "Tren med mening."))
                    .font(.system(.largeTitle, design: .serif).weight(.medium))
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                Text(ATHLTHLocalization.choose(english: "Your goals, your time, your progression.", norwegian: "Dine mål, din tid, din progresjon."))
                    .font(.subheadline).foregroundStyle(ATHLTHTrainDesign.secondary)
                HStack(spacing: 8) {
                    planIntakeMetric(standaloneIntake.durationWeeks.map { "\($0)" } ?? "–", label: ATHLTHLocalization.choose(english: "Weeks", norwegian: "Uker"))
                    planIntakeMetric(standaloneIntake.coachChoosesFrequency ? "Auto" : standaloneIntake.sessionsPerWeek.map { "\($0)" } ?? "–", label: ATHLTHLocalization.choose(english: "Sessions/week", norwegian: "Økter/uke"))
                    planIntakeMetric(standaloneIntake.coachChoosesDuration ? "Auto" : standaloneIntake.sessionDurationMinutes.map { "\($0)" } ?? "–", label: ATHLTHLocalization.choose(english: "Min/session", norwegian: "Min/økt"))
                }
                .padding(12)
                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 15))
            }
            .padding(17)
            .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 23))
            .id("coach-plan-top")

            coachIntakeCard("figure.mixed.cardio", ATHLTHLocalization.choose(
                english: "What do you want to train?", norwegian: "Hva ønsker du å trene?")) {
                standaloneActivityPicker

                Divider()

                Text(ATHLTHLocalization.choose(
                    english: "What do you want to achieve?",
                    norwegian: "Hva ønsker du å oppnå?"))
                    .font(.subheadline.bold())

                if isSingleWorkout {
                    singleWorkoutOutcomes
                } else {
                coachChoiceGrid {
                    ForEach(ATHLTHAIProgramIntake.Outcome.allCases) { outcome in
                        coachToggleOption(
                            outcome.title,
                            selected: standaloneIntake.outcomes.contains(outcome)
                        ) {
                            toggle(outcome, in: &standaloneIntake.outcomes)
                        }
                    }
                }

                }

                if !isSingleWorkout && standaloneIntake.outcomes.count > 1 {
                    Divider()
                    Picker(ATHLTHLocalization.choose(english: "Main priority", norwegian: "Viktigste mål"),
                           selection: $primaryPlanOutcome) {
                        Text(ATHLTHLocalization.choose(english: "Equal priority", norwegian: "Like viktige"))
                            .tag(ATHLTHAIProgramIntake.Outcome?.none)
                        ForEach(ATHLTHAIProgramIntake.Outcome.allCases.filter {
                            standaloneIntake.outcomes.contains($0)
                        }) { outcome in
                            Text(outcome.title).tag(Optional(outcome))
                        }
                    }
                    .tint(ATHLTHTrainDesign.bronze)
                    if let primaryPlanOutcome {
                        Text(ATHLTHLocalization.choose(english: "Secondary goals", norwegian: "Sekundærmål") + ": " +
                             standaloneIntake.outcomes.filter { $0 != primaryPlanOutcome }.map(\.title).sorted().joined(separator: " · "))
                            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                        Text(ATHLTHLocalization.choose(english: "Coach prioritizes your main goal. Supporting goals must not displace it.", norwegian: "Coach prioriterer hovedmålet. Sekundærmål skal ikke fortrenge det."))
                            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                }

                if standaloneIntake.outcomes.contains(.stronger) {
                    Divider()
                    Text(ATHLTHLocalization.choose(
                        english: "Which lift and weight are you aiming for?",
                        norwegian: "Hvilken øvelse og vekt vil du oppnå?"
                    ))
                    .font(.subheadline.bold())
                    TextField(ATHLTHLocalization.choose(
                        english: "Exercise, e.g. bench press",
                        norwegian: "Øvelse, f.eks. benkpress"
                    ), text: $standaloneIntake.targetExerciseName)
                    .textFieldStyle(.roundedBorder)
                    ATHLTHCoachNumberInput(
                        label: ATHLTHLocalization.choose(
                            english: "Target weight", norwegian: "Målvekt"
                        ),
                        unit: "kg",
                        value: $standaloneIntake.targetLiftKilograms,
                        range: 1...600,
                        step: 5
                    )
                }

                if standaloneIntake.hasStrengthSelection {
                    Divider()
                    Text(ATHLTHLocalization.choose(
                        english: "Muscle focus",
                        norwegian: "Muskelgrupper"))
                        .font(.subheadline.bold())
                    Text(ATHLTHLocalization.choose(
                        english: "Choose at least one, including full body if you do not want a narrower focus.",
                        norwegian: "Velg minst én. Velg hele kroppen dersom du ikke ønsker et smalere fokus."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                    if isSingleWorkout {
                        singleWorkoutMusclePicker
                    } else {
                    coachChoiceGrid {
                        ForEach(muscleGroupOptions, id: \.self) { muscle in
                            coachToggleOption(
                                localizedMuscleGroup(muscle),
                                selected: standaloneIntake.muscleGroups.contains(muscle)
                            ) {
                                if muscle == "Full body" {
                                    standaloneIntake.muscleGroups = standaloneIntake.muscleGroups.contains(muscle) ? [] : [muscle]
                                } else {
                                    standaloneIntake.muscleGroups.remove("Full body")
                                    toggle(muscle, in: &standaloneIntake.muscleGroups)
                                }
                            }
                        }
                    }
                    }
                    if !isSingleWorkout && !standaloneIntake.muscleGroups.isEmpty &&
                        !standaloneIntake.muscleGroups.contains("Full body") {
                        Divider()
                        Text(ATHLTHLocalization.choose(english: "How focused should your plan be?", norwegian: "Hvor målrettet skal planen være?"))
                            .font(.subheadline.bold())
                        VStack(spacing: 0) {
                            coachEditorialRow(ATHLTHLocalization.choose(english: "Only my goal", norwegian: "Kun målet mitt"),
                                detail: ATHLTHLocalization.choose(english: "Prioritize the selected muscles. No unrelated strength exercises just to fill time.", norwegian: "Prioriter valgte muskler. Ingen uvedkommende styrkeøvelser bare for å fylle tiden."),
                                icon: "scope", selected: !standaloneIntake.includesComplementaryTraining) {
                                standaloneIntake.includesComplementaryTraining = false
                            }
                            Divider().opacity(0.5)
                            coachEditorialRow(ATHLTHLocalization.choose(english: "Goal + complementary training", norwegian: "Målet + supplerende trening"),
                                detail: ATHLTHLocalization.choose(english: "Keep the goal first, with room for supporting work and balanced development.", norwegian: "Målet først, med rom for støttende øvelser og balansert utvikling."),
                                icon: "figure.mixed.cardio", selected: standaloneIntake.includesComplementaryTraining) {
                                standaloneIntake.includesComplementaryTraining = true
                            }
                        }
                        Text(ATHLTHLocalization.choose(english: "Your other explicitly selected activities are retained.", norwegian: "Andre treningsformer du selv har valgt, beholdes."))
                            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                    if isSingleWorkout {
                        Divider()
                        Text(ATHLTHLocalization.choose(english: "Workout format", norwegian: "Hvordan vil du trene?"))
                            .font(.subheadline.bold())
                        VStack(spacing: 0) {
                            coachEditorialRow(ATHLTHLocalization.choose(english: "Regular sets", norwegian: "Vanlige øvelser"),
                                detail: ATHLTHLocalization.choose(english: "One exercise at a time, with rest.", norwegian: "Én øvelse om gangen, med pauser."),
                                icon: "dumbbell", selected: standaloneIntake.method == .traditional) {
                                standaloneIntake.method = .traditional
                            }
                            Divider().opacity(0.5)
                            coachEditorialRow(ATHLTHLocalization.choose(english: "Open to other formats", norwegian: "Åpen for andre formater"),
                                detail: ATHLTHLocalization.choose(english: "Coach chooses the method for your goal.", norwegian: "Coach velger metoden som passer målet."),
                                icon: "sparkles", selected: standaloneIntake.method == nil) {
                                standaloneIntake.method = nil
                            }
                        }
                        Text(ATHLTHLocalization.choose(english: "Coach can choose circuits, supersets, EMOM or AMRAP when appropriate.", norwegian: "Coach kan velge sirkeltrening, supersett, EMOM eller AMRAP når det passer."))
                            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    } else if standaloneIntake.modeWeights[.strength] != nil {
                        Divider()
                        Picker(ATHLTHLocalization.choose(english: "Training method", norwegian: "Treningsmetode"),
                            selection: $standaloneIntake.method) {
                            Text(ATHLTHLocalization.choose(english: "Let Coach choose", norwegian: "La Coach velge")).tag(ATHLTHCoachChatWorkoutIntake.Method?.none)
                            ForEach(ATHLTHCoachChatWorkoutIntake.Method.allCases, id: \.self) { method in
                                Text(method.title).tag(Optional(method))
                            }
                        }
                        .tint(ATHLTHTrainDesign.bronze)
                        Text(ATHLTHLocalization.choose(english: "A preference, not a requirement. Coach considers your goal and experience.", norwegian: "Et ønske, ikke et krav. Coach vurderer hva som passer målet og erfaringen din."))
                            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                }

                if isSingleWorkout && (standaloneIntake.modeWeights[.running] != nil || standaloneIntake.modeWeights[.walking] != nil) {
                    Divider()
                    Text(ATHLTHLocalization.choose(english: "How do you want to train?", norwegian: "Hvordan vil du trene?"))
                        .font(.subheadline.weight(.semibold))
                    Text(ATHLTHLocalization.choose(english: "Coach adapts effort to your recent training.", norwegian: "Coach tilpasser belastningen til treningshistorikken din."))
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    VStack(spacing: 0) {
                        ForEach(ATHLTHUniversalCoachPolicy.EndurancePreference.choices(running: standaloneIntake.modeWeights[.running] != nil, outdoors: standaloneIntake.locations == [.outdoors])) { preference in
                            coachEditorialRow(preference.title, detail: enduranceDetail(preference),
                                icon: preference.symbol, selected: endurancePreference == preference) {
                                endurancePreference = preference
                            }
                            if preference != .intervals { Divider().opacity(0.5) }
                        }
                    }
                }

                if !goalStore.activeGoals.isEmpty {
                    Divider()
                    Text(ATHLTHLocalization.choose(
                        english: "Main goal (optional)",
                        norwegian: "Hovedmål (valgfritt)"))
                        .font(.subheadline.bold())
                    ForEach(goalStore.activeGoals) { goal in
                        Button {
                            if selectedGoalIDs.contains(goal.id) {
                                selectedGoalIDs.removeAll()
                            } else {
                                selectedGoalIDs = [goal.id]
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: selectedGoalIDs.contains(goal.id)
                                      ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                                Text(goal.title)
                                    .font(.subheadline)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack {
                    Text(ATHLTHLocalization.choose(
                        english: isSingleWorkout ? "Additional workout preferences (optional)" : "Additional preferences for this plan (optional)",
                        norwegian: isSingleWorkout ? "Ekstra ønsker for økten (valgfritt)" : "Ekstra ønsker for denne planen (valgfritt)"
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    Spacer()
                    if !savedProfileTrainingNotes.isEmpty {
                        Button(ATHLTHLocalization.choose(
                            english: "Use profile notes", norwegian: "Bruk profilnotater"
                        )) {
                            coachFocusNotes = ATHLTHCoachProfileNotesPolicy.coachContext(
                                profileNotes: savedProfileTrainingNotes, selectedByAthlete: true
                            )
                            preview = nil
                        }
                        .font(.caption.weight(.semibold))
                    }
                    if !coachFocusNotes.isEmpty {
                        Button(ATHLTHLocalization.choose(
                            english: "Clear", norwegian: "Fjern"
                        )) { coachFocusNotes = "" }
                        .font(.caption.weight(.semibold))
                    }
                }
                TextField(ATHLTHLocalization.choose(
                    english: isSingleWorkout ? "Other wishes for the workout (optional)" : "Other wishes for the plan (optional)",
                    norwegian: isSingleWorkout ? "Andre ønsker for økten (valgfritt)" : "Andre ønsker for planen (valgfritt)"),
                          text: $coachFocusNotes, axis: .vertical)
                    .lineLimit(2...5)
                    .textFieldStyle(.roundedBorder)
            }

            coachIntakeCard("chart.bar.fill", ATHLTHLocalization.choose(
                english: "Experience", norwegian: "Erfaringsnivå")) {
                if isSingleWorkout {
                    VStack(spacing: 0) {
                        ForEach(ATHLTHAIProgramIntake.Experience.allCases) { level in
                            coachEditorialRow(level.title, detail: experienceDetail(level),
                                icon: level == .beginner ? "figure.walk" : level == .regular ? "chart.bar" : "chart.line.uptrend.xyaxis",
                                selected: standaloneIntake.experience == level) {
                                standaloneIntake.experience = level
                            }
                            if level != .experienced { Divider().opacity(0.5) }
                        }
                    }
                } else {
                coachChoiceGrid {
                    ForEach(ATHLTHAIProgramIntake.Experience.allCases) { level in
                        coachToggleOption(
                            level.title,
                            selected: standaloneIntake.experience == level
                        ) {
                            standaloneIntake.experience = level
                        }
                    }
                }
                }
                if !isSingleWorkout {
                    Divider()
                    Toggle(ATHLTHLocalization.choose(
                        english: "Specify my current training frequency",
                        norwegian: "Oppgi hvor ofte jeg trener i dag"),
                           isOn: $confirmsCurrentWeeklySessions)
                        .tint(ATHLTHTrainDesign.bronze)
                    if confirmsCurrentWeeklySessions {
                        Stepper(ATHLTHLocalization.choose(
                            english: "\(currentSessionsPerWeek) sessions per week",
                            norwegian: "\(currentSessionsPerWeek) økter per uke"),
                                value: $currentSessionsPerWeek, in: 0...14)
                    }
                    Text(ATHLTHLocalization.choose(
                        english: "Include training outside ATHLTH. This helps Coach avoid a sudden increase.",
                        norwegian: "Ta med trening utenfor ATHLTH. Coach bruker dette til å unngå en brå økning."))
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    Divider()
                    coachEditorialRow(
                        ATHLTHLocalization.choose(english: "Balanced progression", norwegian: "Balansert progresjon"),
                        detail: ATHLTHLocalization.choose(english: "Adapt to my history and goals.", norwegian: "Tilpass til historikken og målene mine."),
                        icon: "chart.line.uptrend.xyaxis", selected: !planExtraRecovery) {
                            planExtraRecovery = false
                        }
                    coachEditorialRow(
                        ATHLTHLocalization.choose(english: "Extra room for recovery", norwegian: "Ekstra rom for restitusjon"),
                        detail: ATHLTHLocalization.choose(english: "Lower load for a return to training or a busy period.", norwegian: "Lavere belastning ved oppstart etter opphold eller en travel periode."),
                        icon: "leaf", selected: planExtraRecovery) {
                            planExtraRecovery = true
                        }
                    Divider()
                    Toggle(ATHLTHLocalization.choose(
                        english: "Use recent recovery measurements", norwegian: "Bruk ferske restitusjonsmålinger"),
                           isOn: $planUsesReadiness)
                        .tint(ATHLTHTrainDesign.bronze)
                    if planUsesReadiness {
                        Text(planFreshReadiness == nil
                            ? ATHLTHLocalization.choose(english: "Not enough recent measurements. No readiness adjustment will be inferred.", norwegian: "Ikke nok ferske målinger. Coach antar ikke restitusjonsnivå.")
                            : ATHLTHLocalization.choose(english: "Sleep, HRV and resting pulse are evaluated locally for the start of the plan only.", norwegian: "Søvn, HRV og hvilepuls vurderes lokalt ved oppstart av planen."))
                            .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                }
            }

            coachIntakeCard("calendar", ATHLTHLocalization.choose(
                english: isSingleWorkout ? "Time for your workout" : "Start, duration and training days",
                norwegian: isSingleWorkout ? "Tid til økten" : "Start, varighet og treningsdager")) {
                if isSingleWorkout, let date = singleWorkoutDate {
                    Label(date.formatted(.dateTime.weekday(.wide).day().month(.wide)), systemImage: "calendar")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                } else {
                DatePicker(ATHLTHLocalization.choose(
                    english: "Start date", norwegian: "Startdato"),
                           selection: $startDate,
                           in: Calendar.current.startOfDay(for: .now)...,
                           displayedComponents: .date)
                    .tint(ATHLTHTrainDesign.bronze)

                Toggle(ATHLTHLocalization.choose(english: "I have a target date", norwegian: "Jeg har en måldato"),
                       isOn: $planHasTargetDate)
                    .tint(ATHLTHTrainDesign.bronze)
                if planHasTargetDate {
                    DatePicker(ATHLTHLocalization.choose(english: "Target date", norwegian: "Måldato"),
                               selection: $planTargetDate,
                               in: startDate...(Calendar.current.date(byAdding: .day, value: 363, to: startDate) ?? startDate),
                               displayedComponents: .date)
                        .tint(ATHLTHTrainDesign.bronze)
                    Text(ATHLTHLocalization.choose(english: "The plan covers the weeks up to your target. Coach does not promise a specific result by that date.",
                        norwegian: "Planen dekker ukene frem til målet. Coach kan ikke garantere et bestemt resultat innen datoen."))
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                }

                HStack(alignment: .center, spacing: 9) {
                    Text(ATHLTHLocalization.choose(
                        english: "Plan duration", norwegian: "Planens varighet"))
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 6)
                    ATHLTHCoachNumberInput(
                        label: ATHLTHLocalization.choose(
                            english: "Plan duration", norwegian: "Planens varighet"),
                        unit: ATHLTHLocalization.choose(
                            english: "weeks", norwegian: "uker"),
                        value: $standaloneIntake.durationWeeks,
                        range: 1...52,
                        step: 1
                    )
                }

                .disabled(planHasTargetDate)
                .onChange(of: planHasTargetDate) { _, enabled in
                    if enabled { updateTargetDateDuration() }
                }
                .onChange(of: planTargetDate) { _, _ in updateTargetDateDuration() }
                .onChange(of: startDate) { _, _ in updateTargetDateDuration() }

                HStack {
                    Text(ATHLTHLocalization.choose(
                        english: "Days you can train",
                        norwegian: "Dager du kan trene"
                    ))
                    .font(.subheadline.bold())
                    Spacer(minLength: 8)
                    Button(ATHLTHLocalization.choose(
                        english: "All", norwegian: "Alle"
                    )) {
                        standaloneIntake.availableDays = Set(1...7)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .accessibilityIdentifier("athlth-coach-select-all-days")
                }
                HStack(spacing: 5) {
                    ForEach(1...7, id: \.self) { day in
                        Button {
                            toggleStandaloneDay(day)
                        } label: {
                            Text(coachShortWeekday(day))
                                .font(.caption.bold())
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                                .foregroundStyle(
                                    standaloneIntake.availableDays.contains(day)
                                        ? .white : ATHLTHTrainDesign.ink
                                )
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(
                                    standaloneIntake.availableDays.contains(day)
                                        ? ATHLTHTrainDesign.bronze
                                        : ATHLTHTrainDesign.canvas,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(
                            standaloneIntake.availableDays.contains(day)
                                ? .isSelected : []
                        )
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(ATHLTHLocalization.choose(
                        english: "Sessions per week", norwegian: "Antall økter per uke"
                    ))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    Spacer(minLength: 4)
                    Button {
                        standaloneIntake.coachChoosesFrequency = true
                        standaloneIntake.sessionsPerWeek = nil
                    } label: {
                        Text(ATHLTHLocalization.choose(
                            english: "Let ATHLTH Coach decide", norwegian: "La ATHLTH Coach bestemme"
                        ))
                        .underline(standaloneIntake.coachChoosesFrequency)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(
                        standaloneIntake.coachChoosesFrequency ? .isSelected : []
                    )
                    .accessibilityIdentifier("athlth-coach-weekly-auto")
                }

                if standaloneIntake.coachChoosesFrequency {
                    Text(ATHLTHLocalization.choose(
                        english: "Available days are options, not required workouts. Coach schedules recovery days.",
                        norwegian: "Tilgjengelige dager er muligheter, ikke krav om trening. Coach setter av hviledager."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                }

                // Keep all seven choices on one row, like the training-day selector.
                HStack(spacing: 5) {
                    ForEach(1...7, id: \.self) { count in
                        let selected = !standaloneIntake.coachChoosesFrequency &&
                            standaloneIntake.sessionsPerWeek == count
                        let enabled = standaloneIntake.availableDays.count >= count
                        Button {
                            standaloneIntake.coachChoosesFrequency = false
                            standaloneIntake.sessionsPerWeek = count
                        } label: {
                            Text("\(count)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(
                                    selected ? .white : ATHLTHTrainDesign.ink
                                )
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(
                                    selected ? ATHLTHTrainDesign.bronze :
                                        ATHLTHTrainDesign.canvas,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(!enabled)
                        .opacity(enabled ? 1 : 0.45)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("athlth-coach-weekly-count-\(count)")
                    }
                }

                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(ATHLTHLocalization.choose(
                        english: "Approximate time per session",
                        norwegian: "Omtrentlig tid per økt"
                    ))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    Button {
                        standaloneIntake.coachChoosesDuration = true
                        standaloneIntake.sessionDurationMinutes = nil
                    } label: {
                        Text(ATHLTHLocalization.choose(
                            english: "Let ATHLTH Coach decide", norwegian: "La ATHLTH Coach bestemme"
                        ))
                        .underline(standaloneIntake.coachChoosesDuration)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(
                        standaloneIntake.coachChoosesDuration ? .isSelected : []
                    )
                    .accessibilityIdentifier("athlth-coach-duration-auto")
                }

                if isSingleWorkout {
                    singleWorkoutDurationControl
                } else {
                coachChoiceGrid {
                    ForEach([20, 30, 45, 60, 75, 90], id: \.self) { minutes in
                        coachToggleOption(
                            "\(minutes) min",
                            selected: !standaloneIntake.coachChoosesDuration &&
                                standaloneIntake.sessionDurationMinutes == minutes
                        ) {
                            standaloneIntake.coachChoosesDuration = false
                            standaloneIntake.sessionDurationMinutes = minutes
                        }
                    }
                }

                // Preserve the existing +/- control for custom durations.
                if !standaloneIntake.coachChoosesDuration {
                    HStack(spacing: 8) {
                        Text(ATHLTHLocalization.choose(
                            english: "Custom minutes", norwegian: "Egendefinert tid"
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                        Spacer(minLength: 8)
                        ATHLTHCoachNumberInput(
                            label: ATHLTHLocalization.choose(
                                english: "Minutes per workout",
                                norwegian: "Minutter per økt"),
                            unit: "min",
                            value: $standaloneIntake.sessionDurationMinutes,
                            range: 10...180,
                            step: 5
                        )
                    }
                }
                }
            }

            coachIntakeCard("location.fill", ATHLTHLocalization.choose(
                english: "Where can you train?", norwegian: "Hvor kan du trene?")) {
                if isSingleWorkout {
                    VStack(spacing: 0) {
                        ForEach(ATHLTHAIProgramIntake.Location.allCases) { location in
                            coachEditorialRow(location.title, detail: locationDetail(location),
                                icon: location == .gym ? "dumbbell" : location == .home ? "house" : "tree",
                                selected: standaloneIntake.locations.contains(location)) {
                                toggleStandaloneLocation(location)
                            }
                            if location != .outdoors { Divider().opacity(0.5) }
                        }
                    }
                } else {
                coachChoiceGrid {
                    ForEach(ATHLTHAIProgramIntake.Location.allCases) { location in
                        coachToggleOption(
                            location.title,
                            selected: standaloneIntake.locations.contains(location)
                        ) {
                            toggleStandaloneLocation(location)
                        }
                    }
                }

                }
                if !isSingleWorkout && standaloneIntake.locations.contains(.gym) &&
                    standaloneIntake.locations.contains(.outdoors) {
                    Divider()
                    Text(ATHLTHLocalization.choose(
                        english: "Balance gym and outdoor training",
                        norwegian: "Fordel treningen mellom ute og gym"))
                        .font(.subheadline.bold())

                    if standaloneIntake.outdoorSharePercent == nil {
                        Button {
                            standaloneIntake.outdoorSharePercent = 50
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Set distribution",
                                norwegian: "Angi fordeling"),
                                  systemImage: "slider.horizontal.3")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                    } else {
                        let outdoorPercent = standaloneIntake.outdoorSharePercent ?? 50
                        HStack {
                            Text(ATHLTHLocalization.choose(
                                english: "Gym \(100 - outdoorPercent)%",
                                norwegian: "Gym \(100 - outdoorPercent)%"))
                            Spacer()
                            Text(ATHLTHLocalization.choose(
                                english: "Outdoors \(outdoorPercent)%",
                                norwegian: "Ute \(outdoorPercent)%"))
                        }
                        .font(.caption.bold())
                        Slider(
                            value: Binding(
                                get: {
                                    Double(standaloneIntake.outdoorSharePercent ?? 50)
                                },
                                set: {
                                    standaloneIntake.outdoorSharePercent = Int($0.rounded())
                                }
                            ),
                            in: 0...100,
                            step: 5
                        )
                        .tint(ATHLTHTrainDesign.bronze)
                        .accessibilityValue("\(outdoorPercent) " +
                            ATHLTHLocalization.choose(
                                english: "percent outdoors",
                                norwegian: "prosent utendørs"))
                    }
                }

                if !isSingleWorkout || standaloneIntake.locations.contains(.home) {
                Divider()
                Text(ATHLTHLocalization.choose(
                    english: isSingleWorkout ? "Equipment at home" : "Equipment you can use",
                    norwegian: isSingleWorkout ? "Utstyr du har hjemme" : "Utstyr du har tilgang til"))
                    .font(.subheadline.bold())
                Text(ATHLTHLocalization.choose(
                    english: isSingleWorkout ? "Choose equipment you actually have at home. Without a selection, Coach uses bodyweight." : "If neither list is filled, ATHLTH Coach assumes you have access to all standard equipment.",
                    norwegian: isSingleWorkout ? "Velg utstyret du faktisk har hjemme. Uten valg bruker Coach kroppsvekt." : "Hvis du ikke velger noe, antar ATHLTH Coach at du har tilgang til alt vanlig utstyr."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                if !standaloneIntake.equipment.isEmpty {
                    coachChoiceGrid {
                        ForEach(equipmentOptions.filter {
                            standaloneIntake.equipment.contains($0)
                        }, id: \.self) { equipment in
                            coachToggleOption(
                                localizedEquipment(equipment) + "  ×",
                                selected: false
                            ) {
                                standaloneIntake.equipment.remove(equipment)
                            }
                        }
                    }
                }
                Menu {
                    ForEach(equipmentOptions.filter {
                        !standaloneIntake.equipment.contains($0) &&
                        !standaloneIntake.unavailableEquipment.contains($0)
                    }, id: \.self) { equipment in
                        Button(localizedEquipment(equipment)) {
                            standaloneIntake.unavailableEquipment.remove(equipment)
                            standaloneIntake.equipment.insert(equipment)
                        }
                    }
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Add equipment", norwegian: "Legg til utstyr"
                    ), systemImage: "plus")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .frame(maxWidth: .infinity, minHeight: 44,
                               alignment: .leading)
                }
                }
                Divider()
                if isSingleWorkout {
                    DisclosureGroup(isExpanded: $showEquipmentExclusions) {
                        coachEquipmentExclusionMenu
                    } label: {
                        HStack {
                            Text(ATHLTHLocalization.choose(english: "Unavailable equipment", norwegian: "Utstyr du ikke har tilgjengelig"))
                                .font(.subheadline.weight(.semibold))
                            if !standaloneIntake.unavailableEquipment.isEmpty {
                                Text("\(standaloneIntake.unavailableEquipment.count)")
                                    .font(.caption.weight(.semibold)).foregroundStyle(ATHLTHTrainDesign.bronze)
                            }
                        }
                    }
                    .tint(ATHLTHTrainDesign.bronze)
                } else {
                Text(ATHLTHLocalization.choose(
                    english: "Equipment you cannot use",
                    norwegian: "Utstyr du ikke har tilgjengelig"
                ))
                .font(.subheadline.bold())
                if !standaloneIntake.unavailableEquipment.isEmpty {
                    coachChoiceGrid {
                        ForEach(equipmentOptions.filter {
                            standaloneIntake.unavailableEquipment.contains($0)
                        }, id: \.self) { equipment in
                            coachToggleOption(
                                localizedEquipment(equipment) + "  ×",
                                selected: true
                            ) {
                                standaloneIntake.unavailableEquipment.remove(equipment)
                            }
                        }
                    }
                }
                Menu {
                    ForEach(equipmentOptions.filter {
                        !standaloneIntake.unavailableEquipment.contains($0) &&
                        !standaloneIntake.equipment.contains($0)
                    }, id: \.self) { equipment in
                        Button(localizedEquipment(equipment)) {
                            standaloneIntake.equipment.remove(equipment)
                            standaloneIntake.unavailableEquipment.insert(equipment)
                        }
                    }
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Exclude equipment",
                        norwegian: "Legg til utilgjengelig utstyr"
                    ), systemImage: "minus.circle")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(maxWidth: .infinity, minHeight: 44,
                           alignment: .leading)
                }
                TextField(ATHLTHLocalization.choose(
                    english: "Other available equipment (optional)",
                    norwegian: "Annet tilgjengelig utstyr (valgfritt)"),
                          text: $standaloneIntake.otherEquipment, axis: .vertical)
                    .lineLimit(1...3)
                    .textFieldStyle(.roundedBorder)
                }
            }

            if isSingleWorkout {
                coachIntakeCard("figure.walk", ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming")) {
                    singleCoachWarmupChoices
                }
                coachIntakeCard("figure.cooldown", ATHLTHLocalization.choose(english: "Finish your workout", norwegian: "Avslutning av økten")) {
                    Text(ATHLTHLocalization.choose(english: "Would you like an extra cooldown or stretching?", norwegian: "Ønsker du nedjogging eller uttøying?"))
                        .font(.subheadline.weight(.medium))
                    HStack(spacing: 8) {
                        if standaloneIntake.modeWeights[.running] != nil {
                            singleCoachTile(ATHLTHLocalization.choose(english: "Cooldown jog", norwegian: "Nedjogging"),
                                icon: "figure.run", selected: includeCooldownJog) { includeCooldownJog.toggle() }
                        }
                        singleCoachTile(ATHLTHLocalization.choose(english: "Stretching", norwegian: "Uttøying"),
                            icon: "figure.cooldown", selected: includeStretching) { includeStretching.toggle() }
                    }
                    Text(ATHLTHLocalization.choose(english: "Coach adapts the ending to the workout and available time.", norwegian: "Coach tilpasser avslutningen til økten og tiden du har."))
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                }
            }

            coachIntakeCard("cross.case.fill", ATHLTHLocalization.choose(
                english: "Injuries and limitations",
                norwegian: "Skader og begrensninger")) {
                if isSingleWorkout {
                    DisclosureGroup(isExpanded: $showInjuryDetails) {
                        coachInjuryContent
                    } label: {
                        Text(ATHLTHLocalization.choose(english: "Add or edit limitations", norwegian: "Legg til eller endre begrensninger"))
                            .font(.subheadline.weight(.medium))
                    }
                    .tint(ATHLTHTrainDesign.bronze)
                } else {
                    coachInjuryContent
                }
            }

            if !standaloneIntake.validationIssues.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Label(
                        ATHLTHLocalization.format(
                            english: "%d required choices remain",
                            norwegian: "%d nødvendige valg gjenstår",
                            standaloneIntake.validationIssues.count
                        ),
                        systemImage: "info.circle"
                    )
                    .font(.subheadline.bold())

                    ForEach(standaloneIntake.validationIssues, id: \.self) { issue in
                        Text("• \(localizedMissingRequirement(issue))")
                            .font(.caption)
                            .foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    ATHLTHTrainDesign.paleGold.opacity(0.45),
                    in: RoundedRectangle(cornerRadius: 14)
                )
            }

            // Optional, simple preference immediately before generating.
            // Variations mean planned progression, not random extra workouts.
            if !isSingleWorkout {
            Toggle(isOn: $standaloneIntake.varyWeeks) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(
                        english: "Vary the weeks", norwegian: "Varier ukene"
                    ))
                    .font(.subheadline.weight(.semibold))
                    Text(ATHLTHLocalization.choose(
                        english: "Adapt workouts and load between weeks while keeping progression and recovery.",
                        norwegian: "La øktene og belastningen variere fra uke til uke, med god progresjon og restitusjon."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                }
            }
            .tint(ATHLTHTrainDesign.bronze)
            .accessibilityIdentifier("athlth-coach-vary-weeks")
            }
            if !isSingleWorkout && !standaloneIntake.outcomes.isEmpty {
                preflightGoalCard
                    .id("coach-goal-assessment")
            }
            if !isSingleWorkout {
                coachIntakeCard("chart.line.uptrend.xyaxis", ATHLTHLocalization.choose(
                    english: "Your training foundation", norwegian: "Ditt treningsgrunnlag")) {
                    planIntakeOverview
            if isSingleWorkout {
                singleCoachEvidenceHeader
            } else if let strengthSummary = coachStrengthSummary {
                VStack(alignment: .leading, spacing: 5) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "ATHLTH Coach understands your training",
                            norwegian: "ATHLTH Coach kjenner treningsgrunnlaget ditt"
                        ),
                        systemImage: "chart.line.uptrend.xyaxis"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainDesign.ink)

                    Text(strengthSummary)
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                    Text(ATHLTHLocalization.choose(
                        english: "Used locally with your Coach History permission. Nothing is scheduled until you approve.",
                        norwegian: "Brukes lokalt med ditt samtykke til Coach-historikk. Ingenting planlegges før du godkjenner."
                    ))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: 19))
            } else {
                Text(ATHLTHLocalization.choose(
                    english: "Training-history analysis is disabled until you enable ATHLTH Coach History. Your locally saved workouts remain unchanged.",
                    norwegian: "Analyse av treningshistorikk er deaktivert til du aktiverer ATHLTH Coach-historikk. Lokalt lagrede økter endres ikke."
                ))
                .font(.caption)
                .foregroundStyle(ATHLTHTrainDesign.secondary)
            }


                }
            }
        }
        .scrollTargetLayout()
    }

    private var planFreshReadiness: RecoveryReadinessSummary? {
        guard planUsesReadiness else { return nil }
        if isSingleWorkout, let date = singleWorkoutDate, !Calendar.current.isDateInToday(date) { return nil }
        return ATHLTHTrainRecoveryAdvisor.freshReadiness(health.recovery,
            sleepEnd: health.sleep.sleepEnd, hrvDate: health.heart.hrvDate,
            restingDate: health.heart.restingHeartRateDate)
    }

    private var planStartsWithRecovery: Bool {
        guard let readiness = planFreshReadiness,
              readiness.state == .recover || readiness.state == .takeItEasy else { return false }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()),
            to: calendar.startOfDay(for: startDate)).day ?? 99
        return (0...2).contains(days)
    }

    private func updateTargetDateDuration() {
        guard planHasTargetDate else { return }
        let calendar = Calendar.current
        let maxDate = calendar.date(byAdding: .day, value: 363, to: startDate) ?? startDate
        if planTargetDate < startDate { planTargetDate = startDate }
        if planTargetDate > maxDate { planTargetDate = maxDate }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: startDate),
            to: calendar.startOfDay(for: planTargetDate)).day ?? 0
        standaloneIntake.durationWeeks = max(1, min(52, (days + 7) / 7))
    }

    private var effectiveGoal: ATHLTHCoachGoalStrategy.Goal? {
        ATHLTHCoachGoalStrategy.goal(for: primaryPlanOutcome ??
            (standaloneIntake.outcomes.count == 1 ? standaloneIntake.outcomes.first : nil))
    }

    private var recommendedGoalMix: [ATHLTHCoachMode: Int] {
        ATHLTHCoachGoalStrategy.recommendedMix(standaloneIntake.sharedModeWeights, goal: effectiveGoal)
    }

    private var preflightGoalCard: some View {
        let original = standaloneIntake.sharedModeWeights
        let recommendation = recommendedGoalMix
        let main = effectiveGoal
        let days = standaloneIntake.sessionsPerWeek ?? 0
        let auto = standaloneIntake.coachChoosesFrequency
        return VStack(alignment: .leading, spacing: 10) {
            Label(ATHLTHLocalization.choose(english: "Coach's assessment", norwegian: "Coach sin vurdering"), systemImage: "sparkles")
                .font(.headline).foregroundStyle(ATHLTHTrainDesign.ink)
            if let main {
                if confirmsCurrentWeeklySessions && !auto && days > currentSessionsPerWeek + 1 {
                    Text(ATHLTHLocalization.choose(
                        english: "This is more frequent than your reported current routine. Consider a gradual start and review recovery before increasing.",
                        norwegian: "Dette er hyppigere enn treningsrutinen du har oppgitt. Vurder en gradvis oppstart og restitusjonen før du øker."))
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                }
                if [.hypertrophy, .strength].contains(main), !auto,
                   original.keys.allSatisfy({ [.strength, .circuit].contains($0) }),
                   let baseline = coachStrengthSnapshot, baseline.hasEvidence,
                   days > baseline.strengthSessionsLastSevenDays + 1 {
                    Text(ATHLTHLocalization.choose(
                        english: "Recent recorded strength frequency is lower than this plan. History may be incomplete; assess readiness before increasing the number of sessions.",
                        norwegian: "Nylig registrert styrkefrekvens er lavere enn i denne planen. Historikken kan være ufullstendig; vurder kapasitet før du øker antall økter."))
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                }
                Text(ATHLTHCoachGoalStrategy.principle(main))
                    .font(.subheadline).foregroundStyle(ATHLTHTrainDesign.secondary)
                if !original.isEmpty && !original.keys.contains(where: { ATHLTHCoachGoalStrategy.supports($0, goal: main) }) {
                    Text(ATHLTHLocalization.choose(english: "Your selected activities do not directly match the main goal. Consider adding a relevant activity before generation.", norwegian: "Valgte treningsformer treffer ikke hovedmålet direkte. Vurder å legge til en relevant treningsform før planen lages."))
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                }
                if [.hypertrophy, .strength].contains(main) && !auto && days == 1 {
                    Text(ATHLTHLocalization.choose(english: "One day can still help. Consider two days to distribute working sets if your schedule and recovery allow.", norwegian: "Én dag kan fortsatt gi fremgang. Vurder to dager for å fordele arbeidssettene dersom hverdagen og restitusjonen tillater det."))
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    if standaloneIntake.availableDays.count >= 2 {
                        Button(ATHLTHLocalization.choose(english: "Use two training days", norwegian: "Velg to treningsdager")) {
                            standaloneIntake.sessionsPerWeek = 2
                        }.buttonStyle(.bordered).tint(ATHLTHTrainDesign.bronze)
                    }
                }
                if [.hypertrophy, .strength].contains(main) && !standaloneIntake.coachChoosesDuration,
                   let minutes = standaloneIntake.sessionDurationMinutes, minutes < 25 {
                    Text(ATHLTHLocalization.choose(english: "A short time limit may constrain relevant working sets and rest. Consider 30 minutes if it suits you; shorter sessions are still valid.", norwegian: "En kort tidsramme kan begrense relevante arbeidssett og pauser. Vurder 30 minutter om det passer; kortere økter er fortsatt gyldige."))
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    Button(ATHLTHLocalization.choose(english: "Set time limit to 30 min", norwegian: "Sett tidsramme til 30 min")) {
                        standaloneIntake.sessionDurationMinutes = 30
                    }.buttonStyle(.bordered).tint(ATHLTHTrainDesign.bronze)
                }
            } else {
                Text(ATHLTHLocalization.choose(english: "Choose a main priority if you want Coach to emphasize one goal. Equal priority is also possible.", norwegian: "Velg et hovedmål dersom Coach skal prioritere ett mål. Like viktige mål er også mulig."))
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
            if original != recommendation {
                Divider()
                Text(ATHLTHLocalization.choose(english: "Suggested activity balance", norwegian: "Anbefalt treningsbalanse"))
                    .font(.subheadline.weight(.semibold))
                ForEach(ATHLTHCoachMode.allCases.filter { original[$0] != nil }) { mode in
                    HStack {
                        Text(mode.title)
                        Spacer()
                        Text("\(original[mode, default: 0]) % → \(recommendation[mode, default: 0]) %").monospacedDigit()
                    }.font(.caption)
                }
                Button(ATHLTHLocalization.choose(english: "Use suggested balance", norwegian: "Bruk anbefalt fordeling")) {
                    standaloneIntake.modeWeights = recommendation
                }.buttonStyle(.borderedProminent).tint(ATHLTHTrainDesign.bronze)
            }
            Text(ATHLTHLocalization.choose(english: "Optional recommendations. Keep your choices if they suit your life. Your plan is not changed automatically.", norwegian: "Valgfrie anbefalinger. Behold valgene dine hvis de passer hverdagen. Planen endres ikke automatisk."))
                .font(.caption2).foregroundStyle(ATHLTHTrainDesign.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 20))
    }

    // Suggestions reflect the actual draft, never silently change the
    // athlete's available days, time ceiling or activity mix.
    private func planGoalAdvice(_ draft: AIProgramDraft) -> [String] {
        guard !isSingleWorkout else { return [] }
        let target = standaloneIntake.muscleGroups.subtracting(["Full body"])
        let priority = primaryPlanOutcome.map { Set([$0]) } ?? standaloneIntake.outcomes
        let hypertrophy = priority.contains(.buildMuscle)
        let specific = !target.isEmpty && !standaloneIntake.muscleGroups.contains("Full body")
        let ceiling = standaloneIntake.coachChoosesDuration ? nil : standaloneIntake.sessionDurationMinutes
        let weeks = draft.weeks
        let workouts = weeks.flatMap(\.days).flatMap(\.sessions)
        var advice: [String] = []
        if let goal = effectiveGoal { advice.append(ATHLTHCoachGoalStrategy.principle(goal)) }
        if let ceiling, !workouts.isEmpty {
            let known = workouts.compactMap(\.durationMinutes)
            if known.count == workouts.count && known.allSatisfy({ $0 <= ceiling }) {
                advice.append(ATHLTHLocalization.choose(
                    english: "Your \(ceiling)-minute limit is respected. Shorter sessions are intentional when the goal does not require more work.",
                    norwegian: "Tidsrammen på \(ceiling) minutter respekteres. Kortere økter kan være riktige når målet ikke krever mer arbeid."))
            }
        }
        if hypertrophy && specific {
            // Count comparable main working sets once per selected target,
            // not once for every matching catalog tag. Do not count warm-up.
            for group in target.sorted() {
                let perWeek = weeks.map { week in
                    week.days.flatMap(\.sessions).compactMap(\.authoredWorkout).reduce(0) { sum, workout in
                        sum + ATHLTHUniversalCoachPolicy.directGoalSets(workout.resolvedWorkoutBlocks, muscle: group)
                    }
                }
                let highest = perWeek.max() ?? 0
                let name = localizedMuscleGroup(group)
                let targetSessions = weeks.map { week in
                    week.days.flatMap(\.sessions).compactMap(\.authoredWorkout).filter {
                        ATHLTHUniversalCoachPolicy.directGoalSets($0.resolvedWorkoutBlocks, muscle: group) > 0
                    }.count
                }.max() ?? 0
                if highest == 0 {
                    advice.append(ATHLTHLocalization.choose(
                        english: "\(name): no comparable conventional direct sets could be counted. Review exercise targets and timed formats before approval.",
                        norwegian: "\(name): ingen sammenlignbare vanlige direkte arbeidssett kunne telles. Kontroller øvelsesmål og eventuelle tidsbaserte formater før godkjenning."))
                } else if highest < 10 {
                    if targetSessions == 1 && standaloneIntake.availableDays.count > 1 {
                        advice.append(ATHLTHLocalization.choose(
                            english: "\(name): consider distributing relevant work over two training days rather than adding many sets to one session.",
                            norwegian: "\(name): vurder å fordele relevant arbeid over to treningsdager fremfor å legge mange sett til én økt."))
                    }
                    advice.append(ATHLTHLocalization.choose(
                        english: "\(name): up to \(highest) comparable direct sets/week in this draft. If recovery and experience support it, consider gradually increasing relevant sets. More days or a longer time limit may help distribute the work if time is the constraint.",
                        norwegian: "\(name): opptil \(highest) sammenlignbare direkte arbeidssett per uke i dette forslaget. Dersom erfaring og restitusjon tilsier det, vurder gradvis mer relevant treningsmengde. Flere dager eller mer tid kan hjelpe hvis tidsrammen er begrensningen."))
                } else if highest >= 18 {
                    advice.append(ATHLTHLocalization.choose(
                        english: "\(name): the draft already includes substantial direct volume. More sets or longer sessions are not automatically better; assess recovery and progress.",
                        norwegian: "\(name): planen har allerede betydelig direkte treningsmengde. Flere sett eller lengre økter er ikke automatisk bedre. Vurder restitusjon og fremgang."))
                }
            }
            if !standaloneIntake.includesComplementaryTraining {
                advice.append(ATHLTHLocalization.choose(
                    english: "This is a specialization plan, not whole-body training. You can opt into complementary work for broader health and strength without replacing the main goal.",
                    norwegian: "Dette er en spesialiseringsplan, ikke helkroppstrening. Du kan velge supplerende trening for bredere helse og styrke uten å erstatte hovedmålet."))
            }
        }
        if advice.isEmpty {
            advice.append(ATHLTHLocalization.choose(
                english: "Review the proposed progression and your available time. Change the constraints only if you want to; Coach never adds training days without approval.",
                norwegian: "Vurder foreslått progresjon og tiden du har. Endre rammene bare hvis du ønsker det. Coach legger ikke til treningsdager uten godkjenning."))
        }
        return advice
    }

    private var planIntakeOverview: some View {
        let missing = standaloneIntake.validationIssues.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ATHLTHMarkShape(strokeScale: 0.74)
                    .fill(ATHLTHTrainDesign.bronze)
                    .frame(width: 40, height: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(english: "Your personal foundation", norwegian: "Ditt personlige treningsgrunnlag"))
                        .font(.headline)
                    Text(ATHLTHLocalization.choose(english: "Goals · Capacity · Everyday life", norwegian: "Mål · Kapasitet · Hverdag"))
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                }
                Spacer(minLength: 0)
            }
            Divider()
            HStack(spacing: 8) {
                planIntakeMetric(standaloneIntake.durationWeeks.map { "\($0)" } ?? "–",
                    label: ATHLTHLocalization.choose(english: "Weeks", norwegian: "Uker"))
                planIntakeMetric(standaloneIntake.coachChoosesFrequency ? "Auto" : standaloneIntake.sessionsPerWeek.map { "\($0)" } ?? "–",
                    label: ATHLTHLocalization.choose(english: "Sessions/week", norwegian: "Økter/uke"))
                planIntakeMetric(standaloneIntake.coachChoosesDuration ? "Auto" : standaloneIntake.sessionDurationMinutes.map { "\($0)" } ?? "–",
                    label: ATHLTHLocalization.choose(english: "Minutes", norwegian: "Minutter"))
            }
            Text(missing == 0
                ? ATHLTHLocalization.choose(english: "Ready to create your proposal", norwegian: "Klar til å lage planforslag")
                : ATHLTHLocalization.choose(english: "\(missing) choices remaining", norwegian: "\(missing) valg gjenstår"))
                .font(.caption.weight(.medium)).foregroundStyle(ATHLTHTrainDesign.bronze)
            Divider()
            Label(ATHLTHIntelligenceEngine.isLocalAvailable
                ? ATHLTHLocalization.choose(english: "Apple Intelligence + ATHLTH Coach", norwegian: "Apple Intelligence + ATHLTH Coach")
                : ATHLTHLocalization.choose(english: "ATHLTH planning engine · local", norwegian: "ATHLTH planmotor · lokalt"),
                systemImage: "checkmark.shield")
                .font(.caption.weight(.medium)).foregroundStyle(ATHLTHTrainDesign.ink)
            Text(ATHLTHLocalization.choose(
                english: "Reviewed training principles and permitted history. Coach validates the proposal locally even when Apple Intelligence is unavailable.",
                norwegian: "Gjennomgåtte treningsprinsipper og historikk med samtykke. Coach kontrollerer forslaget lokalt også når Apple Intelligence ikke er tilgjengelig."))
                .font(.caption2).foregroundStyle(ATHLTHTrainDesign.secondary)
        }
        .padding(16)
        .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 22))
    }

    private func planIntakeMetric(_ value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.title2.weight(.semibold).monospacedDigit())
                .foregroundStyle(ATHLTHTrainDesign.ink)
            Text(label).font(.caption2).foregroundStyle(ATHLTHTrainDesign.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var planIntakeFooter: some View {
        VStack(spacing: 6) {
            Button {
                applyStandaloneIntakeToRequest()
                Task { await generatePreview() }
            } label: {
                Label(ATHLTHLocalization.choose(english: "Create my training plan", norwegian: "Lag treningsplanen min"),
                      systemImage: "sparkles")
                    .font(.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(ATHLTHTrainDesign.bronze, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .disabled(!canGenerate)
            .opacity(canGenerate ? 1 : 0.5)
            cloudBuilderButton
            Text(ATHLTHLocalization.choose(english: "Review every workout before saving.", norwegian: "Se gjennom alle øktene før du godkjenner."))
                .font(.caption2).foregroundStyle(ATHLTHTrainDesign.secondary)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.regularMaterial)
    }

    private var coachInjuryContent: some View {
        VStack(alignment: .leading, spacing: 10) {
                ATHLTHCoachInjuryEntriesView(
                    intake: $standaloneIntake,
                    areas: injuryAreaOptions,
                    areaTitle: { localizedInjuryArea($0) }
                )

                if standaloneIntake.injuryStatus == .considerations {
                    Divider()
                    HStack {
                        Text(ATHLTHLocalization.choose(
                            english: "Your saved profile notes — edit for this plan",
                            norwegian: "Notater fra profilen – rediger for denne planen"
                        ))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                        Spacer()
                        if !standaloneIntake.injuryNotes.isEmpty {
                            Button(ATHLTHLocalization.choose(
                                english: "Clear", norwegian: "Fjern"
                            )) {
                                standaloneIntake.injuryNotes = ""
                                standaloneIntake.healthSharingAuthorized = false
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                    TextField(ATHLTHLocalization.choose(
                        english: "Describe pain, diagnosis or movements to avoid",
                        norwegian: "Beskriv smerte, diagnose eller bevegelser som må unngås"),
                              text: $standaloneIntake.injuryNotes, axis: .vertical)
                        .lineLimit(2...5)
                        .textFieldStyle(.roundedBorder)
                    if !savedProfileInjuryNotes.isEmpty {
                        Button {
                            standaloneIntake.injuryNotes = savedProfileInjuryNotes
                            // Restoring private notes never grants permission
                            // to send them to the AI provider.
                            standaloneIntake.healthSharingAuthorized = false
                        } label: {
                            Label(ATHLTHLocalization.choose(
                                english: "Use limitations from training profile",
                                norwegian: "Bruk treningshensyn fra profilen"
                            ), systemImage: "square.and.arrow.down")
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderless)
                        .accessibilityHint(ATHLTHLocalization.choose(
                            english: "Restores your private notes for this draft. Sharing with ATHLTH Coach remains off.",
                            norwegian: "Henter private notater til denne planen. Deling med ATHLTH Coach forblir av."
                        ))
                    }

                    Text(ATHLTHLocalization.choose(
                        english: "Exercises you cannot perform (one per line)",
                        norwegian: "Øvelser eller bevegelser du ikke kan utføre (én per linje)"))
                        .font(.subheadline.bold())
                    TextField(ATHLTHLocalization.choose(
                        english: "E.g. squats, running, jumping",
                        norwegian: "F.eks. knebøy, løping, hopping"),
                        text: $standaloneIntake.excludedMovements, axis: .vertical)
                        .lineLimit(2...5)
                        .textFieldStyle(.roundedBorder)
                    Text(ATHLTHLocalization.choose(
                        english: "ATHLTH Coach will exclude these exercises. Your plan is also checked before it can be saved.",
                        norwegian: "ATHLTH Coach skal utelukke disse øvelsene. Planen kontrolleres også før den kan lagres."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)

                    Toggle(isOn: $standaloneIntake.healthSharingAuthorized) {
                        Text(ATHLTHLocalization.choose(
                            english: "I consent to ATHLTH Coach using injury details and excluded exercises on this device for this plan",
                            norwegian: "Jeg samtykker til at ATHLTH Coach bruker skadeopplysninger og øvelser jeg ikke kan utføre lokalt på enheten for denne planen"))
                            .font(.subheadline)
                    }
                    .tint(ATHLTHTrainDesign.bronze)

                    Text(ATHLTHLocalization.choose(
                        english: "Sharing is optional and off by default. Without consent, ATHLTH Coach cannot tailor a plan to undisclosed injuries. ATHLTH Coach cannot guarantee medical safety; review your plan before training.",
                        norwegian: "Deling er frivillig og av som standard. Uten samtykke kan ATHLTH Coach ikke tilpasse planen til skader som ikke er delt. ATHLTH Coach kan ikke garantere medisinsk sikkerhet – gjennomgå planen før trening."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                }

        }
    }

    private var coachEquipmentExclusionMenu: some View {
        VStack(alignment: .leading, spacing: 8) {
            Menu {
                ForEach(equipmentOptions.filter { $0 != "Bodyweight / no equipment" }, id: \.self) { equipment in
                    Button {
                        if standaloneIntake.unavailableEquipment.contains(equipment) {
                            standaloneIntake.unavailableEquipment.remove(equipment)
                        } else {
                            standaloneIntake.equipment.remove(equipment)
                            standaloneIntake.unavailableEquipment.insert(equipment)
                        }
                    } label: {
                        Label(localizedEquipment(equipment), systemImage: standaloneIntake.unavailableEquipment.contains(equipment) ? "checkmark.circle.fill" : "circle")
                    }
                }
            } label: {
                Label(ATHLTHLocalization.choose(english: "Select unavailable equipment", norwegian: "Velg utilgjengelig utstyr"), systemImage: "chevron.down")
                    .font(.subheadline).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            if !standaloneIntake.unavailableEquipment.isEmpty {
                Text(standaloneIntake.unavailableEquipment.sorted().map { localizedEquipment($0) }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
        }
    }

    private func singleCoachTile(_ title: String, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                Text(title).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(ATHLTHTrainDesign.bronze) }
            }
            .foregroundStyle(ATHLTHTrainDesign.ink)
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(selected ? ATHLTHTrainDesign.paleGold.opacity(0.65) : ATHLTHTrainDesign.canvas, in: RoundedRectangle(cornerRadius: 13))
            .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(ATHLTHTrainDesign.bronze.opacity(selected ? 0.55 : 0.12), lineWidth: 0.8) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var availableSingleWorkoutOutcomes: [ATHLTHAIProgramIntake.Outcome] {
        if standaloneIntake.modeWeights[.strength] != nil {
            return [.stronger, .buildMuscle, .betterFitness, .endurance, .weightManagement, .mobility, .wellbeing]
        }
        if standaloneIntake.modeWeights[.running] != nil || standaloneIntake.modeWeights[.walking] != nil {
            return [.betterFitness, .endurance, .weightManagement, .wellbeing]
        }
        return []
    }

    private var singleWorkoutOutcomes: some View {
        VStack(spacing: 0) {
            ForEach(availableSingleWorkoutOutcomes) { outcome in
                coachEditorialRow(outcome == .stronger ? ATHLTHLocalization.choose(english: "Increase strength", norwegian: "Øke styrken") : outcome.title,
                    detail: outcomeDetail(outcome), icon: outcomeIcon(outcome),
                    selected: standaloneIntake.outcomes.contains(outcome), multiple: true) {
                    toggle(outcome, in: &standaloneIntake.outcomes)
                }
                if outcome != availableSingleWorkoutOutcomes.last { Divider().opacity(0.45) }
            }
        }
    }

    private func coachEditorialRow(_ title: String, detail: String, icon: String,
        selected: Bool, multiple: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 13) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(width: 35, height: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHTrainDesign.ink)
                    Text(detail).font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                Image(systemName: selected ? (multiple ? "checkmark.circle.fill" : "largecircle.fill.circle") : "circle")
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(selected ? ATHLTHTrainDesign.bronze : ATHLTHTrainDesign.secondary.opacity(0.45))
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 5)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func outcomeIcon(_ outcome: ATHLTHAIProgramIntake.Outcome) -> String {
        switch outcome {
        case .stronger: return "dumbbell"
        case .buildMuscle: return "figure.strengthtraining.traditional"
        case .betterFitness: return "heart"
        case .endurance: return "figure.run"
        case .weightManagement: return "scalemass"
        case .mobility: return "figure.cooldown"
        case .wellbeing: return "sun.max"
        }
    }

    private func outcomeDetail(_ outcome: ATHLTHAIProgramIntake.Outcome) -> String {
        switch outcome {
        case .stronger: return ATHLTHLocalization.choose(english: "Strength and controlled progression", norwegian: "Styrke og kontrollert progresjon")
        case .buildMuscle: return ATHLTHLocalization.choose(english: "Muscle growth and quality working sets", norwegian: "Muskelvekst og gode arbeidssett")
        case .betterFitness: return ATHLTHLocalization.choose(english: "General fitness and capacity", norwegian: "Bedre fysisk kapasitet")
        case .endurance: return ATHLTHLocalization.choose(english: "Sustain effort over time", norwegian: "Holde innsatsen over tid")
        case .weightManagement: return ATHLTHLocalization.choose(english: "Activity you can sustain", norwegian: "Aktivitet du kan opprettholde")
        case .mobility: return ATHLTHLocalization.choose(english: "Comfortable range of motion", norwegian: "God og kontrollert bevegelighet")
        case .wellbeing: return ATHLTHLocalization.choose(english: "Energy and enjoyment", norwegian: "Energi og treningsglede")
        }
    }

    private func experienceDetail(_ level: ATHLTHAIProgramIntake.Experience) -> String {
        switch level {
        case .beginner: return ATHLTHLocalization.choose(english: "Learning technique and building a routine", norwegian: "Bygger rutine og lærer teknikk")
        case .regular: return ATHLTHLocalization.choose(english: "Comfortable with regular training", norwegian: "Vant til regelmessig trening")
        case .experienced: return ATHLTHLocalization.choose(english: "Familiar with structured training", norwegian: "Vant til strukturert trening")
        }
    }

    private func locationDetail(_ location: ATHLTHAIProgramIntake.Location) -> String {
        switch location {
        case .gym: return ATHLTHLocalization.choose(english: "Gym equipment and machines", norwegian: "Apparater og frivekter")
        case .home: return ATHLTHLocalization.choose(english: "Use the equipment you have", norwegian: "Bruk utstyret du har")
        case .outdoors: return ATHLTHLocalization.choose(english: "Train in the open air", norwegian: "Trening i friluft")
        }
    }

    private func enduranceDetail(_ preference: ATHLTHUniversalCoachPolicy.EndurancePreference) -> String {
        switch preference {
        case .automatic: return ATHLTHLocalization.choose(english: "Adapted to recent training and goals", norwegian: "Tilpasset treningsgrunnlag og mål")
        case .easy: return ATHLTHLocalization.choose(english: "Comfortable, light effort", norwegian: "Lett og komfortabel innsats")
        case .steady: return ATHLTHLocalization.choose(english: "Controlled, continuous effort", norwegian: "Jevn, kontrollert innsats")
        case .threshold: return ATHLTHLocalization.choose(english: "Controlled sustained efforts, if recent training supports them", norwegian: "Kontrollerte lengre drag dersom treningsgrunnlaget tilsier det")
        case .hills: return ATHLTHLocalization.choose(english: "Controlled efforts on a familiar gentle hill", norwegian: "Kontrollerte drag i en kjent, slak bakke")
        case .longEasy: return ATHLTHLocalization.choose(english: "Easy effort within familiar duration", norwegian: "Rolig innsats innenfor kjent varighet")
        case .intervals: return ATHLTHLocalization.choose(english: "Alternate effort and recovery", norwegian: "Veksle mellom drag og aktiv pause")
        }
    }

    private var singleWorkoutMusclePicker: some View {
        let chosen = standaloneIntake.muscleGroups
        return VStack(alignment: .leading, spacing: 9) {
            coachEditorialRow(localizedMuscleGroup("Full body"),
                detail: ATHLTHLocalization.choose(english: "Balanced training across major muscle groups", norwegian: "Balansert trening av de store muskelgruppene"),
                icon: "figure.strengthtraining.functional", selected: chosen.contains("Full body")) {
                standaloneIntake.muscleGroups = chosen.contains("Full body") ? [] : ["Full body"]
            }
            Divider().opacity(0.5)
            coachChoiceGrid {
                ForEach(muscleGroupOptions.filter { $0 != "Full body" }, id: \.self) { muscle in
                    Button {
                        standaloneIntake.muscleGroups.remove("Full body")
                        toggle(muscle, in: &standaloneIntake.muscleGroups)
                    } label: {
                        HStack(spacing: 5) {
                            Text(localizedMuscleGroup(muscle)).font(.subheadline.weight(.medium))
                            if chosen.contains(muscle) {
                                Image(systemName: "checkmark").font(.caption2.weight(.bold))
                            }
                        }
                        .foregroundStyle(chosen.contains(muscle) ? ATHLTHTrainDesign.bronze : ATHLTHTrainDesign.ink)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(chosen.contains(muscle) ? ATHLTHTrainDesign.paleGold.opacity(0.7) : Color.clear, in: Capsule())
                        .overlay { Capsule().strokeBorder(ATHLTHTrainDesign.bronze.opacity(chosen.contains(muscle) ? 0.55 : 0.18), lineWidth: 0.8) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen.contains(muscle) ? .isSelected : [])
                }
            }
        }
    }

    private var singleCoachEvidenceHeader: some View {
        DisclosureGroup(isExpanded: $showCoachHistoryDetails) {
            VStack(alignment: .leading, spacing: 8) {
                if let strengthSummary = coachStrengthSummary {
                    Text(strengthSummary)
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                } else {
                    Text(ATHLTHLocalization.choose(
                        english: "History is not available here. Coach uses your confirmed answers and reviewed training principles.",
                        norwegian: "Historikk er ikke tilgjengelig her. Coach bruker valgene dine og gjennomgåtte treningsprinsipper."))
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                }
                Text(ATHLTHLocalization.choose(english: "Evidence version", norwegian: "Faggrunnlag") + " · " + ATHLTHUniversalCoachPolicy.evidenceVersion)
                    .font(.caption2.weight(.medium)).foregroundStyle(ATHLTHTrainDesign.bronze)
                ForEach(ATHLTHUniversalCoachPolicy.evidenceSources, id: \.id) { source in
                    if let url = URL(string: source.url) {
                        Link(destination: url) {
                            HStack {
                                Text(source.reference).font(.caption)
                                Spacer(minLength: 4)
                                Image(systemName: "arrow.up.right").font(.caption2)
                            }
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                            .frame(minHeight: 35)
                        }
                    }
                }
                Text(ATHLTHLocalization.choose(
                    english: "General training evidence, not individual medical advice. Nothing is scheduled before approval.",
                    norwegian: "Generell treningsforskning, ikke individuell medisinsk rådgivning. Ingenting planlegges før godkjenning."))
                    .font(.caption2).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
            .padding(.top, 8)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").font(.title3).foregroundStyle(ATHLTHTrainDesign.bronze)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(english: "Your Coach foundation", norwegian: "Ditt Coach-grunnlag"))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHTrainDesign.ink)
                    Text(ATHLTHLocalization.choose(english: "Training context and research", norwegian: "Treningsgrunnlag og faglige kilder"))
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                }
            }
        }
        .tint(ATHLTHTrainDesign.bronze)
        .padding(14)
        .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 17))
    }

    private var singleWorkoutDurationControl: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(standaloneIntake.coachChoosesDuration
                    ? ATHLTHLocalization.choose(english: "Flexible", norwegian: "Fleksibel")
                    : standaloneIntake.sessionDurationMinutes.map { "\($0)" } ?? "–")
                    .font(.system(size: 36, weight: .semibold, design: .serif))
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                    .monospacedDigit()
                if !standaloneIntake.coachChoosesDuration {
                    Text("min").font(.subheadline).foregroundStyle(ATHLTHTrainDesign.secondary)
                }
                Spacer()
                Image(systemName: "clock").font(.title2.weight(.light)).foregroundStyle(ATHLTHTrainDesign.bronze)
            }
            Slider(value: Binding(
                get: { Double(standaloneIntake.sessionDurationMinutes ?? 45) },
                set: { value in
                    standaloneIntake.coachChoosesDuration = false
                    standaloneIntake.sessionDurationMinutes = Int(value.rounded())
                }), in: 10...180, step: 5)
                .tint(ATHLTHTrainDesign.bronze)
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Workout duration", norwegian: "Øktens varighet"))
                .accessibilityValue("\(standaloneIntake.sessionDurationMinutes ?? 45) min")
            HStack {
                ForEach([20, 30, 45, 60, 90], id: \.self) { minutes in
                    Button {
                        standaloneIntake.coachChoosesDuration = false
                        standaloneIntake.sessionDurationMinutes = minutes
                    } label: {
                        Text("\(minutes)").font(.caption.weight(.semibold))
                            .foregroundStyle(standaloneIntake.sessionDurationMinutes == minutes ? ATHLTHTrainDesign.bronze : ATHLTHTrainDesign.secondary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .overlay(alignment: .bottom) {
                                if standaloneIntake.sessionDurationMinutes == minutes {
                                    Capsule().fill(ATHLTHTrainDesign.bronze).frame(width: 20, height: 2)
                                }
                            }
                    }.buttonStyle(.plain)
                    .accessibilityLabel("\(minutes) min")
                    .accessibilityAddTraits(standaloneIntake.sessionDurationMinutes == minutes ? .isSelected : [])
                }
            }
        }
    }

    private var standaloneActivityPicker: some View {
        let primary: [ATHLTHCoachMode] = [.strength, .running, .walking, .cycling, .mobility, .circuit]
        let weights = ATHLTHCoachModeAllocation.normalized(standaloneIntake.modeWeights)
        let ordered = ATHLTHCoachMode.allCases.filter { weights[$0] != nil }
        let visible: [ATHLTHCoachMode] = isSingleWorkout ? ATHLTHAIProgramIntake.singleWorkoutActivityChoices :
            (standaloneShowsAllModes ? ATHLTHCoachMode.allCases :
            primary + ordered.filter { !primary.contains($0) })
        let colors: [Color] = [ATHLTHTrainDesign.bronze, Color(red: 0.70, green: 0.59, blue: 0.40),
            Color(red: 0.83, green: 0.77, blue: 0.65), Color(red: 0.49, green: 0.45, blue: 0.39)]
        return VStack(alignment: .leading, spacing: 10) {
            Text(ATHLTHLocalization.choose(english: isSingleWorkout ? "Choose the main activity for this workout." : "Choose one or more activities for your plan.",
                norwegian: isSingleWorkout ? "Velg hovedaktiviteten for denne økten." : "Velg én eller flere treningsformer for planen."))
                .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            if isSingleWorkout {
                HStack(spacing: 8) {
                    ForEach(visible) { mode in
                        let chosen = weights[mode] != nil
                        Button {
                            standaloneIntake.selectMode(mode, singleWorkout: true)
                            standaloneIntake.outcomes.formIntersection(Set(availableSingleWorkoutOutcomes))
                            if !standaloneIntake.outcomes.contains(.stronger) {
                                standaloneIntake.targetExerciseName = ""
                                standaloneIntake.targetLiftKilograms = nil
                            }
                            endurancePreference = .automatic
                            if mode != .running { includeCooldownJog = false }
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: mode.symbol).font(.system(size: 23, weight: .medium))
                                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                                Text(mode == .walking ? ATHLTHLocalization.choose(english: "Walk", norwegian: "Gå") : mode.title)
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHTrainDesign.ink)
                                    .lineLimit(1).minimumScaleFactor(0.75)
                            }
                            .frame(maxWidth: .infinity, minHeight: 72)
                            .background(chosen ? ATHLTHTrainDesign.paleGold.opacity(0.65) : ATHLTHTrainDesign.canvas, in: RoundedRectangle(cornerRadius: 15))
                            .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(ATHLTHTrainDesign.bronze.opacity(chosen ? 0.7 : 0.15), lineWidth: 0.8) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
            } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) {
                ForEach(visible) { mode in
                    let chosen = weights[mode] != nil
                    Button {
                        standaloneIntake.selectMode(mode, singleWorkout: isSingleWorkout)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: mode.symbol).foregroundStyle(ATHLTHTrainDesign.bronze)
                            Text(mode.title).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 2)
                            if chosen { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(ATHLTHTrainDesign.bronze) }
                        }
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                        .padding(10)
                        .frame(minHeight: 48)
                        .background(chosen ? ATHLTHTrainDesign.paleGold.opacity(0.65) : ATHLTHTrainDesign.canvas, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            }
            if !isSingleWorkout {
            Button {
                standaloneShowsAllModes.toggle()
            } label: {
                Label(standaloneShowsAllModes
                      ? ATHLTHLocalization.choose(english: "Show fewer", norwegian: "Vis færre")
                      : ATHLTHLocalization.choose(english: "All activities", norwegian: "Alle treningsformer"),
                      systemImage: standaloneShowsAllModes ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain).foregroundStyle(ATHLTHTrainDesign.bronze)
            }
            if !isSingleWorkout && ordered.count > 1 {
                Divider()
                HStack {
                    Text(ATHLTHLocalization.choose(english: "Training balance", norwegian: "Treningsbalanse")).font(.headline)
                    Spacer()
                    Button(ATHLTHLocalization.choose(english: "Equal", norwegian: "Lik fordeling")) {
                        standaloneIntake.modeWeights = ATHLTHCoachModeAllocation.normalized(Dictionary(uniqueKeysWithValues: ordered.map { ($0, 1) }))
                    }.font(.caption.weight(.medium)).tint(ATHLTHTrainDesign.bronze)
                }
                GeometryReader { proxy in
                    HStack(spacing: 2) {
                        ForEach(Array(ordered.enumerated()), id: \.element) { pair in
                            colors[pair.offset % colors.count].frame(width: max(0, proxy.size.width - CGFloat(ordered.count - 1) * 2) * CGFloat(weights[pair.element, default: 0]) / 100)
                        }
                    }.clipShape(Capsule())
                }.frame(height: 10).accessibilityHidden(true)
                let numberOfSessions = (standaloneIntake.durationWeeks ?? 0) * (standaloneIntake.coachChoosesFrequency ? 0 : (standaloneIntake.sessionsPerWeek ?? 0))
                let estimatedCounts = ATHLTHCoachModeAllocation.targets(weights: weights, total: numberOfSessions)
                ForEach(Array(ordered.enumerated()), id: \.element) { pair in
                    let mode = pair.element
                    let percent = weights[mode, default: 0]
                    HStack(spacing: 8) {
                        Circle().fill(colors[pair.offset % colors.count]).frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(mode.title).font(.subheadline.weight(.semibold))
                            if numberOfSessions > 0 {
                                Text(ATHLTHLocalization.choose(english: "About \(estimatedCounts[mode, default: 0]) sessions",
                                    norwegian: "Ca. \(estimatedCounts[mode, default: 0]) økter"))
                                    .font(.caption2).foregroundStyle(ATHLTHTrainDesign.secondary)
                            }
                        }
                        Spacer(minLength: 4)
                        Button {
                            standaloneIntake.modeWeights = ATHLTHCoachModeAllocation.setting(mode, percent: percent - 5, in: weights)
                        } label: { Image(systemName: "minus").font(.subheadline.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .background(ATHLTHPlanDesign.selectedSurface, in: Circle()) }
                        .accessibilityLabel(ATHLTHLocalization.choose(english: "Decrease " + mode.title, norwegian: "Reduser " + mode.title))
                        .disabled(percent <= 5)
                        Text("\(percent) %").font(.subheadline.monospacedDigit().weight(.semibold)).frame(minWidth: 46)
                        Button {
                            standaloneIntake.modeWeights = ATHLTHCoachModeAllocation.setting(mode, percent: percent + 5, in: weights)
                        } label: { Image(systemName: "plus").font(.subheadline.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .background(ATHLTHPlanDesign.selectedSurface, in: Circle()) }
                        .accessibilityLabel(ATHLTHLocalization.choose(english: "Increase " + mode.title, norwegian: "Øk " + mode.title))
                        .disabled(percent >= 100 - (ordered.count - 1) * 5)
                    }.buttonStyle(.borderless).tint(ATHLTHTrainDesign.bronze)
                }
                Text(ATHLTHLocalization.choose(english: "Adjust in 5% steps. The plan rounds to whole workouts.", norwegian: "Juster i trinn på 5 %. Fordelingen avrundes til hele økter."))
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
            if weights[.hiit] != nil {
                Toggle(ATHLTHLocalization.choose(english: "I have access to a stationary bike", norwegian: "Jeg har tilgang til ergometersykkel"), isOn: $standaloneBikeConfirmed)
                    .tint(ATHLTHTrainDesign.bronze)
            }
        }
    }

    private func coachChoiceGrid<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        ATHLTHCoachChipLayout(spacing: 7, rowSpacing: 8) {
            content()
        }
    }

    private func coachToggleOption(
        _ title: String,
        selected: Bool,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        ATHLTHCoachSelectChip(
            title: title, selected: selected, enabled: enabled, action: action
        )
    }


    private func toggleStandaloneDay(_ day: Int) {
        if standaloneIntake.availableDays.contains(day) {
            standaloneIntake.availableDays.remove(day)
        } else {
            standaloneIntake.availableDays.insert(day)
        }
        if let count = standaloneIntake.sessionsPerWeek,
           count > standaloneIntake.availableDays.count {
            standaloneIntake.sessionsPerWeek = nil
        }
    }

    private func toggleStandaloneLocation(
        _ location: ATHLTHAIProgramIntake.Location
    ) {
        if isSingleWorkout {
            if location != .gym { singleTrainingPlace = nil; singleGymEquipment = [] }
            standaloneIntake.selectSingleWorkoutLocation(location)
        } else {
            toggle(location, in: &standaloneIntake.locations)
        }
        if !(standaloneIntake.locations.contains(.gym) &&
             standaloneIntake.locations.contains(.outdoors)) {
            standaloneIntake.outdoorSharePercent = nil
        }
    }


    private func toggle<Value: Hashable>(
        _ value: Value,
        in selection: inout Set<Value>
    ) {
        if selection.contains(value) {
            selection.remove(value)
        } else {
            selection.insert(value)
        }
    }

    private func applyStandaloneIntakeToRequest() {
        if !isSingleWorkout { updateTargetDateDuration() }
        if isSingleWorkout, let date = singleWorkoutDate {
            startDate = Calendar.current.startOfDay(for: date)
            standaloneIntake.restrictToSingleWorkout(on: date)
        }
        guard standaloneIntake.isComplete,
              let focus = standaloneIntake.resolvedTrainingFocus,
              let durationWeeks = standaloneIntake.durationWeeks
        else { return }

        // The server uses the available-day count as a ceiling when the
        // athlete delegates frequency. Time is a reference only when Coach
        // is explicitly allowed to vary it between workouts.
        let requestedSessions = standaloneIntake.coachChoosesFrequency
            ? standaloneIntake.availableDays.count
            : (standaloneIntake.sessionsPerWeek ?? 3)
        let requestedMinutes = standaloneIntake.coachChoosesDuration
            ? 60 : (standaloneIntake.sessionDurationMinutes ?? 60)

        trainingFocus = focus
        weekCount = durationWeeks
        timelineMode = .weeks
        sessionsPerWeek = requestedSessions
        aiChoosesFrequency = standaloneIntake.coachChoosesFrequency
        availableDays = standaloneIntake.availableDays
        sessionDurationMinutes = requestedMinutes
        experience = standaloneIntake.experience?.rawValue ?? ""
        gymAccess = standaloneIntake.locations.map(\.title).sorted().joined(separator: ", ")
        homeEquipment = standaloneIntake.equipment
        otherEquipment = standaloneIntake.otherEquipment
        limitations = standaloneIntake.injuryNotes
        shareLimitationsWithAI =
            standaloneIntake.injuryStatus == .considerations &&
            standaloneIntake.healthSharingAuthorized
    }

    private func localizedMissingRequirement(_ issue: String) -> String {
        switch issue {
        case "trainingTypes":
            return ATHLTHLocalization.choose(english: "Choose what you want to train", norwegian: "Velg hva du ønsker å trene")
        case "outcomes":
            return ATHLTHLocalization.choose(english: "Choose what you want to achieve", norwegian: "Velg hva du ønsker å oppnå")
        case "targetExerciseName":
            return ATHLTHLocalization.choose(
                english: "Enter the exercise for your lift target",
                norwegian: "Skriv inn øvelsen for løftemålet"
            )
        case "targetLiftKilograms":
            return ATHLTHLocalization.choose(
                english: "Choose a weight target in kilograms",
                norwegian: "Velg målvekt i kilo"
            )
        case "muscleGroups":
            return ATHLTHLocalization.choose(english: "Choose muscle focus", norwegian: "Velg muskelgrupper")
        case "experience":
            return ATHLTHLocalization.choose(english: "Choose experience level", norwegian: "Velg erfaringsnivå")
        case "durationWeeks":
            return ATHLTHLocalization.choose(english: "Choose plan duration", norwegian: "Velg planens varighet")
        case "sessionsPerWeek":
            return ATHLTHLocalization.choose(english: "Choose sessions per week", norwegian: "Velg antall økter per uke")
        case "availableDays", "availableDayCount":
            return ATHLTHLocalization.choose(english: "Choose enough available training days", norwegian: "Velg nok tilgjengelige treningsdager")
        case "sessionDurationMinutes":
            return ATHLTHLocalization.choose(english: "Choose time per session", norwegian: "Velg tid per økt")
        case "locations":
            return ATHLTHLocalization.choose(english: "Choose training location", norwegian: "Velg treningssted")
        case "locationBalance":
            return ATHLTHLocalization.choose(english: "Set the gym/outdoor balance", norwegian: "Angi fordeling mellom ute og gym")
        case "equipment":
            return ATHLTHLocalization.choose(english: "Choose available equipment or bodyweight", norwegian: "Velg tilgjengelig utstyr eller kroppsvekt")
        case "injuryStatus":
            return ATHLTHLocalization.choose(english: "Confirm injury status", norwegian: "Bekreft skadestatus")
        case "injuryEntries":
            return ATHLTHLocalization.choose(
                english: "Complete each injury and its training limitation",
                norwegian: "Velg område og tilstand for hver skade")
        case "injuryAreas":
            return ATHLTHLocalization.choose(english: "Choose affected areas", norwegian: "Velg berørte områder")
        case "injurySeverity":
            return ATHLTHLocalization.choose(english: "Choose injury severity", norwegian: "Velg hvor alvorlig skaden er")
        case "injuryRestriction":
            return ATHLTHLocalization.choose(english: "Choose the required restriction", norwegian: "Velg nødvendig treningshensyn")
        case "healthSharingAuthorized":
            return ATHLTHLocalization.choose(english: "Confirm sharing of injury details", norwegian: "Bekreft deling av skadeopplysninger")
        default:
            return ATHLTHLocalization.choose(english: "Complete the remaining choice", norwegian: "Fullfør gjenstående valg")
        }
    }

    private func localizedMuscleGroup(_ value: String) -> String {
        switch value {
        case "Full body": return ATHLTHLocalization.choose(english: value, norwegian: "Hele kroppen")
        case "Legs": return ATHLTHLocalization.choose(english: value, norwegian: "Bein")
        case "Glutes": return ATHLTHLocalization.choose(english: value, norwegian: "Sete")
        case "Chest": return ATHLTHLocalization.choose(english: value, norwegian: "Bryst")
        case "Back": return ATHLTHLocalization.choose(english: value, norwegian: "Rygg")
        case "Shoulders": return ATHLTHLocalization.choose(english: value, norwegian: "Skuldre")
        case "Arms": return ATHLTHLocalization.choose(english: value, norwegian: "Armer")
        case "Biceps": return ATHLTHLocalization.choose(english: value, norwegian: "Biceps")
        case "Triceps": return ATHLTHLocalization.choose(english: value, norwegian: "Triceps")
        case "Core": return ATHLTHLocalization.choose(english: value, norwegian: "Kjerne")
        default: return value
        }
    }

    private func localizedEquipment(_ value: String) -> String {
        switch value {
        case "Bodyweight / no equipment":
            return ATHLTHLocalization.choose(english: value, norwegian: "Kroppsvekt / uten utstyr")
        case "Dumbbells": return ATHLTHLocalization.choose(english: value, norwegian: "Manualer")
        case "Kettlebells": return ATHLTHLocalization.choose(english: value, norwegian: "Kettlebells")
        case "Resistance bands": return ATHLTHLocalization.choose(english: value, norwegian: "Strikker")
        case "Barbell & plates": return ATHLTHLocalization.choose(english: value, norwegian: "Vektstang og skiver")
        case "Bench": return ATHLTHLocalization.choose(english: value, norwegian: "Benk")
        case "Squat rack": return ATHLTHLocalization.choose(english: value, norwegian: "Knebøystativ")
        case "Pull-up bar": return ATHLTHLocalization.choose(english: value, norwegian: "Pull-up-stang")
        case "Treadmill": return ATHLTHLocalization.choose(english: value, norwegian: "Tredemølle")
        case "Exercise bike": return ATHLTHLocalization.choose(english: value, norwegian: "Spinningsykkel")
        default: return value
        }
    }

    private func localizedInjuryArea(_ value: String) -> String {
        switch value {
        case "Knees": return ATHLTHLocalization.choose(english: value, norwegian: "Knær")
        case "Feet / ankles": return ATHLTHLocalization.choose(english: value, norwegian: "Føtter / ankler")
        case "Hips": return ATHLTHLocalization.choose(english: value, norwegian: "Hofter")
        case "Back": return ATHLTHLocalization.choose(english: value, norwegian: "Rygg")
        case "Shoulders": return ATHLTHLocalization.choose(english: value, norwegian: "Skuldre")
        case "Elbows": return ATHLTHLocalization.choose(english: value, norwegian: "Albuer")
        case "Wrists / hands": return ATHLTHLocalization.choose(english: value, norwegian: "Håndledd / hender")
        case "Neck": return ATHLTHLocalization.choose(english: value, norwegian: "Nakke")
        case "Other": return ATHLTHLocalization.choose(english: value, norwegian: "Annet")
        default: return value
        }
    }

    private func coachIntakeCard<Content: View>(
        _ icon: String, _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if isSingleWorkout {
                planSectionHeading(icon, title, summary: nil, expanded: nil)
                content()
            } else {
                let expanded = expandedPlanSections.contains(icon)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if expanded { expandedPlanSections.remove(icon) }
                        else { expandedPlanSections.insert(icon) }
                    }
                } label: {
                    planSectionHeading(icon, title, summary: planSectionSummary(icon), expanded: expanded)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isHeader)
                .accessibilityValue(expanded
                    ? ATHLTHLocalization.choose(english: "Expanded", norwegian: "Åpen")
                    : ATHLTHLocalization.choose(english: "Collapsed", norwegian: "Lukket"))
                if expanded {
                    Divider().overlay(ATHLTHPlanDesign.outline.opacity(0.35))
                    content()
                }
            }
        }
        .padding(isSingleWorkout ? 19 : 17)
        .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 23))
        .overlay {
            RoundedRectangle(cornerRadius: 23)
                .strokeBorder(ATHLTHPlanDesign.outline.opacity(0.65), lineWidth: 0.7)
        }
        .shadow(color: ATHLTHTrainDesign.bronze.opacity(0.045), radius: 8, y: 3)
        .id(icon)
    }

    private func planSectionHeading(_ icon: String, _ title: String, summary: String?, expanded: Bool?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(width: 44, height: 44)
                .background(ATHLTHTrainDesign.paleGold.opacity(0.75), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(.headline, design: .default).weight(.semibold))
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                if let summary {
                    Text(summary).font(.caption)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            if let expanded {
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(width: 30, height: 30)
                    .background(ATHLTHTrainDesign.paleGold.opacity(0.45), in: Circle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func planSectionSummary(_ icon: String) -> String {
        let choose = ATHLTHLocalization.choose(english: "Choose your preferences", norwegian: "Tilpass valgene dine")
        switch icon {
        case "figure.mixed.cardio":
            let weights = standaloneIntake.sharedModeWeights
            let names = weights.keys.sorted { $0.title < $1.title }.map {
                weights.count > 1 ? "\($0.title) \(weights[$0, default: 0]) %" : $0.title
            }
            return names.isEmpty ? choose : names.joined(separator: " · ")
        case "chart.line.uptrend.xyaxis":
            return ATHLTHLocalization.choose(english: "History, privacy and quality checks", norwegian: "Historikk, personvern og kvalitetssikring")
        case "chart.bar.fill":
            let summary = [standaloneIntake.experience?.title,
                    planExtraRecovery ? ATHLTHLocalization.choose(english: "Extra recovery", norwegian: "Ekstra restitusjon") : nil,
                    confirmsCurrentWeeklySessions ? "\(currentSessionsPerWeek) " + ATHLTHLocalization.choose(english: "sessions/week", norwegian: "økter/uke") : nil]
                .compactMap { $0 }.joined(separator: " · ")
            return summary.isEmpty ? choose : summary
        case "calendar":
            let summary = [standaloneIntake.durationWeeks.map { "\($0) " + ATHLTHLocalization.choose(english: "weeks", norwegian: "uker") },
                    standaloneIntake.coachChoosesFrequency ? ATHLTHLocalization.choose(english: "Coach chooses frequency", norwegian: "Coach velger frekvens") :
                        standaloneIntake.sessionsPerWeek.map { "\($0) " + ATHLTHLocalization.choose(english: "sessions/week", norwegian: "økter/uke") }]
                .compactMap { $0 }.joined(separator: " · ")
            return summary.isEmpty ? choose : summary
        case "location.fill":
            let names = standaloneIntake.locations.map(\.title).sorted()
            return names.isEmpty ? choose : names.joined(separator: " · ")
        case "cross.case.fill":
            return standaloneIntake.injuryStatus?.title ?? ATHLTHLocalization.choose(english: "Optional · Private", norwegian: "Valgfritt · Privat")
        default:
            return choose
        }
    }


    private var seededPlanSummary: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(ATHLTHLocalization.choose(
                    english: "YOUR CHOSEN PLAN", norwegian: "DIN VALGTE PLAN"
                ))
                .font(.caption2.weight(.bold))
                .tracking(1.5)
                .foregroundStyle(ATHLTHTheme.mutedText)
                Spacer()
                Button(ATHLTHLocalization.choose(
                    english: "Change setup", norwegian: "Endre oppsett"
                )) {
                    dismiss()
                }
                .font(.caption.weight(.semibold))
            }

            Text(seed?.preferredTitle ?? "")
                .font(.title2.weight(.bold))
            HStack(spacing: 8) {
                coachChip("\(resolvedWeeks) " + ATHLTHLocalization.choose(
                    english: "weeks", norwegian: "uker"
                ))
                coachChip("\(sessionsPerWeek) " + ATHLTHLocalization.choose(
                    english: "sessions/week", norwegian: "økter/uke"
                ))
                // Session lengths can differ; the optional time budget is configured below.
            }

            Text(ATHLTHLocalization.choose(
                english: "ATHLTH Coach respects your goal, dates and available days. Set optional experience, equipment and time preferences below. Nothing is saved until you approve.",
                norwegian: "ATHLTH Coach tar hensyn til målet, datoene og dagene dine. Du kan legge til erfaring, utstyr og ønsket tidsramme nedenfor. Ingenting lagres før du godkjenner."
            ))
            .font(.subheadline)
            .foregroundStyle(.secondary)

            if !availableDays.isEmpty {
                Text(availableDays.sorted().map { day in
                    coachShortWeekday(day)
                }.joined(separator: " · "))
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.accentDeep)
            }
            if let locked = seed?.structuredWorkoutsByDay, !locked.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "Your detailed sessions are protected",
                            norwegian: "Dine detaljerte økter blir bevart"
                        ), systemImage: "lock.shield.fill"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    ForEach(locked.keys.sorted(), id: \.self) { day in
                        if let workout = locked[day] {
                            Text("\(day). \(workout.title) · \(workout.blocks.count) " +
                                 ATHLTHLocalization.choose(
                                    english: "blocks", norwegian: "blokker"
                                 ))
                            .font(.caption)
                        }
                    }
                    Text(ATHLTHLocalization.choose(
                        english: "AI only fills the rest. These sessions are retained exactly when you approve the final plan.",
                        norwegian: "AI fyller bare resten. Disse øktene beholdes når du godkjenner planen."
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(ATHLTHTheme.accentSoft.opacity(0.6),
                            in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding(18)
        .background(.white.opacity(0.88),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    /// Optional intake, shown only for AI started from the plan wizard.
    /// Unlike the old mandatory wizard profile, these answers are requested
    /// only when the athlete explicitly selects AI. Sensitive limitations
    /// are never submitted without the separate consent in generateCard.
    private var seededCoachFineTuning: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: "slider.horizontal.3")
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ATHLTHLocalization.choose(
                        english: "Fine-tune your AI proposal",
                        norwegian: "Tilpass AI-forslaget"
                    ))
                    .font(.system(size: 16, weight: .medium, design: .serif))
                    Text(ATHLTHLocalization.choose(
                        english: "Optional – your goals and training days are already set.",
                        norwegian: "Valgfritt – mål og treningsdager er allerede valgt."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                }
            }

            Picker(ATHLTHLocalization.choose(
                english: "Experience", norwegian: "Treningsnivå"
            ), selection: $experience) {
                Text(ATHLTHLocalization.choose(
                    english: "Not specified", norwegian: "Ikke angitt"
                )).tag("")
                Text(ATHLTHLocalization.choose(
                    english: "Beginner", norwegian: "Nybegynner"
                )).tag("Beginner")
                Text(ATHLTHLocalization.choose(
                    english: "Intermediate", norwegian: "Mosjonist"
                )).tag("Intermediate")
                Text(ATHLTHLocalization.choose(
                    english: "Experienced", norwegian: "Erfaren"
                )).tag("Experienced")
            }
            .tint(ATHLTHTrainDesign.bronze)

            Picker(ATHLTHLocalization.choose(
                english: "Where do you train?", norwegian: "Hvor trener du?"
            ), selection: $gymAccess) {
                Text(ATHLTHLocalization.choose(
                    english: "Not specified", norwegian: "Ikke angitt"
                )).tag("")
                Text(ATHLTHLocalization.choose(
                    english: "Gym access", norwegian: "Treningssenter"
                )).tag("Yes")
                Text(ATHLTHLocalization.choose(
                    english: "Home or outdoors", norwegian: "Hjemme eller utendørs"
                )).tag("No")
            }
            .tint(ATHLTHTrainDesign.bronze)

            HStack(spacing: 10) {
                Text(ATHLTHLocalization.choose(
                    english: "Suggested time per session",
                    norwegian: "Ønsket tid per økt"
                ))
                .font(.subheadline)
                .foregroundStyle(ATHLTHTrainDesign.ink)
                Spacer(minLength: 0)
                Menu {
                    ForEach([20, 30, 40, 45, 60, 75, 90, 120], id: \.self) { minutes in
                        Button("\(minutes) min") {
                            sessionDurationMinutes = minutes
                        }
                    }
                } label: {
                    Text("\(sessionDurationMinutes) min")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                }
            }

            DisclosureGroup(
                ATHLTHLocalization.choose(
                    english: "Equipment and other considerations",
                    norwegian: "Utstyr og andre hensyn"
                )
            ) {
                VStack(alignment: .leading, spacing: 10) {
                    TextField(ATHLTHLocalization.choose(
                        english: "Available equipment, e.g. dumbbells",
                        norwegian: "Tilgjengelig utstyr, f.eks. manualer"
                    ), text: $otherEquipment, axis: .vertical)
                    .lineLimit(1...3)
                    .textFieldStyle(.roundedBorder)

                    TextField(ATHLTHLocalization.choose(
                        english: "Movements to avoid (optional)",
                        norwegian: "Bevegelser du vil unngå (valgfritt)"
                    ), text: $limitations, axis: .vertical)
                    .lineLimit(1...3)
                    .textFieldStyle(.roundedBorder)

                    Text(ATHLTHLocalization.choose(
                        english: "Health-related notes are shared only if you separately consent below.",
                        norwegian: "Helseopplysninger deles bare dersom du samtykker nedenfor."
                    ))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                }
                .padding(.top, 9)
            }
            .tint(ATHLTHTrainDesign.bronze)
        }
        .padding(16)
        .background(.white.opacity(0.93), in: RoundedRectangle(cornerRadius: 19))
    }

    private var coachHero: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [
                    Color(red: 0.97, green: 0.93, blue: 0.84),
                    Color(red: 0.88, green: 0.92, blue: 0.82),
                    Color(red: 0.75, green: 0.84, blue: 0.70)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(Color.white.opacity(0.34))
                .frame(width: 180, height: 180)
                .offset(x: 190, y: -65)
                .blur(radius: 2)

            VStack(alignment: .leading, spacing: 10) {
                Text("YOUR COACH")
                    .font(.caption2.weight(.bold))
                    .tracking(3)
                    .foregroundStyle(
                        ATHLTHTheme.primaryText.opacity(0.58)
                    )

                Text(
                    showingQuestions
                        ? ATHLTHLocalization.choose(english: "Build around\nyour life.", norwegian: "Bygg rundt\nlivet ditt.")
                        : ATHLTHLocalization.choose(english: "Your plan,\nmade personal.", norwegian: "Planen din,\nlaget for deg.")
                )
                .font(
                    .system(
                        size: 36,
                        weight: .bold,
                        design: .serif
                    )
                )
                .foregroundStyle(ATHLTHTheme.primaryText)
                .lineSpacing(-3)

                Text(
                    showingQuestions
                        ? ATHLTHLocalization.choose(english: "Tell ATHLTH what matters. We’ll combine it with your goals, schedule and training profile.", norwegian: "Fortell hva som er viktig for deg. Vi kombinerer det med målene, timeplanen og treningsprofilen din.")
                        : ATHLTHLocalization.choose(english: "Review the inputs that shape your adaptive training plan before ATHLTH Coach builds it.", norwegian: "Se over valgene som former planen før ATHLTH Coach bygger den.")
                )
                .font(.subheadline)
                .foregroundStyle(
                    ATHLTHTheme.primaryText.opacity(0.70)
                )
                .frame(maxWidth: 310, alignment: .leading)
            }
            .padding(22)
        }
        .frame(height: 250)
        .clipShape(
            RoundedRectangle(
                cornerRadius: 30,
                style: .continuous
            )
        )
        .overlay(alignment: .topTrailing) {
            Image(systemName: "figure.run")
                .font(.system(size: 88, weight: .ultraLight))
                .foregroundStyle(
                    ATHLTHTheme.primaryText.opacity(0.12)
                )
                .padding(24)
        }
        .shadow(
            color: Color.black.opacity(0.08),
            radius: 18,
            y: 8
        )
    }

    private var coachSummary: some View {
        coachCard {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "sparkles")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .frame(width: 42, height: 42)
                    .background(
                        ATHLTHTheme.champagneSoft,
                        in: Circle()
                    )

                VStack(alignment: .leading, spacing: 8) {
                    Text("Your training profile")
                        .font(.headline)

                    HStack(spacing: 7) {
                        coachChip(experience)
                        coachChip(trainingFocus.title)
                        coachChip(
                            gymAccess == "Yes"
                                ? ATHLTHLocalization.choose(english: "Gym access", norwegian: "Tilgang til treningssenter")
                                : "Home / outdoors"
                        )
                    }

                    Button("Edit coach answers") {
                        showingQuestions = true
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                }
            }
        }
    }

    private var preferencesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            coachSectionHeading(
                eyebrow: "PLAN DETAILS",
                title: ATHLTHLocalization.choose(english: "How should training fit?", norwegian: "Hvordan skal treningen passe inn?")
            )

            coachCard {
                if mode == .generate {
                    Toggle(isOn: $aiChoosesFrequency) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(ATHLTHLocalization.choose(
                                english: "Let AI suggest workout frequency",
                                norwegian: "La AI foreslå antall økter"
                            ))
                            .font(.subheadline.weight(.semibold))
                            Text(ATHLTHLocalization.choose(
                                english: "ATHLTH Coach chooses a reasonable number of workouts based on your current level, goals and available days. Review everything before saving.",
                                norwegian: "ATHLTH Coach foreslår antall økter ut fra nivå, mål og tilgjengelige dager. Du kontrollerer alt før lagring."
                            ))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }
                    .tint(ATHLTHTheme.accentDeep)
                    .onChange(of: aiChoosesFrequency) { _, _ in preview = nil }
                    Divider()
                }

                if aiChoosesFrequency && mode == .generate {
                    Label(
                        ATHLTHLocalization.choose(
                            english: "At most \(availableDays.count) workouts per week, only on your available days.",
                            norwegian: "Maks \(availableDays.count) økter per uke, kun på valgte dager."
                        ),
                        systemImage: "calendar.badge.clock"
                    )
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                } else {
                    Stepper(
                        ATHLTHLocalization.choose(
                            english: "\(sessionsPerWeek) workouts per week",
                            norwegian: "\(sessionsPerWeek) økter per uke"
                        ),
                        value: $sessionsPerWeek,
                        in: 1...max(availableDays.count, 1)
                    )
                    .onChange(of: sessionsPerWeek) { _, _ in preview = nil }
                }

                Divider()

                Stepper(
                    ATHLTHLocalization.choose(english: "About \(sessionDurationMinutes) min per session", norwegian: "Omtrent \(sessionDurationMinutes) min per økt"),
                    value: $sessionDurationMinutes,
                    in: 20...180,
                    step: 5
                )
                .onChange(of: sessionDurationMinutes) { _, _ in
                    preview = nil
                }

                Divider()

                TextField(
                    ATHLTHLocalization.choose(english: "Any other preferences? Preferred split, race details…", norwegian: "Andre ønsker? Oppdeling av øktene, detaljer om løpet …"),
                    text: $userNotes,
                    axis: .vertical
                )
                .lineLimit(3...7)
                .onChange(of: userNotes) { _, _ in
                    preview = nil
                }
            }
        }
    }

    private var generateCard: some View {
        coachCard {
            Button {
                Task { await generatePreview() }
            } label: {
                HStack {
                    Spacer()
                    if isGenerating {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "sparkles")
                    }
                    Text(
                        isGenerating
                            ? ATHLTHLocalization.choose(english: "Building your plan…", norwegian: "Bygger planen din…")
                            : mode.actionTitle
                    )
                    .font(.headline)
                    Spacer()
                }
                .frame(height: 54)
                .foregroundStyle(.white)
                .background(
                    ATHLTHTheme.accentDeep,
                    in: RoundedRectangle(
                        cornerRadius: 17,
                        style: .continuous
                    )
                )
            }
            .buttonStyle(.plain)
            .disabled(!canGenerate)
            if !limitations.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Toggle(isOn: $shareLimitationsWithAI) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(ATHLTHLocalization.choose(
                            english: "Share training limitations with AI",
                            norwegian: "Del treningshensyn med AI"
                        ))
                        .font(.subheadline.weight(.semibold))
                        Text(ATHLTHLocalization.choose(
                            english: "Optional: these notes may contain sensitive health information. Send them to the AI service only when you enable this choice. Always review suggested workouts.",
                            norwegian: "Valgfritt: Disse notatene kan inneholde sensitive helseopplysninger. De sendes bare til AI-tjenesten når du aktiverer dette valget. Kontroller alltid øktforslagene."
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
                .tint(ATHLTHTheme.accentDeep)
            }
        }
    }

    private func coachSectionHeading(
        eyebrow: String,
        title: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(eyebrow)
                .font(.caption2.weight(.bold))
                .tracking(2)
                .foregroundStyle(ATHLTHTheme.mutedText)

            Text(title)
                .font(.title3.weight(.bold))
        }
    }

    private func coachChip(_ title: String) -> some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                ATHLTHTheme.accentSoft,
                in: Capsule()
            )
    }

    private func coachCard<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        ATHLTHPlanSurface {
            content()
        }
    }

    private var intakePreferences: CoachIntakePreferences {
        CoachIntakePreferences(
            experience: experience, trainingFocus: trainingFocus, gymAccess: gymAccess,
            homeEquipment: homeEquipment, otherEquipment: otherEquipment,
            limitations: limitations, coachFocusNotes: coachFocusNotes,
            currentSessionsPerWeek: currentSessionsPerWeek,
            useProfileInterests: useProfileInterests, sessionsPerWeek: sessionsPerWeek,
            sessionDurationMinutes: sessionDurationMinutes, availableDays: availableDays
        )
    }

    private var questionsAnswered: Bool {
        !experience.isEmpty && !gymAccess.isEmpty
    }

    private var coachContext: String {
        if isStandaloneCoachJourney {
            let additionalRequest = coachFocusNotes.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            return (isSingleWorkout ? "Generate exactly ONE standalone executable workout, on the only allowed weekday. Return the normal one-week response envelope with all other days empty. Do not create additional workouts or rest-day sessions.\n" : "") +
                standaloneIntake.coachContext +
                (primaryPlanOutcome.map { "\nPrimary goal: " + $0.title } ?? "") +
                (planExtraRecovery ? "\nPrefer low-fatigue work and extra recovery." : "") +
                (confirmsCurrentWeeklySessions ? "\nSelf-reported sessions per week: \(currentSessionsPerWeek)." : "") +
                "\nAthlete's optional request: " +
                (additionalRequest.isEmpty
                    ? "None"
                    : String(additionalRequest.prefix(700)))
        }

        let interests = useProfileInterests
            ? (session.onboardingProfile?.interests.map(\.title).sorted().joined(separator: ", ") ?? "")
            : ATHLTHLocalization.choose(english: "Not shared", norwegian: "Ikke delt")
        let equipment = homeEquipment.sorted().joined(separator: ", ")
        return """
        Confirmed training profile:
        Experience: \(experience).
        Training focus: \(trainingFocus.title). Match workout types to this focus.
        Current training: \(currentSessionsPerWeek) sessions per week.
        Gym access: \(gymAccess).
        Home equipment: \(equipment.isEmpty ? "Bodyweight only" : equipment).
        Other available equipment: \(String(otherEquipment.prefix(300))).
        Limitations or movements to avoid: \(shareLimitationsWithAI && !limitations.isEmpty ? String(limitations.prefix(500)) : "Not shared").
        Profile interests: \(interests).
        Athlete's own focus request: \(coachFocusNotes.isEmpty ? "No additional focus request" : String(coachFocusNotes.prefix(700))).
        Only prescribe equipment the user can access. With no gym or listed home equipment, use bodyweight or outdoor sessions.
        Scale volume to experience and current training; do not treat an experienced athlete as a beginner or overload a beginner.
        """
    }

    @ViewBuilder
    private var coachQuestions: some View {
        VStack(alignment: .leading, spacing: 10) {
            coachSectionHeading(
                eyebrow: "01 · EXPERIENCE",
                title: ATHLTHLocalization.choose(english: "Where are you starting?", norwegian: "Hvor starter du?")
            )

            coachCard {
                Picker("Training experience", selection: $experience) {
                    Text("Choose your level").tag("")
                    Text("Beginner").tag("Beginner")
                    Text("Intermediate").tag("Intermediate")
                    Text("Experienced / train regularly")
                        .tag("Experienced")
                }

                Divider()

                Stepper(
                    ATHLTHLocalization.choose(english: "Currently \(currentSessionsPerWeek) sessions per week", norwegian: "Nå \(currentSessionsPerWeek) økter i uken"),
                    value: $currentSessionsPerWeek,
                    in: 0...14
                )
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            coachSectionHeading(
                eyebrow: "02 · DIRECTION",
                title: "What should ATHLTH Coach build toward?"
            )

            coachCard {
                Picker("Training focus", selection: $trainingFocus) {
                    ForEach(TrainingFocus.allCases) { focus in
                        Text(focus.title).tag(focus)
                    }
                }

                Text(trainingFocus.subtitle)
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)

                if !goalStore.activeGoals.isEmpty {
                    Divider()

                    VStack(alignment: .leading, spacing: 9) {
                        Text("Train toward a goal")
                            .font(.subheadline.weight(.semibold))

                        ForEach(goalStore.activeGoals) { goal in
                            Button {
                                if selectedGoalIDs.contains(goal.id) {
                                    selectedGoalIDs.remove(goal.id)
                                } else {
                                    selectedGoalIDs.insert(goal.id)
                                }
                                preview = nil
                            } label: {
                                HStack(spacing: 10) {
                                    Image(
                                        systemName:
                                            selectedGoalIDs.contains(goal.id)
                                                ? "checkmark.circle.fill"
                                                : "circle"
                                    )
                                    .foregroundStyle(
                                        selectedGoalIDs.contains(goal.id)
                                            ? ATHLTHTheme.accentDeep
                                            : ATHLTHTheme.mutedText
                                    )

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(goal.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(
                                                ATHLTHTheme.primaryText
                                            )

                                        HStack(spacing: 5) {
                                            Text(goal.category.title)
                                            if let deadline = goal.deadline {
                                                Text("·")
                                                Text(
                                                    deadline.formatted(
                                                        date: .abbreviated,
                                                        time: .omitted
                                                    )
                                                )
                                            }
                                        }
                                        .font(.caption2)
                                        .foregroundStyle(
                                            ATHLTHTheme.mutedText
                                        )
                                    }

                                    Spacer()

                                    if goal.isPrimary {
                                        Text("PRIMARY")
                                            .font(.system(size: 8, weight: .bold))
                                            .foregroundStyle(
                                                ATHLTHTheme.accentDeep
                                            )
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 7) {
                    Text("Tell ATHLTH Coach what matters most")
                        .font(.subheadline.weight(.semibold))

                    HStack {
                        Text(ATHLTHLocalization.choose(
                            english: "Optional preferences — profile notes are not shared automatically",
                            norwegian: "Valgfrie ønsker – profilnotater deles ikke automatisk"
                        ))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        Spacer()
                        if !savedProfileTrainingNotes.isEmpty {
                            Button(ATHLTHLocalization.choose(
                                english: "Use profile notes", norwegian: "Bruk profilnotater"
                            )) {
                                coachFocusNotes = ATHLTHCoachProfileNotesPolicy.coachContext(
                                    profileNotes: savedProfileTrainingNotes, selectedByAthlete: true
                                )
                                preview = nil
                            }
                            .font(.caption.weight(.semibold))
                        }
                        if !coachFocusNotes.isEmpty {
                            Button(ATHLTHLocalization.choose(
                                english: "Clear", norwegian: "Fjern"
                            )) { coachFocusNotes = "" }
                            .font(.caption.weight(.semibold))
                        }
                    }
                    TextField(
                        ATHLTHLocalization.choose(english: "Example: Improve my 10K pace without losing strength. Keep Mondays light and prioritize recovery after long runs.", norwegian: "For eksempel: Bli raskere på 10 km uten å miste styrke. Rolige mandager og god restitusjon etter langturer."),
                        text: $coachFocusNotes,
                        axis: .vertical
                    )
                    .lineLimit(4...8)
                    .onChange(of: coachFocusNotes) { _, _ in
                        preview = nil
                    }

                    Text(
                        "ATHLTH Coach combines this with the goals you select above. You do not need to repeat information already stored in a goal."
                    )
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                }

                if let interests = session.onboardingProfile?.interests,
                   !interests.isEmpty {
                    Divider()

                    Toggle(
                        "Use my profile interests",
                        isOn: $useProfileInterests
                    )

                    if useProfileInterests {
                        Text(
                            interests.map(\.title)
                                .sorted()
                                .joined(separator: " · ")
                        )
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                }
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            coachSectionHeading(
                eyebrow: "03 · ENVIRONMENT",
                title: ATHLTHLocalization.choose(english: "Where can you train?", norwegian: "Hvor kan du trene?")
            )

            coachCard {
                Picker("Gym access", selection: $gymAccess) {
                    Text("Choose an option").tag("")
                    Text("Yes — I can use a gym").tag("Yes")
                    Text("No — home or outdoors").tag("No")
                }

                Divider()

                Text("Equipment available at home")
                    .font(.subheadline.weight(.semibold))

                ForEach(equipmentOptions, id: \.self) { equipment in
                    Toggle(
                        equipment,
                        isOn: Binding(
                            get: {
                                homeEquipment.contains(equipment)
                            },
                            set: { enabled in
                                if enabled {
                                    homeEquipment.insert(equipment)
                                } else {
                                    homeEquipment.remove(equipment)
                                }
                            }
                        )
                    )
                }

                TextField(
                    ATHLTHLocalization.choose(english: "Other equipment (optional)", norwegian: "Annet utstyr (valgfritt)"),
                    text: $otherEquipment,
                    axis: .vertical
                )
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            coachSectionHeading(
                eyebrow: "04 · ADAPT",
                title: "Anything ATHLTH Coach should protect?"
            )

            coachCard {
                TextField(
                    ATHLTHLocalization.choose(english: "Injuries, limitations or movements to avoid (optional)", norwegian: "Skader, begrensninger eller bevegelser du vil unngå (valgfritt)"),
                    text: $limitations,
                    axis: .vertical
                )
                .lineLimit(2...5)

                Text(
                    "Only include details you want ATHLTH Coach to use when planning."
                )
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
            }
        }

        Button {
            showingQuestions = false
        } label: {
            HStack {
                Text("Continue to plan")
                    .font(.headline)
                Spacer()
                Image(systemName: "arrow.right")
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 56)
            .background(
                ATHLTHTheme.accentDeep,
                in: RoundedRectangle(
                    cornerRadius: 18,
                    style: .continuous
                )
            )
        }
        .buttonStyle(.plain)
        .disabled(!questionsAnswered)
        .opacity(questionsAnswered ? 1 : 0.45)
    }

    private var goalsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            coachSectionHeading(
                eyebrow: ATHLTHLocalization.choose(english: "GOALS", norwegian: "MÅL"),
                title: ATHLTHLocalization.choose(english: "What are we training for?", norwegian: "Hva trener vi mot?")
            )

            coachCard {
                if goalStore.activeGoals.isEmpty {
                    Text(
                        "No active goals yet. ATHLTH Coach will build around your training focus and free-text direction."
                    )
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                } else {
                    ForEach(goalStore.activeGoals) { goal in
                        Toggle(
                            isOn: Binding(
                                get: {
                                    selectedGoalIDs.contains(goal.id)
                                },
                                set: { enabled in
                                    if enabled {
                                        selectedGoalIDs.insert(goal.id)
                                    } else {
                                        selectedGoalIDs.remove(goal.id)
                                    }
                                    preview = nil
                                }
                            )
                        ) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(goal.title)
                                    .font(.subheadline.weight(.semibold))

                                Text(goal.category.title)
                                    .font(.caption2)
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

    private var timelineSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            coachSectionHeading(eyebrow: "TIMELINE", title: ATHLTHLocalization.choose(english: "Set the training window", norwegian: "Velg treningsperioden"))
            coachCard {
            DatePicker(
                ATHLTHLocalization.choose(english: "Start date", norwegian: "Startdato"),
                selection: $startDate,
                displayedComponents: .date
            )
            .onChange(of: startDate) { _, newStart in
                if endDate < newStart {
                    endDate = Calendar.current.date(
                        byAdding: .weekOfYear,
                        value: max(weekCount, 1),
                        to: newStart
                    ) ?? newStart
                }
                preview = nil
            }

            Picker("Plan by", selection: $timelineMode) {
                ForEach(AIProgramTimelineMode.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: timelineMode) { _, _ in
                preview = nil
            }

            if timelineMode == .weeks {
                Stepper(
                    ATHLTHLocalization.choose(english: "\(weekCount) \(weekCount == 1 ? "week" : "weeks")", norwegian: "\(weekCount) \(weekCount == 1 ? "uke" : "uker")"),
                    value: $weekCount,
                    in: 1...52
                )
                .onChange(of: weekCount) { _, _ in
                    preview = nil
                }
            } else {
                DatePicker(
                    ATHLTHLocalization.choose(english: "End date", norwegian: "Sluttdato"),
                    selection: $endDate,
                    in: startDate...(
                        Calendar.current.date(
                            byAdding: .weekOfYear,
                            value: 52,
                            to: startDate
                        ) ?? startDate
                    ),
                    displayedComponents: .date
                )
                .onChange(of: endDate) { _, _ in
                    preview = nil
                }
            }

            LabeledContent(
                ATHLTHLocalization.choose(english: "Program window", norwegian: "Programperiode"),
                value: "\(resolvedWeeks) \(resolvedWeeks == 1 ? "week" : "weeks")"
            )

            Text(
                ATHLTHLocalization.format(
                            english: "%@ – %@",
                            norwegian: "%@ – %@",
                            startDate.formatted(date: .abbreviated, time: .omitted),
                            resolvedEndDate.formatted(date: .abbreviated, time: .omitted)
                        )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            }
        }
    }

    private var availabilitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            coachSectionHeading(eyebrow: "SCHEDULE", title: ATHLTHLocalization.choose(english: "When can you train?", norwegian: "Når kan du trene?"))
            coachCard {
            HStack(spacing: 7) {
                ForEach(1...7, id: \.self) { index in
                    Button {
                        if availableDays.contains(index) {
                            availableDays.remove(index)
                        } else {
                            availableDays.insert(index)
                        }
                        sessionsPerWeek = min(sessionsPerWeek, max(availableDays.count, 1))
                        preview = nil
                    } label: {
                        Text(dayNames[index - 1])
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .foregroundStyle(
                                availableDays.contains(index)
                                    ? .white
                                    : .primary
                            )
                            .background(
                                availableDays.contains(index)
                                    ? ATHLTHTheme.accent
                                    : Color(.tertiarySystemGroupedBackground),
                                in: Circle()
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(
                "AI will schedule training only on the days you leave selected and will use recovery/rest days around them."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var librarySaveChoice: some View {
        if mode == .generate && !saveAsTemplateOnly {
            Toggle(isOn: $saveToLibrary) {
                Label(ATHLTHLocalization.choose(
                    english: "Save to My plans",
                    norwegian: "Lagre i Mine planer"
                ), systemImage: "bookmark")
                .font(.subheadline.weight(.semibold))
            }
            .tint(ATHLTHTheme.accentDeep)
        }
    }

    @ViewBuilder
    private func previewSection(_ draft: AIProgramDraft) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            librarySaveChoice
            coachSectionHeading(
                eyebrow: ATHLTHLocalization.choose(english: "YOUR PLAN", norwegian: "DIN PLAN"),
                title: ATHLTHLocalization.choose(english: "ATHLTH Coach draft", norwegian: "Forslag fra coach")
            )
            coachCard {
            Text(draft.title)
                .font(.headline)

            if !draft.summary.isEmpty {
                Text(draft.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            LabeledContent(
                "Length",
                value: "\(draft.weeks.count) weeks"
            )
            LabeledContent(
                ATHLTHLocalization.choose(english: "Sessions", norwegian: "Økter"),
                value: "\(draft.sessionCount)"
            )

            Text(ATHLTHLocalization.choose(
                english: "Inspect every week before accepting. Tap a week for days, sessions and exercise targets.",
                norwegian: "Kontroller alle ukene før du godkjenner. Trykk på en uke for å se dager, økter og øvelsesmål."
            ))
            .font(.caption)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)

            Button {
                if expandedPreviewWeeks.count == draft.weeks.count {
                    expandedPreviewWeeks.removeAll()
                } else {
                    expandedPreviewWeeks = Set(draft.weeks.map(\.weekNumber))
                }
            } label: {
                Label(
                    expandedPreviewWeeks.count == draft.weeks.count
                        ? ATHLTHLocalization.choose(english: "Collapse all weeks", norwegian: "Lukk alle uker")
                        : ATHLTHLocalization.choose(english: "Show all workout details", norwegian: "Vis alle øktdetaljer"),
                    systemImage: "rectangle.expand.vertical"
                )
                .font(.subheadline.weight(.medium))
            }
            .buttonStyle(.bordered)

            ForEach(draft.weeks, id: \.weekNumber) { week in
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        if expandedPreviewWeeks.contains(week.weekNumber) {
                            expandedPreviewWeeks.remove(week.weekNumber)
                        } else {
                            expandedPreviewWeeks.insert(week.weekNumber)
                        }
                    } label: {
                        HStack(alignment: .center, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(week.title.isEmpty
                                    ? ATHLTHLocalization.choose(
                                        english: "Week \(week.weekNumber)",
                                        norwegian: "Uke \(week.weekNumber)"
                                    )
                                    : week.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                                Text(
                                    "\(week.days.reduce(0) { $0 + $1.sessions.count }) " +
                                    ATHLTHLocalization.choose(english: "workouts", norwegian: "økter")
                                )
                                .font(.caption2)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                            Spacer()
                            Image(systemName: expandedPreviewWeeks.contains(week.weekNumber)
                                ? "chevron.up" : "chevron.down")
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                        .padding(11)
                        .background(
                            ATHLTHPlanDesign.selectedSurface,
                            in: RoundedRectangle(cornerRadius: ATHLTHPlanDesign.fieldRadius)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(ATHLTHLocalization.choose(
                        english: "Show or hide this week's planned workouts",
                        norwegian: "Vis eller skjul ukens planlagte økter"
                    ))

                    if expandedPreviewWeeks.contains(week.weekNumber) {
                        ForEach(week.days.filter { !$0.sessions.isEmpty }, id: \.dayIndex) { day in
                            VStack(alignment: .leading, spacing: 7) {
                                Text(day.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                ForEach(day.sessions.indices, id: \.self) { sessionIndex in
                                    let workout = day.sessions[sessionIndex]
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(workout.title)
                                            .font(.subheadline.weight(.medium))
                                        if let duration = workout.durationMinutes {
                                            Text("\(duration) min")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        if let distance = workout.targetDistanceKilometers {
                                            Text("\(distance.formatted()) km")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        if let locked = seed?.structuredWorkoutsByDay[day.dayIndex] {
                                            Label(
                                                ATHLTHLocalization.choose(
                                                    english: "Built in ATHLTH Studio – protected",
                                                    norwegian: "Bygget i ATHLTH Studio – beholdes"
                                                ), systemImage: "lock.shield"
                                            )
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(ATHLTHTheme.accentDeep)
                                            ForEach(locked.blocks, id: \.id) { block in
                                                Text("• \(block.title)" +
                                                     (block.targetText.map { " · " + $0 } ?? ""))
                                                .font(.caption2)
                                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                            }
                                        }
                                        ForEach(workout.exercises.indices, id: \.self) { exerciseIndex in
                                            let exercise = workout.exercises[exerciseIndex]
                                            Text(
                                                "• \(exercise.name) · \(exercise.sets) × " +
                                                (exercise.reps.map(String.init) ?? "–")
                                            )
                                            .font(.caption2)
                                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                            .fixedSize(horizontal: false, vertical: true)
                                        }
                                        if seed?.structuredWorkoutsByDay[day.dayIndex] == nil {
                                            Button {
                                                editingDraftWorkout = ATHLTHPlanDraftWorkoutSelection(
                                                    weekNumber: week.weekNumber,
                                                    dayIndex: day.dayIndex,
                                                    sessionIndex: sessionIndex
                                                )
                                            } label: {
                                                Label(
                                                    ATHLTHLocalization.choose(english: "Edit workout", norwegian: "Rediger økt"),
                                                    systemImage: "pencil"
                                                )
                                                .font(.caption.weight(.semibold))
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                        }
                                        if seed?.structuredWorkoutsByDay[day.dayIndex] == nil,
                                           mode == .generate,
                                           week.days.contains(where: {
                                               $0.dayIndex != day.dayIndex &&
                                               $0.sessions.isEmpty &&
                                               availableDays.contains($0.dayIndex)
                                           }) {
                                            Menu {
                                                ForEach(
                                                    week.days.filter {
                                                        $0.dayIndex != day.dayIndex &&
                                                        $0.sessions.isEmpty &&
                                                        availableDays.contains($0.dayIndex)
                                                    }, id: \.dayIndex
                                                ) { target in
                                                    Button(target.title) {
                                                        let selection = ATHLTHPlanDraftWorkoutSelection(
                                                            weekNumber: week.weekNumber,
                                                            dayIndex: day.dayIndex,
                                                            sessionIndex: sessionIndex
                                                        )
                                                        guard let moved = ATHLTHPlanDraftEditing.moving(
                                                            in: draft,
                                                            selection: selection,
                                                            toDayIndex: target.dayIndex,
                                                            allowedDayIndexes: availableDays
                                                        ), draftValidationIssues(moved).isEmpty else {
                                                            errorMessage = ATHLTHLocalization.choose(
                                                                english: "Could not move this workout in the draft.",
                                                                norwegian: "Kunne ikke flytte økten i utkastet."
                                                            )
                                                            return
                                                        }
                                                        preview = moved
                                                    }
                                                }
                                            } label: {
                                                Label(
                                                    ATHLTHLocalization.choose(
                                                        english: "Move to another day",
                                                        norwegian: "Flytt til annen dag"
                                                    ),
                                                    systemImage: "calendar.badge.clock"
                                                )
                                                .font(.caption.weight(.semibold))
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(.leading, 12)
                            .padding(.vertical, 5)
                        }
                    }
                }
            }

            Text(ATHLTHLocalization.choose(
                english: "No changes are saved until you approve the draft below.",
                norwegian: "Ingen endringer lagres før du godkjenner utkastet nedenfor."
            ))
            .font(.caption2)
            .foregroundStyle(.secondary)

            Button {
                applyPreview(draft)
            } label: {
                Label(
                    mode == .generate
                        ? ATHLTHLocalization.choose(english: "Use program", norwegian: "Bruk program")
                        : ATHLTHLocalization.choose(english: "Fill empty days", norwegian: "Fyll tomme dager"),
                    systemImage: "checkmark.circle.fill"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(ATHLTHTheme.accent)

            Button {
                preview = nil
                Task { await generatePreview() }
            } label: {
                Label(ATHLTHLocalization.choose(english: "Regenerate", norwegian: "Generer på nytt"), systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            }
        }
    }

    @MainActor
    private func generatePreview(previousTitle: String? = nil, preferCloud: Bool = false) async {
        guard session.signedIn, session.hasPaidAccess else {
            errorMessage = (session.signedIn ? AIProgramError.premiumRequired : AIProgramError.sessionExpired).localizedDescription
            return
        }
        guard canGenerate else {
            if let until = coachRetryUntil, Date() < until {
                let remaining = max(1, Int(ceil(until.timeIntervalSinceNow)))
                let delayError = AIProgramError.rateLimited(retryAfterSeconds: remaining)
                canRetryCoachError = false
                errorMessage = delayError.localizedDescription
            }
            return
        }
        canRetryCoachError = false
        errorMessage = nil
        previewCloudRankingMessage = nil

        if isStandaloneCoachJourney {
            coachJourneyStage = .generating
        }
        isGenerating = true
        defer {
            isGenerating = false
            // No early return or cancellation may strand this journey on
            // the loading screen. Keep the answers available for another try.
            if isStandaloneCoachJourney && coachJourneyStage == .generating {
                coachJourneyStage = .intake
            }
        }

        let requestOwnerID = session.profile.userID
        let request = AIProgramRequest(
            mode: mode.rawValue,
            startDate: ISO8601DateFormatter().string(from: startDate),
            weekCount: resolvedWeeks,
            sessionsPerWeek: aiChoosesFrequency && mode == .generate
                ? availableDays.count : sessionsPerWeek,
            aiChoosesFrequency: aiChoosesFrequency && mode == .generate,
            preferredDays: availableDays.sorted(),
            sessionDurationMinutes: sessionDurationMinutes,
            aiChoosesDuration: isStandaloneCoachJourney &&
                standaloneIntake.coachChoosesDuration,
            varyWeeks: isStandaloneCoachJourney && standaloneIntake.varyWeeks,
            trainingExperience: isStandaloneCoachJourney ? standaloneIntake.experience?.rawValue : experience,
            reportedWeeklySessions: isStandaloneCoachJourney && !isSingleWorkout && confirmsCurrentWeeklySessions ? currentSessionsPerWeek : nil,
            extraRecovery: isStandaloneCoachJourney && (planExtraRecovery || (isSingleWorkout && planStartsWithRecovery)),
            initialRecovery: isStandaloneCoachJourney && planStartsWithRecovery,
            targetDate: isStandaloneCoachJourney && !isSingleWorkout && planHasTargetDate
                ? ISO8601DateFormatter().string(from: planTargetDate) : nil,
            userNotes: String(coachContext.prefix(2_200)) +
                "\nAdditional preferences: " + String(userNotes.prefix(400)) +
                "\nRecent training context: " + String(historyContext.prefix(400)),
            // Sensitive restrictions have an independent, consent-gated
            // channel so they cannot be truncated by generic coach notes.
            injurySafetyNotes: isStandaloneCoachJourney
                ? standaloneIntake.sharedInjurySafetyNotes
                : (shareLimitationsWithAI && !limitations.isEmpty
                    ? String(limitations.prefix(1_200)) : nil),
            excludedMovements: isStandaloneCoachJourney &&
                standaloneIntake.healthSharingAuthorized
                ? standaloneIntake.excludedExerciseNames : nil,
            unavailableEquipment: isStandaloneCoachJourney
                ? standaloneIntake.unavailableEquipment.sorted() : nil,
            // A linked ATHLTH goal is optional. Direction and outcomes are
            // carried in the explicit Coach intake when this array is empty.
            coachStrengthContext: coachStrengthSnapshot,
            allowedExerciseNames: Array(Set(
                exerciseLibrary.allExercises
                    .filter {
                        $0.source == .athlthCatalog &&
                        $0.sourceIdentifier?.hasPrefix("athlth-native-") == true
                    }
                    .map(\.canonicalName)
            )).sorted().prefix(100).map { $0 },
            goals: selectedGoals.map(AIProgramGoalInput.init),
            existingDays: existingDays
        )

        do {
            // Give SwiftUI a frame to present the loading stage before local
            // recipe enumeration starts on the main actor.
            if isStandaloneCoachJourney {
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            try Task.checkCancellation()
            guard session.signedIn, session.profile.userID == requestOwnerID else {
                throw AIProgramError.sessionExpired
            }
            if exerciseLibrary.allExercises.isEmpty { await exerciseLibrary.refresh() }
            try Task.checkCancellation()
            guard session.signedIn, session.profile.userID == requestOwnerID else {
                throw AIProgramError.sessionExpired
            }
            let gym = gymAccess.lowercased()
            let historyAllowed = CoachHistoryPermission.isEnabled(userID: requestOwnerID)
            let history = historyAllowed ? strength.workoutHistory : []
            var recoveryMuscles: [RecoveryAIMuscleInput] = []
            if historyAllowed, planUsesReadiness, isSingleWorkout,
               Calendar.current.isDateInToday(singleWorkoutDate ?? startDate) {
                recoveryMuscles = await ATHLTHCoachMuscleRecoveryContext.snapshot(
                    userID: requestOwnerID, history: history, workouts: health.workouts)
                try Task.checkCancellation()
                guard session.signedIn, session.profile.userID == requestOwnerID else {
                    throw AIProgramError.sessionExpired
                }
            }
            let evidence = historyAllowed ? ATHLTHUniversalCoachPolicy.aerobicEvidence(workouts: health.workouts) : [:]
            let dated = ATHLTHUniversalCoachPolicy.datedStrengthEvidence(history: history, anchor: startDate)
            let selectedModes = isStandaloneCoachJourney ? standaloneIntake.sharedModeWeights : [:]
            var resolvedIntensity = singleIntensity
            var resolvedWeights = singleCoachWeightSuggestions
            if historyAllowed, planUsesReadiness, isSingleWorkout,
               Calendar.current.isDateInToday(singleWorkoutDate ?? startDate),
               singleIntensity == .automatic, !selectedModes.isEmpty {
                let now = Date()
                let readiness: HomeDailyRecommendationPolicy.Readiness = {
                    guard let fresh = planFreshReadiness else { return .unavailable }
                    switch fresh.state {
                    case .ready: return .ready
                    case .balanced: return .balanced
                    case .takeItEasy: return .takeItEasy
                    case .recover: return .recover
                    default: return .unavailable
                    }
                }()
                let schedule = ATHLTHCoachTrainingContext.snapshot(activePlan: session.activePlan,
                    goals: goalStore.activeGoals, standalone: session.standalonePlannedSessions)
                let protect = ATHLTHUniversalCoachPolicy.protectsUpcomingTraining(schedule,
                    eventDeadlines: goalStore.activeGoals.filter { $0.category == .event }.compactMap(\.deadline),
                    on: now)
                let iso = ISO8601DateFormatter()
                let today = schedule.upcoming.contains { item in
                    iso.date(from: item.date).map { Calendar.current.isDateInToday($0) } == true
                }
                let completed = WorkoutSummary.completedHistory(health.workouts,
                    from: now.addingTimeInterval(-28 * 86400), through: now, minimumDuration: 5 * 60)
                let strengthLogs = ATHLTHCoachStrengthComparableHistory.independentCompletedWorkouts(
                    history, now: now, earliest: now.addingTimeInterval(-28 * 86400))
                    .filter(ATHLTHCoachStrengthComparableHistory.hasWorkingSetExposure)
                let review = ATHLTHCoachStrengthComparableHistory.latestReview(history: strengthLogs, now: now)
                let fatigue = recoveryMuscles.contains { (0..<MuscleRecoveryStatus.readyPercent).contains($0.recoveryPercent) }
                let levels = selectedModes.keys.map { mode -> ATHLTHUniversalCoachPolicy.DailyTrainingLevel in
                    let resistance = mode == .strength || mode == .circuit
                    let activity = mode == .hiit ? "cycling" : mode == .stairClimber ? "stairClimbing" : mode.rawValue
                    let relevant = completed.filter {
                        $0.activity.rawValue == activity || (mode == .walking && $0.activity == .hiking)
                    }
                    let last = resistance ? strengthLogs.first?.endedAt : relevant.map(\.endDate).max()
                    let gap = last.map { Int(now.timeIntervalSince($0) / 86400) }
                    return ATHLTHUniversalCoachPolicy.dailyTrainingLevel(readiness: readiness,
                        sessions28: resistance ? strengthLogs.count : relevant.count,
                        daysSinceRelevantSession: gap, recentRelevantLoad: gap.map { $0 < 2 } == true,
                        recoveryWarning: fatigue || evidence[mode]?.reviewBeforeExtending == true,
                        otherTrainingToday: today || completed.contains { Calendar.current.isDateInToday($0.startDate) },
                        supportsProgression: resistance ? review.map { $0.comparedExercises > 0 && $0.needsReview == 0 } == true :
                            [.running, .walking, .cycling, .rowing, .stairClimber, .hiit].contains(mode),
                        protectsUpcoming: protect)
                }
                // A mixed session inherits the most conservative relevant
                // mode; today's readiness is never used to prescribe future days.
                if levels.contains(.recovery) || levels.contains(.easy) {
                    resolvedIntensity = .easy
                    resolvedWeights = false
                } else if levels.contains(.normal) {
                    resolvedIntensity = .moderate
                } else if levels.allSatisfy({ $0 == .progression }) {
                    resolvedIntensity = .demanding
                }
            }
            let selectedFocus = isStandaloneCoachJourney ? standaloneIntake.sharedSessionFocus : .automatic
            let priorityOutcomes = primaryPlanOutcome.map { Set([$0]) } ?? standaloneIntake.outcomes
            let explicitGoal = isStandaloneCoachJourney
                ? priorityOutcomes.map(\.rawValue).sorted().joined(separator: " ") + " " +
                    priorityOutcomes.map(\.title).sorted().joined(separator: " ") : ""
            let method = isStandaloneCoachJourney ? standaloneIntake.method?.rawValue ?? "" : ""
            let sessionGoal = isStandaloneCoachJourney
                ? [standaloneIntake.targetExerciseName, standaloneIntake.muscleGroups.sorted().joined(separator: " "), method, coachFocusNotes, userNotes].joined(separator: " ")
                : coachFocusNotes
            var actualRankingProvider: ATHLTHIntelligenceProvider = .rules
            let result = try await service.generate(request,
                library: exerciseLibrary.allExercises,
                savedWorkouts: session.savedWorkoutTemplates,
                focus: trainingFocus,
                gymAvailable: (gym == "yes" || gym.contains("gym") || gym.contains("treningssenter")) && !(isSingleWorkout && standaloneIntake.locations.contains(.gym) && !singleGymEquipment.isEmpty),
                allowedEquipment: isSingleWorkout && standaloneIntake.locations.contains(.gym) ? singleGymEquipment.subtracting(standaloneIntake.unavailableEquipment) : homeEquipment,
                sessionFocus: selectedFocus,
                sessionGoal: sessionGoal,
                recentCompletedSessions: dated.sessions,
                recentCompletedMuscles: dated.muscles,
                modeWeights: selectedModes,
                trainingGoal: explicitGoal + (isStandaloneCoachJourney && priorityOutcomes.contains(.stronger) ? " maximal strength" : "") +
                    (isStandaloneCoachJourney && priorityOutcomes.contains(.buildMuscle) ? " hypertrophy" : ""),
                recentLongestByMode: evidence.mapValues(\.longestMinutes),
                verifiedDropSetLoads: ATHLTHUniversalCoachPolicy.dropSetEvidence(history: history),
                aerobicEvidence: evidence,
                bikeEquipmentConfirmed: isStandaloneCoachJourney && standaloneBikeConfirmed,
                singleWorkoutTraditionalOnly: isSingleWorkout && standaloneIntake.method == .traditional,
                singleWorkoutWarmup: isSingleWorkout && warmupChoice == .yes,
                singleWorkoutSkipWarmup: isSingleWorkout && warmupChoice == .no,
                singleWorkoutSuggestWeights: !isSingleWorkout || resolvedWeights,
                singleWorkoutSkipCooldown: isSingleWorkout && finishChoice == .no,
                singleWorkoutPreviousTitle: isSingleWorkout ? previousTitle : nil,
                singleWorkoutIntensity: isSingleWorkout ? resolvedIntensity : .automatic,
                singleWorkoutExercisePreference: isSingleWorkout ? singleExercisePreference : .balanced,
                singleWorkoutVariation: isSingleWorkout ? singleVariation : .automatic,
                singleWorkoutFlexibleDuration: isSingleWorkout && singleFlexibleDuration,
                singleWorkoutCooldownJog: isSingleWorkout && standaloneIntake.modeWeights[.running] != nil &&
                    (finishChoice == .yes || (finishChoice == .automatic && includeCooldownJog)),
                singleWorkoutStretching: isSingleWorkout &&
                    ((finishChoice == .yes && standaloneIntake.modeWeights[.running] == nil) ||
                     (finishChoice == .automatic && includeStretching)),
                composeSingleWorkout: isSingleWorkout,
                selectedMuscleGroups: isStandaloneCoachJourney ? standaloneIntake.muscleGroups : [],
                goalFocusedPlan: isStandaloneCoachJourney && !isSingleWorkout,
                primaryGoalStrategy: isStandaloneCoachJourney && !isSingleWorkout ? effectiveGoal : nil,
                secondaryGoalStrategies: isStandaloneCoachJourney && !isSingleWorkout
                    ? standaloneIntake.outcomes.filter { $0 != primaryPlanOutcome }.sorted { $0.rawValue < $1.rawValue }
                        .compactMap { ATHLTHCoachGoalStrategy.goal(for: $0) }.filter { $0 != effectiveGoal }
                    : [],
                includesComplementaryTraining: standaloneIntake.includesComplementaryTraining,
                endurancePreference: isSingleWorkout ? endurancePreference : .automatic,
                singleWorkoutIndoors: isStandaloneCoachJourney && !standaloneIntake.locations.isEmpty
                    ? (standaloneIntake.locations.contains(.outdoors)
                        ? (standaloneIntake.locations.count == 1 ? false : nil) : true)
                    : nil,
                outdoorSharePercent: isStandaloneCoachJourney && !isSingleWorkout
                    ? standaloneIntake.outdoorSharePercent : nil,
                favoriteExerciseIDs: coachFavorites.coachExerciseIDs(for: session.profile.userID),
                excludedExerciseIDs: ATHLTHCoachPreferences.excludedIDs(for: session.profile.userID),
                strengthHistory: history, recoveryMuscles: recoveryMuscles,
                cloudRankingConsent: preferCloud ? {
                    session.profile.userID == requestOwnerID && canRequestCloudBuilder
                } : nil,
                onRankingProvider: { actualRankingProvider = $0 })
            try Task.checkCancellation()
            guard session.signedIn, session.profile.userID == requestOwnerID else {
                throw AIProgramError.sessionExpired
            }
            // AI may propose something on a weekday the user already
            // detailed manually. Overlay the authoritative Studio workout
            // before validation, so we never reject a safe proposal merely
            // because it would otherwise duplicate a protected session.
            let effectiveProposal = result
                .displayingLockedWorkouts(seed?.structuredWorkoutsByDay ?? [:])
                .honoringWeekdayChoices(
                    seed?.preferredWorkoutsByDay ?? [:],
                    protectedDays: Set(seed?.structuredWorkoutsByDay.keys.map { $0 } ?? [])
                )
            let validationIssues = draftValidationIssues(effectiveProposal)
            guard validationIssues.isEmpty else {
                preview = nil
                if isStandaloneCoachJourney { coachJourneyStage = .intake }
                let excluded = validationIssues
                    .filter { $0.hasPrefix("excludedExercise:") }
                    .map { String($0.dropFirst("excludedExercise:".count)) }
                if !excluded.isEmpty {
                    errorMessage = ATHLTHLocalization.choose(
                        english: "AI suggested an exercise you said you cannot do: \(excluded.joined(separator: ", ")). Nothing was saved. Review your restrictions before trying again.",
                        norwegian: "AI foreslo en øvelse du har oppgitt at du ikke kan utføre: \(excluded.joined(separator: ", ")). Ingenting ble lagret. Kontroller begrensningene før du prøver igjen."
                    )
                } else {
                    canRetryCoachError = true
                    errorMessage = ATHLTHLocalization.choose(
                        english: "AI returned an incomplete or invalid plan. No changes have been saved. Try again.",
                        norwegian: "AI leverte en ufullstendig eller ugyldig plan. Ingenting er lagret. Prøv på nytt."
                    )
                }
                return
            }
            expandedPreviewWeeks.removeAll()
            preview = effectiveProposal
            if preferCloud {
                previewCloudRankingMessage = actualRankingProvider == .appleCloud
                    ? ATHLTHLocalization.choose(english: "Apple PCC compared approved options. ATHLTH built and validated the draft.", norwegian: "Apple PCC sammenlignet godkjente alternativer. ATHLTH bygget og kvalitetssikret utkastet.")
                    : ATHLTHLocalization.choose(english: "Coach used local planning for this draft.", norwegian: "Coach brukte lokal planlegging for dette utkastet.")
            }
            rememberSingleCoachActivityPreferences()
            singleCoachAlternativeUnavailable = isSingleWorkout && previousTitle != nil &&
                effectiveProposal.weeks.flatMap(\.days).flatMap(\.sessions).first?.title == previousTitle
            if isStandaloneCoachJourney {
                coachPreviewWeek = 1
                coachJourneyStage = .preview
            }
            errorMessage = nil
        } catch is CancellationError {
            if isStandaloneCoachJourney { coachJourneyStage = .intake }
        } catch {
            if isStandaloneCoachJourney { coachJourneyStage = .intake }
            guard let coachError = error as? AIProgramError else {
                errorMessage = error.localizedDescription
                canRetryCoachError = true
                return
            }
            if let cooldown = coachError.cooldownSeconds {
                coachRetryUntil = Date().addingTimeInterval(TimeInterval(cooldown))
            }
            canRetryCoachError = coachError.canRetry
            errorMessage = coachError.localizedDescription
        }
    }

    /// Local analysis is calculated on device. Data reaches the external AI
    /// provider only when Coach History permission has been explicitly enabled.
    private var coachStrengthSnapshot: ATHLTHCoachStrengthIntelligence.Snapshot? {
        guard session.signedIn,
              CoachHistoryPermission.isEnabled(userID: session.profile.userID)
        else { return nil }
        return ATHLTHCoachStrengthIntelligence.snapshot(
            from: strength.workoutHistory
        )
    }

    private var historyContext: String {
        guard session.signedIn,
              CoachHistoryPermission.isEnabled(userID: session.profile.userID) else { return "" }
        let cutoff = Date().addingTimeInterval(-28 * 86400)
        let workouts = health.workouts.filter { $0.startDate >= cutoff }
        let local = strength.workoutHistory.filter { $0.isFinished && $0.startedAt >= cutoff }
        let linkedIDs = Set(workouts.map(\.id))
        let additionalStrength = local.filter { log in
            guard let id = log.healthMetrics.healthKitWorkoutUUID else { return true }
            return !linkedIDs.contains(id)
        }
        let minutes = workouts.reduce(0.0) { $0 + $1.duration } / 60
        let kilometers = workouts.reduce(0.0) { $0 + ($1.distanceMeters ?? 0) } / 1000
        return "Consented 28-day training summary (available records only): \(workouts.count) Apple Health workouts, \(Int(minutes)) minutes, \(String(format: "%.1f", kilometers)) km; \(additionalStrength.count) additional ATHLTH strength sessions. Missing records do not imply inactivity. Use this to suggest a gradual plan, not to diagnose readiness.\n"
    }

    private var existingDays: [AIProgramExistingDay] {
        guard mode == .complete,
              let plan = session.activePlan
        else {
            return []
        }

        return plan.weeks.flatMap { week in
            week.days.map { day in
                // The API and AI use calendar weekdays (Mon=1), while
                // stored plans use relative offsets from plan.startDate.
                let weekday = plan.startDate.map {
                    ATHLTHTrainingPlanSchedule.calendarWeekdayIndex(
                        forRelativeDayIndex: day.dayIndex, planStart: $0
                    )
                } ?? day.dayIndex
                return AIProgramExistingDay(
                    weekNumber: week.weekNumber,
                    dayIndex: weekday,
                    dayTitle: day.title,
                    existingSessions: day.sessions.map(\.title)
                )
            }
        }
    }

    @MainActor
    private func applyPreview(_ draft: AIProgramDraft) {
        guard session.signedIn, session.hasPaidAccess, draftValidationIssues(draft).isEmpty else {
            errorMessage = ATHLTHLocalization.choose(
                english: "Review the draft; it contains an invalid workout. Nothing has been saved.",
                norwegian: "Kontroller utkastet. En økt er ugyldig. Ingenting er lagret."
            )
            return
        }
        if isSingleWorkout {
            guard let date = singleWorkoutDate,
                  let onSingleWorkoutSelected,
                  HomeWeeklyProgressCalendar.canScheduleStandalone(on: date),
                  draft.sessionCount == 1,
                  let proposed = draft.weeks.first?.days.flatMap(\.sessions).first else {
                errorMessage = ATHLTHLocalization.choose(
                    english: "The workout or selected day is no longer valid.",
                    norwegian: "Økten eller den valgte dagen er ikke lenger gyldig.")
                return
            }
            var workout = proposed.makePlannedSession(exerciseLibrary: exerciseLibrary.allExercises)
            if standaloneIntake.locations.contains(.gym) { workout.plannedTrainingPlace = singleTrainingPlace }
            let report = ATHLTHWorkoutExerciseBinding.bind(&workout, library: exerciseLibrary.allExercises)
            guard report.isReady, !workout.isExplicitRestDay else {
                errorMessage = ATHLTHLocalization.choose(
                    english: "Review the workout and choose matching library exercises: ",
                    norwegian: "Kontroller økten og velg riktige bibliotekøvelser: ") +
                    report.unresolved.prefix(6).joined(separator: ", ")
                return
            }
            // A proposed workout is handed to Home's date/time confirmation.
            // Never add a TrainingPlan, alter active goals, or save implicitly.
            clearSingleCoachCheckpoint()
            onSingleWorkoutSelected(workout)
            dismiss()
            return
        }
        var generated = draft.makeTrainingPlan(
            ownerID: session.profile.userID,
            startDate: startDate,
            exerciseLibrary: exerciseLibrary.allExercises
        )

        if mode == .generate && isStandaloneCoachJourney {
            if planHasTargetDate { generated.endDate = Calendar.current.startOfDay(for: planTargetDate) }
            let weights = standaloneIntake.sharedModeWeights
            let priority = primaryPlanOutcome ?? (standaloneIntake.outcomes.count == 1 ? standaloneIntake.outcomes.first : nil)
            let goal: TrainingPlanGoalType? = priority == .stronger ? .getStronger :
                priority == .buildMuscle ? .buildMuscle :
                priority == nil ? nil : .improveFitness
            let kinds = Set(generated.weeks.flatMap(\.days).flatMap(\.sessions).map(\.kind))
            let focus: TrainingPlanFocus = kinds == [.strength] ? (goal == .buildMuscle ? .hypertrophy : .strength) :
                kinds == [.running] ? .running : kinds.contains(.strength) && kinds.contains(.running) ? .hybrid : .generalFitness
            let sessions = generated.weeks.map { $0.days.flatMap(\.sessions).count }.max() ?? 0
            var profile = TrainingPlanBuilderProfile(mode: .basic, primaryFocus: focus,
                goal: goal, sessionsPerWeek: sessions, preferredDayIndexes: availableDays.sorted(),
                priorityMuscles: standaloneIntake.muscleGroups.sorted())
            profile.coachPreferences = ATHLTHSavedCoachPlanPreferences(
                outcomes: standaloneIntake.outcomes.map(\.rawValue).sorted(),
                primaryOutcome: primaryPlanOutcome?.rawValue,
                activityWeights: Dictionary(uniqueKeysWithValues: weights.map { ($0.key.rawValue, $0.value) }),
                experience: standaloneIntake.experience?.rawValue,
                automaticFrequency: standaloneIntake.coachChoosesFrequency,
                automaticDuration: standaloneIntake.coachChoosesDuration,
                requestedSessionMinutes: standaloneIntake.coachChoosesDuration ? nil : standaloneIntake.sessionDurationMinutes,
                varyWeeks: standaloneIntake.varyWeeks,
                locations: standaloneIntake.locations.map(\.rawValue).sorted(),
                outdoorSharePercent: standaloneIntake.outdoorSharePercent,
                equipment: standaloneIntake.equipment.sorted(),
                unavailableEquipment: standaloneIntake.unavailableEquipment.sorted(),
                extraRecovery: planExtraRecovery,
                reportedWeeklySessions: confirmsCurrentWeeklySessions ? currentSessionsPerWeek : nil,
                includesComplementaryTraining: standaloneIntake.includesComplementaryTraining,
                targetExerciseName: standaloneIntake.outcomes.contains(.stronger) ? standaloneIntake.targetExerciseName : nil,
                targetLiftKilograms: standaloneIntake.outcomes.contains(.stronger) ? standaloneIntake.targetLiftKilograms : nil,
                goalPolicyVersion: "2026.12.goal-v1")
            generated.builderProfile = profile
        }

        if mode == .generate,
           let preferredTitle =
                seed?
                    .preferredTitle
                    .trimmingCharacters(
                        in: .whitespacesAndNewlines
                    ),
           !preferredTitle.isEmpty {
            generated.title = preferredTitle
        }

        if mode == .generate, let seed {
            // Keep all setup details from the first wizard, including
            // Advanced mode, per-day commitments and selected visibility.
            let coachPreferences = generated.builderProfile?.coachPreferences
            seed.applyWizardMetadata(to: &generated)
            if let coachPreferences { generated.builderProfile?.coachPreferences = coachPreferences }
            ATHLTHPlanStructuredWorkoutBlueprint.apply(
                seed.builderProfile?.mode == .advanced
                    ? seed.structuredWorkoutsByDay : [:],
                to: &generated.weeks
            )
        }

        // Nothing leaves the Coach draft until every structured strength
        // movement can be traced to an actual library exercise. Preserve the
        // draft/targets for correction instead of fabricating technique.
        let binding = ATHLTHWorkoutExerciseBinding.bind(
            &generated, library: exerciseLibrary.allExercises
        )
        guard binding.isReady else {
            let names = binding.unresolved.prefix(6).joined(separator: ", ")
            errorMessage = ATHLTHLocalization.choose(
                english: "Choose the matching library exercise for: \(names). The draft was not saved.",
                norwegian: "Velg riktig øvelse fra biblioteket for: \(names). Utkastet er ikke lagret."
            )
            return
        }

        switch mode {
        case .generate:
            if saveAsTemplateOnly {
                session.saveSharedPlan(generated)
                clearPlanCoachCheckpoint()
                onProgramCreated?()
                dismiss()
                return
            }
            guard session.addTrainingPlan(generated, saveToLibrary: saveToLibrary) else {
                if let endDate = session.trainingPlanEndDate(generated),
                   let conflict = session.trainingPlanConflict(
                       startDate: startDate,
                       endDate: endDate
                   ) {
                    errorMessage =
                        ATHLTHLocalization.choose(english: "This program overlaps with \(conflict.title). Adjust the dates so only one plan is active at a time.", norwegian: "Programmet overlapper med \(conflict.title). Juster datoene slik at bare én plan er aktiv om gangen.")
                } else {
                    errorMessage =
                        ATHLTHLocalization.choose(english: "ATHLTH could not add this program to your plan timeline.", norwegian: "Programmet kunne ikke legges til i planen din.")
                }
                return
            }

            goalStore.setLinkedPlan(
                generated.id,
                goalIDs: selectedGoalIDs
            )

        case .complete:
            guard session.fillEmptyDaysFromGeneratedProgram(
                generated, expectedPlanID: completingPlanID,
                expectedVersion: completingPlanVersion
            ) else {
                errorMessage = ATHLTHLocalization.choose(english: "The plan changed while this draft was being prepared. Close ATHLTH Coach and reopen the plan to generate a fresh draft.", norwegian: "Planen ble endret mens utkastet ble laget. Lukk ATHLTH Coach og åpne planen på nytt for å lage et nytt utkast.")
                return
            }

            if let planID = session.activePlan?.id {
                goalStore.setLinkedPlan(
                    planID,
                    goalIDs: selectedGoalIDs
                )
            }
        }

        onProgramCreatedPlanID?(mode == .generate
            ? generated.id : (completingPlanID ?? generated.id))
        onProgramCreated?()
        if isStandaloneCoachJourney && mode == .generate {
            clearPlanCoachCheckpoint()
            coachSavedPlan = generated
            coachJourneyStage = .ready
        } else {
            dismiss()
        }
    }

    @MainActor
    private func loadDefaultsIfNeeded() {
        guard !didLoadDefaults else { return }
        didLoadDefaults = true

        // One canonical, private athlete profile. Prefill only this draft;
        // edits here do not silently update the saved profile.
        let storedTrainingProfile = ATHLTHTrainingProfile.load(
            userID: session.profile.userID
        )
        let savedTrainingNotes = storedTrainingProfile.trainingNotes
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let savedLimitations = storedTrainingProfile.coachLimitationsSummary
            .trimmingCharacters(in: .whitespacesAndNewlines)
        savedProfileInjuryNotes = String(savedLimitations.prefix(1_200))
        // Do not use private profile notes in AI-bound requests by default.
        savedProfileTrainingNotes = String(savedTrainingNotes.prefix(700))
        if !savedLimitations.isEmpty {
            limitations = String(savedLimitations.prefix(1_200))
            // A private training profile never silently answers Coach's
            // injury question. The athlete can explicitly import notes.
            // An untouched standalone intake may remain entirely blank.
        }

        if !isStandaloneCoachJourney {
            trainingFocus = session.onboardingProfile?.trainingFocus ?? .generalFitness
        }
        if !isStandaloneCoachJourney,
           let saved = AccountLocalStorage.read(
                CoachIntakePreferences.self,
                name: "coach",
                userID: session.profile.userID
           ) {
            experience = saved.experience
            trainingFocus = saved.trainingFocus
            gymAccess = saved.gymAccess
            homeEquipment = saved.homeEquipment
            otherEquipment = saved.otherEquipment
            limitations = saved.limitations
            // Earlier Coach defaults may contain auto-imported profile notes.
            // Require an explicit choice again before sending notes to AI.
            coachFocusNotes = ""
            currentSessionsPerWeek = saved.currentSessionsPerWeek
            useProfileInterests = saved.useProfileInterests
            availableDays = saved.availableDays
            sessionsPerWeek = min(max(saved.sessionsPerWeek, 1), max(availableDays.count, 1))
            sessionDurationMinutes = min(max(saved.sessionDurationMinutes, 20), 180)
        }

        // The profile is the default source. A saved Coach intake draft can
        // still supply non-profile fields, but must not override it with
        // an unrelated, older injury statement.
        if !savedLimitations.isEmpty {
            limitations = String(savedLimitations.prefix(1_200))
        }
        shareLimitationsWithAI = false

        if mode == .generate {
            startDate = singleWorkoutDate.map { Calendar.current.startOfDay(for: $0) }
                ?? session.suggestedTrainingPlanStartDate
            if isSingleWorkout, let date = singleWorkoutDate {
                standaloneIntake.restrictToSingleWorkout(on: date)
                weekCount = 1
                sessionsPerWeek = 1
                availableDays = standaloneIntake.availableDays
            }
            endDate = Calendar.current.date(
                byAdding: .weekOfYear,
                value: max(weekCount, 1),
                to: startDate
            ) ?? startDate
        }

        if mode == .complete,
           let plan = session.activePlan {
            completingPlanID = plan.id
            completingPlanVersion = plan.version
            weekCount = max(plan.weeks.count, 1)
            startDate = plan.startDate
                ?? Calendar.current.startOfDay(for: Date())
            endDate = Calendar.current.date(
                byAdding: .day,
                value: max(weekCount * 7 - 1, 0),
                to: startDate
            ) ?? startDate

            let linked = goalStore.goals.filter {
                $0.linkedTrainingPlanID == plan.id
            }
            if !linked.isEmpty {
                selectedGoalIDs = Set(linked.map(\.id))
            }
        }

        if mode == .generate,
           let seed {
            startDate =
                Calendar.current
                    .startOfDay(
                        for: seed.startDate
                    )
            weekCount =
                min(
                    max(seed.weekCount, 1),
                    52
                )
            endDate =
                Calendar.current.date(
                    byAdding: .day,
                    value:
                        max(
                            weekCount * 7 - 1,
                            0
                        ),
                    to: startDate
                ) ?? startDate
            availableDays =
                seed.availableDays.isEmpty
                    ? Set(1...7)
                    : seed.availableDays
            sessionsPerWeek =
                min(
                    max(
                        seed.sessionsPerWeek,
                        1
                    ),
                    max(
                        availableDays.count,
                        1
                    )
                )
            sessionDurationMinutes =
                min(
                    max(
                        seed.sessionDurationMinutes,
                        20
                    ),
                    180
                )
            trainingFocus =
                seed.trainingFocus
            limitations =
                seed.limitations.isEmpty ? limitations : seed.limitations
            coachFocusNotes =
                seed.coachFocusNotes.isEmpty ? coachFocusNotes : seed.coachFocusNotes
            selectedGoalIDs =
                seed.selectedGoalIDs

            if let seededGymAccess =
                    seed.gymAccess,
               !seededGymAccess.isEmpty {
                gymAccess =
                    seededGymAccess
            }

            // All core plan questions were already collected by the wizard.
            // Advanced Coach intake remains available from the standalone
            // Coach entry, never as a second mandatory wizard here.
            showingQuestions = false
        }

    }
}

/// Monday = 1, Sunday = 7.
private func coachShortWeekday(_ day: Int) -> String {
    let names = ATHLTHLocalization.isNorwegian
        ? ["Man", "Tir", "Ons", "Tor", "Fre", "Lør", "Søn"]
        : ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    return names[min(max(day - 1, 0), 6)]
}
