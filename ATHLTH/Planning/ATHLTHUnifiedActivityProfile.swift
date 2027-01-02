import Foundation

/// One activity interpretation for the existing universal workout timeline.
///
/// This is a projection only: it never opens a HealthKit workout, changes
/// capture ownership or writes a second history record. Legacy workouts
/// retain their original Codable schema and original plan/workout IDs.
/// Normalizes a known activity tag on an existing note block. Unrecognized
/// tags remain instructions; titles are never guessed to be sport names.
/// The same policy is used by the planner, live router and launch admission.
enum ATHLTHWorkoutActivityTagPolicy {
    static func activity(for block: WorkoutTemplateBlock)
        -> CustomQuickWorkoutActivity? {
        guard block.kind == .note,
              let raw = block.activityTag?.trimmingCharacters(
                in: .whitespacesAndNewlines
              ).lowercased(),
              !raw.isEmpty else { return nil }
        let tag = raw.filter { $0.isLetter || $0.isNumber }
        switch tag {
        case "cycling", "bicycle", "biking": return .cycling
        case "rowing", "row": return .rowing
        case "stairclimber", "stairclimbing", "stairs": return .stairClimber
        case "hiit": return .hiit
        case "circuit", "circuittraining": return .circuit
        case "functional", "functionaltraining": return .functional
        case "mobility": return .mobility
        case "yoga": return .yoga
        case "sports", "sport": return .sports
        case "other": return .other
        default: return nil
        }
    }
}

extension ATHLTHTripWarmup {
    /// The walk to the training place. It is not a sport and must not turn
    /// an empty or strength workout into running, or a mixed session.
    static func isJourney(_ block: WorkoutTemplateBlock) -> Bool {
        block.kind == .run && block.activityTag == blockTag
    }

    static func withoutJourneys(_ blocks: [WorkoutTemplateBlock]) -> [WorkoutTemplateBlock] {
        blocks.filter { !isJourney($0) }
    }

    /// The route a running or walking recorder follows. A journey never
    /// replaces a route that belongs to the workout, and it is not a session
    /// route for strength or any other sport. Those workouts still start,
    /// and the warm-up does not change their type.
    static func navigationRouteID(
        blocks: [WorkoutTemplateBlock],
        selectedRouteID: UUID?,
        workoutKind: WorkoutKind
    ) -> UUID? {
        let journeyIDs = Set(blocks.compactMap { isJourney($0) ? $0.routeID : nil })
        let sportBlocks = withoutJourneys(blocks)
        let selected = selectedRouteID.flatMap { journeyIDs.contains($0) ? nil : $0 }
        if let own = ATHLTHPlannedRoutePreviewPolicy.activeRouteID(
            selectedRouteID: selected, routeTitle: nil, blocks: sportBlocks
        ) {
            return own
        }
        guard workoutKind == .running || workoutKind == .walking,
              journeyIDs.count == 1, let trip = journeyIDs.first else { return nil }
        let sportRuns = sportBlocks.filter { $0.kind == .run && !$0.isActiveRecovery }
        if !sportRuns.isEmpty && sportRuns.allSatisfy({ $0.isIndoor == true }) { return nil }
        return trip
    }
}

 
/// Sport-specific presentation and target policy for the ONE existing
/// workout timeline. Does not allocate a HealthKit session, save a workout,
/// or claim that a planned metric was measured by a sensor.
enum ATHLTHWorkoutSportMode: Equatable {
    case running, walking, strength, cycling, rowing, stairClimber
    case hiit, circuit, functional, yoga, meditation, mobility, sports, other
    case recovery, instructions

    init(category: String) {
        let normalized = category.lowercased()
            .filter { $0.isLetter || $0.isNumber }
        switch normalized {
        case "running", "treadmill": self = .running
        case "walking", "hiking": self = .walking
        case "strength": self = .strength
        case "cycling", "biking", "bicycle": self = .cycling
        case "rowing", "row": self = .rowing
        case "stairclimber", "stairclimbing", "stairs": self = .stairClimber
        case "hiit": self = .hiit
        case "circuit", "circuittraining": self = .circuit
        case "functional", "functionaltraining": self = .functional
        case "yoga": self = .yoga
        case "meditation": self = .meditation
        case "mobility", "stretching": self = .mobility
        case "sports", "sport": self = .sports
        case "recovery", "rest": self = .recovery
        case "instructions", "note": self = .instructions
        default: self = .other
        }
    }

    static func forBlock(_ block: WorkoutTemplateBlock) -> Self {
        switch block.kind {
        case .run:
            return block.cardioActivity == .walking ? .walking : .running
        case .exercise:
            return .strength
        case .rest:
            return .recovery
        case .note:
            if let activity = ATHLTHWorkoutActivityTagPolicy.activity(for: block) {
                return Self(category: activity.rawValue)
            }
            if block.wellnessKind == .meditation { return .meditation }
            if block.wellnessKind == .yoga { return .yoga }
            return block.wellnessKind == nil ? .instructions : .mobility
        }
    }

    /// Canonical live category for the CURRENT step of a multi-sport workout.
    /// A plan may be "hybrid" overall, but a single active step is cycling,
    /// strength, running, recovery, and so on. This is presentation metadata,
    /// never permission to change the original recording owner.
    var category: String {
        switch self {
        case .running: return "running"
        case .walking: return "walking"
        case .strength: return "strength"
        case .cycling: return "cycling"
        case .rowing: return "rowing"
        case .stairClimber: return "stairclimber"
        case .hiit: return "hiit"
        case .circuit: return "circuit"
        case .functional: return "functional"
        case .yoga: return "yoga"
        case .meditation: return "meditation"
        case .mobility: return "mobility"
        case .sports: return "sports"
        case .other: return "other"
        case .recovery: return "recovery"
        case .instructions: return "instructions"
        }
    }

    /// Existing capture engines stay authoritative. A sport changes the
    /// controls shown to the athlete, never the recording owner.
    var engine: ATHLTHLiveWorkoutEngine {
        switch self {
        case .running, .walking, .rowing, .stairClimber: return .endurance
        case .strength: return .strength
        case .cycling: return .cycling
        case .yoga, .meditation, .mobility: return .mobility
        case .recovery: return .recovery
        case .hiit, .circuit, .functional, .sports, .other, .instructions:
            return .instructions
        }
    }

    var title: String {
        switch self {
        case .running: return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case .walking: return ATHLTHLocalization.choose(english: "Walking", norwegian: "Gåing")
        case .strength: return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        case .cycling: return ATHLTHLocalization.choose(english: "Cycling", norwegian: "Sykling")
        case .rowing: return ATHLTHLocalization.choose(english: "Rowing", norwegian: "Roing")
        case .stairClimber: return ATHLTHLocalization.choose(english: "Stair climbing", norwegian: "Trappetrening")
        case .hiit: return "HIIT"
        case .circuit: return ATHLTHLocalization.choose(english: "Circuit training", norwegian: "Sirkeltrening")
        case .functional: return ATHLTHLocalization.choose(english: "Functional training", norwegian: "Funksjonell trening")
        case .yoga: return "Yoga"
        case .meditation: return ATHLTHLocalization.choose(english: "Meditation", norwegian: "Meditasjon")
        case .mobility: return ATHLTHLocalization.choose(english: "Mobility", norwegian: "Bevegelighet")
        case .sports: return ATHLTHLocalization.choose(english: "Sports", norwegian: "Idrett")
        case .other: return ATHLTHLocalization.choose(english: "Other workout", norwegian: "Annen trening")
        case .recovery: return ATHLTHLocalization.choose(english: "Recovery", norwegian: "Pause")
        case .instructions: return ATHLTHLocalization.choose(english: "Instructions", norwegian: "Veiledning")
        }
    }

    var systemImage: String {
        switch self {
        case .running: return "figure.run"
        case .walking: return "figure.walk"
        case .strength: return "dumbbell.fill"
        case .cycling: return "bicycle"
        case .rowing: return "figure.rower"
        case .stairClimber: return "figure.stairs"
        case .hiit: return "timer"
        case .circuit: return "repeat"
        case .functional: return "figure.strengthtraining.functional"
        case .yoga: return "figure.yoga"
        case .meditation: return "brain.head.profile"
        case .mobility: return "figure.cooldown"
        case .sports: return "sportscourt"
        case .other: return "figure.mixed.cardio"
        case .recovery: return "pause.circle"
        case .instructions: return "text.alignleft"
        }
    }

    var nextActionTitle: String {
        switch self {
        case .strength:
            return ATHLTHLocalization.choose(english: "Complete set & next", norwegian: "Fullfør sett og neste")
        case .running, .walking, .cycling, .rowing, .stairClimber,
             .hiit, .circuit, .functional:
            return ATHLTHLocalization.choose(english: "Complete interval & next", norwegian: "Fullfør intervall og neste")
        case .recovery:
            return ATHLTHLocalization.choose(english: "End rest & next", norwegian: "Avslutt pause og neste")
        case .yoga, .meditation, .mobility, .sports, .other, .instructions:
            return ATHLTHLocalization.choose(english: "Next step", norwegian: "Neste del")
        }
    }

    /// Bare instruction blocks must not display a made-up exercise target.
    var showsPlannedTargets: Bool { self != .instructions }
}

 
/// One planned-target schema for ALL sport modes, including mixed sessions.
/// These are prescriptions from the existing recipe, never measured values.
/// Callers must supply separately verified sensor metrics for actual results.
enum ATHLTHPlannedLiveTargetKind: String, Hashable {
    case time, distance, pace, incline, repetitions, weight, heartRateZone, effort
}

struct ATHLTHPlannedLiveTarget: Hashable {
    let kind: ATHLTHPlannedLiveTargetKind
    let label: String
    let systemImage: String
}

enum ATHLTHUniversalPlannedTargetPolicy {
    static func targets(for block: WorkoutTemplateBlock) -> [ATHLTHPlannedLiveTarget] {
        let mode = ATHLTHWorkoutSportMode.forBlock(block)
        guard mode.showsPlannedTargets else { return [] }

        var result: [ATHLTHPlannedLiveTarget] = []
        func append(
            _ kind: ATHLTHPlannedLiveTargetKind,
            _ label: String,
            _ icon: String
        ) {
            result.append(.init(kind: kind, label: label, systemImage: icon))
        }

        if let seconds = block.durationSeconds, seconds.isFinite, seconds > 0 {
            let time = seconds < 60
                ? ATHLTHLocalization.choose(english: "\(Int(seconds)) sec", norwegian: "\(Int(seconds)) sek")
                : "\(Int(seconds / 60)) min"
            append(.time, time, "clock")
        }

        switch mode {
        case .running, .walking, .cycling, .rowing, .stairClimber:
            if let distance = block.distanceMeters,
               distance.isFinite, distance > 0 {
                append(.distance, String(format: ATHLTHLocalization.choose(english: "%.2f km target", norwegian: "%.2f km mål"), distance / 1000),
                       "point.topleft.down.curvedto.point.bottomright.up")
            }
        default: break
        }

        if mode == .running || mode == .walking {
            if let pace = block.targetPaceSecondsPerKilometer,
               pace.isFinite, (100...2400).contains(pace) {
                let rounded = Int(pace.rounded())
                append(.pace, String(format: ATHLTHLocalization.choose(english: "%d:%02d/km target", norwegian: "%d:%02d/km mål"),
                                     rounded / 60, rounded % 60), "speedometer")
            }
            if let incline = block.treadmillInclinePercent,
               incline.isFinite, (0...40).contains(incline) {
                append(.incline, String(format: ATHLTHLocalization.choose(english: "%.1f %% target", norwegian: "%.1f %% mål"), incline),
                       "mountain.2")
            }
        }

        if mode == .strength {
            if let reps = block.repetitions, reps > 0 {
                append(.repetitions, ATHLTHLocalization.choose(english: "\(reps) reps target", norwegian: "\(reps) reps mål"), "number")
            }
            if let kg = block.targetWeightKilograms, kg.isFinite, kg > 0 {
                append(.weight, String(format: ATHLTHLocalization.choose(english: "%.1f kg target", norwegian: "%.1f kg mål"), kg), "scalemass")
            }
        }

        if mode != .recovery {
            if let zoneLabel = block.sourceIntensityZoneLabel,
               !zoneLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                append(.heartRateZone, ATHLTHLocalization.choose(english: "Zone \(zoneLabel)", norwegian: "Sone \(zoneLabel)"), "heart")
            } else if let zone = block.targetHeartRateZone,
                      (1...5).contains(zone) {
                append(.heartRateZone, ATHLTHLocalization.choose(english: "Zone \(zone)", norwegian: "Sone \(zone)"), "heart")
            }
            if let effort = block.targetEffortRPE,
               (1...10).contains(effort) {
                append(.effort, "RPE \(effort)/10", "gauge")
            }
        }
        return result
    }
}

struct ATHLTHUnifiedActivityProfile: Equatable {
    let category: String
    let workoutKind: WorkoutKind

    /// A new editor has no sport until the athlete adds a real activity.
    /// Keep the legacy nonoptional model intact for existing saved workouts.
    static func detected(blocks: [WorkoutTemplateBlock],
                         fallbackKind: WorkoutKind = .custom) -> Self? {
        guard ATHLTHTripWarmup.withoutJourneys(blocks).contains(where: { block in
            guard !block.isRestOrActiveRecovery else { return false }
            let mode = ATHLTHWorkoutSportMode.forBlock(block)
            return mode != .instructions && mode != .recovery
        }) else { return nil }
        return Self(blocks: blocks, fallbackKind: fallbackKind)
    }

    var displayTitle: String {
        switch category {
        case "hybrid": return "Hybrid"
        case "recovery": return ATHLTHLocalization.choose(english: "Recovery", norwegian: "Restitusjon")
        case "custom": return ATHLTHLocalization.choose(english: "Custom", norwegian: "Egendefinert")
        default: return ATHLTHWorkoutSportMode(category: category).title
        }
    }

    var displaySymbol: String {
        switch category {
        case "hybrid": return "figure.mixed.cardio"
        case "custom": return "slider.horizontal.3"
        case "treadmill": return "figure.run.treadmill"
        default: return ATHLTHWorkoutSportMode(category: category).systemImage
        }
    }

    init(
        blocks: [WorkoutTemplateBlock],
        fallbackKind: WorkoutKind = .custom,
        includesSupportingPhases: Bool = false
    ) {
        // The journey to a training place is warm-up travel. It never
        // chooses the sport, even when it is the only step so far.
        let sportBlocks = ATHLTHTripWarmup.withoutJourneys(blocks)
        // Classify the primary session by substantive main efforts. Warm-up,
        // cool-down, active recovery and notes are still part of execution.
        // If there is no main effort, retain the actual supporting activity
        // (e.g. a standalone warm-up) rather than inventing a sport.
        let main = sportBlocks.filter { block in
            guard block.resolvedPhase == .main, !block.isRestOrActiveRecovery else { return false }
            let mode = ATHLTHWorkoutSportMode.forBlock(block)
            return mode != .instructions && mode != .recovery
        }
        let classifiedBlocks = includesSupportingPhases || main.isEmpty ? sportBlocks : main
        let cardio = classifiedBlocks.filter {
            $0.kind == .run && !$0.isActiveRecovery
        }
        // Old walking recipes may contain untagged .run blocks. Do not
        // reinterpret them as running merely because of an old block schema.
        let legacyWalking = fallbackKind == .walking && !cardio.isEmpty &&
            cardio.allSatisfy { $0.cardioActivity == nil }
        let walking = legacyWalking || cardio.contains {
            $0.cardioActivity == .walking
        }
        let running = !legacyWalking && cardio.contains {
            $0.cardioActivity != .walking
        }
        let strength = classifiedBlocks.contains { $0.kind == .exercise }
        let tagged = Set(classifiedBlocks.compactMap {
            ATHLTHWorkoutActivityTagPolicy.activity(for: $0)
        })
        let cycling = tagged.contains(.cycling)
        let wellness = classifiedBlocks.compactMap(\.wellnessKind)
        let mobility = !wellness.isEmpty ||
            tagged.contains(.mobility) || tagged.contains(.yoga)
        // Yoga and mobility are one wellness family, not two workout
        // recordings. Other explicitly tagged sports have distinct segments.
        let otherSports = tagged.subtracting([
            .cycling, .yoga, .mobility
        ])
        // Running and walking are one endurance recording family. A
        // run/walk interval plan must not become an unsupported hybrid only
        // because its warm-up, recoveries or work segments alternate gait.
        // Their individual block cardioActivity tags remain unchanged.
        let endurance = running || walking
        let activities = [endurance, strength, cycling, mobility]
            .filter { $0 }.count + otherSports.count

        if activities > 1 {
            category = "hybrid"
            workoutKind = .custom
        } else if running {
            let treadmill = !cardio.isEmpty && cardio.allSatisfy {
                $0.isIndoor == true && $0.treadmillInclinePercent != nil
            }
            category = treadmill ? "treadmill" : "running"
            workoutKind = .running
        } else if walking {
            category = "walking"
            workoutKind = .walking
        } else if strength {
            category = "strength"
            workoutKind = .strength
        } else if cycling {
            // Cycling has its own planned activity and live presentation.
            // The legacy WorkoutKind remains .custom until a separately
            // tested cycling capture owner is implemented.
            category = "cycling"
            workoutKind = .custom
        } else if mobility {
            let meditationOnly = !wellness.isEmpty &&
                wellness.allSatisfy { $0 == .meditation } &&
                !tagged.contains(.yoga) && !tagged.contains(.mobility)
            category = meditationOnly ? "recovery" : "mobility"
            workoutKind = meditationOnly ? .recovery : .mobility
        } else if let sport = otherSports.first {
            // These use the shared plan format while preserving a dedicated
            // sport identity until a verified capture adapter is available.
            category = sport.rawValue.lowercased()
            workoutKind = .custom
        } else {
            // Only notes/rests have no specific activity; preserve legacy
            // intent and never fabricate exercise volume or GPS distance.
            workoutKind = fallbackKind
            switch fallbackKind {
            case .running: category = "running"
            case .walking: category = "walking"
            case .strength: category = "strength"
            case .mobility: category = "mobility"
            case .recovery: category = "recovery"
            default: category = "custom"
            }
        }
    }

    /// Existing saved plans may predate the universal block timeline.
    /// Trust an explicit saved category when there are no structured blocks,
    /// then fall back to the original WorkoutKind. Never parse the title.
    static func category(for workout: PlannedSession) -> String {
        category(for: workout, includesSupportingPhases: false)
    }

    /// Capture admission must validate every actual segment, not just the
    /// primary training label. No warm-up is dropped from a device transfer.
    static func executionCategory(for workout: PlannedSession) -> String {
        category(for: workout, includesSupportingPhases: true)
    }

    private static func category(for workout: PlannedSession,
                                 includesSupportingPhases: Bool) -> String {
        let blocks = workout.resolvedWorkoutBlocks
        if !blocks.isEmpty {
            return Self(blocks: blocks, fallbackKind: workout.kind,
                        includesSupportingPhases: includesSupportingPhases).category
        }
        let saved = workout.workoutCategory?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch saved {
        case "running", "walking", "strength", "cycling", "mobility",
             "recovery", "hybrid", "custom", "treadmill":
            return saved!
        case "yoga", "stretching", "meditation":
            return saved == "meditation" ? "recovery" : "mobility"
        case "rowing", "stairclimber", "stair_climbing", "hiit",
             "circuit", "functional", "sports", "other":
            return saved == "stair_climbing" ? "stairclimber" : saved!
        case "hiking":
            return "walking"
        default:
            return Self(blocks: [], fallbackKind: workout.kind).category
        }
    }
}
