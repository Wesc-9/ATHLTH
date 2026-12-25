import SwiftUI
import PhotosUI
import ImageIO
import UIKit
import CoreTransferable
import UniformTypeIdentifiers

private var athlthCompetitionDeviceVerificationUnavailable: String {
    ATHLTHLocalization.choose(english: "The competition requires a verified recording device. ATHLTH cannot confirm the device for competitions yet, so the result cannot be submitted.", norwegian: "Konkurransen krever verifisert opptaksenhet. ATHLTH kan ennå ikke bekrefte enheten for konkurranser, så resultatet kan ikke sendes inn.")
}

/// One shared competition event, not a league with fake pairwise fixtures.
/// Actual workout recording stays with the universal ATHLTH workout engine.
struct ATHLTHTournamentSingleEventView: View {
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.scenePhase) private var scenePhase
    let tournament: ATHLTHTournamentRemote
    let userID: UUID
    let expectedAthletes: Set<UUID>
    let names: [UUID: String]
    let onChanged: () async -> Void

    @State private var entries: [ATHLTHTournamentSingleEventResult] = []
    @State private var eligible: [ATHLTHTournamentEligibleWorkout] = []
    @State private var eligibleLoadFailed = false
    @State private var chosenWorkout: UUID?
    @State private var scoreText = ""
    @State private var evidence = ""
    @State private var busy = false
    @State private var loading = true
    @State private var errorMessage: String?
    private let cloud = ATHLTHTournamentSingleEventCloud()

    private var isOrganizer: Bool { tournament.ownerID == userID }
    private var started: Bool {
        tournament.status == "active" || tournament.status == "completed"
    }
    private var canReport: Bool {
        guard session.signedIn, session.profile.userID == userID,
              started, tournament.status == "active",
              tournament.raceSignalAt.map({ Date() >= $0 }) == true,
              tournament.raceRules.endDate.map({ Date() < $0 }) ?? true,
              !busy,
              (3...500).contains(evidence.trimmingCharacters(
                  in: .whitespacesAndNewlines).count),
              entries.contains(where: { $0.userID == userID &&
                  $0.progress != "finished" })
        else { return false }
        guard let score = Double(scoreText.replacingOccurrences(of: ",", with: ".")),
              score.isFinite, score >= 0, score <= 100_000_000 else { return false }
        guard tournament.raceRules.recordingDevice.allowsResultSubmission else { return false }
        if tournament.raceRules.discipline == .sprint {
            return !eligibleLoadFailed && chosenWorkout.map { id in eligible.contains { $0.sourceWorkoutID == id } } == true
        }
        return true
    }

    var body: some View {
        if tournament.raceRules.exerciseScoringVersion == 2 {
            ATHLTHSharedEventProgressView(tournament: tournament, userID: userID,
                expectedAthletes: expectedAthletes, names: names, onChanged: onChanged)
        } else {
            legacyBody
        }
    }

    private var legacyBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(tournament.displayFormatTitle, systemImage: tournament.displayFormatSymbol)
                    .font(.headline)
                Spacer()
                Text(ATHLTHLocalization.choose(english: "\(entries.count) athletes", norwegian: "\(entries.count) utøvere"))
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(tournament.raceRules.discipline.title)
                    .font(.system(size: 25, design: .serif))
                if tournament.raceRules.discipline == .sprint {
                    Text(tournament.raceRules.sprintMode.title)
                        .font(.subheadline)
                }
                if tournament.raceRules.discipline == .laps {
                    Text(ATHLTHLocalization.choose(english: "\(tournament.raceRules.lapCount) laps · ", norwegian: "\(tournament.raceRules.lapCount) runder · ") +
                         tournament.raceRules.lapCourseName)
                        .font(.subheadline)
                }
                if tournament.raceRules.recordingDevice != .any {
                    Label(tournament.raceRules.recordingDevice.title,
                          systemImage: "applewatch")
                        .font(.caption)
                }
                if !tournament.raceRules.equipmentRules.isEmpty {
                    Text(ATHLTHLocalization.choose(english: "Equipment: ", norwegian: "Utstyr: ") + tournament.raceRules.equipmentRules)
                        .font(.caption)
                }
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHArenaV3Style.panel())

            if tournament.status == "inviting" {
                Label("Venter på at alle skal godta og trykke Klar",
                      systemImage: "hourglass")
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHArenaV3Style.secondary)
            } else if let signal = tournament.raceSignalAt,
                      tournament.status == "active" {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let remaining = max(0, Int(ceil(
                        signal.timeIntervalSince(timeline.date))))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(remaining > 0 ? ATHLTHLocalization.choose(english: "Starts in", norwegian: "Start om") : ATHLTHLocalization.choose(english: "Start signal given", norwegian: "Startsignal gitt"))
                            .font(.caption.weight(.semibold))
                        Text(remaining > 0 ? "\(remaining)" : "START")
                            .font(.system(size: 36, weight: .semibold,
                                          design: .rounded))
                            .monospacedDigit()
                        Text(remaining > 0
                             ? ATHLTHLocalization.choose(english: "Training that starts before the start signal is not valid.", norwegian: "Trening som starter før startsignalet, er ikke gyldig.")
                             : ATHLTHLocalization.choose(english: "Use the universal workout engine to record the workout.", norwegian: "Bruk den universelle treningsmotoren til å registrere økten."))
                            .font(.caption)
                    }
                    .foregroundStyle(ATHLTHArenaV3Style.ink)
                    .padding(15)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ATHLTHArenaV3Style.panel())
                }
            }

            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("Deltakere")
                        .font(.system(size: 22, design: .serif))
                    Spacer()
                    Button {
                        Task { await refresh() }
                    } label: {
                        Label("Oppdater", systemImage: "arrow.clockwise")
                            .font(.caption)
                    }
                    .tint(ATHLTHArenaV3Style.gold)
                }
                if loading { ProgressView("Henter status…") }
                if entries.isEmpty && !loading {
                    Text("Deltakerstatus kommer når konkurransen er godkjent.")
                        .font(.caption)
                }
                ForEach(entries) { result in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 10) {
                            Image(systemName: result.progress == "finished"
                                  ? "checkmark.circle.fill" : "clock")
                                .foregroundStyle(ATHLTHArenaV3Style.gold)
                            Text(names[result.userID] ?? ATHLTHLocalization.choose(english: "Athlete", norwegian: "Utøver"))
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Text(result.statusLabel)
                                .font(.caption)
                                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        }
                        if let score = result.score {
                            Text(ATHLTHLocalization.choose(english: "Result: ", norwegian: "Resultat: ") + score.formatted() +
                                 (result.rank.map { ATHLTHLocalization.choose(english: " · Place \($0)", norwegian: " · Plass \($0)") } ?? ""))
                                .font(.caption.weight(.medium))
                        } else if result.progress == "finished" ||
                                  result.progress == "awaiting_review" {
                            Label("Resultatet er skjult til alle er ferdige",
                                  systemImage: "lock")
                                .font(.caption)
                                .foregroundStyle(ATHLTHArenaV3Style.secondary)
                        }
                        if result.progress == "awaiting_review" &&
                            (tournament.isDuel ? (result.userID != userID && entries.contains { $0.userID == userID && ($0.progress == "awaiting_review" || $0.progress == "finished") }) : isOrganizer) {
                            HStack(spacing: 11) {
                                Button("Godkjenn") {
                                    Task { await review(result.userID, true) }
                                }
                                Button("Avslå") {
                                    Task { await review(result.userID, false) }
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .tint(ATHLTHArenaV3Style.gold)
                            .disabled(busy)
                        }
                    }
                    .padding(.vertical, 9)
                    Divider().opacity(0.3)
                }
            }
            .padding(15)
            .background(ATHLTHArenaV3Style.panel())

            if tournament.status == "active",
               entries.contains(where: { $0.userID == userID &&
                    $0.progress != "finished" }) {
                if tournament.raceRules.recordingDevice.allowsResultSubmission {
                    reporting
                } else {
                    Label(athlthCompetitionDeviceVerificationUnavailable,
                          systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .task(id: tournament.id) { await refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refresh() } }
        }
    }

    private var reporting: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Registrer gjennomføring")
                .font(.system(size: 21, design: .serif))
            Text("Resultatet kontrolleres av arrangøren før alle poeng offentliggjøres.")
                .font(.caption)
                .foregroundStyle(ATHLTHArenaV3Style.secondary)
            TextField(scoreTitle, text: $scoreText)
                .keyboardType(.decimalPad)
                .padding(12)
                .background(.white, in: RoundedRectangle(cornerRadius: 12))

            TextField("Beskriv gjennomføringen", text: $evidence,
                      axis: .vertical)
                .lineLimit(2...4)
                .padding(12)
                .background(.white, in: RoundedRectangle(cornerRadius: 12))
                .onChange(of: evidence) { _, text in
                    if text.count > 500 {
                        evidence = String(text.prefix(500))
                    }
                }

            if tournament.raceRules.discipline == .sprint {
                if eligibleLoadFailed {
                    Label("Kunne ikke hente kvalifiserte økter. Prøv å oppdatere når du er på nett.", systemImage: "wifi.exclamationmark")
                        .font(.caption).foregroundStyle(.orange)
                    Button("Prøv igjen") { Task { await refresh() } }.disabled(loading)
                } else if eligible.isEmpty {
                    Text("Sprint krever en verifisert ATHLTH-økt etter startsignalet. Ingen tilgjengelige økter ble funnet.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    Picker("Verifisert treningsøkt", selection: $chosenWorkout) {
                        Text("Velg økt").tag(UUID?.none)
                        ForEach(eligible.filter { $0.sourceWorkoutID != nil }) {
                            item in
                            Text(item.startedAt.map {
                                $0.formatted(date: .abbreviated,
                                             time: .shortened)
                            } ?? ATHLTHLocalization.choose(english: "Verified workout", norwegian: "Verifisert økt"))
                                .tag(item.sourceWorkoutID)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }

            Button {
                Task { await submit() }
            } label: {
                HStack {
                    if busy { ProgressView().tint(.white) }
                    Text(busy ? ATHLTHLocalization.choose(english: "Submitting result…", norwegian: "Sender resultat…") : ATHLTHLocalization.choose(english: "Send for approval", norwegian: "Send til godkjenning"))
                    Spacer()
                    Image(systemName: "checkmark.shield")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(14)
                .background(ATHLTHArenaV3Style.ink,
                            in: RoundedRectangle(cornerRadius: 14))
            }
            .disabled(!canReport)
        }
        .padding(15)
        .background(ATHLTHArenaV3Style.panel())
    }

    private var scoreTitle: String {
        switch tournament.raceRules.discipline {
        case .sprint:
            return tournament.raceRules.sprintTarget == .duration
                ? ATHLTHLocalization.choose(english: "Distance (meters)", norwegian: "Distanse (meter)") : ATHLTHLocalization.choose(english: "Time (seconds)", norwegian: "Tid (sekunder)")
        case .distance, .laps:
            return ATHLTHLocalization.choose(english: "Time (seconds)", norwegian: "Tid (sekunder)")
        case .duration:
            return ATHLTHLocalization.choose(english: "Distance (meters)", norwegian: "Distanse (meter)")
        case .workout:
            return ATHLTHLocalization.choose(english: "Workout result (volume / repetitions)", norwegian: "Treningsresultat (volum / repetisjoner)")
        }
    }

    @MainActor private func refresh() async {
        loading = true
        defer { loading = false }
        do {
            guard session.signedIn, session.profile.userID == userID else { return }
            let updated = try await cloud.statuses(tournamentID: tournament.id)
            guard !Task.isCancelled, session.signedIn, session.profile.userID == userID else { return }
            entries = updated
            if tournament.status == "active", let started = tournament.raceSignalAt {
                do {
                    let records = try await cloud.eligibleWorkouts(userID: userID, after: started)
                    guard !Task.isCancelled, session.signedIn, session.profile.userID == userID else { return }
                    eligible = records.filter { $0.isWithinCompetitionWindow(after: started, deadline: tournament.raceRules.endDate) }
                    eligibleLoadFailed = false
                } catch {
                    guard !Task.isCancelled, session.signedIn, session.profile.userID == userID else { return }
                    eligibleLoadFailed = true
                    return // Keep the previous selection, but don't submit stale proof.
                }
            } else { eligible = []; eligibleLoadFailed = false }
            if let chosenWorkout, !eligible.contains(where: { $0.sourceWorkoutID == chosenWorkout }) {
                self.chosenWorkout = nil
            }
        } catch { errorMessage = error.localizedDescription }
    }

    @MainActor private func submit() async {
        guard canReport else { return }
        busy = true
        defer { busy = false }
        do {
            if let score = Double(scoreText.replacingOccurrences(of: ",", with: ".")) {
                try await cloud.submit(
                    tournamentID: tournament.id, score: score,
                    laps: tournament.raceRules.discipline == .laps
                        ? tournament.raceRules.lapCount : nil,
                    evidence: evidence, workoutID: chosenWorkout
                )
            } else { return }
            await refresh()
            await onChanged()
        } catch { errorMessage = error.localizedDescription }
    }

    @MainActor private func review(_ athlete: UUID, _ approved: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await cloud.review(
                tournamentID: tournament.id, athlete: athlete, approve: approved
            )
            await refresh()
            await onChanged()
        } catch { errorMessage = error.localizedDescription }
    }
}

enum ATHLTHSharedScoreComparison {
    static func winner(_ rows: [ATHLTHTournamentSingleEventResult], expected: Set<UUID>) -> UUID? {
        guard expected.count >= 2, rows.count == expected.count, Set(rows.map(\.userID)) == expected,
              rows.allSatisfy({ $0.score?.isFinite == true && ($0.rank ?? 0) > 0 }),
              let first = rows.first(where: { $0.rank == 1 }),
              !rows.contains(where: { $0.userID != first.userID && ($0.rank == 1 || $0.score == first.score) })
        else { return nil }
        return first.userID
    }

    // Use only published, ranked totals. An absent score is never a zero.
    static func gap(_ rows: [ATHLTHTournamentSingleEventResult], userID: UUID) -> Double? {
        guard rows.count == 2, let mine = rows.first(where: { $0.userID == userID }),
              let other = rows.first(where: { $0.userID != userID }),
              let a = mine.score, let b = other.score, a.isFinite, b.isFinite,
              let myRank = mine.rank, let otherRank = other.rank,
              myRank > 0, otherRank > 0, (a - b).isFinite else { return nil }
        return abs(a - b)
    }
}

struct ATHLTHWinnerBadge: View {
    let name: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 0) {
                Image(systemName: "laurel.leading")
                Image(systemName: "trophy.fill")
                Image(systemName: "laurel.trailing")
            }
            .font(.title2)
            .foregroundStyle(ATHLTHTrainDesign.bronze)
            .scaleEffect(appeared || reduceMotion ? 1 : 0.85)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: appeared)
            .onAppear { appeared = true }
            .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text("Vinner").font(.caption.weight(.medium))
                Text(name).font(.headline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(ATHLTHTrainDesign.paleGold, in: RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }
}

private struct ATHLTHSharedEventProgressView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var session: AppSessionStore
    @EnvironmentObject private var exerciseLibrary: ExerciseLibraryStore
    @EnvironmentObject private var phone: IPhoneWorkoutStore
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var ghostRace: GhostRaceStore
    @EnvironmentObject private var realtime: ATHLTHRealtimeSocialStore
    let tournament: ATHLTHTournamentRemote
    let userID: UUID
    let expectedAthletes: Set<UUID>
    let names: [UUID: String]
    let onChanged: () async -> Void
    @State private var rows: [ATHLTHSharedEventExerciseRow] = []
    @State private var movementIDs: [UUID: UUID] = [:]
    @State private var standings: [ATHLTHTournamentSingleEventResult] = []
    @State private var manualDistanceReviews: [ATHLTHManualDistanceReview] = []
    @State private var evidencePhoto: UIImage?
    @State private var evidencePhotoRow: String?
    @State private var reporting: ATHLTHSharedEventExerciseRow?
    @State private var errorMessage: String?
    @State private var busy = false
    @State private var reportedCompletion = false
    @State private var reviewing = false
    @State private var autoReporting = false
    @State private var ghostReview: ATHLTHCompetitionPersonalGhostReview?
    @State private var preparingGhost = false
    private let cloud = ATHLTHTournamentSingleEventCloud()

    private var ownExercises: [ATHLTHSharedEventExerciseRow] {
        rows.filter { $0.userID == userID }.sorted { $0.sortOrder < $1.sortOrder }
    }
    private var decided: Int { ownExercises.filter { ["approved", "auto_approved", "missed"].contains($0.progress) }.count }

    private var nextAction: (title: String, detail: String, symbol: String)? {
        guard tournament.status == "active", !ownExercises.isEmpty else { return nil }
        if let own = ownExercises.first(where: { exercise in
            rows.contains { $0.candidateID == exercise.candidateID && mayReview($0, own: exercise) }
        }) {
            return (ATHLTHLocalization.choose(english: "Approve result", norwegian: "Godkjenn resultat"), own.title, "checkmark.seal")
        }
        let available = ownExercises.filter(\.canSubmit)
        if let first = available.first {
            guard tournament.raceRules.recordingDevice.allowsResultSubmission else {
                return (ATHLTHLocalization.choose(english: "Submission unavailable", norwegian: "Innsending utilgjengelig"), athlthCompetitionDeviceVerificationUnavailable, "exclamationmark.triangle")
            }
            return (first.progress == "rejected" ? ATHLTHLocalization.choose(english: "Submit result again", norwegian: "Lever resultat på nytt") : ATHLTHLocalization.choose(english: "Record result", norwegian: "Registrer resultat"),
                    available.count > 1 ? ATHLTHLocalization.choose(english: "\(available.count) exercises available · \(first.title)", norwegian: "\(available.count) øvelser tilgjengelig · \(first.title)") : first.title,
                    "figure.run")
        }
        if ownExercises.contains(where: { $0.progress == "submitted" }) {
            return (ATHLTHLocalization.choose(english: "Awaiting approval", norwegian: "Venter på godkjenning"), ATHLTHLocalization.choose(english: "The result has been submitted.", norwegian: "Resultatet er sendt inn."), "hourglass")
        }
        if let upcoming = ownExercises.compactMap(\.opensAt).filter({ $0 > Date() }).min() {
            return (ATHLTHLocalization.choose(english: "Next exercise opens", norwegian: "Neste øvelse åpner"), upcoming.formatted(date: .abbreviated, time: .shortened), "calendar")
        }
        if decided == ownExercises.count {
            return (ATHLTHLocalization.choose(english: "Your exercises are decided", norwegian: "Dine øvelser er avgjort"), ATHLTHLocalization.choose(english: "Waiting for the competition to end.", norwegian: "Venter på at konkurransen avsluttes."), "flag.checkered")
        }
        return (ATHLTHLocalization.choose(english: "Waiting for the next exercise", norwegian: "Venter på neste øvelse"), ATHLTHLocalization.choose(english: "Refresh when the next exercise becomes available.", norwegian: "Oppdater når neste øvelse blir tilgjengelig."), "clock")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            if tournament.status == "completed" { finalScoreboard }
            VStack(alignment: .leading, spacing: 9) {
                Text("Fremdrift").font(ATHLTHTrainDesign.sectionHeading)
                if !ownExercises.isEmpty {
                    Text(ATHLTHLocalization.choose(english: "\(decided) of \(ownExercises.count) exercises decided", norwegian: "\(decided) av \(ownExercises.count) øvelser avgjort")).font(.caption.weight(.medium))
                    ProgressView(value: Double(decided), total: Double(ownExercises.count))
                        .tint(ATHLTHTrainDesign.gold)
                }
                if let action = nextAction {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: action.symbol).foregroundStyle(ATHLTHTrainDesign.bronze)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("NESTE HANDLING").font(ATHLTHTrainDesign.cardEyebrow)
                            Text(action.title).font(.subheadline.weight(.semibold))
                            Text(action.detail).font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ATHLTHTrainDesign.paleGold, in: RoundedRectangle(cornerRadius: 12))
                }
                if !rows.isEmpty { participantProgress }
                if let end = tournament.raceRules.endDate {
                    Label(ATHLTHLocalization.choose(english: "End: ", norwegian: "Slutt: ") + end.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar.badge.clock")
                        .font(.caption)
                }
                Text(tournament.raceRules.scoringSummary + ATHLTHLocalization.choose(english: ". A missed exercise earns 0 points.", norwegian: ". Uteblitt øvelse gir 0 poeng.") +
                     (tournament.status == "completed" ? "" : ATHLTHLocalization.choose(english: " The overall result appears once all exercises are decided.", norwegian: " Sammenlagtresultatet vises når alle øvelser er avgjort.")))
                    .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
            }.padding(15).athlthTrainEditorialCard()

            if tournament.status != "completed", tournament.status != "cancelled", ATHLTHCompetitionAutoReporting.supports(tournament) {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Send resultater automatisk", isOn: Binding(
                        get: { autoReporting },
                        set: { value in
                            ATHLTHCompetitionAutoReporting.setEnabled(value, tournamentID: tournament.id, userID: userID)
                            autoReporting = value
                        }))
                        .tint(ATHLTHTrainDesign.bronze)
                    if let status = ATHLTHCompetitionAutoReporting.syncStatus(tournamentID: tournament.id, userID: userID) {
                        Label(status, systemImage: "arrow.clockwise.icloud").font(.caption).foregroundStyle(ATHLTHTrainDesign.bronze)
                        Button("Prøv synkronisering") { Task { await ATHLTHCompetitionAutoReporting.retryPending(userID: userID); await reload() } }.font(.caption.weight(.medium))
                    }
                    Text("Gjelder løping og gåing. Styrkeresultater leveres manuelt. Automatiske målinger er forslag til godkjenning.")
                        .font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                }.padding(15).athlthTrainEditorialCard()
            }
            if tournament.status == "inviting" || tournament.status == "active" || tournament.status == "completed" {
                ForEach(ownExercises) { exercise in exerciseCard(exercise) }
            }
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.red)
            }
            if errorMessage != nil {
                Button { Task { await reload() } } label: {
                    Label("Prøv igjen", systemImage: "arrow.clockwise").font(.subheadline)
                }.disabled(busy)
            }
        }
        .task(id: "\(tournament.id)-\(tournament.status)") {
            autoReporting = ATHLTHCompetitionAutoReporting.enabled(tournamentID: tournament.id, userID: userID)
            await reload()
            while !Task.isCancelled && (tournament.status == "inviting" || tournament.status == "active") {
                try? await Task.sleep(for: .seconds(15))
                if Task.isCancelled { break }
                guard scenePhase == .active else { continue }
                await reload()
            }
        }
        .task(id: "\(tournament.id)-\(userID)-\(session.signedIn)") {
            movementIDs = [:]
            guard session.signedIn, session.profile.userID == userID else { return }
            let candidates = try? await ATHLTHTournamentLobbyCloudService().candidates(tournamentID: tournament.id)
            guard !Task.isCancelled, session.signedIn, session.profile.userID == userID else { return }
            movementIDs = Dictionary((candidates ?? []).compactMap { item in
                item.exerciseID.map { (item.id, $0) }
            }, uniquingKeysWith: { first, _ in first })
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await reload() } }
        }
        .confirmationDialog(ATHLTHLocalization.choose(english: "Start with your personal Ghost?", norwegian: "Start med personlig Ghost?"),
            isPresented: Binding(get: { ghostReview != nil }, set: { if !$0 { ghostReview = nil } }),
            titleVisibility: .visible, presenting: ghostReview) { review in
                Button(ATHLTHLocalization.choose(english: "Start on iPhone", norwegian: "Start på iPhone")) { Task { await startPersonalGhost(review, captureDevice: .iPhone) } }
                if watchConnection.isReady {
                    Button(ATHLTHLocalization.choose(english: "Start on Apple Watch", norwegian: "Start på Apple Watch")) { Task { await startPersonalGhost(review, captureDevice: .appleWatch) } }
                }
                Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt"), role: .cancel) {}
            } message: { review in
                Text(review.title + " · " + ATHLTHLobbyGoalLine.pace(review.pace) +
                    ATHLTHLocalization.choose(english: ". Ghost is private pacing help. The result is recorded from the original workout afterwards.", norwegian: ". Ghost er privat fartshjelp. Resultatet registreres fra originaløkten etterpå."))
            }
        .onChange(of: session.profile.userID) { _, _ in
            ghostReview = nil; reporting = nil; rows = []; standings = []
            manualDistanceReviews = []; evidencePhoto = nil; evidencePhotoRow = nil; movementIDs = [:]
        }
        .onChange(of: session.signedIn) { _, signedIn in
            if !signedIn {
                ghostReview = nil; reporting = nil; rows = []; standings = []
                manualDistanceReviews = []; evidencePhoto = nil; evidencePhotoRow = nil; movementIDs = [:]
            }
        }
        .fullScreenCover(item: $reporting) { item in
            ATHLTHSharedExerciseReportSheet(exercise: item, tournamentID: tournament.id, userID: userID,
                venue: ATHLTHCompetitionEnvironment(rawValue: tournament.requiredEnvironment) ?? .any,
                raceRules: tournament.raceRules,
                onSubmitManual: { attempts, note in
                    try await cloud.submitManualStrength(tournamentID: tournament.id, candidateID: item.candidateID,
                        attempts: attempts, evidence: note)
                    await reload()
                    await onChanged()
                }, onSubmitManualDistance: { meters, indoor, note, photo in
                    try await cloud.submitManualDistance(tournamentID: tournament.id, candidateID: item.candidateID,
                        meters: meters, indoor: indoor, evidence: note, photo: photo)
                    await reload()
                    await onChanged()
                }) { score, note, source in
                    try await cloud.submitShared(tournamentID: tournament.id, candidateID: item.candidateID,
                        score: score, evidence: note, sourceWorkoutID: source)
                    await reload()
                    await onChanged()
                }
        }
    }
    private var finalScoreboard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Sluttresultat", systemImage: "flag.checkered").font(ATHLTHTrainDesign.sectionHeading)
            if let winner = ATHLTHSharedScoreComparison.winner(standings, expected: expectedAthletes) {
                ATHLTHWinnerBadge(name: winner == userID ? ATHLTHLocalization.choose(english: "You", norwegian: "Du") : names[winner] ?? ATHLTHLocalization.choose(english: "Athlete", norwegian: "Utøver"))
            }
            if standings.isEmpty {
                Text(busy ? ATHLTHLocalization.choose(english: "Loading the final result…", norwegian: "Henter sluttresultatet …") : ATHLTHLocalization.choose(english: "The results list is not available yet.", norwegian: "Resultatlisten er ikke tilgjengelig ennå."))
                    .font(.subheadline)
            }
            ForEach(standings.sorted { ($0.rank ?? Int.max) < ($1.rank ?? Int.max) }) { row in
                HStack(spacing: 10) {
                    Text(row.rank.map { "\($0)." } ?? "—").monospacedDigit()
                    Text(row.userID == userID ? ATHLTHLocalization.choose(english: "You", norwegian: "Du") : names[row.userID] ?? ATHLTHLocalization.choose(english: "Athlete", norwegian: "Utøver"))
                    Spacer(minLength: 4)
                    if let score = row.score, score.isFinite {
                        Text(score.formatted() + " p").monospacedDigit()
                    } else {
                        Text("Ikke tilgjengelig").font(.caption)
                    }
                }
                .font(.subheadline.weight(row.userID == userID ? .bold : .regular))
                .accessibilityElement(children: .combine)
            }
            if let gap = ATHLTHSharedScoreComparison.gap(standings, userID: userID) {
                Text(gap == 0 ? ATHLTHLocalization.choose(english: "Equal points", norwegian: "Lik poengsum") : ATHLTHLocalization.choose(english: "Points difference: ", norwegian: "Poengforskjell: ") + gap.formatted())
                    .font(.caption.weight(.medium)).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
            if standings.isEmpty || standings.contains(where: { $0.score == nil }) {
                Button("Oppdater resultat") { Task { await reload() } }.disabled(busy)
            }
        }.padding(15).athlthTrainEditorialCard()
    }

    private var participantProgress: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text("Deltakernes fremdrift").font(ATHLTHTrainDesign.cardTitle)
            ForEach(Array(Set(rows.map(\.userID))).sorted { $0.uuidString < $1.uuidString }, id: \.self) { athlete in
                let exercises = rows.filter { $0.userID == athlete }
                let completed = exercises.filter { ["approved", "auto_approved", "missed"].contains($0.progress) }.count
                let displayName = athlete == userID ? ATHLTHLocalization.choose(english: "You", norwegian: "Du") : names[athlete] ?? ATHLTHLocalization.choose(english: "Athlete", norwegian: "Utøver")
                HStack(spacing: 10) {
                    Text(String(displayName.prefix(2)).uppercased())
                        .font(.caption.weight(.semibold)).foregroundStyle(ATHLTHTrainDesign.bronze)
                        .frame(width: 34,height: 34).background(ATHLTHTrainDesign.paleGold, in: Circle())
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(displayName).font(.subheadline.weight(.medium))
                            Spacer()
                            Text("\(completed)/\(exercises.count)").font(.caption.monospacedDigit())
                        }
                        ProgressView(value: Double(completed), total: Double(max(1, exercises.count)))
                            .tint(ATHLTHTrainDesign.bronze)
                    }
                }
            }
        }
    }
    private func exerciseCard(_ exercise: ATHLTHSharedEventExerciseRow) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ATHLTHWorkoutMovementHeader(title: exercise.title, detail: exercise.instruction,
                entry: movementIDs[exercise.candidateID].flatMap { exerciseLibrary.entry(withID: $0) },
                symbol: ATHLTHTournamentActivity(rawValue: exercise.activity)?.symbol ?? "figure.mixed.cardio",
                status: exercise.stateLabel)
            if exercise.activity == "strength" {
                Label("Manuell registrering · bygger på tillit. Ingen automatisk verifisering.", systemImage: "info.circle")
                    .font(.caption2).foregroundStyle(ATHLTHTrainDesign.secondary)
            }
            if let opens = exercise.opensAt, opens > Date() {
                Label(ATHLTHLocalization.choose(english: "Opens ", norwegian: "Åpner ") + opens.formatted(date: .abbreviated, time: .shortened), systemImage: "lock")
                    .font(.caption)
            } else if exercise.opensAt == nil && tournament.status == "active" {
                Label("Venter på forrige øvelse", systemImage: "lock").font(.caption)
            }
            if let deadline = exercise.deadlineAt {
                Label(ATHLTHLocalization.choose(english: "Deadline ", norwegian: "Frist ") + deadline.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                    .font(.caption)
            }
            ForEach(rows.filter { $0.candidateID == exercise.candidateID }) { result in
                let manual = manualDistanceReviews.first { $0.candidateID == result.candidateID && $0.athleteID == result.userID }
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(result.userID == userID ? ATHLTHLocalization.choose(english: "You", norwegian: "Du") : names[result.userID] ?? ATHLTHLocalization.choose(english: "Athlete", norwegian: "Utøver"))
                        Spacer()
                        if result.userID != userID, result.score == nil,
                           ["submitted", "approved", "auto_approved"].contains(result.progress) {
                            Label("Levert · skjult", systemImage: "lock").foregroundStyle(ATHLTHTrainDesign.secondary)
                        } else {
                            Text(result.score.map { $0.formatted() + " " + result.unit } ?? result.stateLabel)
                        }
                    }.font(.caption)
                    if let manual {
                        VStack(alignment: .leading, spacing: 5) {
                            Label(manual.indoor ? ATHLTHLocalization.choose(english: "Manual indoor distance", norwegian: "Manuell innendørsdistanse") : ATHLTHLocalization.choose(english: "Manual distance", norwegian: "Manuell distanse"), systemImage: "ruler")
                                .font(.caption.weight(.semibold))
                            Text((manual.meters / 1000).formatted(.number.precision(.fractionLength(0...3))) + ATHLTHLocalization.choose(english: " km · \(manual.approvedCount)/\(manual.requiredCount) approved", norwegian: " km · \(manual.approvedCount)/\(manual.requiredCount) godkjent"))
                                .font(.caption)
                            if manual.hasPhoto {
                                Button {
                                    Task { await loadDistancePhoto(manual) }
                                } label: {
                                    Label("Vis bildebevis", systemImage: "photo")
                                        .font(.caption.weight(.semibold))
                                }
                                if evidencePhotoRow == manual.id, let evidencePhoto {
                                    Image(uiImage: evidencePhoto).resizable().scaledToFit()
                                        .frame(maxHeight: 240).clipShape(RoundedRectangle(cornerRadius: 10))
                                }
                            }
                            Text("Kun konkurranseresultat · HealthKit er uendret.").font(.caption2)
                        }.foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                    if result.progress == "auto_approved" {
                        Text("Godkjent automatisk etter svarfrist").font(.caption2).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                    if result.userID == userID || result.score != nil, let note = result.evidenceNote {
                        Text(note).font(.caption).foregroundStyle(ATHLTHTrainDesign.secondary)
                    }
                    if mayReview(result, own: exercise) {
                        HStack {
                            Button("Godkjenn") { Task { await review(result, approve: true) } }
                            Button("Avslå") { Task { await review(result, approve: false) } }
                        }.font(.caption.weight(.semibold)).tint(ATHLTHTrainDesign.bronze).disabled(busy || reviewing)
                    }
                }
                Divider()
            }
            if tournament.status == "active" && exercise.canSubmit &&
                tournament.raceRules.recordingDevice.allowsResultSubmission {
                if !ATHLTHDeviceRole.isIPad, session.signedIn, session.profile.userID == userID,
                   ATHLTHCompetitionPersonalGhostPolicy.supports(tournament: tournament, exercise: exercise) {
                    Button {
                        Task { await preparePersonalGhost(exercise) }
                    } label: {
                        Label("Start med personlig Ghost", systemImage: "figure.run")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.bordered)
                        .disabled(preparingGhost || phone.active != nil || phone.hasPendingLaunch)
                    Text("Bruk ditt avklarte måltempo. Ingen egne konkurransepoeng for Ghost.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button { reporting = exercise } label: {
                    Label("Registrer resultat", systemImage: "plus.circle")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHTrainDesign.bronze)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.plain)
            }
        }.padding(13).athlthWorkoutMovementSurface()
    }
    @MainActor private func preparePersonalGhost(_ exercise: ATHLTHSharedEventExerciseRow) async {
        guard !preparingGhost else { return }
        preparingGhost = true
        defer { preparingGhost = false }
        do {
            ghostReview = try await validatedPersonalGhost(candidateID: exercise.candidateID)
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }

    /// Only the original approved exercise and the current athlete's own
    /// effective pace may supply the pacer. Never borrow an opponent's pace.
    @MainActor private func validatedPersonalGhost(candidateID: UUID) async throws -> ATHLTHCompetitionPersonalGhostReview {
        func unavailable() -> NSError {
            NSError(domain: "ATHLTH.CompetitionGhost", code: 409,
                userInfo: [NSLocalizedDescriptionKey:
                    ATHLTHLocalization.choose(english: "The exercise is not ready for a Ghost start, or your own target pace is missing. You can still train without Ghost and record the result.", norwegian: "Øvelsen er ikke klar til Ghost-start, eller eget måltempo mangler. Du kan fortsatt trene uten Ghost og registrere resultatet.")])
        }
        guard !ATHLTHDeviceRole.isIPad, session.signedIn, session.profile.userID == userID,
              phone.recordingAccountID == userID, scenePhase == .active else { throw unavailable() }
        let tournamentCloud = ATHLTHTournamentCloudService()
        async let freshEvent = tournamentCloud.currentTournament(id: tournament.id)
        async let freshEntries = tournamentCloud.entries(for: tournament.id)
        async let freshRows = cloud.sharedState(tournamentID: tournament.id)
        let (current, entries, exercises) = try await (freshEvent, freshEntries, freshRows)
        guard let current, current.status == "active",
              entries.contains(where: { $0.userID == userID && $0.response == "accepted" && $0.removedAt == nil }),
              let exercise = exercises.first(where: { $0.candidateID == candidateID && $0.userID == userID }),
              ATHLTHCompetitionPersonalGhostPolicy.supports(tournament: current, exercise: exercise),
              let target = exercise.targetValue else { throw unavailable() }
        let gate = try await ATHLTHCompetitionPaceGate.load(current.id)
        let paces = try await ATHLTHCompetitionEffectiveExercisePace.load(tournamentID: current.id)
        guard gate.permitsStart, let pace = paces.first(where: { $0.userID == userID && $0.candidateID == candidateID })?.secondsPerKm,
              ATHLTHCompetitionPersonalGhostPolicy.validPace(pace),
              session.signedIn, session.profile.userID == userID, phone.recordingAccountID == userID,
              scenePhase == .active, !Task.isCancelled,
              ATHLTHCompetitionPersonalGhostPolicy.supports(tournament: current, exercise: exercise) else { throw unavailable() }
        return .init(candidateID: candidateID, title: exercise.title, pace: pace,
            distance: exercise.metric == "distance" ? target : nil,
            duration: exercise.metric == "duration" ? target : nil)
    }

    @MainActor private func startPersonalGhost(_ reviewed: ATHLTHCompetitionPersonalGhostReview,
                                                captureDevice: WorkoutCaptureDevice) async {
        guard !preparingGhost else { return }
        preparingGhost = true
        defer { preparingGhost = false }
        do {
            try await GhostRaceStartService.startSoloPace(
                paceSeconds: reviewed.pace, distanceMeters: reviewed.distance, durationSeconds: reviewed.duration,
                ghostRace: ghostRace, realtime: realtime, watchConnection: watchConnection, phoneWorkout: phone,
                captureDevice: captureDevice, settings: settings,
                maximumHeartRateBPM: ATHLTHHeartRateZones.resolvedMaximumBPM(
                    configured: session.onboardingProfile?.maximumHeartRateBPM,
                    dateOfBirth: session.onboardingProfile?.dateOfBirth),
                validateBeforeStart: {
                    let fresh = try await validatedPersonalGhost(candidateID: reviewed.candidateID)
                    guard fresh == reviewed,
                          captureDevice != .appleWatch || watchConnection.isReady else {
                        throw NSError(domain: "ATHLTH.CompetitionGhost", code: 409,
                            userInfo: [NSLocalizedDescriptionKey: ATHLTHLocalization.choose(english: "The exercise or target pace has changed. Review it again.", norwegian: "Øvelsen eller måltempoet har endret seg. Se gjennom på nytt.")])
                    }
                })
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
    }

    private func mayReview(_ result: ATHLTHSharedEventExerciseRow, own: ATHLTHSharedEventExerciseRow) -> Bool {
        guard session.signedIn, session.profile.userID == userID,
              tournament.status == "active", result.progress == "submitted" else { return false }
        if let manual = manualDistanceReviews.first(where: {
            $0.candidateID == result.candidateID && $0.athleteID == result.userID
        }) { return manual.canReview }
        guard result.score != nil else { return false }
        if tournament.isDuel {
            return result.userID != userID && ["submitted", "approved", "auto_approved", "missed"].contains(own.progress)
        }
        return tournament.ownerID == userID
    }
    @MainActor private func reload() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            async let rowRequest = cloud.sharedState(tournamentID: tournament.id)
            async let standingsRequest = cloud.statuses(tournamentID: tournament.id)
            let (refreshedRows, refreshedStandings) = try await (rowRequest, standingsRequest)
            guard !Task.isCancelled, session.signedIn, session.profile.userID == userID else { return }
            rows = refreshedRows
            standings = refreshedStandings
            if tournament.status == "active", refreshedRows.contains(where: { $0.metric == "duration" && ($0.activity == "running" || $0.activity == "walking") }) {
                let refreshedReviews = try? await cloud.manualDistanceReviews(tournamentID: tournament.id)
                guard !Task.isCancelled, session.signedIn, session.profile.userID == userID else { return }
                manualDistanceReviews = refreshedReviews ?? []
                if !manualDistanceReviews.contains(where: { $0.id == evidencePhotoRow && $0.hasPhoto }) {
                    evidencePhoto = nil
                    evidencePhotoRow = nil
                }
            } else {
                manualDistanceReviews = []
                evidencePhoto = nil
                evidencePhotoRow = nil
            }
            if !reportedCompletion && tournament.status == "active" &&
                (standings.contains(where: { $0.rank != nil }) ||
                 (!rows.isEmpty && rows.allSatisfy { $0.progress == "missed" })) {
                reportedCompletion = true
                await onChanged()
            }
            errorMessage = nil
        } catch {
            if !Task.isCancelled && !(error is CancellationError) {
                errorMessage = error.localizedDescription
            }
        }
    }
    @MainActor private func loadDistancePhoto(_ review: ATHLTHManualDistanceReview) async {
        guard session.signedIn, session.profile.userID == userID else { return }
        if evidencePhotoRow == review.id { evidencePhoto = nil; evidencePhotoRow = nil; return }
        evidencePhoto = nil
        evidencePhotoRow = review.id
        do {
            let data = try await cloud.manualDistancePhoto(tournamentID: tournament.id,
                candidateID: review.candidateID, athleteID: review.athleteID)
            guard !Task.isCancelled, session.signedIn, session.profile.userID == userID,
                  evidencePhotoRow == review.id else { return }
            evidencePhoto = data.flatMap { UIImage(data: $0) }
        } catch {
            if session.signedIn, session.profile.userID == userID { errorMessage = error.localizedDescription }
        }
    }

    @MainActor private func review(_ row: ATHLTHSharedEventExerciseRow, approve: Bool) async {
        guard !busy, !reviewing, session.signedIn, session.profile.userID == userID,
              let own = ownExercises.first(where: { $0.candidateID == row.candidateID }),
              mayReview(row, own: own) else { return }
        reviewing = true
        defer { reviewing = false }
        do {
            try await cloud.reviewShared(tournamentID: tournament.id, candidateID: row.candidateID,
                athleteID: row.userID, approve: approve)
            await reload()
            await onChanged()
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct ATHLTHSharedExerciseReportSheet: View {
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var phone: IPhoneWorkoutStore
    @EnvironmentObject private var strength: StrengthWorkoutStore
    let exercise: ATHLTHSharedEventExerciseRow
    let tournamentID: UUID
    let userID: UUID
    var venue: ATHLTHCompetitionEnvironment = .any
    var raceRules: ATHLTHCompetitionRaceRules = .init()
    let onSubmitManual: @MainActor ([ATHLTHManualStrengthAttempt], String) async throws -> Void
    let onSubmitManualDistance: @MainActor (Double, Bool, String, Data?) async throws -> Void
    let onSubmit: @MainActor (Double?, String, UUID?) async throws -> Void
    @State private var rulesLoaded = false
    @State private var ruleLoadRetry = 0
    @State private var score = ""
    @State private var note = ""
    @State private var source: UUID?
    @State private var manualDistanceIndoor = false
    @State private var distanceReviewAvailable: Bool?
    @State private var distancePhotoAvailable = false
    @State private var photoItem: PhotosPickerItem?
    @State private var photoJPEG: Data?
    @State private var photoLoading = false
    @State private var photoError: String?
    @State private var workouts: [ATHLTHTournamentEligibleWorkout] = []
    @State private var workoutLoadFailed = false
    @State private var libraryExerciseID: UUID?
    @State private var suggestedID: UUID?
    @State private var didPrefill = false
    @State private var personalBaseline: ATHLTHCompetitionLocalResult?
    @State private var busy = false
    @State private var errorMessage: String?
    private var parsed: Double? { Double(score.replacingOccurrences(of: ",", with: ".")) }
    private var manuallyReportedDistance: Bool {
        source == nil && exercise.metric == "duration" && (exercise.activity == "running" || exercise.activity == "walking")
    }
    private var validManualDistance: Bool {
        guard manuallyReportedDistance else { return true }
        guard distanceReviewAvailable == true, let meters = parsed else { return false }
        return ATHLTHCompetitionManualDistancePolicy.accepts(meters: meters, targetSeconds: exercise.targetValue)
            && !photoLoading && (photoItem == nil || photoJPEG != nil)
            && (3...440).contains(note.trimmingCharacters(in: .whitespacesAndNewlines).count)
    }
    private var submissionNote: String {
        let clean = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return exercise.activity == "strength" && clean.isEmpty ? "Manuelt registrert · tillitsbasert" : clean
    }
    private var ownsReport: Bool { session.signedIn && session.profile.userID == userID }
    private var ownPhoneHistory: [PhoneWorkout] { ownsReport && phone.recordingAccountID == userID ? phone.history : [] }
    private var ownStrengthHistory: [StrengthWorkoutLog] { ownsReport && strength.recordingAccountID == userID ? strength.workoutHistory : [] }
    private var ownHealthHistory: [WorkoutSummary] { ownsReport && health.healthDataAvailable && health.hasRequestedAuthorization ? health.workouts : [] }
    private var suggestions: [ATHLTHCompetitionLocalResult] {
        guard ownsReport else { return [] }
        return ATHLTHCompetitionLocalResult.suggestions(exercise: exercise, libraryExerciseID: libraryExerciseID,
            health: ownHealthHistory, phone: ownPhoneHistory, strength: ownStrengthHistory, venue: venue)
    }
    @MainActor private func loadEligibleWorkouts() async {
        guard ownsReport, let start = exercise.opensAt,
              exercise.activity == "running" || exercise.activity == "walking" else { return }
        do {
            let records = try await ATHLTHTournamentSingleEventCloud().eligibleWorkouts(userID: userID, after: start)
            guard ownsReport, !Task.isCancelled else { return }
            workouts = records
            workoutLoadFailed = false
            if let source, !eligible.contains(where: { $0.sourceWorkoutID == source }) { self.source = nil }
        } catch {
            guard ownsReport, !Task.isCancelled else { return }
            workoutLoadFailed = true
        }
    }

    private func fill(_ suggestion: ATHLTHCompetitionLocalResult) {
        source = nil
        suggestedID = suggestion.id
        score = String(suggestion.value)
        note = ATHLTHLocalization.choose(english: "Reading from workout history on this device: ", norwegian: "Måling hentet fra lokal økthistorikk: ") + suggestion.title + " · " + suggestion.date.formatted(date: .abbreviated, time: .shortened)
    }
    private var eligible: [ATHLTHTournamentEligibleWorkout] {
        guard ownsReport, venue == .any else { return [] } // Remote source rows lack venue provenance.
        return workouts.filter { item in
            guard let opens = exercise.opensAt, let deadline = exercise.deadlineAt,
                  item.isWithinCompetitionWindow(after: opens, deadline: deadline),
                  let target = exercise.targetValue, target.isFinite, target > 0 else { return false }
            if exercise.metric == "distance" {
                return item.distanceMeters.map { abs($0-target) <= target*0.02 } == true
            }
            return exercise.metric == "duration" && item.durationSeconds.map { abs($0-target) <= 5 } == true
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                if exercise.activity == "strength" && !raceRules.plannedMeasures.isEmpty && !rulesLoaded {
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                        Button("Hent reglene på nytt") { ruleLoadRetry += 1 }
                    } else {
                        ProgressView("Henter avtalte regler")
                    }
                } else if raceRules.resultRule(libraryID: libraryExerciseID, activity: exercise.activity) == .unavailable {
                    Label("De avtalte resultatreglene kunne ikke valideres. Lukk og åpne øvelsen på nytt.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                } else if case .manual(let rule) = raceRules.resultRule(libraryID: libraryExerciseID, activity: exercise.activity) {
                    ATHLTHManualStrengthReportFields(rule: rule, unit: rule.manualResultUnit,
                        enabled: ownsReport && exercise.canSubmit, venue: venue) { attempts, note in
                            try await onSubmitManual(attempts, note)
                            dismiss()
                        }
                } else {
                Section(exercise.title) {
                    Text(exercise.instruction)
                    if exercise.activity == "strength" {
                        Label("Manuell registrering · bygger på tillit. Ingen automatisk verifisering.", systemImage: "info.circle")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("Resultatet er skjult for andre til alle har levert.")
                        .font(.caption).foregroundStyle(.secondary)
                    if venue != .any {
                        Label(venue.title, systemImage: "checkmark.shield")
                        Text(venue.detail + ATHLTHLocalization.choose(english: " Document the training environment when you submit.", norwegian: " Dokumenter treningsmiljøet ved innsending.")).font(.caption)
                    }
                    if !suggestions.isEmpty {
                        Picker("Fra treningshistorikken", selection: Binding(
                            get: { suggestedID },
                            set: { id in
                                if let item = suggestions.first(where: { $0.id == id }) { fill(item) }
                                else { suggestedID = nil; score = ""; note = "" }
                            })) {
                            Text("Manuelt").tag(UUID?.none)
                            ForEach(suggestions) { item in
                                Text(item.title + " · " + item.date.formatted(date: .abbreviated, time: .shortened))
                                    .tag(Optional(item.id))
                            }
                        }
                        Text("Forslag fra økthistorikken. Deltakeren kontrollerer målingen før innsending. Dette er ikke serververifisert dokumentasjon.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if workoutLoadFailed {
                        Label("Kunne ikke hente registrerte økter. Prøv igjen når du er på nett.", systemImage: "wifi.exclamationmark")
                            .font(.caption).foregroundStyle(.orange)
                        Button("Prøv igjen") { Task { await loadEligibleWorkouts() } }
                    } else if (exercise.activity == "running" || exercise.activity == "walking") && !eligible.isEmpty {
                        Picker("Hent fra registrert økt", selection: $source) {
                            Text("Manuelt resultat").tag(UUID?.none)
                            ForEach(eligible) { item in
                                Text(item.startedAt?.formatted(date: .abbreviated, time: .shortened) ?? ATHLTHLocalization.choose(english: "Workout", norwegian: "Økt"))
                                    .tag(item.sourceWorkoutID)
                            }
                        }
                    }
                    if source == nil {
                        TextField(manuallyReportedDistance ? ATHLTHLocalization.choose(english: "Distance in meters", norwegian: "Distanse i meter") : exercise.unit, text: $score).keyboardType(.decimalPad)
                        if manuallyReportedDistance {
                            Toggle("Gjennomført innendørs / på mølle", isOn: $manualDistanceIndoor)
                                .disabled(venue == .outdoor || venue == .treadmill || venue == .indoor)
                            Text("Bruk manuell distanse bare når den registrerte distansen mangler eller er feil. Alle motstandere må godkjenne. HealthKit og treningshistorikken endres ikke.")
                                .font(.caption).foregroundStyle(.secondary)
                            if distanceReviewAvailable == nil {
                                ProgressView("Sjekker godkjenningsstøtte")
                            } else if distanceReviewAvailable == false {
                                Text("Manuell distanse er ikke tilgjengelig før serveren støtter godkjenning fra alle motstandere.")
                                    .font(.caption).foregroundStyle(.orange)
                            }
                            if distancePhotoAvailable {
                            PhotosPicker(selection: $photoItem, matching: .images) {
                                Label(photoJPEG == nil ? ATHLTHLocalization.choose(english: "Add photo proof (optional)", norwegian: "Legg til bildebevis (valgfritt)") : ATHLTHLocalization.choose(english: "Change photo proof", norwegian: "Bytt bildebevis"), systemImage: "photo")
                            }
                            if photoLoading { ProgressView("Komprimerer bilde") }
                            if let photoJPEG, let image = UIImage(data: photoJPEG) {
                                Image(uiImage: image).resizable().scaledToFit()
                                    .frame(maxHeight: 160).clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                            if photoItem != nil {
                                Button("Fjern bilde", role: .destructive) {
                                    photoItem = nil
                                    photoJPEG = nil
                                    photoError = nil
                                }
                            }
                            if let photoError { Text(photoError).font(.caption).foregroundStyle(.orange) }
                            Text("Ta bilde av møllens display, uten andre personer eller personopplysninger. Bildet deles kun med godkjenningsberettigede deltakere.")
                                .font(.caption2).foregroundStyle(.secondary)
                            } else {
                                Label("Bildebevis er ikke aktivert ennå.", systemImage: "photo")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        if let baseline = personalBaseline, let value = parsed,
                           exercise.accepts(value),
                           let change = ATHLTHCompetitionLocalResult.improvementPercent(
                            metric: exercise.metric, baseline: baseline.value, current: value
                           ) {
                            VStack(alignment: .leading, spacing: 5) {
                                Label("Personlig forbedring", systemImage: "chart.line.uptrend.xyaxis")
                                    .font(.subheadline.weight(.semibold))
                                Text((change > 0 ? "+" : "") + change.formatted(.number.precision(.fractionLength(1))) + " %")
                                    .font(.title2.weight(.semibold).monospacedDigit())
                                Text(ATHLTHLocalization.choose(english: "Against your best comparable workout from the 90 days before the exercise opened: ", norwegian: "Mot din beste tilsvarende økt de siste 90 dagene før øvelsen åpnet: ") +
                                     baseline.value.formatted() + " " + exercise.unit)
                                    .font(.caption)
                                Text("Privat sammenligning – påvirker ikke konkurransens poeng.")
                                    .font(.caption2)
                            }
                            .foregroundStyle(ATHLTHArenaV3Style.ink)
                            .accessibilityIdentifier("athlth-competition-personal-improvement")
                        }
                    } else {
                        Text("Resultatet beregnes fra originaløkten på serveren.").font(.caption)
                    }
                    TextField(exercise.activity == "strength" ? ATHLTHLocalization.choose(english: "Note (optional)", norwegian: "Merknad (valgfritt)") : ATHLTHLocalization.choose(english: "Describe the completion", norwegian: "Beskriv gjennomføringen"), text: $note, axis: .vertical)
                        .lineLimit(1...4)
                }
                if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
                Button("Send til godkjenning") {
                    Task {
                        guard ownsReport, exercise.canSubmit,
                              source.map({ id in !workoutLoadFailed && eligible.contains { $0.sourceWorkoutID == id } }) ?? true else { return }
                        busy = true
                        defer { busy = false }
                        do {
                            if manuallyReportedDistance {
                                guard validManualDistance, let meters = parsed else { return }
                                try await onSubmitManualDistance(meters, manualDistanceIndoor,
                                    submissionNote, photoJPEG)
                            } else {
                                try await onSubmit(parsed, submissionNote, source)
                            }
                            dismiss()
                        } catch { errorMessage = error.localizedDescription }
                    }
                }
                .disabled(busy || !ownsReport || !exercise.canSubmit || !validManualDistance || !(3...500).contains(submissionNote.count) ||
                    (source == nil && !(parsed.map { exercise.accepts($0) } ?? false)) ||
                    (source.map { id in workoutLoadFailed || !eligible.contains { $0.sourceWorkoutID == id } } ?? false))
                }
            }
            .navigationTitle(ATHLTHLocalization.choose(english: "Record result", norwegian: "Registrer resultat")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Lukk") { dismiss() } } }
            .task {
                guard ownsReport, exercise.metric == "duration",
                      exercise.activity == "running" || exercise.activity == "walking" else { return }
                let cloud = ATHLTHTournamentSingleEventCloud()
                let available = await cloud.manualDistanceReviewAvailable()
                let photoAvailable = available ? await cloud.manualDistancePhotoAvailable() : false
                guard !Task.isCancelled, ownsReport else { return }
                distanceReviewAvailable = available
                distancePhotoAvailable = photoAvailable
            }
            .task(id: photoItem) {
                photoJPEG = nil
                photoError = nil
                photoLoading = false
                guard let item = photoItem, distancePhotoAvailable, manuallyReportedDistance, ownsReport else { return }
                photoLoading = true
                defer { if photoItem == item { photoLoading = false } }
                do {
                    let imported = try await item.loadTransferable(type: ATHLTHCompetitionEvidenceImage.self)
                    guard !Task.isCancelled, ownsReport, photoItem == item else { return }
                    photoJPEG = imported?.jpeg
                    if imported == nil { photoError = ATHLTHLocalization.choose(english: "Could not prepare the photo. Try another photo.", norwegian: "Kunne ikke klargjøre bildet. Prøv et annet bilde.") }
                } catch {
                    guard !Task.isCancelled, ownsReport, photoItem == item else { return }
                    photoError = ATHLTHLocalization.choose(english: "Could not load the photo.", norwegian: "Kunne ikke laste bildet.")
                }
            }
            .task(id: ruleLoadRetry) {
                guard ownsReport else { return }
                manualDistanceIndoor = venue == .treadmill || venue == .indoor
                errorMessage = nil
                let candidates = try? await ATHLTHTournamentLobbyCloudService().candidates(tournamentID: tournamentID)
                guard ownsReport, !Task.isCancelled else { return }
                libraryExerciseID = candidates?.first(where: { $0.id == exercise.candidateID })?.exerciseID
                rulesLoaded = candidates != nil
                if exercise.activity == "strength" && !raceRules.plannedMeasures.isEmpty && libraryExerciseID == nil {
                    rulesLoaded = false
                    errorMessage = ATHLTHLocalization.choose(english: "Could not load the exercise rules. Close and try again.", norwegian: "Kunne ikke hente øvelsesreglene. Lukk og prøv igjen.")
                    return
                }
                guard raceRules.resultRule(libraryID: libraryExerciseID, activity: exercise.activity) == .standard else { return }
                personalBaseline = ATHLTHCompetitionLocalResult.personalBaseline(
                    exercise: exercise, libraryExerciseID: libraryExerciseID,
                    health: ownHealthHistory, phone: ownPhoneHistory, strength: ownStrengthHistory, venue: venue
                )
                if !didPrefill && score.isEmpty && note.isEmpty && suggestions.count == 1, let item = suggestions.first {
                    didPrefill = true
                    fill(item)
                }
                await loadEligibleWorkouts()
            }
        }
        .onChange(of: session.profile.userID) { _, _ in dismiss() }
        .onChange(of: session.signedIn) { _, signedIn in if !signedIn { dismiss() } }
        .presentationDetents([.large])
    }
}



/// Typed fields for the locked competition rule. Raw points are never editable.
/// No health data is uploaded by this form, including body mass unless the
/// athlete explicitly enters it for a relative-strength attempt.
struct ATHLTHManualStrengthReportFields: View {
    struct SetInput: Identifiable {
        let id = UUID()
        var reps = ""
        var weight = ""
    }
    struct AttemptInput: Identifiable {
        let id = UUID()
        var reps = ""
        var weight = ""
        var seconds = ""
        var mass = ""
        var timerStartedAt: TimeInterval? = nil
        var sets = [SetInput()]
    }

    let rule: ATHLTHCompetitionMeasureDraft
    let unit: String
    let enabled: Bool
    var venue: ATHLTHCompetitionEnvironment = .any
    let onSubmit: @MainActor ([ATHLTHManualStrengthAttempt], String) async throws -> Void
    @State private var inputs = [AttemptInput()]
    @State private var note = ""
    @State private var busy = false
    @State private var errorMessage: String?

    private var needsReps: Bool { rule.measure != .holdTime && rule.measure != .volume }
    private var needsTime: Bool { [.holdTime, .repsInTime, .fastestReps].contains(rule.measure) }
    private var needsWeight: Bool {
        rule.measure != .volume && (
            [.heaviest, .heaviestForReps, .relativeStrength].contains(rule.measure) ||
            (rule.acceptsFixedLoad && rule.effectiveLoadMode == .shared)
        )
    }
    private func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "."))
    }
    private func weight(_ text: String) -> Double? {
        if rule.acceptsFixedLoad && rule.effectiveLoadMode == .bodyweight { return 0 }
        return number(text)
    }
    private var attempts: [ATHLTHManualStrengthAttempt]? {
        guard inputs.allSatisfy({ $0.timerStartedAt == nil }) else { return nil }
        let result = inputs.compactMap { input -> ATHLTHManualStrengthAttempt? in
            var attempt = ATHLTHManualStrengthAttempt(loadBasis: rule.loadBasis ?? .totalKilograms)
            if needsReps {
                guard let reps = Int(input.reps) else { return nil }
                attempt.repetitions = reps
            }
            if needsTime {
                guard let seconds = number(input.seconds) else { return nil }
                attempt.seconds = seconds
            }
            if needsWeight {
                guard let kg = weight(input.weight) else { return nil }
                attempt.kilograms = kg
            } else if rule.acceptsFixedLoad && rule.effectiveLoadMode == .bodyweight {
                attempt.kilograms = 0
            }
            if rule.measure == .relativeStrength {
                guard let mass = number(input.mass) else { return nil }
                attempt.bodyMassKG = mass
            }
            if rule.measure == .volume {
                let sets = input.sets.compactMap { item -> ATHLTHManualStrengthAttempt.VolumeSet? in
                    guard let reps = Int(item.reps), let kg = weight(item.weight) else { return nil }
                    return .init(repetitions: reps, kilograms: kg)
                }
                guard sets.count == input.sets.count else { return nil }
                attempt.volumeSets = sets
            }
            return attempt.result(for: rule) == nil ? nil : attempt
        }
        return result.count == inputs.count ? result : nil
    }
    private var best: Double? {
        attempts.flatMap { ATHLTHManualStrengthAttempt.best($0, for: rule) }
    }
    private var weightTitle: String {
        switch rule.loadBasis ?? .totalKilograms {
        case .kilogramsPerHand: return ATHLTHLocalization.choose(english: "Kg per hand", norwegian: "Kg per hånd")
        case .machineStackKilograms: return ATHLTHLocalization.choose(english: "Kg on the machine", norwegian: "Kg på apparatet")
        default: return ATHLTHLocalization.choose(english: "Total weight (kg)", norwegian: "Totalvekt (kg)")
        }
    }

    var body: some View {
        Section(rule.libraryName ?? ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")) {
            Text(rule.manualRuleSummary).font(.subheadline.weight(.medium))
            if let rules = rule.executionRules, !rules.isEmpty { Text(rules).font(.caption) }
            if venue != .any {
                Label(venue.title, systemImage: "checkmark.shield")
                    .font(.caption).foregroundStyle(.secondary)
                Text(venue.detail + ATHLTHLocalization.choose(english: " Confirm the training environment in the result note.", norwegian: " Bekreft treningsmiljøet i resultatnotatet."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Label("Manuell registrering · tillitsbasert", systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
            Label("Skjult for andre til alle har levert", systemImage: "lock")
                .font(.caption).foregroundStyle(.secondary)
        }
        ForEach($inputs) { $input in
            Section {
                if needsReps {
                    TextField("Repetisjoner", text: $input.reps).keyboardType(.numberPad)
                    if rule.measure.needsReps {
                        Text(rule.measure == .fastestReps
                            ? ATHLTHLocalization.choose(english: "Record exactly \(rule.repetitions) repetitions.", norwegian: "Registrer nøyaktig \(rule.repetitions) repetisjoner.")
                            : ATHLTHLocalization.choose(english: "At least \(rule.repetitions) repetitions.", norwegian: "Minst \(rule.repetitions) repetisjoner."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if needsWeight && rule.measure != .volume {
                    TextField(weightTitle, text: $input.weight).keyboardType(.decimalPad)
                    if rule.acceptsFixedLoad && rule.effectiveLoadMode == .shared {
                        Text(ATHLTHLocalization.choose(english: "Agreed load: \(rule.kilograms.formatted()) kg. Record the weight you actually used.", norwegian: "Avtalt belastning: \(rule.kilograms.formatted()) kg. Registrer faktisk brukt vekt."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if needsTime {
                    if enabled {
                        if let start = input.timerStartedAt {
                            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                                let elapsed = max(0, ProcessInfo.processInfo.systemUptime - start)
                                let limit = rule.measure == .repsInTime ? Double(rule.durationSeconds) : Double.infinity
                                VStack(alignment: .leading) {
                                    HStack {
                                        Text(min(elapsed, limit).formatted(.number.precision(.fractionLength(1))) + ATHLTHLocalization.choose(english: " sec", norwegian: " sek"))
                                            .font(.title3.monospacedDigit().weight(.semibold))
                                        Spacer()
                                        Button(elapsed >= limit ? ATHLTHLocalization.choose(english: "Use the time", norwegian: "Bruk tiden") : ATHLTHLocalization.choose(english: "Stop", norwegian: "Stopp")) {
                                            input.seconds = String((min(elapsed, limit) * 10).rounded(.down) / 10)
                                            input.timerStartedAt = nil
                                        }.buttonStyle(.borderless)
                                    }
                                    if elapsed >= limit {
                                        Label("Tiden er ute", systemImage: "timer").font(.caption.weight(.semibold))
                                    }
                                }
                            }
                        } else {
                            Button("Start stoppeklokke", systemImage: "timer") {
                                input.timerStartedAt = ProcessInfo.processInfo.systemUptime
                            }.buttonStyle(.borderless)
                        }
                        Text("Stoppeklokken er kun et hjelpemiddel. Du bekrefter selv resultatet.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    TextField("Tid (sek)", text: $input.seconds).keyboardType(.decimalPad)
                        .disabled(input.timerStartedAt != nil)
                    if rule.measure == .repsInTime {
                        Text(ATHLTHLocalization.choose(english: "At most \(rule.durationSeconds) seconds.", norwegian: "Maksimalt \(rule.durationSeconds) sekunder."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if rule.measure == .relativeStrength {
                    TextField("Egen kroppsvekt (kg)", text: $input.mass).keyboardType(.decimalPad)
                    Text("Brukes til å beregne resultatet. Bare forholdstallet deles.").font(.caption).foregroundStyle(.secondary)
                }
                if rule.measure == .volume {
                    ForEach($input.sets) { $set in
                        HStack {
                            TextField("Reps", text: $set.reps).keyboardType(.numberPad)
                            if rule.effectiveLoadMode != .bodyweight {
                                TextField(weightTitle, text: $set.weight).keyboardType(.decimalPad)
                            }
                            if input.sets.count > 1 {
                                Button(role: .destructive) {
                                    let id = set.id
                                    input.sets.removeAll { $0.id == id }
                                } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Fjern sett")
                            }
                        }
                    }
                    if input.sets.count < 100 {
                        Button("Legg til sett", systemImage: "plus.circle") { input.sets.append(SetInput()) }
                    }
                }
                if inputs.count > 1 {
                    Button("Fjern forsøk", role: .destructive) {
                        let id = input.id
                        inputs.removeAll { $0.id == id }
                    }
                }
            } header: {
                Text(ATHLTHLocalization.choose(english: "Attempt ", norwegian: "Forsøk ") + String((inputs.firstIndex(where: { $0.id == input.id }) ?? 0) + 1))
            }
        }
        if inputs.count < rule.attempts {
            Button("Legg til forsøk", systemImage: "plus.circle") { inputs.append(AttemptInput()) }
        }
        Section("Resultat") {
            if let best {
                Text(best.formatted(.number.precision(.fractionLength(0...3))) + " " + unit)
                    .font(.title2.weight(.semibold).monospacedDigit())
                Text("Beste gyldige forsøk teller.").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Fyll inn målingene i henhold til de avtalte reglene.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            TextField("Merknad (valgfritt)", text: $note, axis: .vertical).lineLimit(1...3)
            if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
            Button("Send resultat") {
                Task {
                    guard enabled, !busy, let attempts, best != nil else { return }
                    busy = true
                    defer { busy = false }
                    do { try await onSubmit(attempts, String(note.prefix(500))) }
                    catch { errorMessage = error.localizedDescription }
                }
            }
            .disabled(!enabled || busy || best == nil)
        }
    }
}

/// Private pacer setup only; official score and source-workout evidence remain
/// in the normal competition submission flow.
struct ATHLTHCompetitionPersonalGhostReview: Equatable {
    let candidateID: UUID
    let title: String
    let pace: Double
    let distance: Double?
    let duration: Double?
}

enum ATHLTHCompetitionPersonalGhostPolicy {
    static func validPace(_ pace: Double) -> Bool { (120...1800).contains(pace) && pace.isFinite }

    static func supportsTarget(activity: String, metric: String, target: Double?) -> Bool {
        guard activity == "running", let target, target.isFinite else { return false }
        switch metric {
        case "distance": return (200...100_000).contains(target)
        case "duration": return (60...86_400).contains(target)
        default: return false
        }
    }

    static func supports(tournament: ATHLTHTournamentRemote, exercise: ATHLTHSharedEventExerciseRow) -> Bool {
        let rules = tournament.raceRules
        // Do not bypass restricted course, hardware, sprint or equipment
        // rules. Unsupported cases keep their established reporting flow.
        guard tournament.status == "active", tournament.singleEventMode,
              rules.exerciseScoringVersion == 2, rules.discipline == .workout,
              rules.recordingDevice == .any, rules.routeID == nil,
              rules.equipmentRules.isEmpty, rules.isValid, rules.isOperational,
              ["any", "outdoor"].contains(tournament.requiredEnvironment),
              exercise.canSubmit,
              rules.endDate.map({ Date() < $0 }) ?? true,
              tournament.raceSignalAt.map({ Date() >= $0 }) ?? true else { return false }
        return supportsTarget(activity: exercise.activity, metric: exercise.metric, target: exercise.targetValue)
    }
}

// Import the temporary Photos file, not its entire original Data payload.
// The only retained object is the small, metadata-free review JPEG.
private struct ATHLTHCompetitionEvidenceImage: Transferable, Sendable {
    let jpeg: Data
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image, shouldAttemptToOpenInPlace: true) { received in
            try Task.checkCancellation()
            guard let source = CGImageSourceCreateWithURL(received.file as CFURL,
                [kCGImageSourceShouldCache: false] as CFDictionary) else {
                throw URLError(.cannotDecodeContentData)
            }
            for pixels in [1024, 768, 512, 384, 256] {
                try Task.checkCancellation()
                guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: pixels,
                    kCGImageSourceShouldCacheImmediately: true
                ] as CFDictionary) else { continue }
                for quality in [0.72, 0.5, 0.32, 0.15] {
                    let bytes = NSMutableData()
                    guard let destination = CGImageDestinationCreateWithData(bytes as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else { continue }
                    CGImageDestinationAddImage(destination, image,
                        [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
                    if CGImageDestinationFinalize(destination), bytes.length <= ATHLTHCompetitionManualDistancePolicy.maximumPhotoBytes {
                        return Self(jpeg: bytes as Data)
                    }
                }
            }
            throw URLError(.cannotDecodeContentData)
        }
    }
}
