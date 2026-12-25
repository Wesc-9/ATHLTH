import Foundation

/// Shared tournament rules: never infer a winner from an unverified workout.
/// Scores advance only after an independent opponent confirms the result.
/// Practice rounds can have results but cannot alter a table or an elimination.
enum ATHLTHTournamentPhase: String, Codable, CaseIterable {
    case warmup, league, group, cup, playoff

    var awardsPoints: Bool { self == .league || self == .group }
    var eliminates: Bool { self == .cup || self == .playoff }
    var acceptsDraw: Bool { !eliminates }
}

struct ATHLTHTournamentFixture: Identifiable, Codable, Equatable {
    let id: UUID
    let phase: ATHLTHTournamentPhase
    let round: Int
    let groupIndex: Int?
    let homeID: UUID
    let awayID: UUID?
    var result: ATHLTHTournamentApprovedResult?

    init(
        id: UUID = UUID(), phase: ATHLTHTournamentPhase, round: Int,
        groupIndex: Int? = nil, homeID: UUID, awayID: UUID?,
        result: ATHLTHTournamentApprovedResult? = nil
    ) {
        self.id = id
        self.phase = phase
        self.round = round
        self.groupIndex = groupIndex
        self.homeID = homeID
        self.awayID = awayID
        self.result = result
    }

    var isBye: Bool { awayID == nil }

    var isComplete: Bool { isBye || result != nil }
}

struct ATHLTHTournamentApprovedResult: Codable, Equatable {
    let homeScore: Double
    let awayScore: Double
    let proposedBy: UUID
    let approvedBy: UUID
    let approvedAt: Date
    let evidenceID: UUID?

    /// A participant cannot approve their own match report.
    init?(
        homeScore: Double, awayScore: Double,
        proposedBy: UUID, approvedBy: UUID,
        approvedAt: Date = Date(), evidenceID: UUID? = nil
    ) {
        guard proposedBy != approvedBy,
              homeScore.isFinite, awayScore.isFinite,
              homeScore >= 0, awayScore >= 0
        else { return nil }
        self.homeScore = homeScore
        self.awayScore = awayScore
        self.proposedBy = proposedBy
        self.approvedBy = approvedBy
        self.approvedAt = approvedAt
        self.evidenceID = evidenceID
    }
}

struct ATHLTHTournamentStanding: Identifiable, Equatable {
    let id: UUID
    let username: String
    var played = 0
    var wins = 0
    var draws = 0
    var losses = 0
    var scored: Double = 0
    var conceded: Double = 0
    var points = 0
    var difference: Double { scored - conceded }
}

enum ATHLTHTournamentEngineError: Error, Equatable {
    case tooFewParticipants
    case duplicateParticipant
    case invalidGroupSize
    case invalidQualifierCount
    case matchNotFound
    case resultAlreadyFinal
    case invalidApprovers
    case drawNotPermitted
    case roundNotComplete
    case notEnoughQualifiers
}

/// Deterministic scheduling and standings. Each match is derived from an
/// immutable participant ID, never a mutable username or display name.
enum ATHLTHTournamentEngine {
    static func validate(
        _ roster: [ATHLTHTournamentParticipant],
        groupSize: Int = 4, qualifiersPerGroup: Int = 2
    ) throws {
        guard roster.count >= 2 && roster.count <= 128 else {
            throw ATHLTHTournamentEngineError.tooFewParticipants
        }
        guard Set(roster.map(\.id)).count == roster.count else {
            throw ATHLTHTournamentEngineError.duplicateParticipant
        }
        guard (2...16).contains(groupSize) else {
            throw ATHLTHTournamentEngineError.invalidGroupSize
        }
        guard (1...groupSize).contains(qualifiersPerGroup) else {
            throw ATHLTHTournamentEngineError.invalidQualifierCount
        }
    }

    static func approve(
        _ fixture: ATHLTHTournamentFixture,
        result: ATHLTHTournamentApprovedResult
    ) throws -> ATHLTHTournamentFixture {
        guard fixture.awayID != nil else {
            throw ATHLTHTournamentEngineError.invalidApprovers
        }
        guard fixture.result == nil else {
            throw ATHLTHTournamentEngineError.resultAlreadyFinal
        }
        guard let rival = fixture.awayID,
              [fixture.homeID, rival].contains(result.proposedBy),
              [fixture.homeID, rival].contains(result.approvedBy)
        else { throw ATHLTHTournamentEngineError.invalidApprovers }
        guard fixture.phase.acceptsDraw ||
                result.homeScore != result.awayScore
        else { throw ATHLTHTournamentEngineError.drawNotPermitted }
        var copy = fixture
        copy.result = result
        return copy
    }

    static func standings(
        for roster: [ATHLTHTournamentParticipant],
        fixtures: [ATHLTHTournamentFixture],
        groupIndex: Int? = nil,
        winPoints: Int = 3, drawPoints: Int = 1
    ) -> [ATHLTHTournamentStanding] {
        var values: [UUID: ATHLTHTournamentStanding] = [:]
        for athlete in roster {
            values[athlete.id] = ATHLTHTournamentStanding(
                id: athlete.id, username: athlete.username
            )
        }
        for match in fixtures {
            guard match.phase.awardsPoints,
                  match.groupIndex == groupIndex,
                  let result = match.result,
                  let other = match.awayID,
                  var home = values[match.homeID], var away = values[other]
            else { continue }
            home.played += 1
            away.played += 1
            home.scored += result.homeScore
            away.scored += result.awayScore
            home.conceded += result.awayScore
            away.conceded += result.homeScore
            if result.homeScore > result.awayScore {
                home.wins += 1
                away.losses += 1
                home.points += winPoints
            } else if result.homeScore < result.awayScore {
                away.wins += 1
                home.losses += 1
                away.points += winPoints
            } else {
                home.draws += 1
                away.draws += 1
                home.points += drawPoints
                away.points += drawPoints
            }
            values[home.id] = home
            values[away.id] = away
        }
        return values.values.sorted { a, b in
            if a.points != b.points { return a.points > b.points }
            if a.difference != b.difference { return a.difference > b.difference }
            if a.scored != b.scored { return a.scored > b.scored }
            if a.wins != b.wins { return a.wins > b.wins }
            return a.username.localizedStandardCompare(b.username) == .orderedAscending
        }
    }

}

 