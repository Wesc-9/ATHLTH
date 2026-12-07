import Foundation

/// Only explicit, non-health training form choices. No messages, free text,
/// health measurements, identity, injury information or dates are retained.
struct ATHLTHCoachPreferences: Codable, Equatable {
    var planMuscleFocus: Set<ATHLTHCoachChatPlanIntake.MuscleFocus>?
    var planGoal: ATHLTHCoachChatPlanIntake.Goal?
    var workoutFocus: ATHLTHCoachChatWorkoutIntake.Focus?
    var place: ATHLTHCoachChatPlanIntake.Place?
    var experience: ATHLTHCoachChatPlanIntake.Experience?
    var weeks: Int?
    var sessionsPerWeek: Int?
    var minutes: Int?
    // Optional fields preserve older profiles. Only explicit athlete choices.
    var excludedExerciseIDs: Set<UUID>? = nil
    var workoutMethod: ATHLTHCoachChatWorkoutIntake.Method? = nil
    var strengthGoal: String? = nil
    var enduranceGoal: String? = nil

    static func canonicalExerciseID(_ id: UUID) -> UUID {
        ATHLTHExerciseReferenceResolver.canonicalReviewedID(id)
    }

    var excludedIDs: Set<UUID> {
        Set((excludedExerciseIDs ?? []).map { Self.canonicalExerciseID($0) })
    }

    mutating func setExcluded(_ excluded: Bool, id: UUID) {
        var ids = excludedIDs
        let canonical = Self.canonicalExerciseID(id)
        if excluded { ids.insert(canonical) } else { ids.remove(canonical) }
        excludedExerciseIDs = ids.isEmpty ? nil : ids
    }

    static func excludedIDs(for userID: UUID) -> Set<UUID> {
        ATHLTHTrainingProfile.load(userID: userID).coachPreferences?.excludedIDs ?? []
    }

    static func setExcluded(_ excluded: Bool, id: UUID, userID: UUID) {
        var profile = ATHLTHTrainingProfile.load(userID: userID)
        var preferences = profile.coachPreferences ?? Self()
        preferences.setExcluded(excluded, id: id)
        profile.coachPreferences = preferences
        profile.updatedAt = Date()
        profile.save(userID: userID)
    }

    mutating func remember(_ intake: ATHLTHCoachChatPlanIntake) {
        planGoal = intake.goal
        planMuscleFocus = intake.activeMuscleFocus.isEmpty ? nil : Set(intake.activeMuscleFocus)
        place = intake.place
        experience = intake.experience
        weeks = intake.weeks
        sessionsPerWeek = intake.sessionsPerWeek
    }

    mutating func remember(_ intake: ATHLTHCoachChatWorkoutIntake) {
        workoutFocus = intake.focus
        place = intake.place
        experience = intake.experience
        minutes = intake.minutes
        workoutMethod = intake.method
        strengthGoal = intake.strengthGoal
        enduranceGoal = intake.enduranceGoal
    }

    var description: String {
        var parts = [planGoal?.title, workoutFocus?.title, place?.title, experience?.title].compactMap { $0 }
        if let planMuscleFocus, !planMuscleFocus.isEmpty {
            parts.append(ATHLTHCoachChatPlanIntake.MuscleFocus.allCases.filter { planMuscleFocus.contains($0) }.map(\.title).joined(separator: ", "))
        }
        if let weeks { parts.append("\(weeks) " + ATHLTHLocalization.choose(english: "weeks", norwegian: "uker")) }
        if let sessionsPerWeek { parts.append("\(sessionsPerWeek) " + ATHLTHLocalization.choose(english: "workouts/week", norwegian: "økter/uke")) }
        if let minutes { parts.append("\(minutes) min") }
        return parts.joined(separator: " · ")
    }
}
