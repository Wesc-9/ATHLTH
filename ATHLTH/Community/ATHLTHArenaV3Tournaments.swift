import SwiftUI

private enum ATHLTHTournamentInviteSource: String, CaseIterable, Identifiable {
    case friends, club, others
    var id: String { rawValue }
    var title: String {
        switch self {
        case .friends: return ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")
        case .club: return ATHLTHLocalization.choose(english: "Club", norwegian: "Klubb")
        case .others: return ATHLTHLocalization.choose(english: "Others", norwegian: "Andre")
        }
    }
    var icon: String {
        switch self {
        case .friends: return "person.2"
        case .club: return "shield"
        case .others: return "magnifyingglass"
        }
    }
}

/// Non-observable bookkeeping: scrolling and debounce work must not
/// invalidate the entire competition editor.
@MainActor
private final class ATHLTHCompetitionRulesWork {
    var scrollID: String?
    /// Where the next scroll view starts. Changing tab starts at the top.
    var startScrollID: String?
    var pendingCheckpoint: Task<Void, Never>?
    init(scrollID: String?) {
        self.scrollID = scrollID
        startScrollID = scrollID
    }

    func cancelCheckpoint() {
        pendingCheckpoint?.cancel()
        pendingCheckpoint = nil
    }
}

/// SwiftUI scroll bindings can change repeatedly during a drag. Keep that
/// state in this small container, not in the editor or its presenting screen.
private struct ATHLTHCompetitionRulesScroll<Content: View>: View {
    let work: ATHLTHCompetitionRulesWork
    let content: Content
    @State private var scrollID: String?

    init(work: ATHLTHCompetitionRulesWork, @ViewBuilder content: () -> Content) {
        self.work = work
        self.content = content()
        _scrollID = State(initialValue: work.startScrollID)
    }

    var body: some View {
        ScrollView {
            content
        }
        .scrollPosition(id: $scrollID, anchor: .top)
        .onChange(of: scrollID) { _, value in
            if let value { work.scrollID = value }
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollIndicators(.hidden)
    }
}

struct ATHLTHTournamentCreator: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore

    let preset: ATHLTHTournamentFormat
    let fixedClubID: UUID?
    let isSingleEvent: Bool
    let isDuel: Bool
    let continuationParentID: UUID?
    let continuationSeasonNumber: Int?
    private var isRematch: Bool { isDuel && continuationParentID != nil }
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingExerciseLibrary = false
    @State private var exerciseTemplatesOnly: Bool? = nil
    @State private var exerciseCuratedPresets = false
    @State private var exercisePickerActivity: ATHLTHTournamentActivity?
    @State private var pendingCustomActivity: ATHLTHTournamentActivity?
    private struct CompetitionCardioSelection {
        let activity: ATHLTHTournamentActivity
        let choice: ATHLTHCardioChoice
    }
    @State private var pendingLibraryCardio: CompetitionCardioSelection?
    @State private var showingCardioLibrary = false
    @State private var editingCardio: ATHLTHCompetitionCardioEdit?
    @State private var editingDistance: ATHLTHCompetitionCardioEdit?
    @State private var cardioError: String?
    /// The single sprint or distance of an older draft, added to the list once.
    @State private var earlierTarget: ATHLTHCompetitionCardioTarget?
    @State private var cardioForInterval = false
    @State private var showingCompetitionFormats = false
    @State private var selectedCompetitionFormat: WorkoutBlockGroupKind?
    @State private var pendingTimedFormat = false
    /// Opens the running sheet directly at the targets for this choice.
    @State private var cardioStart: CompetitionCardioSelection?
    @State private var pendingCardioSetup: CompetitionCardioSelection?
    @State private var setupTab: ATHLTHCompetitionSetupTab
    @State private var showsAllRules: Bool
    @State private var recentRivals: [UUID] = []
    @State private var coachReplacesSelection = false
    @State private var coachReplacementIDs: [UUID] = []
    @State private var showAdvancedScoring = false
    @State private var timedStrengthSeconds = 60
    @State private var showTimedStrength = false
    private struct CompetitionEditSnapshot: Equatable {
        let settings: ATHLTHTournamentCompetitionSettings
        let mode: ATHLTHTournamentExerciseMode
        let count: Int
        let activities: Set<ATHLTHTournamentActivity>
        let proof: ATHLTHTournamentProofMode
    }
    @State private var editUndo: CompetitionEditSnapshot?
    @State private var editRedo: CompetitionEditSnapshot?
    @State private var editExpected: CompetitionEditSnapshot?
    private var editSnapshot: CompetitionEditSnapshot {
        CompetitionEditSnapshot(settings: competitionSettings, mode: exerciseMode, count: exerciseCount,
            activities: allowedActivities, proof: proofMode)
    }
    @State private var showingDuelRoute = false
    @State private var showingReviewHelp = false
    @State private var showingScoringHelp = false
    @State private var routeMeasureActivity: ATHLTHTournamentActivity = .running
    @State private var pendingGroupFormat: WorkoutBlockGroupKind?
    @State private var showGroupFormatScoring = false
    @State private var groupFormatMeasure: ATHLTHCompetitionMeasure = .mostReps
    @State private var groupFormatRepetitions = 10
    @State private var editingMeasure: ATHLTHCompetitionMeasureDraft?
    @State private var convertingLibraryID: UUID?
    @State private var replacingLibraryID: UUID?
    @State private var pendingHoldDraft: ATHLTHCompetitionMeasureDraft?
    private var plannedMeasures: [ATHLTHCompetitionMeasureDraft] { competitionSettings.race.plannedMeasures }
    private var totalExerciseCount: Int {
        (competitionSettings.selectedExerciseIDs?.count ?? 0) + plannedMeasures.count +
            (competitionSettings.race.routeID != nil && competitionSettings.race.routeExerciseID == nil ? 1 : 0)
    }
    private var resolvedExerciseCount: Int { usesExplicitExercises ? totalExerciseCount : exerciseCount }

    private func saveMeasure(_ value: ATHLTHCompetitionMeasureDraft) {
        guard value.isValid, competitionLibraryActivities.contains(value.activity) else { return }
        if value.routeID != nil && ATHLTHCompetitionMeasure.route.contains(value.measure) {
            applyRouteMeasure(value)
            return
        }
        allowedActivities.insert(value.activity)
        // Editing the ordinary repetitions rule must not turn a working
        // competition into an unsupported custom draft.
        if let id = convertingLibraryID, value.measure == .mostReps,
           value.effectiveLoadMode == .individual, value.attempts == 1,
           (value.executionRules ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var weights = competitionSettings.race.exerciseWeights ?? [:]
            weights[ATHLTHCompetitionRaceRules.key(id)] = value.pointsWeight
            competitionSettings.race.exerciseWeights = weights
            convertingLibraryID = nil
            return
        }
        if let target = publishableCardioTarget(value) {
            if plannedMeasures.contains(where: { $0.id == value.id }) { removeMeasure(value.id) }
            addCardio(target)
            convertingLibraryID = nil
            return
        }
        var items = plannedMeasures
        if let index = items.firstIndex(where: { $0.id == value.id }) {
            items[index] = value
        } else {
            guard totalExerciseCount < 12 || convertingLibraryID != nil else { return }
            if let id = convertingLibraryID {
                competitionSettings.selectedExerciseIDs?.removeAll { $0 == id }
                // The catalog identity did not change. Keep the agreed venue.
                competitionSettings.race.scoringGoals?.removeValue(forKey: ATHLTHCompetitionRaceRules.key(id))
                competitionSettings.race.exerciseWeights?.removeValue(forKey: ATHLTHCompetitionRaceRules.key(id))
            }
            items.append(value)
        }
        competitionSettings.race.measureDrafts = items
        if competitionSettings.selectedExerciseIDs == nil { competitionSettings.selectedExerciseIDs = [] }
        competitionSettings.coachExerciseIDs = []
        exerciseMode = .owner
        exerciseCount = totalExerciseCount
        convertingLibraryID = nil
    }

    /// Fixed exercises decide the disciplines, so nobody has to choose both.
    /// Nil while something is unknown or the disciplines are chosen by hand.
    private var exerciseDerivedActivities: Set<ATHLTHTournamentActivity>? {
        guard fixedActivity == nil, usesExplicitExercises, totalExerciseCount > 0,
              competitionSettings.race.discipline == .workout else { return nil }
        var result = Set(plannedMeasures.map(\.activity))
        if competitionSettings.race.routeID != nil {
            result.insert(competitionSettings.race.routeActivity ?? .running)
        }
        for id in competitionSettings.selectedExerciseIDs ?? [] {
            guard let activity = exerciseActivities[id] else { return nil }
            result.insert(activity)
        }
        return result
    }

    private var choosesActivitiesByHand: Bool {
        fixedActivity == nil && !(usesExplicitExercises && competitionSettings.race.discipline == .workout)
    }

    private func removeMeasure(_ id: UUID) {
        if let libraryID = plannedMeasures.first(where: { $0.id == id })?.libraryID {
            competitionSettings.exerciseEnvironments.removeValue(forKey: libraryID)
        }
        let remaining = plannedMeasures.filter { $0.id != id }
        competitionSettings.race.measureDrafts = remaining.isEmpty ? nil : remaining
        exerciseCount = totalExerciseCount
    }
    @State private var expandedScoringExample = false
    @State private var rulesWork: ATHLTHCompetitionRulesWork
    @State private var isReviewing = false
    private var liveSummary: Bool { ATHLTHCompetitionWorkspacePolicy.usesLiveSummary }
    private var showsReviewScreen: Bool { isReviewing && !liveSummary }
    private var showsSendAction: Bool { liveSummary || showsReviewScreen }
    private static let reviewCheckpointPrefix = "summary:"
    private var checkpointScrollID: String? {
        showsReviewScreen ? Self.reviewCheckpointPrefix + (rulesWork.scrollID ?? "") : rulesWork.scrollID
    }

    /// Review may include a valid draft with an unsupported measurement.
    /// Publication still requires all of the stricter server-backed rules.
    private var canReview: Bool {
        entrySetupIssue == nil &&
        effectiveTitle.count >= 3 &&
        ATHLTHTournamentActivity.canCreate(with: allowedActivities) &&
        (isDuel ? participantCount == 2 : participantCount >= (isSingleEvent ? 3 : format == .cup ? 4 : 2)) &&
        (!usesExplicitExercises || totalExerciseCount > 0) &&
        !publishing
    }

    private var reviewHint: String {
        if let entrySetupIssue { return entrySetupIssue }
        if effectiveTitle.count < 3 { return ATHLTHLocalization.choose(english: "Add a name for the competition.", norwegian: "Legg til et navn på konkurransen.") }
        if usesExplicitExercises && totalExerciseCount == 0 { return ATHLTHLocalization.choose(english: "Add at least one competition exercise.", norwegian: "Legg til minst én konkurranseøvelse.") }
        if !ATHLTHTournamentActivity.canCreate(with: allowedActivities) { return ATHLTHLocalization.choose(english: "Choose at least one available activity.", norwegian: "Velg minst én tilgjengelig treningsform.") }
        if isDuel && participantCount != 2 { return ATHLTHLocalization.choose(english: "Choose one opponent.", norwegian: "Velg én motstander.") }
        if participantCount < (isSingleEvent ? 3 : format == .cup ? 4 : 2) && !isDuel { return ATHLTHLocalization.choose(english: "Add more participants.", norwegian: "Legg til flere deltakere.") }
        if usesExplicitExercises && totalExerciseCount == 0 { return ATHLTHLocalization.choose(english: "Add at least one competition exercise.", norwegian: "Legg til minst én konkurranseøvelse.") }
        return ATHLTHLocalization.choose(english: "Finish setting up the competition.", norwegian: "Fullfør konkurranseoppsettet.")
    }

    private func showReview() {
        guard canReview else { return }
        errorMessage = nil
        isReviewing = true
        checkpoint()
    }

    private func returnToRules() {
        guard !publishing else { return }
        rulesWork.startScrollID = rulesWork.scrollID
        isReviewing = false
        errorMessage = nil
        checkpoint()
    }
    @State private var draftID: UUID
    @State private var draftCreatedAt: Date
    @State private var rematchNames: [UUID: String] = [:]
    @State private var exerciseMetrics: [UUID: String] = [:]
    @State private var exerciseDetails: [UUID: ATHLTHTournamentExerciseSearchResult] = [:]
    @State private var exerciseActivities: [UUID: ATHLTHTournamentActivity] = [:]
    private var usesExplicitExercises: Bool { isRematch || competitionSettings.selectedExerciseIDs != nil || competitionSettings.race.effectiveScoringMode.needsGoal }
    private var manualPublicationReady: Bool {
        exerciseMode == .owner && proofMode == .opponent &&
        competitionSettings.race.manualPublication(
            selectedIDs: competitionSettings.selectedExerciseIDs ?? [], allowed: allowedActivities,
            singleEvent: isSingleEvent) != nil
    }

    private var scoringValid: Bool {
        guard competitionSettings.race.discipline == .workout else { return true }
        guard proofMode == .opponent else { return false }
        let ids = competitionSettings.selectedExerciseIDs ?? []
        if ids.contains(where: { id in
            guard let activity = exerciseActivities[id] else { return true }
            return !activity.isAvailableForCreation || !allowedActivities.contains(activity) ||
                exerciseDetails[id]?.hasSupportedMetric != true
        }) { return false }
        if !plannedMeasures.isEmpty {
            return manualPublicationReady && totalExerciseCount > 0
        }
        if usesExplicitExercises && (ids.isEmpty || exerciseMode != .owner) { return false }
        if competitionSettings.race.effectiveScoringMode.needsGoal {
            return ids.allSatisfy { competitionSettings.race.goal(for: $0).map { $0.isFinite && $0 > 0 } == true }
        }
        return true
    }
    @State private var rematchSearchError: String?
    @State private var exerciseDetailsRetry = 0
    @State private var reviewProfiles: [UUID: SocialProfileCard] = [:]
    /// Sports chosen from Quick Train cannot silently change to another mode.
    let fixedActivity: ATHLTHTournamentActivity?
    /// Entry flows choose a single competition format. The detailed rules
    /// screen must not silently switch a group league into a cup.
    let restrictFormat: Bool
    let fixedInvitees: [ATHLTHTournamentParticipant]?
    // The standard competition entry supplies initial invitees, but editing
    // the roster takes place here. Other fixed-invitee callers stay locked.
    let entryFormat: ATHLTHCompetitionFormat?
    let entryHasRouteHint: Bool
    let fixedStartMode: ATHLTHCompetitionStartMode?
    let fixedStartDate: Date?
    let onBack: ((ATHLTHTournamentDraft) -> Void)?
    let automaticDuelName: Bool
    let onCheckpoint: ((ATHLTHTournamentDraft, String?) -> Void)?
    let onSave: (ATHLTHTournamentDraft) -> Void
    let onPublished: ((UUID) -> Void)?
    private let tournamentCloud = ATHLTHTournamentCloudService()

    @State private var publishing = false
    @State private var format: ATHLTHTournamentFormat
    @State private var title = ""
    @State private var groupSize = 4
    @State private var qualifiersPerGroup = 2
    @State private var allowedActivities: Set<ATHLTHTournamentActivity> = []
    @State private var rulesAuthority: ATHLTHTournamentRulesAuthority = .owner
    @State private var cadenceDays = 7
    @State private var completionHours = 48
    @State private var rotationMode: ATHLTHTournamentRotationMode = .all
    @State private var restWeekdays: Set<Int> = []
    @State private var winPoints = 3
    @State private var drawPoints = 1
    @State private var competitionSettings = ATHLTHTournamentCompetitionSettings()
    @State private var invitationPaceMode = "none"
    @State private var invitationPaceText = ""
    @State private var showingCompetitionCoach = false
    @State private var showingTemplatePicker = false
    @State private var showingSaveTemplate = false
    @State private var templateName = ""
    @State private var templateSaving = false
    @State private var allowExtensions = true
    @State private var publicResults = false
    @State private var proofMode: ATHLTHTournamentProofMode = .opponent
    @State private var exerciseMode: ATHLTHTournamentExerciseMode = .owner
    @State private var exerciseCount = 4
    @State private var proposalsCloseAt =
        Date().addingTimeInterval(2 * 86_400)
    @State private var votesCloseAt =
        Date().addingTimeInterval(3 * 86_400)
    @State private var approvePlayerChanges = false
    @State private var warmupRounds: [ATHLTHTournamentWarmupRound] = []
    @State private var selectedSeasonID: UUID?
    @State private var clubSeasons: [ATHLTHArenaClubSeason] = []
    @State private var showingSeasonCreation = false
    @State private var inviteSource: ATHLTHTournamentInviteSource = .friends
    @State private var chosenIDs: Set<UUID> = []
    @State private var chosenNames: [UUID: String] = [:]
    @State private var clubs: [ATHLTHArenaClubChoice] = []
    @State private var selectedClubID: UUID?
    @State private var clubAthletes: [ATHLTHArenaClubAthlete] = []
    @State private var search = ""
    @State private var discovered: [SocialProfileCard] = []
    @State private var errorMessage: String?
    @State private var busy = false

    private let directory = ATHLTHArenaClubDirectory()
    private let seasonCloud = ATHLTHArenaCloudService()

    private var activeClubID: UUID? {
        fixedClubID ?? (inviteSource == .club ? selectedClubID : nil)
    }

    init(
        preset: ATHLTHTournamentFormat,
        fixedClubID: UUID?,
        fixedActivity: ATHLTHTournamentActivity? = nil,
        singleEventMode: Bool = false,
        duelMode: Bool = false,
        initialTitle: String? = nil,
        continuation: ATHLTHTournamentDraft? = nil,
        fixedInvitees: [ATHLTHTournamentParticipant]? = nil,
        entryFormat: ATHLTHCompetitionFormat? = nil,
        entryHasRouteHint: Bool = false,
        fixedStartMode: ATHLTHCompetitionStartMode? = nil,
        fixedStartDate: Date? = nil,
        initialActivity: ATHLTHTournamentActivity? = nil,
        initialExerciseIDs: [UUID]? = nil,
        weeklyFriendChallenge: Bool = false,
        onBack: ((ATHLTHTournamentDraft) -> Void)? = nil,
        automaticDuelName: Bool = false,
        restoredScrollID: String? = nil,
        onCheckpoint: ((ATHLTHTournamentDraft, String?) -> Void)? = nil,
        onPublished: ((UUID) -> Void)? = nil,
        onSave: @escaping (ATHLTHTournamentDraft) -> Void
    ) {
        self.preset = preset
        self.fixedClubID = fixedClubID
        self.isDuel = continuation?.competitionSettings.race.duelMode == true || duelMode
        self.continuationParentID = continuation?.competitionSettings.race.previousCompetitionID
        self.continuationSeasonNumber = continuation?.competitionSettings.race.seasonNumber
        self.isSingleEvent = continuation?.singleEventMode ?? (singleEventMode || duelMode)
        self.fixedActivity = fixedActivity
        self.restrictFormat = fixedActivity != nil || continuation != nil || fixedInvitees != nil
        self.fixedInvitees = fixedInvitees
        self.entryFormat = entryFormat
        self.entryHasRouteHint = entryHasRouteHint
        self.fixedStartMode = fixedStartMode
        self.fixedStartDate = fixedStartDate
        self.onBack = onBack
        self.automaticDuelName = automaticDuelName
        self.onCheckpoint = onCheckpoint
        let restoringReview = restoredScrollID?.hasPrefix(Self.reviewCheckpointPrefix) == true
        _isReviewing = State(initialValue: restoringReview && !ATHLTHCompetitionWorkspacePolicy.usesLiveSummary)
        let restoredRule = restoringReview
            ? String((restoredScrollID ?? "").dropFirst(Self.reviewCheckpointPrefix.count))
            : restoredScrollID
        _rulesWork = State(initialValue: ATHLTHCompetitionRulesWork(scrollID: restoredRule == "" || restoredRule == "review" ? nil : restoredRule))
        let setupTabs = ATHLTHCompetitionSetupTab.available(
            hasParticipants: entryFormat != nil || fixedInvitees == nil)
        let restoredTab = restoredRule.flatMap { ATHLTHCompetitionSetupTab.containing(
            scrollID: $0, isDuel: continuation?.competitionSettings.race.duelMode == true || duelMode) }
        _showsAllRules = State(initialValue: restoredTab == .rules && restoredRule != ATHLTHCompetitionSetupTab.rules.firstScrollID)
        _setupTab = State(initialValue: restoredTab.flatMap { setupTabs.contains($0) ? $0 : nil } ?? setupTabs[0])
        _draftID = State(initialValue: continuation?.id ?? UUID())
        _draftCreatedAt = State(initialValue: continuation?.createdAt ?? Date())
        self.onSave = onSave
        self.onPublished = onPublished
        _format = State(initialValue:
            (continuation?.singleEventMode ?? (singleEventMode || duelMode))
                ? .league : (continuation?.format ?? preset))
        _title = State(initialValue: initialTitle ?? continuation?.title ?? "")
        _groupSize = State(initialValue: continuation?.groupSize ?? 4)
        _qualifiersPerGroup = State(initialValue:
            continuation?.qualifiersPerGroup ?? 2)
        _allowedActivities = State(initialValue:
            Set(continuation?.allowedActivities ??
                fixedActivity.map { [$0] } ?? initialActivity.map { [$0] } ?? []))
        _rulesAuthority = State(initialValue:
            continuation?.rulesAuthority ?? .owner)
        _cadenceDays = State(initialValue:
            continuation?.cadenceDays ?? 7)
        _completionHours = State(initialValue:
            continuation?.completionHours ?? 48)
        _rotationMode = State(initialValue:
            continuation?.rotationMode ?? .all)
        _restWeekdays = State(initialValue:
            Set(continuation?.restWeekdays ?? []))
        _winPoints = State(initialValue:
            continuation?.winPoints ?? 3)
        _drawPoints = State(initialValue:
            continuation?.drawPoints ?? 1)
        var initialSettings = continuation?.competitionSettings ?? .init()
        initialSettings.normalizeEditorSelections()
        if duelMode || continuation?.competitionSettings.race.duelMode == true {
            initialSettings.race.duelMode = true
            if continuation == nil { initialSettings.selectedExerciseIDs = initialExerciseIDs ?? [] }
            initialSettings.race.discipline = .workout
            initialSettings.unansweredPolicy = .cancel
            initialSettings.invitationPermission = .admin
            initialSettings.joinApproval = .admin
        }
        // The same exercise list in a duel, shared competition, league and cup.
        _earlierTarget = State(initialValue: initialSettings.useExerciseList(
            activities: Set(continuation?.allowedActivities ?? [])))
        if continuation == nil && !duelMode { initialSettings.selectedExerciseIDs = initialExerciseIDs ?? [] }
        if weeklyFriendChallenge && continuation == nil {
            let calendar = Calendar.current
            let start = calendar.date(byAdding: .day, value: 2, to: Date()) ?? Date().addingTimeInterval(172_800)
            initialSettings.startMode = .scheduled
            initialSettings.startsAt = start
            initialSettings.endsAt = calendar.date(byAdding: .day, value: 7, to: start)
            initialSettings.invitationDays = 1
            if ATHLTHTournamentCadence.completionHours.contains(168) {
                initialSettings.completionHours = 168
            }
        }
        if let fixedStartMode {
            initialSettings.startMode = fixedStartMode
            initialSettings.startsAt = fixedStartDate
        }
        _competitionSettings = State(initialValue: initialSettings)
        _allowExtensions = State(initialValue:
            continuation?.allowExtensions ?? true)
        _publicResults = State(initialValue:
            continuation?.publicResults ?? false)
        _proofMode = State(initialValue:
            continuation?.proofMode ?? .opponent)
        _exerciseMode = State(initialValue:
            continuation?.exerciseMode ?? .owner)
        _exerciseCount = State(initialValue:
            (initialSettings.selectedExerciseIDs.map { $0.count + initialSettings.race.plannedMeasures.count }) ?? continuation?.exerciseCount ?? (duelMode ? 0 : 4))
        _approvePlayerChanges = State(initialValue:
            continuation?.approvePlayerChanges ?? false)
        _warmupRounds = State(initialValue:
            continuation?.warmupRounds ?? [])
        _selectedSeasonID = State(initialValue: continuation?.seasonID)
        _proposalsCloseAt = State(initialValue:
            continuation?.proposalsCloseAt ??
                Date().addingTimeInterval(2 * 86_400))
        _votesCloseAt = State(initialValue:
            continuation?.votesCloseAt ??
                Date().addingTimeInterval(3 * 86_400))
        _chosenIDs = State(initialValue: Set(
            fixedInvitees?.map(\.id) ?? continuation?.participants.map(\.id).filter {
                $0 != continuation?.ownerID
            } ?? []
        ))
        var previousNames: [UUID: String] = [:]
        for athlete in fixedInvitees ?? continuation?.participants ?? [] {
            previousNames[athlete.id] = athlete.username
        }
        _chosenNames = State(initialValue: previousNames)
        _selectedClubID = State(initialValue:
            fixedInvitees == nil ? fixedClubID ?? continuation?.clubID : nil)
        _inviteSource = State(initialValue:
            fixedInvitees != nil || (fixedClubID ?? continuation?.clubID) == nil ? .friends : .club)
    }

    private var participantCount: Int { 1 + chosenIDs.count }

    private var athletes: [ATHLTHTournamentParticipant] {
        let ownHandle = session.profile.username.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = ATHLTHTournamentParticipant(
            id: session.profile.userID,
            username: ownHandle.isEmpty ? ATHLTHLocalization.choose(english: "You", norwegian: "Du") : ownHandle
        )
        return [current] + chosenIDs.sorted { $0.uuidString < $1.uuidString }
            .map { id in
                ATHLTHTournamentParticipant(
                    id: id, username: chosenNames[id] ?? ATHLTHLocalization.choose(english: "Athlete", norwegian: "Utøver")
                )
            }
    }

    private var effectiveTitle: String {
        if entryFormat != nil {
            let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? entrySuggestedTitle : clean
        }
        if automaticDuelName && isDuel {
            let roster = athletes
            return ATHLTHCompetitionCreationPolicy.duelName(owner: roster.first?.username ?? ATHLTHLocalization.choose(english: "You", norwegian: "Du"), opponent: roster.dropFirst().first?.username, branches: titleBranches, exercises: titleExercises)
        }
        return String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
    }

    private var titleBranches: [String] {
        ATHLTHTournamentActivity.allCases.filter { allowedActivities.contains($0) }.map(\.title)
    }

    /// Names of the chosen exercises, in the language the app shows them in.
    private var titleExercises: [String] {
        let library = (competitionSettings.selectedExerciseIDs ?? []).compactMap { id -> String? in
            exerciseLibrary.entry(withID: id).map { exerciseLibrary.localizedExerciseName($0) }
                ?? exerciseDetails[id]?.name
        }
        return library + plannedMeasures.compactMap(\.libraryName)
    }

    private var entrySuggestedTitle: String {
        guard isDuel else {
            guard let entryFormat else { return "" }
            return ATHLTHCompetitionCreationPolicy.groupName(
                format: entryFormat.title, branches: titleBranches, exercises: titleExercises)
        }
        let roster = athletes
        return ATHLTHCompetitionCreationPolicy.duelName(
            owner: roster.first?.username ?? ATHLTHLocalization.choose(english: "You", norwegian: "Du"),
            opponent: roster.dropFirst().first?.username,
            branches: titleBranches, exercises: titleExercises)
    }

    private var entrySelectedPeople: [SocialProfileCard] {
        social.mutualFollows.filter { chosenIDs.contains($0.userID) }
    }

    private var entryUnavailableIDs: Set<UUID> {
        chosenIDs.subtracting(entrySelectedPeople.map(\.userID))
    }

    private var entrySetupIssue: String? {
        guard let entryFormat else { return nil }
        return ATHLTHCompetitionCreationPolicy.setupIssue(
            name: effectiveTitle, ownerID: session.profile.userID,
            opponents: chosenIDs, availableFriends: Set(entrySelectedPeople.map(\.userID)),
            format: entryFormat)
    }

    private var publicationIssue: String? {
        if let entrySetupIssue { return entrySetupIssue }
        if effectiveTitle.count < 3 { return ATHLTHLocalization.choose(english: "Add a name for the competition.", norwegian: "Legg til et navn på konkurransen.") }
        if busy { return ATHLTHLocalization.choose(english: "The participant list is updating.", norwegian: "Deltakerlisten oppdateres.") }
        if usesExplicitExercises && totalExerciseCount == 0 { return ATHLTHLocalization.choose(english: "Add at least one competition exercise.", norwegian: "Legg til minst én konkurranseøvelse.") }
        if !ATHLTHTournamentActivity.canCreate(with: allowedActivities) { return ATHLTHLocalization.choose(english: "Choose available competition disciplines.", norwegian: "Velg tilgjengelige konkurransegrener.") }
        if (isDuel ? participantCount != 2 : participantCount < (isSingleEvent ? 3 : format == .cup ? 4 : 2)) { return ATHLTHLocalization.choose(english: "Check the number of participants.", norwegian: "Kontroller antall deltakere.") }
        if let issue = competitionSettings.validationIssue { return issue }
        if !plannedMeasures.isEmpty && !manualPublicationReady {
            if plannedMeasures.contains(where: { $0.activity == .running || $0.activity == .walking }) {
                return ATHLTHLocalization.choose(english: "Custom cardio targets can be saved as a draft. Choose an approved distance or time target to send the invitation.", norwegian: "Egendefinerte kondisjonsmål kan lagres som utkast. Velg et godkjent distanse- eller tidsmål for å sende invitasjonen.")
            }
            if proofMode != .opponent { return ATHLTHLocalization.choose(english: "Choose manual result approval.", norwegian: "Velg manuell resultatgodkjenning.") }
            if exerciseMode != .owner { return ATHLTHLocalization.choose(english: "Choose a fixed exercise list.", norwegian: "Velg en fast øvelsesliste.") }
            if competitionSettings.race.recordingDevice != .any { return ATHLTHLocalization.choose(english: "Custom strength targets require any recording device to be allowed.", norwegian: "Tilpassede styrkemål krever valgfri registreringsenhet.") }
            if competitionSettings.race.effectiveScoringMode.needsGoal { return ATHLTHLocalization.choose(english: "Choose a scoring model without a separate target value for custom strength targets.", norwegian: "Velg en poengmodell uten separat måltall for tilpassede styrkemål.") }
            return ATHLTHLocalization.choose(english: "Check the target rules, and that each library exercise is only selected once.", norwegian: "Kontroller målereglene og at hver bibliotekøvelse bare er valgt én gang.")
        }
        if !competitionSettings.race.isOperational && !manualPublicationReady { return ATHLTHLocalization.choose(english: "The selected competition format or recording requirement is not supported yet.", norwegian: "Valgt konkurranseform eller registreringskrav støttes ikke ennå.") }
        if usesExplicitExercises && totalExerciseCount == 0 { return ATHLTHLocalization.choose(english: "Add at least one competition exercise.", norwegian: "Legg til minst én konkurranseøvelse.") }
        if !competitionSettings.environmentsCanPublish(activities: allowedActivities) { return ATHLTHLocalization.choose(english: "Choose a shared training environment. Individual environment requirements cannot be published yet.", norwegian: "Velg et felles treningsmiljø. Individuelle miljøkrav kan foreløpig ikke publiseres.") }
        if !competitionSettings.environmentsValid(activities: allowedActivities, exerciseActivities: exerciseActivities) { return ATHLTHLocalization.choose(english: "Check the training environment for each exercise.", norwegian: "Kontroller treningsmiljøet for hver øvelse.") }
        if !scoringValid {
            if let missing = (competitionSettings.selectedExerciseIDs ?? []).first(where: { exerciseDetails[$0] == nil }) {
                return ATHLTHLocalization.choose(english: "Missing exercise details for ", norwegian: "Mangler øvelsesdetaljer for ") + (rematchNames[missing] ?? ATHLTHLocalization.choose(english: "a selected exercise", norwegian: "en valgt øvelse")) + ATHLTHLocalization.choose(english: ". Try loading the exercise again.", norwegian: ". Prøv å hente øvelsen på nytt.")
            }
            return ATHLTHLocalization.choose(english: "Check the result measure and result approval.", norwegian: "Kontroller resultatmål og resultatgodkjenning.")
        }
        if isRematch && (exerciseMode != .owner || resolvedExerciseCount == 0) { return ATHLTHLocalization.choose(english: "Choose exercises for the rematch.", norwegian: "Velg øvelser til rematchen.") }
        if isSingleEvent && competitionSettings.race.discipline == .workout && proofMode == .verified { return ATHLTHLocalization.choose(english: "Choose manual result approval.", norwegian: "Velg manuell resultatgodkjenning.") }
        if !competitionSettings.coachExerciseIDs.isEmpty &&
            (exerciseMode != .owner || competitionSettings.coachExerciseIDs.count != resolvedExerciseCount) { return ATHLTHLocalization.choose(english: "Check the Coach exercises.", norwegian: "Kontroller Coach-øvelsene.") }
        if fixedActivity.map({ allowedActivities != Set([$0]) }) == true { return ATHLTHLocalization.choose(english: "The competition discipline must match the selected activity.", norwegian: "Konkurransens gren må samsvare med valgt aktivitet.") }
        if !isSingleEvent && !ATHLTHTournamentCadence.options.contains(cadenceDays) { return ATHLTHLocalization.choose(english: "Choose a valid round interval.", norwegian: "Velg et gyldig rundeintervall.") }
        if inviteSource == .club && selectedClubID == nil { return ATHLTHLocalization.choose(english: "Choose a club.", norwegian: "Velg klubb.") }
        if exerciseMode == .vote && !(proposalsCloseAt > Date().addingTimeInterval(120) && votesCloseAt > proposalsCloseAt && votesCloseAt < Date().addingTimeInterval(30 * 86_400)) { return ATHLTHLocalization.choose(english: "Check the deadlines for suggestions and voting.", norwegian: "Kontroller fristene for forslag og avstemning.") }
        return nil
    }

    private var publishHint: String { publicationIssue ?? "" }

    private var canSaveTemplate: Bool {
        effectiveTitle.count >= 3 &&
        ATHLTHTournamentActivity.canCreate(with: allowedActivities) && competitionSettings.isValid &&
        plannedMeasures.allSatisfy { allowedActivities.contains($0.activity) } &&
        competitionSettings.environmentsValid(activities: allowedActivities, exerciseActivities: exerciseActivities) &&
        !templateSaving && !publishing
    }

    private var canSave: Bool { publicationIssue == nil }

    var body: some View {
        NavigationStack {
            Group {
                if liveSummary {
                    ATHLTHCompetitionWorkspace(editor: AnyView(rulesScreen), summary: AnyView(preview))
                } else if showsReviewScreen {
                    reviewScreen
                } else {
                    rulesScreen
                }
            }
            .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
            .navigationTitle(showsReviewScreen ? ATHLTHLocalization.choose(english: "Summary", norwegian: "Sammendrag") : fixedInvitees == nil ? ATHLTHLocalization.choose(english: "New competition", norwegian: "Ny konkurranse") : ATHLTHLocalization.choose(english: "Competition", norwegian: "Konkurranse"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(showsReviewScreen ? ATHLTHLocalization.choose(english: "Back", norwegian: "Tilbake") : fixedInvitees == nil ? ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt") : ATHLTHLocalization.choose(english: "Back", norwegian: "Tilbake")) {
                        if showsReviewScreen {
                            returnToRules()
                        } else {
                            rulesWork.cancelCheckpoint()
                            let draft = makeDraft(forCheckpoint: true)
                            onCheckpoint?(draft, checkpointScrollID)
                            onBack?(draft)
                            dismiss()
                        }
                    }
                    .disabled(publishing)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            rulesWork.cancelCheckpoint()
                            onSave(makeDraft())
                            dismiss()
                        } label: {
                            Label(ATHLTHLocalization.choose(english: "Save as draft", norwegian: "Lagre som utkast"), systemImage: "tray.and.arrow.down")
                        }
                        Button {
                            templateName = effectiveTitle
                            showingSaveTemplate = true
                        } label: {
                            Label(ATHLTHLocalization.choose(english: "Save as template", norwegian: "Lagre som mal"), systemImage: "square.stack.3d.up")
                        }
                        .disabled(!canSaveTemplate)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .disabled(publishing)
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "Save options", norwegian: "Lagringsvalg"))
                    .accessibilityIdentifier("athlth-competition-save-menu")
                }
            }
            .safeAreaInset(edge: .bottom) { creationFooter }
            // Push inside the existing rules navigation stack rather than
            // attempting to present a second sheet over the rules modal.
            .navigationDestination(item: $editingMeasure) { value in
                ATHLTHCompetitionMeasureEditor(initial: value) { updated in
                    saveMeasure(updated)
                }
            }
        }
        .athlthStablePresentationBoundary()
        .sheet(isPresented: $showingExerciseLibrary.keepingPresentedWhenInactive(scenePhase), onDismiss: {
            replacingLibraryID = nil
            if let selection = pendingLibraryCardio {
                pendingLibraryCardio = nil
                openLibraryCardioMeasure(selection)
            } else if let hold = pendingHoldDraft {
                pendingHoldDraft = nil
                convertingLibraryID = nil
                editingMeasure = hold
            } else if let activity = pendingCustomActivity {
                pendingCustomActivity = nil
                convertingLibraryID = nil
                editingMeasure = ATHLTHCompetitionMeasureDraft(activity: activity, measure: .fastestDistance)
            }
            if pendingTimedFormat {
                pendingTimedFormat = false
                showTimedStrength = !timedStrengthIDs.isEmpty
            }
            if pendingGroupFormat != nil {
                showGroupFormatScoring = true
            }
        }) {
            let pickerActivities = exercisePickerActivity.map { Set([$0]) } ??
                (replacingLibraryID == nil ? competitionLibraryActivities : allowedActivities)
            ATHLTHCompetitionExercisePicker(allowed: pickerActivities,
                selected: Set(competitionSettings.selectedExerciseIDs ?? []).union(plannedMeasures.compactMap(\.libraryID)),
                templatesOnly: exerciseCuratedPresets ? false : exerciseTemplatesOnly,
                curatedPresets: exerciseCuratedPresets,
                selectionLimit: replacingLibraryID != nil ? 13 : 12,
                allowsHoldDrafts: replacingLibraryID == nil && !pendingTimedFormat,
                onLibraryCardio: replacingLibraryID == nil && exerciseTemplatesOnly == false && !exerciseCuratedPresets && !pendingTimedFormat
                    ? { activity, choice in
                        pendingLibraryCardio = CompetitionCardioSelection(activity: activity, choice: choice)
                    } : nil,
                onCustom: exercisePickerActivity.flatMap { activity in
                    (activity == .running || activity == .walking) ? { pendingCustomActivity = activity } : nil
                }) { item in
                var ids = competitionSettings.selectedExerciseIDs ?? []
                guard (totalExerciseCount < 12 || replacingLibraryID != nil),
                      !ids.contains(item.id), item.hasSupportedMetric,
                      item.activity.isAvailableForCreation, pickerActivities.contains(item.activity),
                      fixedActivity == nil || fixedActivity == item.activity else { return }
                guard replacingLibraryID == nil || allowedActivities.contains(item.activity) else { return }
                if !item.isActivityTemplate && item.metric == "time" {
                    guard replacingLibraryID == nil else { return }
                    pendingHoldDraft = ATHLTHCompetitionMeasureDraft(activity: .strength,
                        measure: .holdTime, libraryID: item.id, libraryName: item.name)
                    showingExerciseLibrary = false
                    return
                }
                allowedActivities.insert(item.activity)
                exerciseMode = .owner
                competitionSettings.coachExerciseIDs = []
                if let oldID = replacingLibraryID, let index = ids.firstIndex(of: oldID) {
                    ids[index] = item.id
                    let previousWeight = competitionSettings.race.weight(for: oldID)
                    competitionSettings.race.exerciseWeights?.removeValue(forKey: ATHLTHCompetitionRaceRules.key(oldID))
                    var weights = competitionSettings.race.exerciseWeights ?? [:]
                    weights[ATHLTHCompetitionRaceRules.key(item.id)] = previousWeight
                    competitionSettings.race.exerciseWeights = weights
                    competitionSettings.exerciseEnvironments.removeValue(forKey: oldID)
                    competitionSettings.race.scoringGoals?.removeValue(forKey: ATHLTHCompetitionRaceRules.key(oldID))
                    showingExerciseLibrary = false
                } else {
                    ids.append(item.id)
                }
                rematchNames[item.id] = item.name
                exerciseMetrics[item.id] = item.metric
                exerciseDetails[item.id] = item
                exerciseActivities[item.id] = item.activity
                competitionSettings.selectedExerciseIDs = ids
                exerciseCount = totalExerciseCount
            }
        }
        .athlthStablePresentationBoundary()
        .sheet(isPresented: $showingCardioLibrary.keepingPresentedWhenInactive(scenePhase), onDismiss: {
            if let selection = pendingLibraryCardio {
                pendingLibraryCardio = nil
                applyCardioSelection(selection, interval: cardioForInterval)
            }
            cardioForInterval = false
            cardioStart = nil
            if let setup = pendingCardioSetup {
                pendingCardioSetup = nil
                convertingLibraryID = nil
                editingMeasure = ATHLTHCompetitionMeasureDraft(activity: setup.activity,
                    measure: .fastestDistance, cardioChoice: setup.choice,
                    treadmillInclinePercent: setup.choice == .treadmill ? 0 : nil)
            }
        }) {
            ATHLTHCompetitionCardioPicker(
                activities: [ATHLTHTournamentActivity.running, .walking].filter { competitionLibraryActivities.contains($0) },
                activityOnly: cardioForInterval,
                start: cardioStart.map { ($0.activity, $0.choice) },
                exerciseCount: totalExerciseCount,
                onQuickAdd: { activity, choice in
                    let selection = CompetitionCardioSelection(activity: activity, choice: choice)
                    if cardioForInterval {
                        pendingLibraryCardio = selection
                    } else {
                        addCardio(.init(activity: activity, treadmill: choice == .treadmill))
                    }
                },
                onSetUp: { activity, choice in
                    let selection = CompetitionCardioSelection(activity: activity, choice: choice)
                    if cardioForInterval { pendingLibraryCardio = selection } else { pendingCardioSetup = selection }
                }
            )
        }
        .athlthStablePresentationBoundary()
        .sheet(isPresented: $showingCompetitionFormats.keepingPresentedWhenInactive(scenePhase), onDismiss: {
            guard let kind = selectedCompetitionFormat else { return }
            selectedCompetitionFormat = nil
            if kind == .intervals {
                cardioForInterval = true
                showingCardioLibrary = true
            } else if kind == .amrap {
                if timedStrengthIDs.isEmpty {
                    pendingTimedFormat = true
                    openExercisePicker(templates: false, activity: .strength)
                } else {
                    showTimedStrength = true
                }
            } else if kind == .circuit || kind == .superset || kind == .emom {
                pendingGroupFormat = kind
                groupFormatMeasure = .mostReps
                if timedStrengthIDs.count < kind.minimumStrengthExercises {
                    openExercisePicker(templates: false, activity: .strength)
                } else {
                    showGroupFormatScoring = true
                }
            }
        }) {
            competitionFormatLibrary
        }
        .athlthStablePresentationBoundary()
        .fullScreenCover(isPresented: $showingDuelRoute.keepingPresentedWhenInactive(scenePhase)) {
            NavigationStack {
                SavedRoutesView(
                    selectionTitle: ATHLTHLocalization.choose(english: "Competition route", norwegian: "Konkurranserute"),
                    onSelect: { route in
                        selectCompetitionRoute(route)
                        showingDuelRoute = false
                    },
                    quickStartActivity: routeMeasureActivity == .walking ? .walking : .running
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Lukk") { showingDuelRoute = false }
                    }
                }
            }
        }
        .athlthStablePresentationBoundary()
        .onChange(of: editingMeasure) { _, value in
            if value == nil { convertingLibraryID = nil }
        }
        .task(id: (competitionSettings.selectedExerciseIDs ?? []).map(\.uuidString).joined(separator: ",") + ":\(exerciseDetailsRetry)") {
            let missing = (competitionSettings.selectedExerciseIDs ?? []).filter {
                exerciseDetails[$0] == nil
            }
            guard !missing.isEmpty else { return }
            do {
                let service = ATHLTHTournamentLobbyCloudService()
                let details = try await service.competitionExerciseDetails(ids: missing)
                guard !Task.isCancelled else { return }
                for item in details {
                    rematchNames[item.id] = item.name
                    exerciseMetrics[item.id] = item.metric
                    exerciseActivities[item.id] = item.activity
                    exerciseDetails[item.id] = item
                }
                rematchSearchError = Set(details.map(\.id)).isSuperset(of: Set(missing)) ? nil :
                    ATHLTHLocalization.choose(english: "Some competition exercises are unavailable. Remove them or try again.", norwegian: "Noen konkurranseøvelser er ikke tilgjengelige. Fjern dem eller prøv igjen.")
            } catch {
                if !Task.isCancelled { rematchSearchError = ATHLTHLocalization.choose(english: "Could not load exercise details. Try again when you are online.", norwegian: "Kunne ikke hente øvelsesdetaljer. Prøv igjen når du er tilkoblet.") }
            }
        }
        .athlthStablePresentationBoundary()
        .onChange(of: competitionSettings) { _, _ in scheduleCheckpoint() }
        .onChange(of: exerciseDerivedActivities) { _, derived in
            guard let derived, derived != allowedActivities else { return }
            competitionSettings.activityEnvironments = competitionSettings.activityEnvironments.filter { key, _ in
                derived.contains { $0.rawValue == key }
            }
            allowedActivities = derived
        }
        .onChange(of: allowedActivities) { _, current in
            // The section that shows the route may be in another tab.
            let routeActivity = competitionSettings.race.routeActivity ?? .running
            if competitionSettings.race.routeID != nil && !current.contains(routeActivity) {
                removeCompetitionRoute()
            }
            if !current.contains(.running) && competitionSettings.race.discipline == .sprint {
                competitionSettings.race.discipline = .workout
            }
            scheduleCheckpoint()
        }
        .onChange(of: rulesAuthority) { _, _ in scheduleCheckpoint() }
        .onChange(of: proofMode) { _, _ in scheduleCheckpoint() }
        .onChange(of: exerciseCount) { _, _ in scheduleCheckpoint() }
        .onChange(of: exerciseMode) { _, _ in scheduleCheckpoint() }
        .onChange(of: additionalCheckpointFields) { _, _ in scheduleCheckpoint() }
        .athlthStablePresentationBoundary()
        .onChange(of: scenePhase) { _, phase in if phase != .active { checkpoint() } }
        .onAppear { scheduleCheckpoint() }
        .onDisappear {
            // A full-screen picker may cover this view before the debounce
            // expires. Flush pending edits; explicit save/back/publish already
            // cancel their pending work.
            if rulesWork.pendingCheckpoint != nil { checkpoint() }
        }
        .environment(\.colorScheme, .light)
        .interactiveDismissDisabled(fixedInvitees != nil)
        .task {
            guard let target = earlierTarget else { return }
            earlierTarget = nil
            addCardio(target)
        }
        .task {
            guard entryFormat != nil, recentRivals.isEmpty else { return }
            let before = chosenIDs
            let rivals = await ATHLTHTournamentCloudService().recentRivals(userID: session.profile.userID)
            // Do not move the list after the first choice has been made.
            guard !Task.isCancelled, chosenIDs == before else { return }
            recentRivals = rivals
        }
        .task {
            guard fixedInvitees == nil else { return }
            if let fixedClubID { await loadClub(fixedClubID) }
            do {
                clubs = try await directory.manageableClubs()
            } catch {
                errorMessage = ATHLTHLocalization.choose(english: "Could not load your clubs.", norwegian: "Kunne ikke laste klubbene.")
            }
        }
        .task(id: activeClubID) {
            if let clubID = activeClubID {
                await loadSeasons(for: clubID)
            } else {
                selectedSeasonID = nil
                clubSeasons = []
            }
        }
        .athlthStablePresentationBoundary()
        .fullScreenCover(isPresented: $showingTemplatePicker) {
            ATHLTHTournamentTemplatePicker { saved in
                applyTemplate(saved)
            }
        }
        .alert(ATHLTHLocalization.choose(english: "Save competition template", norwegian: "Lagre konkurransemal"), isPresented: $showingSaveTemplate) {
            TextField(ATHLTHLocalization.choose(english: "Template name", norwegian: "Navn på mal"), text: $templateName)
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
            Button(ATHLTHLocalization.choose(english: "Save", norwegian: "Lagre")) {
                Task { await storeTemplate() }
            }
        } message: {
            Text(ATHLTHLocalization.choose(english: "The template saves rules and exercises, but no friends, invitations or previous start dates.", norwegian: "Malen lagrer regler og øvelser, men ingen venner, invitasjoner eller gamle startdatoer."))
        }
        .athlthStablePresentationBoundary()
        .fullScreenCover(isPresented: $showingCompetitionCoach) {
            ATHLTHTournamentCoachWizard(
                format: format,
                activities: fixedActivity.map { [$0] } ?? (allowedActivities.isEmpty ? competitionLibraryActivities : allowedActivities).sorted { $0.rawValue < $1.rawValue },
                excludedIDs: coachReplacesSelection ? Set(coachReplacementIDs) :
                    Set(competitionSettings.selectedExerciseIDs ?? []).union(plannedMeasures.compactMap(\.libraryID)),
                maximumCount: coachReplacesSelection ? coachReplacementIDs.count : max(0, 12 - totalExerciseCount),
                replacesSelection: coachReplacesSelection
            ) { proposal in
                let replacing = coachReplacesSelection
                guard !replacing || ((competitionSettings.selectedExerciseIDs ?? []) == coachReplacementIDs && canReplaceWithCoach) else { return }
                let existing = replacing ? [] : (competitionSettings.selectedExerciseIDs ?? [])
                let excluded = Set(existing).union(plannedMeasures.compactMap(\.libraryID))
                let suggested = proposal.exerciseIDs.filter { !excluded.contains($0) }
                guard !suggested.isEmpty, Set(suggested).count == suggested.count,
                      proposal.exerciseIDs.count == proposal.exerciseNames.count,
                      existing.count + plannedMeasures.count + suggested.count <= 12 else { return }
                rememberCompetitionEdit()
                if replacing {
                    // The accepted proposal replaces only an uncustomized list.
                    // Preserve rules, participants and all personal settings.
                    competitionSettings.race.exerciseWeights = nil
                    competitionSettings.race.scoringGoals = nil
                    competitionSettings.exerciseEnvironments = [:]
                }
                exerciseMode = .owner
                competitionSettings.coachExerciseIDs = []
                var selected = existing
                var manual = plannedMeasures
                for (id, name) in zip(proposal.exerciseIDs, proposal.exerciseNames) where suggested.contains(id) {
                    rematchNames[id] = name
                    if let entry = exerciseLibrary.entry(withID: id),
                       ATHLTHCompetitionExercisePicker.supportsCompetitionHold(entry) {
                        manual.append(ATHLTHCompetitionMeasureDraft(activity: .strength,
                            measure: .holdTime, libraryID: id, libraryName: name))
                    } else {
                        selected.append(id)
                    }
                }
                competitionSettings.selectedExerciseIDs = selected
                competitionSettings.race.measureDrafts = manual.isEmpty ? nil : manual
                exerciseCount = totalExerciseCount
                editExpected = editSnapshot
            }
        }
        .athlthStablePresentationBoundary()
        .fullScreenCover(isPresented: $showingSeasonCreation) {
            if let clubID = activeClubID {
                ATHLTHArenaSeasonCreateView(
                    clubs: clubs.filter { $0.id == clubID },
                    preselectedClubID: clubID
                ) {
                    Task { await loadSeasons(for: clubID) }
                }
            }
        }
        .task(id: search) {
            guard inviteSource == .others && search.count >= 2 else {
                discovered = []
                return
            }
            let result = await social.searchQuickTrainPartners(search)
            guard !Task.isCancelled else { return }
            discovered = result
        }
    }

    private var rulesSummaryCard: some View {
        let race = competitionSettings.race
        return VStack(alignment: .leading, spacing: 4) {
            sectionTitle(ATHLTHLocalization.choose(english: "This applies", norwegian: "Dette gjelder"))
            Text(ATHLTHLocalization.choose(
                english: "The rules are ready to use. Change only what you want to be different.",
                norwegian: "Reglene er klare til bruk. Endre bare det du vil ha annerledes."))
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 6)
            rulesSummaryRow("play.circle", ATHLTHLocalization.choose(english: "Start", norwegian: "Start"),
                competitionSettings.startMode == .scheduled && competitionSettings.startsAt != nil
                    ? ruleDate(competitionSettings.startsAt) : competitionSettings.startMode.title)
            if let end = competitionSettings.endsAt {
                rulesSummaryRow("flag.checkered", ATHLTHLocalization.choose(english: "Ends", norwegian: "Slutt"), ruleDate(end))
            }
            if !isSingleEvent || race.discipline == .workout {
                rulesSummaryRow("clock", ATHLTHLocalization.choose(english: "Deadline", norwegian: "Frist"),
                    ATHLTHTournamentCadence.window(competitionSettings.completionHours) +
                        ATHLTHLocalization.choose(english: " per exercise", norwegian: " per øvelse"))
            }
            if race.discipline == .workout {
                rulesSummaryRow("trophy", ATHLTHLocalization.choose(english: "Points", norwegian: "Poeng"), race.effectiveScoringMode.title)
            }
            rulesSummaryRow("checkmark.seal", ATHLTHLocalization.choose(english: "Results", norwegian: "Resultater"), proofMode.title)
            rulesSummaryRow("person.crop.circle", ATHLTHLocalization.choose(english: "Rules", norwegian: "Regler"), rulesAuthority.title)
            rulesSummaryRow("envelope", ATHLTHLocalization.choose(english: "Reply within", norwegian: "Svarfrist"),
                competitionSettings.invitationDays == 1
                    ? ATHLTHLocalization.choose(english: "1 day", norwegian: "1 dag")
                    : ATHLTHLocalization.choose(english: "\(competitionSettings.invitationDays) days", norwegian: "\(competitionSettings.invitationDays) dager"))
            if let issue = competitionSettings.validationIssue {
                Label(issue, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.top, 6)
            }
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showsAllRules.toggle() }
            } label: {
                HStack(spacing: 7) {
                    Text(showsAllRules
                         ? ATHLTHLocalization.choose(english: "Hide details", norwegian: "Skjul detaljer")
                         : ATHLTHLocalization.choose(english: "Customize rules", norwegian: "Tilpass regler"))
                    Image(systemName: showsAllRules ? "chevron.up" : "slider.horizontal.3").font(.caption.weight(.semibold))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHArenaV3Style.gold)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(ATHLTHPlanDesign.selectedSurface, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 10)
            .accessibilityIdentifier("athlth-competition-customize-rules")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.panel())
    }

    private func ruleDate(_ date: Date?) -> String {
        date.map { $0.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(ATHLTHMetricText.locale)) } ?? ""
    }

    private func rulesSummaryRow(_ symbol: String, _ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 11) {
            Image(systemName: symbol)
                .foregroundStyle(ATHLTHArenaV3Style.gold)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(title).foregroundStyle(ATHLTHArenaV3Style.secondary)
            Spacer(minLength: 10)
            Text(value)
                .fontWeight(.semibold)
                .foregroundStyle(ATHLTHArenaV3Style.ink)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
        .padding(.vertical, 7)
        .accessibilityElement(children: .combine)
    }

    private var captureSection: some View {
        ATHLTHCompetitionRaceRulesSection(settings: $competitionSettings)
    }

    private var setupTabs: [ATHLTHCompetitionSetupTab] {
        ATHLTHCompetitionSetupTab.available(hasParticipants: entryFormat != nil || fixedInvitees == nil)
    }

    private var nextSetupTab: ATHLTHCompetitionSetupTab? {
        guard let index = setupTabs.firstIndex(of: setupTab), index + 1 < setupTabs.count else { return nil }
        return setupTabs[index + 1]
    }

    private func openSetupTab(_ tab: ATHLTHCompetitionSetupTab) {
        guard tab != setupTab else { return }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        rulesWork.startScrollID = nil
        rulesWork.scrollID = tab.firstScrollID
        setupTab = tab
        scheduleCheckpoint()
    }

    private var participantsReady: Bool {
        entrySetupIssue == nil && effectiveTitle.count >= 3 &&
        (isDuel ? participantCount == 2 : participantCount >= (isSingleEvent ? 3 : format == .cup ? 4 : 2))
    }

    private var exercisesReady: Bool {
        ATHLTHTournamentActivity.canCreate(with: allowedActivities) && (!usesExplicitExercises || totalExerciseCount > 0)
    }

    private func setupTabItem(_ tab: ATHLTHCompetitionSetupTab) -> ATHLTHCompetitionSetupTabBar.Item {
        switch tab {
        case .participants:
            return .init(tab: tab, title: tab.title(isDuel: isDuel),
                detail: isDuel ? "\(participantCount)/2" : ATHLTHLocalization.choose(
                    english: "\(participantCount) joining", norwegian: "\(participantCount) med"),
                ready: participantsReady)
        case .exercises:
            let detail: String
            if !usesExplicitExercises {
                detail = ATHLTHLocalization.choose(english: "Chosen later", norwegian: "Velges senere")
            } else if totalExerciseCount == 0 {
                detail = ATHLTHLocalization.choose(english: "None chosen", norwegian: "Ingen valgt")
            } else {
                detail = ATHLTHLocalization.choose(english: "\(totalExerciseCount) chosen", norwegian: "\(totalExerciseCount) valgt")
            }
            return .init(tab: tab, title: tab.title(isDuel: isDuel), detail: detail, ready: exercisesReady)
        case .rules:
            return .init(tab: tab, title: tab.title(isDuel: isDuel),
                detail: ATHLTHLocalization.choose(english: "Points and time", norwegian: "Poeng og tid"),
                ready: competitionSettings.validationIssue == nil)
        }
    }

    private var rulesScreen: some View {
        VStack(spacing: 0) {
            ATHLTHCompetitionSetupTabBar(items: setupTabs.map(setupTabItem), selection: setupTab, onSelect: openSetupTab)
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 6)
                .frame(maxWidth: liveSummary ? .infinity : 650)
            setupTabContent.id(setupTab)
        }
    }

    private var setupTabContent: some View {
        ATHLTHCompetitionRulesScroll(work: rulesWork) {
            LazyVStack(alignment: .leading, spacing: 16) {
                switch setupTab {
                case .participants:
                    if let entryFormat {
                        entryDetailsCard(entryFormat).id("title")
                        if entryFormat == .league { entryLeagueCard.id("format") }
                    } else if fixedInvitees == nil {
                        titleSection.id("title")
                        formatSection.id("format")
                    }
                    if fixedInvitees == nil {
                        inviteSection.id("participants")
                        if activeClubID != nil { seasonSection.id("season") }
                    }
                case .exercises:
                    if choosesActivitiesByHand {
                    ATHLTHTournamentRuleConfigurationSection(
                        activities: Binding(
                            get: {
                                fixedActivity.map { Set([$0]) } ?? allowedActivities
                            },
                            set: { newValue in
                                if fixedActivity == nil {
                                    if usesExplicitExercises && newValue != allowedActivities {
                                        let removed = Set((competitionSettings.selectedExerciseIDs ?? []).filter {
                                            guard let activity = exerciseActivities[$0] else { return false }
                                            return !newValue.contains(activity)
                                        })
                                        competitionSettings.selectedExerciseIDs?.removeAll { removed.contains($0) }
                                        for id in removed {
                                            competitionSettings.exerciseEnvironments.removeValue(forKey: id)
                                            competitionSettings.race.scoringGoals?.removeValue(forKey: ATHLTHCompetitionRaceRules.key(id))
                                            competitionSettings.race.exerciseWeights?.removeValue(forKey: ATHLTHCompetitionRaceRules.key(id))
                                        }
                                        exerciseCount = competitionSettings.selectedExerciseIDs?.count ?? 0
                                    }
                                    competitionSettings.activityEnvironments = competitionSettings.activityEnvironments.filter { key, _ in
                                         newValue.contains { $0.rawValue == key }
                                     }
                                     if !plannedMeasures.isEmpty {
                                        let kept = plannedMeasures.filter { newValue.contains($0.activity) }
                                        for item in plannedMeasures where !newValue.contains(item.activity) {
                                            if let id = item.libraryID { competitionSettings.exerciseEnvironments.removeValue(forKey: id) }
                                        }
                                        competitionSettings.race.measureDrafts = kept.isEmpty ? nil : kept
                                        exerciseCount = totalExerciseCount
                                    }
                                    allowedActivities = newValue
                                }
                            }
                        ),
                        authority: $rulesAuthority,
                        cadenceDays: $cadenceDays,
                        completionHours: $competitionSettings.completionHours,
                        showsLegacyRoundTiming: false,
                        part: .activities
                    ).id("activities")
                    }
                    if isSingleEvent {
                        Label(ATHLTHLocalization.choose(english: "Each exercise gets its own result. Placement in each exercise earns points for the overall standings.", norwegian: "Hver øvelse får sitt eget resultat. Plasseringen i hver øvelse gir poeng til sammenlagtlisten."),
                              systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let fixedActivity {
                        Label(
                            ATHLTHLocalization.choose(english: "This competition is for \(fixedActivity.title) only", norwegian: "Konkurransen gjelder bare \(fixedActivity.title)"),
                            systemImage: fixedActivity.symbol
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                    }
                    if competitionSettings.race.discipline == .workout {
                        ATHLTHTrainDeferredContent(makeContent: { AnyView(rematchExerciseSection) }).id("exercises")
                    }
                    if !(competitionSettings.race.discipline == .workout && usesExplicitExercises) {
                        templateEntry.id("template")
                        exerciseRulesSection.id("exercise-rules")
                    }
                case .rules:
                    rulesSummaryCard.id("authority")
                    if isSingleEvent && competitionSettings.race.discipline == .workout && proofMode == .verified {
                        Label("Automatisk kildeverifisering dekker ikke alle øvelser ennå. Velg godkjenning av deltaker eller arrangør for å publisere.", systemImage: "info.circle")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    if !competitionSettings.race.isOperational && !manualPublicationReady {
                        Label(plannedMeasures.isEmpty ? ATHLTHLocalization.choose(english: "This setup can be saved as a template, but publishing requires further support in the universal workout engine.", norwegian: "Dette oppsettet kan lagres som mal, men publisering krever videre støtte i den universelle treningsmotoren.") : ATHLTHLocalization.choose(english: "Custom targets that are not supported by the selected competition format can be saved as a template.", norwegian: "Tilpassede mål som ikke støttes av valgt konkurranseform, kan lagres som mal."),
                              systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .padding(13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(ATHLTHArenaV3Style.panel())
                    }
                    if format == .groups { groupsSection.id("groups") }
                    if showsAllRules {
                    ATHLTHTournamentRuleConfigurationSection(
                        activities: .constant(allowedActivities),
                        authority: $rulesAuthority,
                        cadenceDays: $cadenceDays,
                        completionHours: $competitionSettings.completionHours,
                        showsLegacyRoundTiming: false,
                        part: .authority
                    ).id("authority-detail")
                    if competitionSettings.race.discipline == .workout {
                        ATHLTHTrainDeferredContent(makeContent: { AnyView(scoringSettingsSection) }).id("scoring")
                    }
                    ATHLTHTournamentCompetitionRulesSection(
                        settings: $competitionSettings,
                        activities: fixedActivity.map { Set([$0]) } ?? allowedActivities,
                        showsStartTiming: fixedStartMode == nil,
                        isDuel: isDuel,
                        isSharedEvent: isSingleEvent,
                        usesIndividualExerciseDeadlines: isSingleEvent && competitionSettings.race.discipline == .workout
                    ).id("timing")
                    if !isSingleEvent {
                    ATHLTHTournamentAdvancedRulesSection(
                        rotation: $rotationMode,
                        restDays: $restWeekdays,
                        winPoints: $winPoints,
                        drawPoints: $drawPoints,
                        allowExtensions: $allowExtensions,
                        publicResults: isDuel ? .constant(false) : $publicResults,
                        proof: $proofMode,
                        sharedEvent: isSingleEvent,
                        duel: isDuel
                    ).id("advanced")
                    }
                    captureSection.id("capture")
                    competitionInvitationPace
                    preStartWarmupSection.id("pre-start-warmup")
                    if !isSingleEvent { warmupSection }
                    }
                }
                    if let errorMessage {
                        Text(errorMessage).font(.caption).foregroundStyle(.red)
                    }
                }
                .scrollTargetLayout()
                .padding(18)
                .frame(maxWidth: liveSummary ? .infinity : 650)
                .frame(maxWidth: .infinity, alignment: liveSummary ? .leading : .center)
            }
    }

    private var reviewScreen: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                preview
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.circle")
                        .font(.subheadline)
                        .foregroundStyle(.red)
                        .padding(15)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(ATHLTHArenaV3Style.panel())
                }
            }
            .padding(18)
            .frame(maxWidth: 650)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    private var creationFooter: some View {
        // On iPhone the main button leads through the tabs before the summary.
        let next = showsSendAction ? nil : nextSetupTab
        let enabled = next != nil || (showsSendAction ? canSave : canReview)
        return VStack(spacing: 8) {
            if !enabled && !publishing {
                if showsSendAction {
                    Text(publishHint)
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        .multilineTextAlignment(.center)
                } else {
                    Button { openSetupTab(setupTabs.contains(.participants) && !participantsReady ? .participants : .exercises) } label: {
                        Label(reviewHint, systemImage: "arrow.uturn.backward")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                            .multilineTextAlignment(.center)
                            .frame(minHeight: 32)
                    }
                    .buttonStyle(.plain)
                }
                if showsSendAction && rematchSearchError != nil {
                    Button("Hent øvelsesdetaljer på nytt") { exerciseDetailsRetry += 1 }
                        .font(.caption.weight(.semibold))
                        .tint(ATHLTHArenaV3Style.gold)
                }
            }
            Button {
                if showsSendAction {
                    Task { await publishTournament() }
                } else if let next {
                    openSetupTab(next)
                } else {
                    showReview()
                }
            } label: {
                HStack(spacing: 8) {
                    if publishing { ProgressView().tint(.white) }
                    Text(next.map { ATHLTHLocalization.choose(english: "Next: ", norwegian: "Neste: ") + $0.title(isDuel: isDuel) } ?? (showsSendAction ? (publishing ? ATHLTHLocalization.choose(english: "Sending…", norwegian: "Sender…") : isDuel ? ATHLTHLocalization.choose(english: "Send invitation", norwegian: "Send invitasjon") : ATHLTHLocalization.choose(english: "Send invitations", norwegian: "Send invitasjoner")) : ATHLTHLocalization.choose(english: "Continue to summary", norwegian: "Fortsett til sammendrag")))
                    if !showsSendAction { Image(systemName: "arrow.right") }
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(ATHLTHArenaV3Style.ink, in: Capsule())
            }
            .disabled(!enabled || publishing)
            .opacity(enabled ? 1 : 0.5)
            .accessibilityIdentifier(showsSendAction ? "athlth-competition-send-invitations" : next != nil ? "athlth-competition-next-tab" : "athlth-competition-continue-summary")

            if showsReviewScreen {
                Button("Endre regler") { returnToRules() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(publishing)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(ATHLTHArenaV3Style.cream)
    }

    // A cheap value snapshot of the small editable fields not covered by
    // competitionSettings. Scroll movement is saved on lifecycle transitions,
    // not on every frame.
    private var additionalCheckpointFields: [String] {
        var fields = [title, format.rawValue, String(groupSize), String(qualifiersPerGroup),
                      String(cadenceDays), rotationMode.rawValue]
        fields.append(restWeekdays.sorted().map { String($0) }.joined(separator: ","))
        fields.append(contentsOf: [String(winPoints), String(drawPoints), String(allowExtensions),
                                   String(publicResults), String(approvePlayerChanges)])
        fields.append(String(proposalsCloseAt.timeIntervalSinceReferenceDate))
        fields.append(String(votesCloseAt.timeIntervalSinceReferenceDate))
        fields.append(selectedSeasonID?.uuidString ?? "")
        fields.append(selectedClubID?.uuidString ?? "")
        fields.append(inviteSource.rawValue)
        fields.append(chosenIDs.map(\.uuidString).sorted().joined(separator: ","))
        fields.append(warmupRounds.map { $0.id.uuidString + ":" + $0.title }.joined(separator: "|"))
        return fields
    }

    private func scheduleCheckpoint() {
        guard !publishing, onCheckpoint != nil else { return }
        rulesWork.cancelCheckpoint()
        // Coalesce multiple bindings changed by one interaction, and typing.
        rulesWork.pendingCheckpoint = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(350)) }
            catch { return }
            guard !Task.isCancelled else { return }
            checkpoint()
        }
    }

    private func checkpoint() {
        rulesWork.cancelCheckpoint()
        guard !publishing, let onCheckpoint else { return }
        onCheckpoint(makeDraft(forCheckpoint: true), checkpointScrollID)
    }

    private func makeDraft(forCheckpoint: Bool = false) -> ATHLTHTournamentDraft {
        var configured = competitionSettings
        if !forCheckpoint {
        if configured.race.discipline == .workout {
            configured.race.scoringMode = configured.race.effectiveScoringMode
            configured.race.pointsPerExercise = configured.race.pointsPerExercise ?? 1
            configured.race.reviewHours = configured.race.reviewHours ?? 48
            let keys = Set((configured.selectedExerciseIDs ?? []).map(ATHLTHCompetitionRaceRules.key))
            let roster = Set(athletes.map { ATHLTHCompetitionRaceRules.key($0.id) })
            configured.race.scoringGoals = configured.race.effectiveScoringMode.needsGoal
                ? configured.race.scoringGoals?.filter { keys.contains($0.key) } : nil
            configured.race.exerciseWeights = configured.race.exerciseWeights?.filter { keys.contains($0.key) }
            configured.race.handicapPercentages = configured.race.handicapPercentages?.filter { roster.contains($0.key) && $0.value > 0 }
        } else {
            configured.race.scoringMode = nil
            configured.race.pointsPerExercise = nil
            configured.race.reviewHours = nil
            configured.race.scoringGoals = nil
            configured.race.exerciseWeights = nil
            configured.race.handicapPercentages = nil
        }
        configured.race.exerciseScoringVersion = isSingleEvent && configured.race.discipline == .workout ? 2 : nil
        configured.race.competitionEndsAt = configured.endsAt.map { ISO8601DateFormatter().string(from: $0) }
        configured.race.duelMode = isDuel ? true : nil
        configured.race.previousCompetitionID = continuationParentID
        configured.race.seasonNumber = isSingleEvent ? nil : (continuationSeasonNumber ?? 1)
        if isDuel {
            configured.unansweredPolicy = .cancel
            configured.invitationPermission = .admin
            configured.joinApproval = .admin
        }
        }
        var draft = ATHLTHTournamentDraft(
            id: draftID,
            ownerID: session.profile.userID,
            clubID: activeClubID,
            seasonID: activeClubID == nil ? nil : selectedSeasonID,
            title: forCheckpoint ? title : effectiveTitle,
            format: format,
            singleEventMode: isSingleEvent,
            groupSize: groupSize,
            qualifiersPerGroup: qualifiersPerGroup,
            participants: athletes,
            warmupRounds: forCheckpoint ? warmupRounds : warmupRounds.enumerated().map { index, round in
                var copy = round
                let clean = round.title.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                copy.title = String(
                    (clean.isEmpty ? ATHLTHLocalization.choose(english: "Warm-up round \(index + 1)", norwegian: "Oppvarmingsrunde \(index + 1)") : clean)
                        .prefix(60)
                )
                return copy
            },
            exerciseMode: exerciseMode,
            exerciseCount: resolvedExerciseCount,
            proposalsCloseAt: exerciseMode == .vote ? proposalsCloseAt : nil,
            votesCloseAt: exerciseMode == .vote ? votesCloseAt : nil,
            approvePlayerChanges: approvePlayerChanges,
            allowedActivities: (fixedActivity.map { [$0] } ??
                allowedActivities.sorted { $0.rawValue < $1.rawValue }),
            rulesAuthority: rulesAuthority,
            // Legacy cadence still controls tournament match rounds.
            // The new per-exercise release is governed separately by
            // competitionSettings, and both UIs share one deadline value.
            cadenceDays: isSingleEvent ? 7 : cadenceDays,
            completionHours: competitionSettings.completionHours,
            rotationMode: isSingleEvent ? .all : rotationMode,
            restWeekdays: isSingleEvent ? [] : Array(restWeekdays).sorted(),
            proofMode: proofMode,
            publicResults: isSingleEvent ? false : publicResults,
            allowExtensions: isSingleEvent ? false : allowExtensions,
            winPoints: winPoints,
            drawPoints: drawPoints,
            competitionSettings: forCheckpoint ? competitionSettings : configured,
            createdAt: draftCreatedAt
        )
        if forCheckpoint { draft.exerciseCount = resolvedExerciseCount }
        return draft
    }

    @MainActor
    private func publishTournament() async {
        guard showsSendAction, canSave, !publishing else { return }
        checkpoint()
        publishing = true
        defer { publishing = false }
        do {
            let mode = (fixedActivity.map { $0 == .running } ?? allowedActivities.contains(.running)) ? invitationPaceMode : "none"
            let clean = invitationPaceText.trimmingCharacters(in: .whitespacesAndNewlines)
            let pace = mode == "none" || clean.isEmpty ? nil : ATHLTHGhostPaceTimeConversion.paceSeconds(from: clean)
            if mode != "none", !clean.isEmpty, !(pace.map { (60...3600).contains($0) } ?? false) {
                errorMessage = ATHLTHLocalization.choose(english: "Enter a valid target pace, for example 5:30/km, or leave the field empty.", norwegian: "Angi et gyldig måltempo, for eksempel 5:30/km, eller la feltet stå tomt.")
                return
            }
            // Re-register timed identities from older local templates before
            // publishing. Never send fabricated names or private exercises.
            for rule in plannedMeasures where rule.measure == .holdTime {
                guard let id = rule.libraryID,
                      let entry = exerciseLibrary.entry(withID: id),
                      entry.source != .custom,
                      let sourceID = entry.sourceIdentifier else {
                    throw URLError(.resourceUnavailable)
                }
                try await ATHLTHTournamentLobbyCloudService().registerCompetitionExercise(
                    id: id, source: entry.source == .repDB ? "repDB" : "athlthCatalog",
                    sourceIdentifier: sourceID, holdOnly: true)
            }
            let publishedDraft = makeDraft()
            let warmupOwner = session.profile.userID
            let publishedID = try await tournamentCloud.create(from: publishedDraft, paceMode: mode, paceSeconds: pace)
            if session.profile.userID == warmupOwner, session.signedIn {
                ATHLTHCompetitionWarmupPlan.storePersonal(publishedDraft.competitionSettings.personalWarmup,
                    owner: warmupOwner, competition: publishedID)
            }
            onPublished?(publishedID)
            dismiss()
        } catch {
            errorMessage = ATHLTHLocalization.choose(english: "Could not publish: ", norwegian: "Kunne ikke publisere: ") + error.localizedDescription
        }
    }

    @ViewBuilder
    private var competitionInvitationPace: some View {
        if fixedActivity.map({ $0 == .running }) ?? allowedActivities.contains(.running) {
            ATHLTHTrainTogetherSurface {
                LobbyInvitationPacePicker(mode: $invitationPaceMode, paceText: $invitationPaceText)
                Text("Måltempo er et personlig treningsmål. Det påvirker ikke konkurransens poeng.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Reflect edits in the same photo card as the original competition chooser.
    private func entryArtworkPreview(_ entryFormat: ATHLTHCompetitionFormat) -> some View {
        let count = chosenIDs.count + 1
        let participantText = entryFormat == .duel
            ? ATHLTHLocalization.choose(english: "\(count) of 2 participants", norwegian: "\(count) av 2 deltakere") : ATHLTHLocalization.choose(english: "\(count) participants", norwegian: "\(count) deltakere")
        let exerciseText = totalExerciseCount > 0
            ? ATHLTHLocalization.choose(english: "\(totalExerciseCount) competition exercises", norwegian: "\(totalExerciseCount) konkurranseøvelser") : ATHLTHLocalization.choose(english: "No exercises selected yet", norwegian: "Ingen øvelser valgt ennå")
        return ATHLTHCompetitionEntryView.compactArtworkCard(
            artwork: ATHLTHCompetitionEntryView.artworkName(for: entryFormat),
            participants: entryFormat.title + " · " + participantText,
            symbol: entryFormat.symbol,
            title: effectiveTitle,
            subtitle: entryFormat.subtitle + "\n" + exerciseText,
            showsArrow: false
        )
        .accessibilityIdentifier("athlth-competition-setup-artwork")
    }

    private func entryDetailsCard(_ entryFormat: ATHLTHCompetitionFormat) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            entryArtworkPreview(entryFormat)
            Divider()
            Text("Navn på konkurransen").font(ATHLTHTrainDesign.rowTitle)
            TextField("", text: $title, prompt: Text(entrySuggestedTitle).foregroundStyle(ATHLTHTrainDesign.secondary))
                .padding(12).background(ATHLTHTrainDesign.canvas, in: RoundedRectangle(cornerRadius: 12))
                .onChange(of: title) { _, value in
                    if value.count > 80 { title = String(value.prefix(80)) }
                }
            Divider()
            HStack {
                Text("Deltakere").font(ATHLTHTrainDesign.cardTitle)
                Spacer()
                Text(entryFormat == .duel ? "\(chosenIDs.count + 1)/2" :
                    ATHLTHLocalization.choose(english: "\(chosenIDs.count + 1) participants", norwegian: "\(chosenIDs.count + 1) deltakere"))
                    .font(.caption.weight(.semibold)).foregroundStyle(ATHLTHTrainDesign.bronze)
            }
            ATHLTHMeParticipantRow()
            if !entryUnavailableIDs.isEmpty {
                Text(ATHLTHLocalization.choose(english: "\(entryUnavailableIDs.count) of the selected people could not be found in your friends list. Wait for an update or remove them from the draft.", norwegian: "Finner ikke \(entryUnavailableIDs.count) av de valgte i vennelisten. Vent på oppdatering eller fjern dem fra utkastet."))
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                Button("Fjern utilgjengelige deltakere") {
                    let missing = entryUnavailableIDs
                    guard !missing.isEmpty else { return }
                    chosenIDs.subtract(missing)
                    for id in missing { chosenNames.removeValue(forKey: id) }
                }
            }
            ATHLTHCompetitionFriendPicker(
                friends: social.mutualFollows.filter { $0.userID != session.profile.userID },
                recentRivals: recentRivals,
                chosenIDs: chosenIDs,
                single: entryFormat == .duel,
                limit: ATHLTHCompetitionCreationPolicy.maxOpponents(entryFormat)
            ) { friend in
                if chosenIDs.contains(friend.userID) {
                    chosenIDs.remove(friend.userID)
                    chosenNames.removeValue(forKey: friend.userID)
                } else if entryFormat == .duel {
                    chosenIDs = [friend.userID]
                    chosenNames = [friend.userID: friend.username ?? friend.resolvedName]
                } else if chosenIDs.count < ATHLTHCompetitionCreationPolicy.maxOpponents(entryFormat) {
                    chosenIDs.insert(friend.userID)
                    chosenNames[friend.userID] = friend.username ?? friend.resolvedName
                }
            }
            if entryFormat != .duel && chosenIDs.count >= ATHLTHCompetitionCreationPolicy.maxOpponents(entryFormat) {
                Text(ATHLTHLocalization.choose(english: "The competition is full. Remove someone to change.", norwegian: "Konkurransen er full. Fjern én for å bytte."))
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
            Text(entryFormat == .duel ? ATHLTHLocalization.choose(english: "Exactly two participants, including you.", norwegian: "Nøyaktig to deltakere, inkludert deg.") :
                ATHLTHCompetitionCreationPolicy.participantText(entryFormat) + ATHLTHLocalization.choose(english: ", including you.", norwegian: ", inkludert deg."))
                .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            if entryHasRouteHint {
                Text("Velg ønsket distanse eller øvelse i reglene. Ruteverifisering støttes ikke i alle konkurranseformer ennå.")
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
        }
        .padding(ATHLTHTrainDesign.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthTrainEditorialCard()
    }

    private var entryLeagueCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ligatype").font(ATHLTHTrainDesign.cardTitle)
            ForEach([ATHLTHTournamentFormat.league, .groups], id: \.self) { item in
                Button { format = item } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item == .league ? ATHLTHLocalization.choose(english: "Big league", norwegian: "Stor liga") : ATHLTHLocalization.choose(english: "Group league", norwegian: "Gruppeliga")).font(.subheadline.weight(.semibold))
                            Text(item.subtitle).font(.caption)
                        }
                        Spacer()
                        Image(systemName: format == item ? "checkmark.circle.fill" : "circle")
                    }
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .padding(12).athlthTrainEditorialCard(compact: true, selected: format == item)
                }.buttonStyle(.plain)
            }
        }
        .padding(ATHLTHTrainDesign.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .athlthTrainEditorialCard()
    }

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("KONKURRANSE")
                .font(.caption2.weight(.semibold))
                .tracking(2)
                .foregroundStyle(ATHLTHArenaV3Style.gold)
            TextField(isSingleEvent ? ATHLTHLocalization.choose(english: "Single competition name", norwegian: "Navn på enkeltkonkurranse") :
                      ATHLTHLocalization.choose(english: "League or cup name", norwegian: "Navn på liga eller cup"), text: $title)
                .font(.title3.weight(.medium))
                .padding(15)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ATHLTHArenaV3Style.panel())
                .onChange(of: title) { _, value in
                    if value.count > 80 { title = String(value.prefix(80)) }
                }
        }
    }

    private var formatSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(ATHLTHLocalization.choose(english: "Competition format", norwegian: "Konkurranseform"))
            if isSingleEvent {
                Label(isDuel ? ATHLTHLocalization.choose(english: "Duel · exactly two participants", norwegian: "Duell · nøyaktig to deltakere") : ATHLTHLocalization.choose(english: "Single competition · one event for at least three", norwegian: "Enkeltkonkurranse · én hendelse for minst tre"),
                      systemImage: "person.3.sequence.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
            }
            ForEach(isSingleEvent ? [] :
                    (restrictFormat ? [format] : ATHLTHTournamentFormat.allCases)) {
                option in
                Button {
                    format = option
                } label: {
                    HStack(spacing: 13) {
                        Image(systemName: option.symbol)
                            .font(.title3.weight(.light))
                            .frame(width: 44)
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(option.title).font(.subheadline.weight(.semibold))
                            Text(option.subtitle)
                                .font(.caption)
                                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: format == option ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(format == option ?
                                ATHLTHArenaV3Style.gold : ATHLTHArenaV3Style.secondary)
                    }
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ATHLTHArenaV3Style.panel())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var templateEntry: some View {
        Button {
            showingTemplatePicker = true
        } label: {
            HStack(spacing: 11) {
                Image(systemName: "square.stack.3d.up")
                    .font(.title3)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Hent konkurransemal")
                        .font(.subheadline.weight(.semibold))
                    Text("Bruk et oppsett du har lagret tidligere")
                        .font(.caption)
                }
                Spacer()
                Image(systemName: "chevron.right")
            }
            .foregroundStyle(ATHLTHArenaV3Style.gold)
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHArenaV3Style.panel())
        }
        .buttonStyle(.plain)
    }

    @MainActor private func storeTemplate() async {
        guard canSaveTemplate else { return }
        templateSaving = true
        defer { templateSaving = false }
        do {
            try await ATHLTHTournamentTemplateCloudService().save(
                makeDraft(), name: templateName, userID: session.profile.userID
            )
            errorMessage = nil
        } catch {
            errorMessage = ATHLTHLocalization.choose(english: "Could not save the template: ", norwegian: "Kunne ikke lagre malen: ") + error.localizedDescription
        }
    }

    private func applyTemplate(_ saved: ATHLTHTournamentDraft) {
        if restrictFormat && (saved.format != format ||
                              saved.singleEventMode != isSingleEvent ||
                              (saved.competitionSettings.race.duelMode == true) != isDuel) {
            errorMessage = ATHLTHLocalization.choose(english: "This template has a different competition format.", norwegian: "Denne malen har en annen konkurranseform.")
            return
        }
        guard ATHLTHTournamentActivity.canCreate(with: Set(saved.allowedActivities)) else {
            errorMessage = ATHLTHLocalization.choose(english: "The template contains disciplines that are not available yet.", norwegian: "Malen inneholder grener som ikke er tilgjengelige ennå.")
            return
        }
        if let fixedActivity,
           !saved.allowedActivities.contains(fixedActivity) ||
           saved.competitionSettings.race.plannedMeasures.contains(where: { $0.activity != fixedActivity }) {
            errorMessage = ATHLTHLocalization.choose(english: "This template is not made for \(fixedActivity.title).", norwegian: "Denne malen er ikke laget for \(fixedActivity.title).")
            return
        }
        format = saved.format
        if fixedInvitees == nil { title = saved.title }
        groupSize = saved.groupSize
        qualifiersPerGroup = saved.qualifiersPerGroup
        allowedActivities = fixedActivity.map { Set([$0]) } ??
            Set(saved.allowedActivities)
        rulesAuthority = saved.rulesAuthority
        cadenceDays = saved.cadenceDays
        rotationMode = saved.rotationMode
        restWeekdays = Set(saved.restWeekdays)
        winPoints = saved.winPoints
        drawPoints = saved.drawPoints
        var settings = saved.competitionSettings
        settings.normalizeEditorSelections()
        let earlier = settings.useExerciseList(activities: Set(saved.allowedActivities))
        competitionSettings = settings
        competitionSettings.race.previousCompetitionID = continuationParentID
        competitionSettings.race.seasonNumber = continuationSeasonNumber
        allowExtensions = saved.allowExtensions
        publicResults = saved.publicResults
        proofMode = saved.proofMode
        exerciseMode = saved.exerciseMode
        exerciseCount = competitionSettings.selectedExerciseIDs.map {
            $0.count + competitionSettings.race.plannedMeasures.count
        } ?? saved.exerciseCount
        proposalsCloseAt = saved.proposalsCloseAt ??
            Date().addingTimeInterval(2 * 86_400)
        votesCloseAt = saved.votesCloseAt ??
            Date().addingTimeInterval(3 * 86_400)
        approvePlayerChanges = saved.approvePlayerChanges
        warmupRounds = saved.warmupRounds
        if let earlier { addCardio(earlier) }
        if fixedInvitees == nil {
            chosenIDs = []
            chosenNames = [:]
            selectedSeasonID = nil
        }
        errorMessage = nil
    }

    private var scoringSettingsSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle(ATHLTHLocalization.choose(english: "Results and points", norwegian: "Resultater og poeng"))
            Divider().opacity(0.45)
            HStack(spacing: 8) {
                Label("Poengmetode", systemImage: "trophy")
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 4)
                Button {
                    showingScoringHelp.toggle()
                } label: {
                    Image(systemName: "info.circle").foregroundStyle(ATHLTHArenaV3Style.secondary)
                        .frame(width: 32, height: 44)
                }.buttonStyle(.plain).accessibilityLabel("Om poengmetoden")
            }
            Picker("Poengmetode", selection: Binding(
                get: { competitionSettings.race.effectiveScoringMode },
                set: { mode in
                    competitionSettings.race.scoringMode = mode
                    if mode.needsGoal {
                        exerciseMode = .owner
                        competitionSettings.coachExerciseIDs = []
                        if competitionSettings.selectedExerciseIDs == nil {
                            competitionSettings.selectedExerciseIDs = []
                            exerciseCount = 0
                        }
                    }
                })) {
                ForEach(ATHLTHCompetitionScoringMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }.pickerStyle(.menu)
            .labelsHidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            if showingScoringHelp {
                Text(competitionSettings.race.effectiveScoringMode.detail)
                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            DisclosureGroup("Avanserte poengregler", isExpanded: $showAdvancedScoring) {
            VStack(alignment: .leading, spacing: 9) {
            Divider().opacity(0.45)
            Stepper(value: Binding(get: { competitionSettings.race.pointsPerExercise ?? 1 },
                set: { competitionSettings.race.pointsPerExercise = $0 }), in: 1...10) {
                HStack(spacing: 7) {
                    Image(systemName: "number").foregroundStyle(ATHLTHArenaV3Style.gold)
                    Text("Grunnpoeng").fontWeight(.medium)
                    Text("\(competitionSettings.race.pointsPerExercise ?? 1)").monospacedDigit().foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
            }.font(.subheadline)
            Divider().opacity(0.45)
            HStack(spacing: 6) {
                Label("Godkjenningsfrist", systemImage: "clock")
                    .font(.subheadline.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Picker("Tid til å godkjenne eller bestride", selection: Binding(
                get: { competitionSettings.race.reviewHours ?? 48 },
                set: { competitionSettings.race.reviewHours = $0 })) {
                ForEach([12, 24, 48, 72, 168], id: \.self) { hours in
                    Text(ATHLTHTournamentCadence.window(hours)).tag(hours)
                }
                }.pickerStyle(.menu).labelsHidden()
                Button {
                    showingReviewHelp.toggle()
                } label: {
                    Image(systemName: "info.circle")
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        .frame(width: 24, height: 44)
                }.buttonStyle(.plain).accessibilityLabel("Om godkjenningsfristen")
            }
            if showingReviewHelp {
                Text("Et innsendt resultat som ikke bestrides innen fristen godkjennes automatisk etter den avtalte regelen. Dette er ikke sensorverifisering. Bestridte resultater må korrigeres før øvelsesfristen.")
                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            Divider().opacity(0.45)
            Toggle(isOn: Binding(
                get: { competitionSettings.race.handicapPercentages != nil },
                set: { competitionSettings.race.handicapPercentages = $0 ? [:] : nil })) {
                Label("Handicap", systemImage: "scalemass")
                    .font(.subheadline.weight(.medium))
            }
            if competitionSettings.race.handicapPercentages != nil {
                Text(ATHLTHLocalization.choose(english: "Agree on a 0–30% handicap per participant. Time is reduced in timed competitions; other measurements are increased. The original measurement is not changed. Everyone must approve.", norwegian: "Avtal en fordel på 0–30 % per deltaker. Tiden reduseres ved tidskonkurranse; andre målinger økes. Originalmålingen endres ikke. Alle må godkjenne."))
                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                ForEach(athletes, id: \.id) { athlete in
                    Stepper(value: Binding(
                        get: { competitionSettings.race.handicap(for: athlete.id) },
                        set: { competitionSettings.race.handicapPercentages?[ATHLTHCompetitionRaceRules.key(athlete.id)] = $0 }),
                        in: 0...30) {
                        Text(athlete.username + " · " + String(competitionSettings.race.handicap(for: athlete.id)) + " %")
                    }.font(.subheadline)
                }
            }
            }
            }
            if proofMode != .opponent {
                Text("Velg godkjenning fra deltaker eller arrangør. Full sensorverifisering er foreløpig ikke tilgjengelig for alle måletyper.")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(15)
        .background(ATHLTHArenaV3Style.panel())
        .tint(ATHLTHArenaV3Style.gold)
    }

    private var rematchExerciseSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                sectionTitle(isRematch ? ATHLTHLocalization.choose(english: "Choose rematch exercises", norwegian: "Velg øvelser til rematch") : ATHLTHLocalization.choose(english: "Competition exercises", norwegian: "Konkurranseøvelser"))
                Spacer(minLength: 8)
                if usesExplicitExercises {
                    Text("\(totalExerciseCount)/12").font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        .accessibilityLabel(ATHLTHLocalization.choose(english: "\(totalExerciseCount) of 12 exercises", norwegian: "\(totalExerciseCount) av 12 øvelser"))
                }
            }
            Text(isRematch ? ATHLTHLocalization.choose(english: "Keep the exercises or choose new ones.", norwegian: "Behold øvelsene eller velg nye.") : ATHLTHLocalization.choose(english: "Add the exercises one by one. Everyone competes in all of them.", norwegian: "Legg til øvelsene én etter én. Alle konkurrerer i alle."))
                .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
            if allowedActivities.contains(.strength) {
                Label("Manuell registrering · bygger på tillit. Ingen automatisk verifisering.", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                Label(isDuel ? ATHLTHLocalization.choose(english: "Your opponent's result is shown once both have submitted.", norwegian: "Motstanderens resultat vises først når begge har levert.") : ATHLTHLocalization.choose(english: "Results are shared once everyone has submitted the exercise.", norwegian: "Resultatene deles først når alle har levert øvelsen."), systemImage: "lock")
                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            if !usesExplicitExercises {
                Label(ATHLTHLocalization.choose(english: "Exercises chosen later · ", norwegian: "Øvelser velges senere · ") + exerciseMode.title, systemImage: "clock")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            ForEach(competitionSettings.selectedExerciseIDs ?? [], id: \.self) { id in
                if id == competitionSettings.race.routeExerciseID {
                    competitionRouteCard
                } else {
                VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        .frame(width: 28, height: 44)
                        .contentShape(Rectangle()).draggable(id.uuidString)
                        .accessibilityLabel("Dra for å flytte øvelsen")
                    ATHLTHWorkoutMovementArtwork(entry: selectedExerciseEntry(id),
                        symbol: exerciseActivities[id]?.symbol ?? "dumbbell", size: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        exerciseNumber(competitionSettings.selectedExerciseIDs?.firstIndex(of: id) ?? 0)
                        Text(selectedExerciseName(id))
                            .font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        if let details = exerciseDetails[id], details.canCustomizeMeasure {
                            Button {
                                convertingLibraryID = id
                                var value = ATHLTHCompetitionMeasureDraft(activity: .strength,
                                    measure: .mostReps, libraryID: id, libraryName: details.name)
                                value.pointsWeight = competitionSettings.race.weight(for: id)
                                editingMeasure = value
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "trophy")
                                    Text(details.resultDescription).multilineTextAlignment(.leading)
                                    Image(systemName: "chevron.down").font(.caption2)
                                }
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(ATHLTHArenaV3Style.gold)
                                .frame(minHeight: 28, alignment: .leading)
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        } else if let target = cardioTarget(id), exerciseDetails[id] != nil {
                            Button {
                                if target.metric == .distance {
                                    editingDistance = .init(id: id, target: target)
                                } else {
                                    editingCardio = .init(id: id, target: target)
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "trophy")
                                    Text(target.competitionValueText).multilineTextAlignment(.leading)
                                    Image(systemName: "chevron.down").font(.caption2)
                                }
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(ATHLTHArenaV3Style.gold)
                                .frame(minHeight: 28, alignment: .leading)
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        } else if let details = exerciseDetails[id] {
                            Label(details.resultDescription, systemImage: "checkmark.seal")
                                .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                        }
                        if let load = libraryLoadDescription(id) {
                            Text(load).font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                        }
                        if let estimate = libraryTimeEstimate(id) {
                            exerciseTimeLabel(estimate)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Menu {
                        if exerciseDetails[id]?.canCustomizeMeasure == true {
                            Button("Bytt øvelse", systemImage: "arrow.left.arrow.right") {
                                replacingLibraryID = id
                                openExercisePicker(templates: false, activity: .strength)
                            }
                        }
                        if let activity = exerciseActivities[id] {
                            exerciseVenueMenu(id: id, activity: activity)
                        }
                        competitionWeightMenu(Binding(
                            get: { competitionSettings.race.weight(for: id) },
                            set: { value in
                                var weights = competitionSettings.race.exerciseWeights ?? [:]
                                weights[ATHLTHCompetitionRaceRules.key(id)] = value
                                competitionSettings.race.exerciseWeights = weights
                            }))
                        Button("Flytt opp", systemImage: "arrow.up") { moveCompetitionExercise(id, by: -1) }
                        Button("Flytt ned", systemImage: "arrow.down") { moveCompetitionExercise(id, by: 1) }
                        Button(role: .destructive) {
                            competitionSettings.selectedExerciseIDs?.removeAll { $0 == id }
                            competitionSettings.exerciseEnvironments.removeValue(forKey: id)
                            competitionSettings.race.scoringGoals?.removeValue(forKey: ATHLTHCompetitionRaceRules.key(id))
                            competitionSettings.race.exerciseWeights?.removeValue(forKey: ATHLTHCompetitionRaceRules.key(id))
                            exerciseCount = totalExerciseCount
                        } label: { Label("Fjern øvelse", systemImage: "minus.circle") }
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(ATHLTHArenaV3Style.gold)
                            .frame(width: 44, height: 44)
                    }.accessibilityLabel("Valg for konkurranseøvelse")
                }
                if competitionSettings.race.effectiveScoringMode.needsGoal {
                    let metric = exerciseMetrics[id] ?? "repetitions"
                    let unit = metric == "duration" ? ATHLTHLocalization.choose(english: "meters", norwegian: "meter") : metric == "distance" || metric == "time" ? ATHLTHLocalization.choose(english: "seconds", norwegian: "sekunder") : ATHLTHLocalization.choose(english: "repetitions", norwegian: "repetisjoner")
                    TextField(ATHLTHLocalization.choose(english: "Target in ", norwegian: "Mål i ") + unit, value: Binding<Double?>(
                        get: { competitionSettings.race.goal(for: id) },
                        set: { value in
                            var goals = competitionSettings.race.scoringGoals ?? [:]
                            goals[ATHLTHCompetitionRaceRules.key(id)] = value
                            competitionSettings.race.scoringGoals = goals
                        }), format: .number)
                        .keyboardType(.decimalPad)
                        .padding(9).background(ATHLTHArenaV3Style.cream, in: RoundedRectangle(cornerRadius: 10))
                }
                competitionWeightBadge(competitionSettings.race.weight(for: id))

                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .athlthWorkoutMovementSurface()
                .dropDestination(for: String.self) { items, _ in
                    guard let raw = items.first, let source = UUID(uuidString: raw) else { return false }
                    return reorderCompetitionExercise(source, before: id)
                }
                }
            }
            ForEach(plannedMeasures) { item in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                            .frame(width: 28, height: 44)
                            .contentShape(Rectangle()).draggable(item.id.uuidString)
                            .accessibilityLabel("Dra for å flytte øvelsen")
                        ATHLTHWorkoutMovementArtwork(entry: measureArtworkEntry(item),
                            symbol: item.activity.symbol, size: 48)
                        VStack(alignment: .leading, spacing: 4) {
                            exerciseNumber((competitionSettings.selectedExerciseIDs?.count ?? 0)
                                + (plannedMeasures.firstIndex { $0.id == item.id } ?? 0))
                            Text(measureDisplayName(item))
                                .font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            Button {
                                convertingLibraryID = nil
                                editingMeasure = item
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "trophy")
                                    Text(item.measure.title).multilineTextAlignment(.leading)
                                    Image(systemName: "chevron.down").font(.caption2)
                                }.font(.subheadline.weight(.medium))
                                 .foregroundStyle(ATHLTHArenaV3Style.gold)
                                 .frame(minHeight: 28, alignment: .leading)
                                 .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            Text(reviewMeasureDetails(item, includesWeight: false))
                                .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                            exerciseTimeLabel(ATHLTHCompetitionTimeEstimate.value(for: item))
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Menu {
                            Button("Endre resultatmål", systemImage: "slider.horizontal.3") {
                                convertingLibraryID = nil
                                editingMeasure = item
                            }
                            if let libraryID = item.libraryID {
                                exerciseVenueMenu(id: libraryID, activity: item.activity)
                            }
                            competitionWeightMenu(Binding(
                                get: { plannedMeasures.first(where: { $0.id == item.id })?.pointsWeight ?? item.pointsWeight },
                                set: { weight in
                                    var items = plannedMeasures
                                    guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
                                    items[index].pointsWeight = weight
                                    competitionSettings.race.measureDrafts = items
                                }))
                            Button("Flytt opp", systemImage: "arrow.up") { moveMeasure(item.id, by: -1) }
                            Button("Flytt ned", systemImage: "arrow.down") { moveMeasure(item.id, by: 1) }
                            Button(role: .destructive) { removeMeasure(item.id) } label: {
                                Label("Fjern øvelse", systemImage: "minus.circle")
                            }
                        } label: {
                            Image(systemName: "ellipsis").foregroundStyle(ATHLTHArenaV3Style.gold)
                                .frame(width: 44, height: 44)
                        }.accessibilityLabel("Valg for konkurranseøvelse")
                    }
                    competitionWeightBadge(item.pointsWeight)
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .athlthWorkoutMovementSurface()
                .dropDestination(for: String.self) { items, _ in
                    guard let raw = items.first, let source = UUID(uuidString: raw) else { return false }
                    return reorderMeasure(source, before: item.id)
                }
            }
            if competitionSettings.race.routeID != nil && competitionSettings.race.routeExerciseID == nil {
                competitionRouteCard
            }
            if let time = competitionTotalTime {
                HStack(spacing: 10) {
                    Image(systemName: "clock")
                        .font(.title3)
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ATHLTHLocalization.choose(english: "Total time", norwegian: "Total tid"))
                            .font(.subheadline.weight(.semibold))
                        Text(ATHLTHLocalization.choose(english: "Per participant, without warm-up", norwegian: "Per deltaker, uten oppvarming"))
                            .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }
                    Spacer(minLength: 8)
                    Text(time).font(.headline).monospacedDigit()
                }
                .padding(14)
                .athlthWorkoutMovementSurface()
                .accessibilityElement(children: .combine)
            }
            if editExpected == editSnapshot && (editUndo != nil || editRedo != nil) {
                HStack {
                    Spacer()
                    Button { restoreCompetitionEdit(redo: false) } label: {
                        Label("Angre", systemImage: "arrow.uturn.backward")
                    }.disabled(editUndo == nil)
                    Button { restoreCompetitionEdit(redo: true) } label: {
                        Label("Gjør om", systemImage: "arrow.uturn.forward")
                    }.disabled(editRedo == nil)
                }.font(.caption.weight(.medium)).tint(ATHLTHArenaV3Style.gold)
            }
            competitionAddButtons
            if showTimedStrength {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Flest reps på tid").font(.subheadline.weight(.semibold))
                    Text(ATHLTHLocalization.choose(english: "The same time limit for each of the \(timedStrengthIDs.count) selected rep exercises. Each exercise earns its own points; there is no shared AMRAP clock.", norwegian: "Samme tidsgrense på hver av de \(timedStrengthIDs.count) valgte repetisjonsøvelsene. Hver øvelse gir egne poeng; ikke én felles AMRAP-klokke."))
                        .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                    Stepper(ATHLTHLocalization.choose(english: "\(timedStrengthSeconds) sec per exercise", norwegian: "\(timedStrengthSeconds) sek per øvelse"), value: $timedStrengthSeconds, in: 10...600, step: 10)
                    HStack {
                        Button("Avbryt") { showTimedStrength = false }
                        Spacer()
                        Button("Bruk format") { applyTimedStrength() }.disabled(timedStrengthIDs.isEmpty)
                    }.font(.subheadline.weight(.semibold))
                }.padding(12).background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ATHLTHArenaV3Style.line, lineWidth: 0.8))
                    .tint(ATHLTHArenaV3Style.gold)
            }
            if showGroupFormatScoring, let kind = pendingGroupFormat {
                VStack(alignment: .leading, spacing: 8) {
                    Text(kind.title).font(.subheadline.weight(.semibold))
                    Text(ATHLTHLocalization.choose(
                        english: "The same result for each selected repetition exercise. Each exercise earns its own points.",
                        norwegian: "Samme resultat på hver valgte repetisjonsøvelse. Hver øvelse gir egne poeng."))
                        .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                    if timedStrengthIDs.count < kind.minimumStrengthExercises {
                        Text(ATHLTHLocalization.choose(
                            english: "Add at least \(kind.minimumStrengthExercises) repetition exercises from the library.",
                            norwegian: "Legg til minst \(kind.minimumStrengthExercises) repetisjonsøvelser fra biblioteket."))
                            .font(.caption).foregroundStyle(.orange)
                        Button(ATHLTHLocalization.choose(english: "Choose exercises", norwegian: "Velg øvelser")) {
                            openExercisePicker(templates: false, activity: .strength)
                        }
                    } else {
                        Picker(ATHLTHLocalization.choose(english: "Result", norwegian: "Resultat"), selection: $groupFormatMeasure) {
                            Text(ATHLTHCompetitionMeasure.mostReps.title).tag(ATHLTHCompetitionMeasure.mostReps)
                            Text(ATHLTHCompetitionMeasure.repsInTime.title).tag(ATHLTHCompetitionMeasure.repsInTime)
                            Text(ATHLTHCompetitionMeasure.fastestReps.title).tag(ATHLTHCompetitionMeasure.fastestReps)
                        }
                        if groupFormatMeasure == .repsInTime {
                            Stepper(ATHLTHLocalization.choose(english: "\(timedStrengthSeconds) sec per exercise", norwegian: "\(timedStrengthSeconds) sek per øvelse"), value: $timedStrengthSeconds, in: 10...600, step: 10)
                        }
                        if groupFormatMeasure == .fastestReps {
                            Stepper(ATHLTHLocalization.choose(english: "Repetitions: \(groupFormatRepetitions)", norwegian: "Repetisjoner: \(groupFormatRepetitions)"), value: $groupFormatRepetitions, in: 1...1_000)
                        }
                    }
                    HStack {
                        Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) {
                            showGroupFormatScoring = false
                            pendingGroupFormat = nil
                        }
                        Spacer()
                        Button(ATHLTHLocalization.choose(english: "Use format", norwegian: "Bruk format")) { applyGroupFormat() }
                            .disabled(timedStrengthIDs.count < kind.minimumStrengthExercises)
                    }.font(.subheadline.weight(.semibold))
                }.padding(12).background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ATHLTHArenaV3Style.line, lineWidth: 0.8))
                    .tint(ATHLTHArenaV3Style.gold)
            }
            if let rematchSearchError {
                Text(rematchSearchError).font(.caption).foregroundStyle(.red)
                Button("Prøv på nytt") { exerciseDetailsRetry += 1 }
                    .font(.caption.weight(.semibold)).tint(ATHLTHArenaV3Style.gold)
            }
            if usesExplicitExercises {
                if !isDuel && !isRematch && plannedMeasures.isEmpty && !competitionSettings.race.effectiveScoringMode.needsGoal {
                    Button("Velg øvelser senere i stedet") {
                        competitionSettings.selectedExerciseIDs = nil
                        competitionSettings.race.measureDrafts = nil
                        competitionSettings.exerciseEnvironments = [:]
                        competitionSettings.race.scoringGoals = nil
                        competitionSettings.race.exerciseWeights = nil
                        exerciseCount = 4
                        exerciseMode = .owner
                    }
                    .font(.caption.weight(.medium))
                    .tint(ATHLTHArenaV3Style.gold)
                }
            }
        }
        .padding(15).background(ATHLTHArenaV3Style.panel())

    }

    private func exerciseNumber(_ index: Int) -> some View {
        Text(ATHLTHLocalization.choose(english: "Exercise \(index + 1)", norwegian: "Øvelse \(index + 1)"))
            .font(.caption2.weight(.semibold))
            .textCase(.uppercase)
            .tracking(0.8)
            .foregroundStyle(ATHLTHArenaV3Style.secondary)
    }

    private func competitionWeightMenu(_ weight: Binding<Int>) -> some View {
        Picker(selection: weight) {
            ForEach(1...5, id: \.self) { Text("\($0)×").tag($0) }
        } label: {
            Label(ATHLTHLocalization.choose(english: "Points weight", norwegian: "Poengvekt"), systemImage: "scalemass")
        }
        .pickerStyle(.menu)
    }

    /// Only shown when an exercise counts more than the others.
    @ViewBuilder
    private func competitionWeightBadge(_ weight: Int) -> some View {
        if weight != 1 {
            HStack(spacing: 6) {
                Image(systemName: "scalemass").foregroundStyle(ATHLTHArenaV3Style.gold)
                Text(ATHLTHLocalization.choose(english: "Points weight", norwegian: "Poengvekt")).foregroundStyle(ATHLTHArenaV3Style.secondary)
                Text("\(weight)×").fontWeight(.semibold).monospacedDigit()
            }
            .font(.caption)
            .padding(.leading, 4)
            .accessibilityElement(children: .combine)
        }
    }

    private var listedExerciseIDs: [UUID] {
        (competitionSettings.selectedExerciseIDs ?? []).filter { $0 != competitionSettings.race.routeExerciseID }
    }

    private var competitionRoute: TrainingRoute? {
        guard let id = competitionSettings.race.routeID else { return nil }
        return session.savedRoutes.first { $0.id == id || $0.sharedSourceRouteID == id }
    }

    private var routeScoreActivity: ATHLTHTournamentActivity {
        competitionSettings.race.routeActivity ?? .running
    }

    /// The route is one exercise card: map, the chosen result and a time
    /// that follows walking or running. Fastest time is a real distance
    /// template, so it earns points. The other route results stay on the
    /// competition without turning the rest of the list into a draft.
    private var competitionRouteCard: some View {
        let measure = competitionSettings.race.routeMeasure ?? .routeTime
        let index = competitionSettings.race.routeExerciseID.flatMap {
            competitionSettings.selectedExerciseIDs?.firstIndex(of: $0)
        } ?? listedExerciseIDs.count + plannedMeasures.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    .frame(width: 28, height: 44)
                    .contentShape(Rectangle())
                    .draggable(competitionSettings.race.routeExerciseID?.uuidString ?? "")
                    .accessibilityLabel("Dra for å flytte øvelsen")
                routeArtwork
                VStack(alignment: .leading, spacing: 4) {
                    exerciseNumber(index)
                    Text(competitionSettings.race.routeName)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        editRouteMeasure()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "trophy")
                            Text(routeTrophyText(measure)).multilineTextAlignment(.leading)
                            Image(systemName: "chevron.down").font(.caption2)
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                        .frame(minHeight: 28, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Text(routeScoreActivity == .walking
                         ? ATHLTHLocalization.choose(english: "Walking", norwegian: "Gange")
                         : ATHLTHLocalization.choose(english: "Running", norwegian: "Løping"))
                        .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                    if let estimate = routeTimeEstimate(measure) {
                        exerciseTimeLabel(estimate)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Menu {
                    Button(ATHLTHLocalization.choose(english: "Change route", norwegian: "Bytt rute"), systemImage: "arrow.left.arrow.right") {
                        routeMeasureActivity = routeScoreActivity
                        showingDuelRoute = true
                    }
                    Button(routeScoreActivity == .walking
                           ? ATHLTHLocalization.choose(english: "Score as running", norwegian: "Poeng som løping")
                           : ATHLTHLocalization.choose(english: "Score as walking", norwegian: "Poeng som gange")) {
                        toggleRouteActivity()
                    }
                    if let id = competitionSettings.race.routeExerciseID {
                        competitionWeightMenu(Binding(
                            get: { competitionSettings.race.weight(for: id) },
                            set: { value in
                                var weights = competitionSettings.race.exerciseWeights ?? [:]
                                weights[ATHLTHCompetitionRaceRules.key(id)] = value
                                competitionSettings.race.exerciseWeights = weights
                            }))
                    }
                    Button(role: .destructive) { removeCompetitionRoute() } label: {
                        Label(ATHLTHLocalization.choose(english: "Remove route", norwegian: "Fjern rute"), systemImage: "minus.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(ATHLTHArenaV3Style.gold)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(ATHLTHLocalization.choose(english: "Route options", norwegian: "Valg for ruten"))
            }
            if let id = competitionSettings.race.routeExerciseID {
                competitionWeightBadge(competitionSettings.race.weight(for: id))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .athlthWorkoutMovementSurface()
        .dropDestination(for: String.self) { items, _ in
            guard let raw = items.first, let source = UUID(uuidString: raw),
                  let target = competitionSettings.race.routeExerciseID else { return false }
            return reorderCompetitionExercise(source, before: target)
        }
    }

    @ViewBuilder
    private var routeArtwork: some View {
        if let route = competitionRoute {
            RouteMapSnapshotThumbnail(route: route, height: 48)
                .frame(width: 72, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
        } else {
            ATHLTHWorkoutMovementArtwork(entry: nil,
                symbol: routeScoreActivity == .walking ? "figure.walk" : "figure.run", size: 48)
        }
    }

    private func routeTrophyText(_ measure: ATHLTHCompetitionMeasure) -> String {
        if measure == .routeTime, let kilometers = competitionRoute?.distanceKilometers, kilometers > 0 {
            let meters = Int((kilometers * 1_000).rounded())
            let distance = ATHLTHCompetitionCardioTarget(activity: routeScoreActivity, treadmill: false,
                metric: .distance, value: max(meters, 1)).competitionValueText
            return measure.title + " · " + distance
        }
        if measure.needsDuration, let seconds = competitionSettings.race.routeDurationSeconds {
            let minutes = max(1, (seconds + 59) / 60)
            return measure.title + " · \(minutes) min"
        }
        return measure.title
    }

    private func routeTimeEstimate(_ measure: ATHLTHCompetitionMeasure) -> ATHLTHCompetitionTimeEstimate.Value? {
        if measure.needsDuration, let seconds = competitionSettings.race.routeDurationSeconds {
            return .init(seconds: seconds, exact: true)
        }
        if let kilometers = competitionRoute?.distanceKilometers {
            return ATHLTHCompetitionTimeEstimate.route(
                kilometers: kilometers, walking: routeScoreActivity == .walking)
        }
        return nil
    }

    private func editRouteMeasure() {
        guard let id = competitionSettings.race.routeID else { return }
        var draft = ATHLTHCompetitionMeasureDraft(activity: routeScoreActivity,
            measure: competitionSettings.race.routeMeasure ?? .routeTime,
            routeID: id, routeName: competitionSettings.race.routeName)
        if let seconds = competitionSettings.race.routeDurationSeconds { draft.durationSeconds = seconds }
        draft.pointsWeight = currentRoutePointsWeight()
        convertingLibraryID = nil
        editingMeasure = draft
    }

    private func selectCompetitionRoute(_ route: TrainingRoute) {
        let activity = competitionSettings.race.routeActivity ?? routeMeasureActivity
        var draft = ATHLTHCompetitionMeasureDraft(activity: activity,
            measure: competitionSettings.race.routeMeasure ?? .routeTime,
            routeID: route.id, routeName: String(route.title.prefix(120)))
        if let seconds = competitionSettings.race.routeDurationSeconds { draft.durationSeconds = seconds }
        draft.pointsWeight = currentRoutePointsWeight()
        applyRouteMeasure(draft, kilometers: route.distanceKilometers)
    }

    private func toggleRouteActivity() {
        let next: ATHLTHTournamentActivity = routeScoreActivity == .walking ? .running : .walking
        guard competitionLibraryActivities.contains(next), let id = competitionSettings.race.routeID else { return }
        var draft = ATHLTHCompetitionMeasureDraft(activity: next,
            measure: competitionSettings.race.routeMeasure ?? .routeTime,
            routeID: id, routeName: competitionSettings.race.routeName)
        if let seconds = competitionSettings.race.routeDurationSeconds { draft.durationSeconds = seconds }
        draft.pointsWeight = currentRoutePointsWeight()
        applyRouteMeasure(draft, kilometers: competitionRoute?.distanceKilometers)
    }

    private func applyRouteMeasure(_ value: ATHLTHCompetitionMeasureDraft, kilometers: Double? = nil) {
        guard let routeID = value.routeID, ATHLTHCompetitionMeasure.route.contains(value.measure),
              value.activity == .running || value.activity == .walking else { return }
        allowedActivities.insert(value.activity)
        competitionSettings.race.routeID = routeID
        competitionSettings.race.routeName = String((value.routeName ?? "").prefix(120))
        competitionSettings.race.routeActivity = value.activity
        competitionSettings.race.routeMeasure = value.measure
        competitionSettings.race.routeDurationSeconds = value.measure.needsDuration ? value.durationSeconds : nil
        let remaining = plannedMeasures.filter { $0.routeID == nil }
        competitionSettings.race.measureDrafts = remaining.isEmpty ? nil : remaining
        let distance = kilometers ?? competitionRoute?.distanceKilometers
        if value.measure == .routeTime, let distance, distance > 0 {
            syncRouteTemplate(activity: value.activity, meters: Int((distance * 1_000).rounded()),
                              pointsWeight: value.pointsWeight)
        } else {
            removeRouteTemplate()
        }
        if competitionSettings.selectedExerciseIDs == nil { competitionSettings.selectedExerciseIDs = [] }
        exerciseMode = .owner
        exerciseCount = totalExerciseCount
    }

    private func syncRouteTemplate(activity: ATHLTHTournamentActivity, meters: Int, pointsWeight: Int) {
        let target = ATHLTHCompetitionCardioTarget(activity: activity, treadmill: false, metric: .distance, value: meters)
        guard target.isValid else {
            removeRouteTemplate()
            return
        }
        if let existing = competitionSettings.race.routeExerciseID,
           (competitionSettings.selectedExerciseIDs ?? []).contains(existing) {
            addCardio(target, replacing: existing, linksRoute: true, routePointsWeight: pointsWeight)
        } else {
            addCardio(target, linksRoute: true, routePointsWeight: pointsWeight)
        }
    }

    private func currentRoutePointsWeight() -> Int {
        guard let id = competitionSettings.race.routeExerciseID else { return 1 }
        return competitionSettings.race.weight(for: id)
    }

    private func removeRouteTemplate() {
        guard let id = competitionSettings.race.routeExerciseID else { return }
        competitionSettings.race.routeExerciseID = nil
        competitionSettings.selectedExerciseIDs?.removeAll { $0 == id }
        competitionSettings.exerciseEnvironments.removeValue(forKey: id)
        competitionSettings.race.scoringGoals?.removeValue(forKey: ATHLTHCompetitionRaceRules.key(id))
        competitionSettings.race.exerciseWeights?.removeValue(forKey: ATHLTHCompetitionRaceRules.key(id))
        exerciseActivities[id] = nil
        exerciseDetails[id] = nil
        exerciseCount = totalExerciseCount
    }

    private func removeCompetitionRoute() {
        removeRouteTemplate()
        competitionSettings.race.routeID = nil
        competitionSettings.race.routeName = ""
        competitionSettings.race.routeActivity = nil
        competitionSettings.race.routeMeasure = nil
        competitionSettings.race.routeDurationSeconds = nil
        exerciseCount = totalExerciseCount
    }

    /// Running and walking from the library open the same result editor as
    /// the other exercises, instead of becoming a fixed 30 minute run.
    private func openLibraryCardioMeasure(_ selection: CompetitionCardioSelection) {
        guard totalExerciseCount < 12, competitionLibraryActivities.contains(selection.activity) else { return }
        var draft = ATHLTHCompetitionMeasureDraft(activity: selection.activity, measure: .distanceInTime,
            cardioChoice: selection.choice == .ordinary ? nil : selection.choice)
        draft.durationSeconds = ATHLTHCompetitionCardioTarget.defaultSeconds
        if selection.choice == .treadmill { draft.treadmillInclinePercent = 0 }
        if selection.choice == .incline {
            draft.cardioChoice = .incline
            draft.treadmillInclinePercent = 1
        }
        convertingLibraryID = nil
        editingMeasure = draft
    }

    /// Distance and time limits the server already scores. Intervals and
    /// incline stay drafts, because those rules are not published yet.
    private func publishableCardioTarget(_ value: ATHLTHCompetitionMeasureDraft) -> ATHLTHCompetitionCardioTarget? {
        guard value.routeID == nil, value.libraryID == nil,
              value.activity == .running || value.activity == .walking,
              value.cardioChoice != .incline else { return nil }
        let treadmill = value.cardioChoice == .treadmill
        let target: ATHLTHCompetitionCardioTarget
        switch value.measure {
        case .distanceInTime:
            target = .init(activity: value.activity, treadmill: treadmill, metric: .duration, value: value.durationSeconds)
        case .fastestDistance, .sprint:
            target = .init(activity: value.activity, treadmill: treadmill, metric: .distance, value: value.distanceMeters)
        default:
            return nil
        }
        return target.isValid ? target : nil
    }

    private func measureDisplayName(_ item: ATHLTHCompetitionMeasureDraft) -> String {
        item.libraryID.flatMap { exerciseLibrary.entry(withID: $0) }.map { exerciseLibrary.localizedExerciseName($0) }
            ?? item.cardioChoice.map { $0.title(walking: item.activity == .walking) }
            ?? item.libraryName ?? item.routeName ?? item.measure.title
    }

    private func reorderMeasure(_ source: UUID, before target: UUID) -> Bool {
        var items = plannedMeasures
        guard source != target, let old = items.firstIndex(where: { $0.id == source }),
              items.contains(where: { $0.id == target }) else { return false }
        let moved = items.remove(at: old)
        guard let index = items.firstIndex(where: { $0.id == target }) else { return false }
        items.insert(moved, at: index)
        competitionSettings.race.measureDrafts = items
        return true
    }

    private func moveMeasure(_ id: UUID, by offset: Int) {
        var items = plannedMeasures
        guard let index = items.firstIndex(where: { $0.id == id }), items.indices.contains(index + offset) else { return }
        items.swapAt(index, index + offset)
        competitionSettings.race.measureDrafts = items
    }

    private func moveCompetitionExercise(_ id: UUID, by offset: Int) {
        guard var ids = competitionSettings.selectedExerciseIDs,
              let index = ids.firstIndex(of: id), ids.indices.contains(index + offset) else { return }
        ids.swapAt(index, index + offset)
        competitionSettings.selectedExerciseIDs = ids
    }

    private func reorderCompetitionExercise(_ source: UUID, before target: UUID) -> Bool {
        guard source != target, var ids = competitionSettings.selectedExerciseIDs,
              let old = ids.firstIndex(of: source), ids.contains(target) else { return false }
        ids.remove(at: old)
        guard let destination = ids.firstIndex(of: target) else { return false }
        ids.insert(source, at: destination)
        competitionSettings.selectedExerciseIDs = ids
        return true
    }

    private func openExercisePicker(templates: Bool, activity: ATHLTHTournamentActivity? = nil, curated: Bool = false) {
        exerciseTemplatesOnly = curated ? false : templates
        exerciseCuratedPresets = curated
        exercisePickerActivity = curated ? .strength : activity
        showingExerciseLibrary = true
    }

    private func rememberCompetitionEdit() {
        editUndo = editSnapshot
        editRedo = nil
        editExpected = nil
    }

    private func restoreCompetitionEdit(redo: Bool) {
        guard editExpected == editSnapshot, let snapshot = redo ? editRedo : editUndo else { return }
        if redo { editUndo = editSnapshot; editRedo = nil }
        else { editRedo = editSnapshot; editUndo = nil }
        competitionSettings = snapshot.settings
        exerciseMode = snapshot.mode
        exerciseCount = snapshot.count
        editExpected = snapshot
    }

    private var timedStrengthIDs: [UUID] {
        (competitionSettings.selectedExerciseIDs ?? []).filter {
            exerciseDetails[$0]?.canCustomizeMeasure == true &&
            exerciseDetails[$0]?.metric == "repetitions" && exerciseActivities[$0] == .strength
        }
    }

    private func applyTimedStrength() {
        let ids = timedStrengthIDs
        guard !ids.isEmpty, allowedActivities.contains(.strength),
              !competitionSettings.race.effectiveScoringMode.needsGoal,
              proofMode == .opponent, (10...600).contains(timedStrengthSeconds),
              competitionSettings.race.recordingDevice == .any else { return }
        var drafts: [ATHLTHCompetitionMeasureDraft] = []
        for id in ids {
            guard let detail = exerciseDetails[id] else { return }
            var draft = ATHLTHCompetitionMeasureDraft(activity: .strength, measure: .repsInTime,
                libraryID: id, libraryName: detail.name)
            draft.durationSeconds = timedStrengthSeconds
            draft.pointsWeight = competitionSettings.race.weight(for: id)
            guard draft.isValid else { return }
            drafts.append(draft)
        }
        rememberCompetitionEdit()
        let removed = Set(ids)
        competitionSettings.selectedExerciseIDs?.removeAll { removed.contains($0) }
        for id in ids {
            competitionSettings.race.exerciseWeights?.removeValue(forKey: ATHLTHCompetitionRaceRules.key(id))
        }
        competitionSettings.race.measureDrafts = plannedMeasures + drafts
        exerciseMode = .owner
        exerciseCount = totalExerciseCount
        editExpected = editSnapshot
        showTimedStrength = false
    }

    /// Circuit, superset and EMOM reuse the same scored library exercises.
    /// The chosen result is what the competition compares.
    private func applyGroupFormat() {
        guard let kind = pendingGroupFormat else { return }
        let ids = timedStrengthIDs
        guard ids.count >= kind.minimumStrengthExercises,
              [.mostReps, .repsInTime, .fastestReps].contains(groupFormatMeasure),
              allowedActivities.contains(.strength),
              !competitionSettings.race.effectiveScoringMode.needsGoal,
              proofMode == .opponent, competitionSettings.race.recordingDevice == .any else { return }
        if groupFormatMeasure == .repsInTime && !(10...600).contains(timedStrengthSeconds) { return }
        var drafts: [ATHLTHCompetitionMeasureDraft] = []
        for id in ids {
            guard let detail = exerciseDetails[id] else { return }
            var draft = ATHLTHCompetitionMeasureDraft(activity: .strength, measure: groupFormatMeasure,
                libraryID: id, libraryName: detail.name)
            if groupFormatMeasure == .repsInTime { draft.durationSeconds = timedStrengthSeconds }
            if groupFormatMeasure == .fastestReps { draft.repetitions = groupFormatRepetitions }
            draft.pointsWeight = competitionSettings.race.weight(for: id)
            guard draft.isValid else { return }
            drafts.append(draft)
        }
        rememberCompetitionEdit()
        let removed = Set(ids)
        competitionSettings.selectedExerciseIDs?.removeAll { removed.contains($0) }
        for id in ids {
            competitionSettings.race.exerciseWeights?.removeValue(forKey: ATHLTHCompetitionRaceRules.key(id))
        }
        competitionSettings.race.measureDrafts = plannedMeasures + drafts
        exerciseMode = .owner
        exerciseCount = totalExerciseCount
        editExpected = editSnapshot
        showGroupFormatScoring = false
        pendingGroupFormat = nil
    }

    /// Running and walking measures have no library exercise of their own,
    /// so they borrow the picture of the matching one.
    private func measureArtworkEntry(_ item: ATHLTHCompetitionMeasureDraft) -> ExerciseLibraryEntry? {
        if let id = item.libraryID { return exerciseLibrary.entry(withID: id) }
        guard item.activity == .running || item.activity == .walking else { return nil }
        return (item.cardioChoice ?? .ordinary).libraryEntry(walking: item.activity == .walking,
                                                             entries: exerciseLibrary.selectableExercises)
    }

    /// Strength exercises scored on repetitions or hold time let each
    /// participant choose the weight, which the others need to know.
    private func libraryLoadDescription(_ id: UUID) -> String? {
        guard let detail = exerciseDetails[id], detail.canCustomizeMeasure,
              exerciseActivities[id] == .strength,
              detail.metric == "repetitions" || detail.metric == "time" else { return nil }
        return ATHLTHCompetitionLoadMode.individual.title
    }

    private func libraryTimeEstimate(_ id: UUID) -> ATHLTHCompetitionTimeEstimate.Value? {
        guard let detail = exerciseDetails[id] else { return nil }
        return ATHLTHCompetitionTimeEstimate.value(metric: detail.metric, targetValue: detail.targetValue,
                                                   walking: exerciseActivities[id] == .walking)
    }

    private func exerciseTimeLabel(_ estimate: ATHLTHCompetitionTimeEstimate.Value) -> some View {
        let text = estimate.exact ? "\(estimate.minutes) min"
            : ATHLTHLocalization.choose(english: "Approx. ", norwegian: "Ca. ") + "\(estimate.minutes) min"
        return Label(text, systemImage: "clock")
            .font(.caption)
            .foregroundStyle(ATHLTHArenaV3Style.secondary)
            .accessibilityLabel(ATHLTHLocalization.choose(english: "Estimated time ", norwegian: "Estimert tid ") + text)
    }

    private var competitionTotalTime: String? {
        let library = (competitionSettings.selectedExerciseIDs ?? []).compactMap { libraryTimeEstimate($0) }
        let measures = plannedMeasures.map { ATHLTHCompetitionTimeEstimate.value(for: $0) }
        var values = library + measures
        if competitionSettings.race.routeExerciseID == nil, let route = routeTimeEstimate(competitionSettings.race.routeMeasure ?? .routeTime),
           competitionSettings.race.routeID != nil {
            values.append(route)
        }
        guard !values.isEmpty else { return nil }
        let total = ATHLTHCompetitionTimeEstimate.Value(
            seconds: values.reduce(0) { $0 + $1.seconds },
            exact: values.allSatisfy(\.exact))
        let prefix: String
        if values.count < totalExerciseCount {
            prefix = ATHLTHLocalization.choose(english: "At least ", norwegian: "Minst ")
        } else if total.exact {
            prefix = ""
        } else {
            prefix = ATHLTHLocalization.choose(english: "Approx. ", norwegian: "Ca. ")
        }
        return prefix + "\(total.minutes) min"
    }

    private var competitionLibraryActivities: Set<ATHLTHTournamentActivity> {
        if let fixedActivity { return [fixedActivity] }
        return Set([.strength, .walking, .running]).union(allowedActivities)
    }

    private func applyCardioSelection(_ selection: CompetitionCardioSelection, interval: Bool = false) {
        guard totalExerciseCount < 12, competitionLibraryActivities.contains(selection.activity) else { return }
        if !interval && selection.choice != .incline {
            addCardio(.init(activity: selection.activity, treadmill: selection.choice == .treadmill))
            return
        }
        if !interval {
            cardioStart = selection
            showingCardioLibrary = true
            return
        }
        convertingLibraryID = nil
        editingMeasure = ATHLTHCompetitionMeasureDraft(activity: selection.activity, measure: .intervalDistance,
            cardioChoice: selection.choice, treadmillInclinePercent: selection.choice == .treadmill ? 0 : nil)
    }

    private func addCardioTarget(_ item: ATHLTHTournamentExerciseSearchResult) {
        guard totalExerciseCount < 12, !competitionSettings.editorExerciseIDs.contains(item.id),
              competitionLibraryActivities.contains(item.activity), item.hasSupportedMetric else { return }
        allowedActivities.insert(item.activity)
        var ids = competitionSettings.selectedExerciseIDs ?? []
        ids.append(item.id)
        competitionSettings.selectedExerciseIDs = ids
        competitionSettings.coachExerciseIDs = []
        exerciseMode = .owner
        rematchNames[item.id] = item.name
        exerciseDetails[item.id] = item
        exerciseActivities[item.id] = item.activity
        exerciseMetrics[item.id] = item.metric
        exerciseCount = totalExerciseCount
    }

    private func addCardio(_ target: ATHLTHCompetitionCardioTarget, replacing oldID: UUID? = nil, linksRoute: Bool = false, routePointsWeight: Int? = nil) {
        Task {
            do {
                let item = try await ATHLTHTournamentLobbyCloudService().competitionCardioTarget(target)
                // A route change or removal can finish before this template returns.
                // Only the current fastest-time route may keep the catalog exercise.
                let attach = linksRoute && competitionSettings.race.routeID != nil &&
                    competitionSettings.race.routeMeasure == .routeTime
                guard !linksRoute || attach else { return }
                let taken = competitionSettings.editorExerciseIDs.contains(item.id)
                if taken && item.id != oldID {
                    cardioError = ATHLTHLocalization.choose(english: "This exercise is already in the list. Choose another distance or time.",
                                                            norwegian: "Denne øvelsen er allerede i listen. Velg en annen distanse eller tid.")
                    return
                }
                guard let oldID else {
                    addCardioTarget(item)
                    if attach, (competitionSettings.selectedExerciseIDs ?? []).contains(item.id) {
                        competitionSettings.race.routeExerciseID = item.id
                        storeRoutePointsWeight(routePointsWeight, for: item.id)
                    }
                    return
                }
                replaceCardioTarget(oldID, with: item)
                if attach, (competitionSettings.selectedExerciseIDs ?? []).contains(item.id) {
                    competitionSettings.race.routeExerciseID = item.id
                    storeRoutePointsWeight(routePointsWeight, for: item.id)
                }
            } catch {
                cardioError = ATHLTHLocalization.choose(english: "Check your connection and try again.", norwegian: "Sjekk nettet og prøv igjen.")
            }
        }
    }

    private func storeRoutePointsWeight(_ weight: Int?, for id: UUID) {
        guard let weight, (1...5).contains(weight) else { return }
        var weights = competitionSettings.race.exerciseWeights ?? [:]
        weights[ATHLTHCompetitionRaceRules.key(id)] = weight
        competitionSettings.race.exerciseWeights = weights
    }

    private func replaceCardioTarget(_ oldID: UUID, with item: ATHLTHTournamentExerciseSearchResult) {
        guard oldID != item.id, var ids = competitionSettings.selectedExerciseIDs,
              let index = ids.firstIndex(of: oldID), !ids.contains(item.id) else { return }
        rememberCompetitionEdit()
        ids[index] = item.id
        competitionSettings.selectedExerciseIDs = ids
        rematchNames[item.id] = item.name
        exerciseDetails[item.id] = item
        exerciseActivities[item.id] = item.activity
        exerciseMetrics[item.id] = item.metric
        if let environment = competitionSettings.exerciseEnvironments.removeValue(forKey: oldID) {
            competitionSettings.exerciseEnvironments[item.id] = environment
        }
        let oldKey = ATHLTHCompetitionRaceRules.key(oldID)
        competitionSettings.race.scoringGoals?.removeValue(forKey: oldKey)
        if let weight = competitionSettings.race.exerciseWeights?.removeValue(forKey: oldKey) {
            competitionSettings.race.exerciseWeights?[ATHLTHCompetitionRaceRules.key(item.id)] = weight
        }
        editExpected = editSnapshot
    }

    private func cardioTarget(_ id: UUID) -> ATHLTHCompetitionCardioTarget? {
        exerciseDetails[id].flatMap { ATHLTHCompetitionCardioTarget($0) }
    }

    private func selectedExerciseEntry(_ id: UUID) -> ExerciseLibraryEntry? {
        guard let target = cardioTarget(id) else { return exerciseLibrary.entry(withID: id) }
        return target.choice.libraryEntry(walking: target.activity == .walking,
                                          entries: exerciseLibrary.selectableExercises)
    }

    private func selectedExerciseName(_ id: UUID) -> String {
        if id == competitionSettings.race.routeExerciseID, !competitionSettings.race.routeName.isEmpty {
            return competitionSettings.race.routeName
        }
        if let target = cardioTarget(id) {
            return target.competitionTitle
        }
        return exerciseLibrary.entry(withID: id).map { exerciseLibrary.localizedExerciseName($0) }
            ?? rematchNames[id] ?? ATHLTHLocalization.choose(english: "Selected exercise", norwegian: "Valgt øvelse")
    }

    private func selectedExerciseDetail(_ id: UUID) -> String {
        if id == competitionSettings.race.routeExerciseID {
            return routeTrophyText(competitionSettings.race.routeMeasure ?? .routeTime)
        }
        if let target = cardioTarget(id) { return target.competitionValueText }
        return exerciseDetails[id]?.resultDescription ?? ""
    }

    private var competitionFormatLibrary: some View {
        let supportsCardio = competitionLibraryActivities.contains(.walking) || competitionLibraryActivities.contains(.running)
        let supportsTimedStrength = competitionLibraryActivities.contains(.strength) &&
            !competitionSettings.race.effectiveScoringMode.needsGoal &&
            proofMode == .opponent && competitionSettings.race.recordingDevice == .any
        return NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 13) {
                    ForEach(ATHLTHWorkoutFormatCatalogue.kinds(allowsStrength: true), id: \.self) { kind in
                        let group = kind == .circuit || kind == .superset || kind == .emom
                        let enabled = (kind == .intervals && supportsCardio && totalExerciseCount < 12) ||
                            (kind == .amrap && supportsTimedStrength && (!timedStrengthIDs.isEmpty || totalExerciseCount < 12)) ||
                            (group && supportsTimedStrength && totalExerciseCount < 12)
                        VStack(alignment: .leading, spacing: 4) {
                            ATHLTHWorkoutFormatRow(kind: kind) {
                                selectedCompetitionFormat = kind
                                showingCompetitionFormats = false
                            }
                            .disabled(!enabled)
                            .opacity(enabled ? 1 : 0.5)
                            if kind == .amrap && enabled {
                                Text("Konkurranse: flest repetisjoner på tid per øvelse. Hver øvelse får egne poeng.")
                                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                            } else if group && enabled {
                                Text(ATHLTHLocalization.choose(english: "Competition: choose most reps, reps for time, or fastest completion. Each exercise earns its own points.", norwegian: "Konkurranse: velg flest repetisjoner, flest på tid eller raskest gjennomføring. Hver øvelse får egne poeng."))
                                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                            } else if !enabled {
                                Text("Ikke tilgjengelig med gjeldende konkurranseregler.")
                                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle("Format")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { ATHLTHWorkoutFormatHeader() }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ferdig") { showingCompetitionFormats = false }
                }
            }
        }
    }

    private var canReplaceWithCoach: Bool {
        totalExerciseCount > 0 && plannedMeasures.isEmpty &&
        !competitionSettings.race.effectiveScoringMode.needsGoal &&
        (competitionSettings.race.exerciseWeights ?? [:]).values.allSatisfy { $0 == 1 } &&
        (competitionSettings.race.scoringGoals ?? [:]).isEmpty &&
        competitionSettings.exerciseEnvironments.isEmpty
    }

    private func openCompetitionCoach(replacing: Bool) {
        guard replacing ? canReplaceWithCoach : totalExerciseCount < 12 else { return }
        coachReplacesSelection = replacing
        coachReplacementIDs = replacing ? (competitionSettings.selectedExerciseIDs ?? []) : []
        showingCompetitionCoach = true
    }

    private var competitionAddButtons: some View {
        let enabled = totalExerciseCount < 12
        let cardio = [ATHLTHTournamentActivity.walking, .running].filter { allowedActivities.contains($0) }
        let hasCardio = competitionLibraryActivities.contains(.walking) || competitionLibraryActivities.contains(.running)
        return VStack(alignment: .leading, spacing: 12) {
            if enabled {
                Text(ATHLTHLocalization.choose(english: "Add exercise \(totalExerciseCount + 1)",
                                               norwegian: "Legg til øvelse \(totalExerciseCount + 1)"))
                    .font(.headline)
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            if totalExerciseCount > 0 {
                compactAddButtons(hasCardio: hasCardio, cardio: cardio, canAddExercise: enabled)
            } else {
                VStack(spacing: 0) {
                    competitionAddButton(ATHLTHLocalization.choose(english: "Exercise library", norwegian: "Øvelsesbibliotek"), symbol: "books.vertical", detail: ATHLTHLocalization.choose(english: "All exercises, with filters", norwegian: "Alle øvelser, med filtre")) {
                        openExercisePicker(templates: false)
                    }
                    if hasCardio {
                        addDivider
                        competitionAddButton(ATHLTHLocalization.choose(english: "Running and walking", norwegian: "Løping og gange"), symbol: "figure.run", detail: ATHLTHLocalization.choose(english: "Distance, time or treadmill", norwegian: "Distanse, tid eller tredemølle")) {
                            cardioForInterval = false
                            cardioStart = nil
                            showingCardioLibrary = true
                        }
                        .accessibilityIdentifier("athlth-competition-cardio-library")
                    }
                    if competitionLibraryActivities.contains(.running) {
                        addDivider
                        sprintButton(compact: false)
                    }
                    if competitionLibraryActivities.contains(.strength) {
                        addDivider
                        competitionAddButton(ATHLTHLocalization.choose(english: "Preset exercises", norwegian: "Ferdige øvelser"), symbol: "checkmark.seal", detail: ATHLTHLocalization.choose(english: "The most common competition exercises", norwegian: "De vanligste konkurranseøvelsene")) {
                            openExercisePicker(templates: false, curated: true)
                        }
                    }
                    addDivider
                    competitionAddButton("Format", symbol: "square.stack.3d.up", detail: ATHLTHLocalization.choose(english: "Intervals, circuit or most reps for time", norwegian: "Intervaller, sirkel eller flest repetisjoner på tid")) {
                        showingCompetitionFormats = true
                    }
                    .accessibilityIdentifier("athlth-competition-format-library")
                    if cardio.contains(.running) || cardio.contains(.walking) || competitionLibraryActivities.contains(.running) || competitionLibraryActivities.contains(.walking) {
                        addDivider
                        competitionAddButton(ATHLTHLocalization.choose(english: "Route", norwegian: "Rute"),
                                             symbol: "point.topleft.down.curvedto.point.bottomright.up",
                                             detail: ATHLTHLocalization.choose(english: "Map, walking or running, and the result", norwegian: "Kart, gange eller løping, og resultatmålet")) {
                            routeMeasureActivity = competitionLibraryActivities.contains(.running) ? .running : .walking
                            showingDuelRoute = true
                        }
                        .accessibilityIdentifier("athlth-competition-route-menu")
                    }
                }
                .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(ATHLTHArenaV3Style.line, lineWidth: 0.8).allowsHitTesting(false)
                }
            }
            HStack(spacing: 12) {
                Spacer(minLength: 4)
                Menu {
                    Button("Bygg med Coach", systemImage: "sparkles") { openCompetitionCoach(replacing: false) }
                        .disabled(!enabled)
                    Button("Forbedre med Coach", systemImage: "wand.and.stars") { openCompetitionCoach(replacing: true) }
                        .disabled(!canReplaceWithCoach)
                } label: {
                    Label("Coach", systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(ATHLTHArenaV3Style.gold.opacity(0.07), in: Capsule())
                }
                .disabled(!enabled && !canReplaceWithCoach)
            }
            .foregroundStyle(ATHLTHArenaV3Style.gold)
            .buttonStyle(.plain)
        }
        .modifier(ATHLTHCompetitionCardioEditing(edit: $editingCardio, error: $cardioError) { id, target in
            addCardio(target, replacing: id)
        })
        .sheet(item: $editingDistance) { item in
            ATHLTHCompetitionSprintDistanceEditor(meters: item.target.value) { meters in
                var target = item.target
                target.metric = .distance
                target.value = meters
                addCardio(target, replacing: item.id)
            }
        }
    }

    private func compactAddButtons(hasCardio: Bool, cardio: [ATHLTHTournamentActivity],
                                   canAddExercise: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            compactAddButton(ATHLTHLocalization.choose(english: "Library", norwegian: "Bibliotek"), symbol: "books.vertical") {
                openExercisePicker(templates: false)
            }
            .disabled(!canAddExercise)
            if hasCardio {
                compactAddButton(ATHLTHLocalization.choose(english: "Running", norwegian: "Løp og gange"), symbol: "figure.run") {
                    cardioForInterval = false
                    cardioStart = nil
                    showingCardioLibrary = true
                }
                .accessibilityIdentifier("athlth-competition-cardio-library")
                .disabled(!canAddExercise)
            }
            if competitionLibraryActivities.contains(.running) {
                sprintButton(compact: true).disabled(!canAddExercise)
            }
            if competitionLibraryActivities.contains(.strength) {
                compactAddButton(ATHLTHLocalization.choose(english: "Presets", norwegian: "Ferdige"), symbol: "checkmark.seal") {
                    openExercisePicker(templates: false, curated: true)
                }
                .disabled(!canAddExercise)
            }
            compactAddButton("Format", symbol: "square.stack.3d.up") {
                showingCompetitionFormats = true
            }
            .accessibilityIdentifier("athlth-competition-format-library")
            .disabled(!canAddExercise)
            if competitionLibraryActivities.contains(.running) || competitionLibraryActivities.contains(.walking) {
                compactAddButton(ATHLTHLocalization.choose(english: "Route", norwegian: "Rute"),
                                 symbol: "point.topleft.down.curvedto.point.bottomright.up") {
                    routeMeasureActivity = competitionLibraryActivities.contains(.running) ? .running : .walking
                    showingDuelRoute = true
                }
                .accessibilityIdentifier("athlth-competition-route-menu")
                .disabled(!canAddExercise)
            }
        }
    }

    /// A sprint starts at 100 m. The distance is chosen on the exercise afterwards.
    private func sprintButton(compact: Bool) -> some View {
        Button {
            addCardio(.init(activity: .running, treadmill: false, metric: .distance, value: 100))
        } label: {
            if compact {
                compactAddLabel("Sprint", symbol: "bolt")
            } else {
                competitionAddLabel("Sprint", symbol: "bolt",
                                    detail: ATHLTHLocalization.choose(english: "Fastest time. Starts at 100 m.",
                                                                      norwegian: "Raskest tid. Starter på 100 m."))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ATHLTHLocalization.choose(english: "Add a sprint", norwegian: "Legg til sprint"))
        .accessibilityIdentifier("athlth-competition-sprint-menu")
    }

    private func compactAddButton(_ title: String, symbol: String,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            compactAddLabel(title, symbol: symbol)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func compactAddLabel(_ title: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(ATHLTHArenaV3Style.gold)
                .accessibilityHidden(true)
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHArenaV3Style.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(ATHLTHPlanDesign.surface, in: Capsule())
        .overlay { Capsule().strokeBorder(ATHLTHArenaV3Style.line, lineWidth: 0.8).allowsHitTesting(false) }
        .contentShape(Capsule())
    }

    private var addDivider: some View {
        Rectangle().fill(ATHLTHArenaV3Style.line.opacity(0.7)).frame(height: 0.7).padding(.leading, 66)
    }

    private func competitionAddLabel(_ title: String, symbol: String, detail: String) -> some View {
        HStack(spacing: 13) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(ATHLTHArenaV3Style.gold)
                .frame(width: 40, height: 40)
                .background(ATHLTHPlanDesign.selectedSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHArenaV3Style.ink)
                Text(detail).font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary).lineLimit(2)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHArenaV3Style.secondary.opacity(0.7))
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func competitionAddButton(_ title: String, symbol: String, detail: String,
                                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            competitionAddLabel(title, symbol: symbol, detail: detail)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title + ". " + detail)
        .accessibilityHint(ATHLTHLocalization.choose(english: "Add competition exercise", norwegian: "Legg til konkurranseøvelse"))
        .disabled(totalExerciseCount >= 12)
        .opacity(totalExerciseCount < 12 ? 1 : 0.5)
    }

    private func exerciseVenueMenu(id: UUID, activity: ATHLTHTournamentActivity) -> some View {
        let inherited = competitionSettings.effectiveEnvironment(activity: activity)
        let options = competitionSettings.allowedEnvironments(activity: activity, exerciseID: id)
        let current = competitionSettings.exerciseEnvironments[id]
        return Menu {
            Button {
                competitionSettings.exerciseEnvironments.removeValue(forKey: id)
            } label: {
                Label("Samme som fellesregelen", systemImage: current == nil ? "checkmark.circle.fill" : "circle")
            }
            ForEach(ATHLTHCompetitionEnvironment.allCases.filter {
                $0 != inherited && options.contains($0)
            }) { value in
                Button {
                    competitionSettings.exerciseEnvironments[id] = value
                } label: {
                    Label(value.title, systemImage: current == value ? "checkmark.circle.fill" : "circle")
                }
            }
        } label: {
            Label(current.map { ATHLTHLocalization.choose(english: "Training environment · ", norwegian: "Treningsmiljø · ") + $0.title } ?? ATHLTHLocalization.choose(english: "Training environment", norwegian: "Treningsmiljø"),
                  systemImage: "location")
        }
    }

    private var exerciseRulesSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            sectionTitle(ATHLTHLocalization.choose(english: "Choose exercises", norwegian: "Velg øvelser"))
            Text("Bestem hvordan konkurransens øvelser skal settes sammen.")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)

            ForEach(ATHLTHTournamentExerciseMode.allCases) { mode in
                Button {
                    exerciseMode = mode
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: mode.symbol)
                            .font(.system(size: 18, weight: .light))
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                            .frame(width: 34)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(mode.title)
                                .font(.subheadline.weight(.semibold))
                            Text(mode.detail)
                                .font(.caption)
                                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 5)
                        Image(systemName: exerciseMode == mode
                              ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                    }
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                    .padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ATHLTHArenaV3Style.panel())
                }
                .buttonStyle(.plain)
            }

            if exerciseMode == .open {
                Label("Alle øvelsene deltakerne legger til blir med – det er ingen fast grense på fire.",
                      systemImage: "person.3.sequence")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    .padding(14)
                    .frame(maxWidth: .infinity,alignment: .leading)
                    .background(ATHLTHArenaV3Style.panel())
            } else {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Antall øvelser")
                            .font(.subheadline.weight(.medium))
                        Text("Velg mellom 1 og 12")
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }
                    Spacer()
                    Stepper(value: $exerciseCount, in: 1...12) {
                        Text("\(exerciseCount)")
                            .font(.headline.monospacedDigit())
                    }
                    .fixedSize()
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ATHLTHArenaV3Style.panel())
            }

            if exerciseMode == .vote {
                VStack(spacing: 12) {
                    DatePicker("Forslagsfrist", selection: $proposalsCloseAt,
                               in: Date().addingTimeInterval(120)...,
                               displayedComponents: [.date, .hourAndMinute])
                    DatePicker("Stemmefrist", selection: $votesCloseAt,
                               in: proposalsCloseAt.addingTimeInterval(60)...,
                               displayedComponents: [.date, .hourAndMinute])
                    Text(ATHLTHLocalization.choose(english: "Everyone gets up to \(exerciseCount) votes – one per exercise. Not voting is perfectly fine. The \(exerciseCount) exercises with the most votes are chosen. Ties are settled by a random draw.", norwegian: "Alle får inntil \(exerciseCount) stemmer – én per øvelse. Å ikke stemme er helt greit. De \(exerciseCount) med flest stemmer velges. Ved likt resultat avgjør en tilfeldig trekning."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.subheadline)
                .padding(15)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ATHLTHArenaV3Style.panel())
            }

            Toggle(isOn: $approvePlayerChanges) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Alle må godkjenne spillerbytter")
                        .font(.subheadline.weight(.medium))
                    Text("Erstattere må godkjennes av gjenværende deltakere.")
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
            }
            .tint(ATHLTHArenaV3Style.gold)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHArenaV3Style.panel())
        }
    }

    private var groupsSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            sectionTitle(ATHLTHLocalization.choose(english: "Group stage", norwegian: "Gruppespill"))
            HStack {
                Text("Deltakere per gruppe")
                Spacer()
                Picker("Gruppestørrelse", selection: $groupSize) {
                    ForEach([3, 4, 5, 6, 8], id: \.self) { number in
                        Text("\(number)").tag(number)
                    }
                }
                .labelsHidden()
            }
            HStack {
                Text("Videre til sluttspill per gruppe")
                Spacer()
                Picker("Går videre", selection: $qualifiersPerGroup) {
                    ForEach(1...min(groupSize, 4), id: \.self) { number in
                        Text("\(number)").tag(number)
                    }
                }
                .labelsHidden()
            }
            Text("Gruppene fordeles automatisk. Sluttspill og tabell følger konkurransen.")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.panel())
    }

    private var preStartWarmupSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Oppvarming", systemImage: "figure.walk")
                    .font(.headline).foregroundStyle(ATHLTHArenaV3Style.ink)
                Spacer()
                Text("Uten poeng").font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            Picker("Hvem skal varme opp?", selection: Binding(
                get: { competitionSettings.warmupScope },
                set: { scope in
                    competitionSettings.setWarmup(scope, plan: competitionSettings.warmupPlan ?? .init())
                })) {
                    ForEach(ATHLTHCompetitionWarmupScope.allCases) { scope in
                        Text(scope == .shared && isDuel ? ATHLTHLocalization.choose(english: "For both", norwegian: "For begge") : scope.title).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
            if let plan = competitionSettings.warmupPlan {
                Picker("Aktivitet", selection: Binding(
                    get: { competitionSettings.warmupPlan?.activity ?? .walking },
                    set: { activity in
                        var updated = competitionSettings.warmupPlan ?? .init()
                        updated.activity = activity
                        competitionSettings.setWarmup(competitionSettings.warmupScope, plan: updated)
                    })) {
                    Text("Gå").tag(ATHLTHTournamentActivity.walking)
                    Text("Løping").tag(ATHLTHTournamentActivity.running)
                }
                Stepper(ATHLTHLocalization.choose(english: "Duration: \(plan.durationMinutes) min", norwegian: "Varighet: \(plan.durationMinutes) min"), value: Binding(
                    get: { competitionSettings.warmupPlan?.durationMinutes ?? 10 },
                    set: { minutes in
                        var updated = competitionSettings.warmupPlan ?? .init()
                        updated.durationMinutes = minutes
                        competitionSettings.setWarmup(competitionSettings.warmupScope, plan: updated)
                    }), in: 1...30)
                .font(.subheadline)
                Text(competitionSettings.warmupScope == .personal
                    ? ATHLTHLocalization.choose(english: "Private setup is saved on this device. Choose any warm-up again in the iPhone lobby before you mark yourself ready.", norwegian: "Privat oppsett lagres på denne enheten. Velg eventuelt oppvarming på nytt i iPhone-lobbyen før du markerer deg klar.")
                    : ATHLTHLocalization.choose(english: "Everyone gets the same choice in the lobby. Each participant starts their own warm-up on iPhone before marking themselves ready.", norwegian: "Alle får samme valg i lobbyen. Hver deltaker starter sin egen oppvarming på iPhone før de markerer seg klar."))
                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            Text("En separat treningsøkt før start. Påvirker ikke konkurransens poeng eller plassering.")
                .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.panel())
        .tint(ATHLTHArenaV3Style.gold)
    }

    private var warmupSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                sectionTitle(ATHLTHLocalization.choose(english: "Warm-up rounds", norwegian: "Oppvarmingsrunder"))
                Spacer()
                Text("Valgfritt")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }

            Text("Legg til prøverunder før konkurransen starter. Disse gir ingen poeng, endrer ikke tabellen og kan aldri slå ut en deltaker.")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ForEach($warmupRounds) { $round in
                HStack(spacing: 10) {
                    Image(systemName: "figure.run")
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                    TextField("Navn på oppvarmingsrunde", text: $round.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                    Button(role: .destructive) {
                        warmupRounds.removeAll { $0.id == round.id }
                    } label: {
                        Image(systemName: "xmark.circle")
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                            .frame(width: 30, height: 36)
                    }
                    .accessibilityLabel("Fjern oppvarmingsrunde")
                }
                .padding(11)
                .background(ATHLTHArenaV3Style.cream,
                            in: RoundedRectangle(cornerRadius: 13))
            }

            if warmupRounds.count < 12 {
                Button {
                    warmupRounds.append(
                        ATHLTHTournamentWarmupRound(
                            title: "Oppvarmingsrunde \(warmupRounds.count + 1)"
                        )
                    )
                } label: {
                    Label("Legg til oppvarmingsrunde", systemImage: "plus.circle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                        .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.panel())
    }

    private var seasonSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionTitle(ATHLTHLocalization.choose(english: "Club season", norwegian: "Klubbsesong"))
                Spacer()
                if clubs.contains(where: { $0.id == activeClubID }) {
                    Button {
                        showingSeasonCreation = true
                    } label: {
                        Label("Ny", systemImage: "plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("En sesong kan samle flere ligaer og cuper. Du kan også legge konkurransen utenfor en sesong.")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
            Picker("Sesong", selection: $selectedSeasonID) {
                Text("Uten sesong").tag(nil as UUID?)
                ForEach(clubSeasons) { season in
                    Text(season.title).tag(season.id as UUID?)
                }
            }
            .pickerStyle(.menu)
            .tint(ATHLTHArenaV3Style.ink)

            if let chosen = clubSeasons.first(where: { $0.id == selectedSeasonID }) {
                Text("\(ATHLTHArenaSeasonDate.label(chosen.startsOn)) – \(ATHLTHArenaSeasonDate.label(chosen.endsOn))")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.panel())
    }

    private var inviteSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                sectionTitle(ATHLTHLocalization.choose(english: "Participants", norwegian: "Deltakere"))
                Spacer()
                Text(ATHLTHLocalization.choose(english: "\(athletes.count) selected", norwegian: "\(athletes.count) valgt"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
            }
            HStack(spacing: 7) {
                ForEach(ATHLTHTournamentInviteSource.allCases) { option in
                    Button {
                        inviteSource = option
                    } label: {
                        VStack(spacing: 7) {
                            Image(systemName: option.icon)
                                .font(.subheadline)
                            Text(option.title)
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(inviteSource == option ?
                            Color.white : ATHLTHArenaV3Style.ink)
                        .frame(maxWidth: .infinity, minHeight: 63)
                        .background(inviteSource == option ?
                            ATHLTHArenaV3Style.ink : Color.white,
                            in: RoundedRectangle(cornerRadius: 15))
                    }
                    .buttonStyle(.plain)
                }
            }
            switch inviteSource {
            case .friends:
                if social.mutualFollows.isEmpty {
                    Text("Gjensidige følgere vises her.")
                        .font(.caption)
                }
                ForEach(social.mutualFollows, id: \.userID) { person in
                    personRow(person.userID,
                              name: person.username ?? person.resolvedName)
                }
            case .club:
                if fixedClubID == nil {
                    ForEach(clubs) { club in
                        Button {
                            selectedClubID = club.id
                            Task { await loadClub(club.id) }
                        } label: {
                            HStack {
                                Text(club.name)
                                Spacer()
                                Image(systemName: selectedClubID == club.id ?
                                    "checkmark.circle.fill" : "circle")
                            }
                            .foregroundStyle(ATHLTHArenaV3Style.ink)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(ATHLTHArenaV3Style.panel())
                        }
                        .buttonStyle(.plain)
                    }
                }
                if !clubAthletes.isEmpty {
                    Button("Velg hele klubben") {
                        for person in clubAthletes where
                            person.id != session.profile.userID {
                            chosenIDs.insert(person.id)
                            chosenNames[person.id] = person.displayName
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                    ForEach(clubAthletes) { person in
                        if person.id != session.profile.userID {
                            personRow(person.id, name: person.displayName)
                        }
                    }
                }
            case .others:
                TextField("Søk etter brukernavn", text: $search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ATHLTHArenaV3Style.panel())
                ForEach(discovered, id: \.userID) { person in
                    personRow(person.userID,
                              name: person.username ?? person.resolvedName)
                }
            }
            if !chosenIDs.isEmpty {
                Text(ATHLTHLocalization.choose(english: "Selected: ", norwegian: "Valgte: ") + athletes.dropFirst().map(\.username).joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    .lineLimit(3)
            }
        }
    }

    private func personRow(_ id: UUID, name: String) -> some View {
        Button {
            if chosenIDs.contains(id) {
                chosenIDs.remove(id)
            } else if chosenIDs.count < 127 {
                chosenIDs.insert(id)
                chosenNames[id] = name
            }
        } label: {
            HStack {
                Image(systemName: "person.crop.circle")
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                Text(name)
                    .lineLimit(1)
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                Spacer()
                Image(systemName: chosenIDs.contains(id) ?
                    "checkmark.circle.fill" : "circle")
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHArenaV3Style.panel())
        }
        .buttonStyle(.plain)
    }

    /// Uses hypothetical measurements, never an actual result or predicted winner.
    @ViewBuilder
    private var scoringExample: some View {
        let race = competitionSettings.race
        let exercise = (competitionSettings.selectedExerciseIDs ?? []).first {
            exerciseMetrics[$0] != nil && (!race.effectiveScoringMode.needsGoal || race.goal(for: $0) != nil)
        }
        let metric = exercise.flatMap { exerciseMetrics[$0] } ?? "repetitions"
        let goal = exercise.flatMap { race.goal(for: $0) }
        let weight = exercise.map { race.weight(for: $0) } ?? 1
        let sample = goal.map { [$0 * 0.9, $0 * 1.1] } ?? [10.0, 12.0]
        let participants = Array(athletes.prefix(2))
        let unit = metric == "duration" ? "m" : metric == "distance" || metric == "time" ? ATHLTHLocalization.choose(english: "sec", norwegian: "sek") : ATHLTHLocalization.choose(english: "repetitions", norwegian: "repetisjoner")
        if participants.count == 2,
           let points = ATHLTHCompetitionRaceRules.previewPoints(
                mode: race.effectiveScoringMode, metric: metric, values: sample,
                handicaps: participants.map { race.handicap(for: $0.id) },
                basePoints: race.pointsPerExercise ?? 1, weight: weight, goal: goal) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Eksempel på poengberegning", systemImage: "calculator")
                    .font(.subheadline.weight(.semibold))
                Text("Illustrasjon med to deltakere og eksempelverdier. Serveren beregner faktiske poeng.")
                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                ForEach(participants.indices, id: \.self) { index in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(participants[index].username)
                            Text(sample[index].formatted(.number.precision(.fractionLength(0...2))) + " " + unit
                                 + " · " + String(race.handicap(for: participants[index].id)) + " % handicap")
                                .font(.caption2).foregroundStyle(ATHLTHArenaV3Style.secondary)
                        }
                        Spacer()
                        Text(ATHLTHLocalization.choose(english: "\(points[index]) pts", norwegian: "\(points[index]) p")).font(.headline.monospacedDigit())
                    }.font(.subheadline)
                }
            }
            .padding(12)
            .background(ATHLTHArenaV3Style.cream, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func reviewRow(_ label: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label).foregroundStyle(ATHLTHArenaV3Style.secondary).fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 8)
                Text(value).fontWeight(.medium)
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                    .fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(label).foregroundStyle(ATHLTHArenaV3Style.secondary)
                Text(value).fontWeight(.medium)
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private func reviewCard<Content: View>(_ title: String, symbol: String,
                                            @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHArenaV3Style.gold)
            Divider()
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.panel())
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 14) {
            reviewHeader
            reviewExercises
            reviewTiming
            competitionInvitationPace
            reviewRules
            if competitionSettings.agreement.hasTerms { reviewAgreement }
            Text("Ingen invitasjon er sendt ennå. Alle deltakere må godkjenne reglene før start.")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                .padding(.horizontal, 4)
        }
    }

    @ViewBuilder
    private func reviewAvatar(_ athlete: ATHLTHTournamentParticipant, size: CGFloat) -> some View {
        if athlete.id == session.profile.userID {
            let own = session.profile
            SocialAvatar(profile: SocialProfileCard(userID: own.userID, username: own.username,
                displayName: own.displayName, bio: own.bio, avatarURL: own.avatarURL?.absoluteString,
                profileVisibility: nil, createdAt: nil, updatedAt: nil), size: size)
        } else if let profile = social.profile(for: athlete.id) ?? discovered.first(where: { $0.userID == athlete.id }) ?? reviewProfiles[athlete.id] {
            SocialAvatar(profile: profile, size: size)
        } else {
            Text(String(athlete.username.prefix(2)).uppercased())
                .font(.headline).frame(width: size, height: size)
                .background(ATHLTHArenaV3Style.cream, in: Circle())
        }
    }

    private var reviewHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(canSave ? ATHLTHLocalization.choose(english: "READY TO INVITE", norwegian: "KLAR FOR INVITASJON") : ATHLTHLocalization.choose(english: "COMPETITION REVIEW", norwegian: "GJENNOMGANG AV KONKURRANSEN"))
                .font(.caption2.weight(.semibold))
                .tracking(1.5).foregroundStyle(ATHLTHArenaV3Style.gold)
            Text(effectiveTitle).font(.system(size: 25, weight: .semibold, design: .serif))
                .foregroundStyle(ATHLTHArenaV3Style.ink)
                .fixedSize(horizontal: false, vertical: true)
            if isDuel {
                HStack(spacing: 12) {
                    ForEach(Array(athletes.prefix(2).enumerated()), id: \.element.id) { index, athlete in
                        if index == 1 {
                            Text("VS").font(.caption.weight(.bold)).foregroundStyle(ATHLTHArenaV3Style.gold)
                        }
                        VStack(spacing: 6) {
                            reviewAvatar(athlete, size: 52)
                            Text(athlete.username).font(.caption.weight(.medium))
                                .lineLimit(2).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 8)
            } else {
                reviewRow(ATHLTHLocalization.choose(english: "Participants", norwegian: "Deltakere"), "\(athletes.count)")
                ForEach(athletes, id: \.id) { athlete in
                    HStack(spacing: 10) {
                        reviewAvatar(athlete, size: 34)
                        Text(athlete.username).font(.subheadline)
                    }.foregroundStyle(ATHLTHArenaV3Style.ink)
                }
                if !isSingleEvent { reviewRow(ATHLTHLocalization.choose(english: "Season", norwegian: "Sesong"), "\(continuationSeasonNumber ?? 1)") }
                if !warmupRounds.isEmpty { reviewRow(ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), ATHLTHLocalization.choose(english: "\(warmupRounds.count) rounds · 0 points", norwegian: "\(warmupRounds.count) runder · 0 poeng")) }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ATHLTHArenaV3Style.panel())
        .task(id: chosenIDs) {
            for id in chosenIDs where social.profile(for: id) == nil && reviewProfiles[id] == nil {
                guard !Task.isCancelled else { return }
                if let loaded = await social.loadFriendProfile(id), !Task.isCancelled {
                    reviewProfiles[id] = loaded.card
                }
            }
        }
    }

    private var reviewExercises: some View {
        reviewCard(ATHLTHLocalization.choose(english: "Competition exercises", norwegian: "Konkurranseøvelser"), symbol: "list.bullet.rectangle") {
            reviewRow(ATHLTHLocalization.choose(english: "Disciplines", norwegian: "Grener"), ATHLTHTournamentActivity.allCases.filter { allowedActivities.contains($0) }.map(\.title).joined(separator: " · "))
            reviewRow(ATHLTHLocalization.choose(english: "Exercises", norwegian: "Øvelser"), exerciseMode == .open ? ATHLTHLocalization.choose(english: "Open list", norwegian: "Åpen liste") : "\(resolvedExerciseCount)")
            if let time = competitionTotalTime { reviewRow(ATHLTHLocalization.choose(english: "Time estimate", norwegian: "Tidsestimat"), time) }
            if let warmup = competitionSettings.warmupPlan {
                reviewRow(ATHLTHLocalization.choose(english: "Warm-up", norwegian: "Oppvarming"), warmup.title + " · " +
                    (competitionSettings.warmupScope == .personal ? ATHLTHLocalization.choose(english: "Only me", norwegian: "Bare meg") : ATHLTHLocalization.choose(english: "Shared", norwegian: "Felles")) + ATHLTHLocalization.choose(english: " · 0 points", norwegian: " · 0 poeng"))
            }
            ForEach(plannedMeasures) { item in
                Divider()
                VStack(alignment: .leading, spacing: 5) {
                    ATHLTHWorkoutMovementHeader(title: measureDisplayName(item), detail: item.measure.title,
                        entry: measureArtworkEntry(item),
                        symbol: item.activity.symbol)
                    Text(reviewMeasureDetails(item))
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    exerciseTimeLabel(ATHLTHCompetitionTimeEstimate.value(for: item))
                    if let id = item.libraryID {
                        reviewRow(ATHLTHLocalization.choose(english: "Training environment", norwegian: "Treningsmiljø"), competitionSettings.effectiveEnvironment(activity: item.activity, exerciseID: id).title)
                    }
                    if item.manualMetric != nil && item.isValid {
                        Label("Manuell resultatregistrering", systemImage: "checkmark.seal")
                            .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                    } else {
                        Text("Dette resultatmålet støttes ikke ved publisering ennå.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if competitionSettings.race.routeID != nil && competitionSettings.race.routeExerciseID == nil {
                reviewRow(routeTrophyText(competitionSettings.race.routeMeasure ?? .routeTime), competitionSettings.race.routeName)
            }
            ForEach(competitionSettings.selectedExerciseIDs ?? [], id: \.self) { id in
                Divider()
                VStack(alignment: .leading, spacing: 5) {
                    ATHLTHWorkoutMovementHeader(
                        title: selectedExerciseName(id),
                        detail: selectedExerciseDetail(id),
                        entry: selectedExerciseEntry(id),
                        symbol: exerciseActivities[id]?.symbol ?? "figure.mixed.cardio")
                    if let load = libraryLoadDescription(id) {
                        Text(load).font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }
                    if let estimate = libraryTimeEstimate(id) {
                        exerciseTimeLabel(estimate)
                    }
                    if let goal = competitionSettings.race.goal(for: id), competitionSettings.race.effectiveScoringMode.needsGoal {
                        reviewRow(ATHLTHLocalization.choose(english: "Target", norwegian: "Mål"), goal.formatted())
                    }
                    reviewRow(ATHLTHLocalization.choose(english: "Points weight", norwegian: "Poengvekt"), "\(competitionSettings.race.weight(for: id))×")
                    if let activity = exerciseActivities[id] {
                        reviewRow(ATHLTHLocalization.choose(english: "Training environment", norwegian: "Treningsmiljø"), competitionSettings.effectiveEnvironment(activity: activity, exerciseID: id).title)
                    }
                }
            }
        }
    }

    private func reviewMeasureDetails(_ item: ATHLTHCompetitionMeasureDraft, includesWeight: Bool = true) -> String {
        var details: [String] = []
        if item.measure.needsReps { details.append("\(item.repetitions) reps") }
        if let load = item.loadDescription { details.append(load) }
        if let rules = item.executionRules, !rules.isEmpty { details.append(rules) }
        if let incline = item.treadmillInclinePercent, item.cardioChoice == .incline {
            details.append(incline.formatted() + ATHLTHLocalization.choose(english: "% incline", norwegian: " % stigning"))
        }
        if item.measure.needsDistance { details.append("\(item.distanceMeters) m") }
        if item.measure.needsDuration {
            details.append(item.durationSeconds >= 60 && item.durationSeconds % 60 == 0
                ? "\(item.durationSeconds / 60) min"
                : ATHLTHLocalization.choose(english: "\(item.durationSeconds) sec", norwegian: "\(item.durationSeconds) sek"))
        }
        if item.measure.needsPace {
            let seconds = item.paceSecondsPerKM % 60
            details.append("\(item.paceSecondsPerKM / 60):\(seconds < 10 ? "0" : "")\(seconds) min/km")
        }
        if item.measure.needsSpeed { details.append(ATHLTHLocalization.choose(english: "\(item.speedKMH.formatted()) km/h", norwegian: "\(item.speedKMH.formatted()) km/t")) }
        if item.measure == .intervalDistance {
            details.append(ATHLTHLocalization.choose(english: "\(item.intervals) × \(item.workSeconds) sec · rest \(item.restSeconds) sec", norwegian: "\(item.intervals) × \(item.workSeconds) sek · pause \(item.restSeconds) sek"))
        }
        details.append(ATHLTHLocalization.choose(english: "\(item.attempts) attempts", norwegian: "\(item.attempts) forsøk"))
        if includesWeight { details.append(ATHLTHLocalization.choose(english: "\(item.pointsWeight)× points", norwegian: "\(item.pointsWeight)× poeng")) }
        return details.joined(separator: " · ")
    }

    private var reviewTiming: some View {
        reviewCard(ATHLTHLocalization.choose(english: "Start and deadlines", norwegian: "Start og frister"), symbol: "calendar") {
            reviewRow("Start", competitionSettings.startMode.title)
            if let start = competitionSettings.startsAt {
                reviewRow(ATHLTHLocalization.choose(english: "Time", norwegian: "Tidspunkt"), start.formatted(date: .abbreviated, time: .shortened))
            }
            reviewRow(ATHLTHLocalization.choose(english: "Availability", norwegian: "Tilgjengelighet"), competitionSettings.unlock.title)
            if competitionSettings.unlock == .interval {
                reviewRow(ATHLTHLocalization.choose(english: "Interval", norwegian: "Intervall"), "\(competitionSettings.every) · \(competitionSettings.unit.title)")
            }
            reviewRow(ATHLTHLocalization.choose(english: "Completion deadline", norwegian: "Gjennomføringsfrist"), ATHLTHTournamentCadence.window(competitionSettings.completionHours))
            if let end = competitionSettings.endsAt {
                reviewRow(ATHLTHLocalization.choose(english: "End", norwegian: "Slutt"), end.formatted(date: .abbreviated, time: .shortened))
            }
            reviewRow(ATHLTHLocalization.choose(english: "Reply deadline", norwegian: "Svarfrist"), ATHLTHLocalization.choose(english: "\(competitionSettings.invitationDays) days", norwegian: "\(competitionSettings.invitationDays) dager"))
            reviewRow(ATHLTHLocalization.choose(english: "Unanswered invitations", norwegian: "Ubesvarte invitasjoner"), isDuel ? ATHLTHLocalization.choose(english: "The duel is called off", norwegian: "Duellen avlyses") : competitionSettings.unansweredPolicy.title)
        }
    }

    private var reviewRules: some View {
        reviewCard(ATHLTHLocalization.choose(english: "Rules and points", norwegian: "Regler og poeng"), symbol: "slider.horizontal.3") {
            reviewRow(ATHLTHLocalization.choose(english: "Training environment", norwegian: "Treningsmiljø"), competitionSettings.environment.title)
            ForEach(ATHLTHTournamentActivity.allCases.filter {
                competitionSettings.activityEnvironments[$0.rawValue] != nil
            }) { activity in
                reviewRow(activity.title, competitionSettings.effectiveEnvironment(activity: activity).title)
            }
            if competitionSettings.hasMeetingPoint {
                Divider()
                ATHLTHCompetitionMeetingPointPreview(settings: competitionSettings)
                Divider()
            }
            reviewRow(ATHLTHLocalization.choose(english: "Recording", norwegian: "Registrering"), competitionSettings.race.recordingDevice.title)
            if !competitionSettings.race.equipmentRules.isEmpty {
                reviewRow(ATHLTHLocalization.choose(english: "Equipment", norwegian: "Utstyr"), competitionSettings.race.equipmentRules)
            }
            reviewRow(ATHLTHLocalization.choose(english: "Optional live location", norwegian: "Frivillig liveposisjon"), competitionSettings.race.allowOptInLiveLocation ? ATHLTHLocalization.choose(english: "Allowed", norwegian: "Tillatt") : ATHLTHLocalization.choose(english: "Off", norwegian: "Av"))
            reviewRow(ATHLTHLocalization.choose(english: "Posting to the feed", norwegian: "Publisering i feed"), competitionSettings.allowFeedPost ? ATHLTHLocalization.choose(english: "Allowed after finishing", norwegian: "Tillatt etter avslutning") : ATHLTHLocalization.choose(english: "Off", norwegian: "Av"))
            if competitionSettings.race.discipline == .workout {
                reviewRow(ATHLTHLocalization.choose(english: "Points", norwegian: "Poeng"), competitionSettings.race.scoringSummary)
                reviewRow(ATHLTHLocalization.choose(english: "Result approval", norwegian: "Resultatgodkjenning"), ATHLTHTournamentCadence.window(competitionSettings.race.reviewHours ?? 48))
                ForEach(athletes.filter { competitionSettings.race.handicap(for: $0.id) > 0 }, id: \.id) { athlete in
                    reviewRow("Handicap · " + athlete.username, "\(competitionSettings.race.handicap(for: athlete.id)) %")
                }
                if !(competitionSettings.selectedExerciseIDs ?? []).isEmpty {
                    DisclosureGroup("Eksempel på poengberegning", isExpanded: $expandedScoringExample) {
                        if expandedScoringExample { scoringExample }
                    }
                    .font(.caption.weight(.medium)).tint(ATHLTHArenaV3Style.gold)
                }
            }
        }
    }

    private var reviewAgreement: some View {
        reviewCard(ATHLTHLocalization.choose(english: "Additional agreements", norwegian: "Tilleggsavtaler"), symbol: "checkmark.shield") {
            let terms = competitionSettings.agreement
            if !terms.allowed.isEmpty { reviewRow(ATHLTHLocalization.choose(english: "Allowed", norwegian: "Tillatt"), terms.allowed) }
            if !terms.prohibited.isEmpty { reviewRow(ATHLTHLocalization.choose(english: "Not allowed", norwegian: "Ikke tillatt"), terms.prohibited) }
            if !terms.firstPrize.isEmpty { reviewRow(ATHLTHLocalization.choose(english: "Prize – 1st place", norwegian: "Premie – 1. plass"), terms.firstPrize) }
            if !terms.secondPrize.isEmpty { reviewRow(ATHLTHLocalization.choose(english: "Prize – 2nd place", norwegian: "Premie – 2. plass"), terms.secondPrize) }
            if !terms.thirdPrize.isEmpty { reviewRow(ATHLTHLocalization.choose(english: "Prize – 3rd place", norwegian: "Premie – 3. plass"), terms.thirdPrize) }
            if !terms.loserConsequence.isEmpty { reviewRow(ATHLTHLocalization.choose(english: "Agreement after the competition", norwegian: "Avtale etter konkurransen"), terms.loserConsequence) }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 21, weight: .regular, design: .serif))
            .foregroundStyle(ATHLTHArenaV3Style.ink)
    }

    @MainActor
    private func loadSeasons(for clubID: UUID) async {
        do {
            let allSeasons = try await seasonCloud.loadClubSeasons()
            guard activeClubID == clubID else { return }
            clubSeasons = allSeasons.filter { $0.clubID == clubID }
                .sorted { $0.startsOn > $1.startsOn }
            if let selectedSeasonID,
               !clubSeasons.contains(where: { $0.id == selectedSeasonID }) {
                self.selectedSeasonID = nil
            }
        } catch {
            guard activeClubID == clubID else { return }
            errorMessage = ATHLTHLocalization.choose(english: "Could not load the club's seasons.", norwegian: "Kunne ikke hente klubbens sesonger.")
        }
    }

    @MainActor
    private func loadClub(_ id: UUID) async {
        busy = true
        defer { busy = false }
        do {
            let people = try await directory.athletes(in: id)
            guard selectedClubID == id else { return }
            clubAthletes = people
            errorMessage = nil
        } catch {
            errorMessage = ATHLTHLocalization.choose(english: "Could not load the club's members.", norwegian: "Kunne ikke hente klubbens medlemmer.")
        }
    }
}

struct ATHLTHTournamentDraftDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let draft: ATHLTHTournamentDraft
    let onPublished: ((UUID) -> Void)?
    @State private var publishing = false
    @State private var publishError: String?

    init(
        draft: ATHLTHTournamentDraft,
        onPublished: ((UUID) -> Void)? = nil
    ) {
        self.draft = draft
        self.onPublished = onPublished
    }

    private let tournamentCloud = ATHLTHTournamentCloudService()
    @State private var selectedGroup = 0
    @State private var linkedSeason: ATHLTHArenaClubSeason?
    private let seasonCloud = ATHLTHArenaCloudService()

    private var groups: [[ATHLTHTournamentParticipant]] {
        ATHLTHTournamentStructure.groups(draft.participants, size: draft.groupSize)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 7) {
                    Text((draft.singleEventMode
                          ? (draft.competitionSettings.race.duelMode == true ? ATHLTHLocalization.choose(english: "DUEL", norwegian: "DUELL") : ATHLTHLocalization.choose(english: "SINGLE COMPETITION", norwegian: "ENKELTKONKURRANSE")) : draft.format.title.uppercased()) +
                          ATHLTHLocalization.choose(english: " · DRAFT", norwegian: " · UTKAST"))
                        .font(.caption2.weight(.semibold))
                        .tracking(2.2)
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                    Text(draft.title)
                        .font(.system(size: 31, weight: .regular, design: .serif))
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                    Text(ATHLTHLocalization.choose(english: "\(draft.participants.count) participants", norwegian: "\(draft.participants.count) deltakere"))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    if let linkedSeason {
                        NavigationLink {
                            ATHLTHArenaSeasonDetailView(
                                season: linkedSeason,
                                canManage: false
                            )
                        } label: {
                            Label(linkedSeason.title, systemImage: "calendar")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(ATHLTHArenaV3Style.gold)
                        }
                    }
                }
                if let publishError {
                    Label(publishError, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Button {
                    Task { await publish() }
                } label: {
                    HStack(spacing: 10) {
                        if publishing { ProgressView().tint(.white) }
                        Image(systemName: "paperplane")
                        Text(publishing ? ATHLTHLocalization.choose(english: "Publishing…", norwegian: "Publiserer…") : ATHLTHLocalization.choose(english: "Publish and invite", norwegian: "Publiser og inviter"))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(16)
                    .background(ATHLTHArenaV3Style.ink,
                                in: RoundedRectangle(cornerRadius: 17))
                }
                .buttonStyle(.plain)
                .disabled(publishing)
                if !draft.warmupRounds.isEmpty {
                    warmupSection
                }
                if draft.singleEventMode {
                    VStack(alignment: .leading, spacing: 9) {
                        Label("Én konkurranse for alle deltakerne",
                              systemImage: "flag.checkered")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                        Text(ATHLTHLocalization.choose(english: "Exercises: \(draft.exerciseCount)", norwegian: "Øvelser: \(draft.exerciseCount)"))
                            .font(.subheadline)
                        Text("Ingen ligakamper eller cupoppsett opprettes. Alle må godta og trykke Klar.")
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }
                    .padding(15)
                    .background(ATHLTHArenaV3Style.panel())
                } else if draft.format == .cup {
                    cupView
                } else if draft.format == .groups {
                    groupsView
                } else {
                    tableView(draft.participants, title: ATHLTHLocalization.choose(english: "League table", norwegian: "Ligatabell"))
                }
                Text(draft.singleEventMode
                     ? ATHLTHLocalization.choose(english: "Publishing creates one group chat with invitations. The start signal and result approval are handled by the competition.", norwegian: "Etter publisering opprettes én gruppesamtale med invitasjoner. Startsignalet og resultatgodkjenningen håndteres av konkurransen.")
                     : ATHLTHLocalization.choose(english: "The preview only shows the match structure. Publishing sends invitations, but no matches or results count until everyone has replied and the organizer starts.", norwegian: "Forhåndsvisningen viser bare kampstrukturen. Ved publisering sendes invitasjoner, men ingen oppgjør eller resultater teller før alle har svart og arrangøren starter."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            .padding(18)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(english: "Competition", norwegian: "Konkurranse"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: draft.seasonID) {
            guard let seasonID = draft.seasonID else {
                linkedSeason = nil
                return
            }
            if let seasons = try? await seasonCloud.loadClubSeasons() {
                linkedSeason = seasons.first { $0.id == seasonID }
            }
        }
    }

    @MainActor private func publish() async {
        guard !publishing else { return }
        publishing = true
        defer { publishing = false }
        do {
            let id = try await tournamentCloud.create(from: draft)
            onPublished?(id)
            dismiss()
        } catch {
            publishError = ATHLTHLocalization.choose(english: "Could not publish: ", norwegian: "Kunne ikke publisere: ") + error.localizedDescription
        }
    }

    private var warmupSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Oppvarmingsrunder")
                    .font(.system(size: 24, weight: .regular, design: .serif))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                Spacer()
                Text("\(draft.warmupRounds.count)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            ForEach(draft.warmupRounds) { round in
                HStack(spacing: 12) {
                    Image(systemName: "figure.run")
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                    Text(round.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                    Spacer()
                    Text("Trening")
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                .padding(.vertical, 6)
            }
            Label("0 poeng · ingen utslag · teller ikke i tabell eller sesong",
                  systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(15)
        .background(ATHLTHArenaV3Style.panel())
    }

    private var groupsView: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !groups.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(groups.indices, id: \.self) { index in
                            Button(ATHLTHLocalization.choose(english: "Group \(Character(UnicodeScalar(65 + index)!))", norwegian: "Gruppe \(Character(UnicodeScalar(65 + index)!))")) {
                                selectedGroup = index
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(selectedGroup == index ? .white : ATHLTHArenaV3Style.ink)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 10)
                            .background(selectedGroup == index ?
                                ATHLTHArenaV3Style.ink : .white,
                                in: Capsule())
                        }
                    }
                }
                tableView(groups[min(selectedGroup, groups.count - 1)],
                          title: ATHLTHLocalization.choose(english: "Group \(Character(UnicodeScalar(65 + min(selectedGroup, groups.count - 1))!))", norwegian: "Gruppe \(Character(UnicodeScalar(65 + min(selectedGroup, groups.count - 1))!))"))
                Text(ATHLTHLocalization.choose(english: "The top \(draft.qualifiersPerGroup) from each group advance to the knockout stage.", norwegian: "Topp \(draft.qualifiersPerGroup) fra hver gruppe går videre til sluttspill."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
        }
    }

    private func tableView(_ athletes: [ATHLTHTournamentParticipant],
                           title: String) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(title)
                .font(.system(size: 24, weight: .regular, design: .serif))
                .foregroundStyle(ATHLTHArenaV3Style.ink)
            HStack {
                Text("#").frame(width: 22, alignment: .leading)
                Text("Deltaker")
                Spacer()
                Text(ATHLTHLocalization.choose(english: "M", norwegian: "K")).frame(width: 26)
                Text("P").frame(width: 26)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(ATHLTHArenaV3Style.secondary)
            ForEach(Array(athletes.enumerated()), id: \.element.id) { index, athlete in
                HStack(spacing: 9) {
                    Text("\(index + 1)")
                        .frame(width: 22, alignment: .leading)
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                    Text(athlete.username)
                        .lineLimit(1)
                    Spacer()
                    Text("–").frame(width: 26)
                    Text("–").frame(width: 26)
                }
                .font(.subheadline)
                .foregroundStyle(ATHLTHArenaV3Style.ink)
                .padding(.vertical, 7)
                if index != athletes.count - 1 { Divider() }
            }
            Text(ATHLTHLocalization.choose(english: "\(ATHLTHTournamentStructure.leagueMatchCount(athletes.count)) matches planned · M = matches, P = points", norwegian: "\(ATHLTHTournamentStructure.leagueMatchCount(athletes.count)) kamper planlegges · K = kamper, P = poeng"))
                .font(.caption2)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
        }
        .padding(15)
        .background(ATHLTHArenaV3Style.panel())
    }

    private var cupView: some View {
        VStack(alignment: .leading, spacing: 17) {
            Text("Utslagstre")
                .font(.system(size: 24, weight: .regular, design: .serif))
                .foregroundStyle(ATHLTHArenaV3Style.ink)
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(alignment: .top, spacing: 13) {
                    let size = ATHLTHTournamentStructure.bracketSize(draft.participants.count)
                    let totalRounds = Int(log2(Double(size)))
                    ForEach(0..<totalRounds, id: \.self) { round in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(round == totalRounds - 1 ? ATHLTHLocalization.choose(english: "Final", norwegian: "Finale") : ATHLTHLocalization.choose(english: "Round \(round + 1)", norwegian: "Runde \(round + 1)"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(ATHLTHArenaV3Style.gold)
                            let matches = size / (1 << (round + 1))
                            ForEach(0..<matches, id: \.self) { game in
                                let pair = ATHLTHTournamentStructure.firstCupRound(draft.participants)
                                VStack(alignment: .leading, spacing: 9) {
                                    if round == 0 {
                                        Text(pair[game].0)
                                        Divider()
                                        Text(pair[game].1)
                                    } else {
                                        Text(ATHLTHLocalization.choose(english: "Winner of match \(2 * game + 1)", norwegian: "Vinner kamp \(2 * game + 1)"))
                                        Divider()
                                        Text(ATHLTHLocalization.choose(english: "Winner of match \(2 * game + 2)", norwegian: "Vinner kamp \(2 * game + 2)"))
                                    }
                                }
                                .font(.caption.weight(.medium))
                                .foregroundStyle(ATHLTHArenaV3Style.ink)
                                .frame(width: 155, alignment: .leading)
                                .padding(12)
                                .background(ATHLTHArenaV3Style.panel())
                            }
                        }
                    }
                }
                .padding(.bottom, 6)
            }
            Text("Kun en forhåndsvisning. Deltakerne trekkes tilfeldig ved start, og frirunder gir ingen poeng.")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
        }
    }
}


/// One editor for all competition formats; no separate duel-specific model.
private struct ATHLTHCompetitionMeasureEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: ExerciseLibraryStore
    @State private var draft: ATHLTHCompetitionMeasureDraft
    let onSave: (ATHLTHCompetitionMeasureDraft) -> Void

    init(initial: ATHLTHCompetitionMeasureDraft, onSave: @escaping (ATHLTHCompetitionMeasureDraft) -> Void) {
        _draft = State(initialValue: initial)
        self.onSave = onSave
    }

    private var options: [ATHLTHCompetitionMeasure] {
        if let id = draft.libraryID {
            if library.entry(withID: id)?.exercise.snapshot.defaultStrengthTargetKind == .time {
                return [.holdTime]
            }
            return ATHLTHCompetitionMeasure.strength.filter { $0 != .holdTime || draft.measure == .holdTime }
        }
        if draft.routeID != nil { return ATHLTHCompetitionMeasure.route }
        return ATHLTHCompetitionMeasure.cardio.filter { draft.activity == .running || $0 != .sprint }
    }

    var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        let entry = draft.libraryID.flatMap { library.entry(withID: $0) }
                        HStack(spacing: 12) {
                            ATHLTHWorkoutMovementArtwork(entry: entry, symbol: draft.activity.symbol, size: 80)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(draft.activity.title.uppercased()).font(.caption.weight(.medium))
                                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                                Text(entry.map { library.localizedExerciseName($0) }
                                    ?? draft.cardioChoice.map { $0.title(walking: draft.activity == .walking) }
                                    ?? draft.libraryName ?? draft.routeName ?? draft.activity.title)
                                    .font(.system(size: 24, weight: .regular, design: .serif))
                            }
                            Spacer(minLength: 0)
                        }
                        if draft.cardioChoice == .incline {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(ATHLTHLocalization.choose(english: "Agreed incline (%)", norwegian: "Avtalt stigning (%)")).font(.caption.weight(.semibold))
                                TextField("1–20 %", value: $draft.treadmillInclinePercent, format: .number)
                                    .keyboardType(.decimalPad).padding(10)
                                    .background(ATHLTHArenaV3Style.cream, in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                        if draft.routeID != nil {
                            HStack(spacing: 8) {
                                ForEach([ATHLTHTournamentActivity.running, .walking]) { activity in
                                    Button(activity.title) { draft.activity = activity }
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(draft.activity == activity ? .white : ATHLTHArenaV3Style.ink)
                                        .padding(.horizontal, 14)
                                        .frame(minHeight: 36)
                                        .background(draft.activity == activity ? ATHLTHArenaV3Style.ink : ATHLTHArenaV3Style.cream,
                                                    in: Capsule())
                                }
                            }
                            .accessibilityElement(children: .contain)
                        }
                        Text("Hva konkurrerer dere i?").font(.headline)
                        ForEach(options) { option in
                            Button {
                                draft.measure = option
                                if option == .repsAtWeight { draft.loadMode = .shared }
                                if option == .volume && draft.loadMode == .bodyweight { draft.loadMode = .individual }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: option == .holdTime || option.needsDuration ? "timer" :
                                        option == .heaviest || option == .heaviestForReps ? "dumbbell" : "trophy")
                                        .frame(width: 26)
                                    Text(option.title).frame(maxWidth: .infinity, alignment: .leading)
                                    Image(systemName: draft.measure == option ? "checkmark.circle.fill" : "circle")
                                }
                                .foregroundStyle(draft.measure == option ? ATHLTHArenaV3Style.gold : ATHLTHArenaV3Style.ink)
                                .padding(12).frame(minHeight: 48)
                                .background(draft.measure == option ? ATHLTHArenaV3Style.cream : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 12))
                                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(
                                    ATHLTHArenaV3Style.gold.opacity(draft.measure == option ? 0.55 : 0.18), lineWidth: 1) }
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                                .accessibilityAddTraits(draft.measure == option ? [.isSelected] : [])
                        }
                        if draft.measure.needsReps {
                            Stepper(ATHLTHLocalization.choose(english: "Repetitions: \(draft.repetitions)", norwegian: "Repetisjoner: \(draft.repetitions)"), value: $draft.repetitions, in: 1...1_000)
                        }
                        if draft.measure.needsDistance {
                            integerField(ATHLTHLocalization.choose(english: "Distance (meters)", norwegian: "Distanse (meter)"), value: $draft.distanceMeters)
                        }
                        if draft.measure.needsDuration {
                            integerField(ATHLTHLocalization.choose(english: "Time (seconds)", norwegian: "Tid (sekunder)"), value: $draft.durationSeconds)
                        }
                        if draft.measure.needsPace {
                            integerField(ATHLTHLocalization.choose(english: "Pace (seconds per km)", norwegian: "Pace (sekunder per km)"), value: $draft.paceSecondsPerKM)
                        }
                        if draft.measure == .paceEndurance {
                            Stepper(ATHLTHLocalization.choose(english: "Tolerance: \(draft.paceToleranceSeconds) sec/km", norwegian: "Toleranse: \(draft.paceToleranceSeconds) sek/km"), value: $draft.paceToleranceSeconds, in: 1...120)
                        }
                        if draft.measure.needsSpeed {
                            numberField(ATHLTHLocalization.choose(english: "Speed (km/h)", norwegian: "Hastighet (km/t)"), value: $draft.speedKMH)
                            numberField(ATHLTHLocalization.choose(english: "Tolerance (km/h)", norwegian: "Toleranse (km/t)"), value: $draft.speedToleranceKMH)
                        }
                        if draft.measure == .intervalDistance {
                            Stepper(ATHLTHLocalization.choose(english: "Number of intervals: \(draft.intervals)", norwegian: "Antall drag: \(draft.intervals)"), value: $draft.intervals, in: 1...100)
                            integerField(ATHLTHLocalization.choose(english: "Interval (seconds)", norwegian: "Drag (sekunder)"), value: $draft.workSeconds)
                            integerField(ATHLTHLocalization.choose(english: "Rest (seconds)", norwegian: "Pause (sekunder)"), value: $draft.restSeconds)
                            Text("Kun distansen i dragene inngår i resultatet.").font(.caption)
                        }
                    }.padding(15).frame(maxWidth: .infinity, alignment: .leading).background(ATHLTHArenaV3Style.panel())
                    if draft.libraryID != nil && draft.manualMetric != nil {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Belastning").font(.headline)
                            if draft.acceptsFixedLoad && draft.measure != .repsAtWeight {
                                ForEach(ATHLTHCompetitionLoadMode.allCases.filter { draft.measure != .volume || $0 != .bodyweight }, id: \.self) { mode in
                                    Button {
                                        draft.loadMode = mode
                                    } label: {
                                        HStack {
                                            Text(mode.title).frame(maxWidth: .infinity, alignment: .leading)
                                            Image(systemName: draft.effectiveLoadMode == mode ? "checkmark.circle.fill" : "circle")
                                        }.padding(10).frame(minHeight: 44)
                                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                                            .background(draft.effectiveLoadMode == mode ? ATHLTHArenaV3Style.cream : Color.clear,
                                                in: RoundedRectangle(cornerRadius: 10))
                                    }.buttonStyle(.plain)
                                    .accessibilityAddTraits(draft.effectiveLoadMode == mode ? [.isSelected] : [])
                                }
                            }
                            if draft.acceptsFixedLoad && draft.effectiveLoadMode == .shared {
                                numberField(ATHLTHLocalization.choose(english: "Shared weight (kg)", norwegian: "Felles vekt (kg)"), value: $draft.kilograms)
                                Text("Samme avtalte belastning for alle deltakere.").font(.caption)
                            }
                            if !draft.acceptsFixedLoad || draft.effectiveLoadMode == .shared || draft.measure == .volume {
                                Picker("Vektregistrering", selection: Binding(
                                    get: { draft.loadBasis ?? .totalKilograms },
                                    set: { draft.loadBasis = $0 })) {
                                    ForEach(ATHLTHStrengthLoadBasis.allCases, id: \.self) { basis in
                                        Text(basis.localizedTitle).tag(basis)
                                    }
                                }.pickerStyle(.menu)
                            }
                        }.padding(15).frame(maxWidth: .infinity, alignment: .leading)
                            .background(ATHLTHArenaV3Style.panel())
                    }
                    if draft.libraryID != nil {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Utførelsesregler (valgfritt)").font(.headline)
                            TextField("Hva teller som en gyldig repetisjon?", text: Binding(
                                get: { draft.executionRules ?? "" },
                                set: { draft.executionRules = String($0.prefix(500)) }), axis: .vertical)
                                .lineLimit(2...5)
                                .padding(10).background(ATHLTHArenaV3Style.cream, in: RoundedRectangle(cornerRadius: 10))
                        }.padding(15).frame(maxWidth: .infinity, alignment: .leading)
                            .background(ATHLTHArenaV3Style.panel())
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Forsøk og poeng").font(.system(size: 21, design: .serif))
                        Stepper(ATHLTHLocalization.choose(english: "Number of attempts: \(draft.attempts)", norwegian: "Antall forsøk: \(draft.attempts)"), value: $draft.attempts, in: 1...10)
                        Stepper(ATHLTHLocalization.choose(english: "Points weight: \(draft.pointsWeight)×", norwegian: "Poengvekt: \(draft.pointsWeight)×"), value: $draft.pointsWeight, in: 1...5)
                        Text(draft.routeID != nil
                             ? (draft.measure == .routeTime
                                ? ATHLTHLocalization.choose(english: "Fastest time uses the route distance and scores like an ordinary distance exercise. Walking or running changes the estimated time.", norwegian: "Raskeste tid bruker distansen på ruten og gir poeng som en vanlig distanseøvelse. Gange eller løping endrer estimert tid.")
                                : ATHLTHLocalization.choose(english: "This route result is saved on the competition. The standings still use approved catalog exercises for this result.", norwegian: "Dette ruteresultatet lagres på konkurransen. Sammenlagtlisten bruker foreløpig godkjente katalogøvelser for dette målet."))
                             : draft.activity == .strength
                            ? ATHLTHLocalization.choose(english: "The best valid attempt counts. Strength results are entered manually and rely on trust.", norwegian: "Beste gyldige forsøk teller. Styrkeresultater registreres manuelt og bygger på tillit.")
                            : ATHLTHLocalization.choose(english: "Custom cardio targets can be saved as a draft but cannot be published yet.", norwegian: "Egendefinerte kondisjonsmål kan lagres som utkast, men kan ikke publiseres ennå."))
                            .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }.padding(15).frame(maxWidth: .infinity, alignment: .leading).background(ATHLTHArenaV3Style.panel())
                }
                .padding(18).frame(maxWidth: 650).frame(maxWidth: .infinity)
            }
            .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
            .foregroundStyle(ATHLTHArenaV3Style.ink)
            .font(.subheadline)
            .tint(ATHLTHArenaV3Style.gold)
            .navigationTitle(ATHLTHLocalization.choose(english: "Competition exercise", norwegian: "Konkurranseøvelse"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lagre") { onSave(draft); dismiss() }.disabled(!draft.isValid)
                }
            }
    }

    private func integerField(_ title: String, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption.weight(.semibold))
            TextField(title, value: value, format: .number)
                .keyboardType(.numberPad).padding(10)
                .background(ATHLTHArenaV3Style.cream, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func numberField(_ title: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption.weight(.semibold))
            TextField(title, value: value, format: .number)
                .keyboardType(.decimalPad).padding(10)
                .background(ATHLTHArenaV3Style.cream, in: RoundedRectangle(cornerRadius: 10))
        }
    }
}

/// Existing exercise artwork, downsampled for the competition card.

