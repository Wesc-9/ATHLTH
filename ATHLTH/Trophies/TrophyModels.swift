import Foundation

enum TrophyCategory: String, CaseIterable, Identifiable, Codable, Hashable {
    case signature
    case walking
    case endurance
    case strength
    case consistency
    case goals
    case recovery
    case challenges

    var id: String { rawValue }

    var title: String {
        switch self {
        case .signature:
            return ATHLTHLocalization.choose(english: "ATHLTH", norwegian: "ATHLTH")
        case .walking:
            return ATHLTHLocalization.choose(english: "Walking & outdoors", norwegian: "Gåing og friluftsliv")
        case .endurance:
            return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case .strength:
            return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        case .consistency:
            return ATHLTHLocalization.choose(english: "Consistency", norwegian: "Treningsrutine")
        case .goals:
            return ATHLTHLocalization.choose(english: "Goals", norwegian: "Mål")
        case .recovery:
            return ATHLTHLocalization.choose(english: "Health & recovery", norwegian: "Helse og restitusjon")
        case .challenges:
            return ATHLTHLocalization.choose(english: "Challenges", norwegian: "Utfordringer")
        }
    }

    var systemImage: String {
        switch self {
        case .signature: return "sparkles"
        case .walking: return "figure.walk"
        case .endurance: return "figure.run"
        case .strength: return "dumbbell.fill"
        case .consistency: return "flame.fill"
        case .goals: return "target"
        case .recovery: return "moon.stars.fill"
        case .challenges: return "person.2.fill"
        }
    }
}

enum TrophyRarity: Int, CaseIterable, Codable, Hashable, Comparable {
    case core = 0
    case rare = 1
    case epic = 2
    case signature = 3

    static func < (lhs: TrophyRarity, rhs: TrophyRarity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var title: String {
        switch self {
        case .core:
            return ATHLTHLocalization.choose(english: "Bronze", norwegian: "Bronse")
        case .rare:
            return ATHLTHLocalization.choose(english: "Silver", norwegian: "Sølv")
        case .epic, .signature:
            return ATHLTHLocalization.choose(english: "Gold", norwegian: "Gull")
        }
    }
}

enum ATHLTHAwardClass: String, Codable, Hashable {
    case achievement
    case trophy

    var title: String {
        switch self {
        case .achievement:
            return ATHLTHLocalization.choose(
                english: "Medal",
                norwegian: "Medalje"
            )
        case .trophy:
            return ATHLTHLocalization.choose(
                english: "Trophy",
                norwegian: "Pokal"
            )
        }
    }
}

enum PrestigeTrophyCatalog {
    static let halfMarathonID =
        "signature.half-marathon"
    static let longRun30KID =
        "signature.long-run-30k"
    static let marathonID =
        "signature.marathon"
    static let ultra50KID =
        "signature.ultra-50k"

    // Difficult strength trophies. These stay separate from the evolving
    // achievement series so they feel like major collectible milestones.
    static let strength100SessionsID =
        "trophy.strength.100-sessions"
    static let strength250SessionsID =
        "trophy.strength.250-sessions"
    static let strength500SessionsID =
        "trophy.strength.500-sessions"
    static let strength100KVolumeID =
        "trophy.strength.100k-volume"
    static let strength500KVolumeID =
        "trophy.strength.500k-volume"
    static let strengthMillionVolumeID =
        "trophy.strength.million-volume"
    static let strength10KSessionVolumeID =
        "trophy.strength.10k-session-volume"
    static let strength20KSessionVolumeID =
        "trophy.strength.20k-session-volume"
    static let strength1000SetsID =
        "trophy.strength.1000-working-sets"
    static let strength25000RepsID =
        "trophy.strength.25000-working-reps"

    // Difficult running trophies based on verified Apple Health history.
    static let running250SessionsID =
        "trophy.running.250-sessions"
    static let running500SessionsID =
        "trophy.running.500-sessions"
    static let running1000KID =
        "trophy.running.1000-km"
    static let running5000KID =
        "trophy.running.5000-km"
    static let running10000KID =
        "trophy.running.10000-km"

    static let strengthIDs: [String] = [
        strength100SessionsID,
        strength250SessionsID,
        strength500SessionsID,
        strength100KVolumeID,
        strength500KVolumeID,
        strengthMillionVolumeID,
        strength10KSessionVolumeID,
        strength20KSessionVolumeID,
        strength1000SetsID,
        strength25000RepsID
    ]

    static let runningIDs: [String] = [
        running250SessionsID,
        running500SessionsID,
        running1000KID,
        running5000KID,
        running10000KID
    ]

    static let ids: Set<String> =
        Set(
            [
                halfMarathonID,
                longRun30KID,
                marathonID,
                ultra50KID
            ] +
            strengthIDs +
            runningIDs
        )

    static func isPrestigeTrophy(
        _ id: String
    ) -> Bool {
        // An Arena champion is server-confirmed and deserves a full trophy
        // in the same cabinet. Other placements remain medal awards.
        ids.contains(id) ||
            (id.hasPrefix("tournament.") && id.hasSuffix(".champion"))
    }
}

enum TrophyVerificationSource: String, Codable, Hashable {
    case appleHealth
    case athlth
    case goal
    case challenge
    case mixed

    var title: String {
        switch self {
        case .appleHealth: return "Apple Health"
        case .athlth: return "ATHLTH"
        case .goal: return ATHLTHLocalization.string( "ATHLTH Goal")
        case .challenge: return ATHLTHLocalization.string( "ATHLTH Challenge")
        case .mixed: return ATHLTHLocalization.string( "Verified")
        }
    }

    var systemImage: String {
        switch self {
        case .appleHealth: return "heart.fill"
        case .athlth: return "a.circle.fill"
        case .goal: return "target"
        case .challenge: return "person.2.fill"
        case .mixed: return "checkmark.seal.fill"
        }
    }
}

struct TrophyStageDefinition: Identifiable, Hashable {
    let id: String
    let title: String
    let threshold: Double
    let displayTarget: String
    let rarity: TrophyRarity
}

struct TrophySeriesDefinition: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let category: TrophyCategory
    let verificationSource: TrophyVerificationSource
    let systemImage: String
    let stages: [TrophyStageDefinition]
}

struct PrestigeRunEvidence:
    Hashable,
    Codable
{
    let workoutID: UUID
    let distanceMeters: Double
    let durationSeconds: TimeInterval
    let startedAt: Date
    let endedAt: Date
    let sourceBundleIdentifier: String
    let sourceName: String
    let isIndoor: Bool?
    let wasUserEntered: Bool
}

struct TrophyHealthSnapshot: Hashable, Codable {
    let workoutCount: Int
    let workoutCountReachedAt: [Int: Date]

    let totalRunningDistanceMeters: Double
    let runningDistanceReachedAt: [Int: Date]

    // Optional additions keep older disk caches decodable.
    let runningWorkoutCount: Int?
    let runningWorkoutCountReachedAt: [Int: Date]?
    let maxWorkoutsInDay: Int?
    let workoutDayDensityReachedAt: [Int: Date]?
    let maxWorkoutsInWeek: Int?
    let workoutWeekDensityReachedAt: [Int: Date]?

    let longestRunMeters: Double
    let firstFiveKDate: Date?
    let firstTenKDate: Date?
    let firstHalfMarathonDate: Date?
    let firstMarathonDate: Date?
    let firstHalfMarathonEvidence: PrestigeRunEvidence?
    let firstMarathonEvidence: PrestigeRunEvidence?
    let firstThirtyKRunEvidence: PrestigeRunEvidence?
    let firstFiftyKRunEvidence: PrestigeRunEvidence?

    // Optional so an existing on-device trophy cache from an older ATHLTH
    // build remains decodable after the walking trophy expansion.
    let walkingWorkoutCount: Int?
    let walkingWorkoutCountReachedAt: [Int: Date]?
    let totalWalkingDistanceMeters: Double?
    let walkingDistanceReachedAt: [Int: Date]?
    let longestWalkMeters: Double?
    let firstFiveKWalkDate: Date?
    let firstTenKWalkDate: Date?

    let longestWorkoutStreakDays: Int
    let workoutStreakReachedAt: [Int: Date]

    let qualifyingSleepNights: Int
    let qualifyingSleepNightsReachedAt: [Int: Date]
}

struct TrophyStrengthSnapshot: Hashable {
    let completedWorkoutCount: Int
    let workoutCountReachedAt: [Int: Date]
    let firstWeightedSetDate: Date?
    let totalVolumeKilograms: Double
    let volumeReachedAt: [Int: Date]

    let completedWorkingSetCount: Int
    let workingSetCountReachedAt: [Int: Date]
    let totalWorkingRepetitions: Int
    let workingRepetitionCountReachedAt: [Int: Date]
    let maxWorkoutVolumeKilograms: Double
    let workoutVolumeReachedAt: [Int: Date]
}

struct TrophyProgressItem: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let category: TrophyCategory
    let verificationSource: TrophyVerificationSource
    let systemImage: String

    let currentValue: Double
    let nextTargetValue: Double?
    let currentStage: TrophyStageDefinition?
    let nextStage: TrophyStageDefinition?
    let highestRarity: TrophyRarity
    let unlockedAt: Date?

    let goalID: UUID?
    let journeyMilestonesCompleted: Int?
    let journeyMilestonesTotal: Int?

    var isPrivateGoalAward: Bool {
        goalID != nil || category == .goals || verificationSource == .goal || id.lowercased().hasPrefix("goal.")
    }

    var isUnlocked: Bool {
        unlockedAt != nil || currentStage != nil
    }

    var isComplete: Bool {
        nextStage == nil && isUnlocked
    }

    var displayRarity: TrophyRarity {
        currentStage?.rarity ?? nextStage?.rarity ?? highestRarity
    }

    var progress: Double {
        guard let nextTargetValue, nextTargetValue > 0 else {
            return isUnlocked ? 1 : 0
        }

        let previousThreshold = currentStage?.threshold ?? 0
        let span = max(nextTargetValue - previousThreshold, 0.0001)
        return min(max((currentValue - previousThreshold) / span, 0), 1)
    }

    var stageLabel: String {
        if let currentStage {
            return currentStage.title
        }

        return ATHLTHLocalization.string( "Locked")
    }

    var concreteProgressText: String? {
        guard let nextTargetValue else {
            return nil
        }

        func integer(
            _ value: Double
        ) -> String {
            Int(value.rounded())
                .formatted(
                    .number
                        .grouping(.automatic)
                )
        }

        if id ==
            TrophyCatalog
                .runningDistance
                .id ||
            id ==
            TrophyCatalog
                .walkingDistance
                .id {
            let currentKilometers =
                currentValue / 1_000
            let targetKilometers =
                nextTargetValue / 1_000

            return ATHLTHLocalization.format(
                english: "%.0f / %.0f km",
                norwegian: "%.0f / %.0f km",
                currentKilometers,
                targetKilometers
            )
        }

        if id ==
            TrophyCatalog
                .strengthVolume
                .id {
            return ATHLTHLocalization.format(
                english: "%@ / %@ kg",
                norwegian: "%@ / %@ kg",
                integer(currentValue),
                integer(
                    nextTargetValue
                )
            )
        }

        let unit: String
        switch id {
        case TrophyCatalog
            .workoutMomentum
            .id:
            unit =
                ATHLTHLocalization.choose(
                    english: "workouts",
                    norwegian: "økter"
                )
        case TrophyCatalog
            .walkingSessions
            .id:
            unit =
                ATHLTHLocalization.choose(
                    english: "walks",
                    norwegian: "gåturer"
                )
        case TrophyCatalog
            .streak
            .id:
            unit =
                ATHLTHLocalization.choose(
                    english: "days",
                    norwegian: "dager"
                )
        case TrophyCatalog
            .strengthSessions
            .id:
            unit =
                ATHLTHLocalization.choose(
                    english: "sessions",
                    norwegian: "økter"
                )
        case TrophyCatalog
            .recoveryNights
            .id:
            unit =
                ATHLTHLocalization.choose(
                    english: "nights",
                    norwegian: "netter"
                )
        case TrophyCatalog
            .completedGoals
            .id:
            unit =
                ATHLTHLocalization.choose(
                    english: "goals",
                    norwegian: "mål"
                )
        case TrophyCatalog
            .challengeParticipation
            .id:
            unit =
                ATHLTHLocalization.choose(
                    english: "challenges",
                    norwegian: "challenges"
                )
        case TrophyCatalog
            .challengeWins
            .id:
            unit =
                ATHLTHLocalization.choose(
                    english: "wins",
                    norwegian: "seire"
                )
        case TrophyCatalog
            .friendsChallenged
            .id:
            unit =
                ATHLTHLocalization.choose(
                    english: "friends",
                    norwegian: "venner"
                )
        default:
            if let completed =
                journeyMilestonesCompleted,
               let total =
                journeyMilestonesTotal {
                return ATHLTHLocalization.format(
                    english: "%d / %d milestones",
                    norwegian: "%d / %d milepæler",
                    completed,
                    total
                )
            }
            return nil
        }

        return "\(integer(currentValue)) / \(integer(nextTargetValue)) \(unit)"
    }

    var awardClass: ATHLTHAwardClass {
        PrestigeTrophyCatalog
            .isPrestigeTrophy(id)
            ? .trophy
            : .achievement
    }

    var isPrestigeTrophy: Bool {
        awardClass == .trophy
    }
}

struct TrophyUnlockRecord: Identifiable, Codable, Hashable {
    var id: String { stageKey }

    let stageKey: String
    let trophyID: String
    let stageTitle: String
    let title: String
    let rarity: TrophyRarity
    let category: TrophyCategory
    let verificationSource: TrophyVerificationSource
    let unlockedAt: Date

    var isPrivateGoalAward: Bool {
        category == .goals || verificationSource == .goal || trophyID.lowercased().hasPrefix("goal.")
    }

    var awardClass: ATHLTHAwardClass {
        PrestigeTrophyCatalog
            .isPrestigeTrophy(trophyID)
            ? .trophy
            : .achievement
    }

    var isPrestigeTrophy: Bool {
        awardClass == .trophy
    }
}

enum TrophyCatalog {
    static let workoutMomentum = TrophySeriesDefinition(
        id: "consistency.workout-momentum",
        title: ATHLTHLocalization.choose(english: "Built to Move", norwegian: "Trening i gang"),
        subtitle: ATHLTHLocalization.choose(english: "Keep showing up. Every recorded workout strengthens the Core.", norwegian: "Fortsett å møte opp. Hver registrerte økt teller."),
        category: .consistency,
        verificationSource: .appleHealth,
        systemImage: "figure.run.circle.fill",
        stages: [
            .init(id: "10", title: "Ignition", threshold: 10, displayTarget: "10 workouts", rarity: .core),
            .init(id: "50", title: "Momentum", threshold: 50, displayTarget: "50 workouts", rarity: .rare),
            .init(id: "100", title: "Committed", threshold: 100, displayTarget: "100 workouts", rarity: .epic),
            .init(id: "500", title: "Relentless", threshold: 500, displayTarget: "500 workouts", rarity: .epic),
            .init(id: "1000", title: "Lifetime Motion", threshold: 1_000, displayTarget: "1,000 workouts", rarity: .signature)
        ]
    )

    static let walkingDistance = TrophySeriesDefinition(
        id: "walking.total-distance",
        title: ATHLTHLocalization.choose(english: "Pathfinder", norwegian: "På nye stier"),
        subtitle: ATHLTHLocalization.choose(english: "Every recorded walking workout adds distance to this evolving trophy.", norwegian: "Hver registrerte gåtur gir mer distanse til trofeet."),
        category: .walking,
        verificationSource: .appleHealth,
        systemImage: "figure.walk",
        stages: [
            .init(id: "10", title: "First Paths", threshold: 10_000, displayTarget: "10 km", rarity: .core),
            .init(id: "50", title: "Trail Maker", threshold: 50_000, displayTarget: "50 km", rarity: .rare),
            .init(id: "250", title: "Pathfinder", threshold: 250_000, displayTarget: "250 km", rarity: .epic),
            .init(id: "2500", title: "Long Way Home", threshold: 2_500_000, displayTarget: "2,500 km", rarity: .signature)
        ]
    )

    static let walkingSessions = TrophySeriesDefinition(
        id: "walking.sessions",
        title: ATHLTHLocalization.choose(english: "Keep Walking", norwegian: "Steg for steg"),
        subtitle: ATHLTHLocalization.choose(english: "Build a walking habit one recorded session at a time.", norwegian: "Bygg en gåvane, én registrert tur om gangen."),
        category: .walking,
        verificationSource: .appleHealth,
        systemImage: "shoeprints.fill",
        stages: [
            .init(id: "10", title: "Out the Door", threshold: 10, displayTarget: "10 walks", rarity: .core),
            .init(id: "50", title: "Regular", threshold: 50, displayTarget: "50 walks", rarity: .rare),
            .init(id: "150", title: "Wayfarer", threshold: 150, displayTarget: "150 walks", rarity: .epic),
            .init(id: "1000", title: "Keep Walking", threshold: 1_000, displayTarget: "1,000 walks", rarity: .signature)
        ]
    )

    static let runningDistance = TrophySeriesDefinition(
        id: "endurance.running-distance",
        title: ATHLTHLocalization.choose(english: "Distance Engine", norwegian: "Kilometersamleren"),
        subtitle: ATHLTHLocalization.choose(english: "A single evolving trophy for the running distance you accumulate.", norwegian: "Ett trofé som vokser med distansen du løper."),
        category: .endurance,
        verificationSource: .appleHealth,
        systemImage: "figure.run",
        stages: [
            .init(id: "25", title: "First Miles", threshold: 25_000, displayTarget: "25 km", rarity: .core),
            .init(id: "100", title: "Road Built", threshold: 100_000, displayTarget: "100 km", rarity: .rare),
            .init(id: "500", title: "Distance Engine", threshold: 500_000, displayTarget: "500 km", rarity: .epic),
            .init(id: "2500", title: "Endurance Archive", threshold: 2_500_000, displayTarget: "2,500 km", rarity: .signature)
        ]
    )

    static let streak = TrophySeriesDefinition(
        id: "consistency.training-streak",
        title: ATHLTHLocalization.choose(english: "Unbroken", norwegian: "Uavbrutt"),
        subtitle: ATHLTHLocalization.choose(english: "Consecutive calendar days with at least one recorded workout.", norwegian: "Dager på rad med minst én registrert økt."),
        category: .consistency,
        verificationSource: .appleHealth,
        systemImage: "flame.fill",
        stages: [
            .init(id: "3", title: "Spark", threshold: 3, displayTarget: "3 days", rarity: .core),
            .init(id: "7", title: "Rhythm", threshold: 7, displayTarget: "7 days", rarity: .rare),
            .init(id: "14", title: "Locked In", threshold: 14, displayTarget: "14 days", rarity: .epic),
            .init(id: "90", title: "Unbroken", threshold: 90, displayTarget: "90 days", rarity: .signature)
        ]
    )

    static let workoutDayDensity = TrophySeriesDefinition(
        id: "consistency.workouts-in-day",
        title: ATHLTHLocalization.choose(
            english: "Same-Day Workouts",
            norwegian: "Flere økter samme dag"
        ),
        subtitle: ATHLTHLocalization.choose(
            english: "Complete multiple recorded workouts on the same calendar day.",
            norwegian: "Fullfør flere registrerte treningsøkter på samme kalenderdag."
        ),
        category: .consistency,
        verificationSource: .appleHealth,
        systemImage: "calendar.badge.clock",
        stages: [
            .init(
                id: "2",
                title: ATHLTHLocalization.choose(
                    english: "Double Session",
                    norwegian: "Dobbeltøkt"
                ),
                threshold: 2,
                displayTarget: ATHLTHLocalization.choose(
                    english: "2 workouts in one day",
                    norwegian: "2 økter på én dag"
                ),
                rarity: .rare
            ),
            .init(
                id: "3",
                title: ATHLTHLocalization.choose(
                    english: "Triple Session",
                    norwegian: "Trippeløkt"
                ),
                threshold: 3,
                displayTarget: ATHLTHLocalization.choose(
                    english: "3 workouts in one day",
                    norwegian: "3 økter på én dag"
                ),
                rarity: .epic
            ),
            .init(
                id: "4",
                title: ATHLTHLocalization.choose(
                    english: "Four Sessions",
                    norwegian: "Fire økter samme dag"
                ),
                threshold: 4,
                displayTarget: ATHLTHLocalization.choose(
                    english: "4 workouts in one day",
                    norwegian: "4 økter på én dag"
                ),
                rarity: .signature
            )
        ]
    )

    static let workoutWeekDensity = TrophySeriesDefinition(
        id: "consistency.workouts-in-week",
        title: ATHLTHLocalization.choose(english: "Packed Week", norwegian: "Full treningsuke"),
        subtitle: ATHLTHLocalization.choose(english: "Stack a high number of recorded workouts inside one calendar week.", norwegian: "Mange registrerte økter i samme kalenderuke."),
        category: .consistency,
        verificationSource: .appleHealth,
        systemImage: "calendar.badge.checkmark",
        stages: [
            .init(id: "5", title: "Busy Week", threshold: 5, displayTarget: "5 workouts in one week", rarity: .rare),
            .init(id: "7", title: "Seven Strong", threshold: 7, displayTarget: "7 workouts in one week", rarity: .epic),
            .init(id: "10", title: "Packed Week", threshold: 10, displayTarget: "10 workouts in one week", rarity: .signature)
        ]
    )

    static let strengthSessions = TrophySeriesDefinition(
        id: "strength.sessions",
        title: ATHLTHLocalization.choose(english: "Built Under Load", norwegian: "Sterkere for hver økt"),
        subtitle: ATHLTHLocalization.choose(english: "Strength sessions logged with ATHLTH advanced or simple tracking.", norwegian: "Styrkeøkter registrert i ATHLTH."),
        category: .strength,
        verificationSource: .athlth,
        systemImage: "dumbbell.fill",
        stages: [
            .init(id: "10", title: "Foundation", threshold: 10, displayTarget: "10 sessions", rarity: .core),
            .init(id: "25", title: "Under Load", threshold: 25, displayTarget: "25 sessions", rarity: .rare),
            .init(id: "50", title: "Forged", threshold: 50, displayTarget: "50 sessions", rarity: .epic),
            .init(id: "250", title: "Iron Core", threshold: 250, displayTarget: "250 sessions", rarity: .signature)
        ]
    )

    static let strengthVolume = TrophySeriesDefinition(
        id: "strength.total-volume",
        title: ATHLTHLocalization.choose(english: "Iron Ledger", norwegian: "Løft for løft"),
        subtitle: ATHLTHLocalization.choose(english: "Cumulative lifted volume from completed ATHLTH strength sets.", norwegian: "Samlet løftet volum fra fullførte sett i ATHLTH."),
        category: .strength,
        verificationSource: .athlth,
        systemImage: "scalemass.fill",
        stages: [
            .init(id: "10000", title: "Loaded", threshold: 10_000, displayTarget: "10,000 kg", rarity: .core),
            .init(id: "50000", title: "Heavy Work", threshold: 50_000, displayTarget: "50,000 kg", rarity: .rare),
            .init(id: "250000", title: "Forged", threshold: 250_000, displayTarget: "250,000 kg", rarity: .epic),
            .init(id: "2500000", title: "Heavy Legacy", threshold: 2_500_000, displayTarget: "2,500,000 kg", rarity: .signature)
        ]
    )

    static let recoveryNights = TrophySeriesDefinition(
        id: "recovery.restored-nights",
        title: ATHLTHLocalization.choose(english: "Restored", norwegian: "Godt restituert"),
        subtitle: ATHLTHLocalization.choose(english: "Nights with at least seven hours of sleep recorded in Apple Health.", norwegian: "Netter med minst sju timer søvn i Apple Helse."),
        category: .recovery,
        verificationSource: .appleHealth,
        systemImage: "moon.stars.fill",
        stages: [
            .init(id: "7", title: "Reset", threshold: 7, displayTarget: "7 nights", rarity: .core),
            .init(id: "30", title: "Restored", threshold: 30, displayTarget: "30 nights", rarity: .rare),
            .init(id: "100", title: "Deep Reserve", threshold: 100, displayTarget: "100 nights", rarity: .epic),
            .init(id: "730", title: "Deep Recovery", threshold: 730, displayTarget: "730 nights", rarity: .signature)
        ]
    )

    static let completedGoals = TrophySeriesDefinition(
        id: "goals.completed",
        title: ATHLTHLocalization.choose(english: "Purpose", norwegian: "Målrettet"),
        subtitle: ATHLTHLocalization.choose(english: "Complete goals you deliberately chose to pursue.", norwegian: "Fullfør mål du selv har valgt."),
        category: .goals,
        verificationSource: .goal,
        systemImage: "target",
        stages: [
            .init(id: "1", title: "First Finish", threshold: 1, displayTarget: "1 goal", rarity: .core),
            .init(id: "3", title: "Intentional", threshold: 3, displayTarget: "3 goals", rarity: .rare),
            .init(id: "5", title: "Driven", threshold: 5, displayTarget: "5 goals", rarity: .epic),
            .init(id: "25", title: "Purpose", threshold: 25, displayTarget: "25 goals", rarity: .signature)
        ]
    )

    static let challengeParticipation = TrophySeriesDefinition(
        id: "challenges.participation",
        title: ATHLTHLocalization.choose(english: "Head to Head", norwegian: "Duellen"),
        subtitle: ATHLTHLocalization.choose(english: "Take part in ATHLTH Challenges with friends.", norwegian: "Bli med i utfordringer med venner."),
        category: .challenges,
        verificationSource: .challenge,
        systemImage: "person.2.fill",
        stages: [
            .init(id: "1", title: "First Challenge", threshold: 1, displayTarget: "1 challenge", rarity: .core),
            .init(id: "5", title: "Rival", threshold: 5, displayTarget: "5 challenges", rarity: .rare),
            .init(id: "20", title: "Competitor", threshold: 20, displayTarget: "20 challenges", rarity: .epic),
            .init(id: "100", title: "Head to Head", threshold: 100, displayTarget: "100 challenges", rarity: .signature)
        ]
    )

    static let challengeWins = TrophySeriesDefinition(
        id: "challenges.wins",
        title: ATHLTHLocalization.choose(english: "On Top", norwegian: "På topp"),
        subtitle: ATHLTHLocalization.choose(english: "Finish ATHLTH Challenges at the top of the leaderboard.", norwegian: "Avslutt utfordringer øverst på resultatlisten."),
        category: .challenges,
        verificationSource: .challenge,
        systemImage: "crown.fill",
        stages: [
            .init(id: "1", title: "First Win", threshold: 1, displayTarget: "1 win", rarity: .rare),
            .init(id: "5", title: "Winner", threshold: 5, displayTarget: "5 wins", rarity: .epic),
            .init(id: "25", title: "On Top", threshold: 25, displayTarget: "25 wins", rarity: .signature),
            .init(id: "50", title: "Dominant", threshold: 50, displayTarget: "50 wins", rarity: .signature),
            .init(id: "100", title: "Untouchable", threshold: 100, displayTarget: "100 wins", rarity: .signature)
        ]
    )

    static let friendsChallenged = TrophySeriesDefinition(
        id: "challenges.friends-invited",
        title: ATHLTHLocalization.choose(english: "Call Them Out", norwegian: "Utfordreren"),
        subtitle: ATHLTHLocalization.choose(english: "Invite different friends into your ATHLTH Challenges.", norwegian: "Inviter ulike venner til utfordringene dine."),
        category: .challenges,
        verificationSource: .challenge,
        systemImage: "person.badge.plus",
        stages: [
            .init(id: "1", title: "Call Out", threshold: 1, displayTarget: "1 friend", rarity: .core),
            .init(id: "5", title: "Crew", threshold: 5, displayTarget: "5 friends", rarity: .rare),
            .init(id: "10", title: "Call Them Out", threshold: 10, displayTarget: "10 friends", rarity: .epic),
            .init(id: "25", title: "Challenge Network", threshold: 25, displayTarget: "25 friends", rarity: .signature),
            .init(id: "50", title: "Everyone Gets One", threshold: 50, displayTarget: "50 friends", rarity: .signature)
        ]
    )

    static let allSeries: [TrophySeriesDefinition] = [
        workoutMomentum,
        walkingDistance,
        walkingSessions,
        runningDistance,
        streak,
        workoutDayDensity,
        workoutWeekDensity,
        strengthSessions,
        strengthVolume,
        recoveryNights,
        completedGoals,
        challengeParticipation,
        challengeWins,
        friendsChallenged
    ]
}
