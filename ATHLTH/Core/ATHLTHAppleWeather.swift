import CoreLocation
import Foundation
import os
import SwiftUI
import WeatherKit

/// The kinds of weather the app names, in its own language.
enum ATHLTHSkyCondition: Equatable, Sendable {
    case clear, partlyCloudy, cloudy, fog, drizzle, rain, freezingRain, sleet, snow, hail, thunder, storm, windy, haze

    init?(_ condition: WeatherCondition) {
        switch condition {
        case .clear, .mostlyClear, .hot, .frigid: self = .clear
        case .partlyCloudy: self = .partlyCloudy
        case .cloudy, .mostlyCloudy: self = .cloudy
        case .foggy: self = .fog
        case .drizzle: self = .drizzle
        case .rain, .heavyRain, .sunShowers: self = .rain
        case .freezingRain, .freezingDrizzle: self = .freezingRain
        case .sleet, .wintryMix: self = .sleet
        case .snow, .heavySnow, .flurries, .sunFlurries, .blowingSnow: self = .snow
        case .hail: self = .hail
        case .thunderstorms, .isolatedThunderstorms, .scatteredThunderstorms, .strongStorms: self = .thunder
        case .blizzard, .hurricane, .tropicalStorm: self = .storm
        case .windy, .breezy: self = .windy
        case .haze, .smoky, .blowingDust: self = .haze
        @unknown default: return nil
        }
    }

    var title: String {
        switch self {
        case .clear: ATHLTHLocalization.choose(english: "Clear", norwegian: "Klart")
        case .partlyCloudy: ATHLTHLocalization.choose(english: "Partly cloudy", norwegian: "Lettskyet")
        case .cloudy: ATHLTHLocalization.choose(english: "Cloudy", norwegian: "Overskyet")
        case .fog: ATHLTHLocalization.choose(english: "Fog", norwegian: "Tåke")
        case .drizzle: ATHLTHLocalization.choose(english: "Drizzle", norwegian: "Yr")
        case .rain: ATHLTHLocalization.choose(english: "Rain", norwegian: "Regn")
        case .freezingRain: ATHLTHLocalization.choose(english: "Freezing rain", norwegian: "Underkjølt regn")
        case .sleet: ATHLTHLocalization.choose(english: "Sleet", norwegian: "Sludd")
        case .snow: ATHLTHLocalization.choose(english: "Snow", norwegian: "Snø")
        case .hail: ATHLTHLocalization.choose(english: "Hail", norwegian: "Hagl")
        case .thunder: ATHLTHLocalization.choose(english: "Thunder", norwegian: "Torden")
        case .storm: ATHLTHLocalization.choose(english: "Storm", norwegian: "Storm")
        case .windy: ATHLTHLocalization.choose(english: "Windy", norwegian: "Vind")
        case .haze: ATHLTHLocalization.choose(english: "Haze", norwegian: "Dis")
        }
    }
}

/// The weather at one place and time.
struct ATHLTHWeatherMoment: Equatable, Sendable {
    let date: Date
    let temperatureCelsius: Double
    let apparentTemperatureCelsius: Double
    let condition: ATHLTHSkyCondition?
    let symbolName: String
    let isDaylight: Bool
    let windMetersPerSecond: Double
    /// Forecast hours have a chance of rain or snow; the weather now does not.
    var precipitationPercent: Int? = nil
    /// The weather now has how hard it rains or snows.
    var precipitationMillimetersPerHour: Double? = nil
}

/// The only place the app asks Apple for weather. Every position is rounded
/// to roughly a kilometre, so an exact start or home is never sent.
enum ATHLTHAppleWeather {
    enum Problem: Error { case noForecast }

    static let forecastDays = 10.0

    static func approximate(_ point: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: (point.latitude * 100).rounded() / 100,
                               longitude: (point.longitude * 100).rounded() / 100)
    }

    static func key(_ point: CLLocationCoordinate2D) -> String {
        let rounded = approximate(point)
        return "\(Int((rounded.latitude * 100).rounded())),\(Int((rounded.longitude * 100).rounded()))"
    }

    private static func location(_ point: CLLocationCoordinate2D) -> CLLocation {
        let rounded = approximate(point)
        return CLLocation(latitude: rounded.latitude, longitude: rounded.longitude)
    }

    static func now(at point: CLLocationCoordinate2D) async -> ATHLTHWeatherMoment? {
        do {
            let current = try await WeatherService.shared.weather(for: location(point), including: .current)
            return moment(current)
        } catch {
            report(error)
            return nil
        }
    }

    /// The forecast for the hour closest to `date`.
    static func hour(at point: CLLocationCoordinate2D, date: Date) async -> ATHLTHWeatherMoment? {
        do {
            let hours = try await WeatherService.shared.weather(
                for: location(point),
                including: .hourly(startDate: date.addingTimeInterval(-3_600), endDate: date.addingTimeInterval(7_200)))
            guard let closest = hours.forecast.min(by: {
                abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
            }), abs(closest.date.timeIntervalSince(date)) <= 7_200 else { throw Problem.noForecast }
            return ATHLTHWeatherMoment(
                date: closest.date,
                temperatureCelsius: closest.temperature.converted(to: .celsius).value,
                apparentTemperatureCelsius: closest.apparentTemperature.converted(to: .celsius).value,
                condition: ATHLTHSkyCondition(closest.condition),
                symbolName: closest.symbolName,
                isDaylight: closest.isDaylight,
                windMetersPerSecond: closest.wind.speed.converted(to: .metersPerSecond).value,
                precipitationPercent: Int((closest.precipitationChance * 100).rounded()))
        } catch {
            report(error)
            return nil
        }
    }

    /// The weather now, and when the sun sets today.
    static func nowWithSunset(at point: CLLocationCoordinate2D) async -> (now: ATHLTHWeatherMoment, sunset: Date?)? {
        do {
            let (current, days) = try await WeatherService.shared.weather(
                for: location(point), including: .current, .daily)
            return (moment(current), days.forecast.first?.sun.sunset)
        } catch {
            report(error)
            return nil
        }
    }

    private static func moment(_ current: CurrentWeather) -> ATHLTHWeatherMoment {
        ATHLTHWeatherMoment(
            date: current.date,
            temperatureCelsius: current.temperature.converted(to: .celsius).value,
            apparentTemperatureCelsius: current.apparentTemperature.converted(to: .celsius).value,
            condition: ATHLTHSkyCondition(current.condition),
            symbolName: current.symbolName,
            isDaylight: current.isDaylight,
            windMetersPerSecond: current.wind.speed.converted(to: .metersPerSecond).value,
            // Metres a second of rain is far too small a number to read.
            precipitationMillimetersPerHour:
                current.precipitationIntensity.converted(to: .metersPerSecond).value * 3_600_000)
    }

    /// Never logs where the weather was asked for.
    private static func report(_ error: Error) {
        guard !(error is CancellationError) else { return }
        Logger(subsystem: "com.wesc9.athlth", category: "Weather")
            .error("Weather unavailable: \(String(describing: error), privacy: .public)")
    }

    // MARK: Credit

    struct Credit: Equatable, Sendable {
        let lightMark: URL
        let darkMark: URL
        let sources: URL
    }

    static func credit() async -> Credit? {
        guard let attribution = try? await WeatherService.shared.attribution else { return nil }
        return Credit(lightMark: attribution.combinedMarkLightURL, darkMark: attribution.combinedMarkDarkURL,
                      sources: attribution.legalPageURL)
    }
}

/// Apple's mark and the link to its data sources. Must be visible wherever
/// the weather is.
struct ATHLTHAppleWeatherCredit: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var credit: ATHLTHAppleWeather.Credit?

    /// Apple's own name for the service, with its logo character.
    static let markText = "\u{F8FF} Weather"
    private static let sources = URL(string: "https://developer.apple.com/weatherkit/data-source-attribution/")

    var body: some View {
        if let link = credit?.sources ?? Self.sources {
            Link(destination: link) {
                HStack(spacing: 6) {
                    if let credit {
                        AsyncImage(url: colorScheme == .dark ? credit.darkMark : credit.lightMark) { image in
                            image.resizable().scaledToFit()
                        } placeholder: {
                            Text(verbatim: Self.markText)
                        }
                        .frame(height: 12)
                    } else {
                        Text(verbatim: Self.markText)
                    }
                    Text(ATHLTHLocalization.choose(english: "Data sources", norwegian: "Datakilder"))
                        .underline()
                }
                .font(.caption2)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(ATHLTHLocalization.choose(
                english: "Weather from Apple Weather. Data sources", norwegian: "Vær fra Apple Weather. Datakilder"))
            .task { if credit == nil { credit = await ATHLTHAppleWeather.credit() } }
        }
    }
}
