import SwiftUI

/// The full-screen picture behind the first page. It follows the workout.
struct WatchHomeBackdrop: View {
    let kind: WatchWorkoutKind?

    private var photo: String? {
        switch kind {
        case .running, nil: "WatchHomeRunning"
        case .walking: "WatchHomeWalking"
        case .strength, .hiit, .functional: "WatchHomeStrength"
        case .cycling, .rowing, .stairClimbing, .yoga, .other: nil
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                WatchNightTheme.canvas
                if let photo {
                    Image(photo)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                } else if let kind {
                    // No picture of this activity: use its symbol instead of
                    // showing someone running.
                    LinearGradient(
                        colors: [WatchNightTheme.tile, WatchNightTheme.canvas],
                        startPoint: .top, endPoint: .bottom
                    )
                    Image(systemName: kind.systemImage)
                        .font(.system(size: proxy.size.width * 0.42, weight: .medium))
                        .foregroundStyle(.white.opacity(0.16))
                        .position(x: proxy.size.width * 0.62, y: proxy.size.height * 0.36)
                }
                // Dark at the top for the clock and at the bottom for the
                // button. WatchHomeTextShade follows the text itself.
                LinearGradient(
                    stops: [
                        .init(color: WatchNightTheme.canvas.opacity(0.70), location: 0),
                        .init(color: WatchNightTheme.canvas.opacity(0.14), location: 0.26),
                        .init(color: WatchNightTheme.canvas.opacity(0.16), location: 0.50),
                        .init(color: WatchNightTheme.canvas.opacity(0.80), location: 0.80),
                        .init(color: WatchNightTheme.canvas, location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Shade that starts just above the text, so one and two line titles are
/// equally easy to read on any picture.
struct WatchHomeTextShade: View {
    private let fade: CGFloat = 30

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [WatchNightTheme.canvas.opacity(0), WatchNightTheme.canvas.opacity(0.70)],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: fade)
            WatchNightTheme.canvas.opacity(0.70)
        }
        .padding(.top, -fade)
        .padding(.horizontal, -40)
        .padding(.bottom, -40)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
