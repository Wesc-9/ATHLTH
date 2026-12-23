import Foundation

/// Recent full-search terms, kept only on this device and separately for
/// each signed-in account.
enum ATHLTHRecentSearchStore {
    static let limit = 6

    private static func key(for userID: UUID) -> String {
        "athlth.search.recent.v1.\(userID.uuidString)"
    }

    static func load(for userID: UUID?, defaults: UserDefaults = .standard) -> [String] {
        guard let userID else { return [] }
        return Array((defaults.stringArray(forKey: key(for: userID)) ?? []).prefix(limit))
    }

    static func save(_ searches: [String], for userID: UUID?, defaults: UserDefaults = .standard) {
        guard let userID else { return }
        if searches.isEmpty {
            defaults.removeObject(forKey: key(for: userID))
        } else {
            defaults.set(Array(searches.prefix(limit)), forKey: key(for: userID))
        }
    }

    /// Newest first, without case-only duplicates or one-letter fragments.
    static func adding(_ raw: String, to searches: [String]) -> [String] {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count >= 2 else { return searches }
        let rest = searches.filter { $0.caseInsensitiveCompare(value) != .orderedSame }
        return Array(([value] + rest).prefix(limit))
    }
}
