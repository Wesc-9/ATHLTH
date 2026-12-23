#if os(watchOS)
import AppIntents
import Foundation

@available(watchOS 26.0, *)
enum ATHLTHWatchNavigationTarget: String, AppEnum {
    case today, dailyForm, sent, ghost, favorites

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "ATHLTH" }
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
        [.today: "Today's workout", .dailyForm: "Daily form", .sent: "Sent to Watch",
         .ghost: "Ghost Race", .favorites: "Favorite workouts"]
    }
}

/// Included in the Watch app and widget target. Navigation is handled by
/// the foreground SwiftUI root, never by the widget extension recorder.
/// English keys; Norwegian lives in both targets' string catalogs.
@available(watchOS 26.0, *)
struct ATHLTHWatchNavigationIntent: AppIntent {
    static var title: LocalizedStringResource { "Open ATHLTH" }
    static var openAppWhenRun: Bool { true }
    @Parameter(title: "View") var target: ATHLTHWatchNavigationTarget

    @MainActor
    func perform() async throws -> some IntentResult {
        if let defaults = UserDefaults(suiteName: ATHLTHWatchFaceFormSnapshot.suite) {
            defaults.set(["target": target.rawValue, "date": Date().timeIntervalSince1970],
                         forKey: "athlth.watch.navigation.pending.v1")
            // Wake an already visible Watch home, including repeated identical targets.
            defaults.set(UUID().uuidString, forKey: "athlth.watch.navigation.signal.v1")
        }
        return .result()
    }

    init() { target = .today }
    init(target: ATHLTHWatchNavigationTarget) { self.target = target }
}
#endif
