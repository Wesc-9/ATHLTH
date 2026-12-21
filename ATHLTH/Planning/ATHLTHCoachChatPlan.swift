import Foundation

/// Private chat intake. The fields are explicit athlete choices and never
/// uploaded to a language-model service by this flow.
struct ATHLTHCoachPlanIntentPatch: Equatable {
    var goal: String? = nil
    var muscleFocus: [String]? = nil
    var place: String? = nil
    var experience: String? = nil
    var weeks: Int? = nil
    var sessionsPerWeek: Int? = nil
    var unsupportedConstraint = false

    func resolve(baseline: ATHLTHCoachChatPlanIntake) -> (intake: ATHLTHCoachChatPlanIntake, needsReview: Bool) {
        var intake = baseline
        var review = unsupportedConstraint
        if let goal {
            if let value = ATHLTHCoachChatPlanIntake.Goal(rawValue: goal) { intake.goal = value }
            else { review = true }
        }
        if let muscleFocus {
            let parsed = muscleFocus.compactMap(ATHLTHCoachChatPlanIntake.MuscleFocus.init(rawValue:))
            if parsed.count == muscleFocus.count {
                intake.muscleFocus = parsed.isEmpty ? nil : Set(parsed)
            } else { review = true }
        }
        if !intake.supportsMuscleFocus { intake.muscleFocus = nil }
        if let place {
            if let value = ATHLTHCoachChatPlanIntake.Place(rawValue: place) { intake.place = value }
            else { review = true }
        }
        if let experience {
            if let value = ATHLTHCoachChatPlanIntake.Experience(rawValue: experience) { intake.experience = value }
            else { review = true }
        }
        if let weeks {
            if (2...12).contains(weeks) { intake.weeks = weeks }
            else { review = true }
        }
        if let sessionsPerWeek {
            if (2...5).contains(sessionsPerWeek) { intake.sessionsPerWeek = sessionsPerWeek }
            else { review = true }
        }
        intake.submitted = false
        intake.rememberPreferences = nil
        return (intake, review)
    }
}

struct ATHLTHCoachChatPlanIntake: Codable, Hashable {
    enum Goal: String, CaseIterable, Codable {
        case strength, legs, running, walking, hybrid
        var title: String {
            switch self {
            case .strength: return ATHLTHLocalization.choose(english: "General strength", norwegian: "Generell styrke")
            case .legs: return ATHLTHLocalization.choose(english: "Leg strength", norwegian: "Styrke i lår og bein")
            case .running: return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
            case .walking: return ATHLTHLocalization.choose(english: "Walking", norwegian: "Gåing")
            case .hybrid: return ATHLTHLocalization.choose(english: "Running and strength", norwegian: "Løping og styrke")
            }
        }
    }
    enum StrengthInclusion: String, CaseIterable, Codable {
        case strengthOnly
        case strengthWalking
        case strengthRunning
        case strengthWalkingRunning

        var title: String {
            switch self {
            case .strengthOnly:
                ATHLTHLocalization.choose(english: "Strength only", norwegian: "Kun styrke")
            case .strengthWalking:
                ATHLTHLocalization.choose(english: "Strength + walking", norwegian: "Styrke + gåing")
            case .strengthRunning:
                ATHLTHLocalization.choose(english: "Strength + running", norwegian: "Styrke + løping")
            case .strengthWalkingRunning:
                ATHLTHLocalization.choose(english: "Strength + walking + running", norwegian: "Styrke + gåing + løping")
            }
        }
    }

    enum SessionDuration: Int, CaseIterable, Codable {
        case minutes30 = 30, minutes45 = 45, minutes60 = 60, minutes75 = 75, minutes90 = 90
        var title: String { "\(rawValue) min" }
    }
    enum TrainingObjective: String, CaseIterable, Codable {
        case generalFitness, strength, muscleGrowth, endurance
        var title: String {
            switch self {
            case .generalFitness: ATHLTHLocalization.choose(english: "General fitness", norwegian: "Generell form")
            case .strength: ATHLTHLocalization.choose(english: "Strength", norwegian: "Maksimal styrke")
            case .muscleGrowth: ATHLTHLocalization.choose(english: "Muscle growth", norwegian: "Muskelvekst")
            case .endurance: ATHLTHLocalization.choose(english: "Endurance", norwegian: "Utholdenhet")
            }
        }
    }
    enum PlanPriority: String, CaseIterable, Codable {
        case balanced, strength, cardio
        var title: String {
            switch self {
            case .balanced: ATHLTHLocalization.choose(english: "Balanced", norwegian: "Jevn fordeling")
            case .strength: ATHLTHLocalization.choose(english: "Prioritize strength", norwegian: "Prioriter styrke")
            case .cardio: ATHLTHLocalization.choose(english: "Prioritize walking / running", norwegian: "Prioriter gåing / løping")
            }
        }
    }

    enum Place: String, CaseIterable, Codable {
        case gym, outdoors, home, seasonal
        var title: String {
            switch self {
            case .gym: return ATHLTHLocalization.choose(english: "Gym", norwegian: "Treningssenter")
            case .outdoors: return ATHLTHLocalization.choose(english: "Outdoors", norwegian: "Utendørs")
            case .home: return ATHLTHLocalization.choose(english: "Home (no equipment)", norwegian: "Hjemme (uten utstyr)")
            case .seasonal: return ATHLTHLocalization.choose(english: "Summer outdoors / winter gym", norwegian: "Sommer ute / vinter på senter")
            }
        }
    }
    enum Experience: String, CaseIterable, Codable {
        case beginner, regular
        var title: String { self == .beginner
            ? ATHLTHLocalization.choose(english: "Beginner / returning", norwegian: "Nybegynner / tilbake etter pause")
            : ATHLTHLocalization.choose(english: "Regular training", norwegian: "Trener regelmessig") }
    }
    enum MuscleFocus: String, CaseIterable, Codable, Hashable {
        case chest, back, shoulders, arms, legs, glutes, core
        var title: String {
            switch self {
            case .chest: return ATHLTHLocalization.choose(english: "Chest", norwegian: "Bryst")
            case .back: return ATHLTHLocalization.choose(english: "Back", norwegian: "Rygg")
            case .shoulders: return ATHLTHLocalization.choose(english: "Shoulders", norwegian: "Skuldre")
            case .arms: return ATHLTHLocalization.choose(english: "Arms", norwegian: "Armer")
            case .legs: return ATHLTHLocalization.choose(english: "Legs", norwegian: "Bein")
            case .glutes: return ATHLTHLocalization.choose(english: "Glutes", norwegian: "Sete")
            case .core: return ATHLTHLocalization.choose(english: "Core", norwegian: "Kjerne")
            }
        }

        private var aliases: Set<String> {
            switch self {
            case .chest: return ["chest", "pectorals", "pecs"]
            case .back: return ["back", "lats", "upper back", "lower back", "traps", "latissimus dorsi", "rhomboids"]
            case .shoulders: return ["shoulders", "deltoids", "front delts", "rear delts", "side delts"]
            case .arms: return ["arms", "biceps", "triceps", "forearms", "upper arms", "lower arms"]
            case .legs: return ["legs", "quadriceps", "quads", "hamstrings", "calves", "adductors", "abductors", "upper legs", "lower legs"]
            case .glutes: return ["glutes", "gluteus", "gluteus maximus", "gluteus medius", "gluteus minimus"]
            case .core: return ["core", "abs", "abdominals", "obliques", "waist"]
            }
        }

        func matches(_ entry: ExerciseLibraryEntry) -> Bool {
            let targets = Set(aliases.map(ATHLTHExerciseReferenceResolver.key))
            let muscles = entry.exercise.primaryMuscles
            return muscles.contains { targets.contains(ATHLTHExerciseReferenceResolver.key($0)) }
        }
    }

    // Optional for old saved conversations; nil or empty means general training.
    var muscleFocus: Set<MuscleFocus>? = nil
    var supportsMuscleFocus: Bool { goal == .strength || goal == .legs || goal == .hybrid }
    var activeMuscleFocus: [MuscleFocus] {
        guard supportsMuscleFocus else { return [] }
        return MuscleFocus.allCases.filter { muscleFocus?.contains($0) == true }
    }
    var muscleFocusTitle: String {
        activeMuscleFocus.isEmpty
            ? ATHLTHLocalization.choose(english: "General / full body", norwegian: "Generelt / hele kroppen")
            : activeMuscleFocus.map(\.title).joined(separator: ", ")
    }
    var goal: Goal = .strength
    // Optional to preserve decoding of previously saved chat drafts.
    var strengthInclusion: StrengthInclusion? = nil
    var activeStrengthInclusion: StrengthInclusion { strengthInclusion ?? .strengthOnly }
    var trainingObjective: TrainingObjective? = nil
    var activeTrainingObjective: TrainingObjective { trainingObjective ?? .generalFitness }
    var planPriority: PlanPriority? = nil
    var activePlanPriority: PlanPriority { planPriority ?? .balanced }
    var sessionDuration: SessionDuration? = nil
    var activeSessionDuration: SessionDuration { sessionDuration ?? .minutes60 }
    var place: Place = .gym
    var experience: Experience = .beginner
    var startDate = Calendar.current.startOfDay(for: Date())
    var weeks = 8
    var sessionsPerWeek = 3
    var submitted = false
    var rememberPreferences: Bool? = nil

    static func isCreationRequest(_ source: String) -> Bool {
        let text = source.lowercased()
        let plan = ["treningsplan", "treningsprogram", "training plan", "training program", "workout plan"].contains { text.contains($0) }
        let creation = ["lag ", "lage ", "lager ", "opprett", "sett opp", "sette opp", "create", "make", "build", "generate", "ønsker", "vil ha", "trenger"].contains { text.contains($0) }
        let adjustment = ["endre ", "juster ", "flytt ", "utsett ", "change ", "adjust ", "move "].contains { text.contains($0) }
        return plan && creation && !adjustment
    }

    static func prefilled(from source: String, preferences: ATHLTHCoachPreferences? = nil) -> Self {
        var result = Self()
        result.goal = preferences?.planGoal ?? result.goal
        result.muscleFocus = preferences?.planMuscleFocus
        result.place = preferences?.place ?? result.place
        result.experience = preferences?.experience ?? result.experience
        if let weeks = preferences?.weeks, (2...12).contains(weeks) { result.weeks = weeks }
        if let count = preferences?.sessionsPerWeek, (2...5).contains(count) { result.sessionsPerWeek = count }
        let text = source.lowercased()
        if ["lår", "bein", "benstyrke", "quadriceps", "leg strength", "thigh"].contains(where: { text.contains($0) }) {
            result.goal = .strength
            result.muscleFocus = [.legs]
        } else if text.contains("løp") && text.contains("styrke") || text.contains("running") && text.contains("strength") {
            result.goal = .strength
            result.strengthInclusion = .strengthRunning
        } else if text.contains("løp") || text.contains("running") { result.goal = .running }
        else if text.contains("gåtur") || text.contains("walking") { result.goal = .walking }
        else if text.contains("styrke") || text.contains("strength") { result.goal = .strength }
        let muscleWords: [(MuscleFocus, [String])] = [
            (.chest, ["bryst", "chest"]), (.back, ["rygg", "back"]),
            (.shoulders, ["skuldre", "shoulders"]), (.arms, ["armer", "biceps", "triceps"]),
            (.legs, ["lår", "bein", "legs", "quadriceps"]), (.glutes, ["sete", "glutes"]),
            (.core, ["kjerne", "mage", "core"])
        ]
        let mentioned = Set(muscleWords.compactMap { group, words in
            words.contains { word in
                text.range(of: "\\b" + NSRegularExpression.escapedPattern(for: word) + "\\b",
                           options: .regularExpression) != nil
            } ? group : nil
        })
        if !mentioned.isEmpty { result.muscleFocus = mentioned }
        if ["helkropp", "hele kroppen", "full body", "generell styrke"].contains(where: { text.contains($0) }) {
            result.muscleFocus = nil
        }
        if (text.contains("sommer") && text.contains("vinter")) || (text.contains("summer") && text.contains("winter")) {
            result.place = .seasonal
        } else if text.contains("utendørs") || text.contains(" ute") || text.contains("outdoors") {
            result.place = .outdoors
        } else if text.contains("hjemme") || text.contains("at home") { result.place = .home }
        else if text.contains("treningssenter") || text.contains("gym") { result.place = .gym }
        if text.contains("regelmessig") || text.contains("experienced") { result.experience = .regular }
        else if text.contains("nybegynner") || text.contains("beginner") { result.experience = .beginner }
        if let range = text.range(of: #"\b[2-5](?:\s*[-–]\s*[2-5])?\s*(?:ganger|økter|times|sessions)"#, options: .regularExpression),
           let number = text[range].first?.wholeNumberValue { result.sessionsPerWeek = number }
        if let range = text.range(of: #"\b(?:[2-9]|1[0-2])\s*(?:uker|weeks)\b"#, options: .regularExpression),
           let number = Int(text[range].prefix(while: { $0.isNumber })) { result.weeks = number }
        return result
    }

    var requiresThreeModalities: Bool { goal == .strength && activeStrengthInclusion == .strengthWalkingRunning }
    var isValid: Bool {
        (2...5).contains(sessionsPerWeek) && (2...12).contains(weeks) &&
            (!requiresThreeModalities || sessionsPerWeek >= 3)
    }
}

struct ATHLTHCoachChatPlanDraft: Codable, Hashable, Identifiable {
    var id = UUID()
    let intake: ATHLTHCoachChatPlanIntake
    let program: AIProgramDraft
    var used = false
}

/// Build with existing curated executable workouts, never model-invented
/// exercise identifiers. No plan is saved until the existing store accepts it.
enum ATHLTHCoachChatPlanFactory {
    static func makeDraft(_ intake: ATHLTHCoachChatPlanIntake, calendar: Calendar = .current,
                          library: [ExerciseLibraryEntry]? = nil,
                          favoriteExerciseIDs: Set<UUID> = [],
                          excludedExerciseIDs: Set<UUID> = []) -> ATHLTHCoachChatPlanDraft? {
        guard intake.isValid else { return nil }
        let slug: String
        switch intake.goal {
        case .legs: slug = "focus-quadriceps"
        case .strength: slug = "strength-upper-lower-foundation"
        case .running: slug = "race-5k-speed"
        case .walking: slug = "walking-strength-foundation"
        case .hybrid: slug = "hybrid-three-day"
        }
        guard let entry = ATHLTHCuratedTrainingPlans.entries.first(where: { $0.slug == slug }),
              let homeEntry = ATHLTHCuratedTrainingPlans.entries.first(where: { $0.slug == "home-bodyweight-8w" }) else { return nil }
        let weekdays: [Int]
        switch intake.sessionsPerWeek {
        case 2: weekdays = [1, 4]
        case 3: weekdays = [1, 3, 5]
        case 4: weekdays = [1, 3, 5, 7]
        case 5: weekdays = [1, 2, 4, 5, 7]
        default: return nil
        }
        let allowedIDs = library.map { Set($0.map(\.id)) }
        let blocked = Set(excludedExerciseIDs.map { ATHLTHCoachPreferences.canonicalExerciseID($0) })
        let eligibleLibrary = library?.filter { $0.exercise.sharedSourceExerciseID == nil && !blocked.contains(ATHLTHCoachPreferences.canonicalExerciseID($0.id)) }
        let custom = eligibleLibrary?.filter { $0.source == .custom } ?? []
        let favorites = eligibleLibrary?.filter { favoriteExerciseIDs.contains($0.id) } ?? []
        let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
        let norwegian = ["Mandag", "Tirsdag", "Onsdag", "Torsdag", "Fredag", "Lørdag", "Søndag"]
        var weeks: [AIProgramDraftWeek] = []
        for week in 1...intake.weeks {
            var days: [AIProgramDraftDay] = []
            for weekday in 1...7 {
                var workouts: [AIProgramDraftSession] = []
                if let slot = weekdays.firstIndex(of: weekday) {
                    let offset = ATHLTHTrainingPlanSchedule.relativeDayIndex(forCalendarWeekday: weekday, planStart: intake.startDate) - 1
                    let date = calendar.date(byAdding: .day, value: (week - 1) * 7 + offset, to: intake.startDate) ?? intake.startDate
                    let month = calendar.component(.month, from: date)
                    let outside = intake.place == .outdoors || intake.place == .home ||
                        (intake.place == .seasonal && (5...9).contains(month))
                    let blueprint: TrainingPlanCatalogSessionBlueprint
                    switch intake.goal {
                    case .legs:
                        blueprint = slot < 2 ? (outside ? .home : (slot == 0 ? .quads : .legs)) : (outside ? .walking : .upperBody)
                    case .strength:
                        let modality = hybridModality(
                            slot: slot, sessions: intake.sessionsPerWeek,
                            inclusion: intake.activeStrengthInclusion,
                            priority: intake.activePlanPriority
                        )
                        switch modality {
                        case .strength:
                            blueprint = outside ? .home : (slot % 2 == 0 ? .upperBody : .lowerBody)
                        case .walking:
                            blueprint = .walking
                        case .running:
                            blueprint = .easyRun
                        }
                    case .running:
                        blueprint = .easyRun
                    case .walking:
                        blueprint = .walking
                    case .hybrid:
                        blueprint = slot % 2 == 0 ? .easyRun : (outside ? .home : .fullBodyA)
                    }
                    let source = blueprint == .home ? homeEntry : entry
                    var workout = ATHLTHCatalogPlanSessionFactory.session(entry: source, blueprint: blueprint, week: week)
                    if workout.kind == .strength && !intake.activeMuscleFocus.isEmpty {
                        guard let eligibleLibrary, let focused = focusedStrengthSession(
                            intake, library: eligibleLibrary, bodyweight: outside,
                            variation: (week - 1) * intake.sessionsPerWeek + slot,
                            week: week, favoriteExerciseIDs: favoriteExerciseIDs
                        ) else { return nil }
                        workout = focused
                    }
                    if workout.kind == .strength {
                        workout.durationMinutes = intake.activeSessionDuration.rawValue
                    }
                    if intake.activeMuscleFocus.isEmpty, workout.kind == .strength, var blocks = workout.workoutBlocks {
                        if intake.goal == .legs && outside {
                            let names = ["Bodyweight Squat", "Glute Bridge", "Bodyweight Reverse Lunge"]
                            blocks = blocks.filter { $0.kind != .exercise || names.contains($0.title) }
                            workout.title = ATHLTHLocalization.choose(english: "Bodyweight leg strength", norwegian: "Beinstyrke uten utstyr")
                        }
                        let prescription = strengthPrescription(intake: intake, week: week)
                        for index in blocks.indices where blocks[index].kind == .exercise {
                            if blocks[index].setCount != nil { blocks[index].setCount = prescription.sets }
                            if blocks[index].repetitions != nil { blocks[index].repetitions = prescription.repetitions }
                        }
                        workout.workoutBlocks = ATHLTHCatalogPlanSessionFactory.resequencedBlocks(blocks)
                    }
                    if intake.activeMuscleFocus.isEmpty && intake.goal == .legs && outside {
                        workout.notes = (workout.notes ?? "") + "\n" + ATHLTHLocalization.choose(
                            english: "Bodyweight session; focus on controlled lower-body movements.",
                            norwegian: "Kroppsvektøkt; fokuser på kontrollerte beinøvelser.")
                    }
                    if let library, let allowedIDs {
                        guard ATHLTHWorkoutExerciseBinding.bind(&workout, library: library).isReady else { return nil }
                        // A custom movement can replace a matching catalog movement
                        // only when its primary-muscle and equipment metadata agree.
                        // Preserve the schedule and conservative progression; never
                        // invent identities or carry over movement-specific cues.
                        if workout.kind == .strength, var blocks = workout.workoutBlocks {
                            var used = Set(blocks.compactMap(\.exerciseID))
                            for index in blocks.indices where blocks[index].kind == .exercise {
                                guard let snapshot = blocks[index].exerciseSnapshot,
                                      !snapshot.primaryMuscles.isEmpty, !snapshot.equipment.isEmpty,
                                      (blocks[index].repetitions ?? 0) > 0,
                                      blocks[index].durationSeconds == nil,
                                      blocks[index].targetWeightKilograms == nil else { continue }
                                let muscleKeys = Set(snapshot.primaryMuscles.map(ATHLTHExerciseReferenceResolver.key))
                                let equipmentKeys = Set(snapshot.equipment.map(ATHLTHExerciseReferenceResolver.key))
                                let originalID = blocks[index].exerciseID
                                let mustReplace = originalID.map { blocked.contains(ATHLTHCoachPreferences.canonicalExerciseID($0)) } ?? false
                                if !mustReplace, originalID.map(favoriteExerciseIDs.contains) == true { continue }
                                let original = originalID.flatMap { id in library.first { $0.id == id } }
                                let pool = mustReplace ? (eligibleLibrary ?? []) : (favorites + custom)
                                let originalFamily = original.flatMap { ATHLTHUniversalCoachPolicy.strengthProfile($0)?.family }
                                guard let own = pool.first(where: { candidate in
                                    let sameReviewedFamily = originalFamily != nil &&
                                        originalFamily == ATHLTHUniversalCoachPolicy.strengthProfile(candidate)?.family
                                    return !used.contains(candidate.id) &&
                                        (sameReviewedFamily || (!mustReplace && candidate.source == .custom)) &&
                                        candidate.exercise.snapshot.defaultStrengthTargetKind == .reps &&
                                        Set(candidate.exercise.primaryMuscles.map(ATHLTHExerciseReferenceResolver.key)) == muscleKeys &&
                                        Set(candidate.exercise.equipment.map(ATHLTHExerciseReferenceResolver.key)) == equipmentKeys
                                }) else {
                                    if mustReplace { return nil }
                                    continue
                                }
                                used.insert(own.id)
                                blocks[index].exerciseID = own.id
                                blocks[index].exerciseSlug = own.sourceIdentifier
                                blocks[index].exerciseSnapshot = own.exercise.snapshot
                                blocks[index].title = own.canonicalName
                                blocks[index].notes = nil
                                blocks[index].loadNote = nil
                                if !mustReplace && blocked.isEmpty { break } // preserve curated plan identity
                            }
                            workout.workoutBlocks = blocks
                        }
                        guard ATHLTHCoachLibraryGate.hasOnlyLibraryReferences(workout, ids: allowedIDs),
                              workout.resolvedWorkoutBlocks.compactMap(\.exerciseID).allSatisfy({
                                  !blocked.contains(ATHLTHCoachPreferences.canonicalExerciseID($0))
                              }) else { return nil }
                    }
                    // The displayed time describes the executable recipe, not
                    // simply the requested target. The existing workout estimator
                    // includes the real sets, rests and timed phases.
                    if let elapsed = ATHLTHWorkoutDurationEstimator.previewSeconds(
                        for: workout.resolvedWorkoutBlocks, defaultActivity: workout.kind == .walking ? .walking : .running
                    ) {
                        let executionMinutes = Int(ceil(elapsed / 60))
                        workout.durationMinutes = executionMinutes
                        let requested = intake.activeSessionDuration.rawValue
                        if abs(executionMinutes - requested) > 5 {
                            let note = ATHLTHLocalization.choose(
                                english: "Target: \(requested) min · executable estimate: \(executionMinutes) min.",
                                norwegian: "Mål: \(requested) min · estimert gjennomføring: \(executionMinutes) min.")
                            workout.notes = [workout.notes, note].compactMap { $0 }.joined(separator: "\n")
                        }
                    }
                    workouts = [AIProgramDraftSession(title: workout.title, kind: workout.kind.rawValue,
                        durationMinutes: workout.durationMinutes, targetDistanceKilometers: workout.targetDistanceKilometers,
                        targetPaceSecondsPerKilometer: workout.targetPaceSecondsPerKilometer,
                        notes: workout.notes, exercises: [], authoredWorkout: workout)]
                }
                days.append(AIProgramDraftDay(dayIndex: weekday, title: ATHLTHLocalization.choose(
                    english: names[weekday - 1], norwegian: norwegian[weekday - 1]), sessions: workouts))
            }
            weeks.append(AIProgramDraftWeek(weekNumber: week, title: ATHLTHLocalization.choose(
                english: "Week \(week)", norwegian: "Uke \(week)"), days: days))
        }
        let program = AIProgramDraft(title: intake.activeMuscleFocus.isEmpty ? intake.goal.title : intake.goal.title + " · " + intake.muscleFocusTitle,
            summary: "\(intake.weeks) " + ATHLTHLocalization.choose(english: "weeks", norwegian: "uker")
                + " · \(intake.sessionsPerWeek) " + ATHLTHLocalization.choose(english: "workouts/week", norwegian: "økter/uke")
                + " · " + intake.place.title, weeks: weeks)
        guard weeks.allSatisfy({ $0.days.reduce(0) { $0 + $1.sessions.count } == intake.sessionsPerWeek }),
              ATHLTHPlanDraftValidator.issues(in: program, expectedWeeks: intake.weeks,
            maximumSessionsPerWeek: intake.sessionsPerWeek, requireFullWeeks: true,
            requireExecutableWorkouts: true).isEmpty else { return nil }
        return ATHLTHCoachChatPlanDraft(intake: intake, program: program)
    }

    static func strengthPrescription(
        intake: ATHLTHCoachChatPlanIntake, week: Int
    ) -> (sets: Int, repetitions: Int) {
        let baseSets: Int
        let repetitions: Int
        switch intake.activeTrainingObjective {
        case .generalFitness:
            baseSets = intake.experience == .beginner ? 2 : 3
            repetitions = 10
        case .strength:
            baseSets = intake.experience == .beginner ? 2 : 3
            repetitions = 6
        case .muscleGrowth:
            baseSets = intake.experience == .beginner ? 2 : 3
            repetitions = 10
        case .endurance:
            baseSets = 2
            repetitions = 15
        }
        let buildBlock = min(2, max(0, (week - 1) / 3))
        let recoveryWeek = week % 4 == 0
        return (max(2, min(4, baseSets + buildBlock) - (recoveryWeek ? 1 : 0)), repetitions)
    }

    enum HybridModality: Equatable { case strength, walking, running }

    /// Assign modalities across the week, keeping both forms represented while
    /// allowing a clear emphasis when the athlete chooses one.
    static func hybridModality(
        slot: Int, sessions: Int,
        inclusion: ATHLTHCoachChatPlanIntake.StrengthInclusion,
        priority: ATHLTHCoachChatPlanIntake.PlanPriority
    ) -> HybridModality {
        if sessions == 5 {
            let five: [HybridModality]
            switch inclusion {
            case .strengthOnly: five = [.strength, .strength, .strength, .strength, .strength]
            case .strengthWalking:
                five = priority == .cardio ? [.strength, .walking, .walking, .strength, .walking]
                    : [.strength, .walking, .strength, .walking, .strength]
            case .strengthRunning:
                five = priority == .cardio ? [.strength, .running, .running, .strength, .running]
                    : [.strength, .running, .strength, .running, .strength]
            case .strengthWalkingRunning:
                five = priority == .cardio ? [.strength, .walking, .running, .strength, .running]
                    : priority == .strength ? [.strength, .walking, .strength, .running, .strength]
                    : [.strength, .walking, .strength, .running, .walking]
            }
            return five[max(0, min(slot, 4))]
        }
        let modalities: [HybridModality]
        switch inclusion {
        case .strengthOnly:
            modalities = Array(repeating: .strength, count: sessions)
        case .strengthWalking:
            modalities = sessions == 2 ? [.strength, .walking] :
                priority == .strength ? [.strength, .strength, .walking, .strength].prefix(sessions).map { $0 } :
                priority == .cardio ? [.strength, .walking, .walking, .strength].prefix(sessions).map { $0 } :
                (sessions == 3 ? [.strength, .walking, .strength] : [.strength, .walking, .strength, .walking])
        case .strengthRunning:
            modalities = sessions == 2 ? [.strength, .running] :
                priority == .strength ? [.strength, .strength, .running, .strength].prefix(sessions).map { $0 } :
                priority == .cardio ? [.strength, .running, .running, .strength].prefix(sessions).map { $0 } :
                (sessions == 3 ? [.strength, .running, .strength] : [.strength, .running, .strength, .running])
        case .strengthWalkingRunning:
            if sessions == 2 {
                modalities = priority == .cardio ? [.running, .strength] : [.strength, .walking]
            } else if sessions == 3 {
                // All requested training forms fit only once in three slots.
                // Do not silently remove walking to increase strength frequency.
                modalities = priority == .cardio ? [.strength, .running, .walking] : [.strength, .walking, .running]
            } else {
                modalities = priority == .strength
                    ? [.strength, .strength, .walking, .running]
                    : priority == .cardio
                        ? [.strength, .running, .walking, .running]
                        : [.strength, .walking, .strength, .running]
            }
        }
        return modalities[min(slot, modalities.count - 1)]
    }

    private static func focusedStrengthSession(
        _ intake: ATHLTHCoachChatPlanIntake, library: [ExerciseLibraryEntry],
        bodyweight: Bool, variation: Int, week: Int, favoriteExerciseIDs: Set<UUID>
    ) -> PlannedSession? {
        let groups = intake.activeMuscleFocus
        guard !groups.isEmpty else { return nil }
        let candidates = library.filter { entry in
            guard entry.exercise.snapshot.defaultStrengthTargetKind == .reps else { return false }
            if bodyweight {
                guard !entry.exercise.equipment.isEmpty,
                      entry.exercise.equipment.allSatisfy({
                          ["bodyweight", "body weight", "none", "no equipment", "kroppsvekt"].contains($0.lowercased())
                      }) else { return false }
            }
            return groups.contains { $0.matches(entry) }
        }.sorted { lhs, rhs in
            let l = ATHLTHUniversalCoachPolicy.favoriteBonus(id: lhs.id, favorites: favoriteExerciseIDs)
            let r = ATHLTHUniversalCoachPolicy.favoriteBonus(id: rhs.id, favorites: favoriteExerciseIDs)
            return l == r ? lhs.id.uuidString < rhs.id.uuidString : l > r
        }
        // Every selected group must be supported by actual library metadata.
        // Never silently replace a requested group with an unrelated exercise.
        var picked: [ExerciseLibraryEntry] = []
        var used = Set<UUID>()
        for group in groups {
            let matches = candidates.filter { group.matches($0) }
            guard !matches.isEmpty else { return nil }
            if picked.contains(where: { group.matches($0) }) { continue }
            let available = matches.filter { !used.contains($0.id) }
            guard !available.isEmpty else { return nil }
            let preferred = available.filter { favoriteExerciseIDs.contains($0.id) }
            let pool = !preferred.isEmpty && variation % 3 != 2 ? preferred : available
            let entry = pool[variation % pool.count]
            picked.append(entry)
            used.insert(entry.id)
        }
        let targetCount = min(8, max(4, max(intake.activeSessionDuration.rawValue / 10, groups.count)))
        let remaining = candidates.filter { !used.contains($0.id) }
        if !remaining.isEmpty {
            for offset in 0..<min(max(0, targetCount - picked.count), remaining.count) {
                picked.append(remaining[(variation + offset) % remaining.count])
            }
        }
        guard picked.count >= 2 else { return nil }
        let prescription = strengthPrescription(intake: intake, week: week)
        let exercises = picked.map { entry in
            PlannedExercise(id: UUID(), exerciseID: entry.id, embeddedExercise: entry.exercise.snapshot,
                sets: prescription.sets, reps: prescription.repetitions,
                targetWeightKilograms: nil, targetRPE: nil,
                restSeconds: intake.activeTrainingObjective == .strength ? 150 : 90, notes: nil)
        }
        let title = intake.muscleFocusTitle
        let minutes = intake.activeSessionDuration.rawValue
        var workout = PlannedSession(id: UUID(), title: title, kind: .strength,
            scheduledStart: nil, durationMinutes: minutes, targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil, routeID: nil, exercises: exercises, notes: nil)
        let blocks = ATHLTHUnifiedWorkout.editorBlocks(from: workout)
        ATHLTHUnifiedWorkout.apply(blocks: blocks, title: title, routeID: nil,
            estimatedMinutes: minutes, to: &workout)
        return workout
    }
}
