import SwiftUI

/// The photo behind the sign-in screen, lit up from black.
struct OnboardingIntroRoom: ViewModifier, Animatable {
    var time: Double

    nonisolated var animatableData: Double {
        get { time }
        set { time = newValue }
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(
                OnboardingIntro.roomScale(time),
                anchor: UnitPoint(x: 0.5, y: 0.42)
            )
            .brightness(-OnboardingIntro.roomDarkness(time))
            .opacity(OnboardingIntro.roomOpacity(time))
    }
}
