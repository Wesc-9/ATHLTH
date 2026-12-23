import SwiftUI

/// The first Watch page during a Ghost Race: me against the ghost, with both
/// times at the same place on the course. Everything fits without scrolling.
struct WatchGhostDuelPage: View {
    @EnvironmentObject private var workout: WatchWorkoutManager
    let duel: ATHLTHGhostDuelState
    let onFinish: () -> Void

    static let night = Color(red: 0.035, green: 0.055, blue: 0.095)
    static let ice = Color(red: 0.58, green: 0.82, blue: 1.0)
    static let gold = Color(red: 0.97, green: 0.81, blue: 0.52)

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var paused: Bool { workout.state == .paused || workout.automaticPauseActive }

    private var tint: Color {
        switch duel.leader {
        case .runner: return Self.gold
        case .ghost: return Self.ice
        default: return .white
        }
    }

    var body: some View {
        GeometryReader { viewport in
            let compact = viewport.size.height < 205 || viewport.size.width < 190
            VStack(alignment: .leading, spacing: compact ? 3 : 6) {
                header(compact: compact)
                gap(compact: compact)
                if let you = duel.runnerProgress { course(you: you, ghost: duel.ghostProgress) }
                runner(tr("ME", "MEG"), duel.elapsed, nil, leads: duel.leader == .runner, compact: compact)
                runner(duel.opponent.uppercased(), duel.ghostSecondsHere, Self.ice, leads: duel.leader == .ghost, compact: compact)
                Spacer(minLength: 0)
                if duel.finished || workout.isNearVerifiedRouteFinish {
                    Button(action: onFinish) {
                        Label(tr("Finish workout", "Avslutt økten"), systemImage: "flag.checkered")
                            .font(.system(size: compact ? 11 : 13, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: compact ? 28 : 34)
                            .foregroundStyle(Self.night)
                            .background(Self.gold, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(tr("Requires confirmation", "Må bekreftes"))
                } else {
                    footer(compact: compact)
                }
            }
            .padding(.horizontal, compact ? 9 : 11)
            .padding(.vertical, compact ? 3 : 6)
            .frame(width: viewport.size.width, height: viewport.size.height, alignment: .topLeading)
        }
        .foregroundStyle(.white)
        .background(Self.night.ignoresSafeArea())
        .accessibilityIdentifier("athlth-watch-ghost-duel")
    }

    private func header(compact: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "flag.checkered").font(.system(size: 10, weight: .bold)).foregroundStyle(tint)
            Text(status).font(.system(size: 12, weight: .bold)).foregroundStyle(tint)
                .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 2)
            Button(action: onFinish) {
                Image(systemName: "stop.circle")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 34, height: compact ? 22 : 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Finish workout (confirmation required)", "Avslutt økten (må bekreftes)"))
        }
    }

    private var status: String {
        if paused { return tr("PAUSED", "PAUSE") }
        switch duel.leader {
        case .runner: return duel.finished ? tr("YOU WON", "DU VANT") : tr("YOU LEAD", "DU LEDER")
        case .ghost: return duel.finished ? tr("YOU LOST", "DU TAPTE") : tr("YOU ARE BEHIND", "DU LIGGER BAK")
        case .level: return tr("NECK AND NECK", "JEVNT LØP")
        case nil: return tr("WAITING FOR GPS", "VENTER PÅ GPS")
        }
    }

    private func gap(compact: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if let gap = duel.gapSeconds, gap.isFinite {
                Text(abs(gap) < 60 ? "\(Int(abs(gap).rounded()))" : ATHLTHGhostDuelState.clock(abs(gap)))
                    .font(.system(size: compact ? 36 : 52, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
                Text(abs(gap) < 60 ? tr("sec", "sek") : "min").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                Spacer(minLength: 2)
                if let lead = duel.leadMeters, lead.isFinite {
                    Text("\(Int(abs(lead).rounded())) m").font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                }
            } else {
                Text("—").font(.system(size: compact ? 36 : 52, weight: .bold, design: .rounded))
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .combine)
    }

    private func course(you: Double, ghost: Double?) -> some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width - 10, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22)).frame(height: 3)
                Capsule().fill(Self.gold.opacity(0.7)).frame(width: width * you + 5, height: 3)
                if let ghost { Circle().fill(Self.ice).frame(width: 10, height: 10).offset(x: width * ghost) }
                WatchRunnerDot(size: 13).offset(x: width * you - 1.5)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 13)
        .accessibilityHidden(true)
    }

    private func runner(_ name: String, _ seconds: Double?, _ color: Color?, leads: Bool, compact: Bool) -> some View {
        HStack(spacing: 6) {
            if let color { Circle().fill(color).frame(width: 10, height: 10) } else { WatchRunnerDot(size: 11) }
            Text(name).font(.system(size: compact ? 11 : 12, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            Text(seconds.map(ATHLTHGhostDuelState.clock) ?? "—")
                .font(.system(size: compact ? 18 : 23, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .padding(.horizontal, 9)
        .padding(.vertical, compact ? 2 : 5)
        .background(.white.opacity(leads ? 0.20 : 0.09), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint(tr("Time at the same place", "Tid på samme sted"))
    }

    private func footer(compact: Bool) -> some View {
        HStack(spacing: 6) {
            Text(String(format: "%.2f km", duel.meters / 1_000))
            Spacer(minLength: 2)
            if let pace = duel.paceToWin {
                Label(ATHLTHGhostDuelState.pace(pace), systemImage: "target")
                    .accessibilityLabel(tr("Pace needed to win", "Fart du må holde for å vinne") + " " + ATHLTHGhostDuelState.pace(pace))
                Spacer(minLength: 2)
            }
            Label(workout.hasFreshHeartRate ? "\(Int(workout.heartRate.rounded()))" : "—", systemImage: "heart.fill")
        }
        .font(.system(size: compact ? 11 : 12, weight: .semibold))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .foregroundStyle(.white.opacity(0.85))
    }
}
