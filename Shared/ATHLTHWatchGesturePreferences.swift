import Foundation

/// The Watch pinch (double tap). Missing values stay on, which is how the
/// gesture already behaves.
enum ATHLTHWatchGesturePreferences {
    static let enabledKey = "athlth.watch.gesture.pinch.enabled.v1"
    static let runningKey = "athlth.watch.gesture.pinch.running.v1"
    static let strengthKey = "athlth.watch.gesture.pinch.strength.v1"

    static func allowsRunning(_ defaults: UserDefaults = .standard) -> Bool {
        isOn(enabledKey, defaults) && isOn(runningKey, defaults)
    }

    static func allowsStrength(_ defaults: UserDefaults = .standard) -> Bool {
        isOn(enabledKey, defaults) && isOn(strengthKey, defaults)
    }

    private static func isOn(_ key: String, _ defaults: UserDefaults) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }
}
