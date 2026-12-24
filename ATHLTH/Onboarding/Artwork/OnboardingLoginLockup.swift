import SwiftUI

/// The official logo with the name under it, lit like the light strip in the
/// ceiling of the sign-in photo: warm white with a faint amber glow close to the
/// letters. During the opening it starts as the very small logo of the start image
/// and ends exactly here.
struct OnboardingLoginLockup: View, Animatable {
    var time: Double
    let scale: CGFloat
    /// The middle of the screen, measured from the top of the window.
    let screenMiddle: CGFloat

    nonisolated var animatableData: Double {
        get { time }
        set { time = newValue }
    }

    private struct Letter: Identifiable {
        let id: Int
        /// The part of the drawing that holds the letter, as a share of its width.
        let left: CGFloat
        let right: CGFloat
        /// From the middle of the drawing to the middle of the letter, in points.
        let fromMiddle: CGFloat
    }

    private static let letters: [Letter] = [
        Letter(id: 0, left: 0, right: 0.167, fromMiddle: -68.5),
        Letter(id: 1, left: 0.167, right: 0.334, fromMiddle: -40.6),
        Letter(id: 2, left: 0.334, right: 0.523, fromMiddle: -12),
        Letter(id: 3, left: 0.523, right: 0.682, fromMiddle: 17.6),
        Letter(id: 4, left: 0.682, right: 0.851, fromMiddle: 42),
        Letter(id: 5, left: 0.851, right: 1, fromMiddle: 70.6)
    ]

    /// The logo stands above this line and the name below it.
    private static let divider: CGFloat = 0.6
    private static let logoArea = CGRect(x: 0, y: 0, width: 1, height: divider)
    private static let nameArea = CGRect(x: 0, y: divider, width: 1, height: 1 - divider)
    /// The middle of the logo itself, which it grows around.
    private static let logoMiddle = UnitPoint(x: 0.5, y: 0.234)

    /// The logo is 46 of the 160 points the drawing is wide.
    private var startScale: Double {
        Double(ATHLTHLaunchView.markWidth / (46 * scale))
    }

    private var width: CGFloat { 160 * scale }
    private var height: CGFloat { 74.8 * scale }

    var body: some View {
        Group {
            if time >= OnboardingIntro.end {
                artwork
                    .foregroundStyle(OnboardingTheme.loginLight)
                    .background { glow(artwork) }
                    .transition(.identity)
            } else {
                GeometryReader { geometry in
                    let place = geometry.frame(in: .global).minY +
                        height * Self.logoMiddle.y

                    let left = CGFloat(1 - OnboardingIntro.travel(time))

                    ZStack {
                        opening
                            .scaleEffect(
                                OnboardingIntro.logoScale(time, from: startScale),
                                anchor: Self.logoMiddle
                            )
                            .opacity(1 - OnboardingIntro.daylight(time))
                        // The dark logo of the start image, in the same place.
                        Image("LaunchMark")
                            .position(
                                x: width * Self.logoMiddle.x,
                                y: height * Self.logoMiddle.y
                            )
                            .opacity(OnboardingIntro.daylight(time))
                    }
                    .frame(width: width, height: height)
                    .offset(y: (screenMiddle - place) * left)
                }
                .transition(.identity)
            }
        }
        .frame(width: width, height: height)
    }

    private var artwork: some View {
        Image("ATHLTHLoginLockup")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: width, height: height)
    }

    /// One part of the drawing, in its place.
    private func artwork(in area: CGRect) -> some View {
        artwork.mask(alignment: .topLeading) {
            Rectangle()
                .frame(width: area.width * width, height: area.height * height)
                .offset(x: area.minX * width, y: area.minY * height)
        }
    }

    private func glow(_ shape: some View) -> some View {
        ZStack {
            shape.blur(radius: 24 * scale).opacity(0.10)
            shape.blur(radius: 10 * scale).opacity(0.31)
            shape.blur(radius: 3 * scale).opacity(0.26)
        }
        .foregroundStyle(OnboardingTheme.loginGlow)
    }

    // MARK: The opening

    private var opening: some View {
        let light = OnboardingIntro.light(time)
        let name = OnboardingIntro.letter(time, stepsFromMiddle: 1.5)

        return ZStack {
            glow(artwork(in: Self.logoArea))
                .opacity(0.42 + 0.58 * light)
            // The beat makes the glow a little stronger for a moment.
            glow(artwork(in: Self.logoArea))
                .opacity(0.8 * OnboardingIntro.heartbeat(time))
            glow(artwork(in: Self.nameArea))
                .opacity(OnboardingIntro.easeOut(name, power: 2))

            logo(light: light)

            ForEach(Self.letters) { letter in
                self.letter(letter)
            }
        }
        .foregroundStyle(OnboardingTheme.loginLight)
        .frame(width: width, height: height)
    }

    /// The logo is dim until the light has run through it from left to right.
    private func logo(light: Double) -> some View {
        let logo = artwork(in: Self.logoArea)
        let front = 0.125 + 0.975 * light

        return ZStack {
            logo.opacity(0.42)
            logo.mask {
                LinearGradient(
                    colors: [.white, .clear],
                    startPoint: UnitPoint(x: front - 0.053, y: 0.5),
                    endPoint: UnitPoint(x: front + 0.053, y: 0.5)
                )
            }

            if light > 0, light < 1 {
                let tip = logo.mask {
                    LinearGradient(
                        colors: [.clear, .white, .clear],
                        startPoint: UnitPoint(x: front - 0.131, y: 0.5),
                        endPoint: UnitPoint(x: front + 0.069, y: 0.5)
                    )
                }
                tip
                    .foregroundStyle(OnboardingTheme.loginGlow)
                    .blur(radius: 6 * scale)
                    .opacity(0.55)
                tip
                    .foregroundStyle(Color.white)
                    .opacity(0.8)
            }
        }
    }

    private func letter(_ letter: Letter) -> some View {
        let progress = OnboardingIntro.letter(
            time,
            stepsFromMiddle: abs(Double(letter.id) - 2.5)
        )
        let away = CGFloat(1 - OnboardingIntro.easeOut(progress, power: 3))

        return artwork(
            in: CGRect(
                x: letter.left,
                y: Self.divider,
                width: letter.right - letter.left,
                height: 1 - Self.divider
            )
        )
        .blur(radius: 3.5 * scale * away)
        .opacity(OnboardingIntro.easeOut(progress, power: 2))
        .offset(
            x: -0.34 * letter.fromMiddle * scale * away,
            y: -4.5 * scale * away
        )
    }
}
