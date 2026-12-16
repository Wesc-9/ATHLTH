import Foundation

/// All distinct high-quality installed system narrators for Audio Coach.
/// The source of truth remains the voices actually installed on this device.
struct ATHLTHCoachVoiceDescriptor: Identifiable, Hashable {
    let id: String
    let name: String
    let language: String
    let qualityRank: Int
}

enum ATHLTHCoachVoiceCatalog {
    /// Coach messages are currently authored in Norwegian and English only.
    static func supportedLanguageCode(_ code: String) -> String {
        let base = code.lowercased().split(separator: "-").first.map(String.init) ?? ""
        return ["nb", "nn", "no"].contains(base) ? "nb" : "en"
    }

    static func matchesLanguage(_ locale: String, code: String) -> Bool {
        let base = locale.lowercased().split(separator: "-").first.map(String.init) ?? ""
        return supportedLanguageCode(code) == "nb"
            ? ["nb", "nn", "no"].contains(base)
            : base == "en"
    }
    /// Premium/enhanced Apple voices only. Basic and novelty/effect voices are
    /// deliberately hidden; Automatic speech remains available independently.
    static func featured(
        from installed: [ATHLTHCoachVoiceDescriptor],
        languageCode: String,
        selectedIdentifier: String? = nil
    ) -> [ATHLTHCoachVoiceDescriptor] {
        var shownNames = Set<String>()

        let eligible = installed
            .filter { voice in
                return matchesLanguage(voice.language, code: languageCode)
                    && voice.qualityRank >= 2
                    && !isNovelty(name: voice.name)
            }
            .sorted { lhs, rhs in
                if lhs.qualityRank != rhs.qualityRank {
                    return lhs.qualityRank > rhs.qualityRank
                }
                let byName = lhs.name.localizedStandardCompare(rhs.name)
                if byName != .orderedSame { return byName == .orderedAscending }
                return lhs.id < rhs.id
            }
            .filter { voice in
                // Retain a manually selected quality variant as well as the best
                // variant, without hiding different accents of the same name.
                let isFirst = shownNames.insert(voice.name.folding(
                    options: [.caseInsensitive, .diacriticInsensitive],
                    locale: Locale(identifier: "en_US_POSIX")
                ) + "|" + voice.language.lowercased()).inserted
                return isFirst || voice.id == selectedIdentifier
            }
        return eligible
    }

    /// Apple also exposes character voices and sound effects as if they were
    /// ordinary narrators. They are unsuitable for pace and safety cues.
    static func isNovelty(name: String) -> Bool {
        let normalized = name.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        return Set([
            "albert", "bad news", "good news", "bahh", "bells", "bjeller",
            "bubbles", "bobler", "boing", "cellos", "hysterical", "jester",
            "organ", "trinoids", "whisper", "wobble", "zarvox"
        ]).contains(normalized)
    }
}
