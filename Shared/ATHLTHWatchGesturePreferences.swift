import Foundation

/// The Watch pinch (double tap). It stays off until someone turns it on.
enum ATHLTHWatchGesturePreferences {
    static let enabledKey = "athlth.watch.gesture.pinch.enabled.v1"
    static let runningKey = "athlth.watch.gesture.pinch.running.v1"
    static let strengthKey = "athlth.watch.gesture.pinch.strength.v1"

    static func allowsRunning(_ defaults: UserDefaults = .standard) -> Bool {
        isOn(enabledKey, defaults, fallback: false) && isOn(runningKey, defaults, fallback: true)
    }

    static func allowsStrength(_ defaults: UserDefaults = .standard) -> Bool {
        isOn(enabledKey, defaults, fallback: false) && isOn(strengthKey, defaults, fallback: true)
    }

    private static func isOn(_ key: String, _ defaults: UserDefaults, fallback: Bool) -> Bool {
        defaults.object(forKey: key) as? Bool ?? fallback
    }
}
