import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHCompetitionGPSLapCounterTests: ATHLTHNorwegianTextTestCase {
    func testCompetitionPrefillNeverInventsSplitsOrMixesSports() {
        XCTAssertEqual(ATHLTHCompetitionLocalResult.cardioValue(activity: "running", metric: "distance", target: 5000,
            workoutActivity: .running, distance: 5010, duration: 1234), 1234)
        XCTAssertNil(ATHLTHCompetitionLocalResult.cardioValue(activity: "running", metric: "distance", target: 5000,
            workoutActivity: .running, distance: 10000, duration: 2400))
        XCTAssertNil(ATHLTHCompetitionLocalResult.cardioValue(activity: "running", metric: "distance", target: 5000,
            workoutActivity: .walking, distance: 5000, duration: 2400))
        XCTAssertEqual(ATHLTHCompetitionLocalResult.cardioValue(activity: "walking", metric: "duration", target: 600,
            workoutActivity: .walking, distance: 1000, duration: 603), 1000)
    }

    private let start = Date().addingTimeInterval(-130)

    private func fix(
        lon: Double,
        time: TimeInterval,
        accuracy: Double = 4,
        course: Double? = 0
    ) -> ATHLTHCompetitionGPSFix {
        ATHLTHCompetitionGPSFix(
            latitude: 0, longitude: lon,
            accuracyMeters: accuracy,
            timestamp: start.addingTimeInterval(time),
            courseDegrees: course
        )
    }

    func testTwoAccurateOutboundAndInboundSamplesCountOnePhysicalLap() {
        var state = ATHLTHCompetitionGPSLapState()
        let measurements: [(Double,Double)] = [
            (0.0, 2), (0.00062, 16), (0.00063, 20),
            (0.00016, 37), (0.00015, 42)
        ]
        for (lon, time) in measurements {
            state = ATHLTHCompetitionGPSLapCounter.update(
                state, fix: fix(lon: lon, time: time),
                startLatitude: 0, startLongitude: 0,
                startSignalAt: start, limit: 3
            )
        }
        XCTAssertEqual(state.laps, 1)
        // Remaining at the finish line never causes a repeat lap.
        state = ATHLTHCompetitionGPSLapCounter.update(
            state, fix: fix(lon: 0.0001, time: 45),
            startLatitude: 0, startLongitude: 0,
            startSignalAt: start, limit: 3
        )
        XCTAssertEqual(state.laps, 1)
    }

    func testBadGpsAndPreSignalLocationNeverUnlockFinish() {
        var state = ATHLTHCompetitionGPSLapState()
        for (time, acc) in [(5.0, 3.0), (30.0, 38.0), (40.0, 40.0)] {
            state = ATHLTHCompetitionGPSLapCounter.update(
                state,
                fix: fix(lon: 0.00064,time: time,accuracy: acc),
                startLatitude: 0,startLongitude: 0,
                startSignalAt: start.addingTimeInterval(20),limit: 3
            )
        }
        XCTAssertEqual(state.laps, 0)
        XCTAssertEqual(state.outsideSamples, 0)
    }

    func testReverseCourseCannotQualifySecondLap() {
        var state = ATHLTHCompetitionGPSLapState()
        let first: [(Double, Double)] = [
            (0,2),(0.00062,16),(0.00063,20),(0.00016,37),(0.00015,42)
        ]
        for (lon, time) in first {
            state = ATHLTHCompetitionGPSLapCounter.update(
                state,fix: fix(lon: lon,time: time,course: 0),
                startLatitude: 0,startLongitude: 0,
                startSignalAt: start,limit: 3
            )
        }
        XCTAssertEqual(state.laps, 1)
        for (lon,time) in [(0.00062,58.0),(0.00062,62.0),
                           (0.00016,77.0),(0.00015,82.0)] {
            state = ATHLTHCompetitionGPSLapCounter.update(
                state,fix: fix(lon: lon,time: time,course: 180),
                startLatitude: 0,startLongitude: 0,
                startSignalAt: start,limit: 3
            )
        }
        XCTAssertEqual(state.laps, 1)
    }

    func testSignalGapAndTeleportInvalidateUnfinishedLap() {
        for inboundTime in [21.0, 55.0] {
            var state = ATHLTHCompetitionGPSLapState()
            for (lon, time) in [(0.0, 2.0), (0.00062, 16.0), (0.00063, 20.0),
                                (0.00015, inboundTime), (0.00014, inboundTime + 20)] {
                state = ATHLTHCompetitionGPSLapCounter.update(
                    state, fix: fix(lon: lon, time: time),
                    startLatitude: 0, startLongitude: 0, startSignalAt: start, limit: 3)
            }
            XCTAssertEqual(state.laps, 0)
            XCTAssertFalse(state.leftStartZone)
        }
    }

    func testPersonalImprovementRespectsMetricDirection() {
        let policy = ATHLTHCompetitionLocalResult.self
        XCTAssertEqual(policy.improvementPercent(metric: "distance", baseline: 1000, current: 900), 10)
        XCTAssertEqual(policy.improvementPercent(metric: "duration", baseline: 1000, current: 1100), 10)
        XCTAssertEqual(policy.improvementPercent(metric: "time", baseline: 100, current: 90), -10)
        XCTAssertEqual(policy.improvementPercent(metric: "repetitions", baseline: 20, current: 25), 25)
        XCTAssertNil(policy.improvementPercent(metric: "distance", baseline: 0, current: 10))
        XCTAssertNil(policy.improvementPercent(metric: "distance", baseline: 10, current: .nan))
        XCTAssertNil(policy.improvementPercent(metric: "unknown", baseline: 10, current: 20))
    }

    func testRaceOverlayRoundTripPreservesOriginalWorkoutIdentity() throws {
        let raceID = UUID()
        var race = ATHLTHCompetitionRaceRules()
        race.discipline = .laps
        race.lapCount = 5
        race.lapCourseName = "Rundt bygningen"
        race.lapVerification = .gps
        var record = ATHLTHCompetitionCaptureContext(
            tournamentID: raceID,
            startSignalAt: start,
            raceRules: race
        )
        record.lapState.laps = 2
        let recovered = try JSONDecoder().decode(
            ATHLTHCompetitionCaptureContext.self,
            from: JSONEncoder().encode(record)
        )
        XCTAssertEqual(recovered.tournamentID,raceID)
        XCTAssertEqual(recovered.lapSummary,"2/5 runder")
    }

    func testLiveCompetitionWindowAndGhostMembership() {
        let now = Date(timeIntervalSince1970: 1000)
        let signal = now.addingTimeInterval(-100)
        let started = now.addingTimeInterval(-80)
        let route = UUID(), owner = UUID(), viewer = UUID()
        func follow(accepted: Set<UUID>, liveRoute: UUID?, updated: Date?, deadline: Date? = nil) -> Bool {
            ATHLTHCompetitionLiveWindowPolicy.mayFollow(owner: owner, viewer: viewer,
                accepted: accepted, route: route, liveRoute: liveRoute,
                started: started, signal: signal, updated: updated, deadline: deadline, now: now)
        }
        XCTAssertTrue(follow(accepted: [owner, viewer], liveRoute: route, updated: now))
        XCTAssertFalse(follow(accepted: [viewer], liveRoute: route, updated: now))
        XCTAssertFalse(follow(accepted: [owner], liveRoute: route, updated: now))
        XCTAssertFalse(follow(accepted: [owner, viewer], liveRoute: UUID(), updated: now))
        XCTAssertFalse(follow(accepted: [owner, viewer], liveRoute: route, updated: now.addingTimeInterval(10)))
        XCTAssertFalse(follow(accepted: [owner, viewer], liveRoute: route, updated: now, deadline: now))
        XCTAssertFalse(ATHLTHCompetitionLiveWindowPolicy.allowsWorkout(started: signal.addingTimeInterval(-1), signal: signal, deadline: nil, now: now))
    }

    func testCompetitionPositionRejectsExpiredFutureAndInvalidFixes() {
        let now = Date(timeIntervalSince1970: 1000)
        func fresh(_ age: Double, latitude: Double = 63, accuracy: Double = 5) -> Bool {
            ATHLTHCompetitionLiveWindowPolicy.freshPosition(timestamp: now.addingTimeInterval(-age),
                latitude: latitude, longitude: 10, accuracy: accuracy, maxAge: 25, now: now)
        }
        XCTAssertTrue(fresh(8))
        XCTAssertFalse(fresh(26))
        XCTAssertFalse(fresh(-3))
        XCTAssertFalse(fresh(0, latitude: .nan))
        XCTAssertFalse(fresh(0, accuracy: 31))
    }


    func testPersonalCompetitionGhostUsesExactSupportedRunningTarget() {
        XCTAssertTrue(ATHLTHCompetitionPersonalGhostPolicy.supportsTarget(activity: "running", metric: "distance", target: 5000))
        XCTAssertTrue(ATHLTHCompetitionPersonalGhostPolicy.supportsTarget(activity: "running", metric: "duration", target: 360))
        XCTAssertFalse(ATHLTHCompetitionPersonalGhostPolicy.supportsTarget(activity: "walking", metric: "distance", target: 5000))
        XCTAssertFalse(ATHLTHCompetitionPersonalGhostPolicy.supportsTarget(activity: "running", metric: "distance", target: 100))
        XCTAssertFalse(ATHLTHCompetitionPersonalGhostPolicy.supportsTarget(activity: "running", metric: "duration", target: .infinity))
        XCTAssertFalse(ATHLTHCompetitionPersonalGhostPolicy.supportsTarget(activity: "running", metric: "time", target: 360))
        XCTAssertTrue(ATHLTHCompetitionPersonalGhostPolicy.validPace(330))
        XCTAssertFalse(ATHLTHCompetitionPersonalGhostPolicy.validPace(.nan))
    }

}
