import SwiftUI

/// The Competition card: four lanes, four light trails and a finish line.
/// Measured from the right edge, so the track looks the same on every width.
struct ATHLTHCompetitionTrackArtwork: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasArrived = false

    private struct Runner {
        let lane: Int
        /// Distance from the right edge of the card.
        let trailing: CGFloat
        let color: Color
    }

    private static let gold = Color(red: 0.93, green: 0.76, blue: 0.45)
    private static let ice = Color(red: 0.62, green: 0.80, blue: 0.97)
    private static let glow = Color(red: 0.30, green: 0.44, blue: 0.60)

    private static let runners = [
        Runner(lane: 0, trailing: 104, color: ice),
        Runner(lane: 1, trailing: 77, color: gold),
        Runner(lane: 2, trailing: 122, color: ice),
        Runner(lane: 3, trailing: 94, color: ice)
    ]

    private static let laneWidth: CGFloat = 17.7
    private static let outerLane: CGFloat = 354
    private static let trailLength: CGFloat = 110

    var body: some View {
        GeometryReader { card in
            let size = card.size
            let bend = Self.bendCenter(in: size)
            ZStack {
                RadialGradient(
                    colors: [Self.glow.opacity(0.75), Self.glow.opacity(0)],
                    center: UnitPoint(x: (size.width - 112) / max(size.width, 1), y: 0.48),
                    startRadius: 0, endRadius: 143)
                ZStack {
                    Canvas { context, size in Self.drawTrack(context, size) }
                    Canvas { context, size in Self.drawRunners(context, size) }
                        // Turning around the middle of the bend keeps every
                        // runner in its own lane.
                        .rotationEffect(
                            .degrees(hasArrived || reduceMotion ? 0 : -6),
                            anchor: UnitPoint(
                                x: bend.x / max(size.width, 1), y: bend.y / max(size.height, 1)))
                        .opacity(hasArrived || reduceMotion ? 1 : 0)
                }
                // The text stays on plain blue.
                .mask {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: 172)
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 48)
                        Color.black
                    }
                }
            }
        }
        .onAppear {
            guard !hasArrived else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.9)) { hasArrived = true }
        }
    }

    private static func bendCenter(in size: CGSize) -> CGPoint {
        CGPoint(x: size.width - 85, y: size.height / 2 + 325)
    }

    private static func arc(
        _ center: CGPoint, radius: CGFloat, from startX: CGFloat, to endX: CGFloat
    ) -> Path {
        func angle(_ x: CGFloat) -> Angle {
            let share = min(max((x - center.x) / radius, -1), 1)
            return .radians(Double(asin(share)) - .pi / 2)
        }
        var path = Path()
        path.addArc(
            center: center, radius: radius,
            startAngle: angle(startX), endAngle: angle(endX), clockwise: false)
        return path
    }

    private static func drawTrack(_ context: GraphicsContext, _ size: CGSize) {
        let center = bendCenter(in: size)
        let outerEdge = outerLane + laneWidth / 2
        let lines = Gradient(stops: [
            .init(color: .white.opacity(0), location: 0),
            .init(color: .white.opacity(0.32), location: 0.35),
            .init(color: .white.opacity(0.32), location: 0.8),
            .init(color: .white.opacity(0.05), location: 1)
        ])
        for line in 0...4 {
            context.stroke(
                arc(center, radius: outerEdge - laneWidth * CGFloat(line),
                    from: size.width - 260, to: size.width + 10),
                with: .linearGradient(
                    lines,
                    startPoint: CGPoint(x: size.width - 238, y: 0),
                    endPoint: CGPoint(x: size.width, y: 0)),
                lineWidth: 0.7)
        }

        // The finish line: two squares wide, two squares for each lane.
        let square = laneWidth / 2
        let step = Double(square * 0.8 / outerLane)
        let finish = Double(asin((85 - 49) / outerLane)) - .pi / 2
        for row in 0..<8 {
            let outer = outerEdge - CGFloat(row) * square
            for column in 0..<2 {
                let start = finish + Double(column) * step
                var path = Path()
                path.addArc(
                    center: center, radius: outer,
                    startAngle: .radians(start), endAngle: .radians(start + step), clockwise: false)
                path.addArc(
                    center: center, radius: outer - square,
                    startAngle: .radians(start + step), endAngle: .radians(start), clockwise: true)
                path.closeSubpath()
                let isLight = (row + column) % 2 == 1
                context.fill(path, with: .color(.white.opacity(isLight ? 0.9 : 0.13)))
            }
        }
    }

    private static func drawRunners(_ context: GraphicsContext, _ size: CGSize) {
        let center = bendCenter(in: size)
        for runner in runners {
            let radius = outerLane - laneWidth * CGFloat(runner.lane)
            let x = size.width - runner.trailing
            let y = center.y - (radius * radius - (x - center.x) * (x - center.x)).squareRoot()
            let trail = arc(center, radius: radius, from: x - trailLength, to: x)
            let layers: [(width: CGFloat, opacity: Double)] = [(10, 0.10), (6, 0.18), (2.7, 0.95)]
            for layer in layers {
                context.stroke(
                    trail,
                    with: .linearGradient(
                        Gradient(colors: [runner.color.opacity(0), runner.color.opacity(layer.opacity)]),
                        startPoint: CGPoint(x: x - trailLength, y: 0),
                        endPoint: CGPoint(x: x, y: 0)),
                    lineWidth: layer.width)
            }
            func dot(_ radius: CGFloat, _ color: Color) {
                let box = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: box), with: .color(color))
            }
            dot(8, runner.color.opacity(0.12))
            dot(5.7, runner.color.opacity(0.25))
            dot(3.4, .white)
        }
    }
}
