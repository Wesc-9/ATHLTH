import Foundation
import AVFoundation

/// The words used by Audio Coach, deliberately independent of voice speed,
/// how frequently cues occur and which sensor values are announced.
/// Added to transfer payloads as an optional field for older Watch builds.
enum ATHLTHCoachSpeechStyle: String, Codable, CaseIterable, Identifiable, Hashable {
    case balanced
    case motivating
    case technical
    case minimal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .balanced:
            return ATHLTHLocalization.choose(
                english: "Balanced", norwegian: "Balansert"
            )
        case .motivating:
            return ATHLTHLocalization.choose(
                english: "Motivating", norwegian: "Motiverende"
            )
        case .technical:
            return ATHLTHLocalization.choose(
                english: "Technical", norwegian: "Teknisk"
            )
        case .minimal:
            return ATHLTHLocalization.choose(
                english: "Minimal", norwegian: "Minimal"
            )
        }
    }

    var subtitle: String {
        switch self {
        case .balanced:
            return ATHLTHLocalization.choose(
                english: "Natural and calm", norwegian: "Naturlig og rolig"
            )
        case .motivating:
            return ATHLTHLocalization.choose(
                english: "Positive encouragement", norwegian: "Positiv oppmuntring"
            )
        case .technical:
            return ATHLTHLocalization.choose(
                english: "Clear training data", norwegian: "Tydelige treningsdata"
            )
        case .minimal:
            return ATHLTHLocalization.choose(
                english: "Shorter unit names", norwegian: "Kortere benevnelser"
            )
        }
    }

    /// Preserve urgent guidance verbatim: a style may never soften a route,
    /// target or Ghost warning. Numbers and other metrics are not recalculated.
    func render(
        _ phrase: String,
        language: WatchAudioCoachLanguage,
        priority: ATHLTHGuidancePriority,
        eventKind: ATHLTHCoachEventKind? = nil
    ) -> String {
        guard !phrase.isEmpty,
              priority == .routineCoach || priority == .structuredStep
        else { return phrase }

        // Rest countdowns and navigation transitions should remain concise
        // and actionable regardless of the selected personality.
        let isNeutralProgress =
            eventKind == .routineMilestone ||
            eventKind == .strengthSet ||
            eventKind == .manualStatus ||
            (eventKind == nil && priority == .routineCoach)

        let norwegian: Bool
        switch language {
        case .norwegian:
            norwegian = true
        case .english:
            norwegian = false
        case .system:
            let code = Locale.autoupdatingCurrent.language.languageCode?
                .identifier.lowercased()
            norwegian = code == "nb" || code == "nn" || code == "no"
        }

        switch self {
        case .balanced:
            return phrase
        case .motivating:
            guard isNeutralProgress else { return phrase }
            if phrase.contains("Du holder målfarten") ||
               phrase.contains("You're on your target pace") ||
               ATHLTHMotivationPhrases.isPresent(in: phrase) {
                return phrase
            }
            let encouragement = norwegian ? " Bra jobbet!" : " Nice work!"
            return phrase.hasSuffix(encouragement)
                ? phrase
                : phrase + encouragement
        case .technical:
            guard isNeutralProgress else { return phrase }
            let prefix = norwegian ? "Øktdata: " : "Workout data: "
            return phrase.hasPrefix(prefix)
                ? phrase
                : prefix + phrase
        case .minimal:
            // Never omit pace, heart rate, distance or current step.
            // Using abbreviated units shortens delivery without changing facts.
            var text = phrase
            for (full, brief) in [
                ("kilometers", "km"),
                ("kilometer", "km"),
                ("minutes", "min"),
                ("minutter", "min"),
                ("seconds", "s"),
                ("sekunder", "s"),
                ("meters", "m"),
                ("meter", "m")
            ] {
                text = text.replacingOccurrences(
                    of: "\\b" + full + "\\b",
                    with: brief,
                    options: [.regularExpression, .caseInsensitive]
                )
            }
            return text
        }
    }
}


/// Uses the best compatible system voice installed on the actual speaker.
/// A selected voice is honored when installed, natural and language-compatible.
enum ATHLTHCoachPreferredSystemVoice {
    static func resolve(
        selectedIdentifier: String?,
        language: WatchAudioCoachLanguage
    ) -> AVSpeechSynthesisVoice? {
        let code = languageCode(language)
        if let selectedIdentifier,
           let preferred = AVSpeechSynthesisVoice(identifier: selectedIdentifier),
           ATHLTHCoachVoiceCatalog.matchesLanguage(preferred.language, code: code),
           !ATHLTHCoachVoiceCatalog.isNovelty(name: preferred.name) {
            return preferred
        }
        let norwegian = code == "nb"
        let preferredLocale = norwegian ? "nb-no" : "en-us"
        let available = AVSpeechSynthesisVoice.speechVoices().filter {
            ATHLTHCoachVoiceCatalog.matchesLanguage($0.language, code: code)
        }
        let natural = available.filter {
            !ATHLTHCoachVoiceCatalog.isNovelty(name: $0.name)
        }
        // A Watch often has the chosen speaker under another identifier.
        let wanted = speakerName(fromIdentifier: selectedIdentifier)
        let best = natural.sorted { lhs, rhs in
            if let wanted {
                let leftSame = lhs.name.lowercased().hasPrefix(wanted)
                let rightSame = rhs.name.lowercased().hasPrefix(wanted)
                if leftSame != rightSame { return leftSame }
            }
            if lhs.quality.rawValue != rhs.quality.rawValue {
                return lhs.quality.rawValue > rhs.quality.rawValue
            }
            let leftExact = lhs.language.lowercased() == preferredLocale
            let rightExact = rhs.language.lowercased() == preferredLocale
            if leftExact != rightExact { return leftExact }
            return lhs.identifier < rhs.identifier
        }.first
        return best ?? AVSpeechSynthesisVoice(language: norwegian ? "nb-NO" : "en-US")
    }

    /// "com.apple.voice.enhanced.nb-NO.Henrik" and "...Henrik-compact" are both "henrik".
    static func speakerName(fromIdentifier identifier: String?) -> String? {
        guard let last = identifier?.split(separator: ".").last,
              let name = last.split(separator: "-").first, name.count >= 3
        else { return nil }
        return name.lowercased()
    }

    static func languageCode(_ language: WatchAudioCoachLanguage) -> String {
        let code: String
        switch language {
        case .norwegian: code = "nb"
        case .english: code = "en"
        case .system:
            code = Locale.autoupdatingCurrent.language.languageCode?
                .identifier.lowercased() ?? "en"
        }
        return ATHLTHCoachVoiceCatalog.supportedLanguageCode(code)
    }

    /// Shared utterance configuration; callers keep their existing event and audio leases.
    static func utterance(_ text: String, selectedIdentifier: String?,
                          language: WatchAudioCoachLanguage, rate: Float, volume: Float) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: spokenUnits(text, language: language))
        utterance.voice = resolve(selectedIdentifier: selectedIdentifier, language: language)
        utterance.rate = rate.isFinite ? min(max(rate, 0.35), 0.65) : 0.48
        utterance.volume = volume.isFinite ? min(max(volume, 0.2), 1) : 1
        return utterance
    }

    /// Expand numeric units for speech only. Do not change displayed/replayed data or cue identity.
    static func spokenUnits(_ text: String, language: WatchAudioCoachLanguage) -> String {
        let norwegian = languageCode(language) == "nb"
        let units = norwegian
            ? [("km", "kilometer"), ("min", "minutter"), ("s", "sekunder"), ("m", "meter")]
            : [("km", "kilometers"), ("min", "minutes"), ("s", "seconds"), ("m", "meters")]
        var result = text
        for (unit, word) in units {
            result = result.replacingOccurrences(
                of: "(?<=\\d)\\s+" + unit + "\\b(?!/)", with: " " + word,
                options: [.regularExpression, .caseInsensitive]
            )
        }
        return result
    }
}


/// Only reports a good pace against an actual planned interval and a fresh
/// pace sensor. Rate limited to avoid repeated praise on every milestone.
enum ATHLTHCoachGoalEncouragement {
    static func phrase(
        style: ATHLTHCoachSpeechStyle,
        step: WatchRunningWorkoutStep?,
        paceSecondsPerKilometer: TimeInterval?,
        paceSampleAt: Date?,
        elapsedInStep: TimeInterval,
        lastSpokenAt: Date?,
        norwegian: Bool,
        now: Date = Date()
    ) -> String? {
        guard style == .motivating,
              elapsedInStep.isFinite, elapsedInStep >= 45,
              lastSpokenAt.map({ now.timeIntervalSince($0) >= 240 }) ?? true,
              let step,
              let low = step.targetPaceMinSecondsPerKilometer,
              let high = step.targetPaceMaxSecondsPerKilometer,
              low.isFinite, high.isFinite,
              low >= 120, high <= 1_800,
              ATHLTHCoachSensorFreshness.validPace(
                  paceSecondsPerKilometer,
                  sampledAt: paceSampleAt,
                  now: now
              ),
              let pace = paceSecondsPerKilometer,
              (min(low, high)...max(low, high)).contains(pace)
        else { return nil }

        return norwegian
            ? "Du holder målfarten i dette draget. Fortsett slik!"
            : "You're on your target pace in this interval. Keep it up!"
    }
}
