import Foundation

/// Explicit sample timestamps. A calculated readiness value is not a new
/// HealthKit measurement. Never give the AI a stronger freshness claim than
/// its underlying sources support.
struct ATHLTHCoachHealthEvidence: Codable, Hashable {
    let capturedAt: String
    let sleepEndedAt: String?
    let hrvSampledAt: String?
    let restingPulseSampledAt: String?

    static func valid(_ measurementAt: Date?, now: Date = Date(),
                      maxAgeHours: TimeInterval) -> Bool {
        guard let measurementAt, maxAgeHours.isFinite, maxAgeHours >= 0,
              maxAgeHours <= Double.greatestFiniteMagnitude / 3600 else { return false }
        let seconds = now.timeIntervalSince(measurementAt)
        // Match readiness and plan-advisor freshness: a future timestamp
        // cannot establish that a measurement has actually been taken.
        return seconds.isFinite && seconds >= 0 && seconds <= maxAgeHours * 3600
    }

    static func iso(_ date: Date?) -> String? {
        date.map { ISO8601DateFormatter().string(from: $0) }
    }
}
