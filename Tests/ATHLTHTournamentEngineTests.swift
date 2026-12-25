import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHTournamentEngineTests: XCTestCase {
    private func roster(_ count: Int) -> [ATHLTHTournamentParticipant] {
        (1...count).map {
            ATHLTHTournamentParticipant(id: UUID(), username: "utover\($0)")
        }
    }

    private func draft(
        format: ATHLTHTournamentFormat = .league,
        count: Int = 8, groupSize: Int = 4,
        warmupCount: Int = 0
    ) -> ATHLTHTournamentDraft {
        let athleteList = roster(count)
        return ATHLTHTournamentDraft(
            ownerID: athleteList[0].id,
            clubID: nil, title: "Testturnering",
            format: format, groupSize: groupSize,
            qualifiersPerGroup: 2, participants: athleteList,
            warmupRounds: (0..<warmupCount).map {
                ATHLTHTournamentWarmupRound(title: "Oppvarming \($0 + 1)")
            }
        )
    }

    func testDuplicateParticipantIsRejected() throws {
        var participants = roster(3)
        participants.append(participants[0])
        XCTAssertThrowsError(try ATHLTHTournamentEngine.validate(participants)) {
            XCTAssertEqual($0 as? ATHLTHTournamentEngineError, .duplicateParticipant)
        }
    }

    func testNoDrawMayAdvanceInCup() throws {
        let players = roster(2)
        let fixture = ATHLTHTournamentFixture(
            phase: .cup, round: 1,
            homeID: players[0].id, awayID: players[1].id
        )
        let result = try XCTUnwrap(ATHLTHTournamentApprovedResult(
            homeScore: 10, awayScore: 10,
            proposedBy: players[0].id, approvedBy: players[1].id
        ))
        XCTAssertThrowsError(
            try ATHLTHTournamentEngine.approve(fixture, result: result)
        ) { XCTAssertEqual($0 as? ATHLTHTournamentEngineError, .drawNotPermitted) }
    }
}
