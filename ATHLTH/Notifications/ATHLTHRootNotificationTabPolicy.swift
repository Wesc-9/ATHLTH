import Foundation

/// Generic tab routing; notification deep links and account-specific actions
/// are handled before this fallback, in the root presentation layer.
enum ATHLTHRootNotificationTabPolicy {
    enum Destination: Equatable {
        case home, community
    }

    static func destination(for rawKind: String?) -> Destination? {
        guard let kind = rawKind?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(), !kind.isEmpty else { return nil }
        let communityKinds = [
            "message", "friend", "challenge", "reaction",
            "workout", "event"
        ]
        return communityKinds.contains(where: kind.contains) ? .community : .home
    }
}
