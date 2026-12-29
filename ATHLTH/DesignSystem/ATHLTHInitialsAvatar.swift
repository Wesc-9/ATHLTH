import SwiftUI

/// The letters and colour of a person without a picture. The colour comes from
/// the account, so the same person looks the same everywhere, every time.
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

    /// Deep enough for white letters.
    static let tones: [UInt32] = [
        0x26374A, 0x3D6B57, 0x5B4A78, 0x94533A, 0x2F6673, 0x7A3B46, 0x786024, 0x55606E
    ]

    static func toneIndex(for account: UUID) -> Int {
        let bytes = account.uuid
        let sum = [bytes.0, bytes.3, bytes.5, bytes.9, bytes.12, bytes.15].reduce(0) { $0 + Int($1) }
        return sum % tones.count
    }

    static func color(for account: UUID) -> Color {
        let value = tones[toneIndex(for: account)]
        return Color(red: Double((value >> 16) & 255) / 255,
                     green: Double((value >> 8) & 255) / 255,
                     blue: Double(value & 255) / 255)
    }
}

struct ATHLTHInitialsAvatar: View {
    let account: UUID
    let name: String?
    var username: String?
    let size: CGFloat

    init(account: UUID, name: String?, username: String? = nil, size: CGFloat) {
        self.account = account
        self.name = name
        self.username = username
        self.size = size
    }

    init(_ profile: SocialProfileCard, size: CGFloat) {
        self.init(account: profile.userID, name: profile.displayName, username: profile.username, size: size)
    }

    var body: some View {
        Text(ATHLTHInitials.letters(name: name, username: username))
            .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: size, height: size)
            .background(ATHLTHInitials.color(for: account), in: Circle())
            .accessibilityHidden(true)
    }
}
