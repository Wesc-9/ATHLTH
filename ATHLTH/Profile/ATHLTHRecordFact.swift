import SwiftUI
import UIKit

extension ProfileFeaturedRecordKind {
    var lowerIsBetter: Bool {
        guard let measure = healthKind?.measure else { return false }
        return measure == .time || measure == .pace
    }

    /// A total only grows, so there is nothing to beat.
    var isRunningTotal: Bool {
        self == .strengthWorkoutCount || self == .strengthLifetimeVolume
    }
}

/// One line about a record: when it was set, what it beat and what it takes.
struct ATHLTHRecordFact: Identifiable, Equatable {
    enum Kind: Int { case date, improvement, toBeat, target }

    let id: Kind
    let label: String
    let value: String

    var icon: String {
        switch id {
        case .date: "calendar"
        case .improvement: "arrow.up.right"
        case .toBeat: "trophy"
        case .target: "flag.checkered"
        }
    }

    /// Takes the finished sentences, which the share text also uses, and puts
    /// the part that repeats in every record into the label.
    static func facts(date: String?, improvement: String?, toBeat: String?, lowerIsBetter: Bool,
                      target: String?) -> [ATHLTHRecordFact] {
        func tr(_ english: String, _ norwegian: String) -> String {
            ATHLTHLocalization.choose(english: english, norwegian: norwegian)
        }
        var facts: [ATHLTHRecordFact] = []
        if let date {
            let set = tr("Set ", "Satt ")
            facts.append(.init(id: .date, label: tr("Set", "Satt"),
                               value: date.hasPrefix(set) ? String(date.dropFirst(set.count)) : date))
        }
        if let improvement {
            let ending = tr(" than your last record", " enn forrige rekord")
            facts.append(.init(id: .improvement, label: tr("Against the last record", "Mot forrige rekord"),
                               value: improvement.hasSuffix(ending) ? String(improvement.dropLast(ending.count)) : improvement))
        }
        if let toBeat, !toBeat.isEmpty, toBeat != "—", toBeat != "-" {
            facts.append(.init(id: .toBeat, label: tr("For a new record", "For ny rekord"),
                               value: (lowerIsBetter ? tr("Under ", "Under ") : tr("Over ", "Over ")) + toBeat))
        }
        if let target {
            let start = ATHLTHRecordTrail.target("")
            var value = target.hasPrefix(start) ? String(target.dropFirst(start.count)) : target
            if let first = value.first { value = first.uppercased() + value.dropFirst() }
            facts.append(.init(id: .target, label: tr("Next target", "Neste mål"), value: value))
        }
        return facts
    }
}

/// The result with large figures and small units: 1 t 27 min, 102,5 kg.
enum ATHLTHRecordInscription {
    struct Part: Equatable {
        let text: String
        let isFigure: Bool
    }

    static func parts(_ value: String) -> [Part] {
        value.split(separator: " ").flatMap { word -> [Part] in
            guard word.contains(where: \.isNumber) else { return [Part(text: String(word), isFigure: false)] }
            // English writes the unit without a space: 1h 27m.
            let figure = word.prefix { !$0.isLetter }
            let unit = word.dropFirst(figure.count)
            guard !figure.isEmpty else { return [Part(text: String(word), isFigure: true)] }
            return unit.isEmpty
                ? [Part(text: String(figure), isFigure: true)]
                : [Part(text: String(figure), isFigure: true), Part(text: String(unit), isFigure: false)]
        }
    }

    static func text(_ value: String, size: CGFloat) -> AttributedString {
        let parts = parts(value)
        var result = AttributedString()
        for (index, part) in parts.enumerated() {
            var run = AttributedString(part.text)
            run.font = part.isFigure
                ? Font.system(size: size * 0.19, weight: .semibold, design: .rounded).monospacedDigit()
                : Font.system(size: size * 0.078, weight: .semibold, design: .rounded)
            result += run
            guard index < parts.count - 1 else { break }
            var space = AttributedString(" ")
            // Closer to its own unit than to the next figure.
            space.font = Font.system(size: size * (part.isFigure ? 0.05 : 0.11))
            result += space
        }
        return result
    }
}

/// Text along the lower edge of a round piece, read from left to right. Long
/// names get smaller letters, so they never reach the handles of the plate.
struct ATHLTHArcText: View {
    let text: String
    let diameter: CGFloat

    /// The middle of the dark rim, between the gold ring and the outer edge.
    private static let radius: CGFloat = 0.4256
    private static let letterSize: CGFloat = 0.043
    private static let spacing: CGFloat = 0.16
    private static let widestAngle: CGFloat = 116 * .pi / 180

    private struct Letter: Identifiable {
        let id: Int
        let character: String
        let angle: Angle
    }

    private var layout: (fontSize: CGFloat, letters: [Letter]) {
        // Measured in units of the font size.
        let font = UIFont.systemFont(ofSize: 100, weight: .semibold)
        let characters = text.map(String.init)
        let widths = characters.map {
            ($0 as NSString).size(withAttributes: [.font: font]).width / 100 + Self.spacing
        }
        let total = widths.reduce(0, +)
        let radius = diameter * Self.radius
        guard total > 0, radius > 0 else { return (0, []) }
        let fontSize = min(diameter * Self.letterSize, Self.widestAngle * radius / total)
        var angle = -total * fontSize / radius / 2
        var letters: [Letter] = []
        for (index, width) in widths.enumerated() {
            let step = width * fontSize / radius
            letters.append(.init(id: index, character: characters[index], angle: .radians(-(angle + step / 2))))
            angle += step
        }
        return (fontSize, letters)
    }

    var body: some View {
        let layout = layout
        ZStack {
            ForEach(layout.letters) { letter in
                Text(letter.character)
                    .font(.system(size: layout.fontSize, weight: .semibold))
                    .shadow(color: .black, radius: 0, y: diameter * 0.002)
                    .fixedSize()
                    .offset(y: diameter * Self.radius)
                    .rotationEffect(letter.angle)
            }
        }
        .accessibilityHidden(true)
    }
}
