import Foundation

/// An automatically indexed, reusable snapshot of a saved workout's Main
/// phase. It is independent of the scheduled session and is never recorded as
/// an exercise, so moving/reusing it cannot change the original workout.
struct ATHLTHWorkoutMainSection: Codable, Identifiable {
    let id: UUID
    let sourceWorkoutID: UUID
    var title: String
    var kind: WorkoutKind
    var blocks: [WorkoutTemplateBlock]
    var savedAt: Date
    // Missing on legacy automatic snapshots; only an explicit user action opts in.
    var explicitlySavedAsExercise: Bool? = nil
    var originCompoundExerciseID: String? = nil
    var studioMetadata: ExerciseSnapshot? = nil

    /// The running picker must remain running-only, while the shared library
    /// can also index strength, cycling, mobility and hybrid main sections.
    var isRunningOnly: Bool {
        blocks.contains { $0.kind == .run && !$0.isActiveRecovery && $0.cardioActivity != .walking } &&
        blocks.allSatisfy {
            ($0.kind == .run && ($0.cardioActivity != .walking || $0.isActiveRecovery)) ||
            $0.kind == .rest
        }
    }

    func blocksForReuse(in phase: WorkoutPhaseKind = .main) -> [WorkoutTemplateBlock] {
        var remappedGroups: [UUID: UUID] = [:]
        return blocks.enumerated().map { index, original in
            var block = original
            block.phase = phase
            block.editorDragID = UUID()
            if let previousGroup = original.groupID {
                if remappedGroups[previousGroup] == nil {
                    remappedGroups[previousGroup] = UUID()
                }
                block.groupID = remappedGroups[previousGroup]
            }
            return ATHLTHWorkoutPhasePlacement.renumbered(block, sequence: index + 1)
        }
    }
}

/// This is a shared save-time policy, not a "Save main set" action inside
/// any specific workout editor. Only committed sessions are captured.
@MainActor
enum ATHLTHWorkoutMainSectionLibrary {
    private static let storageName = "workoutMainSections.v1"

    static func load(userID: UUID) -> [ATHLTHWorkoutMainSection] {
        (AccountLocalStorage.read(
            [ATHLTHWorkoutMainSection].self,
            name: storageName,
            userID: userID
        ) ?? []).sorted { $0.savedAt > $1.savedAt }
    }

    static func explicitExercises(userID: UUID) -> [ATHLTHWorkoutMainSection] {
        load(userID: userID).filter { $0.explicitlySavedAsExercise == true }
    }

    /// Saving a public exercise makes an independent private copy, not a
    /// workout template and not a modification of a scheduled session.
    @discardableResult
    static func saveExerciseCopy(_ exercise: ATHLTHCompoundExercise, userID: UUID) -> Bool {
        guard !exercise.isPersonal, exercise.blocks.contains(where: {
            $0.kind == .run && !$0.isActiveRecovery
        }), !exercise.blocks.contains(where: { $0.kind == .exercise }) else { return false }
        var saved = load(userID: userID)
        if saved.contains(where: {
            $0.explicitlySavedAsExercise == true && $0.originCompoundExerciseID == exercise.id
        }) { return true }
        let id = UUID()
        saved.append(ATHLTHWorkoutMainSection(
            id: id, sourceWorkoutID: id, title: exercise.title,
            kind: exercise.blocks.contains(where: {
                $0.kind == .run && !$0.isActiveRecovery && $0.cardioActivity != .walking
            }) ? .running : .walking,
            blocks: exercise.blocks, savedAt: Date(),
            explicitlySavedAsExercise: true, originCompoundExerciseID: exercise.id
        ))
        AccountLocalStorage.write(saved, name: storageName, userID: userID)
        ATHLTHTrainingDataChangeSignal.post(userID: userID)
        return true
    }

    /// Explicitly save a changed recipe as a separate account-owned exercise.
    /// Neither a public original nor another personal exercise is overwritten.
    @discardableResult
    static func saveEditedExerciseCopy(
        _ exercise: ATHLTHCompoundExercise, blocks: [WorkoutTemplateBlock], userID: UUID
    ) -> Bool {
        guard blocks.contains(where: { $0.kind == .run && !$0.isActiveRecovery }),
              blocks.allSatisfy({ $0.kind == .run || $0.kind == .rest }) else { return false }
        let id = UUID()
        var saved = load(userID: userID)
        saved.append(ATHLTHWorkoutMainSection(
            id: id, sourceWorkoutID: id,
            title: exercise.title + ATHLTHLocalization.choose(english: " · Custom", norwegian: " · Tilpasset"),
            kind: blocks.contains(where: { $0.kind == .run && !$0.isActiveRecovery && $0.cardioActivity != .walking }) ? .running : .walking,
            blocks: blocks, savedAt: Date(),
            explicitlySavedAsExercise: true, originCompoundExerciseID: exercise.id
        ))
        AccountLocalStorage.write(saved, name: storageName, userID: userID)
        ATHLTHTrainingDataChangeSignal.post(userID: userID)
        return true
    }

    @discardableResult
    static func saveCreatedInterval(metadata: ExerciseSnapshot, blocks: [WorkoutTemplateBlock], userID: UUID) -> Bool {
        guard let id = metadata.libraryExerciseID,
              let activity = metadata.activityCategory,
              activity == .running || activity == .walking,
              !metadata.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let group = blocks.first?.groupID,
              blocks.allSatisfy({ $0.groupID == group && $0.groupKind == .intervals &&
                  ($0.kind == .run || $0.kind == .rest) }),
              ATHLTHIntervalRecipeEditing.summary(for: group, in: blocks) != nil
        else { return false }
        var saved = load(userID: userID)
        guard !saved.contains(where: { $0.id == id }) else { return false }
        let normalized = blocks.enumerated().map { index, original in
            var block = original
            block.phase = original.isRestOrActiveRecovery ? .recovery : .main
            block.sequence = index + 1
            return block
        }
        saved.append(ATHLTHWorkoutMainSection(
            id: id, sourceWorkoutID: id, title: metadata.name,
            kind: activity == .walking ? .walking : .running,
            blocks: normalized, savedAt: Date(),
            explicitlySavedAsExercise: true, studioMetadata: metadata))
        AccountLocalStorage.write(saved, name: storageName, userID: userID)
        ATHLTHTrainingDataChangeSignal.post(userID: userID)
        return true
    }

    /// Intervals that came from the account, changed or made on another phone.
    static func storeAccountCopies(_ sections: [ATHLTHWorkoutMainSection], userID: UUID) {
        let ids = Set(sections.map(\.id))
        let kept = load(userID: userID).filter { !ids.contains($0.id) }
        AccountLocalStorage.write(kept + sections, name: storageName, userID: userID)
        ATHLTHTrainingDataChangeSignal.post(userID: userID)
    }

    static func removeExplicitExercise(_ id: UUID, userID: UUID) {
        let saved = load(userID: userID)
        let remaining = saved.filter { !($0.id == id && $0.explicitlySavedAsExercise == true) }
        guard remaining.count != saved.count else { return }
        ATHLTHAccountLibraryDeletions.record(.interval, id, userID: userID)
        AccountLocalStorage.write(remaining, name: storageName, userID: userID)
        ATHLTHTrainingDataChangeSignal.post(userID: userID)
    }

    @discardableResult
    static func capture(_ workout: PlannedSession, userID: UUID) -> Bool {
        captureAll([workout], userID: userID) > 0
    }

    /// Capture a complete plan in one storage transaction. No writes are made
    /// for unchanged sessions, keeping long training plans fast to save.
    @discardableResult
    static func captureAll(_ workouts: [PlannedSession], userID: UUID) -> Int {
        var saved = load(userID: userID)
        var lookup: [UUID: Int] = [:]
        for (index, item) in saved.enumerated() where item.explicitlySavedAsExercise != true && lookup[item.sourceWorkoutID] == nil {
            lookup[item.sourceWorkoutID] = index
        }
        var changed = false
        var captured = 0

        for workout in workouts {
            // Presentation keeps recovery rows with the preceding active
            // main phase, even when historic data tags them as .recovery.
            let main = ATHLTHWorkoutTimelinePresentation.sections(
                for: ATHLTHUnifiedWorkout.editorBlocks(from: workout)
            ).filter { $0.phase == .main }.flatMap(\.blocks)
            guard !main.isEmpty else { continue }

            let copied = main.enumerated().map { index, original in
                var block = original
                block.phase = .main
                return ATHLTHWorkoutPhasePlacement.renumbered(
                    block, sequence: index + 1
                )
            }
            let trimmed = workout.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = trimmed.isEmpty ? workout.kind.title : trimmed

            if let index = lookup[workout.id] {
                if saved[index].title != title ||
                   saved[index].kind != workout.kind ||
                   saved[index].blocks != copied {
                    saved[index].title = title
                    saved[index].kind = workout.kind
                    saved[index].blocks = copied
                    saved[index].savedAt = Date()
                    changed = true
                }
            } else {
                saved.append(ATHLTHWorkoutMainSection(
                    id: UUID(),
                    sourceWorkoutID: workout.id,
                    title: title,
                    kind: workout.kind,
                    blocks: copied,
                    savedAt: Date()
                ))
                lookup[workout.id] = saved.count - 1
                changed = true
            }
            captured += 1
        }

        if changed {
            AccountLocalStorage.write(saved, name: storageName, userID: userID)
        }
        return captured
    }

    static func delete(_ id: UUID, userID: UUID) {
        let remaining = load(userID: userID).filter { $0.id != id }
        ATHLTHAccountLibraryDeletions.record(.interval, id, userID: userID)
        AccountLocalStorage.write(remaining, name: storageName, userID: userID)
    }
}
