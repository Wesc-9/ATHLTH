import SwiftUI

/// One sentence that explains the day's numbers in plain language.
enum ATHLTHDailyFormSentence {
    static func text(
        assessment: ATHLTHDailyFormPolicy.Assessment,
        state: RecoveryReadinessState,
        sleepSeconds: Double?,
        loadRatio: Double?
    ) -> String {
        func tr(_ en: String, _ no: String) -> String {
            ATHLTHLocalization.choose(english: en, norwegian: no)
        }
        guard assessment.recommendation != .unavailable else {
            return tr("There are not enough recent measurements yet.", "Det er ikke nok ferske målinger ennå.")
        }

        var facts: [String] = []
        if let sleepSeconds, sleepSeconds.isFinite, sleepSeconds > 0 {
            let duration = ATHLTHMetricText.duration(minutes: Int((sleepSeconds / 60).rounded()))
            facts.append(tr("You slept \(duration)", "Du sov \(duration)"))
        }
        let load = loadRatio.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        if let load {
            let level: String
            switch load {
            case ..<0.75: level = tr("low", "lav")
            case 0.75...1.25: level = tr("normal", "normal")
            case 1.25...1.5: level = tr("elevated", "økt")
            default: level = tr("high", "høy")
            }
            facts.append(facts.isEmpty
                ? tr("Your training load is \(level)", "Treningsbelastningen er \(level)")
                : tr("your training load is \(level)", "treningsbelastningen er \(level)"))
        }

        let advice: String
        switch assessment.recommendation {
        case .rest: advice = tr("Prioritize rest today.", "Prioriter hvile i dag.")
        case .lighter: advice = tr("Take it a little easier today.", "Ta det litt roligere i dag.")
        default:
            if state == .recover {
                advice = tr("Prioritize rest today.", "Prioriter hvile i dag.")
            } else if state == .takeItEasy || (load ?? 0) > 1.25 {
                advice = tr("Take it a little easier today.", "Ta det litt roligere i dag.")
            } else if state == .ready && load != nil {
                advice = tr("A good day for a demanding workout.", "Fin dag for en krevende økt.")
            } else {
                advice = tr("A good day for your planned training.", "Fin dag for planlagt trening.")
            }
        }
        guard !facts.isEmpty else { return advice }
        return facts.joined(separator: tr(" and ", " og ")) + ". " + advice
    }
}

/// Today's form as an ordinary row in the drawer, with the number where the
/// other rows show their count. A tap explains it. Health is observed here
/// only, not by the drawer.
struct ATHLTHSideMenuDailyForm: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var health: HealthKitManager
    @State private var checkIn: RecoverySorenessEntry?
    @State private var loadRatio: Double?
    @State private var showingExplanation = false
    @State private var showingDetails = false

    let accountID: UUID
    let textSize: CGFloat

    private var assessment: ATHLTHDailyFormPolicy.Assessment {
        let reliable = TrainTodayOverviewPolicy.reliableReadiness(
            health.recovery, sleepEnd: health.sleep.sleepEnd,
            hrvDate: health.heart.hrvDate,
            restingHeartRateDate: health.heart.restingHeartRateDate
        )
        return ATHLTHDailyFormPolicy.assess(entry: checkIn, measuredScore: reliable?.score)
    }

    private var title: String {
        ATHLTHLocalization.choose(english: "Daily form", norwegian: "Dagens form")
    }

    var body: some View {
        let current = assessment
        let state = current.displayState(measuredState: health.recovery.state)
        let score = current.displayScore
        Button { showingExplanation = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "heart")
                    .font(.system(size: 17, weight: .regular))
                    .frame(width: 24)
                Text(title)
                    .font(.system(size: textSize))
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    if score != nil {
                        Circle().fill(tint(state)).frame(width: 6, height: 6)
                    }
                    Text(score.map(String.init) ?? "–")
                        .font(.system(size: textSize, weight: .semibold))
                        .monospacedDigit()
                }
                .padding(.trailing, 4)
            }
            .foregroundStyle(ATHLTHSidebarPalette.ink.opacity(0.78))
            .padding(.horizontal, 12)
            .frame(
                maxWidth: .infinity,
                minHeight: dynamicTypeSize.isAccessibilitySize ? 64 : 46,
                alignment: .leading
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(ATHLTHSideMenuPressStyle())
        .accessibilityLabel(title)
        .accessibilityValue(score.map { "\($0)/100, \(state.title)" }
            ?? ATHLTHLocalization.choose(english: "Not available", norwegian: "Ikke tilgjengelig"))
        .accessibilityIdentifier("athlth-side-menu-daily-form")
        .popover(isPresented: $showingExplanation) {
            VStack(alignment: .leading, spacing: 10) {
                Text(sentence(current, state: state))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHSidebarPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Button(ATHLTHLocalization.choose(english: "See details", norwegian: "Se detaljer")) {
                    openDetails()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHSidebarPalette.gold)
                .frame(minHeight: 44)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 4)
            .frame(width: 260, alignment: .leading)
            .presentationCompactAdaptation(.popover)
        }
        .sheet(isPresented: $showingDetails) {
            ATHLTHReadinessExplanationSheet(
                recovery: health.recovery, sleep: health.sleep,
                heart: health.heart, assessment: current
            )
        }
        .task(id: accountID) {
            checkIn = RecoverySorenessStore(accountID: accountID).todayEntry
            guard health.hasRequestedAuthorization, !health.shouldDeferAutomaticHealthWork else { return }
            let trend = await health.recoveryTrendSnapshot(days: 14)
            guard !Task.isCancelled else { return }
            loadRatio = trend.trainingLoad.ratio
        }
    }

    private func sentence(_ current: ATHLTHDailyFormPolicy.Assessment,
                          state: RecoveryReadinessState) -> String {
        let recentSleep = health.sleep.sleepEnd.map {
            (0...48 * 3_600).contains(Date().timeIntervalSince($0))
        } ?? false
        return ATHLTHDailyFormSentence.text(
            assessment: current, state: state,
            sleepSeconds: recentSleep ? health.sleep.totalAsleep : nil,
            loadRatio: loadRatio
        )
    }

    private func openDetails() {
        showingExplanation = false
        Task { @MainActor in
            // Let the popover close before the sheet opens.
            try? await Task.sleep(for: .milliseconds(350))
            showingDetails = true
        }
    }

    private func tint(_ state: RecoveryReadinessState) -> Color {
        switch state {
        case .ready: return ATHLTHTheme.vitality
        case .balanced: return ATHLTHSidebarPalette.gold
        case .takeItEasy: return .orange
        case .recover: return .red
        case .buildingBaseline: return ATHLTHSidebarPalette.muted
        }
    }
}
