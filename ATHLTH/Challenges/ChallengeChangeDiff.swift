import CoreFoundation
import Foundation

/// Stable, privacy-safe descriptions of every proposed change. The complete
/// snapshots are retained separately so reviewers never approve hidden edits.
enum ChallengeChangeDiff {
    struct Row: Identifiable {
        let id: String
        let title: String
        let oldValue: String
        let newValue: String
    }

    static func rows(_ proposal: ChallengeChangeProposal) -> [Row] {
        let old = proposal.original
        let new = proposal.proposed
        var rows: [Row] = []

        func append(_ id: String, _ title: String, _ before: String, _ after: String) {
            guard before != after else { return }
            rows.append(Row(id: id, title: title, oldValue: before, newValue: after))
        }

        append("title", ATHLTHLocalization.choose(english: "Workout name", norwegian: "Øktnavn"), old.title, new.title)
        append("sport", ATHLTHLocalization.choose(english: "Workout type", norwegian: "Treningstype"), old.sport.title, new.sport.title)

        let before = properties(old.rules)
        let after = properties(new.rules)
        let keys = Set(before.keys).union(after.keys).sorted()
        let labels = Self.labels
        for key in keys {
            let a = before[key]
            let b = after[key]
            guard fingerprint(a) != fingerprint(b) else { continue }
            let title = labels[key] ?? readable(key)
            append(key, title, value(a, key: key), value(b, key: key))
        }

        let oldPeople = old.participants
            .filter { $0.state != .creator }
            .map { "\($0.displayName) (\($0.state.rawValue))" }
            .sorted().joined(separator: ", ")
        let newPeople = new.participants
            .filter { $0.state != .creator }
            .map { "\($0.displayName) (\($0.state.rawValue))" }
            .sorted().joined(separator: ", ")
        append("participants", ATHLTHLocalization.choose(english: "Participants", norwegian: "Deltakere"), oldPeople, newPeople)
        return rows
    }

    private static var labels: [String: String] { [
        "scoring": ATHLTHLocalization.choose(english: "Competition type", norwegian: "Konkurransetype"),
        "verificationPolicy": ATHLTHLocalization.choose(english: "Result control", norwegian: "Resultatkontroll"),
        "targetDistanceMeters": ATHLTHLocalization.choose(english: "Target distance", norwegian: "Måldistanse"),
        "targetDurationSeconds": ATHLTHLocalization.choose(english: "Target time", norwegian: "Måltid"),
        "timeBasis": ATHLTHLocalization.choose(english: "Time basis", norwegian: "Tidsberegning"),
        "route": ATHLTHLocalization.choose(english: "Route", norwegian: "Rute"),
        "gpsRequired": ATHLTHLocalization.choose(english: "GPS requirement", norwegian: "GPS-krav"),
        "minimumRouteMatchPercent": ATHLTHLocalization.choose(english: "Route match", norwegian: "Rutematch"),
        "distanceTolerancePercent": ATHLTHLocalization.choose(english: "Distance deviation", norwegian: "Distanseavvik"),
        "startFinishToleranceMeters": ATHLTHLocalization.choose(english: "Start and finish tolerance", norwegian: "Start- og sluttoleranse"),
        "routeDirection": ATHLTHLocalization.choose(english: "Route direction", norwegian: "Ruteretning"),
        "attemptPolicy": ATHLTHLocalization.choose(english: "Attempt rules", norwegian: "Forsøksregler"),
        "maximumAttempts": ATHLTHLocalization.choose(english: "Max number of attempts", norwegian: "Maks antall forsøk"),
        "allowTreadmill": ATHLTHLocalization.choose(english: "Treadmill", norwegian: "Tredemølle"),
        "allowTargetGhost": ATHLTHLocalization.choose(english: "Ghost target", norwegian: "Ghost-mål"),
        "allowLiveGhost": "Live Ghost",
        "exerciseName": ATHLTHLocalization.choose(english: "Exercise", norwegian: "Øvelse"),
        "fixedWeightKilograms": ATHLTHLocalization.choose(english: "Weight", norwegian: "Vekt"),
        "heartRateZone": ATHLTHLocalization.choose(english: "Heart rate zone", norwegian: "Pulssone"),
        "heartRateAggregation": ATHLTHLocalization.choose(english: "Heart rate measurement", norwegian: "Pulsmåling"),
        "summary": ATHLTHLocalization.choose(english: "Description", norwegian: "Beskrivelse"),
        "coverArtworkName": ATHLTHLocalization.choose(english: "Cover image", norwegian: "Forsidebilde"),
        "coverImageURL": ATHLTHLocalization.choose(english: "Custom image", norwegian: "Eget bilde"),
        "headToHeadMetricRaw": ATHLTHLocalization.choose(english: "Duel target", norwegian: "Duellmål"),
        "startsAt": ATHLTHLocalization.choose(english: "Start time", norwegian: "Starttid"),
        "endsAt": ATHLTHLocalization.choose(english: "End time", norwegian: "Sluttid"),
        "allowMultipleAttempts": ATHLTHLocalization.choose(english: "Multiple attempts", norwegian: "Flere forsøk"),
        "lockRulesAtStart": ATHLTHLocalization.choose(english: "Rule lock", norwegian: "Regellås"),
        "meetup": ATHLTHLocalization.choose(english: "Meeting point", norwegian: "Møtepunkt")
    ] }

    private static func properties(_ rules: ATHLTHChallengeRules) -> [String: Any] {
        guard let data = try? JSONEncoder().encode(rules),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return dict
    }

    private static func fingerprint(_ value: Any?) -> String {
        guard let value else { return "<nil>" }
        guard let data = try? JSONSerialization.data(
            withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys]
        ) else { return String(describing: value) }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func value(_ raw: Any?, key: String) -> String {
        guard let raw else { return "–" }
        if let value = raw as? String {
            if (key == "startsAt" || key == "endsAt"),
               let date = ISO8601DateFormatter().date(from: value) {
                return date.formatted(date: .abbreviated, time: .shortened)
            }
            return String(value.prefix(80))
        }
        if let number = raw as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue ? ATHLTHLocalization.choose(english: "Yes", norwegian: "Ja") : ATHLTHLocalization.choose(english: "No", norwegian: "Nei")
            }
            return number.stringValue
        }
        if let object = raw as? [String: Any] {
            if key == "route" { return (object["title"] as? String) ?? ATHLTHLocalization.choose(english: "Route selected", norwegian: "Rute valgt") }
            if key == "meetup" {
                return (object["placeName"] as? String) ?? ATHLTHLocalization.choose(english: "Meeting point selected", norwegian: "Møtepunkt valgt")
            }
            return ATHLTHLocalization.choose(english: "Changed", norwegian: "Endret")
        }
        return ATHLTHLocalization.choose(english: "Changed", norwegian: "Endret")
    }

    private static func readable(_ key: String) -> String {
        key.replacingOccurrences(of: "([a-z])([A-Z])",
                                 with: "$1 $2",
                                 options: .regularExpression)
            .capitalized
    }
}
