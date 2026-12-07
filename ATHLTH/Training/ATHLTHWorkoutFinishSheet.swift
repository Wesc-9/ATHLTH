import SwiftUI

/// One finish-confirmation experience across sports. Each recording engine
/// still owns its own save, HealthKit close-out and detailed results screen.
struct ATHLTHWorkoutFinishMetric: Identifiable {
    let title: String
    let value: String
    let symbol: String
    var id: String { title + "|" + symbol }
}

struct ATHLTHWorkoutFinishSheet: View {
    let metrics: [ATHLTHWorkoutFinishMetric]
    let progress: Double?
    let remainingWarning: String?
    let saveExplanation: String
    let saving: Bool
    let onFinish: () -> Void
    let onContinue: () -> Void
    var canFinish = true
    var simpleMode = false
    var onGoToSummary: (() -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "flag.checkered")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .frame(width: 52, height: 52)
                        .background(ATHLTHTrainDesign.paleGold.opacity(0.56),
                                    in: RoundedRectangle(cornerRadius: 18))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ATHLTHLocalization.choose(
                            english: "Finish your workout?",
                            norwegian: "Avslutte treningsøkten?"
                        ))
                        .font(simpleMode ? .title.weight(.semibold) : ATHLTHTrainDesign.sectionHeading)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .foregroundStyle(ATHLTHTrainDesign.ink)
                        Text(ATHLTHLocalization.choose(
                            english: "Review your progress before saving.",
                            norwegian: "Se over økten før du lagrer."
                        ))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 13) {
                    if simpleMode || dynamicTypeSize.isAccessibilitySize || metrics.count > 3 {
                        LazyVGrid(columns: dynamicTypeSize.isAccessibilitySize
                            ? [GridItem(.flexible())]
                            : [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 14) {
                            ForEach(metrics) { metric in
                                metricCell(metric)
                            }
                        }
                    } else {
                        HStack(spacing: 16) {
                            ForEach(metrics) { metric in
                                metricCell(metric)
                            }
                        }
                    }
                    if let progress, progress.isFinite {
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(ATHLTHTrainDesign.rule.opacity(0.65))
                                Capsule().fill(ATHLTHTrainDesign.gold)
                                    .frame(width: geometry.size.width *
                                        min(max(progress, 0), 1))
                            }
                        }
                        .frame(height: 5)
                        .accessibilityLabel(ATHLTHLocalization.choose(english: "Workout progress", norwegian: "Øktfremdrift"))
                        .accessibilityValue(min(1, max(0, progress)).formatted(.percent.precision(.fractionLength(0))))
                    }
                    if let remainingWarning {
                        Label(remainingWarning, systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(ATHLTHTrainDesign.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(16)
                .athlthPremiumSurface()

                Label(saveExplanation, systemImage: "heart.text.square")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 21)
            .padding(.top, 25)
            .padding(.bottom, 18)
        }
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                Button(action: onFinish) {
                    HStack(spacing: 10) {
                        if saving {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "checkmark.circle.fill")
                        }
                        Text(ATHLTHLocalization.choose(
                            english: "Finish and save workout",
                            norwegian: "Avslutt og lagre økten"
                        ))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(
                        Color(red: 0.72, green: 0.13, blue: 0.19),
                        in: RoundedRectangle(cornerRadius: 18)
                    )
                }
                .buttonStyle(.plain)
                .disabled(saving || !canFinish)
                .opacity(saving || !canFinish ? 0.55 : 1)

                if let onGoToSummary {
                    Button(action: onGoToSummary) {
                        Label(ATHLTHLocalization.choose(
                            english: "Go to summary", norwegian: "Gå til sammendrag"
                        ), systemImage: "arrow.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(ATHLTHTheme.surfaceStone,
                                    in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                    .accessibilityIdentifier("athlth-finish-open-active-summary")
                }

                Button(action: onContinue) {
                    Text(ATHLTHLocalization.choose(
                        english: "Keep training", norwegian: "Fortsett treningen"
                    ))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainDesign.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .disabled(saving)
            }
            .padding(.horizontal, 21)
            .padding(.top, 13)
            .padding(.bottom, 8)
            .background(ATHLTHTrainDesign.canvas)
        }
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func metricCell(_ metric: ATHLTHWorkoutFinishMetric) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(metric.title, systemImage: metric.symbol)
                .font(.caption)
                .foregroundStyle(ATHLTHTrainDesign.secondary)
            Text(metric.value)
                .font(simpleMode ? .title.weight(.semibold) : .title3.weight(.semibold))
                .foregroundStyle(ATHLTHTrainDesign.ink)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

}
