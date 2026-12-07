import MapKit
import SwiftUI

struct WatchRouteDetailView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let route: WatchRouteTransfer
    @State private var directionsRequest: WatchWalkingDirectionsRequest?

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    private var coordinates: [CLLocationCoordinate2D] {
        route.points
            .sorted { $0.sequence < $1.sequence }
            .map {
                CLLocationCoordinate2D(
                    latitude: $0.latitude,
                    longitude: $0.longitude
                )
            }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                routeMap

                VStack(alignment: .leading, spacing: 3) {
                    Text(route.title)
                        .font(.headline)
                        .foregroundStyle(WatchTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)

                    Text(tr("Ready on Apple Watch", "Klar på Apple Watch"))
                        .font(.caption2)
                        .foregroundStyle(WatchTheme.textSecondary)
                }

                let metricLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 4))
                metricLayout {
                    metric(
                        icon: "point.topleft.down.to.point.bottomright.curvepath",
                        value: route.distanceKilometers.isFinite && route.distanceKilometers >= 0
                            ? route.distanceKilometers.formatted(.number.precision(.fractionLength(1))) + " km" : "—",
                        label: tr("Distance", "Distanse")
                    )

                    Divider()

                    if let elevation = route.elevationGainMeters, elevation.isFinite, elevation >= 0 {
                        metric(
                            icon: "mountain.2",
                            value: elevation.formatted(.number.precision(.fractionLength(0))) + " m",
                            label: tr("Elevation", "Høydemeter")
                        )
                    } else {
                        metric(
                            icon: "mountain.2",
                            value: "—",
                            label: tr("Elevation", "Høydemeter")
                        )
                    }
                }
                .padding(.vertical, 8)
                .watchSurface(radius: 16)

                NavigationLink {
                    WatchWorkoutStartView(route: route)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "play.fill")
                        Text(tr("Start Route", "Start rute"))
                            .font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .background(
                    WatchTheme.accentDeep,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )

                if #available(watchOS 26.0, *),
                   let start = coordinates.first,
                   CLLocationCoordinate2DIsValid(start) {
                    Button {
                        directionsRequest = WatchWalkingDirectionsRequest(destination: start, isRecovery: false, workoutRouteID: nil)
                    } label: {
                        Label(ATHLTHLocalization.choose(english: "Way to start", norwegian: "Veien til start"), systemImage: "location.north.line")
                            .font(.caption.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                Text(tr("Run or walk this route with live GPS, heart rate and distance.",
                        "Løp eller gå ruten med GPS, puls og distanse."))
                    .font(.caption2)
                    .foregroundStyle(WatchTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 10)
        }
        .background(WatchTheme.canvas.ignoresSafeArea())
        .navigationTitle(tr("Routes", "Ruter"))
        .sheet(item: $directionsRequest) { request in
            if #available(watchOS 26.0, *) {
                WatchWalkingDirectionsView(request: request)
            }
        }
    }

    @ViewBuilder
    private var routeMap: some View {
        if coordinates.count >= 2 {
            Map {
                MapPolyline(coordinates: coordinates)
                    .stroke(WatchTheme.green, lineWidth: 4)
            }
            .frame(height: 120)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(WatchTheme.border, lineWidth: 1)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "map")
                    .font(.title2)
                    .foregroundStyle(WatchTheme.green)

                Text(tr("Route unavailable", "Ruten er utilgjengelig"))
                    .font(.caption)
            }
            .frame(maxWidth: .infinity, minHeight: 100)
            .watchSurface()
        }
    }

    @ViewBuilder
    private func metric(
        icon: String,
        value: String,
        label: String
    ) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(WatchTheme.green)

            Text(value)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(WatchTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            Text(label)
                .font(.caption2)
                .foregroundStyle(WatchTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
