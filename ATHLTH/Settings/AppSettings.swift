import Foundation
import SwiftUI
import WidgetKit

enum ATHLTHCoachStandardActivity: String, CaseIterable, Identifiable {
    case running, walking, strength, hybrid
    var id: String { rawValue }

    var title: String {
        switch self {
        case .running: return ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
        case .walking: return ATHLTHLocalization.choose(english: "Walking", norwegian: "Gå")
        case .strength: return ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
        case .hybrid: return "Hybrid"
        }
    }

    var symbol: String {
        switch self {
        case .running: return "figure.run"
        case .walking: return "figure.walk"
        case .strength: return "dumbbell"
        case .hybrid: return "arrow.triangle.2.circlepath"
        }
    }

    var includesStrength: Bool { self == .strength || self == .hybrid }

    var availability: ATHLTHCoachTriggerAvailability {
        var result = ATHLTHCoachTriggerAvailability.global
        switch self {
        case .running: result.workoutActivity = .running
        case .walking: result.workoutActivity = .walking
        case .strength:
            result.workoutActivity = .strength
            result.supportsDistance = false
            result.supportsOutdoorElevation = false
        case .hybrid: break
        }
        return result
    }

    static func resolve(for workout: PlannedSession) -> Self? {
        if ATHLTHHybridWorkoutLaunchPlan.isCandidate(workout) { return .hybrid }
        switch workout.kind {
        case .running: return .running
        case .walking: return .walking
        case .strength: return .strength
        default: return nil
        }
    }
}

enum AppLanguage: String, CaseIterable, Identifiable, Codable {
    case system = "system"
    case english = "en"
    case norwegian = "nb"
    case spanish = "es"
    case italian = "it"
    case chineseSimplified = "zh-Hans"

    var id: String { rawValue }

    static var currentlySupported:
        [AppLanguage] {
        [
            .english,
            .norwegian
        ]
    }

    /// A new athlete starts in the language of the phone: Norwegian on a
    /// Norwegian phone, otherwise English. A saved choice is always kept.
    static func initial(stored: AppLanguage?, preferredLanguages: [String]) -> AppLanguage {
        if let stored, stored != .system { return stored }
        let phone = preferredLanguages.first?.lowercased() ?? ""
        return ["nb", "nn", "no"].contains { phone.hasPrefix($0) } ? .norwegian : .english
    }

    var title: String {
        switch self {
        case .system: return "System"
        case .english: return "English"
        case .norwegian: return "Norsk"
        case .spanish: return "Español"
        case .italian: return "Italiano"
        case .chineseSimplified: return "简体中文"
        }
    }

    var locale: Locale {
        switch self {
        case .system:
            return .autoupdatingCurrent
        default:
            return Locale(identifier: rawValue)
        }
    }

    var systemImage: String {
        switch self {
        case .system: return "globe"
        default: return "globe"
        }
    }
}

enum MeasurementPreference: String, CaseIterable, Identifiable, Codable {
    case metric
    case imperial

    var id: String { rawValue }

    var title: String {
        switch self {
        case .metric: return ATHLTHLocalization.string( "Metric")
        case .imperial: return ATHLTHLocalization.string( "Imperial")
        }
    }

    var distanceUnit: String { self == .metric ? "km" : "mi" }
    var runningSpeedUnit: String {
        self == .imperial ? "mph" :
            ATHLTHLocalization.choose(english: "km/h", norwegian: "km/t")
    }
    var runningPaceUnit: String { self == .metric ? "min/km" : "min/mi" }
    func distance(fromKilometers kilometers: Double) -> String {
        if self == .metric {
            return String(format: "%.1f km", kilometers)
        }

        return String(format: "%.1f mi", kilometers * 0.621371)
    }

    func weight(fromKilograms kilograms: Double) -> String {
        if self == .metric {
            return String(format: "%.1f kg", kilograms)
        }

        return String(format: "%.1f lb", kilograms * 2.20462)
    }
}

enum TimeFormatPreference: String, CaseIterable, Identifiable, Codable {
    case twentyFourHour
    case twelveHour

    var id: String { rawValue }

    var title: String {
        switch self {
        case .twentyFourHour: return ATHLTHLocalization.choose(english: "24-hour", norwegian: "24 timer")
        case .twelveHour: return ATHLTHLocalization.choose(english: "12-hour", norwegian: "12 timer")
        }
    }

    var example: String {
        switch self {
        case .twentyFourHour: return "21:45"
        case .twelveHour: return "9:45 PM"
        }
    }

    var locale: Locale {
        switch self {
        case .twentyFourHour:
            return Locale(identifier: "en_GB")
        case .twelveHour:
            return Locale(identifier: "en_US")
        }
    }
}

enum AppAppearance: String, CaseIterable, Identifiable, Codable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return ATHLTHLocalization.string( "System")
        case .light: return ATHLTHLocalization.string( "Light")
        case .dark: return ATHLTHLocalization.string( "Dark")
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}


enum TrainingDeviceProvider: String, CaseIterable, Identifiable, Codable {
    case appleWatch
    case garmin
    case none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appleWatch: return "Apple Watch"
        case .garmin: return "Garmin"
        case .none: return "iPhone"
        }
    }

    var subtitle: String {
        switch self {
        case .appleWatch:
            return ATHLTHLocalization.string( "Live workouts, heart rate, routes and HealthKit sync")
        case .garmin:
            return ATHLTHLocalization.string( "Coming soon · Garmin Connect")
        case .none:
            return ATHLTHLocalization.string( "Record outdoor runs and walks. Carry your iPhone throughout the workout.")
        }
    }

    var systemImage: String {
        switch self {
        case .appleWatch: return "applewatch"
        case .garmin: return "watch.analog"
        case .none: return "iphone"
        }
    }

}

enum ATHLTHQuickRunCountdownPreference: Int, CaseIterable, Identifiable {
    case immediate = 0
    case five = 5
    case ten = 10
    case thirty = 30
    var id: Int { rawValue }
    var title: String {
        if self == .immediate {
            return ATHLTHLocalization.choose(english: "Start immediately", norwegian: "Start med en gang")
        }
        return ATHLTHLocalization.choose(english: "\(rawValue) seconds", norwegian: "\(rawValue) sekunder")
    }
}

enum WorkoutCapturePreference: String, CaseIterable, Identifiable, Codable {
    case automatic
    case iPhone
    case appleWatch

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: return ATHLTHLocalization.string( "Automatic")
        case .iPhone: return "iPhone"
        case .appleWatch: return "Apple Watch"
        }
    }
}

enum WorkoutAutoPausePreference: String, CaseIterable, Identifiable, Codable {
    case appDefault
    case on
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appDefault:
            return ATHLTHLocalization.choose(
                english: "Use app default",
                norwegian: "Bruk standard"
            )
        case .on:
            return ATHLTHLocalization.choose(
                english: "On",
                norwegian: "På"
            )
        case .off:
            return ATHLTHLocalization.choose(
                english: "Off",
                norwegian: "Av"
            )
        }
    }

    var overrideValue: Bool? {
        switch self {
        case .appDefault: return nil
        case .on: return true
        case .off: return false
        }
    }

    func resolved(
        appDefault: Bool
    ) -> Bool {
        overrideValue ?? appDefault
    }

    init(overrideValue: Bool?) {
        switch overrideValue {
        case true?: self = .on
        case false?: self = .off
        case nil: self = .appDefault
        }
    }
}

enum StrengthTrackingPreference: String, CaseIterable, Identifiable, Codable {
    case simple
    case advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .simple: return ATHLTHLocalization.string( "Simple")
        case .advanced: return ATHLTHLocalization.string( "Advanced")
        }
    }
}

enum ExternalWorkoutImportMode: String, CaseIterable, Identifiable, Codable {
    case ask
    case automatic
    case never

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ask: return ATHLTHLocalization.string( "Ask before importing")
        case .automatic: return ATHLTHLocalization.string( "Automatically import")
        case .never: return ATHLTHLocalization.string( "Don't import")
        }
    }

    var shortTitle: String {
        switch self {
        case .ask: return ATHLTHLocalization.string( "Ask")
        case .automatic: return ATHLTHLocalization.string( "Automatic")
        case .never: return ATHLTHLocalization.string( "Off")
        }
    }
}

enum AchievementEffectPreference:
    String,
    CaseIterable,
    Identifiable,
    Codable
{
    case full
    case reduced
    case off

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .full:
            return ATHLTHLocalization.choose(
                english: "Full",
                norwegian: "Full"
            )
        case .reduced:
            return ATHLTHLocalization.choose(
                english: "Reduced",
                norwegian: "Redusert"
            )
        case .off:
            return ATHLTHLocalization.choose(
                english: "Off",
                norwegian: "Av"
            )
        }
    }

    var subtitle: String {
        switch self {
        case .full:
            return ATHLTHLocalization.choose(
                english:
                    "Particles, glow and Signature tilt effects",
                norwegian:
                    "Partikler, glød og Signature-effekt ved tilt"
            )
        case .reduced:
            return ATHLTHLocalization.choose(
                english:
                    "Keeps premium surfaces with calmer motion",
                norwegian:
                    "Beholder premium-overflatene med roligere bevegelse"
            )
        case .off:
            return ATHLTHLocalization.choose(
                english:
                    "Static achievement surfaces only",
                norwegian:
                    "Kun statiske achievement-overflater"
            )
        }
    }
}

struct ATHLTHWorkoutSetupAccountRecord: Codable, Equatable {
    let mode: String
    let editedAt: Double

    var valid: Bool {
        WorkoutSetupPreference(rawValue: mode) != nil && editedAt.isFinite && editedAt >= 0
    }
}

enum WorkoutSetupPreference: String, CaseIterable, Identifiable {
    case lastUsed
    case basic
    case advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lastUsed:
            return ATHLTHLocalization.choose(
                english: "Last used",
                norwegian: "Sist brukt"
            )
        case .basic:
            return ATHLTHLocalization.choose(english: "Basic", norwegian: "Enkel")
        case .advanced:
            return ATHLTHLocalization.choose(
                english: "Advanced",
                norwegian: "Avansert"
            )
        }
    }

    var subtitle: String {
        switch self {
        case .lastUsed:
            return ATHLTHLocalization.choose(
                english:
                    "Run and strength remember their own most recently used setup.",
                norwegian:
                    "Løping og styrke husker hver sin sist brukte oppsettsmodus."
            )
        case .basic:
            return ATHLTHLocalization.choose(
                english:
                    "New run and strength workouts always open in Basic.",
                norwegian:
                    "Nye løpe- og styrkeøkter åpner alltid i Enkel."
            )
        case .advanced:
            return ATHLTHLocalization.choose(
                english:
                    "New run and strength workouts always open in Advanced.",
                norwegian:
                    "Nye løpe- og styrkeøkter åpner alltid i Avansert."
            )
        }
    }
}

enum WorkoutSetupActivity {
    case running
    case walking
    case strength
}

enum IntegrationKind: String, CaseIterable, Identifiable {
    case appleHealth
    case appleWatch
    case spotify
    case homeAssistant

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appleHealth: return "Apple Health"
        case .appleWatch: return "Apple Watch"
        case .spotify: return "Spotify"
        case .homeAssistant: return "Home Assistant"
        }
    }

    var systemImage: String {
        switch self {
        case .appleHealth: return "heart.fill"
        case .appleWatch: return "applewatch"
        case .spotify: return "music.note"
        case .homeAssistant: return "house.and.flag.fill"
        }
    }
}

@MainActor
final class AppSettingsStore: ObservableObject {
    @Published var language: AppLanguage {
        didSet {
            persist()

            Task { @MainActor in
                await APNsPushManager.shared
                    .syncCurrentToken()
            }
        }
    }
    @Published var measurementPreference: MeasurementPreference { didSet { persist() } }
    @Published var timeFormatPreference: TimeFormatPreference { didSet { persist() } }
    @Published var appearance: AppAppearance { didSet { persist() } }
    @Published var profileVisibility: ProfileVisibility { didSet { persist() } }
    @Published var defaultActivityVisibility: ProfileVisibility { didSet { persist() } }
    @Published var shareTrainingPresence: Bool { didSet { persist() } }
    @Published var hideRouteStartAndEnd: Bool { didSet { persist() } }

    @Published var profileSetupPromptDismissed: Bool { didSet { persist() } }
    @Published var profileSetupCompleted: Bool { didSet { persist() } }
    @Published var showTrainingFocusOnProfile: Bool { didSet { persist() } }
    @Published var showTrainingStatusOnProfile: Bool { didSet { persist() } }
    @Published var showCurrentGoalOnProfile: Bool { didSet { persist() } }
    @Published var showProfileStatsOnProfile: Bool { didSet { persist() } }
    @Published var showPerformanceStatsOnProfile: Bool { didSet { persist() } }
    @Published var showWorkoutHistoryOnProfile: Bool { didSet { persist() } }

    @Published var trainingDeviceProvider: TrainingDeviceProvider { didSet { persist() } }
    @Published var preferredWorkoutCapture: WorkoutCapturePreference { didSet { persist() } }
    @Published var defaultStrengthTracking: StrengthTrackingPreference { didSet { persist() } }
    @Published var workoutSetupPreference:
        WorkoutSetupPreference {
        didSet {
            switch workoutSetupPreference {
            case .lastUsed:
                defaultStrengthTracking =
                    lastStrengthAdvancedSetup
                        ? .advanced
                        : .simple
            case .basic:
                defaultStrengthTracking = .simple
            case .advanced:
                defaultStrengthTracking = .advanced
            }

            persist()
        }
    }
    @Published private(set) var lastRunAdvancedSetup:
        Bool { didSet { persist() } }
    @Published private(set) var lastWalkAdvancedSetup:
        Bool { didSet { persist() } }
    @Published private(set) var lastStrengthAdvancedSetup:
        Bool { didSet { persist() } }
    @Published var autoPauseOutdoorWorkouts: Bool { didSet { persist() } }
    @Published var defaultFreeRunEnvironment: RunEnvironment { didSet { persist() } }
    @Published var keepWorkoutScreenAwake: Bool {
        didSet {
            persist()
            ATHLTHWorkoutScreenAwake.refresh()
        }
    }
    @Published var dimWorkoutScreen: Bool { didSet { persist() } }
    @Published var dimWorkoutDelaySeconds: Int { didSet { persist() } }
    @Published var dimWorkoutBrightnessPercent: Int { didSet { persist() } }
    @Published var quickRunStartCountdown: ATHLTHQuickRunCountdownPreference { didSet { persist() } }
    @Published var appleHealthIntegrationEnabled: Bool { didSet { persist() } }
    @Published var backgroundHealthSyncEnabled: Bool { didSet { persist() } }
    @Published var externalWorkoutImportMode: ExternalWorkoutImportMode { didSet { persist() } }
    @Published var autoPublishCompletedWorkouts: Bool { didSet { persist() } }
    /// Retained for storage compatibility. Public activity never contains HealthKit measurements.
    @Published var includeWorkoutHealthDataByDefault: Bool { didSet { persist() } }
    @Published var workoutSharingChoiceCompleted: Bool { didSet { persist() } }
    @Published var audioCuesEnabled: Bool { didSet { persist() } }
    @Published var hapticCuesEnabled: Bool { didSet { persist() } }
    @Published var achievementEffects:
        AchievementEffectPreference {
        didSet { persist() }
    }
    @Published var achievementUnlockSoundsEnabled:
        Bool {
        didSet { persist() }
    }
    @Published var achievementUnlockHapticsEnabled:
        Bool {
        didSet { persist() }
    }

    @Published var routeAlertsEnabled: Bool { didSet { persist() } }
    @Published var routeAlertDeviationMeters: Double { didSet { persist() } }
    @Published var routeAlertGraceSeconds: Int { didSet { persist() } }
    @Published var routeAlertRepeatSeconds: Int { didSet { persist() } }
    @Published var routeAlertDelivery: WatchAlertDelivery { didSet { persist() } }
    @Published var routeAlertAnnounceBackOnRoute: Bool { didSet { persist() } }
    @Published var routeAlertAnnounceUpcomingTurns: Bool { didSet { persist() } }
    @Published var routeAlertTurnCueLeadMeters: Double { didSet { persist() } }

    @Published var audioCoachEnabledByDefault: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachLanguage: WatchAudioCoachLanguage {
        didSet {
            audioCoachVoiceIdentifier = nil
            audioCoachDidChange()
        }
    }
    @Published var audioCoachOutputPreference: ATHLTHAudioCoachOutputPreference {
        didSet { audioCoachDidChange() }
    }
    @Published var audioCoachDistanceTriggerEnabled: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachTimeTriggerEnabled: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachDistanceIntervalKilometers: Double { didSet { audioCoachDidChange() } }
    @Published var audioCoachTimeIntervalMinutes: Int { didSet { audioCoachDidChange() } }
    /// Precise custom cadence (seconds). Old installs migrate from minutes.
    @Published var audioCoachTimeIntervalSeconds: Int { didSet { audioCoachDidChange() } }
    @Published var audioCoachCustomRules: [ATHLTHAudioCoachRule] {
        didSet { audioCoachDidChange() }
    }
    @Published var audioCoachGroups: [ATHLTHAudioCoachGroup] {
        didSet { audioCoachDidChange() }
    }
    @Published var audioCoachSavedRuleSets: [ATHLTHAudioCoachRuleSet] {
        didSet { audioCoachDidChange() }
    }
    @Published var audioCoachSmartSettings: ATHLTHAudioCoachSmartSettings {
        didSet { audioCoachDidChange() }
    }
    @Published var audioCoachActivityStandards: [String: WatchAudioCoachConfiguration] {
        didSet { audioCoachDidChange() }
    }
    @Published var audioCoachProfiles: [ATHLTHAudioCoachProfile] {
        didSet { audioCoachDidChange() }
    }
    @Published var activeAudioCoachProfileID: UUID? {
        didSet { audioCoachDidChange() }
    }
    @Published var audioCoachAnnounceDistance: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachAnnounceElapsedTime: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachAnnounceAveragePace: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachAnnounceClockTime: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachAnnounceHeartRate: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachAnnounceRemainingRouteDistance: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachAnnounceEstimatedRemainingRouteTime: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachAnnounceCurrentWorkoutStep: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachAnnounceRemainingStepTime: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachAnnounceRemainingStepDistance: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachDuckOtherAudio: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachMuteOtherAudio: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachVoiceIdentifier: String? { didSet { audioCoachDidChange() } }
    @Published var audioCoachSpeechRate: Double { didSet { audioCoachDidChange() } }
    @Published var audioCoachSpeechStyle: ATHLTHCoachSpeechStyle {
        didSet { audioCoachDidChange() }
    }
    @Published var audioCoachSpeechVolume: Double { didSet { audioCoachDidChange() } }
    @Published var audioCoachAnnounceWorkoutStart: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachAnnouncePauseResume: Bool { didSet { audioCoachDidChange() } }
    @Published var audioCoachAnnounceWorkoutComplete: Bool { didSet { audioCoachDidChange() } }
    @Published var guidanceQuietPeriodSeconds: Int { didSet { audioCoachDidChange() } }

    @Published var ghostRaceAudioEnabled: Bool { didSet { persist() } }
    @Published var ghostRaceAudioDistanceIntervalKilometers: Double { didSet { persist() } }
    @Published var ghostRaceAudioTimeIntervalMinutes: Int { didSet { persist() } }
    @Published var ghostRaceAudioUseDistance: Bool { didSet { persist() } }
    @Published var ghostRaceAudioUseTime: Bool { didSet { persist() } }
    @Published var ghostRaceAudioAnnounceLeadChanges: Bool { didSet { persist() } }
    @Published var ghostRaceAudioLeadChangeMeters: Double { didSet { persist() } }
    @Published var ghostRaceAudioDelivery: WatchAlertDelivery { didSet { persist() } }
    @Published var ghostRaceAudioLeadChangeDelivery: WatchAlertDelivery { didSet { persist() } }
    @Published var ghostRaceAudioImportantLeadChangeDelivery: WatchAlertDelivery { didSet { persist() } }
    @Published var ghostRaceAudioImportantLeadChangeMeters: Double { didSet { persist() } }
    @Published var ghostRaceStatusDetailMode: GhostRaceStatusDetailMode { didSet { persist() } }
    @Published var ghostRaceAnnounceOvertakes: Bool { didSet { persist() } }
    @Published var ghostRaceFinalPhaseEnabled: Bool { didSet { persist() } }
    @Published var ghostRaceFinalPhaseStartMeters: Double { didSet { persist() } }
    @Published var ghostRaceLiveConnectionAlerts: Bool { didSet { persist() } }

    @Published var dailyCheckInRemindersEnabled: Bool { didSet { persist() } }
    /// Minutes after local midnight; unlike Date this survives travel and DST.
    @Published var dailyCheckInReminderMinuteOfDay: Int { didSet { persist() } }

    var dailyCheckInReminderTime: Date {
        get {
            let minuteOfDay = ATHLTHDailyCheckInReminderScheduler.normalizedMinuteOfDay(
                dailyCheckInReminderMinuteOfDay
            )
            return Calendar.current.date(
                bySettingHour: minuteOfDay / 60,
                minute: minuteOfDay % 60,
                second: 0,
                of: Date()
            ) ?? Date()
        }
        set {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            dailyCheckInReminderMinuteOfDay = (parts.hour ?? 12) * 60 + (parts.minute ?? 0)
        }
    }
    @Published var plannedWorkoutStartMinuteOfDay: Int { didSet { persist() } }

    /// The calendar had its own start time until 3.3.9. A time chosen there is
    /// kept when nothing else has been chosen for planned workouts.
    static func storedWorkoutStartMinuteOfDay(_ defaults: UserDefaults) -> Int {
        let key = "settings.plannedWorkoutStartMinuteOfDay"
        let hourKey = "calendarSync.defaultStartHour", minuteKey = "calendarSync.defaultStartMinute"
        let stored = defaults.object(forKey: key) as? Int
        if let hour = defaults.object(forKey: hourKey) as? Int {
            let earlier = min(1439, max(0, hour * 60 + (defaults.object(forKey: minuteKey) as? Int ?? 0)))
            defaults.removeObject(forKey: hourKey)
            defaults.removeObject(forKey: minuteKey)
            if stored == nil || stored == 1080 {
                defaults.set(earlier, forKey: key)
                return earlier
            }
        }
        return min(1439, max(0, stored ?? 1080))
    }

    func defaultPlannedWorkoutStart(on date: Date, calendar: Calendar = .current) -> Date {
        let minutes = min(1439, max(0, plannedWorkoutStartMinuteOfDay))
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60,
                             second: 0, of: date) ?? calendar.startOfDay(for: date)
    }

    var defaultPlannedWorkoutTime: Date {
        get { defaultPlannedWorkoutStart(on: Date()) }
        set {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            plannedWorkoutStartMinuteOfDay = (parts.hour ?? 18) * 60 + (parts.minute ?? 0)
        }
    }

    @Published var workoutRemindersEnabled: Bool { didSet { persist() } }
    @Published var friendActivityNotificationsEnabled: Bool { didSet { persist() } }
    @Published var challengeNotificationsEnabled: Bool { didSet { persist() } }
    @Published var messageNotificationsEnabled: Bool { didSet { persist() } }
    @Published var mentionNotificationsEnabled: Bool { didSet { persist() } }

    @Published var spotifyAutoplayLinkedPlaylists: Bool { didSet { persist() } }
    @Published var spotifyDefaultPlaylist:
        SpotifyPlaylistReference? { didSet { persist() } }
    /// Two optional manually selected quick-switch playlists during workouts.
    @Published var spotifyQuickPlaylistOne:
        SpotifyPlaylistReference? { didSet { persist() } }
    @Published var spotifyQuickPlaylistTwo:
        SpotifyPlaylistReference? { didSet { persist() } }
    static let spotifyShortcutEmojiOptions = ["🎵", "⚡", "🔥", "🏃", "🚶", "💪", "🏋️", "🎧", "🎸", "🎹", "🎶", "🚀", "🌿", "☀️", "🌙", "❤️", "🏔️", "🏆", "🧘", "🥁"]
    @Published var spotifyQuickPlaylistOneEmoji: String { didSet { persist() } }
    @Published var spotifyQuickPlaylistTwoEmoji: String { didSet { persist() } }

    static func resolvedSpotifyShortcutEmoji(_ value: String?, index: Int) -> String {
        guard let value, spotifyShortcutEmojiOptions.contains(value) else {
            return index == 1 ? "🎵" : "⚡"
        }
        return value
    }

    var interfaceLocale: Locale {
        var components =
            Locale.Components(
                locale:
                    language.locale
            )
        components.hourCycle =
            timeFormatPreference ==
                .twentyFourHour
                ? .zeroToTwentyThree
                : .oneToTwelve
        return Locale(
            components: components
        )
    }

    @Published var healthConnected: Bool = false
    @Published var watchConnected: Bool { didSet { persist() } }
    private static func savedSpotifyPlaylist(
        _ defaults: UserDefaults, key: String
    ) -> SpotifyPlaylistReference? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(SpotifyPlaylistReference.self, from: data)
    }

    private static func storeSpotifyPlaylist(
        _ playlist: SpotifyPlaylistReference?,
        defaults: UserDefaults,
        key: String
    ) {
        if let playlist,
           let data = try? JSONEncoder().encode(playlist) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    @Published var spotifyConnected: Bool { didSet { persist() } }
    @Published var homeAssistantConnected: Bool { didSet { persist() } }

    private let defaults: UserDefaults
    private var isInitializing = true
    private var isApplyingRemoteAudioCoach = false
    private(set) var audioCoachEditedAt: Date = .distantPast

    private func audioCoachDidChange() {
        if !isInitializing && !isApplyingRemoteAudioCoach {
            audioCoachEditedAt = Date()
            defaults.set(audioCoachEditedAt, forKey: "settings.audioCoach.lastLocalEdit.v1")
        }
        persist()
    }

    /// Reconcile account-owned audio settings without treating an incoming
    /// cloud snapshot as a new local edit or changing a live workout snapshot.
    func applyAccountAudioCoach(_ snapshot: ATHLTHAudioCoachAccountSnapshot) {
        isApplyingRemoteAudioCoach = true
        defer { isApplyingRemoteAudioCoach = false }
        var draft = AudioCoachDraft()
        draft.load(configuration: snapshot.configuration)
        updateAudioCoachDefaults(from: draft)
        audioCoachOutputPreference =
            snapshot.configuration.outputPreference ?? .automatic
        audioCoachActivityStandards = snapshot.activityStandards ?? [:]
        audioCoachProfiles = snapshot.profiles
        audioCoachSavedRuleSets = snapshot.savedRuleSets
        activeAudioCoachProfileID = snapshot.activeProfileID
        audioCoachEditedAt = snapshot.editedAt
        defaults.set(snapshot.editedAt, forKey: "settings.audioCoach.lastLocalEdit.v1")
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let storedLanguage =
            AppLanguage(
                rawValue:
                    defaults.string(
                        forKey:
                            "settings.language"
                    ) ?? ""
            )

        let resolvedLanguage = AppLanguage.initial(
            stored: storedLanguage, preferredLanguages: Locale.preferredLanguages)
        language = resolvedLanguage
        if storedLanguage != resolvedLanguage {
            // Every text reads this value. Without it a first start mixed the
            // phone's language with English.
            defaults.set(resolvedLanguage.rawValue, forKey: "settings.language")
        }

        let resolvedMeasurementPreference =
            MeasurementPreference(
                rawValue: defaults.string(
                    forKey: "settings.measurement"
                ) ?? ""
            ) ?? .metric
        measurementPreference = resolvedMeasurementPreference

        timeFormatPreference =
            TimeFormatPreference(
                rawValue: defaults.string(
                    forKey: "settings.timeFormat"
                ) ?? ""
            )
            ?? (resolvedMeasurementPreference == .metric
                ? .twentyFourHour
                : .twelveHour)

        appearance = .light
        profileVisibility = ProfileVisibility(rawValue: defaults.string(forKey: "settings.profileVisibility") ?? "") ?? .publicProfile
        // Friends is the default for new summaries. Never widen an existing
        // explicit audience, especially Private, during an update.
        let activityVisibilityKey = "settings.defaultActivityVisibility"
        let resolvedActivityVisibility = ProfileVisibility(
            rawValue: defaults.string(forKey: activityVisibilityKey) ?? ""
        ) ?? .friends
        defaultActivityVisibility = resolvedActivityVisibility
        defaults.set(resolvedActivityVisibility.rawValue, forKey: activityVisibilityKey)
        shareTrainingPresence = defaults.object(forKey: "settings.shareTrainingPresence") as? Bool ?? false
        hideRouteStartAndEnd = defaults.object(forKey: "settings.hideRouteStartAndEnd") as? Bool ?? true

        profileSetupPromptDismissed = defaults.object(forKey: "settings.profileSetupPromptDismissed") as? Bool ?? false
        let resolvedProfileSetupCompleted =
            defaults.object(forKey: "settings.profileSetupCompleted") as? Bool
            ?? false
        profileSetupCompleted = resolvedProfileSetupCompleted

        showTrainingFocusOnProfile = defaults.object(forKey: "settings.showTrainingFocusOnProfile") as? Bool ?? false
        showTrainingStatusOnProfile = defaults.object(forKey: "settings.showTrainingStatusOnProfile") as? Bool ?? false
        showCurrentGoalOnProfile = defaults.object(forKey: "settings.showCurrentGoalOnProfile") as? Bool ?? false
        showProfileStatsOnProfile = defaults.object(forKey: "settings.showProfileStatsOnProfile") as? Bool ?? false
        showPerformanceStatsOnProfile = defaults.object(forKey: "settings.showPerformanceStatsOnProfile") as? Bool ?? false
        showWorkoutHistoryOnProfile = defaults.object(forKey: "settings.showWorkoutHistoryOnProfile") as? Bool ?? false

        let resolvedProvider: TrainingDeviceProvider
        if let storedProvider = defaults.string(
            forKey: "settings.trainingDeviceProvider"
        ),
           let provider = TrainingDeviceProvider(rawValue: storedProvider) {
            resolvedProvider = provider == .garmin ? .none : provider
        } else if defaults.object(forKey: "settings.watchConnected") as? Bool == true ||
                    defaults.string(forKey: "settings.preferredWorkoutCapture") ==
                        WorkoutCapturePreference.appleWatch.rawValue {
            resolvedProvider = .appleWatch
        } else {
            resolvedProvider = .none
        }

        let storedCapture = WorkoutCapturePreference(
            rawValue: defaults.string(
                forKey: "settings.preferredWorkoutCapture"
            ) ?? ""
        ) ?? .automatic
        let resolvedCapture: WorkoutCapturePreference
        if resolvedProvider != .appleWatch &&
            storedCapture == .appleWatch {
            resolvedCapture = .iPhone
            defaults.set(
                WorkoutCapturePreference.iPhone.rawValue,
                forKey: "settings.preferredWorkoutCapture"
            )
        } else {
            resolvedCapture = storedCapture
        }

        trainingDeviceProvider = resolvedProvider
        preferredWorkoutCapture = resolvedCapture

        let legacyStrengthTracking =
            StrengthTrackingPreference(
                rawValue:
                    defaults.string(
                        forKey:
                            "settings.defaultStrengthTracking"
                    ) ?? ""
            ) ?? .simple

        let resolvedWorkoutSetupPreference =
            WorkoutSetupPreference(
                rawValue:
                    defaults.string(
                        forKey:
                            "settings.workoutSetupPreference"
                    ) ?? ""
            ) ?? .lastUsed

        let resolvedLastRunAdvancedSetup =
            defaults.object(
                forKey:
                    "settings.lastRunAdvancedSetup"
            ) as? Bool ?? false

        let resolvedLastWalkAdvancedSetup =
            defaults.object(forKey: "settings.lastWalkAdvancedSetup") as? Bool ?? false

        let resolvedLastStrengthAdvancedSetup =
            defaults.object(
                forKey:
                    "settings.lastStrengthAdvancedSetup"
            ) as? Bool ??
            (legacyStrengthTracking == .advanced)

        workoutSetupPreference =
            resolvedWorkoutSetupPreference
        lastRunAdvancedSetup =
            resolvedLastRunAdvancedSetup
        lastWalkAdvancedSetup =
            resolvedLastWalkAdvancedSetup
        lastStrengthAdvancedSetup =
            resolvedLastStrengthAdvancedSetup

        switch resolvedWorkoutSetupPreference {
        case .lastUsed:
            defaultStrengthTracking =
                resolvedLastStrengthAdvancedSetup
                    ? .advanced
                    : .simple
        case .basic:
            defaultStrengthTracking = .simple
        case .advanced:
            defaultStrengthTracking = .advanced
        }

        autoPauseOutdoorWorkouts = defaults.object(forKey: "settings.autoPauseOutdoor") as? Bool ?? false
        defaultFreeRunEnvironment = RunEnvironment(rawValue: defaults.string(forKey: "settings.defaultFreeRunEnvironment") ?? "") ?? .outdoor
        keepWorkoutScreenAwake = defaults.object(forKey: "settings.keepWorkoutScreenAwake") as? Bool ?? true
        dimWorkoutScreen = defaults.object(forKey: "settings.dimWorkoutScreen") as? Bool ?? false
        dimWorkoutDelaySeconds = [5, 10, 15, 30, 60].contains(defaults.integer(forKey: "settings.dimWorkoutDelaySeconds"))
            ? defaults.integer(forKey: "settings.dimWorkoutDelaySeconds") : 15
        dimWorkoutBrightnessPercent = min(50, max(5, defaults.object(forKey: "settings.dimWorkoutBrightnessPercent") as? Int ?? 15))
        quickRunStartCountdown = ATHLTHQuickRunCountdownPreference(rawValue: defaults.integer(forKey: "settings.quickRunStartCountdown")) ?? .immediate
        appleHealthIntegrationEnabled = defaults.object(forKey: "settings.appleHealthIntegrationEnabled") as? Bool ?? true
        backgroundHealthSyncEnabled = defaults.object(forKey: "settings.backgroundHealthSyncEnabled") as? Bool ?? true
        externalWorkoutImportMode = ExternalWorkoutImportMode(
            rawValue: defaults.string(forKey: "settings.externalWorkoutImportMode") ?? ""
        ) ?? .ask
        // The previous switch described per-post confirmation rather than automatic
        // publication. Require a fresh opt-in before enabling hands-free feed posts.
        let friendFeedConsentMigrationKey = "settings.friendFeedConsent.v223"
        autoPublishCompletedWorkouts =
            defaults.bool(forKey: friendFeedConsentMigrationKey) &&
            (defaults.object(forKey: "settings.autoPublishCompletedWorkouts") as? Bool ?? false)
        defaults.set(true, forKey: friendFeedConsentMigrationKey)
        // Never reuse earlier permissions to attach Apple Health measurements.
        // Sharing a workout and accessing HealthKit are independent consents.
        includeWorkoutHealthDataByDefault = false
        defaults.set(false, forKey: "settings.includeWorkoutHealthDataByDefault")
        workoutSharingChoiceCompleted = defaults.object(
            forKey: "settings.workoutSharingChoiceCompleted"
        ) as? Bool ?? false
        audioCuesEnabled = defaults.object(forKey: "settings.audioCues") as? Bool ?? true
        hapticCuesEnabled = defaults.object(forKey: "settings.hapticCues") as? Bool ?? true
        achievementEffects =
            AchievementEffectPreference(
                rawValue:
                    defaults.string(
                        forKey:
                            "settings.achievements.effects"
                    ) ?? ""
            ) ?? .full
        achievementUnlockSoundsEnabled =
            defaults.object(
                forKey:
                    "settings.achievements.unlockSounds"
            ) as? Bool ?? true
        achievementUnlockHapticsEnabled =
            defaults.object(
                forKey:
                    "settings.achievements.unlockHaptics"
            ) as? Bool ?? true

        routeAlertsEnabled =
            defaults.object(
                forKey: "settings.routeAlerts.enabled"
            ) as? Bool ?? true
        routeAlertDeviationMeters =
            defaults.object(
                forKey: "settings.routeAlerts.deviationMeters"
            ) as? Double ?? 80
        routeAlertGraceSeconds =
            defaults.object(
                forKey: "settings.routeAlerts.graceSeconds"
            ) as? Int ?? 10
        routeAlertRepeatSeconds =
            defaults.object(
                forKey: "settings.routeAlerts.repeatSeconds"
            ) as? Int ?? 120
        routeAlertDelivery =
            WatchAlertDelivery(
                rawValue: defaults.string(
                    forKey: "settings.routeAlerts.delivery"
                ) ?? ""
            ) ?? .both
        routeAlertAnnounceBackOnRoute =
            defaults.object(
                forKey: "settings.routeAlerts.announceBackOnRoute"
            ) as? Bool ?? true
        routeAlertAnnounceUpcomingTurns =
            defaults.object(
                forKey: "settings.routeAlerts.announceUpcomingTurns"
            ) as? Bool ?? true
        routeAlertTurnCueLeadMeters =
            defaults.object(
                forKey: "settings.routeAlerts.turnCueLeadMeters"
            ) as? Double ?? 85

        audioCoachEnabledByDefault =
            defaults.object(
                forKey: "settings.audioCoach.enabledByDefault"
            ) as? Bool ?? true
        audioCoachLanguage =
            WatchAudioCoachLanguage(
                rawValue: defaults.string(
                    forKey: "settings.audioCoach.language"
                ) ?? ""
            ) ?? .system
        audioCoachOutputPreference =
            ATHLTHAudioCoachOutputPreference(
                rawValue: defaults.string(forKey: "settings.audioCoach.outputPreference") ?? ""
            ) ?? .automatic
        audioCoachDistanceTriggerEnabled =
            defaults.object(
                forKey: "settings.audioCoach.distanceTriggerEnabled"
            ) as? Bool ?? true
        audioCoachTimeTriggerEnabled =
            defaults.object(
                forKey: "settings.audioCoach.timeTriggerEnabled"
            ) as? Bool ?? false
        audioCoachDistanceIntervalKilometers =
            defaults.object(
                forKey: "settings.audioCoach.distanceIntervalKilometers"
            ) as? Double ?? 1.0
        audioCoachTimeIntervalMinutes =
            defaults.object(
                forKey: "settings.audioCoach.timeIntervalMinutes"
            ) as? Int ?? 10
        audioCoachTimeIntervalSeconds = min(max(
            defaults.object(forKey: "settings.audioCoach.timeIntervalSeconds") as? Int ??
            ((defaults.object(forKey: "settings.audioCoach.timeIntervalMinutes") as? Int ?? 10) * 60),
            15
        ), 7_200)
        audioCoachCustomRules = (
            defaults.data(forKey: "settings.audioCoach.customRules.v1")
                .flatMap { try? JSONDecoder().decode(
                    [ATHLTHAudioCoachRule].self, from: $0) }
        ) ?? []
        audioCoachGroups = defaults.data(
            forKey: "settings.audioCoach.groups.v1"
        ).flatMap { try? JSONDecoder().decode(
            [ATHLTHAudioCoachGroup].self, from: $0
        ) } ?? []
        audioCoachSavedRuleSets = (
            defaults.data(forKey: "settings.audioCoach.savedRuleSets.v1")
                .flatMap { try? JSONDecoder().decode(
                    [ATHLTHAudioCoachRuleSet].self, from: $0) }
        ) ?? []
        audioCoachSmartSettings = defaults.data(
            forKey: "settings.audioCoach.smartPrompts.v1"
        ).flatMap { try? JSONDecoder().decode(
            ATHLTHAudioCoachSmartSettings.self, from: $0
        ) } ?? {
            var initial = ATHLTHAudioCoachSmartSettings()
            initial.motivationEnabled = true
            initial.motivationIntervalSeconds = 180
            initial.contextualFeedbackEnabled = false
            return initial
        }()
        audioCoachActivityStandards = defaults.data(forKey: "settings.audioCoach.activityStandards.v1")
            .flatMap { try? JSONDecoder().decode([String: WatchAudioCoachConfiguration].self, from: $0) } ?? [:]
        audioCoachProfiles = defaults.data(
            forKey: "settings.audioCoach.profiles.v1"
        ).flatMap { try? JSONDecoder().decode(
            [ATHLTHAudioCoachProfile].self, from: $0
        ) } ?? []
        activeAudioCoachProfileID = defaults.string(
            forKey: "settings.audioCoach.activeProfileID.v1"
        ).flatMap(UUID.init(uuidString:))
        audioCoachAnnounceDistance =
            defaults.object(
                forKey: "settings.audioCoach.announceDistance"
            ) as? Bool ?? true
        audioCoachAnnounceElapsedTime =
            defaults.object(
                forKey: "settings.audioCoach.announceElapsedTime"
            ) as? Bool ?? true
        audioCoachAnnounceAveragePace =
            defaults.object(
                forKey: "settings.audioCoach.announceAveragePace"
            ) as? Bool ?? true
        audioCoachAnnounceClockTime =
            defaults.object(
                forKey: "settings.audioCoach.announceClockTime"
            ) as? Bool ?? false
        audioCoachAnnounceHeartRate =
            defaults.object(
                forKey: "settings.audioCoach.announceHeartRate"
            ) as? Bool ?? false
        audioCoachAnnounceRemainingRouteDistance =
            defaults.object(
                forKey: "settings.audioCoach.announceRemainingRouteDistance"
            ) as? Bool ?? true
        audioCoachAnnounceEstimatedRemainingRouteTime =
            defaults.object(
                forKey: "settings.audioCoach.announceEstimatedRemainingRouteTime"
            ) as? Bool ?? true
        audioCoachAnnounceCurrentWorkoutStep =
            defaults.object(
                forKey: "settings.audioCoach.announceCurrentWorkoutStep"
            ) as? Bool ?? true
        audioCoachAnnounceRemainingStepTime =
            defaults.object(
                forKey: "settings.audioCoach.announceRemainingStepTime"
            ) as? Bool ?? true
        audioCoachAnnounceRemainingStepDistance =
            defaults.object(
                forKey: "settings.audioCoach.announceRemainingStepDistance"
            ) as? Bool ?? true
        audioCoachDuckOtherAudio =
            defaults.object(
                forKey: "settings.audioCoach.duckOtherAudio"
            ) as? Bool ?? true
        audioCoachMuteOtherAudio =
            defaults.object(
                forKey: "settings.audioCoach.muteOtherAudio"
            ) as? Bool ?? false
        audioCoachVoiceIdentifier =
            defaults.string(
                forKey: "settings.audioCoach.voiceIdentifier"
            )
        audioCoachSpeechRate =
            defaults.object(
                forKey: "settings.audioCoach.speechRate"
            ) as? Double ?? 0.48
        audioCoachSpeechStyle =
            ATHLTHCoachSpeechStyle(
                rawValue: defaults.string(
                    forKey: "settings.audioCoach.speechStyle"
                ) ?? ""
            ) ?? .balanced
        audioCoachSpeechVolume =
            defaults.object(
                forKey: "settings.audioCoach.speechVolume"
            ) as? Double ?? 1.0
        audioCoachAnnounceWorkoutStart =
            defaults.object(
                forKey: "settings.audioCoach.announceWorkoutStart"
            ) as? Bool ?? true
        audioCoachAnnouncePauseResume =
            defaults.object(
                forKey: "settings.audioCoach.announcePauseResume"
            ) as? Bool ?? true
        audioCoachAnnounceWorkoutComplete =
            defaults.object(
                forKey: "settings.audioCoach.announceWorkoutComplete"
            ) as? Bool ?? true
        guidanceQuietPeriodSeconds =
            defaults.object(
                forKey: "settings.guidance.quietPeriodSeconds"
            ) as? Int ?? 10

        ghostRaceAudioEnabled =
            defaults.object(
                forKey: "settings.ghostRace.audio.enabled"
            ) as? Bool ?? true
        ghostRaceAudioDistanceIntervalKilometers =
            defaults.object(
                forKey: "settings.ghostRace.audio.distanceKilometers"
            ) as? Double ?? 1.0
        ghostRaceAudioTimeIntervalMinutes =
            defaults.object(
                forKey: "settings.ghostRace.audio.timeMinutes"
            ) as? Int ?? 5
        ghostRaceAudioUseDistance =
            defaults.object(
                forKey: "settings.ghostRace.audio.useDistance"
            ) as? Bool ?? true
        ghostRaceAudioUseTime =
            defaults.object(
                forKey: "settings.ghostRace.audio.useTime"
            ) as? Bool ?? false
        ghostRaceAudioAnnounceLeadChanges =
            defaults.object(
                forKey: "settings.ghostRace.audio.leadChanges"
            ) as? Bool ?? false
        ghostRaceAudioLeadChangeMeters =
            defaults.object(
                forKey: "settings.ghostRace.audio.leadChangeMeters"
            ) as? Double ?? 25
        ghostRaceAudioDelivery =
            WatchAlertDelivery(
                rawValue: defaults.string(
                    forKey: "settings.ghostRace.audio.delivery"
                ) ?? ""
            ) ?? .voice
        ghostRaceAudioLeadChangeDelivery =
            WatchAlertDelivery(
                rawValue: defaults.string(
                    forKey:
                        "settings.ghostRace.audio.leadChangeDelivery"
                ) ?? ""
            ) ?? .haptic
        ghostRaceAudioImportantLeadChangeDelivery =
            WatchAlertDelivery(
                rawValue: defaults.string(
                    forKey:
                        "settings.ghostRace.audio.importantLeadChangeDelivery"
                ) ?? ""
            ) ?? .both
        ghostRaceAudioImportantLeadChangeMeters =
            defaults.object(
                forKey:
                    "settings.ghostRace.audio.importantLeadChangeMeters"
            ) as? Double ?? 50
        ghostRaceStatusDetailMode =
            GhostRaceStatusDetailMode(
                rawValue:
                    defaults.string(
                        forKey:
                            "settings.ghostRace.audio.statusDetailMode"
                    ) ?? ""
            ) ?? .both
        ghostRaceAnnounceOvertakes =
            defaults.object(
                forKey:
                    "settings.ghostRace.audio.announceOvertakes"
            ) as? Bool ?? true
        ghostRaceFinalPhaseEnabled =
            defaults.object(
                forKey:
                    "settings.ghostRace.audio.finalPhaseEnabled"
            ) as? Bool ?? true
        ghostRaceFinalPhaseStartMeters =
            defaults.object(
                forKey:
                    "settings.ghostRace.audio.finalPhaseStartMeters"
            ) as? Double ?? 500
        ghostRaceLiveConnectionAlerts =
            defaults.object(
                forKey:
                    "settings.ghostRace.audio.liveConnectionAlerts"
            ) as? Bool ?? true

        dailyCheckInRemindersEnabled = defaults.object(
            forKey: "settings.dailyCheckInReminders") as? Bool ?? true
        dailyCheckInReminderMinuteOfDay =
            ATHLTHDailyCheckInReminderScheduler.normalizedMinuteOfDay(
                defaults.object(forKey: "settings.dailyCheckInReminderMinuteOfDay")
                    as? Int ?? ATHLTHDailyCheckInReminderScheduler.defaultMinuteOfDay
            )
        plannedWorkoutStartMinuteOfDay = Self.storedWorkoutStartMinuteOfDay(defaults)
        workoutRemindersEnabled = defaults.object(forKey: "settings.workoutReminders") as? Bool ?? true
        friendActivityNotificationsEnabled = defaults.object(forKey: "settings.friendActivityNotifications") as? Bool ?? true
        challengeNotificationsEnabled = defaults.object(forKey: "settings.challengeNotifications") as? Bool ?? true
        messageNotificationsEnabled = defaults.object(forKey: "settings.messageNotifications") as? Bool ?? true
        mentionNotificationsEnabled = defaults.object(forKey: "settings.mentionNotifications") as? Bool ?? true

        spotifyAutoplayLinkedPlaylists =
            defaults.object(
                forKey: "settings.spotifyAutoplayLinkedPlaylists"
            ) as? Bool ?? true
        if let playlistData =
                defaults.data(
                    forKey:
                        "settings.spotifyDefaultPlaylist"
                ),
           let playlist =
                try? JSONDecoder().decode(
                    SpotifyPlaylistReference.self,
                    from: playlistData
                ) {
            spotifyDefaultPlaylist = playlist
        } else {
            spotifyDefaultPlaylist = nil
        }
        spotifyQuickPlaylistOne = Self.savedSpotifyPlaylist(
            defaults, key: "settings.spotifyQuickPlaylistOne"
        )
        spotifyQuickPlaylistTwo = Self.savedSpotifyPlaylist(
            defaults, key: "settings.spotifyQuickPlaylistTwo"
        )
        spotifyQuickPlaylistOneEmoji = Self.resolvedSpotifyShortcutEmoji(
            defaults.string(forKey: "settings.spotifyQuickPlaylistOneEmoji"), index: 1
        )
        spotifyQuickPlaylistTwoEmoji = Self.resolvedSpotifyShortcutEmoji(
            defaults.string(forKey: "settings.spotifyQuickPlaylistTwoEmoji"), index: 2
        )
        watchConnected = defaults.object(forKey: "settings.watchConnected") as? Bool ?? false
        spotifyConnected =
            defaults.object(
                forKey: "settings.spotifyConnected"
            ) as? Bool ?? false
        homeAssistantConnected = defaults.object(forKey: "settings.homeAssistantConnected") as? Bool ?? false

        audioCoachEditedAt = defaults.object(
            forKey: "settings.audioCoach.lastLocalEdit.v1"
        ) as? Date ?? .distantPast
        isInitializing = false
        Self.applySystemLanguage(language, defaults: defaults)
    }

    /// Month names, weekdays and system texts follow the language of the app
    /// process, not our own setting. Align them; iOS applies it on next launch.
    private static func applySystemLanguage(_ language: AppLanguage, defaults: UserDefaults) {
        guard defaults === UserDefaults.standard else { return }
        // Empty means "follow the phone" again after an explicit choice.
        if ATHLTHSurfaceLanguage.save(language == .system ? "" : language.rawValue) {
            WidgetCenter.shared.reloadAllTimelines()
        }
        guard language != .system, defaults.stringArray(forKey: "AppleLanguages")?.first?
                .hasPrefix(language.rawValue) != true else { return }
        defaults.set([language.rawValue], forKey: "AppleLanguages")
    }

    /// Show choices that arrived from the account. They are already in storage,
    /// so they are read again without being saved as a new local change.
    func reloadAccountPreferences() {
        let fresh = AppSettingsStore(defaults: defaults)
        isInitializing = true
        defer {
            isInitializing = false
            ATHLTHWorkoutScreenAwake.refresh()
        }
        func take<Value: Equatable>(_ path: ReferenceWritableKeyPath<AppSettingsStore, Value>) {
            if self[keyPath: path] != fresh[keyPath: path] { self[keyPath: path] = fresh[keyPath: path] }
        }
        take(\.language)
        take(\.measurementPreference)
        take(\.timeFormatPreference)
        take(\.appearance)
        take(\.defaultActivityVisibility)
        take(\.hideRouteStartAndEnd)
        take(\.profileSetupPromptDismissed)
        take(\.profileSetupCompleted)
        take(\.showTrainingFocusOnProfile)
        take(\.showTrainingStatusOnProfile)
        take(\.showCurrentGoalOnProfile)
        take(\.showProfileStatsOnProfile)
        take(\.showPerformanceStatsOnProfile)
        take(\.showWorkoutHistoryOnProfile)
        take(\.lastRunAdvancedSetup)
        take(\.lastWalkAdvancedSetup)
        take(\.lastStrengthAdvancedSetup)
        take(\.autoPauseOutdoorWorkouts)
        take(\.defaultFreeRunEnvironment)
        take(\.keepWorkoutScreenAwake)
        take(\.dimWorkoutScreen)
        take(\.dimWorkoutDelaySeconds)
        take(\.dimWorkoutBrightnessPercent)
        take(\.quickRunStartCountdown)
        take(\.externalWorkoutImportMode)
        take(\.autoPublishCompletedWorkouts)
        take(\.workoutSharingChoiceCompleted)
        take(\.audioCuesEnabled)
        take(\.hapticCuesEnabled)
        take(\.achievementEffects)
        take(\.achievementUnlockSoundsEnabled)
        take(\.achievementUnlockHapticsEnabled)
        take(\.routeAlertsEnabled)
        take(\.routeAlertDeviationMeters)
        take(\.routeAlertGraceSeconds)
        take(\.routeAlertRepeatSeconds)
        take(\.routeAlertDelivery)
        take(\.routeAlertAnnounceBackOnRoute)
        take(\.routeAlertAnnounceUpcomingTurns)
        take(\.routeAlertTurnCueLeadMeters)
        take(\.ghostRaceAudioEnabled)
        take(\.ghostRaceAudioDistanceIntervalKilometers)
        take(\.ghostRaceAudioTimeIntervalMinutes)
        take(\.ghostRaceAudioUseDistance)
        take(\.ghostRaceAudioUseTime)
        take(\.ghostRaceAudioAnnounceLeadChanges)
        take(\.ghostRaceAudioLeadChangeMeters)
        take(\.ghostRaceAudioDelivery)
        take(\.ghostRaceAudioLeadChangeDelivery)
        take(\.ghostRaceAudioImportantLeadChangeDelivery)
        take(\.ghostRaceAudioImportantLeadChangeMeters)
        take(\.ghostRaceStatusDetailMode)
        take(\.ghostRaceAnnounceOvertakes)
        take(\.ghostRaceFinalPhaseEnabled)
        take(\.ghostRaceFinalPhaseStartMeters)
        take(\.ghostRaceLiveConnectionAlerts)
        take(\.dailyCheckInRemindersEnabled)
        take(\.dailyCheckInReminderMinuteOfDay)
        take(\.plannedWorkoutStartMinuteOfDay)
        take(\.workoutRemindersEnabled)
        take(\.friendActivityNotificationsEnabled)
        take(\.challengeNotificationsEnabled)
        take(\.messageNotificationsEnabled)
        take(\.mentionNotificationsEnabled)
        take(\.spotifyAutoplayLinkedPlaylists)
        take(\.spotifyQuickPlaylistOneEmoji)
        take(\.spotifyQuickPlaylistTwoEmoji)
        take(\.spotifyDefaultPlaylist)
        take(\.spotifyQuickPlaylistOne)
        take(\.spotifyQuickPlaylistTwo)
    }

    private func persist() {
        guard !isInitializing else { return }

        defaults.set(language.rawValue, forKey: "settings.language")
        Self.applySystemLanguage(language, defaults: defaults)
        defaults.set(measurementPreference.rawValue, forKey: "settings.measurement")
        defaults.set(timeFormatPreference.rawValue, forKey: "settings.timeFormat")
        defaults.set(appearance.rawValue, forKey: "settings.appearance")
        defaults.set(profileVisibility.rawValue, forKey: "settings.profileVisibility")
        defaults.set(defaultActivityVisibility.rawValue, forKey: "settings.defaultActivityVisibility")
        defaults.set(shareTrainingPresence, forKey: "settings.shareTrainingPresence")
        defaults.set(hideRouteStartAndEnd, forKey: "settings.hideRouteStartAndEnd")

        defaults.set(profileSetupPromptDismissed, forKey: "settings.profileSetupPromptDismissed")
        defaults.set(profileSetupCompleted, forKey: "settings.profileSetupCompleted")
        defaults.set(showTrainingFocusOnProfile, forKey: "settings.showTrainingFocusOnProfile")
        defaults.set(showTrainingStatusOnProfile, forKey: "settings.showTrainingStatusOnProfile")
        defaults.set(showCurrentGoalOnProfile, forKey: "settings.showCurrentGoalOnProfile")
        defaults.set(showProfileStatsOnProfile, forKey: "settings.showProfileStatsOnProfile")
        defaults.set(showPerformanceStatsOnProfile, forKey: "settings.showPerformanceStatsOnProfile")
        defaults.set(showWorkoutHistoryOnProfile, forKey: "settings.showWorkoutHistoryOnProfile")

        defaults.set(trainingDeviceProvider.rawValue, forKey: "settings.trainingDeviceProvider")
        defaults.set(preferredWorkoutCapture.rawValue, forKey: "settings.preferredWorkoutCapture")
        defaults.set(defaultStrengthTracking.rawValue, forKey: "settings.defaultStrengthTracking")
        defaults.set(
            workoutSetupPreference.rawValue,
            forKey: "settings.workoutSetupPreference"
        )
        defaults.set(
            lastRunAdvancedSetup,
            forKey: "settings.lastRunAdvancedSetup"
        )
        defaults.set(
            lastWalkAdvancedSetup,
            forKey: "settings.lastWalkAdvancedSetup"
        )
        defaults.set(
            lastStrengthAdvancedSetup,
            forKey: "settings.lastStrengthAdvancedSetup"
        )
        defaults.set(autoPauseOutdoorWorkouts, forKey: "settings.autoPauseOutdoor")
        defaults.set(defaultFreeRunEnvironment.rawValue, forKey: "settings.defaultFreeRunEnvironment")
        defaults.set(keepWorkoutScreenAwake, forKey: "settings.keepWorkoutScreenAwake")
        defaults.set(dimWorkoutScreen, forKey: "settings.dimWorkoutScreen")
        defaults.set(dimWorkoutDelaySeconds, forKey: "settings.dimWorkoutDelaySeconds")
        defaults.set(dimWorkoutBrightnessPercent, forKey: "settings.dimWorkoutBrightnessPercent")
        defaults.set(quickRunStartCountdown.rawValue, forKey: "settings.quickRunStartCountdown")
        defaults.set(appleHealthIntegrationEnabled, forKey: "settings.appleHealthIntegrationEnabled")
        defaults.set(backgroundHealthSyncEnabled, forKey: "settings.backgroundHealthSyncEnabled")
        defaults.set(externalWorkoutImportMode.rawValue, forKey: "settings.externalWorkoutImportMode")
        defaults.set(autoPublishCompletedWorkouts, forKey: "settings.autoPublishCompletedWorkouts")
        defaults.set(includeWorkoutHealthDataByDefault, forKey: "settings.includeWorkoutHealthDataByDefault")
        defaults.set(
            workoutSharingChoiceCompleted,
            forKey: "settings.workoutSharingChoiceCompleted"
        )
        defaults.set(audioCuesEnabled, forKey: "settings.audioCues")
        defaults.set(hapticCuesEnabled, forKey: "settings.hapticCues")
        defaults.set(
            achievementEffects.rawValue,
            forKey:
                "settings.achievements.effects"
        )
        defaults.set(
            achievementUnlockSoundsEnabled,
            forKey:
                "settings.achievements.unlockSounds"
        )
        defaults.set(
            achievementUnlockHapticsEnabled,
            forKey:
                "settings.achievements.unlockHaptics"
        )

        defaults.set(
            routeAlertsEnabled,
            forKey: "settings.routeAlerts.enabled"
        )
        defaults.set(
            routeAlertDeviationMeters,
            forKey: "settings.routeAlerts.deviationMeters"
        )
        defaults.set(
            routeAlertGraceSeconds,
            forKey: "settings.routeAlerts.graceSeconds"
        )
        defaults.set(
            routeAlertRepeatSeconds,
            forKey: "settings.routeAlerts.repeatSeconds"
        )
        defaults.set(
            routeAlertDelivery.rawValue,
            forKey: "settings.routeAlerts.delivery"
        )
        defaults.set(
            routeAlertAnnounceBackOnRoute,
            forKey: "settings.routeAlerts.announceBackOnRoute"
        )
        defaults.set(
            routeAlertAnnounceUpcomingTurns,
            forKey: "settings.routeAlerts.announceUpcomingTurns"
        )
        defaults.set(
            routeAlertTurnCueLeadMeters,
            forKey: "settings.routeAlerts.turnCueLeadMeters"
        )

        defaults.set(
            audioCoachEnabledByDefault,
            forKey: "settings.audioCoach.enabledByDefault"
        )
        defaults.set(
            audioCoachLanguage.rawValue,
            forKey: "settings.audioCoach.language"
        )
        defaults.set(
            audioCoachOutputPreference.rawValue,
            forKey: "settings.audioCoach.outputPreference"
        )
        defaults.set(
            audioCoachDistanceTriggerEnabled,
            forKey: "settings.audioCoach.distanceTriggerEnabled"
        )
        defaults.set(
            audioCoachTimeTriggerEnabled,
            forKey: "settings.audioCoach.timeTriggerEnabled"
        )
        defaults.set(
            audioCoachDistanceIntervalKilometers,
            forKey: "settings.audioCoach.distanceIntervalKilometers"
        )
        defaults.set(
            audioCoachTimeIntervalMinutes,
            forKey: "settings.audioCoach.timeIntervalMinutes"
        )
        defaults.set(
            audioCoachTimeIntervalSeconds,
            forKey: "settings.audioCoach.timeIntervalSeconds"
        )
        defaults.set(
            try? JSONEncoder().encode(audioCoachCustomRules),
            forKey: "settings.audioCoach.customRules.v1"
        )
        defaults.set(
            try? JSONEncoder().encode(audioCoachGroups),
            forKey: "settings.audioCoach.groups.v1"
        )
        defaults.set(
            try? JSONEncoder().encode(audioCoachSavedRuleSets),
            forKey: "settings.audioCoach.savedRuleSets.v1"
        )
        defaults.set(
            try? JSONEncoder().encode(audioCoachSmartSettings),
            forKey: "settings.audioCoach.smartPrompts.v1"
        )
        defaults.set(
            try? JSONEncoder().encode(audioCoachActivityStandards),
            forKey: "settings.audioCoach.activityStandards.v1"
        )
        defaults.set(
            try? JSONEncoder().encode(audioCoachProfiles),
            forKey: "settings.audioCoach.profiles.v1"
        )
        defaults.set(
            activeAudioCoachProfileID?.uuidString,
            forKey: "settings.audioCoach.activeProfileID.v1"
        )
        defaults.set(
            audioCoachAnnounceDistance,
            forKey: "settings.audioCoach.announceDistance"
        )
        defaults.set(
            audioCoachAnnounceElapsedTime,
            forKey: "settings.audioCoach.announceElapsedTime"
        )
        defaults.set(
            audioCoachAnnounceAveragePace,
            forKey: "settings.audioCoach.announceAveragePace"
        )
        defaults.set(
            audioCoachAnnounceClockTime,
            forKey: "settings.audioCoach.announceClockTime"
        )
        defaults.set(
            audioCoachAnnounceHeartRate,
            forKey: "settings.audioCoach.announceHeartRate"
        )
        defaults.set(
            audioCoachAnnounceRemainingRouteDistance,
            forKey: "settings.audioCoach.announceRemainingRouteDistance"
        )
        defaults.set(
            audioCoachAnnounceEstimatedRemainingRouteTime,
            forKey: "settings.audioCoach.announceEstimatedRemainingRouteTime"
        )
        defaults.set(
            audioCoachAnnounceCurrentWorkoutStep,
            forKey: "settings.audioCoach.announceCurrentWorkoutStep"
        )
        defaults.set(
            audioCoachAnnounceRemainingStepTime,
            forKey: "settings.audioCoach.announceRemainingStepTime"
        )
        defaults.set(
            audioCoachAnnounceRemainingStepDistance,
            forKey: "settings.audioCoach.announceRemainingStepDistance"
        )
        defaults.set(
            audioCoachDuckOtherAudio,
            forKey: "settings.audioCoach.duckOtherAudio"
        )
        defaults.set(
            audioCoachMuteOtherAudio,
            forKey: "settings.audioCoach.muteOtherAudio"
        )
        if let audioCoachVoiceIdentifier {
            defaults.set(
                audioCoachVoiceIdentifier,
                forKey: "settings.audioCoach.voiceIdentifier"
            )
        } else {
            defaults.removeObject(
                forKey: "settings.audioCoach.voiceIdentifier"
            )
        }
        defaults.set(
            audioCoachSpeechRate,
            forKey: "settings.audioCoach.speechRate"
        )
        defaults.set(
            audioCoachSpeechStyle.rawValue,
            forKey: "settings.audioCoach.speechStyle"
        )
        defaults.set(
            audioCoachSpeechVolume,
            forKey: "settings.audioCoach.speechVolume"
        )
        defaults.set(
            audioCoachAnnounceWorkoutStart,
            forKey: "settings.audioCoach.announceWorkoutStart"
        )
        defaults.set(
            audioCoachAnnouncePauseResume,
            forKey: "settings.audioCoach.announcePauseResume"
        )
        defaults.set(
            audioCoachAnnounceWorkoutComplete,
            forKey: "settings.audioCoach.announceWorkoutComplete"
        )
        defaults.set(
            guidanceQuietPeriodSeconds,
            forKey: "settings.guidance.quietPeriodSeconds"
        )

        defaults.set(
            ghostRaceAudioEnabled,
            forKey: "settings.ghostRace.audio.enabled"
        )
        defaults.set(
            ghostRaceAudioDistanceIntervalKilometers,
            forKey: "settings.ghostRace.audio.distanceKilometers"
        )
        defaults.set(
            ghostRaceAudioTimeIntervalMinutes,
            forKey: "settings.ghostRace.audio.timeMinutes"
        )
        defaults.set(
            ghostRaceAudioUseDistance,
            forKey: "settings.ghostRace.audio.useDistance"
        )
        defaults.set(
            ghostRaceAudioUseTime,
            forKey: "settings.ghostRace.audio.useTime"
        )
        defaults.set(
            ghostRaceAudioAnnounceLeadChanges,
            forKey: "settings.ghostRace.audio.leadChanges"
        )
        defaults.set(
            ghostRaceAudioLeadChangeMeters,
            forKey: "settings.ghostRace.audio.leadChangeMeters"
        )
        defaults.set(
            ghostRaceAudioDelivery.rawValue,
            forKey: "settings.ghostRace.audio.delivery"
        )
        defaults.set(
            ghostRaceAudioLeadChangeDelivery.rawValue,
            forKey:
                "settings.ghostRace.audio.leadChangeDelivery"
        )
        defaults.set(
            ghostRaceAudioImportantLeadChangeDelivery.rawValue,
            forKey:
                "settings.ghostRace.audio.importantLeadChangeDelivery"
        )
        defaults.set(
            ghostRaceAudioImportantLeadChangeMeters,
            forKey:
                "settings.ghostRace.audio.importantLeadChangeMeters"
        )
        defaults.set(
            ghostRaceStatusDetailMode.rawValue,
            forKey:
                "settings.ghostRace.audio.statusDetailMode"
        )
        defaults.set(
            ghostRaceAnnounceOvertakes,
            forKey:
                "settings.ghostRace.audio.announceOvertakes"
        )
        defaults.set(
            ghostRaceFinalPhaseEnabled,
            forKey:
                "settings.ghostRace.audio.finalPhaseEnabled"
        )
        defaults.set(
            ghostRaceFinalPhaseStartMeters,
            forKey:
                "settings.ghostRace.audio.finalPhaseStartMeters"
        )
        defaults.set(
            ghostRaceLiveConnectionAlerts,
            forKey:
                "settings.ghostRace.audio.liveConnectionAlerts"
        )

        defaults.set(dailyCheckInRemindersEnabled,
                     forKey: "settings.dailyCheckInReminders")
        defaults.set(dailyCheckInReminderMinuteOfDay,
                     forKey: "settings.dailyCheckInReminderMinuteOfDay")
        defaults.set(plannedWorkoutStartMinuteOfDay, forKey: "settings.plannedWorkoutStartMinuteOfDay")
        defaults.set(workoutRemindersEnabled, forKey: "settings.workoutReminders")
        defaults.set(friendActivityNotificationsEnabled, forKey: "settings.friendActivityNotifications")
        defaults.set(challengeNotificationsEnabled, forKey: "settings.challengeNotifications")
        defaults.set(messageNotificationsEnabled, forKey: "settings.messageNotifications")
        defaults.set(mentionNotificationsEnabled, forKey: "settings.mentionNotifications")

        defaults.set(spotifyAutoplayLinkedPlaylists, forKey: "settings.spotifyAutoplayLinkedPlaylists")
        if let spotifyDefaultPlaylist,
           let playlistData =
                try? JSONEncoder().encode(
                    spotifyDefaultPlaylist
                ) {
            defaults.set(
                playlistData,
                forKey:
                    "settings.spotifyDefaultPlaylist"
            )
        } else {
            defaults.removeObject(
                forKey:
                    "settings.spotifyDefaultPlaylist"
            )
        }
        Self.storeSpotifyPlaylist(
            spotifyQuickPlaylistOne, defaults: defaults,
            key: "settings.spotifyQuickPlaylistOne"
        )
        Self.storeSpotifyPlaylist(
            spotifyQuickPlaylistTwo, defaults: defaults,
            key: "settings.spotifyQuickPlaylistTwo"
        )
        defaults.set(spotifyQuickPlaylistOneEmoji, forKey: "settings.spotifyQuickPlaylistOneEmoji")
        defaults.set(spotifyQuickPlaylistTwoEmoji, forKey: "settings.spotifyQuickPlaylistTwoEmoji")
        defaults.set(watchConnected, forKey: "settings.watchConnected")
        defaults.set(spotifyConnected, forKey: "settings.spotifyConnected")
        defaults.set(homeAssistantConnected, forKey: "settings.homeAssistantConnected")
    }

    // Account-scoped preference. Only an explicit user choice is authored;
    // changing one workout's setup must not change the account default.
    func selectAccountWorkoutSetup(_ preference: WorkoutSetupPreference, ownerID: UUID) {
        let record = ATHLTHWorkoutSetupAccountRecord(
            mode: preference.rawValue, editedAt: Date().timeIntervalSince1970
        )
        AccountLocalStorage.write(record, name: "workoutSetupAccountPreference", userID: ownerID)
        workoutSetupPreference = preference
    }

    func accountWorkoutSetupRecord(ownerID: UUID) -> ATHLTHWorkoutSetupAccountRecord? {
        AccountLocalStorage.read(ATHLTHWorkoutSetupAccountRecord.self,
                                 name: "workoutSetupAccountPreference", userID: ownerID)
    }

    func applyAccountWorkoutSetup(_ record: ATHLTHWorkoutSetupAccountRecord, ownerID: UUID) {
        guard let preference = WorkoutSetupPreference(rawValue: record.mode) else { return }
        AccountLocalStorage.write(record, name: "workoutSetupAccountPreference", userID: ownerID)
        if workoutSetupPreference != preference { workoutSetupPreference = preference }
    }

    func restoreAccountWorkoutSetup(ownerID: UUID, preserveLegacy: Bool = false) {
        let ownerKey = "settings.workoutSetupAccountOwner.v1"
        let previousOwner = defaults.string(forKey: ownerKey)
        if let record = accountWorkoutSetupRecord(ownerID: ownerID), record.valid {
            applyAccountWorkoutSetup(record, ownerID: ownerID)
        } else if previousOwner == nil, preserveLegacy, workoutSetupPreference != .lastUsed {
            // Upgrade an existing installation without making the old local
            // default newer than any already-authored cloud preference.
            let legacy = ATHLTHWorkoutSetupAccountRecord(mode: workoutSetupPreference.rawValue, editedAt: 0)
            applyAccountWorkoutSetup(legacy, ownerID: ownerID)
        } else if workoutSetupPreference != .lastUsed {
            workoutSetupPreference = .lastUsed
        }
        defaults.set(ownerID.uuidString, forKey: ownerKey)
    }

    func resolvedAdvancedSetup(
        for activity: WorkoutSetupActivity
    ) -> Bool {
        switch workoutSetupPreference {
        case .basic:
            return false
        case .advanced:
            return true
        case .lastUsed:
            switch activity {
            case .running:
                return lastRunAdvancedSetup
            case .walking:
                return lastWalkAdvancedSetup
            case .strength:
                return lastStrengthAdvancedSetup
            }
        }
    }

    func recordAdvancedSetup(
        _ advanced: Bool,
        for activity: WorkoutSetupActivity
    ) {
        guard workoutSetupPreference == .lastUsed
        else {
            return
        }

        switch activity {
        case .running:
            lastRunAdvancedSetup = advanced
        case .walking:
            lastWalkAdvancedSetup = advanced
        case .strength:
            lastStrengthAdvancedSetup = advanced
            defaultStrengthTracking =
                advanced
                    ? .advanced
                    : .simple
        }
    }

    var routeAlertConfiguration: WatchRouteAlertConfiguration {
        WatchRouteAlertConfiguration(
            enabled: routeAlertsEnabled,
            deviationMeters:
                min(
                    max(routeAlertDeviationMeters, 20),
                    500
                ),
            graceSeconds:
                TimeInterval(
                    min(
                        max(routeAlertGraceSeconds, 0),
                        120
                    )
                ),
            repeatSeconds:
                TimeInterval(
                    min(
                        max(routeAlertRepeatSeconds, 30),
                        600
                    )
                ),
            delivery: routeAlertDelivery,
            announceBackOnRoute: routeAlertAnnounceBackOnRoute,
            announceUpcomingTurns: routeAlertAnnounceUpcomingTurns,
            turnCueLeadMeters: routeAlertTurnCueLeadMeters
        )
    }

    /// The four defaults use exactly the same configuration and rules as a
    /// workout-scoped circle editor. Missing entries inherit the old defaults.
    func activityStandard(_ activity: ATHLTHCoachStandardActivity) -> WatchAudioCoachConfiguration {
        if let saved = audioCoachActivityStandards[activity.rawValue] { return saved }
        var value = audioCoachConfiguration(enabled: audioCoachEnabledByDefault)
        // Migration is non-destructive: preserve the original general profile
        // and the separate legacy strength preferences until edited explicitly.
        if activity == .walking { value.announceAveragePace = false }
        if activity.includesStrength {
            let legacy = StrengthAdvancedConfiguration.savedDefaults().audioCoach
            value.copyStrengthCues(from: legacy.watchConfiguration)
            if activity == .strength {
                value.enabled = legacy.enabled
                value.distanceIntervalMeters = nil
                value.announceDistance = false
                value.announceAveragePace = false
                value.announceRemainingRouteDistance = false
                value.announceEstimatedRemainingRouteTime = false
                value.customRules = legacy.customStrengthEventRules ?? []
                value.coachGroups = []
                value.timeIntervalSeconds = nil
            }
        }
        // Never persist route-specific distance or active voice leases as a default.
        value.routeDistanceMeters = nil
        value.preferIPhoneAudioWhenReachable = nil
        value.useAcknowledgedVoiceLease = nil
        return value
    }

    func saveActivityStandard(_ activity: ATHLTHCoachStandardActivity, draft: AudioCoachDraft) {
        var standards = audioCoachActivityStandards
        // Freeze all four migrated defaults together on the first explicit
        // edit so iPhone and iPad subsequently resolve the same templates.
        for kind in ATHLTHCoachStandardActivity.allCases where standards[kind.rawValue] == nil {
            var inherited = AudioCoachDraft()
            inherited.load(from: self, standardActivity: kind)
            standards[kind.rawValue] = inherited.templateConfiguration()
        }
        standards[activity.rawValue] = draft.templateConfiguration()
        if standards != audioCoachActivityStandards {
            audioCoachActivityStandards = standards
        }
    }

    func defaultAudioCoachConfiguration(for workout: PlannedSession) -> WatchAudioCoachConfiguration {
        guard let activity = ATHLTHCoachStandardActivity.resolve(for: workout) else {
            return audioCoachConfiguration(enabled: audioCoachEnabledByDefault)
        }
        return applyingFuelVoice(to: activityStandard(activity))
    }

    func audioCoachConfiguration(
        enabled: Bool,
        routeDistanceMeters: Double? = nil
    ) -> WatchAudioCoachConfiguration {
        var configuration = WatchAudioCoachConfiguration(
            enabled: enabled,
            language: audioCoachLanguage,
            distanceIntervalMeters:
                audioCoachDistanceTriggerEnabled
                    ? audioCoachDistanceIntervalKilometers * 1_000
                    : nil,
            timeIntervalSeconds:
                audioCoachTimeTriggerEnabled
                    ? Double(min(max(audioCoachTimeIntervalSeconds, 15), 7_200))
                    : nil,
            customRules: audioCoachCustomRules.isEmpty ? nil
                : Array(audioCoachCustomRules.prefix(20)),
            smartPrompts: audioCoachSmartSettings,
            announceDistance: audioCoachAnnounceDistance,
            announceElapsedTime: audioCoachAnnounceElapsedTime,
            announceAveragePace: audioCoachAnnounceAveragePace,
            announceClockTime: audioCoachAnnounceClockTime,
            announceHeartRate: audioCoachAnnounceHeartRate,
            announceRemainingRouteDistance:
                audioCoachAnnounceRemainingRouteDistance,
            announceEstimatedRemainingRouteTime:
                audioCoachAnnounceEstimatedRemainingRouteTime,
            routeDistanceMeters: routeDistanceMeters,
            announceCurrentWorkoutStep:
                audioCoachAnnounceCurrentWorkoutStep,
            announceRemainingStepTime:
                audioCoachAnnounceRemainingStepTime,
            announceRemainingStepDistance:
                audioCoachAnnounceRemainingStepDistance,
            duckOtherAudio:
                audioCoachDuckOtherAudio,
            muteOtherAudio:
                audioCoachMuteOtherAudio,
            guidanceQuietPeriodSeconds:
                TimeInterval(
                    min(
                        max(
                            guidanceQuietPeriodSeconds,
                            0
                        ),
                        30
                    )
                ),
            voiceIdentifier:
                audioCoachVoiceIdentifier,
            speechRate:
                Float(
                    min(
                        max(
                            audioCoachSpeechRate,
                            0.35
                        ),
                        0.65
                    )
                ),
            speechVolume:
                Float(
                    min(
                        max(
                            audioCoachSpeechVolume,
                            0.2
                        ),
                        1.0
                    )
                ),
            speechStyle: audioCoachSpeechStyle,
            announceWorkoutStart:
                audioCoachAnnounceWorkoutStart,
            announcePauseResume:
                audioCoachAnnouncePauseResume,
            announceWorkoutComplete:
                audioCoachAnnounceWorkoutComplete
        )

        configuration.coachGroups = audioCoachGroups
        configuration.outputPreference = audioCoachOutputPreference
        return applyingFuelVoice(to: configuration)
    }

    /// Persist the same draft model used by Quick Train and planned workouts.
    /// This updates global defaults only when the athlete edits Settings.
    func updateAudioCoachDefaults(from draft: AudioCoachDraft) {
        // Avoid 28 redundant @Published writes for every voice-slider tick.
        if audioCoachEnabledByDefault != draft.enabled { audioCoachEnabledByDefault = draft.enabled }
        if audioCoachDistanceTriggerEnabled != draft.distanceTriggerEnabled { audioCoachDistanceTriggerEnabled = draft.distanceTriggerEnabled }
        if audioCoachTimeTriggerEnabled != draft.timeTriggerEnabled { audioCoachTimeTriggerEnabled = draft.timeTriggerEnabled }
        if audioCoachDistanceIntervalKilometers != draft.distanceIntervalKilometers { audioCoachDistanceIntervalKilometers = draft.distanceIntervalKilometers }
        if audioCoachTimeIntervalMinutes != draft.timeIntervalMinutes { audioCoachTimeIntervalMinutes = draft.timeIntervalMinutes }
        if audioCoachTimeIntervalSeconds != draft.timeIntervalSeconds { audioCoachTimeIntervalSeconds = draft.timeIntervalSeconds }
        if audioCoachCustomRules != Array(draft.customRules.prefix(20)) { audioCoachCustomRules = Array(draft.customRules.prefix(20)) }
        if audioCoachGroups != draft.coachGroups { audioCoachGroups = draft.coachGroups }
        if audioCoachSmartSettings != draft.smartPrompts { audioCoachSmartSettings = draft.smartPrompts }
        if audioCoachAnnounceDistance != draft.announceDistance { audioCoachAnnounceDistance = draft.announceDistance }
        if audioCoachAnnounceElapsedTime != draft.announceElapsedTime { audioCoachAnnounceElapsedTime = draft.announceElapsedTime }
        if audioCoachAnnounceAveragePace != draft.announceAveragePace { audioCoachAnnounceAveragePace = draft.announceAveragePace }
        if audioCoachAnnounceClockTime != draft.announceClockTime { audioCoachAnnounceClockTime = draft.announceClockTime }
        if audioCoachAnnounceHeartRate != draft.announceHeartRate { audioCoachAnnounceHeartRate = draft.announceHeartRate }
        if audioCoachAnnounceRemainingRouteDistance != draft.announceRemainingRouteDistance { audioCoachAnnounceRemainingRouteDistance = draft.announceRemainingRouteDistance }
        if audioCoachAnnounceEstimatedRemainingRouteTime != draft.announceEstimatedRemainingRouteTime { audioCoachAnnounceEstimatedRemainingRouteTime = draft.announceEstimatedRemainingRouteTime }
        if audioCoachAnnounceCurrentWorkoutStep != draft.announceCurrentWorkoutStep { audioCoachAnnounceCurrentWorkoutStep = draft.announceCurrentWorkoutStep }
        if audioCoachAnnounceRemainingStepTime != draft.announceRemainingStepTime { audioCoachAnnounceRemainingStepTime = draft.announceRemainingStepTime }
        if audioCoachAnnounceRemainingStepDistance != draft.announceRemainingStepDistance { audioCoachAnnounceRemainingStepDistance = draft.announceRemainingStepDistance }
        if audioCoachAnnounceWorkoutStart != draft.announceWorkoutStart { audioCoachAnnounceWorkoutStart = draft.announceWorkoutStart }
        if audioCoachAnnouncePauseResume != draft.announcePauseResume { audioCoachAnnouncePauseResume = draft.announcePauseResume }
        if audioCoachAnnounceWorkoutComplete != draft.announceWorkoutComplete { audioCoachAnnounceWorkoutComplete = draft.announceWorkoutComplete }
        if audioCoachLanguage != draft.language { audioCoachLanguage = draft.language }
        if audioCoachVoiceIdentifier != draft.voiceIdentifier { audioCoachVoiceIdentifier = draft.voiceIdentifier }
        if audioCoachSpeechRate != draft.speechRate { audioCoachSpeechRate = draft.speechRate }
        if audioCoachSpeechVolume != draft.speechVolume { audioCoachSpeechVolume = draft.speechVolume }
        if audioCoachSpeechStyle != draft.speechStyle { audioCoachSpeechStyle = draft.speechStyle }
        if audioCoachDuckOtherAudio != draft.duckOtherAudio { audioCoachDuckOtherAudio = draft.duckOtherAudio }
        if audioCoachMuteOtherAudio != draft.muteOtherAudio { audioCoachMuteOtherAudio = draft.muteOtherAudio }
        if guidanceQuietPeriodSeconds != Int(draft.guidanceQuietPeriodSeconds) { guidanceQuietPeriodSeconds = Int(draft.guidanceQuietPeriodSeconds) }
    }

    /// Append the current signed-in athlete's voice plan to any approved
    /// Audio Coach configuration, including saved workout templates that
    /// predate the feature. Never enable Audio Coach just for fuel.
    func applyingFuelVoice(
        to incoming: WatchAudioCoachConfiguration,
        userID: UUID? = nil
    ) -> WatchAudioCoachConfiguration {
        var configuration = incoming
        // Output follows the athlete's global setting, even for workout
        // templates saved before cross-device coaching was introduced.
        configuration.outputPreference = audioCoachOutputPreference
        configuration.fuelReminderIntervalMinutes = nil
        configuration.fuelReminderDurationMinutes = nil
        configuration.fuelCarbohydrateGramsPerHour = nil
        configuration.fuelFluidMLPerHour = nil

        let tools = AthleteToolsStore.shared
        guard configuration.enabled,
              let activeUserID = tools.userID,
              userID == nil || userID == activeUserID,
              tools.data.fuelVoiceEnabled == true
        else { return configuration }

        let fuel = tools.data.fuel
        guard fuel.valid,
              fuel.carbohydrateGramsPerHour > 0 || fuel.fluidMLPerHour > 0
        else { return configuration }

        configuration.fuelReminderIntervalMinutes = fuel.intervalMinutes
        configuration.fuelReminderDurationMinutes = fuel.durationMinutes
        configuration.fuelCarbohydrateGramsPerHour = fuel.carbohydrateGramsPerHour
        configuration.fuelFluidMLPerHour = fuel.fluidMLPerHour
        return configuration
    }

    var ghostRaceAudioConfiguration:
        WatchGhostRaceAudioConfiguration {
        WatchGhostRaceAudioConfiguration(
            enabled: ghostRaceAudioEnabled,
            distanceIntervalMeters:
                ghostRaceAudioUseDistance
                    ? max(
                        ghostRaceAudioDistanceIntervalKilometers,
                        0.25
                    ) * 1_000
                    : nil,
            timeIntervalSeconds:
                ghostRaceAudioUseTime
                    ? TimeInterval(
                        max(
                            ghostRaceAudioTimeIntervalMinutes,
                            1
                        ) * 60
                    )
                    : nil,
            announceLeadChanges:
                ghostRaceAudioAnnounceLeadChanges,
            leadChangeThresholdMeters:
                min(
                    max(
                        ghostRaceAudioLeadChangeMeters,
                        10
                    ),
                    250
                ),
            delivery:
                ghostRaceAudioDelivery,
            periodicDelivery:
                ghostRaceAudioDelivery,
            leadChangeDelivery:
                ghostRaceAudioLeadChangeDelivery,
            importantLeadChangeDelivery:
                ghostRaceAudioImportantLeadChangeDelivery,
            importantLeadChangeMeters:
                min(
                    max(
                        ghostRaceAudioImportantLeadChangeMeters,
                        ghostRaceAudioLeadChangeMeters
                    ),
                    500
                ),
            statusDetailMode:
                ghostRaceStatusDetailMode,
            announceOvertakes:
                ghostRaceAnnounceOvertakes,
            finalPhaseEnabled:
                ghostRaceFinalPhaseEnabled,
            finalPhaseStartMeters:
                min(
                    max(
                        ghostRaceFinalPhaseStartMeters,
                        200
                    ),
                    1_000
                ),
            liveConnectionAlerts:
                ghostRaceLiveConnectionAlerts
        )
    }

    func connectionState(for integration: IntegrationKind) -> Bool {
        switch integration {
        case .appleHealth: return healthConnected
        case .appleWatch: return watchConnected
        case .spotify: return spotifyConnected
        case .homeAssistant: return homeAssistantConnected
        }
    }
}
