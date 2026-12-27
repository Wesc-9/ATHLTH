import Foundation

/// One-sided (unilateral) exercises. Repetitions, seconds and weight are
/// always recorded per side; both sides together make one set.
enum ATHLTHOneSidedExercise {
    /// Time to change sides between the two halves of a timed set.
    static let switchSeconds = 5

    // MARK: Which exercises

    /// An explicit choice always wins. Otherwise the name decides, unless
    /// the prescription notes already count both sides in one total.
    static func resolve(explicit: Bool?, names: [String?], notes: String? = nil) -> Bool {
        if let explicit { return explicit }
        let normalizedNames = names.compactMap { $0 }.map(normalized)
        guard !normalizedNames.contains(where: { name in
            alternatingOrCounted.contains(where: name.contains)
        }) else { return false }
        guard normalizedNames.contains(where: { name in
            oneSided.contains(where: name.contains)
        }) else { return false }
        return !countsBothSides(notes)
    }

    /// Older recipes give a total and explain it in the notes, for example
    /// 24 repetitions with "12 per side". Those totals must not be doubled.
    static func countsBothSides(_ notes: String?) -> Bool {
        guard let notes else { return false }
        // Whole words only, so "per bench" is not read as "per ben".
        let words = normalized(notes).split { !$0.isLetter && !$0.isNumber }
        let value = " " + words.joined(separator: " ") + " "
        return perSidePhrases.contains { value.contains(" \($0) ") }
    }

    private static let oneSided = [
        "single arm", "one arm", "single leg", "one leg", "split squat",
        "pistol squat", "side plank", "sideplank", "copenhagen", "suitcase",
        "concentration curl", "pallof", "step up", "lunge", "side bend",
        "wood chop", "woodchop", "ettarms", "enarms", "en arms", "ettbens",
        "ett bens", "enbens", "en bens", "utfall", "opptrinn", "sidebøy"
    ]

    /// Alternating movements and walking lunges are counted in total.
    private static let alternatingOrCounted = [
        "walking", "gaende", "alternat", "vekselvis", "jump", "hopp",
        "sandbag", "bird dog", "dead bug"
    ]

    private static let perSidePhrases = [
        "per side", "per leg", "per arm", "each side", "each leg",
        "each arm", "between sides", "left side", "right side",
        "hver side", "pa hvert ben", "per ben", "mellom sidene",
        "venstre side", "høyre side", "hoyre side"
    ]

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive],
                      locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
    }

    // MARK: Timed sets

    /// One clock covers side 1, the change of side and side 2.
    static func timerSeconds(perSide seconds: Int) -> Int {
        max(seconds, 0) * 2 + switchSeconds
    }

    static func perSideSeconds(timerSeconds: Int) -> Int {
        max((timerSeconds - switchSeconds) / 2, 0)
    }

    /// Average time actually held on each side.
    static func recordedSecondsPerSide(elapsed: Int, perSide: Int) -> Int {
        let first = min(max(elapsed, 0), max(perSide, 0))
        let second = elapsed - perSide - switchSeconds
        return second > 0 ? (first + second) / 2 : first
    }

    enum TimerPart: Equatable {
        case firstSide
        case switching
        case secondSide
    }

    /// The running part and the seconds left of it.
    static func timerPart(remaining: TimeInterval, perSide: Int) -> (part: TimerPart, remaining: TimeInterval) {
        let side = TimeInterval(max(perSide, 0))
        let change = TimeInterval(switchSeconds)
        let left = max(remaining, 0)
        if left > side + change { return (.firstSide, left - side - change) }
        if left > side { return (.switching, left - side) }
        return (.secondSide, left)
    }

    static func timerPartTitle(_ part: TimerPart) -> String {
        switch part {
        case .firstSide:
            return ATHLTHLocalization.choose(english: "Side 1", norwegian: "Side 1")
        case .switching:
            return ATHLTHLocalization.choose(english: "Switch side", norwegian: "Bytt side")
        case .secondSide:
            return ATHLTHLocalization.choose(english: "Side 2", norwegian: "Side 2")
        }
    }

    // MARK: Text

    static var toggleTitle: String {
        ATHLTHLocalization.choose(english: "One side at a time", norwegian: "Én side om gangen")
    }

    static var perSideSuffix: String {
        ATHLTHLocalization.choose(english: "per side", norwegian: "per side")
    }
}
