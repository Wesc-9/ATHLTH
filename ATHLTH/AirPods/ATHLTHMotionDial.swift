import SwiftUI

/// Follows the head live: up and down for a nod, side to side for a shake.
struct ATHLTHMotionDial: View {
    enum Track { case vertical, horizontal, both }

    /// Nil while the coach greets the athlete, and when the setup is over.
    let track: Track?
    let symbol: String
    let pitch: Double
    let yaw: Double
    let isActive: Bool

    /// About 34 degrees moves the ball all the way out.
    private static let fullTurn = 0.6
    private let size: CGFloat = 248
    private let ball: CGFloat = 58

    private var reach: CGFloat { (size - ball) / 2 - 18 }

    /// Looking down moves the ball down, turning right moves it right.
    private var position: CGSize {
        let across = min(max(-yaw / Self.fullTurn, -1), 1)
        let down = min(max(-pitch / Self.fullTurn, -1), 1)
        switch track {
        case .vertical: return CGSize(width: 0, height: down * reach)
        case .horizontal: return CGSize(width: across * reach, height: 0)
        case .both: return CGSize(width: across * reach, height: down * reach)
        case nil: return .zero
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(ATHLTHPlanDesign.surface)
            Circle()
                .strokeBorder(isActive ? ATHLTHTheme.premiumGold : ATHLTHPlanDesign.outline,
                              lineWidth: isActive ? 2.5 : 1)
            if let track {
                if track != .horizontal { rail(vertical: true) }
                if track != .vertical { rail(vertical: false) }
                Circle()
                    .fill(isActive ? ATHLTHTheme.primaryAction : ATHLTHTheme.mutedText.opacity(0.55))
                    .frame(width: ball, height: ball)
                    .offset(position)
                    .animation(.smooth(duration: 0.12), value: position)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 78, weight: .light))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.2), value: isActive)
        .accessibilityHidden(true)
    }

    private func rail(vertical: Bool) -> some View {
        Capsule()
            .fill(ATHLTHTheme.accentSoft)
            .frame(width: vertical ? ball + 12 : size - 36, height: vertical ? size - 36 : ball + 12)
    }
}
