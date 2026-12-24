import SwiftUI

/// Your own runs over the same distance, used as the ghost's average pace.
struct ATHLTHGhostEarlierRunsCard: View {
    let meters: Double
    let onChoose: (Double) -> Void
    @EnvironmentObject private var health: HealthKitManager

    private struct Run: Identifiable {
        let id: UUID
        let date: Date
        let duration: Double
        let pace: Double
    }

    private var matching: [Run] {
        health.workouts.compactMap { run in
            guard run.activity == .running, let distance = run.distanceMeters,
                  distance > 0, abs(distance - meters) <= max(100, meters * 0.03) else { return nil }
            let pace = run.duration * 1_000 / distance
            guard (120...1_800).contains(pace) else { return nil }
            return Run(id: run.id, date: run.startDate, duration: run.duration, pace: pace)
        }
        .sorted { $0.date > $1.date }
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        let runs = matching
        if let best = runs.min(by: { $0.pace < $1.pace }) {
            ATHLTHUnifiedCard {
                VStack(alignment: .leading, spacing: 4) {
                    ATHLTHGhostSectionTitle(title: tr("Race yourself", "Løp mot deg selv"))
                    Text(tr("Sets the ghost to the average pace of the run.", "Ghosten får snittfarten fra økten."))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    Button { onChoose(best.pace) } label: {
                        row(icon: "medal", title: tr("Your best", "Din beste"),
                            value: GhostTargetPaceFormatter.text(secondsPerKilometer: best.pace) + " /km")
                    }
                    .buttonStyle(.plain)
                    if runs.count > 1 {
                        Divider().padding(.leading, 52)
                        Menu {
                            ForEach(runs.prefix(10)) { run in
                                Button(run.date.formatted(date: .abbreviated, time: .omitted) + " · " +
                                       GhostTargetTimeFormatter.string(run.duration)) { onChoose(run.pace) }
                            }
                        } label: {
                            row(icon: "clock.arrow.circlepath", title: tr("An earlier run", "En tidligere økt"),
                                value: tr("Choose", "Velg"))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func row(icon: String, title: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(width: 40, height: 40)
                .background(ATHLTHTrainDesign.bronze.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            Text(title).fontWeight(.semibold).foregroundStyle(ATHLTHTheme.primaryText)
            Spacer(minLength: 8)
            Text(value).monospacedDigit().foregroundStyle(ATHLTHTheme.mutedText)
        }
        .font(.subheadline)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
