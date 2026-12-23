import Foundation
import Supabase
import SwiftUI

/// Scheduled, score-eligible tournament exercises for the signed-in athlete.
/// One item per physical exercise; Home shows either the opening or the
/// deadline on the day concerned, without duplicating it on one date.
struct ATHLTHTournamentCalendarItem: Identifiable, Hashable {
    let id: UUID  // Server-owned exercise slot ID; stable across resyncs.
    let tournamentID: UUID
    let tournamentTitle: String
    let exerciseTitle: String
    let opensAt: Date
    let deadlineAt: Date
    let exerciseNumber: Int
    let phase: String

    func relevantDate(on day: Date, calendar: Calendar = .current) -> Date? {
        let opens = calendar.isDate(opensAt, inSameDayAs: day)
        let closes = calendar.isDate(deadlineAt, inSameDayAs: day)
        if opens { return opensAt }
        if closes { return deadlineAt }
        return nil
    }

    func isDeadline(on day: Date, calendar: Calendar = .current) -> Bool {
        calendar.isDate(deadlineAt, inSameDayAs: day) &&
            !calendar.isDate(opensAt, inSameDayAs: day)
    }

    /// An exercise with a 48-hour completion window also belongs to the
    /// intervening day. It does not gain a fabricated calendar start time.
    func isOngoing(on day: Date, calendar: Calendar = .current) -> Bool {
        guard let interval = calendar.dateInterval(of: .day, for: day) else {
            return false
        }
        return opensAt < interval.end && deadlineAt >= interval.start &&
            relevantDate(on: day, calendar: calendar) == nil
    }

    var readableTitle: String { "\(exerciseTitle) · \(tournamentTitle)" }
}

@MainActor
final class ATHLTHTournamentCalendarStore: ObservableObject {
    @Published private(set) var items: [ATHLTHTournamentCalendarItem] = []
    @Published private(set) var tournaments: [UUID: ATHLTHTournamentRemote] = [:]
    @Published private(set) var accountID: UUID?
    @Published private(set) var lastRefreshedAt: Date?
    @Published private(set) var errorMessage: String?

    private let tournamentCloud = ATHLTHTournamentCloudService()
    private let lobbyCloud = ATHLTHTournamentLobbyCloudService()
    private var isRefreshing = false
    private var refreshGeneration = UUID()

    private struct LinkedClubRound: Decodable {
        let match_id: UUID
        let tournament_id: UUID
        let approved_at: Date?
    }

    func reset() {
        refreshGeneration = UUID()
        isRefreshing = false
        items = []
        tournaments = [:]
        accountID = nil
        lastRefreshedAt = nil
        errorMessage = nil
    }

    /// Returns false on an incomplete fetch: Calendar must not erase
    /// previously synced ATHLTH events merely because the network failed.
    @discardableResult
    func refresh(for userID: UUID, force: Bool = false) async -> Bool {
        guard !Task.isCancelled else { return false }
        if accountID != userID {
            reset()
            accountID = userID
            let initialGeneration = refreshGeneration
            await ATHLTHTournamentExerciseReminderScheduler.reconcile(
                items: [], accountID: userID
            )
            guard !Task.isCancelled, accountID == userID, refreshGeneration == initialGeneration else { return false }
        }
        if isRefreshing { return lastRefreshedAt != nil }
        if !force, let lastRefreshedAt,
           Date().timeIntervalSince(lastRefreshedAt) < 90 { return true }
        isRefreshing = true
        let generation = refreshGeneration
        func ownsRefresh() -> Bool {
            !Task.isCancelled && accountID == userID && refreshGeneration == generation
        }
        defer { if refreshGeneration == generation { isRefreshing = false } }

        do {
            let ids = try await tournamentCloud.myTournamentIDs(userID: userID)
            guard ownsRefresh() else { return false }
            if ids.isEmpty {
                tournaments = [:]
                items = []
                lastRefreshedAt = Date()
                errorMessage = nil
                await ATHLTHTournamentExerciseReminderScheduler.reconcile(
                    items: [], accountID: userID
                )
                return ownsRefresh()
            }
            let all = try await tournamentCloud.visibleTournaments()
            guard ownsRefresh() else { return false }
            let active = all.filter {
                ids.contains($0.id) && $0.status == "active"
            }
            var newItems: [ATHLTHTournamentCalendarItem] = []
            var scheduledClubEvents: [ATHLTHTournamentRemote] = []
            let now = Date()
            let windowEnd = Calendar.current.date(
                byAdding: .day, value: 90, to: now
            ) ?? now.addingTimeInterval(90 * 86_400)

            let upcoming = all.filter {
                ids.contains($0.id) && $0.status == "inviting" &&
                $0.startMode == "scheduled" && $0.singleEventMode &&
                $0.plannedStartsAt.map { $0 >= now && $0 <= windowEnd } == true
            }
            if !upcoming.isEmpty {
                let links: [LinkedClubRound] = try await SupabaseEnvironment.client
                    .from("arena_club_event_links").select("match_id,tournament_id,approved_at")
                    .in("tournament_id", values: upcoming.map { $0.id.uuidString }).execute().value
                let approved = links.filter { $0.approved_at != nil }
                if !approved.isEmpty {
                    let rounds: [ATHLTHClubMatchProposal] = try await SupabaseEnvironment.client
                        .from("arena_club_match_proposals").select(ATHLTHClubMatchProposal.selectionColumns)
                        .in("id", values: approved.map { $0.match_id.uuidString }).execute().value
                    for tournament in upcoming {
                        guard ownsRefresh() else { return false }
                        guard let link = approved.first(where: { $0.tournament_id == tournament.id }),
                              let round = rounds.first(where: { $0.id == link.match_id }),
                              round.status == "accepted", round.scheduleState != "cancelled",
                              tournament.plannedStartsAt == round.startsAt, round.endsAt > now else { continue }
                        let entrants = try await tournamentCloud.entries(for: tournament.id)
                        guard entrants.contains(where: { $0.userID == userID && $0.response == "accepted" && $0.removedAt == nil }) else { continue }
                        let candidates = try await lobbyCloud.candidates(tournamentID: tournament.id).filter { $0.selectedPosition != nil }
                        guard candidates.count == 1, let candidate = candidates.first else { continue }
                        scheduledClubEvents.append(tournament)
                        newItems.append(ATHLTHTournamentCalendarItem(id: candidate.id, tournamentID: tournament.id,
                            tournamentTitle: round.seriesTitle ?? tournament.title, exerciseTitle: round.title,
                            opensAt: round.startsAt, deadlineAt: round.endsAt, exerciseNumber: round.roundNumber ?? 1, phase: "club"))
                    }
                }
            }

            for tournament in active {
                guard ownsRefresh() else { return false }
                let entrants = try await tournamentCloud.entries(for: tournament.id)
                guard entrants.contains(where: {
                    $0.userID == userID && $0.response == "accepted" &&
                    $0.removedAt == nil
                }) else { continue }

                if tournament.singleEventMode && tournament.raceRules.exerciseScoringVersion == 2 {
                    let rows = try await ATHLTHTournamentSingleEventCloud().sharedState(tournamentID: tournament.id)
                    for row in rows where row.userID == userID && ["pending", "rejected"].contains(row.progress) {
                        guard let opens = row.opensAt, let deadline = row.deadlineAt,
                              deadline >= now, opens <= windowEnd else { continue }
                        newItems.append(ATHLTHTournamentCalendarItem(
                            id: row.candidateID, tournamentID: tournament.id,
                            tournamentTitle: tournament.title, exerciseTitle: row.title,
                            opensAt: opens, deadlineAt: deadline, exerciseNumber: row.sortOrder,
                            phase: tournament.isDuel ? "duel" : "single"))
                    }
                    continue
                }
                let matches = try await tournamentCloud.matches(
                    for: tournament.id
                )
                let eligible = matches.filter {
                    !$0.isWarmup && !$0.isBye &&
                    $0.status != "confirmed" &&
                    ($0.homeID == userID || $0.awayID == userID)
                }
                guard !eligible.isEmpty else { continue }
                let slots = try await lobbyCloud.matchExercises(
                    matchIDs: eligible.map(\.id)
                )
                let candidates = try await lobbyCloud.candidates(
                    tournamentID: tournament.id
                )
                let candidateNames = try await lobbyCloud.candidateNames(candidates)
                let candidateLookup = Dictionary(candidates.map { ($0.id, $0.lookupID) },
                    uniquingKeysWith: { first, _ in first })
                let activeSlotIDs = Set(slots.filter {
                    $0.state == "pending" &&
                    $0.deadlineAt >= Calendar.current.startOfDay(for: now) &&
                    $0.opensAtOrBefore(windowEnd)
                }.map(\.id))
                for slot in slots where activeSlotIDs.contains(slot.id) {
                    let exerciseName = candidateLookup[slot.candidateID]
                        .flatMap { candidateNames[$0] } ??
                        ATHLTHLocalization.choose(english: "Exercise \(slot.position)", norwegian: "Øvelse \(slot.position)")
                    newItems.append(ATHLTHTournamentCalendarItem(
                        id: slot.id,
                        tournamentID: tournament.id,
                        tournamentTitle: tournament.title,
                        exerciseTitle: exerciseName,
                        opensAt: slot.scheduledAt,
                        deadlineAt: slot.deadlineAt,
                        exerciseNumber: slot.position,
                        phase: eligible.first(where: { $0.id == slot.matchID })?
                            .phase.rawValue ?? "league"
                    ))
                }
            }

            guard ownsRefresh() else { return false }
            tournaments = Dictionary(
                (active + scheduledClubEvents).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }
            )
            let nextItems = Array(Dictionary(grouping: newItems, by: \.id)
                .compactMap { $0.value.first }
                .sorted {
                    $0.opensAt == $1.opensAt
                        ? $0.id.uuidString < $1.id.uuidString
                        : $0.opensAt < $1.opensAt
                }
                .prefix(500))
            if items != nextItems { items = nextItems }
            lastRefreshedAt = Date()
            errorMessage = nil
            await ATHLTHTournamentExerciseReminderScheduler.reconcile(
                items: items, accountID: userID
            )
            return ownsRefresh()
        } catch {
            if ownsRefresh() { errorMessage = error.localizedDescription }
            return false
        }
    }

    func tournament(for id: UUID) -> ATHLTHTournamentRemote? {
        tournaments[id]
    }

    func events(on date: Date) -> [ATHLTHTournamentCalendarItem] {
        items.filter {
            $0.relevantDate(on: date) != nil || $0.isOngoing(on: date)
        }
        .sorted {
            // Exact openings and deadlines precede ongoing windows.
            let left = $0.relevantDate(on: date)
            let right = $1.relevantDate(on: date)
            if left == nil { return false }
            if right == nil { return true }
            return left! < right!
        }
    }
}

private extension ATHLTHTournamentMatchExerciseRemote {
    func opensAtOrBefore(_ date: Date) -> Bool { scheduledAt <= date }
}
