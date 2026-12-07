import Foundation
import SwiftUI

private func recoveryAIText(
    _ english: String,
    _ norwegian: String
) -> String {
    ATHLTHLocalization.choose(
        english: english,
        norwegian: norwegian
    )
}


// Shared champagne-gold styling for the Coach conversation.
// Kept local to avoid changing colors elsewhere in the app.
private enum RecoveryCoachGold {
    static let deep = Color(red: 0.59, green: 0.39, blue: 0.20)
    static let light = Color(red: 0.86, green: 0.70, blue: 0.48)
    static let icon = Color(red: 0.69, green: 0.47, blue: 0.23)
}

// Compact Coach header: no hero photo and no fabricated online indicator.
private struct RecoveryCoachCompactHeader<Avatar: View, Trailing: View>: View {
    let title: String
    let subtitle: String
    let onBack: () -> Void
    private let avatar: Avatar
    private let trailing: Trailing

    init(
        title: String,
        subtitle: String,
        onBack: @escaping () -> Void,
        @ViewBuilder avatar: () -> Avatar,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.onBack = onBack
        self.avatar = avatar()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.82), in: Circle())
                    .overlay {
                        Circle()
                            .stroke(Color.primary.opacity(0.09), lineWidth: 0.8)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(recoveryAIText("Back", "Tilbake"))

            Spacer(minLength: 2)

            avatar.frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            trailing.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color(uiColor: .systemBackground).opacity(0.96))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 0.7)
        }
    }
}

func recoveryCoachMuscleName(_ value: String) -> String {
    guard ATHLTHLocalization.isNorwegian else { return value }
    switch value {
    case "Chest": return "Bryst"
    case "Back": return "Rygg"
    case "Shoulders": return "Skuldre"
    case "Arms": return "Armer"
    case "Core": return "Kjerne"
    case "Glutes": return "Setemuskler"
    case "Quads": return "Forside lår"
    case "Hamstrings": return "Bakside lår"
    case "Calves": return "Legger"
    case "Lower Back": return "Nedre rygg"
    case "Adductors": return "Innsiden av lårene"
    case "Hip Flexors": return "Hoftebøyere"
    case "Shins": return "Leggframside"
    default: return value
    }
}

private extension View {
    func recoveryCoachLegacyConversationPanelChrome()
        -> some View {
        self
            .background(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.97),
                        ATHLTHTheme
                            .cardWarm
                            .opacity(0.76)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: 28,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 28,
                    style: .continuous
                )
            )
            .overlay(alignment: .top) {
                UnevenRoundedRectangle(
                    topLeadingRadius: 28,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 28,
                    style: .continuous
                )
                .stroke(
                    Color.white.opacity(0.78),
                    lineWidth: 0.8
                )
            }
    }

    func recoveryCoachLegacyConversationComposerChrome()
        -> some View {
        self
            .background(.ultraThinMaterial)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(
                        Color.white.opacity(0.66)
                    )
                    .frame(height: 0.8)
            }
    }
}

struct RecoveryAIInsightCard: View {
    let insight: RecoveryAIInsight
    let context: RecoveryAIContext
    let isLoading: Bool

    var body: some View {
        ATHLTHUnifiedCard {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.indigo)

                Text("ATHLTH COACH")
                    .font(.caption.weight(.bold))
                    .tracking(1.7)
                    .foregroundStyle(.secondary)

                Text("ATHLTH+")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(
                        ATHLTHTheme.champagneSoft,
                        in: Capsule()
                    )

                Spacer()

                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Text(recoveryAIText("Today", "I dag"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(insight.headline)
                        .font(
                            .system(
                                size: 24,
                                weight: .bold,
                                design: .rounded
                            )
                        )
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .fixedSize(
                            horizontal: false,
                            vertical: true
                        )

                    Text(insight.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                        .fixedSize(
                            horizontal: false,
                            vertical: true
                        )
                }

                Spacer(minLength: 4)

                readinessRing
            }
            .padding(.top, 12)

            HStack(spacing: 7) {
                metricTile(
                    title: recoveryAIText("Sleep", "Søvn"),
                    value: sleepValue,
                    icon: "bed.double.fill",
                    tint: .indigo
                )

                metricTile(
                    title: "HRV",
                    value: hrvValue,
                    icon: "waveform.path.ecg",
                    tint: .red
                )

                metricTile(
                    title:
                        recoveryAIText(
                            "RHR",
                            "Hvilepuls"
                        ),
                    value: restingHeartRateValue,
                    icon: "heart.fill",
                    tint: .pink
                )

                metricTile(
                    title: recoveryAIText("Load", "Belastning"),
                    value: loadValue,
                    detail: recoveryAIText("7d · strength + walk + run", "7 d · styrke + gange + løp"),
                    icon: "chart.bar.fill",
                    tint: .green
                )
            }
            .padding(.top, 14)

            if !displayFactors.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(recoveryAIText("What matters most today", "Det viktigste i dag"))
                        .font(.headline.weight(.bold))
                        .foregroundStyle(
                            ATHLTHTheme.primaryText
                        )

                    ForEach(
                        Array(displayFactors.indices),
                        id: \.self
                    ) { index in
                        let factor = displayFactors[index]

                        HStack(alignment: .top, spacing: 10) {
                            Text("\(index + 1)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(
                                    factorTint(factor)
                                )
                                .frame(width: 30, height: 30)
                                .background(
                                    factorTint(factor).opacity(0.10),
                                    in: RoundedRectangle(
                                        cornerRadius: 10,
                                        style: .continuous
                                    )
                                )

                            VStack(
                                alignment: .leading,
                                spacing: 2
                            ) {
                                Text(factor.title)
                                    .font(
                                        .subheadline.weight(.semibold)
                                    )

                                Text(factor.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineSpacing(2)
                                    .fixedSize(
                                        horizontal: false,
                                        vertical: true
                                    )
                            }

                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(.top, 16)
            }

        }
    }

    private var readinessRing: some View {
        let score = context.recoveryScore ?? 0
        let progress = Double(score) / 100

        return ZStack {
            Circle()
                .stroke(
                    Color.secondary.opacity(0.12),
                    lineWidth: 7
                )

            Circle()
                .trim(from: 0, to: max(0, min(progress, 1)))
                .stroke(
                    ringTint,
                    style: StrokeStyle(
                        lineWidth: 7,
                        lineCap: .round
                    )
                )
                .rotationEffect(.degrees(-90))

            VStack(spacing: 1) {
                Text("\(score)")
                    .font(
                        .system(
                            size: 28,
                            weight: .bold,
                            design: .rounded
                        )
                    )
                    .foregroundStyle(
                        ATHLTHTheme.primaryText
                    )

                Text(context.recoveryState)
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(width: 92, height: 92)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            ATHLTHLocalization.choose(english: "Readiness \(score), \(context.recoveryState)", norwegian: "Dagsform \(score), \(context.recoveryState)")
        )
    }

    private func metricTile(
        title: String,
        value: String,
        detail: String? = nil,
        icon: String,
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)

            Text(title)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text(value)
                .font(
                    .system(
                        size: 15,
                        weight: .bold,
                        design: .rounded
                    )
                )
                .foregroundStyle(ATHLTHTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.60)

            if let detail {
                Text(detail)
                    .font(.system(size: 7.8, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 10)
        // All four signal tiles share one fixed size. The training load
        // subtitle must never make its card taller or wider than the others.
        .frame(
            minWidth: 0,
            maxWidth: .infinity,
            minHeight: 86,
            maxHeight: 86,
            alignment: .topLeading
        )
        .background(
            tint.opacity(0.055),
            in: RoundedRectangle(
                cornerRadius: 14,
                style: .continuous
            )
        )
    }

    private var displayFactors: [RecoveryAIFactor] {
        var factors = Array(insight.factors.prefix(3))

        if !factors.contains(
            where: {
                $0.title.localizedCaseInsensitiveContains("load") ||
                $0.title.localizedCaseInsensitiveContains("belastning")
            }
        ) {
            if factors.count >= 3 {
                factors = Array(factors.prefix(2))
            }

            factors.append(trainingLoadFactor)
        }

        return Array(factors.prefix(3))
    }

    private var trainingLoadFactor: RecoveryAIFactor {
        let acute = Int(context.acuteTrainingMinutes.rounded())
        let baseline = context.chronicWeeklyAverageMinutes.map {
            Int($0.rounded())
        }

        let detail: String
        if let baseline {
            detail =
                ATHLTHLocalization.choose(english: "The last 7 days total \(acute) min versus your recent weekly average of \(baseline) min. Imported strength, running and walking all count.", norwegian: "De siste 7 dagene utgjør \(acute) min sammenlignet med ditt nyere ukesnitt på \(baseline) min. Importert styrke, løping og gange teller med.")
        } else {
            detail =
                ATHLTHLocalization.choose(english: "The last 7 days total \(acute) min. Imported strength, running and walking all count while ATHLTH builds your baseline.", norwegian: "De siste 7 dagene utgjør \(acute) min. Importert styrke, løping og gange teller med mens ATHLTH bygger grunnlinjen din.")
        }

        let impact: String
        if let baseline, baseline > 0 {
            let ratio = context.acuteTrainingMinutes / Double(baseline)
            impact = ratio > 1.45 ? "negative" : ratio < 0.85 ? "positive" : "neutral"
        } else {
            impact = "neutral"
        }

        return RecoveryAIFactor(
            title: recoveryAIText("Training load", "Treningsbelastning"),
            detail: detail,
            impact: impact
        )
    }

    private func factorTint(
        _ factor: RecoveryAIFactor
    ) -> Color {
        switch factor.impact {
        case "negative": return .red
        case "positive": return .green
        default: return .blue
        }
    }

    private var ringTint: Color {
        guard let score = context.recoveryScore else {
            return .gray
        }

        switch score {
        case 80...: return .green
        case 60..<80: return .orange
        default: return .red
        }
    }

    private var sleepValue: String {
        guard let seconds = context.sleepSeconds else {
            return "—"
        }

        let minutes = Int((seconds / 60).rounded())
        return "\(minutes / 60)h \(minutes % 60)m"
    }

    private var hrvValue: String {
        context.hrvMilliseconds.map {
            "\(Int($0.rounded())) ms"
        } ?? "—"
    }

    private var restingHeartRateValue: String {
        context.restingHeartRate.map {
            "\(Int($0.rounded())) bpm"
        } ?? "—"
    }

    private var loadValue: String {
        "\(Int(context.acuteTrainingMinutes.rounded())) min"
    }
}

struct RecoveryCoachEntryCard: View {
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 13) {
                Image(systemName: "sparkles")
                    .font(
                        .system(
                            size: 18,
                            weight: .semibold
                        )
                    )
                    .foregroundStyle(.indigo)
                    .frame(width: 42, height: 42)
                    .background(
                        Color.indigo.opacity(0.08),
                        in: RoundedRectangle(
                            cornerRadius: 13,
                            style: .continuous
                        )
                    )

                VStack(
                    alignment: .leading,
                    spacing: 2
                ) {
                    Text(
                        recoveryAIText(
                            "Ask ATHLTH Coach",
                            "Spør ATHLTH Coach"
                        )
                    )
                    .font(.headline)
                    .foregroundStyle(
                        ATHLTHTheme.primaryText
                    )

                    Text(
                        recoveryAIText(
                            "Follow up on recovery, sleep and training.",
                            "Følg opp dagsform, søvn og trening."
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                }

                Spacer(minLength: 6)

                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.96),
                        Color.indigo.opacity(0.035)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: RoundedRectangle(
                    cornerRadius: 20,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: 20,
                    style: .continuous
                )
                .stroke(
                    Color.indigo.opacity(0.08),
                    lineWidth: 0.8
                )
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            recoveryAIText(
                "Ask ATHLTH Coach",
                "Spør ATHLTH Coach"
            )
        )
    }
}

struct RecoverySuggestedTodayCard: View {
    let suggestion: RecoveryAISuggestion
    let onOpenTrain: () -> Void

    var body: some View {
        ATHLTHUnifiedCard {
            HStack(spacing: 8) {
                Image(systemName: "scope")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ATHLTHTheme.accent)

                Text(recoveryAIText("SUGGESTED TODAY", "FORSLAG I DAG"))
                    .font(.caption.weight(.bold))
                    .tracking(1.4)
                    .foregroundStyle(.secondary)

                Spacer()

                Text("ATHLTH+")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
            }

            Button(action: onOpenTrain) {
                HStack(alignment: .top, spacing: 13) {
                    Image(systemName: "figure.run")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .frame(width: 48, height: 48)
                        .background(
                            Color.blue.opacity(0.08),
                            in: RoundedRectangle(
                                cornerRadius: 14,
                                style: .continuous
                            )
                        )

                    VStack(alignment: .leading, spacing: 3) {
                        Text(suggestion.title)
                            .font(.headline)
                            .foregroundStyle(
                                ATHLTHTheme.primaryText
                            )

                        Text(suggestion.subtitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        Text(suggestion.reason)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineSpacing(2)
                            .fixedSize(
                                horizontal: false,
                                vertical: true
                            )
                            .padding(.top, 2)
                    }

                    Spacer(minLength: 6)

                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(.tertiary)
                        .padding(.top, 4)
                }
                .padding(.top, 10)
            }
            .buttonStyle(.plain)
        }
    }
}

/// UI-only ranking based on the same seven-day muscle recovery snapshot.
/// Do not rank by readiness: a fully recovered muscle may still have been
/// heavily trained. Minutes allow running and walking to count alongside strength.
enum RecoveryCoachMuscleRanking {
    static func mostTrained(_ statuses: [MuscleRecoveryStatus]) -> [RecoveryAIMuscleInput] {
        func minutes(_ item: MuscleRecoveryStatus) -> Double {
            item.strengthMinutes + item.runningMinutes + item.walkingMinutes
        }
        let ranked = statuses.filter { $0.completedSets > 0 || minutes($0) > 0 }
            .sorted { lhs, rhs in
                if minutes(lhs) != minutes(rhs) { return minutes(lhs) > minutes(rhs) }
                if lhs.completedSets != rhs.completedSets { return lhs.completedSets > rhs.completedSets }
                if lhs.lastTrainedAt != rhs.lastTrainedAt {
                    return (lhs.lastTrainedAt ?? .distantPast) > (rhs.lastTrainedAt ?? .distantPast)
                }
                return lhs.muscleGroup < rhs.muscleGroup
            }
        return ranked.prefix(3).map {
            RecoveryAIMuscleInput(name: $0.muscleGroup,
                recoveryPercent: Int(($0.progress * 100).rounded()),
                status: $0.statusTitle, completedSets: $0.completedSets)
        }
    }

    /// Other Coach entry points may only have a compact legacy context.
    static func fromContext(_ muscles: [RecoveryAIMuscleInput]) -> [RecoveryAIMuscleInput] {
        Array(muscles.filter { $0.completedSets > 0 }.sorted {
            if $0.completedSets != $1.completedSets { return $0.completedSets > $1.completedSets }
            return $0.name < $1.name
        }.prefix(3))
    }
}

struct RecoveryCoachInboxDestinationView:
    View {
    var initialQuestion: String? = nil
    var submitInitialQuestion = false

    @EnvironmentObject private var health:
        HealthKitManager
    @EnvironmentObject private var session:
        AppSessionStore
    @EnvironmentObject private var strengthWorkout:
        StrengthWorkoutStore

    @StateObject private var sorenessStore =
        RecoverySorenessStore()
    @State private var recoverySnapshot =
        RecoveryTrendSnapshot.empty
    @State private var derivedSnapshot =
        RecoveryDerivedSnapshot.empty
    @State private var insight:
        RecoveryAIInsight?
    @State private var isLoading = false

    var body: some View {
        Group {
            if !session.hasPaidAccess {
                ContentUnavailableView(
                    recoveryAIText(
                        "ATHLTH Coach requires ATHLTH+",
                        "ATHLTH Coach krever ATHLTH+"
                    ),
                    systemImage:
                        "sparkles",
                    description:
                        Text(
                            recoveryAIText(
                                "ATHLTH Coach uses your recovery context to answer training questions.",
                                "ATHLTH Coach bruker restitusjonsdataene dine til å svare på treningsspørsmål."
                            )
                        )
                )
            } else {
                RecoveryCoachView(
                    context:
                        coachContext,
                    insight:
                        insight ??
                        fallbackInsight,
                    showsDoneButton:
                        false,
                    initialQuestion:
                        initialQuestion,
                    submitInitialQuestion:
                        submitInitialQuestion,
                    insightMostTrainedMuscles:
                        derivedSnapshot.statuses.map { status in
                            RecoveryAIMuscleInput(name: status.muscleGroup,
                                recoveryPercent: Int((status.readinessScore * 100).rounded()),
                                status: status.statusTitle, completedSets: status.completedSets)
                        }
                )
            }
        }
        .task(id: session.profile.userID) {
            sorenessStore.reloadFromStorage()
            await loadCoachContext()
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("athlth.dailyCheckInDidUpdate"))) { _ in
            sorenessStore.reloadFromStorage()
        }
    }

    private var coachContext:
        RecoveryAIContext {
        let now = Date()
        let sleepIsRecent = ATHLTHCoachHealthEvidence.valid(
            health.sleep.sleepEnd, now: now, maxAgeHours: 48
        )
        let hrvIsRecent = ATHLTHCoachHealthEvidence.valid(
            health.heart.hrvDate, now: now, maxAgeHours: 72
        )
        let restingIsRecent = ATHLTHCoachHealthEvidence.valid(
            health.heart.restingHeartRateDate, now: now, maxAgeHours: 72
        )
        let someSourceIsRecent = sleepIsRecent || hrvIsRecent || restingIsRecent
        var result = RecoveryAIContext(
            recoveryScore: someSourceIsRecent ? health.recovery.score : nil,
            recoveryState: someSourceIsRecent
                ? health.recovery.state.title : recoveryAIText(
                    "No recent measurements", "Ingen nyere målinger"
                ),
            recoveryDetail: someSourceIsRecent
                ? recoveryAIText(
                    "Locally calculated readiness. Individual measurements are dated and may be missing or stale.",
                    "Lokalt beregnet dagsform. Enkelte målinger er tidsstemplet og kan mangle eller være eldre."
                ) : recoveryAIText(
                    "Insufficient recent measurements for a current readiness assessment.",
                    "For få nyere målinger til å vurdere dagsformen i dag."
                ),
            sleepSeconds: sleepIsRecent && health.sleep.totalAsleep > 0
                ? health.sleep.totalAsleep : nil,
            baselineSleepSeconds: sleepIsRecent
                ? health.recovery.averageSleepDuration : nil,
            hrvMilliseconds: hrvIsRecent ? health.heart.hrvMilliseconds : nil,
            baselineHRVMilliseconds: hrvIsRecent
                ? health.recovery.baselineHRVMilliseconds : nil,
            restingHeartRate: restingIsRecent ? health.heart.restingHeartRate : nil,
            baselineRestingHeartRate: restingIsRecent
                ? health.recovery.baselineRestingHeartRate : nil,
            yesterdayTrainingMinutes:
                yesterdayTrainingMinutes,
            acuteTrainingMinutes:
                recoverySnapshot
                    .trainingLoad
                    .acuteMinutes,
            chronicWeeklyAverageMinutes:
                recoverySnapshot
                    .trainingLoad
                    .chronicWeeklyAverageMinutes,
            muscles:
                derivedSnapshot
                    .statuses
                    .sorted { $0.readinessScore < $1.readinessScore }
                    .prefix(10)
                    .map {
                        RecoveryAIMuscleInput(
                            name:
                                $0.muscleGroup,
                            recoveryPercent:
                                Int(
                                    (
                                        $0.readinessScore *
                                        100
                                    )
                                    .rounded()
                                ),
                            status:
                                $0.statusTitle,
                            completedSets:
                                $0.completedSets
                        )
                    },
            checkIn:
                RecoveryAICheckIn(
                    energy:
                        sorenessStore
                            .todayEnergy,
                    stress:
                        sorenessStore
                            .todayStress,
                    overallSoreness:
                        sorenessStore
                            .todayOverallSoreness,
                    motivation:
                        sorenessStore
                            .todayMotivation
                )
        )
        result.evidence = ATHLTHCoachHealthEvidence(
            capturedAt: ISO8601DateFormatter().string(from: now),
            sleepEndedAt: ATHLTHCoachHealthEvidence.iso(health.sleep.sleepEnd),
            hrvSampledAt: ATHLTHCoachHealthEvidence.iso(health.heart.hrvDate),
            restingPulseSampledAt:
                ATHLTHCoachHealthEvidence.iso(health.heart.restingHeartRateDate)
        )
        return result
    }

    private var yesterdayTrainingMinutes:
        Double {
        let calendar =
            Calendar.current
        guard let yesterday =
                calendar.date(
                    byAdding: .day,
                    value: -1,
                    to: Date()
                )
        else {
            return 0
        }

        return recoverySnapshot.days
            .first {
                calendar.isDate(
                    $0.date,
                    inSameDayAs:
                        yesterday
                )
            }?
            .trainingMinutes ??
            0
    }

    private var fallbackInsight:
        RecoveryAIInsight {
        RecoveryAIInsight(
            headline:
                health.recovery
                    .state.title,
            summary:
                health.recovery
                    .detail,
            factors: [
                RecoveryAIFactor(
                    title:
                        recoveryAIText(
                            "Sleep",
                            "Søvn"
                        ),
                    detail:
                        recoveryAIText(
                            "Compared with your recent baseline.",
                            "Sammenlignet med din nyere grunnlinje."
                        ),
                    impact:
                        "neutral"
                ),
                RecoveryAIFactor(
                    title: "HRV",
                    detail:
                        recoveryAIText(
                            "Compared with your recent baseline.",
                            "Sammenlignet med din nyere grunnlinje."
                        ),
                    impact:
                        "neutral"
                ),
                RecoveryAIFactor(
                    title:
                        recoveryAIText(
                            "Training load",
                            "Treningsbelastning"
                        ),
                    detail:
                        recoveryAIText(
                            "Based on your recent recorded training.",
                            "Basert på den siste registrerte treningen din."
                        ),
                    impact:
                        "neutral"
                )
            ],
            suggestion:
                RecoveryAISuggestion(
                    title:
                        recoveryAIText(
                            "Use today's signals",
                            "Bruk dagens signaler"
                        ),
                    subtitle:
                        recoveryAIText(
                            "Adjust as needed",
                            "Juster ved behov"
                        ),
                    reason:
                        health.recovery
                            .detail
                ),
            quickQuestions: [
                recoveryAIText(
                    "What should I train today?",
                    "Hva bør jeg trene i dag?"
                ),
                recoveryAIText(
                    "What matters most in my recovery data?",
                    "Hva er viktigst i restitusjonsdataene mine?"
                ),
                recoveryAIText(
                    "How should I plan tomorrow's workout?",
                    "Hvordan bør jeg planlegge morgendagens økt?"
                )
            ]
        )
    }

    @MainActor
    private func loadCoachContext()
        async {
        guard session.hasPaidAccess else {
            return
        }

        isLoading = true
        defer {
            isLoading = false
        }

        // Sync the locally authorized HealthKit data before deriving a
        // Coach snapshot. This operation does not contact the AI provider.
        await health.refreshAll()
        recoverySnapshot =
            await health
                .recoveryTrendSnapshot()

        derivedSnapshot =
            await RecoveryDerivedSnapshotBuilder
                .build(
                    history:
                        strengthWorkout
                            .workoutHistory,
                    sorenessRatings:
                        sorenessStore
                            .todayRatings,
                    activityLoad:
                        recoverySnapshot
                            .trainingLoad
                )

        // Build health context locally. Opening the chat never sends
        // it to an AI provider; only confirmed messages may do that.
        insight = nil
    }
}

struct RecoveryCoachView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session:
        AppSessionStore
    @EnvironmentObject private var strengthWorkout: StrengthWorkoutStore
    @EnvironmentObject private var goalStore: GoalStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var coachFavorites: LibraryFavoritesStore
    @EnvironmentObject private var health: HealthKitManager

    let context: RecoveryAIContext
    let insight: RecoveryAIInsight
    var showsDoneButton: Bool = true
    var initialQuestion: String? = nil
    var submitInitialQuestion = false
    var insightMostTrainedMuscles: [RecoveryAIMuscleInput]? = nil

    @State private var coachInsightExpanded = false

    @State private var didHandleIncomingQuestion = false
    @State private var incomingQuestionAwaitingConsent: String?
    @State private var question = ""
    @State private var messages:
        [RecoveryCoachMessage] = []
    @State private var quickQuestions:
        [String] = []
    @State private var isAsking = false
    @State private var errorMessage: String?
    @State private var didLoadConversation =
        false
    @State private var conversationOwnerID: UUID?
    @State private var proposalActionNotice: String?
    @State private var selectedCoachProposal: RecoveryCoachProposal?
    @State private var selectedChatPlan: ATHLTHCoachChatPlanDraft?
    @State private var selectedChatWorkout: ATHLTHCoachChatWorkoutDraft?
    @State private var selectedLocalPlanReview: ATHLTHCoachLocalPlanReview?
    @State private var showingCoachWorkoutBuilder = false
    @State private var showingCoachPlanBuilder = false
    @State private var activeQuickWizard: ATHLTHCoachQuickAction?
    @State private var pendingWizardPrompt: String?
    @State private var pendingWizardScope: ATHLTHCoachProgressScope?
    @State private var progressScopeForNextQuestion: ATHLTHCoachProgressScope?
    @State private var showingCoachPlanAdaptation = false
    @State private var showingCoachTrainingMemory = false
    @State private var trainingMemoryDraft = ""
    @State private var structuredMemoryDraft: ATHLTHCoachPreferences?
    @State private var trainingMemoryOwner: UUID?
    @State private var showingCoachWorkoutProfileReview = false
    @State private var pendingWorkoutCreationPrompt = ""
    @State private var showingCoachAddConfirmation = false
    @State private var saveCoachPlanAsTemplate = false
    @State private var shareHealthForNextQuestion = false
    @State private var pendingHealthQuestion: String?
    @State private var showingHealthShareConfirmation = false
    @State private var aiConsentApproved = false
    @State private var healthConsentApproved = false
    @State private var draftHealthPermission = false
    @State private var draftAutomaticHealthPermission = false
    @State private var showingCoachConsentSheet = false
    @State private var pendingShareAfterConsent = false

    private let service = RecoveryAIService()
    private let planAdaptationService = CoachPlanAdaptationService()
    private let bottomAnchorID =
        "athlth-recovery-coach-bottom"

    var body: some View {
        ZStack {
            ATHLTHPremiumCanvas(
                accent:
                    ATHLTHTheme
                        .vitality
                        .opacity(0.10)
            )

            VStack(spacing: 0) {
                coachConversationHero
                    .zIndex(2)

                // Keep Today's Insight anchored above the conversation while
                // chat history scrolls independently beneath it.
                coachPinnedInsight
                    .zIndex(2)

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(
                            alignment: .leading,
                            spacing: 14
                        ) {
                            if let proposalActionNotice {
                                Label(proposalActionNotice, systemImage: "checkmark.circle")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                                    .padding(11)
                                    .background(.white.opacity(0.95),
                                                in: RoundedRectangle(cornerRadius: 13))
                            }

                            if messages.isEmpty {
                                Text(
                                    recoveryAIText(
                                        "Ask a question to start a conversation. ATHLTH Coach remembers what you talk about on this device.",
                                        "Still et spørsmål for å starte en samtale. ATHLTH Coach husker det dere snakker om på denne enheten."
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    ATHLTHTheme
                                        .mutedText
                                )
                                .padding(
                                    .horizontal,
                                    4
                                )
                            } else {
                                ForEach(messages) {
                                    message in

                                    coachMessageBubble(
                                        message
                                    )
                                }
                            }

                            if isAsking {
                                HStack(
                                    spacing: 8
                                ) {
                                    ProgressView()
                                        .controlSize(
                                            .small
                                        )

                                    Text(
                                        recoveryAIText(
                                            "ATHLTH is thinking…",
                                            "ATHLTH tenker…"
                                        )
                                    )
                                    .font(.caption)
                                    .foregroundStyle(
                                        ATHLTHTheme
                                            .mutedText
                                    )
                                }
                                .padding(
                                    .horizontal,
                                    12
                                )
                                .padding(
                                    .vertical,
                                    10
                                )
                                .background(
                                    Color.white
                                        .opacity(0.72),
                                    in:
                                        RoundedRectangle(
                                            cornerRadius: 16,
                                            style: .continuous
                                        )
                                )
                            }

                            if let errorMessage {
                                Text(
                                    errorMessage
                                )
                                .font(.caption)
                                .foregroundStyle(
                                    .red
                                )
                                .padding(
                                    .horizontal,
                                    4
                                )
                            }

                            Color.clear
                                .frame(
                                    height: 1
                                )
                                .id(
                                    bottomAnchorID
                                )
                        }
                        .padding()
                        // Use the inspector's proposed width on the very
                        // first render, not the full iPad scene width.
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollDismissesKeyboard(
                        .interactively
                    )
                    .onChange(
                        of: messages.count
                    ) { _, _ in
                        withAnimation(
                            .easeOut(
                                duration:
                                    0.20
                            )
                        ) {
                            proxy.scrollTo(
                                bottomAnchorID,
                                anchor: .bottom
                            )
                        }
                    }
                    .onChange(
                        of: isAsking
                    ) { _, asking in
                        guard asking else {
                            return
                        }

                        withAnimation(
                            .easeOut(
                                duration:
                                    0.20
                            )
                        ) {
                            proxy.scrollTo(
                                bottomAnchorID,
                                anchor: .bottom
                            )
                        }
                    }
                    .task {
                        loadConversationIfNeeded()
                        // Allow the inspector to adopt its real width and
                        // load messages before choosing the initial offset.
                        await Task.yield()
                        proxy.scrollTo(
                            bottomAnchorID,
                            anchor: .bottom
                        )
                    }
                }
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity
                )
                .recoveryCoachLegacyConversationPanelChrome()
                .padding(
                    .horizontal,
                    4
                )
                .padding(.top, 0)
                .zIndex(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .safeAreaInset(
            edge: .bottom
        ) {
            coachComposer
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(
            .inline
        )
        .toolbar(
            .hidden,
            for: .navigationBar
        )
        .toolbar(
            .hidden,
            for: .tabBar
        )
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onEnded { gesture in
                    // NavigationBar is hidden for the Coach header. Restore
                    // the familiar iOS edge-back gesture without hijacking
                    // vertical chat scrolling or horizontal controls.
                    guard gesture.startLocation.x <= 32,
                          gesture.translation.width > 85,
                          abs(gesture.translation.height) <
                              gesture.translation.width * 0.65
                    else { return }
                    dismiss()
                }
        )
        .onAppear {
            loadConversationIfNeeded()
            loadCoachConsent()
            receiveIncomingQuestionIfNeeded()
        }
        .onChange(of: session.profile.userID) { _, _ in
            coachInsightExpanded = false
            messages = []
            quickQuestions = []
            question = ""
            errorMessage = nil
            didLoadConversation = false
            conversationOwnerID = nil
            trainingMemoryDraft = ""
            structuredMemoryDraft = nil
            trainingMemoryOwner = nil
            showingCoachTrainingMemory = false
            aiConsentApproved = false
            healthConsentApproved = false
            shareHealthForNextQuestion = false
            pendingHealthQuestion = nil
            pendingWizardPrompt = nil
            pendingWizardScope = nil
            progressScopeForNextQuestion = nil
            selectedCoachProposal = nil
            selectedChatPlan = nil
            selectedChatWorkout = nil
            selectedLocalPlanReview = nil
            loadConversationIfNeeded()
            loadCoachConsent()
        }
        .sheet(item: $selectedLocalPlanReview.keepingPresentedItemWhenInactive(scenePhase)) { review in
            ATHLTHCoachLocalPlanReviewView(review: review, ownerID: session.profile.userID) { notice in
                guard session.signedIn, conversationOwnerID == session.profile.userID else { return }
                messages.append(RecoveryCoachMessage(role: .assistant, text: notice))
                persistConversation()
                selectedLocalPlanReview = nil
            }
        }
        .sheet(item: $selectedChatWorkout.keepingPresentedItemWhenInactive(scenePhase)) { draft in
            ATHLTHCoachChatWorkoutPreview(draft: draft, ownerID: session.profile.userID) {
                guard session.signedIn, conversationOwnerID == session.profile.userID else { return }
                for index in messages.indices {
                    if let item = messages[index].workoutDrafts?.firstIndex(where: { $0.id == draft.id }) {
                        messages[index].workoutDrafts?[item].used = true
                    }
                }
                persistConversation()
                selectedChatWorkout = nil
            }
        }
        .sheet(item: $selectedChatPlan.keepingPresentedItemWhenInactive(scenePhase)) { draft in
            ATHLTHCoachChatPlanPreview(draft: draft, ownerID: session.profile.userID) {
                proposalActionNotice = recoveryAIText("Plan added to your training calendar.", "Planen er lagt til i treningskalenderen.")
                if let index = messages.firstIndex(where: { $0.chatPlanDraft?.id == draft.id }) {
                    messages[index].chatPlanDraft?.used = true
                    persistConversation()
                }
                selectedChatPlan = nil
            }
        }
        .sheet(isPresented: $showingCoachWorkoutBuilder.keepingPresentedWhenInactive(scenePhase)) {
            if let proposal = selectedCoachProposal,
               let prepared = ATHLTHCoachProposalBridge.workout(proposal) {
                WorkoutTemplateBuilderView(
                    initialTitle: prepared.title,
                    initialBlocks: prepared.resolvedWorkoutBlocks,
                    initialDurationOverrideMinutes: prepared.durationMinutes,
                    draftContext: "coach-workout-\(proposal.title)",
                    onAddStandalone: { reviewed in
                        var scheduled = reviewed
                        scheduled.scheduledStart = Date()
                        session.addStandalonePlannedSession(scheduled)
                        proposalActionNotice = recoveryAIText(
                            "Edited workout added to today.",
                            "Redigert økt lagt til i dag."
                        )
                        return true
                    }
                )
            }
        }
        .sheet(item: $activeQuickWizard.keepingPresentedItemWhenInactive(scenePhase), onDismiss: { if scenePhase == .active { deliverQuickWizardResult() } }) { action in
            switch action {
            case .createWorkout:
                ATHLTHCoachWorkoutWizardView { prompt in
                    pendingWizardPrompt = prompt
                    pendingWizardScope = nil
                    activeQuickWizard = nil
                }
            case .postponeWorkout:
                ATHLTHCoachPostponeWizardView { notice in
                    proposalActionNotice = notice
                    activeQuickWizard = nil
                }
            case .createPlan:
                // Deliver through the same chat intake, not a separate generator.
                Color.clear.task {
                    pendingWizardPrompt = recoveryAIText("Create a training plan for me", "Lag en treningsplan til meg")
                    pendingWizardScope = nil
                    activeQuickWizard = nil
                }
            case .reviewProgress:
                ATHLTHCoachProgressWizardView { prompt, scope in
                    pendingWizardPrompt = prompt
                    pendingWizardScope = scope
                    activeQuickWizard = nil
                }
            }
        }
        .sheet(isPresented: $showingCoachTrainingMemory.keepingPresentedWhenInactive(scenePhase)) {
            NavigationStack {
                Form {
                    Section {
                        TextEditor(text: $trainingMemoryDraft)
                            .frame(minHeight: 160)
                    } header: {
                        Text(recoveryAIText("Training preferences", "Treningspreferanser"))
                    } footer: {
                        Text(recoveryAIText(
                            "Saved locally in your training profile. You choose when to include the notes in a question. Avoid private medical details.",
                            "Lagres lokalt i treningsprofilen. Du velger selv når notatene skal brukes i et spørsmål. Unngå private medisinske opplysninger."))
                    }
                    Section {
                        if let preferences = structuredMemoryDraft {
                            Text(preferences.description).font(.subheadline)
                            Button(recoveryAIText("Clear remembered preferences", "Slett huskede preferanser"), role: .destructive) {
                                structuredMemoryDraft = nil
                            }
                        } else {
                            Text(recoveryAIText("No remembered form preferences.", "Ingen huskede skjemapreferanser."))
                                .foregroundStyle(.secondary)
                        }
                    } header: {
                        Text(recoveryAIText("Remembered form choices", "Huskede skjemavalg"))
                    } footer: {
                        Text(recoveryAIText("Only confirmed choices from ATHLTH Coach forms are retained locally. Save to confirm deletion.",
                                            "Kun bekreftede valg fra ATHLTH Coach-skjemaer lagres lokalt. Lagre for å bekrefte sletting."))
                    }
                    Section {
                        Button(recoveryAIText("Add saved notes to my question", "Legg notatene til i spørsmålet")) {
                            guard trainingMemoryOwner == session.profile.userID, session.signedIn else { return }
                            let notes = ATHLTHCoachProfileNotesPolicy.coachContext(
                                profileNotes: ATHLTHTrainingProfile.load(userID: session.profile.userID).trainingNotes,
                                selectedByAthlete: true)
                            guard !notes.isEmpty else { return }
                            question = [question, notes].filter { !$0.isEmpty }.joined(separator: "\n\n")
                            showingCoachTrainingMemory = false
                        }
                    }
                }
                .navigationTitle(recoveryAIText("ATHLTH Coach memory", "Coach-hukommelse"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(recoveryAIText("Cancel", "Avbryt")) { showingCoachTrainingMemory = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(recoveryAIText("Save", "Lagre")) {
                            guard session.signedIn, trainingMemoryOwner == session.profile.userID else { return }
                            var profile = ATHLTHTrainingProfile.load(userID: session.profile.userID)
                            profile.trainingNotes = String(trainingMemoryDraft.prefix(700))
                            profile.coachPreferences = structuredMemoryDraft
                            profile.updatedAt = Date()
                            profile.save(userID: session.profile.userID)
                            showingCoachTrainingMemory = false
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingCoachPlanAdaptation.keepingPresentedWhenInactive(scenePhase)) {
            CoachPlanAdaptationView(initialNotes: question)
        }
        .sheet(isPresented: $showingCoachWorkoutProfileReview.keepingPresentedWhenInactive(scenePhase)) {
            ATHLTHCoachWorkoutRequestSheet(
                request: pendingWorkoutCreationPrompt,
                profile: ATHLTHTrainingProfile.load(
                    userID: session.profile.userID
                )
            ) { reviewedPrompt, includesInjury in
                // Adding injury details must go through the existing
                // per-question confirmation before the model sees them.
                if includesInjury { shareHealthForNextQuestion = true }
                Task { @MainActor in
                    await Task.yield()
                    requestAnswer(reviewedPrompt, reviewedWorkout: true)
                }
            }
        }
        .sheet(isPresented: $showingCoachPlanBuilder.keepingPresentedWhenInactive(scenePhase)) {
            if let proposal = selectedCoachProposal,
               let seed = ATHLTHCoachProposalBridge.planSeed(proposal) {
                AIProgramBuilderView(
                    mode: .generate,
                    seed: seed,
                    saveAsTemplateOnly: saveCoachPlanAsTemplate,
                    onProgramCreated: {
                        proposalActionNotice = saveCoachPlanAsTemplate
                            ? recoveryAIText("Plan saved in My Plans.", "Planen er lagret i Mine planer.")
                            : recoveryAIText("Plan added to your training calendar.", "Planen er lagt til i treningskalenderen.")
                        saveCoachPlanAsTemplate = false
                    }
                )
            }
        }
        .confirmationDialog(
            recoveryAIText("Add this workout", "Legg til økten"),
            isPresented: $showingCoachAddConfirmation,
            titleVisibility: .visible
        ) {
            Button(recoveryAIText("Add to today", "Legg til i dag")) {
                addCoachWorkout(dayOffset: 0)
            }
            Button(recoveryAIText("Add to tomorrow", "Legg til i morgen")) {
                addCoachWorkout(dayOffset: 1)
            }
            Button(recoveryAIText("Edit before adding", "Rediger før du legger til")) {
                showingCoachWorkoutBuilder = true
            }
            Button(recoveryAIText("Cancel", "Avbryt"), role: .cancel) {}
        } message: {
            Text(recoveryAIText(
                "This adds a separate planned session. It does not overwrite your active plan or save a copy to My Workouts.",
                "Dette legger til en separat planlagt økt. Aktiv plan endres ikke, og økten lagres ikke automatisk i Mine økter."
            ))
        }
        .sheet(
            isPresented: $showingCoachConsentSheet,
            onDismiss: {
                guard aiConsentApproved,
                      let pending = incomingQuestionAwaitingConsent
                else { return }
                incomingQuestionAwaitingConsent = nil
                requestAnswer(pending)
            }
        ) {
            coachConsentSheet
        }
        .alert(
            recoveryAIText(
                "Share health data with AI?",
                "Dele helsedata med AI?"
            ),
            isPresented: $showingHealthShareConfirmation
        ) {
            Button(
                recoveryAIText("Cancel", "Avbryt"),
                role: .cancel
            ) {
                pendingHealthQuestion = nil
                shareHealthForNextQuestion = false
            }
            Button(recoveryAIText("Share and send", "Del og send")) {
                guard let pending = pendingHealthQuestion else { return }
                pendingHealthQuestion = nil
                shareHealthForNextQuestion = false
                Task {
                    await ask(pending, shareHealthData: true)
                }
            }
        } message: {
            Text(
                recoveryAIText(
                    "This approval allows local health context for this question only. Automatic plan changes are disabled in private chat.",
                    "Godkjenningen gir tilgang til lokal helseinformasjon kun for dette spørsmålet. Automatiske planendringer er deaktivert i privat chat."
                )
            )
        }
    }


    // First-use opt-in for third-party AI; health sharing is a separate,
    // default-off choice, and must still be confirmed for each message.
    private var coachConsentSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 31, weight: .medium))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                        .frame(width: 65, height: 65)
                        .background(
                            ATHLTHTheme.accentSoft,
                            in: RoundedRectangle(cornerRadius: 21)
                        )

                    Text(recoveryAIText(
                        "Before you chat with ATHLTH Coach",
                        "Før du chatter med ATHLTH Coach"
                    ))
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .foregroundStyle(ATHLTHTheme.primaryText)

                    Text(recoveryAIText(
                        "Ordinary chat with ATHLTH Coach uses local Apple AI when available, with built-in ATHLTH guidance otherwise. Separate plan tools may still use an external provider.",
                        "Vanlig chat med ATHLTH Coach bruker lokal Apple AI når tilgjengelig, ellers innebygd veiledning fra ATHLTH. Separate planverktøy kan fortsatt bruke en ekstern leverandør."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 12) {
                        Label(
                            recoveryAIText(
                                "AI chat (required to use ATHLTH Coach)",
                                "AI-chat (nødvendig for å bruke ATHLTH Coach)"
                            ),
                            systemImage: "bubble.left.and.bubble.right.fill"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.primaryText)

                        Text(recoveryAIText(
                            "Choose 'Allow AI chat' to use ATHLTH Coach. Ordinary chat is processed on this device. You can decline without affecting other features.",
                            "Velg «Tillat AI-chat» for å bruke ATHLTH Coach. Vanlig chat behandles på denne enheten. Du kan avslå uten at andre funksjoner påvirkes."
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)

                        Divider()

                        Toggle(isOn: $draftHealthPermission) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(recoveryAIText(
                                    "Allow optional health-data sharing",
                                    "Tillat frivillig deling av helsedata"
                                ))
                                .font(.subheadline.weight(.semibold))

                                Text(recoveryAIText(
                                    "Sleep, HRV, resting heart rate, workout load, muscle recovery and check-in values. Off by default.",
                                    "Søvn, HRV, hvilepuls, treningsbelastning, muskelrestitusjon og innsjekk. Av som standard."
                                ))
                                .font(.caption)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                                .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(ATHLTHTheme.accentDeep)

                        Text(recoveryAIText(
                            "This does not send health metrics automatically. Health-related ATHLTH Coach actions require a separate confirmation for each question.",
                            "Dette sender ikke helsemålinger automatisk. ATHLTH Coach-funksjoner som bruker helseopplysninger krever egen bekreftelse for hvert spørsmål."
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .fixedSize(horizontal: false, vertical: true)

                        Divider()

                        Toggle(isOn: $draftAutomaticHealthPermission) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(recoveryAIText(
                                    "ATHLTH Coach · automatic health access",
                                    "ATHLTH Coach · automatisk helsetilgang"
                                ))
                                .font(.subheadline.weight(.semibold))

                                Text(recoveryAIText(
                                    "Separate ongoing health access is not enabled in this release. Existing permissions do not enable it automatically.",
                                    "Kontinuerlig helsetilgang er ikke aktivert i denne versjonen. Tidligere tillatelser aktiverer den ikke automatisk."
                                ))
                                .font(.caption)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                                .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(ATHLTHTheme.accentDeep)
                        .disabled(
                            !RecoveryCoachHealthSharingPreferences
                                .automaticTransferApprovedForRelease ||
                            !draftHealthPermission
                        )

                        if !RecoveryCoachHealthSharingPreferences
                            .automaticTransferApprovedForRelease {
                            Label(
                                recoveryAIText(
                                    "Not available yet. Automatic sharing remains blocked until the provider agreement, international transfers, retention and risk assessment have been verified.",
                                    "Ikke tilgjengelig ennå. Automatisk deling er sperret til databehandleravtale, overføring, lagring og risikovurdering er verifisert."
                                ),
                                systemImage: "lock.shield"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(17)
                    .background(
                        Color.white.opacity(0.94),
                        in: RoundedRectangle(cornerRadius: 21)
                    )

                    NavigationLink {
                        LegalDocumentView(kind: .privacy)
                    } label: {
                        Label(
                            recoveryAIText(
                                "Read the privacy policy",
                                "Les personvernerklæringen"
                            ),
                            systemImage: "doc.text"
                        )
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ATHLTHTheme.accentDeep)
                    }

                    Button {
                        saveCoachConsent()
                    } label: {
                        Text(recoveryAIText(
                            aiConsentApproved
                                ? "Save privacy choices"
                                : "Allow AI chat and continue",
                            aiConsentApproved
                                ? "Lagre personvernvalg"
                                : "Tillat AI-chat og fortsett"
                        ))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 51)
                        .background(
                            ATHLTHTheme.accentDeep,
                            in: RoundedRectangle(cornerRadius: 17)
                        )
                    }
                    .buttonStyle(.plain)

                    if aiConsentApproved {
                        Button(role: .destructive) {
                            revokeCoachConsent()
                        } label: {
                            Text(recoveryAIText(
                                "Withdraw AI permission",
                                "Trekk tilbake AI-tillatelsen"
                            ))
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                        }
                    } else {
                        Button {
                            showingCoachConsentSheet = false
                            dismiss()
                        } label: {
                            Text(recoveryAIText("Not now", "Ikke nå"))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(ATHLTHTheme.mutedText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(22)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(ATHLTHTheme.canvasTop)
            .navigationTitle(
                recoveryAIText("Privacy choices", "Personvernvalg")
            )
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled(!aiConsentApproved)
    }

    /// Messages from the Home composer are handled only after explicit Send.
    /// Keep the question visible during the consent flow, and never send
    /// anything merely because a grey placeholder or suggestion is displayed.
    @MainActor
    private func receiveIncomingQuestionIfNeeded() {
        guard !didHandleIncomingQuestion,
              let incoming = initialQuestion?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !incoming.isEmpty
        else { return }

        didHandleIncomingQuestion = true
        question = incoming
        guard submitInitialQuestion else { return }

        if aiConsentApproved {
            requestAnswer(incoming)
        } else {
            // After consenting, the sheet's onDismiss runs the same message
            // through the existing privacy and workout-review gates.
            incomingQuestionAwaitingConsent = incoming
        }
    }

    @MainActor
    private func loadCoachConsent() {
        let saved = RecoveryCoachConsentPreferences.load(
            userID: session.profile.userID
        )
        aiConsentApproved = saved != nil
        healthConsentApproved = saved?.healthSharingAllowed ?? false
        draftHealthPermission = healthConsentApproved
        draftAutomaticHealthPermission =
            RecoveryCoachHealthSharingPreferences.canAutomaticallyShare(
                userID: session.profile.userID
            )
        if !aiConsentApproved {
            showingCoachConsentSheet = true
        }
    }

    @MainActor
    private func saveCoachConsent() {
        let saved = RecoveryCoachConsentPreferences.approve(
            userID: session.profile.userID,
            healthSharingAllowed: draftHealthPermission
        )
        aiConsentApproved = true
        healthConsentApproved = saved.healthSharingAllowed

        // Save a distinct, versioned health-sharing choice. When the
        // compliance gate is closed, requested automatic access can only
        // become per-question access, never ongoing permission.
        let requestedMode: RecoveryCoachHealthSharingMode =
            !healthConsentApproved ? .off :
            draftAutomaticHealthPermission ? .automatic :
            .confirmEveryQuestion
        RecoveryCoachHealthSharingPreferences.save(
            userID: session.profile.userID,
            requestedMode: requestedMode
        )
        draftAutomaticHealthPermission =
            RecoveryCoachHealthSharingPreferences.canAutomaticallyShare(
                userID: session.profile.userID
            )

        if !healthConsentApproved {
            shareHealthForNextQuestion = false
            pendingHealthQuestion = nil
        } else if pendingShareAfterConsent {
            // Transfer still requires confirmation when the message is sent.
            shareHealthForNextQuestion = true
        }
        pendingShareAfterConsent = false
        showingCoachConsentSheet = false
    }

    @MainActor
    private func revokeCoachConsent() {
        RecoveryCoachConsentPreferences.revoke(
            userID: session.profile.userID
        )
        aiConsentApproved = false
        healthConsentApproved = false
        draftHealthPermission = false
        draftAutomaticHealthPermission = false
        shareHealthForNextQuestion = false
        pendingHealthQuestion = nil
        pendingShareAfterConsent = false
        showingCoachConsentSheet = false
        dismiss()
    }

    private var coachPinnedInsight: some View {
        VStack(spacing: 0) {
            if coachInsightExpanded {
                if context.recoveryScore != nil || !coachVisibleMuscles.isEmpty ||
                    context.sleepSeconds != nil || context.hrvMilliseconds != nil ||
                    context.restingHeartRate != nil {
                    // Fit the short card when possible. Only use an internal
                    // scroll view for large accessibility text / tight space.
                    ViewThatFits(in: .vertical) {
                        coachInsightCard.fixedSize(horizontal: false, vertical: true)
                        ScrollView {
                            coachInsightCard
                        }
                        .scrollIndicators(.visible)
                    }
                    .frame(maxHeight: 264)
                    .accessibilityLabel(recoveryAIText(
                        "Today's detailed insight", "Detaljer for dagens innsikt"
                    ))
                } else {
                    HStack(alignment: .top, spacing: 10) {
                        Text(recoveryAIText(
                            "No recovery measurements available. You can still ask training questions.",
                            "Ingen restitusjonsmålinger tilgjengelig. Du kan fortsatt stille spørsmål om trening."
                        ))
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        Spacer(minLength: 0)
                        collapseInsightButton
                    }
                    .padding(12)
                }
            } else {
                Button {
                    withAnimation(.easeInOut(duration: 0.20)) {
                        coachInsightExpanded = true
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "chart.bar.fill")
                            .font(.title3)
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(recoveryAIText("TODAY'S INSIGHT", "DAGENS INNSIKT"))
                                .font(.caption.weight(.bold))
                                .tracking(1)
                                .foregroundStyle(ATHLTHTheme.primaryText)
                            Text(context.recoveryScore.map {
                                recoveryAIText("Readiness \($0)", "Dagsform \($0)")
                            } ?? recoveryAIText("No measurements yet", "Ingen målinger ennå"))
                                .font(.caption)
                                .foregroundStyle(ATHLTHTheme.mutedText)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(recoveryAIText("Expand insight", "Utvid dagens innsikt"))
            }
        }
        .frame(maxWidth: 760)
        .padding(.horizontal, 17)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.95))
    }

    private var collapseInsightButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.20)) {
                coachInsightExpanded = false
            }
        } label: {
            Image(systemName: "chevron.up")
                .font(.caption.weight(.semibold))
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(recoveryAIText("Collapse insight", "Skjul dagens innsikt"))
    }

    // Symbol-only vector traced from the supplied ATHLTH brand artwork.
    // Keep the original proportions; the small badge does not include the wordmark.
    private var coachBrandMark: some View {
        let contours: [[(CGFloat, CGFloat)]] = [
            [
                (254, 3), (247, 0), (235, 1), (230, 4), (222, 14), (222, 16), (198, 63),
                (196, 65), (196, 67), (194, 69), (165, 128), (163, 130), (148, 161), (146, 163),
                (146, 165), (144, 167), (98, 257), (88, 266), (78, 270), (14, 270), (10, 271),
                (3, 276), (0, 283), (0, 290), (5, 299), (13, 303), (105, 303), (117, 300),
                (125, 295), (133, 287), (138, 276), (140, 274), (146, 260), (148, 258), (167, 219),
                (169, 217), (200, 155), (202, 153), (202, 151), (204, 149), (223, 110), (230, 103),
                (234, 101), (244, 101), (248, 103), (254, 109), (309, 237), (319, 246), (329, 249),
                (367, 249), (368, 248), (335, 176), (327, 156), (322, 147), (322, 145), (317, 136),
                (313, 125), (308, 116), (304, 105), (289, 74), (286, 65), (279, 52), (262, 12)
            ],
            [
                (211, 218), (212, 230), (224, 256), (228, 268), (260, 342), (272, 373), (276, 380),
                (282, 386), (288, 389), (300, 390), (311, 385), (320, 375), (359, 319), (368, 310),
                (377, 305), (383, 303), (469, 303), (475, 301), (482, 293), (483, 284), (481, 278),
                (478, 274), (469, 270), (358, 270), (346, 273), (337, 278), (326, 289), (308, 315),
                (302, 321), (299, 318), (292, 298), (289, 293), (278, 264), (253, 206), (249, 202),
                (242, 198), (229, 197), (221, 201), (215, 207)
            ]
        ]
        let scale: CGFloat = 25 / 483
        return Path { path in
            for contour in contours {
                guard let first = contour.first else { continue }
                path.move(to: CGPoint(x: first.0 * scale, y: first.1 * scale))
                for point in contour.dropFirst() {
                    path.addLine(to: CGPoint(x: point.0 * scale, y: point.1 * scale))
                }
                path.closeSubpath()
            }
        }
        .fill(Color.white)
        .frame(width: 25, height: 390 * scale)
    }

    private var coachConversationHero:
        some View {
        RecoveryCoachCompactHeader(
            title:
                "ATHLTH Coach",
            subtitle:
                recoveryAIText(
                    "Your personal ATHLTH Coach",
                    "Din personlige treningscoach"
                ),
            onBack: {
                dismiss()
            }
        ) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(
                                    red: 0.09,
                                    green: 0.12,
                                    blue: 0.18
                                ),
                                ATHLTHTheme
                                    .accentDeep
                            ],
                            startPoint:
                                .topLeading,
                            endPoint:
                                .bottomTrailing
                        )
                    )

                coachBrandMark
                    .accessibilityHidden(true)
            }
            .overlay {
                Circle()
                    .stroke(
                        Color.white
                            .opacity(0.86),
                        lineWidth: 1.4
                    )
            }
        } trailing: {
            Menu {
                Button {
                    requestAnswer(recoveryAIText("Review my active plan", "Gjennomgå treningsplanen min"))
                } label: {
                    Label(
                        recoveryAIText("Review active plan", "Gjennomgå aktiv plan"),
                        systemImage: "calendar.badge.clock"
                    )
                }
                .disabled(session.activePlan == nil)

                Button {
                    guard session.signedIn else { return }
                    trainingMemoryOwner = session.profile.userID
                    let profile = ATHLTHTrainingProfile.load(userID: session.profile.userID)
                    trainingMemoryDraft = profile.trainingNotes
                    structuredMemoryDraft = profile.coachPreferences
                    showingCoachTrainingMemory = true
                } label: {
                    Label(recoveryAIText("ATHLTH Coach memory", "Coach-hukommelse"), systemImage: "person.text.rectangle")
                }

                Button {
                    question = recoveryAIText(
                        "Review my last seven days of training using the available recorded data. Summarize consistency, progress, recovery and what to prioritize next week. Distinguish missing data from actual results.",
                        "Evaluer de siste syv dagene med trening ut fra tilgjengelige registrerte data. Oppsummer kontinuitet, fremgang, restitusjon og hva jeg bør prioritere neste uke. Skill manglende data fra faktiske resultater."
                    )
                } label: {
                    Label(recoveryAIText("Weekly review", "Ukesevaluering"), systemImage: "calendar")
                }

                Button(
                    role: .destructive
                ) {
                    messages
                        .removeAll()
                    quickQuestions =
                        contextAwareQuestions()
                    errorMessage = nil
                    RecoveryCoachConversationPersistence.delete(
                        userID: session.profile.userID
                    )
                } label: {
                    Label(
                        recoveryAIText(
                            "Start new conversation",
                            "Start ny samtale"
                        ),
                        systemImage:
                            "bubble.left.and.exclamationmark.bubble.right"
                    )
                }
            } label: {
                Image(
                    systemName:
                        "ellipsis"
                )
                .font(
                    .system(
                        size: 17,
                        weight: .bold
                    )
                )
                .foregroundStyle(ATHLTHTheme.primaryText)
                .frame(width: 42, height: 42)
                .background(Color.white.opacity(0.85), in: Circle())
                .overlay {
                    Circle()
                        .stroke(Color.primary.opacity(0.09), lineWidth: 0.8)
                }
            }
        }
    }

    @MainActor
    private func addCoachWorkout(dayOffset: Int) {
        guard let proposal = selectedCoachProposal,
              var workout = ATHLTHCoachProposalBridge.workout(proposal) else {
            proposalActionNotice = recoveryAIText(
                "Review the proposal in the editor before adding.",
                "Gjennomgå forslaget i øktbyggeren før du legger det til."
            )
            return
        }
        let date = Calendar.current.date(byAdding: .day, value: dayOffset, to: Date())
            ?? Date()
        workout.scheduledStart = dayOffset == 0 ? Date() :
            (Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: date) ?? date)
        session.addStandalonePlannedSession(workout)
        proposalActionNotice = recoveryAIText(
            "Added to your upcoming workouts.", "Lagt til blant dine kommende økter."
        )
    }

    private var coachInsightCard:
        some View {
        ATHLTHUnifiedCard {
            HStack(
                alignment: .center,
                spacing: 14
            ) {
                scoreBadge

                VStack(
                    alignment: .leading,
                    spacing: 3
                ) {
                    Text(
                        context
                            .recoveryState
                    )
                    .font(
                        .headline
                    )

                    Text(
                        context.recoveryDetail.isEmpty ? insight.summary
                            : context.recoveryDetail
                    )
                    .font(.caption)
                    .foregroundStyle(
                        .secondary
                    )
                    .lineLimit(2)
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
                }

                Spacer(minLength: 0)
                collapseInsightButton
            }
            .padding(.top, 2)

            HStack(spacing: 7) {
                coachMetricTile(
                    title:
                        recoveryAIText(
                            "Sleep",
                            "Søvn"
                        ),
                    value:
                        sleepValue,
                    icon:
                        "moon.fill",
                    tint:
                        .indigo
                )

                coachMetricTile(
                    title: "HRV",
                    value:
                        hrvValue,
                    icon:
                        "heart.fill",
                    tint:
                        .red
                )

                coachMetricTile(
                    title:
                        recoveryAIText(
                            "RHR",
                            "Hvilepuls"
                        ),
                    value:
                        restingHeartRateValue,
                    icon:
                        "heart.fill",
                    tint:
                        .pink
                )

                coachMetricTile(
                    title:
                        recoveryAIText(
                            "Load",
                            "Belastning"
                        ),
                    value:
                        loadValue,
                    icon:
                        "chart.bar.fill",
                    tint:
                        .green
                )
            }
            .padding(.top, 8)

            coachMuscleReadinessSection
                .padding(.top, 8)
        }
    }

    private var coachVisibleMuscles: [RecoveryAIMuscleInput] {
        insightMostTrainedMuscles ?? context.muscles
    }

    private var coachMuscleReadinessSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "figure.strengthtraining.traditional")
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                Text(recoveryAIText("MUSCLE RECOVERY · LAST 14 DAYS", "MUSKELRESTITUSJON · SISTE 14 DAGER"))
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                Spacer(minLength: 0)
            }

            if coachVisibleMuscles.isEmpty {
                Text(recoveryAIText(
                    "Not enough recorded muscle data in the last 14 days.",
                    "For lite registrerte muskeldata de siste 14 dagene."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                let ready = coachVisibleMuscles.filter { $0.recoveryPercent >= 90 }
                    .sorted { $0.recoveryPercent > $1.recoveryPercent }
                let rest = coachVisibleMuscles.filter { $0.recoveryPercent < 90 }
                    .sorted { $0.recoveryPercent < $1.recoveryPercent }
                coachRecoveryRows(recoveryAIText("READY TO TRAIN", "KLAR FOR TRENING"), muscles: Array(ready.prefix(2)))
                coachRecoveryRows(recoveryAIText("NEEDS RECOVERY", "TRENGER RESTITUSJON"), muscles: Array(rest.prefix(2)))
            }

            Text(recoveryAIText(
                "Estimated recovery based on logged training, not a medical assessment.",
                "Estimert restitusjon basert på registrert trening, ikke en medisinsk vurdering."
            ))
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 3)
    }

    @ViewBuilder
    private func coachRecoveryRows(_ title: String, muscles: [RecoveryAIMuscleInput]) -> some View {
        if !muscles.isEmpty {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(ATHLTHInsightsStyle.muted)
            ForEach(muscles, id: \.name) { muscle in
                HStack(spacing: 7) {
                    Circle().fill(ATHLTHMuscleRecoveryPresentation.tint(muscle.recoveryPercent))
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    Text(recoveryCoachMuscleName(muscle.name)).font(.caption)
                    Spacer(minLength: 4)
                    Text("\(muscle.recoveryPercent)%")
                        .font(.caption.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(ATHLTHMuscleRecoveryPresentation.tint(muscle.recoveryPercent))
                }
            }
        }
    }

    private var scoreBadge:
        some View {
        ZStack {
            Circle()
                .stroke(
                    Color.primary
                        .opacity(0.07),
                    lineWidth: 6
                )

            Circle()
                .trim(
                    from: 0,
                    to:
                        Double(
                            context
                                .recoveryScore ??
                            0
                        ) / 100
                )
                .stroke(
                    scoreTint,
                    style:
                        StrokeStyle(
                            lineWidth: 6,
                            lineCap: .round
                        )
                )
                .rotationEffect(
                    .degrees(-90)
                )

            Text(
                context
                    .recoveryScore
                    .map(String.init) ??
                "—"
            )
            .font(
                .system(
                    size: 19,
                    weight: .bold,
                    design: .rounded
                )
            )
        }
        .frame(
            width: 58,
            height: 58
        )
    }

    private func coachMetricTile(
        title: String,
        value: String,
        icon: String,
        tint: Color
    ) -> some View {
        VStack(
            alignment: .leading,
            spacing: 4
        ) {
            HStack(spacing: 4) {
                Image(
                    systemName: icon
                )
                .font(
                    .system(
                        size: 9,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    tint
                )

                Text(title)
                    .font(
                        .system(
                            size: 8.5,
                            weight: .medium
                        )
                    )
                    .foregroundStyle(
                        .secondary
                    )
                    .lineLimit(1)
            }

            Text(value)
                .font(
                    .system(
                        size: 12.5,
                        weight: .bold
                    )
                )
                .lineLimit(1)
                .minimumScaleFactor(
                    0.70
                )
        }
        .padding(
            .horizontal,
            8
        )
        .padding(
            .vertical,
            8
        )
        .frame(
            maxWidth: .infinity,
            alignment: .leading
        )
        .background(
            tint.opacity(0.055),
            in:
                RoundedRectangle(
                    cornerRadius: 12,
                    style: .continuous
                )
        )
    }

    private var coachComposer:
        some View {
        VStack(spacing: 8) {
            // Four quick actions remain visible even with a long chat history.
            ATHLTHCoachStarterActions(
                onSelect: { action in
                    if action == .createPlan {
                        requestAnswer(recoveryAIText("Create a training plan for me", "Lag en treningsplan til meg"))
                    } else if action == .createWorkout {
                        requestAnswer(recoveryAIText("Plan a workout for me today", "Planlegg en treningsøkt for meg i dag"))
                    } else { activeQuickWizard = action }
                },
                isDisabled: isAsking
            )

            HStack(spacing: 9) {
                TextField(
                    recoveryAIText(
                        "Ask ATHLTH Coach…",
                        "Spør ATHLTH Coach…"
                    ),
                    text: $question,
                    axis: .vertical
                )
                .lineLimit(1...4)
                .submitLabel(.send)
                .onSubmit {
                    requestAnswer(question)
                }
                .padding(
                    .horizontal,
                    15
                )
                .padding(
                    .vertical,
                    11
                )
                .background(
                    Color.white
                        .opacity(0.93),
                    in:
                        RoundedRectangle(
                            cornerRadius: 20,
                            style: .continuous
                        )
                )
                .overlay {
                    RoundedRectangle(
                        cornerRadius: 20,
                        style: .continuous
                    )
                    .stroke(
                        Color.white
                            .opacity(0.92),
                        lineWidth: 0.8
                    )
                }
                .shadow(
                    color:
                        ATHLTHTheme
                            .accentDeep
                            .opacity(0.035),
                    radius: 8,
                    y: 3
                )

                Button {
                    requestAnswer(question)
                } label: {
                    Image(
                        systemName:
                            "arrow.up"
                    )
                    .font(
                        .system(
                            size: 15,
                            weight: .bold
                        )
                    )
                    .foregroundStyle(
                        .white
                    )
                    .frame(
                        width: 44,
                        height: 44
                    )
                    .background(
                        RecoveryCoachGold.light,
                        in: Circle()
                    )
                }
                .buttonStyle(.plain)
                .disabled(
                    question
                        .trimmingCharacters(
                            in:
                                .whitespacesAndNewlines
                        )
                        .isEmpty ||
                    isAsking
                )
                .opacity(
                    question
                        .trimmingCharacters(
                            in:
                                .whitespacesAndNewlines
                        )
                        .isEmpty
                        ? 0.45
                        : 1
                )
            }
            .padding(
                .horizontal,
                14
            )
        }
        .padding(
            .vertical,
            9
        )
        .recoveryCoachLegacyConversationComposerChrome()
    }

    @ViewBuilder
    private func coachMessageBubble(
        _ message: RecoveryCoachMessage
    ) -> some View {
        if message.planIntake?.submitted == true || message.workoutIntake?.submitted == true {
            Text(recoveryAIText("Form submitted", "Skjema sendt"))
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 36)
        } else {
        HStack(alignment: .bottom) {
            if message.role == .user {
                Spacer(
                    minLength: 54
                )
            }

            if message.role == .assistant {
                Image(
                    systemName: "sparkles"
                )
                .font(
                    .system(
                        size: 12,
                        weight: .semibold
                    )
                )
                .foregroundStyle(
                    .white
                )
                .frame(
                    width: 28,
                    height: 28
                )
                .background(
                    Color(
                        red: 0.11,
                        green: 0.14,
                        blue: 0.20
                    ),
                    in: Circle()
                )
            }

            VStack(
                alignment:
                    message.role == .user
                        ? .trailing
                        : .leading,
                spacing: 4
            ) {
                Text(message.text)
                    .font(.subheadline)
                    .foregroundStyle(
                        message.role == .user
                            ? Color.white
                            : ATHLTHTheme
                                .primaryText
                    )
                    .lineSpacing(3)
                    .fixedSize(
                        horizontal: false,
                        vertical: true
                    )
                    .padding(
                        .horizontal,
                        15
                    )
                    .padding(
                        .vertical,
                        11
                    )
                    .background(
                        message.role == .user
                            ? AnyShapeStyle(
                                LinearGradient(
                                    colors: [
                                        RecoveryCoachGold.deep,
                                        RecoveryCoachGold.light
                                    ],
                                    startPoint:
                                        .topLeading,
                                    endPoint:
                                        .bottomTrailing
                                )
                            )
                            : AnyShapeStyle(
                                Color.white
                                    .opacity(0.96)
                            ),
                        in:
                            RoundedRectangle(
                                cornerRadius: 20,
                                style:
                                    .continuous
                            )
                    )
                    .overlay {
                        if message.role != .user {
                            RoundedRectangle(
                                cornerRadius: 20,
                                style: .continuous
                            )
                            .stroke(
                                Color.white
                                    .opacity(0.92),
                                lineWidth: 0.8
                            )
                        }
                    }
                    .shadow(
                        color:
                            message.role == .user
                                ? RecoveryCoachGold.deep
                                    .opacity(0.10)
                                : ATHLTHTheme
                                    .accentDeep
                                    .opacity(0.04),
                        radius: 8,
                        y: 3
                    )

                if let planID = message.planReviewPlanID,
                   message.role == .assistant,
                   messages.last(where: { $0.planReviewPlanID != nil })?.id == message.id {
                    coachInlinePlanReview(
                        planID: planID,
                        version: message.planReviewPlanVersion
                    )
                }

                if let intake = message.planIntake, message.role == .assistant, intake.submitted {
                    Text(recoveryAIText("Form submitted", "Skjema sendt"))
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                } else if let intake = message.planIntake, message.role == .assistant {
                    ATHLTHCoachChatPlanIntakeCard(
                        intake: intake,
                        onChange: { updated in
                            guard conversationOwnerID == session.profile.userID, session.signedIn,
                                  let index = messages.firstIndex(where: { $0.id == message.id }) else { return }
                            messages[index].planIntake = updated
                            persistConversation()
                        },
                        onGenerate: { confirmed in
                            generateChatPlan(confirmed, messageID: message.id)
                        }
                    )
                }
                if let review = message.localPlanReview, message.role == .assistant {
                    Button {
                        selectedLocalPlanReview = review
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "calendar.badge.clock").foregroundStyle(ATHLTHTrainDesign.bronze)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(recoveryAIText("PLAN REVIEW", "PLANGJENNOMGANG")).font(.caption2).foregroundStyle(.secondary)
                                Text(review.title).font(.headline)
                                Text(recoveryAIText("Open findings and proposals", "Åpne funn og forslag")).font(.caption)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }.padding(14).background(.white, in: RoundedRectangle(cornerRadius: 18))
                    }.buttonStyle(.plain)
                }
                if let intake = message.workoutIntake, message.role == .assistant {
                    ATHLTHCoachChatWorkoutIntakeCard(intake: intake, onChange: { updated in
                        guard session.signedIn, conversationOwnerID == session.profile.userID,
                              let index = messages.firstIndex(where: { $0.id == message.id }) else { return }
                        messages[index].workoutIntake = updated
                        persistConversation()
                    }, onGenerate: { confirmed in
                        generateChatWorkout(confirmed, messageID: message.id)
                    })
                }
                if let drafts = message.workoutDrafts, message.role == .assistant {
                    ForEach(drafts) { draft in
                        Button { selectedChatWorkout = draft } label: {
                            ATHLTHCoachChatWorkoutCard(draft: draft)
                        }.buttonStyle(.plain)
                    }
                }
                if let draft = message.chatPlanDraft, message.role == .assistant {
                    Button {
                        selectedChatPlan = draft
                    } label: {
                        ATHLTHCoachChatPlanCard(draft: draft)
                    }
                    .buttonStyle(.plain)
                }
                if let proposal = message.proposal, message.role == .assistant {
                    ATHLTHCoachProposalCard(
                        proposal: proposal,
                        onAdd: {
                            selectedCoachProposal = proposal
                            proposalActionNotice = nil
                            if proposal.isWorkout {
                                showingCoachAddConfirmation = true
                            } else {
                                saveCoachPlanAsTemplate = false
                                showingCoachPlanBuilder = true
                            }
                        },
                        onSave: {
                            selectedCoachProposal = proposal
                            proposalActionNotice = nil
                            if proposal.isWorkout {
                                if let workout = ATHLTHCoachProposalBridge.workout(proposal) {
                                    _ = session.saveSharedWorkout(workout)
                                    proposalActionNotice = recoveryAIText(
                                        "Saved in My Workouts.", "Lagret i Mine økter."
                                    )
                                } else {
                                    proposalActionNotice = recoveryAIText(
                                        "Review the workout before saving.",
                                        "Gjennomgå økten før lagring."
                                    )
                                }
                            } else {
                                saveCoachPlanAsTemplate = true
                                showingCoachPlanBuilder = true
                            }
                        }
                    )
                }

                Text(
                    message.createdAt
                        .formatted(
                            date: .omitted,
                            time: .shortened
                        )
                )
                .font(.caption2)
                .foregroundStyle(
                    .tertiary
                )
            }

            if message.role == .assistant {
                // Structured plan forms need more width than ordinary bubbles.
                // Retain the original breathing room for plain chat messages.
                Spacer(minLength: message.planIntake != nil || message.chatPlanDraft != nil ? 8 : 54)
            }
        }
        .frame(
            maxWidth: .infinity
        )
        }
    }

    @MainActor
    private func loadConversationIfNeeded() {
        guard !didLoadConversation else {
            return
        }
        guard session.signedIn else { return }
        didLoadConversation = true
        conversationOwnerID = session.profile.userID

        let currentSignature =
            try? RecoveryAIService
                .cacheSignature(
                    for: context
                )

        if let saved =
                RecoveryCoachConversationPersistence
                    .load(
                        userID:
                            session
                                .profile
                                .userID
                    ) {
            messages =
                saved.messages

            if saved.contextSignature ==
                currentSignature,
               !saved.quickQuestions.isEmpty {
                quickQuestions =
                    normalizedQuestions(
                        saved
                            .quickQuestions
                    )
            } else {
                quickQuestions =
                    contextAwareQuestions()
                persistConversation(
                    contextSignature:
                        currentSignature
                )
            }
        } else {
            quickQuestions =
                contextAwareQuestions()
            persistConversation(
                contextSignature:
                    currentSignature
            )
        }
    }

    @MainActor
    private func deliverQuickWizardResult() {
        guard let pendingWizardPrompt else { return }
        self.pendingWizardPrompt = nil
        progressScopeForNextQuestion = pendingWizardScope
        pendingWizardScope = nil
        if progressScopeForNextQuestion != nil {
            shareHealthForNextQuestion = true
        }
        question = pendingWizardPrompt
        requestAnswer(pendingWizardPrompt)
    }

    @MainActor
    private func requestAnswer(
        _ rawQuestion: String, reviewedWorkout: Bool = false
    ) {
        let clean = rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !isAsking else { return }

        guard aiConsentApproved,
              RecoveryCoachConsentPreferences.load(
                userID: session.profile.userID
              ) != nil
        else {
            pendingShareAfterConsent = false
            draftHealthPermission = false
            showingCoachConsentSheet = true
            return
        }

        if shareHealthForNextQuestion && !healthConsentApproved {
            pendingShareAfterConsent = true
            draftHealthPermission = false
            draftAutomaticHealthPermission = false
            showingCoachConsentSheet = true
            return
        }

        if RecoveryCoachHealthSharingPreferences.canAutomaticallyShare(
            userID: session.profile.userID
        ) {
            // Still blocked by the release-level compliance gate. Should
            // this ever be enabled, the user must have explicitly opted in
            // through the separate v2 privacy choice.
            Task {
                await ask(clean, shareHealthData: true)
            }
        } else if shareHealthForNextQuestion {
            pendingHealthQuestion = clean
            showingHealthShareConfirmation = true
        } else {
            Task {
                await ask(clean, shareHealthData: false)
            }
        }
    }

    @MainActor
    private func ask(
        _ rawQuestion: String,
        shareHealthData: Bool
    ) async {
        let clean =
            rawQuestion
                .trimmingCharacters(
                    in:
                        .whitespacesAndNewlines
                )

        guard !clean.isEmpty,
              !isAsking,
              aiConsentApproved,
              let currentConsent = RecoveryCoachConsentPreferences.load(
                  userID: session.profile.userID
              ),
              !shareHealthData || (
                  currentConsent.healthSharingAllowed &&
                  RecoveryCoachHealthSharingPreferences.effectiveMode(
                      userID: session.profile.userID
                  ) != .off
              )
        else {
            return
        }

        let requestOwnerID = session.profile.userID
        guard conversationOwnerID == requestOwnerID, session.signedIn else { return }
        let selectedScope = progressScopeForNextQuestion
        // Do not include unrelated past messages in a scoped review.
        let priorHistory = selectedScope == nil ? messages : []
        messages.append(
            RecoveryCoachMessage(
                role: .user,
                text: clean
            )
        )

        question = ""
        isAsking = true
        errorMessage = nil
        persistConversation()
        defer {
            isAsking = false
            progressScopeForNextQuestion = nil
            if selectedScope != nil {
                shareHealthForNextQuestion = false
            }
        }

        do {
            if ATHLTHCoachLocalGoalReview.isRequest(clean) {
                guard shareHealthData else {
                    messages.append(RecoveryCoachMessage(role: .assistant, text: recoveryAIText(
                        "Enable health/training for this question to review your personal goals.",
                        "Aktiver Helse/trening for dette spørsmålet for å gjennomgå dine personlige mål.")))
                    persistConversation()
                    return
                }
                let profile = ATHLTHTrainingProfile.load(userID: requestOwnerID)
                let report = ATHLTHCoachLocalGoalReview.render(goals: goalStore.activeGoals, profile: profile,
                    norwegian: ATHLTHLocalization.isNorwegian)
                messages.append(RecoveryCoachMessage(role: .assistant, text: report))
                persistConversation()
                return
            }
            if ATHLTHCoachLocalPlanReview.isMoveRequest(clean) {
                messages.append(RecoveryCoachMessage(role: .assistant, text: recoveryAIText(
                    "Choose the exact workout and a new date. Nothing moves before confirmation.",
                    "Velg hvilken økt og hvilken ny dato. Ingenting flyttes før du bekrefter.")))
                persistConversation()
                activeQuickWizard = .postponeWorkout
                return
            }
            if ATHLTHCoachLocalPlanReview.isReviewRequest(clean) {
                appendPrivatePlanReview()
                persistConversation()
                return
            }
            if ATHLTHCoachReadQuery.isRequest(clean) {
                guard shareHealthData else {
                    messages.append(RecoveryCoachMessage(role: .assistant,
                        text: recoveryAIText("Enable health/training for this question to search your recorded workouts. No history was accessed.",
                            "Aktiver Helse/trening for dette spørsmålet for å søke i registrerte økter. Ingen historikk er hentet.")))
                    persistConversation()
                    return
                }
                let readQuery = try await ATHLTHCoachReadRouter.query(clean)
                guard session.signedIn, session.profile.userID == requestOwnerID,
                      conversationOwnerID == requestOwnerID,
                      RecoveryCoachConsentPreferences.load(userID: requestOwnerID)?.healthSharingAllowed == true,
                      RecoveryCoachHealthSharingPreferences.effectiveMode(userID: requestOwnerID) != .off else { return }
                if let readQuery {
                    let records = try await coachReadRecords()
                    guard session.signedIn, session.profile.userID == requestOwnerID,
                          conversationOwnerID == requestOwnerID,
                          RecoveryCoachConsentPreferences.load(userID: requestOwnerID)?.healthSharingAllowed == true,
                          RecoveryCoachHealthSharingPreferences.effectiveMode(userID: requestOwnerID) != .off else { return }
                    messages.append(RecoveryCoachMessage(role: .assistant, text: ATHLTHCoachReadExecutor.render(
                        readQuery, records: records, norwegian: ATHLTHLocalization.isNorwegian)))
                } else {
                    messages.append(RecoveryCoachMessage(role: .assistant, text: recoveryAIText(
                        "That filter is not supported yet. Try a weekly report or runs over 5 km with average heart rate below 150.",
                        "Dette filteret støttes ikke ennå. Prøv en ukesrapport eller løpeøkter over 5 km med snittpuls under 150.")))
                }
                persistConversation()
                return
            }
            let priorPlanQuestion = priorHistory.last(where: { $0.role == .user })?.text
            let continuingPlanQuestion = priorHistory.last?.role == .assistant &&
                priorHistory.last?.planIntake == nil && priorHistory.last?.chatPlanDraft == nil &&
                priorPlanQuestion.map(ATHLTHCoachChatPlanIntake.isCreationRequest) == true
            if ATHLTHCoachChatPlanIntake.isCreationRequest(clean) || continuingPlanQuestion {
                let intake = ATHLTHCoachChatPlanIntake.prefilled(from:
                    continuingPlanQuestion ? (priorPlanQuestion ?? "") + "\n" + clean : clean,
                    preferences: ATHLTHTrainingProfile.load(userID: requestOwnerID).coachPreferences)
                messages.append(RecoveryCoachMessage(role: .assistant,
                    text: recoveryAIText(
                        "I'll prepare a real plan for you. Confirm or adjust these details first.",
                        "Jeg lager et konkret planutkast til deg. Bekreft eller juster opplysningene først."),
                    planIntake: intake))
                persistConversation()
                return
            }
            if ATHLTHCoachChatWorkoutIntake.isRequest(clean) {
                let intake = ATHLTHCoachChatWorkoutIntake.prefilled(from: clean,
                    preferences: ATHLTHTrainingProfile.load(userID: requestOwnerID).coachPreferences)
                messages.append(RecoveryCoachMessage(role: .assistant,
                    text: intake.forTogether == true ? recoveryAIText("Confirm a shared workout that suits both of you. Choose your partner and invitation settings in the workout editor.", "Bekreft en fellesøkt som passer begge. Velg treningspartner og invitasjonsinnstillinger i øktbyggeren.") : recoveryAIText("Confirm the workout details. I'll use your available library exercises.",
                                         "Bekreft øktdetaljene. Jeg bruker øvelsene som finnes i biblioteket ditt."),
                    workoutIntake: intake))
                persistConversation()
                return
            }
            // An explicit command to change an existing plan uses the real
            // plan-diff generator, not an ungrounded chat suggestion.
            if ATHLTHCoachPlanChatIntent.isAdjustmentRequest(
                clean, hasActivePlan: session.activePlan != nil
            ) {
                await respondToPlanChangeRequest(clean, sharingApproved: shareHealthData)
                guard session.signedIn, session.profile.userID == requestOwnerID else { return }
                persistConversation()
                return
            }

            let reply =
                try await service.ask(
                    clean,
                    context: shareHealthData &&
                        (selectedScope?.contains(.recovery) ?? true)
                        ? context : .withoutHealthData,
                    history: priorHistory,
                    shareHealthData: shareHealthData,
                    shareHealthAutomatically:
                        RecoveryCoachHealthSharingPreferences.canAutomaticallyShare(
                            userID: session.profile.userID
                        ),
                    coachStrengthContext: shareHealthData &&
                        (selectedScope?.contains(.strength) ?? true)
                        ? ATHLTHCoachStrengthIntelligence.snapshot(
                            from: strengthWorkout.workoutHistory,
                            windowDays: selectedScope?.windowDays ?? 56
                          )
                        : nil,
                    coachRunningContext: shareHealthData &&
                        (selectedScope?.contains(.running) ?? true)
                        ? ATHLTHCoachRunningIntelligence.snapshot(
                            from: ATHLTHRunningPerformanceHistory.load(
                                userID: session.profile.userID
                            ),
                            windowDays: selectedScope?.windowDays ?? 56
                          )
                        : nil,
                    coachTrainingContext: shareHealthData &&
                        (selectedScope == nil ||
                         selectedScope?.contains(.goals) == true ||
                         selectedScope?.contains(.plan) == true)
                        ? ATHLTHCoachTrainingContext.snapshot(
                            activePlan: selectedScope == nil ||
                                selectedScope?.contains(.plan) == true
                                ? session.activePlan : nil,
                            goals: selectedScope == nil ||
                                selectedScope?.contains(.goals) == true
                                ? goalStore.activeGoals : []
                          )
                        : nil
                )

            guard session.signedIn, session.profile.userID == requestOwnerID,
                  conversationOwnerID == requestOwnerID else { return }
            messages.append(
                RecoveryCoachMessage(
                    role: .assistant,
                    text: reply.answer,
                    proposal: reply.proposal
                )
            )

            let nextQuestions =
                normalizedQuestions(
                    reply
                        .quickQuestions
                )

            quickQuestions =
                nextQuestions.isEmpty
                    ? contextAwareQuestions()
                    : nextQuestions

            persistConversation()
        } catch {
            guard session.signedIn, session.profile.userID == requestOwnerID else { return }
            errorMessage =
                error.localizedDescription
            quickQuestions =
                contextAwareQuestions()
            persistConversation()
        }
    }

    @MainActor
    private func coachReadRecords() async throws -> [ATHLTHCoachReadRecord] {
        let owner = session.profile.userID
        let linked = strengthWorkout.workoutHistory
        let local = linked.filter { $0.isFinished && $0.healthMetrics.healthKitWorkoutUUID == nil }
            .map(SocialPublishableWorkout.init)
        let summaries = health.hasRequestedAuthorization ? try await health.workoutHistory() : []
        guard session.signedIn, session.profile.userID == owner else { throw CancellationError() }
        let imported = summaries.map { summary -> SocialPublishableWorkout in
            if let item = linked.first(where: { $0.healthMetrics.healthKitWorkoutUUID == summary.id }) {
                return SocialPublishableWorkout(strengthWorkout: item)
            }
            return SocialPublishableWorkout(summary: summary)
        }
        return (local + imported).map { item in
            let activity: ATHLTHCoachReadQuery.Activity
            switch item.activity {
            case .running: activity = .running
            case .walking: activity = .walking
            case .strength: activity = .strength
            default: activity = .all
            }
            return ATHLTHCoachReadRecord(id: item.id, activity: activity, date: item.startDate,
                seconds: item.duration, meters: item.distanceMeters, pulse: item.recordedAverageHeartRate)
        }
    }

    @MainActor
    private func generateChatPlan(_ intake: ATHLTHCoachChatPlanIntake, messageID: UUID) {
        guard session.signedIn, conversationOwnerID == session.profile.userID,
              aiConsentApproved, let index = messages.firstIndex(where: { $0.id == messageID }),
              messages[index].planIntake?.submitted == false else { return }
        guard let draft = ATHLTHCoachChatPlanFactory.makeDraft(intake, library: exerciseLibrary.selectableExercises,
            favoriteExerciseIDs: coachFavorites.coachExerciseIDs(for: session.profile.userID),
            excludedExerciseIDs: ATHLTHCoachPreferences.excludedIDs(for: session.profile.userID)) else {
            errorMessage = recoveryAIText("Check the plan choices. No plan was created.", "Kontroller planvalgene. Ingen plan ble opprettet.")
            return
        }
        var submitted = intake
        submitted.submitted = true
        messages[index].planIntake = submitted
        if intake.rememberPreferences == true {
            var profile = ATHLTHTrainingProfile.load(userID: session.profile.userID)
            var preferences = profile.coachPreferences ?? ATHLTHCoachPreferences()
            preferences.remember(intake)
            profile.coachPreferences = preferences
            profile.updatedAt = Date()
            profile.save(userID: session.profile.userID)
        }
        messages.append(RecoveryCoachMessage(role: .assistant,
            text: recoveryAIText("Your draft is ready. Open it to review the workouts and choose whether to use it.",
                                 "Planutkastet er klart. Åpne det for å gjennomgå øktene og velge om du vil bruke planen."),
            chatPlanDraft: draft))
        persistConversation()
    }

    @MainActor
    private func generateChatWorkout(_ intake: ATHLTHCoachChatWorkoutIntake, messageID: UUID) {
        guard session.signedIn, conversationOwnerID == session.profile.userID, aiConsentApproved,
              let index = messages.firstIndex(where: { $0.id == messageID }),
              messages[index].workoutIntake?.submitted == false else { return }
        let historyAllowed = CoachHistoryPermission.isEnabled(userID: session.profile.userID)
        let evidence = historyAllowed ? ATHLTHUniversalCoachPolicy.aerobicEvidence(workouts: health.workouts) : [:]
        let drafts = ATHLTHCoachChatWorkoutFactory.makeDrafts(intake, library: exerciseLibrary.selectableExercises,
            history: historyAllowed ? strengthWorkout.workoutHistory : [], aerobicEvidence: evidence,
            favoriteExerciseIDs: coachFavorites.coachExerciseIDs(for: session.profile.userID),
            excludedExerciseIDs: ATHLTHCoachPreferences.excludedIDs(for: session.profile.userID))
        guard drafts.count == intake.alternatives else {
            errorMessage = recoveryAIText("Not enough distinct suitable library workouts. Change the choices and try again.",
                "Fant ikke nok forskjellige økter med passende bibliotekøvelser. Juster valgene og prøv igjen.")
            return
        }
        var submitted = intake
        submitted.submitted = true
        messages[index].workoutIntake = submitted
        if intake.rememberPreferences == true {
            var profile = ATHLTHTrainingProfile.load(userID: session.profile.userID)
            var preferences = profile.coachPreferences ?? ATHLTHCoachPreferences()
            preferences.remember(intake)
            profile.coachPreferences = preferences
            profile.updatedAt = Date()
            profile.save(userID: session.profile.userID)
        }
        messages.append(RecoveryCoachMessage(role: .assistant,
            text: recoveryAIText("Open a workout to review it and choose when to add it.",
                "Åpne en økt for å se detaljene og velge når du vil legge den til."),
            workoutDrafts: drafts))
        errorMessage = nil
        persistConversation()
    }

    @ViewBuilder
    private func coachInlinePlanReview(planID: UUID, version: Int?) -> some View {
        if let proposed = session.pendingCoachPlanProposal,
           proposed.planID == planID, proposed.planVersion == version,
           let latestPlan = session.trainingPlan(withID: planID),
           proposed.isStillValid(for: latestPlan) {
            VStack(alignment: .leading, spacing: 11) {
                Label(
                    recoveryAIText("PLAN CHANGE · REVIEW", "PLANENDRING · GJENNOMGANG"),
                    systemImage: "calendar.badge.clock"
                )
                .font(.caption2.weight(.bold))
                .foregroundStyle(ATHLTHPlanDesign.accentInk)
                Text(proposed.headline)
                    .font(.headline)
                    .foregroundStyle(ATHLTHPlanDesign.ink)
                if !proposed.rationale.isEmpty {
                    Text(proposed.rationale)
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
                ForEach(proposed.changes) { change in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(change.title)
                            .font(.subheadline.weight(.semibold))
                        Text(change.summary)
                            .font(.caption)
                        if !change.reason.isEmpty {
                            Text(change.reason)
                                .font(.caption2)
                                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(ATHLTHPlanDesign.selectedSurface,
                                in: RoundedRectangle(cornerRadius: 13))
                }
                HStack(spacing: 8) {
                    Button {
                        session.dismissCoachPlanProposal()
                        proposalActionNotice = recoveryAIText(
                            "Proposed changes discarded. Your plan was not changed.",
                            "Endringsforslaget ble forkastet. Planen er ikke endret."
                        )
                    } label: {
                        Text(recoveryAIText("Keep plan", "Behold planen"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        if session.applyCoachPlanProposal(proposed) {
                            proposalActionNotice = recoveryAIText(
                                "Approved changes applied to your plan.",
                                "Godkjente endringer er lagt inn i planen."
                            )
                        } else {
                            proposalActionNotice = recoveryAIText(
                                "The plan changed; nothing was applied. Generate a fresh review.",
                                "Planen er endret; ingenting ble lagret. Be om ny gjennomgang."
                            )
                        }
                    } label: {
                        Text(recoveryAIText("Approve", "Godkjenn"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ATHLTHPlanDesign.accentInk)
                }
                Text(recoveryAIText(
                    "No change is saved before approval. Changes are checked against the current plan version.",
                    "Ingen endringer lagres uten godkjenning. Forslaget sjekkes mot riktig planversjon."
                ))
                .font(.caption2)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
            }
            .padding(13)
            .background(.white.opacity(0.98), in: RoundedRectangle(cornerRadius: 19))
        } else {
            Label(recoveryAIText(
                "This plan proposal is no longer active. Request a fresh review.",
                "Dette planforslaget er ikke lenger aktivt. Be om en ny gjennomgang."
            ), systemImage: "clock.arrow.circlepath")
            .font(.caption)
            .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
    }

    @MainActor
    private func respondToPlanChangeRequest(
        _ requestText: String, sharingApproved: Bool
    ) async {
        // An ambiguous edit never changes a workout on its own. Reopen the
        // deterministic review rather than forwarding to an external service.
        appendPrivatePlanReview()
    }

    @MainActor
    private func appendPrivatePlanReview() {
        guard let plan = session.activePlan else {
            messages.append(RecoveryCoachMessage(role: .assistant, text: recoveryAIText(
                "You have no active training plan to review.", "Du har ingen aktiv treningsplan å gjennomgå.")))
            return
        }
        let findings = ATHLTHPlanReviewAdvisor.inspect(plan)
        messages.append(RecoveryCoachMessage(role: .assistant, text: recoveryAIText(
            "I found \(findings.count) points to review in your planned schedule. Open the review to see the evidence and available proposals. Your plan has not changed.",
            "Jeg fant \(findings.count) punkter å gjennomgå i planoppsettet. Åpne gjennomgangen for å se grunnlaget og mulige endringer. Planen er ikke endret."),
            localPlanReview: ATHLTHCoachLocalPlanReview(plan: plan)))
    }

    private func normalizedQuestions(
        _ questions: [String]
    ) -> [String] {
        let asked =
            Set(
                messages
                    .filter {
                        $0.role == .user
                    }
                    .suffix(12)
                    .map {
                        $0.text
                            .trimmingCharacters(
                                in:
                                    .whitespacesAndNewlines
                            )
                            .lowercased()
                    }
            )

        var seen = Set<String>()
        var result: [String] = []

        for question in questions {
            let clean =
                question
                    .trimmingCharacters(
                        in:
                            .whitespacesAndNewlines
                    )
            let key =
                clean.lowercased()

            guard !clean.isEmpty,
                  !asked.contains(key),
                  seen.insert(key)
                    .inserted
            else {
                continue
            }

            result.append(clean)

            if result.count == 3 {
                break
            }
        }

        return result
    }

    private func contextAwareQuestions()
        -> [String] {
        var candidates =
            insight.quickQuestions

        if let sleep =
                context.sleepSeconds,
           let baseline =
                context
                    .baselineSleepSeconds,
           baseline > 0,
           sleep <
                baseline * 0.90 {
            candidates.insert(
                recoveryAIText(
                    "How should shorter sleep affect today's training?",
                    "Hvordan bør kortere søvn påvirke treningen i dag?"
                ),
                at: 0
            )
        }

        if let baseline =
                context
                    .chronicWeeklyAverageMinutes,
           baseline > 0,
           context
                .acuteTrainingMinutes >
                baseline * 1.30 {
            candidates.insert(
                recoveryAIText(
                    "Is my recent training load too high?",
                    "Er treningsbelastningen min for høy nå?"
                ),
                at: 0
            )
        }

        if let leastRecovered =
                context.muscles
                    .min(
                        by: {
                            $0.recoveryPercent <
                            $1.recoveryPercent
                        }
                    ),
           leastRecovered
                .recoveryPercent < 70 {
            candidates.insert(
                recoveryAIText(
                    "How should I train around my least recovered muscles?",
                    "Hvordan bør jeg trene med de minst restituerte musklene?"
                ),
                at: 0
            )
        }

        if let stress =
                context.checkIn.stress,
           stress >= 4 {
            candidates.insert(
                recoveryAIText(
                    "Should high stress change today's workout?",
                    "Bør høyt stress endre dagens økt?"
                ),
                at: 0
            )
        }

        candidates.append(
            recoveryAIText(
                "What should I prioritize for better recovery tonight?",
                "Hva bør jeg prioritere for bedre restitusjon i kveld?"
            )
        )
        candidates.append(
            recoveryAIText(
                "What is the most important signal in my data right now?",
                "Hva er det viktigste signalet i dataene mine akkurat nå?"
            )
        )

        return normalizedQuestions(
            candidates
        )
    }

    @MainActor
    private func persistConversation(
        contextSignature:
            String? = nil
    ) {
        guard session.signedIn,
              conversationOwnerID == session.profile.userID else { return }
        let signature =
            contextSignature ??
            (
                try? RecoveryAIService
                    .cacheSignature(
                        for: context
                    )
            )

        RecoveryCoachConversationPersistence
            .save(
                RecoveryCoachConversationState(
                    messages: messages,
                    quickQuestions:
                        quickQuestions,
                    contextSignature:
                        signature
                ),
                userID:
                    session.profile
                        .userID
            )
    }

    private var scoreTint:
        Color {
        guard let score =
                context.recoveryScore
        else {
            return .gray
        }

        switch score {
        case 80...:
            return .green
        case 60..<80:
            return .orange
        default:
            return .red
        }
    }

    private var sleepValue:
        String {
        guard let seconds =
                context.sleepSeconds
        else {
            return "—"
        }

        let minutes =
            Int(
                (
                    seconds /
                    60
                )
                .rounded()
            )

        return "\(minutes / 60)t \(minutes % 60)m"
    }

    private var hrvValue:
        String {
        context.hrvMilliseconds
            .map {
                "\(Int($0.rounded())) ms"
            } ??
        "—"
    }

    private var restingHeartRateValue:
        String {
        context.restingHeartRate
            .map {
                "\(Int($0.rounded())) bpm"
            } ??
        "—"
    }

    private var loadValue:
        String {
        let baseline =
            context
                .chronicWeeklyAverageMinutes

        guard let baseline,
              baseline > 0
        else {
            return "\(Int(context.acuteTrainingMinutes.rounded()))m"
        }

        return String(
            format:
                "%.1fx",
            context
                .acuteTrainingMinutes /
            baseline
        )
    }
}
