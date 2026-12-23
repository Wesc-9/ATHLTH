import SwiftUI

/// The athlete's record in every kind of Ghost Race.
struct ATHLTHGhostRaceResultsCard: View {
    let entries: [ATHLTHGhostRaceEntry]

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    total(.ahead, tr("Wins", "Seire"))
                    total(.behind, tr("Losses", "Tap"))
                    total(.tied, tr("Ties", "Uavgjort"))
                }
                ForEach(entries.prefix(3)) { entry in
                    Divider()
                    ATHLTHGhostRaceEntryRow(entry: entry)
                }
                if entries.count > 3 {
                    Divider()
                    NavigationLink {
                        ATHLTHGhostRaceAllResultsView(entries: entries)
                    } label: {
                        Text(tr("See all \(entries.count) races", "Se alle \(entries.count) løp"))
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .foregroundStyle(ATHLTHTheme.primaryText)
        }
    }

    private func total(_ outcome: ATHLTHSoloGhostComparison.Outcome, _ title: String) -> some View {
        VStack(spacing: 2) {
            Text(entries.filter { $0.result.outcome == outcome }.count.formatted())
                .font(.system(.title2, design: .serif).weight(.semibold))
                .monospacedDigit()
            Text(title).font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct ATHLTHGhostRaceAllResultsView: View {
    let entries: [ATHLTHGhostRaceEntry]

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(entries) { entry in
                    ATHLTHUnifiedCard(compact: true) { ATHLTHGhostRaceEntryRow(entry: entry) }
                }
            }
            .padding(18).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .navigationTitle(ATHLTHLocalization.choose(english: "Your results", norwegian: "Dine resultater"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ATHLTHGhostRaceEntryRow: View {
    let entry: ATHLTHGhostRaceEntry

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        HStack(spacing: 10) {
            NavigationLink {
                ScrollView {
                    Group {
                        if let report = entry.report {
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
                label
            }
            .buttonStyle(.plain)
            ATHLTHGhostShareButton(result: entry.result, report: entry.report, compact: true)
        }
        .foregroundStyle(ATHLTHTheme.primaryText)
    }

    private var detail: String {
        let date = entry.date.formatted(date: .abbreviated, time: .omitted)
        guard let report = entry.report else { return date }
        return "\(ATHLTHGhostRaceInsights.distance(report.targetMeters ?? report.meters)) · \(date)"
    }

    private var label: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.result.title).font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
            }
            Spacer(minLength: 0)
            if let gap = entry.result.gapText {
                Text(gap).font(.subheadline.weight(.medium).monospacedDigit())
            }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.mutedText)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
