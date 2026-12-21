import Foundation

/// Personal, account-scoped training background. Never published in the
/// public profile or sent to Coach without a separate per-request decision.
struct ATHLTHTrainingProfile: Codable, Equatable {
    var trainingNotes: String = ""
    var coachPreferences: ATHLTHCoachPreferences? = nil
    var coachFormMemoryEnabled: Bool? = nil
    var coachConversationMemoryEnabled: Bool? = nil

    var remembersCoachForms: Bool { coachFormMemoryEnabled != false }
    var remembersCoachConversations: Bool { coachConversationMemoryEnabled != false }
    var activeCoachPreferences: ATHLTHCoachPreferences? {
        remembersCoachForms ? coachPreferences : nil
    }

    // Explicit exercise exclusions are training constraints, not automatic defaults.
    mutating func clearCoachFormChoices() {
        let exclusions = coachPreferences?.excludedIDs ?? []
        if exclusions.isEmpty {
            coachPreferences = nil
        } else {
            var retained = ATHLTHCoachPreferences()
            retained.excludedExerciseIDs = exclusions
            coachPreferences = retained
        }
    }
    // Historical free-text stays readable after migrating to structured restrictions.
    var injuryAndLimitations: String = ""
    // Optional so existing saved profiles decode without a migration or data loss.
    var injuryRestrictions: [ATHLTHInjuryRestriction]? = nil
    var measurements: [ATHLTHBodyMeasurement] = []

    var coachLimitationsSummary: String {
        let structured = (injuryRestrictions ?? [])
            .map(\.coachInstruction)
            .joined(separator: "\n")
        let previous = injuryAndLimitations.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return [structured, previous].filter { !$0.isEmpty }.joined(separator: "\n")
    }
    var updatedAt: Date = .now

    static func load(userID: UUID) -> Self {
        AccountLocalStorage.read(
            Self.self, name: "personalTrainingProfile", userID: userID
        ) ?? .init()
    }

    func save(userID: UUID) {
        let prior = AccountLocalStorage.read(
            Self.self, name: "personalTrainingProfile", userID: userID
        )
        AccountLocalStorage.write(
            self, name: "personalTrainingProfile", userID: userID
        )
        // Only user-entered measurement changes trigger private cloud sync.
        // Training notes, injuries and other private profile fields stay local.
        if prior?.measurements != measurements {
            NotificationCenter.default.post(
                name: Notification.Name("athlth.privateMeasurementsDidChange"),
                object: nil,
                userInfo: ["accountID": userID]
            )
        }
    }

    mutating func record(
        metric: ATHLTHBodyMetric, value: Double, at date: Date
    ) -> Bool {
        guard metric.range.contains(value), value.isFinite else { return false }
        let calendar = Calendar.current
        // One reading per metric per local calendar day. Editing never
        // destroys another metric's history.
        if let index = measurements.firstIndex(where: {
            $0.metric == metric && calendar.isDate($0.date, inSameDayAs: date)
        }) {
            measurements[index].value = value
            measurements[index].date = date
            measurements[index].lastSavedAt = .now
        } else {
            measurements.append(.init(metric: metric, value: value, date: date, lastSavedAt: .now))
        }
        updatedAt = .now
        return true
    }

    func readings(for metric: ATHLTHBodyMetric) -> [ATHLTHBodyMeasurement] {
        measurements.filter { $0.metric == metric }
            .sorted { $0.date < $1.date }
    }

    func latest(_ metric: ATHLTHBodyMetric) -> ATHLTHBodyMeasurement? {
        // Only the newest value is needed here, not a sorted history.
        measurements.reduce(nil as ATHLTHBodyMeasurement?) { newest, reading in
            guard reading.metric == metric else { return newest }
            guard let newest, newest.date > reading.date else { return reading }
            return newest
        }
    }

    /// All metric tiles are derived in one pass instead of filtering and
    /// sorting the entire history independently for each displayed metric.
    func latestByMetric() -> [ATHLTHBodyMetric: ATHLTHBodyMeasurement] {
        var latest: [ATHLTHBodyMetric: ATHLTHBodyMeasurement] = [:]
        for reading in measurements {
            if let previous = latest[reading.metric], previous.date > reading.date {
                continue
            }
            latest[reading.metric] = reading
        }
        return latest
    }
}

enum ATHLTHBodyMetric: String, Codable, CaseIterable, Identifiable, Hashable {
    case weight
    case waist
    case hips
    case chest
    case upperArm
    case thigh
    case calf
    case neck

    var id: String { rawValue }
    var unit: String { self == .weight ? "kg" : "cm" }
    var range: ClosedRange<Double> {
        self == .weight ? 15...500 : 5...300
    }
    var name: String {
        let no = ATHLTHLocalization.isNorwegian
        switch self {
        case .weight: return no ? "Vekt" : "Body weight"
        case .waist: return no ? "Midje" : "Waist"
        case .hips: return no ? "Hofte" : "Hips"
        case .chest: return no ? "Bryst" : "Chest"
        case .upperArm: return no ? "Overarm" : "Upper arm"
        case .thigh: return no ? "Lår" : "Thigh"
        case .calf: return no ? "Legg" : "Calf"
        case .neck: return no ? "Hals" : "Neck"
        }
    }
}

struct ATHLTHBodyMeasurement: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var metric: ATHLTHBodyMetric
    var value: Double
    var date: Date
    var lastSavedAt: Date? = nil
}

/// Bounded chart-only projection. The full dated history remains intact.
/// Each chronological bucket keeps its minimum and maximum, so a small chart
/// cannot hide an extreme measurement merely because it falls between samples.
enum ATHLTHBodyMeasurementChartProjection {
    static func sample(_ readings: [ATHLTHBodyMeasurement], limit: Int = 200) -> [ATHLTHBodyMeasurement] {
        guard limit > 0, !readings.isEmpty else { return [] }
        guard readings.count > limit else { return readings }
        guard limit > 1 else { return Array(readings.suffix(1)) }
        let first = readings[0], last = readings[readings.count - 1]
        guard limit > 3 else { return [first, last] }
        let interiorCount = readings.count - 2
        let bucketCount = min(interiorCount, (limit - 2) / 2)
        var result = [first]
        result.reserveCapacity(limit)
        for bucket in 0..<bucketCount {
            let lower = 1 + interiorCount * bucket / bucketCount
            let upper = 1 + interiorCount * (bucket + 1) / bucketCount
            guard lower < upper else { continue }
            var low = lower, high = lower
            for index in lower..<upper {
                if readings[index].value < readings[low].value { low = index }
                if readings[index].value > readings[high].value { high = index }
            }
            result.append(readings[min(low, high)])
            if low != high { result.append(readings[max(low, high)]) }
        }
        result.append(last)
        return result
    }
}
