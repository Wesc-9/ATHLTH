import Foundation

/// Bundled, attributed import of Zoned's MIT-licensed training content.
/// All active sessions use the app's standard five HRmax zones.
/// The original six-zone content stays in the attributed source JSON snapshot.
/// Running pace examples from Zoned are NOT individualized pace prescriptions.
enum ATHLTHZonedPlanLibrary {
    struct Plan: Decodable, Sendable {
        let id: String
        let nameEn: String
        let descriptionEn: String
        let difficulty: String
        let sessionsPerWeek: Int
        let totalWeeks: Int
        let raceDistance: String?
        let tags: [String]
        let weeks: [Week]
    }

    struct Week: Decodable, Sendable {
        let weekNumber: Int
        let phase: String
        let isRecoveryWeek: Bool
        let volumePercent: Double?
        let targetKm: Double?
        let targetLongRunKm: Double?
        let weeklyLoadScore: Double?
        let sessions: [Session]
    }

    struct PaceNote: Decodable, Sendable {
        let zone: String
        let paceMinKm: Double?
        let paceMaxKm: Double?
        let descriptionEn: String?
    }

    struct Session: Decodable, Sendable {
        let dayOfWeek: Int
        let workoutId: String
        let sessionType: String
        let isKeySession: Bool
        let isSuggestion: Bool?
        let estimatedDurationMin: Int?
        let targetDurationMin: Int?
        let targetDistanceKm: Double?
        let loadScore: Double?
        let scaledRepetitions: Int?
        let notesEn: String?
        let paceNotes: [PaceNote]?
    }

    struct Step: Decodable, Sendable {
        let kind: String
        let descriptionEn: String?
        let durationSec: Double?
        let distanceM: Double?
        let distanceKm: Double?
        let zone: String?
        let vmaPercent: Double?
        let intensityType: String?
        let role: String?
        let elevationGainM: Double?
        let gradientPercent: Double?
        let terrainType: String?
        let count: Int?
        let steps: [Step]?
        let between: [Step]?
    }

    struct Duration: Decodable, Sendable {
        let min: Int
        let max: Int
    }

    struct Environment: Decodable, Sendable {
        let requiresHills: Bool?
        let requiresTrack: Bool?
        let prefersFlat: Bool?
        let prefersSoft: Bool?
    }

    struct Workout: Decodable, Sendable {
        let id: String
        let discipline: String?
        let nameEn: String
        let descriptionEn: String
        let category: String
        let sessionType: String
        let targetSystem: String?
        let difficulty: String
        let typicalDuration: Duration?
        let environment: Environment?
        let warmupStructure: [Step]?
        let mainSetStructure: [Step]?
        let cooldownStructure: [Step]?
        let coachingTipsEn: [String]?
        let commonMistakesEn: [String]?
    }

    private static func load<T: Decodable>(_ type: T.Type, files: [String]) -> [T] {
        let decoder = JSONDecoder()
        return files.flatMap { name -> [T] in
            guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let result = try? decoder.decode([T].self, from: data) else {
                return []
            }
            return result
        }
    }

    static let plans: [Plan] = load(Plan.self, files: ["ZonedPlansA", "ZonedPlansB"])
    static let workouts: [Workout] = load(Workout.self, files: ["ZonedWorkoutsA", "ZonedWorkoutsB"])
    private static let workoutsByID: [String: Workout] =
        Dictionary(uniqueKeysWithValues: workouts.map { ($0.id, $0) })

    /// Read source coaching notes without inventing them from a preview title.
    /// This lookup stays offline and is shared by iPhone and iPad.
    static func workout(forCatalogSlug slug: String) -> Workout? {
        guard slug.hasPrefix("zoned-") else { return nil }
        return workoutsByID[String(slug.dropFirst("zoned-".count)).uppercased()]
    }

    static func plan(for catalogSlug: String) -> Plan? {
        guard catalogSlug.hasPrefix("zoned-") else { return nil }
        let sourceID = String(catalogSlug.dropFirst("zoned-".count))
        return plans.first { $0.id == sourceID }
    }

    static var catalogEntries: [TrainingPlanCatalogEntry] {
        plans.enumerated().map { index, source in
            let pattern = (source.weeks.first?.sessions ?? [])
                .filter { $0.isSuggestion != true }
                .sorted { weekday($0.dayOfWeek) < weekday($1.dayOfWeek) }
                .map { blueprint($0.sessionType) }
            let level: String
            switch source.difficulty {
            case "beginner": level = ATHLTHLocalization.choose(english: "Beginner", norwegian: "Nybegynner")
            case "advanced", "elite": level = ATHLTHLocalization.choose(english: "Advanced", norwegian: "Avansert")
            default: level = ATHLTHLocalization.choose(english: "Intermediate", norwegian: "Middels")
            }
            let title = ATHLTHZonedLocalization.planTitle(source.id, english: source.nameEn)
            let goal = source.raceDistance.map { "Run \($0)" } ??
                ATHLTHLocalization.choose(english: "Build running fitness", norwegian: "Bygg løpeform")
            return TrainingPlanCatalogEntry(
                id: UUID(uuidString: String(format: "B3000000-0000-0000-0000-%012d", index + 1))!,
                slug: "zoned-\(source.id)",
                title: title,
                summary: ATHLTHZonedLocalization.planSummary(source.id, english: source.descriptionEn),
                category: "running",
                goal: goal,
                level: level,
                durationWeeks: source.totalWeeks,
                sessionsPerWeek: source.sessionsPerWeek,
                workoutPattern: pattern,
                tags: source.tags + ["zoned", "source:Zoned", "six-zone-prescription", "running"],
                sortOrder: 65 + index,
                catalogVersion: 1
            )
        }
    }

    // Parse and translate this fixed, licensed offline catalogue once.
    // Building 240 interval prescriptions on every library reconstruction
    // was expensive, especially while presenting the first target sheet.
    static let workoutCatalogEntries: [WorkoutTemplateCatalogEntry] = {
        ATHLTHZonedPlanLibrary.workouts.enumerated().compactMap { index, workout in
            guard workout.discipline != "swimming" else { return nil }
            let blocks = ATHLTHZonedPlanLibrary.blocks(for: workout)
            guard !blocks.isEmpty else { return nil }
            let activity = workout.discipline ?? "running"
            return WorkoutTemplateCatalogEntry(
                id: UUID(uuidString: String(format: "B4000000-0000-0000-0000-%012d", index + 1))!,
                slug: "zoned-\(workout.id.lowercased())",
                title: ATHLTHZonedLocalization.text(workout.nameEn),
                summary: ATHLTHZonedLocalization.workoutSummary(
                    workout.category, english: workout.descriptionEn,
                    workoutID: workout.id
                ),
                category: activity,
                difficulty: ATHLTHZonedLocalization.text(workout.difficulty),
                estimatedDurationMinutes: workout.typicalDuration.map { ($0.min + $0.max) / 2 },
                tags: ["zoned", workout.category, workout.sessionType, workout.targetSystem ?? ""].filter { !$0.isEmpty },
                sourceLabel: "Zoned · MIT",
                sourceURL: "https://github.com/alarboulletmarin/zoned",
                blocks: blocks,
                sortOrder: 500 + index
            )
        }
    }()

    static func weekday(_ source: Int) -> Int {
        // Zoned uses JavaScript weekdays (Sunday=0). ATHLTH uses Monday=1..Sunday=7.
        source == 0 ? 7 : min(max(source, 1), 7)
    }

    static func orderedRequiredSessions(in week: Week) -> [Session] {
        week.sessions.filter { $0.isSuggestion != true }
            .sorted { weekday($0.dayOfWeek) < weekday($1.dayOfWeek) }
    }

    static func plannedSession(
        _ source: Session,
        week: Week,
        sourcePlan: Plan
    ) -> PlannedSession? {
        if source.workoutId == "__race_day__" {
            return raceDaySession(source, week: week, sourcePlan: sourcePlan)
        }
        guard let workout = workoutsByID[source.workoutId] else { return nil }
        var blocks = blocks(for: workout, mainSetRepetitions: source.scaledRepetitions)
        guard !blocks.isEmpty else { return nil }
        // Unlike a note-only reminder, this changes the executable effort
        // and inter-effort recovery count. Inner repeats of grouped workouts
        // (e.g. 3 x 15) scale the inner drag count, never all outer groups.
        if let scaled = source.scaledRepetitions, scaled > 0,
           planRepetitionDepth(in: workout, scaled: scaled) == nil {
            let guidance = ATHLTHLocalization.choose(
                english: "Review \(scaled) prescribed repetitions: source grouping is ambiguous.",
                norwegian: "Kontroller \(scaled) angitte repetisjoner: gruppestrukturen er tvetydig."
            )
            blocks[0].notes = [blocks[0].notes, guidance]
                .compactMap { $0 }.joined(separator: "\n")
        }
        let isCycle = workout.discipline == "cycling"
        let kind: WorkoutKind = isCycle ? .custom : .running
        let plannedMinutes = source.targetDurationMin ?? source.estimatedDurationMin ??
            workout.typicalDuration.map { ($0.min + $0.max) / 2 } ?? 30

        let optionalStrength = week.sessions.filter { $0.isSuggestion == true }
            .map(\.workoutId).joined(separator: ", ")
        var detail: [String] = [
            ATHLTHZonedLocalization.workoutSummary(
                    workout.category, english: workout.descriptionEn,
                    workoutID: workout.id
                ),
            ATHLTHLocalization.choose(
                english: "Zoned · \(sourcePlan.nameEn) · week \(week.weekNumber) (\(week.phase))",
                norwegian: "Zoned · \(ATHLTHZonedLocalization.planTitle(sourcePlan.id, english: sourcePlan.nameEn)) · uke \(week.weekNumber) (\(ATHLTHZonedLocalization.phase(week.phase)))"
            ),
            ATHLTHLocalization.choose(english: "Zoned session: \(source.workoutId)", norwegian: "Zoned-økt: \(source.workoutId)"),
        ]
        if week.isRecoveryWeek { detail.append(ATHLTHLocalization.choose(english: "Recovery week", norwegian: "Restitusjonsuke")) }
        if source.isKeySession { detail.append(ATHLTHLocalization.choose(english: "Key session", norwegian: "Nøkkeløkt")) }
        if let km = week.targetKm { detail.append(ATHLTHLocalization.choose(english: "Weekly running target: \(km) km", norwegian: "Ukemål løping: \(km) km")) }
        if let km = week.targetLongRunKm { detail.append(ATHLTHLocalization.choose(english: "Weekly long-run target: \(km) km", norwegian: "Ukemål langtur: \(km) km")) }
        if let load = week.weeklyLoadScore { detail.append(ATHLTHLocalization.choose(english: "Zoned weekly load score: \(load)", norwegian: "Zoned-belastning for uken: \(load)")) }
        if let load = source.loadScore { detail.append(ATHLTHLocalization.choose(english: "Zoned session load score: \(load)", norwegian: "Zoned-belastning for økten: \(load)")) }
        if let km = source.targetDistanceKm { detail.append(ATHLTHLocalization.choose(english: "Planned distance: \(km) km", norwegian: "Planlagt distanse: \(km) km")) }
        if let notes = source.notesEn, !notes.isEmpty {
            detail.append(ATHLTHLocalization.choose(english: "Source pace example (not personalized): \(notes)", norwegian: "Fartseksempel fra kilden (ikke personlig): \(ATHLTHZonedLocalization.text(notes))"))
        }
        if let examples = source.paceNotes, !examples.isEmpty {
            detail.append(ATHLTHLocalization.choose(english: "Zoned example pace zones: ", norwegian: "Zoned-eksempler på fartssoner: ") + examples.map {
                "\($0.zone): \($0.paceMinKm.map(String.init(describing:)) ?? "?")–\($0.paceMaxKm.map(String.init(describing:)) ?? "?") min/km"
            }.joined(separator: "; "))
        }
        if !optionalStrength.isEmpty {
            detail.append(ATHLTHLocalization.choose(english: "Optional strength recommendations, not automatically scheduled: \(optionalStrength)", norwegian: "Valgfrie styrkeøkter, ikke lagt til automatisk: \(optionalStrength)"))
        }
        if let tips = workout.coachingTipsEn, !tips.isEmpty {
            detail.append(ATHLTHLocalization.choose(english: "Coach tips: ", norwegian: "Trenertips: ") + tips.prefix(3).map(ATHLTHZonedLocalization.text).joined(separator: " · "))
        }
        if let mistakes = workout.commonMistakesEn, !mistakes.isEmpty {
            detail.append(ATHLTHLocalization.choose(english: "Avoid: ", norwegian: "Unngå: ") + mistakes.prefix(2).map(ATHLTHZonedLocalization.text).joined(separator: " · "))
        }
        if workout.environment?.requiresHills == true { detail.append(ATHLTHLocalization.choose(english: "Requires hills", norwegian: "Krever bakker")) }
        if workout.environment?.requiresTrack == true { detail.append(ATHLTHLocalization.choose(english: "Requires track", norwegian: "Krever løpebane")) }
        detail.append("Source: Zoned (MIT), github.com/alarboulletmarin/zoned")
        if sourcePlan.id == "retour-blessure" {
            detail.append(ATHLTHLocalization.choose(english: "General fitness content only; not medical rehabilitation advice.", norwegian: "Generell trening, ikke medisinsk rehabilitering."))
        }
        var session = PlannedSession(
            id: UUID(),
            title: ATHLTHZonedLocalization.text(workout.nameEn),
            kind: kind,
            scheduledStart: nil,
            durationMinutes: max(5, plannedMinutes),
            targetDistanceKilometers: source.targetDistanceKm,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil,
            exercises: [],
            notes: detail.joined(separator: "\n")
        )
        session.workoutBlocks = blocks
        session.workoutCategory = isCycle ? "cycling" : "running"
        session.sourcePlanLoadScore = source.loadScore
        session.sourcePlanIsKeySession = source.isKeySession
        session.sourcePlanSessionType = source.sessionType
        session.sourcePlanScaledRepetitions = source.scaledRepetitions
        session.sourcePaceExamples = source.paceNotes?.map {
            ATHLTHPlanPaceExample(
                zone: $0.zone,
                paceMinimumMinutesPerKilometer: $0.paceMinKm,
                paceMaximumMinutesPerKilometer: $0.paceMaxKm,
                description: $0.descriptionEn
            )
        }
        return session
    }

    /// Zoned marks race days by a sentinel rather than a normal workout ID.
    /// Preserve those days as executable events without inventing pace or HR.
    private static func raceDaySession(
        _ source: Session, week: Week, sourcePlan: Plan
    ) -> PlannedSession {
        let distance: Double?
        switch sourcePlan.raceDistance?.uppercased() {
        case "5K": distance = 5
        case "10K": distance = 10
        case "HALF", "HALF_MARATHON", "SEMI": distance = 21.0975
        case "MARATHON": distance = 42.195
        default: distance = source.targetDistanceKm
        }
        let notes = [
            ATHLTHLocalization.choose(english: "Zoned race day", norwegian: "Zoned konkurransedag") + " · \(ATHLTHZonedLocalization.planTitle(sourcePlan.id, english: sourcePlan.nameEn))",
            ATHLTHLocalization.choose(english: "Week \(week.weekNumber)", norwegian: "Uke \(week.weekNumber)") + " · \(ATHLTHZonedLocalization.phase(week.phase))",
            ATHLTHZonedLocalization.text(source.notesEn ?? "Personalize competition preparation."),
            ATHLTHLocalization.choose(english: "Choose safe, individual pace and heart-rate goals.", norwegian: "Velg trygge, individuelt tilpassede farts- og pulsmål."),
            "Source: Zoned (MIT), github.com/alarboulletmarin/zoned"
        ].joined(separator: "\n")
        var event = PlannedSession(
            id: UUID(), title: ATHLTHLocalization.choose(english: "Race day", norwegian: "Konkurransedag"),
            kind: .running, scheduledStart: nil,
            durationMinutes: source.targetDurationMin ?? source.estimatedDurationMin,
            targetDistanceKilometers: distance,
            targetPaceSecondsPerKilometer: nil,
            routeID: nil, exercises: [], notes: notes
        )
        event.workoutCategory = "running"
        // Race-day sentinel sessions must retain the same source audit
        // metadata as ordinary Zoned sessions when scheduled in a plan.
        event.sourcePlanLoadScore = source.loadScore
        event.sourcePlanIsKeySession = source.isKeySession
        event.sourcePlanSessionType = source.sessionType
        event.sourcePlanScaledRepetitions = source.scaledRepetitions
        event.sourcePaceExamples = source.paceNotes?.map {
            ATHLTHPlanPaceExample(
                zone: $0.zone,
                paceMinimumMinutesPerKilometer: $0.paceMinKm,
                paceMaximumMinutesPerKilometer: $0.paceMaxKm,
                description: $0.descriptionEn
            )
        }
        event.workoutBlocks = [WorkoutTemplateBlock(
            sequence: 1, kind: .run, title: ATHLTHLocalization.choose(english: "Race", norwegian: "Konkurranse"),
            exerciseSlug: nil,
            distanceMeters: distance.map { $0 * 1_000 },
            repetitions: nil, durationSeconds: nil,
            targetWeightKilograms: nil, loadNote: nil,
            notes: ATHLTHLocalization.choose(english: "Choose an individual effort target.", norwegian: "Velg et individuelt intensitetsmål."),
            phase: .main, cardioActivity: .running
        )]
        return event
    }

    /// Only one unambiguous top-level repeat is eligible for a plan override.
    /// A nested repeat changes the innermost drag count per outer set.
    /// Ordinary workouts continue to use the untouched source recipe.
    private static func planRepetitionDepth(
        in workout: Workout, scaled: Int
    ) -> Int? {
        guard (1...50).contains(scaled),
              let main = workout.mainSetStructure,
              main.count == 1, let top = main.first, top.kind == "repeat",
              let children = top.steps, !children.isEmpty else { return nil }
        if children.count == 1, children[0].kind == "repeat" {
            return 1
        }
        if children.allSatisfy({ $0.kind == "segment" }) {
            return 0
        }
        return nil
    }

    static func blocks(
        for workout: Workout, mainSetRepetitions: Int? = nil
    ) -> [WorkoutTemplateBlock] {
        var result: [WorkoutTemplateBlock] = []
        let isCycling = workout.discipline == "cycling"
        let isSwimming = workout.discipline == "swimming"
        let overrideDepth = mainSetRepetitions.flatMap {
            planRepetitionDepth(in: workout, scaled: $0)
        }
        append(workout.warmupStructure ?? [], phase: .warmup, sport: workout.discipline, depth: 0, to: &result)
        // The ATHLTH 3MT protocol prescribes 3 × 10-second strides.
        // The original source gives five total minutes for drills + strides,
        // not individual durations. Allocate 4:30 to drills and exactly
        // 10 seconds to each stride, preserving the source's total.
        if workout.id == "ASS-009" {
            let strides = result.indices.filter {
                $0 > 0 && result[$0].resolvedPhase == .warmup &&
                    result[$0].title.contains("/3")
            }
            if strides.count == 3,
               let drills = result.indices.first(where: {
                   $0 > 0 && result[$0].resolvedPhase == .warmup &&
                   result[$0].title.lowercased().contains(
                       ATHLTHLocalization.isNorwegian ? "løpsdriller" : "drills"
                   )
               }),
               result[drills].durationSeconds == 210,
               strides.allSatisfy({ result[$0].durationSeconds == 30 }) {
                result[drills].durationSeconds = 270
                result[drills].notes = ATHLTHLocalization.choose(
                    english: "Running drills and dynamic mobility before the three 10-second strides.",
                    norwegian: "Løpsdriller og dynamisk bevegelighet før tre stigningsløp på 10 sekunder."
                )
                for index in strides {
                    result[index].durationSeconds = 10
                    result[index].notes = ATHLTHLocalization.choose(
                        english: "Accelerate progressively for 10 seconds; this is a warm-up, not the all-out test.",
                        norwegian: "Øk farten gradvis i 10 sekunder. Dette er oppvarming, ikke selve maksimaltesten."
                    )
                }
            }
        }
        append(
            workout.mainSetStructure ?? [], phase: .main,
            sport: workout.discipline, depth: 0, to: &result,
            planRepeatCount: overrideDepth == nil ? nil : mainSetRepetitions,
            planRepeatDepth: overrideDepth
        )
        append(workout.cooldownStructure ?? [], phase: .cooldown, sport: workout.discipline, depth: 0, to: &result)
        // Persist the WHOLE 3MT protocol with the one dedicated test effort.
        // It then travels with saved workouts and copied plans even if the
        // display title is changed. No other imported assessment is touched.
        if workout.id == "ASS-009" {
            for index in result.indices
                where result[index].kind == .run &&
                result[index].resolvedPhase == .main &&
                result[index].durationSeconds == 180 {
                result[index].notes = ATHLTHThreeMinuteAllOut.fullProtocolNotes
            }
        }
        // Presets apply to one ACTUAL main test step, not the whole
        // source workout. Never include warmup, rest or cool-down distances.
        // Other workouts remain opt-in through the editor picker.
        if let method = ATHLTHAssessmentMethod.bundledTest(for: workout.id),
           let index = result.indices.first(where: {
               result[$0].resolvedPhase == .main &&
               result[$0].kind == .run
           }) {
            result[index].assessmentMethod =
                ATHLTHAssessmentMethod.normalized(method, for: result[index])
            if method.isEstimatedVO2 && workout.id == "ASS-005" {
                result[index].assessmentScope = ATHLTHAssessmentScope(
                    vo2Protocol: .cooperTwelveMinutes
                )
            }
        }
        // A timed cycling segment uses a non-running block in ATHLTH.
        // Swimming stays in the source bundle but is not published as a workout
        // until a swimming engine is available.
        if isSwimming { return [] }
        if isCycling { return result.filter { $0.activityTag == "cycling" || $0.kind == .rest } }
        return ATHLTHCardioRecipePolicy.normalized(result)
    }

    private static func append(
        _ steps: [Step],
        phase: WorkoutPhaseKind,
        sport: String?,
        depth: Int,
        to result: inout [WorkoutTemplateBlock],
        planRepeatCount: Int? = nil,
        planRepeatDepth: Int? = nil
    ) {
        guard depth < 9 else { return }
        for step in steps where result.count < 900 {
            if step.kind == "repeat" {
                let usePlanCount = phase == .main && depth == planRepeatDepth
                let chosenCount = usePlanCount
                    ? (planRepeatCount ?? step.count ?? 1)
                    : (step.count ?? 1)
                let repeats = min(max(chosenCount, 1), 50)
                for index in 0..<repeats where result.count < 900 {
                    append(
                        step.steps ?? [], phase: phase, sport: sport,
                        depth: depth + 1, to: &result,
                        planRepeatCount: planRepeatCount,
                        planRepeatDepth: planRepeatDepth
                    )
                    if index < repeats - 1 {
                        append(step.between ?? [], phase: .recovery, sport: sport,
                               depth: depth + 1, to: &result)
                    }
                }
                continue
            }
            guard step.kind == "segment" else { continue }

            // A source instruction is not a timed/distance workout step.
            // In particular Marathon Cutdown explicitly has NO stop between
            // distances. Do not make the athlete tap through an invented
            // extra run block just to read "Transition without stopping".
            let originalText = (step.descriptionEn ?? "").lowercased()
            // MIX-001 describes a 30/30 interval explicitly, but the source
            // JSON omitted durationSec for its 30-second effort. Recover only
            // that documented effort duration; do not guess missing targets
            // for hills, shuttles or open-ended fitness tests.
            let effectiveDuration = step.durationSec ??
                (originalText == "30/30 vo2max intervals" && sport != "cycling"
                    ? 30.0 : nil)
            if effectiveDuration == nil, step.distanceM == nil,
               step.distanceKm == nil,
               originalText == "transition without stopping" {
                if let index = result.indices.last {
                    let guidance = ATHLTHLocalization.choose(
                        english: "Continue directly into the next distance without stopping.",
                        norwegian: "Gå rett over i neste distanse uten stopp."
                    )
                    let existing = result[index].notes ?? ""
                    if !existing.contains(guidance) {
                        result[index].notes = existing.isEmpty
                            ? guidance : existing + "\n" + guidance
                    }
                }
                continue
            }

            // A double-threshold rest period, pace-adjustment reminder and
            // plyometric circuit are GUIDANCE, not GPS running intervals.
            // Keep them visible, never assign a made-up time or distance.
            let instructionOnly = effectiveDuration == nil &&
                step.distanceM == nil && step.distanceKm == nil &&
                (originalText.contains("6-8h rest") ||
                 originalText == "adjust pace based on readings" ||
                 originalText.contains("single-leg hops per side"))
            // The source marks this explicitly named resting period as
            // "effort". Respect its semantics; resting is not GPS running.
            let preStartRest = originalText == "5min rest before simulated start"
            let recovery = step.role == "recovery" || preStartRest
            let blockPhase: WorkoutPhaseKind = recovery ? .recovery : phase
            let isCycling = sport == "cycling"
            let description = (step.descriptionEn ?? "").lowercased()
            let walkingReturn = !isCycling && recovery && description == "3-4 min walk back up"
            let downhillEffort = !isCycling && !recovery && description == "downhill 200-300m (8-12% grade) controlled"
            // Relay recovery ends when the partner finishes. Its Z1 hint
            // does not prescribe walking or jogging, or a fixed duration.
            let explicitlyStopped = description.contains("full rest (stopped)") ||
                description.contains("rest before simulated start") ||
                description == "partner's time"
            let isActiveRecovery = !explicitlyStopped && (
                walkingReturn || ATHLTHCardioRecipePolicy.isExplicitActiveRecovery(description) ||
                ["spin", "ride", "pedal", "cycle", "downhill"].contains { description.contains($0) } ||
                (step.distanceM ?? 0) > 0 ||
                (step.distanceKm ?? 0) > 0 ||
                (step.zone != nil && !description.contains("measurement"))
            )
            let passiveRest = blockPhase == .recovery && !isActiveRecovery
            let copy = ATHLTHZonedLocalization.stepCopy(
                sourceEnglish: step.descriptionEn ?? (recovery ? "Recovery" : "Effort"),
                durationSeconds: effectiveDuration,
                isRunning: !isCycling
            )
            // Source percentages, hill grade, altitude and terrain are
            // separate executable/inspectable targets, never "hidden" in
            // the combined instructions. The prose only retains coaching.
            let instructions = (copy.instructions ?? "").trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            let zone = step.zone.flatMap(zonePrescription)
            var block = WorkoutTemplateBlock(
                sequence: result.count + 1,
                kind: instructionOnly ? .note :
                    (passiveRest ? .rest : (isCycling ? .note : .run)),
                title: copy.title,
                exerciseSlug: walkingReturn ? "walking" : (downhillEffort ? "running" : nil),
                distanceMeters: step.distanceM ?? step.distanceKm.map { $0 * 1_000 },
                repetitions: nil,
                durationSeconds: effectiveDuration,
                targetWeightKilograms: nil,
                loadNote: nil,
                notes: instructions.isEmpty ? nil : instructions,
                phase: blockPhase,
                targetHeartRateZone: zone?.athlthZone,
                cardioActivity: isCycling || passiveRest || instructionOnly ? nil :
                    (walkingReturn ? .walking : downhillEffort ? .running : ATHLTHCardioRecipePolicy.walkingMentioned(description) ? .walking :
                        (recovery && !ATHLTHCardioRecipePolicy.runningMentioned(description) &&
                            (step.distanceM ?? 0) <= 0 && (step.distanceKm ?? 0) <= 0 &&
                            step.zone == nil ? .walking : .running))
            )
            block.activityTag = isCycling ? "cycling" :
                (instructionOnly ? nil :
                    (recovery && isActiveRecovery ? "active_recovery" : nil))
            block.sourceIntensityZoneLabel = zone?.label
            block.targetHeartRatePercentMin = zone?.minimum
            block.targetHeartRatePercentMax = zone?.maximum
            block.targetVMAPercent = step.vmaPercent
            block.targetIntensityType = step.intensityType
            block.targetElevationGainMeters = step.elevationGainM
            block.targetGradientPercent = step.gradientPercent
            block.targetTerrainType = step.terrainType
            // Some sources pack several independently executed actions
            // (e.g. drills + 3 strides) inside one timed text segment.
            // Materialize each action for the shared plan/live engine while
            // preserving the exact total source duration and all zone data.
            let children = ATHLTHZonedCompoundStepSplitter.split(
                sourceEnglish: step.descriptionEn ?? "", block: block
            )
            for child in children where result.count < 900 {
                var sequenced = ATHLTHWorkoutPhasePlacement.renumbered(
                    child, sequence: result.count + 1
                )
                sequenced.editorDragID = UUID()
                result.append(sequenced)
            }
        }
    }

    struct ZonePrescription: Equatable, Sendable {
        let minimum: Double
        let maximum: Double
        let athlthZone: Int?
        let label: String
    }

    /// One coherent five-zone ATHLTH scheme for every imported session:
    /// Z1 50-60, Z2 60-70, Z3 70-80, Z4 80-90, Z5 90-100% HRmax.
    /// Zoned's source Z5 (90-95) and Z6 (95-100) both map to Z5.
    /// A range like Z4-Z6 becomes Z4-Z5 rather than a fabricated Z6.
    static func zonePrescription(_ source: String) -> ZonePrescription? {
        let values = source.uppercased()
            .split(whereSeparator: { !$0.isNumber })
            .compactMap { Int($0) }
        guard !values.isEmpty, values.allSatisfy({ (1...6).contains($0) }),
              let low = values.min(), let high = values.max() else { return nil }
        let first = min(low, 5)
        let last = source.contains("+") ? 5 : min(high, 5)
        let bounds: [Double] = [50, 60, 70, 80, 90, 100]
        return ZonePrescription(
            minimum: bounds[first - 1],
            maximum: bounds[last],
            athlthZone: first == last ? first : nil,
            label: first == last ? "Z\(first)" : "Z\(first)-Z\(last)"
        )
    }

    private static func blueprint(_ type: String) -> String {
        switch type {
        case "endurance", "recovery": return "easy_run"
        case "long_run": return "long_run"
        case "tempo", "threshold", "race_specific": return "tempo_run"
        case "hills": return "hill_run"
        default: return "interval_run"
        }
    }
}


/// Converts unambiguously compound imported running instructions into
/// independent, editable ATHLTH steps. Source JSON is never changed.
/// Durations without per-action prescriptions are explicitly marked as
/// estimated allocations of the SOURCE'S fixed total, not prescribed paces.
enum ATHLTHZonedCompoundStepSplitter {
    private static let numberedX = try! NSRegularExpression(
        pattern: #"\b([2-9]|1[0-2])\s*[x×]\s*(?:(\d{1,3})\s*(?:s|sec|seconds)\s*)?[^,.;]*?\b(accelerations?|strides?|climbs?|hills?|sprints?)\b"#,
        options: [.caseInsensitive]
    )
    private static let numberedWords = try! NSRegularExpression(
        pattern: #"\b([2-9]|1[0-2])\s+(?:(?:short|progressive|gentle|running|hill|brisk|walking|jogged)\s+){0,5}(accelerations?|strides?|climbs?|hills?|sprints?)\b"#,
        options: [.caseInsensitive]
    )
    private static let explicitMinutes = try! NSRegularExpression(
        pattern: #"\b(\d{1,2})\s*min\b"#,
        options: [.caseInsensitive]
    )

    static func split(
        sourceEnglish: String, block: WorkoutTemplateBlock
    ) -> [WorkoutTemplateBlock] {
        guard block.kind == .run, block.distanceMeters == nil,
              let total = block.durationSeconds,
              total.isFinite, total >= 60 else { return [block] }
        let source = sourceEnglish.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !source.isEmpty else { return [block] }

        if let counted = splitNumberedActions(source: source, block: block, total: total) {
            return counted
        }
        if let sequential = splitWalkAndJog(source: source, block: block, total: total) {
            return sequential
        }
        if let pair = splitTwoActivities(source: source, block: block, total: total) {
            return pair
        }
        return [block]
    }

    private static func translated(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private static var estimateNote: String {
        translated(
            "The source gives total time only. These individual durations are estimated; adjust them as needed.",
            "Kilden oppgir bare totaltid. Varighetene er estimert og kan justeres."
        )
    }

    private static func child(
        of source: WorkoutTemplateBlock,
        named title: String,
        seconds: Double,
        walking: Bool? = nil,
        estimated: Bool,
        keepsSourceNotes: Bool = false
    ) -> WorkoutTemplateBlock {
        var result = source
        result.title = title
        result.durationSeconds = seconds
        result.cardioActivity = walking.map { $0 ? .walking : .running }
            ?? source.cardioActivity
        let lowerName = title.lowercased()
        if lowerName.contains("mobility") || lowerName.contains("bevegelighet") ||
           lowerName.contains("stretch") || lowerName.contains("tøying") ||
           lowerName.contains("mobilitet") {
            // Static stretching/mobility is not GPS running. Its planned
            // duration still belongs to the overall workout timeline.
            result.kind = .note
            result.cardioActivity = nil
            result.targetPaceSecondsPerKilometer = nil
        }
        let originalNotes = (source.notes ?? "").trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        // Combined instructions often say "duration applies to the whole
        // step". That becomes wrong after splitting. Only attach original
        // coaching to the first part if it does not describe the old total.
        let oldWholeStepInstruction =
            originalNotes.lowercased().contains("whole step") ||
            originalNotes.lowercased().contains("hele deløkten")
        result.notes = [
            keepsSourceNotes && !oldWholeStepInstruction &&
                !originalNotes.isEmpty ? originalNotes : nil,
            estimated ? estimateNote : nil
        ].compactMap { $0 }.joined(separator: "\n")
        if result.notes?.isEmpty == true { result.notes = nil }
        result.editorDragID = UUID()
        return result
    }

    private static func activityName(
        in phrase: String, isPreparation: Bool
    ) -> String? {
        let lower = phrase.lowercased()
        if lower.contains("drill") {
            return translated("Running drills", "Løpsdriller")
        }
        if lower.contains("stretch") {
            return translated("Dynamic mobility", "Dynamisk bevegelighet")
        }
        if lower.contains("mobility") {
            return translated("Mobility", "Mobilitet")
        }
        if lower.contains("walk") {
            return translated("Brisk walking", "Rask gange")
        }
        if lower.contains("jog") {
            return translated("Easy jogging", "Rolig jogg")
        }
        if isPreparation {
            return translated("Easy preparation", "Rolig forberedelse")
        }
        return nil
    }

    private static func effortName(in source: String) -> String {
        let lower = source.lowercased()
        if lower.contains("climb") || lower.contains("hill") {
            return translated("Hill effort", "Bakkedrag")
        }
        if lower.contains("sprint") {
            return translated("Sprint", "Sprint")
        }
        return translated("Progressive stride", "Progressivt stigningsløp")
    }

    private static func splitNumberedActions(
        source: String, block: WorkoutTemplateBlock, total: Double
    ) -> [WorkoutTemplateBlock]? {
        let fullRange = NSRange(source.startIndex..<source.endIndex, in: source)
        let first = numberedX.firstMatch(in: source, range: fullRange)
        let match = first ?? numberedWords.firstMatch(
            in: source, range: fullRange
        )
        guard let match,
              let countRange = Range(match.range(at: 1), in: source),
              let count = Int(source[countRange]), (2...12).contains(count),
              let matchedRange = Range(match.range, in: source) else {
            return nil
        }
        let matched = String(source[matchedRange])
        let prefix = String(source[..<matchedRange.lowerBound])
        // A ranged count like "4-5" is not a prescription for exactly
        // five efforts. Nor is an entire nested 30/20/10 program just
        // the final sprint token of its parenthetical description.
        let trimmedPrefix = prefix.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if trimmedPrefix.last == "-" ||
           source.lowercased().contains("blocks of") ||
           (source.contains("(") && source.contains(" + ")) {
            return nil
        }
        // Keep protocols with another separately counted phase untouched
        // until both phases can be represented without loss.
        let after = source[matchedRange.upperBound...].lowercased()
        if after.contains("then 2") || after.contains("then 3") ||
           after.contains("then 4") { return nil }

        let explicitSeconds: Double? = {
            guard first != nil, match.range(at: 2).location != NSNotFound,
                  let secondsRange = Range(match.range(at: 2), in: source),
                  let seconds = Double(source[secondsRange]) else { return nil }
            return seconds
        }()
        let strideSeconds = explicitSeconds ??
            min(30, max(15, floor(total / Double(count + 2))))
        guard strideSeconds >= 10, total >= Double(count) * strideSeconds
        else { return nil }
        let remaining = total - Double(count) * strideSeconds
        let name = activityName(in: prefix, isPreparation: true)
            ?? translated("Easy preparation", "Rolig forberedelse")
        // Strictly keep all source seconds, including preparations. No
        // invented recovery blocks are added when source has no recoveries.
        var pieces: [WorkoutTemplateBlock] = []
        if remaining > 0 {
            pieces.append(child(
                of: block, named: name, seconds: remaining,
                walking: prefix.lowercased().contains("walk"),
                estimated: true,
                keepsSourceNotes: true
            ))
        }
        for index in 1...count {
            let label = effortName(in: matched) + " \(index)/\(count)"
            pieces.append(child(
                of: block, named: label,
                seconds: strideSeconds,
                walking: matched.lowercased().contains("walking"),
                estimated: explicitSeconds == nil
            ))
        }
        return pieces.count > 1 ? pieces : nil
    }

    private static func splitWalkAndJog(
        source: String, block: WorkoutTemplateBlock, total: Double
    ) -> [WorkoutTemplateBlock]? {
        let lower = source.lowercased()
        guard let wordRange = lower.range(of: " then ") else { return nil }
        let before = String(lower[..<wordRange.lowerBound])
        let after = String(lower[wordRange.upperBound...])
        let firstIsWalk = before.contains("walk")
        let firstIsJog = before.contains("jog")
        let secondIsWalk = after.contains("walk")
        let secondIsJog = after.contains("jog")
        guard (firstIsWalk && secondIsJog) ||
              (firstIsJog && secondIsWalk) else { return nil }
        let searchRange = NSRange(before.startIndex..<before.endIndex, in: before)
        let initialMinutes: Double? = {
            guard let match = explicitMinutes.firstMatch(
                in: before, range: searchRange
            ), let range = Range(match.range(at: 1), in: before),
               let minutes = Double(before[range]) else { return nil }
            return minutes
        }()
        let firstTime = initialMinutes.map { $0 * 60 } ?? total / 2
        guard firstTime >= 15, firstTime <= total - 15 else { return nil }
        let walkTitle = translated("Walking", "Gange")
        let jogTitle = translated("Easy jogging", "Rolig jogg")
        let estimated = initialMinutes == nil
        return [
            child(
                of: block,
                named: firstIsWalk ? walkTitle : jogTitle,
                seconds: firstTime, walking: firstIsWalk,
                estimated: estimated
            ),
            child(
                of: block,
                named: secondIsWalk ? walkTitle : jogTitle,
                seconds: total - firstTime, walking: secondIsWalk,
                estimated: estimated
            )
        ]
    }

    private static func splitTwoActivities(
        source: String, block: WorkoutTemplateBlock, total: Double
    ) -> [WorkoutTemplateBlock]? {
        let lower = source.lowercased()
        let separators = [" and ", " + "]
        guard let separator = separators.first(where: { lower.contains($0) }),
              let cut = lower.range(of: separator) else { return nil }
        let before = String(lower[..<cut.lowerBound])
        let after = String(lower[cut.upperBound...])
        // Nutrition and recovery instructions are coaching notes, not an
        // extra exercise; never treat them as a timed moving block.
        if after.contains("nutrition") || after.contains("meal") ||
           after.contains("breakfast") || after.contains("hydration") {
            return nil
        }
        // A conservative vocabulary: do not split descriptive coaching
        // remarks, nutrition cues, or directions without separate actions.
        guard let preparation = activityName(in: before, isPreparation: false),
              (before.contains("drill") || before.contains("mobility") ||
               before.contains("stretch") || before.contains("walk")),
              (after.contains("acceleration") || after.contains("stride") ||
               after.contains("mobility") || after.contains("stretch")) else {
            return nil
        }
        let second = after.contains("acceleration") || after.contains("stride")
            ? effortName(in: after)
            : (activityName(in: after, isPreparation: false) ?? "")
        guard !second.isEmpty else { return nil }
        let firstTime = floor(total * 0.65)
        guard firstTime >= 15, total - firstTime >= 15 else { return nil }
        return [
            child(
                of: block, named: preparation, seconds: firstTime,
                walking: before.contains("walk"), estimated: true
            ),
            child(
                of: block, named: second, seconds: total - firstTime,
                walking: after.contains("walk"), estimated: true
            )
        ]
    }
}
