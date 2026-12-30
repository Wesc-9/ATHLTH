import SwiftUI

/// The letters and colour of a person without a picture. Everyone has the blue
/// of «Start trening» on Home, so the circles look like one family.
enum ATHLTHInitials {
    /// «Stian Johansen» is SJ, «Per Olav Hansen» is PH and «@kari» is K.
    static func letters(name: String?, username: String? = nil) -> String {
        for value in [name, username] {
            let words = (value ?? "").split { $0.isWhitespace || $0 == "-" || $0 == "_" || $0 == "." }
                .compactMap { word in word.first { $0.isLetter || $0.isNumber } }
            guard let first = words.first else { continue }
            let last = words.count > 1 ? words.last.map(String.init) ?? "" : ""
            return (String(first) + last).uppercased()
        }
        return "?"
    }

    /// From the top left to the bottom right. Deep enough for white letters.
    static let tones: [UInt32] = [0x2C4054, 0x293B4E]

    static var fill: LinearGradient {
        LinearGradient(colors: tones.map { value in
            Color(red: Double((value >> 16) & 255) / 255,
                  green: Double((value >> 8) & 255) / 255,
                  blue: Double(value & 255) / 255)
        }, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct ATHLTHInitialsAvatar: View {
    let name: String?
    var username: String?
    let size: CGFloat

    init(name: String?, username: String? = nil, size: CGFloat) {
        self.name = name
        self.username = username
        self.size = size
    }

    init(_ profile: SocialProfileCard, size: CGFloat) {
        self.init(name: profile.displayName, username: profile.username, size: size)
    }

    var body: some View {
        Text(ATHLTHInitials.letters(name: name, username: username))
            .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: size, height: size)
            .background(ATHLTHInitials.fill, in: Circle())
            // Keeps the edge on the dark blue cards.
            .overlay { Circle().strokeBorder(.white.opacity(0.13), lineWidth: 0.8) }
            .accessibilityHidden(true)
    }
}
