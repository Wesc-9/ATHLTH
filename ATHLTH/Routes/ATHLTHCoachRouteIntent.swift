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

    /// A single unambiguous activity word must be interpreted identically
    /// by the deterministic parser and the model-conflict check.
    private static func explicitActivity(_ text: String) -> ATHLTHCoachRouteBrief.Activity? {
        let walk = text.range(of: #"\b(?:gåtur|gå|gårute|gåløype|walking|walk)\b"#, options: .regularExpression) != nil
        let run = text.range(of: #"\b(?:løpetur|løpe|løperute|løpeløype|løping|running|run)\b"#, options: .regularExpression) != nil
        guard walk != run else { return nil }
        return walk ? .walking : .running
    }

    static func initialBrief(from message: String, preserving existing: ATHLTHCoachRouteBrief = ATHLTHCoachRouteBrief()) -> ATHLTHCoachRouteBrief {
        var brief = existing
        let lower = message.lowercased()
        if let activity = explicitActivity(lower) {
            brief.selectActivity(activity)
            if activity == .running { brief.hikePreference = nil }
        }
        if let radius = explicitRadius(lower) {
            brief.startMode = .nearby
            brief.startRadiusKilometers = radius
        }
        let lengthText = routeLengthText(lower)
        let distance = number(in: lengthText, pattern: #"(?<![/\d:])\d+(?:[,.]\d+)?\s*km\b"#)
        let time = explicitDuration(in: lower)
        if let pace = explicitPace(in: lower) { brief.paceMinutesPerKilometer = pace }
        if let range = explicitDistanceRange(in: lengthText) {
            brief.useDistance = true
            brief.distanceKilometers = range.lowerBound
            brief.maximumDistanceKilometers = range.upperBound
        } else if let distance, (0.8...30).contains(distance) {
            brief.useDistance = true
            let maximumOnly = lengthText.range(of: #"(?:maks(?:imalt)?|opptil|inntil|under|up to|at most|maximum)\s*\d+(?:[,.]\d+)?\s*km"#, options: .regularExpression) != nil
            brief.distanceKilometers = maximumOnly ? 0 : distance
            brief.maximumDistanceKilometers = maximumOnly ? distance : nil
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
        } else if lower.range(of: #"\b(?:sti|stier|stien|trail|trails)\b"#, options: .regularExpression) != nil {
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

    /// Local-model output is an optional patch, never geometry. Unmentioned
    /// fields are retained; each enum and numerical value is validated.
    struct PreferencePatch: Decodable {
        var activity: String?
        var hikePreference: String?
        var distanceFrom: Double?
        var distanceTo: Double?
        var durationMinutes: Int?
        var paceMinutesPerKilometer: Double?
        var useDistance: Bool?
        var useDuration: Bool?
        var surface: String?
        var setting: String?
        var surroundings: [String]?
        var elevation: String?
        var avoidBusyRoads: Bool?
        var routeShape: String?
        var startScope: String?
        var startRadiusKilometers: Double?
        var startQuery: String?
        var preferNewRoutes: Bool?
    }

    struct Interpretation {
        var brief: ATHLTHCoachRouteBrief
        var patch: PreferencePatch?
        var usedAI: Bool
    }

    @MainActor
    static func interpret(_ input: String, preserving existing: ATHLTHCoachRouteBrief) async throws -> Interpretation {
        let local = initialBrief(from: input, preserving: existing)
        guard let patch = try await ATHLTHIntelligenceEngine.localRoutePreferences(input) else {
            return Interpretation(brief: local, patch: nil, usedAI: false)
        }
        return Interpretation(brief: applying(patch, to: local, input: input), patch: patch, usedAI: true)
    }

    static func decodePatch(_ text: String) -> PreferencePatch? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.utf8.count <= 4096, let data = clean.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(PreferencePatch.self, from: data)
    }

    static func applying(_ patch: PreferencePatch, to local: ATHLTHCoachRouteBrief, input: String) -> ATHLTHCoachRouteBrief {
        var result = local
        if let value = patch.activity {
            if value == "hike" {
                result.selectActivity(.walking)
                result.hikePreference = .any
                result.surface = .path
                result.setting = .quietNature
            } else if let activity = ATHLTHCoachRouteBrief.Activity(rawValue: value) {
                result.hikePreference = nil
                result.selectActivity(activity)
            }
        }
        if let value = patch.hikePreference, let preference = ATHLTHCoachRouteBrief.HikePreference(rawValue: value) {
            result.selectActivity(.walking)
            result.hikePreference = preference
        }
        // An explicit range or exact number from the athlete takes priority
        // over the language model's interpretation of the same text.
        let lengthText = routeLengthText(input.lowercased())
        let explicitRange = explicitDistanceRange(in: lengthText)
        let exact = number(in: lengthText, pattern: #"(?<![/\d:])\d+(?:[,.]\d+)?\s*km\b"#)
        let hasStartRadius = lengthText != input.lowercased()
        if explicitRange == nil && exact == nil && !hasStartRadius {
            if let from = patch.distanceFrom, from.isFinite, (0...30).contains(from) {
                if let to = patch.distanceTo, to.isFinite, (0.8...30).contains(to), from <= to {
                    result.useDistance = true
                    result.distanceKilometers = from
                    result.maximumDistanceKilometers = to
                } else if patch.distanceTo == nil, from >= 0.8 {
                    result.useDistance = true
                    result.distanceKilometers = from
                    result.maximumDistanceKilometers = nil
                }
            } else if let to = patch.distanceTo, to.isFinite, (0.8...30).contains(to), patch.distanceFrom == nil {
                result.useDistance = true
                result.distanceKilometers = 0
                result.maximumDistanceKilometers = to
            }
            if let value = patch.useDistance { result.useDistance = value }
        }
        if let time = patch.durationMinutes, (15...180).contains(time),
           explicitDuration(in: input.lowercased()) == nil {
            result.durationMinutes = time
            result.useDuration = true
        } else if explicitDuration(in: input.lowercased()) == nil, patch.durationMinutes == nil, let value = patch.useDuration {
            result.useDuration = value
        }
        if let pace = explicitPace(in: input.lowercased()) { result.paceMinutesPerKilometer = pace }
        else if let pace = patch.paceMinutesPerKilometer, pace.isFinite, (2...60).contains(pace) { result.paceMinutesPerKilometer = pace }
        if let value = patch.surface.flatMap(ATHLTHCoachRouteBrief.Surface.init(rawValue:)) { result.surface = value }
        if let value = patch.setting.flatMap(ATHLTHCoachRouteBrief.Setting.init(rawValue:)) { result.setting = value }
        if let values = patch.surroundings {
            let resolved = values.compactMap(ATHLTHCoachRouteBrief.Surrounding.init(rawValue:))
            if resolved.count == values.count { result.surroundings = Set(resolved) }
        }
        if let value = patch.elevation.flatMap(ATHLTHCoachRouteBrief.Elevation.init(rawValue:)) { result.elevation = value }
        if let value = patch.routeShape.flatMap(ATHLTHCoachRouteBrief.RouteShape.init(rawValue:)) { result.routeShape = value }
        if let value = patch.avoidBusyRoads { result.avoidBusyRoads = value }
        if let scope = patch.startScope {
            if scope == "current" || scope == "custom" { result.startMode = .current }
            else if ["nearby", "city", "map"].contains(scope) { result.startMode = .nearby }
        }
        if let radius = explicitRadius(input.lowercased()) ?? patch.startRadiusKilometers, radius.isFinite, (0.5...30).contains(radius) { result.startRadiusKilometers = radius }
        // A clear positive request wins over a conflicting model suggestion.
        let text = input.lowercased()
        if text.range(of: #"\b(ikke|unngå|uten|heller|unntatt|avoid|no|not|without)\b"#, options: .regularExpression) == nil {
            // Explicit gait takes precedence over model classification and
            // hiking defaults. Do not change the user's pace as a side effect.
            if let explicit = explicitActivity(text) {
                if result.activity != explicit {
                    result.selectActivity(explicit)
                    result.paceMinutesPerKilometer = local.paceMinutesPerKilometer
                }
                if explicit == .running { result.hikePreference = nil }
            }
            if text.range(of: #"\b(grus|gravel|asfalt|asphalt|sti|trail)\b"#, options: .regularExpression) != nil {
                result.surface = local.surface
            }
            if text.range(of: #"\b(rundtur|rundløype|loop|tur-retur|samme vei tilbake|out and back|[ée]n vei|one way)\b"#, options: .regularExpression) != nil {
                result.routeShape = local.routeShape
            }
        }
        return result.validationMessage == nil ? result : local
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

    private static let radiusPattern = #"(?:innenfor|innen|radius(?: på)?|maks avstand til start(?:sted)?|within|radius of)\s*\d+(?:[,.]\d+)?\s*km\b"#

    private static func explicitRadius(_ text: String) -> Double? {
        guard let match = text.range(of: radiusPattern, options: .regularExpression),
              let radius = number(in: String(text[match]), pattern: #"\d+(?:[,.]\d+)?"#),
              (0.5...30).contains(radius) else { return nil }
        return radius
    }

    private static func routeLengthText(_ value: String) -> String {
        // A radius is not workout length. Strip explicitly labelled
        // distance-to-start phrases before looking for route kilometers.
        value.replacingOccurrences(of: radiusPattern, with: "", options: .regularExpression)
    }

    private static func explicitDuration(in value: String) -> Double? {
        number(in: value, pattern: #"(?<![\d:])\d+\s*(?:minutter|minutes|min)\b(?!\s*/\s*km)"#)
    }

    static func explicitPace(in value: String) -> Double? {
        let pattern = #"(?<![\d:])([0-9]+(?::[0-9]{2}|[,.][0-9]+)?)\s*(?:min(?:utter)?\s*/\s*km|min(?:utter)?\s+per\s+km)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)),
              let range = Range(match.range(at: 1), in: value) else { return nil }
        return ATHLTHCoachRouteBrief.parsePace(String(value[range]))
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
