import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHCoachPlanChatAndHealthEvidenceTests: XCTestCase {
    func testExistingPlanChangeIntentInNorwegianAndEnglish() {
        XCTAssertTrue(ATHLTHCoachPlanChatIntent.isAdjustmentRequest(
            "Flytt morgendagens intervaller til fredag", hasActivePlan: true))
        XCTAssertTrue(ATHLTHCoachPlanChatIntent.isAdjustmentRequest(
            "Skip tomorrow's planned session", hasActivePlan: true))
        XCTAssertTrue(ATHLTHCoachPlanChatIntent.isAdjustmentRequest(
            ATHLTHCoachQuickAction.postponeWorkout.prompt, hasActivePlan: true))
        XCTAssertFalse(ATHLTHCoachPlanChatIntent.isAdjustmentRequest(
            ATHLTHCoachQuickAction.postponeWorkout.prompt, hasActivePlan: false))
        XCTAssertTrue(ATHLTHCoachPlanChatIntent.isAdjustmentRequest(
            "Juster treningsplanen etter siste økt", hasActivePlan: true))
        XCTAssertFalse(ATHLTHCoachPlanChatIntent.isAdjustmentRequest(
            "Lag en treningsplan for 10 km", hasActivePlan: true))
        XCTAssertFalse(ATHLTHCoachPlanChatIntent.isAdjustmentRequest(
            "Move tomorrow's workout", hasActivePlan: false))
        XCTAssertFalse(ATHLTHCoachPlanChatIntent.isAdjustmentRequest(
            "Hvorfor er pulsen høy under intervaller?", hasActivePlan: true))
    }

    func testCoachAlwaysOffersFourDifferentActions() {
        let actions = ATHLTHCoachQuickAction.allCases
        XCTAssertEqual(actions.count, 4)
        XCTAssertEqual(Set(actions.map(\.id)).count, 4)
        XCTAssertTrue(actions.allSatisfy { !$0.title.isEmpty && !$0.prompt.isEmpty })
    }

    func testCoachProgressScopeHonorsSelectedDataClassesAndPeriod() {
        let scope = ATHLTHCoachProgressScope(
            selected: [.running, .goals], windowDays: 14
        )
        XCTAssertTrue(scope.contains(.running))
        XCTAssertTrue(scope.contains(.goals))
        XCTAssertFalse(scope.contains(.strength))
        XCTAssertFalse(scope.contains(.recovery))
        XCTAssertFalse(scope.contains(.plan))
        XCTAssertEqual(scope.windowDays, 14)
    }

    func testSourceFreshnessAllowsCurrentMeasurementsAndRejectsStaleOrFuture() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(ATHLTHCoachHealthEvidence.valid(
            now.addingTimeInterval(-3600), now: now, maxAgeHours: 48))
        XCTAssertTrue(ATHLTHCoachHealthEvidence.valid(
            now.addingTimeInterval(-48 * 3600), now: now, maxAgeHours: 48))
        XCTAssertFalse(ATHLTHCoachHealthEvidence.valid(
            now.addingTimeInterval(-49 * 3600), now: now, maxAgeHours: 48))
        XCTAssertFalse(ATHLTHCoachHealthEvidence.valid(
            now.addingTimeInterval(3600), now: now, maxAgeHours: 48))
        XCTAssertFalse(ATHLTHCoachHealthEvidence.valid(
            nil, now: now, maxAgeHours: 48))
        XCTAssertFalse(ATHLTHCoachHealthEvidence.valid(
            now.addingTimeInterval(1), now: now, maxAgeHours: 48))
        XCTAssertFalse(ATHLTHCoachHealthEvidence.valid(
            now, now: now, maxAgeHours: .infinity))
    }

    func testHealthEvidenceRoundTripsWithDateStrings() throws {
        let iso = "2026-10-28T08:00:00Z"
        let evidence = ATHLTHCoachHealthEvidence(
            capturedAt: iso,
            sleepEndedAt: iso,
            hrvSampledAt: iso,
            restingPulseSampledAt: nil
        )
        let restored = try JSONDecoder().decode(
            ATHLTHCoachHealthEvidence.self, from: JSONEncoder().encode(evidence)
        )
        XCTAssertEqual(restored, evidence)
    }

    func testCoachPlanMessagePersistsAndOlderChatsStillDecode() throws {
        let planID = UUID()
        let original = RecoveryCoachMessage(
            role: .assistant,
            text: "Review the proposed plan changes",
            planReviewPlanID: planID,
            planReviewPlanVersion: 9
        )
        let read = try JSONDecoder().decode(
            RecoveryCoachMessage.self, from: JSONEncoder().encode(original)
        )
        XCTAssertEqual(read.planReviewPlanID, planID)
        XCTAssertEqual(read.planReviewPlanVersion, 9)

        var old = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(original))
                as? [String: Any]
        )
        old.removeValue(forKey: "planReviewPlanID")
        old.removeValue(forKey: "planReviewPlanVersion")
        let oldData = try JSONSerialization.data(withJSONObject: old)
        let oldRestored = try JSONDecoder().decode(
            RecoveryCoachMessage.self, from: oldData
        )
        XCTAssertNil(oldRestored.planReviewPlanID)
        XCTAssertNil(oldRestored.planReviewPlanVersion)
    }
    @MainActor
    func testPrivateReviewUsesSelectedEvidenceAndActualPeriod() {
        let strength = ATHLTHCoachStrengthIntelligence.Snapshot(windowDays: 14,
            completedStrengthSessions: 2, strengthSessionsLastSevenDays: 1,
            completedWorkingSets: 6, recordedVolumeKg: 0, exerciseSignals: [
                .init(exercise: "Press", completedSessions: 2, mostRecentWorkingWeightKg: 30,
                      bestEstimatedOneRepMaxKg: 40, trend: "improving", recommendation: "hold_and_collect_evidence", evidence: "")
            ])
        let running = ATHLTHCoachRunningIntelligence.Snapshot(windowDays: 14,
            completedRuns: 1, runsLastSevenDays: 1, recentRuns: [
                .init(title: "Morning run", daysAgo: 2, durationMinutes: 0,
                      averageWorkPaceSecondsPerKilometer: nil, wasUserReported: true)
            ])
        let answer = ATHLTHPrivateHealthInsights.trainingReview(recovery: nil,
            strength: strength, running: running, training: nil, norwegian: false)
        XCTAssertTrue(answer.contains("last 14 days"))
        XCTAssertTrue(answer.contains("2 completed sessions"))
        XCTAssertTrue(answer.contains("estimated best 1RM"))
        XCTAssertTrue(answer.contains("user-reported"))
        XCTAssertFalse(answer.contains("0 active min"))
        XCTAssertFalse(answer.contains("Recovery signals"))
        XCTAssertFalse(answer.contains("Active plan"))
        XCTAssertFalse(answer.contains("Recorded external-load volume"))
        XCTAssertFalse(answer.contains("work pace"))
    }

    @MainActor
    func testPrivateReviewDoesNotInventMissingRecords() {
        let text = ATHLTHPrivateHealthInsights.trainingReview(recovery: nil,
            strength: nil, running: nil, training: nil, norwegian: true)
        XCTAssertTrue(text.contains("Ingen valgt treningsinformasjon"))
        XCTAssertFalse(text.contains("0%"))
    }

}
