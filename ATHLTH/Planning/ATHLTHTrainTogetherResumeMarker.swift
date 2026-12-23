import Foundation

/// iOS can end ATHLTH while it is in the background. This marker remembers
/// that a Train Together workout was being built, so the next launch returns
/// to it. It is cleared as soon as the same app process becomes active again.
enum ATHLTHTrainTogetherResumeMarker {
    private struct Marker: Codable {
        let partnerID: UUID
        let savedAt: Date
    }

    private static let maximumAge: TimeInterval = 12 * 60 * 60

    private static func key(_ userID: UUID) -> String {
        "athlth.trainTogether.resume.v1.\(userID.uuidString)"
    }

    static func save(partnerID: UUID, userID: UUID, now: Date = Date(), defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(Marker(partnerID: partnerID, savedAt: now)) else { return }
        defaults.set(data, forKey: key(userID))
    }

    static func clear(userID: UUID, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(userID))
    }

    /// Reads the marker once. A second launch must not reopen the workout.
    static func take(userID: UUID, now: Date = Date(), defaults: UserDefaults = .standard) -> UUID? {
        guard let data = defaults.data(forKey: key(userID)) else { return nil }
        clear(userID: userID, defaults: defaults)
        guard let marker = try? JSONDecoder().decode(Marker.self, from: data),
              now.timeIntervalSince(marker.savedAt) < maximumAge,
              now.timeIntervalSince(marker.savedAt) > -60 else { return nil }
        return marker.partnerID
    }
}
