import Charts
import SwiftUI

/// Development over time for races over the same distance.
struct ATHLTHGhostProgressCard: View {
    struct Race: Identifiable {
        let id: UUID
        let date: Date
        let report: ATHLTHGhostRaceReport
    }

    let races: [Race]
    @State private var selected: Double?

    /// Only finished races over a chosen distance can be compared fairly.
    static func races(from entries: [ATHLTHGhostRaceEntry]) -> [Race] {
        entries.compactMap { item in
            guard let report = item.report, report.outcome != .incomplete,
                  report.targetMeters != nil else { return nil }
            return Race(id: item.id, date: item.date, report: report)
        }
        .sorted { $0.date < $1.date }
    }

    /// Distances with at least two races, most used first.
    static func distances(in races: [Race]) -> [Double] {
        var counts: [Double: Int] = [:]
        for race in races {
            let meters: Double = race.report.targetMeters ?? 0
            counts[meters, default: 0] += 1
        }
        let repeated: [Double] = counts.keys.filter { (counts[$0] ?? 0) >= 2 }
        return repeated.sorted { (left: Double, right: Double) -> Bool in
            let leftCount = counts[left] ?? 0
            let rightCount = counts[right] ?? 0
            if leftCount != rightCount { return leftCount > rightCount }
            return left < right
        }
    }

    private func selectedDistance(in distances: [Double]) -> Double? {
        if let selected, distances.contains(selected) { return selected }
        return distances.first
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        let distances = Self.distances(in: races)
        if let distance = selectedDistance(in: distances) {
            let shown = races.filter { $0.report.targetMeters == distance }
            ATHLTHUnifiedCard {
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        Text(name(distance)).font(.headline)
                        Spacer()
                        if distances.count > 1 {
                            Picker(tr("Distance", "Distanse"), selection: Binding(get: { distance }, set: { selected = $0 })) {
                                ForEach(distances, id: \.self) { Text(name($0)).tag($0) }
                            }
                            .pickerStyle(.menu).labelsHidden().tint(ATHLTHTrainDesign.ink)
                        }
                    }
                    chart(shown)
                    summary(shown)
                }
            }
            .foregroundStyle(ATHLTHTheme.primaryText)
        }
    }

    private func chart(_ shown: [Race]) -> some View {
        Chart(shown) { race in
            marks(race)
        }
        .chartYScale(domain: .automatic(includesZero: false, reversed: true))
        .chartYAxisLabel(tr("minutes, faster is higher", "minutter, raskere er høyere"))
        .frame(height: 160)
        .accessibilityLabel(tr("Your time in each race", "Tiden din i hvert løp"))
        .accessibilityValue(change(shown) ?? "")
    }

    // Plain values and small builders keep the compiler's type checking short.
    @ChartContentBuilder
    private func marks(_ race: Race) -> some ChartContent {
        let runnerMinutes: Double = race.report.runnerSeconds / 60
        let ghostMinutes: Double = race.report.ghostSeconds / 60
        runnerLine(date: race.date, minutes: runnerMinutes)
        runnerPoint(date: race.date, minutes: runnerMinutes)
        ghostLine(date: race.date, minutes: ghostMinutes)
    }

    private func runnerLine(date: Date, minutes: Double) -> some ChartContent {
        LineMark(x: .value("Date", date), y: .value("Time", minutes), series: .value("Runner", "you"))
            .foregroundStyle(ATHLTHTrainDesign.bronze)
            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
    }

    private func runnerPoint(date: Date, minutes: Double) -> some ChartContent {
        PointMark(x: .value("Date", date), y: .value("Time", minutes))
            .foregroundStyle(ATHLTHTrainDesign.bronze)
    }

    private func ghostLine(date: Date, minutes: Double) -> some ChartContent {
        LineMark(x: .value("Date", date), y: .value("Time", minutes), series: .value("Runner", "ghost"))
            .foregroundStyle(ATHLTHTheme.mutedText.opacity(0.7))
            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
    }

    private func summary(_ shown: [Race]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 14) {
                Label(tr("You", "Du"), systemImage: "circle.fill").foregroundStyle(ATHLTHTrainDesign.bronze)
                Label("Ghost", systemImage: "line.diagonal").foregroundStyle(ATHLTHTheme.mutedText)
            }
            .font(.caption.weight(.semibold))
            if let text = change(shown) {
                Text(text).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            }
            if let best = shown.map({ $0.report.runnerSeconds }).min() {
                line(tr("Best time", "Beste tid"), ATHLTHGhostDuelState.clock(best))
            }
            line(tr("Races", "Løp"), "\(shown.count)")
            line(tr("Beat the ghost", "Slo ghosten"), "\(wins(shown))")
        }
    }

    private func wins(_ shown: [Race]) -> Int {
        shown.filter { $0.report.outcome == .ahead }.count
    }

    private func change(_ shown: [Race]) -> String? {
        guard shown.count >= 2, let first = shown.first, let last = shown.last else { return nil }
        let seconds = Int((first.report.runnerSeconds - last.report.runnerSeconds).rounded())
        let since = first.date.formatted(date: .abbreviated, time: .omitted)
        if seconds == 0 { return tr("Same time as on \(since).", "Samme tid som \(since).") }
        let time = ATHLTHGhostDuelState.clock(Double(abs(seconds)))
        return seconds > 0 ? tr("\(time) faster than on \(since).", "\(time) raskere enn \(since).")
            : tr("\(time) slower than on \(since).", "\(time) tregere enn \(since).")
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(ATHLTHTheme.mutedText)
            Spacer()
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private func name(_ meters: Double) -> String {
        if let preset = ATHLTHSoloGhostPacePolicy.presets.first(where: { $0.meters == meters }) { return preset.title }
        return ATHLTHGhostRaceInsights.distance(meters)
    }
}
