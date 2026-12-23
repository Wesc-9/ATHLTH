import Charts
import Combine
import Foundation
import SwiftUI

private func recoveryText(
    _ english: String,
    _ norwegian: String
) -> String {
    ATHLTHLocalization.choose(
        english: english,
        norwegian: norwegian
    )
}

private func recoveryMuscleName(
    _ value: String
) -> String {
    guard ATHLTHLocalization.isNorwegian else {
        return value
    }

    switch value {
    case "Chest": return "Bryst"
    case "Back": return "Rygg"
    case "Shoulders": return "Skuldre"
    case "Arms": return "Armer"
    case "Core": return "Kjerne"
    case "Glutes": return "Setemuskler"
    case "Quads": return "Forside lår"
    case "Hamstrings": return "Bakside lår"
    case "Calves": return "Legger"
    case "Lower Back": return "Nedre rygg"
    case "Adductors": return "Innsiden av lårene"
    case "Hip Flexors": return "Hoftebøyere"
    case "Shins": return "Leggframside"
    default: return value
    }
}

struct RecoveryTrendDay: Identifiable, Equatable {
    var id: Date { date }

    let date: Date
    let sleepDuration: TimeInterval?
    let hrvMilliseconds: Double?
    let restingHeartRate: Double?
    let respiratoryRate: Double?
    let trainingMinutes: Double
}

struct RecoveryMovementSession: Equatable, Hashable, Sendable {
    let endedAt: Date
    let runningMinutes: Double
    let walkingMinutes: Double
}

struct RecoveryTrainingLoadSummary: Equatable, Hashable, Sendable {
    let acuteMinutes: Double
    let chronicWeeklyAverageMinutes: Double?
    let strengthMinutes: Double
    let runningMinutes: Double
    let walkingMinutes: Double
    let otherMinutes: Double
    let latestStrengthAt: Date?
    let latestRunningAt: Date?
    let latestWalkingAt: Date?
    let muscleRunningMinutes: Double?
    let muscleWalkingMinutes: Double?
    let muscleLatestRunningAt: Date?
    let muscleLatestWalkingAt: Date?
    let muscleMovementSessions: [RecoveryMovementSession]?

    init(
        acuteMinutes: Double,
        chronicWeeklyAverageMinutes: Double?,
        strengthMinutes: Double = 0,
        runningMinutes: Double = 0,
        walkingMinutes: Double = 0,
        otherMinutes: Double = 0,
        latestStrengthAt: Date? = nil,
        latestRunningAt: Date? = nil,
        latestWalkingAt: Date? = nil,
        muscleRunningMinutes: Double? = nil,
        muscleWalkingMinutes: Double? = nil,
        muscleLatestRunningAt: Date? = nil,
        muscleLatestWalkingAt: Date? = nil,
        muscleMovementSessions: [RecoveryMovementSession]? = nil
    ) {
        self.acuteMinutes = acuteMinutes
        self.chronicWeeklyAverageMinutes = chronicWeeklyAverageMinutes
        self.strengthMinutes = strengthMinutes
        self.runningMinutes = runningMinutes
        self.walkingMinutes = walkingMinutes
        self.otherMinutes = otherMinutes
        self.latestStrengthAt = latestStrengthAt
        self.latestRunningAt = latestRunningAt
        self.latestWalkingAt = latestWalkingAt
        self.muscleRunningMinutes = muscleRunningMinutes
        self.muscleWalkingMinutes = muscleWalkingMinutes
        self.muscleLatestRunningAt = muscleLatestRunningAt
        self.muscleLatestWalkingAt = muscleLatestWalkingAt
        self.muscleMovementSessions = muscleMovementSessions
    }

    var ratio: Double? {
        guard let chronicWeeklyAverageMinutes,
              chronicWeeklyAverageMinutes > 0 else {
            return nil
        }

        return acuteMinutes / chronicWeeklyAverageMinutes
    }

    var movementMinutes: Double {
        runningMinutes + walkingMinutes
    }

    var hasStrengthRunOrWalk: Bool {
        strengthMinutes > 0 || runningMinutes > 0 || walkingMinutes > 0
    }

    var title: String {
        guard let ratio else {
            return recoveryText("Building load baseline", "Bygger belastningsgrunnlag")
        }

        switch ratio {
        case ..<0.75:
            return recoveryText("Below recent load", "Under nyere belastning")
        case 0.75...1.25:
            return recoveryText("Near recent load", "Nær nyere belastning")
        case 1.25...1.50:
            return recoveryText("Elevated load", "Forhøyet belastning")
        default:
            return recoveryText("High load", "Høy belastning")
        }
    }
}

struct RecoveryTrendSnapshot: Equatable {
    let days: [RecoveryTrendDay]
    let trainingLoad: RecoveryTrainingLoadSummary

    static let empty = RecoveryTrendSnapshot(
        days: [],
        trainingLoad: RecoveryTrainingLoadSummary(
            acuteMinutes: 0,
            chronicWeeklyAverageMinutes: nil
        )
    )
}

enum RecoverySorenessLevel: Int, Codable, CaseIterable, Identifiable {
    case none = 0
    case mild = 1
    case moderate = 2
    case high = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .none: return recoveryText("None", "Ingen")
        case .mild: return recoveryText("Mild", "Lett")
        case .moderate: return recoveryText("Moderate", "Moderat")
        case .high: return recoveryText("High", "Høy")
        }
    }

    var shortTitle: String {
        switch self {
        case .none: return recoveryText("Ready", "Klar")
        case .mild: return recoveryText("Mild", "Lett")
        case .moderate: return recoveryText("Sore", "Øm")
        case .high: return recoveryText("Very sore", "Svært øm")
        }
    }
}

struct RecoverySorenessEntry: Codable, Hashable {
    let date: Date
    var ratings: [String: RecoverySorenessLevel]
    var energy: Int?
    var stress: Int?
    var overallSoreness: Int?
    var motivation: Int?
    var sleepQuality: Int? = nil
    var feelsUnwell: Bool? = nil
    var updatedAt: Date? = nil
}

final class RecoverySorenessStore: ObservableObject {
    @Published private(set) var entries: [RecoverySorenessEntry]

    private let defaults: UserDefaults
    private static let legacyStorageKey = "recovery.soreness.entries"
    private static let ownerKey = "recovery.soreness.activeOwner"
    private var storageKey: String
    private let explicitlyScoped: Bool

    /// Never assign unowned legacy wellness data to a newly signed-in user.
    /// Keep the old file untouched until ownership can be verified.
    static func configureAccount(_ id: UUID?) {
        let defaults = UserDefaults.standard
        let previous = defaults.string(forKey: ownerKey)
        let next = id?.uuidString
        guard previous != next else { return }
        defaults.set(next, forKey: ownerKey)
        NotificationCenter.default.post(name: Notification.Name("athlth.dailyCheckInDidUpdate"), object: nil)
    }

    private static func key(defaults: UserDefaults, accountID: UUID? = nil) -> String {
        if let accountID { return legacyStorageKey + "." + accountID.uuidString }
        if defaults !== UserDefaults.standard { return legacyStorageKey }
        guard let owner = defaults.string(forKey: ownerKey), UUID(uuidString: owner) != nil else {
            return legacyStorageKey + ".unassigned"
        }
        return legacyStorageKey + "." + owner
    }

    static let muscleGroups = [
        "Chest",
        "Back",
        "Shoulders",
        "Arms",
        "Core",
        "Glutes",
        "Quads",
        "Hamstrings",
        "Calves",
        "Lower Back",
        "Adductors",
        "Hip Flexors",
        "Shins",
        "Feet"
    ]

    init(defaults: UserDefaults = .standard, accountID: UUID? = nil) {
        self.defaults = defaults
        self.explicitlyScoped = accountID != nil
        self.storageKey = Self.key(defaults: defaults, accountID: accountID)
        let storageKey = self.storageKey

        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(
                [RecoverySorenessEntry].self,
                from: data
           ) {
            entries = decoded
        } else {
            entries = []
        }

        // Reads must not cause repeated writes from SwiftUI views.
        entries = Self.cleaned(entries)
    }

    /// Refresh a shared daily check-in after another ATHLTH screen saves it.
    /// Reuses the existing local record instead of creating profile-specific
    /// duplicate measurements.
    func reloadFromStorage() {
        if !explicitlyScoped { storageKey = Self.key(defaults: defaults) }
        let stored = defaults.data(forKey: storageKey).flatMap {
            try? JSONDecoder().decode([RecoverySorenessEntry].self, from: $0)
        } ?? []
        let cleaned = Self.cleaned(stored)
        if cleaned != entries { entries = cleaned }
    }

    var todayEntry: RecoverySorenessEntry? {
        let calendar = Calendar.current
        let now = Date()
        return entries.first {
            $0.date <= now && calendar.isDate($0.date, inSameDayAs: now)
        }
    }

    var todayRatings: [String: RecoverySorenessLevel] {
        todayEntry?.ratings ?? [:]
    }

    var todayEnergy: Int? {
        todayEntry?.energy
    }

    var todayStress: Int? {
        todayEntry?.stress
    }

    var todayOverallSoreness: Int? {
        todayEntry?.overallSoreness
    }

    var todayMotivation: Int? {
        todayEntry?.motivation
    }

    var hasTodayCheckIn: Bool {
        todayEnergy != nil ||
        todayStress != nil ||
        todayOverallSoreness != nil ||
        todayMotivation != nil ||
        todayEntry?.sleepQuality != nil || todayEntry?.feelsUnwell != nil ||
        !todayRatings.isEmpty
    }

    var highestTodayLevel: RecoverySorenessLevel {
        todayRatings.values.max {
            $0.rawValue < $1.rawValue
        } ?? .none
    }

    func level(for muscleGroup: String) -> RecoverySorenessLevel {
        todayRatings[muscleGroup] ?? .none
    }

    /// Persist a whole check-in as one change. Individual field writes caused
    /// repeated JSON serialization, publishes and expensive Insights refreshes.
    /// Nil fields remain untouched so a partial check-in never resets prior data.
    func applyCheckIn(_ draft: RecoveryPartialCheckInDraft) {
        guard draft.hasAnswers else { return }
        updateTodayEntry { entry in
            if let energy = draft.energy {
                entry.energy = Self.normalizedCheckInValue(energy)
            }
            if let stress = draft.stress {
                entry.stress = Self.normalizedCheckInValue(stress)
            }
            if let soreness = draft.overallSoreness {
                entry.overallSoreness = Self.normalizedCheckInValue(soreness)
            }
            if let motivation = draft.motivation {
                entry.motivation = Self.normalizedCheckInValue(motivation)
            }
            if let sleep = draft.sleepQuality {
                entry.sleepQuality = Self.normalizedCheckInValue(sleep)
            }
            if let unwell = draft.feelsUnwell { entry.feelsUnwell = unwell }
            for (muscle, level) in draft.muscles {
                entry.ratings[muscle] = level
            }
        }
    }

    func setEnergy(_ value: Int) {
        updateTodayEntry {
            $0.energy = Self.normalizedCheckInValue(value)
        }
    }

    func setStress(_ value: Int) {
        updateTodayEntry {
            $0.stress = Self.normalizedCheckInValue(value)
        }
    }

    func setOverallSoreness(_ value: Int) {
        updateTodayEntry {
            $0.overallSoreness =
                Self.normalizedCheckInValue(value)
        }
    }

    func setMotivation(_ value: Int) {
        updateTodayEntry {
            $0.motivation = Self.normalizedCheckInValue(value)
        }
    }

    func set(
        _ level: RecoverySorenessLevel,
        for muscleGroup: String
    ) {
        updateTodayEntry {
            $0.ratings[muscleGroup] = level
        }
    }

    private func updateTodayEntry(
        _ update: (inout RecoverySorenessEntry) -> Void
    ) {
        // A stale sheet must not overwrite another signed-in account.
        guard explicitlyScoped || storageKey == Self.key(defaults: defaults) else {
            reloadFromStorage()
            return
        }
        reloadFromStorage()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())

        if let index = entries.firstIndex(
            where: {
                calendar.isDate(
                    $0.date,
                    inSameDayAs: today
                )
            }
        ) {
            update(&entries[index])
            entries[index].updatedAt = Date()
        } else {
            var entry = RecoverySorenessEntry(
                date: today,
                ratings: [:],
                energy: nil,
                stress: nil,
                overallSoreness: nil,
                motivation: nil
            )
            update(&entry)
            entry.updatedAt = Date()
            entries.insert(entry, at: 0)
        }

        trimAndPersistIfNeeded()
        // Make Train's visible recommendation react to a just-saved
        // Insights check-in without reloading the full training plan.
        NotificationCenter.default.post(
            name: Notification.Name("athlth.dailyCheckInDidUpdate"),
            object: nil
        )
    }

    private static func normalizedCheckInValue(
        _ value: Int
    ) -> Int {
        min(max(value, 1), 5)
    }

    private static func cleaned(_ entries: [RecoverySorenessEntry]) -> [RecoverySorenessEntry] {
        let now = Date()
        let cutoff = Calendar.current.date(byAdding: .day, value: -90, to: now)
            ?? now.addingTimeInterval(-7_776_000)
        return entries.filter { $0.date >= cutoff && $0.date <= now }
            .sorted { $0.date > $1.date }
    }

    private func trimAndPersistIfNeeded() {
        entries = Self.cleaned(entries)

        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: storageKey)
        }
    }
}

/// A dated estimate of remaining load, not a physiological measurement.
struct MuscleRecoveryDose: Equatable {
    let endedAt: Date
    let load: Double
    let recoveryHours: Double

    func remainingLoad(at now: Date) -> Double {
        let elapsed = max(now.timeIntervalSince(endedAt) / 3600, 0)
        return min(max(load, 0), 1) * max(1 - elapsed / max(recoveryHours, 1), 0)
    }
}

struct MuscleRecoveryStatus: Identifiable, Equatable {
    static let readyPercent = 80
    let recoveryDoses: [MuscleRecoveryDose]?
    let primaryExerciseNames: [String]
    let secondaryExerciseNames: [String]
    var id: String { muscleGroup }

    let muscleGroup: String
    let lastTrainedAt: Date?
    let completedSets: Int
    let strengthMinutes: Double
    let runningMinutes: Double
    let walkingMinutes: Double
    let estimatedRecoveryHours: Double
    let soreness: RecoverySorenessLevel
    let baselineWeeklyStrengthSets: Double?
    let baselineWeeklyStrengthMinutes: Double?
    let chronicWeeklyTrainingMinutes: Double?
    let acuteToChronicRatio: Double?

    init(
        muscleGroup: String,
        lastTrainedAt: Date?,
        completedSets: Int,
        strengthMinutes: Double = 0,
        runningMinutes: Double = 0,
        walkingMinutes: Double = 0,
        estimatedRecoveryHours: Double,
        soreness: RecoverySorenessLevel,
        baselineWeeklyStrengthSets: Double? = nil,
        baselineWeeklyStrengthMinutes: Double? = nil,
        chronicWeeklyTrainingMinutes: Double? = nil,
        acuteToChronicRatio: Double? = nil,
        recoveryDoses: [MuscleRecoveryDose]? = nil,
        primaryExerciseNames: [String] = [],
        secondaryExerciseNames: [String] = []
    ) {
        self.muscleGroup = muscleGroup
        self.lastTrainedAt = lastTrainedAt
        self.completedSets = completedSets
        self.strengthMinutes = strengthMinutes
        self.runningMinutes = runningMinutes
        self.walkingMinutes = walkingMinutes
        self.estimatedRecoveryHours = estimatedRecoveryHours
        self.soreness = soreness
        self.baselineWeeklyStrengthSets = baselineWeeklyStrengthSets
        self.baselineWeeklyStrengthMinutes = baselineWeeklyStrengthMinutes
        self.chronicWeeklyTrainingMinutes = chronicWeeklyTrainingMinutes
        self.acuteToChronicRatio = acuteToChronicRatio
        self.recoveryDoses = recoveryDoses
        self.primaryExerciseNames = primaryExerciseNames
        self.secondaryExerciseNames = secondaryExerciseNames
    }

    var progress: Double {
        guard let lastTrainedAt else {
            return soreness == .none ? 1 : 0.45
        }

        let hours = max(
            Date().timeIntervalSince(lastTrainedAt) / 3_600,
            0
        )

        return min(
            max(hours / max(estimatedRecoveryHours, 1), 0),
            1
        )
    }

    var trainingMinutes: Double {
        strengthMinutes + runningMinutes + walkingMinutes
    }

    /// A minute-weighted load score with a deliberate low-load dead zone.
    /// Short or easy sessions should stay neutral instead of looking alarming.
    var loadScore: Double {
        let learnedStrengthSetCapacity =
            max(
                (baselineWeeklyStrengthSets ?? 0) * 1.6,
                10
            )
        let strengthSetLoad =
            completedSets > 1
                ? min(
                    Double(completedSets - 1) /
                        learnedStrengthSetCapacity,
                    1
                )
                : 0

        let learnedStrengthMinuteCapacity =
            max(
                (baselineWeeklyStrengthMinutes ?? 0) * 1.5,
                75
            )
        let strengthMinuteDose =
            max(strengthMinutes - 6, 0)
        let strengthMinuteLoad =
            min(
                strengthMinuteDose /
                    learnedStrengthMinuteCapacity,
                1
            )
        let strengthLoad =
            min(
                strengthMinuteLoad * 0.62 +
                strengthSetLoad * 0.38,
                1
            )

        let movementMinutes =
            runningMinutes +
            walkingMinutes
        let learnedMovementCapacity =
            max(
                (chronicWeeklyTrainingMinutes ?? 0) *
                    0.75,
                180
            )
        let movementDose =
            max(movementMinutes - 12, 0)
        let movementLoad =
            min(
                movementDose /
                    learnedMovementCapacity,
                1
            )

        var combined =
            1 -
            (
                (1 - strengthLoad) *
                (1 - movementLoad)
            )

        // Tiny sessions should register as activity without creating a
        // "high load" visual state.
        if trainingMinutes < 10 &&
            completedSets <= 1 &&
            soreness == .none {
            combined *= 0.20
        }

        let spikeMultiplier: Double
        if combined >= 0.35 &&
            trainingMinutes >= 30 {
            switch acuteToChronicRatio {
            case let ratio? where ratio > 1.50:
                spikeMultiplier = 1.18
            case let ratio? where ratio > 1.25:
                spikeMultiplier = 1.10
            case let ratio? where ratio > 1.00:
                spikeMultiplier = 1.04
            default:
                spikeMultiplier = 1
            }
        } else {
            spikeMultiplier = 1
        }

        return min(
            max(
                combined * spikeMultiplier,
                0
            ),
            1
        )
    }

    /// Current load fades as the recovery window progresses. Manual soreness
    /// can still keep an area elevated, but normal low-volume training stays
    /// green or neutral.
    var currentLoadScore: Double {
        currentLoadScore(at: Date())
    }

    func currentLoadScore(at now: Date) -> Double {
        var score: Double
        if let recoveryDoses {
            // New workouts never reset older workouts' clocks.
            score = 1 - recoveryDoses.reduce(1.0) {
                $0 * (1 - $1.remainingLoad(at: now))
            }
        } else {
            let remaining = lastTrainedAt.map {
                max(1 - max(now.timeIntervalSince($0) / 3600, 0) / max(estimatedRecoveryHours, 1), 0)
            } ?? 0
            score = loadScore * remaining
        }

        let sorenessFloor: Double
        switch soreness {
        case .none:
            sorenessFloor = 0
        case .mild:
            sorenessFloor = 0.24
        case .moderate:
            sorenessFloor = 0.52
        case .high:
            sorenessFloor = 0.84
        }

        score = max(
            score,
            sorenessFloor
        )

        return min(
            max(score, 0),
            1
        )
    }

    var readinessScore: Double { readinessScore(at: Date()) }

    func readinessScore(at now: Date) -> Double {
        min(max(1 - currentLoadScore(at: now), 0), 1)
    }

    /// Earliest time the existing dose model crosses a threshold.
    /// Nil means the current evidence (including soreness) prevents an estimate.
    func estimatedTimeToRecovery(percent: Int, now: Date = Date()) -> TimeInterval? {
        guard (0...100).contains(percent) else { return nil }
        let target = Double(percent) / 100
        if readinessScore(at: now) >= target { return 0 }
        let end = recoveryDoses?.map {
            $0.endedAt.addingTimeInterval(max($0.recoveryHours, 1) * 3600)
        }.max() ?? lastTrainedAt?.addingTimeInterval(max(estimatedRecoveryHours, 1) * 3600) ?? now
        var high = max(end.timeIntervalSince(now), 0)
        guard high.isFinite, high > 0,
              readinessScore(at: now.addingTimeInterval(high)) >= target else { return nil }
        var low = 0.0
        while high - low > 60 {
            let mid = (low + high) / 2
            if readinessScore(at: now.addingTimeInterval(mid)) >= target { high = mid }
            else { low = mid }
        }
        return high
    }

    var loadTitle: String {
        switch currentLoadScore {
        case 0.84...:
            return recoveryText("Needs rest", "Trenger pause")
        case 0.65..<0.84:
            return recoveryText("High", "Høy")
        case 0.44..<0.65:
            return recoveryText("Moderate", "Moderat")
        case 0.20..<0.44:
            return recoveryText("Light", "Lett")
        default:
            return recoveryText("Ready", "Klar")
        }
    }

    var sourceSummary: String {
        var sources: [String] = []

        if completedSets > 0 || strengthMinutes >= 1 {
            let minutes =
                Int(strengthMinutes.rounded())
            if minutes > 0 {
                sources.append(
                    recoveryText(
                        "Strength · \(minutes) min",
                        "Styrke · \(minutes) min"
                    )
                )
            } else {
                sources.append(
                    recoveryText(
                        "Strength · \(completedSets) sets",
                        "Styrke · \(completedSets) sett"
                    )
                )
            }
        }
        if runningMinutes >= 1 {
            let minutes =
                Int(runningMinutes.rounded())
            sources.append(
                recoveryText(
                    "Run · \(minutes) min",
                    "Løp · \(minutes) min"
                )
            )
        }
        if walkingMinutes >= 1 {
            let minutes =
                Int(walkingMinutes.rounded())
            sources.append(
                recoveryText(
                    "Walk · \(minutes) min",
                    "Gange · \(minutes) min"
                )
            )
        }

        return sources.isEmpty ? recoveryText("Check-in", "Innsjekk") : sources.joined(separator: " + ")
    }

    var statusTitle: String {
        if soreness == .high {
            return recoveryText("Very sore", "Svært øm")
        }

        if soreness == .moderate {
            return recoveryText("Sore", "Øm")
        }

        switch currentLoadScore {
        case 0.84...:
            return recoveryText(
                "Short break suggested",
                "Liten pause anbefales"
            )
        case 0.65..<0.84:
            return recoveryText("High load", "Høy belastning")
        case 0.44..<0.65:
            return recoveryText(
                "Moderate load",
                "Moderat belastning"
            )
        case 0.20..<0.44:
            return recoveryText("Light load", "Lett belastning")
        default:
            return soreness == .mild
                ? recoveryText("Mild soreness", "Lett ømhet")
                : recoveryText("Ready", "Klar")
        }
    }

}

enum MuscleRecoveryEngine {
    static let historyDays = 14
    static let baselineDays = 42

    /// Bounded heuristic from actual reported effort, not planned effort.
    /// Missing and invalid values are neutral.
    static func effortMultiplier(rpe: Double?, rir: Double?) -> Double {
        let effort: Double
        if let rpe, rpe.isFinite, (1...10).contains(rpe) { effort = rpe }
        else if let rir, rir.isFinite, (0...10).contains(rir) { effort = max(1, 10 - rir) }
        else { return 1 }
        return min(max(1 + (effort - 7) * 0.06, 0.75), 1.18)
    }

    /// Use only explicitly recorded treadmill grade; no guessed incline.
    static func inclineMultiplier(percent: Double?) -> Double {
        guard let percent, percent.isFinite, (0...30).contains(percent) else { return 1 }
        return 1 + min(percent, 15) * 0.015
    }

    /// Match explicit recording identities only. Two separate workouts can
    /// start within minutes of each other. Empty, future or interrupted logs
    /// must not consume an identity or inflate recent training frequency.
    static func recordedStrength(_ history: [StrengthWorkoutLog], since: Date, now: Date) -> [StrengthWorkoutLog] {
        var seen = Set<UUID>()
        return history.filter { log in
            guard let end = log.endedAt, end >= since, end <= now,
                  end > log.startedAt, log.startedAt.timeIntervalSinceReferenceDate.isFinite,
                  log.exercises.contains(where: { $0.sets.contains(where: { $0.countsTowardTrainingLoad }) })
            else { return false }
            let ids: [UUID] = [Optional(log.id), log.watchSessionID, log.healthMetrics.healthKitWorkoutUUID].compactMap { $0 }
            guard seen.isDisjoint(with: ids) else { return false }
            seen.formUnion(ids)
            return true
        }
    }

    static func statuses(
        history: [StrengthWorkoutLog],
        soreness: RecoverySorenessStore,
        activityLoad: RecoveryTrainingLoadSummary = RecoveryTrendSnapshot.empty.trainingLoad
    ) -> [MuscleRecoveryStatus] {
        statuses(
            history: history,
            sorenessRatings: soreness.todayRatings,
            activityLoad: activityLoad
        )
    }

    static func statuses(
        history: [StrengthWorkoutLog],
        sorenessRatings: [String: RecoverySorenessLevel],
        activityLoad: RecoveryTrainingLoadSummary = RecoveryTrendSnapshot.empty.trainingLoad
    ) -> [MuscleRecoveryStatus] {
        let now = Date()
        let cutoff = now.addingTimeInterval(-Double(historyDays) * 86_400)
        let baselineStart =
            now.addingTimeInterval(-Double(baselineDays) * 86_400)

        struct StrengthContribution {
            let group: String
            let completedSets: Int
            let minutes: Double
            let exerciseName: String
            let effort: Double
        }

        func contributions(
            for workout: StrengthWorkoutLog
        ) -> [StrengthContribution] {
            let exerciseLoads =
                workout.exercises.compactMap {
                    exercise
                    -> (
                        primary: [String],
                        secondary: [String],
                        sets: Int,
                        name: String,
                        effort: Double
                    )? in
                    let recordedSets = exercise.sets.filter(\.countsTowardTrainingLoad)
                    let completedSets = recordedSets.count
                    guard completedSets > 0 else {
                        return nil
                    }

                    let groups =
                        resolvedMuscleGroups(for: exercise)

                    // Do not guess missing primary anatomy from secondary
                    // labels. Unmapped work still participates in the time
                    // denominator, so it cannot inflate other muscle groups.
                    let secondary = groups.isEmpty ? [] : Array(Set(
                        (exercise.exercise.secondaryMuscles ?? []).compactMap(normalizedMuscleGroup)
                    ).subtracting(groups)).sorted()

                    let effort = recordedSets.reduce(0.0) { total, set in
                        total + effortMultiplier(rpe: set.rpe, rir: set.rir) *
                            inclineMultiplier(percent: set.completedTreadmillInclinePercent)
                    } / Double(completedSets)
                    return (groups, secondary, completedSets, exercise.exercise.name, min(effort, 1.35))
                }

            let totalSets =
                exerciseLoads.reduce(0) {
                    $0 + $1.sets
                }

            guard totalSets > 0 else {
                return []
            }

            let recordedSeconds = workout.recordedSessionDuration
            let workoutMinutes = recordedSeconds.isFinite ? max(recordedSeconds, 0) / 60 : 0

            var result:
                [StrengthContribution] = []

            for load in exerciseLoads {
                let exerciseMinutes =
                    workoutMinutes *
                    Double(load.sets) /
                    Double(totalSets)
                guard !load.primary.isEmpty else { continue }
                // Conservative allocation heuristic, not measured activation:
                // secondary groups get half the time weight of a primary
                // group. The allocated minutes never exceed exerciseMinutes.
                // Secondary work never becomes additional completed sets.
                let totalWeight = Double(load.primary.count) + 0.5 * Double(load.secondary.count)
                let minutesPerPrimary = exerciseMinutes / totalWeight
                for group in load.primary {
                    result.append(StrengthContribution(
                        group: group, completedSets: load.sets, minutes: minutesPerPrimary,
                        exerciseName: load.name, effort: load.effort))
                }
                for group in load.secondary {
                    result.append(StrengthContribution(
                        group: group, completedSets: 0, minutes: minutesPerPrimary * 0.5,
                        exerciseName: load.name, effort: load.effort))
                }
            }

            return result
        }

        var baselineSetTotals:
            [String: Int] = [:]
        var baselineMinuteTotals:
            [String: Double] = [:]

        let recorded = recordedStrength(history, since: baselineStart, now: now)
        for workout in recorded where (workout.endedAt ?? workout.startedAt) < cutoff {
            for contribution in
                contributions(for: workout) {
                baselineSetTotals[
                    contribution.group,
                    default: 0
                ] += contribution.completedSets
                baselineMinuteTotals[
                    contribution.group,
                    default: 0
                ] += contribution.minutes
            }
        }

        let baselineWeeklyStrengthSets =
            baselineSetTotals
                .mapValues {
                    Double($0) / 4
                }
        let baselineWeeklyStrengthMinutes =
            baselineMinuteTotals
                .mapValues {
                    $0 / 4
                }

        struct Accumulator {
            var lastTrainedAt: Date?
            var completedSets = 0
            var strengthMinutes: Double = 0
            var runningMinutes: Double = 0
            var walkingMinutes: Double = 0
            var doses: [MuscleRecoveryDose] = []
            var primaryExercises: Set<String> = []
            var secondaryExercises: Set<String> = []
        }

        func dose(group: String, date: Date, sets: Int = 0,
                  strength: Double = 0, run: Double = 0, walk: Double = 0,
                  effort: Double = 1) -> MuscleRecoveryDose {
            let strengthHours: Double
            switch max(strength, Double(sets) * 3.5) {
            case 0: strengthHours = 0
            case ..<10: strengthHours = 8
            case ..<30: strengthHours = 18
            case ..<60: strengthHours = 30
            case ..<90: strengthHours = 42
            default: strengthHours = 54
            }
            let movementHours: Double
            switch run + walk * 0.5 {
            case 0: movementHours = 0
            case ..<15: movementHours = 8
            case ..<35: movementHours = 16
            case ..<75: movementHours = 28
            case ..<140: movementHours = 40
            default: movementHours = 52
            }
            let hours = max(max(strengthHours, movementHours) * effort, 1)
            let estimate = MuscleRecoveryStatus(
                muscleGroup: group, lastTrainedAt: date, completedSets: sets,
                strengthMinutes: strength, runningMinutes: run, walkingMinutes: walk * 0.5,
                estimatedRecoveryHours: hours, soreness: .none,
                baselineWeeklyStrengthSets: baselineWeeklyStrengthSets[group],
                baselineWeeklyStrengthMinutes: baselineWeeklyStrengthMinutes[group],
                chronicWeeklyTrainingMinutes: activityLoad.chronicWeeklyAverageMinutes,
                acuteToChronicRatio: activityLoad.ratio
            )
            return MuscleRecoveryDose(endedAt: date, load: min(estimate.loadScore * effort, 1), recoveryHours: hours)
        }

        var values: [String: Accumulator] = [:]

        for workout in recorded where (workout.endedAt ?? workout.startedAt) >= cutoff {
            let workoutDate =
                workout.endedAt ??
                workout.startedAt

            let grouped = Dictionary(grouping: contributions(for: workout), by: \.group)
            for (group, contributions) in grouped {
                let sets = contributions.reduce(0) { $0 + $1.completedSets }
                let minutes = contributions.reduce(0.0) { $0 + $1.minutes }
                var item = values[group] ?? Accumulator()
                item.completedSets += sets
                item.strengthMinutes += minutes
                let effort = minutes > 0
                    ? contributions.reduce(0.0) { $0 + $1.minutes * $1.effort } / minutes
                    : contributions.reduce(0.0) { $0 + $1.effort } / Double(contributions.count)
                item.doses.append(dose(group: group, date: workoutDate, sets: sets,
                                       strength: minutes, effort: effort))
                for contribution in contributions {
                    if contribution.completedSets > 0 { item.primaryExercises.insert(contribution.exerciseName) }
                    else { item.secondaryExercises.insert(contribution.exerciseName) }
                }
                if item.lastTrainedAt.map({ workoutDate > $0 }) ?? true {
                    item.lastTrainedAt = workoutDate
                }
                values[group] = item
            }
        }

        func addMovement(
            group: String,
            runningMinutes: Double = 0,
            walkingMinutes: Double = 0,
            date: Date?
        ) {
            guard runningMinutes > 0 ||
                    walkingMinutes > 0
            else {
                return
            }

            var item =
                values[group] ??
                Accumulator()
            item.runningMinutes +=
                runningMinutes
            item.walkingMinutes +=
                walkingMinutes

            if let date, date <= now, date >= cutoff {
                item.doses.append(dose(group: group, date: date, run: runningMinutes, walk: walkingMinutes))
                if item.lastTrainedAt.map({ date > $0 }) ?? true {
                    item.lastTrainedAt = date
                }
            }
            values[group] = item
        }

        // HealthKit workouts are independently dated. Legacy aggregate inputs
        // retain separate clocks for running and walking when dates exist.
        let movementSessions: [RecoveryMovementSession]
        if let sessions = activityLoad.muscleMovementSessions {
            movementSessions = sessions
        } else {
            var fallback: [RecoveryMovementSession] = []
            if let date = activityLoad.muscleLatestRunningAt ?? activityLoad.latestRunningAt {
                fallback.append(RecoveryMovementSession(
                    endedAt: date, runningMinutes: activityLoad.muscleRunningMinutes ?? activityLoad.runningMinutes,
                    walkingMinutes: 0))
            }
            if let date = activityLoad.muscleLatestWalkingAt ?? activityLoad.latestWalkingAt {
                fallback.append(RecoveryMovementSession(
                    endedAt: date, runningMinutes: 0,
                    walkingMinutes: activityLoad.muscleWalkingMinutes ?? activityLoad.walkingMinutes))
            }
            movementSessions = fallback
        }
        for session in movementSessions where session.endedAt >= cutoff && session.endedAt <= now {
            let run = session.runningMinutes.isFinite ? max(session.runningMinutes, 0) : 0
            let walk = session.walkingMinutes.isFinite ? max(session.walkingMinutes, 0) : 0
            for (group, runWeight, walkWeight) in [
                ("Quads", 1.0, 0.48), ("Calves", 1.0, 0.58),
                ("Hamstrings", 0.82, 0.28), ("Glutes", 0.88, 0.42),
                ("Core", 0.34, 0.16)
            ] {
                addMovement(group: group, runningMinutes: run * runWeight,
                            walkingMinutes: walk * walkWeight, date: session.endedAt)
            }
        }

        let allGroups =
            Set(values.keys)
                .union(
                    sorenessRatings.filter { $0.value != .none }.keys
                )

        return allGroups
            .map { group in
                let item =
                    values[group] ??
                    Accumulator()
                let sorenessLevel =
                    sorenessRatings[group] ?? .none

                let baseRecoveryHours = item.doses.map(\.recoveryHours).max() ?? (sorenessLevel == .none ? 0 : 12)

                let sorenessAdjustment:
                    Double
                switch sorenessLevel {
                case .none:
                    sorenessAdjustment = 0
                case .mild:
                    sorenessAdjustment = 6
                case .moderate:
                    sorenessAdjustment = 12
                case .high:
                    sorenessAdjustment = 24
                }

                return MuscleRecoveryStatus(
                    muscleGroup: group,
                    lastTrainedAt:
                        item.lastTrainedAt,
                    completedSets:
                        item.completedSets,
                    strengthMinutes:
                        item.strengthMinutes,
                    runningMinutes:
                        item.runningMinutes,
                    walkingMinutes:
                        item.walkingMinutes,
                    estimatedRecoveryHours:
                        max(
                            baseRecoveryHours +
                                sorenessAdjustment,
                            1
                        ),
                    soreness:
                        sorenessLevel,
                    baselineWeeklyStrengthSets:
                        baselineWeeklyStrengthSets[
                            group
                        ],
                    baselineWeeklyStrengthMinutes:
                        baselineWeeklyStrengthMinutes[
                            group
                        ],
                    chronicWeeklyTrainingMinutes:
                        activityLoad
                            .chronicWeeklyAverageMinutes,
                    acuteToChronicRatio:
                        activityLoad.ratio,
                    recoveryDoses: item.doses,
                    primaryExerciseNames: item.primaryExercises.sorted(),
                    secondaryExerciseNames: item.secondaryExercises.sorted()
                )
            }
            .sorted { lhs, rhs in
                if lhs.currentLoadScore !=
                    rhs.currentLoadScore {
                    return lhs.currentLoadScore >
                        rhs.currentLoadScore
                }

                if lhs.soreness.rawValue !=
                    rhs.soreness.rawValue {
                    return lhs.soreness.rawValue >
                        rhs.soreness.rawValue
                }

                return lhs.readinessScore <
                    rhs.readinessScore
            }
    }

    static func unmappedExerciseNames(
        history: [StrengthWorkoutLog],
        days: Int = MuscleRecoveryEngine.historyDays
    ) -> [String] {
        let cutoff =
            Date().addingTimeInterval(
                -Double(max(days, 1)) *
                    86_400
            )

        var names = Set<String>()

        for workout in recordedStrength(history, since: cutoff, now: Date()) {
            for exercise in workout.exercises {
                let completedSets =
                    exercise.sets
                        .filter(\.countsTowardTrainingLoad)
                        .count

                guard completedSets > 0 else {
                    continue
                }

                let mapped = !resolvedMuscleGroups(
                    for: exercise
                ).isEmpty

                if !mapped {
                    names.insert(
                        exercise.exercise.name
                    )
                }
            }
        }

        return names.sorted {
            $0.localizedCaseInsensitiveCompare(
                $1
            ) == .orderedAscending
        }
    }

    private static func maxDate(
        _ lhs: Date?,
        _ rhs: Date?
    ) -> Date? {
        switch (lhs, rhs) {
        case let (lhs?, rhs?):
            return max(lhs, rhs)
        case let (lhs?, nil):
            return lhs
        case let (nil, rhs?):
            return rhs
        case (nil, nil):
            return nil
        }
    }

    // Single resolver for the recovery engine and the missing-mapping
    // warning. Exact canonical anatomy avoids fragile substring matches
    // (for example lateral_deltoid must never become Back, abductors Core).
    static func normalizedMuscleGroup(_ raw: String) -> String? {
        let value = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        switch value {
        case "chest", "pectoralis major", "pectoralis minor", "pecs":
            return "Chest"
        case "back", "latissimus dorsi", "lats", "trapezius",
             "rhomboids", "upper back", "middle back", "teres major":
            return "Back"
        case "lower back", "erector spinae", "spinal erectors",
             "quadratus lumborum":
            return "Lower Back"
        case "shoulders", "shoulder", "anterior deltoid",
             "lateral deltoid", "posterior deltoid", "deltoids",
             "supraspinatus":
            return "Shoulders"
        case "arms", "biceps", "triceps", "forearms", "biceps brachii",
             "triceps brachii", "brachialis", "brachioradialis",
             "forearm flexors", "forearm extensors", "grip":
            return "Arms"
        case "core", "waist", "abs", "abdominals", "rectus abdominis",
             "transverse abdominis", "transversus abdominis",
             "obliques", "serratus anterior":
            return "Core"
        case "glutes", "gluteus maximus", "gluteus medius",
             "gluteus minimus", "abductors", "outer hip":
            return "Glutes"
        case "adductors", "inner thigh", "groin":
            return "Adductors"
        case "hip flexors", "iliopsoas", "psoas", "iliacus":
            return "Hip Flexors"
        case "quads", "quadriceps", "upper legs":
            return "Quads"
        case "hamstrings", "hamstring":
            return "Hamstrings"
        case "calves", "calf", "gastrocnemius", "soleus":
            return "Calves"
        case "shins", "tibialis anterior", "tibialis":
            return "Shins"
        default:
            return nil
        }
    }

    private static func resolvedMuscleGroups(
        for exercise: StrengthExerciseLog
    ) -> [String] {
        let primary = Set(
            exercise.exercise.primaryMuscles.compactMap(normalizedMuscleGroup)
        )
        if !primary.isEmpty { return primary.sorted() }

        // A few historical workout snapshots lack muscle metadata. Known
        // names can be recovered without modifying the saved workout log.
        let name = exercise.exercise.name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "-", with: " ")
        if ["back extension", "machine back extension", "rygghev"].contains(name) {
            return ["Lower Back"]
        }

        let regions = StrengthMuscleResolver.fallbackRegions(
            forExerciseName: name
        )
        return Array(Set(regions.compactMap { region -> String? in
            switch region {
            case .chest: return "Chest"
            case .frontDelts, .sideDelts, .rearDelts: return "Shoulders"
            case .biceps, .triceps, .forearms: return "Arms"
            case .traps, .lats, .upperBack: return "Back"
            case .lowerBack: return "Lower Back"
            case .abs, .obliques, .serratus: return "Core"
            case .glutes, .outerHip: return "Glutes"
            case .innerThigh: return "Adductors"
            case .hipFlexors: return "Hip Flexors"
            case .quads: return "Quads"
            case .hamstrings: return "Hamstrings"
            case .calves: return "Calves"
            case .shins: return "Shins"
            }
        })).sorted()
    }

}

struct RecoveryToolStep: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let seconds: Int
}

/// A true partial entry: all fields start nil, even if an earlier check-in
/// exists. Only explicitly chosen answers are written on Save. Untouched
/// answers in a previous check-in are preserved, not reset to neutral values.
struct RecoveryPartialCheckInDraft {
    var energy: Int?
    var stress: Int?
    var overallSoreness: Int?
    var motivation: Int?
    var sleepQuality: Int?
    var feelsUnwell: Bool?
    var muscles: [String: RecoverySorenessLevel] = [:]

    var hasAnswers: Bool {
        energy != nil || stress != nil || overallSoreness != nil ||
            motivation != nil || sleepQuality != nil || feelsUnwell != nil || !muscles.isEmpty
    }

    func apply(to store: RecoverySorenessStore) {
        store.applyCheckIn(self)
    }
}

/// Fewer choices in the daily form, backed by the original detailed
/// canonical muscle keys so old check-ins and recovery calculations still work.
/// A chosen level intentionally applies to the whole named region.
enum RecoveryCheckInMuscleRegion: String, CaseIterable, Identifiable {
    case chest, back, shoulders, arms, core, hips, thighs, lowerLegs

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chest: return recoveryText("Chest", "Bryst")
        case .back: return recoveryText("Back", "Rygg")
        case .shoulders: return recoveryText("Shoulders", "Skuldre")
        case .arms: return recoveryText("Arms", "Armer")
        case .core: return recoveryText("Core", "Mage og kjerne")
        case .hips: return recoveryText("Hips and glutes", "Hofter og sete")
        case .thighs: return recoveryText("Thighs", "Lår")
        case .lowerLegs: return recoveryText("Lower legs", "Legger")
        }
    }

    var muscleKeys: [String] {
        switch self {
        case .chest: return ["Chest"]
        case .back: return ["Back", "Lower Back"]
        case .shoulders: return ["Shoulders"]
        case .arms: return ["Arms"]
        case .core: return ["Core"]
        case .hips: return ["Glutes", "Hip Flexors"]
        case .thighs: return ["Quads", "Hamstrings", "Adductors"]
        case .lowerLegs: return ["Calves", "Shins"]
        }
    }

    func level(in ratings: [String: RecoverySorenessLevel]) -> RecoverySorenessLevel? {
        let values = muscleKeys.compactMap { ratings[$0] }
        guard !values.isEmpty else { return nil }
        // Historical detailed readings can differ; do not invent a consensus.
        return values.allSatisfy { $0 == values[0] } ? values[0] : nil
    }

    func set(
        _ value: RecoverySorenessLevel?,
        in ratings: inout [String: RecoverySorenessLevel]
    ) {
        for key in muscleKeys {
            if let value {
                ratings[key] = value
            } else {
                ratings.removeValue(forKey: key)
            }
        }
    }
}

struct RecoverySorenessLogView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var notifications: ATHLTHNotificationStore
    @ObservedObject var store: RecoverySorenessStore

    @State private var draft = RecoveryPartialCheckInDraft()
    @State private var draftOwner: UUID?
    @State private var showMuscleDetail = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(recoveryText(
                            "How are you feeling today?",
                            "Hvordan føler du deg i dag?"
                        ))
                        .font(.system(size: 23, weight: .semibold, design: .serif))
                        .foregroundStyle(ATHLTHPlanDesign.ink)

                        Text(recoveryText(
                            "Answer what matters today. All answers are optional.",
                            "Svar på det som er relevant i dag. Alt er valgfritt."
                        ))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                    .padding(.horizontal, 2)

                    ATHLTHPlanSurface(ghost: false, density: .compact) {
                        VStack(alignment: .leading, spacing: 13) {
                            ratingRow(
                                title: recoveryText("Energy", "Energi"),
                                hint: recoveryText("Low → high", "Lav → høy"),
                                symbol: "bolt.fill",
                                value: draft.energy
                            ) { draft.energy = $0 }

                            Divider().opacity(0.45)

                            ratingRow(
                                title: recoveryText("Stress", "Stress"),
                                hint: recoveryText("Low → high", "Lav → høy"),
                                symbol: "waveform.path.ecg",
                                value: draft.stress
                            ) { draft.stress = $0 }

                            Divider().opacity(0.45)

                            ratingRow(
                                title: recoveryText("Overall soreness", "Generell ømhet"),
                                hint: recoveryText("None → high", "Ingen → høy"),
                                symbol: "figure.cooldown",
                                value: draft.overallSoreness
                            ) { draft.overallSoreness = $0 }

                            Divider().opacity(0.45)

                            ratingRow(
                                title: recoveryText("Motivation", "Motivasjon"),
                                hint: recoveryText("Low → high", "Lav → høy"),
                                symbol: "flame.fill",
                                value: draft.motivation
                            ) { draft.motivation = $0 }

                            Divider().opacity(0.45)
                            ratingRow(
                                title: recoveryText("Sleep quality", "Opplevd søvnkvalitet"),
                                hint: recoveryText("Poor → good", "Dårlig → god"),
                                symbol: "moon.stars",
                                value: draft.sleepQuality
                            ) { draft.sleepQuality = $0 }
                            Divider().opacity(0.45)
                            Text(recoveryText("Feeling ill today?", "Føler du deg syk i dag?"))
                                .font(.subheadline.weight(.semibold))
                            HStack {
                                ForEach([false, true], id: \.self) { answer in
                                    Button {
                                        draft.feelsUnwell = draft.feelsUnwell == answer ? nil : answer
                                    } label: {
                                        Text(answer ? recoveryText("Yes", "Ja") : recoveryText("No", "Nei"))
                                            .font(.subheadline.weight(.semibold))
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                            .background(draft.feelsUnwell == answer ? ATHLTHPlanDesign.accentInk.opacity(0.16) : Color.clear,
                                                        in: RoundedRectangle(cornerRadius: 12))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(draft.feelsUnwell == answer ? .isSelected : [])
                                }
                            }
                        }
                    }

                    ATHLTHPlanSurface(ghost: false, density: .compact) {
                        VStack(alignment: .leading, spacing: 12) {
                            Button {
                                // No full-form expansion animation while the
                                // user is interacting with a heavy Insights tab.
                                showMuscleDetail.toggle()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "figure.strengthtraining.traditional")
                                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(recoveryText(
                                            "Sore muscles or feet?",
                                            "Støl i muskler eller føtter?"
                                        ))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(ATHLTHPlanDesign.ink)

                                        Text(recoveryText(
                                            "Optional · 8 areas and feet",
                                            "Valgfritt · 8 områder og føtter"
                                        ))
                                        .font(.caption2)
                                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                    }
                                    Spacer()
                                    Image(systemName: showMuscleDetail ? "chevron.up" : "chevron.down")
                                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint(recoveryText(
                                "Show or hide muscle and foot ratings",
                                "Vis eller skjul vurdering av muskler og føtter"
                            ))

                            if showMuscleDetail {
                                LazyVStack(alignment: .leading, spacing: 12) {
                                    Text(recoveryText(
                                        "A selected rating applies to the entire area. Leave unaffected areas unanswered.",
                                        "Vurderingen gjelder hele området. La andre områder stå ubesvart."
                                    ))
                                    .font(.caption2)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)

                                    ForEach(RecoveryCheckInMuscleRegion.allCases) { region in
                                        sorenessRow(
                                            title: region.title,
                                            selected: region.level(in: draft.muscles)
                                        ) { level in
                                            region.set(level, in: &draft.muscles)
                                        }
                                    }

                                    sorenessRow(
                                        title: recoveryText("Feet", "Føtter"),
                                        selected: draft.muscles["Feet"]
                                    ) { level in
                                        if let level {
                                            draft.muscles["Feet"] = level
                                        } else {
                                            draft.muscles.removeValue(forKey: "Feet")
                                        }
                                    }

                                    Text(recoveryText(
                                        "Foot soreness helps suggest lower-impact running alternatives.",
                                        "Ømme føtter kan gi forslag til mer skånsom løpetrening."
                                    ))
                                    .font(.caption2)
                                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                }
                            }
                        }
                    }

                    Label(recoveryText(
                        "Your answers personalize local training advice. Nothing changes automatically. The measured recovery score remains separate.",
                        "Svarene tilpasser lokale treningsråd. Ingenting endres automatisk. Målt restitusjonsscore holdes separat."
                    ), systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(17)
            }
            .background(ATHLTHPlanDesign.canvas.ignoresSafeArea())
            .navigationTitle(recoveryText("Daily check-in", "Daglig innsjekk"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(recoveryText("Cancel", "Avbryt")) { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    guard session.signedIn, draftOwner == session.profile.userID else { return }
                    let scoped = RecoverySorenessStore(accountID: session.profile.userID)
                    draft.apply(to: scoped)
                    store.reloadFromStorage()
                    notifications.reconcileDailyCheckIn(
                        enabled: settings.dailyCheckInRemindersEnabled,
                        accountID: session.profile.userID,
                        completed: true
                    )
                    dismiss()
                } label: {
                    Label(recoveryText("Save check-in", "Lagre innsjekk"),
                          systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 51)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .background(
                    draft.hasAnswers
                        ? ATHLTHPlanDesign.accentInk
                        : ATHLTHPlanDesign.secondaryInk.opacity(0.40),
                    in: RoundedRectangle(cornerRadius: 17))
                .disabled(!draft.hasAnswers)
                .padding(.horizontal, 17)
                .padding(.top, 10)
                .padding(.bottom, 9)
                .background(ATHLTHPlanDesign.canvas)
            }
            .onAppear {
                draft = RecoveryPartialCheckInDraft()
                draftOwner = session.signedIn ? session.profile.userID : nil
                showMuscleDetail = false
            }
            .onChange(of: session.profile.userID) { _, _ in dismiss() }
            .onChange(of: session.signedIn) { _, signedIn in if !signedIn { dismiss() } }
        }
    }

    private func sorenessRow(
        title: String,
        selected: RecoverySorenessLevel?,
        onSelect: @escaping (RecoverySorenessLevel?) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)

            HStack(spacing: 6) {
                ForEach(RecoverySorenessLevel.allCases) { level in
                    Button {
                        onSelect(selected == level ? nil : level)
                    } label: {
                        Text(level.title)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                            .foregroundStyle(
                                selected == level ? .white : ATHLTHPlanDesign.ink
                            )
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(
                                selected == level
                                    ? ATHLTHPlanDesign.accentInk
                                    : ATHLTHPlanDesign.selectedSurface,
                                in: RoundedRectangle(cornerRadius: 11)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title), \(level.title)")
                    .accessibilityAddTraits(selected == level ? [.isSelected] : [])
                }
            }
        }
    }

    private func ratingRow(
        title: String, hint: String, symbol: String,
        value: Int?, onSelect: @escaping (Int?) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                Spacer(minLength: 3)
                Text(hint)
                    .font(.caption2)
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }

            HStack(spacing: 7) {
                ForEach(1...5, id: \.self) { score in
                    Button {
                        onSelect(value == score ? nil : score)
                    } label: {
                        Text("\(score)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(value == score ? .white : ATHLTHPlanDesign.ink)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(
                                value == score
                                    ? ATHLTHPlanDesign.accentInk
                                    : ATHLTHPlanDesign.selectedSurface,
                                in: RoundedRectangle(cornerRadius: 12)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(
                                        value == score ? Color.clear : ATHLTHPlanDesign.outline,
                                        lineWidth: 0.7
                                    )
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ATHLTHLocalization.choose(english: "\(title), \(score) of 5", norwegian: "\(title), \(score) av 5"))
                    .accessibilityAddTraits(value == score ? [.isSelected] : [])
                }
            }
        }
    }
}
