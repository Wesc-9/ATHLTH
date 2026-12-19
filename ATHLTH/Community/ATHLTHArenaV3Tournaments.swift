import SwiftUI

private enum ATHLTHTournamentInviteSource: String, CaseIterable, Identifiable {
    case friends, club, others
    var id: String { rawValue }
    var title: String {
        switch self {
        case .friends: return "Venner"
        case .club: return "Klubb"
        case .others: return "Andre"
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
    var pendingCheckpoint: Task<Void, Never>?
    init(scrollID: String?) { self.scrollID = scrollID }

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
        _scrollID = State(initialValue: work.scrollID)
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
    @State private var exercisePickerActivity: ATHLTHTournamentActivity?
    @State private var pendingCustomActivity: ATHLTHTournamentActivity?
    private struct CompetitionCardioSelection {
        let activity: ATHLTHTournamentActivity
        let choice: ATHLTHCardioChoice
    }
    @State private var pendingLibraryCardio: CompetitionCardioSelection?
    @State private var showingCardioLibrary = false
    @State private var cardioForInterval = false
    @State private var showingCompetitionFormats = false
    @State private var selectedCompetitionFormat: WorkoutBlockGroupKind?
    @State private var pendingTimedFormat = false
    @State private var inlineCardioActivity: ATHLTHTournamentActivity?
    @State private var inlineCardioChoice: ATHLTHCardioChoice = .ordinary
    @State private var inlineCardioTemplates: [ATHLTHTournamentExerciseSearchResult] = []
    @State private var inlineCardioLoading = false
    @State private var inlineCardioError = false
    @State private var inlineCardioRetry = 0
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
    @Environment(\.dynamicTypeSize) private var competitionDynamicType
    @State private var showingDuelRoute = false
    @State private var showingReviewHelp = false
    @State private var showingScoringHelp = false
    @State private var addingRouteMeasure = false
    @State private var routeMeasureActivity: ATHLTHTournamentActivity = .running
    @State private var editingMeasure: ATHLTHCompetitionMeasureDraft?
    @State private var convertingLibraryID: UUID?
    @State private var replacingLibraryID: UUID?
    @State private var pendingHoldDraft: ATHLTHCompetitionMeasureDraft?
    private var plannedMeasures: [ATHLTHCompetitionMeasureDraft] { competitionSettings.race.plannedMeasures }
    private var totalExerciseCount: Int { (competitionSettings.selectedExerciseIDs?.count ?? 0) + plannedMeasures.count }
    private var resolvedExerciseCount: Int { usesExplicitExercises ? totalExerciseCount : exerciseCount }

    private func saveMeasure(_ value: ATHLTHCompetitionMeasureDraft) {
        guard value.isValid, allowedActivities.contains(value.activity) else { return }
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
        if effectiveTitle.count < 3 { return "Legg til et navn på konkurransen." }
        if !ATHLTHTournamentActivity.canCreate(with: allowedActivities) { return "Velg minst én tilgjengelig treningsform." }
        if isDuel && participantCount != 2 { return "Velg én motstander." }
        if participantCount < (isSingleEvent ? 3 : format == .cup ? 4 : 2) && !isDuel { return "Legg til flere deltakere." }
        if usesExplicitExercises && totalExerciseCount == 0 { return "Legg til minst én konkurranseøvelse." }
        return "Fullfør konkurranseoppsettet."
    }

    private func showReview() {
        guard canReview else { return }
        errorMessage = nil
        isReviewing = true
        checkpoint()
    }

    private func returnToRules() {
        guard !publishing else { return }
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
    @State private var showingParticipantChoices = false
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
            username: ownHandle.isEmpty ? "Du" : ownHandle
        )
        return [current] + chosenIDs.sorted { $0.uuidString < $1.uuidString }
            .map { id in
                ATHLTHTournamentParticipant(
                    id: id, username: chosenNames[id] ?? "Utøver"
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
            return ATHLTHCompetitionCreationPolicy.duelName(owner: roster.first?.username ?? "Du", opponent: roster.dropFirst().first?.username, branches: ATHLTHTournamentActivity.allCases.filter { allowedActivities.contains($0) }.map(\.title))
        }
        return String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
    }

    private var entrySuggestedTitle: String {
        guard isDuel else { return entryFormat?.title ?? "" }
        let roster = athletes
        return ATHLTHCompetitionCreationPolicy.duelName(
            owner: roster.first?.username ?? "Du",
            opponent: roster.dropFirst().first?.username,
            branches: ATHLTHTournamentActivity.allCases.filter { allowedActivities.contains($0) }.map(\.title))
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
        if effectiveTitle.count < 3 { return "Legg til et navn på konkurransen." }
        if busy { return "Deltakerlisten oppdateres." }
        if !ATHLTHTournamentActivity.canCreate(with: allowedActivities) { return "Velg tilgjengelige konkurransegrener." }
        if (isDuel ? participantCount != 2 : participantCount < (isSingleEvent ? 3 : format == .cup ? 4 : 2)) { return "Kontroller antall deltakere." }
        if isDuel && competitionSettings.race.discipline != .workout { return "Velg treningsøkt som konkurranseform." }
        if isSingleEvent && competitionSettings.race.discipline != .workout &&
            (allowedActivities.count != 1 || resolvedExerciseCount != 1 || exerciseMode == .open) { return "Denne konkurranseformen krever én gren og én øvelse." }
        if let issue = competitionSettings.validationIssue { return issue }
        if !plannedMeasures.isEmpty && !manualPublicationReady {
            if plannedMeasures.contains(where: { $0.activity == .running || $0.activity == .walking }) {
                return "Egendefinerte kondisjonsmål kan lagres som utkast. Velg et godkjent distanse- eller tidsmål for å sende invitasjonen."
            }
            if proofMode != .opponent { return "Velg manuell resultatgodkjenning." }
            if exerciseMode != .owner { return "Velg en fast øvelsesliste." }
            if competitionSettings.race.recordingDevice != .any { return "Tilpassede styrkemål krever valgfri registreringsenhet." }
            if competitionSettings.race.effectiveScoringMode.needsGoal { return "Velg en poengmodell uten separat måltall for tilpassede styrkemål." }
            return "Kontroller målereglene og at hver bibliotekøvelse bare er valgt én gang."
        }
        if !competitionSettings.race.isOperational && !manualPublicationReady { return "Valgt konkurranseform eller registreringskrav støttes ikke ennå." }
        if usesExplicitExercises && totalExerciseCount == 0 { return "Legg til minst én konkurranseøvelse." }
        if !competitionSettings.environmentsCanPublish(activities: allowedActivities) { return "Velg et felles treningsmiljø. Individuelle miljøkrav kan foreløpig ikke publiseres." }
        if !competitionSettings.environmentsValid(activities: allowedActivities, exerciseActivities: exerciseActivities) { return "Kontroller treningsmiljøet for hver øvelse." }
        if !scoringValid {
            if let missing = (competitionSettings.selectedExerciseIDs ?? []).first(where: { exerciseDetails[$0] == nil }) {
                return "Mangler øvelsesdetaljer for " + (rematchNames[missing] ?? "en valgt øvelse") + ". Prøv å hente øvelsen på nytt."
            }
            return "Kontroller resultatmål og resultatgodkjenning."
        }
        if isRematch && (exerciseMode != .owner || resolvedExerciseCount == 0) { return "Velg øvelser til rematchen." }
        if isSingleEvent && competitionSettings.race.discipline == .workout && proofMode == .verified { return "Velg manuell resultatgodkjenning." }
        if !competitionSettings.coachExerciseIDs.isEmpty &&
            (exerciseMode != .owner || competitionSettings.coachExerciseIDs.count != resolvedExerciseCount) { return "Kontroller Coach-øvelsene." }
        if fixedActivity.map({ allowedActivities != Set([$0]) }) == true { return "Konkurransens gren må samsvare med valgt aktivitet." }
        if !isSingleEvent && !ATHLTHTournamentCadence.options.contains(cadenceDays) { return "Velg et gyldig rundeintervall." }
        if inviteSource == .club && selectedClubID == nil { return "Velg klubb." }
        if exerciseMode == .vote && !(proposalsCloseAt > Date().addingTimeInterval(120) && votesCloseAt > proposalsCloseAt && votesCloseAt < Date().addingTimeInterval(30 * 86_400)) { return "Kontroller fristene for forslag og avstemning." }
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
            .navigationTitle(showsReviewScreen ? "Sammendrag" : fixedInvitees == nil ? "Ny konkurranse" : "Regler")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(showsReviewScreen ? "Tilbake" : fixedInvitees == nil ? "Avbryt" : "Tilbake") {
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
                applyCardioSelection(selection)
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
        }) {
            let pickerActivities = exercisePickerActivity.map { Set([$0]) } ??
                (exerciseTemplatesOnly == false && replacingLibraryID == nil ? competitionLibraryActivities : allowedActivities)
            ATHLTHCompetitionExercisePicker(allowed: pickerActivities,
                selected: Set(competitionSettings.selectedExerciseIDs ?? []).union(plannedMeasures.compactMap(\.libraryID)),
                templatesOnly: exerciseTemplatesOnly,
                selectionLimit: replacingLibraryID != nil ? 13 : 12,
                allowsHoldDrafts: replacingLibraryID == nil && !pendingTimedFormat,
                onLibraryCardio: replacingLibraryID == nil && exerciseTemplatesOnly == false && !pendingTimedFormat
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
                if !allowedActivities.contains(item.activity) {
                    guard exerciseTemplatesOnly == false, replacingLibraryID == nil else { return }
                    allowedActivities.insert(item.activity)
                }
                if !item.isActivityTemplate && item.metric == "time" {
                    guard replacingLibraryID == nil else { return }
                    pendingHoldDraft = ATHLTHCompetitionMeasureDraft(activity: .strength,
                        measure: .holdTime, libraryID: item.id, libraryName: item.name)
                    showingExerciseLibrary = false
                    return
                }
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
        }) {
            ATHLTHRunningExercisePickerView(userID: session.profile.userID, phase: .main,
                walkingOnly: fixedActivity == .walking, compact: true, combinedCardio: fixedActivity == nil) { blocks in
                guard let block = blocks.first else { return }
                let activity: ATHLTHTournamentActivity = block.cardioActivity == .walking ? .walking : .running
                let choice: ATHLTHCardioChoice = ATHLTHRunningLibraryExerciseAdapter.isInclineTreadmill(title: block.title, slug: block.exerciseSlug)
                    ? .incline : ATHLTHRunningLibraryExerciseAdapter.isTreadmill(block) ? .treadmill : .ordinary
                pendingLibraryCardio = CompetitionCardioSelection(activity: activity, choice: choice)
            }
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
            }
        }) {
            competitionFormatLibrary
        }
        .athlthStablePresentationBoundary()
        .fullScreenCover(isPresented: $showingDuelRoute.keepingPresentedWhenInactive(scenePhase)) {
            NavigationStack {
                SavedRoutesView(selectionTitle: "Konkurranserute") { route in
                    if addingRouteMeasure {
                        convertingLibraryID = nil
                        saveMeasure(ATHLTHCompetitionMeasureDraft(activity: routeMeasureActivity,
                            measure: .routeTime, routeID: route.id, routeName: String(route.title.prefix(120))))
                    } else {
                        competitionSettings.race.routeID = route.id
                        competitionSettings.race.routeName = String(route.title.prefix(120))
                    }
                    showingDuelRoute = false
                }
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
                    "Noen konkurranseøvelser er ikke tilgjengelige. Fjern dem eller prøv igjen."
            } catch {
                if !Task.isCancelled { rematchSearchError = "Kunne ikke hente øvelsesdetaljer. Prøv igjen når du er tilkoblet." }
            }
        }
        .athlthStablePresentationBoundary()
        .onChange(of: competitionSettings) { _, _ in scheduleCheckpoint() }
        .onChange(of: allowedActivities) { _, _ in scheduleCheckpoint() }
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
            guard fixedInvitees == nil else { return }
            if let fixedClubID { await loadClub(fixedClubID) }
            do {
                clubs = try await directory.manageableClubs()
            } catch {
                errorMessage = "Kunne ikke laste klubbene."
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
        .alert("Lagre konkurransemal", isPresented: $showingSaveTemplate) {
            TextField("Navn på mal", text: $templateName)
            Button("Avbryt", role: .cancel) {}
            Button("Lagre") {
                Task { await storeTemplate() }
            }
        } message: {
            Text("Malen lagrer regler og øvelser, men ingen venner, invitasjoner eller gamle startdatoer.")
        }
        .athlthStablePresentationBoundary()
        .fullScreenCover(isPresented: $showingCompetitionCoach) {
            ATHLTHTournamentCoachWizard(
                format: format,
                activities: fixedActivity.map { [$0] } ?? allowedActivities.sorted { $0.rawValue < $1.rawValue },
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

    private var rulesScreen: some View {
        ATHLTHCompetitionRulesScroll(work: rulesWork) {
            LazyVStack(alignment: .leading, spacing: 16) {
                    if let entryFormat {
                        entryDetailsCard(entryFormat).id("title")
                        if entryFormat == .league { entryLeagueCard.id("format") }
                    } else if fixedInvitees == nil {
                        titleSection.id("title")
                        formatSection.id("format")
                    }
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
                        showsLegacyRoundTiming: false
                    ).id("activities")
                    competitionInvitationPace
                    if isSingleEvent {
                        Label(competitionSettings.race.discipline == .workout
                              ? "Hver øvelse får en egen resultatmåling. Plasseringen i hver øvelse gir poeng til sammenlagtlisten."
                              : "Sprint, distanse, tid og runder krever én gren og én øvelse. Velg Treningsøkt for å kombinere flere øvelser og grener.",
                              systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let fixedActivity {
                        Label(
                            "Konkurransen gjelder bare \(fixedActivity.title)",
                            systemImage: fixedActivity.symbol
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                    }
                    if isSingleEvent && competitionSettings.race.discipline == .workout && proofMode == .verified {
                        Label("Automatisk kildeverifisering dekker ikke alle øvelser ennå. Velg godkjenning av deltaker eller arrangør for å publisere.", systemImage: "info.circle")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    if !competitionSettings.race.isOperational && !manualPublicationReady {
                        Label(plannedMeasures.isEmpty ? "Dette oppsettet kan lagres som mal, men publisering krever videre støtte i den universelle treningsmotoren." : "Tilpassede mål som ikke støttes av valgt konkurranseform, kan lagres som mal.",
                              systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .padding(13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(ATHLTHArenaV3Style.panel())
                    }
                    if competitionSettings.race.discipline == .workout {
                        ATHLTHTrainDeferredContent(makeContent: { AnyView(rematchExerciseSection) }).id("exercises")
                        ATHLTHTrainDeferredContent(makeContent: { AnyView(scoringSettingsSection) }).id("scoring")
                    }
                    preStartWarmupSection.id("pre-start-warmup")
                    if !(competitionSettings.race.discipline == .workout && usesExplicitExercises) {
                        templateEntry.id("template")
                        exerciseRulesSection.id("exercise-rules")
                    }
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
                    ATHLTHCompetitionRaceRulesSection(
                        settings: $competitionSettings,
                        activities: fixedActivity.map { Set([$0]) } ?? allowedActivities,
                        workoutOnly: isDuel
                    ).id("capture")
                    ATHLTHTournamentCompetitionRulesSection(
                        settings: $competitionSettings,
                        activities: fixedActivity.map { Set([$0]) } ?? allowedActivities,
                        showsStartTiming: fixedStartMode == nil,
                        isDuel: isDuel,
                        isSharedEvent: isSingleEvent,
                        usesIndividualExerciseDeadlines: isSingleEvent && competitionSettings.race.discipline == .workout
                    ).id("timing")
                    if !isSingleEvent { warmupSection }
                    if format == .groups { groupsSection.id("groups") }
                    if fixedInvitees == nil {
                        inviteSection.id("participants")
                        if activeClubID != nil { seasonSection.id("season") }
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
        let enabled = showsSendAction ? canSave : canReview
        return VStack(spacing: 8) {
            if !enabled && !publishing {
                Text(showsSendAction ? publishHint : reviewHint)
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    .multilineTextAlignment(.center)
                if showsSendAction && rematchSearchError != nil {
                    Button("Hent øvelsesdetaljer på nytt") { exerciseDetailsRetry += 1 }
                        .font(.caption.weight(.semibold))
                        .tint(ATHLTHArenaV3Style.gold)
                }
            }
            Button {
                if showsSendAction {
                    Task { await publishTournament() }
                } else {
                    showReview()
                }
            } label: {
                HStack(spacing: 8) {
                    if publishing { ProgressView().tint(.white) }
                    Text(showsSendAction ? (publishing ? "Sender…" : isDuel ? "Send invitasjon" : "Send invitasjoner") : "Fortsett til sammendrag")
                    if !showsSendAction { Image(systemName: "arrow.right") }
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(ATHLTHArenaV3Style.ink, in: Capsule())
            }
            .disabled(!enabled || publishing)
            .opacity(enabled ? 1 : 0.5)
            .accessibilityIdentifier(showsSendAction ? "athlth-competition-send-invitations" : "athlth-competition-continue-summary")

            if showsReviewScreen {
                Button("Endre regler") { returnToRules() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHArenaV3Style.gold)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(publishing)
            }
            HStack(spacing: 12) {
                Button {
                    rulesWork.cancelCheckpoint()
                    onSave(makeDraft())
                    dismiss()
                } label: {
                    Text("Lagre som utkast")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(publishing)
                Button {
                    templateName = effectiveTitle
                    showingSaveTemplate = true
                } label: {
                    Label("Lagre som mal", systemImage: "square.stack.3d.up")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(!canSaveTemplate)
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
                    (clean.isEmpty ? "Oppvarmingsrunde \(index + 1)" : clean)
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
                errorMessage = "Angi et gyldig måltempo, for eksempel 5:30/km, eller la feltet stå tomt."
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
            errorMessage = "Kunne ikke publisere: " + error.localizedDescription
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
            ? "\(count) av 2 deltakere" : "\(count) deltakere"
        let exerciseText = totalExerciseCount > 0
            ? "\(totalExerciseCount) konkurranseøvelser" : "Ingen øvelser valgt ennå"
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
                    "\(chosenIDs.count + 1) deltakere")
                    .font(.caption.weight(.semibold)).foregroundStyle(ATHLTHTrainDesign.bronze)
            }
            Label("Du (arrangør)", systemImage: "person.crop.circle.fill")
                .font(.subheadline)
            if !entryUnavailableIDs.isEmpty {
                Text("Finner ikke \(entryUnavailableIDs.count) av de valgte i vennelisten. Vent på oppdatering eller fjern dem fra utkastet.")
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                Button("Fjern utilgjengelige deltakere") {
                    let missing = entryUnavailableIDs
                    guard !missing.isEmpty else { return }
                    chosenIDs.subtract(missing)
                    for id in missing { chosenNames.removeValue(forKey: id) }
                }
            }
            ForEach(entrySelectedPeople, id: \.userID) { friend in
                HStack {
                    SocialAvatar(profile: friend, size: 36)
                    Text(friend.resolvedName).font(.subheadline)
                    Spacer()
                    Button { chosenIDs.remove(friend.userID); chosenNames.removeValue(forKey: friend.userID) } label: {
                        Image(systemName: "xmark.circle").frame(width: 44, height: 44)
                            .accessibilityLabel("Fjern \(friend.resolvedName)")
                    }.buttonStyle(.plain)
                }
            }
            Button { showingParticipantChoices.toggle() } label: {
                Label(entryFormat == .duel && !chosenIDs.isEmpty ? "Bytt motstander" : "Legg til venner",
                    systemImage: showingParticipantChoices ? "chevron.up" : "plus.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }.buttonStyle(.plain)
            .disabled(entryFormat != .duel && chosenIDs.count >= 20)
            if entryFormat != .duel && chosenIDs.count >= 20 {
                Text("Du har valgt maks 20 motstandere. Fjern én for å bytte.")
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            } else if showingParticipantChoices {
                let available = social.mutualFollows.filter {
                    $0.userID != session.profile.userID && !chosenIDs.contains($0.userID)
                }
                if available.isEmpty {
                    Text("Ingen flere venner å velge. Dere må følge hverandre for å konkurrere.")
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                }
                LazyVStack(spacing: 8) {
                ForEach(available, id: \.userID) { friend in
                    Button {
                        if entryFormat == .duel {
                            chosenIDs = [friend.userID]
                            chosenNames = [friend.userID: friend.username ?? friend.resolvedName]
                            showingParticipantChoices = false
                        } else if chosenIDs.count < 20 {
                            chosenIDs.insert(friend.userID)
                            chosenNames[friend.userID] = friend.username ?? friend.resolvedName
                        }
                    } label: {
                        HStack {
                            SocialAvatar(profile: friend, size: 30)
                            Text(friend.resolvedName)
                            Spacer()
                            Image(systemName: "plus.circle")
                        }
                        .font(.subheadline).padding(10)
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .athlthTrainEditorialCard(compact: true)
                    }.buttonStyle(.plain)
                }
                }
            }
            Text(entryFormat == .duel ? "Nøyaktig to deltakere, inkludert deg." :
                "Minst \(ATHLTHCompetitionCreationPolicy.minOpponents(entryFormat) + 1) deltakere, inkludert deg.")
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
                            Text(item == .league ? "Stor liga" : "Gruppeliga").font(.subheadline.weight(.semibold))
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
            TextField(isSingleEvent ? "Navn på enkeltkonkurranse" :
                      "Navn på liga eller cup", text: $title)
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
            sectionTitle("Konkurranseform")
            if isSingleEvent {
                Label(isDuel ? "Duell · nøyaktig to deltakere" : "Enkeltkonkurranse · én hendelse for minst tre",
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
            errorMessage = "Kunne ikke lagre malen: " + error.localizedDescription
        }
    }

    private func applyTemplate(_ saved: ATHLTHTournamentDraft) {
        if restrictFormat && (saved.format != format ||
                              saved.singleEventMode != isSingleEvent ||
                              (saved.competitionSettings.race.duelMode == true) != isDuel) {
            errorMessage = "Denne malen har en annen konkurranseform."
            return
        }
        guard ATHLTHTournamentActivity.canCreate(with: Set(saved.allowedActivities)) else {
            errorMessage = "Malen inneholder grener som ikke er tilgjengelige ennå."
            return
        }
        if let fixedActivity,
           !saved.allowedActivities.contains(fixedActivity) ||
           saved.competitionSettings.race.plannedMeasures.contains(where: { $0.activity != fixedActivity }) {
            errorMessage = "Denne malen er ikke laget for \(fixedActivity.title)."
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
        competitionSettings = saved.competitionSettings
        competitionSettings.normalizeEditorSelections()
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
        if fixedInvitees == nil {
            chosenIDs = []
            chosenNames = [:]
            selectedSeasonID = nil
        }
        errorMessage = nil
    }

    private var scoringSettingsSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("Resultater og poeng")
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
                Text("Avtal en fordel på 0–30 % per deltaker. Tiden reduseres ved tidskonkurranse; andre målinger økes. Originalmålingen endres ikke. Alle må godkjenne.")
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
                sectionTitle(isRematch ? "Velg øvelser til rematch" : "Konkurranseøvelser")
                Spacer(minLength: 8)
                if usesExplicitExercises {
                    Text("\(totalExerciseCount)/12").font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        .accessibilityLabel("\(totalExerciseCount) av 12 øvelser")
                }
            }
            Text(isRematch ? "Behold øvelsene eller velg nye." : "Velg det dere skal konkurrere i.")
                .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
            if allowedActivities.contains(.strength) {
                Label("Manuell registrering · bygger på tillit. Ingen automatisk verifisering.", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                Label(isDuel ? "Motstanderens resultat vises først når begge har levert." : "Resultatene deles først når alle har levert øvelsen.", systemImage: "lock")
                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            if !usesExplicitExercises {
                Label("Øvelser velges senere · " + exerciseMode.title, systemImage: "clock")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            ForEach(competitionSettings.selectedExerciseIDs ?? [], id: \.self) { id in
                VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        .frame(width: 28, height: 44)
                        .contentShape(Rectangle()).draggable(id.uuidString)
                        .accessibilityLabel("Dra for å flytte øvelsen")
                    ATHLTHWorkoutMovementArtwork(entry: exerciseLibrary.entry(withID: id),
                        symbol: exerciseActivities[id]?.symbol ?? "dumbbell", size: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(exerciseLibrary.entry(withID: id).map { exerciseLibrary.localizedExerciseName($0) }
                            ?? rematchNames[id] ?? "Valgt øvelse")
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
                        } else if let details = exerciseDetails[id] {
                            Label(details.resultDescription, systemImage: "checkmark.seal")
                                .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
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
                    let unit = metric == "duration" ? "meter" : metric == "distance" || metric == "time" ? "sekunder" : "repetisjoner"
                    TextField("Mål i " + unit, value: Binding<Double?>(
                        get: { competitionSettings.race.goal(for: id) },
                        set: { value in
                            var goals = competitionSettings.race.scoringGoals ?? [:]
                            goals[ATHLTHCompetitionRaceRules.key(id)] = value
                            competitionSettings.race.scoringGoals = goals
                        }), format: .number)
                        .keyboardType(.decimalPad)
                        .padding(9).background(ATHLTHArenaV3Style.cream, in: RoundedRectangle(cornerRadius: 10))
                }
                competitionWeightControl(Binding(
                    get: { competitionSettings.race.weight(for: id) },
                    set: { value in
                        var weights = competitionSettings.race.exerciseWeights ?? [:]
                        weights[ATHLTHCompetitionRaceRules.key(id)] = value
                        competitionSettings.race.exerciseWeights = weights
                    }))

                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .athlthWorkoutMovementSurface()
                .dropDestination(for: String.self) { items, _ in
                    guard let raw = items.first, let source = UUID(uuidString: raw) else { return false }
                    return reorderCompetitionExercise(source, before: id)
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
                        ATHLTHWorkoutMovementArtwork(entry: item.libraryID.flatMap { exerciseLibrary.entry(withID: $0) },
                            symbol: item.activity.symbol, size: 48)
                        VStack(alignment: .leading, spacing: 4) {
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
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Menu {
                            Button("Endre resultatmål", systemImage: "slider.horizontal.3") {
                                convertingLibraryID = nil
                                editingMeasure = item
                            }
                            if let libraryID = item.libraryID {
                                exerciseVenueMenu(id: libraryID, activity: item.activity)
                            }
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
                    competitionWeightControl(Binding(
                        get: { plannedMeasures.first(where: { $0.id == item.id })?.pointsWeight ?? item.pointsWeight },
                        set: { weight in
                            var items = plannedMeasures
                            guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
                            items[index].pointsWeight = weight
                            competitionSettings.race.measureDrafts = items
                        }))
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .athlthWorkoutMovementSurface()
                .dropDestination(for: String.self) { items, _ in
                    guard let raw = items.first, let source = UUID(uuidString: raw) else { return false }
                    return reorderMeasure(source, before: item.id)
                }
            }
            if let time = knownCompetitionTime {
                Label(time, systemImage: "clock").font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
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
                    Text("Samme tidsgrense på hver av de \(timedStrengthIDs.count) valgte repetisjonsøvelsene. Hver øvelse gir egne poeng; ikke én felles AMRAP-klokke.")
                        .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                    Stepper("\(timedStrengthSeconds) sek per øvelse", value: $timedStrengthSeconds, in: 10...600, step: 10)
                    HStack {
                        Button("Avbryt") { showTimedStrength = false }
                        Spacer()
                        Button("Bruk format") { applyTimedStrength() }.disabled(timedStrengthIDs.isEmpty)
                    }.font(.subheadline.weight(.semibold))
                }.padding(12).background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ATHLTHArenaV3Style.line, lineWidth: 0.8))
                    .tint(ATHLTHArenaV3Style.gold)
            }
            if allowedActivities.isEmpty {
                Text("Velg minst én gren først.").font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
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

    private func competitionWeightControl(_ weight: Binding<Int>) -> some View {
        Stepper(value: weight, in: 1...5) {
            HStack(spacing: 6) {
                Image(systemName: "scalemass").foregroundStyle(ATHLTHArenaV3Style.gold)
                Text("Poengvekt").foregroundStyle(ATHLTHArenaV3Style.secondary)
                Text("\(weight.wrappedValue)×").fontWeight(.semibold).monospacedDigit()
            }.font(.caption)
        }.padding(.leading, 4)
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

    private func openExercisePicker(templates: Bool, activity: ATHLTHTournamentActivity? = nil) {
        exerciseTemplatesOnly = templates
        exercisePickerActivity = activity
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

    private var knownCompetitionTime: String? {
        let selected = competitionSettings.selectedExerciseIDs ?? []
        let known = selected.compactMap { id -> Int? in
            guard let details = exerciseDetails[id], details.metric == "duration",
                  let value = details.targetValue, value.isFinite, (1...86_400).contains(value) else { return nil }
            return Int(value.rounded(.up))
        }
        let custom = plannedMeasures.compactMap(\.knownAttemptSeconds)
        let total = (known + custom).reduce(0, +)
        guard total > 0 else { return nil }
        let partial = known.count + custom.count < totalExerciseCount
        let minutes = Int(ceil(Double(total) / 60))
        return (partial ? "Minst " : "Ca. ") + String(minutes) + " min · ett forsøk"
    }

    private var competitionLibraryActivities: Set<ATHLTHTournamentActivity> {
        if let fixedActivity { return [fixedActivity] }
        return Set([.strength, .walking, .running]).union(allowedActivities)
    }

    private func applyCardioSelection(_ selection: CompetitionCardioSelection, interval: Bool = false) {
        guard totalExerciseCount < 12, competitionLibraryActivities.contains(selection.activity) else { return }
        allowedActivities.insert(selection.activity)
        inlineCardioChoice = selection.choice
        inlineCardioActivity = interval ? nil : selection.activity
        if interval {
            convertingLibraryID = nil
            editingMeasure = ATHLTHCompetitionMeasureDraft(activity: selection.activity, measure: .intervalDistance,
                cardioChoice: selection.choice, treadmillInclinePercent: selection.choice == .treadmill ? 0 : nil)
        }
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
                        let enabled = (kind == .intervals && supportsCardio && totalExerciseCount < 12) ||
                            (kind == .amrap && supportsTimedStrength && (!timedStrengthIDs.isEmpty || totalExerciseCount < 12))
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
        let enabled = ATHLTHTournamentActivity.canCreate(with: allowedActivities) && totalExerciseCount < 12
        let cardio = [ATHLTHTournamentActivity.walking, .running].filter { allowedActivities.contains($0) }
        let hasCardio = competitionLibraryActivities.contains(.walking) || competitionLibraryActivities.contains(.running)
        let count = 3 + (hasCardio ? 1 : 0) + (cardio.isEmpty ? 0 : 1)
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 8),
                            count: competitionDynamicType.isAccessibilitySize ? 1 : min(liveSummary ? 5 : 3, count))
        return VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: columns, spacing: 8) {
                competitionAddButton("Forhåndsdef.", symbol: "list.bullet.rectangle", accessibilityTitle: "Forhåndsdefinerte øvelser") {
                    inlineCardioActivity = nil
                    openExercisePicker(templates: true)
                }
                competitionAddButton("Bibliotek", symbol: "books.vertical") {
                    inlineCardioActivity = nil
                    openExercisePicker(templates: false)
                }
                if hasCardio {
                    competitionAddButton("Gå/løping", symbol: "figure.run") {
                        inlineCardioActivity = nil
                        cardioForInterval = false
                        showingCardioLibrary = true
                    }
                    .accessibilityIdentifier("athlth-competition-cardio-library")
                }
                competitionAddButton("Format", symbol: "square.stack.3d.up") {
                    inlineCardioActivity = nil
                    showingCompetitionFormats = true
                }
                .accessibilityIdentifier("athlth-competition-format-library")
                if cardio.contains(.running) && isDuel {
                    sharedRunningRouteMenu(canAddExercise: enabled)
                } else if let activity = cardio.first {
                    competitionAddButton(activity == .running ? "Løperute" : "Gårute",
                                         symbol: "point.topleft.down.curvedto.point.bottomright.up") {
                        inlineCardioActivity = nil
                        routeMeasureActivity = activity
                        addingRouteMeasure = true
                        showingDuelRoute = true
                    }
                }
            }
            if let activity = inlineCardioActivity, cardio.contains(activity) {
                inlineCardioEditor(activity)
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
    }

    private func inlineCardioEditor(_ activity: ATHLTHTournamentActivity) -> some View {
        let walking = activity == .walking
        let requestID = activity.rawValue + ":" + inlineCardioChoice.rawValue + ":" + String(inlineCardioRetry)
        let usedIDs = competitionSettings.editorExerciseIDs
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(inlineCardioChoice.title(walking: walking)).font(.subheadline.weight(.semibold))
                Spacer()
                Button { inlineCardioActivity = nil } label: {
                    Image(systemName: "xmark").font(.caption.weight(.semibold))
                        .frame(width: 44, height: 44)
                }.accessibilityLabel("Lukk aktivitetsvalg")
            }
            if inlineCardioChoice != .ordinary {
                Label("Mølle og stigning kan settes opp og lagres som utkast. Publisering krever egen resultatstøtte.", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                let choice = inlineCardioChoice
                let libraryBlock = choice.libraryBlock(walking: walking, entries: exerciseLibrary.selectableExercises, phase: .main)
                Button {
                    guard libraryBlock != nil, totalExerciseCount < 12 else { return }
                    convertingLibraryID = nil
                    editingMeasure = ATHLTHCompetitionMeasureDraft(activity: activity,
                        measure: .fastestDistance, cardioChoice: choice,
                        treadmillInclinePercent: choice == .treadmill ? 0 : nil)
                } label: {
                    Label("Sett opp mål", systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
                .disabled(libraryBlock == nil || totalExerciseCount >= 12)
                if libraryBlock == nil {
                    Text("Øvelsen er ikke tilgjengelig i biblioteket ennå.").font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
            } else if inlineCardioLoading {
                ProgressView("Henter konkurransemål")
            } else if inlineCardioError {
                Button("Kunne ikke hente mål · prøv igjen") { inlineCardioRetry += 1 }
                    .font(.caption.weight(.semibold))
            } else {
                let candidates = inlineCardioTemplates.filter { $0.activity == activity && $0.hasSupportedMetric }
                if candidates.isEmpty {
                    Text("Ingen godkjente mål tilgjengelig.").font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                ForEach(candidates) { item in
                    Button {
                        guard totalExerciseCount < 12, !competitionSettings.editorExerciseIDs.contains(item.id),
                              allowedActivities.contains(item.activity), item.hasSupportedMetric else { return }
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
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name).font(.subheadline.weight(.medium))
                                Text(item.resultDescription).font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                            }
                            Spacer()
                            Image(systemName: usedIDs.contains(item.id) ? "checkmark.circle.fill" : "plus.circle")
                                .foregroundStyle(ATHLTHArenaV3Style.gold)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                     .disabled(usedIDs.contains(item.id) || totalExerciseCount >= 12)
                }
            }
        }
        .foregroundStyle(ATHLTHArenaV3Style.ink)
        .padding(12)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(ATHLTHArenaV3Style.line, lineWidth: 0.8))
        .task(id: requestID) {
            guard inlineCardioChoice == .ordinary else {
                inlineCardioLoading = false
                return
            }
            inlineCardioLoading = true
            inlineCardioError = false
            inlineCardioTemplates = []
            do {
                let values = try await ATHLTHTournamentLobbyCloudService().searchCompetitionExercises(
                    "", allowed: [activity], browse: true, templatesOnly: true)
                guard !Task.isCancelled, inlineCardioActivity == activity else { return }
                inlineCardioTemplates = values
                inlineCardioLoading = false
            } catch {
                guard !Task.isCancelled, inlineCardioActivity == activity else { return }
                inlineCardioError = true
                inlineCardioLoading = false
            }
        }
    }

    private func sharedRunningRouteMenu(canAddExercise: Bool) -> some View {
        Menu {
            Button(competitionSettings.race.routeID == nil ? "Velg felles løperute" : "Endre felles løperute", systemImage: "point.topleft.down.curvedto.point.bottomright.up") {
                addingRouteMeasure = false
                showingDuelRoute = true
            }
            Button("Legg til rute som konkurranseøvelse (utkast)", systemImage: "plus") {
                routeMeasureActivity = .running
                addingRouteMeasure = true
                showingDuelRoute = true
            }.disabled(!canAddExercise)
            if competitionSettings.race.routeID != nil {
                Button(role: .destructive) {
                    competitionSettings.race.routeID = nil
                    competitionSettings.race.routeName = ""
                } label: {
                    Label("Fjern felles rute", systemImage: "trash")
                }
            }
        } label: {
            VStack(spacing: 5) {
                Image(systemName: "point.topleft.down.curvedto.point.bottomright.up").font(.system(size: 20, weight: .medium))
                Text("Løperute").font(.caption.weight(.semibold))
                if competitionSettings.race.routeID != nil {
                    Text(competitionSettings.race.routeName)
                        .font(.caption2).foregroundStyle(ATHLTHArenaV3Style.secondary).lineLimit(1)
                }
            }
            .foregroundStyle(ATHLTHArenaV3Style.gold)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 4).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ATHLTHArenaV3Style.line, lineWidth: 0.8))
        }
        .accessibilityLabel("Løperute")
        .accessibilityHint("Velg felles rute for frivillig Live Ghost-deling, eller legg til en ruteøvelse som utkast.")
        .accessibilityIdentifier("athlth-competition-route-menu")
    }

    private func competitionAddButton(_ title: String, symbol: String,
                                      accessibilityTitle: String? = nil, subtitle: String? = nil,
                                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 20, weight: .medium))
                Text(title).font(.caption.weight(.semibold))
                    .multilineTextAlignment(.center)
                if let subtitle {
                    Text(subtitle).font(.caption2)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
            }
            .foregroundStyle(ATHLTHArenaV3Style.gold)
            .padding(.horizontal, 4)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(ATHLTHPlanDesign.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ATHLTHArenaV3Style.line, lineWidth: 0.8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityTitle ?? title)
        .accessibilityHint(subtitle ?? "Legg til konkurranseøvelse")
        .disabled(!ATHLTHTournamentActivity.canCreate(with: allowedActivities) || totalExerciseCount >= 12)
        .opacity(ATHLTHTournamentActivity.canCreate(with: allowedActivities) && totalExerciseCount < 12 ? 1 : 0.5)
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
            Label(current.map { "Treningsmiljø · " + $0.title } ?? "Treningsmiljø",
                  systemImage: "location")
        }
    }

    private var exerciseRulesSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            sectionTitle("Velg øvelser")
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
                    Text("Alle får inntil \(exerciseCount) stemmer – én per øvelse. Å ikke stemme er helt greit. De \(exerciseCount) med flest stemmer velges. Ved likt resultat avgjør en tilfeldig trekning.")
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
            sectionTitle("Gruppespill")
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
                        Text(scope == .shared && isDuel ? "For begge" : scope.title).tag(scope)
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
                Stepper("Varighet: \(plan.durationMinutes) min", value: Binding(
                    get: { competitionSettings.warmupPlan?.durationMinutes ?? 10 },
                    set: { minutes in
                        var updated = competitionSettings.warmupPlan ?? .init()
                        updated.durationMinutes = minutes
                        competitionSettings.setWarmup(competitionSettings.warmupScope, plan: updated)
                    }), in: 1...30)
                .font(.subheadline)
                Text(competitionSettings.warmupScope == .personal
                    ? "Privat oppsett lagres på denne enheten. Velg eventuelt oppvarming på nytt i iPhone-lobbyen før du markerer deg klar."
                    : "Alle får samme valg i lobbyen. Hver deltaker starter sin egen oppvarming på iPhone før de markerer seg klar.")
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
                sectionTitle("Oppvarmingsrunder")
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
                sectionTitle("Klubbsesong")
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
                sectionTitle("Deltakere")
                Spacer()
                Text("\(athletes.count) valgt")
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
                Text("Valgte: " + athletes.dropFirst().map(\.username).joined(separator: ", "))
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
        let unit = metric == "duration" ? "m" : metric == "distance" || metric == "time" ? "sek" : "repetisjoner"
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
                        Text("\(points[index]) p").font(.headline.monospacedDigit())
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
            Text(canSave ? "KLAR FOR INVITASJON" : "GJENNOMGANG AV KONKURRANSEN")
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
                reviewRow("Deltakere", "\(athletes.count)")
                ForEach(athletes, id: \.id) { athlete in
                    HStack(spacing: 10) {
                        reviewAvatar(athlete, size: 34)
                        Text(athlete.username).font(.subheadline)
                    }.foregroundStyle(ATHLTHArenaV3Style.ink)
                }
                if !isSingleEvent { reviewRow("Sesong", "\(continuationSeasonNumber ?? 1)") }
                if !warmupRounds.isEmpty { reviewRow("Oppvarming", "\(warmupRounds.count) runder · 0 poeng") }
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
        reviewCard("Konkurranseøvelser", symbol: "list.bullet.rectangle") {
            reviewRow("Grener", ATHLTHTournamentActivity.allCases.filter { allowedActivities.contains($0) }.map(\.title).joined(separator: " · "))
            reviewRow("Øvelser", exerciseMode == .open ? "Åpen liste" : "\(resolvedExerciseCount)")
            if let time = knownCompetitionTime { reviewRow("Tidsestimat", time) }
            if let warmup = competitionSettings.warmupPlan {
                reviewRow("Oppvarming", warmup.title + " · " +
                    (competitionSettings.warmupScope == .personal ? "Bare meg" : "Felles") + " · 0 poeng")
            }
            if competitionSettings.race.discipline != .workout {
                reviewRow("Konkurranseform", competitionSettings.race.discipline.title)
                if competitionSettings.race.discipline == .distance ||
                    (competitionSettings.race.discipline == .sprint && competitionSettings.race.sprintTarget == .distance) {
                    reviewRow("Distanse", "\(competitionSettings.race.targetDistanceMeters) m")
                }
                if competitionSettings.race.discipline == .duration ||
                    (competitionSettings.race.discipline == .sprint && competitionSettings.race.sprintTarget == .duration) {
                    reviewRow("Varighet", "\(competitionSettings.race.targetDurationSeconds) sek")
                }
                if competitionSettings.race.discipline == .laps {
                    reviewRow("Runder", "\(competitionSettings.race.lapCount)")
                    reviewRow("Løype", competitionSettings.race.lapCourseName)
                }
            }
            ForEach(plannedMeasures) { item in
                Divider()
                VStack(alignment: .leading, spacing: 5) {
                    ATHLTHWorkoutMovementHeader(title: measureDisplayName(item), detail: item.measure.title,
                        entry: item.libraryID.flatMap { exerciseLibrary.entry(withID: $0) },
                        symbol: item.activity.symbol)
                    Text(reviewMeasureDetails(item))
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    if let id = item.libraryID {
                        reviewRow("Treningsmiljø", competitionSettings.effectiveEnvironment(activity: item.activity, exerciseID: id).title)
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
            if competitionSettings.race.routeID != nil {
                reviewRow("Felles løperute", competitionSettings.race.routeName)
            }
            ForEach(competitionSettings.selectedExerciseIDs ?? [], id: \.self) { id in
                Divider()
                VStack(alignment: .leading, spacing: 5) {
                    ATHLTHWorkoutMovementHeader(
                        title: exerciseLibrary.entry(withID: id).map { exerciseLibrary.localizedExerciseName($0) } ?? rematchNames[id] ?? "Valgt øvelse",
                        detail: exerciseDetails[id]?.resultDescription ?? "",
                        entry: exerciseLibrary.entry(withID: id),
                        symbol: exerciseActivities[id]?.symbol ?? "figure.mixed.cardio")
                    if let goal = competitionSettings.race.goal(for: id), competitionSettings.race.effectiveScoringMode.needsGoal {
                        reviewRow("Mål", goal.formatted())
                    }
                    reviewRow("Poengvekt", "\(competitionSettings.race.weight(for: id))×")
                    if let activity = exerciseActivities[id] {
                        reviewRow("Treningsmiljø", competitionSettings.effectiveEnvironment(activity: activity, exerciseID: id).title)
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
            details.append(incline.formatted() + " % stigning")
        }
        if item.measure.needsDistance { details.append("\(item.distanceMeters) m") }
        if item.measure.needsDuration { details.append("\(item.durationSeconds) sek") }
        if item.measure.needsPace {
            let seconds = item.paceSecondsPerKM % 60
            details.append("\(item.paceSecondsPerKM / 60):\(seconds < 10 ? "0" : "")\(seconds) min/km")
        }
        if item.measure.needsSpeed { details.append("\(item.speedKMH.formatted()) km/t") }
        if item.measure == .intervalDistance {
            details.append("\(item.intervals) × \(item.workSeconds) sek · pause \(item.restSeconds) sek")
        }
        details.append("\(item.attempts) forsøk")
        if includesWeight { details.append("\(item.pointsWeight)× poeng") }
        return details.joined(separator: " · ")
    }

    private var reviewTiming: some View {
        reviewCard("Start og frister", symbol: "calendar") {
            reviewRow("Start", competitionSettings.startMode.title)
            if let start = competitionSettings.startsAt {
                reviewRow("Tidspunkt", start.formatted(date: .abbreviated, time: .shortened))
            }
            reviewRow("Tilgjengelighet", competitionSettings.unlock.title)
            if competitionSettings.unlock == .interval {
                reviewRow("Intervall", "\(competitionSettings.every) · \(competitionSettings.unit.title)")
            }
            reviewRow("Gjennomføringsfrist", ATHLTHTournamentCadence.window(competitionSettings.completionHours))
            if let end = competitionSettings.endsAt {
                reviewRow("Slutt", end.formatted(date: .abbreviated, time: .shortened))
            }
            reviewRow("Svarfrist", "\(competitionSettings.invitationDays) dager")
            reviewRow("Ubesvarte invitasjoner", isDuel ? "Duellen avlyses" : competitionSettings.unansweredPolicy.title)
        }
    }

    private var reviewRules: some View {
        reviewCard("Regler og poeng", symbol: "slider.horizontal.3") {
            reviewRow("Treningsmiljø", competitionSettings.environment.title)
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
            reviewRow("Registrering", competitionSettings.race.recordingDevice.title)
            if !competitionSettings.race.equipmentRules.isEmpty {
                reviewRow("Utstyr", competitionSettings.race.equipmentRules)
            }
            reviewRow("Frivillig liveposisjon", competitionSettings.race.allowOptInLiveLocation ? "Tillatt" : "Av")
            reviewRow("Publisering i feed", competitionSettings.allowFeedPost ? "Tillatt etter avslutning" : "Av")
            if competitionSettings.race.discipline == .workout {
                reviewRow("Poeng", competitionSettings.race.scoringSummary)
                reviewRow("Resultatgodkjenning", ATHLTHTournamentCadence.window(competitionSettings.race.reviewHours ?? 48))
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
        reviewCard("Tilleggsavtaler", symbol: "checkmark.shield") {
            let terms = competitionSettings.agreement
            if !terms.allowed.isEmpty { reviewRow("Tillatt", terms.allowed) }
            if !terms.prohibited.isEmpty { reviewRow("Ikke tillatt", terms.prohibited) }
            if !terms.firstPrize.isEmpty { reviewRow("Premie – 1. plass", terms.firstPrize) }
            if !terms.secondPrize.isEmpty { reviewRow("Premie – 2. plass", terms.secondPrize) }
            if !terms.thirdPrize.isEmpty { reviewRow("Premie – 3. plass", terms.thirdPrize) }
            if !terms.loserConsequence.isEmpty { reviewRow("Avtale etter konkurransen", terms.loserConsequence) }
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
            errorMessage = "Kunne ikke hente klubbens sesonger."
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
            errorMessage = "Kunne ikke hente klubbens medlemmer."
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
                          ? (draft.competitionSettings.race.duelMode == true ? "DUELL" : "ENKELTKONKURRANSE") : draft.format.title.uppercased()) +
                          " · UTKAST")
                        .font(.caption2.weight(.semibold))
                        .tracking(2.2)
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                    Text(draft.title)
                        .font(.system(size: 31, weight: .regular, design: .serif))
                        .foregroundStyle(ATHLTHArenaV3Style.ink)
                    Text("\(draft.participants.count) deltakere")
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
                        Text(publishing ? "Publiserer…" : "Publiser og inviter")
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
                        Text("Øvelse: " + draft.competitionSettings.race.discipline.title)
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
                    tableView(draft.participants, title: "Ligatabell")
                }
                Text(draft.singleEventMode
                     ? "Etter publisering opprettes én gruppesamtale med invitasjoner. Startsignalet og resultatgodkjenningen håndteres av konkurransen."
                     : "Forhåndsvisningen viser bare kampstrukturen. Ved publisering sendes invitasjoner, men ingen oppgjør eller resultater teller før alle har svart og arrangøren starter.")
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }
            .padding(18)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
        .navigationTitle("Konkurranse")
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
            publishError = "Kunne ikke publisere: " + error.localizedDescription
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
                            Button("Gruppe \(Character(UnicodeScalar(65 + index)!))") {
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
                          title: "Gruppe \(Character(UnicodeScalar(65 + min(selectedGroup, groups.count - 1))!))")
                Text("Topp \(draft.qualifiersPerGroup) fra hver gruppe går videre til sluttspill.")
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
                Text("K").frame(width: 26)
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
            Text("\(ATHLTHTournamentStructure.leagueMatchCount(athletes.count)) kamper planlegges · K = kamper, P = poeng")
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
                            Text(round == totalRounds - 1 ? "Finale" : "Runde \(round + 1)")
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
                                        Text("Vinner kamp \(2 * game + 1)")
                                        Divider()
                                        Text("Vinner kamp \(2 * game + 2)")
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
                                Text("Avtalt stigning (%)").font(.caption.weight(.semibold))
                                TextField("1–20 %", value: $draft.treadmillInclinePercent, format: .number)
                                    .keyboardType(.decimalPad).padding(10)
                                    .background(ATHLTHArenaV3Style.cream, in: RoundedRectangle(cornerRadius: 10))
                            }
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
                            Stepper("Repetisjoner: \(draft.repetitions)", value: $draft.repetitions, in: 1...1_000)
                        }
                        if draft.measure.needsDistance {
                            integerField("Distanse (meter)", value: $draft.distanceMeters)
                        }
                        if draft.measure.needsDuration {
                            integerField("Tid (sekunder)", value: $draft.durationSeconds)
                        }
                        if draft.measure.needsPace {
                            integerField("Pace (sekunder per km)", value: $draft.paceSecondsPerKM)
                        }
                        if draft.measure == .paceEndurance {
                            Stepper("Toleranse: \(draft.paceToleranceSeconds) sek/km", value: $draft.paceToleranceSeconds, in: 1...120)
                        }
                        if draft.measure.needsSpeed {
                            numberField("Hastighet (km/t)", value: $draft.speedKMH)
                            numberField("Toleranse (km/t)", value: $draft.speedToleranceKMH)
                        }
                        if draft.measure == .intervalDistance {
                            Stepper("Antall drag: \(draft.intervals)", value: $draft.intervals, in: 1...100)
                            integerField("Drag (sekunder)", value: $draft.workSeconds)
                            integerField("Pause (sekunder)", value: $draft.restSeconds)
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
                                numberField("Felles vekt (kg)", value: $draft.kilograms)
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
                        Stepper("Antall forsøk: \(draft.attempts)", value: $draft.attempts, in: 1...10)
                        Stepper("Poengvekt: \(draft.pointsWeight)×", value: $draft.pointsWeight, in: 1...5)
                        Text(draft.activity == .strength
                            ? "Beste gyldige forsøk teller. Styrkeresultater registreres manuelt og bygger på tillit."
                            : "Egendefinerte kondisjonsmål kan lagres som utkast, men kan ikke publiseres ennå.")
                            .font(.caption).foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }.padding(15).frame(maxWidth: .infinity, alignment: .leading).background(ATHLTHArenaV3Style.panel())
                }
                .padding(18).frame(maxWidth: 650).frame(maxWidth: .infinity)
            }
            .background(ATHLTHArenaV3Style.cream.ignoresSafeArea())
            .foregroundStyle(ATHLTHArenaV3Style.ink)
            .font(.subheadline)
            .tint(ATHLTHArenaV3Style.gold)
            .navigationTitle("Konkurranseøvelse")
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

