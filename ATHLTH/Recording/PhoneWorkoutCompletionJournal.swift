import Foundation

/// Keep the most recent completion durable until the next completion replaces it.
/// If the process ends before UserDefaults flushes, recovery merges this record
/// before deciding whether an old active checkpoint should be offered again.
enum PhoneWorkoutCompletionJournal {
    private static func url(userID: UUID) throws -> URL {
        let directory = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        ).appendingPathComponent("ATHLTH/CompletionJournal", isDirectory: true)
        return directory.appendingPathComponent(userID.uuidString.lowercased() + ".json")
    }

    private static func isValidCompletion(_ workout: PhoneWorkout) -> Bool {
        guard let endedAt = workout.end else { return false }
        return workout.start.timeIntervalSinceReferenceDate.isFinite &&
            endedAt.timeIntervalSinceReferenceDate.isFinite &&
            endedAt >= workout.start &&
            workout.distanceMeters.isFinite && workout.distanceMeters >= 0 &&
            workout.accumulatedSeconds.isFinite && workout.accumulatedSeconds >= 0
    }

    static func save(_ workout: PhoneWorkout, userID: UUID) throws {
        guard isValidCompletion(workout), let endedAt = workout.end else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        // Late completion callbacks must not replace a newer durable receipt.
        if let previous = read(userID: userID),
           let previousEnd = previous.end,
           (previousEnd > endedAt ||
            (previousEnd == endedAt && previous.id != workout.id)) { return }
        let data = try JSONEncoder().encode(workout)
        let target = try url(userID: userID)
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func read(userID: UUID) -> PhoneWorkout? {
        guard let target = try? url(userID: userID),
              let data = try? Data(contentsOf: target),
              let workout = try? JSONDecoder().decode(PhoneWorkout.self, from: data),
              isValidCompletion(workout) else { return nil }
        return workout
    }

    /// A failed history transaction can leave a valid completion for a still-active workout.
    /// Never let discarding that workout erase another session's recovery record.
    static func removeIfMatching(workoutID: UUID, userID: UUID) throws {
        let target = try url(userID: userID)
        do {
            let data = try Data(contentsOf: target)
            let receipt = try JSONDecoder().decode(PhoneWorkout.self, from: data)
            guard receipt.id == workoutID else { return }
            try FileManager.default.removeItem(at: target)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return
        }
    }

    static func remove(userID: UUID) {
        if let target = try? url(userID: userID) { try? FileManager.default.removeItem(at: target) }
    }
}
