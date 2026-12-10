import XCTest
@testable import ATHLTH

final class TrainingPlanWeekEditorTests: XCTestCase {
    func testNewPerDayPreferencesRoundTripWithoutMigration() throws {
        let profile = TrainingPlanBuilderProfile(
            mode: .advanced,
            primaryFocus: .hybrid,
            goal: .improveFitness,
            sessionsPerWeek: 2,
            preferredDayIndexes: [1, 4],
            preferredWorkoutKindsByDay: [1: .strength, 4: .running],
            preferredWorkoutTitlesByDay: [1: "Overkropp", 4: "Bakkeintervaller"],
            preferredWorkoutMinutesByDay: [1: 55, 4: 35]
        )
        let data = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(TrainingPlanBuilderProfile.self, from: data)
        XCTAssertEqual(decoded.preferredWorkoutKindsByDay?[1], .strength)
        XCTAssertEqual(decoded.preferredWorkoutTitlesByDay?[4], "Bakkeintervaller")
        XCTAssertEqual(decoded.preferredWorkoutMinutesByDay?[1], 55)
        XCTAssertEqual(decoded.preferredDayIndexes, [1, 4])
    }

    func testLegacyProfileDecodesWithoutNewSessionFields() throws {
        let original = TrainingPlanBuilderProfile(
            mode: .advanced,
            primaryFocus: .running,
            goal: .improveFitness,
            sessionsPerWeek: 3,
            preferredDayIndexes: [1, 3, 5]
        )
        let raw = try JSONEncoder().encode(original)
        let updated = try JSONDecoder().decode(TrainingPlanBuilderProfile.self, from: raw)
        XCTAssertNil(updated.preferredWorkoutTitlesByDay)
        XCTAssertNil(updated.preferredWorkoutMinutesByDay)
    }

    func testAdvancedPlanJourneyKeepsBuildMethodWithinBasicsAndMigratesLegacyProfile() {
        let stages = ATHLTHPlanJourney.sequence(advanced: true)
        XCTAssertEqual(stages, [.goal, .goalDetails, .basics, .week, .review])
        XCTAssertEqual(stages, ATHLTHPlanJourney.sequence(advanced: false))
        XCTAssertFalse(stages.contains(.mode))
        XCTAssertEqual(ATHLTHPlanJourney.next(after: .goal, advanced: true), .goalDetails)
        XCTAssertEqual(ATHLTHPlanJourney.previous(before: .basics, advanced: true), .goalDetails)
        XCTAssertEqual(ATHLTHPlanJourney.position(of: .goalDetails, advanced: true), 2)
        XCTAssertFalse(stages.contains(.profile))
        XCTAssertFalse(stages.contains(.approach))
        XCTAssertEqual(
            ATHLTHPlanJourney.previous(before: .week, advanced: true), .basics
        )
        XCTAssertEqual(
            ATHLTHPlanJourney.restoredStep("profile", advanced: true), .basics
        )
        XCTAssertEqual(
            ATHLTHPlanJourney.restoredStep("approach", advanced: true), .basics
        )
        XCTAssertEqual(ATHLTHPlanJourney.displayedCount(advanced: true), 5)
    }
}
