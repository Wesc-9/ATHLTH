import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHGhostPaceTimeConversionTests: XCTestCase {
    func testTimePopulatesPaceForSelectedRoute() {
        // Screenshot example: 1:43:20 over approximately 7.45 km.
        let pace = ATHLTHGhostPaceTimeConversion.paceText(
            duration: 6_200, distanceKilometers: 6_200 / 832
        )
        XCTAssertEqual(pace, "13:52")
    }

    func testWholeMinuteTargetPaceWorksOnScreenshotRoute() {
        // Screenshot: the user types just "5" for a 3.95 km route.
        XCTAssertEqual(
            ATHLTHGhostPaceTimeConversion.paceSeconds(from: "5"), 300
        )
        XCTAssertEqual(
            ATHLTHGhostPaceTimeConversion.normalizedPaceText(from: "5"),
            "5:00"
        )
        XCTAssertEqual(
            ATHLTHGhostPaceTimeConversion.paceSeconds(from: "6"), 360
        )
        var draft = GhostQuickStartDraft()
        draft.enabled = true
        draft.setTargetPaceText("5", distanceKilometers: 3.95)
        XCTAssertEqual(draft.targetDuration, 1_185)
        XCTAssertEqual(draft.targetTimeText, "19:45")
        // The active text remains untouched until the athlete finishes editing.
        XCTAssertEqual(draft.targetPaceText, "5")
        draft.finalizeTargetPaceText(distanceKilometers: 3.95)
        XCTAssertEqual(draft.targetPaceText, "5:00")
        XCTAssertEqual(draft.targetTimeText, "19:45")
    }

    func testTargetGhostAlsoAcceptsWholeMinutePace() {
        XCTAssertEqual(GhostTargetPaceFormatter.secondsPerKilometer(from: "5"), 300)
        XCTAssertEqual(GhostTargetPaceFormatter.secondsPerKilometer(from: "5:30"), 330)
        XCTAssertEqual(GhostTargetPaceFormatter.text(secondsPerKilometer: 300), "5:00")
        XCTAssertNil(GhostTargetPaceFormatter.secondsPerKilometer(from: "5:"))
        XCTAssertNil(GhostTargetPaceFormatter.secondsPerKilometer(from: "5:99"))
        XCTAssertNil(GhostTargetPaceFormatter.secondsPerKilometer(from: "1"))
    }

    func testShorthandDoesNotAcceptInvalidOrAmbiguousInput() {
        for invalid in ["", " ", "0", "-5", "5:", ":05", "5:99", "5.5", "61",
                        "999999999999999999999999"] {
            XCTAssertNil(ATHLTHGhostPaceTimeConversion.paceSeconds(from: invalid))
            XCTAssertNil(ATHLTHGhostPaceTimeConversion.normalizedPaceText(from: invalid))
        }
        XCTAssertEqual(ATHLTHGhostPaceTimeConversion.paceSeconds(from: "5:30"), 330)
        XCTAssertEqual(ATHLTHGhostPaceTimeConversion.normalizedPaceText(from: "5:8"), "5:08")
    }

    func testPacePopulatesTime() {
        var draft = GhostQuickStartDraft()
        draft.enabled = true
        draft.setTargetPaceText("5:30", distanceKilometers: 10)

        XCTAssertEqual(draft.targetTimeText,
                       GhostTargetTimeFormatter.string(3_300))
        XCTAssertEqual(draft.targetDuration, 3_300)
        XCTAssertEqual(draft.targetPaceText, "5:30")
    }

    func testChangingTimeUpdatesPaceImmediately() {
        var draft = GhostQuickStartDraft()
        draft.enabled = true
        draft.setTargetTimeText(
            GhostTargetTimeFormatter.string(3_600),
            distanceKilometers: 12
        )

        XCTAssertEqual(draft.targetPaceText, "5:00")
        XCTAssertEqual(draft.targetDuration, 3_600)
    }

    func testEditedPaceRoundsDurationToNearestSecond() {
        let duration = ATHLTHGhostPaceTimeConversion.targetDuration(
            paceText: "13:52 /km", distanceKilometers: 7.45
        )
        XCTAssertEqual(duration, 6_198)
    }

    func testQuickRunGhostPacingStrategyDoesNotChangePaceGoal() {
        var draft = GhostQuickStartDraft()
        draft.enabled = true
        draft.setTargetPaceText("5:30", distanceKilometers: 10)
        let target = draft.targetDuration

        draft.pacingStrategy = .terrainAdaptive
        XCTAssertEqual(draft.targetDuration, target)
        XCTAssertEqual(draft.targetPaceText, "5:30")

        draft.pacingStrategy = .progressive
        XCTAssertEqual(draft.targetDuration, target)
    }

    func testDisabledQuickRunGhostCannotCreateAHiddenRace() {
        var draft = GhostQuickStartDraft()
        draft.enabled = true
        draft.setTargetPaceText("5:30", distanceKilometers: 10)
        XCTAssertNotNil(draft.targetDuration)
        draft.enabled = false
        XCTAssertNil(draft.targetDuration)
    }

    func testInvalidPaceNeverLaunchesWithPreviousStaleTime() {
        var draft = GhostQuickStartDraft()
        draft.enabled = true
        draft.setTargetPaceText("5:30", distanceKilometers: 10)
        XCTAssertNotNil(draft.targetDuration)

        draft.setTargetPaceText("5:99", distanceKilometers: 10)
        XCTAssertEqual(draft.targetPaceText, "5:99")
        XCTAssertNil(draft.targetDuration)
        XCTAssertEqual(draft.targetTimeText, "")

        draft.setTargetPaceText("6:00", distanceKilometers: 10)
        XCTAssertEqual(draft.targetDuration, 3_600)
    }

    func testInvalidTimeDoesNotLeaveMisleadingPace() {
        var draft = GhostQuickStartDraft()
        draft.enabled = true
        draft.setTargetTimeText("45:00", distanceKilometers: 9)
        XCTAssertEqual(draft.targetPaceText, "5:00")
        draft.setTargetTimeText("", distanceKilometers: 9)
        XCTAssertEqual(draft.targetPaceText, "")
        XCTAssertNil(draft.targetDuration)
    }

    func testNoValidRouteDistanceCannotProducePaceOrTarget() {
        XCTAssertNil(ATHLTHGhostPaceTimeConversion.paceText(
            duration: 1_800, distanceKilometers: 0
        ))
        XCTAssertNil(ATHLTHGhostPaceTimeConversion.targetDuration(
            paceText: "5:00", distanceKilometers: 0
        ))
        XCTAssertNil(ATHLTHGhostPaceTimeConversion.targetDuration(
            paceText: "5:00", distanceKilometers: .nan
        ))
        XCTAssertNil(ATHLTHGhostPaceTimeConversion.paceSeconds(
            from: "100000000000000000000000000:00"
        ))
    }
}


// Verify route-free competition uses the same transfer on phone and Watch.
final class ATHLTHSoloGhostPacePolicyTests: XCTestCase {
    func testSignedTimeGapAndInvalidData() throws {
        let lead = try XCTUnwrap(ATHLTHSoloGhostComparison.lead(elapsed: 300, meters: 1_100, pace: 300))
        XCTAssertEqual(lead, 100, accuracy: 0.001)
        XCTAssertEqual(ATHLTHSoloGhostComparison.timeGap(leadMeters: lead, pace: 300), 30)
        XCTAssertEqual(ATHLTHSoloGhostComparison.timeGap(leadMeters: -100, pace: 300), -30)
        XCTAssertNil(ATHLTHSoloGhostComparison.timeGap(leadMeters: 100, pace: 0))
    }

    func testPresetDistancesAndOpenWorkout() throws {
        XCTAssertEqual(ATHLTHSoloGhostPacePolicy.presets.map(\.meters), [1_000, 2_000, 5_000, 10_000, 21_097.5, 42_195])
        let plan = try XCTUnwrap(ATHLTHSoloGhostPacePolicy.transfer(paceSeconds: 330, distanceMeters: nil, durationSeconds: nil))
        XCTAssertEqual(plan.steps.count, 1)
        XCTAssertEqual(plan.soloGhostRace, true)
        XCTAssertEqual(plan.steps.first?.measure, .open)
        XCTAssertNil(plan.steps.first?.distanceMeters)
        XCTAssertEqual(plan.intervalGhostConfiguration?.coverage, .entireWorkout)
        XCTAssertEqual(plan.intervalGhostConfiguration?.defaultPaceSecondsPerKilometer, 330)
    }

    func testDistanceAndTimeStaySeparateAndRejectInvalidValues() throws {
        let race = try XCTUnwrap(ATHLTHSoloGhostPacePolicy.transfer(paceSeconds: 300, distanceMeters: 21_097.5, durationSeconds: nil))
        XCTAssertEqual(race.steps.first?.measure, .distance)
        XCTAssertEqual(race.steps.first?.distanceMeters, 21_097.5)
        let timed = try XCTUnwrap(ATHLTHSoloGhostPacePolicy.transfer(paceSeconds: 300, distanceMeters: nil, durationSeconds: 900))
        XCTAssertEqual(timed.steps.first?.measure, .time)
        XCTAssertNil(ATHLTHSoloGhostPacePolicy.transfer(paceSeconds: .nan, distanceMeters: nil, durationSeconds: nil))
        XCTAssertNil(ATHLTHSoloGhostPacePolicy.transfer(paceSeconds: 300, distanceMeters: 1_000, durationSeconds: 900))
    }
}

final class ATHLTHSoloGhostTimelineTests: XCTestCase {
    private func timeline(_ shape: ATHLTHGhostPacePlan.Shape, variation: Double = 10) throws -> ATHLTHSoloGhostTimeline {
        try XCTUnwrap(ATHLTHSoloGhostTimeline(averagePace: 330, targetMeters: 5_000,
            plan: .init(shape: shape, variationSeconds: variation)))
    }

    func testEveryShapeKeepsTheFinishTimeAndInverts() throws {
        for shape in ATHLTHGhostPacePlan.Shape.allCases {
            let ghost = try timeline(shape)
            XCTAssertEqual(ghost.elapsed(atMeters: 5_000), 1_650, accuracy: 0.001)
            XCTAssertEqual(ghost.meters(atElapsed: 1_650), 5_000, accuracy: 0.001)
            for meters in stride(from: 0.0, through: 6_000, by: 250) {
                XCTAssertEqual(ghost.meters(atElapsed: ghost.elapsed(atMeters: meters)), meters, accuracy: 0.01)
            }
        }
    }

    func testShapesChangeTheHalfwayTime() throws {
        XCTAssertEqual(try timeline(.even).elapsed(atMeters: 2_500), 825, accuracy: 0.001)
        XCTAssertEqual(try timeline(.negativeSplit).elapsed(atMeters: 2_500), 850, accuracy: 0.001)
        XCTAssertEqual(try timeline(.fastStart).elapsed(atMeters: 2_500), 800, accuracy: 0.001)
        XCTAssertGreaterThan(try timeline(.progressive).elapsed(atMeters: 2_500), 825)
    }

    func testOpenRunIsAlwaysEven() throws {
        let ghost = try XCTUnwrap(ATHLTHSoloGhostTimeline(averagePace: 330,
            plan: .init(shape: .progressive, variationSeconds: 20)))
        XCTAssertEqual(ghost.shape, .even)
        XCTAssertNil(ATHLTHSoloGhostPacePolicy.transfer(paceSeconds: 330, distanceMeters: nil,
            durationSeconds: nil, pacePlan: .init(shape: .fastStart))?.steps.first?.ghostPacePlan)
    }

    func testPlanTravelsWithTheWorkoutAndOldTransfersStillDecode() throws {
        let transfer = try XCTUnwrap(ATHLTHSoloGhostPacePolicy.transfer(paceSeconds: 330, distanceMeters: 5_000,
            durationSeconds: nil, pacePlan: .init(shape: .negativeSplit, variationSeconds: 15)))
        let decoded = try JSONDecoder().decode(WatchRunningWorkoutTransfer.self, from: JSONEncoder().encode(transfer))
        XCTAssertEqual(decoded.steps.first?.ghostPacePlan, .init(shape: .negativeSplit, variationSeconds: 15))
        let even = try XCTUnwrap(ATHLTHSoloGhostPacePolicy.transfer(paceSeconds: 330, distanceMeters: 5_000, durationSeconds: nil))
        XCTAssertNil(even.steps.first?.ghostPacePlan)
    }

    func testVoiceAnnouncesTheGearChangeOnce() {
        var tracker = ATHLTHSoloGhostCueTracker()
        let step = UUID()
        var cues: [String] = []
        for second in stride(from: 1.0, through: 1_000, by: 1) {
            if let cue = tracker.evaluate(stepID: step, elapsed: second, meters: second * 1_000 / 330, pace: 330,
                targetMeters: 5_000, targetSeconds: nil, norwegian: true,
                plan: .init(shape: .negativeSplit, variationSeconds: 10), announcesLeadChanges: false) {
                cues.append(cue.text)
            }
        }
        XCTAssertEqual(cues, ["Ghosten øker farten nå."])
    }

    func testWarmupComesBeforeTheRaceAndNeverCounts() throws {
        var warmup = ATHLTHRouteWarmupConfiguration()
        warmup.enabled = true
        warmup.durationMinutes = 10
        warmup.autoStartMain = false
        let transfer = try XCTUnwrap(ATHLTHSoloGhostPacePolicy.transfer(paceSeconds: 330, distanceMeters: 5_000,
            durationSeconds: nil, warmup: warmup))
        XCTAssertEqual(transfer.steps.map(\.phase), ["warmup", "work"])
        XCTAssertEqual(transfer.soloGhostStepIndex, 1)
        XCTAssertEqual(transfer.autoStartMainAfterWarmup, false)
        XCTAssertNil(ATHLTHSoloGhostTimeline(step: transfer.steps[0]))
        XCTAssertEqual(ATHLTHSoloGhostPacePolicy.transfer(paceSeconds: 330, distanceMeters: 5_000,
            durationSeconds: nil)?.soloGhostStepIndex, 0)
    }

    func testOnlyFinishedResultsCanBeShared() throws {
        let finished = try XCTUnwrap(ATHLTHSoloGhostComparison.result(elapsed: 1_600, meters: 5_000, pace: 330,
            targetMeters: 5_000, targetSeconds: nil))
        let stopped = try XCTUnwrap(ATHLTHSoloGhostComparison.result(elapsed: 600, meters: 2_000, pace: 330,
            targetMeters: 5_000, targetSeconds: nil))
        XCTAssertTrue(ATHLTHAwardSharePayload.ghostRace(owner: UUID(), result: .init(finished)).isShareable)
        XCTAssertFalse(ATHLTHAwardSharePayload.ghostRace(owner: UUID(), result: .init(stopped)).isShareable)
    }
}

final class ATHLTHGhostRaceReportTests: XCTestCase {
    private func minutes(_ meters: [Double], stepIndex: Int = 0) -> [ATHLTHRecordedRunningMinute] {
        meters.enumerated().map { index, value in
            .init(stepIndex: stepIndex, stepElapsedAtEndSeconds: Double(index + 1) * 60, activeSeconds: 60,
                  recordedDistanceMeters: value, watchHeartRateBPM: nil, targetPaceSecondsPerKilometer: nil,
                  targetTreadmillInclinePercent: nil, manuallyEnteredTreadmillInclinePercent: nil)
        }
    }

    func testSlowStartAndFastFinishIsShownKilometerByKilometer() throws {
        // 10 minutes at 6:00 /km, then 5:00 /km, against an even 5:30 ghost.
        let samples = minutes(Array(repeating: 1_000.0 / 6, count: 10) + Array(repeating: 200, count: 17))
        let elapsed = 600 + (5_000 - 10_000.0 / 6) / 200 * 60
        let result = try XCTUnwrap(ATHLTHSoloGhostComparison.result(elapsed: elapsed, meters: 5_000, pace: 330,
            targetMeters: 5_000, targetSeconds: nil, samples: samples))
        let report = try XCTUnwrap(result.report)
        XCTAssertEqual(report.outcome, .ahead)
        XCTAssertEqual(report.splits.count, 5)
        XCTAssertEqual(report.splits[0].gainSeconds, -30, accuracy: 0.5)
        XCTAssertEqual(report.splits[4].gainSeconds, 30, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(report.splits.last).gapAfterSeconds, result.timeGapSeconds, accuracy: 0.001)
        XCTAssertEqual(report.splits.map(\.gainSeconds).reduce(0, +), report.gapSeconds, accuracy: 0.001)
        XCTAssertEqual(report.leadChanges, 1)
        XCTAssertLessThan(try XCTUnwrap(report.largestDeficit).gapSeconds, -30)
        XCTAssertFalse(ATHLTHGhostRaceInsights.sentences(report).isEmpty)
    }

    func testSparseRecordingNeverInventsSplits() throws {
        let result = try XCTUnwrap(ATHLTHSoloGhostComparison.result(elapsed: 1_600, meters: 5_000, pace: 330,
            targetMeters: 5_000, targetSeconds: nil))
        let report = try XCTUnwrap(result.report)
        XCTAssertTrue(report.splits.isEmpty)
        XCTAssertTrue(report.points.isEmpty)
        XCTAssertEqual(report.gapSeconds, 50, accuracy: 0.001)
    }

    func testWarmupMinutesAreIgnored() throws {
        let samples = minutes(Array(repeating: 100, count: 10)) + minutes(Array(repeating: 200, count: 9), stepIndex: 1)
        let report = try XCTUnwrap(ATHLTHSoloGhostComparison.result(elapsed: 600, meters: 2_000, pace: 330,
            targetMeters: 2_000, targetSeconds: nil, samples: samples, stepIndex: 1)?.report)
        XCTAssertEqual(report.runnerPace, 300, accuracy: 0.001)
        XCTAssertEqual(report.splits.count, 4)
        XCTAssertEqual(report.splitsWon, 4)
    }

    func testFineSamplesReplaceMinutesAndStaySmallOnLongRaces() throws {
        var track: [ATHLTHGhostRaceReport.Sample] = []
        for second in 1...14_400 {
            ATHLTHGhostRaceReport.Sample.append(elapsed: Double(second), meters: Double(second) * 2.93, to: &track)
        }
        XCTAssertLessThan(track.count, 2_000)
        XCTAssertEqual(track[1].elapsed - track[0].elapsed, 5, accuracy: 0.001)

        let race = (1...330).map { ATHLTHGhostRaceReport.Sample(elapsed: Double($0) * 5, meters: Double($0) * 5 / 0.32) }
        let report = try XCTUnwrap(ATHLTHSoloGhostComparison.result(elapsed: 1_600, meters: 5_000, pace: 330,
            targetMeters: 5_000, targetSeconds: nil, samples: minutes(Array(repeating: 187.5, count: 26)), track: race)?.report)
        XCTAssertFalse(report.usesMinuteSamples)
        XCTAssertEqual(report.splits.count, 5)
        XCTAssertTrue(report.splits.allSatisfy { abs($0.runnerPace - 320) < 1 })
    }

    func testFinishPhraseNamesTheWinner() throws {
        let won = try XCTUnwrap(ATHLTHSoloGhostComparison.result(elapsed: 1_640, meters: 5_000, pace: 330,
            targetMeters: 5_000, targetSeconds: nil))
        XCTAssertEqual(ATHLTHSoloGhostComparison.finishPhrase(won, norwegian: true), "I mål! Du slo ghosten med 10 sekunder.")
        let stopped = try XCTUnwrap(ATHLTHSoloGhostComparison.result(elapsed: 640, meters: 2_000, pace: 330,
            targetMeters: 5_000, targetSeconds: nil))
        XCTAssertNil(ATHLTHSoloGhostComparison.finishPhrase(stopped, norwegian: true))
    }

    func testDuelShowsBothTimesAtTheSamePlace() throws {
        let duel = ATHLTHGhostDuelState(opponent: "Ghost", elapsed: 600, meters: 2_000, gapSeconds: 60, leadMeters: 180,
                                        targetMeters: 5_000, ghostFinishSeconds: 1_650)
        XCTAssertEqual(duel.leader, .runner)
        XCTAssertEqual(duel.ghostSecondsHere, 660)
        XCTAssertEqual(try XCTUnwrap(duel.projectedFinishSeconds), 1_500, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(duel.paceToWin), 350, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(duel.ghostProgress), 0.364, accuracy: 0.001)
        var stale = duel
        stale.gapSeconds = nil
        XCTAssertNil(stale.leader)
        XCTAssertNil(stale.ghostSecondsHere)
    }

    func testRematchKeepsTheChosenGhost() throws {
        let plan = ATHLTHGhostPacePlan(shape: .negativeSplit, variationSeconds: 15)
        let report = try XCTUnwrap(ATHLTHSoloGhostComparison.result(elapsed: 1_640, meters: 5_000, pace: 330,
            targetMeters: 5_000, targetSeconds: nil, plan: plan)?.report)
        XCTAssertEqual(report.setup, .init(paceSeconds: 330, targetMeters: 5_000, targetSeconds: nil, plan: plan))
    }

    func testRouteReportsAreListedOnceWithTheirFirstDate() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "athlth.test.ghost.\(UUID())"))
        let user = UUID(), workout = UUID()
        let report = try XCTUnwrap(ATHLTHSoloGhostComparison.result(elapsed: 1_640, meters: 5_000, pace: 330,
            targetMeters: 5_000, targetSeconds: nil)?.report)
        ATHLTHGhostRaceReportStore.save(report, workoutID: workout, userID: user, defaults: defaults)
        let first = try XCTUnwrap(ATHLTHGhostRaceReportStore.entries(userID: user, defaults: defaults).first)
        var changed = report
        changed.setup = nil
        ATHLTHGhostRaceReportStore.save(changed, workoutID: workout, userID: user, defaults: defaults)
        let entries = ATHLTHGhostRaceReportStore.entries(userID: user, defaults: defaults)
        XCTAssertEqual(entries.map(\.id), [workout])
        XCTAssertEqual(entries.first?.date, first.date)
        XCTAssertEqual(entries.first?.result, .init(outcome: .ahead, gapSeconds: 10))
    }
}
