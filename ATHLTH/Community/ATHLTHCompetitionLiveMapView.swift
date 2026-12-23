import SwiftUI
import MapKit

/// Privacy-first competition live map. Positions are sourced from the
/// original active iPhone workout; never starts a second GPS listener.
struct ATHLTHCompetitionLiveMapView: View {
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var phone: IPhoneWorkoutStore
    @Environment(\.scenePhase) private var scenePhase
    let tournament: ATHLTHTournamentRemote
    let userID: UUID
    let names: [UUID: String]
    var isAcceptedParticipant: Bool = false

    @State private var sharing = false
    @State private var positions: [ATHLTHCompetitionLivePosition] = []
    @State private var errorMessage: String?
    @State private var boundWorkoutID: UUID?

    private let cloud = ATHLTHCompetitionLivePositionCloud()

    private var canParticipate: Bool {
        session.signedIn && session.profile.userID == userID &&
            isAcceptedParticipant && tournament.status == "active" &&
            phone.recordingAccountID == userID &&
            (tournament.raceRules.endDate.map { Date() < $0 } ?? true)
    }

    private var eligibleToAttach: Bool {
        guard canParticipate, let start = raceStart,
              let active = phone.active, active.end == nil, !active.walking,
              active.runEnvironment == .outdoor,
              ATHLTHCompetitionLiveWindowPolicy.allowsWorkout(started: active.start,
                  signal: start, deadline: tournament.raceRules.endDate) else { return false }
        return active.competitionCapture == nil ||
            active.competitionCapture?.tournamentID == tournament.id
    }

    private var attached: Bool {
        eligibleToAttach && phone.active?.competitionCapture?.tournamentID == tournament.id
    }

    private var raceStart: Date? {
        tournament.raceSignalAt ?? tournament.startedAt
    }

    var body: some View {
        if isAcceptedParticipant && session.signedIn && session.profile.userID == userID &&
           (tournament.raceRules.allowOptInLiveLocation ||
            (tournament.raceRules.discipline == .laps &&
             tournament.raceRules.lapVerification == .gps)) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Konkurranse · live")
                    .font(.system(size: 22, design: .serif))
                    .foregroundStyle(ATHLTHArenaV3Style.ink)

                if tournament.status == "active" {
                    if attached {
                        Label("Knyttet til din aktive ATHLTH-økt",
                              systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                    } else {
                        Button {
                            attachExistingWorkout()
                        } label: {
                            Label("Koble til pågående treningsøkt",
                                  systemImage: "figure.run")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(ATHLTHArenaV3Style.gold)
                        .disabled(!eligibleToAttach)
                        Text("Start en utendørs økt fra Tren etter konkurransens startsignal. Koble den til her – samme opptak brukes i konkurransen.")
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                    }

                    if tournament.raceRules.discipline == .laps && attached {
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            HStack(spacing: 10) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                Text(phone.active?
                                     .competitionCapture?.lapSummary ??
                                     ATHLTHLocalization.choose(english: "0/\(tournament.raceRules.lapCount) laps", norwegian: "0/\(tournament.raceRules.lapCount) runder"))
                                    .font(.headline.monospacedDigit())
                            }
                            .foregroundStyle(ATHLTHArenaV3Style.gold)
                        }
                    }

                    if tournament.raceRules.allowOptInLiveLocation {
                        Toggle("Del min liveposisjon med deltakerne",
                               isOn: Binding(get: { sharing }, set: { enabled in
                                   if enabled, attached, scenePhase == .active, let id = phone.active?.id {
                                       boundWorkoutID = id
                                       sharing = true
                                   } else { sharing = false }
                               }))
                            .tint(ATHLTHArenaV3Style.gold)
                            .font(.subheadline)
                            .disabled(!attached)
                        Text("Frivillig. Kun deltakere som selv deler posisjonen, kan se hverandre. Posisjoner utløper automatisk etter 25 sekunder.")
                            .font(.caption)
                            .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        if sharing {
                            TimelineView(.periodic(from: .now, by: 2)) { clock in
                                let visible = positions.filter { position in
                                    ATHLTHCompetitionLiveWindowPolicy.freshPosition(
                                        timestamp: position.updatedAt, latitude: position.latitude,
                                        longitude: position.longitude, accuracy: position.accuracyMeters,
                                        maxAge: 25, now: clock.date)
                                }
                                if visible.isEmpty {
                                    Text("Venter på GPS-posisjoner…")
                                        .font(.caption)
                                } else {
                                    Map(initialPosition: .automatic) {
                                        ForEach(visible) { person in
                                            Marker(
                                                names[person.userID] ?? ATHLTHLocalization.choose(english: "Athlete", norwegian: "Utøver"),
                                                coordinate: CLLocationCoordinate2D(
                                                    latitude: person.latitude,
                                                    longitude: person.longitude
                                                )
                                            )
                                        }
                                    }
                                    .frame(height: 255)
                                    .clipShape(RoundedRectangle(cornerRadius: 15))
                                }
                            }
                        }
                    }
                } else {
                    Text("Liveposisjon vises bare under en aktiv konkurranse.")
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaV3Style.secondary)
                }
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .padding(15)
            .background(ATHLTHArenaV3Style.panel())
            .task(id: sharing) {
                guard sharing else { return }
                await publishUntilStopped()
            }
            .onChange(of: attached) { _, attached in if !attached { sharing = false; positions = [] } }
            .onChange(of: phone.active?.id) { _, id in
                if id != boundWorkoutID { sharing = false; positions = [] }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { sharing = false; positions = [] }
            }
            .onChange(of: session.profile.userID) { _, _ in sharing = false; positions = [] }
            .onChange(of: session.signedIn) { _, signedIn in
                if !signedIn { sharing = false; positions = [] }
            }
            .onDisappear {
                sharing = false
                positions = []
            }
        }
    }

    @MainActor
    private func attachExistingWorkout() {
        guard eligibleToAttach, let start = raceStart else {
            errorMessage = ATHLTHLocalization.choose(english: "Start an outdoor ATHLTH workout after the start signal.", norwegian: "Start en utendørs ATHLTH-økt etter startsignalet.")
            return
        }
        if phone.attachCompetition(
            tournamentID: tournament.id,
            startSignalAt: start,
            raceRules: tournament.raceRules
        ) {
            boundWorkoutID = phone.active?.id
            errorMessage = nil
        } else {
            errorMessage = ATHLTHLocalization.choose(english: "Could not link this workout to the competition.", norwegian: "Kunne ikke koble denne økten til konkurransen.")
        }
    }

    @MainActor
    private func publishUntilStopped() async {
        defer {
            positions = []
            sharing = false
        }
        while sharing && !Task.isCancelled {
            guard attached, scenePhase == .active,
                  let boundWorkoutID, let active = phone.active, active.id == boundWorkoutID,
                  let point = active.points.last,
                  ATHLTHCompetitionLiveWindowPolicy.freshPosition(
                    timestamp: point.timestamp, latitude: point.latitude,
                    longitude: point.longitude, accuracy: point.accuracy, maxAge: 20) else {
                errorMessage = ATHLTHLocalization.choose(english: "The GPS signal must be recent and accurate to share your location.", norwegian: "GPS-signalet må være ferskt og nøyaktig for å dele posisjon.")
                break
            }
            do {
                try await cloud.share(tournamentID: tournament.id, userID: userID,
                                      point: point)
                guard !Task.isCancelled, sharing, attached, phone.active?.id == boundWorkoutID else { break }
                let updated = try await cloud.visible(tournamentID: tournament.id, userID: userID)
                guard !Task.isCancelled, sharing, attached, phone.active?.id == boundWorkoutID else { break }
                positions = updated
                errorMessage = nil
            } catch {
                errorMessage = ATHLTHLocalization.choose(english: "Live location sharing is temporarily unavailable.", norwegian: "Deling av liveposisjon er midlertidig utilgjengelig.")
                break
            }
            try? await Task.sleep(for: .seconds(8))
        }
        // Best effort for the original authenticated account. The server's
        // short TTL is the fallback if the device has lost connectivity.
        let id = tournament.id
        let owner = userID
        Task { try? await cloud.stop(tournamentID: id, userID: owner) }
    }
}
