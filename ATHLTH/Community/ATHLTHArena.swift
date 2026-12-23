import Foundation
import SwiftUI

// MARK: - Arena draft foundation
// This is deliberately separate from ATHLTHChallenge and Weekly Challenge.
// Drafts are local to their creator until a server-authorized multiplayer
// workflow (invites, approval, results) has been implemented.

enum ATHLTHArenaScope: String, CaseIterable, Codable, Identifiable {
    case duel
    case friends
    case club

    var id: String { rawValue }

    var title: String {
        switch self {
        case .duel: return ATHLTHLocalization.choose(english: "1 vs 1", norwegian: "1 mot 1")
        case .friends: return ATHLTHLocalization.choose(english: "Friends", norwegian: "Venner")
        case .club: return ATHLTHLocalization.choose(english: "Club", norwegian: "Klubb")
        }
    }

    var symbol: String {
        switch self {
        case .duel: return "person.2.fill"
        case .friends: return "person.3.fill"
        case .club: return "shield.lefthalf.filled"
        }
    }
}

enum ATHLTHArenaScoring: String, CaseIterable, Codable, Identifiable {
    case winner = "winner"
    case podium = "podium"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .winner:
            return ATHLTHLocalization.choose(
                english: "Winner gets 1 point",
                norwegian: "Vinneren får 1 poeng"
            )
        case .podium:
            return ATHLTHLocalization.choose(
                english: "Podium: 3 / 2 / 1 points",
                norwegian: "Pall: 3 / 2 / 1 poeng"
            )
        }
    }
}

/// The primary Arena action is a view-only interpretation of server state.
/// It never marks rounds complete or assigns points. The server remains
/// authoritative for invitations, approvals and score settlement.
enum ATHLTHArenaNextAction: Equatable {
    case respondToInvite
    case addRound
    case approveRule(UUID)
    case waitingForInvites
    case waitingForPlayers
    case waitingForRules
    case startSeries
    case runRoute
    case compete
    case reviewScores
    case finalStandings

    static func resolve(
        status: String,
        response: String?,
        isOrganizer: Bool,
        roundIDs: [UUID],
        personallyApproved: Set<UUID>,
        allRulesApproved: Bool,
        pendingInvites: Int,
        acceptedCount: Int,
        hasUnacceptedMembers: Bool = false,
        hasRoute: Bool,
        deadlinePassed: Bool
    ) -> ATHLTHArenaNextAction? {
        if response == "invited" { return .respondToInvite }
        guard response == "accepted" else { return nil }
        switch status {
        case "draft":
            if roundIDs.isEmpty {
                return isOrganizer ? .addRound : .waitingForRules
            }
            if let roundID = roundIDs.first(where: {
                !personallyApproved.contains($0)
            }) {
                return .approveRule(roundID)
            }
            if pendingInvites > 0 { return .waitingForInvites }
            // Declined/deleted slots must be dealt with before the start gate.
            // Do not advertise "Start" solely because remaining athletes approved.
            if hasUnacceptedMembers || acceptedCount < 2 {
                return .waitingForPlayers
            }
            if !allRulesApproved { return .waitingForRules }
            return isOrganizer ? .startSeries : .waitingForRules
        case "active":
            if deadlinePassed { return .reviewScores }
            return hasRoute ? .runRoute : .compete
        case "completed":
            return .finalStandings
        default:
            return nil
        }
    }
}

enum ATHLTHArenaRoundTemplate: String, CaseIterable, Codable, Identifiable {
    case fastest5K
    case fastest1K
    case fastestDistance
    case fastestRoute
    case mostDistance
    case mostWorkouts
    case mostRepetitions
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fastest5K: return ATHLTHLocalization.choose(english: "Fastest 5 km", norwegian: "Raskeste 5 km")
        case .fastest1K: return ATHLTHLocalization.choose(english: "Fastest 1 km", norwegian: "Raskeste 1 km")
        case .fastestDistance: return ATHLTHLocalization.choose(english: "Custom distance", norwegian: "Valgfri distanse")
        case .fastestRoute: return ATHLTHLocalization.choose(english: "Route time trial", norwegian: "Ruteutfordring")
        case .mostDistance: return ATHLTHLocalization.choose(english: "Most distance", norwegian: "Flest kilometer")
        case .mostWorkouts: return ATHLTHLocalization.choose(english: "Most workouts", norwegian: "Flest treningsøkter")
        case .mostRepetitions: return ATHLTHLocalization.choose(english: "Most repetitions", norwegian: "Flest repetisjoner")
        case .custom: return ATHLTHLocalization.choose(english: "Custom round", norwegian: "Egen runde")
        }
    }

    var explanation: String {
        switch self {
        case .fastest5K, .fastest1K, .fastestDistance:
            return ATHLTHLocalization.choose(
                english: "The fastest qualifying time wins.",
                norwegian: "Raskeste gyldige tid vinner."
            )
        case .fastestRoute:
            return ATHLTHLocalization.choose(
                english: "Complete the agreed route. Route results need participant review; automatic GPS verification is not yet supported.",
                norwegian: "Fullfør avtalt rute. Ruteresultater godkjennes av deltakerne; automatisk GPS-kontroll støttes ikke ennå."
            )
        case .mostDistance:
            return ATHLTHLocalization.choose(
                english: "Most qualifying distance during the round wins.",
                norwegian: "Flest gyldige kilometer i runden vinner."
            )
        case .mostWorkouts:
            return ATHLTHLocalization.choose(
                english: "Most qualifying workouts wins. Minimum length must be set before starting.",
                norwegian: "Flest godkjente økter vinner. Minste øktlengde må bestemmes før start."
            )
        case .mostRepetitions:
            return ATHLTHLocalization.choose(
                english: "Exercise and repetition requirements must be agreed before starting.",
                norwegian: "Øvelse og krav til repetisjoner må avtales før start."
            )
        case .custom:
            return ATHLTHLocalization.choose(
                english: "Agree on a measurable result and verification before starting.",
                norwegian: "Avtal et målbart resultat og verifisering før start."
            )
        }
    }
}

struct ATHLTHArenaRoundDraft: Codable, Identifiable, Equatable {
    var id = UUID()
    var template: ATHLTHArenaRoundTemplate
    var title: String
    var rules: String
    /// Structured fields for distance and route rounds; older drafts decode nil.
    var targetDistanceMeters: Double? = nil
    var routeSnapshot: ChallengeRouteSnapshot? = nil
}

struct ATHLTHArenaCompetitionDraft: Codable, Identifiable {
    var id = UUID()
    var ownerID: UUID
    var title: String
    var scope: ATHLTHArenaScope
    var scoring: ATHLTHArenaScoring
    var durationDays: Int
    var participantIDs: [UUID]
    var clubID: UUID?
    var createdAt = Date()
    var rounds: [ATHLTHArenaRoundDraft] = []
}


// MARK: - Publication preflight

/// Mirrors the published Arena limits before a remote write. The backend
/// remains the authority for membership, invitations and competition starts.
enum ATHLTHArenaDraftIssue: Equatable {
    case missingTitle, titleTooLong, invalidDuration, invalidInvitees
    case duelNeedsOneOpponent, missingClub, missingRounds, tooManyRounds
    case invalidRound, invalidDistance, missingRoute

    var message: String {
        switch self {
        case .missingTitle:
            return ATHLTHLocalization.choose(
                english: "Give the competition a name before inviting.",
                norwegian: "Gi konkurransen et navn før du inviterer."
            )
        case .titleTooLong:
            return ATHLTHLocalization.choose(
                english: "The competition name can have up to 80 characters.",
                norwegian: "Konkurransenavnet kan ha maksimalt 80 tegn."
            )
        case .invalidDuration:
            return ATHLTHLocalization.choose(
                english: "Choose a duration from 1 to 90 days.",
                norwegian: "Velg en varighet mellom 1 og 90 dager."
            )
        case .invalidInvitees:
            return ATHLTHLocalization.choose(
                english: "Select 1–20 different participants, excluding yourself.",
                norwegian: "Velg 1–20 forskjellige deltakere, uten deg selv."
            )
        case .duelNeedsOneOpponent:
            return ATHLTHLocalization.choose(
                english: "A 1-on-1 duel requires exactly one opponent.",
                norwegian: "En 1-mot-1-duell krever nøyaktig én motstander."
            )
        case .missingClub:
            return ATHLTHLocalization.choose(
                english: "Choose a Club before sending invitations.",
                norwegian: "Velg en klubb før du sender invitasjoner."
            )
        case .missingRounds:
            return ATHLTHLocalization.choose(
                english: "Add at least one round before sending invitations.",
                norwegian: "Legg til minst én runde før du sender invitasjoner."
            )
        case .tooManyRounds:
            return ATHLTHLocalization.choose(
                english: "A competition can contain up to 16 rounds. Remove a round to continue.",
                norwegian: "En konkurranse kan ha maksimalt 16 runder. Fjern en runde for å fortsette."
            )
        case .invalidRound:
            return ATHLTHLocalization.choose(
                english: "One or more rounds need a valid name and rules.",
                norwegian: "Én eller flere runder mangler gyldig navn eller regler."
            )
        case .invalidDistance:
            return ATHLTHLocalization.choose(
                english: "Choose a valid round distance between 0.1 and 500 km.",
                norwegian: "Velg en gyldig rundedistanse mellom 0,1 og 500 km."
            )
        case .missingRoute:
            return ATHLTHLocalization.choose(
                english: "A route round needs a saved route with a valid preview.",
                norwegian: "En ruterunde må ha en lagret rute med gyldig forhåndsvisning."
            )
        }
    }
}

enum ATHLTHArenaDraftValidation {
    static func issue(for draft: ATHLTHArenaCompetitionDraft) -> ATHLTHArenaDraftIssue? {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { return .missingTitle }
        if title.count > 80 { return .titleTooLong }
        if !(1...90).contains(draft.durationDays) { return .invalidDuration }
        if draft.scope == .club && draft.clubID == nil { return .missingClub }

        let invitees = draft.participantIDs
        if !(1...20).contains(invitees.count) ||
            invitees.contains(draft.ownerID) ||
            Set(invitees).count != invitees.count {
            return .invalidInvitees
        }
        if draft.scope == .duel && invitees.count != 1 {
            return .duelNeedsOneOpponent
        }
        if draft.rounds.isEmpty { return .missingRounds }
        if draft.rounds.count > 16 { return .tooManyRounds }
        if Set(draft.rounds.map(\.id)).count != draft.rounds.count {
            return .invalidRound
        }

        for round in draft.rounds {
            let name = round.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let rules = round.rules.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty || name.count > 80 || rules.isEmpty || rules.count > 600 {
                return .invalidRound
            }
            if round.template == .fastestDistance || round.template == .fastestRoute {
                guard let distance = round.targetDistanceMeters,
                      distance.isFinite, (100...500_000).contains(distance) else {
                    return .invalidDistance
                }
            }
            if round.template == .fastestRoute {
                guard let route = round.routeSnapshot,
                      route.distanceKilometers.isFinite,
                      (0.1...500).contains(route.distanceKilometers),
                      (2...1_500).contains(route.coordinates.count),
                      route.coordinates.allSatisfy({
                          $0.latitude.isFinite && $0.longitude.isFinite &&
                          (-90...90).contains($0.latitude) &&
                          (-180...180).contains($0.longitude)
                      }) else {
                    return .missingRoute
                }
                if abs((round.targetDistanceMeters ?? 0) -
                       route.distanceKilometers * 1_000) > 1 {
                    return .invalidDistance
                }
            }
        }
        return nil
    }
}

enum ATHLTHArenaDraftStorage {
    private static func key(for userID: UUID) -> String {
        AccountLocalStorage.key("arenaDrafts", userID: userID)
    }

    static func load(for userID: UUID) -> [ATHLTHArenaCompetitionDraft] {
        guard let data = UserDefaults.standard.data(forKey: key(for: userID)),
              let decoded = try? JSONDecoder().decode(
                [ATHLTHArenaCompetitionDraft].self,
                from: data
              ) else {
            return []
        }
        return decoded.filter { $0.ownerID == userID }
            .sorted { $0.createdAt > $1.createdAt }
    }

    static func save(_ drafts: [ATHLTHArenaCompetitionDraft], for userID: UUID) {
        guard let encoded = try? JSONEncoder().encode(
            drafts.filter { $0.ownerID == userID }
        ) else { return }
        UserDefaults.standard.set(encoded, forKey: key(for: userID))
    }

    static func removeForDeletedAccount(_ userID: UUID) {
        UserDefaults.standard.removeObject(forKey: key(for: userID))
    }
}

// MARK: - Community entry point

private enum ATHLTHArenaCreationMode: String, Identifiable {
    case challenge
    case route
    case distance
    case strength
    case series
    case teamRelay

    var id: String { rawValue }
}

/// A team competition needs at least two athletes on each side and an
/// even total roster, including the organizer. It is still only a draft
/// until the invited athletes consent and the organizer configures teams.
enum ATHLTHArenaTeamStartRules {
    static func validInviteeCount(_ count: Int) -> Bool {
        (3...19).contains(count) && count.isMultiple(of: 2) == false
    }
}

/// Full competition history, status and archive controls. Opened only on
/// demand so the Arena landing page stays focused on active competitions.
struct ATHLTHArenaAllCompetitionsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(ATHLTHLocalization.choose(
                    english: "All competitions",
                    norwegian: "Alle konkurranser"
                ))
                .font(ATHLTHArenaLightStyle.editorialTitle(31))
                .foregroundStyle(ATHLTHArenaLightStyle.ink)

                ATHLTHArenaOnlineSection()
            }
            .padding(17)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(ATHLTHArenaLightStyle.canvasBackground)
        .environment(\.colorScheme, .light)
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Competitions", norwegian: "Konkurranser"
        ))
        .navigationBarTitleDisplayMode(.inline)
    }
}


/// Dedicated destination so a seasons quick tile really opens standings,
/// rather than expanding an offscreen disclosure group.
struct ATHLTHArenaSeasonsDestination: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ATHLTHArenaSeasonsSection()
            }
            .padding(17)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(ATHLTHArenaLightStyle.canvasBackground)
        .environment(\.colorScheme, .light)
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Seasons", norwegian: "Sesonger"
        ))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Creating a series

// MARK: - Editing a competition draft and its proposed rounds

struct ATHLTHArenaDraftDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ATHLTHArenaCompetitionDraft
    @State private var showingAddRound = false
    @State private var roundToEdit: ATHLTHArenaRoundDraft?

    let onSave: (ATHLTHArenaCompetitionDraft) -> Void
    let onPublished: (UUID) -> Void

    @State private var publishing = false
    @State private var publishError: String?

    private var validationIssue: ATHLTHArenaDraftIssue? {
        ATHLTHArenaDraftValidation.issue(for: draft)
    }

    init(
        draft: ATHLTHArenaCompetitionDraft,
        onSave: @escaping (ATHLTHArenaCompetitionDraft) -> Void,
        onPublished: @escaping (UUID) -> Void
    ) {
        _draft = State(initialValue: draft)
        self.onSave = onSave
        self.onPublished = onPublished
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("ATHLTH · ARENA")
                        .font(ATHLTHArenaLightStyle.eyebrow)
                        .tracking(2)
                        .foregroundStyle(ATHLTHArenaLightStyle.warmGold)

                    Text(draft.title)
                        .font(ATHLTHArenaLightStyle.editorialTitle(29))
                        .foregroundStyle(ATHLTHArenaLightStyle.ink)
                    Text("\(draft.scope.title) · \(draft.durationDays) " +
                         ATHLTHLocalization.choose(english: "days", norwegian: "dager"))
                        .font(.subheadline)
                        .foregroundStyle(ATHLTHArenaLightStyle.secondary)
                    Text(draft.scoring.title)
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaLightStyle.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(ATHLTHArenaLightStyle.card(21))

                HStack {
                    Text(ATHLTHLocalization.choose(english: "Rounds", norwegian: "Runder"))
                        .font(.headline)
                    Spacer()
                    Text("\(draft.rounds.count)")
                        .foregroundStyle(ATHLTHArenaLightStyle.secondary)
                }

                if draft.rounds.isEmpty {
                    Text(ATHLTHLocalization.choose(
                        english: "Add the first round. All rules can be revised before invitations are enabled.",
                        norwegian: "Legg til den første runden. Reglene kan endres før invitasjoner aktiveres."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(ATHLTHArenaLightStyle.secondary)
                    .padding(16)
                }

                ForEach(draft.rounds) { round in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\((draft.rounds.firstIndex(where: { $0.id == round.id }) ?? 0) + 1)")
                            .font(.headline)
                            .foregroundStyle(ATHLTHTheme.accentDeep)
                            .frame(width: 27)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(round.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHArenaLightStyle.ink)
                            Text(round.rules)
                                .font(.caption)
                                .foregroundStyle(ATHLTHArenaLightStyle.secondary)
                        }
                        Spacer(minLength: 3)
                        Button {
                            roundToEdit = round
                        } label: {
                            Image(systemName: "pencil")
                                .foregroundStyle(ATHLTHTheme.accentDeep)
                        }
                        .accessibilityLabel(ATHLTHLocalization.choose(
                            english: "Edit round rules", norwegian: "Rediger rundereglene"
                        ))
                        Button(role: .destructive) {
                            draft.rounds.removeAll { $0.id == round.id }
                            onSave(draft)
                        } label: {
                            Image(systemName: "minus.circle")
                                .foregroundStyle(ATHLTHArenaLightStyle.secondary)
                        }
                        .accessibilityLabel(ATHLTHLocalization.choose(
                            english: "Remove round", norwegian: "Fjern runde"
                        ))
                    }
                    .padding(14)
                    .background(ATHLTHArenaLightStyle.card(17))
                }

                Button {
                    showingAddRound = true
                } label: {
                    Label(ATHLTHLocalization.choose(
                        english: "Add round", norwegian: "Legg til runde"
                    ), systemImage: "plus")
                    .frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.borderedProminent)
                .tint(ATHLTHTheme.accentDeep)
                .disabled(draft.rounds.count >= 16)
                if draft.rounds.count >= 16 {
                    Text(ATHLTHArenaDraftIssue.tooManyRounds.message)
                        .font(.caption)
                        .foregroundStyle(ATHLTHArenaLightStyle.secondary)
                }

                VStack(alignment: .leading, spacing: 9) {
                    if draft.scope == .club && draft.clubID == nil {
                        Text(ATHLTHLocalization.choose(
                            english: "Choose a Club when creating a new draft.",
                            norwegian: "Velg en klubb når du oppretter et nytt utkast."
                        ))
                        .font(.footnote)
                        .foregroundStyle(ATHLTHArenaLightStyle.secondary)
                    } else {
                        Button {
                            Task { await publishDraft() }
                        } label: {
                            HStack {
                                if publishing {
                                    ProgressView().tint(.white)
                                }
                                Label(ATHLTHLocalization.choose(
                                    english: "Send invitations",
                                    norwegian: "Send invitasjoner"
                                ), systemImage: "paperplane.fill")
                            }
                            .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ATHLTHTheme.accentDeep)
                        .disabled(publishing || validationIssue != nil)
                    }

                    if let issue = validationIssue {
                        Label(issue.message, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(ATHLTHArenaLightStyle.secondary)
                    }
                    if let publishError {
                        Text(publishError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    Text(ATHLTHLocalization.choose(
                        english: "A published series becomes a shared, pre-start lobby. It does not automatically begin a competition.",
                        norwegian: "En publisert serie blir et delt lobby-utkast. Konkurransen starter ikke automatisk."
                    ))
                    .font(.caption)
                    .foregroundStyle(ATHLTHArenaLightStyle.secondary)
                }

                VStack(alignment: .leading, spacing: 7) {
                    Label(ATHLTHLocalization.choose(
                        english: "Not started",
                        norwegian: "Ikke startet"
                    ), systemImage: "lock.shield")
                    .font(.subheadline.weight(.semibold))
                    Text(ATHLTHLocalization.choose(
                        english: "These are private drafts. Publishing sends Inbox invitations and opens a shared Arena lobby. Points require participant approval.",
                        norwegian: "Dette er private utkast. Publisering sender invitasjoner via innboksen og åpner en felles Arena-lobby. Poeng krever deltakernes godkjenning."
                    ))
                    .font(.footnote)
                }
                .foregroundStyle(ATHLTHArenaLightStyle.secondary)
                .padding(15)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ATHLTHTheme.accentDeep.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 17))
            }
            .padding(16)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(ATHLTHArenaLightStyle.canvasBackground)
        .environment(\.colorScheme, .light)
        .navigationTitle(ATHLTHLocalization.choose(
            english: "Competition series", norwegian: "Konkurranseserie"
        ))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingAddRound) {
            ATHLTHArenaAddRoundView { round in
                guard draft.rounds.count < 16 else { return }
                draft.rounds.append(round)
                onSave(draft)
            }
        }
        .sheet(item: $roundToEdit) { original in
            ATHLTHArenaEditRoundView(round: original) { updated in
                guard let index = draft.rounds.firstIndex(where: { $0.id == original.id })
                else { return }
                draft.rounds[index] = updated
                onSave(draft)
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(ATHLTHLocalization.choose(english: "Done", norwegian: "Ferdig")) {
                    onSave(draft)
                    dismiss()
                }
            }
        }
    }

    @MainActor
    private func publishDraft() async {
        guard !publishing, validationIssue == nil else { return }
        publishing = true
        publishError = nil
        defer { publishing = false }

        do {
            _ = try await ATHLTHArenaCloudService().publish(draft)
            onPublished(draft.id)
            dismiss()
        } catch {
            publishError = error.localizedDescription
        }
    }
}

/// Editing the descriptive rules never changes a structured distance or
/// route snapshot; the creator can remove/recreate a round to change its course.
private struct ATHLTHArenaEditRoundView: View {
    @Environment(\.dismiss) private var dismiss
    let round: ATHLTHArenaRoundDraft
    let onSave: (ATHLTHArenaRoundDraft) -> Void

    @State private var title: String
    @State private var rules: String

    init(
        round: ATHLTHArenaRoundDraft,
        onSave: @escaping (ATHLTHArenaRoundDraft) -> Void
    ) {
        self.round = round
        self.onSave = onSave
        _title = State(initialValue: round.title)
        _rules = State(initialValue: round.rules)
    }

    private var isValid: Bool {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail = rules.trimmingCharacters(in: .whitespacesAndNewlines)
        return (1...80).contains(name.count) &&
            (1...600).contains(detail.count)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(round.template.title)
                        .font(.subheadline.weight(.semibold))
                    if let distance = round.targetDistanceMeters {
                        Text(String(format: "%.2f km", distance / 1_000))
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                    if let route = round.routeSnapshot {
                        Text(route.title)
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                } header: {
                    Text(ATHLTHLocalization.choose(
                        english: "Round type", norwegian: "Type runde"
                    ))
                } footer: {
                    Text(ATHLTHLocalization.choose(
                        english: "To change the distance or route, remove this round and add a new one.",
                        norwegian: "For å endre distanse eller rute må du fjerne runden og legge til en ny."
                    ))
                }

                Section {
                    TextField(
                        ATHLTHLocalization.choose(
                            english: "Round name", norwegian: "Navn på runden"
                        ),
                        text: $title
                    )
                    TextField(
                        ATHLTHLocalization.choose(
                            english: "Rules and verification", norwegian: "Regler og verifisering"
                        ),
                        text: $rules, axis: .vertical
                    )
                    .lineLimit(3...8)
                } header: {
                    Text(ATHLTHLocalization.choose(
                        english: "Details", norwegian: "Detaljer"
                    ))
                } footer: {
                    Text(ATHLTHLocalization.choose(
                        english: "Maximum 80 characters in the name and 600 in the rules. Participants approve these rules before the competition starts.",
                        norwegian: "Maksimalt 80 tegn i navnet og 600 i reglene. Deltakerne må godkjenne reglene før konkurransen starter."
                    ))
                }
            }
            .scrollContentBackground(.hidden)
            .background(ATHLTHArenaLightStyle.canvasBackground)
            .navigationTitle(ATHLTHLocalization.choose(
                english: "Edit round", norwegian: "Rediger runde"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Cancel", norwegian: "Avbryt"
                    )) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(
                        english: "Save", norwegian: "Lagre"
                    )) {
                        guard isValid else { return }
                        var updated = round
                        updated.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        updated.rules = rules.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(updated)
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
        .environment(\.colorScheme, .light)
        .tint(ATHLTHArenaLightStyle.action)
    }
}

struct ATHLTHArenaAddRoundView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore
    let onAdd: (ATHLTHArenaRoundDraft) -> Void

    @State private var template: ATHLTHArenaRoundTemplate = .fastest5K
    @State private var title = ATHLTHArenaRoundTemplate.fastest5K.title
    @State private var rules = ATHLTHArenaRoundTemplate.fastest5K.explanation
    @State private var exerciseName = ""
    @State private var distanceText = "5"
    @State private var selectedRoute: TrainingRoute?
    @State private var showingSavedRoutes = false

    private var distanceKM: Double? {
        guard let value = Double(
            distanceText.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ",", with: ".")
        ), value.isFinite, (0.1...500).contains(value) else { return nil }
        return value
    }

    private var routeSnapshot: ChallengeRouteSnapshot? {
        guard template == .fastestRoute,
              let route = selectedRoute,
              route.distanceKilometers.isFinite,
              (0.1...500).contains(route.distanceKilometers),
              route.coordinates.count >= 2,
              route.coordinates.allSatisfy({
                  $0.latitude.isFinite && $0.longitude.isFinite &&
                  (-90...90).contains($0.latitude) &&
                  (-180...180).contains($0.longitude)
              }) else { return nil }
        // Share a bounded route preview only with competition participants.
        // Full GPS verification is intentionally NOT inferred from this shape.
        let stride = max(1, Int(ceil(Double(route.coordinates.count) / 1_400)))
        let reduced = route.coordinates.enumerated().compactMap { index, value in
            (index % stride == 0 || index == route.coordinates.count - 1) ? value : nil
        }
        guard (2...1_500).contains(reduced.count) else { return nil }
        return ChallengeRouteSnapshot(
            routeID: route.id,
            title: route.title,
            distanceKilometers: route.distanceKilometers,
            coordinates: reduced
        )
    }

    private var isValid: Bool {
        let hasText = !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !rules.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        switch template {
        case .fastestDistance: return hasText && distanceKM != nil
        case .fastestRoute: return hasText && routeSnapshot != nil
        case .mostRepetitions:
            return hasText && !exerciseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default: return hasText
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(ATHLTHLocalization.choose(
                        english: "Round type", norwegian: "Type utfordring"
                    ), selection: $template) {
                        ForEach(ATHLTHArenaRoundTemplate.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    TextField(ATHLTHLocalization.choose(
                        english: "Round name", norwegian: "Navn på runden"
                    ), text: $title)
                }

                if template == .fastestDistance {
                    Section {
                        HStack {
                            TextField(ATHLTHLocalization.choose(
                                english: "Distance in km", norwegian: "Distanse i km"
                            ), text: $distanceText)
                            .keyboardType(.decimalPad)
                            Text("km").foregroundStyle(.secondary)
                        }
                        if distanceKM == nil {
                            Text(ATHLTHLocalization.choose(
                                english: "Choose between 0.1 and 500 km.",
                                norwegian: "Velg mellom 0,1 og 500 km."
                            ))
                            .font(.caption)
                            .foregroundStyle(.red)
                        }
                    } header: {
                        Text(ATHLTHLocalization.choose(
                            english: "Competition distance", norwegian: "Konkurransedistanse"
                        ))
                    }
                }

                if template == .fastestRoute {
                    Section {
                        Button {
                            showingSavedRoutes = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(selectedRoute?.title ?? ATHLTHLocalization.choose(
                                        english: "Choose or build a route",
                                        norwegian: "Velg eller lag en rute"
                                    ))
                                    if let route = selectedRoute {
                                        Text(String(format: "%.2f km", route.distanceKilometers))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                            }
                        }
                        .buttonStyle(.plain)
                        Text(ATHLTHLocalization.choose(
                            english: "The route preview is shared with invited participants. Route results require manual approval; GPS matching is not yet automatic.",
                            norwegian: "Ruten deles med inviterte deltakere. Ruteresultater krever manuell godkjenning; GPS-matching er ikke automatisk ennå."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    } header: {
                        Text(ATHLTHLocalization.choose(
                            english: "Competition route", norwegian: "Konkurranserute"
                        ))
                    }
                }

                Section {
                    if template == .mostRepetitions {
                        TextField(ATHLTHLocalization.choose(
                            english: "Exercise to compete in (required)",
                            norwegian: "Øvelsen dere konkurrerer i (påkrevd)"
                        ), text: $exerciseName)
                    }
                    TextField(ATHLTHLocalization.choose(
                        english: "Rules and verification",
                        norwegian: "Regler og verifisering"
                    ), text: $rules, axis: .vertical)
                        .lineLimit(2...5)
                } footer: {
                    Text(ATHLTHLocalization.choose(
                        english: "Participants approve the rules before the competition starts.",
                        norwegian: "Deltakerne må godkjenne reglene før konkurransen starter."
                    ))
                }
            }
            .scrollContentBackground(.hidden)
            .background(ATHLTHArenaLightStyle.canvasBackground)
            .navigationTitle(ATHLTHLocalization.choose(
                english: "New round", norwegian: "Ny runde"
            ))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: template) { _, value in
                title = value.title
                rules = value.explanation
            }
            .sheet(isPresented: $showingSavedRoutes) {
                NavigationStack {
                    SavedRoutesView(
                        selectionTitle: ATHLTHLocalization.choose(
                            english: "Competition route",
                            norwegian: "Konkurranserute"
                        ),
                        onSelect: { route in
                            selectedRoute = route
                            showingSavedRoutes = false
                        }
                    )
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(ATHLTHLocalization.choose(
                                english: "Close", norwegian: "Lukk"
                            )) { showingSavedRoutes = false }
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(ATHLTHLocalization.choose(english: "Cancel", norwegian: "Avbryt")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(ATHLTHLocalization.choose(english: "Add", norwegian: "Legg til")) {
                        let prefix = template == .mostRepetitions
                            ? "Øvelse: " + exerciseName.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
                            : ""
                        let detail = template == .fastestDistance && distanceKM != nil
                            ? "Distanse: " + String(format: "%.2f km. ", distanceKM!) : ""
                        onAdd(ATHLTHArenaRoundDraft(
                            template: template,
                            title: String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)),
                            rules: String((prefix + detail +
                                rules.trimmingCharacters(in: .whitespacesAndNewlines)).prefix(600)),
                            targetDistanceMeters: template == .fastestDistance
                                ? distanceKM.map { $0 * 1_000 } :
                                (template == .fastestRoute
                                    ? routeSnapshot.map { $0.distanceKilometers * 1_000 }
                                    : nil),
                            routeSnapshot: routeSnapshot
                        ))
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
            .environment(\.colorScheme, .light)
            .tint(ATHLTHArenaLightStyle.action)
        }
    }
}
