import SwiftUI

/// Race the same digital pacer again, or a slightly faster one.
struct ATHLTHGhostRematchButton: View {
    let setup: ATHLTHGhostRaceReport.Setup
    @State private var template: ATHLTHSoloGhostTemplate?

    private func open(fasterBy seconds: Double) {
        template = ATHLTHSoloGhostTemplate(
            id: UUID(), name: "Ghost Race", paceSeconds: max(120, setup.paceSeconds - seconds),
            distanceMeters: setup.targetMeters, durationSeconds: setup.targetSeconds, pacePlan: setup.plan)
    }

    var body: some View {
        VStack(spacing: 8) {
            Button { open(fasterBy: 0) } label: {
                Label(ATHLTHLocalization.choose(english: "Rematch", norwegian: "Omkamp"), systemImage: "arrow.counterclockwise")
                    .font(.headline)
                    .foregroundStyle(ATHLTHTheme.card)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(ATHLTHTrainDesign.ink, in: RoundedRectangle(cornerRadius: 15))
            }
            .buttonStyle(.plain)
            Button { open(fasterBy: 5) } label: {
                Text(ATHLTHLocalization.choose(english: "Rematch with a ghost 5 sec/km faster",
                                               norwegian: "Omkamp mot en ghost som er 5 sek/km raskere"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(ATHLTHTheme.surfaceStone, in: RoundedRectangle(cornerRadius: 13))
            }
            .buttonStyle(.plain)
        }
        .sheet(item: $template) { template in
            NavigationStack {
                ATHLTHSoloGhostPaceSetupView(fixedDistance: template.distanceMeters != nil,
                                             onStarted: { self.template = nil }, initialTemplate: template)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) { self.template = nil }
                        }
                    }
            }
        }
    }
}
