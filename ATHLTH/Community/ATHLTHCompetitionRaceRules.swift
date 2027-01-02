import Foundation

/// One competition uses one scoring discipline regardless of whether the
/// competition is a duel, single event, league or knockout cup.
enum ATHLTHCompetitionDiscipline: String, Codable, CaseIterable, Identifiable {
    case sprint, workout, distance, duration, laps
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sprint: return "Sprint"
        case .workout: return ATHLTHLocalization.choose(english: "Workout", norwegian: "Treningsøkt")
        case .distance: return ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse")
        case .duration: return ATHLTHLocalization.choose(english: "Time", norwegian: "Tid")
        case .laps: return ATHLTHLocalization.choose(english: "Laps", norwegian: "Runder")
        }
    }
}

enum ATHLTHCompetitionSprintMode: String, Codable, CaseIterable, Identifiable {
    case massStart = "mass_start", relay, staggered
    var id: String { rawValue }
    var title: String {
        switch self {
        case .massStart: return ATHLTHLocalization.choose(english: "Mass start", norwegian: "Fellesstart")
        case .relay: return ATHLTHLocalization.choose(english: "Team sprint", norwegian: "Lagsprint")
        case .staggered: return ATHLTHLocalization.choose(english: "One at a time", norwegian: "Hver sin tur")
        }
    }
}

enum ATHLTHCompetitionSprintTarget: String, Codable, CaseIterable, Identifiable {
    case distance, duration, route
    var id: String { rawValue }
    var title: String {
        switch self {
        case .distance: return ATHLTHLocalization.choose(english: "Distance", norwegian: "Distanse")
        case .duration: return ATHLTHLocalization.choose(english: "Time", norwegian: "Tid")
        case .route: return ATHLTHLocalization.choose(english: "Route", norwegian: "Rute")
        }
    }
}

/// Requirement is a rule, not a user-editable assertion of device provenance.
/// Recording origin must be checked against source-workout metadata on server.
enum ATHLTHCompetitionRecordingDevice: String, Codable, CaseIterable, Identifiable {
    case any, appleWatch = "apple_watch", iphone
    var id: String { rawValue }

    // Server-side evidence does not yet establish the original recording device.
    // Do not interpret an ATHLTH workout record as proof of a Watch/iPhone origin.
    var allowsResultSubmission: Bool { self == .any }

    var title: String {
        switch self {
        case .any: return ATHLTHLocalization.choose(english: "All approved recording devices", norwegian: "Alle godkjente registreringsenheter")
        case .appleWatch: return ATHLTHLocalization.choose(english: "Apple Watch is required", norwegian: "Apple Watch er påkrevd")
        case .iphone: return ATHLTHLocalization.choose(english: "iPhone with ATHLTH", norwegian: "iPhone med ATHLTH")
        }
    }
}

enum ATHLTHCompetitionLapVerification: String, Codable, CaseIterable, Identifiable {
    case gps, supervised
    var id: String { rawValue }
    var title: String {
        switch self {
        case .gps: return ATHLTHLocalization.choose(english: "Shared finish point · GPS crossing", norwegian: "Felles målpunkt · GPS-passering")
        case .supervised: return ATHLTHLocalization.choose(english: "Crossing confirmed by the organizer", norwegian: "Passering bekreftes av arrangør")
        }
    }
}

enum ATHLTHCompetitionScoringMode: String, Codable, CaseIterable, Identifiable {
    case ranking, winner, target, closest, completion
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ranking: ATHLTHLocalization.choose(english: "Points by placement", norwegian: "Poeng etter plassering")
        case .winner: ATHLTHLocalization.choose(english: "Points to the winner", norwegian: "Poeng til vinneren")
        case .target: ATHLTHLocalization.choose(english: "Points for reaching the target", norwegian: "Poeng for å nå målet")
        case .closest: ATHLTHLocalization.choose(english: "Closest to the target", norwegian: "Nærmest målet")
        case .completion: ATHLTHLocalization.choose(english: "Points for completion", norwegian: "Poeng for gjennomføring")
        }
    }
    var detail: String {
        switch self {
        case .ranking: ATHLTHLocalization.choose(english: "Placement decides the points per exercise.", norwegian: "Plasseringen avgjør poengene per øvelse.")
        case .winner: ATHLTHLocalization.choose(english: "The best measurement earns points. If results are tied, each winner gets the same number of points.", norwegian: "Beste måling får poeng. Ved likt resultat deler vinnerne poengene likt i betydningen samme poengsum.")
        case .target: ATHLTHLocalization.choose(english: "Everyone who reaches the agreed target earns points.", norwegian: "Alle som når det avtalte målet får poeng.")
        case .closest: ATHLTHLocalization.choose(english: "The measurement closest to the agreed target earns points.", norwegian: "Målingen nærmest det avtalte målet får poeng.")
        case .completion: ATHLTHLocalization.choose(english: "All approved completions earn points.", norwegian: "Alle godkjente gjennomføringer får poeng.")
        }
    }
    var needsGoal: Bool { self == .target || self == .closest }
}

/// Shared definition of a configurable competition measurement. These are draft
/// entries until the result backend supports the same rules and evidence.
enum ATHLTHCompetitionMeasure: String, Codable, CaseIterable, Identifiable {
    case heaviest, heaviestForReps, mostReps, repsAtWeight, repsInTime, volume
    case relativeStrength, holdTime, fastestReps
    case fastestDistance, distanceInTime, continuousDistance, paceEndurance, speedEndurance
    case intervalDistance, mostLaps, elevationGain, closestPace, sprint
    case routeTime, routeSpeed, routeRepeats, routeClosestTime

    var id: String { rawValue }
    static var strength: [Self] {
        [.heaviest, .heaviestForReps, .mostReps, .repsAtWeight, .repsInTime, .volume,
         .relativeStrength, .holdTime, .fastestReps]
    }
    static var cardio: [Self] {
        [.fastestDistance, .distanceInTime, .continuousDistance, .paceEndurance,
         .speedEndurance, .intervalDistance, .mostLaps, .elevationGain, .closestPace, .sprint]
    }
    static var route: [Self] { [.routeTime, .routeSpeed, .routeRepeats, .routeClosestTime] }

    var title: String {
        switch self {
        case .heaviest: ATHLTHLocalization.choose(english: "Heaviest lift (1 repetition)", norwegian: "Tyngste løft (1 repetisjon)")
        case .heaviestForReps: ATHLTHLocalization.choose(english: "Heaviest lift for a set number of repetitions", norwegian: "Tyngste løft med valgt antall repetisjoner")
        case .mostReps: ATHLTHLocalization.choose(english: "Most consecutive repetitions", norwegian: "Flest sammenhengende repetisjoner")
        case .repsAtWeight: ATHLTHLocalization.choose(english: "Most repetitions at a fixed weight", norwegian: "Flest repetisjoner med fast vekt")
        case .repsInTime: ATHLTHLocalization.choose(english: "Most repetitions for time", norwegian: "Flest repetisjoner på tid")
        case .volume: ATHLTHLocalization.choose(english: "Highest training volume", norwegian: "Høyest treningsvolum")
        case .relativeStrength: ATHLTHLocalization.choose(english: "Relative strength", norwegian: "Relativ styrke")
        case .holdTime: ATHLTHLocalization.choose(english: "Longest hold", norwegian: "Lengst holdetid")
        case .fastestReps: ATHLTHLocalization.choose(english: "Fastest completion of a set number of repetitions", norwegian: "Raskest gjennomføring av valgt antall repetisjoner")
        case .fastestDistance: ATHLTHLocalization.choose(english: "Fastest distance", norwegian: "Raskeste distanse")
        case .distanceInTime: ATHLTHLocalization.choose(english: "Longest distance within a time limit", norwegian: "Lengst distanse innen en tid")
        case .continuousDistance: ATHLTHLocalization.choose(english: "Longest continuous distance", norwegian: "Lengst sammenhengende distanse")
        case .paceEndurance: ATHLTHLocalization.choose(english: "Hold a set pace as long as possible", norwegian: "Hold bestemt pace lengst mulig")
        case .speedEndurance: ATHLTHLocalization.choose(english: "Hold a set speed as long as possible", norwegian: "Hold bestemt hastighet lengst mulig")
        case .intervalDistance: ATHLTHLocalization.choose(english: "Longest total interval distance", norwegian: "Lengst samlet intervalldistanse")
        case .mostLaps: ATHLTHLocalization.choose(english: "Most laps within a time limit", norwegian: "Flest runder innen en tid")
        case .elevationGain: ATHLTHLocalization.choose(english: "Most elevation gain within a time limit", norwegian: "Flest høydemeter innen en tid")
        case .closestPace: ATHLTHLocalization.choose(english: "Closest to the agreed pace", norwegian: "Nærmest avtalt pace")
        case .sprint: ATHLTHLocalization.choose(english: "Fastest sprint", norwegian: "Raskeste sprint")
        case .routeTime: ATHLTHLocalization.choose(english: "Fastest time", norwegian: "Raskeste tid")
        case .routeSpeed: ATHLTHLocalization.choose(english: "Best average speed", norwegian: "Beste gjennomsnittsfart")
        case .routeRepeats: ATHLTHLocalization.choose(english: "Most completions", norwegian: "Flest gjennomføringer")
        case .routeClosestTime: ATHLTHLocalization.choose(english: "Closest to the agreed finish time", norwegian: "Nærmest avtalt sluttid")
        }
    }
    /// Closest-target measures return absolute deviation, not the raw pace/time.
    var lowerIsBetter: Bool {
        [.fastestDistance, .fastestReps, .sprint, .routeTime, .closestPace, .routeClosestTime].contains(self)
    }
    var needsReps: Bool { [.heaviestForReps, .fastestReps].contains(self) }
    var needsWeight: Bool { self == .repsAtWeight }
    var needsDistance: Bool { [.fastestDistance, .closestPace, .sprint].contains(self) }
    var needsDuration: Bool { [.repsInTime, .distanceInTime, .mostLaps, .elevationGain, .routeRepeats, .routeClosestTime].contains(self) }
    var needsPace: Bool { [.paceEndurance, .closestPace].contains(self) }
    var needsSpeed: Bool { self == .speedEndurance }
}

enum ATHLTHCompetitionLoadMode: String, Codable, Hashable, CaseIterable {
    case shared, bodyweight, individual
    var title: String {
        switch self {
        case .shared: ATHLTHLocalization.choose(english: "Shared weight", norwegian: "Felles vekt")
        case .bodyweight: ATHLTHLocalization.choose(english: "Bodyweight only", norwegian: "Kun kroppsvekt")
        case .individual: ATHLTHLocalization.choose(english: "Individual weight", norwegian: "Individuell vekt")
        }
    }
}

/// The identifier belongs to the competition entry, not a fictitious catalog
/// exercise. Several entries can reference the same real library exercise.
struct ATHLTHCompetitionMeasureDraft: Codable, Hashable, Identifiable {
    var id = UUID()
    var activity: ATHLTHTournamentActivity
    var measure: ATHLTHCompetitionMeasure
    var libraryID: UUID? = nil
    var libraryName: String? = nil
    var routeID: UUID? = nil
    var routeName: String? = nil
    /// Local editor only until cardio custom-rule publication is supported.
    var cardioChoice: ATHLTHCardioChoice? = nil
    var treadmillInclinePercent: Double? = nil
    var repetitions = 10
    var kilograms = 60.0
    var loadMode: ATHLTHCompetitionLoadMode? = nil
    var loadBasis: ATHLTHStrengthLoadBasis? = nil
    var executionRules: String? = nil
    var distanceMeters = 5_000
    var durationSeconds = 1_800
    var paceSecondsPerKM = 300
    var speedKMH = 12.0
    var intervals = 4
    var workSeconds = 240
    var restSeconds = 180
    var paceToleranceSeconds = 10
    var speedToleranceKMH = 0.5
    var attempts = 1
    var pointsWeight = 1

    /// Known duration of one attempt, including only pauses between work intervals.
    var knownAttemptSeconds: Int? {
        guard isValid else { return nil }
        if measure == .intervalDistance { return intervals * workSeconds + max(0, intervals - 1) * restSeconds }
        return measure.needsDuration ? durationSeconds : nil
    }

    var effectiveLoadMode: ATHLTHCompetitionLoadMode {
        measure == .repsAtWeight ? .shared : (loadMode ?? .individual)
    }

    var acceptsFixedLoad: Bool {
        [.mostReps, .repsAtWeight, .repsInTime, .holdTime, .fastestReps, .volume].contains(measure)
    }

    var loadDescription: String? {
        guard libraryID != nil, acceptsFixedLoad else { return nil }
        switch effectiveLoadMode {
        case .shared:
            return ATHLTHLocalization.choose(english: "Shared weight: ", norwegian: "Felles vekt: ") + kilograms.formatted() + " kg" +
                (loadBasis == .kilogramsPerHand ? ATHLTHLocalization.choose(english: " per hand", norwegian: " per hånd") : loadBasis == .machineStackKilograms ? ATHLTHLocalization.choose(english: " on the machine", norwegian: " på apparatet") : "")
        case .bodyweight: return ATHLTHLocalization.choose(english: "Bodyweight only", norwegian: "Kun kroppsvekt")
        case .individual: return ATHLTHLocalization.choose(english: "Individual weight", norwegian: "Individuell vekt")
        }
    }

    var manualMetric: String? {
        guard activity == .strength, libraryID != nil else { return nil }
        switch measure {
        case .mostReps, .repsAtWeight, .repsInTime: return "repetitions"
        case .heaviest, .heaviestForReps: return "kilograms"
        case .volume: return "volume"
        case .relativeStrength: return "ratio"
        case .holdTime: return "time"
        case .fastestReps: return "fastest_time"
        default: return nil
        }
    }

    var manualResultUnit: String {
        switch manualMetric {
        case "kilograms": "kg"
        case "volume": "kg × reps"
        case "ratio": ATHLTHLocalization.choose(english: "× bodyweight", norwegian: "× kroppsvekt")
        case "time", "fastest_time": ATHLTHLocalization.choose(english: "sec", norwegian: "sek")
        default: ATHLTHLocalization.choose(english: "repetitions", norwegian: "repetisjoner")
        }
    }

    var manualRuleSummary: String {
        var details = [measure.title]
        if measure.needsReps { details.append("\(repetitions) reps") }
        if measure.needsDuration { details.append(ATHLTHLocalization.choose(english: "\(durationSeconds) sec", norwegian: "\(durationSeconds) sek")) }
        if let loadDescription { details.append(loadDescription) }
        details.append(ATHLTHLocalization.choose(english: "\(attempts) attempts", norwegian: "\(attempts) forsøk"))
        details.append(ATHLTHLocalization.choose(english: "\(pointsWeight)× points", norwegian: "\(pointsWeight)× poeng"))
        return details.joined(separator: " · ")
    }

    var isValid: Bool {
        if let choice = cardioChoice, choice != .ordinary {
            guard (activity == .running || activity == .walking), libraryID == nil, routeID == nil,
                  ATHLTHCompetitionMeasure.cardio.contains(measure) else { return false }
            if choice == .incline {
                guard let incline = treadmillInclinePercent, incline.isFinite, incline > 0, incline <= 20 else { return false }
            } else if let incline = treadmillInclinePercent, incline != 0 { return false }
        } else if treadmillInclinePercent != nil { return false }
        guard (executionRules?.count ?? 0) <= 500,
              activity.isAvailableForCreation, (1...10).contains(attempts),
              (1...5).contains(pointsWeight),
              (1...1_000).contains(repetitions),
              kilograms.isFinite, (0.1...1_000).contains(kilograms),
              (50...500_000).contains(distanceMeters),
              (1...86_400).contains(durationSeconds),
              (60...3_600).contains(paceSecondsPerKM),
              speedKMH.isFinite, (0.5...60).contains(speedKMH),
              (1...100).contains(intervals), (1...3_600).contains(workSeconds),
              (0...3_600).contains(restSeconds),
              (1...120).contains(paceToleranceSeconds),
              speedToleranceKMH.isFinite, (0.1...5).contains(speedToleranceKMH)
        else { return false }
        if measure == .intervalDistance && intervals * workSeconds + max(0, intervals - 1) * restSeconds > 86_400 { return false }
        if ATHLTHCompetitionMeasure.strength.contains(measure) {
            if measure == .volume && effectiveLoadMode == .bodyweight { return false }
            return activity == .strength && libraryID != nil && routeID == nil &&
                !(libraryName ?? "").isEmpty && (libraryName ?? "").count <= 240
        }
        if ATHLTHCompetitionMeasure.route.contains(measure) {
            return (activity == .running || activity == .walking) && routeID != nil && libraryID == nil &&
                !(routeName ?? "").isEmpty && (routeName ?? "").count <= 120
        }
        return (activity == .running || activity == .walking) && libraryID == nil && routeID == nil &&
            ATHLTHCompetitionMeasure.cardio.contains(measure) &&
            (activity == .running || measure != .sprint)
    }
}

/// Pure strength measurement primitives. The caller must supply completed,
/// consecutive sets from the exact library exercise; no planned values or
/// incomplete attempts may be substituted for recorded measurements.
/// This does not establish server verification or submit a competition score.
enum ATHLTHCompetitionMeasureCalculator {
    struct CompletedSet: Equatable {
        let repetitions: Int
        let kilograms: Double?
        let holdSeconds: Double?

        var isValid: Bool {
            (0...100_000).contains(repetitions) &&
                (kilograms.map { $0.isFinite && (0...1_000).contains($0) } ?? true) &&
                (holdSeconds.map { $0.isFinite && (0...86_400).contains($0) } ?? true)
        }
    }

    static func strength(_ rule: ATHLTHCompetitionMeasureDraft, libraryID: UUID,
                         sets: [CompletedSet], bodyMassKG: Double? = nil) -> Double? {
        guard rule.isValid, rule.libraryID == libraryID, !sets.isEmpty,
              sets.allSatisfy(\.isValid) else { return nil }
        // This pure calculator expects loads in the agreed recording basis.
        // Missing weight is not evidence of zero external load.
        let eligible = sets.filter { set in
            guard rule.acceptsFixedLoad else { return true }
            switch rule.effectiveLoadMode {
            case .shared:
                return set.kilograms.map { abs($0 - rule.kilograms) <= 0.000_001 } ?? false
            case .bodyweight:
                return set.kilograms == 0
            case .individual:
                return true
            }
        }
        let performed = eligible.filter { $0.repetitions > 0 }
        let result: Double?
        switch rule.measure {
        case .heaviest, .heaviestForReps:
            let required = rule.measure == .heaviest ? 1 : rule.repetitions
            result = performed.filter { $0.repetitions >= required }.compactMap(\.kilograms).max()
        case .mostReps:
            result = performed.map { Double($0.repetitions) }.max()
        case .repsAtWeight:
            result = performed.filter { set in
                guard let weight = set.kilograms else { return false }
                return abs(weight - rule.kilograms) <= 0.000_001
            }.map { Double($0.repetitions) }.max()
        case .volume:
            guard !performed.isEmpty, performed.allSatisfy({ $0.kilograms != nil }) else { return nil }
            result = performed.reduce(0) { $0 + Double($1.repetitions) * ($1.kilograms ?? 0) }
        case .relativeStrength:
            guard let mass = bodyMassKG, mass.isFinite, (20...500).contains(mass),
                  let weight = performed.compactMap(\.kilograms).max() else { return nil }
            result = weight / mass
        case .holdTime:
            result = eligible.compactMap(\.holdSeconds).max()
        default:
            // Timed rep challenges require timestamped evidence, not aggregate sets.
            return nil
        }
        guard let result, result.isFinite, result > 0 else { return nil }
        return result
    }

    /// Chooses from independently valid measured attempts only. Missing
    /// measurements are not treated as zero or as an automatic win.
    static func bestAttempt(_ rule: ATHLTHCompetitionMeasureDraft, values: [Double]) -> Double? {
        guard rule.isValid, !values.isEmpty, values.count <= rule.attempts,
              values.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        return rule.measure.lowerIsBetter ? values.min() : values.max()
    }
}

/// Athlete-entered attempt data; never evidence of sensor verification.
/// A manual result is calculated from the agreed rules, not a free-form
/// points value. The same contract is intended for the server validator.
struct ATHLTHManualStrengthAttempt: Codable, Hashable {
    var repetitions: Int? = nil
    var kilograms: Double? = nil
    var seconds: Double? = nil
    var bodyMassKG: Double? = nil
    var loadBasis: ATHLTHStrengthLoadBasis? = nil
    var volumeSets: [VolumeSet]? = nil

    struct VolumeSet: Codable, Hashable {
        let repetitions: Int
        let kilograms: Double
    }

    func result(for rule: ATHLTHCompetitionMeasureDraft) -> Double? {
        guard rule.isValid, rule.activity == .strength,
              ATHLTHCompetitionMeasure.strength.contains(rule.measure),
              repetitions.map({ (0...100_000).contains($0) }) ?? true,
              kilograms.map({ $0.isFinite && (0...1_000).contains($0) }) ?? true,
              seconds.map({ $0.isFinite && $0 > 0 && $0 <= 86_400 }) ?? true,
              bodyMassKG.map({ $0.isFinite && (20...500).contains($0) }) ?? true
        else { return nil }
        let agreedBasis = rule.loadBasis ?? .totalKilograms
        if kilograms != nil || volumeSets != nil {
            guard (loadBasis ?? .totalKilograms) == agreedBasis else { return nil }
        }
        func acceptsLoad(_ weight: Double?) -> Bool {
            guard rule.acceptsFixedLoad else { return true }
            switch rule.effectiveLoadMode {
            case .individual: return true
            case .bodyweight: return weight == 0
            case .shared: return weight.map { abs($0 - rule.kilograms) <= 0.000_001 } ?? false
            }
        }
        let value: Double?
        switch rule.measure {
        case .heaviest, .heaviestForReps:
            let minimum = rule.measure == .heaviest ? 1 : rule.repetitions
            guard let repetitions, repetitions >= minimum else { return nil }
            value = kilograms
        case .mostReps, .repsAtWeight:
            guard acceptsLoad(kilograms) else { return nil }
            value = repetitions.map(Double.init)
        case .repsInTime:
            guard acceptsLoad(kilograms), let seconds,
                  seconds <= Double(rule.durationSeconds) else { return nil }
            value = repetitions.map(Double.init)
        case .fastestReps:
            guard acceptsLoad(kilograms), repetitions == rule.repetitions else { return nil }
            value = seconds
        case .holdTime:
            guard acceptsLoad(kilograms) else { return nil }
            value = seconds
        case .relativeStrength:
            guard let repetitions, repetitions >= 1, let kilograms, let bodyMassKG else { return nil }
            value = kilograms / bodyMassKG
        case .volume:
            guard let volumeSets, (1...100).contains(volumeSets.count),
                  volumeSets.allSatisfy({ (1...100_000).contains($0.repetitions) &&
                    $0.kilograms.isFinite && (0...1_000).contains($0.kilograms) &&
                    acceptsLoad($0.kilograms) }) else { return nil }
            let multiplier = agreedBasis == .kilogramsPerHand ? 2.0 : 1.0
            value = volumeSets.reduce(0) { $0 + Double($1.repetitions) * $1.kilograms * multiplier }
        default: return nil
        }
        guard let value, value.isFinite, value > 0, value <= 100_000_000 else { return nil }
        return value
    }

    static func best(_ attempts: [Self], for rule: ATHLTHCompetitionMeasureDraft) -> Double? {
        guard !attempts.isEmpty, attempts.count <= rule.attempts else { return nil }
        let scores = attempts.compactMap { $0.result(for: rule) }
        guard scores.count == attempts.count else { return nil }
        return ATHLTHCompetitionMeasureCalculator.bestAttempt(rule, values: scores)
    }
}

/// A regular, optional training session before a competition's start signal.
/// This is not a fixture, result target, or an additional scored exercise.
struct ATHLTHCompetitionWarmupPlan: Codable, Hashable {
    var activity: ATHLTHTournamentActivity = .walking
    var durationMinutes = 10

    var isValid: Bool {
        (activity == .walking || activity == .running) && (1...30).contains(durationMinutes)
    }

    var title: String {
        (activity == .walking ? ATHLTHLocalization.choose(english: "Walk", norwegian: "Gå") : ATHLTHLocalization.choose(english: "Run", norwegian: "Løping")) + " · " + String(durationMinutes) + " min"
    }

    static func personalKey(owner: UUID, competition: UUID) -> String {
        "athlth.competition.personalWarmup.v1." + owner.uuidString + "." + competition.uuidString
    }

    static func personal(owner: UUID, competition: UUID) -> Self? {
        guard let data = UserDefaults.standard.data(forKey: personalKey(owner: owner, competition: competition)),
              let plan = try? JSONDecoder().decode(Self.self, from: data), plan.isValid else { return nil }
        return plan
    }

    static func storePersonal(_ plan: Self?, owner: UUID, competition: UUID) {
        let key = personalKey(owner: owner, competition: competition)
        if let plan, plan.isValid, let data = try? JSONEncoder().encode(plan) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    /// A fresh accepted, not-ready member may start their normal workout
    /// only while the event is still inviting. Never arm competition capture.
    static func permitsStart(status: String, response: String, removed: Bool, ready: Bool) -> Bool {
        status == "inviting" && response == "accepted" && !removed && !ready
    }
}

struct ATHLTHCompetitionRaceRules: Codable, Hashable {
    /// Shared invitation recipe only. Private preferences are never encoded here.
    var sharedWarmup: ATHLTHCompetitionWarmupPlan? = nil
    /// Enabled for new shared events only after the server capability is verified.
    var manualDistanceReview: Bool? = nil
    /// Explicit per-exercise manual measurements; locked when published.
    var measureDrafts: [ATHLTHCompetitionMeasureDraft]? = nil
    var plannedMeasures: [ATHLTHCompetitionMeasureDraft] { measureDrafts ?? [] }

    /// Build a candidate list for the shared-event publication contract.
    /// The editor stores custom rules separately from ordinary selections;
    /// the server needs each actual catalog identity exactly once.
    struct ManualPublication: Equatable {
        let selectedIDs: [UUID]
        let rules: ATHLTHCompetitionRaceRules
    }

    func manualPublication(selectedIDs: [UUID], allowed: Set<ATHLTHTournamentActivity>,
                           singleEvent: Bool = true) -> ManualPublication? {
        guard !plannedMeasures.isEmpty, discipline == .workout, recordingDevice == .any,
              isValid, allowed.contains(.strength),
              !effectiveScoringMode.needsGoal,
              plannedMeasures.allSatisfy({ $0.isValid && $0.manualMetric != nil }) else { return nil }
        let manualIDs = plannedMeasures.compactMap(\.libraryID)
        let combined = selectedIDs + manualIDs
        guard manualIDs.count == plannedMeasures.count, (1...12).contains(combined.count),
              Set(combined).count == combined.count else { return nil }
        var result = self
        let keys = Set(combined.map(Self.key))
        var weights = (exerciseWeights ?? [:]).filter { keys.contains($0.key) }
        for rule in plannedMeasures {
            guard let libraryID = rule.libraryID else { return nil }
            weights[Self.key(libraryID)] = rule.pointsWeight
        }
        result.exerciseWeights = weights
        result.scoringMode = effectiveScoringMode
        result.scoringGoals = nil
        result.exerciseScoringVersion = singleEvent ? 2 : nil
        return ManualPublication(selectedIDs: combined, rules: result)
    }

    enum ScalarResultMetric: String, CaseIterable {
        case distance, duration, time, repetitions, kilograms, volume, ratio
        case fastestTime = "fastest_time"

        var unit: String {
            switch self {
            case .distance, .time, .fastestTime: ATHLTHLocalization.choose(english: "sec", norwegian: "sek")
            case .duration: "m"
            case .repetitions: ATHLTHLocalization.choose(english: "repetitions", norwegian: "repetisjoner")
            case .kilograms: "kg"
            case .volume: "kg × reps"
            case .ratio: ATHLTHLocalization.choose(english: "× bodyweight", norwegian: "× kroppsvekt")
            }
        }

        func formattedResult(_ value: Double) -> String? {
            guard accepts(value) else { return nil }
            return value.formatted(.number.precision(.fractionLength(0...3))) + " " + unit
        }

        var inputTitle: String {
            switch self {
            case .distance, .time, .fastestTime: ATHLTHLocalization.choose(english: "Result in seconds", norwegian: "Resultat i sekunder")
            case .duration: ATHLTHLocalization.choose(english: "Result in meters", norwegian: "Resultat i meter")
            case .repetitions: ATHLTHLocalization.choose(english: "Number of repetitions", norwegian: "Antall repetisjoner")
            case .kilograms: ATHLTHLocalization.choose(english: "Result in kg", norwegian: "Resultat i kg")
            case .volume: ATHLTHLocalization.choose(english: "Training volume (kg × repetitions)", norwegian: "Treningsvolum (kg × repetisjoner)")
            case .ratio: ATHLTHLocalization.choose(english: "Relative strength (× bodyweight)", norwegian: "Relativ styrke (× kroppsvekt)")
            }
        }

        func accepts(_ value: Double) -> Bool {
            value.isFinite && (0...100_000_000).contains(value) &&
            (self != .distance && self != .fastestTime || value > 0) &&
            (self != .repetitions || value.rounded(.towardZero) == value)
        }
    }

    enum ResultRule: Equatable {
        case standard, manual(ATHLTHCompetitionMeasureDraft), unavailable
    }

    func resultRule(libraryID: UUID?, activity: String) -> ResultRule {
        guard activity == "strength", !plannedMeasures.isEmpty else { return .standard }
        guard let libraryID else { return .unavailable }
        let matches = plannedMeasures.filter { $0.libraryID == libraryID }
        if matches.isEmpty { return .standard }
        guard matches.count == 1, let rule = matches.first, rule.isValid,
              rule.manualMetric != nil else { return .unavailable }
        return .manual(rule)
    }

    func manualStrengthRule(libraryID: UUID?) -> ATHLTHCompetitionMeasureDraft? {
        if case .manual(let rule) = resultRule(libraryID: libraryID, activity: "strength") { return rule }
        return nil
    }

    // Transient creation request only; database removes these keys from
    // race_rules and stores personal values in member-protected tables.
    var lobbyPaceInvitationMode: String? = nil
    var lobbyPaceOwnerSeconds: Double? = nil
    var scoringMode: ATHLTHCompetitionScoringMode? = nil
    var pointsPerExercise: Int? = nil
    var reviewHours: Int? = nil
    var scoringGoals: [String: Double]? = nil
    var exerciseWeights: [String: Int]? = nil
    var handicapPercentages: [String: Int]? = nil
    var effectiveScoringMode: ATHLTHCompetitionScoringMode { scoringMode ?? .ranking }
    var scoringSummary: String {
        effectiveScoringMode.title + " · " + String(pointsPerExercise ?? 1) + ATHLTHLocalization.choose(english: " base points", norwegian: " grunnpoeng")
    }
    static func key(_ id: UUID) -> String { id.uuidString.lowercased() }
    func handicap(for id: UUID) -> Int { handicapPercentages?[Self.key(id)] ?? 0 }
    func goal(for id: UUID) -> Double? { scoringGoals?[Self.key(id)] }
    func weight(for id: UUID) -> Int { exerciseWeights?[Self.key(id)] ?? 1 }
    /// Illustrative points only. The server remains authoritative for real results.
    /// "distance" means elapsed seconds over a fixed distance; "duration"
    /// means meters in a fixed time, and "time" means hold duration in seconds.
    static func previewPoints(mode: ATHLTHCompetitionScoringMode, metric: String,
                              values: [Double], handicaps: [Int],
                              basePoints: Int, weight: Int, goal: Double?) -> [Int]? {
        guard ["distance", "duration", "time", "repetitions", "kilograms", "volume", "ratio", "fastest_time"].contains(metric),
              !values.isEmpty, values.count == handicaps.count, values.count <= 21,
              values.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 100_000_000 }),
              handicaps.allSatisfy({ (0...30).contains($0) }),
              (1...10).contains(basePoints), (1...5).contains(weight) else { return nil }
        if mode.needsGoal {
            guard let goal, goal.isFinite, goal > 0, goal <= 100_000_000 else { return nil }
        }
        let lowerIsBetter = metric == "distance" || metric == "fastest_time"
        let adjusted = zip(values, handicaps).map { value, handicap in
            let factor = 1 + (lowerIsBetter ? -1.0 : 1.0) * Double(handicap) / 100
            return (value * factor * 1_000_000).rounded() / 1_000_000
        }
        let order = adjusted.map { value -> Double in
            if mode == .closest, let goal { return abs(value - goal) }
            return lowerIsBetter ? value : -value
        }
        return adjusted.indices.map { i in
            let rank = 1 + order.filter { $0 < order[i] }.count
            let multiplier: Int
            switch mode {
            case .ranking: multiplier = max(0, values.count - rank + 1)
            case .winner, .closest: multiplier = rank == 1 ? 1 : 0
            case .target:
                multiplier = goal.map { lowerIsBetter ? adjusted[i] <= $0 : adjusted[i] >= $0 } == true ? 1 : 0
            case .completion: multiplier = 1
            }
            return multiplier * basePoints * weight
        }
    }

    var discipline: ATHLTHCompetitionDiscipline = .workout
    // Absent in legacy events: only new exercise-scored events opt in.
    var exerciseScoringVersion: Int? = nil
    var duelMode: Bool? = nil
    var previousCompetitionID: UUID? = nil
    var seasonNumber: Int? = nil
    var competitionEndsAt: String? = nil
    var endDate: Date? { competitionEndsAt.flatMap { ISO8601DateFormatter().date(from: $0) } }
    var sprintMode: ATHLTHCompetitionSprintMode = .massStart
    var sprintTarget: ATHLTHCompetitionSprintTarget = .distance
    var routeID: UUID? = nil
    var routeName: String = ""
    /// Walk or run for the shared route. Nil keeps an older route as running.
    var routeActivity: ATHLTHTournamentActivity? = nil
    /// What the route is compared on. Nil means the route is only the course.
    var routeMeasure: ATHLTHCompetitionMeasure? = nil
    /// Time window for most completions and closest finish time.
    var routeDurationSeconds: Int? = nil
    /// Catalog template that scores fastest time over the route distance.
    var routeExerciseID: UUID? = nil
    var recordingDevice: ATHLTHCompetitionRecordingDevice = .any
    var targetDistanceMeters: Int = 100
    var targetDurationSeconds: Int = 60
    var lapCount: Int = 3
    /// A lap can be used without knowing its length. All athletes must run
    /// the same course. It does not imply a measured distance.
    var lapVerification: ATHLTHCompetitionLapVerification = .supervised
    var lapCourseName: String = ""
    var lapCourseLatitude: Double? = nil
    var lapCourseLongitude: Double? = nil
    var countdownSeconds: Int = 10
    var allowOptInLiveLocation: Bool = false
    /// Explicitly listed permitted equipment, e.g. shoes or gym apparatus.
    /// This does not substitute for device-source verification.
    var equipmentRules: String = ""

    init() {}

    private enum CodingKeys: String, CodingKey {
        case discipline, sprintMode, sprintTarget, routeID, routeName,
             routeActivity, routeMeasure, routeDurationSeconds, routeExerciseID,
             recordingDevice, targetDistanceMeters, targetDurationSeconds,
             lapCount, lapVerification, lapCourseName, lapCourseLatitude,
             lapCourseLongitude, countdownSeconds, allowOptInLiveLocation,
             equipmentRules, exerciseScoringVersion, duelMode, competitionEndsAt, previousCompetitionID, seasonNumber,
             scoringMode, pointsPerExercise, reviewHours, scoringGoals, exerciseWeights, handicapPercentages, measureDrafts,
             lobbyPaceInvitationMode, lobbyPaceOwnerSeconds, sharedWarmup, manualDistanceReview
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // An invalid optional recipe must not make an existing lobby unreadable.
        let warmup = try? c.decode(ATHLTHCompetitionWarmupPlan.self, forKey: .sharedWarmup)
        sharedWarmup = warmup.flatMap { $0.isValid ? $0 : nil }
        manualDistanceReview = try c.decodeIfPresent(Bool.self, forKey: .manualDistanceReview)
        measureDrafts = try c.decodeIfPresent([ATHLTHCompetitionMeasureDraft].self, forKey: .measureDrafts)
        lobbyPaceInvitationMode = try c.decodeIfPresent(String.self, forKey: .lobbyPaceInvitationMode)
        lobbyPaceOwnerSeconds = try c.decodeIfPresent(Double.self, forKey: .lobbyPaceOwnerSeconds)
        scoringMode = try c.decodeIfPresent(ATHLTHCompetitionScoringMode.self, forKey: .scoringMode)
        pointsPerExercise = try c.decodeIfPresent(Int.self, forKey: .pointsPerExercise)
        reviewHours = try c.decodeIfPresent(Int.self, forKey: .reviewHours)
        scoringGoals = try c.decodeIfPresent([String: Double].self, forKey: .scoringGoals)
        exerciseWeights = try c.decodeIfPresent([String: Int].self, forKey: .exerciseWeights)
        handicapPercentages = try c.decodeIfPresent([String: Int].self, forKey: .handicapPercentages)
        exerciseScoringVersion = try c.decodeIfPresent(Int.self, forKey: .exerciseScoringVersion)
        duelMode = try c.decodeIfPresent(Bool.self, forKey: .duelMode)
        previousCompetitionID = try c.decodeIfPresent(UUID.self, forKey: .previousCompetitionID)
        seasonNumber = try c.decodeIfPresent(Int.self, forKey: .seasonNumber)
        competitionEndsAt = try c.decodeIfPresent(String.self, forKey: .competitionEndsAt)
        discipline = try c.decodeIfPresent(ATHLTHCompetitionDiscipline.self,
                         forKey: .discipline) ?? .workout
        sprintMode = try c.decodeIfPresent(ATHLTHCompetitionSprintMode.self,
                         forKey: .sprintMode) ?? .massStart
        sprintTarget = try c.decodeIfPresent(ATHLTHCompetitionSprintTarget.self,
                         forKey: .sprintTarget) ?? .distance
        routeID = try c.decodeIfPresent(UUID.self, forKey: .routeID)
        routeName = try c.decodeIfPresent(String.self, forKey: .routeName) ?? ""
        routeActivity = try c.decodeIfPresent(ATHLTHTournamentActivity.self, forKey: .routeActivity)
        routeMeasure = try c.decodeIfPresent(ATHLTHCompetitionMeasure.self, forKey: .routeMeasure)
        routeDurationSeconds = try c.decodeIfPresent(Int.self, forKey: .routeDurationSeconds)
        routeExerciseID = try c.decodeIfPresent(UUID.self, forKey: .routeExerciseID)
        recordingDevice = try c.decodeIfPresent(
            ATHLTHCompetitionRecordingDevice.self,
            forKey: .recordingDevice) ?? .any
        targetDistanceMeters = try c.decodeIfPresent(Int.self,
                                 forKey: .targetDistanceMeters) ?? 100
        targetDurationSeconds = try c.decodeIfPresent(Int.self,
                                 forKey: .targetDurationSeconds) ?? 60
        lapCount = try c.decodeIfPresent(Int.self, forKey: .lapCount) ?? 3
        lapVerification = try c.decodeIfPresent(
            ATHLTHCompetitionLapVerification.self,
            forKey: .lapVerification) ?? .supervised
        lapCourseName = try c.decodeIfPresent(String.self,
                         forKey: .lapCourseName) ?? ""
        lapCourseLatitude = try c.decodeIfPresent(Double.self,
                              forKey: .lapCourseLatitude)
        lapCourseLongitude = try c.decodeIfPresent(Double.self,
                              forKey: .lapCourseLongitude)
        countdownSeconds = try c.decodeIfPresent(Int.self,
                             forKey: .countdownSeconds) ?? 10
        allowOptInLiveLocation = try c.decodeIfPresent(Bool.self,
                                 forKey: .allowOptInLiveLocation) ?? false
        equipmentRules = try c.decodeIfPresent(String.self,
                         forKey: .equipmentRules) ?? ""
    }

    /// Unsupported capture origins and synchronized formats can be saved
    /// as private drafts, but must never be published as working competitions.
    var isOperational: Bool {
        if !plannedMeasures.isEmpty { return false }
        if !recordingDevice.allowsResultSubmission { return false }
        if discipline == .sprint {
            return sprintMode == .massStart && sprintTarget != .route
        }
        if discipline == .laps && lapVerification == .gps { return false }
        return true
    }

    var isValid: Bool {
        guard sharedWarmup?.isValid ?? true,
              plannedMeasures.count <= 12,
              Set(plannedMeasures.map(\.id)).count == plannedMeasures.count,
              plannedMeasures.allSatisfy(\.isValid),
              (12...168).contains(reviewHours ?? 48),
              (1...10).contains(pointsPerExercise ?? 1),
              (scoringGoals ?? [:]).values.allSatisfy({ $0.isFinite && $0 > 0 && $0 <= 100_000_000 }),
              (exerciseWeights ?? [:]).values.allSatisfy({ (1...5).contains($0) }),
              (handicapPercentages ?? [:]).values.allSatisfy({ (0...30).contains($0) }),
              (100...100_000).contains(targetDistanceMeters),
              (10...86_400).contains(targetDurationSeconds),
              (1...500).contains(lapCount),
              (5...30).contains(countdownSeconds),
              lapCourseName.count <= 120,
              routeName.count <= 120,
              equipmentRules.count <= 350,
              (lapCourseLatitude == nil && lapCourseLongitude == nil) ||
              (lapCourseLatitude.map { (-90...90).contains($0) } == true &&
               lapCourseLongitude.map { (-180...180).contains($0) } == true)
        else { return false }
        if discipline == .sprint && sprintTarget == .route && routeID == nil {
            return false
        }
        if let routeMeasure {
            guard routeID != nil, ATHLTHCompetitionMeasure.route.contains(routeMeasure),
                  routeActivity == nil || routeActivity == .running || routeActivity == .walking
            else { return false }
            if routeMeasure.needsDuration {
                guard let routeDurationSeconds, (1...86_400).contains(routeDurationSeconds) else { return false }
            }
        }
        return discipline != .laps ||
            !lapCourseName.trimmingCharacters(in: .whitespaces).isEmpty
    }
}
