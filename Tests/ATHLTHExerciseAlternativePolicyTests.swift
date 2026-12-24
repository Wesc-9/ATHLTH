import XCTest
@testable import ATHLTH

@MainActor
final class ATHLTHExerciseAlternativePolicyTests: XCTestCase {
    private func entry(_ name: String, muscles: [String], equipment: [String] = [],
                       source: ExerciseLibrarySource = .repDB, category: String = "Strength") -> ExerciseLibraryEntry {
        let exercise = Exercise(id: UUID(), origin: .publicCatalog, ownerID: nil, name: name, instructions: [],
                                primaryMuscles: muscles, secondaryMuscles: [], equipment: equipment,
                                imageURL: nil, isVisibleOutsideOwnerLibrary: true)
        return ExerciseLibraryEntry(id: exercise.id, exercise: exercise, source: source,
                                    sourceIdentifier: name.lowercased().replacingOccurrences(of: " ", with: "-"),
                                    summary: nil, tips: [], category: category, difficulty: nil,
                                    bodyPart: muscles.first, imageStartURL: nil, imagePeakURL: nil)
    }

    /// The library stores push-ups without equipment, which used to empty the list.
    func testBodyweightExerciseWithoutEquipmentHasAlternatives() {
        let pushUp = entry("Push-Up", muscles: ["Pectoralis Major"])
        let bench = entry("Bench Press", muscles: ["Chest"], equipment: ["Barbell"], source: .athlthCatalog)
        let incline = entry("Incline Push-Ups", muscles: ["Pectoralis Major"])
        let names = ATHLTHExerciseAlternativePolicy.options(for: pushUp, in: [pushUp, bench, incline]).map(\.canonicalName)
        XCTAssertEqual(names, ["Incline Push-Ups", "Bench Press"])
    }

    func testOtherMovementsStretchesTimedAndHiddenExercisesStayOut() {
        let pushUp = entry("Push-Up", muscles: ["Chest"])
        let hidden = entry("Chest Press", muscles: ["Chest"], equipment: ["Machine"])
        let library = [
            pushUp, hidden,
            entry("Barbell Row", muscles: ["Upper Back"], equipment: ["Barbell"]),
            entry("Overhead Press", muscles: ["Shoulders"], equipment: ["Barbell"]),
            entry("Doorway Chest Stretch", muscles: ["Chest"], category: "Stretching"),
            entry("Plank", muscles: ["Core"])
        ]
        XCTAssertTrue(ATHLTHExerciseAlternativePolicy.options(
            for: pushUp, in: library, excludedIDs: [hidden.id]).isEmpty)
    }

    func testIsolationExercisesAlsoGetAlternatives() {
        let curl = entry("Barbell Curl", muscles: ["Biceps Brachii"], equipment: ["Barbell"])
        let hammer = entry("Hammer Curl", muscles: ["Biceps Brachii"], equipment: ["Dumbbell"])
        let extensionMove = entry("Triceps Extension", muscles: ["Triceps Brachii"], equipment: ["Cable"])
        XCTAssertEqual(ATHLTHExerciseAlternativePolicy.options(for: curl, in: [curl, hammer, extensionMove]).map(\.id), [hammer.id])
    }
}
