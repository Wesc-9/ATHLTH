import SwiftUI

enum RouteCardPresentation {
    static func endpoints(start: String?, finish: String?, title: String? = nil) -> String? {
        let from = ATHLTHRouteEndpointAddressPresentation.usableStoredName(start)
        let to = ATHLTHRouteEndpointAddressPresentation.usableStoredName(finish)
        let place = ATHLTHRouteHeroPresentation.endpointSubtitle(start: from, finish: to) ?? from ?? to
        if let title, let place,
           place.localizedCaseInsensitiveCompare(title.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame {
            return nil
        }
        return place
    }

    static func distance(_ km: Double) -> String {
        guard km.isFinite, km > 0 else { return "–" }
        if km < 1 { return max(1, (km * 1000).rounded()).formatted(.number.precision(.fractionLength(0))) + " m" }
        return km.formatted(.number.precision(.fractionLength(1))) + " km"
    }

    static func climb(_ meters: Double?) -> String? {
        guard let meters, meters.isFinite, meters >= 0 else { return nil }
        return meters.formatted(.number.precision(.fractionLength(0))) + ATHLTHLocalization.choose(english: " m", norwegian: " hm")
    }

    static func duration(_ km: Double, pace: Double) -> String {
        let raw = (km * pace).rounded()
        guard km > 0, pace > 0, let rounded = Int(exactly: raw) else { return "–" }
        let minutes = max(1, rounded)
        guard minutes >= 60 else { return "\(minutes) min" }
        let hour = ATHLTHLocalization.choose(english: "h", norwegian: "t")
        let hours = "\(minutes / 60) \(hour)"
        return minutes % 60 == 0 ? hours : hours + " \(minutes % 60) min"
    }

    static func documentedShape(_ raw: String?) -> ATHLTHRouteDetailsPolicy.Shape? {
        switch raw?.lowercased() {
        case "loop", "circuit": return .loop
        case "out-and-back", "out_and_back", "return": return .outAndBack
        case "point-to-point", "point_to_point", "linear": return .pointToPoint
        default: return nil
        }
    }
}

extension View {
    func routeLibrarySurface(inset: CGFloat = 10) -> some View {
        let shape = RoundedRectangle(cornerRadius: 21, style: .continuous)
        return padding(inset)
            .background(ATHLTHPlanDesign.surface, in: shape)
            .overlay { shape.strokeBorder(ATHLTHPlanDesign.outline.opacity(0.65), lineWidth: 0.8)
                .allowsHitTesting(false) }
            .shadow(color: .black.opacity(0.035), radius: 6, y: 3)
    }
}

/// Keep the expensive geometry classification local to the visible card.
struct RouteCardTerrain: View {
    let route: TrainingRoute?
    let metadata: PublicTrailRecord?
    let fallback: String
    var expanded = false
    private struct Key: Equatable {
        let id: UUID
        let coordinates: [RouteCoordinate]
        let source: String?
    }
    @State private var memo = ATHLTHProjectionMemo<Key, ATHLTHRouteDetailsPolicy.Shape>()

    private var direction: ATHLTHRouteDetailsPolicy.Shape? {
        if let known = RouteCardPresentation.documentedShape(metadata?.routeShape) { return known }
        guard let route, route.coordinates.count >= 2 else { return nil }
        return memo.value(for: Key(id: route.id, coordinates: route.coordinates, source: route.routeSource)) {
            ATHLTHRouteDetailsPolicy.shape(route)
        }
    }

    private var ground: String? {
        if let label = ATHLTHRouteDetailsPolicy.compactSurfaceLabel(route?.surfacePercentages ?? [:]) {
            return label
        }
        guard let metadata else { return nil }
        if metadata.source == "kartverket_turrutebasen" {
            return ATHLTHRouteDetailsPolicy.kartverketSurfaceLabel(metadata.surfaceSummary)
        }
        let labels = ATHLTHRouteSurface.allCases.filter {
            ATHLTHRouteBrowseCriteria.documentedSurface(metadata.surfaceSummary, matches: $0, kartverket: false)
        }.map(\.title)
        return labels.isEmpty ? nil : labels.joined(separator: " / ")
    }

    var body: some View {
        let shape = direction
        let detail = [shape?.label, ground].compactMap { $0 }.joined(separator: " · ")
        let symbol = shape == .loop ? "arrow.triangle.2.circlepath" :
            (shape == .outAndBack ? "arrow.left.arrow.right" : "point.topleft.down.to.point.bottomright.curvepath")
        if !expanded || !detail.isEmpty {
            HStack(spacing: 5) {
                if shape != nil || !detail.isEmpty {
                    Image(systemName: shape == nil ? "road.lanes" : symbol).accessibilityHidden(true)
                }
                Text(detail.isEmpty ? fallback : detail)
                    .lineLimit(expanded ? 2 : 1)
                    .minimumScaleFactor(0.85)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(ATHLTHPlanDesign.accentInk)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct RouteCardHeading: View {
    let title: String
    let start: String?
    let finish: String?
    var large = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(large ? .title2 : .headline, design: .serif).weight(.semibold))
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(large ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
            if let place = RouteCardPresentation.endpoints(start: start, finish: finish, title: title) {
                Text(place).font(.caption).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .lineLimit(large ? 2 : 1)
            }
        }
        .padding(.trailing, large ? 20 : 0)
        .frame(maxWidth: .infinity, minHeight: large ? 44 : nil, alignment: .leading)
        .overlay(alignment: .trailing) {
            if large {
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }
}

struct RouteCardNumbers: View {
    let km: Double
    let gain: Double?
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) { values }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 3) { values }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
    @ViewBuilder private var values: some View {
        Text(RouteCardPresentation.distance(km))
            .font(.system(.subheadline, design: .rounded).weight(.bold))
            .foregroundStyle(ATHLTHPlanDesign.ink)
        if let climb = RouteCardPresentation.climb(gain) {
            Label(climb, systemImage: "mountain.2")
                .font(.caption.weight(.medium)).foregroundStyle(ATHLTHPlanDesign.secondaryInk)
        }
    }
}

struct RouteCardMapHeader: View {
    let route: TrainingRoute
    let scrolling: Bool
    let proximity: Double?
    var body: some View {
        RouteMapSnapshotThumbnail(route: route, height: 208, allowsLiveSnapshot: !scrolling)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
            .overlay(alignment: .bottomTrailing) {
                HStack {
                    if let proximity, proximity.isFinite, proximity >= 0 {
                        let distance = proximity < 0.05 ? ATHLTHLocalization.choose(english: "At start", norwegian: "Ved start")
                            : RouteCardPresentation.distance(proximity) + ATHLTHLocalization.choose(english: " to start", norwegian: " til start")
                        Label(distance, systemImage: "location.fill")
                            .font(.caption.weight(.semibold)).lineLimit(1)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(.regularMaterial, in: Capsule())
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 36, height: 36).background(.regularMaterial, in: Circle())
                }
                .foregroundStyle(ATHLTHPlanDesign.ink).padding(10)
            }
            .contentShape(Rectangle())
    }
}


/// One compact, readable metric surface for both Routes and My Routes.
/// Estimates are based on the calling screen's existing pace calculation.
/// This view does not calculate, save or change the underlying route.
struct ATHLTHRouteMetricRibbon: View {
    let kilometers: Double
    let estimatedWalk: String
    let estimatedRun: String

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            metric(
                title: ATHLTHLocalization.choose(
                    english: "DISTANCE", norwegian: "DISTANSE"
                ),
                value: RouteCardPresentation.distance(kilometers),
                symbol: "point.topleft.down.to.point.bottomright.curvepath"
            )
            if !typeSize.isAccessibilitySize { Divider().frame(height: 34) }
            metric(
                title: ATHLTHLocalization.choose(
                    english: "EST. WALK", norwegian: "EST. GANGE"
                ),
                value: estimatedWalk, symbol: "figure.walk"
            )
            if !typeSize.isAccessibilitySize { Divider().frame(height: 34) }
            metric(
                title: ATHLTHLocalization.choose(
                    english: "EST. RUN", norwegian: "EST. LØPING"
                ),
                value: estimatedRun, symbol: "figure.run"
            )
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 3)
        .background(ATHLTHPlanDesign.selectedSurface.opacity(0.65),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func metric(title: String, value: String, symbol: String) -> some View {
        VStack(spacing: 5) {
            Label(title, systemImage: symbol)
                .font(.caption2.weight(.semibold))
                .tracking(0.1)
                .foregroundStyle(ATHLTHPlanDesign.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(value)
                .font(.system(.subheadline, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(ATHLTHPlanDesign.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }
}
