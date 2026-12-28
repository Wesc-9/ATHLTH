import Foundation
import Supabase
import UIKit
import UserNotifications

// UIKit's escaping notification completion handlers are transferred to
// MainActor exactly once, without sending notification objects across actors.
private struct ATHLTHPresentationCompletion: @unchecked Sendable {
    let finish: (UNNotificationPresentationOptions) -> Void
}

private struct ATHLTHTapCompletion: @unchecked Sendable {
    let finish: () -> Void
}


struct ATHLTHBodyGoalNotificationRoute: Identifiable, Equatable {
    let goalID: UUID
    let accountID: UUID
    var id: UUID { goalID }
}

/// Deep link for a real Train Together invitation. The recipient identifier
/// prevents a push for one account from opening another account's inbox.
struct ATHLTHWorkoutInviteNotificationRoute: Identifiable, Equatable {
    let workoutSessionID: UUID
    let recipientID: UUID?
    let backendEventID: UUID?

    var id: UUID { workoutSessionID }

    func isForAccount(_ accountID: UUID) -> Bool {
        recipientID == nil || recipientID == accountID
    }

    static func resolve(userInfo: [AnyHashable: Any]) -> Self? {
        guard
            (userInfo["athlth_kind"] as? String)?.lowercased() == "workout_invite",
            (userInfo["athlth_entity_type"] as? String)?.lowercased() == "workout_session",
            let rawID = userInfo["athlth_entity_id"] as? String,
            let sessionID = UUID(uuidString: rawID)
        else { return nil }

        let recipientID = (userInfo["athlth_recipient_id"] as? String)
            .flatMap(UUID.init(uuidString:))
        let backendEventID = (userInfo["athlth_event_id"] as? String)
            .flatMap(UUID.init(uuidString:))
        return Self(
            workoutSessionID: sessionID,
            recipientID: recipientID,
            backendEventID: backendEventID
        )
    }
}

/// A competition notification always opens the one existing group thread.
/// The recipient check prevents cold-launch taps switching between accounts.
struct ATHLTHTournamentPushRoute: Identifiable, Equatable {
    let tournamentID: UUID
    let recipientID: UUID?
    var id: UUID { tournamentID }

    func isForAccount(_ id: UUID) -> Bool {
        recipientID == nil || recipientID == id
    }

    static func resolve(userInfo: [AnyHashable: Any]) -> Self? {
        guard
            (userInfo["athlth_entity_type"] as? String)?.lowercased() ==
                "athlth_tournament",
            let raw = userInfo["athlth_entity_id"] as? String,
            let id = UUID(uuidString: raw),
            let kind = (userInfo["athlth_kind"] as? String)?.lowercased(),
            ["arena_invite", "arena_round", "arena_chat"].contains(kind)
        else { return nil }
        return Self(
            tournamentID: id,
            recipientID: (userInfo["athlth_recipient_id"] as? String)
                .flatMap(UUID.init(uuidString:))
        )
    }
}

/// A new club match opens its lobby, where the athlete can sign up.
struct ATHLTHClubMatchPushRoute: Identifiable, Equatable {
    let matchID: UUID
    let recipientID: UUID?
    var id: UUID { matchID }

    func isForAccount(_ accountID: UUID) -> Bool {
        recipientID == nil || recipientID == accountID
    }

    static func resolve(userInfo: [AnyHashable: Any]) -> Self? {
        guard (userInfo["athlth_entity_type"] as? String)?.lowercased() == "arena_club_match",
              let raw = userInfo["athlth_entity_id"] as? String,
              let id = UUID(uuidString: raw)
        else { return nil }
        return Self(
            matchID: id,
            recipientID: (userInfo["athlth_recipient_id"] as? String)
                .flatMap(UUID.init(uuidString:))
        )
    }
}

struct ATHLTHSharedWorkoutRoomRoute: Identifiable, Equatable {
    let sourceID: UUID
    let recipientID: UUID
    var id: UUID { sourceID }
    static func resolve(userInfo: [AnyHashable: Any]) -> Self? {
        guard (userInfo["athlth_entity_type"] as? String)?.lowercased() == "shared_workout_room",
              (userInfo["athlth_kind"] as? String)?.lowercased() == "train_together_chat",
              let rawID = userInfo["athlth_entity_id"] as? String, let id = UUID(uuidString: rawID),
              let rawUser = userInfo["athlth_recipient_id"] as? String, let user = UUID(uuidString: rawUser)
        else { return nil }
        return Self(sourceID: id, recipientID: user)
    }
}

struct ATHLTHPushNavigationTarget:
    Identifiable,
    Equatable
{
    let communityEventID: UUID
    let backendEventID: UUID?

    var id: UUID {
        communityEventID
    }
}

extension Notification.Name {
    static let athlthRemoteNotificationReceived =
        Notification.Name("athlth.remoteNotificationReceived")
    static let athlthRemoteNotificationTapped =
        Notification.Name("athlth.remoteNotificationTapped")
}

/// A Plus-grant push opens the recipient's ATHLTH notification center.
struct ATHLTHPlusGrantNotificationRoute: Identifiable, Equatable {
    let accountID: UUID
    var id: UUID { accountID }
}

@MainActor
final class APNsPushManager: ObservableObject {
    static let shared = APNsPushManager()

    @Published private(set) var lastRegistrationError: String?
    @Published private(set) var isRegisteredWithBackend = false
    @Published private(set) var hasDeviceToken = false
    // Current-process APNs registration is confirmed by UIApplicationDelegate.
    // Never query PushKit synchronously on the main actor: the daemon may
    // be unavailable or stalled during cold launch or foreground navigation.
    @Published private(set) var isSystemRegistered = false
    @Published private(set) var lastBackendSyncAt: Date?
    @Published private(set) var pendingNavigationTarget:
        ATHLTHPushNavigationTarget?
    @Published private(set) var pendingChallengeNotification:
        ATHLTHChallengeNotificationRoute?
    @Published private(set) var pendingTournamentNotification:
        ATHLTHTournamentPushRoute?
    @Published private(set) var pendingWorkoutInviteNotification:
        ATHLTHWorkoutInviteNotificationRoute?
    @Published private(set) var pendingSharedWorkoutRoom: ATHLTHSharedWorkoutRoomRoute?
    @Published private(set) var pendingClubMatch: ATHLTHClubMatchPushRoute?
    @Published private(set) var pendingDailyCheckInAccountID: UUID?
    @Published private(set) var pendingBodyGoalCheckIn:
        ATHLTHBodyGoalNotificationRoute?
    @Published private(set) var pendingPlusGrantNotification:
        ATHLTHPlusGrantNotificationRoute?

    private let client: SupabaseClient
    private let defaults: UserDefaults
    private var deviceTokenHex: String?
    private var lastSystemRegistrationRequestAt: Date?
    private var registrationRetryTask: Task<Void, Never>?

    private static let storedTokenKey =
        "athlth.apns.deviceToken.v1"

    // The production singleton uses standard defaults; isolated tests can
    // supply their own cache without contacting the notification service.
    init(client: SupabaseClient = SupabaseEnvironment.client,
         defaults: UserDefaults = .standard) {
        self.client = client
        self.defaults = defaults
        self.deviceTokenHex =
            defaults.string(forKey: Self.storedTokenKey)
        self.hasDeviceToken =
            !(self.deviceTokenHex?.isEmpty ?? true)
        // A saved token is not confirmation of registration in this process.
        // The app delegate will update isSystemRegistered after registration.
    }

    func captureTappedNotification(
        _ userInfo:
            [AnyHashable: Any]
    ) {
        // Persist the target on the singleton before notifying SwiftUI.
        // This handles both a running app and a cold launch where the root
        // tab view has not yet subscribed to the notification event.
        if let rawGoal = userInfo["athlth_body_goal_checkin_id"] as? String,
           let rawAccount = userInfo["athlth_body_goal_account_id"] as? String,
           let goalID = UUID(uuidString: rawGoal),
           let accountID = UUID(uuidString: rawAccount) {
            pendingBodyGoalCheckIn = ATHLTHBodyGoalNotificationRoute(
                goalID: goalID, accountID: accountID
            )
            return
        }

        if (userInfo["athlth_kind"] as? String) == "daily_check_in",
           let value = userInfo["athlthCheckInAccountID"] as? String,
           let accountID = UUID(uuidString: value) {
            pendingDailyCheckInAccountID = accountID
            return
        }
        if (userInfo["athlth_kind"] as? String) ==
            ATHLTHPlusGrantNotificationCopy.eventKind,
           let rawRecipient = userInfo["athlth_recipient_id"] as? String,
           let recipientID = UUID(uuidString: rawRecipient) {
            pendingPlusGrantNotification =
                ATHLTHPlusGrantNotificationRoute(accountID: recipientID)
            return
        }

        if let room = ATHLTHSharedWorkoutRoomRoute.resolve(userInfo: userInfo) {
            pendingSharedWorkoutRoom = room
            return
        }

        if let match = ATHLTHClubMatchPushRoute.resolve(userInfo: userInfo) {
            pendingClubMatch = match
            return
        }

        if let invite = ATHLTHWorkoutInviteNotificationRoute.resolve(
            userInfo: userInfo
        ) {
            pendingWorkoutInviteNotification = invite
            return
        }

        if let tournament = ATHLTHTournamentPushRoute.resolve(
            userInfo: userInfo
        ) {
            pendingTournamentNotification = tournament
            return
        }

        if let route = ATHLTHChallengeNotificationRoute.resolve(
            userInfo: userInfo
        ) {
            pendingChallengeNotification = route
            return
        }

        guard
            let entityType =
                userInfo[
                    "athlth_entity_type"
                ] as? String,
            entityType
                .lowercased() ==
                "community_event",
            let rawEntityID =
                userInfo[
                    "athlth_entity_id"
                ] as? String,
            let eventID =
                UUID(
                    uuidString:
                        rawEntityID
                )
        else {
            return
        }

        let backendEventID =
            (
                userInfo[
                    "athlth_event_id"
                ] as? String
            )
            .flatMap {
                UUID(
                    uuidString: $0
                )
            }

        pendingNavigationTarget =
            ATHLTHPushNavigationTarget(
                communityEventID:
                    eventID,
                backendEventID:
                    backendEventID
            )
    }

    func clearPendingSharedWorkoutRoom() { pendingSharedWorkoutRoom = nil }

    func clearPendingClubMatch() { pendingClubMatch = nil }

    func clearPendingNavigationTarget() {
        pendingNavigationTarget = nil
    }

    func clearPendingChallengeNotification() {
        pendingChallengeNotification = nil
    }

    func clearPendingTournamentNotification() {
        pendingTournamentNotification = nil
    }

    func clearPendingWorkoutInviteNotification() {
        pendingWorkoutInviteNotification = nil
    }

    func clearPendingDailyCheckIn() {
        pendingDailyCheckInAccountID = nil
    }

    func clearPendingBodyGoalCheckIn() {
        pendingBodyGoalCheckIn = nil
    }

    func clearPendingPlusGrantNotification() {
        pendingPlusGrantNotification = nil
    }

    func receive(deviceToken: Data) {
        let token =
            deviceToken
                .map {
                    String(
                        format: "%02x",
                        $0
                    )
                }
                .joined()

        registrationRetryTask?
            .cancel()
        registrationRetryTask = nil

        deviceTokenHex = token
        hasDeviceToken = !token.isEmpty
        isSystemRegistered = true
        defaults.set(token, forKey: Self.storedTokenKey)

        Task {
            await syncCurrentToken()
        }
    }

    func didFailToRegister(_ error: Error) {
        lastRegistrationError =
            error.localizedDescription
        isSystemRegistered = false
        isRegisteredWithBackend = false

        Task { @MainActor [weak self] in
            guard let self,
                  await self
                    .systemNotificationsAllowed()
            else {
                return
            }

            self.scheduleRegistrationRecovery()
        }
    }

    /// Repairs the full client side of the push path without prompting.
    /// Apple recommends requesting alert permission before APNs registration;
    /// this method therefore registers only when permission is already allowed.
    func repairRegistrationIfAuthorized() async {
        guard await systemNotificationsAllowed()
        else {
            await refreshBackendRegistrationStatus()
            return
        }

        ensureSystemRegistration(force: true)

        if hasDeviceToken {
            await syncCurrentToken()
        } else {
            scheduleRegistrationRecovery()
        }
    }

    func refreshBackendRegistrationStatus() async {
        guard let userID =
                client.auth.currentUser?.id
        else {
            isRegisteredWithBackend = false
            return
        }

        do {
            let rows:
                [NotificationDeviceProbe] =
                    try await client
                        .from(
                            "notification_devices"
                        )
                        .select("id")
                        .eq(
                            "user_id",
                            value: userID
                        )
                        .eq(
                            "device_id",
                            value:
                                Self
                                    .deviceIdentifier
                        )
                        .eq(
                            "app_bundle_id",
                            value:
                                Bundle.main
                                    .bundleIdentifier ??
                                "com.wesc9.athlth"
                        )
                        .eq(
                            "apns_environment",
                            value:
                                Self
                                    .apnsEnvironment
                        )
                        .limit(1)
                        .execute()
                        .value

            isRegisteredWithBackend =
                !rows.isEmpty
        } catch {
            isRegisteredWithBackend = false
            lastRegistrationError =
                error.localizedDescription
        }
    }

    func syncCurrentToken() async {
        guard let userID =
                client.auth.currentUser?.id
        else {
            isRegisteredWithBackend = false
            return
        }

        guard let token =
                deviceTokenHex,
              !token.isEmpty
        else {
            hasDeviceToken = false

            // Do not try to register with APNs before notification
            // authorization has been decided. This follows Apple's
            // recommended ordering and avoids silent launch-time failures.
            if await systemNotificationsAllowed() {
                ensureSystemRegistration(
                    force: true
                )
                scheduleRegistrationRecovery()
            }

            isRegisteredWithBackend = false
            return
        }

        hasDeviceToken = true

        let params = RegisterNotificationDeviceParams(
            deviceID: Self.deviceIdentifier,
            platform: "ios",
            appBundleID: Bundle.main.bundleIdentifier ?? "com.wesc9.athlth",
            apnsEnvironment: Self.apnsEnvironment,
            apnsToken: token,
            languageCode:
                ATHLTHLocalization.isNorwegian
                    ? "nb"
                    : "en"
        )

        do {
            try await client
                .rpc("register_notification_device", params: params)
                .execute()

            // The existing registration RPC intentionally keeps platform
            // as "ios". Label the device separately so same-account workout
            // approval requests can notify the iPhone, not the waiting iPad.
            // Failure here must not disable ordinary notification delivery.
            do {
                try await client.from("notification_devices")
                    .update([
                        "device_family": UIDevice.current.userInterfaceIdiom == .pad
                            ? "ipad" : "iphone"
                    ])
                    .eq("user_id", value: userID)
                    .eq("device_id", value: Self.deviceIdentifier)
                    .execute()
            } catch {
                // The access request still works through in-app polling.
            }

            // A successful backend write does not prove APNs registration.
            isRegisteredWithBackend = true
            lastBackendSyncAt = Date()
            lastRegistrationError = nil
            registrationRetryTask?
                .cancel()
            registrationRetryTask = nil

            // Keep the compiler aware that the current authenticated identity
            // is intentionally authoritative for this registration.
            _ = userID
        } catch {
            isRegisteredWithBackend = false
            lastRegistrationError = error.localizedDescription
        }
    }

    func ensureSystemRegistration(
        force: Bool = false
    ) {
        let now = Date()

        if !force,
           let last =
                lastSystemRegistrationRequestAt,
           now.timeIntervalSince(last) <
                15 {
            return
        }

        lastSystemRegistrationRequestAt =
            now

        // Request registration using UIKit on the main actor. The delegate
        // reports success/failure asynchronously; do not poll the daemon.
        UIApplication.shared
            .registerForRemoteNotifications()
    }

    private func systemNotificationsAllowed()
        async -> Bool {
        let settings =
            await UNUserNotificationCenter
                .current()
                .notificationSettings()

        switch settings.authorizationStatus {
        case .authorized,
             .provisional,
             .ephemeral:
            return true

        case .notDetermined,
             .denied:
            return false

        @unknown default:
            return false
        }
    }

    private func scheduleRegistrationRecovery() {
        guard registrationRetryTask == nil
        else {
            return
        }

        registrationRetryTask =
            Task { @MainActor [weak self] in
                let delays:
                    [Duration] = [
                        .seconds(2),
                        .seconds(8),
                        .seconds(30),
                        .seconds(120)
                    ]

                for delay in delays {
                    try? await Task.sleep(
                        for: delay
                    )

                    guard
                        let self,
                        !Task.isCancelled
                    else {
                        return
                    }

                    guard await self
                        .systemNotificationsAllowed()
                    else {
                        self.registrationRetryTask =
                            nil
                        return
                    }

                    if let token =
                            self.deviceTokenHex,
                       !token.isEmpty {
                        self.hasDeviceToken = true
                        self.registrationRetryTask =
                            nil
                        await self
                            .syncCurrentToken()
                        return
                    }

                    self
                        .ensureSystemRegistration(
                            force: true
                        )
                }

                if let self,
                   self.deviceTokenHex?.isEmpty != false {
                    self.hasDeviceToken = false
                    self.lastRegistrationError =
                        "APNs did not return a device token."
                }

                self?
                    .registrationRetryTask =
                    nil
            }
    }

    func syncNotificationPreferences(
        workoutUpdates: Bool,
        friendActivity: Bool,
        challenges: Bool,
        messages: Bool,
        mentions: Bool
    ) async {
        guard let userID = client.auth.currentUser?.id else { return }

        let payload = NotificationPreferenceWrite(
            workoutRemindersEnabled: workoutUpdates,
            friendActivityNotificationsEnabled: friendActivity,
            challengeNotificationsEnabled: challenges,
            messageNotificationsEnabled: messages,
            mentionNotificationsEnabled: mentions
        )

        do {
            try await client
                .from("user_preferences")
                .update(payload)
                .eq("user_id", value: userID)
                .execute()
        } catch {
            lastRegistrationError = error.localizedDescription
        }
    }

    func unregisterCurrentDevice() async {
        guard client.auth.currentUser != nil else { return }

        let params = UnregisterNotificationDeviceParams(
            deviceID: Self.deviceIdentifier,
            appBundleID: Bundle.main.bundleIdentifier ?? "com.wesc9.athlth",
            apnsEnvironment: Self.apnsEnvironment
        )

        do {
            try await client
                .rpc("unregister_notification_device", params: params)
                .execute()
            isRegisteredWithBackend = false
            lastBackendSyncAt = nil
        } catch {
            lastRegistrationError = error.localizedDescription
        }
    }

    private static var apnsEnvironment: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }

    private static var deviceIdentifier: String {
        if let vendorID = UIDevice.current.identifierForVendor?.uuidString {
            return vendorID.lowercased()
        }

        let key = "athlth.notificationDeviceID"
        if let stored = UserDefaults.standard.string(forKey: key) {
            return stored
        }

        let generated = UUID().uuidString.lowercased()
        UserDefaults.standard.set(generated, forKey: key)
        return generated
    }
}

private struct NotificationDeviceProbe:
    Decodable
{
    let id: UUID
}

private struct NotificationPreferenceWrite: Encodable {
    let workoutRemindersEnabled: Bool
    let friendActivityNotificationsEnabled: Bool
    let challengeNotificationsEnabled: Bool
    let messageNotificationsEnabled: Bool
    let mentionNotificationsEnabled: Bool

    enum CodingKeys: String, CodingKey {
        case workoutRemindersEnabled = "workout_reminders_enabled"
        case friendActivityNotificationsEnabled =
            "friend_activity_notifications_enabled"
        case challengeNotificationsEnabled =
            "challenge_notifications_enabled"
        case messageNotificationsEnabled =
            "message_notifications_enabled"
        case mentionNotificationsEnabled =
            "mention_notifications_enabled"
    }
}

private struct RegisterNotificationDeviceParams: Encodable {
    let deviceID: String
    let platform: String
    let appBundleID: String
    let apnsEnvironment: String
    let apnsToken: String
    let languageCode: String

    enum CodingKeys: String, CodingKey {
        case deviceID = "p_device_id"
        case platform = "p_platform"
        case appBundleID = "p_app_bundle_id"
        case apnsEnvironment = "p_apns_environment"
        case apnsToken = "p_apns_token"
        case languageCode = "p_language_code"
    }
}

private struct UnregisterNotificationDeviceParams: Encodable {
    let deviceID: String
    let appBundleID: String
    let apnsEnvironment: String

    enum CodingKeys: String, CodingKey {
        case deviceID = "p_device_id"
        case appBundleID = "p_app_bundle_id"
        case apnsEnvironment = "p_apns_environment"
    }
}

@MainActor
final class ATHLTHAppDelegate: NSObject,
    UIApplicationDelegate,
    UNUserNotificationCenterDelegate
{
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions:
            [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        ATHLTHHomeAssistantBackgroundRefresh.register()
        HealthKitManager.shared.prepareBackgroundObserversAtLaunch()

        // Apple recommends requesting user-facing notification permission
        // before registering with APNs. If permission was already granted on
        // a previous launch, repair registration immediately. If it is still
        // undecided, the in-app primer will request it first.
        Task { @MainActor in
            await APNsPushManager.shared
                .repairRegistrationIfAuthorized()
        }
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        APNsPushManager.shared.receive(deviceToken: deviceToken)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        APNsPushManager.shared.didFailToRegister(error)
    }

    nonisolated private func notificationPayload(
        _ userInfo: [AnyHashable: Any]
    ) -> Data? {
        try? JSONSerialization.data(withJSONObject: userInfo)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler:
            @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let payload = notificationPayload(notification.request.content.userInfo)
        let completion = ATHLTHPresentationCompletion(finish: completionHandler)
        Task { @MainActor in
            if let payload,
               let userInfo = try? JSONSerialization.jsonObject(with: payload)
                    as? [AnyHashable: Any] {
                NotificationCenter.default.post(
                    name: .athlthRemoteNotificationReceived,
                    object: nil,
                    userInfo: userInfo
                )
            }
            completion.finish([.banner, .sound, .badge, .list])
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let payload = notificationPayload(
            response.notification.request.content.userInfo
        )
        let completion = ATHLTHTapCompletion(finish: completionHandler)
        Task { @MainActor in
            if let payload,
               let userInfo = try? JSONSerialization.jsonObject(with: payload)
                    as? [AnyHashable: Any] {
                APNsPushManager.shared.captureTappedNotification(userInfo)
                NotificationCenter.default.post(
                    name: .athlthRemoteNotificationReceived,
                    object: nil,
                    userInfo: userInfo
                )
                NotificationCenter.default.post(
                    name: .athlthRemoteNotificationTapped,
                    object: nil,
                    userInfo: userInfo
                )
            }
            completion.finish()
        }
    }

}
