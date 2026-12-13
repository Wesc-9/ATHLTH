import SwiftUI
import UIKit

enum OnboardingArtworkKind {
    case username
    case goals
    case connections
    case ready

    var title: String {
        switch self {
        case .username: return "YOUR ATHLTH ID"
        case .goals: return "TRAIN • RECOVER • PROGRESS"
        case .connections: return "YOUR HEALTH, CONNECTED"
        case .ready: return "BUILT AROUND YOU"
        }
    }

    var symbols: [String] {
        switch self {
        case .username:
            return ["person.crop.circle.fill", "at", "person.2.fill"]
        case .goals:
            return ["dumbbell.fill", "figure.run", "moon.stars.fill"]
        case .connections:
            return ["heart.fill", "applewatch", "waveform.path.ecg"]
        case .ready:
            return ["checkmark.seal.fill", "chart.line.uptrend.xyaxis", "figure.run"]
        }
    }
}

struct OnboardingHeroPhoto: View {
    private static let image = UIImage(named: "OnboardingHero")

    var body: some View {
        GeometryReader { proxy in
            Group {
                if let image = Self.image {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .antialiased(true)
                        .scaledToFill()
                        .frame(
                            width: proxy.size.width,
                            height: proxy.size.height
                        )
                        .clipped()
                } else {
                    LinearGradient(
                        colors: [
                            Color(red: 0.17, green: 0.14, blue: 0.12),
                            Color(red: 0.05, green: 0.05, blue: 0.05)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .overlay {
                        Image(systemName: "figure.strengthtraining.traditional")
                            .font(.system(size: 72, weight: .thin))
                            .foregroundStyle(.white.opacity(0.72))
                    }
                }
            }
            .frame(
                width: proxy.size.width,
                height: proxy.size.height
            )
        }
        .accessibilityHidden(true)
    }
}
