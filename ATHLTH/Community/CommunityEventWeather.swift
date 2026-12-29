import Combine
import CoreLocation
import Foundation

struct CommunityEventWeatherSnapshot: Equatable {
    let forecastAt: Date
    let temperatureCelsius: Double
    let apparentTemperatureCelsius: Double?
    let precipitationProbabilityPercent: Int?
    let windSpeedKilometersPerHour: Double?
    let symbolName: String
    var isDaylight: Bool? = nil

    init(_ moment: ATHLTHWeatherMoment) {
        forecastAt = moment.date
        temperatureCelsius = moment.temperatureCelsius
        apparentTemperatureCelsius = moment.apparentTemperatureCelsius
        precipitationProbabilityPercent = moment.precipitationPercent
        windSpeedKilometersPerHour = moment.windMetersPerSecond * 3.6
        symbolName = moment.symbolName
        isDaylight = moment.isDaylight
    }
}

@MainActor
final class CommunityEventWeatherStore: ObservableObject {
    @Published private(set) var snapshot: CommunityEventWeatherSnapshot?
    @Published private(set) var isLoading = false
    @Published private(set) var forecastUnavailable = false

    /// A start that has passed, or is too far ahead, has no forecast.
    static func hasForecast(for start: Date, now: Date) -> Bool {
        start > now.addingTimeInterval(-7_200) &&
            start < now.addingTimeInterval(ATHLTHAppleWeather.forecastDays * 86_400)
    }

    func load(latitude: Double, longitude: Double, startsAt: Date) async {
        let point = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        guard CLLocationCoordinate2DIsValid(point), Self.hasForecast(for: startsAt, now: Date()) else {
            snapshot = nil
            forecastUnavailable = true
            return
        }
        isLoading = true
        forecastUnavailable = false
        defer { isLoading = false }
        let moment = await ATHLTHAppleWeather.hour(at: point, date: startsAt)
        guard !Task.isCancelled else { return }
        snapshot = moment.map { CommunityEventWeatherSnapshot($0) }
        forecastUnavailable = snapshot == nil
    }
}
