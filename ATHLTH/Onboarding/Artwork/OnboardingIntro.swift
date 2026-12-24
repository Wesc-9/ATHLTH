import SwiftUI

/// The opening of the sign-in screen, as one timeline in seconds: the white
/// start image goes dark around its very small logo, the logo lights up, glides to its place on the ceiling, the light in the room
/// follows, and the texts and buttons come last.
///
/// Every part of the screen asks this timeline where it is, so the whole opening
/// is one linear animation of a single number.
enum OnboardingIntro {
    static let start = -0.5
    static let end = 2.6

    /// The opening plays once each time the app is started.
    @MainActor static var hasPlayed = false

    /// Where a new sign-in screen begins.
    @MainActor static var openingTime: Double {
        frozenTime ?? (hasPlayed ? end : start)
    }

    #if targetEnvironment(simulator)
    /// Stops the opening at one moment, for pictures: `--athlth-intro-time=1.3`.
    static let frozenTime: Double? = {
        let prefix = "--athlth-intro-time="
        return ProcessInfo.processInfo.arguments
            .first { $0.hasPrefix(prefix) }
            .flatMap { Double($0.dropFirst(prefix.count)) }
    }()
    #else
    static let frozenTime: Double? = nil
    #endif

    /// 1 on the white start image, 0 when the screen has gone dark.
    static func daylight(_ time: Double) -> Double {
        1 - UnitCurve.easeInOut.value(at: progress(time, -0.45, 0.05))
    }

    // MARK: The logo

    private static let glide = UnitCurve.bezier(
        startControlPoint: UnitPoint(x: 0.62, y: 0),
        endControlPoint: UnitPoint(x: 0.12, y: 1)
    )

    /// 0 in the middle of the screen, 1 on the ceiling.
    static func travel(_ time: Double) -> Double {
        glide.value(at: progress(time, 0.72, 1.72))
    }

    /// From the size in the start image to full size.
    static func logoScale(_ time: Double, from small: Double) -> Double {
        (small + (1 - small) * travel(time)) * (1 + 0.05 * heartbeat(time))
    }

    /// One soft beat while the light runs through the logo.
    static func heartbeat(_ time: Double) -> Double {
        guard time < 1.2 else { return 0 }
        let distance = (time - 0.52) / 0.13
        return exp(-distance * distance)
    }

    /// How far the light has come through the logo, from 0 to 1.
    static func light(_ time: Double) -> Double {
        progress(time, 0.28, 0.78)
    }

    /// The letters open up from the middle, one shortly after the other.
    static func letter(_ time: Double, stepsFromMiddle: Double) -> Double {
        let delay = 0.035 * stepsFromMiddle
        return progress(time, 1.22 + delay, 1.80 + delay)
    }

    // MARK: The room

    static func roomOpacity(_ time: Double) -> Double {
        min(progress(time, 1.05, 2.15) * 5, 1)
    }

    /// The brightest parts of the photo appear first, like a lamp turned up.
    static func roomDarkness(_ time: Double) -> Double {
        0.92 * (1 - easeOut(progress(time, 1.05, 2.15), power: 2.2))
    }

    static func roomScale(_ time: Double) -> Double {
        1 + 0.06 * (1 - easeOut(progress(time, 1.05, 2.6), power: 3))
    }

    // MARK: The texts and the buttons

    /// The shadow over the photo is in place before the photo can be seen.
    static let shade = 0.60...1.00
    static let tagline = 1.85...2.35
    static let buttons = 1.80...2.45
    static let legal = 2.05...2.55

    // MARK: Curves

    static func progress(_ time: Double, _ from: Double, _ to: Double) -> Double {
        min(max((time - from) / (to - from), 0), 1)
    }

    static func easeOut(_ value: Double, power: Double) -> Double {
        1 - pow(1 - value, power)
    }
}
