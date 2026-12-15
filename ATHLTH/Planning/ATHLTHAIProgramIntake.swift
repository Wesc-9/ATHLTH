import Foundation

/// Explicit answers collected before ATHLTH Coach may generate a standalone plan.
/// Empty values are intentional: Coach must not choose goals, experience, schedule,
/// equipment or injury restrictions on the athlete's behalf.
struct ATHLTHAIProgramIntake: Equatable {
    enum Experience: String, CaseIterable, Identifiable {
        case beginner
        case regular
        case experienced

        var id: String { rawValue }

        var title: String {
            switch self {
            case .beginner:
                ATHLTHLocalization.choose(english: "Beginner", norwegian: "Nybegynner")
            case .regular:
                ATHLTHLocalization.choose(english: "Regular", norwegian: "Normal")
            case .experienced:
                ATHLTHLocalization.choose(english: "Experienced", norwegian: "Erfaren")
            }
        }
    }

    enum Outcome: String, CaseIterable, Identifiable {
        case stronger
        case betterFitness
        case buildMuscle
        case endurance
        case weightManagement
        case mobility
        case wellbeing

        var id: String { rawValue }

        var title: String {
            switch self {
            case .stronger:
                ATHLTHLocalization.choose(english: "Reach a weight in an exercise",
                    norwegian: "Nå en vekt i en øvelse")
            case .betterFitness:
                ATHLTHLocalization.choose(english: "Better fitness", norwegian: "Bedre form")
            case .buildMuscle:
                ATHLTHLocalization.choose(english: "Build muscle", norwegian: "Bygge muskler")
            case .endurance:
                ATHLTHLocalization.choose(english: "More endurance", norwegian: "Bedre utholdenhet")
            case .weightManagement:
                ATHLTHLocalization.choose(english: "Weight management", norwegian: "Vektkontroll")
            case .mobility:
                ATHLTHLocalization.choose(english: "More mobility", norwegian: "Bedre bevegelighet")
            case .wellbeing:
                ATHLTHLocalization.choose(english: "Feel better", norwegian: "Få mer overskudd")
            }
        }
    }

    enum Location: String, CaseIterable, Identifiable {
        case gym
        case home
        case outdoors

        var id: String { rawValue }

        var title: String {
            switch self {
            case .gym:
                ATHLTHLocalization.choose(english: "Gym", norwegian: "Treningssenter")
            case .home:
                ATHLTHLocalization.choose(english: "Home", norwegian: "Hjemme")
            case .outdoors:
                ATHLTHLocalization.choose(english: "Outdoors", norwegian: "Utendørs")
            }
        }
    }

    enum InjuryStatus: String, CaseIterable, Identifiable {
        case none
        case considerations

        var id: String { rawValue }

        var title: String {
            switch self {
            case .none:
                ATHLTHLocalization.choose(
                    english: "No injuries or limitations",
                    norwegian: "Ingen skader eller begrensninger"
                )
            case .considerations:
                ATHLTHLocalization.choose(
                    english: "I have an injury or limitation",
                    norwegian: "Jeg har en skade eller begrensning"
                )
            }
        }
    }

    enum InjurySeverity: String, CaseIterable, Identifiable {
        case mild
        case moderate
        case severe

        var id: String { rawValue }

        var title: String {
            switch self {
            case .mild:
                ATHLTHLocalization.choose(english: "Mild", norwegian: "Lett")
            case .moderate:
                ATHLTHLocalization.choose(english: "Moderate", norwegian: "Moderat")
            case .severe:
                ATHLTHLocalization.choose(english: "Severe / very painful", norwegian: "Alvorlig / svært vondt")
            }
        }
    }

    enum InjuryRestriction: String, CaseIterable, Identifiable {
        case adapt
        case avoidAffectedArea
        case avoidLowerBody

        var id: String { rawValue }

        var title: String {
            switch self {
            case .adapt:
                ATHLTHLocalization.choose(
                    english: "Adapt exercises and load",
                    norwegian: "Tilpass øvelser og belastning"
                )
            case .avoidAffectedArea:
                ATHLTHLocalization.choose(
                    english: "Do not load the affected area",
                    norwegian: "Ikke belast det skadde området"
                )
            case .avoidLowerBody:
                ATHLTHLocalization.choose(
                    english: "No lower-body training",
                    norwegian: "Ingen trening av underkropp"
                )
            }
        }
    }

    enum InjuryCondition: String, CaseIterable, Identifiable {
        case trainLightly
        case someLimitations
        case avoidLoading

        var id: String { rawValue }

        var title: String {
            switch self {
            case .trainLightly:
                ATHLTHLocalization.choose(
                    english: "Can train lightly", norwegian: "Kan trene lett"
                )
            case .someLimitations:
                ATHLTHLocalization.choose(
                    english: "Some limitations", norwegian: "Noen begrensninger"
                )
            case .avoidLoading:
                ATHLTHLocalization.choose(
                    english: "Do not train affected area",
                    norwegian: "Ikke tren området"
                )
            }
        }

        var severity: InjurySeverity {
            switch self {
            case .trainLightly: .mild
            case .someLimitations: .moderate
            case .avoidLoading: .severe
            }
        }

        var instruction: String {
            switch self {
            case .trainLightly:
                "Only gentle, low-load movements if they do not increase symptoms."
            case .someLimitations:
                "Adapt exercises, intensity and loading. Avoid aggravating movements."
            case .avoidLoading:
                "Do not prescribe loading or exercise involving this affected area."
            }
        }
    }

    struct InjuryEntry: Identifiable, Equatable {
        var id = UUID()
        var area: String?
        var condition: InjuryCondition?
    }

    var trainingTypes: Set<TrainingFocus> = []
    /// Cycling has its own user-facing choice. The legacy TrainingFocus
    /// enum has no cycling case; the request context carries this explicitly.
    var includesCycling = false
    // Explicit shared mode selection. Legacy intake callers can still use
    // trainingTypes and includesCycling without losing their old behavior.
    var modeWeights: [ATHLTHCoachMode: Int] = [:]
    var method: ATHLTHCoachChatWorkoutIntake.Method? = nil

    var hasStrengthSelection: Bool {
        modeWeights.isEmpty ? trainingTypes.contains(.strength) :
            modeWeights[.strength] != nil || modeWeights[.circuit] != nil
    }

    static let singleWorkoutActivityChoices: [ATHLTHCoachMode] = [.walking, .running, .strength]

    /// The single workout has one training location. Home equipment is
    /// scoped to Home and must never restrict a later gym/outdoor recipe.
    mutating func selectSingleWorkoutLocation(_ location: Location) {
        locations = locations.contains(location) ? [] : [location]
        if !locations.contains(.home) { equipment.removeAll() }
        otherEquipment = ""
        outdoorSharePercent = nil
    }

    mutating func selectMode(_ mode: ATHLTHCoachMode, singleWorkout: Bool) {
        if singleWorkout {
            modeWeights = modeWeights[mode] != nil ? [:] : [mode: 100]
        } else {
            modeWeights = ATHLTHCoachModeAllocation.toggle(mode, in: modeWeights)
        }
        trainingTypes = Set(modeWeights.keys.compactMap { mode -> TrainingFocus? in
            switch mode {
            case .strength, .circuit: return .strength
            case .running: return .running
            case .walking: return .walking
            default: return nil
            }
        })
        includesCycling = modeWeights[.cycling] != nil
        if !hasStrengthSelection {
            muscleGroups.removeAll()
            method = nil
        }
    }

    var sharedModeWeights: [ATHLTHCoachMode: Int] {
        if !modeWeights.isEmpty { return ATHLTHCoachModeAllocation.normalized(modeWeights) }
        var legacy: [ATHLTHCoachMode: Int] = [:]
        if trainingTypes.contains(.strength) { legacy[.strength] = 1 }
        if trainingTypes.contains(.running) { legacy[.running] = 1 }
        if trainingTypes.contains(.walking) { legacy[.walking] = 1 }
        if includesCycling { legacy[.cycling] = 1 }
        return ATHLTHCoachModeAllocation.normalized(legacy)
    }

    var sharedSessionFocus: ATHLTHCoachSessionFocus {
        guard sharedModeWeights.count == 1 else { return .automatic }
        if sharedModeWeights[.running] != nil { return .running }
        if sharedModeWeights[.walking] != nil { return .walking }
        if hasStrengthSelection {
            if muscleGroups.contains("Full body") { return .fullBody }
            if muscleGroups.count == 1, let muscle = muscleGroups.first {
                switch muscle {
                case "Legs": return .lowerBody
                case "Glutes": return .glutes
                case "Chest": return .chest
                case "Back": return .back
                case "Shoulders": return .shoulders
                case "Arms": return .arms
                case "Core": return .core
                default: break
                }
            }
            return .strength
        }
        return .automatic
    }
    var outcomes: Set<Outcome> = []
    /// Only relevant when the athlete explicitly chooses a lift target.
    var targetExerciseName = ""
    var targetLiftKilograms: Int?
    var muscleGroups: Set<String> = []
    // A specific muscle selection is a goal, not permission to fill the
    // remaining training time with unrelated work.
    var includesComplementaryTraining = false

    var experience: Experience?
    var durationWeeks: Int?
    var sessionsPerWeek: Int?
    var coachChoosesFrequency = false
    var availableDays: Set<Int> = []
    var sessionDurationMinutes: Int?
    var coachChoosesDuration = false
    /// On by default: plan weeks should progress and vary, not repeat the
    /// same workouts verbatim. The athlete can disable this before generation.
    var varyWeeks = true
    var locations: Set<Location> = []
    /// Required only when both gym and outdoor training are selected.
    /// Nil means the athlete has not chosen a balance yet.
    var outdoorSharePercent: Int?
    var equipment: Set<String> = []
    /// Explicit exclusions win over availability. When neither set is
    /// populated, Coach may assume standard equipment is accessible.
    var unavailableEquipment: Set<String> = []
    var otherEquipment = ""
    var injuryStatus: InjuryStatus?
    /// Each injury independently identifies a body area and limitation.
    var injuries: [InjuryEntry] = []
    /// Compatibility for legacy and older callers; new intake uses injuries.
    var injuryAreas: Set<String> = []
    var injurySeverity: InjurySeverity?
    var injuryRestriction: InjuryRestriction?
    var injuryNotes = ""
    /// Exact exercise names/movements the athlete must never be prescribed.
    /// One name per line, comma or semicolon; this is always enforced locally.
    var excludedMovements = ""
    var healthSharingAuthorized = false

    mutating func restrictToSingleWorkout(on date: Date, calendar: Calendar = .current) {
        durationWeeks = 1
        sessionsPerWeek = 1
        coachChoosesFrequency = false
        availableDays = [ATHLTHTrainingPlanSchedule.calendarWeekdayIndex(
            forRelativeDayIndex: 1, planStart: date, calendar: calendar)]
        varyWeeks = false
    }

    var resolvedTrainingFocus: TrainingFocus? {
        if !modeWeights.isEmpty {
            if modeWeights.count > 1 { return .hybrid }
            if hasStrengthSelection { return .strength }
            if modeWeights[.running] != nil { return .running }
            if modeWeights[.walking] != nil { return .walking }
            return .generalFitness
        }
        if trainingTypes.contains(.running) && trainingTypes.contains(.strength) {
            return .hybrid
        }
        return TrainingFocus.allCases.first { trainingTypes.contains($0) } ??
            (includesCycling ? .generalFitness : nil)
    }

    var validationIssues: [String] {
        var issues: [String] = []
        if modeWeights.isEmpty && trainingTypes.isEmpty && !includesCycling {
            issues.append("trainingTypes")
        }
        if outcomes.isEmpty { issues.append("outcomes") }
        if outcomes.contains(.stronger) {
            if targetExerciseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                issues.append("targetExerciseName")
            }
            if targetLiftKilograms == nil || !(1...600).contains(targetLiftKilograms ?? 0) {
                issues.append("targetLiftKilograms")
            }
        }
        if hasStrengthSelection && muscleGroups.isEmpty {
            issues.append("muscleGroups")
        }
        if experience == nil { issues.append("experience") }
        if durationWeeks == nil || !(1...52).contains(durationWeeks ?? 0) {
            issues.append("durationWeeks")
        }
        if sessionsPerWeek == nil && !coachChoosesFrequency {
            issues.append("sessionsPerWeek")
        }
        if availableDays.isEmpty { issues.append("availableDays") }
        if let sessionsPerWeek, availableDays.count < sessionsPerWeek {
            issues.append("availableDayCount")
        }
        if !coachChoosesDuration &&
           (sessionDurationMinutes == nil ||
            !(10...180).contains(sessionDurationMinutes ?? 0)) {
            issues.append("sessionDurationMinutes")
        }
        if locations.isEmpty { issues.append("locations") }
        // Both equipment lists are optional. Nothing chosen means that
        // Coach assumes standard equipment is available, not bodyweight only.
        // Exclusions can narrow that assumption independently.
        if locations.contains(.gym) && locations.contains(.outdoors) &&
            outdoorSharePercent == nil {
            issues.append("locationBalance")
        }
        // Unanswered injury questions are optional and must not be treated
        // as either an explicit declaration of no injury or permission
        // to share private health information.
        if injuryStatus == .considerations {
            // An accidentally added but completely untouched row is not a
            // disclosure of an injury and must never block plan creation.
            let touchedRows = injuries.filter {
                $0.area != nil || $0.condition != nil
            }
            if touchedRows.contains(where: {
                $0.area == nil || $0.condition == nil
            }) {
                issues.append("injuryEntries")
            } else if touchedRows.isEmpty && injuries.isEmpty &&
                      healthSharingAuthorized && !injuryAreas.isEmpty {
                // Legacy clients store a single shared injury restriction.
                if injurySeverity == nil { issues.append("injurySeverity") }
                if injuryRestriction == nil { issues.append("injuryRestriction") }
            }
        }
        return issues
    }

    var isComplete: Bool {
        validationIssues.isEmpty
    }

    var excludedExerciseNames: [String] {
        let candidates = excludedMovements
            .components(separatedBy: CharacterSet(charactersIn: "\n,;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 }
        return Array(Set(candidates)).sorted().prefix(40).map { String($0.prefix(100)) }
    }

    /// A blocked lower-body region must not produce leg workouts even when
    /// the rest of the generated plan looks plausible.
    var avoidLowerBodyTraining: Bool {
        let lowerBodyAreas: Set<String> = ["Knees", "Feet / ankles", "Hips"]
        return injuries.contains {
            $0.area.map(lowerBodyAreas.contains) == true &&
            $0.condition == .avoidLoading
        } || (injuries.isEmpty && injuryRestriction == .avoidLowerBody)
    }

    /// Explicitly consented data only; pass separately from generic notes
    /// so request truncation can never silently remove safety restrictions.
    var sharedInjurySafetyNotes: String? {
        guard injuryStatus == .considerations, healthSharingAuthorized else { return nil }
        let hasLegacySelection = !injuryAreas.isEmpty
        let hasDescription = !injuryNotes.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty || !excludedExerciseNames.isEmpty
        let hasCompletedEntry = injuries.contains {
            $0.area != nil && $0.condition != nil
        }
        guard hasLegacySelection || hasDescription || hasCompletedEntry else {
            return nil
        }
        let detailedEntries = injuries.compactMap { injury -> String? in
            guard let area = injury.area, let condition = injury.condition else {
                return nil
            }
            return "\(area): \(condition.title). \(condition.instruction)"
        }
        let summary: String
        if !detailedEntries.isEmpty {
            summary = detailedEntries.joined(separator: "\n")
        } else {
            summary = """
            Affected areas: \(injuryAreas.sorted().joined(separator: ", ")).
            Severity: \(injurySeverity?.title ?? "Not specified").
            Mandatory restriction: \(injuryRestriction?.title ?? "Not specified").
            """
        }
        return """
        Athlete-provided injuries / training limitations (use only for exercise avoidance):
        \(summary)
        Athlete description: \(String(injuryNotes.prefix(1_200))).
        Exercises or movements that must NOT be prescribed: \(excludedExerciseNames.joined(separator: "; ")).
        Do not include exercises, variations or intensity that violate these restrictions.
        If the restriction cannot be honored safely, provide a rest/recovery option
        instead and explain that a qualified professional should be consulted.
        This is training guidance, not a diagnosis or medical clearance.
        """
    }

    var coachContext: String {
        let legacyTypes = (trainingTypes.map(\.title) +
            (includesCycling ? [
                ATHLTHLocalization.choose(english: "Cycling", norwegian: "Sykling")
            ] : [])).sorted().joined(separator: ", ")
        let types = modeWeights.isEmpty ? legacyTypes : ATHLTHCoachMode.allCases.compactMap { mode in
            modeWeights[mode].map { "\(mode.title) \($0)%" }
        }.joined(separator: ", ")
        let outcomeText = outcomes.map(\.title).sorted().joined(separator: ", ")
        let muscles = muscleGroups.sorted().joined(separator: ", ")
        let locationText = locations.map(\.title).sorted().joined(separator: ", ")
        let equipmentText = equipment.sorted().joined(separator: ", ")
        let excludedEquipmentText = unavailableEquipment.sorted().joined(separator: ", ")
        let equipmentRule: String
        if equipment.isEmpty {
            equipmentRule = "Assume all standard equipment is available except explicitly excluded equipment."
        } else {
            equipmentRule = "Use only explicitly available equipment, and never excluded equipment."
        }
        let locationBalance: String
        if locations.contains(.gym) && locations.contains(.outdoors),
           let outdoorSharePercent {
            locationBalance = "\(outdoorSharePercent)% outdoors / \(100 - outdoorSharePercent)% gym"
        } else {
            locationBalance = "Not applicable"
        }
        let injuryText: String

        if injuryStatus == .considerations, healthSharingAuthorized {
            injuryText = "Injury details and excluded movements are supplied in the separate, explicit-consent safety field. Follow them strictly."
        } else if injuryStatus == .considerations {
            injuryText = """
            The athlete has not authorized sharing the details of their limitations.
            No affected areas, symptoms or notes are shared. Recommend a generic
            conservative low-impact starting point, avoid high-intensity and
            heavy loading, and ask them to consult a qualified professional
            before attempting potentially aggravating exercise. Never infer
            undisclosed injuries or present the plan as individually safe.
            """
        } else if injuryStatus == ATHLTHAIProgramIntake.InjuryStatus.none {
            injuryText = "The athlete explicitly reported no injuries or training limitations."
        } else {
            injuryText = "Injury status was not provided. No inference about injury status or medical safety is permitted."
        }

        return """
        Explicit standalone Coach intake:
        Training types: \(types).
        Desired outcomes: \(outcomeText).
        Specific lift target: \(outcomes.contains(.stronger)
            ? "\(String(targetLiftKilograms ?? 0)) kg in \(targetExerciseName.trimmingCharacters(in: .whitespacesAndNewlines))"
            : "Not selected").
        Strength muscle focus: \(muscles.isEmpty ? "Not applicable" : muscles).
        Experience: \(experience?.title ?? "Not specified").
        Plan duration: \(durationWeeks ?? 0) weeks.
        Requested sessions per week: \(coachChoosesFrequency ? "Coach chooses within available weekdays" : String(sessionsPerWeek ?? 0)).
        Available weekday indexes: \(availableDays.sorted()).
        Approximate session duration: \(coachChoosesDuration ? "Coach chooses 10–180 minutes, appropriate to each workout" : "\(sessionDurationMinutes ?? 0) minutes").
        Training locations: \(locationText).
        Gym/outdoor plan balance: \(locationBalance).
        Available equipment: \(equipmentText.isEmpty ? "Assume standard equipment available" : equipmentText).
        Unavailable equipment (never prescribe): \(excludedEquipmentText.isEmpty ? "No known exclusions" : excludedEquipmentText).
        Equipment rule: \(equipmentRule)
        Other equipment: \(otherEquipment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "None" : String(otherEquipment.prefix(300))).
        Injury and limitation instructions:
        \(injuryText)
        Use only the selected training types and locations. Respect the equipment rule and never use excluded equipment. If training is cycling-focused, include cycling in the actual plan. The linked main goal is optional and must not be invented.
        """
    }
}


/// Defensive post-generation screen. AI instructions are not a guarantee;
/// reject clearly forbidden exercises before preview or persistence. A
/// heuristic does not replace clinical review or justify an "all safe" badge.
enum ATHLTHAIInjurySafetyValidator {
    private static let aliases: [[String]] = [
        ["knebøy", "squat", "squats"],
        ["utfall", "lunge", "lunges"],
        ["markløft", "deadlift", "deadlifts"],
        ["beinpress", "benpress", "leg press"],
        ["løping", "løp", "running", "run", "jogging"],
        ["gange", "gåtur", "gåing", "walking", "walk"],
        ["hopping", "hopp", "jump", "jumping", "jumps"],
        ["sykling", "sykkel", "cycling", "bike", "biking"],
        ["tåhev", "calf raise", "calf raises"],
        ["step up", "step-ups", "step ups"],
        ["burpee", "burpees"]
    ]

    private static func norm(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive],
                     locale: Locale(identifier: "nb_NO"))
            .replacingOccurrences(of: "-", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matches(_ text: String, forbidden: String) -> Bool {
        let normalized = " " + norm(text) + " "
        let blocked = norm(forbidden)
        guard blocked.count >= 2 else { return false }
        let names = aliases.first(where: { group in
            group.contains { norm($0) == blocked }
        }) ?? [blocked]
        return names.contains { alias in
            let phrase = norm(alias)
            guard !phrase.isEmpty else { return false }
            // Treat whole words/phrases, not a substring of an unrelated word.
            return normalized.contains(" " + phrase + " ") ||
                normalized.contains(" " + phrase + "s ") ||
                normalized.contains(" " + phrase + ",") ||
                normalized.contains(" " + phrase + ".")
        }
    }

    static func violations(
        in draft: AIProgramDraft,
        excludedMovements: [String],
        avoidLowerBody: Bool
    ) -> [String] {
        let noLowerBody = [
            "knebøy", "utfall", "markløft", "beinpress", "løping",
            "gåtur", "hopping", "sykling", "tåhev", "step up", "burpee"
        ]
        let blocked = excludedMovements + (avoidLowerBody ? noLowerBody : [])
        guard !blocked.isEmpty else { return [] }

        var rejected = Set<String>()
        for week in draft.weeks {
            for day in week.days {
                for session in day.sessions {
                    let kindWords: String
                    switch session.kind {
                    case "running": kindWords = "running"
                    case "walking": kindWords = "walking"
                    case "cycling": kindWords = "cycling"
                    default: kindWords = ""
                    }
                    let candidates: [String] =
                        [session.title, kindWords] +
                        session.exercises.map(\.name) +
                        (session.blocks ?? []).map(\.title)
                    for item in candidates {
                        if blocked.contains(where: { matches(item, forbidden: $0) }) {
                            rejected.insert(item)
                        }
                    }
                }
            }
        }
        return rejected.sorted()
    }
}


// Explicit, reviewable prefill only. Never infer missing answers from
// defaults in the conversational planner or interpret health restrictions.
struct ATHLTHSingleCoachTextPrefill: Equatable {
    var minutes: Int?
    var muscles: Set<String> = []
    var location: ATHLTHAIProgramIntake.Location?
    var exclusions: Set<String> = []
    var activity: ATHLTHCoachMode?
    var muscleGrowth = false

    static func parse(_ source: String) -> Self {
        let text = source.lowercased()
        var result = Self()
        func matches(_ pattern: String) -> Bool {
            text.range(of: pattern, options: .regularExpression) != nil
        }
        // A note about pain or injury must stay a note; never interpret it
        // as permission to exercise the named body part.
        if matches(#"\b(?:smerte|smerter|vondt|skade|skadet|injury|injured|pain|painful)\b"#) { return result }
        let minutePattern = #"\b([0-9]{1,3})\s*(?:minutter|min|minutes)\b"#
        if let regex = try? NSRegularExpression(pattern: minutePattern) {
            let found = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
            if found.count == 1, let match = found.first,
               let range = Range(match.range(at: 1), in: text),
               let minutes = Int(text[range]), (10...180).contains(minutes),
               !matches(#"\b(?:maks|minst|minimum|maximum|at least|opptil|inntil|under|over|mellom|cirka|ca|ikke|not)\s+[0-9]"#),
               !matches(#"[0-9]+\s*(?:-|–|til|to|eller|or)\s*[0-9]+"#) {
                result.minutes = minutes
            }
        }
        // Exclusions are additive, never erase an existing restriction.
        let exclusions: [(String, String)] = [
            (#"(?:uten|without)\s+(?:vektstang|stang|barbell)\b"#, "Barbell & plates"),
            (#"(?:uten|without)\s+(?:manualer|dumbbells)\b"#, "Dumbbells"),
            (#"(?:uten|without)\s+(?:tredemølle|treadmill)\b"#, "Treadmill"),
            (#"(?:uten|without)\s+(?:kettlebells?|kettlebjeller)\b"#, "Kettlebells")
        ]
        var positiveSource = text
        for (pattern, gear) in exclusions where matches(pattern) {
            result.exclusions.insert(gear)
            positiveSource = positiveSource.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }

        // Do not interpret complex contrasts or negative muscle requests as
        // positive selections. Keep the original text for review instead.
        let positive = positiveSource.components(separatedBy: CharacterSet(charactersIn: ",;\n")).filter {
            $0.range(of: #"\b(?:uten|without|ikke|not|unngå|avoid|eller|or|men|but)\b"#, options: .regularExpression) == nil
        }.joined(separator: " ")
        func positiveMatches(_ pattern: String) -> Bool {
            positive.range(of: pattern, options: .regularExpression) != nil
        }
        let groups: [(String, String)] = [
            (#"\b(?:bryst|chest)\b"#, "Chest"), (#"\b(?:rygg|back)\b"#, "Back"),
            (#"\b(?:bein|ben|legs|lår)\b"#, "Legs"), (#"\b(?:sete|glutes)\b"#, "Glutes"),
            (#"\b(?:skuldre|shoulders)\b"#, "Shoulders"), (#"\b(?:armer|arms|biceps|triceps)\b"#, "Arms"),
            (#"\b(?:kjerne|core|mage)\b"#, "Core"), (#"\b(?:helkropp|full body)\b"#, "Full body")
        ]
        for (pattern, group) in groups where positiveMatches(pattern) { result.muscles.insert(group) }
        if result.muscles.contains("Full body") && result.muscles.count > 1 { result.muscles = [] }
        result.muscleGrowth = positiveMatches(#"\b(?:muskelvekst|bygge muskler|hypertrophy)\b"#)
        let running = positiveMatches(#"\b(?:løping|løpetur|running|run)\b"#)
        let walking = positiveMatches(#"\b(?:gåing|gåtur|walking|walk)\b"#)
        let strength = !result.muscles.isEmpty || result.muscleGrowth || positiveMatches(#"\b(?:styrke|styrketrening|strength)\b"#)
        if [running, walking, strength].filter({ $0 }).count == 1 {
            result.activity = running ? .running : walking ? .walking : .strength
        } else if running || walking { result.muscles = []; result.muscleGrowth = false }
        let locations: [(String, ATHLTHAIProgramIntake.Location)] = [
            (#"\b(?:hjemme|at home)\b"#, .home),
            (#"\b(?:utendørs|ute|outdoors)\b"#, .outdoors),
            (#"\b(?:treningssenter|gym)\b"#, .gym)
        ]
        let places = locations.filter { positiveMatches($0.0) }
        if places.count == 1 { result.location = places[0].1 }
        return result
    }
}
