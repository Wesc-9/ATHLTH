import CoreLocation
import MapKit

/// Looks up major sights around the athlete in Apple Maps while a workout
/// records. Only used when "Places you pass" is switched on; nothing is stored.
@MainActor
final class ATHLTHPassedPlaceProvider {
    private(set) var places: [ATHLTHPassedPlace] = []
    private var origin: CLLocation?
    private var requestedAt: Date?
    private var task: Task<Void, Never>?

    func refresh(around location: CLLocation, norwegian: Bool) {
        let movedEnough = origin.map { location.distance(from: $0) > 200 } ?? true
        let waited = requestedAt.map { Date().timeIntervalSince($0) > 30 } ?? true
        guard task == nil, movedEnough, waited else { return }
        requestedAt = Date()
        task = Task { [weak self] in
            let found = await Self.lookUp(around: location.coordinate, norwegian: norwegian)
            guard !Task.isCancelled, let self else { return }
            // A failed lookup keeps the old list and is tried again later.
            if !found.isEmpty {
                self.places = found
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

    private static func lookUp(
        around coordinate: CLLocationCoordinate2D, norwegian: Bool
    ) async -> [ATHLTHPassedPlace] {
        var found: [String: ATHLTHPassedPlace] = [:]

        func add(_ items: [MKMapItem], sights: Bool) {
            let center = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            for item in items {
                guard let name = item.name, !name.isEmpty,
                      let viewing = ATHLTHPassedPlaceImportance.viewingMeters(
                        name: name, fromSightCategory: sights
                      )
                else { continue }
                // Never a place to eat, shop or sleep, whatever it is called.
                if let category = item.pointOfInterestCategory, [
                    MKPointOfInterestCategory.restaurant, .cafe, .bakery, .store, .foodMarket,
                    .hotel, .nightlife, .gasStation, .parking, .pharmacy, .bank
                ].contains(category) { continue }
                let point = item.placemark.coordinate
                guard center.distance(from: CLLocation(
                    latitude: point.latitude, longitude: point.longitude)) <= 800
                else { continue }
                let place = ATHLTHPassedPlace(
                    name: name, latitude: point.latitude, longitude: point.longitude,
                    viewingMeters: viewing
                )
                found[place.id] = place
            }
        }

        let sights = MKLocalPointsOfInterestRequest(center: coordinate, radius: 600)
        sights.pointOfInterestFilter = MKPointOfInterestFilter(including: [
            .amusementPark, .aquarium, .castle, .fortress, .landmark, .museum,
            .nationalMonument, .nationalPark, .planetarium, .stadium, .theater, .zoo
        ])
        if let response = try? await MKLocalSearch(request: sights).start() {
            add(response.mapItems, sights: true)
        }
        // Apple has no category for churches, so these are searched by name.
        let queries = norwegian ? ["domkirke", "kirke", "slott festning"]
            : ["cathedral", "church", "castle fortress"]
        for query in queries {
            guard !Task.isCancelled else { break }
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.resultTypes = .pointOfInterest
            request.region = MKCoordinateRegion(
                center: coordinate, latitudinalMeters: 1_200, longitudinalMeters: 1_200
            )
            if let response = try? await MKLocalSearch(request: request).start() {
                add(response.mapItems, sights: false)
            }
        }
        return Array(found.values)
    }
}
