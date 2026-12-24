import SwiftUI

/// A text or a group of buttons that comes in during the opening. It cannot be
/// tapped before it can be seen.
struct OnboardingIntroReveal: ViewModifier, Animatable {
    var time: Double
    let interval: ClosedRange<Double>
    var rise: CGFloat = 0

    nonisolated var animatableData: Double {
        get { time }
        set { time = newValue }
    }

    func body(content: Content) -> some View {
        let shown = OnboardingIntro.easeOut(
            OnboardingIntro.progress(time, interval.lowerBound, interval.upperBound),
            power: rise > 0 ? 3 : 2
        )
        content
            .opacity(shown)
            .offset(y: rise * (1 - shown))
            .allowsHitTesting(shown > 0.5)
    }
}
