import SwiftUI

enum ATHLTHBrandSize {
    case compact
    case watch
    case standard

    var markWidth: CGFloat {
        switch self {
        case .compact: return 30
        case .watch: return 36
        case .standard: return 48
        }
    }

    var markHeight: CGFloat {
        switch self {
        case .compact: return 22
        case .watch: return 26
        case .standard: return 34
        }
    }

    var wordmarkSize: CGFloat {
        switch self {
        case .compact: return 12
        case .watch: return 11
        case .standard: return 15
        }
    }

    var tracking: CGFloat {
        switch self {
        case .compact: return 3.2
        case .watch: return 3.0
        case .standard: return 4.2
        }
    }
}

/// The official ATHLTH mark, traced from the app icon. Every place that draws
/// the mark uses this one form: app, widgets, watch app and watch face.
struct ATHLTHMarkShape: Shape {
    static let aspectRatio: CGFloat = 1.3147

    private static let outlines: [[(CGFloat, CGFloat)]] = [
        [
            (0.4399, 0.5349), (0.4393, 0.5512), (0.4399, 0.5600), (0.4428, 0.5725), (0.5620, 0.9528),
            (0.5683, 0.9674), (0.5776, 0.9812), (0.5884, 0.9912), (0.6024, 0.9983), (0.6090, 1.0000),
            (0.6236, 1.0000), (0.6303, 0.9983), (0.6437, 0.9916), (0.6580, 0.9783), (0.6672, 0.9645),
            (0.7476, 0.8186), (0.7619, 0.7994), (0.7772, 0.7865), (0.7950, 0.7777), (0.8121, 0.7743),
            (0.9647, 0.7739), (0.9790, 0.7677), (0.9863, 0.7610), (0.9949, 0.7472), (0.9990, 0.7342),
            (1.0000, 0.7259), (0.9990, 0.7096), (0.9965, 0.7008), (0.9921, 0.6912), (0.9873, 0.6845),
            (0.9806, 0.6782), (0.9746, 0.6745), (0.9644, 0.6711), (0.7661, 0.6707), (0.7483, 0.6711),
            (0.7384, 0.6728), (0.7244, 0.6778), (0.7098, 0.6866), (0.6923, 0.7033), (0.6790, 0.7225),
            (0.6319, 0.8111), (0.6297, 0.8132), (0.5413, 0.5240), (0.5321, 0.5040), (0.5200, 0.4902),
            (0.5140, 0.4856), (0.5038, 0.4806), (0.4978, 0.4789), (0.4847, 0.4789), (0.4784, 0.4806),
            (0.4679, 0.4860), (0.4565, 0.4964), (0.4463, 0.5127)
        ],
        [
            (0.5359, 0.0171), (0.5254, 0.0075), (0.5159, 0.0025), (0.5038, 0.0000), (0.4914, 0.0008),
            (0.4819, 0.0046), (0.4743, 0.0096), (0.4657, 0.0180), (0.4580, 0.0293), (0.4085, 0.1442),
            (0.2057, 0.6348), (0.1974, 0.6490), (0.1882, 0.6598), (0.1815, 0.6653), (0.1710, 0.6711),
            (0.1608, 0.6740), (0.0388, 0.6745), (0.0302, 0.6761), (0.0219, 0.6799), (0.0143, 0.6862),
            (0.0076, 0.6949), (0.0038, 0.7029), (0.0000, 0.7175), (0.0000, 0.7326), (0.0013, 0.7392),
            (0.0064, 0.7534), (0.0118, 0.7618), (0.0219, 0.7710), (0.0350, 0.7760), (0.2165, 0.7760),
            (0.2263, 0.7743), (0.2422, 0.7689), (0.2565, 0.7606), (0.2676, 0.7509), (0.2816, 0.7338),
            (0.2918, 0.7146), (0.4676, 0.2908), (0.4746, 0.2804), (0.4800, 0.2750), (0.4882, 0.2700),
            (0.4949, 0.2679), (0.5041, 0.2679), (0.5168, 0.2733), (0.5270, 0.2842), (0.5327, 0.2946),
            (0.6357, 0.5792), (0.6421, 0.5934), (0.6516, 0.6076), (0.6589, 0.6151), (0.6691, 0.6218),
            (0.6863, 0.6268), (0.7721, 0.6264), (0.7117, 0.4609), (0.6097, 0.1910), (0.5474, 0.0355),
            (0.5426, 0.0263)
        ]
    ]

    /// Keeps the proportions of the logo and centers it in the given space.
    func path(in rect: CGRect) -> Path {
        let width = min(rect.width, rect.height * Self.aspectRatio)
        let height = width / Self.aspectRatio
        let origin = CGPoint(x: rect.midX - width / 2, y: rect.midY - height / 2)
        var path = Path()
        for outline in Self.outlines {
            for (index, point) in outline.enumerated() {
                let target = CGPoint(x: origin.x + point.0 * width, y: origin.y + point.1 * height)
                if index == 0 { path.move(to: target) } else { path.addLine(to: target) }
            }
            path.closeSubpath()
        }
        return path
    }
}

struct ATHLTHBrandMark: View {
    var size: ATHLTHBrandSize = .standard
    var showTagline = false
    var wordmarkWeight: Font.Weight = .black

    var body: some View {
        VStack(spacing: size == .watch ? 2 : 3) {
            ATHLTHMarkShape()
                .fill(Color.primary)
                .frame(
                    width:
                        size.markWidth,
                    height:
                        size.markHeight
                )
            .accessibilityHidden(true)

            Text("ATHLTH")
                .font(.system(size: size.wordmarkSize, weight: wordmarkWeight))
                .tracking(size.tracking)
                .lineLimit(1)
                .fixedSize()

            if showTagline {
                Text("PROGRESS LIVES HERE.")
                    .font(.system(size: 6.5, weight: .semibold))
                    .tracking(1.55)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ATHLTH")
    }
}
