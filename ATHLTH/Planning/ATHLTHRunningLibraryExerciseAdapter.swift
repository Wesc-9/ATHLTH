import Foundation

/// Make the library's Running cardio exercise use the exact same run step
/// editor and execution model as 'Add running exercise'. This also upgrades
/// an older Running row when the athlete explicitly opens it for editing.
enum ATHLTHRunningLibraryExerciseAdapter {
    static func adapt(_ source: WorkoutTemplateBlock) -> WorkoutTemplateBlock {
        guard source.kind == .exercise, source.groupID == nil else { return source }
        let normalized = source.title.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let isTreadmill = [
            "treadmill", "treadmill running", "treadmill run",
            "running on a treadmill", "running (treadmill)",
            "løping på tredemølle", "løp på tredemølle", "tredemølle"
        ].contains(normalized)
        let isRunning = [
            "running", "run", "løping", "løp", "jogging", "jogg"
        ].contains(normalized)
        let walkingTreadmill = ["walking on a treadmill", "treadmill walking", "gå på tredemølle", "gåing på tredemølle", "gange på tredemølle"].contains(normalized)
        let isWalking = ["walking", "walk", "gå", "gåing", "gange"].contains(normalized) || walkingTreadmill
        guard isRunning || isTreadmill || isWalking else { return source }

        var block = source
        block.kind = .run
        block.cardioActivity = isWalking ? .walking : .running
        block.title = isWalking ? ATHLTHRunningExercisePreset.freeCardio(walking: true, treadmill: walkingTreadmill).title : isTreadmill
            ? ATHLTHLocalization.choose(
                english: "Treadmill running", norwegian: "Løping på tredemølle"
            )
            : ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        if isTreadmill || walkingTreadmill {
            block.isIndoor = true
            block.treadmillInclinePercent = block.treadmillInclinePercent ?? 0
        }
        block.setCount = nil
        block.restBetweenSetsSeconds = nil
        block.repetitions = nil
        block.targetWeightKilograms = nil
        block.loadNote = nil
        // Retain exerciseID, exerciseSlug and shareable exerciseSnapshot:
        // the user's original library selection is not lost.
        return block
    }
}
