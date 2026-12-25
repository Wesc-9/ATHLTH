import XCTest
@testable import ATHLTH

final class ATHLTHWatchLaunchPolicyTests: XCTestCase {
    func testAutomaticUsesOnlyLiveCapableWatch() {
        XCTAssertEqual(ATHLTHWatchLaunchPolicy.resolve(preference: .automatic, apple: true, garmin: false), .appleWatch)
        XCTAssertEqual(ATHLTHWatchLaunchPolicy.resolve(preference: .automatic, apple: false, garmin: true), .garmin)
        XCTAssertNil(ATHLTHWatchLaunchPolicy.resolve(preference: .automatic, apple: true, garmin: true))
        XCTAssertNil(ATHLTHWatchLaunchPolicy.resolve(preference: .automatic, apple: false, garmin: false))
    }
    func testExplicitDefaultNeverSilentlySwitches() {
        XCTAssertEqual(ATHLTHWatchLaunchPolicy.resolve(preference: .appleWatch, apple: true, garmin: true), .appleWatch)
        XCTAssertEqual(ATHLTHWatchLaunchPolicy.resolve(preference: .garmin, apple: true, garmin: true), .garmin)
        XCTAssertNil(ATHLTHWatchLaunchPolicy.resolve(preference: .garmin, apple: true, garmin: false))
        XCTAssertNil(ATHLTHWatchLaunchPolicy.resolve(preference: .appleWatch, apple: false, garmin: true))
    }

    func testSharedLobbyStartRequiresReadyAndScheduledStart() {
        let now = Date(timeIntervalSince1970: 1000)
        XCTAssertFalse(WatchSharedLobbyStartPolicy.permitsRecording(ready: false, independent: false, explicitStart: true, scheduledAt: now, now: now))
        XCTAssertFalse(WatchSharedLobbyStartPolicy.permitsRecording(ready: true, independent: false, explicitStart: true, scheduledAt: nil, now: now))
        XCTAssertFalse(WatchSharedLobbyStartPolicy.permitsRecording(ready: true, independent: false, explicitStart: true, scheduledAt: now.addingTimeInterval(1), now: now))
        XCTAssertTrue(WatchSharedLobbyStartPolicy.permitsRecording(ready: true, independent: false, explicitStart: false, scheduledAt: now, now: now))
    }

    func testIndependentSharedStartRequiresExplicitStartEvenAfterCountdown() {
        let now = Date(timeIntervalSince1970: 1000)
        XCTAssertFalse(WatchSharedLobbyStartPolicy.permitsRecording(ready: true, independent: true, explicitStart: false, scheduledAt: now, now: now))
        XCTAssertTrue(WatchSharedLobbyStartPolicy.permitsRecording(ready: true, independent: true, explicitStart: true, scheduledAt: now, now: now))
    }

    func testRejectsReplayedWatchLobbyCommands() {
        let now = Date(timeIntervalSince1970: 1000)
        XCTAssertTrue(WatchSharedLobbyStartPolicy.accepts(sentAt: now, now: now))
        XCTAssertFalse(WatchSharedLobbyStartPolicy.accepts(sentAt: now.addingTimeInterval(-21), now: now))
        XCTAssertFalse(WatchSharedLobbyStartPolicy.accepts(sentAt: now.addingTimeInterval(30), now: now))
    }


    func testIndependentParticipantMayBecomeReadyAfterHostStarts() {
        let start = Date(timeIntervalSince1970: 1000)
        XCTAssertTrue(WatchSharedLobbyStartPolicy.permitsReady(independent: true, scheduledAt: start))
        XCTAssertFalse(WatchSharedLobbyStartPolicy.permitsReady(independent: false, scheduledAt: start))
        XCTAssertTrue(WatchSharedLobbyStartPolicy.permitsReady(independent: false, scheduledAt: nil))
    }

    func testWatchHomeShowsTheNearestThingToDoFirst() {
        let planned = WatchTodayWorkoutTransfer(
            planID: UUID(), workoutID: UUID(), title: "Upper body", summary: "", kind: .strength,
            scheduledStart: Date(), durationMinutes: 55, distanceKilometers: nil, routeID: nil,
            runningWorkout: nil, audioCoach: nil, updatedAt: Date())
        let shared = WatchSharedLobbyReference(sourceWorkoutID: UUID(), title: "Together", scheduledStart: nil)
        func recipe(_ title: String, _ kind: WatchWorkoutKind) -> WatchPreparedWorkoutTransfer {
            WatchPreparedWorkoutTransfer(id: UUID(), title: title, summary: "", kind: kind, routeID: nil,
                                         runningWorkout: nil, audioCoach: nil, updatedAt: Date())
        }
        let sent = recipe("Sent", .running)
        let advice = recipe("Easy walk", .walking)

        let all = ATHLTHWatchHomeFirstPage.choose(planned: [planned], shared: [shared], sent: [sent], recommended: advice)
        XCTAssertEqual(all, .planned(planned))
        XCTAssertEqual(all.kind, .strength)
        XCTAssertEqual(ATHLTHWatchHomeFirstPage.choose(planned: [], shared: [shared], sent: [sent], recommended: advice), .shared(shared))
        XCTAssertEqual(ATHLTHWatchHomeFirstPage.choose(planned: [], shared: [], sent: [sent], recommended: advice), .sent(sent))
        XCTAssertEqual(ATHLTHWatchHomeFirstPage.choose(planned: [], shared: [], sent: [], recommended: advice).title, "Easy walk")
        let empty = ATHLTHWatchHomeFirstPage.choose(planned: [], shared: [], sent: [], recommended: nil)
        XCTAssertEqual(empty, .freeRun)
        XCTAssertEqual(empty.kind, .running)
        XCTAssertNil(empty.title)
    }
}
