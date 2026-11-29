import Foundation

/// Offline ATHLTH strength sessions. The same complete recipes are offered
/// by Workouts, the plan wizard and the standalone workout picker.
/// Prescriptions are starting points, not personalized load recommendations.
enum ATHLTHCuratedStrengthWorkouts {
    private struct Move {
        let title: String
        let sets: Int
        let reps: Int?
        let durationSeconds: Int?
        let rest: Int
        let cue: String?
    }

    private static func exercise(
        _ title: String, _ sets: Int, _ reps: Int,
        _ rest: Int = 90, cue: String? = nil
    ) -> Move {
        Move(title: title, sets: sets, reps: reps, durationSeconds: nil,
             rest: rest, cue: cue)
    }

    private static func timedExercise(
        _ title: String, _ sets: Int, _ seconds: Int,
        _ rest: Int = 45, cue: String? = nil
    ) -> Move {
        Move(title: title, sets: sets, reps: nil, durationSeconds: seconds,
             rest: rest, cue: cue)
    }

    /// Exercise positions are 1-based; block zero is the shared warm-up.
    private struct FormatGroup {
        let positions: ClosedRange<Int>
        let kind: WorkoutBlockGroupKind
        let rounds: Int
        let clockSeconds: Int?
    }

    private static func group(
        _ positions: ClosedRange<Int>, _ kind: WorkoutBlockGroupKind,
        rounds: Int, clockSeconds: Int? = nil
    ) -> FormatGroup {
        FormatGroup(positions: positions, kind: kind,
                    rounds: rounds, clockSeconds: clockSeconds)
    }

    private static func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    /// Titles are presentation only. Movement identity stays tied to the
    /// existing library entry even when the athlete uses Norwegian.
    private static let coreCollectionNorwegianTitles: [String: String] = [
        "athlth-native-garhammer-raise": "Garhammer-løft",
        "athlth-native-face-away-cable-crunch": "Kabelcrunch med ryggen mot apparatet",
        "athlth-native-ab-mat-crunch": "Crunch med magematte",
        "athlth-native-plank-pull-through": "Planke med gjennomtrekk",
        "athlth-native-weighted-decline-crunch": "Crunch med vekt på skråbenk",
        "athlth-native-up-down-carry": "Asymmetrisk bæring",
        "athlth-native-reverse-crunch-with-lift": "Omvendt crunch med bekkenløft",
        "athlth-native-short-side-plank": "Sideplanke på knær",
        "athlth-native-copenhagen-plank-leg-raise": "Københavnerplanke med beinløft",
        "athlth-native-ab-mat-reverse-crunch": "Omvendt crunch med magematte",
        "athlth-native-hanging-oblique-knee-raise": "Hengende skrå kneløft",
        "athlth-native-trx-pike": "Pike i treningsslynge",
        "athlth-native-trx-bosu-pike": "Pike i treningsslynge på BOSU",
        "athlth-native-strict-toes-to-bar": "Hengende beinløft helt til stang",
        "athlth-native-90-degree-crunch": "Crunch med 90 graders knevinkel",
        "athlth-native-weighted-v-ups": "V-ups med vekt",
        "athlth-native-v-ups": "V-ups"
    ]

    private static func displayedMoveTitle(_ name: String) -> String {
        guard ATHLTHLocalization.isNorwegian,
              let identifier = ATHLTHExerciseReferenceResolver.exerciseSourceIdentifier(
                  for: name
              ) else { return name }
        if identifier == "athlth-native-hip-thrust" {
            return "Hip thrust med stang"
        }
        return coreCollectionNorwegianTitles[identifier] ?? ExerciseLibraryStore.norwegianExerciseNames[identifier] ?? name
    }

    private static func entry(
        _ number: Int, _ englishTitle: String, _ norwegianTitle: String,
        _ englishSummary: String, _ norwegianSummary: String,
        minutes: Int, difficulty: String, tags: [String],
        moves: [Move], groups: [FormatGroup] = []
    ) -> WorkoutTemplateCatalogEntry {
        let withoutEquipment = tags.contains("no equipment")
        let isCoreCollection = tags.contains("core collection")
        let loadedCoreMoves: Set<String> = ["Cable Crunch", "Face-away Cable Crunch", "Pallof Press", "Weighted Plank", "Plank Pull-through", "Weighted Decline Crunch", "Weighted V-ups", "Up/Down Carry"]
        var blocks: [WorkoutTemplateBlock] = [
            WorkoutTemplateBlock(
                sequence: 1, kind: .note,
                title: tr("Prepare for the session", "Forbered økten"),
                exerciseSlug: nil, distanceMeters: nil, repetitions: nil,
                durationSeconds: 300, targetWeightKilograms: nil,
                loadNote: nil,
                notes: withoutEquipment ? tr(
                    "No equipment is needed. Warm up with gentle bodyweight movements.",
                    "Ingen utstyr er nødvendig. Varm opp med rolige bevegelser med egen kroppsvekt."
                ) : tr(
                    "5 minutes of easy movement and dynamic mobility. Add light warm-up sets before the first heavy lift.",
                    "5 minutter lett bevegelse og dynamisk mobilitet. Ta lette oppvarmingssett før første tunge løft."
                ),
                phase: .warmup
            )
        ] + moves.enumerated().map { index, move in
            let loadedCoreMove = isCoreCollection && loadedCoreMoves.contains(move.title)
            let coreLoadNote: String? = isCoreCollection ? (loadedCoreMove ? tr("Start light; record the actual external load in kg. Increase only with controlled technique.", "Start lett; registrer faktisk ytre belastning i kg. Øk bare med kontrollert teknikk.") : tr("Bodyweight only; no added load.", "Kun kroppsvekt; ingen ekstra belastning.")) : nil
            var block = WorkoutTemplateBlock(
                sequence: index + 2, kind: .exercise,
                title: displayedMoveTitle(move.title),
                exerciseSlug: ATHLTHExerciseReferenceResolver.exerciseSourceIdentifier(
                    for: move.title
                ),
                distanceMeters: nil,
                repetitions: move.reps,
                durationSeconds: move.durationSeconds.map(TimeInterval.init),
                targetWeightKilograms: nil, loadNote: coreLoadNote,
                notes: move.cue ?? ((withoutEquipment || (isCoreCollection && !loadedCoreMove)) ? tr(
                    "Use bodyweight only; no kettlebells, dumbbells or machines.",
                    "Bruk bare egen kroppsvekt – ingen kettlebells, manualer eller apparater."
                ) : tr(
                    "Choose a manageable load and leave about 2 reps in reserve. Adjust sets and reps to your level.",
                    "Velg en håndterbar belastning og behold omtrent 2 repetisjoner i reserve. Tilpass sett og reps til nivået ditt."
                )),
                phase: .main, setCount: move.sets,
                restBetweenSetsSeconds: TimeInterval(move.rest)
            )
            if move.durationSeconds == nil && (!isCoreCollection || loadedCoreMove) {
                block.targetRepsInReserve = 2
                block.targetEffortRPE = 8
            }
            return block
        }
        for (groupIndex, format) in groups.enumerated() {
            // Stable IDs: grouped workouts must not change identity on reload.
            guard let groupID = UUID(uuidString: String(
                format: "C8000000-0000-0000-0000-%012d",
                number * 10 + groupIndex + 1
            )) else { continue }
            for position in format.positions where blocks.indices.contains(position) {
                blocks[position].groupID = groupID
                blocks[position].groupKind = format.kind
                blocks[position].groupRounds = format.rounds
                blocks[position].groupClockSeconds =
                    format.clockSeconds.map(TimeInterval.init)
                if format.kind != .amrap { blocks[position].setCount = format.rounds }
            }
        }
        return WorkoutTemplateCatalogEntry(
            id: UUID(uuidString: String(
                format: "C4000000-0000-0000-0000-%012d", number
            ))!,
            slug: String(format: "athlth-strength-%02d", number),
            title: tr(englishTitle, norwegianTitle),
            summary: tr(englishSummary, norwegianSummary),
            category: "strength",
            difficulty: tr(
                difficulty,
                difficulty == "Beginner" ? "Nybegynner" :
                    (difficulty == "Advanced" ? "Avansert" : "Middels")
            ),
            estimatedDurationMinutes: minutes,
            tags: ["strength", "styrke"] + tags,
            sourceLabel: "ATHLTH",
            sourceURL: nil,
            blocks: blocks,
            sortOrder: 100 + number
        )
    }

    static var entries: [WorkoutTemplateCatalogEntry] {
        [
            entry(1, "Full Body Foundation", "Fullkropp – grunnøkt",
                  "A simple introduction to training the whole body.",
                  "En oversiktlig økt som trener hele kroppen.",
                  minutes: 45, difficulty: "Beginner",
                  tags: ["full body", "fullkropp", "beginner"],
                  moves: [
                    exercise("Goblet Squat", 3, 10, 90),
                    exercise("Dumbbell Bench Press", 3, 10, 90),
                    exercise("Seated Cable Row", 3, 10, 90),
                    exercise("Romanian Deadlift", 2, 10, 90),
                    timedExercise("Plank", 3, 30, 45, cue: tr(
                        "Hold 30 seconds per set; stop before losing trunk control.",
                        "Hold 30 sekunder per sett; stopp før du mister kontrollen."
                    ))
                  ]),
            entry(2, "Full Body Strength", "Fullkropp – styrke",
                  "Compound lifts with longer recovery between heavy sets.",
                  "Baseøvelser med lengre pauser mellom tunge sett.",
                  minutes: 65, difficulty: "Intermediate",
                  tags: ["full body", "fullkropp", "compound"],
                  moves: [
                    exercise("Barbell Back Squat", 4, 6, 150),
                    exercise("Bench Press", 4, 6, 150),
                    exercise("Bent Over Row", 3, 8, 120),
                    exercise("Romanian Deadlift", 3, 8, 120),
                    exercise("Lat Pulldown", 3, 10, 75)
                  ]),
            entry(3, "Chest & Triceps", "Bryst og triceps",
                  "Pressing volume for chest and triceps.",
                  "Pressøvelser med fokus på bryst og triceps.",
                  minutes: 50, difficulty: "Intermediate",
                  tags: ["chest", "triceps", "bryst"],
                  moves: [
                    exercise("Bench Press", 4, 8, 120),
                    exercise("Incline Dumbbell Press", 3, 10, 90),
                    exercise("Cable Fly", 3, 12, 60),
                    exercise("Triceps Pushdown", 3, 12, 60),
                    exercise("Overhead Triceps Extension", 2, 12, 60)
                  ]),
            entry(4, "Back & Biceps", "Rygg og biceps",
                  "Vertical and horizontal pulling with direct arm work.",
                  "Vertikale og horisontale draøvelser med bicepsarbeid.",
                  minutes: 55, difficulty: "Intermediate",
                  tags: ["back", "rygg", "biceps"],
                  moves: [
                    exercise("Lat Pulldown", 4, 10, 90),
                    exercise("Seated Cable Row", 3, 10, 90),
                    exercise("One Arm Dumbbell Row", 3, 10, 75),
                    exercise("Barbell Curl", 3, 10, 60),
                    exercise("Hammer Curl", 3, 12, 60)
                  ]),
            entry(5, "Shoulders & Core", "Skuldre og kjerne",
                  "Shoulder strength, stability and controlled trunk work.",
                  "Skulderstyrke, stabilitet og kontrollert kjernetrening.",
                  minutes: 45, difficulty: "Intermediate",
                  tags: ["shoulders", "skuldre", "core", "kjerne"],
                  moves: [
                    exercise("Dumbbell Shoulder Press", 4, 8, 90),
                    exercise("Lateral Raise", 3, 12, 60),
                    exercise("Face Pull", 3, 12, 60),
                    exercise("Dead Bug", 3, 10, 45),
                    timedExercise("Side Plank", 3, 60, 45, cue: tr(
                        "Hold for 30 seconds on each side.",
                        "Hold 30 sekunder på hver side."
                    ))
                  ]),
            entry(6, "Quad-Focused Legs", "Bein – fremside lår",
                  "Squat-focused session for quads and knee strength.",
                  "Knebøydominert økt for fremside lår.",
                  minutes: 60, difficulty: "Intermediate",
                  tags: ["legs", "bein", "quads", "quadriceps"],
                  moves: [
                    exercise("Barbell Back Squat", 4, 8, 150),
                    exercise("Leg Press", 3, 10, 120),
                    exercise("Bulgarian Split Squat", 3, 10, 90),
                    exercise("Leg Extension", 3, 12, 75),
                    exercise("Standing Calf Raise", 3, 15, 60)
                  ]),
            entry(7, "Glutes & Hamstrings", "Sete og bakside lår",
                  "Hip hinges and unilateral work for the posterior chain.",
                  "Hoftedominante øvelser og ettbeinsarbeid for baksiden.",
                  minutes: 55, difficulty: "Intermediate",
                  tags: ["glutes", "setemuskler", "hamstrings", "bakside"],
                  moves: [
                    exercise("Romanian Deadlift", 4, 8, 120),
                    exercise("Hip Thrust", 4, 10, 90),
                    exercise("Lying Leg Curl", 3, 12, 75),
                    exercise("Reverse Lunge", 3, 10, 90),
                    exercise("Seated Calf Raise", 3, 15, 60)
                  ]),
            entry(8, "Push Day", "Push – pressøkt",
                  "Chest, shoulders and triceps in one session.",
                  "Bryst, skuldre og triceps i samme økt.",
                  minutes: 60, difficulty: "Intermediate",
                  tags: ["push", "chest", "bryst", "shoulders", "triceps"],
                  moves: [
                    exercise("Bench Press", 4, 8, 120),
                    exercise("Incline Dumbbell Press", 3, 10, 90),
                    exercise("Dumbbell Shoulder Press", 3, 10, 90),
                    exercise("Lateral Raise", 3, 12, 60),
                    exercise("Triceps Pushdown", 3, 12, 60)
                  ]),
            entry(9, "Pull Day", "Pull – draøkt",
                  "Back, rear shoulders and biceps in one session.",
                  "Rygg, bakside skuldre og biceps i samme økt.",
                  minutes: 60, difficulty: "Intermediate",
                  tags: ["pull", "back", "rygg", "biceps"],
                  moves: [
                    exercise("Pull Up", 3, 6, 120, cue: tr(
                        "Use assistance if needed; choose a controlled rep range.",
                        "Bruk assistanse ved behov, og hold god kontroll."
                    )),
                    exercise("Bent Over Row", 4, 8, 120),
                    exercise("Seated Cable Row", 3, 10, 90),
                    exercise("Face Pull", 3, 12, 60),
                    exercise("Hammer Curl", 3, 12, 60)
                  ]),
            entry(10, "Leg Day", "Legs – komplett beinøkt",
                  "Balanced squat, hinge, single-leg and calf work.",
                  "Balansert økt for hele underkroppen.",
                  minutes: 65, difficulty: "Intermediate",
                  tags: ["legs", "bein", "lower body"],
                  moves: [
                    exercise("Barbell Back Squat", 4, 8, 150),
                    exercise("Romanian Deadlift", 3, 10, 120),
                    exercise("Leg Press", 3, 12, 90),
                    exercise("Lying Leg Curl", 3, 12, 75),
                    exercise("Standing Calf Raise", 3, 15, 60)
                  ]),
            entry(11, "Core & Stability", "Kjerne og stabilitet",
                  "Short trunk-strength workout with movement control.",
                  "Kort økt med fokus på stabilitet og kontroll.",
                  minutes: 30, difficulty: "Beginner",
                  tags: ["core", "kjerne", "abs", "mage", "no equipment", "uten utstyr"],
                  moves: [
                    exercise("Dead Bug", 3, 10, 45),
                    exercise("Bird Dog", 3, 10, 45),
                    timedExercise("Hollow Body Hold", 3, 30, 60),
                    timedExercise("Plank", 3, 30, 45, cue: tr(
                        "30 seconds per set.", "30 sekunder per sett."
                    )),
                    timedExercise("Side Plank", 2, 60, 45, cue: tr(
                        "30 seconds on each side.", "30 sekunder på hver side."
                    ))
                  ]),
            entry(12, "Upper Body", "Overkropp – komplett",
                  "Balanced push and pull session for the upper body.",
                  "Balansert press- og draøkt for overkroppen.",
                  minutes: 60, difficulty: "Intermediate",
                  tags: ["upper body", "overkropp"],
                  moves: [
                    exercise("Bench Press", 3, 8, 120),
                    exercise("Lat Pulldown", 3, 10, 90),
                    exercise("Dumbbell Shoulder Press", 3, 10, 90),
                    exercise("Seated Cable Row", 3, 10, 90),
                    exercise("Triceps Pushdown", 2, 12, 60),
                    exercise("Dumbbell Curl", 2, 12, 60)
                  ]),
            entry(13, "Lower Body", "Underkropp – komplett",
                  "Squat and hip-hinge movement patterns with core support.",
                  "Knebøy- og hoftemønstre med ekstra kjernestabilitet.",
                  minutes: 60, difficulty: "Intermediate",
                  tags: ["lower body", "underkropp", "legs", "bein"],
                  moves: [
                    exercise("Goblet Squat", 3, 10, 90),
                    exercise("Romanian Deadlift", 3, 10, 90),
                    exercise("Reverse Lunge", 3, 10, 90),
                    exercise("Hip Thrust", 3, 12, 75),
                    exercise("Standing Calf Raise", 3, 15, 60),
                    exercise("Dead Bug", 2, 10, 45)
                  ]),
            entry(14, "Home Strength", "Hjemmestyrke – uten utstyr",
                  "Bodyweight-only full-body training. No gym or training equipment required.",
                  "Kun kroppsvekt. Du trenger verken treningsapparater, manualer eller annet treningsutstyr.",
                  minutes: 35, difficulty: "Beginner",
                  tags: ["home", "hjemme", "bodyweight", "kroppsvekt", "no equipment", "uten utstyr"],
                  moves: [
                    exercise("Bodyweight Squat", 3, 12, 60),
                    exercise("Push Up", 3, 8, 60, cue: tr(
                        "Do push-ups on your knees if needed. No equipment is required.",
                        "Ta armhevinger på knærne ved behov. Ingen utstyr er nødvendig."
                    )),
                    exercise("Glute Bridge", 3, 12, 60),
                    exercise("Bodyweight Reverse Lunge", 3, 10, 60),
                    exercise("Bird Dog", 3, 10, 45)
                  ]),
            entry(15, "Arms", "Armer – biceps og triceps",
                  "Focused upper-arm accessories with controlled tempo.",
                  "Fokusert armøkt for biceps og triceps.",
                  minutes: 40, difficulty: "Intermediate",
                  tags: ["arms", "armer", "biceps", "triceps"],
                  moves: [
                    exercise("Barbell Curl", 3, 10, 75),
                    exercise("Triceps Pushdown", 3, 12, 60),
                    exercise("Incline Dumbbell Curl", 3, 10, 60),
                    exercise("Overhead Triceps Extension", 3, 12, 60),
                    exercise("Hammer Curl", 2, 12, 60)
                  ]),
            entry(16, "Express Full Body", "Fullkropp på 25 minutter",
                  "A practical short session: squat, push, pull and hip hinge.",
                  "Effektiv kortøkt med knebøy, press, trekk og hoftestrekk.",
                  minutes: 25, difficulty: "Beginner",
                  tags: ["fullbody", "full body", "fullkropp", "express", "short", "chest", "back", "legs", "home"],
                  moves: [
                    exercise("Goblet Squat", 2, 10, 45),
                    exercise("Push Up", 2, 10, 45),
                    exercise("One Arm Dumbbell Row", 2, 10, 45),
                    exercise("Glute Bridge", 2, 12, 45)
                  ]),
            entry(17, "Upper Body Supersets", "Overkropp – supersett",
                  "Two push/pull pairings, three rounds per pairing.",
                  "To press- og trekkpar med tre runder per par.",
                  minutes: 40, difficulty: "Intermediate",
                  tags: ["superset", "upper body", "overkropp", "chest", "back", "shoulders", "arms"],
                  moves: [
                    exercise("Dumbbell Bench Press", 3, 10, 20),
                    exercise("Seated Cable Row", 3, 10, 90),
                    exercise("Dumbbell Shoulder Press", 3, 10, 20),
                    exercise("Lat Pulldown", 3, 10, 90)
                  ],
                  groups: [
                    group(1...2, .superset, rounds: 3),
                    group(3...4, .superset, rounds: 3)
                  ]),
            entry(18, "Lower Body Supersets", "Bein og sete – supersett",
                  "Three rounds of two complementary lower-body pairings.",
                  "Tre runder med to utfyllende par for underkroppen.",
                  minutes: 42, difficulty: "Intermediate",
                  tags: ["superset", "legs", "bein", "glutes", "setemuskler", "hamstrings", "quads"],
                  moves: [
                    exercise("Goblet Squat", 3, 10, 20),
                    exercise("Romanian Deadlift", 3, 10, 90),
                    exercise("Reverse Lunge", 3, 10, 20),
                    exercise("Hip Thrust", 3, 12, 90)
                  ],
                  groups: [
                    group(1...2, .superset, rounds: 3),
                    group(3...4, .superset, rounds: 3)
                  ]),
            entry(19, "Full Body Circuit", "Fullkropp – sirkeltrening",
                  "Three rounds across five stations; recover at the last station.",
                  "Tre runder med fem stasjoner og pause etter siste stasjon.",
                  minutes: 30, difficulty: "Beginner",
                  tags: ["circuit", "sirkeltrening", "fullbody", "fullkropp", "home", "bodyweight", "legs", "chest", "core"],
                  moves: [
                    exercise("Bodyweight Squat", 3, 12, 15),
                    exercise("Push Up", 3, 8, 15),
                    exercise("Glute Bridge", 3, 12, 15),
                    exercise("Bird Dog", 3, 10, 15),
                    timedExercise("Plank", 3, 30, 90)
                  ],
                  groups: [
                    group(1...5, .circuit, rounds: 3)
                  ]),
            entry(20, "16 Minute Strength EMOM", "Styrke-EMOM – 16 minutter",
                  "Four stations repeated four times, one minute per station.",
                  "Fire stasjoner over fire runder, ett minutt per stasjon.",
                  minutes: 23, difficulty: "Intermediate",
                  tags: ["emom", "timed", "fullbody", "fullkropp", "legs", "back", "chest", "core"],
                  moves: [
                    exercise("Goblet Squat", 4, 8, 15),
                    exercise("One Arm Dumbbell Row", 4, 8, 15),
                    exercise("Push Up", 4, 8, 15),
                    exercise("Reverse Lunge", 4, 8, 15)
                  ],
                  groups: [
                    group(1...4, .emom, rounds: 4, clockSeconds: 60)
                  ]),
            entry(21, "12 Minute Strength AMRAP", "Styrke-AMRAP – 12 minutter",
                  "Repeat controlled rounds for twelve minutes; stop if form fades.",
                  "Gjenta kontrollerte runder i 12 minutter. Stopp ved teknikkfall.",
                  minutes: 20, difficulty: "Intermediate",
                  tags: ["amrap", "timed", "fullbody", "fullkropp", "home", "legs", "chest", "core"],
                  moves: [
                    exercise("Bodyweight Squat", 1, 10, 15),
                    exercise("Push Up", 1, 8, 15),
                    exercise("Reverse Lunge", 1, 8, 15),
                    exercise("Bird Dog", 1, 10, 15)
                  ],
                  groups: [
                    group(1...4, .amrap, rounds: 1, clockSeconds: 720)
                  ]),
            entry(22, "Runner Strength", "Styrke for løpere",
                  "Single-leg strength, posterior-chain work and trunk control.",
                  "Ettbeinsstyrke, baksidekjede og kjernestabilitet for løpere.",
                  minutes: 38, difficulty: "Intermediate",
                  tags: ["runners", "running support", "legs", "bein", "glutes", "hamstrings", "core", "fullbody"],
                  moves: [
                    exercise("Bulgarian Split Squat", 3, 8, 75),
                    exercise("Romanian Deadlift", 3, 10, 90),
                    exercise("Standing Calf Raise", 3, 15, 45),
                    exercise("Pallof Press", 3, 10, 45),
                    exercise("Dead Bug", 2, 10, 45)
                  ]),
            entry(101, "Core Foundations", "Kjerne – grunnøkt",
                  "Build controlled trunk strength without equipment.",
                  "Bygg kontrollert kjernestyrke uten utstyr.",
                  minutes: 15, difficulty: "Beginner",
                  tags: ["core collection", "core", "kjerne", "abs", "mage", "no equipment"],
                  moves: [
                    exercise("Dead Bug", 2, 16, 30, cue: tr("8 per side.", "8 på hver side.")),
                    exercise("Bird Dog", 2, 16, 30, cue: tr("8 per side.", "8 på hver side.")),
                    exercise("90-Degree Crunch", 2, 10, 30),
                    timedExercise("Plank", 2, 20, 30)
                  ]),
            entry(102, "Core Stability Circuit", "Kjernestabilitet – sirkel",
                  "Three controlled rounds of trunk stability work.",
                  "Tre kontrollerte runder med kjernestabilitet.",
                  minutes: 20, difficulty: "Intermediate",
                  tags: ["core collection", "core", "kjerne", "abs", "mage", "no equipment", "circuit"],
                  moves: [
                    exercise("Dead Bug", 3, 16, 10, cue: tr("8 per side.", "8 på hver side.")),
                    exercise("Bird Dog", 3, 16, 10, cue: tr("8 per side.", "8 på hver side.")),
                    timedExercise("Hollow Body Hold", 3, 20, 10),
                    timedExercise("Side Plank", 3, 40, 60, cue: tr("20 seconds per side.", "20 sekunder per side."))
                  ],
                  groups: [group(1...4, .circuit, rounds: 3)]),
            entry(103, "Six Pack Builder", "Bygg magestyrke",
                  "Progressive abdominal resistance.", "Progressiv belastning av magen.",
                  minutes: 30, difficulty: "Advanced",
                  tags: ["core collection","core","kjerne","abs","mage","gym"],
                  moves: [
                    exercise("Cable Crunch", 3, 12, 75),
                    exercise("Hanging Knee Raise", 3, 12, 75),
                    exercise("Ab Wheel Rollout", 3, 8, 75),
                    exercise("Pallof Press", 2, 24, 45, cue: tr("12 repetitions per side.", "12 repetisjoner på hver side."))
                  ]),
            entry(104, "Runner's Core", "Kjerne for løpere",
                  "Controlled trunk stability.", "Kontrollert kjernestabilitet.",
                  minutes: 20, difficulty: "Beginner",
                  tags: ["core collection","core","kjerne","abs","mage","no equipment"],
                  moves: [
                    exercise("Dead Bug", 2, 20, 30, cue: tr("10 repetitions per side.", "10 repetisjoner på hver side.")),
                    exercise("Bird Dog", 2, 20, 30, cue: tr("10 repetitions per side.", "10 repetisjoner på hver side.")),
                    timedExercise("Side Plank", 2, 60, 30, cue: tr("Split the hold equally between sides.", "Fordel holdetiden likt mellom sidene.")),
                    timedExercise("Plank", 2, 30, 30)
                  ]),
            entry(105, "Science-Based Abs", "Vitenskapsbasert magetrening",
                  "Progressive flexion and controlled pelvic movement.", "Progressiv magefleksjon og kontrollert bekkenbevegelse.",
                  minutes: 25, difficulty: "Intermediate",
                  tags: ["core collection","core","kjerne","abs","mage","gym"],
                  moves: [
                    exercise("Face-away Cable Crunch", 3, 12, 90),
                    exercise("Ab Mat Crunch", 3, 12, 60),
                    exercise("Reverse Crunch", 3, 12, 60),
                    exercise("Hanging Knee Raise", 3, 10, 60)
                  ]),
            entry(106, "Elite Core", "Avansert kjernestyrke",
                  "Controlled demanding bodyweight movements.", "Krevende kroppsvektøvelser med kontroll.",
                  minutes: 35, difficulty: "Advanced",
                  tags: ["core collection","core","kjerne","abs","mage","gym"],
                  moves: [
                    exercise("Strict Toes-to-Bar", 3, 6, 90),
                    exercise("TRX BOSU Pike", 3, 8, 90),
                    exercise("Ab Wheel Rollout", 3, 8, 90),
                    timedExercise("Hollow Body Hold", 3, 30, 60)
                  ]),
            entry(107, "Standing Core", "Stående kjernetrening",
                  "Resist rotation with controlled cable work.", "Motstå rotasjon med kontrollert kabelarbeid.",
                  minutes: 15, difficulty: "Intermediate",
                  tags: ["core collection","core","kjerne","abs","mage","gym"],
                  moves: [
                    exercise("Pallof Press", 3, 24, 45, cue: tr("12 repetitions per side.", "12 repetisjoner på hver side.")),
                    timedExercise("Up/Down Carry", 3, 60, 60, cue: tr("30 seconds per arm position.", "30 sekunder per armposisjon."))
                  ]),
            entry(108, "No Equipment Abs", "Mage uten utstyr",
                  "Three rounds of controlled abdominal work.", "Tre runder med kontrollert magetrening.",
                  minutes: 20, difficulty: "Intermediate",
                  tags: ["core collection","core","kjerne","abs","mage","no equipment","circuit"],
                  moves: [
                    exercise("Reverse Crunch", 3, 15, 10),
                    exercise("Bicycle Crunch", 3, 20, 10),
                    exercise("90-Degree Crunch", 3, 15, 10),
                    timedExercise("Hollow Body Hold", 3, 20, 10),
                    timedExercise("Side Plank", 3, 40, 60, cue: tr("Split the hold equally between sides.", "Fordel holdetiden likt mellom sidene."))
                  ], groups: [group(1...5, .circuit, rounds: 3)]),
            entry(109, "Core Burn", "Mage – intensiv sirkel",
                  "Timed circuit with controlled technique.", "Tidsstyrt sirkel med kontrollert teknikk.",
                  minutes: 17, difficulty: "Advanced",
                  tags: ["core collection","core","kjerne","abs","mage","no equipment","circuit"],
                  moves: [
                    timedExercise("V-up", 3, 30, 10),
                    timedExercise("Mountain Climber", 3, 30, 10),
                    timedExercise("Russian Twist", 3, 30, 10),
                    timedExercise("Reverse Crunch", 3, 30, 10),
                    timedExercise("Hollow Body Hold", 3, 30, 40)
                  ], groups: [group(1...5, .circuit, rounds: 3)]),
            entry(110, "Athletic Core", "Kjerne for idrett",
                  "Anti-rotation and trunk control.", "Antirotasjon og kjernekontroll.",
                  minutes: 25, difficulty: "Intermediate",
                  tags: ["core collection","core","kjerne","abs","mage","gym","superset"],
                  moves: [
                    exercise("Pallof Press", 3, 20, 15, cue: tr("10 repetitions per side.", "10 repetisjoner på hver side.")),
                    exercise("Dead Bug", 3, 20, 60, cue: tr("10 repetitions per side.", "10 repetisjoner på hver side.")),
                    exercise("Bird Dog", 3, 20, 15, cue: tr("10 repetitions per side.", "10 repetisjoner på hver side.")),
                    timedExercise("Side Plank", 3, 40, 60, cue: tr("Split the hold equally between sides.", "Fordel holdetiden likt mellom sidene."))
                  ], groups: [group(1...2, .superset, rounds: 3), group(3...4, .superset, rounds: 3)]),
            entry(111, "Hollywood Core", "Hollywood – kjernestyrke",
                  "Controlled stability and loaded trunk work.", "Kontrollert stabilitet og belastet kjernetrening.",
                  minutes: 25, difficulty: "Intermediate",
                  tags: ["core collection","core","kjerne","abs","mage"],
                  moves: [
                    exercise("Dead Bug", 3, 20, 45, cue: tr("10 per side.", "10 på hver side.")),
                    exercise("Pallof Press", 3, 24, 45, cue: tr("12 per side.", "12 på hver side.")),
                    timedExercise("Weighted Plank", 3, 30, 45),
                    exercise("Plank Pull-through", 3, 10, 45, cue: tr("10 alternating repetitions total.", "10 vekslende repetisjoner totalt."))
                  ]),
            entry(112, "Advanced Ab Strength", "Avansert magestyrke",
                  "Heavy controlled abdominal work.", "Tung kontrollert magetrening.",
                  minutes: 35, difficulty: "Advanced",
                  tags: ["core collection","core","kjerne","abs","mage"],
                  moves: [
                    exercise("Cable Crunch", 3, 10, 90),
                    exercise("Garhammer Raise", 3, 10, 90),
                    exercise("Weighted Decline Crunch", 3, 10, 90),
                    exercise("Ab Wheel Rollout", 3, 8, 90),
                    exercise("Weighted V-ups", 2, 8, 75)
                  ]),
            entry(113, "5 Minute Abs", "Fem minutter mage",
                  "Five timed stations.", "Fem tidsstyrte stasjoner.",
                  minutes: 10, difficulty: "Beginner",
                  tags: ["core collection","core","kjerne","abs","mage","no equipment","circuit"],
                  moves: [
                    timedExercise("Reverse Crunch", 1, 40, 20),
                    timedExercise("90-Degree Crunch", 1, 40, 20),
                    timedExercise("Short Side Plank", 1, 40, 20, cue: tr("Left side.", "Venstre side.")),
                    timedExercise("Short Side Plank", 1, 40, 20, cue: tr("Right side.", "Høyre side.")),
                    timedExercise("Plank", 1, 40, 20)
                  ], groups: [group(1...5, .circuit, rounds: 1)]),
            entry(114, "Superhero Core A", "Superheltkjerne A",
                  "Loaded flexion and anti-rotation.", "Belastet magefleksjon og antirotasjon.",
                  minutes: 30, difficulty: "Advanced",
                  tags: ["core collection","core","kjerne","abs","mage"],
                  moves: [
                    exercise("Cable Crunch", 3, 10, 75),
                    exercise("Pallof Press", 3, 24, 60, cue: tr("12 per side.", "12 på hver side.")),
                    exercise("Hanging Oblique Knee Raise", 3, 12, 60, cue: tr("6 per side.", "6 på hver side.")),
                    exercise("TRX Pike", 3, 8, 75)
                  ]),
            entry(115, "Superhero Core B", "Superheltkjerne B",
                  "Trunk control and endurance.", "Kjernekontroll og utholdenhet.",
                  minutes: 20, difficulty: "Advanced",
                  tags: ["core collection","core","kjerne","abs","mage"],
                  moves: [
                    exercise("Dead Bug", 3, 20, 30, cue: tr("10 per side.", "10 på hver side.")),
                    exercise("Bird Dog", 3, 20, 30, cue: tr("10 per side.", "10 på hver side.")),
                    exercise("Copenhagen Plank with Leg Raise", 3, 12, 60, cue: tr("6 per side.", "6 på hver side.")),
                    timedExercise("Hollow Body Hold", 3, 20, 45)
                  ]),
            entry(116, "Deep Stretch Abs", "Mage med stort bevegelsesutslag",
                  "Controlled range without forcing lumbar extension.", "Kontrollert bevegelsesutslag uten å tvinge korsryggen i svai.",
                  minutes: 25, difficulty: "Advanced",
                  tags: ["core collection","core","kjerne","abs","mage"],
                  moves: [
                    exercise("Ab Wheel Rollout", 3, 8, 90),
                    exercise("Face-away Cable Crunch", 3, 12, 75),
                    exercise("Ab Mat Crunch", 2, 12, 60),
                    exercise("Ab Mat Reverse Crunch", 3, 12, 60)
                  ]),
            entry(117, "10 Minute Abs", "Ti minutter mage",
                  "Two rounds of five timed stations.", "To runder med fem tidsstyrte stasjoner.",
                  minutes: 15, difficulty: "Intermediate",
                  tags: ["core collection","core","kjerne","abs","mage","no equipment","circuit"],
                  moves: [
                    timedExercise("Reverse Crunch with Lift", 2, 40, 20),
                    timedExercise("Dead Bug", 2, 40, 20),
                    timedExercise("Mountain Climber", 2, 40, 20),
                    timedExercise("Hollow Body Hold", 2, 40, 20),
                    timedExercise("Plank", 2, 40, 20)
                  ], groups: [group(1...5, .circuit, rounds: 2)]),
            entry(23, "Dumbbell-Only Upper Body", "Overkropp – kun manualer",
                  "A complete push and pull session with dumbbells.",
                  "Komplett press- og trekkøkt med manualer.",
                  minutes: 35, difficulty: "Beginner",
                  tags: ["dumbbells", "home", "overkropp", "upper body", "chest", "back", "shoulders", "arms"],
                  moves: [
                    exercise("Dumbbell Bench Press", 3, 10, 60),
                    exercise("One Arm Dumbbell Row", 3, 10, 60),
                    exercise("Dumbbell Shoulder Press", 3, 10, 60),
                    exercise("Dumbbell Curl", 2, 12, 45),
                    exercise("Overhead Triceps Extension", 2, 12, 45)
                  ])
        ]
    }
}

extension RunningWorkoutTemplate {
    /// Keep the native running prescription intact, including repetitions,
    /// recoveries, per-rep overrides and the route. All plan pickers use this.
    func plannedSession() -> PlannedSession {
        var result = PlannedSession(
            id: UUID(), title: title, kind: .running, scheduledStart: nil,
            durationMinutes: estimatedDurationSeconds.map {
                Int(($0 / 60).rounded(.up))
            },
            targetDistanceKilometers: nil,
            targetPaceSecondsPerKilometer: nil, routeID: routeID,
            exercises: [], notes: summary
        )
        result.runningWorkout = self
        return result
    }
}
