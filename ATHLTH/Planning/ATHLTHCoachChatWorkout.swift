import Foundation

/// Untrusted local language-model output. Only allowlisted fields become
/// editable intake choices. This never saves a workout or changes a plan.
struct ATHLTHCoachWorkoutIntentPatch: Equatable {
    var action: String
    var focus: String? = nil
    var muscleGroups: [String]? = nil
    var regionalFocus: [String]? = nil
    var includeExercises: [String]? = nil
    var excludeExercises: [String]? = nil
    var place: String? = nil
    var experience: String? = nil
    var minutes: Int? = nil
    var alternatives: Int? = nil
    var method: String? = nil
    var strengthGoal: String? = nil
    var enduranceGoal: String? = nil
    var recoveryGoal: String? = nil
    var forTogether: Bool? = nil
    var ownOnly: Bool? = nil
    var unsupportedConstraint = false

    struct Resolution: Equatable {
        var intake: ATHLTHCoachChatWorkoutIntake
        var needsReview: Bool
    }

    func resolve(source: String, baseline: ATHLTHCoachChatWorkoutIntake,
                 previous: ATHLTHCoachChatWorkoutIntake?) -> Resolution? {
        guard action == "create" || (action == "revise" && previous != nil) else { return nil }
        var result = action == "revise" ? (previous ?? baseline) : baseline
        var review = unsupportedConstraint
        if let focus {
            if let value = ATHLTHCoachChatWorkoutIntake.Focus(rawValue: focus) { result.focus = value }
            else { review = true }
        }
        if focus != nil && muscleGroups == nil && result.focus != .fullBody { result.muscleGroups = nil }
        if let muscleGroups {
            let parsed = muscleGroups.compactMap(ATHLTHCoachChatWorkoutIntake.MuscleGroup.init(rawValue:))
            if parsed.count == muscleGroups.count, Set(parsed).count <= 4 {
                result.muscleGroups = parsed.isEmpty ? nil : Set(parsed)
                if !parsed.isEmpty { result.focus = .fullBody; result.method = .traditional }
            } else { review = true }
        }
        if let regionalFocus {
            let parsed = regionalFocus.compactMap(ATHLTHCoachChatWorkoutIntake.Region.init(rawValue:))
            if parsed.count == regionalFocus.count, Set(parsed).count <= 3 {
                result.regionalFocus = Set(parsed)
                if !parsed.isEmpty {
                    result.focus = .fullBody
                    result.muscleGroups = (result.muscleGroups ?? []).union(parsed.map(\.group))
                    result.method = .traditional
                }
            } else { review = true }
        } else if focus != nil && result.focus != .fullBody {
            result.regionalFocus = nil
        }
        // Exercise names must actually appear in the athlete's message.
        // Do not allow a model to invent or translate a name into another lift.
        let sourceKey = ATHLTHExerciseReferenceResolver.key(source)
        func verifiedNames(_ names: [String]?) -> [String] {
            guard let names else { return [] }
            let values = names.filter {
                let key = ATHLTHExerciseReferenceResolver.key($0)
                return key.count >= 3 && $0.count <= 100 && sourceKey.contains(key)
            }
            if values.count != names.count || values.count > 6 { review = true }
            return Array(values.prefix(6))
        }
        let includes = verifiedNames(includeExercises)
        let excludes = verifiedNames(excludeExercises)
        if !includes.isEmpty || !excludes.isEmpty {
            let includeKeys = Set(includes.map(ATHLTHExerciseReferenceResolver.key))
            let excludeKeys = Set(excludes.map(ATHLTHExerciseReferenceResolver.key))
            if !includeKeys.isDisjoint(with: excludeKeys) { review = true }
            var keep = (result.requiredExerciseNames ?? []).filter { !excludeKeys.contains(ATHLTHExerciseReferenceResolver.key($0)) }
            var avoid = (result.excludedExerciseNames ?? []).filter { !includeKeys.contains(ATHLTHExerciseReferenceResolver.key($0)) }
            for name in includes where !keep.contains(name) { keep.append(name) }
            for name in excludes where !avoid.contains(name) { avoid.append(name) }
            result.requiredExerciseNames = keep
            result.excludedExerciseNames = avoid
        }
        if let place {
            if let value = ATHLTHCoachChatPlanIntake.Place(rawValue: place), value != .seasonal { result.place = value }
            else { review = true }
        }
        if let experience {
            if let value = ATHLTHCoachChatPlanIntake.Experience(rawValue: experience) { result.experience = value }
            else { review = true }
        }
        if let split = ATHLTHCoachChatWorkoutIntake.explicitHybridSplit(source) {
            result.treadmillMinutes = split.running
            result.minutes = split.running + split.strength
            if !result.isStrengthFocus { result.focus = .fullBody }
        } else if let requested = ATHLTHCoachChatWorkoutIntake.requestedMinutes(in: source) ?? minutes {
            if result.durationRange.contains(requested) { result.minutes = requested }
            else { review = true }
        }
        if let alternatives {
            if (1...3).contains(alternatives) { result.alternatives = alternatives }
            else { review = true }
        }
        if let method {
            if let value = ATHLTHCoachChatWorkoutIntake.Method(rawValue: method), (result.focus == .fullBody && result.activeMuscleGroups.isEmpty) || value == .traditional {
                result.method = value
            } else { review = true }
        }
        if result.focus != .fullBody { result.method = nil; result.muscleGroups = nil; result.regionalFocus = nil }
        if result.activeMuscleGroups.count > 4 { review = true; result.muscleGroups = Set(result.activeMuscleGroups.prefix(4)) }
        if !result.activeMuscleGroups.isEmpty { result.method = .traditional }
        if let strengthGoal {
            if ["general", "hypertrophy", "maximal strength"].contains(strengthGoal) {
                result.strengthGoal = strengthGoal == "general" ? nil : strengthGoal
            } else { review = true }
        }
        if let enduranceGoal {
            if ["automatic", "easy", "steady", "longEasy", "intervals", "threshold", "hills"].contains(enduranceGoal),
               (result.focus == .running || result.focus == .walking),
               (result.focus == .running || !["threshold", "hills"].contains(enduranceGoal)),
               (enduranceGoal != "hills" || result.place == .outdoors) {
                result.enduranceGoal = enduranceGoal == "automatic" ? nil : enduranceGoal
            } else { review = true }
        }
        if let recoveryGoal {
            if ["automatic", "calm", "mobility", "post-run", "post-legs", "upper", "massage"].contains(recoveryGoal), result.focus == .recovery {
                result.recoveryGoal = recoveryGoal
            } else { review = true }
        }
        if let forTogether { result.forTogether = forTogether }
        if let ownOnly { result.ownOnly = ownOnly }
        if result.forTogether == true || result.focus == .recovery { result.ownOnly = false }
        if !result.durationRange.contains(result.minutes) {
            review = true
            result.minutes = min(result.durationRange.upperBound, max(result.durationRange.lowerBound, result.minutes))
        }
        // Date parsing remains deterministic and never changes an old draft's
        // date merely because the user edits another field.
        let lower = source.lowercased()
        if action == "revise", ["i dag", "today", "i morgen", "tomorrow", "neste uke", "next week", "om en uke", "om én uke", "om 1 uke"].contains(where: { lower.contains($0) }) {
            result.date = baseline.date
        }
        if let running = result.treadmillMinutes {
            result.method = .traditional
            result.alternatives = 1
            if result.place != .gym || result.forTogether == true || !result.isStrengthFocus || !(ATHLTHCoachChatWorkoutIntake.minimumHybridRun...ATHLTHCoachChatWorkoutIntake.maximumHybridRun(total: result.minutes)).contains(running) { review = true }
        }
        result.submitted = false
        result.rememberPreferences = nil
        return Resolution(intake: result, needsReview: review)
    }

    /// Offline fallback for a deliberately narrow command directed at an
    /// unsaved workout proposal, not an existing calendar workout.
    static func explicitExerciseRevision(_ source: String) -> Self? {
        let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^(?:bytt(?: ut)?|erstatt|replace)\s+(.+?)\s+(?:med|with)\s+(.+?)[.!]?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let oldRange = Range(match.range(at: 1), in: text),
              let newRange = Range(match.range(at: 2), in: text) else { return nil }
        let old = String(text[oldRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        let new = String(text[newRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard (3...100).contains(old.count), (3...100).contains(new.count) else { return nil }
        return Self(action: "revise", includeExercises: [new], excludeExercises: [old])
    }

    /// For a one-for-one exercise revision retain all other main exercise
    /// identities from the proposal. A new executable recipe is generated,
    /// and must still pass duration, eligibility and quality checks.
    static func retainingOtherExercises(_ intake: ATHLTHCoachChatWorkoutIntake,
                                        from workout: PlannedSession,
                                        replacing name: String) -> ATHLTHCoachChatWorkoutIntake? {
        let exerciseBlocks = workout.resolvedWorkoutBlocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }
        let key = ATHLTHExerciseReferenceResolver.key(name)
        let matching = Set(exerciseBlocks.filter { ATHLTHExerciseReferenceResolver.key($0.title) == key }.compactMap(\.exerciseID))
        guard matching.count == 1, let replaced = matching.first else { return nil }
        var result = intake
        result.retainedExerciseIDs = Set(exerciseBlocks.compactMap(\.exerciseID)).subtracting([replaced])
        return result
    }

    static func validatedChoice(_ option: Int, count: Int) -> Int? {
        guard (2...3).contains(count), (1...count).contains(option) else { return nil }
        return option - 1
    }

    /// Duration remains an athlete constraint, not something the language
    /// model may trade away for a more interesting exercise list.
    static func durationComparableIndices(_ estimates: [Int?], requested: Int) -> [Int] {
        let valid = estimates.enumerated().compactMap { index, estimate -> (Int, Int)? in
            guard let estimate, estimate > 0, estimate <= requested else { return nil }
            return (index, requested - estimate)
        }
        guard let best = valid.map({ $0.1 }).min() else { return [] }
        return valid.filter { $0.1 <= best + 3 }.map { $0.0 }
    }

    /// A compact summary without weights, health history or account data.
    static func recipeSummary(_ draft: ATHLTHCoachChatWorkoutDraft) -> String {
        let titles = draft.workout.resolvedWorkoutBlocks.filter { $0.kind == .exercise }.map(\.title)
        return "\(draft.workout.durationMinutes ?? 0) min; " + Array(titles.prefix(12)).joined(separator: ", ")
    }
}

struct ATHLTHCoachChatWorkoutIntake: Codable, Hashable {
    enum Focus: String, CaseIterable, Codable {
        case fullBody, back, legs, chest, shoulders, arms, core, running, walking, recovery
        var title: String {
            let no: String
            let en: String
            switch self {
            case .fullBody: (en, no) = ("Full body", "Helkropp")
            case .back: (en, no) = ("Back", "Rygg")
            case .legs: (en, no) = ("Legs", "Bein")
            case .chest: (en, no) = ("Chest", "Bryst")
            case .shoulders: (en, no) = ("Shoulders", "Skuldre")
            case .arms: (en, no) = ("Arms", "Armer")
            case .core: (en, no) = ("Core", "Kjerne")
            case .running: (en, no) = ("Running", "Løping")
            case .walking: (en, no) = ("Walking", "Gåing")
            case .recovery: (en, no) = ("Recovery & wellbeing", "Restitusjon og velvære")
            }
            return ATHLTHLocalization.choose(english: en, norwegian: no)
        }
        var muscle: String? {
            switch self {
            case .back: return "Back"
            case .legs: return "Legs"
            case .chest: return "Chest"
            case .shoulders: return "Shoulders"
            case .arms: return "Biceps"
            case .core: return "Core"
            default: return nil
            }
        }
    }
    enum MuscleGroup: String, CaseIterable, Codable, Hashable {
        case chest, back, shoulders, arms, biceps, triceps, legs, glutes, core
        var title: String {
            switch self {
            case .biceps: return "Biceps"
            case .triceps: return "Triceps"
            default:
                return ATHLTHCoachChatPlanIntake.MuscleFocus(rawValue: rawValue)?.title ?? rawValue
            }
        }
        func matches(_ entry: ExerciseLibraryEntry) -> Bool {
            if self == .biceps || self == .triceps {
                let primary = ATHLTHExerciseReferenceResolver.key(entry.exercise.primaryMuscles.joined(separator: " "))
                return !ATHLTHUniversalCoachPolicy.selectedMuscleMatches(primary,
                    groups: [self == .biceps ? "Biceps" : "Triceps"]).isEmpty
            }
            return ATHLTHCoachChatPlanIntake.MuscleFocus(rawValue: rawValue)?.matches(entry) == true
        }
    }
    enum Region: String, CaseIterable, Codable, Hashable {
        case upperChest, upperBack, lats, frontShoulder, sideShoulder, rearShoulder, hamstrings, tricepsLongHead
        var group: MuscleGroup {
            switch self {
            case .upperChest: .chest
            case .upperBack, .lats: .back
            case .frontShoulder, .sideShoulder, .rearShoulder: .shoulders
            case .hamstrings: .legs
            case .tricepsLongHead: .triceps
            }
        }
        var catalogKey: String {
            switch self {
            case .upperChest: "clavicular-pectoralis"
            case .upperBack: "upper-back"
            case .lats: "latissimus"
            case .frontShoulder: "anterior-deltoid"
            case .sideShoulder: "lateral-deltoid"
            case .rearShoulder: "posterior-deltoid"
            case .hamstrings: "hamstrings"
            case .tricepsLongHead: "triceps-long-head"
            }
        }
        var aliases: [String] {
            switch self {
            case .upperChest: ["øvre bryst", "upper chest"]
            case .upperBack: ["øvre rygg", "upper back"]
            case .lats: ["lats", "brede rygg", "latissimus"]
            case .frontShoulder: ["fremre skuld", "front delt", "anterior delt"]
            case .sideShoulder: ["side skuld", "midtre skuld", "side delt", "lateral delt"]
            case .rearShoulder: ["bakside skuld", "bakre skuld", "rear delt"]
            case .hamstrings: ["bakside lår", "hamstrings"]
            case .tricepsLongHead: ["triceps lange hode", "lange tricepshodet", "long head of triceps"]
            }
        }
        var title: String { aliases[0].prefix(1).uppercased() + aliases[0].dropFirst() }
        func matches(_ entry: ExerciseLibraryEntry) -> Bool {
            ATHLTHUniversalCoachPolicy.regionalEmphasis(entry).contains(catalogKey)
        }
    }
    enum Method: String, CaseIterable, Codable {
        case traditional, circuit, superset, emom, amrap
        var title: String {
            switch self {
            case .traditional: return ATHLTHLocalization.choose(english: "Traditional", norwegian: "Tradisjonell styrke")
            case .circuit: return WorkoutBlockGroupKind.circuit.title
            case .superset: return WorkoutBlockGroupKind.superset.title
            case .emom: return WorkoutBlockGroupKind.emom.title
            case .amrap: return WorkoutBlockGroupKind.amrap.title
            }
        }
    }
    // Optional for older persisted chat intake records.
    enum CardioSetting: String, Codable, CaseIterable {
        case outdoor, treadmill, inclinedTreadmill
        var title: String {
            switch self {
            case .outdoor: return ATHLTHLocalization.choose(english: "Outdoors", norwegian: "Utendørs")
            case .treadmill: return ATHLTHLocalization.choose(english: "Treadmill", norwegian: "Tredemølle")
            case .inclinedTreadmill: return ATHLTHLocalization.choose(english: "Inclined treadmill", norwegian: "Tredemølle med stigning")
            }
        }
    }

    struct CardioSetup: Codable, Hashable {
        var setting: CardioSetting?
        var distanceKilometers: Double?
        var warmup = true
        var cooldown = true
        var inclinePercent: Double?
    }
    var cardioSetup: CardioSetup? = nil

    mutating func prepareCardioSetup(from question: String) {
        guard focus == .running || focus == .walking else { cardioSetup = nil; return }
        guard cardioSetup == nil else { return }
        let q = question.lowercased()
        var setup = CardioSetup()
        if ["tredemølle", "mølle", "treadmill"].contains(where: { q.contains($0) }) {
            setup.setting = q.contains("stigning") || q.contains("incline") ? .inclinedTreadmill : .treadmill
        } else if ["utendørs", " ute", "outdoors", "outside"].contains(where: { q.contains($0) }) { setup.setting = .outdoor }
        setup.distanceKilometers = ATHLTHCoachRunningIntelligence.proposedDistance(question)
        if setup.setting == .inclinedTreadmill {
            enduranceGoal = "easy"
            alternatives = 1
        }
        if q.contains("uten oppvarming") || q.contains("without warmup") { setup.warmup = false }
        if q.contains("uten avslutning") || q.contains("without cooldown") { setup.cooldown = false }
        cardioSetup = setup
    }

    var recommendedDailyLevel: ATHLTHUniversalCoachPolicy.DailyTrainingLevel? = nil
    var method: Method? = nil
    // Optional and backwards-compatible; stores only the requested goal.
    var strengthGoal: String? = nil
    var enduranceGoal: String? = nil
    var recoveryGoal: String? = nil
    var focus: Focus = .fullBody
    var muscleGroups: Set<MuscleGroup>? = nil
    var regionalFocus: Set<Region>? = nil
    var activeRegions: [Region] {
        guard focus == .fullBody else { return [] }
        return Region.allCases.filter { regionalFocus?.contains($0) == true && activeMuscleGroups.contains($0.group) }
    }
    var requiredExerciseNames: [String]? = nil
    var excludedExerciseNames: [String]? = nil
    var retainedExerciseIDs: Set<UUID>? = nil
    var treadmillMinutes: Int? = nil
    var isStrengthFocus: Bool { ![.running, .walking, .recovery].contains(focus) }
    var activeMuscleGroups: [MuscleGroup] {
        guard focus == .fullBody else { return [] }
        return MuscleGroup.allCases.filter { muscleGroups?.contains($0) == true }
    }
    var workoutFocusTitle: String {
        activeMuscleGroups.isEmpty ? focus.title : activeMuscleGroups.map(\.title).joined(separator: " + ")
    }
    var hasExerciseConstraints: Bool {
        !(requiredExerciseNames ?? []).isEmpty || !(excludedExerciseNames ?? []).isEmpty || !(retainedExerciseIDs ?? []).isEmpty
    }
    var place: ATHLTHCoachChatPlanIntake.Place = .gym
    var experience: ATHLTHCoachChatPlanIntake.Experience = .beginner
    var date = Calendar.current.startOfDay(for: Date())
    static let maximumTrainingMinutes = 180
    static let maximumRecoveryMinutes = 60
    var durationRange: ClosedRange<Int> {
        focus == .recovery ? 5...Self.maximumRecoveryMinutes : (treadmillMinutes == nil ? 15 : 20)...Self.maximumTrainingMinutes
    }
    static func maximumHybridRun(total: Int) -> Int { min(120, total - 15) }
    /// Ten percent of half an hour.
    static let minimumHybridRun = 3

    var minutes = 30
    var alternatives = 1
    var ownOnly = false
    var submitted = false
    var rememberPreferences: Bool? = nil
    var forTogether: Bool? = nil

    static func isTogetherRequest(_ source: String) -> Bool {
        let text = source.lowercased()
        return ["tren sammen", "trene sammen", "fellesøkt", "felles økt", "train together", "workout together"].contains { text.contains($0) } &&
            ["lag", "planlegg", "foreslå", "sett opp", "create", "plan", "suggest", "gi meg"].contains { text.contains($0) }
    }

    static func isRequest(_ source: String) -> Bool {
        let text = source.lowercased()
        guard !ATHLTHCoachChatPlanIntake.isCreationRequest(text),
              !["flytt ", "utsett ", "endre ", "postpone ", "reschedule "].contains(where: { text.contains($0) }) else { return false }
        return isTogetherRequest(source) || ATHLTHCoachWorkoutCreationIntent.isRequest(source) ||
            (["økt", "workout", "session"].contains { text.contains($0) } &&
             ["planlegg", "planlegge", "gi meg", "foreslå", "forslag", "alternativ", "suggest", "plan a", "give me"].contains { text.contains($0) })
    }

    static func explicitHybridSplit(_ source: String) -> (running: Int, strength: Int)? {
        let text = source.lowercased()
        let minutes = #"([0-9]{1,3})\s*(?:minutter|minutt|minutes|minute|min)\s*(?:med\s+)?"#
        let run = #"(?:rolig\s+)?(?:løping|løp|running|run)(?:\s+(?:på|on)\s+(?:tredemølle|mølle|(?:the\s+)?treadmill))?"#
        let strength = #"(?:styrketrening|styrke|strength(?:\s+training)?)"#
        let separator = #"\s*(?:og|etterfulgt av|and|then|\+)\s*"#
        for (pattern, runningFirst) in [
            (#"\b"# + minutes + run + separator + minutes + strength + #"\b"#, true),
            (#"\b"# + minutes + strength + separator + minutes + run + #"\b"#, false)
        ] {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let firstRange = Range(match.range(at: 1), in: text),
                  let secondRange = Range(match.range(at: 2), in: text),
                  let first = Int(text[firstRange]), let second = Int(text[secondRange]) else { continue }
            let running = runningFirst ? first : second
            let strengthMinutes = runningFirst ? second : first
            guard (5...120).contains(running), (15...175).contains(strengthMinutes),
                  running + strengthMinutes <= Self.maximumTrainingMinutes else { return nil }
            return (running, strengthMinutes)
        }
        return nil
    }

    /// Explicit duration overrides remembered preferences. Accept compact
    /// Norwegian units and hour expressions as well as the intake slider.
    static func requestedMinutes(in source: String) -> Int? {
        let text = source.lowercased()
        // Match hours and minutes as a single expression before looking for
        // individual durations. An explicit total takes priority over a phase.
        let pattern = #"\b(?:(\d{1,3}(?:[.,]\d{1,2})?|en|én|one)\s*(?:timer?|hours?|t|h)(?:\s*(?:og|and)?\s*(\d{1,2})\s*(?:minutter|minutt|minutes|minute|min|m))?|(\d{1,3})\s*(?:minutter|minutt|minutes|minute|min))\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        var first: Int?
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            func part(_ index: Int) -> String? {
                Range(match.range(at: index), in: text).map { String(text[$0]) }
            }
            let minutes: Int
            if let raw = part(1) {
                let hours = Double(raw.replacingOccurrences(of: ",", with: ".")) ?? 1
                let extra = Int(part(2) ?? "0") ?? 0
                guard extra < 60, hours.isFinite else { return nil }
                minutes = Int((hours * 60).rounded()) + extra
            } else if let raw = part(3), let value = Int(raw) {
                minutes = value
            } else { continue }
            if first == nil { first = minutes }
            guard let span = Range(match.range, in: text) else { continue }
            let before = String(text[..<span.lowerBound].suffix(32))
            let after = String(text[span.upperBound...].prefix(32))
            if before.range(of: #"\b(?:totalt|til sammen|total|økt på|workout of)\s*:?\s*$"#, options: .regularExpression) != nil ||
                after.range(of: #"^\s*(?:totalt|total|in total|(?:styrke|trenings)?økt|workout)\b"#, options: .regularExpression) != nil {
                return minutes
            }
        }
        return first
    }

    /// An explicit short correction only; keep the prior environment and
    /// preparation. A harder request is an editable intent, never proof of capacity.
    static func cardioDistanceFollowUp(_ source: String, previous: Self) -> Self? {
        guard previous.focus == .running, previous.treadmillMinutes == nil else { return nil }
        let text = source.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^(?:(?:hva med|what about|heller|instead)\s+)?(\d+(?:[.,]\d+)?)\s*km(?:\s+(?:i stedet|instead))?[.!?]?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text),
              let km = Double(text[range].replacingOccurrences(of: ",", with: ".")),
              (0.5...50).contains(km) else { return nil }
        var next = previous
        next.prepareCardioSetup(from: "")
        next.cardioSetup?.distanceKilometers = km
        next.enduranceGoal = "easy"
        next.recommendedDailyLevel = nil
        next.alternatives = 1
        next.submitted = false
        next.rememberPreferences = nil
        return next
    }

    static func durationFollowUp(_ source: String, previous: Self) -> Self? {
        let text = source.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard let minutes = requestedMinutes(in: text),
              previous.durationRange.contains(minutes),
              !text.contains("?"), text.count <= 100 else { return nil }
        let durationOnly = text.range(of: #"^(?:[0-9]{1,3}\s*(?:minutter|minutt|minutes|minute|min)|(?:[1-4](?:[.,]\d{1,2})?|en|én|one)\s*(?:timer?|hours?|t|h)(?:\s*(?:og|and)?\s*\d{1,2}\s*(?:minutter|minutt|minutes|minute|min|m))?)[.!]?$"#,
            options: .regularExpression) != nil
        let correction = ["jeg ba om", "jeg mente", "jeg vil ha", "jeg ønsker", "gjør den", "make it", "i meant", "i asked for", "endre varighet"].contains { text.hasPrefix($0) }
        guard durationOnly || correction else { return nil }
        var next = previous
        next.minutes = minutes
        if let running = next.treadmillMinutes {
            next.treadmillMinutes = min(running, Self.maximumHybridRun(total: minutes))
        }
        next.submitted = false
        next.rememberPreferences = nil
        return next
    }

    static func prefilled(from source: String, now: Date = Date(), calendar: Calendar = .current,
                          preferences: ATHLTHCoachPreferences? = nil) -> Self {
        let text = source.lowercased()
        var intake = Self()
        intake.forTogether = isTogetherRequest(source) ? true : nil
        intake.focus = preferences?.workoutFocus ?? intake.focus
        intake.method = preferences?.workoutMethod
        intake.strengthGoal = preferences?.strengthGoal
        intake.enduranceGoal = preferences?.enduranceGoal
        if let minutes = preferences?.minutes, (15...Self.maximumTrainingMinutes).contains(minutes) { intake.minutes = minutes }
        let plan = ATHLTHCoachChatPlanIntake.prefilled(from: source, preferences: preferences)
        intake.place = plan.place == .seasonal ? .gym : plan.place
        intake.experience = plan.experience
        intake.date = calendar.startOfDay(for: now)
        if ["om en uke", "om én uke", "om 1 uke", "neste uke", "in a week", "next week"].contains(where: { text.contains($0) }) {
            intake.date = calendar.date(byAdding: .day, value: 7, to: intake.date) ?? intake.date
        } else if text.contains("i morgen") || text.contains("tomorrow") {
            intake.date = calendar.date(byAdding: .day, value: 1, to: intake.date) ?? intake.date
        }
        let recoveryRequest = ["restitusjonsøkt", "restitusjon etter", "recovery workout", "recovery after",
                               "mobilitetsøkt", "mobility session", "utstrekking", "uttøying",
                               "foam rolling", "avspenning", "pusteøvelse", "breathing exercise"].contains { text.contains($0) }
        if recoveryRequest {
            intake.focus = .recovery
            if ["pust", "avspenning", "breathing", "relaxation"].contains(where: { text.contains($0) }) {
                intake.recoveryGoal = "calm"
            } else if ["mobilitet", "mobility", "utstrekking", "uttøying"].contains(where: { text.contains($0) }) {
                intake.recoveryGoal = "mobility"
            } else if ["løp", "run"].contains(where: { text.contains($0) }) {
                intake.recoveryGoal = "post-run"
            } else if ["bein", "legs", "leg day"].contains(where: { text.contains($0) }) {
                intake.recoveryGoal = "post-legs"
            } else if ["overkropp", "upper body"].contains(where: { text.contains($0) }) {
                intake.recoveryGoal = "upper"
            } else if text.contains("foam rolling") {
                intake.recoveryGoal = "massage"
            }
            intake.minutes = 15

        } else if text.contains("rygg") || text.contains("back") { intake.focus = .back }
        else if text.contains("bryst") || text.contains("chest") { intake.focus = .chest }
        else if text.contains("skuld") || text.contains("shoulder") { intake.focus = .shoulders }
        // Match arm-training words, not substrings in "oppvarming" or
        // "warmup"; those are valid modifiers of running/walking requests.
        else if text.range(of: #"\b(?:arm(?:er|ene|en|trening(?:en)?|økt(?:en)?|muskl(?:er|ene))?|(?:over|under)arm(?:er|ene|en)?|arms|biceps|triceps)\b"#,
                           options: .regularExpression) != nil { intake.focus = .arms }
        else if ["kjerne", "core", "mage", "abs", "abdominal"].contains(where: { text.contains($0) }) { intake.focus = .core }
        else if ["lår", "bein", "legs", "thigh"].contains(where: { text.contains($0) }) { intake.focus = .legs }
        else if text.contains("løp") || text.contains("spring") || text.contains("jogg") || text.contains("running") { intake.focus = .running }
        else if text.contains("gåtur") || text.contains("walking") { intake.focus = .walking }
        else if text.contains("helkropp") || text.contains("full body") { intake.focus = .fullBody }
        // Conservative offline fallback for explicit joined muscle names.
        let words: [(MuscleGroup, [String])] = [
            (.chest, ["bryst", "chest"]), (.back, ["rygg", "back"]),
            (.shoulders, ["skuldre", "shoulders"]), (.arms, ["armer", "arms"]),
            (.biceps, ["biceps"]), (.triceps, ["triceps"]), (.legs, ["bein", "ben", "legs"]),
            (.glutes, ["sete", "glutes"]), (.core, ["kjerne", "core", "mage"])
        ]
        if !recoveryRequest, !["uten ", "ikke ", "without ", "avoid ", "unntatt "].contains(where: { text.contains($0) }),
           intake.focus != .running, intake.focus != .walking,
           text.contains(" og ") || text.contains(" and ") || text.contains(" + ") {
            let groups = words.compactMap { group, aliases in
                aliases.contains(where: { word in
                    text.range(of: "\\b" + NSRegularExpression.escapedPattern(for: word) + "\\b", options: .regularExpression) != nil
                }) ? group : nil
            }
            if (2...4).contains(groups.count) {
                intake.focus = .fullBody
                intake.muscleGroups = Set(groups)
            }
        }
        if !recoveryRequest, !["uten ", "ikke ", "without ", "avoid ", "unntatt "].contains(where: { text.contains($0) }) {
            let regions = Region.allCases.filter { region in region.aliases.contains { text.contains($0) } }
            if (1...3).contains(regions.count) {
                intake.regionalFocus = Set(regions)
                var groups = intake.muscleGroups ?? []
                if let existing = MuscleGroup(rawValue: intake.focus.rawValue), existing != .arms { groups.insert(existing) }
                groups.formUnion(regions.map(\.group))
                if groups.count <= 4 { intake.focus = .fullBody; intake.muscleGroups = groups }
            }
        }
        if let split = explicitHybridSplit(source), !recoveryRequest {
            intake.treadmillMinutes = split.running
            intake.minutes = split.running + split.strength
            if !intake.isStrengthFocus { intake.focus = .fullBody }
        } else if let minutes = requestedMinutes(in: source) {
            intake.minutes = min(intake.durationRange.upperBound, max(intake.durationRange.lowerBound, minutes))
        }
        if ["tre ", "3 ", "three "].contains(where: { text.contains($0 + "alternativ") || text.contains($0 + "økt") || text.contains($0 + "workout") }) { intake.alternatives = 3 }
        else if ["to ", "2 ", "two "].contains(where: { text.contains($0 + "alternativ") || text.contains($0 + "økt") || text.contains($0 + "workout") }) { intake.alternatives = 2 }
        intake.ownOnly = text.contains("mine øvelser") || text.contains("my exercises")
        switch ATHLTHUniversalCoachPolicy.intent(goal: text) {
        case .hypertrophy: intake.strengthGoal = "hypertrophy"
        case .maximalStrength: intake.strengthGoal = "maximal strength"
        case .general: break
        }
        if intake.focus == .running || intake.focus == .walking {
            if intake.focus == .running && ["bakke", "hill"].contains(where: { text.contains($0) }) { intake.enduranceGoal = "hills" }
            else if intake.focus == .running && ["terskel", "threshold"].contains(where: { text.contains($0) }) { intake.enduranceGoal = "threshold" }
            else if ["langtur", "long run", "long walk", "lang gåtur"].contains(where: { text.contains($0) }) { intake.enduranceGoal = "longEasy" }
            else if ["intervall", "interval", "vo2", "vo₂"].contains(where: { text.contains($0) }) { intake.enduranceGoal = "intervals" }
            else if ["utholdenhet", "steady"].contains(where: { text.contains($0) }) { intake.enduranceGoal = "steady" }
            else if ["rolig", "restitusjon", "easy", "recovery"].contains(where: { text.contains($0) }) { intake.enduranceGoal = "easy" }
        }
        if text.contains("emom") { intake.method = .emom }
        else if text.contains("amrap") { intake.method = .amrap }
        else if text.contains("sirkel") || text.contains("circuit") { intake.method = .circuit }
        else if text.contains("supersett") || text.contains("superset") { intake.method = .superset }
        intake.minutes = min(intake.durationRange.upperBound, max(intake.durationRange.lowerBound, intake.minutes))
        if !intake.activeMuscleGroups.isEmpty || intake.treadmillMinutes != nil { intake.method = .traditional }
        if intake.treadmillMinutes != nil { intake.alternatives = 1 }
        return intake
    }
}

struct ATHLTHCoachChatWorkoutDraft: Codable, Hashable, Identifiable {
    var id = UUID()
    let workout: PlannedSession
    let date: Date
    var used = false
    var forTogether: Bool? = nil
    var requestedMinutes: Int? = nil
    var personalEstimateMinutes: Int? = nil
    /// Set for a workout that is divided between running and strength.
    var requestedRunMinutes: Int? = nil

    /// Ground the explanation in the executable recipe, never a generated
    /// health claim or an assumed personal training load.
    var recipeReason: String {
        let blocks = workout.resolvedWorkoutBlocks
        let movements = Set(blocks.filter { $0.resolvedPhase == .main && $0.kind == .exercise }.compactMap(\.exerciseID)).count
        var reasons: [String] = []
        if movements > 0 {
            reasons.append(ATHLTHLocalization.choose(english: "\(movements) distinct main exercises.", norwegian: "\(movements) ulike øvelser i hoveddelen."))
        }
        if let sets = setReason(blocks) { reasons.append(sets) }
        if blocks.contains(where: { $0.resolvedPhase == .warmup }) {
            reasons.append(ATHLTHLocalization.choose(english: "Includes preparation before the main work.", norwegian: "Inneholder oppvarming før hoveddelen."))
        }
        if blocks.contains(where: { $0.resolvedPhase == .cooldown }) {
            reasons.append(ATHLTHLocalization.choose(english: "Includes a cooldown.", norwegian: "Inneholder avslutning."))
        }
        if workout.kind == .strength, blocks.contains(where: { $0.targetWeightKilograms != nil }) {
            reasons.append(ATHLTHLocalization.choose(english: "Any suggested weights should be reviewed before training.", norwegian: "Eventuelle vektforslag bør vurderes før trening."))
        }
        return reasons.joined(separator: " ")
    }

    private func setReason(_ blocks: [WorkoutTemplateBlock]) -> String? {
        let sets = blocks.filter {
            $0.resolvedPhase == .main && $0.kind == .exercise && $0.groupID == nil && ($0.repetitions ?? 0) > 0
        }.map { $0.setCount ?? 1 }
        guard let fewest = sets.min(), let most = sets.max(), fewest >= 2 else { return nil }
        let amount = fewest == most ? "\(most)" : "\(fewest)–\(most)"
        let why = most > 2 ? "" : ATHLTHLocalization.choose(
            english: ", because time is short or the day should be easy", norwegian: ", fordi tiden er knapp eller dagen bør være lett")
        return ATHLTHLocalization.choose(
            english: "\(amount) sets per exercise\(why). ACSM advises 2–3 sets for strength.",
            norwegian: "\(amount) sett per øvelse\(why). ACSM anbefaler 2–3 sett for styrke.")
    }

    var durationDescription: String? {
        guard let requestedMinutes, let actual = workout.durationMinutes,
              actual < requestedMinutes - 3 else { return nil }
        let summary = ATHLTHLocalization.choose(
            english: "Requested \(requestedMinutes) min · estimated \(actual) min",
            norwegian: "Ønsket \(requestedMinutes) min · estimert \(actual) min")
        if workout.kind == .running || workout.kind == .walking {
            return summary + "\n" + ATHLTHLocalization.choose(
                english: "Coach uses recent recorded endurance exposure and your selected phases rather than adding artificial intervals to fill the requested time.",
                norwegian: "Coach tar hensyn til registrert utholdenhetstrening og valgte faser, fremfor å fylle tiden med kunstige intervaller.")
        }
        if let requestedRunMinutes {
            let seconds = workout.resolvedWorkoutBlocks.filter { $0.kind == .run }.reduce(0.0) { $0 + ($1.durationSeconds ?? 0) }
            let planned = Int((seconds / 60).rounded())
            if planned < requestedRunMinutes {
                return summary + "\n" + ATHLTHLocalization.choose(
                    english: "Running is \(planned) min instead of \(requestedRunMinutes), based on how long you have run recently.",
                    norwegian: "Løpingen er \(planned) min i stedet for \(requestedRunMinutes), ut fra hvor lenge du har løpt i det siste.")
            }
        }
        guard workout.kind == .strength else { return summary }
        let steps = workout.resolvedWorkoutBlocks.expandedForExecution()
        let working = steps.filter { $0.kind == .exercise && $0.resolvedPhase == .main }
        guard !working.isEmpty else { return summary }
        let rest = steps.filter { $0.kind == .rest }.reduce(0.0) { $0 + ($1.durationSeconds ?? 0) }
        guard rest.isFinite, (0...86400).contains(rest) else { return summary }
        let pause = Int((rest / 60).rounded())
        return summary + "\n" + ATHLTHLocalization.choose(
            english: "The plan fits \(working.count) work sets and about \(pause) min of rest. No extra sets were added just to fill time.",
            norwegian: "Økten har \(working.count) arbeidssett og ca. \(pause) min pause. Coach legger ikke inn ekstra sett bare for å fylle tiden.")
    }
}

enum ATHLTHCoachLibraryGate {
    static func hasOnlyLibraryReferences(_ workout: PlannedSession, library: [ExerciseLibraryEntry]) -> Bool {
        hasOnlyLibraryReferences(workout, ids: Set(library.map(\.id)))
    }

    static func hasOnlyLibraryReferences(_ workout: PlannedSession, ids: Set<UUID>) -> Bool {
        workout.exercises.allSatisfy { $0.exerciseID.map(ids.contains) == true } &&
            workout.resolvedWorkoutBlocks.allSatisfy { block in
                if let id = block.exerciseID { return ids.contains(id) }
                if ATHLTHFreeStrengthRecipePolicy.isPortableCoachWarmup(block) { return true }
                // These four native cardio movements have canonical portable
                // slugs even when the exercise catalog has not loaded.
                // Unknown slugs, custom snapshots and strength exercises
                // must still resolve to an authorized library ID.
                if block.kind == .run, block.exerciseSnapshot == nil,
                   block.routeID == nil,
                   block.exerciseSlug == ATHLTHIntervalCardioExercise(block: block).slug {
                    return true
                }
                if block.kind == .exercise || block.exerciseSlug != nil || block.exerciseSnapshot != nil {
                    return false
                }
                return true // generic time/rest instructions are not library exercises
            }
    }
}

@MainActor
enum ATHLTHCoachChatWorkoutFactory {
    private static func isStaticCore(_ entry: ExerciseLibraryEntry) -> Bool {
        let identifiers: Set<String> = [
            "plank", "side-plank", "hollow-body-hold",
            "athlth-native-plank", "athlth-native-side-plank",
            "athlth-native-hollow-body-hold", "athlth-native-weighted-plank",
            "athlth-native-short-side-plank"
        ]
        return entry.sourceIdentifier.map(identifiers.contains) ?? false
    }

    /// A name resolves only to one real library identity. Ambiguous and
    /// missing names are never guessed. The caller supplies the eligible pool.
    static func resolveExerciseNames(_ names: [String], in library: [ExerciseLibraryEntry]) -> Set<UUID>? {
        guard names.count <= 6 else { return nil }
        var result = Set<UUID>()
        for name in names {
            let key = ATHLTHExerciseReferenceResolver.key(name)
            guard !key.isEmpty else { return nil }
            let matches = Set(library.filter {
                [ $0.canonicalName, $0.exercise.name ].map(ATHLTHExerciseReferenceResolver.key).contains(key)
            }.map(\.id))
            guard matches.count == 1, let id = matches.first else { return nil }
            result.insert(id)
        }
        return result
    }

    /// Only recorded load is eligible. Missing groups and ready groups are neutral.
    /// A soft penalty preserves the requested focus, equipment and movement quality.
    static func recoveryPenalty(primary: [String], secondary: [String], muscles: [RecoveryAIMuscleInput]) -> Double {
        let primaryGroups = Set(primary.compactMap(MuscleRecoveryEngine.normalizedMuscleGroup))
        let secondaryGroups = Set(secondary.compactMap(MuscleRecoveryEngine.normalizedMuscleGroup)).subtracting(primaryGroups)
        return muscles.reduce(0.0) { worst, item in
            guard (0..<MuscleRecoveryStatus.readyPercent).contains(item.recoveryPercent) else { return worst }
            let weight = primaryGroups.contains(item.name) ? 1.0 : secondaryGroups.contains(item.name) ? 0.5 : 0
            return max(worst, Double(MuscleRecoveryStatus.readyPercent - item.recoveryPercent) * 0.15 * weight)
        }
    }

    static func makeDrafts(_ intake: ATHLTHCoachChatWorkoutIntake, library: [ExerciseLibraryEntry], history: [StrengthWorkoutLog] = [],
                           aerobicEvidence: [ATHLTHCoachMode: ATHLTHUniversalCoachPolicy.AerobicEvidence] = [:],
                           favoriteExerciseIDs: Set<UUID> = [],
                           excludedExerciseIDs: Set<UUID> = [],
                           recoveryMuscles: [RecoveryAIMuscleInput] = [],
                           complementing existing: [WorkoutTemplateBlock] = []) -> [ATHLTHCoachChatWorkoutDraft] {
        guard (1...3).contains(intake.alternatives),
              intake.durationRange.contains(intake.minutes),
              intake.date >= Calendar.current.startOfDay(for: Date()) else { return [] }
        if let requestedRun = intake.treadmillMinutes {
            guard intake.isStrengthFocus, intake.place == .gym, intake.forTogether != true,
                  intake.alternatives == 1, (ATHLTHCoachChatWorkoutIntake.minimumHybridRun...ATHLTHCoachChatWorkoutIntake.maximumHybridRun(total: intake.minutes)).contains(requestedRun) else { return [] }
            // The budget starts at five minutes. A shorter run was chosen as such.
            let runMinutes = min(requestedRun, ATHLTHUniversalCoachPolicy.aerobicBudget(
                requested: requestedRun, evidence: aerobicEvidence[.running]))
            guard let run = ATHLTHHybridWorkoutLaunchPlan.quickTreadmillPart(minutes: runMinutes) else { return [] }
            var strengthIntake = intake
            strengthIntake.treadmillMinutes = nil
            strengthIntake.minutes = intake.minutes - requestedRun
            strengthIntake.method = .traditional
            guard let strength = makeDrafts(strengthIntake, library: library, history: history,
                aerobicEvidence: aerobicEvidence, favoriteExerciseIDs: favoriteExerciseIDs,
                excludedExerciseIDs: excludedExerciseIDs, recoveryMuscles: recoveryMuscles).first else { return [] }
            let strengthBlocks = strength.workout.resolvedWorkoutBlocks.filter {
                !($0.kind == .note && $0.resolvedPhase == .cooldown)
            }
            guard let prepared = ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(strengthBlocks,
                kind: .strength, include: true, skip: false, maximumMinutes: strengthIntake.minutes),
                prepared.allSatisfy({ $0.kind == .exercise || $0.kind == .rest }) else { return [] }
            let runBlocks = run.resolvedWorkoutBlocks.map { block -> WorkoutTemplateBlock in
                var copy = block
                copy.notes = ATHLTHLocalization.choose(english: "Easy conversational pace; begin gradually.", norwegian: "Rolig pratetempo. Start gradvis.")
                copy.targetEffortRPE = 3
                return copy
            }
            let blockedCardio = Set(excludedExerciseIDs.map { ATHLTHCoachPreferences.canonicalExerciseID($0) })
            let allowedCardio = library.filter { entry in
                !blockedCardio.contains(ATHLTHCoachPreferences.canonicalExerciseID(entry.id))
            }
            guard let boundRun = ATHLTHUniversalCoachPolicy.bindCoachCardio(runBlocks, library: allowedCardio) else { return [] }
            let adaptedPreparation = ATHLTHUniversalCoachPolicy.preparationAfterEasyCardio(prepared, cardio: boundRun)
            let blocks = (boundRun + adaptedPreparation).enumerated().map {
                ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1)
            }
            guard let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks),
                  seconds <= Double(intake.minutes * 60) else { return [] }
            var workout = strength.workout
            ATHLTHUnifiedWorkout.apply(blocks: blocks,
                title: ATHLTHLocalization.choose(english: "Treadmill + strength", norwegian: "Tredemølle + styrke") + " · " + intake.workoutFocusTitle,
                routeID: nil, estimatedMinutes: Int(ceil(seconds / 60)), to: &workout)
            guard ATHLTHHybridWorkoutLaunchPlan.parts(for: workout) != nil,
                  ATHLTHUniversalCoachPolicy.passesRecipeQualityGate(workout, libraryIDs: Set(library.map(\.id)),
                    maximumMinutes: intake.minutes) else { return [] }
            return [ATHLTHCoachChatWorkoutDraft(workout: workout, date: intake.date, requestedMinutes: intake.minutes,
                requestedRunMinutes: requestedRun)]
        }
        if intake.hasExerciseConstraints && [.running, .walking, .recovery].contains(intake.focus) { return [] }
        if intake.focus == .recovery {
            // Only authored guides; no invented exercises or individual medical claims.
            // Do not use personal health or partner data to generate shared sessions.
            guard !intake.ownOnly else { return [] }
            return ATHLTHRecoveryCoachRecipes.drafts(intake)
        }
        // A shared recipe may be accepted by an athlete whose experience,
        // equipment and consent are unknown. Never infer their ability from
        // the initiating account or disclose personal prescribed loads.
        let shared = intake.forTogether == true
        let history = shared ? [] : history
        let favoriteExerciseIDs = shared ? Set<UUID>() : Set(favoriteExerciseIDs.map {
            ATHLTHCoachPreferences.canonicalExerciseID($0)
        })
        let aerobicEvidence = shared ? [:] : aerobicEvidence
        let blocked = Set(excludedExerciseIDs.map { ATHLTHCoachPreferences.canonicalExerciseID($0) })
        let allowPortableCardio = library.isEmpty && blocked.isEmpty
        // What the current workout already trains, read before its exercises
        // are filtered out of the library below.
        let existingWork = existing.filter { $0.kind == .exercise && $0.resolvedPhase == .main }
        let existingPatterns = Set(existingWork.map {
            ATHLTHUniversalCoachPolicy.movementPattern(name: $0.title,
                primaryMuscles: $0.exerciseSnapshot?.primaryMuscles.joined(separator: " ") ?? "")
        })
        let existingFamilies = Set(existingWork.compactMap { block in
            ATHLTHExerciseReferenceResolver.resolve(block, in: library).map(ATHLTHUniversalCoachPolicy.strengthFamily)
        })
        var existingSets: [String: Int] = [:]
        for block in existingWork {
            for muscle in Set(ATHLTHCoachStrengthComparableHistory.doseMuscleKeys(block.exerciseSnapshot?.primaryMuscles ?? [])) {
                existingSets[muscle, default: 0] += max(1, block.setCount ?? 1)
            }
        }
        var seenExerciseIDs = Set<UUID>()
        let library = library.filter {
            (!shared || $0.exercise.origin == .publicCatalog) &&
            !blocked.contains(ATHLTHCoachPreferences.canonicalExerciseID($0.id)) &&
            seenExerciseIDs.insert($0.id).inserted
        }
        if intake.focus == .running || intake.focus == .walking {
            if let setup = intake.cardioSetup {
                guard let setting = setup.setting,
                      setting != .inclinedTreadmill || setup.inclinePercent.map({ $0.isFinite && (0...20).contains($0) }) == true else { return [] }
                // Exact continuous distance is a separate request, not a time
                // recipe silently relabelled as kilometers. The shared exposure
                // gate still controls automatic recommendations.
                if let km = setup.distanceKilometers {
                    guard intake.focus == .running, (0.5...50).contains(km),
                          setting != .inclinedTreadmill,
                          let evidence = aerobicEvidence[.running],
                          evidence.hasRegularExposure, !evidence.reviewBeforeExtending,
                          km * 1000 <= evidence.longestDistanceMeters else { return [] }
                    let distancePurpose: ATHLTHUniversalCoachPolicy.EndurancePreference =
                        intake.enduranceGoal == "steady" ? .steady : .easy
                    var blocks = ATHLTHUniversalCoachPolicy.runningRecipe(requested: intake.minutes,
                        evidence: evidence, speedFocus: false, purpose: distancePurpose, outdoorsConfirmed: setting == .outdoor)
                    let mains = blocks.indices.filter { blocks[$0].resolvedPhase == .main && blocks[$0].cardioActivity != .walking }
                    guard mains.count == 1, let index = mains.first else { return [] }
                    blocks[index].durationSeconds = nil
                    blocks[index].distanceMeters = km * 1000
                    blocks = blocks.filter { (setup.warmup || $0.resolvedPhase != .warmup) && (setup.cooldown || $0.resolvedPhase != .cooldown) }
                    for i in blocks.indices { blocks[i].isIndoor = setting != .outdoor }
                    guard let bound = ATHLTHUniversalCoachPolicy.bindCoachCardio(blocks,
                        library: library, allowPortable: allowPortableCardio) else { return [] }
                    blocks = bound
                    blocks = blocks.enumerated().map { ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1) }
                    guard let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks),
                          seconds.isFinite, seconds > 0,
                          seconds <= Double(ATHLTHUniversalCoachPolicy.aerobicBudget(requested: intake.minutes, evidence: evidence) * 60) else { return [] }
                    let minutes = Int(ceil(seconds / 60))
                    var workout = PlannedSession(id: UUID(), title: intake.focus.title, kind: .running,
                        scheduledStart: nil, durationMinutes: minutes, targetDistanceKilometers: nil,
                        targetPaceSecondsPerKilometer: nil, routeID: nil, exercises: [], notes: nil)
                    let distanceTitle = distancePurpose == .steady
                        ? ATHLTHLocalization.choose(english: "Steady distance run", norwegian: "Jevnt distanseløp")
                        : ATHLTHLocalization.choose(english: "Easy distance run", norwegian: "Rolig distanseløp")
                    ATHLTHUnifiedWorkout.apply(blocks: blocks, title: distanceTitle + " · " + String(format: "%g", km) + " km",
                        routeID: nil, estimatedMinutes: minutes, to: &workout)
                    guard ATHLTHUniversalCoachPolicy.passesRecipeQualityGate(workout, libraryIDs: Set(library.map(\.id)), maximumMinutes: intake.minutes) else { return [] }
                    return [ATHLTHCoachChatWorkoutDraft(workout: workout, date: intake.date, forTogether: intake.forTogether, requestedMinutes: nil)]
                }
            }
            // Multiple options are independently generated by the same
            // evidence-limited policy, with distinct recipes only.
            if intake.alternatives > 1 {
                let choices = [intake.enduranceGoal ?? "automatic", "easy", "steady", "intervals", "longEasy"]
                var signatures = Set<String>()
                var drafts: [ATHLTHCoachChatWorkoutDraft] = []
                for purpose in choices {
                    var option = intake
                    option.alternatives = 1
                    option.enduranceGoal = purpose == "automatic" ? nil : purpose
                    if let draft = makeDrafts(option, library: library, history: history,
                        aerobicEvidence: aerobicEvidence, favoriteExerciseIDs: favoriteExerciseIDs,
                        excludedExerciseIDs: excludedExerciseIDs, recoveryMuscles: recoveryMuscles).first {
                        let signature = draft.workout.resolvedWorkoutBlocks.map { block in
                            [String(describing: block.kind), block.exerciseSlug ?? "",
                             String(describing: block.durationSeconds),
                             String(describing: block.targetEffortRPE),
                             String(describing: block.groupKind)].joined(separator: "|")
                        }.joined(separator: ";")
                        guard signatures.insert(signature).inserted else { continue }
                        drafts.append(draft)
                        if drafts.count == intake.alternatives { break }
                    }
                }
                return drafts
            }
            // Compose the prescription using only native library movements.
            // The catalog owns the movement; the workout owns phase, time and effort.
            let kind: WorkoutKind = intake.focus == .running ? .running : .walking
            let mode: ATHLTHCoachMode = kind == .running ? .running : .walking
            let minutes = ATHLTHUniversalCoachPolicy.aerobicBudget(requested: intake.minutes, evidence: aerobicEvidence[mode])
            var workout = PlannedSession(id: UUID(), title: intake.focus.title, kind: kind,
                scheduledStart: nil, durationMinutes: minutes, targetDistanceKilometers: nil,
                targetPaceSecondsPerKilometer: nil, routeID: nil, exercises: [], notes: nil)
            if kind == .running {
                let purpose = ATHLTHUniversalCoachPolicy.EndurancePreference(rawValue: intake.enduranceGoal ?? "") ?? .automatic
                let blocks = ATHLTHUniversalCoachPolicy.runningRecipe(requested: intake.minutes,
                    evidence: aerobicEvidence[mode], speedFocus: false, purpose: purpose,
                    outdoorsConfirmed: intake.place == .outdoors)
                let title = ATHLTHUniversalCoachPolicy.runningRecipeTitle(blocks,
                    purpose: ATHLTHUniversalCoachPolicy.endurancePurpose(purpose, evidence: aerobicEvidence[mode]))
                ATHLTHUnifiedWorkout.apply(blocks: blocks, title: title, routeID: nil,
                    estimatedMinutes: minutes, to: &workout)
            } else {
                let preference = ATHLTHUniversalCoachPolicy.EndurancePreference(rawValue: intake.enduranceGoal ?? "") ?? .automatic
                let blocks = ATHLTHUniversalCoachPolicy.walkingRecipe(requested: intake.minutes,
                    evidence: aerobicEvidence[mode], preference: preference)
                let title = ATHLTHUniversalCoachPolicy.walkingRecipeTitle(blocks,
                    purpose: ATHLTHUniversalCoachPolicy.endurancePurpose(preference, evidence: aerobicEvidence[mode]))
                ATHLTHUnifiedWorkout.apply(blocks: blocks, title: title, routeID: nil,
                    estimatedMinutes: minutes, to: &workout)
            }
            if let setup = intake.cardioSetup, let setting = setup.setting {
                var blocks = workout.resolvedWorkoutBlocks.filter {
                    (setup.warmup || $0.resolvedPhase != .warmup) && (setup.cooldown || $0.resolvedPhase != .cooldown)
                }
                for i in blocks.indices where blocks[i].kind == .run {
                    blocks[i].isIndoor = setting != .outdoor
                    // Never invent an incline or increase intensity. Apply
                    // the user's explicit grade only to continuous easy work.
                    if setting == .inclinedTreadmill && blocks[i].resolvedPhase == .main {
                        blocks[i].treadmillInclinePercent = setup.inclinePercent
                    } else { blocks[i].treadmillInclinePercent = nil }
                }
                blocks = blocks.enumerated().map { ATHLTHWorkoutPhasePlacement.renumbered($0.element, sequence: $0.offset + 1) }
                guard let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks), seconds.isFinite, seconds > 0 else { return [] }
                ATHLTHUnifiedWorkout.apply(blocks: blocks, title: workout.title, routeID: nil,
                    estimatedMinutes: Int(ceil(seconds / 60)), to: &workout)
            }
            guard let bound = ATHLTHUniversalCoachPolicy.bindCoachCardio(workout.resolvedWorkoutBlocks,
                library: library, allowPortable: allowPortableCardio) else { return [] }
            workout.workoutBlocks = bound
            guard ATHLTHUniversalCoachPolicy.passesRecipeQualityGate(workout, libraryIDs: Set(library.map(\.id)),
                maximumMinutes: intake.minutes) else { return [] }
            return [ATHLTHCoachChatWorkoutDraft(workout: workout, date: intake.date, forTogether: intake.forTogether, requestedMinutes: intake.minutes)]
        }
        let groups = intake.activeMuscleGroups
        let regions = intake.activeRegions
        let method = intake.focus == .fullBody && groups.isEmpty ? intake.method ?? .traditional : .traditional
        guard groups.count <= 4 else { return [] }
        guard let excludedByName = resolveExerciseNames(intake.excludedExerciseNames ?? [], in: library) else { return [] }
        let libraryIDs = Set(library.map(\.id))
        let bodyweight = intake.place == .outdoors || intake.place == .home
        let warmupLibrary = library.filter { entry in
            guard entry.exercise.origin == .publicCatalog, entry.exercise.sharedSourceExerciseID == nil,
                  !excludedByName.contains(entry.id) else { return false }
            if entry.sourceIdentifier == ATHLTHFreeStrengthRecipePolicy.sourceSlug { return true }
            // Shared or home/outdoor preparation must not assume access to
            // a machine or band; the native free movement timer needs none.
            if bodyweight || shared {
                return !entry.exercise.equipment.isEmpty && entry.exercise.equipment.allSatisfy {
                    ["bodyweight", "body weight", "none", "no equipment", "kroppsvekt"].contains($0.lowercased())
                }
            }
            return true
        }
        let intent = ATHLTHUniversalCoachPolicy.intent(goal: intake.strengthGoal ?? "")
        let eligible = StrengthAIExerciseSelectionPolicy.available(from: library, excluding: [],
            source: intake.ownOnly && !shared ? .mine : .library,
            focuses: groups.isEmpty ? (intake.focus == .arms ? ["Biceps", "Triceps"] : intake.focus.muscle.map { [$0] } ?? []) : [], equipment: nil, includeTimed: intake.focus == .core || groups.contains(.core), primaryOnly: true,
            additionalFilter: { entry in
                // Community imports are intentionally not automatic Coach recommendations.
                guard entry.exercise.sharedSourceExerciseID == nil, !excludedByName.contains(entry.id), groups.isEmpty || groups.contains(where: { $0.matches(entry) }) else { return false }
                guard !bodyweight || (!entry.exercise.equipment.isEmpty && entry.exercise.equipment.allSatisfy({
                    ["bodyweight", "body weight", "none", "no equipment", "kroppsvekt"].contains($0.lowercased())
                })) else { return false }
                // Only opt in reviewed static core movements; do not turn
                // distance/cardio targets into strength hold prescriptions.
                if entry.exercise.snapshot.defaultStrengthTargetKind != .reps &&
                    !isStaticCore(entry) { return false }
                let difficulty = entry.difficulty?.lowercased() ?? ""
                if (shared || intake.experience == .beginner || method != .traditional) && difficulty == "advanced" { return false }
                if method == .traditional &&
                    !ATHLTHUniversalCoachPolicy.suitableTraditionalStrength(entry, requestedGoal: "") { return false }
                if method != .traditional {
                    // Timed/grouped recipes use known simple repetition-based
                    // movements, not technical lifts or ambiguous stations.
                    let name = ATHLTHExerciseReferenceResolver.key(entry.canonicalName)
                    guard entry.exercise.snapshot.defaultStrengthTargetKind == .reps,
                          !["snatch", "clean and jerk", "power clean", "deadlift", "jump", "burpee"].contains(where: { name.contains($0) })
                    else { return false }
                }
                return true
            })
        guard let namedRequired = resolveExerciseNames(intake.requiredExerciseNames ?? [], in: eligible) else { return [] }
        let required = namedRequired.union((intake.retainedExerciseIDs ?? []).subtracting(excludedByName))
        guard required.count <= 12, required.isSubset(of: Set(eligible.map(\.id))),
              required.isDisjoint(with: excludedByName),
              groups.allSatisfy({ group in eligible.contains(where: { group.matches($0) }) }),
              regions.allSatisfy({ region in eligible.contains(where: { region.matches($0) }) }) else { return [] }
        let recovery = shared ? [] : recoveryMuscles
        let level = shared ? nil : intake.recommendedDailyLevel
        guard level != .recovery else { return [] }
        let recordedDose = ATHLTHCoachStrengthComparableHistory.recentMuscleDose(history)
        let successfulKeys = ATHLTHCoachStrengthComparableHistory.successfulExerciseKeys(history)
        let timing = ATHLTHCoachStrengthComparableHistory.measuredTiming(history)
        func prescriptionFor(_ entry: ExerciseLibraryEntry, experienced: Bool) -> ATHLTHUniversalCoachPolicy.StrengthPrescription {
            let base = ATHLTHUniversalCoachPolicy.strengthPrescription(intent: intent,
                hasRecordedExperience: experienced,
                compound: ATHLTHUniversalCoachPolicy.compoundStrengthMovement(entry), minutes: intake.minutes)
            let fatigued = recoveryPenalty(primary: entry.exercise.snapshot.primaryMuscles,
                secondary: entry.exercise.snapshot.secondaryMuscles ?? [], muscles: recovery) > 0
            // An easy day or a tired muscle still lowers this to two below.
            let standard = ATHLTHUniversalCoachPolicy.StrengthPrescription(
                sets: max(base.sets, ATHLTHUniversalCoachPolicy.standardCoachSets),
                reps: base.reps, rpe: base.rpe, restSeconds: base.restSeconds)
            return ATHLTHUniversalCoachPolicy.strengthPrescriptionForDailyLevel(standard,
                level: fatigued ? .easy : level)
        }
        // A modest variety penalty only after repeated recorded exposure.
        // Never override explicit muscle/region coverage, required exercises
        // or the comparable-history progression checks.
        let recentExercisePenalty: [UUID: Double] = history.isEmpty ? [:] :
            Dictionary(uniqueKeysWithValues: eligible.map { entry in
                let count = ATHLTHCoachStrengthComparableHistory.recentExposureCount(for: entry.exercise.snapshot, history: history)
                return (entry.id, Double(min(2, max(0, count - 1))) * 3)
            })
        let ranked = eligible.enumerated().map { offset, entry in
            let primary = ATHLTHCoachStrengthComparableHistory.doseMuscleKeys(entry.exercise.primaryMuscles)
            let secondary = ATHLTHCoachStrengthComparableHistory.doseMuscleKeys(entry.exercise.secondaryMuscles)
            let dosePenalty = recordedDose.penalty(primary: primary, secondary: secondary)
            let successBonus = ATHLTHCoachStrengthComparableHistory.identityKey(for: entry.exercise.snapshot)
                .map { successfulKeys.contains($0) ? 6 : 0 } ?? 0
            return (offset: offset, entry: entry, score: Double(ATHLTHUniversalCoachPolicy.exerciseSuitability(entry, intent: intent) + successBonus - dosePenalty +
                (regions.contains(where: { $0.matches(entry) }) ? 20 : 0) +
                ATHLTHUniversalCoachPolicy.favoriteBonus(
                    id: ATHLTHCoachPreferences.canonicalExerciseID(entry.id),
                    favorites: favoriteExerciseIDs)) - recoveryPenalty(
                        primary: entry.exercise.snapshot.primaryMuscles,
                        secondary: entry.exercise.snapshot.secondaryMuscles ?? [],
                        muscles: recovery) - (recentExercisePenalty[entry.id] ?? 0))
        }
        /// Prefer a new kind of movement, and hold back on muscles that the
        /// current workout already gives plenty of sets.
        func overlapPenalty(_ entry: ExerciseLibraryEntry) -> Double {
            let sets = ATHLTHCoachStrengthComparableHistory.doseMuscleKeys(entry.exercise.primaryMuscles)
                .map { existingSets[$0, default: 0] }.max() ?? 0
            let family = existingFamilies.contains(ATHLTHUniversalCoachPolicy.strengthFamily(entry)) ? 8.0 : 0
            return family + (sets >= 9 ? 12 : sets >= 6 ? 6 : 0)
        }
        let adjusted = existingWork.isEmpty ? ranked : ranked.map {
            (offset: $0.offset, entry: $0.entry, score: $0.score - overlapPenalty($0.entry))
        }
        let candidates = adjusted.sorted {
            $0.score == $1.score ? $0.offset < $1.offset : $0.score > $1.score
        }.map(\.entry)
        let now = Date()
        let earliest = now.addingTimeInterval(-56 * 86_400)
        let recent = ATHLTHCoachStrengthComparableHistory.independentCompletedWorkouts(
            history, now: now, earliest: earliest)
        let experienced = !shared && intake.experience != .beginner &&
            recent.filter(ATHLTHCoachStrengthComparableHistory.hasWorkingSetExposure).count >= 2
        // Reserve useful preparation, and closing time in longer sessions.
        let strengthBudget = Double(intake.minutes * 60 -
            (intake.minutes >= 45 ? 660 : intake.minutes >= 20 ? 180 : 60))
        let count: Int
        switch method {
        case .circuit: count = intake.minutes >= 30 && candidates.count >= intake.alternatives + 3 ? 4 : 3
        case .superset:
            let capacity = max(0, candidates.count - intake.alternatives + 1)
            let wanted = intake.minutes >= 55 && level != .easy ? 6 : intake.minutes >= 35 ? 4 : 2
            count = min(wanted, capacity - capacity % 2)
        case .emom: count = intake.minutes >= 17 ? 3 : 2
        case .amrap: count = 3
        case .traditional:
            let fullBody = intake.focus == .fullBody && groups.isEmpty
            let broad = intake.focus == .back || intake.focus == .legs || groups.count > 1
            let available = max(0, candidates.count - intake.alternatives + 1)
            // The same set, repetition and rest prescription drives both this
            // selection estimate and the executable recipe below.
            let limit: Int
            if intake.minutes >= 45 {
                let isolatedArmFocus = groups == [.biceps] || groups == [.triceps]
                limit = isolatedArmFocus ? max(3, required.count) :
                    fullBody ? 8 : broad ? (experienced ? 8 : 7) : (experienced ? 6 : 5)
            } else {
                limit = ATHLTHUniversalCoachPolicy.singleSessionStrengthExerciseCount(
                    minutes: intake.minutes, fullBody: fullBody, broadFocus: broad || !groups.isEmpty,
                    available: available)
            }
            let eligibleCount = min(available, limit)
            var estimated = 0.0
            var workingSets = 0
            var desired = 0
            for entry in candidates.prefix(eligibleCount) {
                let prescription = prescriptionFor(entry, experienced: experienced)
                let setSeconds = isStaticCore(entry) ? (shared || intake.experience == .beginner ? 20 : 30) : prescription.reps * 4 + 15
                let cost = Double(prescription.sets * setSeconds + prescription.sets * prescription.restSeconds)
                if desired >= 2 && (estimated + cost - Double(prescription.restSeconds) > strengthBudget ||
                    workingSets + prescription.sets > 18) { break }
                estimated += cost
                workingSets += prescription.sets
                desired += 1
            }
            count = min(available, max(desired, max(required.count, groups.count)))
        }
        guard count >= 2, count >= required.count, candidates.count >= count + intake.alternatives - 1 else { return [] }
        if (method == .emom || method == .amrap) && !experienced { return [] }
        var drafts: [ATHLTHCoachChatWorkoutDraft] = []
        for variant in 0..<intake.alternatives {
            let start = min(variant * count, candidates.count - count - (intake.alternatives - 1 - variant))
            let ordered = Array(candidates[start...]) + Array(candidates[..<start])
            var entries: [ExerciseLibraryEntry]
            if !groups.isEmpty || !required.isEmpty {
                let used = Set(drafts.map { Set($0.workout.resolvedWorkoutBlocks.filter { $0.resolvedPhase == .main }.compactMap(\.exerciseID)) })
                var selected: [ExerciseLibraryEntry]?
                for offset in 0..<min(ordered.count, 24) {
                    let pool = Array(ordered[offset...]) + Array(ordered[..<offset])
                    var chosen = pool.filter { required.contains($0.id) }
                    for region in regions where !chosen.contains(where: { region.matches($0) }) {
                        if let match = pool.first(where: { region.matches($0) && !chosen.map(\.id).contains($0.id) }) {
                            chosen.append(match)
                        }
                    }
                    for group in groups where !chosen.contains(where: { group.matches($0) }) {
                        guard let match = pool.first(where: { group.matches($0) && !chosen.map(\.id).contains($0.id) }) else { continue }
                        chosen.append(match)
                    }
                    guard chosen.count <= count, groups.allSatisfy({ group in chosen.contains(where: { group.matches($0) }) }) else { continue }
                    var families = Set(chosen.map(ATHLTHUniversalCoachPolicy.strengthFamily))
                    for entry in pool where chosen.count < count && !chosen.map(\.id).contains(entry.id) {
                        if families.insert(ATHLTHUniversalCoachPolicy.strengthFamily(entry)).inserted { chosen.append(entry) }
                    }
                    for entry in pool where chosen.count < count && !chosen.map(\.id).contains(entry.id) { chosen.append(entry) }
                    if chosen.count == count && !used.contains(Set(chosen.map(\.id))) { selected = chosen; break }
                }
                guard let selected else { return [] }
                entries = selected
            } else if intake.focus == .fullBody {
                let used = Set(drafts.map { Set($0.workout.resolvedWorkoutBlocks.filter { $0.resolvedPhase == .main }.compactMap(\.exerciseID)) })
                var options: [[ExerciseLibraryEntry]] = []
                // Distinct alternatives should remain possible even if
                // different rankings initially choose the same patterns.
                for offset in 0..<min(ordered.count, 12) {
                    let rotated = Array(ordered[offset...]) + Array(ordered[..<offset])
                    let balanced = ATHLTHUniversalCoachPolicy.balancedIndices(
                        patterns: rotated.map { ATHLTHUniversalCoachPolicy.movementPattern($0) }, count: count,
                        covered: existingPatterns).map { rotated[$0] }
                    options.append(balanced)
                    if !used.contains(Set(balanced.map(\.id))) { break }
                }
                if let balanced = options.first(where: { !used.contains(Set($0.map(\.id))) }) {
                    entries = balanced
                } else {
                    let fallback = (0...(candidates.count - count)).lazy.map {
                        Array(candidates[$0..<($0 + count)])
                    }.first { !used.contains(Set($0.map(\.id))) }
                    guard let fallback else { return [] }
                    entries = fallback
                }
            } else {
                let used = Set(drafts.map { Set($0.workout.resolvedWorkoutBlocks.filter { $0.resolvedPhase == .main }.compactMap(\.exerciseID)) })
                // Keep the ranked muscle-specific shortlist, but search
                // additional rotations before rejecting a duplicate option.
                // All rotations use the same already-filtered library.
                func familySelection(_ pool: [ExerciseLibraryEntry]) -> [ExerciseLibraryEntry] {
                    var distinct: [ExerciseLibraryEntry] = []
                    var families = Set<String>()
                    for entry in pool where distinct.count < count {
                        if families.insert(ATHLTHUniversalCoachPolicy.strengthFamily(entry)).inserted {
                            distinct.append(entry)
                        }
                    }
                    let chosen = Set(distinct.map(\.id))
                    return Array((distinct + pool.filter { !chosen.contains($0.id) }).prefix(count))
                }
                var selected: [ExerciseLibraryEntry]?
                for offset in 0..<min(ordered.count, 12) {
                    let rotated = Array(ordered[offset...]) + Array(ordered[..<offset])
                    let option = familySelection(rotated)
                    if !used.contains(Set(option.map(\.id))) {
                        selected = option
                        break
                    }
                }
                if selected == nil {
                    selected = (0...(candidates.count - count)).lazy.map {
                        Array(candidates[$0..<($0 + count)])
                    }.first { !used.contains(Set($0.map(\.id))) }
                }
                guard let selected else { return [] }
                entries = selected
            }
            if method == .superset {
                // Keep requested movements first. Build as many complementary
                // pairs as the eligible library supports, without duplicate IDs.
                let preferred = entries + ordered.filter { option in !entries.contains { $0.id == option.id } }
                let protected = required.union(groups.compactMap { group in
                    entries.first { group.matches($0) }?.id
                }).union(regions.compactMap { region in entries.first { region.matches($0) }?.id })
                let pool = preferred.filter { protected.contains($0.id) } +
                    preferred.filter { !protected.contains($0.id) }
                var selection: [ExerciseLibraryEntry] = []
                for pairs in stride(from: count / 2, through: 1, by: -1) {
                    var frequencies: [String: Int] = [:]
                    var option: [ExerciseLibraryEntry] = []
                    for entry in pool where option.count < pairs * 2 {
                        let pattern = ATHLTHUniversalCoachPolicy.movementPattern(entry)
                        guard frequencies[pattern, default: 0] < pairs, !isStaticCore(entry) else { continue }
                        frequencies[pattern, default: 0] += 1
                        option.append(entry)
                    }
                    if option.count == pairs * 2 && protected.isSubset(of: Set(option.map(\.id))) {
                        selection = option
                        break
                    }
                }
                guard !selection.isEmpty else { return [] }
                entries = selection
            }
            let orderedEntries = method == .traditional
                ? ATHLTHUniversalCoachPolicy.strengthOrder(entries, priorityNames: intake.requiredExerciseNames ?? [])
                : entries
            let exercises = orderedEntries.map { entry in
                let snapshot = entry.exercise.snapshot
                let prescription = prescriptionFor(entry, experienced: experienced)
                let fatigue = recoveryPenalty(primary: snapshot.primaryMuscles,
                    secondary: snapshot.secondaryMuscles ?? [], muscles: recovery) > 0
                let progression = method == .traditional && !isStaticCore(entry) && !fatigue && level != .easy
                    ? ATHLTHCoachStrengthComparableHistory.nextRepetitionTarget(for: snapshot,
                        history: recent, sets: prescription.sets, reps: prescription.reps,
                        allowAdditionalRep: intent != .maximalStrength && (level == nil || level == .progression)) : nil
                return PlannedExercise(id: UUID(), exerciseID: entry.id, embeddedExercise: snapshot,
                    sets: method == .traditional ? prescription.sets : 1, reps: progression?.reps ?? prescription.reps,
                    targetWeightKilograms: progression?.weightKg, targetRPE: prescription.rpe,
                    restSeconds: prescription.restSeconds,
                    notes: progression?.addedRep == true ? ATHLTHLocalization.choose(
                        english: "Review one additional repetition at the same recorded load.", norwegian: "Vurder én ekstra repetisjon med samme registrerte belastning.") : progression != nil ? ATHLTHLocalization.choose(
                        english: "Suggested load from comparable completed sets. Adjust before training if needed.",
                        norwegian: "Forslag til vekt basert på sammenlignbare, gjennomførte sett. Juster ved behov før trening.") : nil)
            }
            let title = (method == .traditional ? intake.workoutFocusTitle : intake.workoutFocusTitle + " · " + method.title)
                + (intake.alternatives > 1 ? " · \(variant + 1)" : "")
            var workout = PlannedSession(id: UUID(), title: title, kind: .strength,
                scheduledStart: nil, durationMinutes: intake.minutes, targetDistanceKilometers: nil,
                targetPaceSecondsPerKilometer: nil, routeID: nil, exercises: exercises, notes: nil)
            let timedIDs = Set(entries.filter { isStaticCore($0) }.map(\.id))
            // One row per exercise with its own sets and rest, like every
            // other exercise in the workout builder.
            var blocks = method == .traditional
                ? ATHLTHUniversalCoachPolicy.uniformStrengthBlocks(exercises)
                : ATHLTHUnifiedWorkout.editorBlocks(from: workout)
            for index in blocks.indices where blocks[index].kind == .exercise {
                guard let id = blocks[index].exerciseID, timedIDs.contains(id) else { continue }
                blocks[index].repetitions = nil
                blocks[index].durationSeconds = shared || intake.experience == .beginner ? 20 : 30
                blocks[index].targetEffortRPE = nil
            }
            if method == .traditional {
                // Fit the actual executable session rather than the calendar
                // duration. Requested movements and muscles are never dropped.
                let covering = groups.compactMap { group in orderedEntries.first { group.matches($0) }?.id } +
                    regions.compactMap { region in orderedEntries.first { region.matches($0) }?.id }
                blocks = ATHLTHUniversalCoachPolicy.fitCoachStrength(
                    blocks, budgetSeconds: strengthBudget,
                    shortensRest: intake.minutes < 45 && intent != .maximalStrength,
                    keeping: required.union(covering))
                guard !blocks.isEmpty else { return [] }
                blocks = ATHLTHUniversalCoachPolicy.traditionalStrengthPreparation(blocks, minutes: intake.minutes)
                guard let prepared = ATHLTHUniversalCoachPolicy.singleWorkoutPreparation(
                    blocks, kind: .strength, include: false, skip: false,
                    maximumMinutes: intake.minutes) else { return [] }
                blocks = prepared
                if intake.minutes >= 45,
                   let used = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks) {
                    let finish = min(180, floor((Double(intake.minutes * 60) - used) / 30) * 30)
                    if finish >= 120 {
                        blocks.append(WorkoutTemplateBlock(sequence: blocks.count + 1, kind: .note,
                            title: ATHLTHLocalization.choose(english: "Easy cooldown", norwegian: "Rolig avslutning"),
                            exerciseSlug: nil, distanceMeters: nil, repetitions: nil, durationSeconds: finish,
                            targetWeightKilograms: nil, loadNote: nil,
                            notes: ATHLTHLocalization.choose(english: "Relax, move comfortably and gradually lower effort.",
                                norwegian: "Senk intensiteten gradvis og beveg deg rolig."), phase: .cooldown))
                    }
                }
            }
            if method != .traditional {
                let stations = blocks.filter { $0.kind == .exercise && $0.resolvedPhase == .main }
                let patterns = Set(entries.map { ATHLTHUniversalCoachPolicy.movementPattern($0) })
                // Avoid a circuit/superset composed solely of one muscle or
                // multiple variants of the same movement.
                guard patterns.subtracting(["accessory"]).count >= (method == .superset ? 2 : min(count, 3)) else { return [] }
                switch method {
                case .circuit, .superset:
                    let kind: WorkoutBlockGroupKind = method == .circuit ? .circuit : .superset
                    let buildVolume = experienced && level != .easy
                    let rounds = buildVolume && intake.minutes >= 45 && method == .circuit ? 4 : buildVolume && intake.minutes >= 25 ? 3 : 2
                    // The shared policy owns the entire chronological recipe.
                    // Keep the chat's shorter phase budget without adding
                    // another warm-up/cooldown around the returned workout.
                    let restSeconds = kind == .circuit
                        ? ATHLTHUniversalCoachPolicy.circuitRoundRestSeconds(
                            intent: intent, hasRecordedExperience: experienced, targetRPE: 6,
                            stationCount: stations.count)
                        : 75
                    if kind == .superset {
                        blocks = ATHLTHUniversalCoachPolicy.pairedStrength(stations,
                            patterns: entries.map { ATHLTHUniversalCoachPolicy.movementPattern($0) },
                            rounds: rounds, restSeconds: restSeconds, minutes: intake.minutes,
                            warmupSeconds: 180, cooldownSeconds: 120)
                    } else {
                        for dose in stride(from: rounds, through: 2, by: -1) {
                            blocks = ATHLTHUniversalCoachPolicy.groupedStrength(
                                stations, method: kind, rounds: dose, restSeconds: restSeconds,
                                warmupSeconds: 180, cooldownSeconds: 120)
                            if let duration = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks),
                               duration <= Double(intake.minutes * 60) { break }
                        }
                    }
                case .emom, .amrap:
                    blocks = ATHLTHUniversalCoachPolicy.timedStrength(stations,
                        method: method == .emom ? .emom : .amrap,
                        hasRecordedExperience: experienced, minutes: intake.minutes)
                case .traditional: break
                }
                guard !blocks.isEmpty, ATHLTHPlanDraftValidator.timedGroupIssues(blocks).isEmpty else { return [] }
            }
            if level == .easy || level == .normal {
                let ceiling = level == .easy ? 6 : 7
                for index in blocks.indices where blocks[index].kind == .exercise {
                    blocks[index].targetEffortRPE = min(blocks[index].targetEffortRPE ?? ceiling, ceiling)
                    if level == .easy { blocks[index].targetWeightKilograms = nil }
                }
            }
            blocks = ATHLTHUniversalCoachPolicy.executableGeneralStrengthPreparation(
                blocks, library: warmupLibrary, rowingAvailable: intake.place == .gym && !shared, history: history)
            // Warm-up must not satisfy the requested working-muscle coverage.
            let finalIDs = Set(blocks.filter { $0.resolvedPhase == .main }.compactMap(\.exerciseID))
            guard required.isSubset(of: finalIDs), excludedByName.isDisjoint(with: finalIDs),
                  groups.allSatisfy({ group in entries.contains(where: { finalIDs.contains($0.id) && group.matches($0) }) }),
                  regions.allSatisfy({ region in entries.contains(where: { finalIDs.contains($0.id) && region.matches($0) }) }),
                  let seconds = ATHLTHWorkoutDurationEstimator.previewSeconds(for: blocks),
                  seconds <= Double(intake.minutes * 60) else { return [] }
            ATHLTHUnifiedWorkout.apply(blocks: blocks, title: title, routeID: nil,
                estimatedMinutes: Int(ceil(seconds / 60)), to: &workout)
            guard !drafts.contains(where: { Set($0.workout.resolvedWorkoutBlocks.filter { $0.resolvedPhase == .main }.compactMap(\.exerciseID)) == finalIDs }),
                  ATHLTHWorkoutExerciseBinding.bind(&workout, library: library).isReady,
                  ATHLTHUniversalCoachPolicy.passesRecipeQualityGate(workout, libraryIDs: libraryIDs,
                    maximumMinutes: intake.minutes) else { return [] }
            let personalMinutes = method == .traditional
                ? ATHLTHCoachStrengthComparableHistory.personalizedSeconds(workout.resolvedWorkoutBlocks, timing: timing)
                    .map { Int(ceil($0 / 60)) } : nil
            drafts.append(ATHLTHCoachChatWorkoutDraft(workout: workout, date: intake.date,
                forTogether: intake.forTogether, requestedMinutes: intake.minutes, personalEstimateMinutes: personalMinutes))
        }
        return drafts
    }
}


/// Explicit recovery requests use the shared authored wellness catalog.
/// A duration is a budget, not a reason to extend a single stretch for minutes.
@MainActor
enum ATHLTHRecoveryCoachRecipes {
    static func drafts(_ intake: ATHLTHCoachChatWorkoutIntake) -> [ATHLTHCoachChatWorkoutDraft] {
        let preferred: [String]
        switch intake.recoveryGoal {
        case "calm": preferred = ["calm", "bedtime"]
        case "mobility": preferred = ["morning", "hips-back"]
        case "post-run": preferred = ["post-run", "morning", "calm"]
        case "post-legs": preferred = ["post-legs", "hips-back", "calm"]
        case "upper": preferred = ["upper", "morning", "calm"]
        case "massage": preferred = ["upper", "post-legs"]
        default: preferred = ["morning", "calm", "hips-back"]
        }
        let budget = intake.minutes * 60
        let candidates = preferred.compactMap { key in
            ATHLTHRecoveryRecipe.all.first { $0.slug == "athlth-recovery-" + key }
        }
        return candidates.prefix(intake.alternatives).compactMap { recipe in
            var steps: [ATHLTHRecoveryRecipeStep] = []
            var remaining = budget
            for step in recipe.steps {
                guard let guide = step.guide else { continue }
                // Coach has no verified equipment list in this flow.
                // Exclude roller/bicycle requirements rather than assume access.
                guard !guide.id.hasPrefix("roll-"), guide.id != "easy-cycle" else { continue }
                guard remaining >= 30 else { break }
                let seconds = min(remaining, min(step.seconds, guide.seconds))
                steps.append(ATHLTHRecoveryRecipeStep(guideID: guide.id, seconds: seconds))
                remaining -= seconds
            }
            // Fill the remaining requested time with gentle, equipment-free
            // movement or natural breathing, never prolonged static stretching.
            let fillerID = intake.recoveryGoal == "calm" ? "mindful-calm" : "easy-movement"
            while remaining >= 15 {
                let seconds = min(remaining, 300)
                steps.append(ATHLTHRecoveryRecipeStep(guideID: fillerID, seconds: seconds))
                remaining -= seconds
            }
            guard !steps.isEmpty else { return nil }
            var workout = ATHLTHRecoveryPlannedWorkoutFactory.make(
                mode: .combined, steps: steps, date: intake.date, title: recipe.title,
                notes: ATHLTHLocalization.choose(english: "Optional gentle activity. Adjust or rest if needed.",
                                                 norwegian: "Frivillig rolig aktivitet. Tilpass eller hvil ved behov.")
            )
            workout.scheduledStart = nil
            return ATHLTHCoachChatWorkoutDraft(workout: workout, date: intake.date, forTogether: intake.forTogether, requestedMinutes: intake.minutes)
        }
    }
}
