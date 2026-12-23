import Foundation
import SwiftUI

/// A Ghost Race is an ordinary run with one extra fact: how it ended.
/// The post keeps kind "running", so totals, records and challenges count it.
struct ATHLTHGhostFeedResult: Codable, Hashable {
    let outcome: ATHLTHSoloGhostComparison.Outcome
    let gapSeconds: Int

    private static let prefix = "ghost_race"

    init(outcome: ATHLTHSoloGhostComparison.Outcome, gapSeconds: Int) {
        self.outcome = outcome
        self.gapSeconds = min(max(abs(gapSeconds), 0), 86_400)
    }

    init(_ result: ATHLTHSoloGhostComparison.Result) {
        let seconds = result.timeGapSeconds.isFinite ? min(abs(result.timeGapSeconds), 86_400) : 0
        self.init(outcome: result.outcome, gapSeconds: Int(seconds.rounded()))
    }

    /// A route or an earlier GPS workout as opponent.
    init(_ result: GhostRaceResult) {
        guard result.completedRoute, let gap = result.signedTimeSeconds, gap.isFinite else {
            self.init(outcome: .incomplete, gapSeconds: 0)
            return
        }
        self.init(outcome: abs(gap) < 0.5 ? .tied : gap > 0 ? .ahead : .behind,
                  gapSeconds: Int(min(abs(gap), 86_400).rounded()))
    }

    /// Stored in the existing activity_subtype field; older app versions
    /// ignore the value and show a normal run.
    var metadataValue: String { "\(Self.prefix).\(outcome.rawValue).\(gapSeconds)" }

    init?(metadata: [String: String]?) {
        guard ["running", "run"].contains(metadata?["kind"]?.lowercased() ?? ""),
              let parts = metadata?["activity_subtype"]?.split(separator: "."),
              parts.count == 3, parts[0] == Self.prefix,
              let outcome = ATHLTHSoloGhostComparison.Outcome(rawValue: String(parts[1])),
              let seconds = Int(parts[2]), (0...86_400).contains(seconds) else { return nil }
        self.init(outcome: outcome, gapSeconds: seconds)
    }

    /// Used when the athlete has not given the workout a name.
    var title: String {
        switch outcome {
        case .ahead: return ATHLTHLocalization.choose(english: "Beat the ghost", norwegian: "Slo ghosten")
        case .behind: return ATHLTHLocalization.choose(english: "The ghost won", norwegian: "Ghosten vant")
        case .tied: return ATHLTHLocalization.choose(english: "Tied with the ghost", norwegian: "Uavgjort mot ghosten")
        case .incomplete: return "Ghost Race"
        }
    }

    /// Nil for an unfinished race. The run is still shown.
    var gapText: String? {
        switch outcome {
        case .ahead: return ATHLTHLocalization.choose(english: "\(gapSeconds) sec ahead", norwegian: "\(gapSeconds) sek foran")
        case .behind: return ATHLTHLocalization.choose(english: "\(gapSeconds) sec behind", norwegian: "\(gapSeconds) sek bak")
        case .tied: return ATHLTHLocalization.choose(english: "Tie", norwegian: "Uavgjort")
        case .incomplete: return nil
        }
    }
}

/// Results against routes and GPS workouts, which have no other saved record.
enum ATHLTHGhostFeedResultStore {
    private static let name = "ghostRouteResults"

    static func save(_ result: ATHLTHGhostFeedResult, workoutID: UUID, userID: UUID,
                     defaults: UserDefaults = .standard) {
        var values = AccountLocalStorage.read([String: ATHLTHGhostFeedResult].self, name: name,
                                              userID: userID, defaults: defaults) ?? [:]
        guard values[workoutID.uuidString] != result else { return }
        values[workoutID.uuidString] = result
        AccountLocalStorage.write(values, name: name, userID: userID, defaults: defaults)
    }

    static func result(workoutID: UUID, userID: UUID, defaults: UserDefaults = .standard) -> ATHLTHGhostFeedResult? {
        if let saved = AccountLocalStorage.read([String: ATHLTHGhostFeedResult].self, name: name,
                                                userID: userID, defaults: defaults)?[workoutID.uuidString] {
            return saved
        }
        return ATHLTHRunningPerformanceHistory.soloGhostResult(userID: userID, workoutID: workoutID)
            .map { ATHLTHGhostFeedResult($0) }
    }
}

/// Full reports for route and GPS races. Digital pacers keep theirs with the run.
enum ATHLTHGhostRaceReportStore {
    private struct Entry: Codable {
        let workoutID: UUID
        let savedAt: Date
        let report: ATHLTHGhostRaceReport
    }
    private static let name = "ghostRouteReports"

    static func save(_ report: ATHLTHGhostRaceReport, workoutID: UUID, userID: UUID,
                     defaults: UserDefaults = .standard) {
        var entries = AccountLocalStorage.read([Entry].self, name: name, userID: userID, defaults: defaults) ?? []
        guard entries.first(where: { $0.workoutID == workoutID })?.report != report else { return }
        // Keep the original date if a report is saved again.
        let savedAt = entries.first(where: { $0.workoutID == workoutID })?.savedAt ?? Date()
        entries.removeAll { $0.workoutID == workoutID }
        entries.insert(Entry(workoutID: workoutID, savedAt: savedAt, report: report), at: 0)
        AccountLocalStorage.write(Array(entries.prefix(100)), name: name, userID: userID, defaults: defaults)
    }

    static func entries(userID: UUID, defaults: UserDefaults = .standard) -> [ATHLTHGhostRaceEntry] {
        (AccountLocalStorage.read([Entry].self, name: name, userID: userID, defaults: defaults) ?? []).map {
            ATHLTHGhostRaceEntry(
                id: $0.workoutID, date: $0.savedAt,
                result: ATHLTHGhostFeedResult(outcome: $0.report.outcome, gapSeconds: Int(abs($0.report.gapSeconds).rounded())),
                report: $0.report)
        }
    }

    static func report(workoutID: UUID, userID: UUID, defaults: UserDefaults = .standard) -> ATHLTHGhostRaceReport? {
        AccountLocalStorage.read([Entry].self, name: name, userID: userID, defaults: defaults)?
            .first { $0.workoutID == workoutID }?.report
            ?? ATHLTHRunningPerformanceHistory.soloGhostResult(userID: userID, workoutID: workoutID)?.report
    }
}

/// Feed artwork. Top aligned so both runners stay visible in a wide card.
struct ATHLTHGhostFeedPhoto: View {
    let height: CGFloat

    var body: some View {
        GeometryReader { geometry in
            Image("GhostRaceHero")
                .resizable()
                .scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                .clipped()
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
