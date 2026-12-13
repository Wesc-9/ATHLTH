import SwiftUI
import Charts

struct ATHLTHInsightsDailyCheckInCard: View {
    @ObservedObject var store: RecoverySorenessStore
    let onCheckIn: () -> Void

    private var lastFortnight: [RecoverySorenessEntry] {
        let cutoff = Calendar.current.date(
            byAdding: .day, value: -13, to: Calendar.current.startOfDay(for: Date())
        ) ?? Date()
        return store.entries
            .filter { $0.date >= cutoff && $0.date <= Date() && $0.energy != nil }
            .sorted { $0.date < $1.date }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "face.smiling")
                    .foregroundStyle(ATHLTHInsightsStyle.accent)
                Text(ATHLTHLocalization.choose(
                    english: "How you've been feeling", norwegian: "Hvordan du har hatt det"))
                    .font(.system(size: 19, weight: .semibold, design: .serif))
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                Spacer(minLength: 0)
                Button(action: onCheckIn) {
                    Text(store.hasTodayCheckIn
                        ? ATHLTHLocalization.choose(english: "Update", norwegian: "Oppdater")
                        : ATHLTHLocalization.choose(english: "Check in", norwegian: "Registrer"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ATHLTHInsightsStyle.accent)
                }
            }
            if let today = store.todayEnergy {
                Text(ATHLTHLocalization.choose(
                    english: "Today's energy", norwegian: "Dagens energi") + ": \(today)/5")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
            }
            if lastFortnight.count > 1 {
                Chart(lastFortnight, id: \.date) { entry in
                    if let energy = entry.energy {
                        LineMark(
                            x: .value("Day", entry.date, unit: .day),
                            y: .value("Energy", energy)
                        )
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(ATHLTHInsightsStyle.accent)
                        PointMark(
                            x: .value("Day", entry.date, unit: .day),
                            y: .value("Energy", energy)
                        )
                        .foregroundStyle(ATHLTHInsightsStyle.accent)
                    }
                }
                .chartYScale(domain: 1...5)
                .frame(height: 116)
                Text(ATHLTHLocalization.choose(
                    english: "Your own energy ratings over the last 14 days",
                    norwegian: "Egenrapportert energi de siste 14 dagene"))
                    .font(.caption2)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
            } else {
                Text(ATHLTHLocalization.choose(
                    english: "Your trend appears after multiple daily check-ins.",
                    norwegian: "Din personlige trend vises etter flere daglige innsjekker."))
                    .font(.caption)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
            }
        }
        .padding(17)
        .athlthInsightsSurface()
    }
}
