import CoreLocation
import Foundation

enum SubscriptionTier: String, Codable, CaseIterable, Identifiable, Hashable {
    case free
    case paid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .free: return ATHLTHLocalization.string( "Free")
        case .paid: return "ATHLTH+"
        }
    }
}

enum SubscriptionAccessState: String, Codable, Hashable {
    case free
    case trial
    case paid
    case expired
    case revoked

    var title: String {
        switch self {
        case .free: return ATHLTHLocalization.string( "Free")
        case .trial: return ATHLTHLocalization.string( "ATHLTH+ trial")
        case .paid: return "ATHLTH+"
        case .expired: return ATHLTHLocalization.string( "ATHLTH+ expired")
        case .revoked: return ATHLTHLocalization.string( "ATHLTH+ revoked")
        }
    }
}

enum SubscriptionLifecycleState: String, Codable, Hashable {
    case free
    case trial
    case active
    case expired
    case revoked

    var title: String {
        switch self {
        case .free: return ATHLTHLocalization.string( "Free")
        case .trial: return ATHLTHLocalization.string( "ATHLTH+ trial")
        case .active: return "ATHLTH+"
        case .expired: return ATHLTHLocalization.string( "ATHLTH+ expired")
        case .revoked: return ATHLTHLocalization.string( "ATHLTH+ revoked")
        }
    }
}

enum SubscriptionAccessSource: String, Codable, Hashable {
    case none
    case athlthTrial
    case appStore
    case serverVerified
    case ownerOverride
}

enum ATHLTHFeature: Hashable, CaseIterable {
    case backgroundHealthSync
    case advancedTrainingPlans
    case advancedRecovery
    case aiTrainingPrograms
    case audioCoach
    case appleCalendarSync

    var requiresATHLTHPlus: Bool {
        switch self {
        case .aiTrainingPrograms,
             .audioCoach,
             .appleCalendarSync:
            return true
        case .backgroundHealthSync,
             .advancedTrainingPlans,
             .advancedRecovery:
            return false
        }
    }
}

struct SubscriptionAccess: Codable, Hashable {
    var state: SubscriptionAccessState
    var trialStartedAt: Date?
    var trialEndsAt: Date?
    var source: SubscriptionAccessSource?
    var productID: String?
    var currentPeriodEndsAt: Date?

    init(
        state: SubscriptionAccessState,
        trialStartedAt: Date? = nil,
        trialEndsAt: Date? = nil,
        source: SubscriptionAccessSource? = nil,
        productID: String? = nil,
        currentPeriodEndsAt: Date? = nil
    ) {
        self.state = state
        self.trialStartedAt = trialStartedAt
        self.trialEndsAt = trialEndsAt
        self.source = source
        self.productID = productID
        self.currentPeriodEndsAt = currentPeriodEndsAt
    }

    static let free = SubscriptionAccess(
        state: .free,
        source: SubscriptionAccessSource.none
    )

    var trialIsActive: Bool {
        guard state == .trial, let trialEndsAt else { return false }
        return Date() < trialEndsAt
    }

    var paidIsActive: Bool {
        guard state == .paid else { return false }
        guard let currentPeriodEndsAt else { return true }
        return Date() < currentPeriodEndsAt
    }

    var lifecycleState: SubscriptionLifecycleState {
        switch state {
        case .trial:
            return trialIsActive ? .trial : .expired
        case .paid:
            return paidIsActive ? .active : .expired
        case .expired:
            return .expired
        case .revoked:
            return .revoked
        case .free:
            let normalizedSource = source ?? .none
            if normalizedSource != .none,
               trialEndsAt != nil || currentPeriodEndsAt != nil || productID != nil {
                return .expired
            }
            return .free
        }
    }

    var hasPaidAccess: Bool {
        lifecycleState == .trial || lifecycleState == .active
    }

    var displayTitle: String {
        lifecycleState.title
    }

    var billingPeriodTitle: String? {
        switch productID {
        case SubscriptionStore.monthlyProductID:
            return ATHLTHLocalization.string( "Monthly")
        case SubscriptionStore.yearlyProductID:
            return ATHLTHLocalization.string( "Yearly")
        default:
            return nil
        }
    }

}

enum AccountRole: String, Codable, Hashable, CaseIterable {
    case user
    case admin
    case owner

    var title: String {
        switch self {
        case .user: return ATHLTHLocalization.string( "User")
        case .admin: return ATHLTHLocalization.string( "Admin")
        case .owner: return ATHLTHLocalization.string( "Owner")
        }
    }

    var canAccessControlCenter: Bool {
        self == .admin || self == .owner
    }

    var canManageAdmins: Bool {
        self == .owner
    }
}

enum ProfileVisibility: String, Codable, CaseIterable, Identifiable {
    case privateOnly = "private"
    case friends
    case publicProfile = "public"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .privateOnly: return ATHLTHLocalization.string( "Private")
        case .friends: return ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")
        case .publicProfile: return ATHLTHLocalization.string( "Public")
        }
    }
}

enum TrainingPresenceState: String, Codable, Hashable {
    case offline
    case available
    case training
}

struct TrainingPresence: Codable, Hashable {
    var state: TrainingPresenceState
    var workoutTitle: String?
    var startedAt: Date?
    var visibility: ProfileVisibility
}

struct UserProfile: Identifiable, Codable, Hashable {
    let id: UUID
    var userID: UUID
    var username: String
    var displayName: String
    var bio: String
    var avatarURL: URL?
    var headerArtworkName: String? = nil
    var headerImageURL: URL? = nil
    var headerDimStrength: Double? = nil
    var presence: TrainingPresence
}

enum WorkoutKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case running
    case walking
    case strength
    case mobility
    case recovery
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .running: return ATHLTHLocalization.string( "Run")
        case .walking: return ATHLTHLocalization.string( "Walk")
        case .strength: return ATHLTHLocalization.string( "Strength")
        case .mobility: return ATHLTHLocalization.string( "Mobility")
        case .recovery: return ATHLTHLocalization.string( "Recovery")
        case .custom: return ATHLTHLocalization.string( "Custom")
        }
    }

    var systemImage: String {
        switch self {
        case .running: return "figure.run"
        case .walking: return "figure.walk"
        case .strength: return "dumbbell.fill"
        case .mobility: return "figure.flexibility"
        case .recovery: return "leaf.fill"
        case .custom: return "plus.circle.fill"
        }
    }
}

enum ExerciseOrigin: String, Codable, Hashable {
    case publicCatalog
    case custom
}

/// A kilogram number needs an explicit interpretation for safe long-term
/// strength comparisons. Resistance-level sets remain a separate load kind.
enum ATHLTHStrengthLoadBasis: String, Codable, Hashable, CaseIterable {
    case totalKilograms
    case kilogramsPerHand
    case machineStackKilograms

    var localizedTitle: String {
        switch self {
        case .totalKilograms:
            return ATHLTHLocalization.choose(
                english: "Total weight (kg)", norwegian: "Totalvekt (kg)"
            )
        case .kilogramsPerHand:
            return ATHLTHLocalization.choose(
                english: "Weight per hand (kg)", norwegian: "Vekt per hånd (kg)"
            )
        case .machineStackKilograms:
            return ATHLTHLocalization.choose(
                english: "Machine stack (kg)", norwegian: "Maskinvekt (kg)"
            )
        }
    }
}

/// Exact hold identities only: movement variants such as shoulder taps and
/// plank walkouts continue to use repetition targets. Weighted holds remain
/// eligible for load recording.
enum ATHLTHPlankDefaults {
    static let seconds = 30

    private static func normalized(_ value: String) -> String {
        value.lowercased().replacingOccurrences(of: "-", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isWeighted(name: String) -> Bool {
        ["weighted plank", "plank with weight", "planke med vekt",
         "jerngrep", "iron grip"].contains(normalized(name))
    }

    static func duration(name: String, slug: String? = nil) -> Int? {
        let names = ["plank", "planke", "side plank", "sideplanke",
                     "jerngrep", "iron grip", "wall sit", "veggsitt"]
        let slugs = ["plank", "side plank", "weighted plank", "iron grip", "jerngrep",
                     "wall sit", "veggsitt",
                     "athlth native plank", "athlth native side plank",
                     "athlth native weighted plank", "athlth native iron grip",
                     "athlth native wall sit"]
        if let slug, slugs.contains(normalized(slug)) { return seconds }
        return names.contains(normalized(name)) || isWeighted(name: name) ? seconds : nil
    }
}

struct ExerciseSnapshot: Codable, Hashable {
    /// Stable library exercise identity where available. Optional so every
    /// previously persisted training plan and strength log remains decodable.
    /// Never substitute a planned-set UUID for this canonical identity.
    var libraryExerciseID: UUID? = nil
    /// Optional so legacy workouts decode without inventing a weight basis.
    var coachLoadBasis: ATHLTHStrengthLoadBasis? = nil
    var name: String
    var instructions: [String]
    /// Measurement profile, never includes the athlete's recorded values.
    var assessmentMethod: ATHLTHAssessmentMethod? = nil
    var activityCategory: ATHLTHExerciseActivity? = nil
    var primaryMuscles: [String]
    // Optional for backwards compatibility with workout logs created
    // before secondary-muscle metadata was preserved in snapshots.
    var secondaryMuscles: [String]? = nil
    var equipment: [String]
    var imageURL: URL?
    var videoURL: URL? = nil
    /// Explicit choice for one side at a time. Nil lets the name decide.
    var isUnilateral: Bool? = nil

    var displayName: String {
        ATHLTHLocalization.choose(
            english: name,
            norwegian:
                ATHLTHExerciseNameLocalization
                    .norwegianName(for: name)
        )
    }
}

/// Owner-selected exercise visibility. Legacy shared-plan permissions
/// migrate to friends-only, never silently to public discovery.
enum ATHLTHExerciseVisibility: String, Codable, CaseIterable, Identifiable {
    case privateOnly = "private"
    case friends
    case publicListing = "public"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .privateOnly:
            return ATHLTHLocalization.choose(english: "Private", norwegian: "Privat")
        case .friends:
            return ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")
        case .publicListing:
            return ATHLTHLocalization.choose(english: "Public", norwegian: "Offentlig")
        }
    }

    var iconName: String {
        switch self {
        case .privateOnly: return "lock.fill"
        case .friends: return "person.2.fill"
        case .publicListing: return "globe.europe.africa.fill"
        }
    }

    var shareable: Bool { self != .privateOnly }
}

struct Exercise: Identifiable, Codable, Hashable {
    let id: UUID
    var origin: ExerciseOrigin
    var ownerID: UUID?
    var name: String
    var instructions: [String]
    var primaryMuscles: [String]
    var secondaryMuscles: [String]
    var equipment: [String]
    var imageURL: URL?
    var isVisibleOutsideOwnerLibrary: Bool
    /// Optional for decoding existing account-local libraries.
    /// Old opt-in shared-plan exercises are friends-only, not public.
    var visibility: ATHLTHExerciseVisibility? = nil
    var resolvedVisibility: ATHLTHExerciseVisibility {
        visibility ?? (isVisibleOutsideOwnerLibrary ? .friends : .privateOnly)
    }
    var videoURL: URL? = nil
    /// Optional to keep existing saved exercises decodable. Legacy custom
    /// exercises are shown under Strength until explicitly recategorized.
    var activityCategory: ATHLTHExerciseActivity? = nil
    /// Optional athlete-selected measurement for this exercise only.
    var assessmentMethod: ATHLTHAssessmentMethod? = nil
    /// A private import may retain the source UUID as provenance, not as a
    /// shared ownership or edit permission. Missing for legacy exercises.
    var sharedSourceExerciseID: UUID? = nil
    /// Explicit interpretation of recorded kilograms for Coach comparisons.
    /// Must be selected or confirmed by the athlete; nil is not inferred.
    var coachLoadBasis: ATHLTHStrengthLoadBasis? = nil
    /// The username of the athlete who sent this private copy.
    /// Only imported exercises have attribution; older saved items decode nil.
    var sharedByUsername: String? = nil
    /// The original creator remains the same after any number of shares.
    /// A receiver's ownerID is never interpreted as authorship.
    var originalCreatorID: UUID? = nil
    var originalCreatorUsername: String? = nil
    var originalExerciseID: UUID? = nil
    /// Explicitly imported community recipe revision; nil for legacy items.
    var marketplaceVersion: Int? = nil

    /// Short, neutral provenance used in both grid and list cards.
    var sharedAttributionText: String? {
        guard origin == .custom,
              let originalCreatorUsername else { return nil }
        let name = originalCreatorUsername
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        guard !name.isEmpty else { return nil }
        return ATHLTHLocalization.choose(
            english: "Created by @\(name)",
            norwegian: "Laget av @\(name)"
        )
    }

    var displayName: String {
        guard origin != .custom else {
            return name
        }

        return ATHLTHLocalization.choose(
            english: name,
            norwegian:
                ATHLTHExerciseNameLocalization
                    .norwegianName(for: name)
        )
    }

    var searchNames: [String] {
        guard origin != .custom else {
            return [name]
        }

        return ATHLTHExerciseNameLocalization
            .searchTerms(for: name)
    }

    var snapshot: ExerciseSnapshot {
        ExerciseSnapshot(
            libraryExerciseID: id,
            coachLoadBasis: coachLoadBasis,
            name: name,
            instructions: instructions,
            assessmentMethod: assessmentMethod,
            activityCategory: activityCategory,
            primaryMuscles: primaryMuscles,
            secondaryMuscles: secondaryMuscles,
            equipment: equipment,
            imageURL: imageURL,
            videoURL: videoURL
        )
    }
}

enum StrengthExerciseLoadKind: String, CaseIterable, Identifiable, Codable, Hashable {
    case weightKilograms
    case resistanceLevel

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weightKilograms:
            return ATHLTHLocalization.choose(
                english: "Weight",
                norwegian: "Vekt"
            )
        case .resistanceLevel:
            return ATHLTHLocalization.choose(
                english: "Resistance",
                norwegian: "Motstand"
            )
        }
    }
}

enum StrengthExerciseTargetKind: String, CaseIterable, Identifiable, Codable, Hashable {
    case reps
    case time

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reps:
            return ATHLTHLocalization.choose(
                english: "Target reps",
                norwegian: "Målreps"
            )
        case .time:
            return ATHLTHLocalization.choose(
                english: "Duration",
                norwegian: "Varighet"
            )
        }
    }
}

extension ExerciseSnapshot {
    private var normalizedStrengthEquipmentText: String {
        ([name] + equipment)
            .joined(separator: " ")
            .folding(
                options: [.diacriticInsensitive, .caseInsensitive],
                locale: .current
            )
            .lowercased()
    }

    /// Resistance row exercises still use kilograms. Only cardio ergs
    /// expose a machine resistance level and the distance-result field.
    private var isCardioResistanceMachine: Bool {
        let value = normalizedStrengthEquipmentText
        let isSkiErg = value.contains("ski erg") ||
            value.contains("skierg")
        let isRowingErg = StrengthCardioExercisePolicy.isCardio(name) &&
            (value.contains("rowing") || value.contains("rower") ||
             value.contains("rowerg") || value.contains("concept2") ||
             value.contains("romaskin") || value.contains("roapparat") ||
             value.contains("row machine") || value.contains("roing"))
        return isSkiErg || isRowingErg
    }

    var defaultStrengthLoadKind: StrengthExerciseLoadKind {
        isCardioResistanceMachine ? .resistanceLevel : .weightKilograms
    }

    var supportsStrengthDistanceResult: Bool {
        isCardioResistanceMachine
    }

    /// Stable classification for hold-type abdominal exercises and the
    /// generic free-strength timer. An old RepDB weight result must not
    /// silently convert a hold into a weighted repetition record.
    var isTimeOnlyBodyweightStrength: Bool {
        let title = name.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: .current
        ).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Exact exercise variants only. "Plank shoulder taps", "plank
        // walkouts" and similar repetition movements are NOT timed holds.
        let exactHolds: Set<String> = [
            "six inch hold", "six-inch hold", "6 inch hold",
            "six inch leg hold", "beinhold",
            "hollow hold", "hollow body hold",
            "plank", "planke", "side plank", "sideplanke",
            "rkc plank", "rkc-planke", "wall sit", "veggsitt", "dead hang",
            "l-sit", "l sit", "isometric hold",
            "fri styrketrening", "free strength training"
        ]
        return exactHolds.contains(title) ||
            title.hasPrefix("six inch hold ") ||
            title.hasPrefix("six-inch hold ")
    }

    var isFreeStrengthTimer: Bool {
        let title = name.lowercased()
        return title.contains("free strength training") ||
            title.contains("fri styrketrening")
    }

    var defaultStrengthTargetKind: StrengthExerciseTargetKind {
        if ATHLTHPlankDefaults.duration(name: name) != nil { return .time }
        let normalized =
            ([name] + equipment)
                .joined(separator: " ")
                .folding(
                    options: [.diacriticInsensitive, .caseInsensitive],
                    locale: .current
                )
                .lowercased()

        let timeBasedKeywords = [
            "rowing machine",
            "rower",
            "concept2 row",
            "ski erg",
            "skierg",
            "treadmill",
            "stationary bike",
            "exercise bike",
            "air bike",
            "assault bike",
            "elliptical",
            "stair climber",
            "stairmaster",
            "battle rope",
            "six inch hold",
            "six-inch hold",
            "6 inch hold",
            "hollow body hold",
            "free strength training",
            "fri styrketrening",
            "l-sit",
            "wall sit",
            "dead hang",
            "hollow hold",
            "isometric hold",
            "90/90 hold",
            "90 90 hold",
            "90/90 stretch hold"
        ]

        return isTimeOnlyBodyweightStrength || timeBasedKeywords.contains {
            normalized.contains($0)
        }
            ? .time
            : .reps
    }

    var defaultStrengthTargetDurationSeconds: Int {
        if let duration = ATHLTHPlankDefaults.duration(name: name) { return duration }
        if isFreeStrengthTimer { return 600 }
        if isTimeOnlyBodyweightStrength { return 30 }
        let normalized =
            ([name] + equipment)
                .joined(separator: " ")
                .folding(
                    options: [.diacriticInsensitive, .caseInsensitive],
                    locale: .current
                )
                .lowercased()

        let cardioMachineKeywords = [
            "rowing machine",
            "rower",
            "concept2 row",
            "ski erg",
            "skierg",
            "treadmill",
            "stationary bike",
            "exercise bike",
            "air bike",
            "assault bike",
            "elliptical",
            "stair climber",
            "stairmaster"
        ]

        return cardioMachineKeywords.contains {
            normalized.contains($0)
        }
            ? 300
            : 60
    }
}

enum PlannedStrengthSetType: String, Codable, Hashable, CaseIterable, Identifiable {
    case warmUp
    case work
    case backOff
    case drop
    case failure
    case cluster

    var id: String { rawValue }

    var title: String {
        switch self {
        case .warmUp:
            return ATHLTHLocalization.choose(
                english: "Warm-up",
                norwegian: "Oppvarming"
            )
        case .work:
            return ATHLTHLocalization.choose(
                english: "Work",
                norwegian: "Arbeidssett"
            )
        case .backOff:
            return ATHLTHLocalization.choose(
                english: "Back-off",
                norwegian: "Back-off"
            )
        case .drop:
            return ATHLTHLocalization.choose(
                english: "Drop set",
                norwegian: "Droppsett"
            )
        case .failure:
            return ATHLTHLocalization.choose(
                english: "To failure",
                norwegian: "Til utmattelse"
            )
        case .cluster:
            return ATHLTHLocalization.choose(
                english: "Cluster",
                norwegian: "Klyngesett"
            )
        }
    }

    var systemImage: String {
        switch self {
        case .warmUp:
            return "flame"
        case .work:
            return "dumbbell.fill"
        case .backOff:
            return "arrow.down.right"
        case .drop:
            return "arrow.down.to.line"
        case .failure:
            return "bolt.fill"
        case .cluster:
            return "square.grid.2x2.fill"
        }
    }
}

struct PlannedExerciseSetTarget: Identifiable, Codable, Hashable {
    let id: UUID
    var reps: Int?
    var durationSeconds: Int?
    var weightKilograms: Double?
    var resistanceLevel: Int?
    var restSeconds: Int?
    var targetRPE: Double?
    var targetRIR: Double?
    var isWarmUp: Bool? = nil
    var setType: PlannedStrengthSetType? = nil
    var tempo: String? = nil
    var notes: String? = nil

    init(
        id: UUID = UUID(),
        reps: Int? = nil,
        durationSeconds: Int? = nil,
        weightKilograms: Double? = nil,
        resistanceLevel: Int? = nil,
        restSeconds: Int? = nil,
        targetRPE: Double? = nil,
        targetRIR: Double? = nil,
        isWarmUp: Bool? = nil,
        setType: PlannedStrengthSetType? = nil,
        tempo: String? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.reps = reps
        self.durationSeconds = durationSeconds
        self.weightKilograms = weightKilograms
        self.resistanceLevel = resistanceLevel
        self.restSeconds = restSeconds
        self.targetRPE = targetRPE
        self.targetRIR = targetRIR
        self.isWarmUp = isWarmUp
        self.setType = setType
        self.tempo = tempo
        self.notes = notes
    }
}

struct PlannedExercise: Identifiable, Codable, Hashable {
    let id: UUID
    var exerciseID: UUID?
    var embeddedExercise: ExerciseSnapshot
    var sets: Int
    var reps: Int?
    var targetWeightKilograms: Double?
    var targetRPE: Double?
    var restSeconds: Int?
    var notes: String?
    var targetRIR: Double? = nil
    var supersetGroupID: UUID? = nil
    var progression: StrengthProgressionRule? = nil

    // Optional keeps plans created before target-type support decodable.
    // nil means use the exercise's normal default (reps for most exercises,
    // time for common timed/cardio exercises).
    var targetKind: StrengthExerciseTargetKind? = nil
    var targetDurationSeconds: Int? = nil

    // Optional load metadata keeps older plans compatible while allowing
    // machine settings such as a RowErg damper/resistance level.
    var loadKind: StrengthExerciseLoadKind? = nil
    var targetResistanceLevel: Int? = nil
    // Optional per-exercise cardio guidance; backward-compatible with saved
    // plans and distinct from measured Watch speed/heart rate.
    var targetSpeedKilometersPerHour: Double? = nil
    var targetHeartRateZone: Int? = nil

    // Optional keeps older plans fully compatible. When present, each set can
    // carry its own prescription instead of inheriting one exercise-wide
    // value for reps/time, load, rest and effort.
    var setTargets: [PlannedExerciseSetTarget]? = nil

    // Optional phase for mixed running/strength recipes. Existing sessions
    // without a phase continue using the usual warm-up-set / main defaults.
    // This is persisted in plans, messages and backups without migration.
    var workoutPhase: WorkoutPhaseKind? = nil

    var hasIndividualSetTargets: Bool {
        guard let setTargets else {
            return false
        }

        return !setTargets.isEmpty
    }

    var resolvedSetTargets: [PlannedExerciseSetTarget] {
        let count = max(sets, 1)
        let fallback =
            PlannedExerciseSetTarget(
                reps:
                    resolvedTargetKind == .reps
                        ? reps
                        : nil,
                durationSeconds:
                    resolvedTargetKind == .time
                        ? resolvedTargetDurationSeconds
                        : nil,
                weightKilograms:
                    resolvedLoadKind == .weightKilograms
                        ? targetWeightKilograms
                        : nil,
                resistanceLevel:
                    resolvedLoadKind == .resistanceLevel
                        ? resolvedTargetResistanceLevel
                        : nil,
                restSeconds: restSeconds,
                targetRPE: targetRPE,
                targetRIR: targetRIR
            )

        guard let setTargets,
              !setTargets.isEmpty
        else {
            return (0..<count).map { _ in
                PlannedExerciseSetTarget(
                    reps: fallback.reps,
                    durationSeconds:
                        fallback.durationSeconds,
                    weightKilograms:
                        fallback.weightKilograms,
                    resistanceLevel:
                        fallback.resistanceLevel,
                    restSeconds:
                        fallback.restSeconds,
                    targetRPE:
                        fallback.targetRPE,
                    targetRIR:
                        fallback.targetRIR
                )
            }
        }

        var resolved =
            Array(setTargets.prefix(count))

        if resolved.count < count {
            let source =
                resolved.last ??
                fallback

            for _ in resolved.count..<count {
                resolved.append(
                    PlannedExerciseSetTarget(
                        reps:
                            source.reps ??
                            fallback.reps,
                        durationSeconds:
                            source.durationSeconds ??
                            fallback.durationSeconds,
                        weightKilograms:
                            source.weightKilograms ??
                            fallback.weightKilograms,
                        resistanceLevel:
                            source.resistanceLevel ??
                            fallback.resistanceLevel,
                        restSeconds:
                            source.restSeconds ??
                            fallback.restSeconds,
                        targetRPE:
                            source.targetRPE ??
                            fallback.targetRPE,
                        targetRIR:
                            source.targetRIR ??
                            fallback.targetRIR,
                        isWarmUp:
                            source.isWarmUp,
                        setType:
                            source.setType,
                        tempo:
                            source.tempo,
                        notes:
                            source.notes
                    )
                )
            }
        }

        return resolved
    }

    var resolvedLoadKind: StrengthExerciseLoadKind {
        loadKind ??
            embeddedExercise.defaultStrengthLoadKind
    }

    var resolvedTargetResistanceLevel: Int? {
        guard resolvedLoadKind == .resistanceLevel else {
            return nil
        }

        return min(
            max(targetResistanceLevel ?? 5, 1),
            10
        )
    }

    var resolvedTargetKind: StrengthExerciseTargetKind {
        targetKind ??
            embeddedExercise.defaultStrengthTargetKind
    }

    /// Repetitions or seconds are counted for each side.
    var isPerSide: Bool {
        ATHLTHOneSidedExercise.resolve(
            explicit: embeddedExercise.isUnilateral,
            names: [embeddedExercise.name],
            notes: notes
        )
    }

    var resolvedTargetDurationSeconds: Int? {
        guard resolvedTargetKind == .time else {
            return nil
        }

        return max(
            targetDurationSeconds ??
                embeddedExercise
                    .defaultStrengthTargetDurationSeconds,
            15
        )
    }

    var compactLoadSummary: String? {
        if hasIndividualSetTargets {
            switch resolvedLoadKind {
            case .weightKilograms:
                let values =
                    resolvedSetTargets
                        .compactMap(\.weightKilograms)

                guard !values.isEmpty else {
                    return nil
                }

                let rounded =
                    values.map {
                        String(
                            format: "%.1f",
                            $0
                        )
                    }

                if Set(rounded).count == 1,
                   let first = values.first {
                    return String(
                        format: "%.1f kg",
                        first
                    )
                }

                return
                    rounded
                        .map { "\($0) kg" }
                        .joined(separator: " / ")

            case .resistanceLevel:
                let values =
                    resolvedSetTargets
                        .compactMap(\.resistanceLevel)

                guard !values.isEmpty else {
                    return nil
                }

                if Set(values).count == 1,
                   let first = values.first {
                    return ATHLTHLocalization.choose(
                        english: "Resistance \(first)",
                        norwegian: "Motstand \(first)"
                    )
                }

                return ATHLTHLocalization.choose(
                    english:
                        "Resistance " +
                        values
                            .map { String($0) }
                            .joined(separator: " / "),
                    norwegian:
                        "Motstand " +
                        values
                            .map { String($0) }
                            .joined(separator: " / ")
                )
            }
        }

        switch resolvedLoadKind {
        case .weightKilograms:
            guard let targetWeightKilograms else {
                return nil
            }
            return String(
                format: "%.1f kg",
                targetWeightKilograms
            )

        case .resistanceLevel:
            guard let level =
                    resolvedTargetResistanceLevel
            else {
                return nil
            }
            return ATHLTHLocalization.choose(
                english: "Resistance \(level)",
                norwegian: "Motstand \(level)"
            )
        }
    }

    var compactTargetSummary: String {
        if hasIndividualSetTargets {
            switch resolvedTargetKind {
            case .reps:
                let values =
                    resolvedSetTargets
                        .compactMap(\.reps)

                if values.count == resolvedSetTargets.count,
                   Set(values).count == 1,
                   let first = values.first {
                    return "\(sets) × \(first)"
                }

                let joined =
                    resolvedSetTargets
                        .map {
                            $0.reps.map(String.init) ?? "—"
                        }
                        .joined(separator: " / ")

                return ATHLTHLocalization.choose(
                    english: "\(joined) reps",
                    norwegian: "\(joined) reps"
                )

            case .time:
                let values =
                    resolvedSetTargets
                        .map {
                            formattedPlannedDuration(
                                $0.durationSeconds ??
                                resolvedTargetDurationSeconds ??
                                0
                            )
                        }

                if Set(values).count == 1,
                   let first = values.first {
                    return "\(sets) × \(first)"
                }

                return values.joined(separator: " / ")
            }
        }

        switch resolvedTargetKind {
        case .reps:
            return
                "\(sets) × \(reps ?? 0)"

        case .time:
            return
                "\(sets) × \(formattedPlannedDuration(resolvedTargetDurationSeconds ?? 0))"
        }
    }

    private func formattedPlannedDuration(
        _ seconds: Int
    ) -> String {
        let totalSeconds =
            max(seconds, 0)
        let hours =
            totalSeconds / 3_600
        let minutes =
            (totalSeconds % 3_600) / 60
        let seconds =
            totalSeconds % 60

        return
            hours > 0
                ? String(
                    format:
                        "%d:%02d:%02d",
                    hours,
                    minutes,
                    seconds
                )
                : String(
                    format:
                        "%02d:%02d",
                    minutes,
                    seconds
                )
    }
}

enum PlannedWorkoutTogetherMode: String, Codable, Hashable {
    case physical
    case sameWorkout
}

/// A place chosen explicitly by the athlete, shared only with invited partners.
/// What two training partners agree on before a shared workout. The choices are
/// strings, so that a later one never stops an older version from reading it.
struct TrainTogetherRules: Codable, Hashable {
    /// The next exercise or interval opens when everyone has finished.
    var oneAtATime = false
    /// Nil is each athlete's own pace. "alternate" or "together".
    var setPace: String? = nil
    /// Nil lets both suggest new exercises. "organizer" only the organizer.
    var newExercises: String? = nil
    /// Nil is no competition. "reps", "volume", "weight" or "distance", or a
    /// target you reach together: "teamVolume", "teamReps" or "teamDistance".
    var competitionMetric: String? = nil
    /// Kilograms, repetitions or metres for a shared target.
    var competitionTarget: Double? = nil
    /// The one who loses picks the next exercise.
    var loserPicks: Bool? = nil
}

struct PlannedWorkoutMeetingPoint: Codable, Hashable {
    var name: String
    var address: String
    var latitude: Double
    var longitude: Double
    // Optional for backward-compatible decoding of older workout snapshots.
    var instructions: String? = nil
}

/// The workout's private, user-selected training location; separate from
/// Train Together meeting points, which require an explicit shared pin.
enum ATHLTHTrainingPlaceKind: String, Codable, CaseIterable, Identifiable {
    case gym, hotel, park, school, athleticsTrack, sportsGround, address, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gym: return ATHLTHLocalization.choose(english: "Gym", norwegian: "Treningssenter")
        case .hotel: return ATHLTHLocalization.choose(english: "Hotel", norwegian: "Hotell")
        case .park: return ATHLTHLocalization.choose(english: "Park", norwegian: "Park")
        case .school: return ATHLTHLocalization.choose(english: "School", norwegian: "Skole")
        case .athleticsTrack: return ATHLTHLocalization.choose(english: "Athletics track", norwegian: "Friidrettsanlegg")
        case .sportsGround: return ATHLTHLocalization.choose(english: "Sports ground", norwegian: "Idrettsanlegg")
        case .address: return ATHLTHLocalization.choose(english: "Address", norwegian: "Adresse")
        case .other: return ATHLTHLocalization.choose(english: "Other", norwegian: "Annet sted")
        }
    }

    var symbol: String {
        switch self {
        case .gym: return "dumbbell.fill"
        case .hotel: return "building.2"
        case .park: return "leaf"
        case .school: return "building.2.crop.circle"
        case .athleticsTrack: return "figure.run"
        case .sportsGround: return "sportscourt"
        case .address: return "mappin"
        case .other: return "location"
        }
    }
}

struct ATHLTHTrainingPlace: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var kind: ATHLTHTrainingPlaceKind
    var name: String
    var address: String
    /// Optional so places saved before the map pin still decode.
    var latitude: Double? = nil
    var longitude: Double? = nil
}

/// Source-only reference pacing; never a personalized workout pace target.
struct ATHLTHPlanPaceExample: Codable, Hashable {
    let zone: String
    let paceMinimumMinutesPerKilometer: Double?
    let paceMaximumMinutesPerKilometer: Double?
    let description: String?
}

struct PlannedSession: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var kind: WorkoutKind
    var scheduledStart: Date?
    /// Explicit or automatically cancelled calendar workout. Optional so
    /// plans and standalone sessions saved by older versions still decode.
    /// A cancellation never changes the workout title or completed history.
    var cancelledAt: Date? = nil
    var durationMinutes: Int?
    var targetDistanceKilometers: Double?
    var targetPaceSecondsPerKilometer: Double?
    var routeID: UUID?
    var exercises: [PlannedExercise]
    var notes: String?

    // Kept for backwards compatibility with plans created before multi-run
    // support. New sessions also store the first selected workout here so
    // older code paths still have a useful structured workout.
    var runningWorkout: RunningWorkoutTemplate? = nil

    // Optional so previously persisted plans decode without migration.
    var runningWorkouts: [RunningWorkoutTemplate]? = nil

    // Optional planned gear selection. nil means legacy/default behavior;
    // an empty array explicitly means no gear for this workout.
    var gearIDs: [UUID]? = nil

    // nil uses the current app default. A stored configuration is a
    // per-workout Audio Coach override.
    var audioCoachConfiguration: WatchAudioCoachConfiguration? = nil

    // nil inherits the global outdoor auto-pause setting. true/false is an
    // explicit per-workout override for outdoor running or walking.
    var autoPauseEnabled: Bool? = nil

    // Per-workout Spotify override. spotifyAutoplayOnStart == nil keeps
    // backwards compatibility by inheriting the program-level Spotify
    // setting. false explicitly disables Spotify for this workout, while
    // true starts spotifyPlaylist when one is selected.
    var spotifyPlaylist: SpotifyPlaylistReference? = nil
    var spotifyAutoplayOnStart: Bool? = nil
    // Explicitly chosen interval music. Nil keeps all existing workouts
    // and ordinary Spotify playlists unchanged.
    var spotifyIntervalTrack: ATHLTHSpotifyIntervalTrack? = nil

    // Optional per-workout live target alerts.
    var targetAlertConfiguration:
        WatchWorkoutTargetAlertConfiguration? = nil

    // Optional per-workout running guidance. Nil keeps backwards-compatible
    // inheritance from global Workout Guidance settings.
    var routeAlertConfiguration:
        WatchRouteAlertConfiguration? = nil
    var ghostTargetDurationSeconds:
        TimeInterval? = nil
    var ghostUpdates:
        WatchGhostRaceAudioConfiguration? = nil
    // Local launch preference, never included in a shared invitation snapshot.
    var lobbyRouteFreeGhostEnabled: Bool? = nil

    // Unified workout hierarchy. Optional so all existing plans and saved
    // workouts continue to decode unchanged.
    var workoutTemplateID: UUID? = nil
    var workoutBlocks: [WorkoutTemplateBlock]? = nil
    var workoutCategory: String? = nil

    // These source-plan prescriptions were previously only prose in notes.
    // Optional and backward-compatible: do not treat source pace examples as
    // individual pace targets or estimate HR from them.
    var sourcePlanLoadScore: Double? = nil
    var sourcePlanIsKeySession: Bool? = nil
    var sourcePlanSessionType: String? = nil
    var sourcePaceExamples: [ATHLTHPlanPaceExample]? = nil
    var sourcePlanScaledRepetitions: Int? = nil

    // Optional to keep all historical saved sessions decodable.
    var meetingPoint: PlannedWorkoutMeetingPoint? = nil
    /// Optional. No location is assumed for existing plans.
    var plannedTrainingPlace: ATHLTHTrainingPlace? = nil
    /// Nil keeps older plans unchanged. A new workout stores false unless
    /// this athlete asked for ATHLTH Motion on new workouts.
    var includeMotion: Bool? = nil
    // nil/0 disables reminders; a local notification is scheduled only
    // when a valid future start time has been chosen.
    var reminderMinutesBefore: Int? = nil
    // A private invitation mode; optional for backwards compatibility.
    var trainTogetherMode: PlannedWorkoutTogetherMode? = nil
    // Stored on the organizer's calendar item so the invitation and its
    // replies can be resolved again when the calendar is reopened.
    var invitedPartnerID: UUID? = nil
    var plannedGroupLobbyID: UUID? = nil
    // The guest may propose adding exercises only if the organizer allows it.
    // All proposed modifications still require organizer approval.
    var allowInviteeExercises: Bool? = nil
    /// Shared planning environment, independent of the chosen exercise recipe.
    var trainTogetherIndoor: Bool? = nil
    /// Optional for historical snapshots. Legacy workouts permit solo training.
    var trainTogetherAllowsSolo: Bool? = nil
    var permitsTrainTogetherSolo: Bool { trainTogetherAllowsSolo != false }
    /// Shared exercise order. Nil is free order; a string so that a later rule
    /// never stops an older version from reading the workout.
    var trainTogetherExerciseRule: String? = nil
    var waitsForTrainingPartners: Bool { trainTogetherExerciseRule == "oneAtATime" }
    /// The other agreed rules. Nil keeps the workout as before.
    var trainTogetherRules: TrainTogetherRules? = nil
    var sharedRules: TrainTogetherRules {
        get {
            var rules = trainTogetherRules ?? TrainTogetherRules()
            rules.oneAtATime = waitsForTrainingPartners
            return rules
        }
        set {
            trainTogetherExerciseRule = newValue.oneAtATime ? "oneAtATime" : nil
            trainTogetherRules = newValue == TrainTogetherRules(oneAtATime: newValue.oneAtATime) ? nil : newValue
        }
    }

    func detachedTrainTogetherWorkout() -> PlannedSession {
        var copy = self
        copy.trainTogetherMode = nil
        copy.invitedPartnerID = nil
        copy.plannedGroupLobbyID = nil
        copy.allowInviteeExercises = nil
        copy.trainTogetherAllowsSolo = nil
        copy.trainTogetherIndoor = nil
        copy.sharedRules = TrainTogetherRules()
        copy.sharedSourceOwnerID = nil
        copy.sharedSourceSessionID = nil
        return copy
    }


    var sharedSourceOwnerID: UUID? = nil
    var sharedSourceSessionID: UUID? = nil
    // A reversible athlete-approved recovery adjustment. Optional so
    // workouts saved by previous versions continue decoding unchanged.
    var recoveryOriginalExercises: [PlannedExercise]? = nil
    var recoveryAdjustedExercises: [PlannedExercise]? = nil
    // Native recipes need their own exact undo snapshot. No migration is
    // needed for old sessions; these fields are absent until approved.
    var recoveryOriginalBlocks: [WorkoutTemplateBlock]? = nil
    var recoveryAdjustedBlocks: [WorkoutTemplateBlock]? = nil
    var recoveryOriginalDurationMinutes: Int? = nil
    var recoveryAdjustedDurationMinutes: Int? = nil
    var recoveryAdjustedAt: Date? = nil
    /// The entire planned workout before an athlete-approved one-day swap.
    /// Optional, so historic plans keep decoding without migration.
    var dailyAlternativeOriginal: ATHLTHOriginalPlannedWorkout? = nil


    var resolvedRunningWorkouts: [RunningWorkoutTemplate] {
        if let runningWorkouts,
           !runningWorkouts.isEmpty {
            return runningWorkouts
        }

        if let runningWorkout {
            return [runningWorkout]
        }

        return []
    }

    var resolvedWorkoutBlocks: [WorkoutTemplateBlock] {
        // Read-time, lossless restoration of known legacy catalogue targets.
        // Persisted user records are never rewritten without an explicit save.
        let source = workoutBlocks ?? []
        guard kind == .walking else { return source.recoveringLegacyStructuredTargets() }
        // Recover the saved sport before generic cardio normalization fills
        // missing gait and reference fields. Explicit authored identities win.
        return source.map { block in
            guard block.kind == .run, block.cardioActivity == nil,
                  block.exerciseSlug?.isEmpty != false,
                  block.exerciseID == nil, block.exerciseSnapshot == nil,
                  block.wellnessKind == nil,
                  block.activityTag == nil || block.activityTag == "active_recovery" else { return block }
            var inherited = block
            inherited.cardioActivity = .walking
            return inherited
        }.recoveringLegacyStructuredTargets()
    }

    var isStructuredWorkout: Bool {
        !resolvedWorkoutBlocks.isEmpty
    }

    /// A deliberate calendar rest day is not an executable workout.
    /// The category is already optional, preserving old account data.
    var isExplicitRestDay: Bool {
        workoutCategory == "rest_day"
    }
}

struct TrainingPlanDay: Identifiable, Codable, Hashable {
    let id: UUID
    var dayIndex: Int
    var title: String
    var sessions: [PlannedSession]
}

/// Optional training-load designation. Missing for all historical plans.
enum TrainingWeekStrengthPhase: String, Codable, Hashable {
    case build
    case deload
}

struct TrainingPlanWeek: Identifiable, Codable, Hashable {
    let id: UUID
    var weekNumber: Int
    var title: String
    var days: [TrainingPlanDay]
    // Optional to preserve decoding of all pre-periodization plans.
    var strengthPhase: TrainingWeekStrengthPhase? = nil
    // Persist real week-level targets from authored catalog plans as data.
    // Optional so every saved plan from prior releases still decodes.
    var sourcePlanPhase: String? = nil
    var sourcePlanRecoveryWeek: Bool? = nil
    var sourcePlanVolumePercent: Double? = nil
    var sourcePlanRunningKilometers: Double? = nil
    var sourcePlanLongRunKilometers: Double? = nil
    var sourcePlanWeeklyLoadScore: Double? = nil
}

enum TrainingPlanBuilderMode: String, Codable, Hashable, CaseIterable, Identifiable {
    case basic
    case advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .basic:
            return ATHLTHLocalization.choose(
                english: "Basic",
                norwegian: "Basic"
            )
        case .advanced:
            return ATHLTHLocalization.choose(
                english: "Advanced",
                norwegian: "Avansert"
            )
        }
    }
}

enum TrainingPlanFocus: String, Codable, Hashable, CaseIterable, Identifiable {
    case generalFitness
    case strength
    case hypertrophy
    case running
    case hybrid
    case endurance
    case mobilityRehab

    var id: String { rawValue }

    var title: String {
        switch self {
        case .generalFitness:
            return ATHLTHLocalization.choose(
                english: "General fitness",
                norwegian: "Form"
            )
        case .strength:
            return ATHLTHLocalization.choose(
                english: "Strength",
                norwegian: "Styrke"
            )
        case .hypertrophy:
            return ATHLTHLocalization.choose(
                english: "Build muscle",
                norwegian: "Bygge muskler"
            )
        case .running:
            return ATHLTHLocalization.choose(
                english: "Running",
                norwegian: "Løping"
            )
        case .hybrid:
            return ATHLTHLocalization.choose(
                english: "Hybrid",
                norwegian: "Hybrid"
            )
        case .endurance:
            return ATHLTHLocalization.choose(
                english: "Endurance",
                norwegian: "Utholdenhet"
            )
        case .mobilityRehab:
            return ATHLTHLocalization.choose(
                english: "Mobility / rehab",
                norwegian: "Mobilitet / rehab"
            )
        }
    }

    var systemImage: String {
        switch self {
        case .generalFitness:
            return "figure.mixed.cardio"
        case .strength:
            return "dumbbell.fill"
        case .hypertrophy:
            return "figure.strengthtraining.traditional"
        case .running:
            return "figure.run"
        case .hybrid:
            return "arrow.triangle.2.circlepath"
        case .endurance:
            return "heart.fill"
        case .mobilityRehab:
            return "figure.flexibility"
        }
    }

    var suggestedWorkoutPattern: [WorkoutKind] {
        switch self {
        case .generalFitness:
            return [.strength, .running, .walking]
        case .strength:
            return [.strength, .strength, .mobility]
        case .hypertrophy:
            return [.strength, .strength, .strength]
        case .running:
            return [.running, .running, .running]
        case .hybrid:
            return [.strength, .running]
        case .endurance:
            return [.running, .walking, .running]
        case .mobilityRehab:
            return [.mobility, .strength, .recovery]
        }
    }
}

enum TrainingPlanGoalType: String, Codable, Hashable, CaseIterable, Identifiable {
    case getStronger
    case buildMuscle
    case runFaster
    case raceReady
    case improveFitness
    case maintain
    case returnAfterBreak

    var id: String { rawValue }

    var title: String {
        switch self {
        case .getStronger:
            return ATHLTHLocalization.choose(
                english: "Get stronger",
                norwegian: "Bli sterkere"
            )
        case .buildMuscle:
            return ATHLTHLocalization.choose(
                english: "Build muscle",
                norwegian: "Bygge muskler"
            )
        case .runFaster:
            return ATHLTHLocalization.choose(
                english: "Run faster",
                norwegian: "Løpe raskere"
            )
        case .raceReady:
            return ATHLTHLocalization.choose(
                english: "Race ready",
                norwegian: "Konkurranseform"
            )
        case .improveFitness:
            return ATHLTHLocalization.choose(
                english: "Improve fitness",
                norwegian: "Bedre form"
            )
        case .maintain:
            return ATHLTHLocalization.choose(
                english: "Maintain",
                norwegian: "Vedlikeholde"
            )
        case .returnAfterBreak:
            return ATHLTHLocalization.choose(
                english: "Return after a break",
                norwegian: "Tilbake etter pause"
            )
        }
    }
}

/// Non-medical preferences explicitly selected for this plan. No raw
/// HealthKit metrics, injury notes or inferred readiness are persisted here.
struct ATHLTHSavedCoachPlanPreferences: Codable, Hashable {
    var outcomes: [String]
    var primaryOutcome: String?
    var activityWeights: [String: Int]
    var experience: String?
    var automaticFrequency: Bool
    var automaticDuration: Bool
    var requestedSessionMinutes: Int?
    var varyWeeks: Bool
    var locations: [String]
    var outdoorSharePercent: Int?
    var equipment: [String]
    var unavailableEquipment: [String]
    var extraRecovery: Bool
    var reportedWeeklySessions: Int?
    // Optional for existing plans; never assume an old plan opted into specialization.
    var includesComplementaryTraining: Bool? = nil
    var targetExerciseName: String? = nil
    var targetLiftKilograms: Int? = nil
    var goalPolicyVersion: String? = nil
}

struct TrainingPlanBuilderProfile: Codable, Hashable {
    var mode: TrainingPlanBuilderMode
    var primaryFocus: TrainingPlanFocus?
    var secondaryFocus: TrainingPlanFocus? = nil
    var primaryFocusWeightPercent: Int? = nil
    var goal: TrainingPlanGoalType?
    var goalDetail: String? = nil
    var competitionDate: Date? = nil
    var sessionsPerWeek: Int
    var preferredDayIndexes: [Int]
    var injuriesOrLimitations: String? = nil
    var priorityMuscles: [String] = []
    var equipmentContext: String? = nil
    var weeklyTimeBudgetMinutes: Int? = nil
    var coachPreferences: ATHLTHSavedCoachPlanPreferences? = nil

    // Simple plans alternate these activities across all weeks, even if
    // there are fewer training days than selected activities. Old plans
    // omit this field and keep their existing per-day suggestions.
    var simpleWorkoutKinds: [WorkoutKind]? = nil

    // Optional for backwards compatibility with plans created before the
    // per-day workout-type picker was introduced. Missing values keep using
    // the focus-based suggested pattern.
    var preferredWorkoutKindsByDay: [Int: WorkoutKind]? = nil
    // Optional per-day session details from the plan creation preview.
    // Existing saved profiles decode unchanged when these are missing.
    var preferredWorkoutTitlesByDay: [Int: String]? = nil
    var preferredWorkoutMinutesByDay: [Int: Int]? = nil
}

/// A named multi-week period inside a training program. This describes
/// purpose and timing; it never stores completed-workout results.
enum TrainingPlanBlockPurpose: String, Codable, Hashable, CaseIterable, Identifiable {
    case foundation
    case progression
    case specialization
    case recovery
    case evaluation
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .foundation:
            return ATHLTHLocalization.choose(
                english: "Foundation", norwegian: "Grunnlag"
            )
        case .progression:
            return ATHLTHLocalization.choose(
                english: "Progression", norwegian: "Progresjon"
            )
        case .specialization:
            return ATHLTHLocalization.choose(
                english: "Specialization", norwegian: "Spesialisering"
            )
        case .recovery:
            return ATHLTHLocalization.choose(
                english: "Recovery", norwegian: "Restitusjon"
            )
        case .evaluation:
            return ATHLTHLocalization.choose(
                english: "Evaluation", norwegian: "Evaluering"
            )
        case .custom:
            return ATHLTHLocalization.choose(
                english: "Custom", norwegian: "Egendefinert"
            )
        }
    }

    var systemImage: String {
        switch self {
        case .foundation: return "square.stack.3d.up"
        case .progression: return "chart.line.uptrend.xyaxis"
        case .specialization: return "scope"
        case .recovery: return "leaf"
        case .evaluation: return "checkmark.seal"
        case .custom: return "slider.horizontal.3"
        }
    }
}

/// An athlete-approved prescription adjustment within a specific training block.
/// Applied workout IDs prevent the same operation from compounding unintentionally.
enum TrainingBlockProgressionKind: String, Codable, Hashable, CaseIterable, Identifiable {
    case weight
    case repetitions
    case recovery

    var id: String { rawValue }
    var title: String {
        switch self {
        case .weight:
            return ATHLTHLocalization.choose(english: "Increase load", norwegian: "Øk belastning")
        case .repetitions:
            return ATHLTHLocalization.choose(english: "Increase reps", norwegian: "Øk repetisjoner")
        case .recovery:
            return ATHLTHLocalization.choose(english: "Recovery week", norwegian: "Lettere belastning")
        }
    }
}

struct TrainingBlockProgressionRule: Codable, Hashable {
    var kind: TrainingBlockProgressionKind
    var weightIncrementKilograms: Double = 2.5
    var repetitionIncrement: Int = 1
    var recoveryVolumeFactor: Double = 0.6
    var recoveryWeightFactor: Double = 0.9
}

struct TrainingPlanBlock: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var purpose: TrainingPlanBlockPurpose
    /// 1-based week indices, inclusive.
    var startWeek: Int
    var endWeek: Int
    var goal: String
    // Optional metadata keeps existing blocks and plans readable.
    var progressionRule: TrainingBlockProgressionRule? = nil
    var progressedSessionIDs: [UUID]? = nil

    var weekCount: Int { max(0, endWeek - startWeek + 1) }

    func contains(week: Int) -> Bool {
        startWeek <= week && week <= endWeek
    }
}

struct TrainingPlan: Identifiable, Codable, Hashable {
    let id: UUID
    var ownerID: UUID
    var title: String
    var summary: String
    var visibility: ProfileVisibility
    var version: Int
    var weeks: [TrainingPlanWeek]
    var tags: [String]
    var spotifyPlaylist: SpotifyPlaylistReference? = nil
    var spotifyAutoplayOnWorkoutStart: Bool = true
    var createdAt: Date
    var updatedAt: Date
    var startDate: Date? = nil
    var endDate: Date? = nil
    var sharedSourceOwnerID: UUID? = nil
    var sharedSourcePlanID: UUID? = nil
    var sharedSourceVersion: Int? = nil
    var builderProfile: TrainingPlanBuilderProfile? = nil
    // Optional so plans saved before training blocks decode without migration.
    var trainingBlocks: [TrainingPlanBlock]? = nil
    // Only populated in standalone workout transport documents, never visible plans.
    var standaloneCalendarTiming: ATHLTHPlannedWorkoutRecordedTimes? = nil
}

struct RouteCoordinate: Codable, Hashable {
    var latitude: Double
    var longitude: Double
    var altitude: Double?
    var sequence: Int

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct TrainingRoute: Identifiable, Codable, Hashable {
    let id: UUID
    var ownerID: UUID
    var title: String
    var visibility: ProfileVisibility
    var coordinates: [RouteCoordinate]
    var distanceKilometers: Double
    var elevationGainMeters: Double?
    var importedFilename: String?
    var createdAt: Date

    // Optional route-builder metadata. Kept optional so previously saved
    // GPX routes continue to decode without migration.
    var startName: String? = nil
    var endName: String? = nil
    var expectedTravelTimeSeconds: TimeInterval? = nil
    var routeSource: String? = nil
    // Optional and backwards-compatible for routes saved before 2.2.1.
    // Never infer a known surface from missing data.
    var tags: [String]? = nil
    var surfacePercentages: [String: Int]? = nil
    var sharedSourceOwnerID: UUID? = nil
    var sharedSourceRouteID: UUID? = nil
    // Owner-only route sharing preferences. Optional fields preserve
    // decoding of older routes and do not require a cloud schema change.
    // Never publish these home markers as route metadata.
    var hideSharedStartNearHome: Bool? = nil
    var hideSharedEndNearHome: Bool? = nil
    /// True while the route only follows a planned workout. It is stored so
    /// the workout has its map on every device, but it is not in My routes.
    var workoutOnly: Bool? = nil
}
