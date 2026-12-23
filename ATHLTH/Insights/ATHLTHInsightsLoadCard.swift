import SwiftUI

/// One card for training load: this week, your normal, eight weeks and how
/// much of the time was hard.
struct ATHLTHInsightsLoadCard: View {
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var session: AppSessionStore
    @State private var zones: ATHLTHInsightZoneDistribution?

    let summary: ATHLTHInsightsLoadSummary?

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    private func duration(_ seconds: Double) -> String {
        ATHLTHMetricText.duration(minutes: max(0, Int((seconds / 60).rounded())))
    }

    private var zoneKey: String {
        "\(session.profile.userID)|\(health.hasRequestedAuthorization)|\(health.shouldDeferAutomaticHealthWork)|"
            + "\(health.lastSuccessfulRefreshAt?.timeIntervalSince1970 ?? 0)|\(session.onboardingProfile?.maximumHeartRateBPM ?? 0)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Label(tr("Training load", "Belastning"), systemImage: "chart.bar.fill")
                    .font(.system(.title3, design: .serif).weight(.medium))
                Spacer(minLength: 4)
                Text(tr("7 days", "7 dager")).font(.caption).foregroundStyle(ATHLTHInsightsStyle.muted)
            }
            if let summary {
                content(summary)
            } else {
                Text(tr("Your load appears when you have recorded workouts.",
                        "Belastningen vises når du har registrerte økter."))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHInsightsStyle.muted)
            }
        }
        .foregroundStyle(ATHLTHInsightsStyle.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .athlthInsightsSurface()
        .accessibilityIdentifier("athlth-insights-load")
        .task(id: zoneKey) { await loadZones() }
    }

    @ViewBuilder
    private func content(_ summary: ATHLTHInsightsLoadSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(duration(summary.recentSeconds))
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(statusText(summary))
                .font(.subheadline)
                .foregroundStyle(ATHLTHInsightsStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        bars(summary)
        if let zones, zones.totalSeconds > 0 {
            let hard = zones.fraction(for: 3) + zones.fraction(for: 4)
            Divider()
            HStack {
                Label(tr("Hard, zone 4–5", "Hardt, sone 4–5"), systemImage: "bolt.fill")
                Spacer(minLength: 4)
                Text(duration(zones.totalSeconds * hard) + " · " + "\(Int((hard * 100).rounded())) %")
                    .fontWeight(.semibold)
                    .monospacedDigit()
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)
        }
    }

    private func bars(_ summary: ATHLTHInsightsLoadSummary) -> some View {
        let maximum = max(1, summary.bars.map(\.seconds).max() ?? 0, summary.normalSeconds ?? 0)
        let height: CGFloat = 84
        return VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(summary.bars) { bar in
                    RoundedRectangle(cornerRadius: 5)
                        .fill(ATHLTHInsightsStyle.accent.opacity(bar.seconds > 0 ? (bar.isCurrentWeek ? 1 : 0.42) : 0.12))
                        .frame(height: max(4, height * CGFloat(bar.seconds / maximum)))
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(bar.isCurrentWeek ? tr("This week", "Denne uken")
                            : tr("Week from ", "Uken fra ") + bar.start.formatted(date: .abbreviated, time: .omitted))
                        .accessibilityValue(duration(bar.seconds))
                }
            }
            .frame(height: height, alignment: .bottom)
            .overlay(alignment: .bottom) {
                if let normal = summary.normalSeconds {
                    Rectangle()
                        .fill(ATHLTHInsightsStyle.ink.opacity(0.35))
                        .frame(height: 1)
                        .offset(y: -height * CGFloat(normal / maximum))
                        .accessibilityHidden(true)
                }
            }
            HStack {
                Text(tr("8 weeks", "8 uker"))
                Spacer()
                if summary.normalSeconds != nil {
                    Text(tr("Line = your normal", "Strek = ditt normale"))
                    Spacer()
                }
                Text(tr("This week", "Denne uken"))
            }
            .font(.caption2)
            .foregroundStyle(ATHLTHInsightsStyle.muted)
        }
    }

    private func statusText(_ summary: ATHLTHInsightsLoadSummary) -> String {
        guard let normal = summary.normalSeconds else {
            return tr("Learning what is normal for you.", "Lærer hva som er normalt for deg.")
        }
        let reference = tr("Normal is \(duration(normal)).", "Normalt er \(duration(normal)).")
        switch summary.status {
        case .learning: return reference
        case .lower: return tr("Less than your normal week. ", "Mindre enn en vanlig uke. ") + reference
        case .normal: return tr("Like your normal week. ", "Som en vanlig uke for deg. ") + reference
        case .higher: return tr("More than your normal week. ", "Mer enn en vanlig uke. ") + reference
        case .muchHigher:
            return tr("Much more than your normal week. Consider an easier day. ",
                      "Mye mer enn en vanlig uke. Vurder en roligere dag. ") + reference
        }
    }

    private func loadZones() async {
        guard health.hasRequestedAuthorization, health.healthDataAvailable,
              !health.shouldDeferAutomaticHealthWork else {
            zones = nil
            return
        }
        let owner = session.profile.userID
        let updated = await health.insightHeartRateZoneDistribution(
            maximumHeartRateBPM: session.onboardingProfile?.maximumHeartRateBPM, days: 7)
        guard !Task.isCancelled, session.profile.userID == owner else { return }
        zones = updated
    }
}
