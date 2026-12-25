import Foundation

/// Dates and clock times in the language chosen in ATHLTH. Month and weekday
/// names from the system otherwise keep the old language until the next launch.
enum ATHLTHDateText {
    static var locale: Locale {
        let phone = Locale.autoupdatingCurrent
        let norwegian = ATHLTHLocalization.isNorwegian
        let current = phone.language.languageCode?.identifier ?? ""
        let spoken = norwegian ? ["nb", "no", "nn"] : ["en"]
        guard !spoken.contains(current) else { return phone }
        // Keep the region and the 12- or 24-hour clock set on the device.
        var components = Locale.Components(
            languageCode: Locale.LanguageCode(norwegian ? "nb" : "en"),
            languageRegion: phone.region
        )
        components.hourCycle = phone.hourCycle
        return Locale(components: components)
    }
}

extension Date {
    func athlthText(_ style: Date.FormatStyle) -> String {
        formatted(style.locale(ATHLTHDateText.locale))
    }

    func athlthText(
        date: Date.FormatStyle.DateStyle,
        time: Date.FormatStyle.TimeStyle
    ) -> String {
        athlthText(Date.FormatStyle(date: date, time: time))
    }
}
