import SwiftUI

/// Live race against a digital pacer while iPhone records the run.
struct ATHLTHSoloGhostLiveCard: View {
    @ObservedObject var recorder: IPhoneWorkoutStore

    private static let ice = Color(red: 0.36, green: 0.62, blue: 0.86)

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if let state = recorder.soloGhostLiveState(at: context.date) {
                VStack(alignment: .leading, spacing: 14) {
                    gap(state)
                    if let target = state.targetMeters { course(state, target: target) }
                    numbers(state)
                }
            } else {
                Label(tr("The ghost starts after the warm-up.", "Ghosten starter etter oppvarmingen."),
                      systemImage: "figure.cooldown")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
        }
        .accessibilityIdentifier("athlth-solo-ghost-live")
    }

    private func gap(_ state: IPhoneWorkoutStore.SoloGhostLiveState) -> some View {
        let seconds = Int(abs(state.gapSeconds).rounded())
        let ahead = state.gapSeconds >= 0
        return VStack(alignment: .leading, spacing: 2) {
            Text(seconds < 1 ? tr("Neck and neck", "Jevnt løp")
                 : ahead ? tr("You lead", "Du leder") : tr("The ghost leads", "Ghosten leder"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.mutedText)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(seconds) " + tr("sec", "sek"))
                    .font(.system(size: 42, weight: .bold, design: .rounded))
                    .foregroundStyle(seconds < 1 || ahead ? ATHLTHTrainDesign.bronze : Self.ice)
                Text("\(Int(abs(state.leadMeters).rounded())) m")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
            .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    /// Both runners on the same line from start to finish.
    private func course(_ state: IPhoneWorkoutStore.SoloGhostLiveState, target: Double) -> some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width - 22, 1)
            let you = min(max(state.meters / target, 0), 1)
            let ghost = min(max((state.meters - state.leadMeters) / target, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(ATHLTHTheme.surfaceStone).frame(height: 6)
                Capsule().fill(ATHLTHTrainDesign.bronze.opacity(0.35)).frame(width: width * you + 11, height: 6)
                marker("figure.run", Self.ice).offset(x: width * ghost)
                marker("figure.run", ATHLTHTrainDesign.bronze).offset(x: width * you)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 24)
        .accessibilityHidden(true)
    }

    private func marker(_ icon: String, _ color: Color) -> some View {
        Image(systemName: icon)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(color, in: Circle())
            .overlay { Circle().strokeBorder(ATHLTHTheme.card, lineWidth: 1.5) }
    }

    @ViewBuilder private func numbers(_ state: IPhoneWorkoutStore.SoloGhostLiveState) -> some View {
        VStack(spacing: 9) {
            line(tr("Ghost pace now", "Ghostens fart nå"), GhostTargetPaceFormatter.text(secondsPerKilometer: state.ghostPace) + " /km")
            if let finish = state.projectedFinishSeconds, let ghost = state.ghostFinishSeconds {
                line(tr("Your estimated finish", "Din beregnede sluttid"), time(finish))
                line(tr("Ghost finish", "Ghostens sluttid"), time(ghost))
            }
            if let pace = state.paceToWin {
                line(tr("Needed to win", "Dette må du holde for å vinne"), GhostTargetPaceFormatter.text(secondsPerKilometer: pace) + " /km", strong: true)
            }
        }
    }

    private func line(_ title: String, _ value: String, strong: Bool = false) -> some View {
        HStack {
            Text(title).foregroundStyle(ATHLTHTheme.mutedText)
            Spacer(minLength: 8)
            Text(value).fontWeight(strong ? .bold : .semibold).monospacedDigit()
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private func time(_ seconds: Double) -> String {
        let value = max(Int(seconds.rounded()), 0)
        return value >= 3_600 ? String(format: "%d:%02d:%02d", value / 3_600, value / 60 % 60, value % 60)
            : String(format: "%d:%02d", value / 60, value % 60)
    }
}
