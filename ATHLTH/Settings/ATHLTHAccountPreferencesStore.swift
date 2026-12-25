import Combine
import Foundation
import Supabase

/// Any stored choice as JSON, so all of them share one table in Supabase.
enum ATHLTHPreferenceValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([ATHLTHPreferenceValue])
    case object([String: ATHLTHPreferenceValue])

    init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        if box.decodeNil() { self = .null }
        else if let value = try? box.decode(Bool.self) { self = .bool(value) }
        else if let value = try? box.decode(Double.self) { self = .number(value) }
        else if let value = try? box.decode(String.self) { self = .string(value) }
        else if let value = try? box.decode([ATHLTHPreferenceValue].self) { self = .array(value) }
        else { self = .object(try box.decode([String: ATHLTHPreferenceValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        switch self {
        case .null: try box.encodeNil()
        case .bool(let value): try box.encode(value)
        case .number(let value): try box.encode(value)
        case .string(let value): try box.encode(value)
        case .array(let value): try box.encode(value)
        case .object(let value): try box.encode(value)
        }
    }

    private static let dataKey = "$data"

    /// A plain value in UserDefaults. Other kinds are not synced.
    init?(stored: Any?) {
        switch stored {
        case let value as String: self = .string(value)
        case let value as Data: self = .object([Self.dataKey: .string(value.base64EncodedString())])
        case let value as NSNumber:
            self = CFGetTypeID(value) == CFBooleanGetTypeID() ? .bool(value.boolValue) : .number(value.doubleValue)
        default: return nil
        }
    }

    var storable: Any? {
        switch self {
        case .bool(let value): return value
        case .number(let value): return value
        case .string(let value): return value
        case .object(let value):
            guard case .string(let text)? = value[Self.dataKey] else { return nil }
            return Data(base64Encoded: text)
        case .null, .array: return nil
        }
    }
}

/// What belongs to the account. Permissions, connected devices, health data
/// and the private diary stay on the phone and must not be added here.
enum ATHLTHAccountPreferenceKeys {
    /// Already stored per account with AccountLocalStorage.
    static let account = [
        "profileLayout",
        "friendsFeedAutomaticSharing.v223",
        "feedSharingStart.runningRecords",
        "feedSharingStart.strengthRecords",
        "feedSharingStart.trophies",
        "showcaseSharingPutAway",
        "libraryDisplayModeV2",
        "libraryColumnPreferenceV1",
        "strengthBarDefaultMassV1",
        "strengthBarExerciseMassV1",
        "strengthAvailablePlatesV1",
        "spotifyMusicPresets",
        "calendarSyncEnabled"
    ]

    /// Stored once per phone until now.
    static let phone = [
        "settings.language",
        "settings.measurement",
        "settings.timeFormat",
        "settings.appearance",
        "settings.defaultActivityVisibility",
        "settings.hideRouteStartAndEnd",
        "settings.profileSetupPromptDismissed",
        "settings.profileSetupCompleted",
        "settings.showTrainingFocusOnProfile",
        "settings.showTrainingStatusOnProfile",
        "settings.showCurrentGoalOnProfile",
        "settings.showProfileStatsOnProfile",
        "settings.showPerformanceStatsOnProfile",
        "settings.showWorkoutHistoryOnProfile",
        "settings.lastRunAdvancedSetup",
        "settings.lastWalkAdvancedSetup",
        "settings.lastStrengthAdvancedSetup",
        "settings.autoPauseOutdoor",
        "settings.defaultFreeRunEnvironment",
        "settings.keepWorkoutScreenAwake",
        "settings.dimWorkoutScreen",
        "settings.dimWorkoutDelaySeconds",
        "settings.dimWorkoutBrightnessPercent",
        "settings.quickRunStartCountdown",
        "settings.externalWorkoutImportMode",
        "settings.autoPublishCompletedWorkouts",
        "settings.workoutSharingChoiceCompleted",
        "settings.audioCues",
        "settings.hapticCues",
        "settings.achievements.effects",
        "settings.achievements.unlockSounds",
        "settings.achievements.unlockHaptics",
        "settings.routeAlerts.enabled",
        "settings.routeAlerts.deviationMeters",
        "settings.routeAlerts.graceSeconds",
        "settings.routeAlerts.repeatSeconds",
        "settings.routeAlerts.delivery",
        "settings.routeAlerts.announceBackOnRoute",
        "settings.routeAlerts.announceUpcomingTurns",
        "settings.routeAlerts.turnCueLeadMeters",
        "settings.ghostRace.audio.enabled",
        "settings.ghostRace.audio.distanceKilometers",
        "settings.ghostRace.audio.timeMinutes",
        "settings.ghostRace.audio.useDistance",
        "settings.ghostRace.audio.useTime",
        "settings.ghostRace.audio.leadChanges",
        "settings.ghostRace.audio.leadChangeMeters",
        "settings.ghostRace.audio.delivery",
        "settings.ghostRace.audio.leadChangeDelivery",
        "settings.ghostRace.audio.importantLeadChangeDelivery",
        "settings.ghostRace.audio.importantLeadChangeMeters",
        "settings.ghostRace.audio.statusDetailMode",
        "settings.ghostRace.audio.announceOvertakes",
        "settings.ghostRace.audio.finalPhaseEnabled",
        "settings.ghostRace.audio.finalPhaseStartMeters",
        "settings.ghostRace.audio.liveConnectionAlerts",
        "settings.dailyCheckInReminders",
        "settings.dailyCheckInReminderMinuteOfDay",
        "settings.plannedWorkoutStartMinuteOfDay",
        "settings.workoutReminders",
        "settings.friendActivityNotifications",
        "settings.challengeNotifications",
        "settings.messageNotifications",
        "settings.mentionNotifications",
        "settings.spotifyAutoplayLinkedPlaylists",
        "settings.spotifyQuickPlaylistOneEmoji",
        "settings.spotifyQuickPlaylistTwoEmoji",
        "settings.spotifyDefaultPlaylist",
        "settings.spotifyQuickPlaylistOne",
        "settings.spotifyQuickPlaylistTwo",
        "athlth.appearance.theme",
        "athlth.running.paceUnitPreference.v1",
        "athlth.watch.preferredQuickRunCompetition",
        "athlth.treadmill.presetCount",
        "athlth.treadmill.presetSpeeds",
        "athlth.ghostRace.live.advancedMode",
        "athlth.ghostRace.replay.advancedMode",
        "athlth.ghostRace.target.advancedMode",
        "athlth.planWorkspace.advancedMode",
        "athlth.workoutPreview.advanced.v1",
        "athlth.routes.browse.viewMode.v2",
        "athlth.routes.picker.length.v1",
        "athlth.routes.picker.maxLength.v1",
        "athlth.routes.picker.minLength.v1",
        "athlth.routes.picker.runPace.v1",
        "athlth.routes.picker.sort.v1",
        "athlth.routes.picker.visibility.v1",
        "athlth.share.routeStyle",
        "athlth.share.satellite"
    ]

    /// Kept for a new account on the same phone, so the language does not jump.
    static let keptForNewAccount: Set<String> = [
        "settings.language", "settings.measurement", "settings.timeFormat", "settings.appearance", "athlth.appearance.theme"
    ]
}

enum ATHLTHAccountPreferenceAction: Equatable {
    case none, acknowledge, download, upload, remove

    /// `acknowledged` is what this phone and the account last agreed on. Only a
    /// change made here since then is sent; otherwise the account decides.
    static func choose(local: ATHLTHPreferenceValue?, remote: ATHLTHPreferenceValue?,
                       acknowledged: ATHLTHPreferenceValue?) -> Self {
        if local == remote { return local == acknowledged ? .none : .acknowledge }
        guard let remote else { return local == nil ? .none : .upload }
        guard let acknowledged, local != acknowledged else { return .download }
        return local == nil ? (remote == acknowledged ? .remove : .download) : .upload
    }
}

/// Keeps choices on the account. The phone holds a copy, so the app also works
/// without a connection and sends changes later.
@MainActor
final class ATHLTHAccountPreferencesStore: ObservableObject {
    static let didDownload = Notification.Name("athlthAccountPreferencesDidDownload")

    private struct Remote: Decodable {
        let key: String
        let value: ATHLTHPreferenceValue
    }
    private struct Row: Encodable {
        let user_id: UUID
        let key: String
        let value: ATHLTHPreferenceValue
    }

    private static let acknowledgedName = "accountPreferencesAcknowledged"
    private static let phoneCopyName = "accountPreferencesPhoneCopy"
    private static let ownerKey = "athlth.accountPreferences.owner.v1"

    private let defaults: UserDefaults
    private var client: SupabaseClient { SupabaseEnvironment.client }
    private var account: UUID?
    private var generation = UUID()
    private var task: Task<Void, Never>?
    private var busy = false
    private var pending = false
    private var changes: AnyCancellable?
    private weak var session: AppSessionStore?
    private weak var settings: AppSettingsStore?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: Account

    func switchAccount(_ userID: UUID?, settings: AppSettingsStore) {
        guard account != userID else { return }
        task?.cancel()
        task = nil
        changes = nil
        busy = false
        pending = false
        generation = UUID()
        account = userID
        guard let userID else { return }
        takeOverPhone(for: userID, settings: settings)
    }

    /// Choices stored once per phone belong to whoever used it last. They are
    /// put aside for that account and never sent to the new one.
    func takeOverPhone(for userID: UUID, settings: AppSettingsStore) {
        let previous = defaults.string(forKey: Self.ownerKey).flatMap(UUID.init(uuidString:))
        defer { defaults.set(userID.uuidString, forKey: Self.ownerKey) }
        guard let previous, previous != userID else { return }

        var copy: [String: ATHLTHPreferenceValue] = [:]
        for key in ATHLTHAccountPreferenceKeys.phone { copy[key] = phoneValue(key) }
        AccountLocalStorage.write(copy, name: Self.phoneCopyName, userID: previous, defaults: defaults)

        let own = AccountLocalStorage.read([String: ATHLTHPreferenceValue].self, name: Self.phoneCopyName,
                                           userID: userID, defaults: defaults)
        for key in ATHLTHAccountPreferenceKeys.phone {
            if let value = own?[key]?.storable {
                defaults.set(value, forKey: key)
            } else if own != nil || !ATHLTHAccountPreferenceKeys.keptForNewAccount.contains(key) {
                defaults.removeObject(forKey: key)
            }
        }
        settings.reloadAccountPreferences()
    }

    // MARK: Sync

    func scheduleSync(session: AppSessionStore, settings: AppSettingsStore, delay: Duration = .milliseconds(700)) {
        guard session.signedIn, !session.previewModeEnabled else { return }
        #if targetEnvironment(simulator)
        guard !ATHLTHStoreDemo.isActive else { return }
        #endif
        self.session = session
        self.settings = settings
        switchAccount(session.profile.userID, settings: settings)
        observeChanges()
        if busy { pending = true; return }
        task?.cancel()
        task = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            await self?.sync()
        }
    }

    private func observeChanges() {
        guard changes == nil else { return }
        changes = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .throttle(for: .seconds(4), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.sendLocalChanges() }
            }
    }

    /// UserDefaults changes often. Only a real difference uses the network.
    private func sendLocalChanges() {
        guard let account, let session, let settings, !busy else {
            if busy { pending = true }
            return
        }
        let acknowledged = acknowledgedValues(account)
        guard allKeys.contains(where: { value($0, account) != acknowledged[$0] }) else { return }
        scheduleSync(session: session, settings: settings, delay: .seconds(1))
    }

    private func sync() async {
        guard ATHLTHNetworkAvailability.permitsNetworkAttempt, let userID = account, let session, let settings,
              session.signedIn, !session.previewModeEnabled, session.profile.userID == userID,
              client.auth.currentUser?.id == userID, !busy else { return }
        let run = generation
        busy = true
        defer {
            if generation == run {
                busy = false
                if pending {
                    pending = false
                    scheduleSync(session: session, settings: settings)
                }
            }
        }
        func isCurrent() -> Bool {
            !Task.isCancelled && generation == run && account == userID && client.auth.currentUser?.id == userID
        }

        do {
            let rows: [Remote] = try await client.from("athlth_account_preferences")
                .select("key,value").eq("user_id", value: userID).limit(500).execute().value
            guard isCurrent() else { return }
            let remote = Dictionary(rows.map { ($0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
            var acknowledged = acknowledgedValues(userID)
            var uploads: [Row] = []
            var removals: [String] = []
            var downloaded = false

            for key in allKeys {
                let local = value(key, userID)
                switch ATHLTHAccountPreferenceAction.choose(local: local, remote: remote[key], acknowledged: acknowledged[key]) {
                case .none: break
                case .acknowledge: acknowledged[key] = remote[key]
                case .download:
                    if store(remote[key], key: key, userID: userID) { downloaded = true }
                    acknowledged[key] = value(key, userID)
                case .upload:
                    if let local { uploads.append(Row(user_id: userID, key: key, value: local)) }
                case .remove: removals.append(key)
                }
            }
            save(acknowledged, userID)
            if downloaded {
                settings.reloadAccountPreferences()
                NotificationCenter.default.post(name: Self.didDownload, object: userID)
            }

            if !uploads.isEmpty {
                try await client.from("athlth_account_preferences").upsert(uploads, onConflict: "user_id,key").execute()
                guard isCurrent() else { return }
                for row in uploads { acknowledged[row.key] = row.value }
                save(acknowledged, userID)
            }
            if !removals.isEmpty {
                try await client.from("athlth_account_preferences").delete()
                    .eq("user_id", value: userID).in("key", values: removals).execute()
                guard isCurrent() else { return }
                for key in removals { acknowledged[key] = nil }
                save(acknowledged, userID)
            }
        } catch {
            // The copy on the phone is untouched and is sent on the next attempt.
        }
    }

    // MARK: Values

    private var allKeys: [String] { ATHLTHAccountPreferenceKeys.account + ATHLTHAccountPreferenceKeys.phone }

    private func phoneValue(_ key: String) -> ATHLTHPreferenceValue? {
        ATHLTHPreferenceValue(stored: defaults.object(forKey: key))
    }

    private func value(_ key: String, _ userID: UUID) -> ATHLTHPreferenceValue? {
        guard ATHLTHAccountPreferenceKeys.account.contains(key) else { return phoneValue(key) }
        guard let data = defaults.data(forKey: AccountLocalStorage.key(key, userID: userID)) else { return nil }
        return try? JSONDecoder().decode(ATHLTHPreferenceValue.self, from: data)
    }

    private func store(_ value: ATHLTHPreferenceValue?, key: String, userID: UUID) -> Bool {
        guard let value else { return false }
        if ATHLTHAccountPreferenceKeys.account.contains(key) {
            guard let data = try? JSONEncoder().encode(value) else { return false }
            defaults.set(data, forKey: AccountLocalStorage.key(key, userID: userID))
        } else {
            guard let stored = value.storable else { return false }
            defaults.set(stored, forKey: key)
        }
        return true
    }

    private func acknowledgedValues(_ userID: UUID) -> [String: ATHLTHPreferenceValue] {
        AccountLocalStorage.read([String: ATHLTHPreferenceValue].self, name: Self.acknowledgedName,
                                 userID: userID, defaults: defaults) ?? [:]
    }

    private func save(_ values: [String: ATHLTHPreferenceValue], _ userID: UUID) {
        guard values != acknowledgedValues(userID) else { return }
        AccountLocalStorage.write(values, name: Self.acknowledgedName, userID: userID, defaults: defaults)
    }
}
