import XCTest
@testable import ATHLTH

final class ATHLTHIntelligenceRoutingTests: XCTestCase {
    @MainActor
    func testAudioCoachDraftParserDoesNotAcceptNumbersOrDuplicates() {
        XCTAssertEqual(ATHLTHIntelligenceEngine.audioCoachDraftLines(
            "Hold en god rytme.\nHold en god rytme.\nLøp 20 km.\n- Punkt\nBra jobbet i dag!"
        ), ["Hold en god rytme.", "Bra jobbet i dag!"])
        XCTAssertEqual(ATHLTHIntelligenceEngine.audioCoachDraftFallback(
            style: .encouragement, norwegian: true).count, 4)
    }

    func testExistingRoutesRemainUnchanged() {
        XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: .dailyFormCalculation), .rules)
        XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: .trainingProgram), .rules)
        XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: .recoveryInsight), .rules)
        XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: .recoveryInsight, localAvailable: true), .appleLocal)
        XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: .realtimeConversation), .openAIRealtime)
        XCTAssertTrue(ATHLTHIntelligenceRoutingPolicy.cloudEnabled)
    }

    func testCloudWorkoutSelectionRequiresExplicitRequestAndFallsBackLocally() {
        for cloud in [false, true] {
            for local in [false, true] {
                XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.workoutSelectionProviders(
                    explicitCloudRequest: false, cloudAvailable: cloud, localAvailable: local),
                    local ? [.appleLocal, .rules] : [.rules])
                var expected: [ATHLTHIntelligenceProvider] = cloud ? [.appleCloud] : []
                if local { expected.append(.appleLocal) }
                expected.append(.rules)
                XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.workoutSelectionProviders(
                    explicitCloudRequest: true, cloudAvailable: cloud, localAvailable: local), expected)
            }
        }
    }

    func testCloudBuilderRequiresOneExplicitNonPrivateStrengthRequest() {
        for explicit in [false, true] {
            for strength in [false, true] {
                for privateContext in [false, true] {
                    for available in [false, true] {
                        XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.permitsCloudBuilderRanking(
                            explicitRequest: explicit, supportedPlanning: strength,
                            containsPrivateContext: privateContext, cloudAvailable: available),
                            explicit && strength && !privateContext && available)
                    }
                }
            }
        }
    }

    func testCloudPlanningModesAreBoundedAndNoEmptyScope() {
        let policy = ATHLTHIntelligenceRoutingPolicy.self
        XCTAssertTrue(policy.supportsCloudPlanningModes([.strength, .running, .walking]))
        XCTAssertTrue(policy.supportsCloudPlanningModes([.walking]))
        XCTAssertFalse(policy.supportsCloudPlanningModes([]))
        XCTAssertFalse(policy.supportsCloudPlanningModes([.running, .other]))
        XCTAssertFalse(policy.supportsCloudPlanningModes([.rowing]))
    }

    func testRankingSkipsTrivialRequestsAndPreservesRouteScoreBoundary() {
        let policy = ATHLTHIntelligenceRoutingPolicy.self
        XCTAssertFalse(policy.hasMeaningfulRankingOptions([]))
        XCTAssertFalse(policy.hasMeaningfulRankingOptions(["only one"]))
        XCTAssertFalse(policy.hasMeaningfulRankingOptions(["same", "same"]))
        XCTAssertTrue(policy.hasMeaningfulRankingOptions(["A", "B"]))
        XCTAssertEqual(policy.closeScoreIndices([0, 0.01, 0.07, 0.09, 2]), [0, 1, 2])
        XCTAssertEqual(policy.closeScoreIndices(Array(repeating: 0, count: 12)), [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(policy.closeScoreIndices([Double.nan, 0]), [])
        XCTAssertEqual(policy.closeScoreIndices([0, -1, 0.04, Double.infinity]), [0, 2])
    }

    func testCloudChatExcludesFreeTextExerciseConstraints() {
        var intake = ATHLTHCoachChatWorkoutIntake()
        XCTAssertTrue(ATHLTHIntelligenceRoutingPolicy.supportsCloudWorkoutSelection(intake))
        intake.requiredExerciseNames = ["private movement"]
        XCTAssertFalse(ATHLTHIntelligenceRoutingPolicy.supportsCloudWorkoutSelection(intake))
        intake.requiredExerciseNames = nil
        intake.excludedExerciseNames = ["private restriction"]
        XCTAssertFalse(ATHLTHIntelligenceRoutingPolicy.supportsCloudWorkoutSelection(intake))
    }

    func testSharedPlanningRankRejectsMalformedOrInventedChoices() {
        let policy = ATHLTHIntelligenceRoutingPolicy.self
        XCTAssertEqual(policy.validatedPlanningOrder(" 3, 1 ", count: 3), [2, 0])
        for bad in ["", "0", "4", "1,1", "1,,2", "1,", ",1", "2. because", "1, x"] {
            XCTAssertNil(policy.validatedPlanningOrder(bad, count: 3), bad)
        }
        XCTAssertNil(policy.validatedPlanningOrder("1", count: 0))
        XCTAssertNil(policy.validatedPlanningOrder("1", count: 25))
    }

    func testCloudRankingCannotDisplaceUnsharedCandidates() {
        let policy = ATHLTHIntelligenceRoutingPolicy.self
        XCTAssertEqual(policy.mergingCloudOrder([2, 0], slots: [0, 2, 4], count: 6),
                       [4, 1, 0, 3, 2, 5])
        XCTAssertNil(policy.mergingCloudOrder([3], slots: [0, 2, 4], count: 6))
        XCTAssertNil(policy.mergingCloudOrder([1, 1], slots: [0, 2, 4], count: 6))
        XCTAssertNil(policy.mergingCloudOrder([0], slots: [2, 2], count: 6))
        XCTAssertNil(policy.mergingCloudOrder([0], slots: [0, 6], count: 6))
    }

    func testLocalDiagnosticNeverFallsBackToRemote() {
        for admin in [false, true] {
            for enabled in [false, true] {
                for available in [false, true] {
                    XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: .localDiagnostic,
                        adminPilotEnabled: enabled, isAdministrator: admin, localAvailable: available),
                        admin && enabled && available ? .appleLocal : nil)
                }
            }
        }
    }

    func testExistingCloudEndpointsAndLocalOnlySeparation() throws {
        XCTAssertThrowsError(try ATHLTHIntelligenceRoutingPolicy.groqEndpoint(for: .workoutInsight))
        XCTAssertThrowsError(try ATHLTHIntelligenceRoutingPolicy.groqEndpoint(for: .recoveryInsight))
        XCTAssertThrowsError(try ATHLTHIntelligenceRoutingPolicy.groqEndpoint(for: .coachQuestion))
        XCTAssertThrowsError(try ATHLTHIntelligenceRoutingPolicy.groqEndpoint(for: .trainingProgram))
        XCTAssertThrowsError(try ATHLTHIntelligenceRoutingPolicy.groqEndpoint(for: .planAdaptation))
        XCTAssertThrowsError(try ATHLTHIntelligenceRoutingPolicy.groqEndpoint(for: .strengthSession))
        XCTAssertThrowsError(try ATHLTHIntelligenceRoutingPolicy.groqEndpoint(for: .localDiagnostic))
        XCTAssertThrowsError(try ATHLTHIntelligenceRoutingPolicy.groqEndpoint(for: .dailyRecommendationExplanation))
        XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: .dailyRecommendationExplanation), .rules)
        XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: .dailyRecommendationExplanation,
            adminPilotEnabled: true, isAdministrator: true, localAvailable: true), .appleLocal)
        XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: .dailyRecommendationExplanation,
            adminPilotEnabled: true, isAdministrator: false, localAvailable: true), .rules)
    }

    func testNewPrivateFeaturesHaveNoGroqFallback() {
        XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: .trophyInscription, localAvailable: true), .appleLocal)
        XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: .trophyInscription), .rules)
        for feature: ATHLTHIntelligenceFeature in [.trophyInscription, .equipmentRecognition, .sharedWorkoutDraft, .competitionDraft] {
            XCTAssertThrowsError(try ATHLTHIntelligenceRoutingPolicy.groqEndpoint(for: feature))
        }
    }

    func testPlanningNeverSelectsExternalProvider() {
        for feature: ATHLTHIntelligenceFeature in [.trainingProgram, .strengthSession, .planAdaptation] {
            XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: feature, localAvailable: true), .appleLocal)
            XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: feature, localAvailable: false), .rules)
            XCTAssertThrowsError(try ATHLTHIntelligenceRoutingPolicy.groqEndpoint(for: feature))
        }
    }

    func testKnownHealthPayloadCannotUseLegacyCloudPlanning() {
        XCTAssertNoThrow(try ATHLTHPrivateAITransferPolicy.requireNoKnownHealthContext(containsHealthContext: false))
        XCTAssertThrowsError(try ATHLTHPrivateAITransferPolicy.requireNoKnownHealthContext(containsHealthContext: true))
    }

    func testHealthFeaturesNeverSelectExternalProvider() {
        for feature: ATHLTHIntelligenceFeature in [.workoutInsight, .recoveryInsight, .coachQuestion] {
            XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: feature, localAvailable: true), .appleLocal)
            XCTAssertEqual(ATHLTHIntelligenceRoutingPolicy.provider(for: feature, localAvailable: false), .rules)
            XCTAssertThrowsError(try ATHLTHIntelligenceRoutingPolicy.groqEndpoint(for: feature))
        }
    }

    @MainActor
    func testOnlyApprovedLocalWordingCanBeReturned() {
        let options = ["Original", "Alternative"]
        XCTAssertEqual(ATHLTHIntelligenceEngine.approvedChoice("A", options: options), "Original")
        XCTAssertEqual(ATHLTHIntelligenceEngine.approvedChoice(" B\n", options: options), "Alternative")
        XCTAssertNil(ATHLTHIntelligenceEngine.approvedChoice("B. Extra advice", options: options))
        XCTAssertNil(ATHLTHIntelligenceEngine.approvedChoice("A", options: []))
    }

    @MainActor
    func testDiagnosticRejectsInventedNumbersAndInvalidFormat() {
        XCTAssertTrue(ATHLTHIntelligenceEngine.validatesDiagnostic("Eksempeløkten var en gåtur på 30 minutter.", norwegian: true))
        XCTAssertTrue(ATHLTHIntelligenceEngine.validatesDiagnostic("The example was a 30-minute walk.", norwegian: false))
        XCTAssertFalse(ATHLTHIntelligenceEngine.validatesDiagnostic("En gåtur på 40 minutter.", norwegian: true))
        XCTAssertFalse(ATHLTHIntelligenceEngine.validatesDiagnostic("En gåtur på 30 minutter og 4 kilometer.", norwegian: true))
        XCTAssertFalse(ATHLTHIntelligenceEngine.validatesDiagnostic("30 minutter styrke.", norwegian: true))
        XCTAssertFalse(ATHLTHIntelligenceEngine.validatesDiagnostic("30 minute walk\nMore", norwegian: false))
    }
    func testCloudAdmissionRejectsQuotaAndConcurrentCallsAndReleases() {
        var gate = ATHLTHCloudRequestGate()
        XCTAssertFalse(gate.begin(quotaReached: true))
        XCTAssertFalse(gate.isInFlight)
        XCTAssertTrue(gate.begin(quotaReached: false))
        XCTAssertTrue(gate.isInFlight)
        XCTAssertFalse(gate.begin(quotaReached: false))
        XCTAssertFalse(gate.begin(quotaReached: true))
        gate.end()
        XCTAssertFalse(gate.isInFlight)
        XCTAssertFalse(gate.begin(quotaReached: true))
        XCTAssertTrue(gate.begin(quotaReached: false))
        gate.end()
    }
    func testModelMetricsSeparateOutcomes() {
        var metrics = ATHLTHModelRequestMetrics()
        metrics.begin()
        metrics.finish(.completed, milliseconds: 123)
        metrics.begin()
        metrics.finish(.timedOut, milliseconds: 250)
        metrics.begin()
        metrics.finish(.cancelled, milliseconds: 20)
        XCTAssertEqual(metrics.attempts, 3)
        XCTAssertEqual(metrics.completed, 1)
        XCTAssertEqual(metrics.timeouts, 1)
        XCTAssertEqual(metrics.cancellations, 1)
        XCTAssertEqual(metrics.errors, 0)
        XCTAssertEqual(metrics.lastMilliseconds, 20)
    }

    func testModelDeadlineReturnsValueAndCancelsSlowOperation() async throws {
        let value = try await ATHLTHModelDeadline.run(timeout: .seconds(1)) { 42 }
        XCTAssertEqual(value, 42)
        do {
            _ = try await ATHLTHModelDeadline.run(timeout: .milliseconds(5)) {
                try await Task.sleep(for: .seconds(2))
                return 99
            }
            XCTFail("Expected timeout")
        } catch ATHLTHIntelligenceDiagnosticError.timedOut {
            // Cooperative operation was cancelled by the deadline.
        }
    }

}
