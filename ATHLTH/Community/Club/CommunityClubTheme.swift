import SwiftUI

/// The colour a club owner can choose. Deep, muted versions of the common club
/// colours; midnight is the standard. Raw values are stored in `theme_key`.
enum CommunityClubTheme: String, CaseIterable, Identifiable, Codable {
    case midnight
    case black
    case white
    case red
    case blue
    case yellow
    case green
    case orange
    case purple

    var id: String { rawValue }

    /// Reads a stored key, including the colours of earlier releases.
    static func resolve(_ key: String?) -> CommunityClubTheme {
        guard let key else { return .midnight }
        if let theme = CommunityClubTheme(rawValue: key) { return theme }
        switch key {
        case "ocean", "cobalt": return .blue
        case "violet": return .purple
        case "sunset": return .orange
        case "ruby": return .red
        case "graphite": return .black
        default: return .midnight
        }
    }

    var title: String {
        switch self {
        case .midnight: ATHLTHLocalization.choose(english: "Midnight", norwegian: "Midnatt")
        case .black: ATHLTHLocalization.choose(english: "Black", norwegian: "Sort")
        case .white: ATHLTHLocalization.choose(english: "White", norwegian: "Hvit")
        case .red: ATHLTHLocalization.choose(english: "Red", norwegian: "Rød")
        case .blue: ATHLTHLocalization.choose(english: "Blue", norwegian: "Blå")
        case .yellow: ATHLTHLocalization.choose(english: "Yellow", norwegian: "Gul")
        case .green: ATHLTHLocalization.choose(english: "Green", norwegian: "Grønn")
        case .orange: ATHLTHLocalization.choose(english: "Orange", norwegian: "Oransje")
        case .purple: ATHLTHLocalization.choose(english: "Purple", norwegian: "Lilla")
        }
    }

    /// Deep tone. Always dark enough for white text.
    var forest: Color {
        switch self {
        case .midnight: Self.rgb(0x171E28)
        case .black: Self.rgb(0x101113)
        case .white: Self.rgb(0x2F3541)
        case .red: Self.rgb(0x4A1219)
        case .blue: Self.rgb(0x102A4C)
        case .yellow: Self.rgb(0x463608)
        case .green: Self.rgb(0x0F3326)
        case .orange: Self.rgb(0x4E2308)
        case .purple: Self.rgb(0x2A1A47)
        }
    }

    /// The accent on light surfaces and behind white labels.
    var emerald: Color {
        switch self {
        case .midnight: Self.rgb(0x26374A)
        case .black: Self.rgb(0x222427)
        case .white: Self.rgb(0x4A5260)
        case .red: Self.rgb(0x86202F)
        case .blue: Self.rgb(0x1F4E86)
        case .yellow: Self.rgb(0x85660F)
        case .green: Self.rgb(0x1E5C45)
        case .orange: Self.rgb(0x9C4A16)
        case .purple: Self.rgb(0x55378C)
        }
    }

    var leaf: Color {
        switch self {
        case .midnight: Self.rgb(0x3D5675)
        case .black: Self.rgb(0x45484E)
        case .white: Self.rgb(0x6B7382)
        case .red: Self.rgb(0xA83A4A)
        case .blue: Self.rgb(0x3672B8)
        case .yellow: Self.rgb(0xA88620)
        case .green: Self.rgb(0x32825F)
        case .orange: Self.rgb(0xC46A2A)
        case .purple: Self.rgb(0x7656B4)
        }
    }

    var mint: Color { emerald.opacity(0.10) }
    var sage: Color { emerald.opacity(0.26) }

    /// Fill of the large statement cards (ranking, match, result).
    var cardFill: Color { self == .white ? Self.rgb(0xF6F2EA) : forest }
    /// Text and icons on `cardFill`.
    var cardInk: Color { self == .white ? Self.rgb(0x1B2028) : .white }
    var cardSecondaryInk: Color { cardInk.opacity(0.66) }
    /// Sparing detail colour on `cardFill`: first place, countdowns.
    var highlight: Color {
        switch self {
        case .midnight, .black: Self.rgb(0xD9C28A)
        case .white: Self.rgb(0x8A6B2F)
        case .red: Self.rgb(0xF0C6C0)
        case .blue: Self.rgb(0xBBD3F2)
        case .yellow: Self.rgb(0xF2D675)
        case .green: Self.rgb(0xBFE3CF)
        case .orange: Self.rgb(0xF5C79E)
        case .purple: Self.rgb(0xD6C6F2)
        }
    }

    /// The colour sample shown in club settings.
    var swatch: Color { self == .white ? Self.rgb(0xF6F2EA) : emerald }

    var gradient: LinearGradient {
        LinearGradient(colors: [forest, emerald, leaf], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private static func rgb(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 255) / 255,
              green: Double((value >> 8) & 255) / 255,
              blue: Double(value & 255) / 255)
    }
}
