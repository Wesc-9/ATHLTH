import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// One point of a route while its image is being made. Kept in memory only:
/// positions never leave the phone unless the athlete exports a drawing.
struct ATHLTHShareRoutePoint: Equatable, Sendable {
    let latitude: Double
    let longitude: Double
    var altitude: Double? = nil
    /// 0 is the slowest and 1 the fastest part of this workout.
    var effort: Double? = nil

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

/// Built once when the recording is loaded, not each time a page is drawn.
struct ATHLTHShareRoute: Equatable, Sendable {
    static let maximumPoints = 300
    /// The whole recording, from start to finish.
    let points: [ATHLTHShareRoutePoint]
    /// False for a published route, which may have been shortened back then.
    let isComplete: Bool

    init(published: [CLLocationCoordinate2D]) {
        let valid = published.filter(CLLocationCoordinate2DIsValid)
            .map { ATHLTHShareRoutePoint(latitude: $0.latitude, longitude: $0.longitude) }
        points = valid.count >= 2 ? Self.sampled(valid) : []
        isComplete = false
    }

    init(_ recording: [CLLocation]) {
        let valid = recording.filter { CLLocationCoordinate2DIsValid($0.coordinate) }
        guard valid.count >= 2 else { points = []; isComplete = false; return }
        let efforts = Self.efforts(valid)
        points = Self.sampled(valid.enumerated().map { index, location in
            ATHLTHShareRoutePoint(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
                altitude: location.verticalAccuracy > 0 && location.altitude.isFinite ? location.altitude : nil,
                effort: efforts?[index])
        })
        isComplete = true
    }

    static func sampled(_ points: [ATHLTHShareRoutePoint]) -> [ATHLTHShareRoutePoint] {
        guard points.count > maximumPoints, let last = points.last else { return points }
        let step = Int(ceil(Double(points.count) / Double(maximumPoints - 1)))
        var result = stride(from: 0, to: points.count, by: step).map { points[$0] }
        if result.last != last { result.append(last) }
        return result
    }

    /// Smoothed speed, compared only with the rest of the same workout. Nil
    /// when the route has no times or the speed was even.
    static func efforts(_ route: [CLLocation]) -> [Double]? {
        guard route.count >= 10, let first = route.first, let last = route.last,
              last.timestamp.timeIntervalSince(first.timestamp) >= 60 else { return nil }
        var distance = [0.0]
        distance.reserveCapacity(route.count)
        for (a, b) in zip(route, route.dropFirst()) {
            guard b.timestamp >= a.timestamp else { return nil }
            distance.append(distance[distance.count - 1] + b.distance(from: a))
        }
        var low = 0, high = 0
        let speeds = route.indices.map { index -> Double in
            let time = route[index].timestamp
            while time.timeIntervalSince(route[low].timestamp) > 15 { low += 1 }
            high = max(high, index)
            while high + 1 < route.count, route[high + 1].timestamp.timeIntervalSince(time) <= 15 { high += 1 }
            let seconds = route[high].timestamp.timeIntervalSince(route[low].timestamp)
            return seconds > 0 ? (distance[high] - distance[low]) / seconds : 0
        }
        // Stops and GPS jumps must not decide the scale.
        let sorted = speeds.sorted()
        let slow = sorted[Int(Double(sorted.count - 1) * 0.08)], fast = sorted[Int(Double(sorted.count - 1) * 0.94)]
        guard fast.isFinite, slow.isFinite, fast - slow >= 0.15 else { return nil }
        return speeds.map { min(max(($0 - slow) / (fast - slow), 0), 1) }
    }
}

/// Calm blue to warm red, the same scale in drawings and on the map.
enum ATHLTHShareEffortColor {
    private static let stops: [(at: Double, red: Double, green: Double, blue: Double)] = [
        (0, 0.25, 0.56, 1), (0.36, 0.16, 0.80, 0.74), (0.66, 0.99, 0.79, 0.24), (1, 1, 0.35, 0.21)
    ]
    static let route = UIColor(red: 1, green: 0.35, blue: 0.21, alpha: 1)

    static func components(_ value: Double) -> (red: Double, green: Double, blue: Double) {
        let value = min(max(value.isFinite ? value : 0, 0), 1)
        guard let upper = stops.firstIndex(where: { $0.at >= value }), upper > 0 else {
            return (stops[0].red, stops[0].green, stops[0].blue)
        }
        let a = stops[upper - 1], b = stops[upper], t = (value - a.at) / (b.at - a.at)
        return (a.red + (b.red - a.red) * t, a.green + (b.green - a.green) * t, a.blue + (b.blue - a.blue) * t)
    }
    static func color(_ value: Double) -> Color {
        let c = components(value)
        return Color(red: c.red, green: c.green, blue: c.blue)
    }
    static func uiColor(_ value: Double) -> UIColor {
        let c = components(value)
        return UIColor(red: c.red, green: c.green, blue: c.blue, alpha: 1)
    }
    static var gradient: LinearGradient {
        LinearGradient(stops: stops.map { .init(color: Color(red: $0.red, green: $0.green, blue: $0.blue), location: $0.at) },
                       startPoint: .leading, endPoint: .trailing)
    }
}

enum ATHLTHShareRouteStyle: String, CaseIterable, Identifiable, Sendable {
    case none, line, pace, relief, map
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return ATHLTHLocalization.choose(english: "None", norwegian: "Ingen")
        case .line: return ATHLTHLocalization.choose(english: "Line", norwegian: "Strek")
        case .pace: return ATHLTHLocalization.choose(english: "Pace", norwegian: "Tempo")
        case .relief: return "3D"
        case .map: return ATHLTHLocalization.choose(english: "Map", norwegian: "Kart")
        }
    }
    var size: CGSize {
        switch self {
        case .none: return .zero
        case .map: return CGSize(width: 310, height: 180)
        case .line, .pace, .relief: return CGSize(width: 290, height: 150)
        }
    }

    /// Only what this route can show. Colors need recorded times.
    static func available(for points: [ATHLTHShareRoutePoint]) -> [Self] {
        guard points.count >= 2 else { return [] }
        return allCases.filter { $0 != .pace || points.contains { $0.effort != nil } }
    }
}

/// The route as part of the text overlay, without any background of its own.
struct ATHLTHShareRouteArt: View, Equatable {
    let points: [ATHLTHShareRoutePoint]
    let style: ATHLTHShareRouteStyle
    let ink: ATHLTHWorkoutShareInk
    var map: UIImage? = nil
    /// Small previews need a relatively thicker line.
    var weight: CGFloat = 1

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.points == rhs.points && lhs.style == rhs.style && lhs.ink == rhs.ink &&
            lhs.map === rhs.map && lhs.weight == rhs.weight
    }

    var body: some View {
        Group {
            switch style {
            case .none:
                EmptyView()
            case .map:
                if let map { Image(uiImage: map).resizable() } else { Color.clear }
            case .line, .pace, .relief:
                Canvas { context, size in
                    if style == .relief { drawRelief(in: &context, size: size) }
                    else { drawFlat(in: &context, size: size) }
                }
            }
        }
        .frame(width: style.size.width, height: style.size.height)
        .accessibilityHidden(true)
    }

    private func stroke(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width * weight, lineCap: .round, lineJoin: .round)
    }

    private func color(_ index: Int) -> Color {
        guard style != .line, let a = points[index].effort, let b = points[index + 1].effort else { return ink.color }
        return ATHLTHShareEffortColor.color((a + b) / 2)
    }

    private func drawFlat(in context: inout GraphicsContext, size: CGSize) {
        let line = ATHLTHOfflineLiveRouteProjection.project(planned: [], recorded: points.map(\.coordinate),
            position: nil, size: size, follow: false).recorded
        guard line.count == points.count, line.count >= 2 else { return }
        if style == .line {
            context.stroke(Path { $0.addLines(line) }, with: .color(ink.color), style: stroke(3.6))
        } else {
            for index in 0..<(line.count - 1) {
                context.stroke(Path { $0.move(to: line[index]); $0.addLine(to: line[index + 1]) },
                               with: .color(color(index)), style: stroke(4.6))
            }
        }
    }

    struct Relief: Equatable {
        let base: [CGPoint]
        let top: [CGPoint]
    }

    /// The route seen from the side. The wall follows the recorded height, or
    /// is even when no height was recorded.
    static func relief(_ points: [ATHLTHShareRoutePoint], size: CGSize) -> Relief? {
        let flat = ATHLTHOfflineLiveRouteProjection.project(planned: [], recorded: points.map(\.coordinate),
            position: nil, size: CGSize(width: 300, height: 300), follow: false).recorded
        guard flat.count == points.count, flat.count >= 2 else { return nil }
        let angle = -24.0 * Double.pi / 180
        let c = CGFloat(cos(angle)), s = CGFloat(sin(angle))
        let tilted = flat.map { point -> CGPoint in
            let x = point.x - 150, y = point.y - 150
            return CGPoint(x: x * c - y * s, y: (x * s + y * c) * 0.5)
        }
        let altitudes = points.compactMap(\.altitude)
        let low = altitudes.min() ?? 0, range = (altitudes.max() ?? 0) - low
        let measured = altitudes.count == points.count && range >= 8
        let heights = points.map { point -> CGFloat in
            guard measured, let altitude = point.altitude else { return 24 }
            return 12 + 36 * CGFloat((altitude - low) / max(range, 30))
        }
        let minX = tilted.map(\.x).min() ?? 0, maxX = tilted.map(\.x).max() ?? 0
        let minY = tilted.map(\.y).min() ?? 0, maxY = tilted.map(\.y).max() ?? 0
        let wall: CGFloat = 50, inset: CGFloat = 7
        let scale = min((size.width - inset * 2) / max(maxX - minX, 1), (size.height - wall - inset * 2) / max(maxY - minY, 1))
        let base = tilted.map { point in
            CGPoint(x: size.width / 2 + (point.x - (minX + maxX) / 2) * scale,
                    y: wall + inset + (size.height - wall - inset * 2) / 2 + (point.y - (minY + maxY) / 2) * scale)
        }
        return Relief(base: base, top: zip(base, heights).map { CGPoint(x: $0.x, y: $0.y - $1) })
    }

    private func drawRelief(in context: inout GraphicsContext, size: CGSize) {
        guard let shape = Self.relief(points, size: size) else { return }
        // Draw the far side first, so the near side covers it.
        let order = (0..<(shape.base.count - 1)).sorted {
            shape.base[$0].y + shape.base[$0 + 1].y < shape.base[$1].y + shape.base[$1 + 1].y
        }
        for index in order {
            let tint = color(index)
            let a = shape.base[index], b = shape.base[index + 1], c = shape.top[index + 1], d = shape.top[index]
            let wall = Path { $0.addLines([a, b, c, d]); $0.closeSubpath() }
            context.fill(wall, with: .linearGradient(Gradient(colors: [tint.opacity(0.62), tint.opacity(0.05)]),
                startPoint: CGPoint(x: (c.x + d.x) / 2, y: min(c.y, d.y)), endPoint: CGPoint(x: (a.x + b.x) / 2, y: max(a.y, b.y))))
            context.stroke(Path { $0.move(to: d); $0.addLine(to: c) }, with: .color(tint), style: stroke(3.4))
        }
    }
}

/// A map picture and where the route is on it.
struct ATHLTHShareMap: Sendable {
    let image: UIImage
    let line: [CGPoint]
}

/// A real Apple map with the route on it, either as a card that melts into the
/// athlete's own photo or as the whole story.
@MainActor
enum ATHLTHShareMapRenderer {
    enum Kind: String, Sendable {
        case card, story
        /// The story map without the route, which the video draws itself.
        case video
        var size: CGSize { self == .card ? ATHLTHShareRouteStyle.map.size : CGSize(width: 360, height: 640) }
        /// The part of the picture that the route has to fit inside.
        var routeArea: CGRect {
            self == .card ? CGRect(x: 40, y: 32, width: 230, height: 116) : CGRect(x: 44, y: 92, width: 272, height: 262)
        }
    }

    private nonisolated static let scale: CGFloat = 3

    /// The map around the route, with the route inside `routeArea`.
    nonisolated static func mapRect(for coordinates: [CLLocationCoordinate2D], kind: Kind) -> MKMapRect? {
        let points = coordinates.filter(CLLocationCoordinate2DIsValid).map { MKMapPoint($0) }
        guard points.count >= 2, let first = points.first else { return nil }
        var bounds = MKMapRect(origin: first, size: MKMapSize(width: 0, height: 0))
        for point in points { bounds = bounds.union(MKMapRect(origin: point, size: MKMapSize(width: 0, height: 0))) }
        guard bounds.width < MKMapSize.world.width / 2 else { return nil }
        let area = kind.routeArea
        let shortest = 300 * MKMapPointsPerMeterAtLatitude(coordinates[0].latitude)
        let unit = max(max(bounds.width, shortest) / Double(area.width), bounds.height / Double(area.height))
        return MKMapRect(x: bounds.midX - Double(area.midX) * unit, y: bounds.midY - Double(area.midY) * unit,
                         width: Double(kind.size.width) * unit, height: Double(kind.size.height) * unit)
    }

    /// Kilometers along the route. Only used when the whole route is shown.
    nonisolated static func kilometerMarks(_ points: [ATHLTHShareRoutePoint]) -> [(index: Int, kilometer: Int)] {
        var total = 0.0
        var reached: [(index: Int, kilometer: Int)] = []
        for index in points.indices.dropFirst() {
            // Measured like the recorded distance. Projected map points came up
            // short enough to drop the last mark of a route just past it.
            let previous = points[index - 1], point = points[index]
            total += CLLocation(latitude: point.latitude, longitude: point.longitude)
                .distance(from: CLLocation(latitude: previous.latitude, longitude: previous.longitude))
            let kilometer = Int(total / 1_000)
            if kilometer > (reached.last?.kilometer ?? 0) { reached.append((index, kilometer)) }
        }
        guard let last = reached.last?.kilometer else { return [] }
        let step = last <= 8 ? 1 : last <= 25 ? 5 : 10
        return reached.filter { $0.kilometer.isMultiple(of: step) }
    }

    static func image(points: [ATHLTHShareRoutePoint], kind: Kind, satellite: Bool, showsEnds: Bool) async -> ATHLTHShareMap? {
        guard let rect = mapRect(for: points.map(\.coordinate), kind: kind) else { return nil }
        let options = MKMapSnapshotter.Options()
        options.mapRect = rect
        options.size = kind.size
        options.traitCollection = UITraitCollection { traits in
            traits.userInterfaceStyle = .light
            traits.displayScale = scale
        }
        if satellite {
            options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        } else {
            let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .default)
            configuration.pointOfInterestFilter = .excludingAll
            options.preferredConfiguration = configuration
        }
        guard let snapshot = try? await MKMapSnapshotter(options: options).start(), !Task.isCancelled else { return nil }
        let background = snapshot.image
        let line = points.map { snapshot.point(for: $0.coordinate) }
        // Drawing the full size picture takes a moment; keep the page responsive.
        let image = await Task.detached(priority: .userInitiated) {
            draw(background, line: line, points: points, kind: kind, satellite: satellite, showsEnds: showsEnds)
        }.value
        return image.map { ATHLTHShareMap(image: $0, line: line) }
    }

    private nonisolated static func draw(_ background: UIImage, line: [CGPoint], points: [ATHLTHShareRoutePoint],
                                         kind: Kind, satellite: Bool, showsEnds: Bool) -> UIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = kind != .card
        let size = kind.size
        let result = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            background.draw(in: CGRect(origin: .zero, size: size))
            let context = renderer.cgContext
            context.setLineCap(.round)
            context.setLineJoin(.round)
            let width: CGFloat = kind == .card ? 4 : 5.2
            if kind != .video {
            context.addLines(between: line)
            context.setShadow(offset: CGSize(width: 0, height: 1.5), blur: 5, color: UIColor.black.withAlphaComponent(0.35).cgColor)
            context.setStrokeColor(UIColor.white.cgColor)
            context.setLineWidth(width + 3.4)
            context.strokePath()
            context.setShadow(offset: .zero, blur: 0, color: nil)
            context.setLineWidth(width)
            for index in 0..<max(0, line.count - 1) {
                var color = ATHLTHShareEffortColor.route
                if let a = points[index].effort, let b = points[index + 1].effort { color = ATHLTHShareEffortColor.uiColor((a + b) / 2) }
                context.setStrokeColor(color.cgColor)
                context.move(to: line[index])
                context.addLine(to: line[index + 1])
                context.strokePath()
            }
            // A shortened route must not look as if it starts where the line does.
            if showsEnds, let first = line.first, let last = line.last {
                for mark in kilometerMarks(points) { drawMark(String(mark.kilometer), at: line[mark.index], context: context) }
                drawEnd(first, fill: .white, ring: UIColor(red: 0.10, green: 0.18, blue: 0.27, alpha: 1), context: context)
                drawEnd(last, fill: UIColor(red: 0.10, green: 0.18, blue: 0.27, alpha: 1), ring: .white, context: context)
            }
            }
            let credit = NSAttributedString(string: "Apple Maps", attributes: [
                .font: UIFont.systemFont(ofSize: 7.5, weight: .medium),
                .foregroundColor: (kind != .card || satellite ? UIColor.white : UIColor.darkGray).withAlphaComponent(0.8)
            ])
            let creditSize = credit.size()
            credit.draw(at: kind == .card
                ? CGPoint(x: size.width - creditSize.width - 34, y: size.height - creditSize.height - 24)
                : CGPoint(x: 18, y: size.height - creditSize.height - 14))
        }
        return kind == .card ? feathered(result) : result
    }

    private nonisolated static func drawEnd(_ point: CGPoint, fill: UIColor, ring: UIColor, context: CGContext) {
        context.setFillColor(ring.cgColor)
        context.fillEllipse(in: CGRect(x: point.x - 6.5, y: point.y - 6.5, width: 13, height: 13))
        context.setFillColor(fill.cgColor)
        context.fillEllipse(in: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8))
    }

    private nonisolated static func drawMark(_ text: String, at point: CGPoint, context: CGContext) {
        let bounds = CGRect(x: point.x - 7, y: point.y - 7, width: 14, height: 14)
        context.setFillColor(UIColor.white.cgColor)
        context.fillEllipse(in: bounds)
        let label = NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: 7.5, weight: .bold),
            .foregroundColor: UIColor(red: 0.10, green: 0.18, blue: 0.27, alpha: 1)
        ])
        let size = label.size()
        label.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }

    /// Fades the edges to nothing, so the map has no frame on top of a photo.
    nonisolated static func feathered(_ image: UIImage) -> UIImage? {
        guard let source = image.cgImage else { return nil }
        let width = source.width, height = source.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let result = pixels.withUnsafeMutableBytes { bytes -> CGImage? in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
            let short = Double(min(width, height))
            let feather = short * 0.17, radius = short * 0.42
            let halfWidth = Double(width) / 2, halfHeight = Double(height) / 2
            for row in 0..<height {
                let dy = abs(Double(row) + 0.5 - halfHeight) - (halfHeight - radius)
                for column in 0..<width {
                    let dx = abs(Double(column) + 0.5 - halfWidth) - (halfWidth - radius)
                    let outsideX = max(dx, 0), outsideY = max(dy, 0)
                    let edge = (outsideX * outsideX + outsideY * outsideY).squareRoot() + min(max(dx, dy), 0) - radius
                    let t = min(max(-edge / feather, 0), 1)
                    guard t < 1 else { continue }
                    let alpha = t * t * (3 - 2 * t)
                    let index = (row * width + column) * 4
                    for channel in 0..<4 { bytes[index + channel] = UInt8(Double(bytes[index + channel]) * alpha) }
                }
            }
            return context.makeImage()
        }
        return result.map { UIImage(cgImage: $0, scale: image.scale, orientation: .up) }
    }
}
