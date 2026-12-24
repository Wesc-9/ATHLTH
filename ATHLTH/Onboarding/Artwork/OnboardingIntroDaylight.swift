import SwiftUI

/// The white of the start image, which goes dark when the opening begins.
struct OnboardingIntroDaylight: View, Animatable {
    var time: Double

    nonisolated var animatableData: Double {
        get { time }
        set { time = newValue }
    }

    var body: some View {
        Color("LaunchBackground")
            .opacity(OnboardingIntro.daylight(time))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
