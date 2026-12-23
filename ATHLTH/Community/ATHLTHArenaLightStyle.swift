import SwiftUI

/// Arena-specific light canvas and restrained premium surfaces.
/// Uses shared editorial tokens; Arena keeps dark competition accents only where needed.
enum ATHLTHArenaLightStyle {
    // Shared editorial palette from Training Plan. All Arena surfaces use
    // these tokens, rather than introducing a competing green dashboard.
    static var paper: Color { ATHLTHPlanDesign.warmCanvas }
    static var canvas: Color { paper }
    static var surface: Color { ATHLTHPlanDesign.surface }
    static var ink: Color { ATHLTHPlanDesign.ink }
    static var secondary: Color { ATHLTHPlanDesign.secondaryInk }
    static var warmGold: Color { ATHLTHPlanDesign.accentInk }
    static var soft: Color { ATHLTHPlanDesign.warmSurface }
    static var line: Color { ATHLTHPlanDesign.warmDivider }
    // Retain contrast on older dark competitive hero sections.
    static let action = Color(red: 0.075, green: 0.31, blue: 0.255)
    static let forest = Color(red: 0.055, green: 0.215, blue: 0.185)
    static let evergreen = Color(red: 0.105, green: 0.385, blue: 0.31)

    static func editorialTitle(_ size: CGFloat = 30) -> Font {
        .system(size: size, weight: .regular, design: .serif)
    }

    static var eyebrow: Font {
        .system(size: 10, weight: .semibold)
    }

    static var canvasBackground: some View {
        LinearGradient(
            colors: [
                Color.white,
                paper,
                soft
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    static func card(_ cornerRadius: CGFloat = 22) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(surface)
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(line, lineWidth: 0.8)
            }
            .shadow(
                color: ink.opacity(0.045),
                radius: 16,
                y: 7
            )
    }

}
