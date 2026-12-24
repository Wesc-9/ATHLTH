import Foundation

/// Automatic post titles are saved once and read by people in both languages,
/// so they are written again in the reader's language. Own names are kept.
enum ATHLTHFeedPostTitle {
    static func text(for activity: SocialActivityRecord) -> String {
        text(kind: activity.kind, title: activity.title, metadata: activity.metadata)
    }

    static func text(kind: String, title: String, metadata: [String: String]?) -> String {
        switch kind {
        case "workout": return ATHLTHFeedWorkoutNaming.title(title, metadata: metadata)
        case "personal_record": return record(metadata) ?? title
        case "trophy": return trophy(title, id: metadata?["trophy_id"])
        default: return title
        }
    }

    private static func record(_ metadata: [String: String]?) -> String? {
        if let kind = metadata?["record_kind"].flatMap(HealthPersonalRecordKind.init(rawValue:)) {
            return ATHLTHLocalization.choose(english: "New record: \(kind.title)", norwegian: "Ny rekord: \(kind.title)")
        }
        guard let reps = metadata?["reps"], let exercise = metadata?["exercise"], !exercise.isEmpty else { return nil }
        return reps == "1"
            ? ATHLTHLocalization.choose(english: "New 1-rep record · \(exercise)", norwegian: "Ny rekord på 1 repetisjon · \(exercise)")
            : ATHLTHLocalization.choose(english: "New \(reps)-rep record · \(exercise)", norwegian: "Ny rekord på \(reps) repetisjoner · \(exercise)")
    }

    private static func trophy(_ title: String, id: String?) -> String {
        let prefix = "Unlocked "
        let saved = title.hasPrefix(prefix) ? String(title.dropFirst(prefix.count)) : title
        let name = TrophyCatalog.allSeries.first { $0.id == id }?.title ?? saved
        return ATHLTHLocalization.choose(english: "Unlocked \(name)", norwegian: "Låste opp \(name)")
    }
}
