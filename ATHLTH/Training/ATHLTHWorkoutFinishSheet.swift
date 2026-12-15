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
    var elapsedSeconds: TimeInterval? = nil
    var onDiscard: (() -> Void)? = nil
    @State private var confirmingDiscard = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isShortWorkout: Bool {
        guard let elapsedSeconds, elapsedSeconds.isFinite else { return false }
        return elapsedSeconds >= 0 && elapsedSeconds < 5 * 60
    }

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
                        .font(simpleMode ? .title.weight(.semibold) : .system(size: 27, weight: .semibold, design: .serif))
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
                    if simpleMode {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 240 : 130), spacing: 12)], spacing: 14) {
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
                    if let progress {
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(ATHLTHTrainDesign.rule.opacity(0.65))
                                Capsule().fill(ATHLTHTrainDesign.gold)
                                    .frame(width: geometry.size.width *
                                        min(max(progress, 0), 1))
                            }
                        }
                        .frame(height: 5)
                        .accessibilityHidden(true)
                    }
                    if let remainingWarning {
                        Label(remainingWarning, systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(ATHLTHTrainDesign.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(16)
                .athlthTrainPaper()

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
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(
                        Color(red: 0.91, green: 0.20, blue: 0.24),
                        in: RoundedRectangle(cornerRadius: 18)
                    )
                }
                .buttonStyle(.plain)
                .disabled(saving || !canFinish)

                if let onGoToSummary {
                    Button(action: onGoToSummary) {
                        Label(ATHLTHLocalization.choose(
                            english: "Go to summary", norwegian: "Gå til sammendrag"
                        ), systemImage: "arrow.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(ATHLTHTrainDesign.paleGold,
                                    in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                    .accessibilityIdentifier("athlth-finish-open-active-summary")
                }

                if onDiscard != nil {
                    if isShortWorkout {
                        Button(role: .destructive) { confirmingDiscard = true } label: {
                            Label(ATHLTHLocalization.choose(english: "Discard workout", norwegian: "Forkast økten"), systemImage: "trash")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.red)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .disabled(saving)
                        .accessibilityIdentifier("athlth-finish-discard-short")
                    } else {
                        Menu {
                            Button(role: .destructive) { confirmingDiscard = true } label: {
                                Label(ATHLTHLocalization.choose(english: "Discard workout", norwegian: "Forkast økten"), systemImage: "trash")
                            }
                        } label: {
                            Label(ATHLTHLocalization.choose(english: "More options", norwegian: "Flere valg"), systemImage: "ellipsis.circle")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(ATHLTHTrainDesign.secondary)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .disabled(saving)
                    }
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
        .alert(ATHLTHLocalization.choose(english: "Discard workout?", norwegian: "Forkaste økten?"), isPresented: $confirmingDiscard) {
            Button(ATHLTHLocalization.choose(english: "Discard workout", norwegian: "Forkast økten"), role: .destructive) {
                guard !saving else { return }
                onDiscard?()
            }
            Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
        } message: {
            Text(ATHLTHLocalization.choose(english: "This workout will not be saved.", norwegian: "Økten blir ikke lagret."))
        }
        .presentationDetents((simpleMode && dynamicTypeSize.isAccessibilitySize) || onDiscard != nil ? [.large] : [.medium, .large])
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
