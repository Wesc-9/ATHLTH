import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHTournamentLocalCoachPolicyTests: XCTestCase {
    func testOnlyCatalogIDsAndAllowedActivitiesAreSelected() throws {
        let row = ATHLTHTournamentExerciseSearchResult(id: UUID(), name: "Dumbbell Row", isActivityTemplate: false)
        let press = ATHLTHTournamentExerciseSearchResult(id: UUID(), name: "Bench Press", isActivityTemplate: false)
        let run = ATHLTHTournamentExerciseSearchResult(id: UUID(), name: "5 km", isActivityTemplate: true, activity: .running)
        let draft = try XCTUnwrap(ATHLTHTournamentLocalCoachPolicy.suggest(prompt: "Rygg, kun treningssenter",
            activities: [.strength], exerciseCount: 1, catalog: [row, press, run]))
        XCTAssertEqual(draft.exerciseIDs, [row.id])
        XCTAssertEqual(draft.environment, "gym")
        XCTAssertNil(ATHLTHTournamentLocalCoachPolicy.suggest(prompt: "Rygg", activities: [.strength],
            exerciseCount: 2, catalog: [row, row, press]))
    }

    func testFocusUsesMuscleMetadataAndExcludesExistingExercises() throws {
        let a = ATHLTHTournamentExerciseSearchResult(id: UUID(), name: "Cable movement", isActivityTemplate: false)
        let b = ATHLTHTournamentExerciseSearchResult(id: UUID(), name: "Dumbbell movement", isActivityTemplate: false)
        let c = ATHLTHTournamentExerciseSearchResult(id: UUID(), name: "Squat", isActivityTemplate: false)
        let result = try XCTUnwrap(ATHLTHTournamentLocalCoachPolicy.suggest(prompt: "",
            activities: [.strength], exerciseCount: 1, catalog: [a,b,c],
            focus: .shoulders, muscleMetadata: [a.id:"deltoid", b.id:"shoulders", c.id:"legs"],
            excludedIDs: [a.id]))
        XCTAssertEqual(result.exerciseIDs, [b.id])
        XCTAssertNil(ATHLTHTournamentLocalCoachPolicy.suggest(prompt: "",
            activities: [.strength], exerciseCount: 2, catalog: [a,b,c],
            focus: .shoulders, muscleMetadata: [a.id:"deltoid", b.id:"shoulders"], excludedIDs: [a.id]))
    }

    func testTogetherIntentDoesNotNeedPartnerHealthData() {
        let intake = ATHLTHCoachChatWorkoutIntake.prefilled(from: "Lag en fellesøkt for rygg i morgen")
        XCTAssertTrue(ATHLTHCoachChatWorkoutIntake.isRequest("Lag en fellesøkt for rygg i morgen"))
        XCTAssertEqual(intake.forTogether, true)
        XCTAssertEqual(intake.focus, .back)
    }
}
