import CoreLocation
import MapKit

/// Looks up sights around the athlete in Apple Maps while a workout records.
/// Only used when "Places you pass" is switched on; nothing is stored.
@MainActor
final class ATHLTHPassedPlaceProvider {
    private(set) var places: [ATHLTHPassedPlace] = []
    private var origin: CLLocation?
    private var requestedAt: Date?
    private var task: Task<Void, Never>?

    func refresh(around location: CLLocation) {
        let movedEnough = origin.map { location.distance(from: $0) > 250 } ?? true
        let waited = requestedAt.map { Date().timeIntervalSince($0) > 30 } ?? true
        guard task == nil, movedEnough, waited else { return }
        requestedAt = Date()
        task = Task { [weak self] in
            let request = MKLocalPointsOfInterestRequest(center: location.coordinate, radius: 500)
            request.pointOfInterestFilter = MKPointOfInterestFilter(including: [
                .amusementPark, .aquarium, .beach, .castle, .fortress, .landmark, .library,
                .marina, .museum, .nationalMonument, .nationalPark, .park, .planetarium,
                .stadium, .theater, .university, .zoo
            ])
            let response = try? await MKLocalSearch(request: request).start()
            guard !Task.isCancelled, let self else { return }
            // A failed lookup keeps the old list and is tried again later.
            if let response {
                self.places = response.mapItems.compactMap { item in
                    guard let name = item.name, !name.isEmpty else { return nil }
                    let coordinate = item.placemark.coordinate
                    return ATHLTHPassedPlace(
                        name: name, latitude: coordinate.latitude, longitude: coordinate.longitude
                    )
                }
                self.origin = location
            }
            self.task = nil
        }
    }

    func reset() {
        task?.cancel()
        task = nil
        places = []
        origin = nil
        requestedAt = nil
    }
}
