import Foundation

/// A local routing shortcut for explicit Coach route requests. A chat prompt
/// never becomes geometry: route generation still requires user approval and
/// Apple Maps pedestrian directions.
enum ATHLTHCoachRouteIntent {
    static func isRequest(_ message: String) -> Bool {
        let lower = message.lowercased()
        let routeWord = ["rute", "løype", "løperute", "running route", "route"]
            .contains { lower.contains($0) }
        let action = ["lag ", "finn ", "planlegg ", "generer ", "foreslå ",
                      "kan du lage ", "can you create ", "create ", "find ", "suggest "]
            .contains { lower.contains($0) }
        let excluded = ["sykkelrute", "bike route", "driving route", "bilrute"]
            .contains { lower.contains($0) }
        return routeWord && action && !excluded
    }

    static func initialBrief(from message: String, preserving existing: ATHLTHCoachRouteBrief = ATHLTHCoachRouteBrief()) -> ATHLTHCoachRouteBrief {
        var brief = existing
        let lower = message.lowercased()
        if lower.contains("gåtur") || lower.contains("gå ") || lower.contains("walking") || lower.contains("walk ") {
            brief.selectActivity(.walking)
        } else if lower.contains("løpetur") || lower.contains("løpe ") || lower.contains("running") {
            brief.selectActivity(.running)
        }
        let distance = number(in: lower, pattern: #"(?<![/\d:])\d+(?:[,.]\d+)?\s*km\b"#)
        let time = number(in: lower, pattern: #"\d+\s*(?:minutter|min|minutes)"#)
        if let range = explicitDistanceRange(in: lower) {
            brief.useDistance = true
            brief.distanceKilometers = range.lowerBound
            brief.maximumDistanceKilometers = range.upperBound
        } else if let distance, (0.8...30).contains(distance) {
            brief.useDistance = true
            brief.distanceKilometers = distance
            brief.maximumDistanceKilometers = nil
        } else if time != nil {
            brief.useDistance = false
        }
        if let time, (15...180).contains(time) {
            brief.useDuration = true
            brief.durationMinutes = Int(time.rounded())
        }

        if lower.contains("mer sti") || lower.contains("mindre asfalt") || lower.contains("more trail") {
            brief.surface = .path
        } else if lower.contains("fjell") || lower.contains("mountain") {
            brief.surface = .mountain
        } else if lower.contains("grus") || lower.contains("gravel") {
            brief.surface = .gravel
        } else if lower.contains("asfalt") || lower.contains("asphalt") {
            brief.surface = .asphalt
        } else if lower.contains("sti") || lower.contains("trail") {
            brief.surface = .path
        }
        if lower.contains("bort fra sentrum") || lower.contains("roligere") || lower.contains("away from city") {
            brief.setting = .quietNature
            brief.avoidBusyRoads = true
        } else if lower.contains("sentrum") || lower.contains("city centre") {
            brief.setting = .central
        } else if lower.contains("natur") || lower.contains("nature") {
            brief.setting = .quietNature
        } else if lower.contains("nær vei") || lower.contains("near roads") {
            brief.setting = .streets
        }
        if lower.contains("i nærheten") || lower.contains("nærområde") ||
            lower.contains("nearby") || lower.contains("bort fra der jeg er") || lower.contains("bort fra her jeg er") {
            brief.startMode = .nearby
        } else if lower.contains("der jeg er") || lower.contains("start her") || lower.contains("my location") {
            brief.startMode = .current
        }
        if lower.contains("tur-retur") || lower.contains("samme vei tilbake") ||
            lower.contains("out and back") || lower.contains("a-b-a") ||
            lower.contains("a–b–a") {
            brief.routeShape = .outAndBack
        } else if lower.contains("rundløype") || lower.contains("rundtur") ||
                    lower.contains("loop") || lower.contains("tilbake til start") ||
                    lower.contains("der jeg startet") || lower.contains("return to start") {
            brief.routeShape = .loop
        } else if lower.contains("én vei") || lower.contains("en vei") ||
                    lower.contains("a-b") || lower.contains("a–b") ||
                    lower.contains("one way") {
            brief.routeShape = .oneWay
        }
        let environments = ATHLTHCoachRouteBrief.Surrounding.allCases.filter { choice in
            choice != .city && choice.terms.contains { lower.contains($0) }
        }
        if !environments.isEmpty { brief.surroundings = Set(environments) }
        if lower.contains("litt lengre") || lower.contains("slightly longer") {
            if brief.useDistance {
                if let upper = brief.maximumDistanceKilometers {
                    brief.maximumDistanceKilometers = min(30, upper + 1)
                    if brief.distanceKilometers > 0 { brief.distanceKilometers = min(30, brief.distanceKilometers + 1) }
                } else { brief.distanceKilometers = min(30, brief.distanceKilometers + 1) }
            } else { brief.durationMinutes = min(180, brief.durationMinutes + 10) }
        }
        if lower.contains("kupert") || lower.contains("motbakke") || lower.contains("hilly") {
            brief.elevation = .hilly
        } else if lower.contains("flat") || lower.contains("færre høydemeter") || lower.contains("mindre stigning") {
            brief.preferLessClimbing = true
        }
        return brief
    }

    /// Recognize both endpoints before the single-distance rule, including
    /// Norwegian ranges, decimal commas and en/em dashes.
    static func explicitDistanceRange(in input: String) -> ClosedRange<Double>? {
        let pattern = #"(?<![\d:])([0-9]+(?:[,.][0-9]+)?)\s*(?:km\s*)?(?:[-–—]|til|to|og|and)\s*([0-9]+(?:[,.][0-9]+)?)\s*km\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: input, range: NSRange(input.startIndex..., in: input)),
              let first = Range(match.range(at: 1), in: input),
              let last = Range(match.range(at: 2), in: input),
              let a = Double(input[first].replacingOccurrences(of: ",", with: ".")),
              let b = Double(input[last].replacingOccurrences(of: ",", with: ".")),
              (0.8...30).contains(a), (0.8...30).contains(b), a <= b else { return nil }
        return a...b
    }

    private static func number(in value: String, pattern: String) -> Double? {
        guard let match = value.range(of: pattern, options: .regularExpression)
        else { return nil }
        let captured = value[match].prefix {
            $0.isNumber || $0 == "." || $0 == ","
        }
        return Double(captured.replacingOccurrences(of: ",", with: "."))
    }
}
