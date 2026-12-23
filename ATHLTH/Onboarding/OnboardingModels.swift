import Foundation

enum SignInMethod: String, Codable {
    case apple
    case email
}

enum HealthSex: String, CaseIterable, Identifiable, Codable {
    case female
    case male
    case other
    case preferNotToSay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .female:
            return ATHLTHLocalization.choose(english: "Female", norwegian: "Kvinne")
        case .male:
            return ATHLTHLocalization.choose(english: "Male", norwegian: "Mann")
        case .other:
            return ATHLTHLocalization.choose(english: "Other", norwegian: "Annet")
        case .preferNotToSay:
            return ATHLTHLocalization.choose(english: "Prefer not to say", norwegian: "Ønsker ikke å oppgi")
        }
    }
}

enum PersonalDetailsSource: String, Codable {
    case none
    case appleHealth
    case manual
    case mixed
}

struct HealthProfileBasics: Codable, Hashable {
    var dateOfBirth: Date?
    var healthSex: HealthSex?
    var weightKilograms: Double?
    var heightCentimeters: Double?
    var maximumHeartRateBPM: Int? = nil
    /// True only when the user explicitly saved an estimated HRmax.
    /// Nil/false retains the legacy interpretation of a manually entered value.
    var maximumHeartRateIsEstimated: Bool? = nil
    /// Opt-in: reuse the highest valid pulse recorded during Apple Health
    /// workouts, including new workouts when their data becomes available.
    var maximumHeartRateUsesWorkoutPeak: Bool? = nil
    var maximumHeartRateWorkoutID: UUID? = nil
    var maximumHeartRateWorkoutDate: Date? = nil

    static let empty = HealthProfileBasics(
        dateOfBirth: nil,
        healthSex: nil,
        weightKilograms: nil,
        heightCentimeters: nil,
        maximumHeartRateBPM: nil
    )

    var hasAnyValue: Bool {
        dateOfBirth != nil ||
        healthSex != nil ||
        weightKilograms != nil ||
        heightCentimeters != nil ||
        maximumHeartRateBPM != nil
    }
}

enum TrainingFocus: String, CaseIterable, Identifiable, Codable, Hashable {
    case running
    case strength
    case hybrid
    case walking
    case generalFitness
    case recovery

    var id: String { rawValue }

    // Profile editing exposes running and strength as two independent choices.
    // The existing hybrid value remains the persisted/backend representation
    // when both are selected, so this improvement does not require a schema
    // migration and older clients keep understanding the value.
    static var profileSelectionCases: [TrainingFocus] {
        allCases.filter { $0 != .hybrid }
    }

    static func profileSelections(
        from persistedFocus: TrainingFocus?
    ) -> Set<TrainingFocus> {
        guard let persistedFocus else {
            return []
        }

        if persistedFocus == .hybrid {
            return [.running, .strength]
        }

        return [persistedFocus]
    }

    static func persistedProfileFocus(
        from selections: Set<TrainingFocus>
    ) -> TrainingFocus? {
        if selections.contains(.running) &&
            selections.contains(.strength) {
            return .hybrid
        }

        return profileSelectionCases.first {
            selections.contains($0)
        }
    }

    var title: String {
        switch self {
        case .running:
            return ATHLTHLocalization.choose(
                english: "Running",
                norwegian: "Løping"
            )
        case .strength:
            return ATHLTHLocalization.choose(
                english: "Strength training",
                norwegian: "Styrketrening"
            )
        case .hybrid:
            return ATHLTHLocalization.choose(
                english: "Running · Strength",
                norwegian: "Løping · Styrketrening"
            )
        case .walking:
            return ATHLTHLocalization.choose(
                english: "Walking",
                norwegian: "Gåing"
            )
        case .generalFitness:
            return ATHLTHLocalization.choose(
                english: "General fitness",
                norwegian: "Allsidig trening"
            )
        case .recovery:
            return ATHLTHLocalization.choose(
                english: "Recovery",
                norwegian: "Restitusjon"
            )
        }
    }

    var subtitle: String {
        switch self {
        case .running:
            return ATHLTHLocalization.choose(
                english: "Running performance, endurance and structured run training.",
                norwegian: "Løpsprestasjon, utholdenhet og strukturert løpetrening."
            )
        case .strength:
            return ATHLTHLocalization.choose(
                english: "Strength, muscle and progressive resistance training.",
                norwegian: "Styrke, muskelutvikling og progressiv styrketrening."
            )
        case .hybrid:
            return ATHLTHLocalization.choose(
                english: "Running and strength training.",
                norwegian: "Løping og styrketrening."
            )
        case .walking:
            return ATHLTHLocalization.choose(
                english: "Walking, daily movement and active lifestyle.",
                norwegian: "Gåing, hverdagsaktivitet og en aktiv livsstil."
            )
        case .generalFitness:
            return ATHLTHLocalization.choose(
                english: "A balanced mix of health, fitness and movement.",
                norwegian: "En balansert kombinasjon av helse, trening og bevegelse."
            )
        case .recovery:
            return ATHLTHLocalization.choose(
                english: "Recovery, sleep and readiness as the main focus.",
                norwegian: "Restitusjon, søvn og treningsberedskap som hovedfokus."
            )
        }
    }

    var systemImage: String {
        switch self {
        case .running: return "figure.run"
        case .strength: return "dumbbell.fill"
        case .hybrid: return "bolt.heart.fill"
        case .walking: return "figure.walk"
        case .generalFitness: return "figure.mixed.cardio"
        case .recovery: return "leaf.fill"
        }
    }
}

/// Independent profile training interests. Legacy TrainingFocus remains a
/// single-value compatibility field for older clients and insight screens.
enum ProfileTrainingFocus: String, CaseIterable, Identifiable, Codable, Hashable {
    case running, strength, walking, cycling, swimming
    case functionalFitness, generalFitness, mobility, recovery

    var id: String { rawValue }
    var title: String {
        switch self {
        case .running: return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case .strength: return ATHLTHLocalization.choose(english: "Strength training", norwegian: "Styrketrening")
        case .walking: return ATHLTHLocalization.choose(english: "Walking & hiking", norwegian: "Gåing og tur")
        case .cycling: return ATHLTHLocalization.choose(english: "Cycling", norwegian: "Sykling")
        case .swimming: return ATHLTHLocalization.choose(english: "Swimming", norwegian: "Svømming")
        case .functionalFitness: return ATHLTHLocalization.choose(english: "Functional training / HYROX", norwegian: "Funksjonell trening / HYROX")
        case .generalFitness: return ATHLTHLocalization.choose(english: "All-round fitness", norwegian: "Allsidig trening")
        case .mobility: return ATHLTHLocalization.choose(english: "Mobility", norwegian: "Mobilitet")
        case .recovery: return ATHLTHLocalization.choose(english: "Recovery", norwegian: "Restitusjon")
        }
    }
    var subtitle: String {
        switch self {
        case .running: return ATHLTHLocalization.choose(english: "Pace, endurance and running", norwegian: "Fart, utholdenhet og løping")
        case .strength: return ATHLTHLocalization.choose(english: "Strength and muscle building", norwegian: "Styrke og muskelutvikling")
        case .walking: return ATHLTHLocalization.choose(english: "Walking, hikes and daily movement", norwegian: "Turgåing og daglig bevegelse")
        case .cycling: return ATHLTHLocalization.choose(english: "Road, mountain and indoor cycling", norwegian: "Landevei, terreng og innendørssykling")
        case .swimming: return ATHLTHLocalization.choose(english: "Pool and open-water swimming", norwegian: "Svømming i basseng og åpent vann")
        case .functionalFitness: return ATHLTHLocalization.choose(english: "Functional fitness and HYROX", norwegian: "Funksjonell trening og HYROX")
        case .generalFitness: return ATHLTHLocalization.choose(english: "A balanced mix of training", norwegian: "Variert og allsidig trening")
        case .mobility: return ATHLTHLocalization.choose(english: "Flexibility and mobility", norwegian: "Bevegelighet og mobilitet")
        case .recovery: return ATHLTHLocalization.choose(english: "Recovery and readiness", norwegian: "Restitusjon og overskudd")
        }
    }
    var systemImage: String {
        switch self {
        case .running: return "figure.run"
        case .strength: return "dumbbell.fill"
        case .walking: return "figure.walk"
        case .cycling: return "bicycle"
        case .swimming: return "figure.pool.swim"
        case .functionalFitness: return "figure.strengthtraining.functional"
        case .generalFitness: return "figure.mixed.cardio"
        case .mobility: return "figure.flexibility"
        case .recovery: return "leaf.fill"
        }
    }
    static func selections(ids: [String]?, fallback: TrainingFocus?) -> Set<Self> {
        if let ids { return Set(ids.compactMap(Self.init(rawValue:))) }
        switch fallback {
        case .hybrid: return [.running, .strength]
        case .running: return [.running]
        case .strength: return [.strength]
        case .walking: return [.walking]
        case .generalFitness: return [.generalFitness]
        case .recovery: return [.recovery]
        case nil: return []
        }
    }
    static func orderedIDs(_ focuses: Set<Self>) -> [String] {
        allCases.filter { focuses.contains($0) }.map(\.rawValue)
    }
    static func legacyFocus(_ focuses: Set<Self>) -> TrainingFocus? {
        if focuses.contains(.running) && focuses.contains(.strength) { return .hybrid }
        if focuses.contains(.running) { return .running }
        if focuses.contains(.strength) { return .strength }
        if focuses.contains(.walking) { return .walking }
        if focuses.contains(.recovery) { return .recovery }
        if !focuses.isEmpty { return .generalFitness }
        return nil
    }
    static func profileSummary(ids: [String], fallback: TrainingFocus?) -> String? {
        let choices = selections(ids: ids.isEmpty ? nil : ids, fallback: fallback)
        let titles = allCases.filter { choices.contains($0) }.map(\.title)
        return titles.isEmpty ? nil : titles.joined(separator: " · ")
    }
}

enum AchievementGoal: String, CaseIterable, Identifiable, Codable, Hashable {
    case loseWeight
    case buildMuscle
    case getStronger
    case improveEndurance
    case runBetter
    case moveMore
    case recoverySleep
    case mobility
    case event
    case maintainHealth

    var id: String { rawValue }

    var title: String {
        switch self {
        case .loseWeight: return ATHLTHLocalization.choose(english: "Lose weight", norwegian: "Gå ned i vekt")
        case .buildMuscle: return "Build muscle"
        case .getStronger: return "Get stronger"
        case .improveEndurance: return "Improve fitness & endurance"
        case .runBetter: return ATHLTHLocalization.choose(english: "Run faster or farther", norwegian: "Løpe raskere eller lenger")
        case .moveMore: return "Move more"
        case .recoverySleep: return ATHLTHLocalization.choose(english: "Improve recovery & sleep", norwegian: "Bedre restitusjon og søvn")
        case .mobility: return "Improve mobility & flexibility"
        case .event: return ATHLTHLocalization.choose(english: "Prepare for an event", norwegian: "Forberede meg til et arrangement")
        case .maintainHealth: return "Maintain health & fitness"
        }
    }

    var subtitle: String {
        switch self {
        case .loseWeight: return ATHLTHLocalization.choose(english: "Work toward a healthier body-weight goal.", norwegian: "Jobb mot en sunnere vekt.")
        case .buildMuscle: return ATHLTHLocalization.choose(english: "Prioritize muscle growth and progressive training.", norwegian: "Prioriter muskelvekst og gradvis økning.")
        case .getStronger: return ATHLTHLocalization.choose(english: "Increase strength and track performance over time.", norwegian: "Bli sterkere og følg fremgangen over tid.")
        case .improveEndurance: return ATHLTHLocalization.choose(english: "Build cardiovascular fitness and stamina.", norwegian: "Bygg kondisjon og utholdenhet.")
        case .runBetter: return ATHLTHLocalization.choose(english: "Improve pace, distance and running performance.", norwegian: "Bedre tempo, distanse og løpeform.")
        case .moveMore: return ATHLTHLocalization.choose(english: "Increase everyday movement and activity.", norwegian: "Mer bevegelse og aktivitet i hverdagen.")
        case .recoverySleep: return ATHLTHLocalization.choose(english: "Focus on sleep, recovery and readiness.", norwegian: "Fokus på søvn, restitusjon og dagsform.")
        case .mobility: return ATHLTHLocalization.choose(english: "Improve movement quality and flexibility.", norwegian: "Bedre bevegelighet og smidighet.")
        case .event: return ATHLTHLocalization.choose(english: "Prepare for a race, challenge or target date.", norwegian: "Forbered deg til et løp, en utfordring eller en dato.")
        case .maintainHealth: return ATHLTHLocalization.choose(english: "Stay active and maintain your current fitness.", norwegian: "Hold deg aktiv og behold formen.")
        }
    }

    var systemImage: String {
        switch self {
        case .loseWeight: return "scalemass.fill"
        case .buildMuscle: return "figure.strengthtraining.traditional"
        case .getStronger: return "dumbbell.fill"
        case .improveEndurance: return "heart.circle.fill"
        case .runBetter: return "figure.run"
        case .moveMore: return "figure.walk"
        case .recoverySleep: return "moon.stars.fill"
        case .mobility: return "figure.flexibility"
        case .event: return "flag.checkered"
        case .maintainHealth: return "heart.fill"
        }
    }
}

enum GoalFocusArea: String, CaseIterable, Identifiable, Hashable {
    case strengthBody
    case performance
    case healthMovement
    case recovery

    var id: String { rawValue }

    var title: String {
        switch self {
        case .strengthBody: return ATHLTHLocalization.choose(english: "Strength & Body", norwegian: "Styrke og kropp")
        case .performance: return ATHLTHLocalization.choose(english: "Performance", norwegian: "Prestasjon")
        case .healthMovement: return "Health & Movement"
        case .recovery: return ATHLTHLocalization.choose(english: "Recovery", norwegian: "Restitusjon")
        }
    }

    var subtitle: String {
        switch self {
        case .strengthBody: return ATHLTHLocalization.choose(english: "Strength, muscle & body goals", norwegian: "Mål for styrke, muskler og kropp")
        case .performance: return ATHLTHLocalization.choose(english: "Fitness, running & events", norwegian: "Kondisjon, løping og arrangementer")
        case .healthMovement: return "Daily movement & mobility"
        case .recovery: return ATHLTHLocalization.choose(english: "Sleep, readiness & recovery", norwegian: "Søvn, dagsform og restitusjon")
        }
    }

    var systemImage: String {
        switch self {
        case .strengthBody: return "dumbbell.fill"
        case .performance: return "bolt.fill"
        case .healthMovement: return "figure.walk"
        case .recovery: return "moon.stars.fill"
        }
    }

    var goals: [AchievementGoal] {
        switch self {
        case .strengthBody:
            return [.loseWeight, .buildMuscle, .getStronger]
        case .performance:
            return [.improveEndurance, .runBetter, .event]
        case .healthMovement:
            return [.moveMore, .mobility, .maintainHealth]
        case .recovery:
            return [.recoverySleep]
        }
    }

    func contains(_ goal: AchievementGoal?) -> Bool {
        guard let goal else { return false }
        return goals.contains(goal)
    }
}

enum ATHLTHInterest: String, CaseIterable, Identifiable, Codable, Hashable {
    case strength
    case running
    case walking
    case recovery
    case nutrition
    case trainingPlans
    case healthTracking
    case social

    var id: String { rawValue }

    var title: String {
        switch self {
        case .strength: return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        case .running: return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case .walking: return ATHLTHLocalization.choose(english: "Walking", norwegian: "Gåing")
        case .recovery: return ATHLTHLocalization.choose(english: "Recovery", norwegian: "Restitusjon")
        case .nutrition: return "Nutrition"
        case .trainingPlans: return ATHLTHLocalization.choose(english: "Training plans", norwegian: "Treningsplaner")
        case .healthTracking: return "Health tracking"
        case .social: return ATHLTHLocalization.choose(english: "Friends & challenges", norwegian: "Venner og utfordringer")
        }
    }

    var systemImage: String {
        switch self {
        case .strength: return "dumbbell.fill"
        case .running: return "figure.run"
        case .walking: return "figure.walk"
        case .recovery: return "leaf.fill"
        case .nutrition: return "fork.knife"
        case .trainingPlans: return "list.bullet.clipboard.fill"
        case .healthTracking: return "chart.xyaxis.line"
        case .social: return "person.2.fill"
        }
    }
}

enum PersonalizedOfferConsent: String, Codable, Hashable {
    case notAsked
    case declined
    case granted

    var title: String {
        switch self {
        case .notAsked: return ATHLTHLocalization.choose(english: "Not requested", norwegian: "Ikke spurt")
        case .declined: return "Declined"
        case .granted: return "Allowed"
        }
    }
}

struct UserGoalRecord: Identifiable, Codable, Hashable {
    let id: UUID
    var type: AchievementGoal
    var createdAt: Date
    var targetWeightKilograms: Double?
    var targetDate: Date?
    var eventName: String?
    var completedAt: Date?

    init(
        id: UUID = UUID(),
        type: AchievementGoal,
        createdAt: Date = Date(),
        targetWeightKilograms: Double? = nil,
        targetDate: Date? = nil,
        eventName: String? = nil,
        completedAt: Date? = nil
    ) {
        self.id = id
        self.type = type
        self.createdAt = createdAt
        self.targetWeightKilograms = targetWeightKilograms
        self.targetDate = targetDate
        self.eventName = eventName
        self.completedAt = completedAt
    }
}

/// Provenance is local metadata, never part of the cloud health payload.
enum HealthProfileValueSource: String, Codable, Hashable {
    case appleHealth, manual, account, localUnknown
    var isAccountEligible: Bool { self == .manual || self == .account }
}

enum HealthProfileValueField: String, CaseIterable {
    case dateOfBirth, healthSex, weight, height, maximumHeartRate
}

extension HealthProfileBasics {
    func hasValue(_ field: HealthProfileValueField) -> Bool {
        switch field {
        case .dateOfBirth: dateOfBirth != nil
        case .healthSex: healthSex != nil
        case .weight: weightKilograms != nil
        case .height: heightCentimeters != nil
        case .maximumHeartRate: maximumHeartRateBPM != nil
        }
    }

    mutating func copy(_ field: HealthProfileValueField, from other: HealthProfileBasics) {
        switch field {
        case .dateOfBirth: dateOfBirth = other.dateOfBirth
        case .healthSex: healthSex = other.healthSex
        case .weight: weightKilograms = other.weightKilograms
        case .height: heightCentimeters = other.heightCentimeters
        case .maximumHeartRate:
            maximumHeartRateBPM = other.maximumHeartRateBPM
            maximumHeartRateIsEstimated = other.maximumHeartRateBPM == nil ? nil : other.maximumHeartRateIsEstimated
            maximumHeartRateUsesWorkoutPeak = other.maximumHeartRateBPM == nil ? nil : other.maximumHeartRateUsesWorkoutPeak
            maximumHeartRateWorkoutID = other.maximumHeartRateBPM != nil && other.maximumHeartRateUsesWorkoutPeak == true ? other.maximumHeartRateWorkoutID : nil
            maximumHeartRateWorkoutDate = other.maximumHeartRateBPM != nil && other.maximumHeartRateUsesWorkoutPeak == true ? other.maximumHeartRateWorkoutDate : nil
        }
    }

    func valueEquals(_ field: HealthProfileValueField, _ other: HealthProfileBasics) -> Bool {
        var lhs = Self.empty, rhs = Self.empty
        lhs.copy(field, from: self)
        rhs.copy(field, from: other)
        return lhs == rhs
    }
}

/// Keep the established effective HealthProfileBasics interface for all
/// training consumers; restrict uploads to explicitly chosen account values.
enum ATHLTHHybridHealthProfilePolicy {
    typealias Sources = [String: HealthProfileValueSource]

    static func legacySources(_ basics: HealthProfileBasics, source: PersonalDetailsSource) -> Sources {
        var result: Sources = [:]
        for field in HealthProfileValueField.allCases where basics.hasValue(field) {
            if field == .maximumHeartRate || source == .manual { result[field.rawValue] = .manual }
            else if source == .appleHealth { result[field.rawValue] = .appleHealth }
            else { result[field.rawValue] = .localUnknown }
        }
        return result
    }

    static func accountValues(_ basics: HealthProfileBasics, sources: Sources) -> HealthProfileBasics {
        var result = HealthProfileBasics.empty
        for field in HealthProfileValueField.allCases where sources[field.rawValue]?.isAccountEligible == true {
            result.copy(field, from: basics)
        }
        return result
    }

    static func mergeApple(_ incoming: HealthProfileBasics, into current: HealthProfileBasics,
                           sources: Sources) -> (HealthProfileBasics, Sources) {
        var values = current, result = sources
        for field in HealthProfileValueField.allCases where field != .maximumHeartRate && incoming.hasValue(field) {
            // Mixed legacy provenance is unknown: never guess it is manual
            // or overwrite a possibly explicit value with a HealthKit reading.
            if current.hasValue(field), result[field.rawValue] != .appleHealth { continue }
            values.copy(field, from: incoming)
            result[field.rawValue] = .appleHealth
        }
        return (values, result)
    }

    static func mergeAccount(_ incoming: HealthProfileBasics, into current: HealthProfileBasics,
                             sources: Sources) -> (HealthProfileBasics, Sources) {
        var values = current, result = sources
        for field in HealthProfileValueField.allCases {
            if incoming.hasValue(field) {
                if !current.valueEquals(field, incoming) || result[field.rawValue]?.isAccountEligible != true {
                    values.copy(field, from: incoming)
                    result[field.rawValue] = .account
                }
            } else if result[field.rawValue]?.isAccountEligible == true {
                // An account deletion must not delete an independent Apple value.
                values.copy(field, from: .empty)
                result.removeValue(forKey: field.rawValue)
            }
        }
        return (values, result)
    }

    static func hasUnknownConflict(_ remote: HealthProfileBasics, current: HealthProfileBasics, sources: Sources) -> Bool {
        HealthProfileValueField.allCases.contains { field in
            sources[field.rawValue] == .localUnknown && current.hasValue(field) &&
                remote.hasValue(field) && !current.valueEquals(field, remote)
        }
    }
}

struct OnboardingProfileData: Codable, Hashable {
    var dateOfBirth: Date?
    var healthSex: HealthSex?
    var weightKilograms: Double?
    var heightCentimeters: Double?
    var maximumHeartRateBPM: Int? = nil
    var maximumHeartRateIsEstimated: Bool? = nil
    var maximumHeartRateUsesWorkoutPeak: Bool? = nil
    var maximumHeartRateWorkoutID: UUID? = nil
    var maximumHeartRateWorkoutDate: Date? = nil
    var personalDetailsSource: PersonalDetailsSource
    var healthFieldSources: ATHLTHHybridHealthProfilePolicy.Sources? = nil
    var trainingFocus: TrainingFocus? = nil
    // Optional to decode profiles stored by earlier app versions.
    var trainingFocusIDs: [String]? = nil

    var currentGoal: UserGoalRecord?
    var interests: Set<ATHLTHInterest>
    var personalizedOfferConsent: PersonalizedOfferConsent

    var resolvedHealthFieldSources: ATHLTHHybridHealthProfilePolicy.Sources {
        healthFieldSources ?? ATHLTHHybridHealthProfilePolicy.legacySources(healthBasics, source: personalDetailsSource)
    }

    var accountHealthBasics: HealthProfileBasics {
        ATHLTHHybridHealthProfilePolicy.accountValues(healthBasics, sources: resolvedHealthFieldSources)
    }

    var healthBasics: HealthProfileBasics {
        HealthProfileBasics(
            dateOfBirth: dateOfBirth,
            healthSex: healthSex,
            weightKilograms: weightKilograms,
            heightCentimeters: heightCentimeters,
            maximumHeartRateBPM: maximumHeartRateBPM,
            maximumHeartRateIsEstimated: maximumHeartRateIsEstimated,
            maximumHeartRateUsesWorkoutPeak: maximumHeartRateUsesWorkoutPeak,
            maximumHeartRateWorkoutID: maximumHeartRateWorkoutID,
            maximumHeartRateWorkoutDate: maximumHeartRateWorkoutDate
        )
    }
}

enum OnboardingStep: Int, CaseIterable {
    case account
    case username
    case goals
    case connections
    case ready

    var progress: Double {
        Double(rawValue + 1) / Double(Self.allCases.count)
    }
}
