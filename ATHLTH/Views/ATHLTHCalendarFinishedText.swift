import Foundation

/// What the calendar says about a workout that is done.
enum ATHLTHCalendarFinishedText {
    /// A suggested name ends with the planned length, "Styrkeøkt • 15 min".
    /// Once the workout is done the real length is shown instead.
    static func title(_ name: String) -> String {
        let short = name.replacingOccurrences(
            of: #"\s*•\s*\d+\s*min\s*$"#, with: "", options: .regularExpression)
        return short.isEmpty ? name : short
    }

    /// "Ferdig 17:22 · 1 t 26 min"
    static func detail(start: Date?, end: Date) -> String {
        let finished = tr("Finished ", "Ferdig ") + end.formatted(date: .omitted, time: .shortened)
        guard let start, let used = length(from: start, to: end) else { return finished }
        return finished + " · " + used
    }

    static func length(from start: Date, to end: Date) -> String? {
        let minutes = Int((end.timeIntervalSince(start) / 60).rounded())
        guard minutes > 0 else { return nil }
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        let hourText = tr("\(hours) h", "\(hours) t")
        return rest == 0 ? hourText : hourText + " \(rest) min"
    }

    private static func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }
}
