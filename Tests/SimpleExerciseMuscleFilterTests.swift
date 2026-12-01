import XCTest
@testable import ATHLTH

final class SimpleExerciseMuscleFilterTests: XCTestCase {
    func testLibraryChipsUseOneHeightAndSmallerMuscleIcons() {
        XCTAssertEqual(ATHLTHLibraryFilterLayout.height, 44)
        XCTAssertLessThan(ATHLTHLibraryFilterLayout.muscleIconSize, ATHLTHLibraryFilterLayout.height)
        XCTAssertGreaterThanOrEqual(ATHLTHLibraryFilterLayout.accessibilityHeight, ATHLTHLibraryFilterLayout.height)
    }

    func testSharedCategoryToggleReturnsToAll() {
        XCTAssertEqual(ATHLTHLibraryFilterLayout.toggled("Running", "Running", all: "All"), "All")
        XCTAssertEqual(ATHLTHLibraryFilterLayout.toggled("Running", "Strength", all: "All"), "Strength")
    }


    func testTappingSelectedStrengthClearsAllDependentFilters() {
        var filters = ATHLTHExerciseBrowseFilters(activity: .strength, bodyPart: "Biceps", equipment: "Dumbbell")
        filters.toggleActivity(.strength)
        XCTAssertEqual(filters, ATHLTHExerciseBrowseFilters())
        filters.toggleActivity(.running)
        XCTAssertEqual(filters.activity, .running)
        XCTAssertEqual(filters.bodyPart, "All")
        XCTAssertEqual(filters.equipment, "All")
    }

    func testOnlyStrengthOrExercisePickerShowsEquipmentFilterRow() {
        XCTAssertFalse(ATHLTHExerciseBrowseFilters().showsEquipmentFilter(isSelectingExercise: false))
        for activity in ATHLTHExerciseBrowseActivity.allCases {
            let filters = ATHLTHExerciseBrowseFilters(activity: activity)
            XCTAssertEqual(filters.showsEquipmentFilter(isSelectingExercise: false), activity == .strength)
            XCTAssertTrue(filters.showsEquipmentFilter(isSelectingExercise: true))
        }
    }

    func testTappingSelectedRunningClearsIntervalFilter() {
        var filters = ATHLTHExerciseBrowseFilters(activity: .running, runningCategory: .intervals)
        filters.toggleActivity(.running)
        XCTAssertEqual(filters, ATHLTHExerciseBrowseFilters())
    }

    func testSwitchingActivityDoesNotCarryStaleChildFilters() {
        var filters = ATHLTHExerciseBrowseFilters(activity: .strength, bodyPart: "Chest", equipment: "Barbell")
        filters.toggleActivity(.walking)
        XCTAssertEqual(filters, ATHLTHExerciseBrowseFilters(activity: .walking))
        filters.toggleActivity(nil)
        XCTAssertEqual(filters, ATHLTHExerciseBrowseFilters())
    }

    func testLibrarySegmentedTabsHaveStableDistinctIndices() {
        XCTAssertEqual(
            ExerciseLibrarySection.allCases.map(\.segmentedIndex),
            [0, 1, 2]
        )
        for section in ExerciseLibrarySection.allCases {
            XCTAssertEqual(
                ExerciseLibrarySection.section(
                    forSegmentedIndex: section.segmentedIndex
                ),
                section
            )
        }
        XCTAssertEqual(
            ExerciseLibrarySection.section(forSegmentedIndex: -1),
            .library
        )
        XCTAssertEqual(
            ExerciseLibrarySection.section(forSegmentedIndex: 999),
            .library
        )
    }

    @MainActor
    func testOnlyNineMajorGroupsShown() {
        let library = ExerciseLibraryStore()
        XCTAssertEqual(library.bodyParts, [
            "Chest", "Back", "Shoulders", "Biceps", "Triceps",
            "Core", "Glutes", "Legs", "Calves"
        ])
    }

    @MainActor
    func testAnatomicalGroupsAreMapped() {
        let examples: [(String, String)] = [
            ("Pectoralis Major", "Chest"),
            ("Lower Back", "Back"),
            ("Latissimus Dorsi", "Back"),
            ("Rhomboids", "Back"),
            ("Anterior Deltoid", "Shoulders"),
            ("Brachialis", "Biceps"),
            ("Brachioradialis", "Biceps"),
            ("Triceps Brachii", "Triceps"),
            ("Rectus Abdominis", "Core"),
            ("Obliques", "Core"),
            ("Gluteus Maximus", "Glutes"),
            ("Abductors", "Glutes"),
            ("Adductors", "Legs"),
            ("Quadriceps", "Legs"),
            ("Hamstrings", "Legs"),
            ("Upper Legs", "Legs"),
            ("Gastrocnemius", "Calves")
        ]
        for (input, expected) in examples {
            XCTAssertEqual(
                ExerciseLibraryStore.canonicalMuscleFilter(input),
                expected
            )
        }
    }

    @MainActor
    func testEachMuscleFilterFindsExercises() {
        let library = ExerciseLibraryStore()
        for filter in library.bodyParts {
            XCTAssertFalse(
                library.search(query: "", bodyPart: filter).isEmpty,
                "No exercises for \(filter)"
            )
        }
    }
    func testEachVisibleMuscleGroupHasDistinctIcon() {
        let groups = [
            "Back", "Chest", "Shoulders", "Biceps", "Triceps",
            "Core", "Glutes", "Legs", "Calves"
        ]
        let symbols = groups.map(ATHLTHExerciseMuscleFilterPresentation.icon(for:))
        XCTAssertEqual(Set(symbols).count, groups.count,
            "Every muscle chip must be visually distinguishable at a glance")
        XCTAssertEqual(ATHLTHExerciseMuscleFilterPresentation.icon(for: "Back"),
                       "figure.rower")
    }

    func testFreeStrengthIsOnlyAnExercisePickerShortcut() {
        XCTAssertFalse(ATHLTHFreeStrengthLibraryPresentation.showsShortcut(
            isSelectingExercise: false))
        XCTAssertTrue(ATHLTHFreeStrengthLibraryPresentation.showsShortcut(
            isSelectingExercise: true))
        XCTAssertFalse(ATHLTHFreeStrengthLibraryPresentation.includesInExerciseResults(
            sourceIdentifier: "athlth-native-free-strength-training"))
        XCTAssertTrue(ATHLTHFreeStrengthLibraryPresentation.includesInExerciseResults(
            sourceIdentifier: "repdb-bench-press"))
        XCTAssertTrue(ATHLTHFreeStrengthLibraryPresentation.includesInExerciseResults(
            sourceIdentifier: nil))
    }

    func testEquipmentScanOnlyAppearsInsideActiveStrengthWorkout() {
        XCTAssertTrue(ATHLTHEquipmentScanVisibilityPolicy.showsEntryPoint(
            isLiveWorkoutPicker: true,
            isSelectingExercise: true,
            isLibraryTab: true
        ))
        XCTAssertFalse(ATHLTHEquipmentScanVisibilityPolicy.showsEntryPoint(
            isLiveWorkoutPicker: false,
            isSelectingExercise: false,
            isLibraryTab: true
        ), "Ordinary exercise library must not advertise scanning")
        XCTAssertFalse(ATHLTHEquipmentScanVisibilityPolicy.showsEntryPoint(
            isLiveWorkoutPicker: false,
            isSelectingExercise: true,
            isLibraryTab: true
        ), "Planning an exercise is not an active workout")
        XCTAssertFalse(ATHLTHEquipmentScanVisibilityPolicy.showsEntryPoint(
            isLiveWorkoutPicker: true,
            isSelectingExercise: false,
            isLibraryTab: true
        ))
        XCTAssertFalse(ATHLTHEquipmentScanVisibilityPolicy.showsEntryPoint(
            isLiveWorkoutPicker: true,
            isSelectingExercise: true,
            isLibraryTab: false
        ), "The Mine tab should contain only exercises")
    }

    func testEveryExerciseStudioMuscleGroupUsesSharedDistinctIcon() {
        let groups = ExerciseMuscleGroup.allCases
        let symbols = groups.map(\.iconName)
        XCTAssertEqual(Set(symbols).count, groups.count)
        for group in groups {
            XCTAssertEqual(
                ATHLTHExerciseMuscleFilterPresentation.icon(for: group.rawValue),
                group.iconName
            )
        }
        XCTAssertEqual(
            ATHLTHExerciseMuscleFilterPresentation.icon(for: "Forearms"),
            "figure.climbing"
        )
        XCTAssertFalse(symbols.contains("hand.raised.fingers.spread"))
    }

    func testExerciseVisibilityNeverMigratesPreviousSharingToPublic() {
        XCTAssertEqual(ATHLTHExerciseVisibility.allCases.map(\.rawValue),
                       ["private", "friends", "public"])
        XCTAssertFalse(ATHLTHExerciseVisibility.privateOnly.shareable)
        XCTAssertTrue(ATHLTHExerciseVisibility.friends.shareable)
        XCTAssertTrue(ATHLTHExerciseVisibility.publicListing.shareable)
        let owner = UUID()
        var legacy = Exercise(
            id: UUID(), origin: .custom, ownerID: owner,
            name: "My Row", instructions: [],
            primaryMuscles: ["Back"], secondaryMuscles: [],
            equipment: [], imageURL: nil,
            isVisibleOutsideOwnerLibrary: true
        )
        XCTAssertEqual(legacy.resolvedVisibility, .friends)
        legacy.visibility = .publicListing
        XCTAssertEqual(legacy.resolvedVisibility, .publicListing)
        legacy.visibility = .privateOnly
        legacy.isVisibleOutsideOwnerLibrary = false
        XCTAssertEqual(legacy.resolvedVisibility, .privateOnly)
    }

}
