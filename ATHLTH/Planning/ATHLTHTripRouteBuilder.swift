import CoreLocation
import MapKit

enum ATHLTHTrainingPlaceMapping {
    static func place(from point: PlannedWorkoutMeetingPoint) -> ATHLTHTrainingPlace {
        ATHLTHTrainingPlace(
            kind: ATHLTHNearbyTrainingPlacePolicy.looksLikeTrainingPlace(point.name) ? .gym : .address,
            name: point.name,
            address: point.address,
            latitude: point.latitude,
            longitude: point.longitude
        )
    }
}

enum ATHLTHTripRouteBuilder {
    /// Walking directions from the athlete to the place. Nil when the trip is
    /// too short to be a warm-up, or when Maps has no path.
    static func walkingRoute(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D,
        placeName: String,
        ownerID: UUID,
        running: Bool
    ) async -> TrainingRoute? {
        let straight = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
            .distance(from: CLLocation(latitude: destination.latitude, longitude: destination.longitude))
        guard ATHLTHTripWarmup.plan(
            placeName: placeName, distanceMeters: straight, running: running,
            norwegian: ATHLTHLocalization.isNorwegian
        ) != nil else { return nil }

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = .walking
        guard let path = try? await MKDirections(request: request).calculate().routes.first,
              path.polyline.pointCount >= 2 else { return nil }
        var coordinates = [CLLocationCoordinate2D](
            repeating: kCLLocationCoordinate2DInvalid, count: path.polyline.pointCount
        )
        path.polyline.getCoordinates(&coordinates, range: NSRange(location: 0, length: path.polyline.pointCount))
        let valid = coordinates.enumerated().filter { CLLocationCoordinate2DIsValid($0.element) }
        guard valid.count >= 2, path.distance >= ATHLTHTripWarmup.minimumMeters else { return nil }
        let title = ATHLTHTripWarmup.title(placeName: placeName, norwegian: ATHLTHLocalization.isNorwegian)
        var route = TrainingRoute(
            id: UUID(), ownerID: ownerID, title: title, visibility: .privateOnly,
            coordinates: valid.map {
                RouteCoordinate(latitude: $0.element.latitude, longitude: $0.element.longitude,
                                altitude: nil, sequence: $0.offset)
            },
            distanceKilometers: path.distance / 1_000,
            elevationGainMeters: nil, importedFilename: nil, createdAt: Date(),
            endName: placeName, expectedTravelTimeSeconds: path.expectedTravelTime,
            routeSource: "trip-warmup"
        )
        route.workoutOnly = true
        return route
    }

    static func mapsURL(
        latitude: Double,
        longitude: Double,
        fromLatitude: Double? = nil,
        fromLongitude: Double? = nil
    ) -> URL? {
        var items = [
            URLQueryItem(name: "daddr", value: "\(latitude),\(longitude)"),
            URLQueryItem(name: "dirflg", value: "w")
        ]
        if let fromLatitude, let fromLongitude,
           CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: fromLatitude, longitude: fromLongitude)) {
            items.insert(URLQueryItem(name: "saddr", value: "\(fromLatitude),\(fromLongitude)"), at: 0)
        }
        var parts = URLComponents(string: "http://maps.apple.com/")
        parts?.queryItems = items
        return parts?.url
    }
}

/// One fix, then it stops. Never continuous and never background.
@MainActor
final class ATHLTHTripOriginRequest: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocationCoordinate2D?, Never>?
    private var asked = false

    func locate() async -> CLLocationCoordinate2D? {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            advance()
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(12))
                self?.finish(nil)
            }
        }
    }

    private func advance() {
        guard continuation != nil else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            guard !asked else { return }
            asked = true
            manager.requestLocation()
        default:
            finish(nil)
        }
    }

    private func finish(_ coordinate: CLLocationCoordinate2D?) {
        guard continuation != nil else { return }
        manager.delegate = nil
        manager.stopUpdatingLocation()
        let pending = continuation
        continuation = nil
        pending?.resume(returning: coordinate)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in self?.advance() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let fix = locations.last, fix.horizontalAccuracy >= 0,
              abs(fix.timestamp.timeIntervalSinceNow) <= 120 else {
            Task { @MainActor [weak self] in self?.finish(nil) }
            return
        }
        let coordinate = fix.coordinate
        Task { @MainActor [weak self] in self?.finish(coordinate) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in self?.finish(nil) }
    }
}
