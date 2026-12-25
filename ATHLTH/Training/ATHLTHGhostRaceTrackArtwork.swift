import SwiftUI

/// The Ghost Race card, a sibling of `ATHLTHCompetitionTrackArtwork`: a runner
/// with his own ghost right behind, on the same blue light and faint lanes.
/// Measured from the right edge, so it looks the same on every width.
struct ATHLTHGhostRaceTrackArtwork: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasArrived = false

    private static let ice = Color(red: 0.62, green: 0.80, blue: 0.97)
    private static let glow = Color(red: 0.30, green: 0.44, blue: 0.60)
    /// The pair stands this far from the right edge, measured to its left side.
    private static let runnersInset: CGFloat = 162
    private static let runnersSize = CGSize(width: 116.5, height: 128.5)

    var body: some View {
        let isInPlace = hasArrived || reduceMotion
        GeometryReader { card in
            let size = card.size
            ZStack(alignment: .topLeading) {
                RadialGradient(
                    colors: [Self.glow.opacity(0.75), Self.glow.opacity(0)],
                    center: UnitPoint(x: (size.width - 112) / max(size.width, 1), y: 0.48),
                    startRadius: 0, endRadius: 143)
                ZStack(alignment: .topLeading) {
                    Canvas { context, size in Self.drawLanes(context, size) }
                    Canvas { context, size in Self.drawSpeedLines(context, size) }
                        .opacity(isInPlace ? 1 : 0)
                        .offset(x: isInPlace ? 0 : -40)
                    Image("GhostRaceRunners")
                        .resizable()
                        .frame(width: Self.runnersSize.width, height: Self.runnersSize.height)
                        .offset(x: size.width - Self.runnersInset + (isInPlace ? 0 : -22), y: 5)
                        .opacity(isInPlace ? 1 : 0)
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                // The text stays on plain blue.
                .mask {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: 196)
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 54)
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

    /// The lanes of the Competition card, fainter behind the two runners.
    private static func drawLanes(_ context: GraphicsContext, _ size: CGSize) {
        let center = CGPoint(x: size.width - 85, y: size.height / 2 + 325)
        for lane in 0...4 {
            var path = Path()
            path.addArc(
                center: center, radius: 362.85 - 17.7 * CGFloat(lane),
                startAngle: .radians(-.pi / 2 - 0.56), endAngle: .radians(-.pi / 2 + 0.3),
                clockwise: false)
            context.stroke(path, with: .color(.white.opacity(0.17)), lineWidth: 0.7)
        }
    }

    /// Each line ends behind the ghost, at the height where it meets the body.
    private static func drawSpeedLines(_ context: GraphicsContext, _ size: CGSize) {
        let left = size.width - runnersInset
        let lines: [(y: CGFloat, length: CGFloat, end: CGFloat, opacity: Double)] = [
            (13, 52, 50, 0.55), (22.5, 66, 52, 0.85), (33, 44, 38, 0.5),
            (43.5, 74, 30, 0.8), (56, 46, 14, 0.55), (69.5, 62, 32, 0.65)
        ]
        for line in lines {
            let end = CGPoint(x: left + line.end, y: line.y)
            let start = CGPoint(x: end.x - line.length, y: line.y)
            var path = Path()
            path.move(to: start)
            path.addLine(to: end)
            let layers: [(width: CGFloat, share: Double)] = [(5, 0.14), (1.3, 1)]
            for layer in layers {
                context.stroke(
                    path,
                    with: .linearGradient(
                        Gradient(colors: [ice.opacity(0), ice.opacity(line.opacity * layer.share)]),
                        startPoint: start, endPoint: end),
                    lineWidth: layer.width)
            }
        }
    }
}
