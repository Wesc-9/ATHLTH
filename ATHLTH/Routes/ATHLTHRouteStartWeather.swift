import CoreLocation
import Foundation

/// Weather and light at the start of a route, right now.
struct ATHLTHRouteStartWeather: Equatable {
    let temperatureCelsius: Double
    let condition: ATHLTHSkyCondition?
    let isDaylight: Bool?

    var summary: String {
        let degrees = Int(temperatureCelsius.rounded())
            .formatted(.number.locale(ATHLTHMetricText.locale)) + "°"
        return [degrees, condition?.title, light].compactMap { $0 }.joined(separator: " · ")
    }

    private var light: String? {
        isDaylight.map {
            $0 ? ATHLTHLocalization.choose(english: "Daylight now", norwegian: "Dagslys nå")
                : ATHLTHLocalization.choose(english: "Dark now", norwegian: "Mørkt nå")
        }
    }
}

/// The route card is measured in more than one layout, so requests are shared
/// and kept for a few minutes.
@MainActor
enum ATHLTHRouteStartWeatherLoader {
    private struct Entry {
        let started: Date
        let task: Task<ATHLTHRouteStartWeather?, Never>
    }

    private static var entries: [String: Entry] = [:]

    /// Private routes and hidden home endpoints never leave the phone on their own.
    static func automaticPoint(for route: TrainingRoute) -> CLLocationCoordinate2D? {
        guard route.visibility == .publicProfile,
              route.hideSharedStartNearHome != true, route.hideSharedEndNearHome != true,
              let first = route.coordinates.min(by: { $0.sequence < $1.sequence })?.coordinate,
              CLLocationCoordinate2DIsValid(first) else { return nil }
        return first
    }

    static func load(near point: CLLocationCoordinate2D) async -> ATHLTHRouteStartWeather? {
        let key = ATHLTHAppleWeather.key(point)
        let now = Date()
        entries = entries.filter { now.timeIntervalSince($0.value.started) < 600 }
        if let entry = entries[key] { return await entry.task.value }

        let task = Task {
            await ATHLTHAppleWeather.now(at: point).map {
                ATHLTHRouteStartWeather(
                    temperatureCelsius: $0.temperatureCelsius, condition: $0.condition, isDaylight: $0.isDaylight)
            }
        }
        entries[key] = Entry(started: now, task: task)
        let result = await task.value
        // A failed request may be tried again right away.
        if result == nil { entries[key] = nil }
        return result
    }
}
