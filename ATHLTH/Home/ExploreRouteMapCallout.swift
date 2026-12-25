import SwiftUI

/// A ring on the route with a label that points at it: start, finish or turn.
/// The label slides sideways near the edge of the map and is never cut off.
struct ExploreRouteMapCallout: View {
    let icon: String
    let title: String
    var detail: String?
    var isDark = true
    var isAbove = true
    /// Where the point stands on screen, when the map knows it.
    var screenX: CGFloat?
    var mapWidth: CGFloat = 0

    private static let width: CGFloat = 320
    private static let edgeMargin: CGFloat = 8

    private var fill: Color { isDark ? ATHLTHTheme.accentDeep : .white }
    private var ink: Color { isDark ? .white : ATHLTHTheme.primaryText }

    private var side: Alignment {
        guard let screenX, mapWidth > 0 else { return .center }
        if screenX < 104 { return .leading }
        return screenX > mapWidth - 104 ? .trailing : .center
    }

    /// Room between the frame and the label, so that it starts at the edge of the map.
    private var inset: CGFloat {
        guard let screenX, side != .center else { return 0 }
        let distance = side == .leading ? screenX : mapWidth - screenX
        return Self.width / 2 - max(distance - Self.edgeMargin, 20)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2)
                .fill(fill)
                .frame(width: 11, height: 11)
                .rotationEffect(.degrees(45))
                .offset(y: isAbove ? -20 : 20)
            label
                .padding(side == .trailing ? .trailing : .leading, inset)
                .frame(maxWidth: .infinity, alignment: side)
                .offset(y: isAbove ? -34 : 34)
            Circle()
                .fill(.white)
                .strokeBorder(ATHLTHTheme.accentDeep, lineWidth: 4.5)
                .frame(width: 16, height: 16)
                .padding(2)
                .background(.white, in: Circle())
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
        }
        .frame(width: Self.width, height: 108)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, detail].compactMap { $0 }.joined(separator: ", "))
    }

    private var label: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.footnote.weight(.semibold))
            Text(title)
                .font(.footnote.weight(.semibold))
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(ink.opacity(0.72))
            }
        }
        .foregroundStyle(ink)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 12)
        .frame(height: 31)
        .background(fill, in: Capsule())
        .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
    }
}
