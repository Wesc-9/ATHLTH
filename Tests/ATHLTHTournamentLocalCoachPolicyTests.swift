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
        // The prompt works in both languages, whatever language the app shows.
        let english = try XCTUnwrap(ATHLTHTournamentLocalCoachPolicy.suggest(prompt: "Back, gym only",
            activities: [.strength], exerciseCount: 1, catalog: [row, press, run]))
        XCTAssertEqual(english.exerciseIDs, [row.id])
        XCTAssertEqual(english.environment, "gym")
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

    func testPopularPromptPrioritizesFamiliarExercisesAndMixedFocusIsStrengthOnly() throws {
        let press = ATHLTHTournamentExerciseSearchResult(id: UUID(), name: "Bench Press", isActivityTemplate: false)
        let unfamiliar = ATHLTHTournamentExerciseSearchResult(id: UUID(), name: "Other movement", isActivityTemplate: false)
        let run = ATHLTHTournamentExerciseSearchResult(id: UUID(), name: "5 km", isActivityTemplate: true,
            metric: "distance", activity: .running, targetValue: 5000)
        let catalog = [unfamiliar, press, run]
        let popular = try XCTUnwrap(ATHLTHTournamentLocalCoachPolicy.suggest(prompt: "Finn noe populært",
            activities: [.strength], exerciseCount: 1, catalog: catalog))
        XCTAssertEqual(popular.exerciseIDs, [press.id])
        let chest = try XCTUnwrap(ATHLTHTournamentLocalCoachPolicy.suggest(prompt: "",
            activities: [.running, .strength], exerciseCount: 1, catalog: catalog, focus: .chest))
        XCTAssertEqual(chest.exerciseIDs, [press.id])
    }

    func testFreeStrengthCompetitionUsesDistinctMovementPatternsWhenAvailable() throws {
        let catalog = ["Bench press", "Shoulder press", "Goblet squat", "Cable row"].map {
            ATHLTHTournamentExerciseSearchResult(id: UUID(), name: $0, isActivityTemplate: false)
        }
        let draft = try XCTUnwrap(ATHLTHTournamentLocalCoachPolicy.suggest(prompt: "",
            activities: [.strength], exerciseCount: 3, catalog: catalog))
        let patterns = Set(draft.exerciseNames.map {
            ATHLTHUniversalCoachPolicy.movementPattern(name: $0, primaryMuscles: "")
        })
        XCTAssertEqual(patterns, ["push", "knee", "pull"])
    }

    func testFreeCompetitionSelectionIsReproducible() throws {
        let catalog = ["Bench press", "Shoulder press", "Goblet squat", "Cable row"].map {
            ATHLTHTournamentExerciseSearchResult(id: UUID(), name: $0, isActivityTemplate: false)
        }
        let first = try XCTUnwrap(ATHLTHTournamentLocalCoachPolicy.suggest(prompt: "",
            activities: [.strength], exerciseCount: 3, catalog: catalog))
        let second = try XCTUnwrap(ATHLTHTournamentLocalCoachPolicy.suggest(prompt: "",
            activities: [.strength], exerciseCount: 3, catalog: Array(catalog.reversed())))
        XCTAssertEqual(first.exerciseIDs, second.exerciseIDs)
    }

    func testTogetherIntentDoesNotNeedPartnerHealthData() {
        let intake = ATHLTHCoachChatWorkoutIntake.prefilled(from: "Lag en fellesøkt for rygg i morgen")
        XCTAssertTrue(ATHLTHCoachChatWorkoutIntake.isRequest("Lag en fellesøkt for rygg i morgen"))
        XCTAssertEqual(intake.forTogether, true)
        XCTAssertEqual(intake.focus, .back)
    }
}
