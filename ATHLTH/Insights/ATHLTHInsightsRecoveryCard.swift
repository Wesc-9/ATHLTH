import SwiftUI

/// Sleep, HRV and resting heart rate for the last seven days in one card.
struct ATHLTHInsightsRecoveryCard: View {
    enum Metric: String, CaseIterable, Identifiable {
        case sleep, hrv, restingHeartRate
        var id: String { rawValue }

        var title: String {
            switch self {
            case .sleep: return ATHLTHLocalization.choose(english: "Sleep", norwegian: "Søvn")
            case .hrv: return "HRV"
            case .restingHeartRate: return ATHLTHLocalization.choose(english: "Resting HR", norwegian: "Hvilepuls")
            }
        }

        func value(_ day: RecoveryTrendDay) -> Double? {
            let raw: Double?
            switch self {
            case .sleep: raw = day.sleepDuration
            case .hrv: raw = day.hrvMilliseconds
            case .restingHeartRate: raw = day.restingHeartRate
            }
            return raw.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        }

        func text(_ value: Double) -> String {
            switch self {
            case .sleep: return ATHLTHMetricText.compactDuration(minutes: Int((value / 60).rounded()))
            case .hrv: return "\(Int(value.rounded())) ms"
            case .restingHeartRate: return "\(Int(value.rounded()))"
            }
        }
    }

    struct Reading: Equatable {
        let week: [Double?]
        let average: Double?
        /// Average of the earlier days, once seven of them have data.
        let normal: Double?

        static func make(_ metric: Metric, days: [RecoveryTrendDay]) -> Self {
            let sorted = days.sorted { $0.date < $1.date }
            let recent = sorted.suffix(7).map(metric.value)
            let earlier = sorted.dropLast(7).compactMap(metric.value)
            func mean(_ values: [Double]) -> Double? {
                values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
            }
            return Self(week: recent, average: mean(recent.compactMap { $0 }),
                        normal: earlier.count >= 7 ? mean(earlier) : nil)
        }
    }

    let days: [RecoveryTrendDay]
    @State private var selected: Metric = .sleep
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        let readings = Dictionary(uniqueKeysWithValues: Metric.allCases.map { ($0, Reading.make($0, days: days)) })
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Label(tr("Sleep and recovery", "Søvn og restitusjon"), systemImage: "moon.stars.fill")
                    .font(.system(.title3, design: .serif).weight(.medium))
                Spacer(minLength: 4)
                Text(tr("7 days", "7 dager")).font(.caption).foregroundStyle(ATHLTHInsightsStyle.muted)
            }
            if readings.values.allSatisfy({ $0.average == nil }) {
                Text(tr("No measurements from the last seven days.", "Ingen målinger fra de siste sju dagene."))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHInsightsStyle.muted)
            } else {
                layout {
                    ForEach(Metric.allCases) { metric in
                        if let reading = readings[metric] { metricButton(metric, reading: reading) }
                    }
                }
                if let reading = readings[selected] {
                    chart(reading)
                    Text(comparison(selected, reading: reading))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHInsightsStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .foregroundStyle(ATHLTHInsightsStyle.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .athlthInsightsSurface()
        .accessibilityIdentifier("athlth-insights-recovery")
    }

    private func metricButton(_ metric: Metric, reading: Reading) -> some View {
        let active = selected == metric
        return Button { selected = metric } label: {
            VStack(spacing: 3) {
                Text(reading.average.map(metric.text) ?? "–")
                    .font(.system(.title3, design: .serif).weight(.semibold))
                    .monospacedDigit()
                Text(metric.title)
                    .font(.caption)
                    .foregroundStyle(ATHLTHInsightsStyle.muted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(ATHLTHInsightsStyle.accent.opacity(active ? 0.14 : 0.04),
                        in: RoundedRectangle(cornerRadius: 14))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(metric.title + ", " + tr("average", "snitt"))
        .accessibilityValue(reading.average.map(metric.text) ?? tr("No reading", "Ingen måling"))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func chart(_ reading: Reading) -> some View {
        let values = reading.week.compactMap { $0 }
        let maximum = max(values.max() ?? 1, 1)
        // Small night-to-night changes stay visible without starting at zero.
        let floor = (values.min() ?? 0) * 0.6
        let height: CGFloat = 72
        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(Array(reading.week.enumerated()), id: \.offset) { index, value in
                let fraction = value.map { ($0 - floor) / max(maximum - floor, 1) } ?? 0
                RoundedRectangle(cornerRadius: 5)
                    .fill(ATHLTHInsightsStyle.accent.opacity(value == nil ? 0.12
                        : index == reading.week.count - 1 ? 1 : 0.42))
                    .frame(height: value == nil ? 4 : max(8, height * CGFloat(fraction)))
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: height, alignment: .bottom)
        .accessibilityHidden(true)
    }

    private func comparison(_ metric: Metric, reading: Reading) -> String {
        guard let average = reading.average, let normal = reading.normal, normal > 0 else {
            return tr("Learning what is normal for you.", "Lærer hva som er normalt for deg.")
        }
        let change = average / normal - 1
        let reference = tr("Normal is \(metric.text(normal)).", "Normalt er \(metric.text(normal)).")
        if abs(change) < 0.05 {
            return tr("Close to your normal. ", "Nær det normale for deg. ") + reference
        }
        return (change > 0 ? tr("Higher than your normal. ", "Høyere enn normalt for deg. ")
                : tr("Lower than your normal. ", "Lavere enn normalt for deg. ")) + reference
    }
}
