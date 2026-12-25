import CoreLocation
import Foundation

/// Weather and light at the start of a route, right now.
struct ATHLTHRouteStartWeather: Equatable {
    let temperatureCelsius: Double
    let weatherCode: Int
    let isDaylight: Bool?

    var summary: String {
        let degrees = Int(temperatureCelsius.rounded())
            .formatted(.number.locale(ATHLTHMetricText.locale)) + "°"
        return [degrees, Self.condition(weatherCode), light].compactMap { $0 }.joined(separator: " · ")
    }

    private var light: String? {
        isDaylight.map {
            $0 ? ATHLTHLocalization.choose(english: "Daylight now", norwegian: "Dagslys nå")
                : ATHLTHLocalization.choose(english: "Dark now", norwegian: "Mørkt nå")
        }
    }

    /// WMO weather interpretation codes, as used by Open-Meteo.
    static func condition(_ code: Int) -> String? {
        switch code {
        case 0: ATHLTHLocalization.choose(english: "Clear", norwegian: "Klart")
        case 1, 2: ATHLTHLocalization.choose(english: "Partly cloudy", norwegian: "Lettskyet")
        case 3: ATHLTHLocalization.choose(english: "Cloudy", norwegian: "Overskyet")
        case 45, 48: ATHLTHLocalization.choose(english: "Fog", norwegian: "Tåke")
        case 51, 53, 55: ATHLTHLocalization.choose(english: "Drizzle", norwegian: "Yr")
        case 56, 57, 66, 67: ATHLTHLocalization.choose(english: "Freezing rain", norwegian: "Underkjølt regn")
        case 61, 63, 65, 80, 81, 82: ATHLTHLocalization.choose(english: "Rain", norwegian: "Regn")
        case 71, 73, 75, 77, 85, 86: ATHLTHLocalization.choose(english: "Snow", norwegian: "Snø")
        case 95, 96, 99: ATHLTHLocalization.choose(english: "Thunder", norwegian: "Torden")
        default: nil
        }
    }
}

/// The route card is measured in more than one layout, so requests are shared
/// and kept for a few minutes.
@MainActor
enum ATHLTHRouteStartWeatherLoader {
    private struct Response: Decodable {
        struct Current: Decodable {
            let temperature: Double?
            let weatherCode: Int?
            let isDay: Int?

            enum CodingKeys: String, CodingKey {
                case temperature = "temperature_2m"
                case weatherCode = "weather_code"
                case isDay = "is_day"
            }
        }
        let current: Current?
    }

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
        // Roughly a kilometre: never the exact start of a route.
        let locale = Locale(identifier: "en_US_POSIX")
        let latitude = String(format: "%.2f", locale: locale, point.latitude)
        let longitude = String(format: "%.2f", locale: locale, point.longitude)
        let key = latitude + "," + longitude
        let now = Date()
        entries = entries.filter { now.timeIntervalSince($0.value.started) < 600 }
        if let entry = entries[key] { return await entry.task.value }

        let task = Task { await request(latitude: latitude, longitude: longitude) }
        entries[key] = Entry(started: now, task: task)
        let result = await task.value
        // A failed request may be tried again right away.
        if result == nil { entries[key] = nil }
        return result
    }

    private static func request(latitude: String, longitude: String) async -> ATHLTHRouteStartWeather? {
        var address = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        address?.queryItems = [
            URLQueryItem(name: "latitude", value: latitude),
            URLQueryItem(name: "longitude", value: longitude),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day")
        ]
        guard let url = address?.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let current = (try? JSONDecoder().decode(Response.self, from: data))?.current,
              let temperature = current.temperature, temperature.isFinite,
              let code = current.weatherCode else { return nil }
        return ATHLTHRouteStartWeather(
            temperatureCelsius: temperature, weatherCode: code, isDaylight: current.isDay.map { $0 == 1 })
    }
}
