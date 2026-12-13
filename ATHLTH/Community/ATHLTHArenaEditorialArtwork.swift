import SwiftUI
import UIKit

/// Four crops from the Arena concept explicitly selected for ATHLTH 1.8.9.
/// The single, local JPEG atlas keeps the launch artwork offline and avoids
/// four large decoded photos in the scrolling view. All labels/buttons are
/// native SwiftUI, not baked into the screenshot.
enum ATHLTHArenaEditorialScene: Hashable {
    case athlete, stadium, running, strength

    fileprivate var atlasCrop: (y: CGFloat, height: CGFloat) {
        switch self {
        case .athlete: return (0, 165)
        case .stadium: return (165, 155)
        case .running: return (320, 135)
        case .strength: return (455, 135)
        }
    }

    fileprivate var fallback: String {
        switch self {
        case .athlete: return "CommunityHero"
        case .stadium: return "ConversationStadiumHero"
        case .running: return "GoalRunning"
        case .strength: return "StrengthFeedGym"
        }
    }
}

private enum ATHLTHArenaEditorialAtlas {
    static let image = UIImage(named: "ArenaReferenceAtlas")?.cgImage

    static let athlete = cropped(.athlete)
    static let stadium = cropped(.stadium)
    static let running = cropped(.running)
    static let strength = cropped(.strength)

    static func cropped(_ scene: ATHLTHArenaEditorialScene) -> UIImage? {
        guard let image else { return nil }
        let crop = scene.atlasCrop
        let scale = CGFloat(image.height) / 590
        let y = Int((crop.y * scale).rounded(.down))
        let end = Int(((crop.y + crop.height) * scale).rounded(.down))
        // The chosen concept's top-right corner contains a mockup bell.
        // Keep only the runner photograph, never the baked-in UI chrome.
        let visibleWidth = scene == .athlete
            ? Int(CGFloat(image.width) * 0.85)
            : image.width
        guard end > y, visibleWidth > 0,
              let part = image.cropping(to: CGRect(
                x: 0, y: CGFloat(y), width: CGFloat(visibleWidth),
                height: CGFloat(min(end - y, image.height - y))
              )) else { return nil }
        return UIImage(cgImage: part)
    }

    static func photo(_ scene: ATHLTHArenaEditorialScene) -> UIImage? {
        switch scene {
        case .athlete: return athlete
        case .stadium: return stadium
        case .running: return running
        case .strength: return strength
        }
    }
}
