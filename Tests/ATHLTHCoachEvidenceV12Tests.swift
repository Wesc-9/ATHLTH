import XCTest
@testable import ATHLTH

final class ATHLTHCoachEvidenceV12Tests: XCTestCase {
    typealias Policy = ATHLTHUniversalCoachPolicy

    func testStrengthVolumePreferenceIsLiftSpecificAndBounded() {
        XCTAssertEqual(Policy.sessionConcentrationPenalty(intent: .maximalStrength,
            directByLift: ["squat": 3], directByMuscle: ["legs": 6],
            indirectByMuscle: ["legs": 10]), 0)
        let concentrated = Policy.sessionConcentrationPenalty(intent: .maximalStrength,
            directByLift: ["squat": 6], directByMuscle: [:], indirectByMuscle: [:])
        let distributed = Policy.sessionConcentrationPenalty(intent: .maximalStrength,
            directByLift: ["squat": 3, "press": 3], directByMuscle: [:], indirectByMuscle: [:])
        XCTAssertGreaterThan(concentrated, distributed)
        XCTAssertLessThanOrEqual(concentrated, 24)
        XCTAssertEqual(Policy.strengthPrescription(intent: .maximalStrength,
            hasRecordedExperience: true, compound: true, minutes: 60).sets, 3)
    }

    func testHypertrophyCountsSecondarySetsSeparately() {
        let direct = Policy.sessionConcentrationPenalty(intent: .hypertrophy,
            directByLift: [:], directByMuscle: ["arms": 12], indirectByMuscle: [:])
        let mixed = Policy.sessionConcentrationPenalty(intent: .hypertrophy,
            directByLift: [:], directByMuscle: ["arms": 8], indirectByMuscle: ["arms": 4])
        XCTAssertGreaterThan(direct, mixed)
        XCTAssertGreaterThan(mixed, 0)
        XCTAssertEqual(Policy.sessionConcentrationPenalty(intent: .hypertrophy,
            directByLift: [:], directByMuscle: ["arms": 6, "legs": 6],
            indirectByMuscle: [:]), 0)
    }

    func testWeeklyRankingPrefersLessConcentratedMuscleWork() {
        let repeated = Policy.weeklyOverlapPenalty(direct: ["arms": 4], secondary: [:],
            previousDirect: ["arms": 8], previousSecondary: [:])
        let complementary = Policy.weeklyOverlapPenalty(direct: ["legs": 4], secondary: [:],
            previousDirect: ["arms": 8], previousSecondary: [:])
        XCTAssertGreaterThan(repeated, complementary)
    }

    func testHybridPriorityRespectsPrimaryGoalAndNorwegianStrengthGoal() {
        XCTAssertEqual(Policy.concurrentPriority(trainingGoal: "Maksimal styrke",
            sessionGoal: "løping"), .maximalStrength)
        XCTAssertEqual(Policy.concurrentPriority(trainingGoal: "Muskelvekst",
            sessionGoal: "løping"), .hypertrophy)
        XCTAssertEqual(Policy.concurrentPriority(trainingGoal: "Løping",
            sessionGoal: "maksstyrke"), .endurance)
        XCTAssertEqual(Policy.concurrentPriority(trainingGoal: "Eksplosivitet",
            sessionGoal: ""), .explosive)
    }

    func testHybridProtectsStrengthAndExplosiveQualityWithoutEliminatingRunning() {
        XCTAssertEqual(Policy.concurrentRunningPurpose(.threshold, priority: .maximalStrength,
            adjacentStrength: true), .easy)
        XCTAssertEqual(Policy.concurrentRunningPurpose(.intervals, priority: .explosive,
            adjacentStrength: true), .easy)
        XCTAssertEqual(Policy.concurrentRunningPurpose(.threshold, priority: .maximalStrength,
            adjacentStrength: false), .intervals)
        XCTAssertEqual(Policy.concurrentRunningPurpose(.threshold, priority: .balanced,
            adjacentStrength: false), .intervals)
        XCTAssertEqual(Policy.concurrentRunningPurpose(.threshold, priority: .hypertrophy,
            adjacentStrength: true), .threshold)
        XCTAssertEqual(Policy.concurrentRunningPurpose(.threshold, priority: .endurance,
            adjacentStrength: true), .threshold)
    }

    func testExistingRecoveryAndExposureGatesAreNotEscalated() {
        let purpose = Policy.plannedEndurancePurpose(ordinal: 1, phase: .build,
            evidence: nil, towardTarget: false, extraRecovery: true, speedGoal: true)
        XCTAssertEqual(purpose, .easy)
        XCTAssertEqual(Policy.concurrentRunningPurpose(purpose, priority: .maximalStrength,
            adjacentStrength: false), .easy)
        XCTAssertEqual(Policy.concurrentRunningPurpose(.longEasy, priority: .balanced,
            adjacentStrength: true), .longEasy)
    }

    func testV12SourcesAndVersionAreRegistered() {
        XCTAssertEqual(Policy.evidenceVersion, "2026.12.v12")
        XCTAssertEqual(Policy.evidenceReviewedOn, "2026-12-21")
        XCTAssertEqual(Set(Policy.references(ids: ["session-volume-2026", "concurrent-intervals-2026"]).map(\.id)),
            Set(["session-volume-2026", "concurrent-intervals-2026"]))
    }
}
