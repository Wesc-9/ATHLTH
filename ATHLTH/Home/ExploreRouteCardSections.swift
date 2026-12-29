import CoreLocation
import SwiftUI

// The parts of the route card in Explore. Each part is its own small view:
// the card sits inside MapReader, where one deep generic type crashed build 167.

/// One of the headline numbers of a route.
struct ExploreRouteStat: Identifiable {
    let label: String
    let value: String
    var unit = ""

    var id: String { label }
}

struct ExploreRouteStatsRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let stats: [ExploreRouteStat]

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) { cells }
        } else {
            HStack(alignment: .top, spacing: 8) { cells }
        }
    }

    private var cells: some View {
        ForEach(stats) { stat in
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(stat.value)
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(ATHLTHTheme.primaryText)
                    Text(stat.unit)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(ATHLTHTheme.mutedText)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                Text(stat.label)
                    .font(.caption)
                    .foregroundStyle(ATHLTHTheme.mutedText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Public, friends or private, next to the athlete who made the route.
struct ExploreRouteVisibilityBadge: View {
    let visibility: ProfileVisibility

    private var icon: String {
        switch visibility {
        case .publicProfile: "globe"
        case .friends: "person.2"
        case .privateOnly: "lock"
        }
    }

    var body: some View {
        Label(visibility.title, systemImage: icon)
            .labelStyle(.titleAndIcon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(ATHLTHTheme.accent)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(ATHLTHTheme.accent.opacity(0.08), in: Capsule())
            .accessibilityLabel(ATHLTHLocalization.choose(
                english: "Visibility: ", norwegian: "Synlighet: ") + visibility.title)
    }
}

/// A heading with its explanation on the same line, or below when it is long.
private struct ExploreRouteSectionHeading: View {
    let title: String
    let detail: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                heading
                Spacer(minLength: 0)
                explanation.lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 2) {
                heading
                explanation.fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var heading: some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(ATHLTHTheme.primaryText)
    }

    private var explanation: some View {
        Text(detail)
            .font(.caption)
            .foregroundStyle(ATHLTHTheme.mutedText)
    }
}

/// The whole trip from start to finish, with the turn marked on the way.
/// Without elevation data the line is flat and thin: no hills are made up.
struct ExploreRouteJourneySection: View {
    let title: String
    let detail: String
    let samples: [Double]
    /// Share of the distance where the route turns back.
    var turnFraction: Double?
    var turnText: String?

    private var hasProfile: Bool { samples.count >= 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ExploreRouteSectionHeading(title: title, detail: detail)
            GeometryReader { geometry in
                let size = geometry.size
                ZStack(alignment: .topLeading) {
                    if hasProfile {
                        ExploreRouteProfileCurve(samples: samples, closed: true)
                            .fill(LinearGradient(
                                colors: [ATHLTHTheme.accent.opacity(0.24), ATHLTHTheme.accent.opacity(0.02)],
                                startPoint: .top, endPoint: .bottom))
                    }
                    ExploreRouteProfileCurve(samples: samples, closed: false)
                        .stroke(ATHLTHTheme.accent, style: StrokeStyle(
                            lineWidth: hasProfile ? 2.2 : 1.6, lineCap: .round, lineJoin: .round))
                    if let turnFraction {
                        let turn = ExploreRouteProfileCurve.point(samples, at: turnFraction, in: size)
                        if hasProfile {
                            Path { path in
                                path.move(to: turn)
                                path.addLine(to: CGPoint(x: turn.x, y: size.height + 2))
                            }
                            .stroke(ATHLTHTheme.accent, style: StrokeStyle(
                                lineWidth: 1.3, lineCap: .round, dash: [1, 3.4]))
                        }
                        dot.position(turn)
                    }
                    dot.position(ExploreRouteProfileCurve.point(samples, at: 0, in: size))
                    dot.position(ExploreRouteProfileCurve.point(samples, at: 1, in: size))
                }
            }
            .frame(height: hasProfile ? 40 : 12)
            .padding(.horizontal, 4)
            .accessibilityHidden(true)
            HStack(spacing: 8) {
                Text("Start")
                    .foregroundStyle(ATHLTHTheme.mutedText)
                Spacer(minLength: 0)
                if let turnText {
                    Label(turnText, systemImage: "arrow.uturn.backward")
                        .fontWeight(.semibold)
                        .foregroundStyle(ATHLTHTheme.primaryText)
                    Spacer(minLength: 0)
                }
                Text(ATHLTHLocalization.choose(english: "Finish", norwegian: "Mål"))
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
            .font(.caption)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityElement(children: .combine)
        }
    }

    private var dot: some View {
        Circle()
            .fill(.white)
            .strokeBorder(ATHLTHTheme.accentDeep, lineWidth: 2.4)
            .frame(width: 9, height: 9)
    }
}

private struct ExploreRouteProfileCurve: Shape {
    let samples: [Double]
    let closed: Bool

    /// Small bumps on a flat route stay small.
    private nonisolated static let minimumSpread = 12.0

    nonisolated static func point(_ samples: [Double], at fraction: Double, in size: CGSize) -> CGPoint {
        let share = min(max(fraction, 0), 1)
        let x = size.width * CGFloat(share)
        guard samples.count >= 2, let lowest = samples.min(), let highest = samples.max() else {
            return CGPoint(x: x, y: size.height / 2)
        }
        let position = share * Double(samples.count - 1)
        let index = min(Int(position), samples.count - 2)
        let height = samples[index] + (samples[index + 1] - samples[index]) * (position - Double(index))
        let spread = max(highest - lowest, minimumSpread)
        return CGPoint(x: x, y: size.height - 3 - (size.height - 9) * CGFloat((height - lowest) / spread))
    }

    nonisolated func path(in rect: CGRect) -> Path {
        let steps = max(samples.count - 1, 1)
        let points = (0...steps).map {
            Self.point(samples, at: Double($0) / Double(steps), in: rect.size)
        }
        var path = Path()
        path.move(to: points[0])
        // Through the middle of each step, so the line bends softly.
        for (a, b) in zip(points, points.dropFirst()) {
            path.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
        }
        path.addLine(to: points[points.count - 1])
        if closed {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}

/// What the route is made of. The bar needs shares given by the route's owner;
/// otherwise only the name of the surface is shown.
struct ExploreRouteSurfaceSection: View {
    struct Part: Identifiable {
        let id: String
        let title: String
        let percent: Int
        let color: Color
    }

    let parts: [Part]
    /// Used when no shares are known.
    let fallback: String

    static func parts(_ percentages: [String: Int]?) -> [Part] {
        let known = ATHLTHRouteDetailsPolicy.cleanedSurfaces(percentages ?? [:])
        guard !known.isEmpty else { return [] }
        var parts = ATHLTHRouteSurface.allCases.compactMap { surface -> Part? in
            guard let percent = known[surface.rawValue], percent > 0 else { return nil }
            return Part(id: surface.rawValue, title: surface.title, percent: percent, color: color(surface))
        }
        parts.sort { $0.percent > $1.percent }
        let missing = ATHLTHRouteDetailsPolicy.unclassifiedPercent(known)
        if missing > 0 {
            parts.append(Part(
                id: "unknown", title: ATHLTHLocalization.choose(english: "Unknown", norwegian: "Ukjent"),
                percent: missing, color: ATHLTHTheme.primaryText.opacity(0.14)))
        }
        return parts
    }

    private static func color(_ surface: ATHLTHRouteSurface) -> Color {
        switch surface {
        case .asphalt: ATHLTHTheme.accent
        case .gravel: Color(red: 0.58, green: 0.61, blue: 0.65)
        case .trail: ATHLTHTheme.vitality
        case .dirt: Color(red: 0.66, green: 0.56, blue: 0.42)
        case .track: Color(red: 0.71, green: 0.40, blue: 0.33)
        case .other: Color(red: 0.47, green: 0.49, blue: 0.62)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ExploreRouteSectionHeading(
                title: ATHLTHLocalization.choose(english: "Terrain", norwegian: "Terreng"),
                detail: parts.isEmpty
                    ? fallback
                    : parts.map { "\($0.title) \($0.percent) %" }.joined(separator: " · "))
            if !parts.isEmpty {
                GeometryReader { geometry in
                    let gaps = CGFloat(parts.count - 1) * 3
                    HStack(spacing: 3) {
                        ForEach(parts) { part in
                            Capsule()
                                .fill(part.color)
                                .frame(width: max(geometry.size.width - gaps, 0) * CGFloat(part.percent) / 100)
                        }
                    }
                }
                .frame(height: 7)
                .accessibilityHidden(true)
            }
        }
    }
}

/// How far away the start is, with weather and light there right now.
struct ExploreRouteStartRow: View {
    let distance: String?
    /// Nil for private routes: their position is never sent on its own.
    let weatherPoint: CLLocationCoordinate2D?
    let onConditions: () -> Void
    let onDirections: () -> Void

    @State private var weather: ATHLTHRouteStartWeather?

    private var pointKey: String {
        weatherPoint.map { "\($0.latitude),\($0.longitude)" } ?? ""
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onConditions) {
                HStack(spacing: 11) {
                    Image(systemName: "location.circle")
                        .font(.title3)
                        .foregroundStyle(ATHLTHTheme.accent)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(distance.map {
                            ATHLTHLocalization.choose(english: "\($0) to the start", norwegian: "\($0) til start")
                        } ?? ATHLTHLocalization.choose(english: "Start of the route", norwegian: "Starten på ruten"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ATHLTHTheme.primaryText)
                        // Always one line, so the card keeps its height.
                        HStack(spacing: 6) {
                            Text(weather?.summary ?? ATHLTHLocalization.choose(
                                english: "Weather and places along route", norwegian: "Vær og steder langs ruten"))
                            if weather != nil {
                                // Apple's mark belongs next to its weather.
                                Text(verbatim: ATHLTHAppleWeatherCredit.markText)
                                    .font(.caption2)
                                    .fixedSize()
                                    .accessibilityLabel("Apple Weather")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(ATHLTHLocalization.choose(
                english: "Shows weather and places along the route",
                norwegian: "Viser vær og steder langs ruten"))

            Button(action: onDirections) {
                Text(ATHLTHLocalization.choose(english: "Directions", norwegian: "Vis vei"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ATHLTHTheme.accent)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityHint(ATHLTHLocalization.choose(
                english: "Opens directions to the start in Apple Maps",
                norwegian: "Åpner veibeskrivelse til start i Apple Kart"))
        }
        .padding(.leading, 13)
        .padding(.trailing, 9)
        .padding(.vertical, 4)
        .background(ATHLTHTheme.accent.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .task(id: pointKey) {
            weather = nil
            guard let weatherPoint else { return }
            let loaded = await ATHLTHRouteStartWeatherLoader.load(near: weatherPoint)
            if !Task.isCancelled { weather = loaded }
        }
    }
}

/// One line for the record. The lists behind it are in the expanded card.
struct ExploreRouteBestTimeRow: View {
    enum Content {
        case loading
        case failed
        case none
        case mine(time: String, rank: Int?)
        case other(name: String, time: String, mine: String?, rank: Int?)
    }

    let content: Content
    let isWalking: Bool
    let isExpanded: Bool
    let onRetry: () -> Void
    let onExpand: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: "trophy")
                    .font(.body.weight(.medium))
                    .foregroundStyle(ATHLTHTheme.accent)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        (Text(title).fontWeight(.semibold).foregroundStyle(ATHLTHTheme.primaryText)
                            + Text(rankText).foregroundStyle(ATHLTHTheme.mutedText))
                            .font(.subheadline)
                        Spacer(minLength: 0)
                        if let time {
                            Text(time)
                                .font(.callout.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(ATHLTHTheme.primaryText)
                        }
                    }
                    if let personal {
                        Text(personal)
                            .font(.caption)
                            .foregroundStyle(ATHLTHTheme.mutedText)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                if case .loading = content {
                    ProgressView().controlSize(.small)
                } else if !isExpanded {
                    Image(systemName: "chevron.up")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(ATHLTHTheme.mutedText)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 13)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(isExpanded ? "" : ATHLTHLocalization.choose(
            english: "Shows all times and challenges", norwegian: "Viser alle tider og utfordringer"))
    }

    private func action() {
        if case .failed = content { onRetry() } else { onExpand() }
    }

    private var title: String {
        switch content {
        case .loading:
            ATHLTHLocalization.choose(english: "Getting times", norwegian: "Henter tider")
        case .failed:
            ATHLTHLocalization.choose(english: "Could not get times · Try again", norwegian: "Fikk ikke hentet tider · Prøv igjen")
        case .none:
            ATHLTHLocalization.choose(english: "No times yet", norwegian: "Ingen tider ennå")
        case .mine(_, let rank):
            if rank == 1 {
                isWalking
                    ? ATHLTHLocalization.choose(english: "You have the best walking time", norwegian: "Du har beste gangtid")
                    : ATHLTHLocalization.choose(english: "You have the best time", norwegian: "Du har beste tid")
            } else {
                ATHLTHLocalization.choose(english: "Your best time", norwegian: "Din beste tid")
            }
        case .other(let name, _, _, _):
            isWalking
                ? ATHLTHLocalization.choose(english: "Best walking time: \(name)", norwegian: "Beste gangtid: \(name)")
                : ATHLTHLocalization.choose(english: "Best time: \(name)", norwegian: "Beste tid: \(name)")
        }
    }

    private var rankText: String {
        if case .mine(_, let rank?) = content { return " · #\(rank)" }
        return ""
    }

    private var time: String? {
        switch content {
        case .mine(let time, _), .other(_, let time, _, _): time
        default: nil
        }
    }

    private var personal: String? {
        guard case .other(_, _, let mine?, let rank) = content else { return nil }
        return ATHLTHLocalization.choose(english: "Your best: \(mine)", norwegian: "Din beste: \(mine)")
            + (rank.map { " · #\($0)" } ?? "")
    }
}

/// Your latest pass and how much a public route is used. Shown when expanded.
struct ExploreRouteHistoryRow: View {
    let routeID: UUID
    let isTrail: Bool
    let account: UUID

    @State private var history = ATHLTHExploreRouteHistory()

    private var lines: [(icon: String, text: String)] {
        var lines: [(icon: String, text: String)] = []
        if let latest = history.latest {
            let walked = latest.activityType == "walking"
            let day = latest.startedAt.athlthText(.dateTime.day().month(.abbreviated).year())
            let clock = Duration.TimeFormatStyle(
                pattern: latest.durationSeconds >= 3_600 ? .hourMinuteSecond : .minuteSecond)
            let time = Duration.seconds(latest.durationSeconds.rounded()).formatted(clock)
            lines.append(("clock.arrow.circlepath", (walked
                ? ATHLTHLocalization.choose(english: "Last walked", norwegian: "Sist gått")
                : ATHLTHLocalization.choose(english: "Last run", norwegian: "Sist løpt"))
                + " \(day) · \(time)"))
        }
        if let popularity = history.popularity, popularity.totalAttempts > 0 {
            let total = popularity.totalAttempts, week = popularity.weeklyAttempts
            lines.append(("person.3", ATHLTHLocalization.choose(
                english: "Used \(total) times", norwegian: "Brukt \(total) ganger")
                + (week > 0 ? ATHLTHLocalization.choose(
                    english: " · \(week) this week", norwegian: " · \(week) denne uken") : "")))
        }
        return lines
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(lines, id: \.icon) { line in
                Label(line.text, systemImage: line.icon)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ATHLTHTheme.mutedText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: "\(routeID)|\(account)") {
            history = ATHLTHExploreRouteHistory()
            let loaded = await ATHLTHExploreRouteHistoryLoader.load(
                routeID: routeID, isTrail: isTrail, account: account)
            if !Task.isCancelled { history = loaded }
        }
    }
}

/// The two buttons at the bottom, and the challenges in the expanded card.
struct ExploreRouteActionLabel: View {
    let title: String
    let icon: String
    var isPrimary = false
    var iconTrailing = false

    var body: some View {
        HStack(spacing: 7) {
            if !iconTrailing { Image(systemName: icon).accessibilityHidden(true) }
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if iconTrailing { Image(systemName: icon).imageScale(.small).accessibilityHidden(true) }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(isPrimary ? .white : ATHLTHTheme.primaryText)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 46)
        .background(isPrimary ? ATHLTHTheme.primaryAction : ATHLTHTheme.accent.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 15))
    }
}

/// The same star, and the same favourites on the account, as in the libraries.
struct ExploreRouteFavoriteButton: View {
    @EnvironmentObject private var favorites: LibraryFavoritesStore
    let route: TrainingRoute
    /// Called with the new state, so the screen can keep its copy in step.
    var onToggle: (Bool) -> Void = { _ in }

    /// A saved copy may have been marked through the original route.
    private var itemID: String {
        if let source = route.sharedSourceRouteID?.uuidString, favorites.isFavorite(.route, itemID: source) {
            return source
        }
        return route.id.uuidString
    }

    var body: some View {
        let id = itemID
        let isFavorite = favorites.isFavorite(.route, itemID: id)
        Button {
            favorites.toggle(
                .route, itemID: id, title: route.title,
                subtitle: ATHLTHMetricText.kilometers(route.distanceKilometers), icon: "map.fill")
            onToggle(!isFavorite)
        } label: {
            Image(systemName: isFavorite ? "star.fill" : "star")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isFavorite ? ATHLTHTheme.premiumGold : ATHLTHTheme.mutedText)
                .frame(width: 30, height: 30)
                .background(Color.primary.opacity(0.055), in: Circle())
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isFavorite)
        .accessibilityLabel(isFavorite
            ? ATHLTHLocalization.choose(english: "Remove from favorites", norwegian: "Fjern fra favoritter")
            : ATHLTHLocalization.choose(english: "Add to favorites", norwegian: "Legg til i favoritter"))
        .accessibilityIdentifier("athlth-explore-route-favorite")
    }
}
