import CoreLocation
import SwiftUI

/// The forecast at the start of a route for the hour a workout begins.
struct ATHLTHPlannedWorkoutWeather: Equatable {
    let temperatureCelsius: Double
    let weatherCode: Int
    let precipitationPercent: Int?
    let windMetersPerSecond: Double?

    var summary: String {
        let locale = ATHLTHMetricText.locale
        let degrees = Int(temperatureCelsius.rounded()).formatted(.number.locale(locale)) + "°"
        let rain = precipitationPercent.map {
            "\($0) % " + ATHLTHLocalization.choose(english: "chance of rain or snow", norwegian: "sjanse for nedbør")
        }
        let wind = windMetersPerSecond.map { Int($0.rounded()).formatted(.number.locale(locale)) + " m/s" }
        return [degrees, ATHLTHRouteStartWeather.condition(weatherCode), rain, wind]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// The whole hour to ask for. Nil when the start has passed, is too far
    /// ahead for a useful forecast, or is a date without a time of day.
    static func hour(for start: Date, now: Date, calendar: Calendar = .current) -> Date? {
        guard start > now.addingTimeInterval(-3_600), start < now.addingTimeInterval(10 * 86_400) else { return nil }
        let time = calendar.dateComponents([.hour, .minute], from: start)
        guard time.hour != 0 || time.minute != 0 else { return nil }
        return wholeHour(start)
    }

    static func wholeHour(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3_600).rounded() * 3_600)
    }
}

@MainActor
enum ATHLTHPlannedWorkoutWeatherLoader {
    private struct Response: Decodable {
        struct Hourly: Decodable {
            let time: [Double]
            let temperature: [Double?]
            let weatherCode: [Int?]
            let precipitation: [Double?]?
            let wind: [Double?]?

            enum CodingKeys: String, CodingKey {
                case time
                case temperature = "temperature_2m"
                case weatherCode = "weather_code"
                case precipitation = "precipitation_probability"
                case wind = "wind_speed_10m"
            }
        }
        let hourly: Hourly
    }

    private static var saved: [String: (loaded: Date, weather: ATHLTHPlannedWorkoutWeather)] = [:]

    static func startPoint(of route: TrainingRoute) -> CLLocationCoordinate2D? {
        guard let first = route.coordinates.min(by: { $0.sequence < $1.sequence })?.coordinate,
              CLLocationCoordinate2DIsValid(first) else { return nil }
        return first
    }

    static func load(near point: CLLocationCoordinate2D, hour: Date) async -> ATHLTHPlannedWorkoutWeather? {
        // Roughly a kilometre: never the exact start of a route.
        let posix = Locale(identifier: "en_US_POSIX")
        let latitude = String(format: "%.2f", locale: posix, point.latitude)
        let longitude = String(format: "%.2f", locale: posix, point.longitude)
        let key = [latitude, longitude, String(Int(hour.timeIntervalSince1970))].joined(separator: ",")
        let now = Date()
        saved = saved.filter { now.timeIntervalSince($0.value.loaded) < 1_800 }
        if let known = saved[key] { return known.weather }

        let clock = DateFormatter()
        clock.locale = posix
        clock.timeZone = TimeZone(secondsFromGMT: 0)
        clock.dateFormat = "yyyy-MM-dd'T'HH:mm"
        var address = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        address?.queryItems = [
            URLQueryItem(name: "latitude", value: latitude),
            URLQueryItem(name: "longitude", value: longitude),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability,wind_speed_10m"),
            URLQueryItem(name: "wind_speed_unit", value: "ms"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "start_hour", value: clock.string(from: hour)),
            URLQueryItem(name: "end_hour", value: clock.string(from: hour))
        ]
        guard let url = address?.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let weather = parse(data, hour: hour) else { return nil }
        saved[key] = (Date(), weather)
        return weather
    }

    static func parse(_ data: Data, hour: Date) -> ATHLTHPlannedWorkoutWeather? {
        guard let hourly = (try? JSONDecoder().decode(Response.self, from: data))?.hourly,
              let index = hourly.time.firstIndex(where: { abs($0 - hour.timeIntervalSince1970) < 60 }),
              hourly.temperature.indices.contains(index), hourly.weatherCode.indices.contains(index),
              let temperature = hourly.temperature[index], temperature.isFinite,
              let code = hourly.weatherCode[index] else { return nil }
        func value(_ list: [Double?]?) -> Double? {
            guard let list, list.indices.contains(index), let value = list[index], value.isFinite else { return nil }
            return value
        }
        return ATHLTHPlannedWorkoutWeather(
            temperatureCelsius: temperature, weatherCode: code,
            precipitationPercent: value(hourly.precipitation).map { Int($0.rounded()) },
            windMetersPerSecond: value(hourly.wind))
    }
}

/// Weather in the workout overview. Public routes load on their own; for
/// every other route nothing is sent before the athlete taps.
struct ATHLTHPlannedWorkoutWeatherRow: View {
    let route: TrainingRoute
    let hour: Date
    let startsNow: Bool

    private enum Phase: Equatable {
        case waiting, loading, failed
        case ready(ATHLTHPlannedWorkoutWeather)
    }

    private struct Request: Equatable {
        let route: UUID
        let hour: Date
        let isPublic: Bool
        let asked: Bool
        let attempt: Int
    }

    @State private var phase = Phase.waiting
    @State private var askedRouteID: UUID?
    @State private var attempt = 0

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var title: String {
        if phase == .waiting { return tr("Show weather at the start", "Vis vær ved start") }
        if startsNow { return tr("Weather at the start now", "Vær ved start nå") }
        return tr("Weather at the start", "Vær ved start") + " · " + hour.formatted(
            .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()
                .locale(ATHLTHMetricText.locale))
    }

    private var detail: String {
        switch phase {
        case .waiting: tr("Sends the approximate start to Open-Meteo", "Sender omtrentlig startsted til Open-Meteo")
        case .loading: tr("Getting the weather …", "Henter vær …")
        case .failed: tr("Couldn't get the weather. Tap to try again.", "Fikk ikke hentet vær. Trykk for å prøve igjen.")
        case .ready(let weather): weather.summary
        }
    }

    private var canTap: Bool { phase == .waiting || phase == .failed }

    var body: some View {
        Button {
            if phase == .waiting { askedRouteID = route.id } else { attempt += 1 }
        } label: {
            HStack(spacing: 11) {
                Image(systemName: "cloud.sun")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(ATHLTHPlanDesign.accentInk)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ATHLTHPlanDesign.ink)
                        .lineLimit(2)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if case .ready = phase {
                    Text(verbatim: "Open-Meteo")
                        .font(.caption2)
                        .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(canTap)
        .athlthPlanCard(radius: 16)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("athlth-workout-start-weather")
        .task(id: Request(route: route.id, hour: hour, isPublic: route.visibility == .publicProfile,
                          asked: askedRouteID == route.id, attempt: attempt)) {
            await load()
        }
    }

    private func load() async {
        let point = ATHLTHRouteStartWeatherLoader.automaticPoint(for: route)
            ?? (askedRouteID == route.id ? ATHLTHPlannedWorkoutWeatherLoader.startPoint(of: route) : nil)
        guard let point else {
            phase = .waiting
            return
        }
        phase = .loading
        // The time wheel passes many hours; wait until it rests.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let weather = await ATHLTHPlannedWorkoutWeatherLoader.load(near: point, hour: hour)
        guard !Task.isCancelled else { return }
        phase = weather.map(Phase.ready) ?? .failed
    }
}
