import Combine
@preconcurrency import CoreLocation
import Foundation

struct HomeWeatherSnapshot: Equatable {
    let temperatureCelsius: Double
    let symbolName: String
    let locationName: String?
    let observedAt: Date
}

private struct HomeWeatherLocationSample: Sendable {
    let latitude: Double
    let longitude: Double
    let horizontalAccuracy: Double
    let timestamp: Date

    init(_ location: CLLocation) {
        latitude = location.coordinate.latitude
        longitude = location.coordinate.longitude
        horizontalAccuracy = location.horizontalAccuracy
        timestamp = location.timestamp
    }

    var location: CLLocation {
        CLLocation(
            latitude: latitude,
            longitude: longitude
        )
    }
}

private struct OpenMeteoCurrentWeatherResponse: Decodable {
    struct Current: Decodable {
        let temperature: Double
        let weatherCode: Int

        enum CodingKeys: String, CodingKey {
            case temperature = "temperature_2m"
            case weatherCode = "weather_code"
        }
    }

    let current: Current
}
