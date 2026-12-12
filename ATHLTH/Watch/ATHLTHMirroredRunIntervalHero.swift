import SwiftUI

/// Presentation-only interval focus; recording and phase transitions remain
/// exclusively owned by the Apple Watch HealthKit workout engine.
struct ATHLTHMirroredRunIntervalHero: View {
    let snapshot: WatchWorkoutLiveSnapshot

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var isPaused: Bool { snapshot.state == .paused }
    private var isRecovery: Bool {
        snapshot.runningInRecovery == true || snapshot.runningStepPhase == "recovery" ||
            snapshot.runningStepPhase == "rest"
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
            let metric = ATHLTHMirroredStepMetric.resolve(
                seconds: snapshot.runningStepRemainingSeconds, meters: snapshot.runningStepRemainingMeters,
                elapsed: snapshot.runningStepElapsedSeconds, running: snapshot.state == .running,
                age: tick.date.timeIntervalSince(snapshot.capturedAt)
            )
            let readout = display(metric)
            let rawProgress = snapshot.runningStepProgress ?? 0
            let progress = rawProgress.isFinite ? min(max(rawProgress, 0), 1) : 0
            VStack(spacing: 17) {
                HStack {
                    Label(phaseName, systemImage: phaseIcon)
                        .font(.caption.weight(.bold))
                        .tracking(1)
                    Spacer()
                    if let counter {
                        Text(counter)
                            .font(.caption.weight(.bold).monospacedDigit())
                    }
                }
                .foregroundStyle(Color.white.opacity(0.88))

                if snapshot.runningAwaitingMainStart == true {
                    Text(ATHLTHLocalization.choose(
                        english: "READY", norwegian: "KLAR"
                    ))
                    .font(.system(size: 54, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    Text(ATHLTHLocalization.choose(
                        english: "Start the main set when ready",
                        norwegian: "Start hoveddelen når du er klar"
                    ))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                } else {
                    ZStack {
                        Circle()
                            .stroke(.white.opacity(0.15), lineWidth: 9)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(.white, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: progress)
                        VStack(spacing: 2) {
                            Text(readout.value)
                                .font(.system(size: 66, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .minimumScaleFactor(0.55)
                                .lineLimit(1)
                                .contentTransition(.numericText(countsDown: true))
                            Text(readout.caption)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .font(.system(size: 11, weight: .bold))
                                .tracking(1)
                                .foregroundStyle(.white.opacity(0.78))
                        }
                        .padding(.horizontal, 16)
                        .foregroundStyle(.white)
                    }
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 252)
                    .accessibilityElement(children: .combine)
                }

                Text(snapshot.runningStepTitle ?? "")
                    .font(.system(size: 21, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                if let next = snapshot.runningNextStepTitle, !next.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.right.circle.fill")
                        Text(ATHLTHLocalization.choose(
                            english: "Next:", norwegian: "Neste:"
                        ) + " " + next)
                            .lineLimit(2)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                }
                if let all = snapshot.runningOverallProgress, all.isFinite {
                    ProgressView(value: min(max(all, 0), 1))
                        .tint(.white)
                    Text(ATHLTHLocalization.choose(
                        english: "Full workout", norwegian: "Hele økten"
                    ))
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.78))
                }
                if isPaused {
                    Label(ATHLTHLocalization.choose(
                        english: "Workout paused", norwegian: "Økten er pauset"
                    ), systemImage: "pause.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
            }
            .padding(21)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(
                    colors: backgroundColors,
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 27, style: .continuous)
            )
        }
        .transition(reduceMotion ? .opacity : .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.94)),
            removal: .opacity.combined(with: .scale(scale: 1.03))
        ))
    }

    private var phaseName: String {
        switch snapshot.runningStepPhase {
        case "warmup": return ATHLTHLocalization.choose(
            english: "WARM-UP", norwegian: "OPPVARMING")
        case "recovery", "rest": return ATHLTHLocalization.choose(
            english: "RECOVERY", norwegian: "PAUSE")
        case "cooldown": return ATHLTHLocalization.choose(
            english: "COOL-DOWN", norwegian: "NEDJOGGING")
        case "free": return ATHLTHLocalization.choose(english: "FREE", norwegian: "FRI")
        default: return ATHLTHLocalization.choose(
            english: "INTERVAL", norwegian: "DRAG")
        }
    }

    private var phaseIcon: String {
        isRecovery ? "pause.circle.fill" : (snapshot.kind == .walking ? "figure.walk" : "figure.run")
    }

    private var backgroundColors: [Color] {
        if ATHLTHTheme.isMidnight {
            return [isRecovery ? Color(red: 0.24, green: 0.34, blue: 0.45) : ATHLTHTheme.accent,
                    ATHLTHTheme.accentDeep]
        }
        return isRecovery
            ? [Color(red: 0.27, green: 0.34, blue: 0.36), Color(red: 0.12, green: 0.18, blue: 0.24)]
            : [Color(red: 0.48, green: 0.34, blue: 0.20), Color(red: 0.11, green: 0.10, blue: 0.15)]
    }

    private var counter: String? {
        if let ordinal = snapshot.runningIntervalOrdinal, let total = snapshot.runningIntervalTotal,
           ordinal > 0, ordinal <= total {
            if isRecovery {
                guard ordinal < total else { return nil }
                return ATHLTHLocalization.choose(english: "Next", norwegian: "Neste drag") +
                    " \(ordinal + 1) / \(total)"
            }
            return "\(ordinal) / \(total)"
        }
        guard let index = snapshot.runningStepIndex, let count = snapshot.runningStepCount,
              index >= 0, index < count, count > 1 else { return nil }
        return ATHLTHLocalization.choose(english: "Step", norwegian: "Del") + " \(index + 1) / \(count)"
    }

    private func display(_ metric: ATHLTHMirroredStepMetric) -> (value: String, caption: String) {
        let remaining = ATHLTHLocalization.choose(english: "REMAINING", norwegian: "GJENSTÅR")
        switch metric {
        case .remainingSeconds(let seconds):
            return (ATHLTHRunStepCountdown.display(seconds), remaining)
        case .remainingMeters(let meters):
            return (meters.formatted(.number.precision(.fractionLength(0))) + " m", remaining)
        case .elapsed(let seconds):
            return (ATHLTHRunStepCountdown.display(seconds),
                    ATHLTHLocalization.choose(english: "ELAPSED", norwegian: "MEDGÅTT"))
        case .open:
            return ("—", ATHLTHLocalization.choose(english: "OPEN STEP", norwegian: "ÅPEN DEL"))
        case .waiting:
            return ("—", ATHLTHLocalization.choose(english: "WAITING FOR WATCH", norwegian: "VENTER PÅ KLOKKEN"))
        }
    }
}
