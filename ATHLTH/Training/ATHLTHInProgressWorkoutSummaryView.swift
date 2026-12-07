import SwiftUI

/// Presentational only. The existing recording owner supplies all rows,
/// segment timestamps and callbacks. No HealthKit session or timer is
/// started by this view. Show only after a verified exercise transition.
struct ATHLTHInProgressWorkoutSummaryView: View {
    struct Exercise: Identifiable {
        let id: UUID
        let title: String
        let symbol: String
        let detail: String
        let openDetails: (() -> Void)?
    }

    enum Row: Identifiable {
        case exercise(Exercise)
        case pause(id: UUID, seconds: TimeInterval, ongoing: Bool, betweenExercises: Bool)

        var id: String {
            switch self {
            case .exercise(let exercise): return "exercise-\(exercise.id.uuidString)"
            case .pause(let id, _, _, _): return "pause-\(id.uuidString)"
            }
        }
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let totals: ATHLTHInProgressWorkoutSummaryPolicy.Totals
    let rows: [Row]
    let metrics: [String]
    let upcoming: [String]
    let onAdd: (() -> Void)?
    let onStartNext: (() -> Void)?
    let onFinish: () -> Void
    var onMinimize: (() -> Void)? = nil
    var freeExerciseTitle: String? = nil
    var onAddFreeExercise: (() -> Void)? = nil
    var recordingPaused = false
    var onToggleRecordingPause: (() -> Void)? = nil
    var onReturnToWorkout: (() -> Void)? = nil
    var onAddWorkout: (() -> Void)? = nil
    var startNextLabel: String? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                summaryCard
                Text(tr("Completed", "Gjennomført"))
                    .font(ATHLTHTrainDesign.cardTitle)
                    .accessibilityAddTraits(.isHeader)
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(rows) { row in
                        switch row {
                        case .exercise(let exercise):
                            exerciseRow(exercise)
                        case .pause(_, let seconds, let ongoing, let betweenExercises):
                            let layout = dynamicTypeSize.isAccessibilitySize
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                                : AnyLayout(HStackLayout(spacing: 10))
                            layout {
                                Image(systemName: "timer").accessibilityHidden(true)
                                Text(ongoing
                                    ? (recordingPaused
                                        ? tr("Transition timer paused", "Overgangstid stoppet")
                                        : tr("Current transition", "Pågående pause"))
                                    : (betweenExercises
                                        ? tr("Between exercises", "Pause mellom øvelser")
                                        : tr("Exercise pause", "Pause i øvelsen")))
                                    .font(.subheadline)
                                if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                                Text(clock(seconds)).monospacedDigit()
                            }
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                            .padding(.vertical, 6)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .padding(15)
                .frame(maxWidth: .infinity, alignment: .leading)
                .athlthPremiumSurface(radius: 22)
                if !upcoming.isEmpty {
                    Text(tr("Upcoming", "Kommende øvelser"))
                        .font(.headline)
                    ForEach(upcoming.indices, id: \.self) { index in
                        Label(upcoming[index], systemImage: "list.bullet")
                            .font(.subheadline)
                    }
                }
                if let onAddFreeExercise, let freeExerciseTitle {
                    Button(action: onAddFreeExercise) {
                        Label(freeExerciseTitle, systemImage: "plus")
                            .font(.headline)
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(ATHLTHTheme.surfaceStone, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .disabled(recordingPaused)
                }
                if let onAddWorkout {
                    Button(action: onAddWorkout) {
                        Label(tr("Add workout or intervals", "Legg til økt eller intervaller"), systemImage: "square.stack.3d.up")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(ATHLTHTheme.surfaceStone, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .disabled(recordingPaused)
                }
                if let onAdd {
                    Button(action: onAdd) {
                        Label(tr("Add exercise", "Legg til øvelse"), systemImage: "plus")
                            .font(.headline)
                            .foregroundStyle(ATHLTHTrainDesign.bronze)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(ATHLTHTrainDesign.paper, in: RoundedRectangle(cornerRadius: 16))
                            .overlay {
                                RoundedRectangle(cornerRadius: 16)
                                    .strokeBorder(ATHLTHTrainDesign.rule, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .disabled(recordingPaused)
                }
            }
            .padding(16)
            .frame(maxWidth: ATHLTHTrainDesign.readingWidth)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(ATHLTHTrainDesign.ink)
        .background(ATHLTHTrainDesign.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) {
            summaryHeader
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(ATHLTHTrainDesign.canvas)
        }
        .safeAreaInset(edge: .bottom) {
            if let onStartNext {
                Button(action: onStartNext) {
                    Label(startNextLabel ?? tr("Start next exercise", "Start neste øvelse"), systemImage: "play.fill")
                        .font(.headline)
                        .foregroundStyle(ATHLTHTheme.featuredText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(ATHLTHTheme.primaryAction, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .disabled(recordingPaused)
                .opacity(recordingPaused ? 0.55 : 1)
                .padding(16)
                .background(ATHLTHTrainDesign.canvas)
            }
        }
        .accessibilityIdentifier("athlth-in-progress-workout-summary")
    }

    private var summaryHeader: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            if let onReturnToWorkout {
                Button(action: onReturnToWorkout) {
                    Image(systemName: "chevron.left")
                        .font(.headline)
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Return to workout", "Tilbake til økten"))
            } else if let onMinimize {
                Button(action: onMinimize) {
                    Image(systemName: "chevron.down")
                        .font(.headline)
                        .foregroundStyle(ATHLTHTrainDesign.bronze)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Minimize workout", "Legg ned økten"))
            }
            Text(tr("Workout summary", "Øktsammendrag"))
                .font(.title2.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
            HStack(spacing: 8) {
            if let onToggleRecordingPause {
                Button(action: onToggleRecordingPause) {
                    Image(systemName: recordingPaused ? "play.fill" : "pause.fill")
                        .font(.headline)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(recordingPaused
                    ? tr("Resume workout", "Fortsett økten")
                    : tr("Pause workout", "Pause hele økten"))
            }
            Button(action: onFinish) {
                Text(tr("Finish", "Avslutt"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(Color(red: 0.72, green: 0.13, blue: 0.19), in: Capsule())
            }
            .buttonStyle(.plain)
            }
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Text(tr("TOTAL WORKOUT TIME", "TOTAL ØKTTID"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
                if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                Text(recordingPaused ? tr("Paused", "Pauset") : tr("In progress", "Pågående"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHTrainDesign.bronze)
            }
            Text(clock(totals.totalSeconds))
                .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .monospacedDigit()
            GeometryReader { proxy in
                let fraction = totals.totalSeconds.isFinite && totals.activeSeconds.isFinite && totals.totalSeconds > 0
                    ? min(1, max(0, totals.activeSeconds / totals.totalSeconds)) : 0
                HStack(spacing: 0) {
                    ATHLTHTrainDesign.gold.frame(width: proxy.size.width * CGFloat(fraction))
                    ATHLTHTrainDesign.paleGold
                }
                .clipShape(Capsule())
            }
            .frame(height: 7)
            .accessibilityHidden(true)
            layout {
                timeMetric(tr("Active training", "Aktiv trening"), totals.activeSeconds)
                if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                timeMetric(tr("Total rest", "Samlet pause"), totals.pauseSeconds)
            }
            if !metrics.isEmpty {
                Divider()
                Text(metrics.joined(separator: "  ·  "))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTrainDesign.secondary)
            }
        }
        .padding(16)
        .athlthPremiumSurface(radius: 22)
    }

    private func timeMetric(_ title: String, _ seconds: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            Text(clock(seconds)).font(.title3.weight(.semibold)).monospacedDigit()
        }
    }

    private func exerciseRow(_ exercise: Exercise) -> some View {
        Group {
            if let openDetails = exercise.openDetails {
                Button(action: openDetails) { exerciseLabel(exercise, expandable: true) }
                    .buttonStyle(.plain)
            } else {
                exerciseLabel(exercise, expandable: false)
            }
        }
    }

    private func exerciseLabel(_ exercise: Exercise, expandable: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: exercise.symbol)
                .font(.title3)
                .foregroundStyle(ATHLTHTrainDesign.bronze)
                .frame(width: 44, height: 44)
                .background(ATHLTHTrainDesign.paleGold, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(exercise.title).font(.subheadline.weight(.semibold))
                Text(exercise.detail).font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
            Spacer()
            if expandable { Image(systemName: "chevron.right").font(.caption.weight(.semibold)) }
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func clock(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0, seconds < Double(Int.max) else { return "—" }
        let value = Int(seconds)
        if value >= 3600 {
            return String(format: "%d:%02d:%02d", value / 3600, (value / 60) % 60, value % 60)
        }
        return String(format: "%02d:%02d", value / 60, value % 60)
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }
}
