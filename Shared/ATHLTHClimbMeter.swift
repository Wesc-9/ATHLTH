import CoreMotion
import Foundation

/// What a stair or uphill step asks for. The planned values are only a
/// starting point; the recording measures what was actually climbed.
struct ATHLTHClimbTarget: Codable, Hashable {
    enum Kind: String, Codable, Hashable { case stairs, hill }
    var kind: Kind
    var steps: Int? = nil
    var gradientPercent: Double? = nil

    var systemImage: String { kind == .stairs ? "figure.stairs" : "mountain.2" }
}

/// The numbers behind the stair and uphill results. Step counts and gradient
/// are estimates from barometric height, never a direct count.
enum ATHLTHClimbMath {
    /// A typical stair riser.
    static let stairStepHeightMeters = 0.17
    /// Below this distance a gradient is mostly noise.
    static let minimumGradientDistanceMeters = 30.0

    static func estimatedSteps(ascentMeters: Double) -> Int {
        guard ascentMeters.isFinite, ascentMeters > 0 else { return 0 }
        return Int((ascentMeters / stairStepHeightMeters).rounded())
    }

    static func gradientPercent(ascentMeters: Double, distanceMeters: Double) -> Double? {
        guard ascentMeters.isFinite, ascentMeters >= 0, distanceMeters.isFinite,
              distanceMeters >= minimumGradientDistanceMeters else { return nil }
        let percent = ascentMeters / distanceMeters * 100
        return percent <= 60 ? percent : nil
    }

    /// Short line such as "≈142 trinn · 24 hm" or "24 hm · 6.2 %".
    static func measuredText(kind: ATHLTHClimbTarget.Kind, ascentMeters: Double,
                             uphillMeters: Double) -> String {
        let height = Int(max(0, ascentMeters.isFinite ? ascentMeters : 0).rounded())
        let heightText = ATHLTHLocalization.choose(english: "\(height) m up", norwegian: "\(height) hm")
        switch kind {
        case .stairs:
            let steps = estimatedSteps(ascentMeters: ascentMeters)
            return ATHLTHLocalization.choose(english: "≈\(steps) steps", norwegian: "≈\(steps) trinn")
                + " · " + heightText
        case .hill:
            guard let percent = gradientPercent(ascentMeters: ascentMeters,
                                                distanceMeters: uphillMeters) else { return heightText }
            return heightText + String(format: " · %.1f %%", percent)
        }
    }

    /// Measured result followed by the athlete's estimate, if one was given.
    static func resultText(target: ATHLTHClimbTarget, ascentMeters: Double?,
                           uphillMeters: Double?) -> String {
        let measured = ascentMeters.map {
            measuredText(kind: target.kind, ascentMeters: $0, uphillMeters: uphillMeters ?? 0)
        } ?? ATHLTHLocalization.choose(english: "No climb recorded", norwegian: "Ingen stigning registrert")
        guard let planned = plannedText(target) else { return measured }
        return measured + " · " + planned
    }

    static func plannedText(_ target: ATHLTHClimbTarget) -> String? {
        switch target.kind {
        case .stairs:
            guard let steps = target.steps, steps > 0 else { return nil }
            return ATHLTHLocalization.choose(english: "Estimate \(steps) steps",
                                             norwegian: "Estimat \(steps) trinn")
        case .hill:
            guard let percent = target.gradientPercent, percent > 0 else { return nil }
            let value = String(format: "%.0f %%", percent)
            return ATHLTHLocalization.choose(english: "Estimate \(value)", norwegian: "Estimat \(value)")
        }
    }
}

/// Measured climb for one workout step: height gained, and the horizontal
/// distance covered while going up (what the gradient is based on).
struct ATHLTHClimbTally: Codable, Hashable {
    var ascentMeters: Double = 0
    var uphillMeters: Double = 0

    mutating func add(_ other: ATHLTHClimbTally) {
        ascentMeters += other.ascentMeters
        uphillMeters += other.uphillMeters
    }
}

/// Turns a stream of relative altitudes into climbed height. Descents are not
/// counted, and movement smaller than the noise floor is ignored.
struct ATHLTHClimbAccumulator {
    static let noiseMeters = 0.8
    /// Within this height of the low point the athlete is still approaching.
    static let flatMeters = 0.3
    private var altitudeMark: Double?
    private var distanceMark = 0.0
    private var climbing = false

    /// Returns only what this sample added.
    mutating func observe(altitude: Double, distanceMeters: Double) -> ATHLTHClimbTally {
        var gain = ATHLTHClimbTally()
        guard altitude.isFinite, distanceMeters.isFinite else { return gain }
        guard let mark = altitudeMark else {
            altitudeMark = altitude
            distanceMark = distanceMeters
            return gain
        }
        let rise = altitude - mark
        if climbing ? rise > 0 : rise >= Self.noiseMeters {
            gain.ascentMeters = rise
            gain.uphillMeters = max(0, distanceMeters - distanceMark)
            altitudeMark = altitude
            distanceMark = distanceMeters
            climbing = true
        } else if climbing {
            if -rise >= Self.noiseMeters {
                climbing = false
                altitudeMark = altitude
                distanceMark = distanceMeters
            }
        } else if rise < 0 {
            altitudeMark = altitude
            distanceMark = distanceMeters
        } else if rise <= Self.flatMeters {
            distanceMark = distanceMeters
        }
        return gain
    }

    /// After a pause or a sensor restart the next sample is a new reference.
    mutating func rebase() {
        altitudeMark = nil
        climbing = false
    }
}

/// Barometer feed for one recording. Does nothing on devices without one or
/// when the athlete has declined motion access.
@MainActor
final class ATHLTHClimbSensor {
    private let altimeter = CMAltimeter()
    private(set) var isRunning = false

    static var isAvailable: Bool {
        CMAltimeter.isRelativeAltitudeAvailable() &&
            CMAltimeter.authorizationStatus() != .denied &&
            CMAltimeter.authorizationStatus() != .restricted
    }

    func start(_ onAltitude: @escaping @MainActor @Sendable (Double) -> Void) {
        guard !isRunning, Self.isAvailable else { return }
        isRunning = true
        altimeter.startRelativeAltitudeUpdates(to: .main) { data, _ in
            guard let meters = data?.relativeAltitude.doubleValue else { return }
            MainActor.assumeIsolated { onAltitude(meters) }
        }
    }

    func stop() {
        guard isRunning else { return }
        altimeter.stopRelativeAltitudeUpdates()
        isRunning = false
    }
}
