import Foundation

/// Make the library's Running cardio exercise use the exact same run step
/// editor and execution model as 'Add running exercise'. This also upgrades
/// an older Running row when the athlete explicitly opens it for editing.
enum ATHLTHRunningLibraryExerciseAdapter {
    enum Activity: Equatable {
        case running, walking, treadmill
    }

    static func activity(named name: String) -> Activity? {
        let normalized = ATHLTHExerciseReferenceResolver.key(name)
        if ["treadmill", "treadmill running", "treadmill run",
            "running on a treadmill", "running treadmill",
            "loping pa tredemolle", "lop pa tredemolle", "tredemolle"].contains(normalized) {
            return .treadmill
        }
        if ["running", "run", "loping", "lop", "jogging", "jogg"].contains(normalized) {
            return .running
        }
        if ["walking", "walk", "ga", "gange", "gaing", "fri gaing"].contains(normalized) {
            return .walking
        }
        return nil
    }

    static func adapt(_ source: WorkoutTemplateBlock) -> WorkoutTemplateBlock {
        guard source.kind == .exercise, source.groupID == nil,
              let activity = activity(named: source.title) else { return source }
        let isTreadmill = activity == .treadmill

        var block = source
        block.kind = .run
        block.cardioActivity = activity == .walking ? .walking : .running
        block.title = isTreadmill
            ? ATHLTHLocalization.choose(
                english: "Treadmill running", norwegian: "Løping på tredemølle"
            )
            : activity == .walking
                ? ATHLTHLocalization.choose(english: "Walking", norwegian: "Gå")
                : ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        if isTreadmill {
            block.isIndoor = true
            block.treadmillInclinePercent = block.treadmillInclinePercent ?? 0
            block.targetPaceSecondsPerKilometer =
                block.targetPaceSecondsPerKilometer ?? 360
        }
        block.setCount = nil
        block.restBetweenSetsSeconds = nil
        block.repetitions = nil
        block.targetWeightKilograms = nil
        block.loadNote = nil
        if activity != .walking && block.durationSeconds == nil && block.distanceMeters == nil {
            block.durationSeconds = 600
        }
        // Retain exerciseID, exerciseSlug and shareable exerciseSnapshot:
        // the user's original library selection is not lost.
        return block
    }
}
