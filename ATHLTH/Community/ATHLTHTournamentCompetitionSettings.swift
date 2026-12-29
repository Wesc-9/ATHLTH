import Foundation

/// Shared safe settings for competition creation and future seasons.
/// Old locally saved drafts decode with conservative defaults.
enum ATHLTHCompetitionUnlock: String, Codable, CaseIterable, Identifiable {
    case interval
    case everyoneFinished = "everyone_finished"
    case allAtStart = "all_at_start"
    var id: String { rawValue }
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if raw == "everyoneFinished" { self = .everyoneFinished; return }
        guard let value = Self(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown competition progression")
        }
        self = value
    }
    var title: String {
        switch self {
        case .interval: return ATHLTHLocalization.choose(english: "After a set interval", norwegian: "Etter valgt tidsrom")
        case .everyoneFinished: return ATHLTHLocalization.choose(english: "When everyone has completed", norwegian: "Når alle har gjennomført")
        case .allAtStart: return ATHLTHLocalization.choose(english: "All exercises available from the start", norwegian: "Alle øvelser tilgjengelig fra start")
        }
    }
}

enum ATHLTHCompetitionIntervalUnit: String, Codable, CaseIterable, Identifiable {
    case minute, hour, day, month
    var id: String { rawValue }
    var title: String {
        switch self {
        case .minute: return ATHLTHLocalization.choose(english: "Minute", norwegian: "Minutt")
        case .hour: return "Time"
        case .day: return ATHLTHLocalization.choose(english: "Day", norwegian: "Dag")
        case .month: return ATHLTHLocalization.choose(english: "Month", norwegian: "Måned")
        }
    }
    /// Calendar months must be evaluated by the server as calendar
    /// intervals, never approximated as a fixed 30-day duration.
    var maximumCount: Int {
        switch self {
        case .minute: return 10_080
        case .hour: return 720
        case .day: return 90
        case .month: return 12
        }
    }
}

enum ATHLTHCompetitionInvitePermission: String, Codable, CaseIterable, Identifiable {
    case admin, participants
    var id: String { rawValue }
    var title: String {
        self == .admin ? ATHLTHLocalization.choose(english: "Organizer only", norwegian: "Kun arrangør") : ATHLTHLocalization.choose(english: "All approved participants", norwegian: "Alle godkjente deltakere")
    }
}

enum ATHLTHCompetitionJoinApproval: String, Codable, CaseIterable, Identifiable {
    case open, participants, admin
    var id: String { rawValue }
    var title: String {
        switch self {
        case .open: return ATHLTHLocalization.choose(english: "Open – no extra approval", norwegian: "Åpen – ingen ekstra godkjenning")
        case .participants: return ATHLTHLocalization.choose(english: "All participants must approve", norwegian: "Alle deltakere må godkjenne")
        case .admin: return ATHLTHLocalization.choose(english: "Only the organizer approves", norwegian: "Kun arrangøren godkjenner")
        }
    }
}

/// Rewards and penalties are a voluntary social agreement, not transfers,
/// obligations or automated punishments. Participants must acknowledge them
/// together with the final competition rules before any workout counts.
struct ATHLTHCompetitionAgreement: Codable, Equatable {
    var allowed: String = ""
    var prohibited: String = ""
    var firstPrize: String = ""
    var secondPrize: String = ""
    var thirdPrize: String = ""
    var loserConsequence: String = ""

    var hasTerms: Bool {
        [allowed, prohibited, firstPrize, secondPrize,
         thirdPrize, loserConsequence].contains {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
    var isValid: Bool {
        [allowed, prohibited, firstPrize, secondPrize,
         thirdPrize, loserConsequence].allSatisfy { $0.count <= 500 }
    }
}

enum ATHLTHCompetitionStartMode: String, Codable, CaseIterable, Identifiable {
    case manual, whenReady = "when_ready", scheduled
    var id: String { rawValue }
    var title: String {
        switch self {
        case .manual: return ATHLTHLocalization.choose(english: "The organizer starts when everyone is ready", norwegian: "Arrangøren starter når alle er klare")
        case .whenReady: return ATHLTHLocalization.choose(english: "Automatically when everyone is ready", norwegian: "Automatisk når alle er klare")
        case .scheduled: return ATHLTHLocalization.choose(english: "At a set date and time", norwegian: "Til valgt dato og klokkeslett")
        }
    }
}

enum ATHLTHCompetitionEnvironment: String, Codable, CaseIterable, Identifiable {
    case any, outdoor, indoor, treadmill, gym
    var id: String { rawValue }
    var title: String {
        switch self {
        case .any: return ATHLTHLocalization.choose(english: "No restriction", norwegian: "Ingen begrensning")
        case .outdoor: return ATHLTHLocalization.choose(english: "Outdoors only", norwegian: "Kun utendørs")
        case .indoor: return ATHLTHLocalization.choose(english: "Indoors only", norwegian: "Kun innendørs")
        case .treadmill: return ATHLTHLocalization.choose(english: "Treadmill only", norwegian: "Kun tredemølle")
        case .gym: return ATHLTHLocalization.choose(english: "Gym only", norwegian: "Kun treningssenter")
        }
    }

    var detail: String {
        switch self {
        case .any: return ATHLTHLocalization.choose(english: "All training environments are allowed. Indoor and outdoor workouts can have different measurement accuracy.", norwegian: "Alle treningsmiljøer er tillatt. Inne- og uteøkter kan ha ulik målenøyaktighet.")
        case .outdoor: return ATHLTHLocalization.choose(english: "Outdoor activity with GPS where relevant. A recorded outdoor type alone is not GPS proof.", norwegian: "Utendørsaktivitet med GPS der det er relevant. Registrert utendørstype alene er ikke GPS-bevis.")
        case .indoor: return ATHLTHLocalization.choose(english: "Indoor activity with no GPS requirement. The measurement is based on the original workout and available sensors.", norwegian: "Innendørsaktivitet uten krav til GPS. Målingen baseres på den opprinnelige økten og tilgjengelige sensorer.")
        case .treadmill: return ATHLTHLocalization.choose(english: "Use indoor run or walk mode on a treadmill. Speed, distance, time and incline replace the GPS route; manually entered values must not be called sensor measurements.", norwegian: "Bruk innendørs løpe- eller gåmodus på tredemølle. Hastighet, distanse, tid og stigning erstatter GPS-rute; manuelt angitte verdier må ikke kalles sensormålinger.")
        case .gym: return ATHLTHLocalization.choose(english: "Gym requires confirmation of the place. A strength workout alone does not prove it was done at a gym.", norwegian: "Treningssenter krever bekreftelse av sted. En styrkeøkt alene beviser ikke at den er utført på et treningssenter.")
        }
    }

    /// The current server competition RPC only accepts these three values.
    var canPublish: Bool { self == .any || self == .outdoor || self == .gym }

    func supports(_ activities: Set<ATHLTHTournamentActivity>) -> Bool {
        !activities.isEmpty && activities.allSatisfy { activity in
            switch self {
            case .any, .outdoor: return true
            case .indoor, .gym: return activity != .hiking
            case .treadmill: return activity == .running || activity == .walking
            }
        }
    }

    /// A child can narrow a parent, never relax it or contradict it.
    func permits(_ child: Self) -> Bool {
        if self == .any || self == child { return true }
        return self == .indoor && (child == .treadmill || child == .gym)
    }

    /// Keep the existing server contract in addition to local compatibility.
    func canPublish(for activities: Set<ATHLTHTournamentActivity>) -> Bool {
        guard canPublish, supports(activities) else { return false }
        switch self {
        case .outdoor: return activities.contains(.running) || activities.contains(.walking) || activities.contains(.hiking)
        case .gym: return activities.contains(.strength)
        default: return true
        }
    }

    func supports(_ race: ATHLTHCompetitionRaceRules) -> Bool {
        if self == .indoor || self == .treadmill || self == .gym {
            if race.discipline == .laps && race.lapVerification == .gps { return false }
            if race.discipline == .sprint && race.sprintTarget == .route { return false }
            if self == .treadmill && race.discipline == .laps { return false }
            if race.allowOptInLiveLocation { return false }
        }
        return true
    }
}

enum ATHLTHCompetitionUnansweredPolicy: String, Codable, CaseIterable, Identifiable {
    case cancel, `continue`, replace
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cancel: return ATHLTHLocalization.choose(english: "Call off when the reply deadline passes", norwegian: "Avlys når svarfristen utløper")
        case .continue: return ATHLTHLocalization.choose(english: "Start without those who have not accepted", norwegian: "Start uten dem som ikke har godtatt")
        case .replace: return ATHLTHLocalization.choose(english: "Allow more time to find a replacement", norwegian: "Gi mer tid til å finne en erstatter")
        }
    }
}

enum ATHLTHCompetitionWarmupScope: String, CaseIterable, Identifiable {
    case none, personal, shared
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: ATHLTHLocalization.choose(english: "None", norwegian: "Ingen")
        case .personal: ATHLTHLocalization.choose(english: "Just for me", norwegian: "Bare for meg")
        case .shared: ATHLTHLocalization.choose(english: "For everyone", norwegian: "For alle")
        }
    }
}

struct ATHLTHTournamentCompetitionSettings: Codable, Equatable {
    /// Draft preference; the public competition payload contains only race.sharedWarmup.
    var personalWarmup: ATHLTHCompetitionWarmupPlan? = nil
    var warmupScope: ATHLTHCompetitionWarmupScope {
        if race.sharedWarmup != nil { return .shared }
        return personalWarmup == nil ? .none : .personal
    }
    var warmupPlan: ATHLTHCompetitionWarmupPlan? { race.sharedWarmup ?? personalWarmup }
    mutating func setWarmup(_ scope: ATHLTHCompetitionWarmupScope, plan: ATHLTHCompetitionWarmupPlan) {
        personalWarmup = scope == .personal ? plan : nil
        race.sharedWarmup = scope == .shared ? plan : nil
    }

    var startsAt: Date? = nil
    var endsAt: Date? = nil
    var startMode: ATHLTHCompetitionStartMode = .manual
    var environment: ATHLTHCompetitionEnvironment = .any
    /// Stable keys are activity raw values and library/template UUIDs.
    /// Absence means inherit; explicit `any` cannot relax a restricted parent.
    var activityEnvironments: [String: ATHLTHCompetitionEnvironment] = [:]
    var exerciseEnvironments: [UUID: ATHLTHCompetitionEnvironment] = [:]

    func effectiveEnvironment(activity: ATHLTHTournamentActivity, exerciseID: UUID? = nil) -> ATHLTHCompetitionEnvironment {
        if let exerciseID, let specific = exerciseEnvironments[exerciseID] { return specific }
        return activityEnvironments[activity.rawValue] ?? environment
    }

    func allowedEnvironments(activity: ATHLTHTournamentActivity, exerciseID: UUID? = nil) -> [ATHLTHCompetitionEnvironment] {
        let parent = exerciseID == nil ? environment : effectiveEnvironment(activity: activity)
        return ATHLTHCompetitionEnvironment.allCases.filter {
            parent.permits($0) && $0.supports(Set([activity])) && $0.supports(race)
        }
    }

    /// Published competitions include the library IDs of manual measures in
    /// selectedExerciseIDs. The editor stores those measures separately.
    mutating func normalizeEditorSelections() {
        let customIDs = Set(race.plannedMeasures.compactMap(\.libraryID))
        if selectedExerciseIDs != nil || !coachExerciseIDs.isEmpty || !customIDs.isEmpty {
            var seen = customIDs
            selectedExerciseIDs = ((selectedExerciseIDs ?? []) + coachExerciseIDs)
                .filter { seen.insert($0).inserted }
        }
        coachExerciseIDs = []
    }

    var editorExerciseIDs: Set<UUID> {
        Set(selectedExerciseIDs ?? []).union(race.plannedMeasures.compactMap(\.libraryID))
    }

    /// Never silently ignore stale overrides, unknown activities or an
    /// exercise whose real catalog activity has not yet been resolved.
    func environmentsValid(activities: Set<ATHLTHTournamentActivity>,
                           exerciseActivities: [UUID: ATHLTHTournamentActivity]) -> Bool {
        guard environment.supports(activities), environment.supports(race),
              activityEnvironments.allSatisfy({ key, value in
                  guard let activity = ATHLTHTournamentActivity(rawValue: key), activities.contains(activity) else { return false }
                  return allowedEnvironments(activity: activity).contains(value)
              }) else { return false }
        let selected = editorExerciseIDs
        return exerciseEnvironments.allSatisfy { id, value in
            guard selected.contains(id), let activity = exerciseActivities[id] ??
                race.plannedMeasures.first(where: { $0.libraryID == id })?.activity,
                  activities.contains(activity) else { return false }
            return allowedEnvironments(activity: activity, exerciseID: id).contains(value)
        }
    }

    /// Identical overrides can be removed without weakening requirements.
    /// Distinct rules remain blocked until the server validates them.
    func environmentsCanPublish(activities: Set<ATHLTHTournamentActivity>) -> Bool {
        environment.canPublish(for: activities) &&
        activityEnvironments.allSatisfy { key, value in
            ATHLTHTournamentActivity(rawValue: key).map { activities.contains($0) } == true && value == environment
        } &&
        exerciseEnvironments.allSatisfy { editorExerciseIDs.contains($0.key) && $0.value == environment }
    }

    mutating func removeRedundantEnvironmentOverrides(activities: Set<ATHLTHTournamentActivity>) {
        guard environmentsCanPublish(activities: activities) else { return }
        activityEnvironments.removeAll()
        exerciseEnvironments.removeAll()
    }

    // Preserve the server's existing meeting_place contract. The optional
    // split fields retain editable address and instructions in local drafts.
    var meetingPlace: String = ""
    var meetingAddress: String? = nil
    var meetingDescription: String? = nil

    var hasMeetingPoint: Bool {
        !meetingPlace.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            (meetingLat != nil && meetingLon != nil)
    }

    var meetingDisplayAddress: String {
        let address = (meetingAddress ?? meetingPlace).trimmingCharacters(in: .whitespacesAndNewlines)
        // The stored placeholder is Norwegian; show it in the app language.
        return address.isEmpty ? ATHLTHMapPointPlaceholder.text : ATHLTHMapPointPlaceholder.localized(address)
    }

    var meetingDisplayDescription: String? {
        let value = (meetingDescription ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    static func combinedMeetingPlace(address: String, description: String) -> String {
        [address, description].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    mutating func setMeetingPoint(address: String, description: String,
                                  latitude: Double?, longitude: Double?) {
        meetingAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        meetingDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        meetingPlace = Self.combinedMeetingPlace(address: address, description: description)
        meetingLat = latitude
        meetingLon = longitude
    }
    var meetingLat: Double? = nil
    var meetingLon: Double? = nil
    var coachExerciseIDs: [UUID] = []
    var selectedExerciseIDs: [UUID]? = nil
    var race: ATHLTHCompetitionRaceRules = .init()
    var invitationDays: Int = 3
    var unansweredPolicy: ATHLTHCompetitionUnansweredPolicy = .cancel
    var allowFeedPost: Bool = true
    var unlock: ATHLTHCompetitionUnlock = .interval
    var every: Int = 7
    var unit: ATHLTHCompetitionIntervalUnit = .day
    var completionHours: Int = 48
    var invitationPermission: ATHLTHCompetitionInvitePermission = .admin
    var joinApproval: ATHLTHCompetitionJoinApproval = .admin
    var agreement: ATHLTHCompetitionAgreement = .init()

    var validationIssue: String? {
        let now = Date()
        if startMode == .scheduled && startsAt == nil { return ATHLTHLocalization.choose(english: "Choose a start date and time.", norwegian: "Velg dato og klokkeslett for start.") }
        if let start = startsAt, !(start >= now.addingTimeInterval(-120) && start <= now.addingTimeInterval(366 * 86_400)) {
            return ATHLTHLocalization.choose(english: "The start time has passed or is too far ahead. Choose a new start time.", norwegian: "Starttidspunktet er utløpt eller ligger for langt frem. Velg ny starttid.")
        }
        if let end = endsAt, !(end > max(now, startsAt ?? now) && end <= now.addingTimeInterval(366 * 86_400)) {
            return ATHLTHLocalization.choose(english: "Choose a valid end deadline after the start.", norwegian: "Velg en gyldig sluttfrist etter start.")
        }
        if meetingPlace.count > 240 || !((meetingLat == nil && meetingLon == nil) ||
            (meetingLat.map { (-90...90).contains($0) } == true && meetingLon.map { (-180...180).contains($0) } == true)) { return ATHLTHLocalization.choose(english: "Check the meeting place.", norwegian: "Kontroller møtestedet.") }
        if personalWarmup?.isValid == false || (personalWarmup != nil && race.sharedWarmup != nil) {
            return ATHLTHLocalization.choose(english: "Check the warm-up workout.", norwegian: "Kontroller oppvarmingsøkten.")
        }
        if !race.isValid { return ATHLTHLocalization.choose(english: "Check the result target, load, duration and number of attempts.", norwegian: "Kontroller resultatmål, belastning, varighet og antall forsøk.") }
        if !environment.supports(race) { return ATHLTHLocalization.choose(english: "The training environment does not fit the result measurement or live location.", norwegian: "Treningsmiljøet passer ikke med resultatmålingen eller liveposisjon.") }
        if activityEnvironments.count > ATHLTHTournamentActivity.allCases.count || exerciseEnvironments.count > 12 ||
            !Set(exerciseEnvironments.keys).isSubset(of: editorExerciseIDs) { return ATHLTHLocalization.choose(english: "Check the environment requirements for the selected exercises.", norwegian: "Kontroller miljøkrav for valgte øvelser.") }
        if !(1...30).contains(invitationDays) { return ATHLTHLocalization.choose(english: "The reply deadline must be between 1 and 30 days.", norwegian: "Svarfristen må være mellom 1 og 30 dager.") }
        if race.plannedMeasures.count + (selectedExerciseIDs?.count ?? 0) > 12 { return ATHLTHLocalization.choose(english: "Choose at most 12 exercises.", norwegian: "Velg maksimalt 12 øvelser.") }
        if let selectedExerciseIDs, selectedExerciseIDs.isEmpty, race.plannedMeasures.isEmpty { return ATHLTHLocalization.choose(english: "Add at least one competition exercise.", norwegian: "Legg til minst én konkurranseøvelse.") }
        if selectedExerciseIDs.map({ Set($0).count != $0.count || !coachExerciseIDs.isEmpty }) == true { return ATHLTHLocalization.choose(english: "Remove duplicate exercises or choose one exercise source.", norwegian: "Fjern doble øvelser eller velg én øvelseskilde.") }
        if !race.plannedMeasures.isEmpty && (race.discipline != .workout || !coachExerciseIDs.isEmpty) { return ATHLTHLocalization.choose(english: "Custom exercises require a fixed workout.", norwegian: "Tilpassede øvelser krever en fast treningsøkt.") }
        if coachExerciseIDs.count > 12 || Set(coachExerciseIDs).count != coachExerciseIDs.count { return ATHLTHLocalization.choose(english: "Check the Coach exercises.", norwegian: "Kontroller Coach-øvelsene.") }
        if !(1...unit.maximumCount).contains(every) { return ATHLTHLocalization.choose(english: "Choose a valid interval between the exercises.", norwegian: "Velg et gyldig intervall mellom øvelsene.") }
        if !ATHLTHTournamentCadence.completionHours.contains(completionHours) { return ATHLTHLocalization.choose(english: "Choose a valid completion deadline.", norwegian: "Velg gyldig gjennomføringsfrist.") }
        if !agreement.isValid { return ATHLTHLocalization.choose(english: "Check the length of the competition agreement.", norwegian: "Kontroller lengden på konkurranseavtalen.") }
        return nil
    }

    var isValid: Bool { validationIssue == nil }

    // Existing locally stored drafts predate the new start/venue rules.
    // Decode missing fields to safe defaults instead of discarding a draft.
    init() {}
    private enum CodingKeys: String, CodingKey {
        case startsAt, endsAt, startMode, environment, activityEnvironments, exerciseEnvironments, meetingPlace, meetingAddress, meetingDescription, meetingLat,
             meetingLon, coachExerciseIDs, selectedExerciseIDs, race, invitationDays, unansweredPolicy,
             allowFeedPost, unlock, every, unit, completionHours,
             invitationPermission, joinApproval, agreement, personalWarmup
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        personalWarmup = try c.decodeIfPresent(ATHLTHCompetitionWarmupPlan.self, forKey: .personalWarmup)
        startsAt = try c.decodeIfPresent(Date.self, forKey: .startsAt)
        endsAt = try c.decodeIfPresent(Date.self, forKey: .endsAt)
        startMode = try c.decodeIfPresent(ATHLTHCompetitionStartMode.self,
                                          forKey: .startMode) ?? .manual
        environment = try c.decodeIfPresent(ATHLTHCompetitionEnvironment.self,
                                            forKey: .environment) ?? .any
        activityEnvironments = try c.decodeIfPresent([String: ATHLTHCompetitionEnvironment].self, forKey: .activityEnvironments) ?? [:]
        exerciseEnvironments = try c.decodeIfPresent([UUID: ATHLTHCompetitionEnvironment].self, forKey: .exerciseEnvironments) ?? [:]
        meetingPlace = try c.decodeIfPresent(String.self,
                                             forKey: .meetingPlace) ?? ""
        meetingAddress = try c.decodeIfPresent(String.self, forKey: .meetingAddress)
        meetingDescription = try c.decodeIfPresent(String.self, forKey: .meetingDescription)
        meetingLat = try c.decodeIfPresent(Double.self, forKey: .meetingLat)
        meetingLon = try c.decodeIfPresent(Double.self, forKey: .meetingLon)
        coachExerciseIDs = try c.decodeIfPresent([UUID].self,
                                                  forKey: .coachExerciseIDs) ?? []
        selectedExerciseIDs = try c.decodeIfPresent([UUID].self, forKey: .selectedExerciseIDs)
        race = try c.decodeIfPresent(ATHLTHCompetitionRaceRules.self,
                                     forKey: .race) ?? .init()
        invitationDays = try c.decodeIfPresent(Int.self,
                            forKey: .invitationDays) ?? 3
        unansweredPolicy = try c.decodeIfPresent(
            ATHLTHCompetitionUnansweredPolicy.self,
            forKey: .unansweredPolicy) ?? .cancel
        allowFeedPost = try c.decodeIfPresent(Bool.self,
                        forKey: .allowFeedPost) ?? true
        unlock = try c.decodeIfPresent(ATHLTHCompetitionUnlock.self,
                                       forKey: .unlock) ?? .interval
        every = try c.decodeIfPresent(Int.self, forKey: .every) ?? 7
        unit = try c.decodeIfPresent(ATHLTHCompetitionIntervalUnit.self,
                                     forKey: .unit) ?? .day
        completionHours = try c.decodeIfPresent(Int.self,
                             forKey: .completionHours) ?? 48
        invitationPermission = try c.decodeIfPresent(
            ATHLTHCompetitionInvitePermission.self,
            forKey: .invitationPermission) ?? .admin
        joinApproval = try c.decodeIfPresent(
            ATHLTHCompetitionJoinApproval.self, forKey: .joinApproval) ?? .admin
        agreement = try c.decodeIfPresent(
            ATHLTHCompetitionAgreement.self, forKey: .agreement) ?? .init()
    }
}

/// A map point without an address is saved with a placeholder name. Another
/// athlete may read it in the other language, so translate it when shown.
enum ATHLTHMapPointPlaceholder {
    private static let norwegian = "Valgt punkt på kart"
    private static let english = "Selected point on map"

    static var text: String { ATHLTHLocalization.choose(english: english, norwegian: norwegian) }

    static func localized(_ place: String) -> String {
        place.replacingOccurrences(of: norwegian, with: text)
            .replacingOccurrences(of: english, with: text)
    }
}

extension ATHLTHTournamentCompetitionSettings {
    /// Every format is set up as a list of exercises. A draft made when one
    /// sprint, distance or time was the whole competition gets a list, and
    /// what it had chosen is returned so that it can become the first exercise.
    mutating func useExerciseList(activities: Set<ATHLTHTournamentActivity>) -> ATHLTHCompetitionCardioTarget? {
        guard race.discipline != .workout else { return nil }
        let old = race
        race.discipline = .workout
        selectedExerciseIDs = []
        coachExerciseIDs = []
        let activity: ATHLTHTournamentActivity = activities == [.walking] ? .walking : .running
        let target: ATHLTHCompetitionCardioTarget?
        switch old.discipline {
        case .distance:
            target = .init(activity: activity, treadmill: false, metric: .distance, value: old.targetDistanceMeters)
        case .duration:
            target = .init(activity: activity, treadmill: false, metric: .duration, value: old.targetDurationSeconds)
        case .sprint:
            switch old.sprintTarget {
            case .distance:
                target = .init(activity: .running, treadmill: false, metric: .distance, value: old.targetDistanceMeters)
            case .duration:
                target = .init(activity: .running, treadmill: false, metric: .duration, value: old.targetDurationSeconds)
            case .route:
                target = nil
            }
        case .laps, .workout:
            target = nil
        }
        guard let target, target.isValid else { return nil }
        return target
    }
}
