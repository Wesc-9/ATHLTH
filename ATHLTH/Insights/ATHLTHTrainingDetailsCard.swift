import SwiftUI

/// Training analysis that answers "am I getting better?", shown in Train ›
/// Progress: running comparisons, reported effort and repetition tempo.
struct ATHLTHTrainingDetailsCard: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    @State private var effort: String?
    @State private var motion: ATHLTHMotionHistoryInsight?

    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("A closer look", "Se nærmere"))
                .font(.system(.title3, design: .serif).weight(.medium))
            NavigationLink {
                ATHLTHInsightsRunningPerformanceView()
            } label: {
                HStack {
                    Label(tr("Compare running workouts", "Sammenlign løpeøkter"), systemImage: "figure.run")
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let effort {
                Divider()
                detail(tr("How hard it felt", "Opplevd belastning"), icon: "gauge.with.dots.needle.50percent", text: effort)
            }
            if let motion {
                Divider()
                detail(tr("Repetition tempo", "Repetisjonstempo"), icon: "waveform.path", text: motionText(motion))
            }
        }
        .foregroundStyle(ATHLTHInsightsStyle.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .athlthInsightsSurface()
        .task(id: "\(session.profile.userID)|\(strength.workoutHistory.count)") { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("athlth.workoutFeedbackDidUpdate"))) { _ in
            refresh()
        }
    }

    private func detail(_ title: String, icon: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold))
            Text(text)
                .font(.subheadline)
                .foregroundStyle(ATHLTHInsightsStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func motionText(_ insight: ATHLTHMotionHistoryInsight) -> String {
        func seconds(_ value: Double) -> String { ATHLTHMetricText.decimal(value, digits: 1) + " s/rep" }
        var lines = [insight.exerciseName + ": " + seconds(insight.currentAverage)]
        if let previous = insight.previousAverage {
            lines.append(tr("Previous comparable set: ", "Forrige sammenlignbare sett: ") + seconds(previous))
        }
        if insight.slowerFinalReps {
            lines.append(tr("The last reps were slower. Tempo choice, technique and fatigue can all contribute.",
                            "De siste repetisjonene var langsommere. Valgt tempo, teknikk og tretthet kan spille inn."))
        }
        return lines.joined(separator: "\n")
    }

    private func refresh() {
        guard session.signedIn else {
            effort = nil
            motion = nil
            return
        }
        let account = session.profile.userID
        motion = strength.recordingAccountID == account
            ? ATHLTHMotionHistoryInsight.make(history: strength.workoutHistory) : nil
        let ratings = ATHLTHPostWorkoutFeedbackStore.entries(account: account)
            .filter { $0.finishedAt >= Date().addingTimeInterval(-28 * 86_400) }
            .compactMap(\.exertion)
        guard !ratings.isEmpty else {
            effort = nil
            return
        }
        let average = ATHLTHMetricText.decimal(Double(ratings.reduce(0, +)) / Double(ratings.count), digits: 1)
        effort = tr("Average \(average)/10 from \(ratings.count) workouts in the last 28 days.",
                    "Snitt \(average)/10 fra \(ratings.count) økter siste 28 dager.")
    }
}
