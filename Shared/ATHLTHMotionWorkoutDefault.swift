import Foundation

/// ATHLTH Motion can be set up for the account and still stay off in a new
/// workout. Missing means off. One athlete's choice never changes another's.
enum ATHLTHMotionWorkoutDefault {
    static func accountKey(owner: UUID) -> String {
        "athlth.motion.defaultForNewWorkout.v1.\(owner.uuidString)"
    }

    /// What the workout that is about to start, or the one already running, asks.
    static func asksKey(owner: UUID) -> String {
        "athlth.motion.asksThisWorkout.v1.\(owner.uuidString)"
    }

    static func accountDefault(owner: UUID, defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: accountKey(owner: owner)) as? Bool ?? false
    }

    static func setAccountDefault(_ included: Bool, owner: UUID, defaults: UserDefaults = .standard) {
        defaults.set(included, forKey: accountKey(owner: owner))
    }

    /// A saved workout wins. A new one uses the account default, which is off.
    static func resolved(includeMotion: Bool?, owner: UUID, defaults: UserDefaults = .standard) -> Bool {
        includeMotion ?? accountDefault(owner: owner, defaults: defaults)
    }

    static func activate(owner: UUID, includeMotion: Bool?, defaults: UserDefaults = .standard) {
        defaults.set(resolved(includeMotion: includeMotion, owner: owner, defaults: defaults), forKey: asksKey(owner: owner))
    }

    static func asks(owner: UUID, defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: asksKey(owner: owner))
    }

    /// The first time after this build, a missing choice is off. A workout
    /// that already chose does not get overwritten when the app returns.
    @discardableResult
    static func publishDefaultIfUnset(owner: UUID, defaults: UserDefaults = .standard) -> Bool {
        let key = asksKey(owner: owner)
        guard defaults.object(forKey: key) == nil else { return false }
        defaults.set(false, forKey: key)
        return true
    }
}
