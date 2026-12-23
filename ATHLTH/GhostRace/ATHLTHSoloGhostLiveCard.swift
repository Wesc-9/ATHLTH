import SwiftUI

/// Live gap to a digital pacer while iPhone records the run.
struct ATHLTHSoloGhostLiveCard: View {
    @ObservedObject var recorder: IPhoneWorkoutStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if let state = recorder.soloGhostLiveState(at: context.date) {
                ATHLTHGhostLiveComparisonTable(
                    name: "Ghost " + GhostTargetPaceFormatter.text(secondsPerKilometer: state.ghostPace) + " /km",
                    distanceMeters: state.meters,
                    signedLeadMeters: state.leadMeters,
                    timeGapSeconds: state.gapSeconds
                )
            } else {
                Label(ATHLTHLocalization.choose(
                    english: "The ghost starts after the warm-up.",
                    norwegian: "Ghosten starter etter oppvarmingen."), systemImage: "figure.cooldown")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
        }
    }
}
