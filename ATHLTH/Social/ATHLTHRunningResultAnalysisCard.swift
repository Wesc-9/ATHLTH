import Charts
import SwiftUI

enum ATHLTHRunningSplitDisplayPolicy {
    static func relativeSpeed(duration: Double, fastest: Double?) -> Double {
        guard duration.isFinite, duration > 0, let fastest,
              fastest.isFinite, fastest > 0 else { return 0 }
        return min(1, max(0, fastest / duration))
    }
}

/// Small, separately typed summary sections keep the workout-detail view
/// lightweight on iOS 27, and never invent values for incomplete GPS logs.
struct ATHLTHRunningResultAnalysisCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let splits: [ATHLTHRunningResultInsights.KilometerSplit]
    let elevation: [ATHLTHRunningResultInsights.ElevationPoint]
    let activeEnergyKilocalories: Double?
    let maxHeartRateBPM: Double?
    var pulseSamples: [ATHLTHRunningHeartRatePoint] = []
    var achievements: [ATHLTHRunningAchievement] = []
    var hasHealthDistanceSplits = false

    private func splitPulse(_ split: ATHLTHRunningResultInsights.KilometerSplit) -> String {
        guard let start = split.startedAt, let end = split.endedAt,
              let value = ATHLTHRunningHeartRateAnalysis.average(
                pulseSamples, from: start, through: end
              ) else { return "—" }
        return "\(Int(value.rounded()))"
    }

    private func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "—" }
        let value = Int(seconds.rounded())
        return String(format: "%d:%02d", value / 60, value % 60)
    }

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private func pace(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "—" }
        let whole = Int(seconds.rounded())
        return String(format: "%d:%02d /km", whole / 60, whole % 60)
    }

    private var highlightContent: [(title: String, value: String, icon: String)] {
        var values: [(title: String, value: String, icon: String)] = []
        if let best = ATHLTHRunningResultInsights.bestKilometer(splits) {
            values.append((
                tr("Fastest full km", "Raskeste hele km"),
                "\(best.kilometer). km · \(pace(best.paceSecondsPerKilometer))",
                "speedometer"
            ))
        }
        if let improvement = ATHLTHRunningResultInsights.strongFinishPercent(splits) {
            values.append((
                tr("Strong finish", "Sterk avslutning"),
                tr("\(improvement)% faster than the first kilometre",
                   "\(improvement) % raskere enn første kilometer"),
                "arrow.up.forward"
            ))
        }
        if let energy = activeEnergyKilocalories, energy.isFinite, energy > 0, values.count < 3 {
            values.append((
                tr("Active energy", "Aktiv energi"),
                "\(Int(energy.rounded())) kcal",
                "flame"
            ))
        }
        return Array(values.prefix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !highlightContent.isEmpty {
                ATHLTHPlanSurface {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(tr("Workout highlights", "Øktens høydepunkter"),
                              systemImage: "sparkles")
                            .font(ATHLTHTrainDesign.cardTitle)
                            .accessibilityAddTraits(.isHeader)
                            .foregroundStyle(ATHLTHPlanDesign.ink)

                        ForEach(Array(highlightContent.enumerated()), id: \.offset) { index, item in
                            HStack(spacing: 11) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                    .frame(width: 40, height: 40)
                                    .background(ATHLTHPlanDesign.selectedSurface,
                                                in: RoundedRectangle(cornerRadius: 12))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .font(.caption)
                                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                                    Text(item.value)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(ATHLTHPlanDesign.ink)
                                }
                                Spacer(minLength: 0)
                            }
                            if index < highlightContent.count - 1 {
                                Rectangle()
                                    .fill(ATHLTHPlanDesign.warmDivider)
                                    .frame(height: 0.6)
                            }
                        }
                    }
                }
            }

            // Place records immediately below the highlights and before
            // the kilometre table, without changing existing result sections.
            if !achievements.isEmpty {
                ATHLTHRunningAchievementsCard(achievements: achievements)
            }

            if !splits.isEmpty {
                ATHLTHPlanSurface {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(tr("Your kilometre rhythm", "Rytmen per kilometer"))
                                    .font(ATHLTHTrainDesign.cardTitle)
                            .accessibilityAddTraits(.isHeader)
                                    .foregroundStyle(ATHLTHPlanDesign.ink)
                                Text(hasHealthDistanceSplits
                                    ? tr("Kilometres measured from Apple Health.",
                                         "Kilometer basert på Apple Health.")
                                    : tr("Complete, verified outdoor kilometres.",
                                         "Hele, kvalitetssikrede kilometer utendørs.")
                                )
                                .font(.caption)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                            }
                            Spacer()
                            Image(systemName: "figure.run.circle.fill")
                                .font(.system(size: 25))
                                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                        }

                        if !dynamicTypeSize.isAccessibilitySize {
                        HStack(spacing: 8) {
                            Text("KM").frame(width: 43, alignment: .leading)
                            Text(tr("TIME", "TID"))
                                .frame(maxWidth: .infinity, alignment: .trailing)
                            Text(tr("PACE", "TEMPO"))
                                .frame(maxWidth: .infinity, alignment: .trailing)
                            Text(tr("PULSE", "PULS"))
                                .frame(width: 53, alignment: .trailing)
                        }
                        .font(.system(size: 9, weight: .bold))
                        .tracking(0.7)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }

                        let fastest = splits.map(\.durationSeconds).filter { $0.isFinite && $0 > 0 }.min()
                        ForEach(splits) { split in
                            VStack(spacing: 5) {
                                if dynamicTypeSize.isAccessibilitySize {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("\(split.kilometer). km").font(.headline)
                                        Text(tr("Time", "Tid") + ": " + time(split.durationSeconds))
                                        Text(tr("Pace", "Tempo") + ": " + pace(split.paceSecondsPerKilometer))
                                        Text(tr("Pulse", "Puls") + ": " + splitPulse(split))
                                    }
                                    .font(.subheadline)
                                    .monospacedDigit()
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .accessibilityElement(children: .combine)
                                } else {
                                HStack(spacing: 8) {
                                    Text(String(format: "%02d", split.kilometer))
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                        .frame(width: 43, alignment: .leading)
                                    Text(time(split.durationSeconds))
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                    Text(pace(split.paceSecondsPerKilometer))
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                    Text(splitPulse(split))
                                        .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                        .frame(width: 53, alignment: .trailing)
                                }
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(ATHLTHPlanDesign.ink)
                                }

                                GeometryReader { geometry in
                                    let ratio = ATHLTHRunningSplitDisplayPolicy.relativeSpeed(
                                        duration: split.durationSeconds, fastest: fastest)
                                    Capsule()
                                        .fill(ATHLTHPlanDesign.selectedSurface)
                                        .overlay(alignment: .leading) {
                                            Capsule()
                                                .fill(ATHLTHPlanDesign.accentInk.opacity(0.65))
                                                .frame(width: geometry.size.width * ratio)
                                        }
                                }
                                .frame(height: 4)
                                .accessibilityHidden(true)
                            }
                            .padding(.vertical, 5)
                        }
                        Text(hasHealthDistanceSplits
                             ? tr("Time and pace from Apple Health distance splits. Pulse from recorded HealthKit readings when available.",
                                  "Tid og tempo fra kilometerregistreringer i Apple Health. Puls fra registrerte HealthKit-målinger når tilgjengelig.")
                             : tr("Time and pace from verified GPS. Pulse from recorded HealthKit readings when available.",
                                  "Tid og tempo fra kvalitetssikret GPS. Puls fra registrerte HealthKit-målinger når tilgjengelig."))
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
            }

            if elevation.count >= 5 {
                let lowest = elevation.map(\.altitudeMeters).min() ?? 0
                let highest = elevation.map(\.altitudeMeters).max() ?? 0
                ATHLTHPlanSurface {
                    VStack(alignment: .leading, spacing: 11) {
                        Text(tr("Elevation profile", "Høydeprofil"))
                            .font(ATHLTHTrainDesign.cardTitle)
                            .accessibilityAddTraits(.isHeader)
                            .foregroundStyle(ATHLTHPlanDesign.ink)
                        Text(tr("GPS altitude · recorded route only",
                                "GPS-høyde · kun registrert rute"))
                            .font(.caption)
                            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        Chart(elevation) { point in
                            AreaMark(
                                x: .value("km", point.distanceKilometers),
                                yStart: .value("Base", lowest),
                                yEnd: .value("m", point.altitudeMeters)
                            )
                            .foregroundStyle(ATHLTHPlanDesign.accent.opacity(0.13))
                            LineMark(
                                x: .value("km", point.distanceKilometers),
                                y: .value("m", point.altitudeMeters)
                            )
                            .foregroundStyle(ATHLTHPlanDesign.accentInk)
                            .interpolationMethod(.linear)
                        }
                        .chartYAxisLabel("m")
                        .chartXAxisLabel("km")
                        .frame(height: 160)
                        HStack {
                            Text(tr("Lowest", "Laveste") + ": \(Int(lowest.rounded())) m")
                            Spacer()
                            Text(tr("Highest", "Høyeste") + ": \(Int(highest.rounded())) m")
                        }
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    }
                }
            }
        }
    }
}
