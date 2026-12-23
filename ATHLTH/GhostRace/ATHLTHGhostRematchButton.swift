import SwiftUI

/// Race the same ghost again, or a slightly faster one.
struct ATHLTHGhostRematchButton: View {
    let setup: ATHLTHGhostRaceReport.Setup
    let targetMeters: Double?
    let ghostSeconds: Double
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var health: HealthKitManager
    @State private var destination: Destination?

    private enum Destination: Identifiable {
        case pacer(ATHLTHSoloGhostTemplate)
        case route(TrainingRoute, seconds: Double)
        case replay(UUID)

        var id: String {
            switch self {
            case .pacer(let template): return "pacer-\(template.id)"
            case .route(let route, let seconds): return "route-\(route.id)-\(seconds)"
            case .replay(let id): return "replay-\(id)"
            }
        }
    }

    private var isPacer: Bool { setup.sourceID == nil }
    private var route: TrainingRoute? {
        guard setup.strategyRaw != nil, let id = setup.sourceID else { return nil }
        return session.savedRoutes.first { $0.id == id }
    }
    private var replay: UUID? {
        guard setup.strategyRaw == nil, let id = setup.sourceID,
              health.workouts.contains(where: { $0.id == id }) else { return nil }
        return id
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private func open(fasterBy seconds: Double) {
        if let route {
            let kilometers = (targetMeters ?? 0) / 1_000
            destination = .route(route, seconds: max(60, ghostSeconds - seconds * kilometers))
        } else if let replay {
            destination = .replay(replay)
        } else if isPacer {
            destination = .pacer(ATHLTHSoloGhostTemplate(
                id: UUID(), name: "Ghost Race", paceSeconds: max(120, setup.paceSeconds - seconds),
                distanceMeters: setup.targetMeters, durationSeconds: setup.targetSeconds, pacePlan: setup.plan))
        }
    }

    var body: some View {
        if isPacer || route != nil || replay != nil {
            VStack(spacing: 8) {
                Button { open(fasterBy: 0) } label: {
                    Label(tr("Rematch", "Omkamp"), systemImage: "arrow.counterclockwise")
                        .font(.headline)
                        .foregroundStyle(ATHLTHTheme.card)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(ATHLTHTrainDesign.ink, in: RoundedRectangle(cornerRadius: 15))
                }
                .buttonStyle(.plain)
                // A recorded workout cannot be made faster.
                if replay == nil {
                    Button { open(fasterBy: 5) } label: {
                        Text(tr("Rematch with a ghost 5 sec/km faster", "Omkamp mot en ghost som er 5 sek/km raskere"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(ATHLTHTheme.surfaceStone, in: RoundedRectangle(cornerRadius: 13))
                    }
                    .buttonStyle(.plain)
                }
            }
            .sheet(item: $destination) { destination in
                NavigationStack {
                    Group {
                        switch destination {
                        case .pacer(let template):
                            ATHLTHSoloGhostPaceSetupView(fixedDistance: template.distanceMeters != nil,
                                                         onStarted: { self.destination = nil }, initialTemplate: template)
                        case .route(let route, let seconds):
                            TargetGhostSetupView(route: route, suggestedDurationSeconds: seconds,
                                                 preferredStrategy: setup.strategyRaw.flatMap(GhostTargetPacingStrategy.init(rawValue:)))
                        case .replay(let id):
                            GhostRaceHubView(personalCompetitionOnly: true, replayOnly: true,
                                             onStarted: { self.destination = nil }, preselectedWorkoutID: id)
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(tr("Close", "Lukk")) { self.destination = nil }
                        }
                    }
                }
            }
        }
    }
}
