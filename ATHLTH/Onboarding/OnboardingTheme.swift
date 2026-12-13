import SwiftUI

enum OnboardingTheme {
    static var accent: Color { ATHLTHPlanDesign.accent }
    static var success: Color { ATHLTHTheme.vitality }

    static var green: Color { ATHLTHTheme.accent }
    static var deepGreen: Color { ATHLTHTheme.accentDeep }
    static var warmHighlight: Color { accent }

    static let canvasTop = Color.white
    static var canvasBottom: Color { ATHLTHPlanDesign.canvas }
    static var primaryText: Color { ATHLTHPlanDesign.ink }
    static var mutedText: Color { ATHLTHPlanDesign.secondaryInk }
    static var faintText: Color { ATHLTHTheme.mutedText }

    static var card: Color { ATHLTHPlanDesign.surface }
    static let cardStrong = Color.white
    static let subtleFill = Color.black.opacity(0.035)
    static var selectedFill: Color { accent.opacity(0.095) }
    static let border = Color.black.opacity(0.075)
    static let strongBorder = Color.black.opacity(0.12)
}

struct OnboardingBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    OnboardingTheme.canvasTop,
                    Color.white,
                    OnboardingTheme.canvasBottom
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RadialGradient(
                colors: [
                    OnboardingTheme.accent.opacity(0.065),
                    Color.clear
                ],
                center: .topTrailing,
                startRadius: 15,
                endRadius: 430
            )
        }
    }
}

struct OnboardingCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                OnboardingTheme.card,
                in: RoundedRectangle(cornerRadius: 22, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(OnboardingTheme.border, lineWidth: 1)
            }
            .shadow(color: Color.black.opacity(0.055), radius: 20, x: 0, y: 10)
    }
}

struct OnboardingPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .padding(.vertical, 15)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(
                OnboardingTheme.primaryText.opacity(configuration.isPressed ? 0.78 : 0.98),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .shadow(color: Color.black.opacity(0.14), radius: 14, x: 0, y: 8)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension View {
    func onboardingSurface(cornerRadius: CGFloat = 22) -> some View {
        self
            .background(
                OnboardingTheme.card,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(OnboardingTheme.border, lineWidth: 1)
            }
            .shadow(color: Color.black.opacity(0.055), radius: 18, x: 0, y: 9)
    }
}
