import SwiftUI

/// At most two personal findings. Every result reveals its evidence and
/// limits. Nothing is shown when there is nothing worth knowing.
struct ATHLTHPersonalInsightsView: View {
    let findings: [ATHLTHPersonalInsight]
    var maxVisible = 2

    @State private var selectedInsight: ATHLTHPersonalInsight?

    private var visible: [ATHLTHPersonalInsight] { Array(findings.prefix(maxVisible)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Label(ATHLTHLocalization.choose(english: "Worth knowing", norwegian: "Verdt å vite"),
                  systemImage: "lightbulb")
                .font(.system(.title3, design: .serif).weight(.medium))
                .foregroundStyle(ATHLTHInsightsStyle.ink)

            ForEach(visible) { insight in
                Button {
                    selectedInsight = insight
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: insight.icon)
                            .font(.title3)
                            .foregroundStyle(ATHLTHInsightsStyle.accent)
                            .frame(width: 30, height: 30)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(insight.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHInsightsStyle.ink)
                            Text(insight.explanation)
                                .font(.caption)
                                .foregroundStyle(ATHLTHInsightsStyle.muted)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .lineLimit(4)
                            Text(ATHLTHLocalization.choose(
                                english: "See measurements and context",
                                norwegian: "Se målinger og forklaring"
                            ))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHInsightsStyle.accent)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHInsightsStyle.muted)
                            .accessibilityHidden(true)
                    }
                    .padding(12)
                    .background(
                        ATHLTHInsightsStyle.canvas,
                        in: RoundedRectangle(cornerRadius: 16)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .accessibilityHint(ATHLTHLocalization.choose(
                    english: "Opens the observations supporting this pattern",
                    norwegian: "Åpner målingene bak sammenhengen"
                ))
            }
        }
        .padding(17)
        .athlthInsightsSurface()
        .sheet(item: $selectedInsight) { insight in
            ATHLTHPersonalInsightDetailsView(insight: insight)
        }
    }
}

private struct ATHLTHPersonalInsightDetailsView: View {
    let insight: ATHLTHPersonalInsight
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    Label(insight.title, systemImage: insight.icon)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(ATHLTHInsightsStyle.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(insight.explanation)
                        .font(.body)
                        .foregroundStyle(ATHLTHInsightsStyle.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(ATHLTHLocalization.choose(
                        english: "The underlying measurements",
                        norwegian: "Målingene bak funnet"
                    ))
                    .font(.headline)
                    .foregroundStyle(ATHLTHInsightsStyle.ink)

                    ForEach(insight.evidence, id: \.labelNO) { item in
                        HStack(spacing: 12) {
                            Text(item.label)
                                .font(.subheadline)
                                .foregroundStyle(ATHLTHInsightsStyle.muted)
                            Spacer()
                            Text(item.value)
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(ATHLTHInsightsStyle.ink)
                        }
                        .padding(14)
                        .background(
                            ATHLTHInsightsStyle.canvas,
                            in: RoundedRectangle(cornerRadius: 15)
                        )
                    }

                    if insight.sampleCount > 0 {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Based on \(insight.sampleCount) comparable daily observations",
                                norwegian: "Basert på \(insight.sampleCount) sammenlignbare dagsmålinger"
                            ),
                            systemImage: "calendar"
                        )
                        .font(.caption)
                        .foregroundStyle(ATHLTHInsightsStyle.muted)
                    } else {
                        Label(
                            ATHLTHLocalization.choose(
                                english: "Compared with the previous 28-day period",
                                norwegian: "Sammenlignet med forrige 28-dagersperiode"
                            ),
                            systemImage: "calendar"
                        )
                        .font(.caption)
                        .foregroundStyle(ATHLTHInsightsStyle.muted)
                    }

                    Label(insight.caution, systemImage: "info.circle")
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHInsightsStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(14)
                        .background(
                            ATHLTHInsightsStyle.canvas,
                            in: RoundedRectangle(cornerRadius: 16)
                        )
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
            .background(ATHLTHInsightsStyle.canvas.ignoresSafeArea())
            .navigationTitle(ATHLTHLocalization.choose(
                english: "About this insight",
                norwegian: "Om denne innsikten"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(ATHLTHLocalization.choose(
                        english: "Done", norwegian: "Ferdig"
                    )) { dismiss() }
                }
            }
        }
    }
}
