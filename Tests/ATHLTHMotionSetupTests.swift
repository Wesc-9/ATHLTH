import AVFoundation
import XCTest
@testable import ATHLTH

final class ATHLTHMotionSetupTests: XCTestCase {
    /// Holds still for a second, moves out and back, one reading every 50 ms.
    private func gesture(_ round: inout ATHLTHMotionSetupRound, from start: Double,
                         pitch: Double = 0, yaw: Double = 0) -> [ATHLTHMotionSetupRound.Event] {
        var events: [ATHLTHMotionSetupRound.Event] = []
        for tick in 0..<36 {
            let away = (20..<30).contains(tick) ? 1.0 : 0
            let event = round.ingest(ATHLTHMotionSample(timestamp: start + Double(tick) * 0.05,
                                                        pitch: pitch * away, yaw: yaw * away, acceleration: 0.03))
            if event != .nothing { events.append(event) }
        }
        return events
    }

    func testTwoNodsAreLearnedAndTheSmallerOneIsKept() {
        var round = ATHLTHMotionSetupRound(expected: .yes)
        XCTAssertEqual(gesture(&round, from: 0, pitch: -0.6), [.counted])
        XCTAssertNil(round.peak)
        XCTAssertEqual(gesture(&round, from: 5, pitch: -0.4), [.counted])
        XCTAssertTrue(round.isComplete)
        XCTAssertEqual(round.peak ?? 0, 0.4, accuracy: 0.0001)
        // Nothing more is counted when the movement is learned.
        XCTAssertEqual(gesture(&round, from: 10, pitch: -0.4), [])
    }

    func testAShakeIsNeverLearnedAsANod() {
        var round = ATHLTHMotionSetupRound(expected: .yes)
        XCTAssertEqual(gesture(&round, from: 0, yaw: 0.5), [.otherMovement])
        XCTAssertTrue(round.peaks.isEmpty)
        XCTAssertEqual(gesture(&round, from: 5, pitch: 0.5), [.counted])
    }

    func testARestlessStartOnlyBeginsAgain() {
        var round = ATHLTHMotionSetupRound(expected: .no)
        for tick in 0..<10 {
            let turned = tick.isMultiple(of: 2) ? 0.3 : 0
            XCTAssertEqual(round.ingest(ATHLTHMotionSample(timestamp: Double(tick) * 0.05, pitch: 0,
                                                           yaw: turned, acceleration: 0.03)), .nothing)
        }
        XCTAssertFalse(round.isReadyForMovement)
        XCTAssertEqual(gesture(&round, from: 2, yaw: 0.5), [.counted])
    }

    func testASmallMovementAsksForAClearerOne() {
        var round = ATHLTHMotionSetupRound(expected: .yes)
        XCTAssertEqual(gesture(&round, from: 0, pitch: 0.15), [])
        XCTAssertEqual(round.hint, .clearer)
        round.startOver()
        XCTAssertEqual(round.hint, .holdStill)
        XCTAssertEqual(gesture(&round, from: 5, pitch: 1.4), [.tooLarge])
    }

    func testTheLearnedSetupIsReadyForQuestions() {
        var nod = ATHLTHMotionSetupRound(expected: .yes)
        _ = gesture(&nod, from: 0, pitch: 0.3)
        _ = gesture(&nod, from: 5, pitch: 0.3)
        let setup = ATHLTHMotionCalibration(owner: "me", routeUID: "route", nodPeak: nod.peak, shakePeak: 0.5)
        XCTAssertTrue(setup.ready)
        // The same small nod is recognized as an answer afterwards.
        XCTAssertLessThan(setup.responseWindow().pitchThreshold, 0.3)
    }

    @MainActor
    func testTheSetupBelongsToOneAccount() throws {
        let owner = UUID()
        let data = try JSONEncoder().encode(ATHLTHMotionCalibration(
            owner: owner.uuidString, routeUID: "one pair", nodPeak: 0.4, shakePeak: 0.5))
        XCTAssertNotNil(ATHLTHCoachQuestionListener.savedCalibration(in: data, owner: owner))
        XCTAssertNil(ATHLTHCoachQuestionListener.savedCalibration(in: data, owner: UUID()))
        XCTAssertNil(ATHLTHCoachQuestionListener.savedCalibration(in: Data(), owner: owner))
    }

    func testTheSoundsCanBePlayed() throws {
        for tone in ATHLTHMotionTone.allCases {
            let player = try AVAudioPlayer(data: tone.wave())
            XCTAssertGreaterThan(player.duration, 0.1)
            XCTAssertLessThan(player.duration, 0.4)
        }
    }

    func testTheWatchKeepsReadingOlderHomeData() throws {
        let owner = UUID()
        var dashboard = WatchHomeDashboardTransfer(ownerID: owner, favorites: [], favoriteRouteIDs: [],
                                                   updatedAt: Date(timeIntervalSince1970: 0))
        var saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(dashboard)) as? [String: Any])
        saved.removeValue(forKey: "headCalibration")
        let older = try JSONDecoder().decode(WatchHomeDashboardTransfer.self,
                                             from: JSONSerialization.data(withJSONObject: saved))
        XCTAssertNil(older.headCalibration)
        dashboard.headCalibration = ATHLTHMotionCalibration(owner: owner.uuidString, routeUID: "route",
                                                            nodPeak: 0.4, shakePeak: 0.5)
        let copy = try JSONDecoder().decode(WatchHomeDashboardTransfer.self, from: JSONEncoder().encode(dashboard))
        XCTAssertEqual(copy.headCalibration, dashboard.headCalibration)
    }
}
