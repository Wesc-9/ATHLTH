import SwiftUI

/// The athlete's record against digital pacers, from saved workouts.
struct ATHLTHGhostRaceResultsCard: View {
    let results: [ATHLTHCompletedRunningPerformance]

    private var outcomes: [ATHLTHSoloGhostComparison.Outcome] {
        results.compactMap { $0.soloGhostResult?.outcome }
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    total(outcomes.filter { $0 == .ahead }.count, tr("Wins", "Seire"))
                    total(outcomes.filter { $0 == .behind }.count, tr("Losses", "Tap"))
                    total(outcomes.filter { $0 == .tied }.count, tr("Ties", "Uavgjort"))
                }
                ForEach(results.prefix(3)) { item in
                    if let result = item.soloGhostResult {
                        Divider()
                        row(item, result)
                    }
                }
            }
        }
    }

    private func total(_ value: Int, _ title: String) -> some View {
        VStack(spacing: 2) {
            Text(value.formatted())
                .font(.system(.title2, design: .serif).weight(.semibold))
                .monospacedDigit()
            Text(title).font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func row(_ item: ATHLTHCompletedRunningPerformance, _ result: ATHLTHSoloGhostComparison.Result) -> some View {
        HStack(spacing: 10) {
            NavigationLink {
                ScrollView {
                    Group {
                        if let report = result.report {
                            ATHLTHGhostRaceReportView(report: report, allowsRematch: true)
                        } else {
                            ContentUnavailableView(tr("No detailed report", "Ingen detaljert rapport"), systemImage: "chart.xyaxis.line",
                                description: Text(tr("This race was saved before detailed reports existed.", "Løpet ble lagret før detaljerte rapporter kom.")))
                        }
                    }
                    .padding(18).frame(maxWidth: 760).frame(maxWidth: .infinity)
                }
                .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
                .navigationBarTitleDisplayMode(.inline)
            } label: {
                rowLabel(item, result)
            }
            .buttonStyle(.plain)
            ATHLTHGhostShareButton(result: ATHLTHGhostFeedResult(result), report: result.report, compact: true)
        }
        .foregroundStyle(ATHLTHTheme.primaryText)
    }

    private func rowLabel(_ item: ATHLTHCompletedRunningPerformance, _ result: ATHLTHSoloGhostComparison.Result) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title(result.outcome)).font(.subheadline.weight(.semibold))
                Text(item.completedAt.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
            }
            Spacer(minLength: 0)
            if result.outcome != .incomplete {
                Text("\(Int(abs(result.timeGapSeconds).rounded())) " + (result.timeGapSeconds >= 0
                    ? tr("sec ahead", "sek foran") : tr("sec behind", "sek bak")))
                    .font(.subheadline.weight(.medium).monospacedDigit())
            }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.mutedText)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func title(_ outcome: ATHLTHSoloGhostComparison.Outcome) -> String {
        switch outcome {
        case .ahead: return tr("You beat the ghost", "Du slo ghosten")
        case .behind: return tr("The ghost won", "Ghosten vant")
        case .tied: return tr("Tie", "Uavgjort")
        case .incomplete: return tr("Not completed", "Ikke fullført")
        }
    }
}
