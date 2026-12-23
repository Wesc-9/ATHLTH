import Foundation

/// One finished Ghost Race of any kind: digital pacer, route or GPS workout.
struct ATHLTHGhostRaceEntry: Identifiable {
    let id: UUID
    let date: Date
    let result: ATHLTHGhostFeedResult
    let report: ATHLTHGhostRaceReport?

    /// Newest first. A run is listed once even if both stores know it.
    static func load(userID: UUID, defaults: UserDefaults = .standard) -> [Self] {
        let solo = ATHLTHRunningPerformanceHistory.load(userID: userID).compactMap { item -> Self? in
            guard let result = item.soloGhostResult else { return nil }
            return Self(id: item.id, date: item.completedAt, result: ATHLTHGhostFeedResult(result), report: result.report)
        }
        let known = Set(solo.map(\.id))
        let routes = ATHLTHGhostRaceReportStore.entries(userID: userID, defaults: defaults)
            .filter { !known.contains($0.id) }
        return (solo + routes).sorted { $0.date > $1.date }
    }
}
