import MapKit
import Observation
import SwiftUI

/// Finds routes by name among those already on the phone.
enum ExploreMapSearchPolicy {
    static let minimumPlaceTerm = 2

    static func term(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Titles that start with the text come first, then the rest.
    static func matches(_ routes: [TrainingRoute], query: String, limit: Int = 6) -> [TrainingRoute] {
        let term = term(query)
        guard !term.isEmpty else { return [] }
        let found = routes.filter { $0.title.localizedStandardContains(term) }
        let options: String.CompareOptions = [.anchored, .caseInsensitive]
        let first = found.filter { $0.title.range(of: term, options: options) != nil }
        let rest = found.filter { $0.title.range(of: term, options: options) == nil }
        return Array((first + rest).prefix(limit))
    }
}

/// Place search in Apple Maps. Typing alone never sends anything: the text can
/// be the name of a private route. It is sent when the athlete asks for places.
@MainActor
@Observable
final class ExploreMapPlaceSearch {
    enum Phase {
        case idle, searching, failed
        case found([MKMapItem])
    }

    private(set) var phase = Phase.idle
    @ObservationIgnored private var task: Task<Void, Never>?

    func reset() {
        task?.cancel()
        task = nil
        if case .idle = phase { return }
        phase = .idle
    }

    func search(_ query: String, near region: MKCoordinateRegion?) {
        let term = ExploreMapSearchPolicy.term(query)
        task?.cancel()
        guard term.count >= ExploreMapSearchPolicy.minimumPlaceTerm else {
            phase = .idle
            return
        }
        phase = .searching
        task = Task {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = term
            if let region { request.region = region }
            request.resultTypes = [.address, .pointOfInterest]
            do {
                let result = try await MKLocalSearch(request: request).start()
                guard !Task.isCancelled else { return }
                phase = .found(Array(result.mapItems.prefix(8)))
            } catch {
                guard !Task.isCancelled else { return }
                // Apple reports "nothing found" as an error.
                phase = (error as? MKError)?.code == .placemarkNotFound ? .found([]) : .failed
            }
        }
    }
}

/// The hits above the search field. Only as tall as its content, and it
/// scrolls when the keyboard leaves less room.
struct ExploreMapSearchResults: View {
    let query: String
    let routes: [TrainingRoute]
    let places: ExploreMapPlaceSearch.Phase
    let allowsPlaces: Bool
    let compared: [TrainingRoute]
    let onRoute: (TrainingRoute) -> Void
    let onCompare: (TrainingRoute) -> Void
    let onSearchPlaces: () -> Void
    let onPlace: (MKMapItem) -> Void

    var body: some View {
        ViewThatFits(in: .vertical) {
            rows
            ScrollView { rows }
                .scrollDismissesKeyboard(.interactively)
        }
        .frame(maxHeight: 330)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("athlth-explore-search-results")
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !compared.isEmpty { ExploreMapSearchComparison(routes: compared) }
            ForEach(routes, id: \.id) { route in
                ExploreMapSearchRouteRow(
                    route: route,
                    isCompared: compared.contains { $0.id == route.id },
                    canCompare: compared.count < 2,
                    onOpen: { onRoute(route) }, onCompare: { onCompare(route) })
            }
            if routes.isEmpty {
                note(ATHLTHLocalization.choose(
                    english: "No routes with that name", norwegian: "Ingen ruter med det navnet"))
            }
            placeRows
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var placeRows: some View {
        switch places {
        case .idle:
            if allowsPlaces, query.count >= ExploreMapSearchPolicy.minimumPlaceTerm {
                Button(action: onSearchPlaces) {
                    ExploreMapSearchRowLabel(
                        icon: "magnifyingglass",
                        title: ATHLTHLocalization.choose(
                            english: "Search for places: “\(query)”", norwegian: "Søk etter stedet «\(query)»"),
                        detail: nil)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("athlth-explore-search-places")
            }
        case .searching:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(ATHLTHLocalization.choose(english: "Searching for places…", norwegian: "Søker etter steder…"))
                    .font(.footnote)
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
        case .failed:
            Button(action: onSearchPlaces) {
                ExploreMapSearchRowLabel(
                    icon: "arrow.clockwise",
                    title: ATHLTHLocalization.choose(
                        english: "Place search failed. Try again", norwegian: "Stedssøket feilet. Prøv igjen"),
                    detail: nil)
            }
            .buttonStyle(.plain)
        case .found(let items):
            if items.isEmpty {
                note(ATHLTHLocalization.choose(english: "No places found", norwegian: "Ingen steder funnet"))
            }
            ForEach(Array(items.enumerated()), id: \.offset) { entry in
                Button { onPlace(entry.element) } label: {
                    ExploreMapSearchRowLabel(
                        icon: "mappin",
                        title: entry.element.name ?? ATHLTHLocalization.choose(english: "Place", norwegian: "Sted"),
                        detail: entry.element.placemark.title)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(ATHLTHTheme.mutedText)
            .padding(.horizontal, 10)
            .frame(minHeight: 40)
    }
}

private struct ExploreMapSearchRowLabel: View {
    let icon: String
    let title: String
    let detail: String?

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ATHLTHTheme.primaryText)
                .frame(width: 32, height: 32)
                .background(ExploreMapInnerFill.field, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.primaryText)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.leading, 6)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct ExploreMapSearchRouteRow: View {
    let route: TrainingRoute
    let isCompared: Bool
    let canCompare: Bool
    let onOpen: () -> Void
    let onCompare: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onOpen) {
                ExploreMapSearchRowLabel(
                    icon: "point.topleft.down.to.point.bottomright.curvepath",
                    title: route.title,
                    detail: ATHLTHMetricText.kilometers(route.distanceKilometers))
            }
            .buttonStyle(.plain)
            Button(action: onCompare) {
                Image(systemName: isCompared ? "checkmark.circle.fill" : "plus.circle")
                    .foregroundStyle(ATHLTHTheme.primaryText.opacity(isCompared ? 1 : 0.6))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isCompared && !canCompare)
            .accessibilityLabel(
                ATHLTHLocalization.choose(english: "Compare route", norwegian: "Sammenlign rute") + " " + route.title)
            .accessibilityAddTraits(isCompared ? .isSelected : [])
        }
    }
}

/// Up to two routes next to each other.
private struct ExploreMapSearchComparison: View {
    let routes: [TrainingRoute]

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(routes, id: \.id) { route in
                VStack(alignment: .leading, spacing: 2) {
                    Text(route.title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.primaryText)
                        .lineLimit(2)
                    ForEach(facts(route), id: \.self) { fact in
                        Text(fact).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                .font(.caption)
                .foregroundStyle(ATHLTHTheme.mutedText)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(ExploreMapInnerFill.field, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.bottom, 6)
    }

    private func facts(_ route: TrainingRoute) -> [String] {
        var facts = [ATHLTHMetricText.kilometers(route.distanceKilometers)]
        if let climb = route.elevationGainMeters { facts[0] += " · \(Int(climb.rounded())) hm" }
        facts.append(ATHLTHRouteDetailsPolicy.shape(route).label)
        if let surface = ATHLTHRouteDetailsPolicy.compactSurfaceLabel(route.surfacePercentages ?? [:]) {
            facts.append(surface)
        }
        if let time = ATHLTHExploreRouteMapPolicy.estimatedTimes(
            distanceKilometers: route.distanceKilometers, publicWalkSeconds: nil, publicRunSeconds: nil) {
            let run = Int((time.run / 60).rounded()), walk = Int((time.walk / 60).rounded())
            facts.append(ATHLTHLocalization.choose(
                english: "Run ~\(run) min · Walk ~\(walk) min", norwegian: "Løp ~\(run) min · Gå ~\(walk) min"))
        }
        return facts
    }
}
