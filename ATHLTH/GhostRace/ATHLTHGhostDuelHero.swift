import SwiftUI

/// The first card during a Ghost Race: who leads, by how much, and what it
/// takes to win. Dark, large and calm so it reads at a glance outdoors.
struct ATHLTHGhostDuelHero: View {
    /// Nil before the race has started, during the warm-up.
    let state: ATHLTHGhostDuelState?
    let currentPace: Double?

    private static let night = Color(red: 0.05, green: 0.08, blue: 0.13)
    private static let ice = Color(red: 0.56, green: 0.80, blue: 1.0)
    private static let gold = Color(red: 0.96, green: 0.80, blue: 0.52)

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let state {
                headline(state)
                duel(state)
                if let you = state.runnerProgress { course(you: you, ghost: state.ghostProgress) }
                numbers(state)
            } else {
                Text("GHOST RACE").font(.caption2.weight(.semibold)).tracking(2.2).foregroundStyle(.white.opacity(0.75))
                Text(tr("The ghost is waiting at the start", "Ghosten venter på start"))
                    .font(.system(.title2, design: .serif).weight(.semibold))
                Text(tr("The race begins when the warm-up is over.", "Løpet begynner når oppvarmingen er over."))
                    .font(.subheadline).foregroundStyle(.white.opacity(0.85))
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                Self.night
                ATHLTHGhostArtwork(image: "GhostRaceHero", alignment: .top).opacity(0.34)
                LinearGradient(colors: [Self.night.opacity(0.30), Self.night.opacity(0.86)], startPoint: .top, endPoint: .bottom)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: ATHLTHTrainDesign.radius, style: .continuous))
        .accessibilityIdentifier("athlth-ghost-duel-hero")
    }

    private func headline(_ state: ATHLTHGhostDuelState) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("GHOST RACE").font(.caption2.weight(.semibold)).tracking(2.2).foregroundStyle(.white.opacity(0.75))
            Text(leaderText(state))
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint(state))
            if let gap = state.gapSeconds, gap.isFinite {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(abs(gap) < 60 ? "\(Int(abs(gap).rounded()))" : ATHLTHGhostDuelState.clock(abs(gap)))
                        .font(.system(size: 76, weight: .bold, design: .rounded))
                    Text(abs(gap) < 60 ? tr("sec", "sek") : "min").font(.title2.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                    Spacer(minLength: 0)
                    if let lead = state.leadMeters, lead.isFinite {
                        Text("\(Int(abs(lead).rounded())) m").font(.title2.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                    }
                }
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func leaderText(_ state: ATHLTHGhostDuelState) -> String {
        switch state.leader {
        case .runner: return state.finished ? tr("You won", "Du vant") : tr("You lead", "Du leder")
        case .ghost: return state.finished ? tr("\(state.opponent) won", "\(state.opponent) vant") : tr("\(state.opponent) leads", "\(state.opponent) leder")
        case .level: return tr("Neck and neck", "Jevnt løp")
        case nil: return tr("Waiting for GPS", "Venter på GPS")
        }
    }

    private func tint(_ state: ATHLTHGhostDuelState) -> Color {
        switch state.leader {
        case .runner: return Self.gold
        case .ghost: return Self.ice
        default: return .white
        }
    }

    /// Both times at the exact same place on the course.
    private func duel(_ state: ATHLTHGhostDuelState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                runner(tr("You", "Du"), ATHLTHGhostDuelState.clock(state.elapsed), Self.gold, leads: state.leader == .runner)
                runner(state.opponent, state.ghostSecondsHere.map(ATHLTHGhostDuelState.clock) ?? "—", Self.ice, leads: state.leader == .ghost)
            }
            Text(tr("Time at the same place", "Tid på samme sted"))
                .font(.caption).foregroundStyle(.white.opacity(0.75))
        }
    }

    private func runner(_ name: String, _ time: String, _ color: Color, leads: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 9, height: 9)
                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if leads { Image(systemName: "crown.fill").font(.caption).foregroundStyle(color) }
            }
            Text(time).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(leads ? 0.17 : 0.09), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func course(you: Double, ghost: Double?) -> some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width - 18, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.20)).frame(height: 5)
                Capsule().fill(Self.gold.opacity(0.75)).frame(width: width * you + 9, height: 5)
                if let ghost {
                    Circle().fill(Self.ice).frame(width: 18, height: 18)
                        .overlay { Circle().strokeBorder(Self.night, lineWidth: 2.5) }
                        .offset(x: width * ghost)
                }
                Circle().fill(Self.gold).frame(width: 18, height: 18)
                    .overlay { Circle().strokeBorder(Self.night, lineWidth: 2.5) }
                    .offset(x: width * you)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 20)
        .accessibilityHidden(true)
    }

    private func numbers(_ state: ATHLTHGhostDuelState) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if let target = state.targetMeters {
                number(tr("Left", "Igjen"), ATHLTHMetricText.kilometers(max(0, target - state.meters) / 1_000, digits: 2))
            } else {
                number(tr("Distance", "Distanse"), ATHLTHMetricText.kilometers(state.meters / 1_000, digits: 2))
            }
            number(tr("Pace now", "Fart nå"), currentPace.map { ATHLTHGhostDuelState.pace($0) + " /km" } ?? "—")
            if let pace = state.paceToWin {
                number(tr("Hold to win", "Hold for å vinne"), ATHLTHGhostDuelState.pace(pace) + " /km")
            } else if let finish = state.projectedFinishSeconds, !state.finished {
                number(tr("Est. finish", "Beregnet sluttid"), ATHLTHGhostDuelState.clock(finish))
            }
        }
    }

    private func number(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            Text(value).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
