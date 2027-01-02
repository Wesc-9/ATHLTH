import CoreLocation
import MapKit

/// Which Apple Maps results count as a training place.
/// Categories are not language. A gym, hall, track or stadium counts
/// whether the sign is Norwegian, English or only a chain name.
/// Text queries only catch facilities Apple has not filed under a category,
/// and a rural search still has to look past the nearest village.
enum ATHLTHNearbyTrainingPlacePolicy {
    static let radiiMeters: [CLLocationDistance] = [25_000, 50_000, 100_000]
    /// MKLocalPointsOfInterestRequest rejects a radius above this.
    static let pointOfInterestRadiusCap: CLLocationDistance = 10_000
    /// The card shows the nearest places. The rest stay behind See more.
    static let inlineLimit = 8
    /// Bilingual on purpose. Searching only "treningssenter" hides the
    /// hall, the track and the stadium whose names are not that word.
    static let nameQueries = [
        "gym",
        "treningssenter",
        "sports hall",
        "idrettshall",
        "athletics track",
        "friidrettsbane",
        "stadium",
        "stadion",
        "idrettsanlegg",
        "svømmehall"
    ]

    static let trainingCategories: Set<MKPointOfInterestCategory> = [
        .fitnessCenter, .stadium, .swimming,
        .tennis, .basketball, .soccer, .volleyball,
        .rockClimbing, .skatePark
    ]
    /// Food, shops and hotels are not training places, whatever they are called.
    static let excludedCategories: Set<MKPointOfInterestCategory> = [
        .restaurant, .cafe, .bakery, .store, .foodMarket, .hotel,
        .nightlife, .gasStation, .parking, .pharmacy, .bank
    ]

    /// Folded so "svømmehall" matches "svom" and "Athletics" matches "athletic".
    static let nameHints = [
        "trening", "gym", "fitness", "idrett", "sats", "svom", "swim",
        "klatre", "climb", "crossfit", "stadion", "stadium", "arena",
        "athletic", "anlegg", "sports hall", "sports center", "sports centre",
        "skoyte", "ice rink", "skating"
    ]

    static func looksLikeTrainingPlace(_ name: String) -> Bool {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "nb"))
            .replacingOccurrences(of: "ø", with: "o")
            .replacingOccurrences(of: "æ", with: "ae")
            .replacingOccurrences(of: "å", with: "a")
        return nameHints.contains { folded.range(of: $0) != nil }
    }

    /// A fitness center counts even when the name is only the chain.
    /// A café called something with "trening" does not.
    /// A category search is trusted when Apple returns the place without
    /// repeating the category, so the list is not limited to Norwegian words.
    static func accepts(
        name: String,
        category: MKPointOfInterestCategory?,
        fromCategorySearch: Bool = false
    ) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if let category, excludedCategories.contains(category) { return false }
        if let category, trainingCategories.contains(category) { return true }
        if fromCategorySearch, category == nil { return true }
        return looksLikeTrainingPlace(trimmed)
    }

    /// An empty ring is not the answer while a wider ring is still left.
    static func shouldWiden(foundInRing: Int, ring: Int, ringCount: Int = radiiMeters.count) -> Bool {
        foundInRing == 0 && ring + 1 < ringCount
    }
}

/// One search ring shared by the short list and "See more".
enum ATHLTHNearbyTrainingPlaceSearch {
    struct Outcome {
        var items: [MKMapItem]
        var answered: Bool
    }

    @MainActor
    static func collect(
        around anchor: CLLocationCoordinate2D,
        radius: CLLocationDistance,
        excluding seen: Set<String> = []
    ) async -> Outcome {
        var found: [MKMapItem] = []
        var trustedCategory: Set<ObjectIdentifier> = []
        var answered = false

        func take(_ result: Result<MKLocalSearch.Response, Error>, categorySearch: Bool) {
            switch result {
            case .success(let response):
                if categorySearch {
                    for item in response.mapItems {
                        trustedCategory.insert(ObjectIdentifier(item))
                    }
                }
                found += response.mapItems
                answered = true
            case .failure(let error):
                if let mapError = error as? MKError, mapError.code == .placemarkNotFound {
                    answered = true
                }
            }
        }

        let poiRadius = min(max(radius, 1), ATHLTHNearbyTrainingPlacePolicy.pointOfInterestRadiusCap)
        let sights = MKLocalPointsOfInterestRequest(center: anchor, radius: poiRadius)
        sights.pointOfInterestFilter = MKPointOfInterestFilter(including: Array(
            ATHLTHNearbyTrainingPlacePolicy.trainingCategories
        ))
        let poiResult: Result<MKLocalSearch.Response, Error>
        do {
            poiResult = .success(try await MKLocalSearch(request: sights).start())
        } catch {
            poiResult = .failure(error)
        }
        guard !Task.isCancelled else { return Outcome(items: [], answered: answered) }
        take(poiResult, categorySearch: true)

        let region = MKCoordinateRegion(center: anchor, latitudinalMeters: radius * 2, longitudinalMeters: radius * 2)
        for query in ATHLTHNearbyTrainingPlacePolicy.nameQueries {
            guard !Task.isCancelled else { return Outcome(items: [], answered: answered) }
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            // Do not restrict this to point-of-interest results. That filter
            // drops halls and tracks Apple has not filed under one category.
            request.region = region
            let named: Result<MKLocalSearch.Response, Error>
            do {
                named = .success(try await MKLocalSearch(request: request).start())
            } catch {
                named = .failure(error)
            }
            take(named, categorySearch: false)
        }

        let origin = CLLocation(latitude: anchor.latitude, longitude: anchor.longitude)
        var used = seen
        let kept = found.filter { item in
            let point = item.placemark.coordinate
            guard CLLocationCoordinate2DIsValid(point) else { return false }
            guard origin.distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude)) <= radius
            else { return false }
            guard ATHLTHNearbyTrainingPlacePolicy.accepts(
                name: item.name ?? "",
                category: item.pointOfInterestCategory,
                fromCategorySearch: trustedCategory.contains(ObjectIdentifier(item))
            ) else { return false }
            return used.insert(Self.key(item)).inserted
        }.sorted {
            origin.distance(from: CLLocation(latitude: $0.placemark.coordinate.latitude, longitude: $0.placemark.coordinate.longitude))
                < origin.distance(from: CLLocation(latitude: $1.placemark.coordinate.latitude, longitude: $1.placemark.coordinate.longitude))
        }
        return Outcome(items: kept, answered: answered)
    }

    static func key(_ item: MKMapItem) -> String {
        (item.name ?? "").lowercased() + "|" + (item.placemark.title ?? "").lowercased()
    }
}
