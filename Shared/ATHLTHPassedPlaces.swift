import Foundation

/// A place from the map that Coach may mention while the athlete passes it.
struct ATHLTHPassedPlace: Hashable {
    let name: String
    let latitude: Double
    let longitude: Double
    /// How far away it is still worth pointing out.
    var viewingMeters: Double = ATHLTHPassedPlaceTracker.radiusMeters

    var isFarSight: Bool { viewingMeters > 100 }

    var id: String { String(format: "%@|%.4f|%.4f", name, latitude, longitude) }
}

enum ATHLTHPassedPlaceSide: Equatable {
    case left, right, ahead

    func phrase(name: String, norwegian: Bool, farSight: Bool = false) -> String {
        if farSight {
            switch self {
            case .left:
                return norwegian ? "Til venstre ser du nå \(name)." : "On your left you can now see \(name)."
            case .right:
                return norwegian ? "Til høyre ser du nå \(name)." : "On your right you can now see \(name)."
            case .ahead:
                return norwegian ? "Rett foran deg ser du nå \(name)." : "Right ahead of you is \(name)."
            }
        }
        switch self {
        case .left:
            return norwegian ? "Til venstre passerer du nå \(name)." : "On your left you are now passing \(name)."
        case .right:
            return norwegian ? "Til høyre passerer du nå \(name)." : "On your right you are now passing \(name)."
        case .ahead:
            return norwegian ? "Rett foran deg ser du nå \(name)." : "Right ahead of you is \(name)."
        }
    }
}

/// How many of the sights the athlete passes should be mentioned.
enum ATHLTHPassedPlaceAmount: String, CaseIterable, Identifiable {
    case one, few, half, all

    var id: String { rawValue }

    /// Seconds that must pass after a mention before the next one.
    var minimumGap: TimeInterval {
        switch self {
        case .few: return 600
        case .half: return 30
        case .one, .all: return 15
        }
    }
}

/// Picks a place only while it is actually being passed. Nothing is queued:
/// the next GPS fix either finds the place still beside the athlete or not.
struct ATHLTHPassedPlaceTracker {
    static let radiusMeters = 40.0
    static let maximumAccuracyMeters = 25.0

    private(set) var mentioned: Set<String> = []
    private var mentionCount = 0
    private var skipNext = false
    private var lastMentionedAt: Date?

    mutating func candidate(
        among places: [ATHLTHPassedPlace],
        latitude: Double, longitude: Double,
        courseDegrees: Double, speedMetersPerSecond: Double,
        accuracyMeters: Double, amount: ATHLTHPassedPlaceAmount = .all,
        now: Date = Date()
    ) -> (place: ATHLTHPassedPlace, side: ATHLTHPassedPlaceSide)? {
        // Left and right are only known while moving with a good fix.
        guard courseDegrees >= 0, speedMetersPerSecond >= 0.5,
              accuracyMeters >= 0, accuracyMeters <= Self.maximumAccuracyMeters,
              amount != .one || mentionCount == 0,
              lastMentionedAt.map({ now.timeIntervalSince($0) >= amount.minimumGap }) ?? true
        else { return nil }
        let metersPerDegree = 111_320.0
        let near = places.compactMap { place -> (ATHLTHPassedPlace, Double, Double)? in
            guard !mentioned.contains(place.id) else { return nil }
            let north = (place.latitude - latitude) * metersPerDegree
            let east = (place.longitude - longitude) * metersPerDegree * cos(latitude * .pi / 180)
            let distance = (north * north + east * east).squareRoot()
            guard distance <= place.viewingMeters else { return nil }
            var angle = atan2(east, north) * 180 / .pi - courseDegrees
            angle = angle.truncatingRemainder(dividingBy: 360)
            if angle > 180 { angle -= 360 }
            if angle < -180 { angle += 360 }
            // Already behind the athlete: too late to point it out.
            guard abs(angle) <= 115 else { return nil }
            return (place, distance, angle)
        }
        // The grander sight wins, then the closer one.
        guard let closest = near.min(by: {
            $0.0.viewingMeters == $1.0.viewingMeters
                ? $0.1 < $1.1 : $0.0.viewingMeters > $1.0.viewingMeters
        }) else { return nil }
        // "Half" lets every other sight go by in silence.
        if amount == .half, skipNext {
            mentioned.insert(closest.0.id)
            skipNext = false
            return nil
        }
        let side: ATHLTHPassedPlaceSide =
            abs(closest.2) < 30 ? .ahead : closest.2 < 0 ? .left : .right
        return (closest.0, side)
    }

    mutating func markMentioned(_ place: ATHLTHPassedPlace, at date: Date = Date()) {
        mentioned.insert(place.id)
        lastMentionedAt = date
        mentionCount += 1
        skipNext = true
    }
}

/// Apple Maps has no importance score, so the name decides how far away a
/// sight is pointed out, and whether a text search hit is a landmark at all.
enum ATHLTHPassedPlaceImportance {
    /// Large buildings seen from well beyond the street they stand on.
    private static let grand = [
        "domen", "domkirke", "domkirken", "katedral", "katedralen", "slott", "slottet",
        "festning", "festningen", "tårn", "tårnet", "operahuset",
        "cathedral", "castle", "fortress", "palace", "tower", "opera house"
    ]
    private static let churches = ["kirke", "kirken", "church"]

    private static func named(_ name: String, _ kinds: [String]) -> Bool {
        let lower = name.lowercased()
        let words = lower.split { !$0.isLetter }.map(String.init)
        // Norwegian compounds end in the kind: "Nidarosdomen", "Uranienborgkirken".
        return kinds.contains { kind in
            kind.contains(" ") ? lower.contains(kind)
                : words.contains { $0 == kind || $0.hasSuffix(kind) }
        }
    }

    /// `fromSightCategory` is true for results Apple files as a sight.
    /// Other results must be named as a landmark, so a shop called after a
    /// castle is never mentioned. Nil when it should not be mentioned.
    static func viewingMeters(name: String, fromSightCategory: Bool) -> Double? {
        if named(name, grand) { return 300 }
        if named(name, churches) { return 80 }
        return fromSightCategory ? 80 : nil
    }
}

/// Which saved choices the athlete wants heard first. Safety warnings and
/// countdowns are never affected by these.
extension WatchAudioCoachConfiguration {
    static let prioritisableOptionIDs: Set<String> = [
        "distanceUpdates", "distance", "timedUpdates", "elapsedTime", "averagePace",
        "clockTime", "heartRate", "routeRemaining", "routeETA", "currentStep",
        "remainingStepTime", "remainingStepDistance"
    ]

    var hasHighPriorityReadout: Bool {
        var ids = Set(smartPrompts?.highPriorityOptions ?? [])
        for group in coachGroups ?? [] where group.isEnabled && group.highPriority == true {
            ids.formUnion(group.optionIDs)
        }
        return !ids.isDisjoint(with: Self.prioritisableOptionIDs)
    }
}
