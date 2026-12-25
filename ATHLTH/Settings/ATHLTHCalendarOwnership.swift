import CryptoKit
import Foundation

/// Decides which events the signed-in account may change or remove. The ATHLTH
/// calendar usually lives in iCloud, so a mistake here reaches every device.
enum ATHLTHCalendarOwnership {
    /// Where the events come from. Events are only removed when this phone has
    /// really loaded their source for the account that is signed in.
    enum Source: CaseIterable, Hashable, Sendable {
        case plans, communityEvents, clubEvents, clubChallenges, challenges, tournaments

        init?(key: String) {
            switch key.split(separator: ":", maxSplits: 1).first.map(String.init) ?? "" {
            case "session", "standalone-session": self = .plans
            case "event": self = .communityEvents
            case "group-event": self = .clubEvents
            case "club-challenge": self = .clubChallenges
            case "challenge", "challenge-meetup": self = .challenges
            case "tournament-exercise", "tournament-deadline": self = .tournaments
            default: return nil
            }
        }
    }

    /// Short and not reversible, since calendars can be shared with others.
    static func tag(for userID: UUID) -> String {
        SHA256.hash(data: Data("athlth-calendar:\(userID.uuidString.lowercased())".utf8))
            .prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    static func marker(for tag: String) -> String { "[ATHLTH_OWNER:\(tag)]" }

    static func owner(in notes: String?) -> String? {
        guard let notes, let start = notes.range(of: "[ATHLTH_OWNER:")?.upperBound,
              let end = notes[start...].firstIndex(of: "]") else { return nil }
        return String(notes[start..<end])
    }

    /// Events from before owners were written belong to the account that used
    /// the calendar on this phone then.
    static func belongs(owner: String?, to account: String, claimsUnmarked: Bool) -> Bool {
        owner.map { $0 == account } ?? claimsUnmarked
    }

    /// `writtenHere` are plan workouts this phone has put in the calendar since
    /// sign-in, so a workout deleted without a connection also disappears.
    static func mayRemove(key: String, loaded: Set<Source>, writtenHere: Set<String>) -> Bool {
        guard let source = Source(key: key) else { return false }
        return loaded.contains(source) || (source == .plans && writtenHere.contains(key))
    }
}
