import Combine
import CoreLocation
import Foundation
import SwiftUI
import Supabase
import OSLog

/// XCTest launches ATHLTH as a host process for model and persistence tests.
/// Do not initialize the complete production scene, HealthKit mirroring or
/// network connections just to establish the XCTest runner connection.
/// This branch is only active when XCTest passes its test-host environment.
private enum ATHLTHUnitTestHost {
    static let isRunning: Bool = {
        let environment = ProcessInfo.processInfo.environment
        return environment["XCTestConfigurationFilePath"] != nil ||
            environment["XCTestBundlePath"] != nil ||
            environment["XCTestSessionIdentifier"] != nil ||
            environment["ATHLTH_UNIT_TEST_HOST"] == "1"
    }()
}

@main
struct ATHLTHApp: App {
    @UIApplicationDelegateAdaptor(ATHLTHAppDelegate.self)
    private var appDelegate

    init() {
        // Complete any interrupted account-scoped backup restore before
        // SwiftUI constructs stores and reads locally persisted training data.
        // Failure leaves the protected journal intact for the next launch.
        do {
            try TrainingBackupRestoreJournal.finishPending()
        } catch {
            ATHLTHPerformance.event("BackupRestoreReplayDeferred")
        }
        // Scene state is deliberately owned by a View rather than captured by
        // WindowGroup. SwiftUI may evaluate the WindowGroup content closure
        // on its AsyncRenderer executor.
        if !ATHLTHUnitTestHost.isRunning {
            ATHLTHKeyboardCoordinator.shared.install()
        }
    }

    var body: some Scene {
        WindowGroup { @Sendable in
            // Explicitly non-actor-inheriting: SwiftUI can evaluate this
            // capture-free factory on its asynchronous renderer executor.
            if ATHLTHUnitTestHost.isRunning {
                // Unit tests exercise real models through @testable import;
                // their host does not need production app startup side effects.
                Color.clear
            } else {
                ATHLTHSceneRootView()
            }
        }
    }
}

/// Stores that the two root views own or hand on without drawing anything
/// from them. This object never publishes, so a change in one of these stores
/// redraws the screens that observe it, not the whole app. Screens further
/// down still receive each store as its own environment object.
///
/// Move a store back to `@StateObject` / `@EnvironmentObject` if a root view
/// starts reading one of its published values.
@MainActor
private final class ATHLTHSceneStores: ObservableObject {
    let health = HealthKitManager.shared
    let exerciseLibrary = ExerciseLibraryStore()
    let runningWorkoutLibrary = RunningWorkoutLibraryStore()
    let strengthWorkout = StrengthWorkoutStore()
    let goals = GoalStore()
    // One account-scoped sync coordinator for iPhone and iPad profile goals.
    let goalAccountSync = ATHLTHGoalAccountSyncStore()
    let trainingBackups = TrainingBackupStore()
    let studioPlanSync = ATHLTHStudioPlanSyncStore()
    let audioCoachAccountSync = ATHLTHAudioCoachAccountSyncStore()
    let accountPreferences = ATHLTHAccountPreferencesStore()
    let accountLibrary = ATHLTHAccountLibrarySyncStore()
    let strengthAccountSync = ATHLTHStrengthAccountSyncStore()
    let automaticOfflineLibrary = ATHLTHAutomaticOfflineLibraryStore()
    let phoneWorkout = IPhoneWorkoutStore()
    let profileGear = ProfileGearStore()
    let notifications = ATHLTHNotificationStore()
    let workoutCompletion = WorkoutCompletionCoordinator()
    let calendarSync = AppleCalendarSyncStore()
    let tournamentCalendar = ATHLTHTournamentCalendarStore()
    let challengeStore = ChallengeStore()
    let social = SocialStore()
    let realtimeSocial = ATHLTHRealtimeSocialStore()
    let messaging = MessagingStore()
    let communityEvents = CommunityEventStore()
    let officialWeeklyChallenges = OfficialWeeklyChallengeStore()
    let communityGroups = CommunityGroupStore()
    let routeDiscovery = RouteDiscoveryStore()
    let publicTrailDiscovery = PublicTrailDiscoveryStore()
    let workoutPlaceCheckIns = WorkoutPlaceCheckInStore()
    let libraryRecents = LibraryRecentsStore()
    let trophies = TrophyStore()
    let profileRecords = ATHLTHProfileRecordSyncStore()
    let spotifyPlayback = SpotifyPlaybackStore()
    let homeAssistant = HomeAssistantConnectionStore()
    let workoutMirroring = WorkoutMirroringStore()
    let ghostRace = GhostRaceStore()
    let subscriptionStore = SubscriptionStore()
    let subscriptionBackend = SubscriptionBackendService()
    let accountService = SupabaseAccountService()
    let deviceRelay = WorkoutDeviceRelayStore.shared
}

/// Own the observable dependency graph inside a normal SwiftUI View.
/// A stateless WindowGroup content closure avoids actor-bound captures from
/// App.body, the crash site observed in iOS 27 / ATHLTH 1.7.6 build 83.
private struct ATHLTHSceneRootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("athlth.appearance.theme") private var appearanceTheme = ATHLTHAppearance.champagne.rawValue
    @AppStorage(ATHLTHAppLock.preferenceKey) private var appLockOwner = ""
    private var health: HealthKitManager { stores.health }
    private var exerciseLibrary: ExerciseLibraryStore { stores.exerciseLibrary }
    private var runningWorkoutLibrary: RunningWorkoutLibraryStore { stores.runningWorkoutLibrary }
    @StateObject private var appSession = AppSessionStore()
    @State private var signedOutAuthError: String?
    // Stores this view only owns and hands on. See ATHLTHSceneStores.
    @StateObject private var stores = ATHLTHSceneStores()
    @StateObject private var settings = AppSettingsStore()
    private var strengthWorkout: StrengthWorkoutStore { stores.strengthWorkout }
    private var goals: GoalStore { stores.goals }
    private var goalAccountSync: ATHLTHGoalAccountSyncStore { stores.goalAccountSync }
    private var trainingBackups: TrainingBackupStore { stores.trainingBackups }
    private var studioPlanSync: ATHLTHStudioPlanSyncStore { stores.studioPlanSync }
    private var audioCoachAccountSync: ATHLTHAudioCoachAccountSyncStore { stores.audioCoachAccountSync }
    private var accountPreferences: ATHLTHAccountPreferencesStore { stores.accountPreferences }
    private var accountLibrary: ATHLTHAccountLibrarySyncStore { stores.accountLibrary }
    private var strengthAccountSync: ATHLTHStrengthAccountSyncStore { stores.strengthAccountSync }
    private var automaticOfflineLibrary: ATHLTHAutomaticOfflineLibraryStore { stores.automaticOfflineLibrary }
    private var phoneWorkout: IPhoneWorkoutStore { stores.phoneWorkout }
    private var profileGear: ProfileGearStore { stores.profileGear }
    @StateObject private var pets = ATHLTHPetStore.shared
    private var notifications: ATHLTHNotificationStore { stores.notifications }
    private var workoutCompletion: WorkoutCompletionCoordinator { stores.workoutCompletion }
    private var calendarSync: AppleCalendarSyncStore { stores.calendarSync }
    private var tournamentCalendar: ATHLTHTournamentCalendarStore { stores.tournamentCalendar }
    private var challengeStore: ChallengeStore { stores.challengeStore }
    private var social: SocialStore { stores.social }
    private var realtimeSocial: ATHLTHRealtimeSocialStore { stores.realtimeSocial }
    private var messaging: MessagingStore { stores.messaging }
    private var communityEvents: CommunityEventStore { stores.communityEvents }
    private var officialWeeklyChallenges: OfficialWeeklyChallengeStore { stores.officialWeeklyChallenges }
    private var communityGroups: CommunityGroupStore { stores.communityGroups }
    private var routeDiscovery: RouteDiscoveryStore { stores.routeDiscovery }
    private var publicTrailDiscovery: PublicTrailDiscoveryStore { stores.publicTrailDiscovery }
    private var workoutPlaceCheckIns: WorkoutPlaceCheckInStore { stores.workoutPlaceCheckIns }
    @StateObject private var libraryFavorites = LibraryFavoritesStore()
    private var libraryRecents: LibraryRecentsStore { stores.libraryRecents }
    private var trophies: TrophyStore { stores.trophies }
    private var profileRecords: ATHLTHProfileRecordSyncStore { stores.profileRecords }
    private var spotifyPlayback: SpotifyPlaybackStore { stores.spotifyPlayback }
    private var homeAssistant: HomeAssistantConnectionStore { stores.homeAssistant }
    @StateObject private var watchConnection = AppleWatchConnectionStore()
    private var workoutMirroring: WorkoutMirroringStore { stores.workoutMirroring }
    private var ghostRace: GhostRaceStore { stores.ghostRace }
    private var subscriptionStore: SubscriptionStore { stores.subscriptionStore }
    private var subscriptionBackend: SubscriptionBackendService { stores.subscriptionBackend }
    private var accountService: SupabaseAccountService { stores.accountService }
    private var deviceRelay: WorkoutDeviceRelayStore { stores.deviceRelay }

    @State private var didInstallBackgroundRefreshHandlers = false
    @State private var lastAppliedResourcePolicy: ATHLTHSystemResourcePolicy?
    @State private var profileRecordPublishTask: Task<Void, Never>?

    @AppStorage("settings.language") private var appLanguage = "system"

    var body: some View {
        let _ = appearanceTheme
        return sceneConnectivity.tint(ATHLTHPlanDesign.accentInk)
            .onChange(of: appearanceTheme) { _, _ in watchConnection.sendAppearanceTheme() }
            .onChange(of: appLanguage) { _, _ in watchConnection.sendAppearanceTheme() }
            .onChange(of: appSession.signedIn) { _, _ in watchConnection.sendAppearanceTheme() }
            .onChange(of: appSession.currentRole) { _, _ in watchConnection.sendAppearanceTheme() }
    }

    private var sceneContent: some View {
        Group {
            if !appSession.signedIn &&
                !appSession.previewModeEnabled {
                // Render signed-out onboarding directly on iPhone and iPad.
                // Constructing the full AppRootView for signed-out iPads
                // could leave an empty first frame while the process
                // remained alive. Compatibility previews stay separate.
                OnboardingFlowView()
                    .onAppear {
                        Logger(subsystem: "com.wesc9.athlth", category: "Startup")
                            .notice("ATHLTH signed-out onboarding appeared")
                    }
                    .environmentObject(appSession)
                    .environmentObject(health)
                    .environmentObject(settings)
                    .environmentObject(watchConnection)
                    .environmentObject(notifications)
                    .environmentObject(accountService)
                    .environment(
                        \.locale,
                        settings.interfaceLocale
                    )
                    .tint(ATHLTHPlanDesign.accentInk)
                    .onOpenURL { url in
                        Task {
                            do {
                                if let bootstrap =
                                    try await accountService
                                        .handleAuthCallback(url) {
                                    appSession.applyBackendBootstrap(
                                        bootstrap,
                                        method: .email
                                    )
                                }
                            } catch {
                                signedOutAuthError =
                                    error.localizedDescription
                            }
                        }
                    }
                    .alert(
                        "Authentication Error",
                        isPresented: Binding(
                            get: { signedOutAuthError != nil },
                            set: { shown in
                                if !shown {
                                    signedOutAuthError = nil
                                }
                            }
                        )
                    ) {
                        Button("OK", role: .cancel) {
                            signedOutAuthError = nil
                        }
                    } message: {
                        Text(
                            signedOutAuthError ??
                                "Authentication could not be completed."
                        )
                    }
            } else {
                // Keep the compatibility tab UI separate from the full
                // production AppRootView. The smoke suite must render
                // the real tab views, not the launch lifecycle graph.
                signedInSceneContent
                .environment(
                    \.locale,
                    settings.interfaceLocale
                )
                .preferredColorScheme(.light)
                .tint(ATHLTHPlanDesign.accentInk)
                // A failed account-training serialization must never look
                // like a saved edit. Offer an explicit local retry while
                // retaining the current editor and in-memory state.
                .alert(
                    ATHLTHLocalization.choose(
                        english: "Training changes not saved",
                        norwegian: "Treningsendringene er ikke lagret"
                    ),
                    isPresented: Binding(
                        get: {
                            appSession.signedIn &&
                            !appSession.previewModeEnabled &&
                            appSession.trainingStorageError != nil
                        },
                        set: { shown in
                            if !shown {
                                appSession.dismissTrainingStorageError()
                            }
                        }
                    )
                ) {
                    if !appSession.trainingStorageRequiresRecovery {
                        Button(ATHLTHLocalization.choose(
                            english: "Retry save",
                            norwegian: "Prøv å lagre igjen"
                        )) {
                            appSession.checkpointTrainingContent()
                        }
                    }
                    Button(ATHLTHLocalization.choose(
                        english: "OK",
                        norwegian: "OK"
                    ), role: .cancel) {
                        appSession.dismissTrainingStorageError()
                    }
                } message: {
                    Text(appSession.trainingStorageError ?? "")
                }
            }
        }
    }

    // Bound the generic environment graph at fixed intervals; opaque
    // return types alone do not cap runtime metadata instantiation.
    @inline(never)
    private var signedInSceneContent: AnyView {
        let root: AnyView
        if appSession.previewModeEnabled && !athlthProductionRootSmoke {
            root = AnyView(ATHLTHCompatibilityPreviewRootView())
        } else {
            root = AnyView(AppRootView())
        }
        let delivered = AnyView(root.environmentObject(stores))
        return sceneEnvironment6(sceneEnvironment5(sceneEnvironment4(sceneEnvironment3(sceneEnvironment2(sceneEnvironment1(delivered))))))
    }

    @inline(never)
    private func sceneEnvironment1(_ content: AnyView) -> AnyView {
        AnyView(content
            .environmentObject(health)
            .environmentObject(exerciseLibrary)
            .environmentObject(runningWorkoutLibrary)
            .environmentObject(appSession)
            .environmentObject(settings)
            .environmentObject(strengthWorkout)
            .environmentObject(goals)
            .environmentObject(goalAccountSync))
    }

    @inline(never)
    private func sceneEnvironment2(_ content: AnyView) -> AnyView {
        AnyView(content
            .environmentObject(trainingBackups)
            .environmentObject(studioPlanSync)
            .environmentObject(audioCoachAccountSync)
            .environmentObject(strengthAccountSync)
            .environmentObject(phoneWorkout)
            .environmentObject(profileGear)
            .environmentObject(pets)
            .environmentObject(notifications))
    }

    @inline(never)
    private func sceneEnvironment3(_ content: AnyView) -> AnyView {
        AnyView(content
            .environmentObject(workoutCompletion)
            .environmentObject(calendarSync)
            .environmentObject(tournamentCalendar)
            .environmentObject(challengeStore)
            .environmentObject(social)
            .environmentObject(realtimeSocial)
            .environmentObject(messaging)
            .environmentObject(communityEvents))
    }

    @inline(never)
    private func sceneEnvironment4(_ content: AnyView) -> AnyView {
        AnyView(content
            .environmentObject(officialWeeklyChallenges)
            .environmentObject(communityGroups)
            .environmentObject(routeDiscovery)
            .environmentObject(publicTrailDiscovery)
            .environmentObject(workoutPlaceCheckIns)
            .environmentObject(libraryFavorites)
            .environmentObject(libraryRecents)
            .environmentObject(trophies))
    }

    @inline(never)
    private func sceneEnvironment5(_ content: AnyView) -> AnyView {
        AnyView(content
            .environmentObject(profileRecords)
            .environmentObject(spotifyPlayback)
            .environmentObject(homeAssistant)
            .environmentObject(watchConnection)
            .environmentObject(workoutMirroring)
            .environmentObject(ghostRace)
            .environmentObject(subscriptionStore)
            .environmentObject(subscriptionBackend))
    }

    @inline(never)
    private func sceneEnvironment6(_ content: AnyView) -> AnyView {
        AnyView(content
            .environmentObject(accountService)
            .environmentObject(accountLibrary)
            .environmentObject(deviceRelay)
            .environmentObject(ATHLTHCrossDeviceWorkoutStore.shared))
    }

    private var sceneLifecycle: AnyView {
        AnyView(sceneContent
        .background {
            ATHLTHAppLockBridge(
                owner: appSession.signedIn && !appSession.previewModeEnabled ? appSession.profile.userID : nil,
                enabled: appSession.signedIn && !appSession.previewModeEnabled &&
                    appLockOwner == appSession.profile.userID.uuidString,
                phase: scenePhase
            )
            .frame(width: 0, height: 0)
        }
        .onAppear {
            if appSession.signedIn, !appSession.previewModeEnabled {
                settings.restoreAccountWorkoutSetup(ownerID: appSession.profile.userID, preserveLegacy: appSession.onboardingCompleted)
            }
            RecoverySorenessStore.configureAccount(appSession.signedIn ? appSession.profile.userID : nil)
            profileGear.switchAccount(appSession.signedIn && !appSession.previewModeEnabled ? appSession.profile.userID : nil)
            ATHLTHMetricDeliveryObserver.install()
            ATHLTHMotionMusic.player = spotifyPlayback
            ATHLTHMotionMusic.settings = settings
            applyResourcePolicyIfNeeded()
            installBackgroundRefreshHandlersIfNeeded()
            watchConnection.setCurrentAccount(
                appSession.signedIn ? appSession.profile.userID : nil
            )
            notifications.switchAccount(
                appSession.signedIn ? appSession.profile.userID : nil
            )
            messaging.switchAccount(
                appSession.signedIn ? appSession.profile.userID : nil
            )
            studioPlanSync.switchAccount(
                appSession.signedIn ? appSession.profile.userID : nil
            )
            audioCoachAccountSync.switchAccount(
                appSession.signedIn ? appSession.profile.userID : nil
            )
            accountPreferences.switchAccount(
                appSession.signedIn && !appSession.previewModeEnabled ? appSession.profile.userID : nil, settings: settings
            )
            accountLibrary.switchAccount(appSession.signedIn && !appSession.previewModeEnabled ? appSession.profile.userID : nil)
            calendarSync.switchAccount(appSession.signedIn && !appSession.previewModeEnabled ? appSession.profile.userID : nil)
            strengthAccountSync.switchAccount(
                appSession.signedIn ? appSession.profile.userID : nil
            )
            profileRecords.switchAccount(
                appSession.signedIn ? appSession.profile.userID : nil
            )
            if appSession.signedIn {
                studioPlanSync.scheduleSync(session: appSession)
                audioCoachAccountSync.scheduleSync(session: appSession, settings: settings)
                accountPreferences.scheduleSync(session: appSession, settings: settings)
                accountLibrary.scheduleSync(session: appSession, exercises: exerciseLibrary, running: runningWorkoutLibrary)
                strengthAccountSync.scheduleSync(
                    session: appSession, strength: strengthWorkout
                )
            }
            scheduleAutomaticOfflinePreparation()
            ATHLTHAliveController.reconcile(
                isForeground: scenePhase == .active && appSession.signedIn
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification).receive(on: RunLoop.main)) { _ in
            if applyResourcePolicyIfNeeded() { scheduleAutomaticOfflinePreparation() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
            if applyResourcePolicyIfNeeded() { scheduleAutomaticOfflinePreparation() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification).receive(on: RunLoop.main)) { _ in
            ATHLTHRuntimeDiagnostics.memoryWarning()
            releaseTransientCaches()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active { applyResourcePolicyIfNeeded() }
            scheduleAutomaticOfflinePreparation()
            ATHLTHAliveController.reconcile(
                isForeground: newPhase == .active && appSession.signedIn
            )
            if newPhase == .active && appSession.signedIn {
                Task { await profileGear.refreshForProfile() }
                // Both iPhone and iPad must durably checkpoint local edits
                // before attempting to reconcile with the cloud after
                // returning from an offline period.
                appSession.checkpointTrainingContent()
                studioPlanSync.scheduleSync(session: appSession)
                audioCoachAccountSync.scheduleSync(session: appSession, settings: settings)
                accountPreferences.scheduleSync(session: appSession, settings: settings)
                accountLibrary.scheduleSync(session: appSession, exercises: exerciseLibrary, running: runningWorkoutLibrary)
                strengthAccountSync.scheduleSync(
                    session: appSession, strength: strengthWorkout
                )
                notifications.scheduleAccountSync()
                Task { await messaging.refreshPreferences() }
                if ATHLTHMotionWorkoutDefault.publishDefaultIfUnset(owner: appSession.profile.userID) {
                    watchConnection.updateWatchMotion(ownerID: appSession.profile.userID)
                }
            }
        })
    }

    private var mayAskCoachBySiri: Bool {
        appSession.signedIn && !appSession.previewModeEnabled && appSession.canAccess(.audioCoach)
    }

    private var scenePreferences: AnyView {
        AnyView(sceneLifecycle
        .onChange(of: settings.workoutSetupPreference) { _, _ in
            guard appSession.signedIn, !appSession.previewModeEnabled else { return }
            watchConnection.sendAccountIdentity(appSession.profile.userID, workoutSetupMode: settings.workoutSetupPreference.rawValue)
            Task { await accountService.syncWorkoutSetup(session: appSession, settings: settings) }
        }
        .onChange(of: mayAskCoachBySiri, initial: true) { _, allowed in
            UserDefaults.standard.set(allowed, forKey: ATHLTHSpokenQuestion.accessKey)
        }
        .onChange(of: settings.motionQuestions) { _, _ in
            audioCoachAccountSync.scheduleSync(session: appSession, settings: settings)
            if appSession.signedIn {
                watchConnection.updateWatchMotion(ownerID: appSession.profile.userID)
            }
        }
        .onChange(of: settings.audioCoachGroups) { _, _ in
            audioCoachAccountSync.scheduleSync(session: appSession, settings: settings)
        }
        .onChange(of: settings.audioCoachCustomRules) { _, _ in
            audioCoachAccountSync.scheduleSync(session: appSession, settings: settings)
        }
        .onChange(of: settings.audioCoachProfiles) { _, _ in
            audioCoachAccountSync.scheduleSync(session: appSession, settings: settings)
        }
        .onChange(of: settings.activeAudioCoachProfileID) { _, _ in
            audioCoachAccountSync.scheduleSync(session: appSession, settings: settings)
        }
        .onChange(of: pets.pets) { _, _ in
            if appSession.signedIn, let catalog = pets.makeWatchCatalog() {
                watchConnection.sendPetCatalog(catalog)
            }
        }
        .onChange(of: watchConnection.state) { _, state in
            if state == .ready {
                watchConnection.sendAccountIdentity(
                    appSession.signedIn ? appSession.profile.userID : nil,
                    workoutSetupMode: appSession.signedIn && !appSession.previewModeEnabled
                        ? (settings.accountWorkoutSetupRecord(ownerID: appSession.profile.userID)?.mode ?? WorkoutSetupPreference.lastUsed.rawValue)
                        : nil
                )
                if appSession.signedIn,
                   let catalog = pets.makeWatchCatalog() {
                    watchConnection.sendPetCatalog(catalog)
                }
            }
        })
    }

    private var sceneAccount: AnyView {
        AnyView(scenePreferences
        .onChange(of: appSession.signedIn) { _, signedIn in
            if signedIn, !appSession.previewModeEnabled {
                settings.restoreAccountWorkoutSetup(ownerID: appSession.profile.userID, preserveLegacy: appSession.onboardingCompleted)
            }
            RecoverySorenessStore.configureAccount(signedIn ? appSession.profile.userID : nil)
            profileGear.switchAccount(signedIn && !appSession.previewModeEnabled ? appSession.profile.userID : nil)
            scheduleAutomaticOfflinePreparation()
            if !signedIn {
                // The signed-in AppRootView may disappear before its account
                // observer runs. Never let a late Watch completion use the
                // previous account's receiver-side effects after sign-out.
                watchConnection.setCurrentAccount(nil)
                watchConnection.sendAccountIdentity(nil)
            }
            notifications.switchAccount(
                signedIn ? appSession.profile.userID : nil
            )
            messaging.switchAccount(
                signedIn ? appSession.profile.userID : nil
            )
            studioPlanSync.switchAccount(
                signedIn ? appSession.profile.userID : nil
            )
            audioCoachAccountSync.switchAccount(
                signedIn ? appSession.profile.userID : nil
            )
            accountPreferences.switchAccount(
                signedIn && !appSession.previewModeEnabled ? appSession.profile.userID : nil, settings: settings
            )
            accountLibrary.switchAccount(signedIn && !appSession.previewModeEnabled ? appSession.profile.userID : nil)
            calendarSync.switchAccount(signedIn && !appSession.previewModeEnabled ? appSession.profile.userID : nil)
            strengthAccountSync.switchAccount(
                signedIn ? appSession.profile.userID : nil
            )
            profileRecords.switchAccount(
                signedIn ? appSession.profile.userID : nil
            )
            if !signedIn {
                profileRecordPublishTask?.cancel()
                trophies.clearForSignOut()
            }
            if signedIn {
                studioPlanSync.scheduleSync(session: appSession)
                audioCoachAccountSync.scheduleSync(session: appSession, settings: settings)
                accountPreferences.scheduleSync(session: appSession, settings: settings)
                accountLibrary.scheduleSync(session: appSession, exercises: exerciseLibrary, running: runningWorkoutLibrary)
                strengthAccountSync.scheduleSync(
                    session: appSession, strength: strengthWorkout
                )
            }
            ATHLTHAliveController.reconcile(
                isForeground: scenePhase == .active && signedIn
            )
            if !signedIn {
                // Competition names and scheduled reminders are private
                // to the signed-in account, even on a shared iPhone.
                tournamentCalendar.reset()
                Task {
                    await ATHLTHTournamentExerciseReminderScheduler.reconcile(
                        items: [], accountID: appSession.profile.userID
                    )
                }
            }
        })
    }

    private var sceneSync: AnyView {
        AnyView(sceneAccount
        .onChange(of: appSession.onboardingProfile?.accountHealthBasics) { _, _ in
            ATHLTHHealthProfileSyncStore.shared.schedule(session: appSession)
        }
        .onChange(of: appSession.onboardingCompleted) { _, completed in
            if completed { ATHLTHHealthProfileSyncStore.shared.schedule(session: appSession) }
        }
        .task(id: "\(appSession.profile.userID)-\(appSession.signedIn)-\(scenePhase == .active)") {
            ATHLTHHealthProfileSyncStore.shared.switchAccount(
                appSession.signedIn && !appSession.previewModeEnabled ? appSession.profile.userID : nil
            )
            profileGear.switchAccount(appSession.signedIn && !appSession.previewModeEnabled ? appSession.profile.userID : nil)
            await libraryFavorites.refresh()
            guard appSession.signedIn, scenePhase == .active,
                  !appSession.previewModeEnabled else { return }
            let owner = appSession.profile.userID
            @MainActor func maySync() -> Bool {
                !Task.isCancelled && appSession.signedIn &&
                    appSession.profile.userID == owner && scenePhase == .active &&
                    !appSession.previewModeEnabled
            }
            while maySync() {
                guard ATHLTHNetworkAvailability.permitsNetworkAttempt else {
                    // Local writes are independent of this cadence; the
                    // existing reconnect notification wakes account sync.
                    do { try await Task.sleep(for: .seconds(25)) } catch { return }
                    continue
                }
                await accountService.syncWorkoutSetup(session: appSession, settings: settings)
                guard maySync() else { return }
                // One foreground cadence owns all low-priority account
                // reconciliation. Goal edits still schedule an immediate
                // debounced sync from their existing change observers.
                ATHLTHAccountTrainingSyncCoordinator.schedule(
                    session: appSession, settings: settings, goals: goals, strength: strengthWorkout,
                    plans: studioPlanSync, goalSync: goalAccountSync,
                    audio: audioCoachAccountSync, history: strengthAccountSync
                )
                ATHLTHHealthProfileSyncStore.shared.schedule(session: appSession)
                accountLibrary.scheduleSync(
                    session: appSession, exercises: exerciseLibrary,
                    running: runningWorkoutLibrary, minimumInterval: 120
                )
                await notifications.refreshAccountNotifications()
                guard maySync() else { return }
                await messaging.refreshPreferences()
                guard maySync() else { return }
                do { try await Task.sleep(for: .seconds(25)) } catch { return }
            }
        }
        .onChange(of: libraryFavorites.favorites) { _, _ in
            scheduleAutomaticOfflinePreparation()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: .athlthTrainingDataDidChange
        )) { message in
            guard let owner = message.object as? UUID,
                  appSession.signedIn,
                  owner == appSession.profile.userID else { return }
            scheduleAutomaticOfflinePreparation()
            studioPlanSync.scheduleSync(session: appSession)
            audioCoachAccountSync.scheduleSync(session: appSession, settings: settings)
            accountPreferences.scheduleSync(session: appSession, settings: settings)
            accountLibrary.scheduleSync(session: appSession, exercises: exerciseLibrary, running: runningWorkoutLibrary)
            strengthAccountSync.scheduleSync(
                session: appSession, strength: strengthWorkout
            )
            scheduleProfileRecordSummaryPublish()
        })
    }

    private var sceneConnectivity: AnyView {
        AnyView(sceneSync
        .onChange(of: appSession.profile.userID) { _, _ in
            if appSession.signedIn, !appSession.previewModeEnabled {
                settings.restoreAccountWorkoutSetup(ownerID: appSession.profile.userID, preserveLegacy: appSession.onboardingCompleted)
            }
            RecoverySorenessStore.configureAccount(appSession.signedIn ? appSession.profile.userID : nil)
            profileGear.switchAccount(appSession.signedIn && !appSession.previewModeEnabled ? appSession.profile.userID : nil)
            notifications.switchAccount(
                appSession.signedIn ? appSession.profile.userID : nil
            )
            messaging.switchAccount(
                appSession.signedIn ? appSession.profile.userID : nil
            )
            studioPlanSync.switchAccount(appSession.signedIn ? appSession.profile.userID : nil)
            audioCoachAccountSync.switchAccount(
                appSession.signedIn ? appSession.profile.userID : nil
            )
            accountPreferences.switchAccount(
                appSession.signedIn && !appSession.previewModeEnabled ? appSession.profile.userID : nil, settings: settings
            )
            accountLibrary.switchAccount(appSession.signedIn && !appSession.previewModeEnabled ? appSession.profile.userID : nil)
            calendarSync.switchAccount(appSession.signedIn && !appSession.previewModeEnabled ? appSession.profile.userID : nil)
            strengthAccountSync.switchAccount(
                appSession.signedIn ? appSession.profile.userID : nil
            )
            studioPlanSync.scheduleSync(session: appSession)
            audioCoachAccountSync.scheduleSync(session: appSession, settings: settings)
            accountPreferences.scheduleSync(session: appSession, settings: settings)
            accountLibrary.scheduleSync(session: appSession, exercises: exerciseLibrary, running: runningWorkoutLibrary)
            strengthAccountSync.scheduleSync(
                session: appSession, strength: strengthWorkout
            )
            // The account identity can be resolved after the signed-in
            // flag, especially when recovering an older offline install.
            profileRecords.switchAccount(
                appSession.signedIn ? appSession.profile.userID : nil
            )
            scheduleAutomaticOfflinePreparation()
        }
        .onReceive(NotificationCenter.default.publisher(
            for: .athlthNetworkConnectivityRestored
        )) { _ in
            guard appSession.signedIn, scenePhase == .active else { return }
            Task { await accountService.syncWorkoutSetup(session: appSession, settings: settings) }
            // All account domains, including goals, retry on reconnect.
            // Their local journals and permission checks remain authoritative.
            ATHLTHAccountTrainingSyncCoordinator.schedule(
                session: appSession, settings: settings, goals: goals, strength: strengthWorkout,
                plans: studioPlanSync, goalSync: goalAccountSync,
                audio: audioCoachAccountSync, history: strengthAccountSync
            )
            notifications.scheduleAccountSync()
            Task { await messaging.refreshPreferences() }
            let accountID = appSession.profile.userID
            Task { await profileGear.refresh() }
            Task { await libraryFavorites.refresh() }
            Task {
                await trainingBackups.backUp(userID: accountID)
            }
        })
    }

    /// Store editable training data locally (AppSessionStore) and prepare
    /// optional route/exercise media without a separate download workflow.
    /// The UI and workout engine never wait for the media preparation.
    /// Recompute on genuine workout-data changes, not every view redraw.
    /// This never uploads GPS traces or HealthKit samples.
    private func scheduleProfileRecordSummaryPublish() {
        guard ATHLTHDeviceRole.isIPhone, appSession.signedIn else { return }
        let userID = appSession.profile.userID
        profileRecordPublishTask?.cancel()
        profileRecordPublishTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(2)) }
            catch { return }
            guard !Task.isCancelled,
                  appSession.signedIn,
                  appSession.profile.userID == userID else { return }
            let records = health.hasRequestedAuthorization
                ? ((try? await health.personalRecords()) ?? [])
                : []
            guard !Task.isCancelled,
                  appSession.signedIn,
                  appSession.profile.userID == userID else { return }
            await profileRecords.publishAvailable(
                userID: userID,
                healthRecords: records,
                stats: nil,
                strength: strengthWorkout,
                performanceWorkouts: health.workouts
            )
        }
    }

    @discardableResult
    private func applyResourcePolicyIfNeeded() -> Bool {
        let policy = ATHLTHSystemResourcePolicy.current
        guard policy != lastAppliedResourcePolicy else { return false }
        lastAppliedResourcePolicy = policy
        ATHLTHSizedStorageImageCache.shared.applyResourcePolicy(policy)
        ATHLTHArtworkImage.applyRemoteResourcePolicy(policy)
        Task { await ATHLTHLocalExerciseThumbnailLoader.shared.applyResourcePolicy(policy) }
        if policy == .critical {
            releaseTransientCaches()
        }
        return true
    }

    private func releaseTransientCaches() {
        ATHLTHArtworkImage.clearRemoteCache()
        health.releaseTransientCachesForMemoryPressure()
        HomeActivityRouteSnapshotRendererV2.shared.clearCache()
        RouteMapSnapshotCache.clearCache()
        ATHLTHSizedStorageImageCache.shared.clear()
        Task { await ATHLTHLocalExerciseThumbnailLoader.shared.clearCache() }
        ATHLTHPerformance.event("TransientCachesReleased")
    }

    private func scheduleAutomaticOfflinePreparation() {
        automaticOfflineLibrary.update(
            userID: appSession.signedIn ? appSession.profile.userID : nil,
            plans: appSession.signedIn ? appSession.trainingPlans : [],
            routes: appSession.signedIn ? appSession.savedRoutes : [],
            workouts: appSession.signedIn ? appSession.savedWorkoutTemplates + appSession.standalonePlannedSessions : [],
            favoriteExerciseIDs: appSession.signedIn ? libraryFavorites.cachedExerciseIDs(for: appSession.profile.userID) : [],
            library: exerciseLibrary,
            isForeground: scenePhase == .active &&
                !appSession.previewModeEnabled &&
                ATHLTHSystemResourcePolicy.current.allowsOptionalPreparation
        )
    }

    private func installBackgroundRefreshHandlersIfNeeded() {
        guard !didInstallBackgroundRefreshHandlers else { return }
        didInstallBackgroundRefreshHandlers = true

        let homeAssistantStore = homeAssistant
        let healthStore = health

        healthStore
            .backgroundRefreshDidComplete = {
                [weak homeAssistantStore,
                 weak healthStore] in

                guard ATHLTHDeviceRole.isIPhone,
                      let homeAssistantStore,
                      let healthStore,
                      homeAssistantStore.isConnected
                else {
                    return
                }

                let backgroundTrainingLoad:
                    Double?
                if homeAssistantStore
                    .shareTrainingLoad {
                    backgroundTrainingLoad =
                        await healthStore
                            .recoveryTrendSnapshot(
                                days: 28
                            )
                            .trainingLoad
                            .ratio
                } else {
                    backgroundTrainingLoad =
                        nil
                }

                await homeAssistantStore
                    .syncBackgroundHealthSnapshot(
                        workouts:
                            healthStore.workouts,
                        sleep:
                            healthStore.sleep,
                        heart:
                            healthStore.heart,
                        training:
                            healthStore.training,
                        recoveryScore:
                            healthStore
                                .recovery
                                .score,
                        recoveryState:
                            homeAssistantRecoveryStateValue(
                                healthStore
                                    .recovery
                                    .state
                            ),
                        trainingLoad:
                            backgroundTrainingLoad
                    )
            }

        ATHLTHHomeAssistantBackgroundRefresh.shouldSchedule = { [weak homeAssistantStore] in
            ATHLTHDeviceRole.isIPhone && homeAssistantStore?.isConnected == true
        }
        ATHLTHHomeAssistantBackgroundRefresh
            .refreshHandler = {
                [weak homeAssistantStore,
                 weak healthStore] in

                guard ATHLTHDeviceRole.isIPhone,
                      let homeAssistantStore,
                      let healthStore,
                      homeAssistantStore.isConnected
                else {
                    return false
                }

                await healthStore.refreshIfStale(
                    maxAge: 5 * 60
                )

                let backgroundTrainingLoad:
                    Double?
                if homeAssistantStore
                    .shareTrainingLoad {
                    backgroundTrainingLoad =
                        await healthStore
                            .recoveryTrendSnapshot(
                                days: 28
                            )
                            .trainingLoad
                            .ratio
                } else {
                    backgroundTrainingLoad =
                        nil
                }

                await homeAssistantStore
                    .syncBackgroundHealthSnapshot(
                        workouts: healthStore.workouts,
                        sleep: healthStore.sleep,
                        heart: healthStore.heart,
                        training: healthStore.training,
                        recoveryScore:
                            healthStore.recovery.score,
                        recoveryState:
                            homeAssistantRecoveryStateValue(
                                healthStore
                                    .recovery
                                    .state
                            ),
                        trainingLoad:
                            backgroundTrainingLoad
                    )

                return true
            }
    }
}


// Exercise the actual challenge creation sheet, with no create/save action
// invoked by the smoke test. Each sport gets a fresh presentation identity.
private struct ATHLTHChallengeEditorSmokeHost: View {
    private struct Fixture: Identifiable {
        let id = UUID()
        let sport: ATHLTHChallengeSport
    }
    @State private var fixture: Fixture?

    var body: some View {
        VStack(spacing: 16) {
            Button("Open running challenge") { fixture = Fixture(sport: .running) }
                .accessibilityIdentifier("athlth-ci-challenge-running")
            Button("Open strength challenge") { fixture = Fixture(sport: .strength) }
                .accessibilityIdentifier("athlth-ci-challenge-strength")
            Button("Open walking challenge") { fixture = Fixture(sport: .walking) }
                .accessibilityIdentifier("athlth-ci-challenge-walking")
        }
        .sheet(item: $fixture) { item in
            ChallengeCreationView(preselectedSport: item.sport)
        }
    }
}

private struct ATHLTHCompatibilityPreviewRootView: View {
    // Preview and smoke launch bypass AppRootView. Give this independent
    // iPad window the same scene-local state so the status card never
    // encounters a missing EnvironmentObject while rendering.
    @StateObject private var ipadLiveScene = ATHLTHiPadLiveScenePresentation()
    @State private var trainNavigationRequest:
        ATHLTHTrainNavigationRequest?

    private let requestedTab: Int
    // Stable fixture identity across SwiftUI invalidations; constructing a
    // new UUID recipe in body would invalidate every measured row.
    @State private var intervalFixture: [WorkoutTemplateBlock] = []
    private struct IntervalFixturePresentation: Identifiable {
        let id = UUID()
        let blocks: [WorkoutTemplateBlock]
    }
    @State private var intervalFixturePresentation: IntervalFixturePresentation?

    init() {
        let prefix =
            "--athlth-compatibility-tab="
        let tab =
            ProcessInfo.processInfo.arguments
                .first(
                    where: {
                        $0.hasPrefix(prefix)
                    }
                )
                .flatMap {
                    Int(
                        $0.dropFirst(
                            prefix.count
                        )
                    )
                } ??
            0

        requestedTab =
            min(
                max(tab, 0),
                4
            )
    }

    // Eight real interval groups exercise the actual editor and projection,
    // including individual row identities. No recording or backend writes.
    private static func intervalPerformanceRecipe() -> [WorkoutTemplateBlock] {
        var result: [WorkoutTemplateBlock] = []
        for _ in 0..<8 {
            let group = UUID()
            for round in 0..<4 {
                var effort = WorkoutTemplateBlock(
                    sequence: result.count + 1, kind: .run,
                    title: "Run interval", exerciseSlug: nil,
                    distanceMeters: nil, repetitions: nil,
                    durationSeconds: 240, targetWeightKilograms: nil,
                    loadNote: nil, notes: nil, phase: .main
                )
                effort.groupID = group
                effort.groupKind = .intervals
                effort.groupRounds = 1
                result.append(effort)
                if round < 3 {
                    var recovery = effort
                    recovery.editorDragID = UUID()
                    recovery.sequence = result.count + 1
                    recovery.durationSeconds = 120
                    recovery = ATHLTHActiveRecovery.convert(recovery, active: true)
                    result.append(recovery)
                }
            }
        }
        return result
    }

    /// The same screens as in the app, filled with invented content.
    @ViewBuilder private var storeDemo: some View {
        #if targetEnvironment(simulator)
        Group {
            if let scene = ATHLTHStoreScene.requested {
                ATHLTHStoreSceneView(scene: scene)
            } else if ATHLTHDeviceRole.isIPad {
                ATHLTHiPadStudioRootView()
                    .environmentObject(ipadLiveScene)
            } else {
                ProductRootTabView()
            }
        }
        .task {
            if let distance = ATHLTHStoreScene.scrollDistance {
                await ATHLTHStoreDemoScroller.shared.run(distance)
            }
        }
        #endif
    }

    @ViewBuilder
    var body: some View {
        // Exercise the actual iPad Studio shell in iPad smoke tests instead
        // of displaying five enlarged legacy iPhone tabs.
        if ATHLTHStoreDemoGate.isActive {
            storeDemo
        } else if athlthCoachRenderingSmoke {
            AIProgramBuilderView(
                mode: .generate,
                singleWorkoutDate: ProcessInfo.processInfo.arguments.contains("--athlth-coach-plan")
                    ? nil : Calendar.current.startOfDay(for: .now)
            )
        } else if ProcessInfo.processInfo.arguments.contains("--athlth-compatibility-settings") {
            NavigationStack {
                ATHLTHSettingsView()
            }
        } else if ProcessInfo.processInfo.arguments.contains("--athlth-compatibility-challenge-editor") {
            ATHLTHChallengeEditorSmokeHost()
        } else if ProcessInfo.processInfo.arguments.contains("--athlth-compatibility-workout-sheet-reopen") {
            VStack {
                Button("Open workout fixture") {
                    let recipe = intervalFixture.isEmpty ? Self.intervalPerformanceRecipe() : intervalFixture
                    intervalFixture = recipe
                    // Present the populated recipe as the item itself. A Boolean
                    // presentation can capture the empty pre-tap state on first open.
                    intervalFixturePresentation = IntervalFixturePresentation(blocks: recipe)
                }
                .accessibilityIdentifier("athlth-ci-open-workout-sheet")
            }
            .sheet(item: $intervalFixturePresentation) { presentation in
                WorkoutTemplateBuilderView(
                    initialTitle: "Interval sheet fixture",
                    initialBlocks: presentation.blocks,
                    draftContext: "ci-interval-sheet-reopen-fixture",
                    initialActivity: .running,
                    onAddStandalone: { _ in false },
                    onCloseRequested: {}
                )
            }
        } else if ProcessInfo.processInfo.arguments.contains("--athlth-compatibility-workout-studio") {
            if intervalFixture.isEmpty {
                ProgressView()
                    .task {
                        if intervalFixture.isEmpty {
                            intervalFixture = Self.intervalPerformanceRecipe()
                        }
                    }
            } else {
                WorkoutTemplateBuilderView(
                    initialTitle: "Interval performance fixture",
                    initialBlocks: intervalFixture,
                    draftContext: "ci-interval-performance-fixture",
                    initialActivity: .running,
                    onAddStandalone: { _ in false }
                )
            }
        } else if ATHLTHDeviceRole.isIPad {
            ATHLTHiPadStudioRootView()
                .environmentObject(ipadLiveScene)
        } else if ProcessInfo.processInfo.arguments.contains("--athlth-compatibility-library=exercises") {
            NavigationStack {
                ExerciseLibraryView(source: .library)
            }
        } else if ProcessInfo.processInfo.arguments.contains("--athlth-smoke-home-train-hop") {
            // Exercise the real native tab hierarchy for the transition test.
            // The standalone compatibility switch below cannot change tabs.
            ProductRootTabView()
                .onAppear { ATHLTHTrainSmokeTrace.record("native-preview-root-appeared") }
        } else {
            // Keep isolated cold-start checks for individual tab content.
            switch requestedTab {
        case 1:
            ATHLTHTrainView(
                navigationRequest: $trainNavigationRequest,
                isActive: true
            )

        case 2:
            ATHLTHInsightsView(
                onSelectTab: { _ in },
                isActive: true
            )

        case 3:
            ATHLTHExploreView()

        case 4:
            NavigationStack {
                ATHLTHProfileView(showsCloseButton: false)
            }

        default:
            ATHLTHHomeView(
                onSelectTab: { _ in },
                onOpenTrain: { _ in }
            )
            .modifier(ATHLTHHomeLiveStoresModifier())
            }
        }
    }
}

/// The club store changes all the time while a club is open. The root only has
/// to know when something that belongs in the calendar is different.
private struct ATHLTHClubCalendarObserver: View {
    @EnvironmentObject private var groups: CommunityGroupStore
    let onChange: () -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: groups.eventsByGroup) { _, _ in onChange() }
            .onChange(of: groups.eventRSVPsByGroup) { _, _ in onChange() }
            .onChange(of: groups.calendarChallengeParticipations) { _, _ in onChange() }
            .onChange(of: groups.calendarClubChallenges) { _, _ in onChange() }
    }
}

private struct ATHLTHLaunchGateView: View {
    @State private var isTakingLong = false

    var body: some View {
        ATHLTHLaunchView()
            .overlay {
                // Only when the start takes unusually long.
                ProgressView()
                    .tint(ATHLTHTheme.accent)
                    .offset(y: 56)
                    .opacity(isTakingLong ? 1 : 0)
            }
            .accessibilityElement(
                children: .combine
            )
            .accessibilityLabel(
                "Opening ATHLTH"
            )
            .onAppear {
                // This start belongs to someone who is signed in. The opening
                // of the sign-in screen is not for them, not even after they
                // sign out.
                OnboardingIntro.hasPlayed = true
            }
            .task {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.3)) {
                    isTakingLong = true
                }
            }
    }
}


/// Shown only when an upgraded installation has an old signed-in marker
/// but cannot identify its account from either local verified profile data
/// or a persisted Supabase session. Never open someone else's training data.
private struct ATHLTHOfflineAccountRecoveryView: View {
    let retry: () -> Void
    let signInAgain: () -> Void

    var body: some View {
        ZStack {
            ATHLTHTheme.canvasTop.ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 32))
                    .foregroundStyle(ATHLTHTheme.accentDeep)
                Text(ATHLTHLocalization.choose(
                    english: "Confirm your account once",
                    norwegian: "Bekreft kontoen én gang"
                ))
                .font(.title3.bold())
                .foregroundStyle(ATHLTHTheme.primaryText)
                Text(ATHLTHLocalization.choose(
                    english: "This older installation needs one online sign-in to identify its saved local data. After that, workouts and plans open offline.",
                    norwegian: "Denne eldre installasjonen trenger én tilkobling for å identifisere lagret innhold. Deretter kan trening og planer åpnes uten internett."
                ))
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(ATHLTHTheme.mutedText)
                Button(ATHLTHLocalization.choose(
                    english: "Try again", norwegian: "Prøv igjen"
                ), action: retry)
                    .buttonStyle(.borderedProminent)
                Button(ATHLTHLocalization.choose(
                    english: "Sign in again", norwegian: "Logg inn på nytt"
                ), action: signInAgain)
                    .buttonStyle(.bordered)
            }
            .padding(28)
        }
    }
}

// Simulator-only: exercise the authenticated production view graph using
// the existing offline preview data, without enabling fake authentication
// or an alternative launch path in a device/TestFlight build.
private var athlthCoachRenderingSmoke: Bool {
    #if targetEnvironment(simulator)
    return ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("--athlth-coach-stage=") }
    #else
    return false
    #endif
}

private var athlthProductionRootSmoke: Bool {
    #if targetEnvironment(simulator)
    return ProcessInfo.processInfo.arguments.contains("--athlth-ipad-production-root-smoke") ||
        ProcessInfo.processInfo.arguments.contains("--athlth-iphone-production-root-smoke")
    #else
    return false
    #endif
}

/// Version-scoped launch journal. A failed Studio mount is recoverable without
/// deleting account, training, HealthKit, or scene data. No account identifiers
/// or workout details are persisted here. The atomic file survives a crash.
@MainActor
private enum ATHLTHStudioStartupJournal {
    private struct Entry: Codable {
        var build: String
        var incompleteLaunches: Int
    }

    private static var processDecision: Bool?
    private static var build: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let number = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return version + "-" + number
    }

    private static var file: URL? {
        guard let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return directory.appendingPathComponent("athlth-studio-startup-journal.json")
    }

    private static func read() -> Int {
        guard let file, let data = try? Data(contentsOf: file),
              let entry = try? JSONDecoder().decode(Entry.self, from: data),
              entry.build == build else { return 0 }
        return min(2, max(0, entry.incompleteLaunches))
    }

    private static func write(_ count: Int) {
        guard let file else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(Entry(build: build, incompleteLaunches: count))
            try data.write(to: file, options: .atomic)
        } catch {
            Logger(subsystem: "com.wesc9.athlth", category: "Startup").error("Studio startup journal unavailable")
        }
    }

    static func shouldRecover() -> Bool {
        // Multiple Stage Manager windows must not count as multiple launches.
        if let processDecision { return processDecision }
        let attempts = read()
        let recover = attempts >= 2
        processDecision = recover
        if !recover { write(attempts + 1) }
        Logger(subsystem: "com.wesc9.athlth", category: "Startup")
            .notice("Studio startup journal: incomplete=\(attempts, privacy: .public), recovery=\(recover, privacy: .public)")
        return recover
    }

    static func retry() {
        processDecision = false
        // If retry itself crashes, remain in recovery on the next launch.
        write(2)
    }

    static func markHealthy() {
        processDecision = false
        write(0)
    }
}

/// Separate the recovery surface from the large Studio generic view tree.
/// This is a production recovery path, not a simulator-only substitute.
@MainActor
private struct ATHLTHStudioStartupHost: View {
    private enum Stage { case checking, studio, recovery }
    @State private var stage: Stage = .checking
    @State private var resetNavigationOnLaunch = false
    @State private var mountStarted = ProcessInfo.processInfo.systemUptime

    var body: some View {
        stageContent
            .task {
                guard stage == .checking else { return }
                mountStarted = ProcessInfo.processInfo.systemUptime
                stage = ATHLTHStudioStartupJournal.shouldRecover() ? .recovery : .studio
            }
    }

    @inline(never)
    private var stageContent: AnyView {
        switch stage {
        case .checking: return AnyView(ATHLTHLaunchGateView())
        case .studio: return studioContent()
        case .recovery: return recoveryContent()
        }
    }

    @inline(never)
    private func studioContent() -> AnyView {
        AnyView(
            ATHLTHiPadStudioRootView(resetNavigationOnLaunch: resetNavigationOnLaunch)
                .onAppear {
                    if athlthProductionRootSmoke {
                        Logger(subsystem: "com.wesc9.athlth", category: "iPadSmoke")
                            .notice("ATHLTH production iPad Studio root appeared")
                    }
                    ATHLTHPerformance.recordDuration("iPadStudioAppearance", since: mountStarted)
                }
                .task {
                    // Clear only after Studio has survived initial layout.
                    do { try await Task.sleep(for: .seconds(5)) }
                    catch { return }
                    guard !Task.isCancelled else { return }
                    ATHLTHStudioStartupJournal.markHealthy()
                }
        )
    }

    @inline(never)
    private func recoveryContent() -> AnyView {
        AnyView(ATHLTHStudioRecoveryView {
            ATHLTHStudioStartupJournal.retry()
            resetNavigationOnLaunch = true
            mountStarted = ProcessInfo.processInfo.systemUptime
            stage = .studio
        })
    }
}

@MainActor
private struct ATHLTHStudioRecoveryView: View {
    let retry: () -> Void
    @State private var showingSettings = false

    var body: some View {
        recoveryCard
            .padding(28)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ATHLTHSidebarPalette.canvas.ignoresSafeArea())
            .sheet(isPresented: $showingSettings) { settingsContent() }
            .accessibilityIdentifier("athlth-studio-safe-startup")
            .onAppear {
                Logger(subsystem: "com.wesc9.athlth", category: "Startup")
                    .notice("Studio recovery appeared")
            }
    }

    private var recoveryCard: some View {
        VStack(spacing: 18) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: 42))
                .foregroundStyle(ATHLTHTheme.accentDeep)
            Text(ATHLTHLocalization.choose(english: "Safe startup", norwegian: "Sikker oppstart"))
                .font(.title2.weight(.semibold))
                .foregroundStyle(.primary)
            Text(ATHLTHLocalization.choose(
                english: "Studio did not finish starting. Your training data and account have not been changed.",
                norwegian: "Studio fullførte ikke oppstarten. Treningsdataene og kontoen din er ikke endret."))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button(ATHLTHLocalization.choose(english: "Try normal startup", norwegian: "Prøv normal oppstart"), action: retry)
                .buttonStyle(.borderedProminent)
            Button(ATHLTHLocalization.choose(english: "Open settings", norwegian: "Åpne innstillinger")) {
                showingSettings = true
            }
            .buttonStyle(.bordered)
        }
    }

    // Avoid instantiating the Settings generic metadata in the recovery
    // body's type; construct it only when the user opens Settings.
    @inline(never)
    private func settingsContent() -> AnyView {
        AnyView(NavigationStack {
            ATHLTHSettingsView()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) {
                            showingSettings = false
                        }
                    }
                }
        })
    }
}

struct AppRootView: View {

    @MainActor
    private func bindWatchStrengthExercisePicker() {
        watchConnection.strengthExercisePickerHandler = {
            [weak appSession, weak strengthWorkout, weak exerciseLibrary,
             weak libraryFavorites, weak watchConnection] request in
            guard let appSession, let strengthWorkout, let exerciseLibrary, let libraryFavorites,
                  appSession.signedIn, appSession.profile.userID == request.ownerID,
                  strengthWorkout.acceptsWatchExercisePicker(request)
            else { return .unavailable(request) }

            if strengthWorkout.hasQueuedWatchExercise(request) {
                if let snapshot = strengthWorkout.watchSnapshot { watchConnection?.sendStrengthSnapshot(snapshot) }
                return .init(requestID: request.id, status: .queued, options: [], hasMore: false)
            }
            let candidates = Self.watchStrengthExerciseEntries(library: exerciseLibrary,
                favorites: libraryFavorites, history: strengthWorkout.workoutHistory, request: request)
            let visible = candidates.dropFirst(request.offset).prefix(WatchStrengthExercisePickerReply.maxOptions)
            if let picked = request.exerciseID {
                guard let entry = visible.first(where: { $0.exercise.id == picked }),
                      strengthWorkout.queueExerciseFromWatch(entry.exercise, request: request)
                else { return .unavailable(request) }
                if let snapshot = strengthWorkout.watchSnapshot {
                    watchConnection?.sendStrengthSnapshot(snapshot)
                }
                return .init(requestID: request.id, status: .queued, options: [], hasMore: false)
            }
            return .init(requestID: request.id, status: .options,
                options: visible.map { entry in
                    .init(id: entry.exercise.id, title: String(entry.name.prefix(80)))
                }, hasMore: candidates.count > request.offset + visible.count)
        }
    }

    @MainActor
    private static func watchStrengthExerciseEntries(
        library: ExerciseLibraryStore, favorites: LibraryFavoritesStore,
        history: [StrengthWorkoutLog], request: WatchStrengthExercisePickerRequest
    ) -> [ExerciseLibraryEntry] {
        func eligible(_ exercise: Exercise) -> Bool {
            (exercise.activityCategory ?? .strength) == .strength &&
                (exercise.origin != .custom || exercise.ownerID == request.ownerID) &&
                !exercise.snapshot.isFreeStrengthTimer
        }
        func unique(_ entries: [ExerciseLibraryEntry]) -> [ExerciseLibraryEntry] {
            var ids = Set<UUID>()
            return entries.filter { eligible($0.exercise) && ids.insert($0.exercise.id).inserted }
        }

        switch request.filter {
        case .recent:
            let ids = history.prefix(20).flatMap { workout in
                workout.exercises.compactMap { log in
                    log.sets.contains(where: \.isCompleted) ? log.exercise.libraryExerciseID : nil
                }
            }
            return unique(ids.compactMap { library.entry(withID: $0) })
        case .favorites:
            let ids = favorites.cachedExerciseIDs(for: request.ownerID)
            return unique(ids.compactMap { library.entry(withID: $0) })
        default:
            let libraryEntries = library.selectableExercises
            let preferredSlugs = [
                "squat", "bodyweight-squat", "db-squat", "push-up", "bench-press",
                "db-bench-press", "seated-cable-row", "lat-pulldown", "plank", "side-plank",
                "dead-bug", "lunges", "leg-press", "dumbbell-shoulder-press"
            ]
            let prioritized = preferredSlugs.compactMap { slug in
                libraryEntries.first { $0.sourceIdentifier == slug }
            }
            let sortedLibrary = libraryEntries.sorted { lhs, rhs in
                let order = lhs.name.localizedStandardCompare(rhs.name)
                return order == .orderedSame ? lhs.exercise.id.uuidString < rhs.exercise.id.uuidString
                    : order == .orderedAscending
            }
            let entries = request.filter == .suggested ? prioritized + sortedLibrary : sortedLibrary
            let muscle = request.filter.canonicalMuscle
            return unique(entries.filter { entry in
                guard let muscle else { return true }
                return entry.exercise.primaryMuscles.contains {
                    ExerciseLibraryStore.canonicalMuscleFilter($0) == muscle
                } || entry.bodyPart.map(ExerciseLibraryStore.canonicalMuscleFilter) == muscle
            })
        }
    }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // Read, never observed: a change in one of these does not redraw the root.
    @EnvironmentObject private var stores: ATHLTHSceneStores
    private var exerciseLibrary: ExerciseLibraryStore { stores.exerciseLibrary }
    @EnvironmentObject private var libraryFavorites: LibraryFavoritesStore
    private var runningWorkoutLibrary: RunningWorkoutLibraryStore { stores.runningWorkoutLibrary }
    @EnvironmentObject private var health: HealthKitManager
    @EnvironmentObject private var appSession: AppSessionStore
    @EnvironmentObject private var settings: AppSettingsStore
    @EnvironmentObject private var accountService: SupabaseAccountService
    @EnvironmentObject private var subscriptionStore: SubscriptionStore
    private var subscriptionBackend: SubscriptionBackendService { stores.subscriptionBackend }
    @EnvironmentObject private var watchConnection: AppleWatchConnectionStore
    @EnvironmentObject private var workoutMirroring: WorkoutMirroringStore
    private var ghostRace: GhostRaceStore { stores.ghostRace }
    @EnvironmentObject private var strengthWorkout: StrengthWorkoutStore
    @EnvironmentObject private var goals: GoalStore
    private var trainingBackups: TrainingBackupStore { stores.trainingBackups }
    @EnvironmentObject private var phoneWorkout: IPhoneWorkoutStore
    @StateObject private var crossDeviceWorkout = ATHLTHCrossDeviceWorkoutStore.shared
    @StateObject private var ipadLiveScene = ATHLTHiPadLiveScenePresentation()
    @State private var ipadLiveSceneID = UUID()
    private var gear: ProfileGearStore { stores.profileGear }
    @EnvironmentObject private var pets: ATHLTHPetStore
    private var notifications: ATHLTHNotificationStore { stores.notifications }
    private var workoutCompletion: WorkoutCompletionCoordinator { stores.workoutCompletion }
    @EnvironmentObject private var calendarSync: AppleCalendarSyncStore
    @EnvironmentObject private var tournamentCalendar: ATHLTHTournamentCalendarStore
    @EnvironmentObject private var challengeStore: ChallengeStore
    private var officialWeeklyChallenges: OfficialWeeklyChallengeStore { stores.officialWeeklyChallenges }
    @EnvironmentObject private var social: SocialStore
    private var realtimeSocial: ATHLTHRealtimeSocialStore { stores.realtimeSocial }
    @EnvironmentObject private var messaging: MessagingStore
    @EnvironmentObject private var communityEvents: CommunityEventStore
    private var communityGroups: CommunityGroupStore { stores.communityGroups }
    @EnvironmentObject private var spotifyPlayback: SpotifyPlaybackStore
    @EnvironmentObject private var homeAssistant: HomeAssistantConnectionStore

    private var onlinePresenceAccount: UUID? {
        guard ATHLTHDeviceRole.isIPhone, scenePhase == .active, appSession.signedIn,
              homeAssistant.shareOnlineStatus, homeAssistant.isConnected else { return nil }
        return appSession.profile.userID
    }

    @EnvironmentObject private var trophies: TrophyStore
    private var profileRecords: ATHLTHProfileRecordSyncStore { stores.profileRecords }
    @EnvironmentObject private var deviceRelay: WorkoutDeviceRelayStore
    @ObservedObject private var pushManager =
        APNsPushManager.shared

    @State private var authCallbackError: String?
    @State private var incomingProfileLink: ATHLTHProfileLink?
    @State private var incomingClubLink: ATHLTHClubLink?
    @State private var incomingTrainingLink: ATHLTHTrainTogetherLink?
    @State private var profileLinkViewer: UUID?
    @State private var startupAuthenticationResolved = false
    @State private var offlineAccountRecoveryNeeded = false
    @State private var recoveryAttemptID: UUID?
    @State private var pendingWorkoutReview: SocialPublishableWorkout?
    @State private var reviewPresentationTiming: (id: UUID, started: TimeInterval)?
    @State private var pendingWorkoutReviewVisibilityOverride: ProfileVisibility?
    @State private var queuedWorkoutReviewIDs: Set<UUID> = []
    @State private var lastQueuedWorkoutReview: SocialPublishableWorkout?
    @State private var lastFullLifecycleRefreshAt: Date?
    @State private var showingNotificationPermissionPrimer = false
    @State private var postTrialOfferWindow: ATHLTHPostTrialOfferWindow?
    @State private var showingRelayedStrengthWorkout = false
    @State private var relayedWorkoutLaunchGuardUntil = Date.distantPast
    @State private var lastTrainingPresenceSyncAt = Date.distantPast
    @State private var lastTrainingPresenceState: Bool?
    @State private var lastPresencePhoneWorkoutActive: Bool?
    @State private var lastPresenceStrengthWorkoutActive: Bool?
    @State private var lastHomeAssistantLiveWorkoutSyncAt = Date.distantPast
    @State private var lastHomeAssistantStrengthSyncAt = Date.distantPast
    @State private var lastHomeAssistantSnapshotSyncAt = Date.distantPast
    @State private var homeAssistantSnapshotSyncTask:
        Task<Void, Never>?
    @State private var homeAssistantReportedStrengthSetIDs: Set<String> = []
    @State private var homeAssistantReportedImpactIDs: Set<String> = []
    @State private var homeAssistantReportedPersonalRecordIDs: Set<String> = []

    @AppStorage("athlth.notifications.permissionPrimerShown")
    private var notificationPermissionPrimerShown = false

    private let minimumLifecycleRefreshInterval:
        TimeInterval = 90

    private var pushNavigationTargetBinding:
        Binding<ATHLTHPushNavigationTarget?> {
        Binding(
            get: {
                pushManager
                    .pendingNavigationTarget
            },
            set: { value in
                if value == nil {
                    pushManager
                        .clearPendingNavigationTarget()
                }
            }
        )
    }

    private func handleWatchSpotifyCommand(
        _ command: WatchSpotifyCommand
    ) {
        Task { @MainActor in
            await spotifyPlayback
                .handleWatchRemoteCommand(
                    command.kind
                )
            syncSpotifyPlaybackToWatch()
        }
    }

    private func syncSpotifyPlaybackToWatch() {
        watchConnection.sendSpotifyPlaybackState(
            spotifyPlayback.watchPlaybackState
        )
    }

    private var signedInUserID: UUID? {
        appSession.signedIn
            ? appSession.profile.userID
            : nil
    }

    /// Ignore legacy/unowned and other-account results without consuming
    /// them. A later owned result must not be blocked by a different owner
    /// at the front of the durable Watch completion queue.
    @MainActor
    private var nextOwnedWatchResult: WatchWorkoutResult? {
        watchConnection.pendingWorkoutResults.first { result in
            guard ATHLTHWatchWorkoutOwnershipPolicy.canApply(
                resultOwnerID: result.accountOwnerID,
                signedInUserID: signedInUserID
            ) else { return false }

            return ATHLTHWatchStrengthResultIdentityPolicy.canReconcile(
                result: result,
                activeStrength: strengthWorkout.activeWorkout,
                savedStrength: strengthWorkout.workoutHistory,
                strengthAccountReady: signedInUserID.map {
                    strengthWorkout.isLoaded(for: $0)
                } == true,
                recordingSlotAvailable:
                    ATHLTHWorkoutRecordingArbiter.mayBootstrapWatchStrength(
                        snapshot: result.strengthSnapshot
                    )
            )
        }
    }

    @MainActor
    private func processWorkoutDeviceRelayCommand(
        _ command: WorkoutDeviceRelayCommand
    ) async throws {
        guard ATHLTHDeviceRole.isIPhone else {
            throw NSError(
                domain: "ATHLTH.DeviceRelay", code: 403,
                userInfo: [NSLocalizedDescriptionKey:
                    "Remote workout starts must be executed on the paired iPhone."]
            )
        }

        // The same universal admission gate covers restored manual,
        // structured, strength, phone, pre-mirror Watch and pending launches.
        // Remote commands must not bypass it through a separate UI guard.
        guard Date() >= relayedWorkoutLaunchGuardUntil,
              !ATHLTHUniversalWorkoutAdmission.isOccupied(
                  phone: phoneWorkout,
                  strength: strengthWorkout,
                  remoteWatchActive: watchConnection.hasActiveWatchWorkout
              )
        else {
            throw NSError(
                domain:
                    "ATHLTH.DeviceRelay",
                code: 409,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        ATHLTHLocalization.choose(
                            english:
                                "Another workout is already active or starting on this iPhone.",
                            norwegian:
                                "En annen økt er allerede aktiv eller i ferd med å starte på denne iPhonen."
                        )
                ]
            )
        }

        // Protect the small launch window before HealthKit mirroring or a local
        // workout store has had time to publish its active state.
        relayedWorkoutLaunchGuardUntil =
            Date().addingTimeInterval(20)

        let envelope = command.envelope
        guard ATHLTHDeviceRelayPlanLinkPolicy.allowsEnvelope(
            version: envelope.version, kind: envelope.kind,
            planID: envelope.plannedPlanID, sessionID: envelope.plannedSessionID,
            standaloneID: envelope.standaloneSessionID,
            sharedSourceID: envelope.sharedLobbySourceID, sharedSessionID: envelope.sharedLobbySessionID
        ) else {
            throw ATHLTHWorkoutCaptureAdmission.Rejection
                .requiresDedicatedActivityCapture
        }
        if envelope.version == 3 {
            try await processSharedStudioRelay(envelope)
            return
        }
        let isLinkedPlan = envelope.plannedSessionID != nil || envelope.standaloneSessionID != nil
        let payload = envelope.workoutPayload
        let captureDevice =
            envelope.target.captureDevice

        switch envelope.kind {
        case .run:
            let runningWorkout =
                payload.workout
                    .resolvedRunningWorkouts
                    .first
            let hasTimeline = !payload.workout.resolvedWorkoutBlocks.isEmpty
            if !isLinkedPlan, hasTimeline,
               let issue = ATHLTHQuickRunTimelineAdapter.validationError(
                    for: payload.workout
               ) {
                throw NSError(
                    domain: "ATHLTH.DeviceRelayTimeline", code: 2,
                    userInfo: [NSLocalizedDescriptionKey: issue]
                )
            }
            // A relayed invite is only a transport snapshot. The original
            // planned session is resolved from the current account on iPhone.
            let advancedWorkout: PlannedSession? =
                !isLinkedPlan && hasTimeline ? payload.workout : nil

            let mode: RunQuickStartMode
            if isLinkedPlan || runningWorkout != nil ||
                advancedWorkout != nil {
                mode = .structured
            } else if payload.route != nil {
                mode = .route
            } else {
                mode = .free
            }

            var configuration =
                RunQuickStartConfiguration(
                    mode: mode,
                    route: payload.route,
                    workout: isLinkedPlan ? nil : runningWorkout,
                    captureDevice: captureDevice,
                    environment:
                        envelope.runEnvironment ??
                        .outdoor,
                    treadmillInclinePercent:
                        envelope
                            .treadmillInclinePercent,
                    audioCoach:
                        envelope.watchAudioCoach ??
                        payload.workout
                            .audioCoachConfiguration ??
                        .disabled,
                    routeAlerts:
                        payload.routeAlerts ??
                        settings
                            .routeAlertConfiguration,
                    ghostTargetDurationSeconds:
                        envelope
                            .ghostTargetDurationSeconds,
                    ghostUpdates:
                        envelope.ghostUpdates,
                    autoPauseEnabled:
                        payload.workout
                            .autoPauseEnabled ??
                        settings
                            .autoPauseOutdoorWorkouts,
                    spotifyPlaylist:
                        envelope.spotifyPlaylist,
                    spotifyAutoplay:
                        envelope.spotifyAutoplay,
                    friends: [],
                    socialMode:
                        payload
                            .resolvedParticipationMode,
                    gearIDs:
                        Set(envelope.gearIDs)
                )
            configuration.advancedWorkout = advancedWorkout
            configuration.simplePresentation = envelope.simplePresentation

            try await WorkoutLaunchCoordinator
                .startRunQuick(
                    configuration:
                        configuration,
                    session: appSession,
                    settings: settings,
                    gear: gear,
                    phoneWorkout:
                        phoneWorkout,
                    watchConnection:
                        watchConnection,
                    spotify:
                        spotifyPlayback,
                    ghostRace:
                        ghostRace,
                    workoutMirroring:
                        workoutMirroring,
                    plannedPlanID: envelope.plannedPlanID,
                    plannedSessionID: envelope.plannedSessionID,
                    standaloneSessionID: envelope.standaloneSessionID,
                    relayRequestID: envelope.clientRequestID
                )

        case .walk:
            var configuration =
                WalkQuickStartConfiguration(
                    captureDevice:
                        captureDevice,
                    audioCoach:
                        envelope.watchAudioCoach ??
                        payload.workout
                            .audioCoachConfiguration ??
                        .disabled,
                    autoPauseEnabled:
                        payload.workout
                            .autoPauseEnabled ??
                        settings
                            .autoPauseOutdoorWorkouts,
                    spotifyPlaylist:
                        envelope.spotifyPlaylist,
                    spotifyAutoplay:
                        envelope.spotifyAutoplay,
                    friends: [],
                    socialMode:
                        payload
                            .resolvedParticipationMode,
                    gearIDs:
                        Set(envelope.gearIDs)
                )

            configuration.route = payload.route
            configuration.simplePresentation = envelope.simplePresentation
            if payload.workout.isStructuredWorkout {
                configuration.advancedWorkout = payload.workout
            }

            try await WorkoutLaunchCoordinator
                .startWalkQuick(
                    configuration:
                        configuration,
                    settings: settings,
                    gear: gear,
                    phoneWorkout:
                        phoneWorkout,
                    watchConnection:
                        watchConnection,
                    spotify:
                        spotifyPlayback,
                    workoutMirroring:
                        workoutMirroring,
                    plannedPlanID: envelope.plannedPlanID,
                    plannedSessionID: envelope.plannedSessionID,
                    session: appSession,
                    standaloneSessionID: envelope.standaloneSessionID,
                    relayRequestID: envelope.clientRequestID
                )

        case .strength:
            let trackingMode =
                payload.strengthTrackingMode ??
                .simple
            var advanced =
                payload
                    .strengthAdvancedConfiguration ??
                StrengthAdvancedConfiguration
                    .savedDefaults()

            if envelope.spotifyPlaylist != nil {
                advanced.spotifyPlaylist =
                    envelope.spotifyPlaylist
                advanced.spotifyAutoplay =
                    envelope.spotifyAutoplay
            }

            let didStart =
                try await WorkoutLaunchCoordinator
                    .startStrength(
                        workout:
                            payload
                                .recipientCopy(),
                        captureDevice:
                            captureDevice,
                        trackingMode:
                            trackingMode,
                        selectedFriends: [],
                        participationMode:
                            payload
                                .resolvedParticipationMode,
                        audioCoach:
                            envelope.watchAudioCoach ??
                            advanced
                                .audioCoach
                                .watchConfiguration,
                        advancedConfiguration:
                            advanced,
                        session:
                            appSession,
                        settings:
                            settings,
                        social:
                            social,
                        strengthWorkout:
                            strengthWorkout,
                        watchConnection:
                            watchConnection,
                        spotify:
                            spotifyPlayback,
                        relayRequestID: envelope.clientRequestID
                    )

            guard didStart else {
                // A false launch result is not a recorded workout. In
                // particular, an aborted invitation must not be acknowledged
                // as a successful remote Watch/HealthKit start.
                throw NSError(
                    domain: "ATHLTH.DeviceRelay", code: 422,
                    userInfo: [NSLocalizedDescriptionKey:
                        "The strength workout was not started."]
                )
            }
            showingRelayedStrengthWorkout = true
        }
    }

    /// A version-3 shared request carries only a reference. Re-read the
    /// approved server recipe on the paired phone; do not trust relay data
    /// for pace, private equipment, or permission to start a recording.
    private func processSharedStudioRelay(_ envelope: WorkoutDeviceRelayEnvelope) async throws {
        guard let localID = envelope.standaloneSessionID,
              let sourceID = envelope.sharedLobbySourceID,
              let requestID = envelope.clientRequestID,
              appSession.signedIn,
              let saved = appSession.standalonePlannedSessions.first(where: { $0.id == localID }),
              appSession.recordedTimes(for: localID)?.endedAt == nil else {
            throw ATHLTHWorkoutCaptureAdmission.Rejection.requiresDedicatedActivityCapture
        }
        let owner = appSession.profile.userID
        let device = envelope.target.captureDevice
        let expected: WorkoutDeviceRelayKind
        switch saved.kind {
        case .running: expected = .run
        case .walking: expected = .walk
        case .strength: expected = .strength
        default: throw ATHLTHWorkoutCaptureAdmission.Rejection.requiresDedicatedActivityCapture
        }
        guard expected == envelope.kind else { throw ATHLTHWorkoutCaptureAdmission.Rejection.requiresDedicatedActivityCapture }
        let (workout, roomID) = try await social.authorizeRelayedSharedStart(workout: saved, sourceID: sourceID,
            lobbyID: envelope.sharedLobbySessionID, device: device, ownerID: owner, routes: appSession.workoutRoutes)
        // A room opened above is released again if the recording never starts.
        var didRecord = false
        defer {
            if !didRecord, envelope.sharedLobbySessionID == nil, roomID != nil {
                Task { await social.markCurrentJoinedWorkoutLaunchFailed() }
            }
        }
        guard appSession.signedIn, appSession.profile.userID == owner, !Task.isCancelled,
              appSession.standalonePlannedSessions.contains(where: { $0.id == localID && $0.cancelledAt == nil }),
              appSession.recordedTimes(for: localID)?.endedAt == nil else {
            throw ATHLTHWorkoutCaptureAdmission.Rejection.requiresDedicatedActivityCapture
        }
        let environment = RunEnvironment.forPlannedSession(workout)
        let route = environment == .treadmill ? nil : PlannedWorkoutWatchBuilder.route(for: workout, routes: appSession.workoutRoutes)
        if workout.routeID != nil && route == nil && environment != .treadmill {
            throw NSError(domain: "ATHLTH.SharedRelay", code: 422,
                userInfo: [NSLocalizedDescriptionKey: ATHLTHLocalization.choose(
                    english: "The approved route is not available on iPhone.",
                    norwegian: "Den godkjente ruten er ikke tilgjengelig på iPhone.")])
        }
        let coach = PlannedWorkoutWatchBuilder.audioCoachConfiguration(for: workout, selectedRoute: route,
            defaultConfiguration: settings.defaultAudioCoachConfiguration(for: workout))
        switch expected {
        case .run:
            var configuration = RunQuickStartConfiguration(
                mode: .structured, route: route, workout: nil, captureDevice: device,
                environment: environment, treadmillInclinePercent: nil,
                audioCoach: coach, routeAlerts: workout.routeAlertConfiguration ?? settings.routeAlertConfiguration,
                ghostTargetDurationSeconds: workout.ghostTargetDurationSeconds, ghostUpdates: workout.ghostUpdates,
                autoPauseEnabled: workout.autoPauseEnabled ?? settings.autoPauseOutdoorWorkouts,
                spotifyPlaylist: workout.spotifyPlaylist, spotifyAutoplay: workout.spotifyAutoplayOnStart ?? false,
                friends: [], socialMode: .remote, gearIDs: Set(workout.gearIDs ?? []))
            configuration.advancedWorkout = workout
            configuration.simplePresentation = envelope.simplePresentation
            try await WorkoutLaunchCoordinator.startRunQuick(configuration: configuration, session: appSession,
                settings: settings, gear: gear, phoneWorkout: phoneWorkout, watchConnection: watchConnection,
                spotify: spotifyPlayback, ghostRace: ghostRace, workoutMirroring: workoutMirroring,
                standaloneSessionID: localID, relayRequestID: requestID, verifiedSharedWorkout: workout)
        case .walk:
            var configuration = WalkQuickStartConfiguration(captureDevice: device, audioCoach: coach,
                autoPauseEnabled: workout.autoPauseEnabled ?? settings.autoPauseOutdoorWorkouts,
                spotifyPlaylist: workout.spotifyPlaylist, spotifyAutoplay: workout.spotifyAutoplayOnStart ?? false,
                friends: [], socialMode: .remote, gearIDs: Set(workout.gearIDs ?? []))
            configuration.route = route
            configuration.advancedWorkout = workout
            configuration.simplePresentation = envelope.simplePresentation
            try await WorkoutLaunchCoordinator.startWalkQuick(configuration: configuration, settings: settings,
                gear: gear, phoneWorkout: phoneWorkout, watchConnection: watchConnection, spotify: spotifyPlayback,
                workoutMirroring: workoutMirroring, session: appSession, standaloneSessionID: localID,
                relayRequestID: requestID, verifiedSharedWorkout: workout)
        case .strength:
            var advanced = StrengthAdvancedConfiguration.savedDefaults()
            if let playlist = workout.spotifyPlaylist {
                advanced.spotifyPlaylist = playlist
                advanced.spotifyAutoplay = workout.spotifyAutoplayOnStart ?? false
            }
            let started = try await WorkoutLaunchCoordinator.startStrength(workout: workout, captureDevice: device,
                trackingMode: .advanced, selectedFriends: [], audioCoach: coach, advancedConfiguration: advanced,
                session: appSession, settings: settings, social: social, strengthWorkout: strengthWorkout,
                watchConnection: watchConnection, spotify: spotifyPlayback, relayRequestID: requestID,
                joinedLobbySessionID: roomID)
            guard started else { throw ATHLTHWorkoutCaptureAdmission.Rejection.requiresDedicatedActivityCapture }
            showingRelayedStrengthWorkout = true
        }
        // Recording has started. A failed receipt must not trigger another
        // HealthKit start; existing relay reconciliation owns delivery.
        didRecord = true
        if roomID != nil, appSession.profile.userID == owner {
            _ = await social.confirmCurrentJoinedWorkoutStarted()
        }
    }

    private var localWorkoutActivitySignature:
        String {
        if let workout =
                strengthWorkout.activeWorkout,
           workout.captureDevice ==
                .iPhone {
            return "strength-" +
                workout.id.uuidString
        }

        if let workout =
                phoneWorkout.active {
            return "phone-" +
                workout.id.uuidString
        }

        return "idle"
    }

    private func syncLocalWorkoutActivityToWatch() {
        guard ATHLTHDeviceRole
            .supportsDirectAppleWatch
        else {
            return
        }

        if let workout =
                strengthWorkout.activeWorkout,
           workout.captureDevice ==
                .iPhone {
            watchConnection
                .updateLocalWorkoutActivity(
                    isActive: true,
                    title: workout.title
                )
            return
        }

        if let workout =
                phoneWorkout.active {
            watchConnection
                .updateLocalWorkoutActivity(
                    isActive: true,
                    title: workout.title
                )
            return
        }

        watchConnection
            .updateLocalWorkoutActivity(
                isActive: false,
                title: nil
            )
    }

    private func startDeviceRelayIfNeeded() {
        guard
            appSession.signedIn,
            ATHLTHDeviceRole.isIPhone
        else {
            deviceRelay.stopListening()
            return
        }

        deviceRelay.startListening {
            command in
            try await self
                .processWorkoutDeviceRelayCommand(
                    command
                )
        }
    }

    private func runLifecycleStartupTask() async {
        let startupSignpost = ATHLTHPerformance.begin("LifecycleStartup")
        let startupTime = ProcessInfo.processInfo.systemUptime
        defer {
            if !Task.isCancelled && !appSession.previewModeEnabled {
                ATHLTHPerformance.recordDuration("LifecycleStartup", since: startupTime)
            }
            ATHLTHPerformance.end("LifecycleStartup", id: startupSignpost)
        }
        // Compatibility preview is a CI-only rendering surface. Do not
        // compete with the first frame by starting auth, StoreKit or
        // backend work that the preview neither needs nor can use.
        if appSession.previewModeEnabled {
            startupAuthenticationResolved = true
            await Task.yield()
            return
        }

        let authenticationStart = ProcessInfo.processInfo.systemUptime
        await resolveStartupAuthentication()
        guard !Task.isCancelled else { return }
        ATHLTHPerformance.recordDuration("StartupAuthentication", since: authenticationStart)
        scheduleNotificationPermissionPrimerIfNeeded()

        // Give SwiftUI one render turn after authentication changes the
        // root surface. This keeps cold launch responsive on small phones
        // before secondary account/network work begins.
        await Task.yield()

        // Only the paired iPhone owns Apple Watch connectivity. iPad is a
        // controller/secondary screen and never activates WatchConnectivity.
        if ATHLTHDeviceRole.supportsDirectAppleWatch {
            watchConnection.connect()
            syncSpotifyPlaybackToWatch()
            syncLocalWorkoutActivityToWatch()
        }

        startDeviceRelayIfNeeded()

        // If Apple Watch already owns a workout, HealthKit may deliver the
        // mirroring callback just after app activation. Give that callback
        // first priority before any later Health refresh decisions.
        await allowWatchMirroringToAttachIfNeeded()
        // Only an exact matching, currently recording Watch workout may
        // resolve a previous uncertain iPad relay. The store retains all
        // unproven launches and never starts a second workout.
        if ATHLTHDeviceRole.isIPhone && appSession.signedIn {
            await deviceRelay.reconcileUncertainWorkoutStarts(
                    watchConnection: watchConnection,
                    phoneWorkout: phoneWorkout,
                    strengthWorkout: strengthWorkout
                )
        }

        // Optional backend, StoreKit, social and calendar requests must not
        // hold up HealthKit, Watch mirroring or offline workout launch.
        Task { @MainActor in
            await refreshOnlineServicesAfterLaunch()
        }

        // Reconcile the app-local marker with HealthKit before deciding
        // whether Health is connected. This keeps existing permissions
        // intact across TestFlight/app updates and local defaults migrations
        // without presenting the Health permission sheet.
        _ = await health.restoreAuthorizationStateFromSystem()

        if health.needsHealthRefreshRecovery {
            // Give the UI a stable first render before touching HealthKit.
            // One-time safe-launch migrations and a single interrupted read
            // can then resume in this same process; repeated interruptions
            // keep the stricter next-launch deferral to avoid a crash loop.
            do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
            _ = health.resumeDeferredHealthWorkAfterStableLaunch()
        }

        guard health.hasRequestedAuthorization,
              !health.shouldDeferAutomaticHealthWork
        else {
            return
        }

        // Registration of all background data types may take longer than
        // the foreground read. It must not block the first health snapshot.
        Task { @MainActor in
            await health.configureBackgroundSync(allowed: settings.backgroundHealthSyncEnabled)
        }

        // Opening ATHLTH while the Watch owns an active workout should
        // prioritize the mirroring session. A full Health refresh can
        // wait until the workout finishes; the completion path refreshes
        // Health immediately afterwards.
        guard !workoutMirroring.hasActiveMirroredWorkout,
              !ATHLTHWatchWorkoutRuntime
                .isMirroredWorkoutActive
        else {
            return
        }

        guard let startupUserID = signedInUserID, !offlineAccountRecoveryNeeded else { return }
        await health.refreshIfStale(maxAge: 90)
        guard !Task.isCancelled, signedInUserID == startupUserID else { return }
        await officialWeeklyChallenges.syncCompletionState(
            workouts: health.workouts
        )
        guard !Task.isCancelled, signedInUserID == startupUserID else { return }
        syncAppleHealthProfileDetailsIfNeeded()
        await goals.refreshAutomaticMilestones(
            health: health,
            strength: strengthWorkout
        )
        guard !Task.isCancelled, signedInUserID == startupUserID else { return }
        notifications.syncGoalEvents(from: goals.goals)
        challengeStore.refreshStatuses()
        notifications.syncChallengeEvents(
            from: challengeStore.challenges,
            currentUserID: appSession.profile.userID
        )

        // Trophies and owned social snapshots are valuable but not needed
        // to make Home interactive. Let the first frame and gestures win,
        // then refresh these secondary surfaces shortly afterwards.
        Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }

            guard scenePhase == .active, appSession.signedIn,
                  appSession.profile.userID ==
                    startupUserID
            else {
                return
            }

            await refreshTrophiesAndNotifications()
            guard signedInUserID == startupUserID, scenePhase == .active else { return }
            await syncSocialOwnedData()
        }

        lastFullLifecycleRefreshAt = Date()
    }

    @MainActor
    private func refreshOnlineServicesAfterLaunch() async {
        await subscriptionStore.start()
        appSession.applyStoreKitEntitlement(subscriptionStore.activeEntitlement)
        await submitLatestStoreProofIfPossible()

        guard !offlineAccountRecoveryNeeded, let owner = signedInUserID else { return }

        // Each independent network service may fail offline without
        // affecting the local session or blocking the workout recorder.
        async let pushToken: Void =
            APNsPushManager.shared.repairRegistrationIfAuthorized()
        async let pushPreferences: Void = syncPushPreferences()
        async let socialHome: Void = refreshSocialHomeCore()
        async let messages: Void = messaging.refresh()
        gear.switchAccount(owner)
        async let gearRefresh: Void = gear.refresh()
        async let petRefresh: Void = pets.refresh()
        async let calendarRefresh: Void = syncCalendarIfAllowed()

        _ = await (
            pushToken, pushPreferences, socialHome,
            messages, gearRefresh, petRefresh, calendarRefresh
        )

        guard !Task.isCancelled, signedInUserID == owner, scenePhase == .active else { return }
        Task { @MainActor in
            guard signedInUserID == owner else { return }
            await appSession.refreshRemoteSharedWorkoutUpdates()
        }

        if ATHLTHDeviceRole.isIPhone {
            await realtimeSocial.configureOnlinePresence(
                appIsActive: true,
                enabled: social.privacy?.showOnlineStatus ?? false
            )
        }
        guard signedInUserID == owner, scenePhase == .active else { return }
        await realtimeSocial.refreshVisibleLiveSessions()
    }

    private var lifecycleRootContent: AnyView {
        AnyView(
                Group {
            if appSession.previewModeEnabled && athlthProductionRootSmoke {
                if startupAuthenticationResolved {
                    if ATHLTHDeviceRole.isIPad {
                        AnyView(ATHLTHStudioStartupHost().environmentObject(ipadLiveScene))
                    } else {
                        AnyView(ProductRootTabView()
                            .onAppear {
                                Logger(subsystem: "com.wesc9.athlth", category: "iPhoneSmoke")
                                    .notice("ATHLTH production iPhone root appeared")
                            })
                    }
                } else {
                    ATHLTHLaunchGateView()
                }
            } else if appSession.previewModeEnabled {
                AnyView(ProductRootTabView())
            } else if appSession.signedIn && !startupAuthenticationResolved {
                ATHLTHLaunchGateView()
                    .transition(.opacity)
            } else if offlineAccountRecoveryNeeded && appSession.signedIn {
                ATHLTHOfflineAccountRecoveryView(
                    retry: {
                        Task { await resolveStartupAuthentication() }
                    },
                    signInAgain: {
                        appSession.resetAuthenticationState()
                        offlineAccountRecoveryNeeded = false
                    }
                )
            } else if !appSession.signedIn || !appSession.onboardingCompleted {
                OnboardingFlowView()
            } else if ATHLTHDeviceRole.isIPad {
                // Studio has its own adaptive landscape-first navigation.
                // Keep the existing iPhone tab shell untouched.
                AnyView(
                    ATHLTHStudioStartupHost()
                        .environmentObject(ipadLiveScene)
                )
            } else {
                AnyView(ProductRootTabView())
            }
        }
        // Animate only the one-time local authentication handoff. No
        // animation on foreground reactivation and no delayed auth state.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18),
                   value: startupAuthenticationResolved)
        )
    }

    private func updateIPadLivePresentation() {
        guard ATHLTHDeviceRole.isIPad, appSession.signedIn else { return }
        let sessionID = crossDeviceWorkout.remote?.sessionID
        let claim = crossDeviceWorkout.claimInitialPresentation(
            sessionID: sessionID, sceneID: ipadLiveSceneID
        )
        ipadLiveScene.receive(sessionID: sessionID, autoExpand: claim)
    }

    private var lifecycleWorkoutContent: AnyView {
        AnyView(
            lifecycleRootContent
        .task {
            await runLifecycleStartupTask()
            restorePendingWorkoutReviewIfNeeded()
        }
        .onChange(of: health.workoutListRevision) { _, _ in
            restorePendingWorkoutReviewIfNeeded()
        }
        .onChange(of: phoneWorkout.historyRevision) { _, _ in
            restorePendingWorkoutReviewIfNeeded()
        }
        .onChange(of: strengthWorkout.workoutHistoryRevision) { _, _ in
            restorePendingWorkoutReviewIfNeeded()
        }
        .overlay {
            if phoneWorkout.showingWorkout,
               phoneWorkout.active != nil {
                IPhoneWorkoutView()
                    .frame(
                        maxWidth: .infinity,
                        maxHeight: .infinity
                    )
                    .background(
                        Color(.systemGroupedBackground)
                            .ignoresSafeArea()
                    )
                    .transition(
                        .move(edge: .bottom)
                            .combined(with: .opacity)
                    )
                    .zIndex(100)
            }
        }
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.20),
            value: phoneWorkout.showingWorkout
        )
        .fullScreenCover(
            isPresented:
                $showingRelayedStrengthWorkout
        ) {
            ActiveStrengthWorkoutView()
                .environmentObject(
                    strengthWorkout
                )
                .environmentObject(
                    appSession
                )
        }
        .onChange(
            of: localWorkoutActivitySignature
        ) { _, _ in
            syncLocalWorkoutActivityToWatch()
        }
        .task(id: "\(phoneWorkout.active?.id.uuidString ?? "none")-\(scenePhase == .active)") {
            if scenePhase == .active {
                phoneWorkout.restoreLivePresentationIfNeeded()
            }
        }
        .onChange(of: watchConnection.watchWorkoutActivityState) { _, activity in
            if let activity {
                // A no-save receipt from the actual recorder is the only
                // basis for clearing a linked strength log without saving.
                if appSession.signedIn {
                    strengthWorkout.reconcileDiscardedWatchActivity(activity, owner: appSession.profile.userID)
                }
                workoutMirroring.reconcileInactiveWatchActivity(activity)
            }
        }
        .onChange(of: watchConnection.lastSpotifyCommand) { _, command in
            guard let command else { return }
            handleWatchSpotifyCommand(command)
            watchConnection.clearSpotifyCommand()
        }
        .onChange(of: spotifyPlayback.isPlaying) { _, _ in
            syncSpotifyPlaybackToWatch()
        }
        .onChange(of: spotifyPlayback.activePlaylist?.id) { _, _ in
            syncSpotifyPlaybackToWatch()
        }
        .onChange(of: spotifyPlayback.connectionState) { _, _ in
            syncSpotifyPlaybackToWatch()
        }
        )
    }

    private var lifecycleChromeContent: AnyView {
        AnyView(
            lifecycleWorkoutContent
        // Shared by the single iPad spectator, pre-start toggles and dashboard.
        .environmentObject(crossDeviceWorkout)
        .alert(
            ATHLTHLocalization.choose(
                english: "Allow this workout on iPad?",
                norwegian: "Tillate visning av denne økten på iPad?"
            ),
            isPresented: Binding(
                get: {
                    !ATHLTHDeviceRole.isIPad &&
                    crossDeviceWorkout.incomingRequest != nil &&
                    // The full-screen Watch UI presents its own visible banner.
                    !workoutMirroring.liveViewIsVisible
                },
                set: { _ in }
            )
        ) {
            Button(ATHLTHLocalization.choose(
                english: "Allow this workout",
                norwegian: "Tillat denne økten"
            )) {
                Task {
                    await crossDeviceWorkout.respondToRequest(
                        approve: true,
                        accountID: appSession.profile.userID
                    )
                }
            }
            Button(ATHLTHLocalization.choose(
                english: "Allow view and control",
                norwegian: "Tillat visning og styring"
            )) {
                Task {
                    await crossDeviceWorkout.respondToRequest(
                        approve: true, accountID: appSession.profile.userID, allowControl: true
                    )
                }
            }
            Button(ATHLTHLocalization.choose(
                english: "Decline",
                norwegian: "Avslå"
            ), role: .cancel) {
                Task {
                    await crossDeviceWorkout.respondToRequest(
                        approve: false,
                        accountID: appSession.profile.userID
                    )
                }
            }
        } message: {
            Text(
                (crossDeviceWorkout.sourceWorkoutTitle ??
                    ATHLTHLocalization.choose(
                        english: "Current workout",
                        norwegian: "Aktiv økt"
                    )) +
                ATHLTHLocalization.choose(
                    english: "\nChoose viewing only or explicitly allow supported controls. Access ends with this workout.",
                    norwegian: "\nVelg kun visning eller tillat støttede treningskontroller. Tilgangen opphører når økten avsluttes."
                )
            )
        }
        .onAppear {
            if ATHLTHDeviceRole.isIPhone {
                bindWatchStrengthExercisePicker()
                watchConnection.sharedLobbyRequestHandler = { [weak social, weak appSession] request in
                    guard let social, let appSession, appSession.signedIn,
                          appSession.profile.userID == request.ownerID else { return .unavailable(request) }
                    let workout = appSession.standalonePlannedSessions.first {
                        ($0.id == request.sourceWorkoutID || $0.sharedSourceSessionID == request.sourceWorkoutID) &&
                        $0.cancelledAt == nil && !$0.isExplicitRestDay &&
                        appSession.recordedTimes(for: $0.id)?.endedAt == nil
                    }
                    return await social.handleWatchLobbyRequest(request, localWorkout: workout,
                        creatorName: appSession.profile.displayName, creatorUsername: appSession.profile.username,
                        routes: appSession.workoutRoutes)
                }
            }
            crossDeviceWorkout.setSceneActive(
                scenePhase == .active, sceneID: ipadLiveSceneID
            )
            if ATHLTHDeviceRole.isIPad && appSession.signedIn {
                updateIPadLivePresentation()
            }
        }
        .onDisappear {
            crossDeviceWorkout.setSceneActive(false, sceneID: ipadLiveSceneID)
        }
        .task(id: "\(appSession.signedIn ? appSession.profile.userID.uuidString : "none")-\(ATHLTHDeviceRole.isIPad ? scenePhase == .active : true)") {
            guard appSession.signedIn else {
                crossDeviceWorkout.clearLocalState()
                return
            }
            // A backgrounded iPad scene yields the shared polling lease;
            // another visible window may take over. Keep the iPhone's
            // source publishing independent of foreground presentation.
            guard !ATHLTHDeviceRole.isIPad ||
                  scenePhase == .active else { return }
            await crossDeviceWorkout.track(
                signedIn: true,
                accountID: appSession.profile.userID,
                phone: phoneWorkout,
                strength: strengthWorkout,
                mirroredWatch: workoutMirroring,
                spotify: spotifyPlayback,
                watchConnection: watchConnection,
                appSession: appSession
            )
        }
        .onChange(of: crossDeviceWorkout.remote?.sessionID) { _, _ in
            if ATHLTHDeviceRole.isIPad && appSession.signedIn {
                updateIPadLivePresentation()
            }
        }
        .onChange(of: appSession.profile.userID) { _, _ in
            ipadLiveScene.resetForAccountChange()
            crossDeviceWorkout.setSceneActive(
                scenePhase == .active, sceneID: ipadLiveSceneID
            )
        }
        .onChange(of: appSession.signedIn) { _, signedIn in
            if !signedIn {
                ipadLiveScene.resetForAccountChange()
                crossDeviceWorkout.setSceneActive(
                    false, sceneID: ipadLiveSceneID
                )
            } else {
                crossDeviceWorkout.setSceneActive(
                    scenePhase == .active, sceneID: ipadLiveSceneID
                )
                if ATHLTHDeviceRole.isIPad { updateIPadLivePresentation() }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            crossDeviceWorkout.setSceneActive(
                phase == .active, sceneID: ipadLiveSceneID
            )
            if phase == .active {
                if ATHLTHDeviceRole.isIPad && appSession.signedIn {
                    updateIPadLivePresentation()
                }
                if appSession.signedIn {
                    _ = appSession.reconcileExpiredPlannedWorkouts(
                        healthWorkouts: health.workouts,
                        strengthHistory: strengthWorkout.workoutHistory
                    )
                }
            }
        }
        .task(id: "\(signedInUserID?.uuidString ?? "none")-\(scenePhase == .active)") {
            guard scenePhase == .active, let owner = signedInUserID else { return }
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            guard signedInUserID == owner, !workoutMirroring.hasActiveMirroredWorkout,
                  strengthWorkout.activeWorkout == nil else { return }
            await phoneWorkout.retryPendingExports(owner: owner)
        }
        // While the app is running, deadlines are checked across every tab,
        // not only while Home's weekly card is visible. A foreground refresh
        // reconciles anything missed while iOS was suspended.
        .task(id: "\(appSession.signedIn):\(appSession.activePlan?.version ?? 0):\(appSession.scheduledPlans.map(\.version).reduce(0, +)):\(appSession.standalonePlannedSessions.compactMap(\.scheduledStart).map(\.timeIntervalSince1970).reduce(0, +))") {
            guard appSession.signedIn else { return }
            while !Task.isCancelled {
                _ = appSession.reconcileExpiredPlannedWorkouts(
                    healthWorkouts: health.workouts,
                    strengthHistory: strengthWorkout.workoutHistory
                )
                guard let next = appSession.nextPlannedCancellationDeadline(
                    healthWorkouts: health.workouts,
                    strengthHistory: strengthWorkout.workoutHistory
                ) else { break }
                let seconds = min(3600, max(1, next.timeIntervalSinceNow))
                do {
                    try await Task.sleep(
                        nanoseconds: UInt64(seconds * 1_000_000_000)
                    )
                } catch { break }
            }
        }
        // The iPad keeps a small return pill only after the spectator has
        // explicitly minimized its full-screen workout dashboard.
        .overlay(alignment: .top) {
            if ATHLTHDeviceRole.isIPad,
               appSession.signedIn,
               let remote = crossDeviceWorkout.remote,
               strengthWorkout.activeWorkout == nil,
               phoneWorkout.active == nil,
               !ipadLiveScene.isExpanded {
                ATHLTHMinimizedWorkoutReturnPill(
                    title: remote.sourceDevice == "watch"
                        ? ATHLTHLocalization.choose(
                            english: "Live workout on Apple Watch",
                            norwegian: "Live økt på Apple Watch"
                        )
                        : ATHLTHLocalization.choose(
                            english: "Live workout on iPhone",
                            norwegian: "Live økt på iPhone"
                        ),
                    systemImage: remote.symbol,
                    detail: remote.title
                ) {
                    ipadLiveScene.expand(sessionID: remote.sessionID)
                }
                .padding(.top, 12)
                .padding(.horizontal, 18)
                .transition(.opacity)
                .zIndex(70)
            }
        }
        .fullScreenCover(
            isPresented: Binding(
                get: {
                    ATHLTHDeviceRole.isIPad &&
                    appSession.signedIn &&
                    ipadLiveScene.isExpanded &&
                    crossDeviceWorkout.remote != nil &&
                    strengthWorkout.activeWorkout == nil &&
                    phoneWorkout.active == nil
                },
                set: { expanded in
                    if !expanded, let sessionID =
                        crossDeviceWorkout.remote?.sessionID {
                        // Losing the authorized network snapshot temporarily
                        // dismisses the cover too. Only a real user dismissal
                        // while the session still exists counts as minimizing.
                        ipadLiveScene.minimize(sessionID: sessionID)
                    }
                }
            )
        ) {
            if let remote = crossDeviceWorkout.remote {
                ATHLTHiPadLiveWorkoutView(snapshot: remote) {
                    ipadLiveScene.minimize(sessionID: remote.sessionID)
                }
                .id(remote.id)
            }
        }
        .overlay(alignment: .top) {
            if appSession.signedIn,
               phoneWorkout.active != nil,
               phoneWorkout.isUserMinimized {
                ATHLTHMinimizedWorkoutReturnPill(
                    title: phoneWorkout.hasRecoveredActiveWorkout
                        ? ATHLTHLocalization.choose(
                            english: "Unfinished iPhone workout",
                            norwegian: "Uferdig iPhone-økt"
                        )
                        : ATHLTHLocalization.choose(
                            english: "Return to iPhone workout",
                            norwegian: "Tilbake til iPhone-økt"
                        ),
                    systemImage: phoneWorkout.active?.walking == true
                        ? "figure.walk"
                        : "figure.run",
                    detail: phoneWorkout.recoveredActiveWorkoutReferenceDate?
                        .formatted(
                            date: .abbreviated,
                            time: .shortened
                        ),
                    attention: phoneWorkout.recoveredActiveWorkoutNeedsReview
                ) {
                    phoneWorkout.presentWorkout()
                }
                .padding(.top, 10)
                .padding(.horizontal, 18)
                .transition(
                    .move(edge: .top)
                        .combined(with: .opacity)
                )
                .zIndex(60)
            }
        }
        .overlay(alignment: .top) {
            if ATHLTHDeviceRole.isIPad,
               let status =
                    deviceRelay.lastStatusText {
                Label(
                    status,
                    systemImage:
                        "iphone.and.arrow.forward"
                )
                .font(
                    .caption.weight(.semibold)
                )
                .foregroundStyle(
                    ATHLTHTheme.primaryText
                )
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    .regularMaterial,
                    in: Capsule()
                )
                .shadow(
                    radius: 10,
                    y: 4
                )
                .padding(.top, 8)
                .padding(.horizontal, 16)
                .transition(
                    .move(edge: .top)
                        .combined(
                            with: .opacity
                        )
                )
            }
        }
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.2),
            value:
                deviceRelay.lastStatusText
        )
        )
    }

    private var lifecycleSessionContent: AnyView {
        AnyView(
            lifecycleChromeContent
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                spotifyPlayback
                    .applicationDidBecomeActive()
                startDeviceRelayIfNeeded()
            } else {
                spotifyPlayback
                    .applicationWillResignActive()
                deviceRelay.stopListening()
            }

            phoneWorkout.checkpoint()
            if phase != .active {
                strengthWorkout.checkpoint()
                appSession.checkpointTrainingContent()
            }

            if appSession.signedIn,
               ATHLTHDeviceRole.isIPhone {
                Task {
                    await realtimeSocial
                        .configureOnlinePresence(
                            appIsActive:
                                phase == .active,
                            enabled:
                                social.privacy?
                                    .showOnlineStatus ??
                                false
                        )
                }
            }

            // The account task publishes foreground presence immediately.
            if phase != .active, appSession.signedIn,
               ATHLTHDeviceRole.isIPhone {
                Task {
                    await homeAssistant.sendOnlinePresence(
                        appIsActive: phase == .active
                    )
                }
            }

            if phase != .active,
               appSession.signedIn {
                let userID = appSession.profile.userID
                Task {
                    await trainingBackups.backUp(
                        userID: userID
                    )
                }
            }

            guard phase == .active else { return }

            // iOS protected-data/Keychain reads may be unavailable while an
            // update relaunches ATHLTH in the background. Retry on foreground
            // instead of requiring the user to pair Home Assistant again.
            homeAssistant.setActiveAccount(signedInUserID)

            // Apple Watch belongs to the paired iPhone. iPad does not query,
            // activate or present WatchConnectivity state.
            if ATHLTHDeviceRole.supportsDirectAppleWatch {
                watchConnection.connect()
            }

            if homeAssistant.isConnected,
               ATHLTHDeviceRole.isIPhone {
                ATHLTHHomeAssistantBackgroundRefresh
                    .schedule()
            }

            Task {
                // Re-register/sync APNs on every foreground activation.
                // This is intentionally independent of the heavier lifecycle
                // refresh throttle so a missed/failed device registration
                // repairs itself as soon as ATHLTH becomes active again.
                await APNsPushManager.shared
                    .repairRegistrationIfAuthorized()

                if ATHLTHDeviceRole.isIPhone {
                    await deviceRelay.reconcileUncertainWorkoutStarts(
                    watchConnection: watchConnection,
                    phoneWorkout: phoneWorkout,
                    strengthWorkout: strengthWorkout
                )
                    await deviceRelay
                        .refreshPending {
                            command in
                            try await self
                                .processWorkoutDeviceRelayCommand(
                                    command
                                )
                        }
                }
                await allowWatchMirroringToAttachIfNeeded()

                if !workoutMirroring.hasActiveMirroredWorkout,
                   !ATHLTHWatchWorkoutRuntime
                        .isMirroredWorkoutActive {
                    await resumeForegroundRefreshIfNeeded()
                }

                syncHomeAssistantWatchConfiguration()
                await syncHomeAssistantSnapshot()
            }
        }
        .task(id: onlinePresenceAccount) {
            guard let account = onlinePresenceAccount else { return }
            while !Task.isCancelled, onlinePresenceAccount == account {
                await homeAssistant.sendOnlinePresence(appIsActive: true)
                do { try await Task.sleep(for: .seconds(90)) }
                catch { return }
            }
        }
        // Listen to changes for this authenticated account while foregrounded.
        // Revision events do not expose award facts or HealthKit data.
        .task(id: "\(appSession.signedIn)-\(appSession.profile.userID)-\(scenePhase == .active)") {
            guard appSession.signedIn, scenePhase == .active else { return }
            let userID = appSession.profile.userID
            profileRecords.switchAccount(userID)
            await profileRecords.refresh(userID: userID)
            guard appSession.signedIn, appSession.profile.userID == userID else { return }
            await refreshTrophiesAndNotifications()

            if ATHLTHDeviceRole.isIPhone, health.hasRequestedAuthorization {
                let localRecords = (try? await health.personalRecords()) ?? []
                await profileRecords.publishAvailable(
                    userID: userID,
                    healthRecords: localRecords,
                    stats: nil,
                    strength: strengthWorkout,
                    performanceWorkouts: health.workouts
                )
            }

            guard appSession.signedIn,
                  appSession.profile.userID == userID,
                  !Task.isCancelled else { return }
            let channel = await SupabaseEnvironment.client.channel(
                "athlth-private-account-\(userID.uuidString)"
            )
            let changes = await channel.postgresChange(
                AnyAction.self, schema: "public",
                table: "athlth_account_sync_events"
            )
            await channel.subscribe()
            var coalescedRefresh: Task<Void, Never>?
            defer {
                coalescedRefresh?.cancel()
                Task { await channel.unsubscribe() }
            }
            for await _ in changes {
                guard !Task.isCancelled, scenePhase == .active,
                      appSession.signedIn,
                      appSession.profile.userID == userID else { break }
                // Publishing a complete set of PRs may emit many row-level
                // notifications. Keep only one account-scoped refetch per
                // burst rather than rebuilding trophies dozens of times.
                coalescedRefresh?.cancel()
                coalescedRefresh = Task { @MainActor in
                    do { try await Task.sleep(for: .milliseconds(750)) }
                    catch { return }
                    guard !Task.isCancelled, scenePhase == .active,
                          appSession.signedIn,
                          appSession.profile.userID == userID else { return }
                    await profileRecords.refresh(userID: userID)
                    await refreshTrophiesAndNotifications()
                }
            }
        }
        .task(id: "watch-shared-progress-\(appSession.profile.userID)-\(social.recordingWorkoutSessionID?.uuidString ?? "none")-\(scenePhase == .active)-\(watchConnection.watchWorkoutActivityState?.isActive == true)") {
            guard ATHLTHDeviceRole.isIPhone, appSession.signedIn, scenePhase == .active,
                  watchConnection.watchWorkoutActivityState?.isActive == true,
                  let id = social.recordingWorkoutSessionID else { return }
            let owner = appSession.profile.userID
            while !Task.isCancelled, appSession.signedIn, appSession.profile.userID == owner,
                  social.recordingWorkoutSessionID == id, watchConnection.watchWorkoutActivityState?.isActive == true {
                if watchConnection.reachable,
                   let snapshot = await ATHLTHSharedWatchProgressRelay.snapshot(sessionID: id, ownerID: owner, social: social),
                   !Task.isCancelled, appSession.profile.userID == owner {
                    watchConnection.sendSharedWorkoutProgress(snapshot)
                }
                do { try await Task.sleep(for: .seconds(5)) } catch { break }
            }
        }
        .task(id: "competition-reporting-\(appSession.signedIn)-\(appSession.profile.userID)-\(scenePhase == .active)") {
            guard appSession.signedIn, scenePhase == .active else { return }
            let ownerID = appSession.profile.userID
            while !Task.isCancelled && appSession.signedIn && appSession.profile.userID == ownerID {
                await ATHLTHCompetitionAutoReporting.retryPending(userID: ownerID)
                do { try await Task.sleep(for: .seconds(60)) } catch { break }
            }
        }
        .onChange(of: homeAssistant.shareOnlineStatus) { _, enabled in
            // Disabling must still clear the previously shared state.
            guard !enabled || scenePhase != .active else { return }
            guard appSession.signedIn,
                  ATHLTHDeviceRole.isIPhone else { return }
            Task {
                await homeAssistant.sendOnlinePresence(
                    appIsActive: scenePhase == .active
                )
            }
        }
        .onChange(of: appSession.signedIn) { _, signedIn in
            if signedIn {
                startDeviceRelayIfNeeded()
            } else {
                deviceRelay.stopListening()
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for:
                    .athlthHomeAssistantCommandReceived
            )
        ) { notification in
            handleHomeAssistantCommandNotification(
                notification
            )
        }
        )
    }

    private var lifecycleHealthSyncContent: AnyView {
        AnyView(
            lifecycleSessionContent
        .task(id: "health-foreground-\(signedInUserID?.uuidString ?? "none")-\(startupAuthenticationResolved)-\(offlineAccountRecoveryNeeded)-\(scenePhase == .active)-\(settings.appleHealthIntegrationEnabled)-\(workoutMirroring.hasActiveMirroredWorkout)") {
            await refreshForegroundHealthAutomatically()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            guard scenePhase == .active, settings.appleHealthIntegrationEnabled else { return }
            Task { @MainActor in
                await refreshForegroundHealthAutomatically()
            }
        }
        .onReceive(phoneWorkout.$active) { workout in
            handlePhoneWorkoutLiveUpdate(workout)
            // The live workout publishes frequently; training presence only
            // changes when recording starts or ends. The 70-second loop below
            // maintains the session's existing remote heartbeat.
            let active = workout != nil
            if lastPresencePhoneWorkoutActive != active {
                lastPresencePhoneWorkoutActive = active
                Task { await syncActualTrainingPresence() }
            }
        }
        .onReceive(strengthWorkout.$activeWorkout) { workout in
            handleStrengthWorkoutLiveUpdate(workout)
            let active = workout != nil
            if lastPresenceStrengthWorkoutActive != active {
                lastPresenceStrengthWorkoutActive = active
                Task { await syncActualTrainingPresence() }
            }
        }
        .onChange(of: workoutMirroring.hasActiveMirroredWorkout) { _, _ in
            Task { await syncActualTrainingPresence() }
        }
        .task(id: appSession.signedIn && scenePhase == .active) {
            guard ATHLTHDeviceRole.isIPhone, appSession.signedIn,
                  scenePhase == .active else { return }
            while !Task.isCancelled {
                await syncActualTrainingPresence()
                try? await Task.sleep(for: .seconds(70))
            }
        }
        .onChange(
            of: strengthWorkout.currentExerciseIndex
        ) { _, _ in
            handleStrengthWorkoutProgressChanged()
        }
        .onChange(
            of: strengthWorkout.currentSetIndex
        ) { _, _ in
            handleStrengthWorkoutProgressChanged()
        }
        .onChange(
            of: strengthWorkout.restEndsAt
        ) { _, _ in
            handleStrengthWorkoutProgressChanged()
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: .athlthRemoteNotificationReceived
            )
        ) { _ in
            handleRemoteNotificationReceived()
        }
        // Watch may become active after the iPhone reported an ambiguous
        // remote launch. A fresh matching Watch identity resolves only its
        // receipt, never starts another workout or drains the next claim.
        // A HealthKit completion can arrive after the Watch has gone idle,
        // and the normal import queue may consume it before the next launch.
        // Reconcile immediately using the separately persisted receipt.
        .onReceive(
            watchConnection.$latestRelayCompletionRequestID.removeDuplicates()
        ) { requestID in
            guard appSession.signedIn,
                  ATHLTHDeviceRole.isIPhone,
                  requestID != nil
            else { return }
            Task { @MainActor in
                await deviceRelay.reconcileUncertainWorkoutStarts(
                    watchConnection: watchConnection,
                    phoneWorkout: phoneWorkout,
                    strengthWorkout: strengthWorkout
                )
            }
        }
        .onReceive(
            watchConnection.$watchWorkoutActivityState.removeDuplicates()
        ) { activity in
            guard appSession.signedIn,
                  ATHLTHDeviceRole.isIPhone,
                  activity?.isActive == true,
                  activity?.relayRequestID != nil
            else { return }
            Task { @MainActor in
                await deviceRelay.reconcileUncertainWorkoutStarts(
                    watchConnection: watchConnection,
                    phoneWorkout: phoneWorkout,
                    strengthWorkout: strengthWorkout
                )
            }
        }
        // A delayed GPS permission or account restore may create the real
        // iPhone recording only after the original network claim returned.
        // Retry reconciliation when an authoritative recording/history ID
        // becomes available, without replaying the start command.
        .task(
            id: "\(signedInUserID?.uuidString ?? "none")-\(phoneWorkout.active?.relayRequestID?.uuidString ?? "none")-\(strengthWorkout.activeWorkout?.relayRequestID?.uuidString ?? "none")-\(phoneWorkout.history.count)-\(strengthWorkout.workoutHistory.count)"
        ) {
            guard ATHLTHDeviceRole.isIPhone,
                  appSession.signedIn,
                  scenePhase == .active
            else { return }
            await deviceRelay.reconcileUncertainWorkoutStarts(
                watchConnection: watchConnection,
                phoneWorkout: phoneWorkout,
                strengthWorkout: strengthWorkout
            )
        }
        // An explicitly chosen workout-peak source follows new higher
        // measurements. It never changes a manually entered or age-estimated
        // maximum. Re-check on foreground and when the user opts in.
        .task(id: "\(appSession.signedIn)-\(scenePhase == .active)-\(appSession.onboardingProfile?.maximumHeartRateUsesWorkoutPeak == true)") {
            guard appSession.signedIn, scenePhase == .active,
                  appSession.onboardingProfile?
                    .maximumHeartRateUsesWorkoutPeak == true else { return }
            if let peaks = try? await health.highestRecordedWorkoutHeartRates(
                       sampleFallbackLimit: 3
                   ),
               let highest = peaks.first {
                appSession.adoptHigherWorkoutHeartRatePeak(highest)
            }
        }
        // Observe workout *publications* rather than rebuilding/comparing
        // a 100-element ID array on every unrelated root view update.
        .onReceive(
            health.$workouts
                .map { $0.map(\.id) }
                .removeDuplicates()
                .dropFirst()
        ) { _ in
            guard appSession.signedIn else { return }

            Task {
                if appSession.onboardingProfile?
                    .maximumHeartRateUsesWorkoutPeak == true,
                   let peaks = try? await health.highestRecordedWorkoutHeartRates(
                       sampleFallbackLimit: 3
                   ),
                   let highest = peaks.first {
                    appSession.adoptHigherWorkoutHeartRatePeak(highest)
                }
                await officialWeeklyChallenges.syncCompletionState(
                    workouts: health.workouts
                )

                if let maxHR =
                    appSession.onboardingProfile?
                        .maximumHeartRateBPM {
                    await challengeStore
                        .syncHeartRateHealthWorkouts(
                            health: health,
                            userID:
                                appSession.profile.userID,
                            displayName:
                                appSession.profile.displayName,
                            maximumHeartRateBPM: maxHR
                        )
                }

            }
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: health.recovery.score) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: health.recovery.state) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: health.sleep) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: health.heart) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: health.training) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: subscriptionStore.activeEntitlement) { _, entitlement in
            appSession.applyStoreKitEntitlement(entitlement)

            Task {
                await syncCalendarIfAllowed()
            }

            guard health.hasRequestedAuthorization else {
                return
            }

            Task {
                await health.configureBackgroundSync(
                    allowed: settings.backgroundHealthSyncEnabled
                )
            }
        }
        )
    }

    private var lifecycleCompletionContent: AnyView {
        AnyView(
            lifecycleHealthSyncContent
        .onChange(of: health.personalDetails) { _, details in
            guard appSession.signedIn, !appSession.previewModeEnabled,
                  settings.appleHealthIntegrationEnabled, health.hasRequestedAuthorization,
                  let source = appSession.onboardingProfile?.personalDetailsSource,
                  source == .appleHealth || source == .mixed,
                  details.hasAnyValue
            else {
                return
            }

            appSession.mergePersonalDetailsFromAppleHealth(details)
        }
        .onChange(
            of: appSession.onboardingProfile?
                .maximumHeartRateBPM
        ) { _, maxHR in
            guard appSession.signedIn,
                  let maxHR
            else {
                return
            }

            Task {
                await challengeStore
                    .syncHeartRateHealthWorkouts(
                        health: health,
                        userID:
                            appSession.profile.userID,
                        displayName:
                            appSession.profile.displayName,
                        maximumHeartRateBPM: maxHR
                    )
            }
        }
        .onChange(of: settings.backgroundHealthSyncEnabled) { _, enabled in
            guard health.hasRequestedAuthorization else {
                return
            }

            Task {
                await health.configureBackgroundSync(
                    allowed: enabled
                )
            }
        }
        .onChange(of: subscriptionStore.latestTransactionProof) { _, _ in
            Task {
                await submitLatestStoreProofIfPossible()
            }
        }
        .task(
            id:
                "\(nextOwnedWatchResult?.id.uuidString ?? "none")-\(startupAuthenticationResolved)-\(signedInUserID?.uuidString ?? "none")"
        ) {
            guard startupAuthenticationResolved,
                  appSession.signedIn,
                  let result = nextOwnedWatchResult else { return }
            handleWatchWorkoutCompletion(result)
            // Retry only unacknowledged strength receipts. Generic results
            // already have their own asynchronous publication pipeline.
            if result.kind == .strength, result.strengthSnapshot != nil {
                for delay in [5, 20, 60] {
                    do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                    guard !Task.isCancelled, nextOwnedWatchResult?.id == result.id,
                          scenePhase == .active else { return }
                    handleWatchWorkoutCompletion(result)
                }
            }
        }
        // Record starts launched anywhere in ATHLTH (Train, Plan Studio,
        // Home or Quick Train), not only the Home calendar shortcut.
        .onChange(of: phoneWorkout.active?.id) { _, _ in
            guard appSession.signedIn,
                  let running = phoneWorkout.active,
                  let plannedID = running.plannedSessionID else { return }
            _ = appSession.recordPlannedWorkoutStarted(
                workoutID: plannedID,
                startedAt: running.start,
                startedOnWatch: false
            )
        }
        .onChange(of: strengthWorkout.activeWorkout?.id) { _, _ in
            if appSession.signedIn, let activity = watchConnection.watchWorkoutActivityState,
               strengthWorkout.reconcileDiscardedWatchActivity(activity, owner: appSession.profile.userID) {
                return
            }
            guard appSession.signedIn,
                  let workout = strengthWorkout.activeWorkout,
                  let plannedID = workout.plannedSessionID else { return }
            _ = appSession.recordPlannedWorkoutStarted(
                workoutID: plannedID,
                startedAt: workout.startedAt,
                startedOnWatch: workout.captureDevice == .appleWatch
            )
        }
        .onChange(of: phoneWorkout.completionStartedWorkout?.id) { _, _ in
            guard let workout =
                    phoneWorkout.completionStartedWorkout
            else {
                return
            }
            capturePhoneWorkoutCompletionBaseline(
                workout
            )
        }
        .onChange(of: phoneWorkout.reviewReadyWorkout?.id) { _, _ in
            guard appSession.signedIn,
                  let workout = phoneWorkout.reviewReadyWorkout else { return }
            let ownerID = appSession.profile.userID
            Task { @MainActor in
                guard appSession.signedIn,
                      appSession.profile.userID == ownerID else { return }
                await handleCompletedWorkoutReview(SocialPublishableWorkout(phoneWorkout: workout))
            }
        }
        .onChange(of: phoneWorkout.lastCompletedWorkout?.id) { _, _ in
            guard let workout =
                    phoneWorkout.lastCompletedWorkout
            else {
                return
            }
            handlePhoneWorkoutCompletion(workout)
        }
        // A late HealthKit UUID or Watch metric updates the same result;
        // those changes must NOT replay completion impacts or publish twice.
        .onChange(of: strengthWorkout.completedWorkout?.id) { _, newID in
            guard let newID,
                  let workout = strengthWorkout.completedWorkout,
                  workout.id == newID else { return }
            handleStrengthWorkoutCompletion(workout)
        }
        )
    }

    private var lifecycleSocialCalendarContent: AnyView {
        AnyView(
            lifecycleCompletionContent
        .onChange(of: settings.language) { _, _ in
            guard appSession.signedIn else { return }

            // Local notifications are localized when scheduled, not when
            // delivered. Replacing the same request IDs refreshes pending
            // wording without sending an additional alert now.
            notifications.syncChallengeEvents(
                from: challengeStore.challenges,
                currentUserID: appSession.profile.userID
            )
            // Remote APNs notifications use the selected language stored
            // on this device registration, so update it in the same flow.
            Task {
                await APNsPushManager.shared.syncCurrentToken()
            }
        }
        .onChange(of: calendarSync.trigger(
            defaultStartMinuteOfDay: settings.plannedWorkoutStartMinuteOfDay
        )) { previous, current in
            guard current.enabled else { return }
            Task {
                // Asked for by hand: training partners are fetched again too.
                if previous.request != current.request { await social.refresh() }
                await syncCalendarIfAllowed()
            }
        }
        .onChange(of: tournamentCalendar.items) { _, _ in
            guard appSession.signedIn else { return }
            Task { await syncCalendarIfAllowed() }
        }
        .onChange(of: challengeStore.challenges) { _, updatedChallenges in
            notifications.syncChallengeEvents(
                from: updatedChallenges,
                currentUserID: appSession.profile.userID
            )

            Task {
                await social.syncChallenges(challengeStore)
                await refreshTrophiesAndNotifications()
                await syncSocialOwnedData()
                await syncCalendarIfAllowed()
            }
        }
        .onChange(of: communityEvents.events) { _, _ in
            guard appSession.signedIn else { return }

            Task {
                await syncCalendarIfAllowed()
            }
        }
        .onChange(of: goals.goals) { _, updatedGoals in
            notifications.syncGoalEvents(from: updatedGoals)

            Task {
                await refreshTrophiesAndNotifications()
                await syncSocialOwnedData()
            }
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: appSession.recordedPlannedWorkoutTimes) { _, _ in
            guard appSession.signedIn else { return }
            Task { await syncCalendarIfAllowed() }
        }
        .onChange(of: appSession.skippedPlanSessions) { _, _ in
            guard appSession.signedIn else { return }
            Task { await syncCalendarIfAllowed() }
        }
        .onChange(of: appSession.manuallyCompletedPlanSessions) { _, _ in
            guard appSession.signedIn else { return }
            Task { await syncCalendarIfAllowed() }
        }
        .onChange(of: strengthWorkout.workoutHistory.compactMap {
            $0.plannedSessionID != nil && $0.isFinished ? $0.id : nil
        }) { _, _ in
            guard appSession.signedIn else { return }
            Task { await syncCalendarIfAllowed() }
        }
        .onChange(of: appSession.linkedHealthWorkoutsByPlanSession) { _, _ in
            guard appSession.signedIn else { return }
            Task { await syncCalendarIfAllowed() }
        }
        .onChange(of: appSession.activePlan) { _, _ in
            guard appSession.signedIn else { return }
            Task { await syncCalendarIfAllowed() }
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: appSession.scheduledPlans) { _, _ in
            guard appSession.signedIn else { return }
            Task { await syncCalendarIfAllowed() }
        }
        .onChange(of: appSession.pausedTrainingPlanIDs) { _, _ in
            guard appSession.signedIn else { return }
            Task { await syncCalendarIfAllowed() }
        }
        .onChange(of: appSession.deactivatedTrainingPlanIDs) { _, _ in
            guard appSession.signedIn else { return }
            Task { await syncCalendarIfAllowed() }
        }
        )
    }

    private var lifecycleSocialPresenceContent: AnyView {
        AnyView(
            lifecycleSocialCalendarContent
        .onChange(of: messaging.recentMessages) { _, messages in
            guard appSession.signedIn else { return }
            appSession.syncApprovedSharedWorkouts(from: messages)
            appSession.syncSharedWorkoutLifecycles(from: messages)
        }
        .onChange(of: appSession.standalonePlannedSessions) { _, _ in
            scheduleHomeAssistantSnapshotSync()
            guard appSession.signedIn else { return }
            Task {
                await syncCalendarIfAllowed()
            }
        }
        .onChange(of: appSession.profile.presence) { previous, presence in
            guard appSession.signedIn else {
                return
            }

            Task {
                guard ATHLTHDeviceRole.isIPhone else {
                    return
                }

                if presence.state == .training,
                   previous.state != .training {
                    await homeAssistant.sendWorkoutStarted(
                        name: presence.workoutTitle,
                        startedAt: presence.startedAt
                    )
                } else if previous.state == .training,
                          presence.state != .training {
                    await homeAssistant.sendWorkoutStopped()
                }

                await syncActualTrainingPresence(force: true)
            }
        }
        .onChange(of: settings.profileVisibility) { _, visibility in
            guard appSession.signedIn else { return }

            Task {
                await social.updateCorePrivacy(
                    profileVisibility: visibility,
                    shareTrainingPresence: settings.shareTrainingPresence
                )
            }
        }
        .onChange(of: settings.shareTrainingPresence) { _, sharePresence in
            guard appSession.signedIn else { return }

            Task {
                await social.updateCorePrivacy(
                    profileVisibility: settings.profileVisibility,
                    shareTrainingPresence: sharePresence
                )
            }
        }
        )
    }

    private var lifecycleSocialContent: AnyView {
        AnyView(
            lifecycleSocialPresenceContent
        .onChange(of: settings.workoutRemindersEnabled) { _, _ in
            Task { await syncPushPreferences() }
        }
        .onChange(of: settings.friendActivityNotificationsEnabled) { _, _ in
            Task { await syncPushPreferences() }
        }
        .onChange(of: settings.challengeNotificationsEnabled) { _, _ in
            Task {
                await syncPushPreferences()
                await ATHLTHTournamentExerciseReminderScheduler.reconcile(
                    items: appSession.signedIn ? tournamentCalendar.items : [],
                    accountID: appSession.profile.userID
                )
            }
        }
        .onChange(of: settings.messageNotificationsEnabled) { _, _ in
            Task { await syncPushPreferences() }
        }
        .onChange(of: settings.mentionNotificationsEnabled) { _, _ in
            Task { await syncPushPreferences() }
        }
        .onChange(of: social.workoutSessions) { _, _ in
            Task { await syncCalendarIfAllowed() }
        }
        .onChange(of: social.workoutParticipants) { _, _ in
            Task { await syncCalendarIfAllowed() }
        }
        .onChange(of: social.privacy) { _, privacy in
            guard appSession.signedIn, privacy != nil else { return }

            Task {
                await syncSocialOwnedData()
            }
        }
        )
    }

    private var lifecycleAccountContent: AnyView {
        AnyView(
            lifecycleSocialContent
        .environment(\.athlthImageAccountID, signedInUserID)
        .onChange(of: signedInUserID, initial: true) { _, userID in
            // Match queued Watch events to the signed-in account before
            // acting on ActivityKit, pet participation or workout summaries.
            watchConnection.setCurrentAccount(userID)
            // The companion must know which user owns a new Watch workout.
            // A delayed old result retains its session-start account.
            watchConnection.sendAccountIdentity(
                userID,
                workoutSetupMode: userID.map { settings.accountWorkoutSetupRecord(ownerID: $0)?.mode ?? WorkoutSetupPreference.lastUsed.rawValue }
            )
            // Suspend HA transfers on logout/account transitions without
            // deleting the device's Keychain pairing. A restored session for
            // the same account can resume without requesting a new code.
            homeAssistant.setActiveAccount(userID)
            syncHomeAssistantWatchConfiguration()
            ATHLTHSurfaceCoordinator.clearAccountSurfaces()
            ATHLTHArtworkImage.clearRemoteCache()
            RouteMapSnapshotCache.clearCache()
            ATHLTHSizedStorageImageCache.shared.clear()
            Task { await ATHLTHLocalExerciseThumbnailLoader.shared.clearCache() }
            challengeStore.switchAccount(userID)
            workoutCompletion.switchAccount(userID)
            phoneWorkout.switchAccount(userID)
            trainingBackups.switchAccount(userID)
            goals.switchAccount(userID)
            strengthWorkout.switchAccount(userID)
            exerciseLibrary.switchAccount(userID)
            runningWorkoutLibrary.switchAccount(userID)
        }
        .task(id: signedInUserID) {
            guard let userID =
                    signedInUserID
            else {
                return
            }

            await runFailsafeBackupLoop(
                userID: userID
            )
        }
        .onChange(of: appSession.signedIn) { _, signedIn in
            guard signedIn else {
                // Authentication can transiently become signed out after an
                // upgrade or refresh. Do not revoke Home Assistant's server
                // pairing or delete the Keychain secret here.
                homeAssistant.setActiveAccount(nil)
                syncHomeAssistantWatchConfiguration()
                ATHLTHHomeAssistantBackgroundRefresh.cancel()
                return
            }

            appSession.applyStoreKitEntitlement(subscriptionStore.activeEntitlement)
            scheduleNotificationPermissionPrimerIfNeeded()

            Task {
                await APNsPushManager.shared.repairRegistrationIfAuthorized()
                await syncPushPreferences()
                await submitLatestStoreProofIfPossible()
                await refreshSocialHomeCore(
                    force: true
                )
                await syncCalendarIfAllowed()
                if health.hasRequestedAuthorization {
                    await syncSocialOwnedData()
                }
                await syncHomeAssistantSnapshot()
            }
        }
        .onChange(of: homeAssistant.connectionState) { _, state in
            syncHomeAssistantWatchConfiguration()
            if !homeAssistant.isConnected {
                homeAssistantSnapshotSyncTask?.cancel()
            }

            if ATHLTHDeviceRole.isIPhone {
                if state == .connected && homeAssistant.isConnected {
                    ATHLTHHomeAssistantBackgroundRefresh
                        .schedule()
                } else if !homeAssistant.isConnected {
                    ATHLTHHomeAssistantBackgroundRefresh
                        .cancel()
                }
            }

            guard state == .connected, homeAssistant.isConnected else {
                return
            }

            Task {
                await syncHomeAssistantSnapshot()
            }
        }
        .onChange(of: homeAssistant.shareWorkoutState) { _, _ in
            syncHomeAssistantWatchConfiguration()
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: watchConnection.state) { _, state in
            guard state == .ready else {
                return
            }
            syncHomeAssistantWatchConfiguration()
        }
        .onChange(of: homeAssistant.shareCompletedWorkouts) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: homeAssistant.shareRecovery) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: homeAssistant.shareTrainingLoad) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: homeAssistant.shareSleep) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: homeAssistant.shareHRV) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: homeAssistant.shareRestingHeartRate) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: homeAssistant.shareRespiratoryRate) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: homeAssistant.shareWeeklyProgress) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: homeAssistant.shareNextWorkout) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: homeAssistant.shareTrainingCalendar) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: homeAssistant.shareGoals) { _, _ in
            scheduleHomeAssistantSnapshotSync()
        }
        .onChange(of: homeAssistant.syncMode) { _, _ in
            scheduleHomeAssistantSnapshotSync(
                force: true
            )
        }
        .onChange(of: appSession.onboardingCompleted) { _, completed in
            guard completed else { return }
            scheduleNotificationPermissionPrimerIfNeeded()
        }
        .background {
            ZStack {
                ATHLTHSurfaceRuntimeObserver()
                ATHLTHGhostRuntimeObserver()
                ATHLTHStrengthWatchSyncObserver()
                ATHLTHBackupDirtyObserver()
                AthleteToolsRuntimeObserver()
                ATHLTHClubCalendarObserver {
                    guard appSession.signedIn else { return }
                    Task { await syncCalendarIfAllowed() }
                }
            }
        }
        )
    }

    @ViewBuilder
    private var lifecycleContent: some View {
        if appSession.previewModeEnabled && athlthProductionRootSmoke {
            lifecycleAccountContent
        } else if appSession.previewModeEnabled {
            // CI compatibility renders should exercise the requested product
            // surface without starting the production lifecycle graph. The
            // full graph now owns enough network, backup, notification and
            // realtime observers that constructing every tab at once can
            // starve the simulator's first frame and leave a blank launch
            // surface even though the app process is healthy.
            ATHLTHCompatibilityPreviewRootView()
        } else if !appSession.signedIn {
            // Signed-out iPhones and iPads need only account onboarding.
            // Avoid constructing the workout/social/Health observer tree
            // before authentication: on slower/smaller simulator devices it
            // can starve the first frame and leave a blank launch surface.
            // The same interactive sign-in flow remains intact; all
            // production lifecycle observers attach once sign-in succeeds.
            OnboardingFlowView()
        } else {
            lifecycleAccountContent
        }
    }

    @ViewBuilder
    var body: some View {
        if appSession.previewModeEnabled && !athlthProductionRootSmoke {
            // Keep compatibility previews isolated from the production
            // lifecycle's sheets, tasks, observers and overlays. Those
            // modifiers can starve the first tab frame on compact iPhones.
            ATHLTHCompatibilityPreviewRootView()
        } else {
            productionRootContent
        }
    }

    @MainActor
    private func registerForegroundSession(owner: UUID) async {
        guard !Task.isCancelled, signedInUserID == owner,
              accountService.currentUserID == owner else { return }
        _ = try? await accountService.accountSessions(
            deviceKind: ATHLTHAccountSession.currentDeviceKind
        )
    }

    private var productionRootContent: AnyView {
        AnyView(lifecycleContent
        // Reconcile account entitlements after foregrounding iPhone or iPad.
        // A manual ATHLTH+ grant/revocation must not require a reinstall,
        // logout, purchase, or a user-initiated sync.
        .task(id: "profile-\(signedInUserID?.uuidString ?? "none")-\(startupAuthenticationResolved)-\(offlineAccountRecoveryNeeded)-\(scenePhase == .active)") {
            guard startupAuthenticationResolved, !offlineAccountRecoveryNeeded,
                  scenePhase == .active, !appSession.previewModeEnabled,
                  let owner = signedInUserID else { return }
            // Validate the cached session once per activation. Device registration
            // is independent and must not delay the profile and access refresh.
            async let registration: Void = registerForegroundSession(owner: owner)
            if let bootstrap = try? await accountService.restoreCurrentUser(),
               !Task.isCancelled, scenePhase == .active, !offlineAccountRecoveryNeeded,
               signedInUserID == owner, bootstrap.profile.id == owner,
               accountService.currentUserID == owner {
                appSession.applyBackendBootstrap(bootstrap)
            }
            await registration
        }
        .task(id: "\(signedInUserID?.uuidString ?? "none")-\(startupAuthenticationResolved)-\(scenePhase == .active)") {
            // First authenticated, foreground app opening after the free
            // trial. Server atomically records the one-time presentation.
            guard appSession.signedIn,
                  appSession.onboardingCompleted,
                  startupAuthenticationResolved,
                  scenePhase == .active,
                  !appSession.previewModeEnabled,
                  !appSession.hasPaidAccess,
                  signedInUserID != nil,
                  postTrialOfferWindow == nil
            else { return }

            if let window = await ATHLTHPostTrialOfferClient.presentOnce(),
               !Task.isCancelled,
               scenePhase == .active,
               appSession.signedIn,
               !appSession.hasPaidAccess {
                postTrialOfferWindow = window
            }
        }
        .sheet(item: $postTrialOfferWindow) { window in
            ATHLTHPostTrialOfferSheet(window: window)
        }
        .task(id: "club-reminders-\(signedInUserID?.uuidString ?? "none")-\(scenePhase == .active)") {
            guard signedInUserID != nil, scenePhase == .active, !appSession.previewModeEnabled else { return }
            await communityGroups.refreshEnabledClubReminders()
        }
        .onChange(of: signedInUserID) { oldOwner, newOwner in
            if let oldOwner, oldOwner != newOwner {
                Task { await ATHLTHClubReminders.cancel(owner: oldOwner) }
            }
            incomingProfileLink = nil
            incomingClubLink = nil
            incomingTrainingLink = nil
            profileLinkViewer = nil
            lastFullLifecycleRefreshAt = nil
            if newOwner == nil {
                recoveryAttemptID = nil
                offlineAccountRecoveryNeeded = false
            }
            // Do not show a previously signed-in account's one-shot offer
            // after logout or account switching.
            postTrialOfferWindow = nil
        }
        .onOpenURL { url in
            if let link = ATHLTHTrainTogetherLink.parse(url) {
                guard let owner = signedInUserID, accountService.currentUserID == owner else { return }
                profileLinkViewer = owner
                incomingTrainingLink = link
                return
            }
            if let link = ATHLTHClubLink.parse(url) {
                guard let owner = signedInUserID, accountService.currentUserID == owner else { return }
                profileLinkViewer = owner
                incomingClubLink = link
                return
            }
            if let link = ATHLTHProfileLink.parse(url) {
                guard let owner = signedInUserID, accountService.currentUserID == owner else { return }
                profileLinkViewer = owner
                incomingProfileLink = link
                return
            }
            if spotifyPlayback.handleOpenURL(url) {
                return
            }

            Task {
                do {
                    if let bootstrap = try await accountService.handleAuthCallback(url) {
                        appSession.applyBackendBootstrap(bootstrap, method: .email)
                    }
                } catch {
                    authCallbackError = error.localizedDescription
                }
            }
        }
        .sheet(item: $incomingTrainingLink) { link in
            if let owner = signedInUserID, owner == profileLinkViewer {
                NavigationStack {
                    TrainTogetherLinkedWorkoutView(postID: link.id)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) {
                                    incomingTrainingLink = nil
                                }
                            }
                        }
                }
            }
        }
        .sheet(item: $incomingClubLink) { link in
            if let owner = signedInUserID, owner == profileLinkViewer {
                NavigationStack {
                    CommunityGroupNotificationDestination(groupID: link.id, initialTab: .overview)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) {
                                    incomingClubLink = nil
                                }
                            }
                        }
                }
            }
        }
        .sheet(item: $incomingProfileLink) { link in
            if let owner = signedInUserID, owner == profileLinkViewer {
                NavigationStack {
                    Group {
                        if owner == link.id { ATHLTHProfileView() }
                        else { FriendProfileView(userID: link.id) }
                    }
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(ATHLTHLocalization.choose(english: "Close", norwegian: "Lukk")) {
                                incomingProfileLink = nil
                            }
                            .tint(.white)
                        }
                    }
                }
            }
        }
        .sheet(
            item:
                pushNavigationTargetBinding
        ) { target in
            NavigationStack {
                CommunityEventDetailView(
                    eventID:
                        target
                            .communityEventID
                )
            }
            .task {
                await communityEvents
                    .refresh(force: true)

                if let backendEventID =
                        target
                            .backendEventID {
                    await social
                        .markBackendInboxRead(
                            backendEventID
                        )
                }
            }
        }
        .onChange(of: spotifyPlayback.connectionState) { _, _ in
            if settings.spotifyConnected != spotifyPlayback.isConnected {
                settings.spotifyConnected = spotifyPlayback.isConnected
            }
        }
        .sheet(isPresented: $showingNotificationPermissionPrimer) {
            ATHLTHNotificationPermissionPrimerView(
                onAllow: {
                    notificationPermissionPrimerShown = true
                    showingNotificationPermissionPrimer = false

                    Task {
                        _ = await notifications
                            .requestSystemNotificationPermissionIfNeeded()
                        await APNsPushManager.shared
                            .repairRegistrationIfAuthorized()
                        await syncPushPreferences()
                    }
                },
                onNotNow: {
                    notificationPermissionPrimerShown = true
                    showingNotificationPermissionPrimer = false
                }
            )
        }
        .sheet(item: $pendingWorkoutReview, onDismiss: {
            // The review cannot be swiped away: dismissal follows the
            // confirmed private-save or share operation.
            clearPersistedPendingWorkoutReview()
        }) { workout in
            PostWorkoutReviewView(
                workout: workout,
                wasAutoPublished: false,
                initialVisibilityOverride:
                    pendingWorkoutReviewVisibilityOverride,
                requiresDecision: true
            )
            .onAppear {
                if let timing = reviewPresentationTiming, timing.id == workout.id {
                    ATHLTHPerformance.recordDuration("WorkoutReviewPresentation", since: timing.started)
                    if appSession.signedIn,
                       phoneWorkout.recordingAccountID == appSession.profile.userID,
                       let ready = phoneWorkout.reviewReadyWorkout,
                       let finish = phoneWorkout.reviewReadyFinishTiming,
                       finish.id == ready.id,
                       SocialPublishableWorkout(phoneWorkout: ready).id == workout.id {
                        ATHLTHPerformance.recordDuration("PhoneFinishToReviewAppearance", since: finish.started)
                    }
                    reviewPresentationTiming = nil
                }
            }
        }
        .sheet(
            item: Binding(
                get: {
                    pendingWorkoutReview == nil
                        ? trophies.pendingReveal
                        : nil
                },
                set: { value in
                    if value == nil {
                        trophies.dismissCurrentReveal()
                    }
                }
            )
        ) { unlock in
            TrophyUnlockRevealView(unlock: unlock)
                .environmentObject(trophies)
        }
        .sheet(
            isPresented: Binding(
                get: { accountService.passwordRecoveryPending },
                set: { presented in
                    if !presented {
                        accountService.cancelPasswordRecovery()
                    }
                }
            )
        ) {
            PasswordUpdateView { bootstrap in
                appSession.applyBackendBootstrap(bootstrap, method: .email)
            }
            .environmentObject(accountService)
        }
        .alert(
            "Authentication Error",
            isPresented: Binding(
                get: { authCallbackError != nil },
                set: { presented in
                    if !presented {
                        authCallbackError = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {
                authCallbackError = nil
            }
        } message: {
            Text(authCallbackError ?? "Authentication could not be completed.")
        })
    }


    private func syncCalendarIfAllowed() async {
        let owner = appSession.profile.userID
        func mayUpdate() -> Bool {
            appSession.signedIn && !appSession.previewModeEnabled &&
                appSession.profile.userID == owner &&
                appSession.subscriptionAccess.hasPaidAccess &&
                // Unreadable local plans are not the same as no plans.
                appSession.localPlansAreReadable
        }
        guard mayUpdate() else {
            calendarSync.stopProgress()
            return
        }
        guard calendarSync.beginUpdate() else { return }

        async let tournaments = tournamentCalendar.refresh(for: owner, force: true)
        async let eventRefresh: Void = communityEvents.refresh()
        async let groupCalendarRefresh: Void = communityGroups.refreshCalendarContent()
        async let clubChallengeRefresh: Void = communityGroups.refreshCalendarChallenges()
        let (tournamentsLoaded, _, _, _) = await (
            tournaments, eventRefresh, groupCalendarRefresh, clubChallengeRefresh
        )

        // Signing out while this was loading empties the plans. An update then
        // would look as if every workout had been deleted.
        if mayUpdate() {
            _ = appSession.reconcileExpiredPlannedWorkouts(
                healthWorkouts: health.workouts,
                strengthHistory: strengthWorkout.workoutHistory
            )
            calendarSync.update(calendarSnapshot(owner: owner, tournamentsLoaded: tournamentsLoaded))
        }
        if calendarSync.endUpdate() { await syncCalendarIfAllowed() }
    }

    private func calendarSnapshot(owner: UUID, tournamentsLoaded: Bool) -> AppleCalendarSnapshot {
        var snapshot = AppleCalendarSnapshot(ownerID: owner)
        snapshot.plans = ([appSession.activePlan].compactMap { $0 }) + appSession.scheduledPlans.filter {
            !appSession.isTrainingPlanPaused($0.id) && !appSession.isTrainingPlanDeactivated($0.id)
        }
        snapshot.standaloneSessions = appSession.standalonePlannedSessions
        snapshot.workoutStatuses = appSession.calendarWorkoutStatuses(
            healthWorkouts: health.workouts,
            strengthHistory: strengthWorkout.workoutHistory
        )
        snapshot.communityEvents = communityEvents.events
        snapshot.groupEvents = communityGroups.calendarEvents
        snapshot.groupEventRSVPs = communityGroups.calendarEventRSVPs
        snapshot.clubChallenges = communityGroups.calendarClubChallenges
        snapshot.clubChallengeParticipations = communityGroups.calendarChallengeParticipations
        snapshot.challenges = challengeStore.challenges
        snapshot.tournamentExercises = tournamentCalendar.items
        snapshot.socialSessions = social.workoutSessions
        snapshot.socialParticipants = social.workoutParticipants
        snapshot.defaultStartMinuteOfDay = settings.plannedWorkoutStartMinuteOfDay

        if appSession.accountPlansLoaded { snapshot.loaded.insert(.plans) }
        if communityEvents.loadedOwner == owner { snapshot.loaded.insert(.communityEvents) }
        if communityGroups.calendarEventsOwner == owner { snapshot.loaded.insert(.clubEvents) }
        if communityGroups.calendarChallengesOwner == owner { snapshot.loaded.insert(.clubChallenges) }
        if challengeStore.remoteOwner == owner { snapshot.loaded.insert(.challenges) }
        if tournamentsLoaded { snapshot.loaded.insert(.tournaments) }
        return snapshot
    }


    private func syncAppleHealthProfileDetailsIfNeeded() {
        guard appSession.signedIn, !appSession.previewModeEnabled,
              settings.appleHealthIntegrationEnabled, health.hasRequestedAuthorization,
              let source = appSession.onboardingProfile?.personalDetailsSource,
              source == .appleHealth || source == .mixed,
              health.personalDetails.hasAnyValue
        else {
            return
        }

        appSession.mergePersonalDetailsFromAppleHealth(
            health.personalDetails
        )
    }

    @MainActor
    private func resolveStartupAuthentication() async {
        // The first frame and all on-device workouts must not depend on
        // server reachability. A prior successful sign-in is restored from
        // the account-scoped local cache; reinstall without that marker
        // still requires interactive authentication.
        guard appSession.signedIn else {
            startupAuthenticationResolved = true
            return
        }

        recoveryAttemptID = nil
        let keychainUserID = accountService.currentUserID
        let ready = appSession.restoreOfflineAccount(
            persistedAuthUserID: keychainUserID
        )
        // Older installs can have a local sign-in marker without a verified
        // profile cache. Show a recoverable prompt rather than loading
        // account-scoped content under a random ID.
        guard ready else {
            offlineAccountRecoveryNeeded = appSession.signedIn
            startupAuthenticationResolved = true
            if appSession.signedIn {
                let attempt = UUID()
                recoveryAttemptID = attempt
                let localOwner = signedInUserID
                Task { @MainActor in
                    do {
                        guard let bootstrap = try await accountService.restoreCurrentUser(),
                              !Task.isCancelled, recoveryAttemptID == attempt,
                              offlineAccountRecoveryNeeded, signedInUserID == localOwner,
                              accountService.currentUserID == bootstrap.profile.id,
                              keychainUserID == nil || keychainUserID == bootstrap.profile.id
                        else { return }
                        recoveryAttemptID = nil
                        appSession.applyBackendBootstrap(bootstrap)
                        offlineAccountRecoveryNeeded = false
                    } catch {
                        // Offline: remain on explicit retry/sign-in recovery.
                    }
                }
            }
            return
        }

        offlineAccountRecoveryNeeded = false
        startupAuthenticationResolved = true
        // The foreground task owns online reconciliation. Starting
        // another fetch here races it and can apply an older profile last.
    }

    private func runFailsafeBackupLoop(
        userID: UUID
    ) async {
        while !Task.isCancelled {
            try? await Task.sleep(
                for: .seconds(1_800)
            )

            guard !Task.isCancelled else {
                return
            }
            guard appSession.signedIn else {
                return
            }
            guard appSession.profile.userID ==
                    userID
            else {
                return
            }

            await trainingBackups
                .performFailsafeBackup(
                    userID: userID
                )
        }
    }

    @MainActor
    private func refreshForegroundHealthAutomatically() async {
        guard startupAuthenticationResolved, appSession.signedIn,
              !appSession.previewModeEnabled, scenePhase == .active,
              settings.appleHealthIntegrationEnabled else { return }
        let owner = appSession.profile.userID
        func mayRead() -> Bool {
            !Task.isCancelled && scenePhase == .active && !offlineAccountRecoveryNeeded &&
            appSession.signedIn && appSession.profile.userID == owner &&
            settings.appleHealthIntegrationEnabled &&
            !workoutMirroring.hasActiveMirroredWorkout &&
            !ATHLTHWatchWorkoutRuntime.isMirroredWorkoutActive
        }
        // Independent from network initialization. No permission prompt, and
        // no heavy HealthKit reads while Watch mirroring is active.
        await allowWatchMirroringToAttachIfNeeded()
        guard mayRead(), await health.restoreAuthorizationStateFromSystem(), mayRead() else { return }
        if health.needsHealthRefreshRecovery {
            do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
            guard mayRead() else { return }
            _ = health.resumeDeferredHealthWorkAfterStableLaunch()
        }
        if mayRead(), !health.shouldDeferAutomaticHealthWork, health.backgroundDeliveryStatus == .notChecked {
            Task { @MainActor in
                await health.configureBackgroundSync(allowed: settings.backgroundHealthSyncEnabled)
            }
        }
        // Repeated interrupted full reads retain the existing crash-loop
        // guard. A later clean launch automatically resumes normal reads.
        for delay in [0, 4, 15] {
            if delay > 0 {
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            }
            guard mayRead(), !health.shouldDeferAutomaticHealthWork else { return }
            guard UIApplication.shared.isProtectedDataAvailable else { continue }
            if delay == 0 || !health.hasTrainingHealthData || health.hasPendingHealthRead ||
                !health.hasCompletedHealthReadThisLaunch {
                await health.refreshIfStale(maxAge: delay == 0 ? 90 : 0)
            }
            guard mayRead() else { return }
            if health.hasCompletedHealthReadThisLaunch && health.hasTrainingHealthData && !health.hasPendingHealthRead {
                break
            }
        }
    }

    @MainActor
    private func resumeForegroundRefreshIfNeeded()
        async {
        guard let owner = signedInUserID, startupAuthenticationResolved,
              !offlineAccountRecoveryNeeded, scenePhase == .active,
              !appSession.previewModeEnabled else { return }
        func stillActive() -> Bool {
            !Task.isCancelled && signedInUserID == owner && scenePhase == .active
        }
        let now = Date()

        // A warm foreground can be the first unlocked opportunity after
        // HealthKit background reads were deferred. Do not let unrelated
        // social/calendar throttling suppress recovery of an empty snapshot.
        if let lastFullLifecycleRefreshAt,
           now.timeIntervalSince(lastFullLifecycleRefreshAt) < minimumLifecycleRefreshInterval {
            if settings.appleHealthIntegrationEnabled, health.hasRequestedAuthorization,
               !health.shouldDeferAutomaticHealthWork,
               !workoutMirroring.hasActiveMirroredWorkout,
               !ATHLTHWatchWorkoutRuntime.isMirroredWorkoutActive,
               !health.hasCompletedHealthReadThisLaunch || health.hasPendingHealthRead {
                await health.refreshIfStale(maxAge: 0)
            }
            return
        }

        lastFullLifecycleRefreshAt = now

        if appSession.signedIn {
            // Network services must not hold up local HealthKit refresh.
            Task { @MainActor in
                guard stillActive() else { return }
                async let socialHome: Void = refreshSocialHomeCore()
                async let messages: Void = messaging.refresh()
                async let calendarRefresh: Void = syncCalendarIfAllowed()
                _ = await (socialHome, messages, calendarRefresh)
                guard stillActive() else { return }
                await appSession.refreshRemoteSharedWorkoutUpdates()
            }
        }

        guard settings.appleHealthIntegrationEnabled, health.hasRequestedAuthorization,
              !health.shouldDeferAutomaticHealthWork,
              !workoutMirroring.hasActiveMirroredWorkout,
              !ATHLTHWatchWorkoutRuntime
                .isMirroredWorkoutActive
        else {
            return
        }

        await health.refreshIfStale(
            maxAge:
                minimumLifecycleRefreshInterval
        )
        guard stillActive() else { return }
        await officialWeeklyChallenges
            .syncCompletionState(
                workouts: health.workouts
            )
        guard stillActive() else { return }
        syncAppleHealthProfileDetailsIfNeeded()
        await goals.refreshAutomaticMilestones(
            health: health,
            strength: strengthWorkout
        )
        guard stillActive() else { return }
        notifications.syncGoalEvents(
            from: goals.goals
        )
        challengeStore.refreshStatuses()
        notifications.syncChallengeEvents(
            from:
                challengeStore.challenges,
            currentUserID:
                appSession.profile.userID
        )
        await refreshTrophiesAndNotifications()
        guard stillActive() else { return }
        await syncSocialOwnedData()
    }

    @MainActor
    private func allowWatchMirroringToAttachIfNeeded()
        async {
        switch watchConnection.state {
        case .unsupported,
             .notPaired,
             .appNotInstalled:
            return

        case .checking,
             .ready:
            // HealthKit can deliver workoutSessionMirroringStartHandler just
            // after the iPhone scene becomes active. Waiting here affects
            // background Health reads only; it does not block the first UI
            // frame or Watch controls.
            try? await Task.sleep(
                for: .milliseconds(550)
            )
        }
    }

    @MainActor
    private func refreshHealthAfterWatchCompletion()
        async {
        // The Watch result can beat HealthKit's mirrored-session "ended"
        // callback. Avoid launching the heavy Health query set until mirroring
        // has settled, especially the activity-summary query that caused the
        // historical app-open crash during Watch workouts.
        for _ in 0..<30 {
            if !workoutMirroring
                    .hasActiveMirroredWorkout &&
                !ATHLTHWatchWorkoutRuntime
                    .isMirroredWorkoutActive {
                await health.refreshAll()
                return
            }

            try? await Task.sleep(
                for: .milliseconds(100)
            )
        }

        // Do not force Health queries through an active/stale mirror flag.
        // The next scene activation/background delivery will retry safely.
    }

    @MainActor
    private func handleWatchWorkoutCompletion(
        _ result: WatchWorkoutResult
    ) {
        guard appSession.signedIn,
              ATHLTHWatchWorkoutOwnershipPolicy.canApply(
                resultOwnerID: result.accountOwnerID,
                signedInUserID: appSession.profile.userID
              ) else { return }

        let resultOwnerID = appSession.profile.userID
        let sharedCompletionSessionID = social.recordingWorkoutSessionID ?? social.currentJoinedWorkoutSessionID
        guard ATHLTHWatchStrengthResultIdentityPolicy.canReconcile(
            result: result,
            activeStrength: strengthWorkout.activeWorkout,
            savedStrength: strengthWorkout.workoutHistory,
            strengthAccountReady: strengthWorkout.isLoaded(for: resultOwnerID),
            recordingSlotAvailable:
                ATHLTHWorkoutRecordingArbiter.mayBootstrapWatchStrength(
                    snapshot: result.strengthSnapshot
                )
        ) else {
            // This result is still in Watch's durable completion queue. A
            // different workout must finish before this one can be imported.
            // Never consume it or publish a generic duplicate.
            return
        }
        // Do not mark a planned workout complete until the corresponding
        // Watch result can actually be committed to strength history or
        // accepted by the generic completion pipeline.
        // A completed Watch result is authoritative evidence that the matching
        // mirrored workout has ended, even if HealthKit's mirror callback is
        // a fraction of a second late.
        workoutMirroring
            .reconcileCompletedWatchWorkout(
                result
            )

        // A standalone Watch can complete an entire strength session without
        // iPhone or internet. Recreate the local ATHLTH strength log from the
        // embedded prescription and replay the durable Watch action journal
        // before the ordinary completion path attaches HealthKit metrics.
        if result.kind == .strength,
           let snapshot =
                result.strengthSnapshot {
            let alreadyCompleted =
                strengthWorkout
                    .completedWorkout?
                    .id ==
                snapshot.workoutID

            if strengthWorkout.activeWorkout == nil,
               !alreadyCompleted {
                strengthWorkout
                    .startFromWatchSnapshot(
                        snapshot,
                        watchSessionID:
                            result.id
                    )
            }

            if strengthWorkout.activeWorkout?
                    .id ==
                snapshot.workoutID {
                strengthWorkout
                    .replayOfflineWatchCommands(
                        result
                            .strengthCommands ??
                        []
                    )
            }
        }

        // The Watch result UUID is generated at completion, so it is NOT
        // the session ID used by the iPhone strength log. Prefer the stable
        // snapshot.workoutID. Never end an unrelated Apple Watch workout
        // merely because another Watch result arrived afterward.
        let matchingActiveStrength =
            strengthWorkout.activeWorkout.map {
                ATHLTHWatchStrengthResultIdentityPolicy.matches(
                    result: result, workout: $0
                )
            } == true

        let matchingSavedStrength = strengthWorkout.workoutHistory.first {
            $0.endedAt != nil &&
            ATHLTHWatchStrengthResultIdentityPolicy.matches(
                result: result, workout: $0
            )
        }

        if matchingActiveStrength || matchingSavedStrength != nil {
            // Left running on Apple Watch after it was ended here: the saved
            // workout keeps its own time, and is only linked to Apple Health.
            let ranOn = !matchingActiveStrength && ATHLTHWatchLateFinishPolicy.ranOn(
                resultEnd: result.endedAt, savedEnd: matchingSavedStrength?.endedAt)
            let metrics = LinkedHealthWorkoutMetrics(
                healthKitWorkoutUUID: result.healthKitWorkoutUUID,
                duration: ranOn ? nil : result.duration,
                activeCalories: ranOn ? nil : result.activeCalories,
                averageHeartRate: ranOn ? nil : result.averageHeartRate,
                maxHeartRate: ranOn ? nil : result.maxHeartRate
            )
            var plannedResult = result
            if ranOn, let savedEnd = matchingSavedStrength?.endedAt { plannedResult.endedAt = savedEnd }

            if matchingActiveStrength {
                // Watch's actual end date (not delayed iPhone delivery) is
                // authoritative. If durable saving fails, leave the result
                // queued for retry and do not publish generic duplicates.
                guard strengthWorkout.finish(
                    healthKitWorkoutUUID: metrics.healthKitWorkoutUUID,
                    duration: metrics.duration,
                    activeCalories: metrics.activeCalories,
                    averageHeartRate: metrics.averageHeartRate,
                    maxHeartRate: metrics.maxHeartRate,
                    completedAt: result.endedAt
                ) else { return }
                appSession.endTrainingStatus()
            } else if let saved = matchingSavedStrength {
                // A later Watch result must never attach HealthKit metrics
                // to whichever newer session is active on the phone.
                guard strengthWorkout.attachFinishedWatchMetrics(
                    metrics, workoutID: saved.id, ownerID: resultOwnerID
                ) else { return }
            }

            // Only durable, correctly matched strength completion updates
            // the planned session's actual end time.
            appSession.recordPlannedWatchWorkoutFinished(plannedResult)
            // The strength completion path owns downstream review and
            // progress. The exact matching result is now durable and safe
            // to acknowledge without adding a second training session.
            watchConnection.consumeCompletedWorkout(result.id)
            return
        }

        // Snapshot-bearing strength results must never go through this
        // generic pipeline, even when an older unrelated session is active.
        // They remain in the Watch queue for a matching strength restore.
        if result.kind == .strength, result.strengthSnapshot != nil {
            return
        }

        // Workouts started directly on Watch, or Watch workouts that are not
        // backed by an ATHLTH strength log, use the generic Watch pipeline.
        appSession.recordPlannedWatchWorkoutFinished(result)
        let publishable =
            SocialPublishableWorkout(
                watchResult: result
            )
        var completionSourceIDs:
            Set<UUID> = [result.id]

        if let healthKitWorkoutUUID =
                result.healthKitWorkoutUUID {
            completionSourceIDs.insert(
                healthKitWorkoutUUID
            )
        }

        workoutCompletion.begin(
            workout: publishable,
            sourceIDs: completionSourceIDs,
            goals: goals,
            challenges: challengeStore,
            officialWeekly:
                officialWeeklyChallenges,
            healthWorkouts: health.workouts,
            gear: gear,
            trophies: trophies
        )
        gear.checkpointPreparedGearUsage(for: publishable, owner: resultOwnerID)

        notifications
            .recordWatchWorkout(result)

        Task { @MainActor in
            guard appSession.signedIn,
                  appSession.profile.userID == resultOwnerID else { return }
            await handleCompletedWorkoutReview(
                publishable
            )
            // Finish the synchronized race before slower HealthKit and
            // integration work can delay the opponent's result.
            if result.kind == .running {
                await realtimeSocial.finishCurrentLiveGhostRace(
                    elapsedSeconds: result.duration,
                    completedRouteID: result.routeComparisonID
                )
            }

            guard appSession.signedIn,
                  appSession.profile.userID == resultOwnerID else { return }

            let routeLocations:
                [CLLocation]
            if let workoutID =
                    result
                        .healthKitWorkoutUUID {
                routeLocations =
                    await health
                        .workoutRoute(
                            for:
                                workoutID
                        )
            } else {
                routeLocations = []
            }

            guard appSession.signedIn,
                  appSession.profile.userID == resultOwnerID else { return }

            await homeAssistant.sendCompletedWorkout(
                name: publishable.title,
                type: publishable.activity.rawValue,
                startedAt: publishable.startDate,
                endedAt: publishable.endDate,
                duration: publishable.duration,
                distanceMeters: publishable.distanceMeters,
                activeEnergyKilocalories:
                    publishable
                        .activeEnergyKilocalories,
                averageHeartRateBPM:
                    result.averageHeartRate,
                maxHeartRateBPM:
                    result.maxHeartRate,
                routeMatchPercent:
                    result.routeMatchPercent,
                routeLocations:
                    routeLocations,
                device: "Apple Watch"
            )

            guard appSession.signedIn,
                  appSession.profile.userID == resultOwnerID else { return }

            await refreshHealthAfterWatchCompletion()

            guard appSession.signedIn,
                  appSession.profile.userID == resultOwnerID else { return }

            await officialWeeklyChallenges
                .syncCompletionState(
                    workouts: health.workouts
                )
            guard appSession.signedIn,
                  appSession.profile.userID == resultOwnerID else { return }

            syncAppleHealthProfileDetailsIfNeeded()

            await goals
                .refreshAutomaticMilestones(
                    health: health,
                    strength:
                        strengthWorkout
                )
            guard appSession.signedIn,
                  appSession.profile.userID == resultOwnerID else { return }

            notifications.syncGoalEvents(
                from: goals.goals
            )

            await challengeStore
                .ingestWatchWorkout(
                    result,
                    health: health,
                    userID:
                        appSession.profile
                            .userID,
                    displayName:
                        appSession.profile
                            .displayName,
                    maximumHeartRateBPM:
                        appSession
                            .onboardingProfile?
                            .maximumHeartRateBPM
                )

            guard appSession.signedIn,
                  appSession.profile.userID == resultOwnerID else { return }

            await social.finishActiveWorkout(
                sourceWorkoutID:
                    result
                        .healthKitWorkoutUUID ??
                    result.id,
                endedAt: result.endedAt,
                completedWorkout: publishable,
                capturedSessionID: sharedCompletionSessionID,
                capturedOwnerID: resultOwnerID
            )

            guard appSession.signedIn,
                  appSession.profile.userID == resultOwnerID else { return }

            await pets.savePreparedPetUsage(for: publishable)
            await communityGroups
                .recordCompletedWorkout(
                    publishable
                )
            guard appSession.signedIn,
                  appSession.profile.userID == resultOwnerID else { return }

            notifications
                .syncGearUsageAlerts(
                    from: gear
                )

            finalizeWorkoutCompletionImpact(
                workout: publishable,
                sourceIDs:
                    completionSourceIDs
            )

            guard appSession.signedIn,
                  appSession.profile.userID == resultOwnerID else { return }

            await refreshTrophiesAndNotifications()

            finalizeWorkoutCompletionImpact(
                workout: publishable,
                sourceIDs:
                    completionSourceIDs
            )

            await social.syncChallenges(
                challengeStore
            )
            await syncSocialOwnedData()
            guard appSession.signedIn,
                  appSession.profile.userID == resultOwnerID else { return }
            watchConnection
                .consumeCompletedWorkout(result.id)
        }
    }

    @MainActor
    private func capturePhoneWorkoutCompletionBaseline(
        _ workout: PhoneWorkout
    ) {
        guard appSession.signedIn else {
            return
        }

        let publishable =
            SocialPublishableWorkout(
                phoneWorkout: workout
            )

        workoutCompletion.begin(
            workout: publishable,
            baselineKey: workout.id,
            sourceIDs: [workout.id],
            goals: goals,
            challenges: challengeStore,
            officialWeekly:
                officialWeeklyChallenges,
            healthWorkouts: health.workouts,
            gear: gear,
            trophies: trophies
        )
    }

    @MainActor
    private func handlePhoneWorkoutCompletion(
        _ workout: PhoneWorkout
    ) {
        guard let endedAt = workout.end,
              appSession.signedIn
        else {
            return
        }
        let completionOwnerID = appSession.profile.userID
        let sharedCompletionSessionID = social.recordingWorkoutSessionID ?? social.currentJoinedWorkoutSessionID

        if let plannedSessionID = workout.plannedSessionID {
            _ = appSession.recordPlannedWorkoutFinished(
                workoutID: plannedSessionID,
                recordedStart: workout.start,
                endedAt: endedAt
            )
        }

        let publishable =
            SocialPublishableWorkout(
                phoneWorkout: workout
            )
        var completionSourceIDs: Set<UUID> = [
            workout.id
        ]
        if let healthID = workout.healthID {
            completionSourceIDs.insert(
                healthID
            )
        }

        workoutCompletion.begin(
            workout: publishable,
            baselineKey: workout.id,
            sourceIDs: completionSourceIDs,
            goals: goals,
            challenges: challengeStore,
            officialWeekly:
                officialWeeklyChallenges,
            healthWorkouts: health.workouts,
            gear: gear,
            trophies: trophies
        )
        gear.checkpointPreparedGearUsage(for: publishable, owner: completionOwnerID)

        Task {
            await handleCompletedWorkoutReview(
                publishable
            )
            // A completed run settles Live Ghost before other async
            // post-workout integrations, on both iPhone and Watch.
            if !workout.walking {
                await realtimeSocial.finishCurrentLiveGhostRace(
                    elapsedSeconds: publishable.duration,
                    completedRouteID: workout.plannedComparisonRouteID
                )
            }

            await homeAssistant.sendCompletedWorkout(
                name: publishable.title,
                type: publishable.activity.rawValue,
                startedAt: publishable.startDate,
                endedAt: publishable.endDate,
                duration: publishable.duration,
                distanceMeters: publishable.distanceMeters,
                activeEnergyKilocalories:
                    publishable
                        .activeEnergyKilocalories,
                routeMatchPercent:
                    workout
                        .finalRouteMatchPercent,
                routeLocations:
                    workout.points.map(
                        \.location
                    )
            )

            await officialWeeklyChallenges
                .syncCompletionState(
                    workouts: health.workouts
                )

            await goals.refreshAutomaticMilestones(
                health: health,
                strength: strengthWorkout
            )
            notifications.syncGoalEvents(
                from: goals.goals
            )

            let challengeResult =
                WatchWorkoutResult(
                    id: workout.id,
                    kind:
                        workout.walking
                            ? .walking
                            : .running,
                    healthKitWorkoutUUID:
                        workout.healthID,
                    startedAt: workout.start,
                    endedAt: endedAt,
                    duration:
                        publishable.duration,
                    activeCalories: 0,
                    distanceMeters:
                        workout.distanceMeters,
                    averageHeartRate: nil,
                    maxHeartRate: nil,
                    routePointCount:
                        workout.points.count
                )

            await challengeStore
                .ingestWatchWorkout(
                    challengeResult,
                    health: health,
                    userID:
                        appSession.profile.userID,
                    displayName:
                        appSession.profile.displayName,
                    maximumHeartRateBPM:
                        appSession
                            .onboardingProfile?
                            .maximumHeartRateBPM
                )

            await social.finishActiveWorkout(
                sourceWorkoutID:
                    workout.healthID ??
                    workout.id,
                endedAt: endedAt,
                completedWorkout: publishable,
                capturedSessionID: sharedCompletionSessionID,
                capturedOwnerID: completionOwnerID
            )

            await pets.savePreparedPetUsage(for: publishable)
            await communityGroups
                .recordCompletedWorkout(
                    publishable
                )
            notifications.syncGearUsageAlerts(
                from: gear
            )

            finalizeWorkoutCompletionImpact(
                workout: publishable,
                baselineKey: workout.id,
                sourceIDs: completionSourceIDs
            )

            await social.syncChallenges(
                challengeStore
            )
            await refreshTrophiesAndNotifications()

            finalizeWorkoutCompletionImpact(
                workout: publishable,
                baselineKey: workout.id,
                sourceIDs: completionSourceIDs
            )

            await syncSocialOwnedData()
        }
    }

    @MainActor
    private func handleStrengthWorkoutCompletion(
        _ workout: StrengthWorkoutLog
    ) {
        guard appSession.signedIn,
              strengthWorkout.isLoaded(for: appSession.profile.userID),
              workout.isFinished else { return }
        let completionOwnerID = appSession.profile.userID
        let sharedCompletionSessionID = social.recordingWorkoutSessionID ?? social.currentJoinedWorkoutSessionID

        if let plannedSessionID = workout.plannedSessionID,
           let endedAt = workout.endedAt, workout.isFinished {
            _ = appSession.recordPlannedWorkoutFinished(
                workoutID: plannedSessionID,
                recordedStart: workout.startedAt,
                endedAt: endedAt
            )
        }
        let publishable =
            SocialPublishableWorkout(
                strengthWorkout: workout
            )
        var completionSourceIDs: Set<UUID> = [
            workout.id
        ]

        if let healthKitWorkoutUUID =
                workout.healthMetrics
                    .healthKitWorkoutUUID {
            completionSourceIDs.insert(
                healthKitWorkoutUUID
            )
        }

        workoutCompletion.begin(
            workout: publishable,
            sourceIDs: completionSourceIDs,
            goals: goals,
            challenges: challengeStore,
            officialWeekly:
                officialWeeklyChallenges,
            healthWorkouts: health.workouts,
            gear: gear,
            trophies: trophies
        )
        gear.checkpointPreparedGearUsage(for: publishable, owner: completionOwnerID)

        appSession.applyStrengthProgression(
            from: workout
        )
        notifications.recordStrengthWorkout(
            workout
        )
        challengeStore.ingestStrengthWorkout(
            workout,
            userID: appSession.profile.userID,
            displayName:
                appSession.profile.displayName
        )

        Task { @MainActor in
            guard appSession.signedIn,
                  appSession.profile.userID == completionOwnerID else {
                return
            }
            await handleCompletedWorkoutReview(
                publishable
            )
            await homeAssistant.sendCompletedWorkout(
                name: publishable.title,
                type: publishable.activity.rawValue,
                startedAt: publishable.startDate,
                endedAt: publishable.endDate,
                duration: publishable.duration,
                distanceMeters: publishable.distanceMeters,
                activeEnergyKilocalories:
                    publishable
                        .activeEnergyKilocalories,
                averageHeartRateBPM:
                    workout
                        .healthMetrics
                        .averageHeartRate,
                maxHeartRateBPM:
                    workout
                        .healthMetrics
                        .maxHeartRate,
                device:
                    workout.captureDevice == .appleWatch
                        ? "Apple Watch"
                        : "iPhone"
            )

            guard appSession.signedIn,
                  appSession.profile.userID == completionOwnerID else {
                return
            }
            if workout.captureDevice == .appleWatch {
                await refreshHealthAfterWatchCompletion()
                guard appSession.signedIn,
                      appSession.profile.userID == completionOwnerID else {
                    return
                }
                await officialWeeklyChallenges
                    .syncCompletionState(
                        workouts:
                            health.workouts
                    )
                syncAppleHealthProfileDetailsIfNeeded()
            } else if ATHLTHDeviceRole.isIPhone,
                      workout.captureDevice == .iPhone,
                      workout.healthMetrics.healthKitWorkoutUUID == nil,
                      let endedAt = workout.endedAt {
                // The canonical completion observer is the ONLY phone
                // writer. The live strength view commits the durable log
                // and dismisses; it never creates a competing HKWorkout.
                // The persisted intervals correct genuine phone recovery
                // downtime without deleting normal between-set rest.
                let uuid = await health.saveManualStrengthWorkout(
                    startDate: workout.startedAt,
                    endDate: endedAt,
                    externalID: workout.id,
                    recoveryPauseIntervals: workout.recoveryPauseIntervals ?? [],
                    sensorOwnerID: completionOwnerID
                )
                guard appSession.signedIn,
                      appSession.profile.userID == completionOwnerID else {
                    return
                }
                if let uuid {
                    _ = strengthWorkout.attachFinishedWorkoutHealthKitUUID(
                        uuid, workoutID: workout.id,
                        ownerID: completionOwnerID
                    )
                    if !health.shouldDeferAutomaticHealthWork {
                        await health.refreshAll()
                    }
                }
            }

            guard appSession.signedIn,
                  appSession.profile.userID == completionOwnerID else {
                return
            }
            await goals.refreshAutomaticMilestones(
                health: health,
                strength: strengthWorkout
            )
            notifications.syncGoalEvents(
                from: goals.goals
            )

            if let endedAt = workout.endedAt {
                await social.finishActiveWorkout(
                    sourceWorkoutID:
                        workout.healthMetrics
                            .healthKitWorkoutUUID ??
                        workout.id,
                    endedAt: endedAt,
                    completedWorkout: publishable,
                    capturedSessionID: sharedCompletionSessionID,
                    capturedOwnerID: completionOwnerID
                )
            }

            await pets.savePreparedPetUsage(for: publishable)
            await communityGroups
                .recordCompletedWorkout(
                    publishable
                )
            notifications.syncGearUsageAlerts(
                from: gear
            )

            finalizeWorkoutCompletionImpact(
                workout: publishable,
                sourceIDs: completionSourceIDs
            )

            await social.syncChallenges(
                challengeStore
            )
            await refreshTrophiesAndNotifications()

            finalizeWorkoutCompletionImpact(
                workout: publishable,
                sourceIDs: completionSourceIDs
            )

            await syncSocialOwnedData()
        }
    }

    @MainActor
    private func finalizeWorkoutCompletionImpact(
        workout: SocialPublishableWorkout,
        baselineKey: UUID? = nil,
        sourceIDs: Set<UUID>
    ) {
        if appSession.signedIn {
            let ownerID = appSession.profile.userID
            let logs = workout.activity == .strength ? strengthWorkout.workoutHistory : []
            Task { @MainActor in
                guard appSession.signedIn, appSession.profile.userID == ownerID else { return }
                await ATHLTHCompetitionAutoReporting.submitCompletedWorkout(workout,
                    sourceIDs: sourceIDs, strengthLogs: logs, userID: ownerID)
            }
        }
        workoutCompletion.finalize(
            workout: workout,
            baselineKey: baselineKey,
            sourceIDs: sourceIDs,
            userID: appSession.profile.userID,
            goals: goals,
            challenges: challengeStore,
            officialWeekly:
                officialWeeklyChallenges,
            healthWorkouts: health.workouts,
            gear: gear,
            trophies: trophies
        )

        emitHomeAssistantImpactEvents(
            for: workout.id
        )

        Task {
            await emitHomeAssistantPersonalRecords(
                for: workout
            )
        }
    }

    private func handleCompletedWorkoutReview(
        _ workout: SocialPublishableWorkout
    ) async {
        guard !queuedWorkoutReviewIDs.contains(workout.id) else {
            return
        }

        if let lastQueuedWorkoutReview,
           lastQueuedWorkoutReview.activity == workout.activity,
           abs(
               lastQueuedWorkoutReview.endDate.timeIntervalSince(workout.endDate)
           ) < 90 {
            return
        }

        queuedWorkoutReviewIDs.insert(workout.id)
        lastQueuedWorkoutReview = workout

        pendingWorkoutReviewVisibilityOverride = FriendFeedSharingPreference.reviewVisibility(
            configured: settings.defaultActivityVisibility,
            profile: social.privacy.flatMap { ProfileVisibility(rawValue: $0.profileVisibility) }
                ?? settings.profileVisibility,
            explicitChoice: FriendFeedSharingPreference.explicitChoice(userID: appSession.profile.userID),
            isNewCompletion: true
        )
        presentPendingWorkoutReview(workout)
    }

    /// A terminated app must not lose the user's post-workout decision.
    /// Only the UUID is stored, account-scoped. Metrics are reloaded from
    /// local journals / HealthKit, not duplicated into the preferences file.
    @MainActor
    private func pendingReviewStorageKey() -> String {
        AccountLocalStorage.key(
            "postWorkoutPendingDecision.v1",
            userID: appSession.profile.userID
        )
    }

    @MainActor
    private func presentPendingWorkoutReview(_ workout: SocialPublishableWorkout) {
        guard appSession.signedIn else { return }
        UserDefaults.standard.set(
            workout.id.uuidString,
            forKey: pendingReviewStorageKey()
        )
        reviewPresentationTiming = (workout.id, ProcessInfo.processInfo.systemUptime)
        pendingWorkoutReview = workout
        ATHLTHPerformance.event("WorkoutReviewRequested")
    }

    @MainActor
    private func clearPersistedPendingWorkoutReview() {
        guard appSession.signedIn else { return }
        UserDefaults.standard.removeObject(forKey: pendingReviewStorageKey())
        pendingWorkoutReviewVisibilityOverride = nil
    }

    @MainActor
    private func restorePendingWorkoutReviewIfNeeded() {
        guard appSession.signedIn, pendingWorkoutReview == nil,
              let idText = UserDefaults.standard.string(forKey: pendingReviewStorageKey()),
              let workoutID = UUID(uuidString: idText)
        else { return }

        if let phone = phoneWorkout.history.first(where: {
            ($0.healthID ?? $0.id) == workoutID
        }) {
            pendingWorkoutReview = SocialPublishableWorkout(phoneWorkout: phone)
        } else if let strength = strengthWorkout.workoutHistory.first(where: {
            $0.id == workoutID && $0.isFinished
        }) {
            pendingWorkoutReview = SocialPublishableWorkout(strengthWorkout: strength)
        } else if let summary = health.workouts.first(where: { $0.id == workoutID }) {
            pendingWorkoutReview = SocialPublishableWorkout(summary: summary)
        }
    }

    private func handleHomeAssistantCommandNotification(
        _ notification: Notification
    ) {
        guard let command =
                notification.object as? HomeAssistantInboundCommand
        else {
            return
        }

        Task { @MainActor in
            await handleHomeAssistantCommand(
                command
            )
        }
    }

    private func handlePhoneWorkoutLiveUpdate(
        _ workout: PhoneWorkout?
    ) {
        guard ATHLTHDeviceRole.isIPhone,
              homeAssistant.isConnected,
              homeAssistant.shareLiveWorkoutDetails,
              workout != nil,
              Date().timeIntervalSince(lastHomeAssistantLiveWorkoutSyncAt) >= homeAssistant.syncMode.liveWorkoutInterval else {
            return
        }

        Task { @MainActor in
            await syncHomeAssistantPhoneWorkoutLiveState(
                workout
            )
        }
    }

    private func handleStrengthWorkoutProgressChanged() {
        guard homeAssistant.isConnected,
              homeAssistant.shareStrengthDetails,
              strengthWorkout.activeWorkout != nil else { return }
        Task { @MainActor in
            await syncHomeAssistantStrengthLiveState(
                strengthWorkout.activeWorkout,
                force: true
            )
        }
    }

    private func handleStrengthWorkoutLiveUpdate(
        _ workout: StrengthWorkoutLog?
    ) {
        guard ATHLTHDeviceRole.isIPhone,
              homeAssistant.shareStrengthDetails,
              workout != nil else {
            return
        }

        Task { @MainActor in
            await syncHomeAssistantStrengthLiveState(
                workout
            )
            await emitNewHomeAssistantStrengthSetEvents(
                workout
            )
        }
    }

    private func handleRemoteNotificationReceived() {
        guard appSession.signedIn else { return }

        Task { @MainActor in
            // The backend already delivered this event through APNs.
            // Pull the authoritative inbox immediately so the Home bell
            // updates while ATHLTH is open, without scheduling a duplicate
            // local system notification for the same event.
            await refreshSocialHomeCore(
                deliverSystemAlertsForImportedInbox: false,
                force: true
            )
        }
    }

    /// A session actually recording on the iPhone or mirrored from Watch
    /// is the sole source of the amber status, never a manually set bio.
    @MainActor
    private func syncActualTrainingPresence(force: Bool = false) async {
        guard ATHLTHDeviceRole.isIPhone, appSession.signedIn,
              social.privacy?.shareTrainingPresence == true else { return }

        let training =
            phoneWorkout.active != nil ||
            strengthWorkout.activeWorkout != nil ||
            workoutMirroring.hasActiveMirroredWorkout ||
            ATHLTHWatchWorkoutRuntime.isMirroredWorkoutActive
        let now = Date()
        if !force, lastTrainingPresenceState == training,
           now.timeIntervalSince(lastTrainingPresenceSyncAt) < 65 {
            return
        }

        let presence = TrainingPresence(
            state: training ? .training : .available,
            workoutTitle: nil,
            startedAt: training ? now : nil,
            visibility: .friends
        )
        await social.syncPresence(presence)
        lastTrainingPresenceState = training
        lastTrainingPresenceSyncAt = now
    }

    private func refreshSocialHomeCore(
        deliverSystemAlertsForImportedInbox: Bool = true,
        force: Bool = false
    ) async {
        guard let owner = signedInUserID, !offlineAccountRecoveryNeeded else { return }
        await social.refreshHomeContext(
            notificationStore: notifications,
            deliverSystemAlertsForImportedInbox:
                deliverSystemAlertsForImportedInbox,
            force: force
        )

        guard !Task.isCancelled, signedInUserID == owner,
              accountService.currentUserID == owner, social.privacy?.userID == owner else { return }
        if let privacy = social.privacy {
            // Writing a published setting saves every setting and redraws
            // every screen that uses them, so only write real changes.
            if let visibility = ProfileVisibility(
                rawValue: privacy.profileVisibility
            ), settings.profileVisibility != visibility {
                settings.profileVisibility = visibility
            }
            if settings.shareTrainingPresence != privacy.shareTrainingPresence {
                settings.shareTrainingPresence = privacy.shareTrainingPresence
            }
        }

        await syncActualTrainingPresence(force: true)
    }

    private func syncSocialOwnedData() async {
        guard let owner = signedInUserID, !offlineAccountRecoveryNeeded,
              let privacy = social.privacy, privacy.userID == owner
        else {
            return
        }

        func stillCurrent() -> Bool {
            !Task.isCancelled && signedInUserID == owner && !offlineAccountRecoveryNeeded &&
                accountService.currentUserID == owner && social.privacy?.userID == owner
        }
        guard stillCurrent() else { return }
        if ATHLTHDeviceRole.isIPhone {
            if privacy.sharesAnyProfilePerformance,
               let stats =
                    try? await health
                        .profilePerformanceStats(),
               stillCurrent(), social.privacy?.sharesAnyProfilePerformance == true {
                await social
                    .syncOwnPerformance(stats)
            }

            if stillCurrent(), social.privacy?.shareRunningPRs == true, privacy.shareRunningPRs,
               let runningRecords =
                    try? await health
                        .personalRecords(),
               stillCurrent(), social.privacy?.shareRunningPRs == true {
                await social
                    .publishRunningPersonalRecords(
                        runningRecords,
                        visibility:
                            settings
                                .defaultActivityVisibility
                    )
            }

            // A record names the weight. It waits while the athlete hides weights.
            if stillCurrent(), settings.showsWeightInFeed,
               social.privacy?.shareStrengthPRs == true, privacy.shareStrengthPRs {
                await social
                    .publishStrengthRepPersonalRecords(
                        strengthWorkout
                            .repPersonalRecords,
                        visibility:
                            settings
                                .defaultActivityVisibility
                    )
            }

            if stillCurrent(), social.privacy?.shareTrophyCabinet == true, privacy.shareTrophyCabinet {
                await social.syncOwnTrophies(
                    trophies.showcaseTrophies
                )

                if stillCurrent(), social.privacy?.shareTrophyCabinet == true,
                   social.privacy?.shareRecentActivity == true, privacy.shareRecentActivity {
                    await social
                        .publishTrophyUnlocks(
                            trophies.unlocks,
                            visibility:
                                settings
                                    .defaultActivityVisibility
                        )
                }
            }
        }

        guard stillCurrent() else { return }
        await social.syncChallenges(challengeStore)
    }

    @MainActor
    private func scheduleNotificationPermissionPrimerIfNeeded() {
        guard !notificationPermissionPrimerShown,
              !showingNotificationPermissionPrimer,
              !appSession.previewModeEnabled,
              appSession.signedIn,
              appSession.onboardingCompleted
        else {
            return
        }

        Task { @MainActor in
            await notifications.refreshAuthorizationStatus()

            guard !notificationPermissionPrimerShown,
                  !showingNotificationPermissionPrimer,
                  appSession.signedIn,
                  appSession.onboardingCompleted,
                  notifications.authorizationStatus == .notDetermined
            else {
                return
            }

            try? await Task.sleep(
                for: .milliseconds(650)
            )

            guard !notificationPermissionPrimerShown,
                  appSession.signedIn,
                  appSession.onboardingCompleted,
                  notifications.authorizationStatus == .notDetermined
            else {
                return
            }

            showingNotificationPermissionPrimer = true
        }
    }

    @MainActor
    private func handleHomeAssistantCommand(
        _ command: HomeAssistantInboundCommand
    ) async {
        guard ATHLTHDeviceRole.isIPhone,
              homeAssistant.isConnected,
              appSession.signedIn
        else {
            return
        }

        switch command.type {
        case "sync_now":
            await syncHomeAssistantSnapshot()

        case "schedule_extra_workout":
            guard let data = command.data,
                  let title =
                    data["title"]?.stringValue,
                  let scheduledRaw =
                    data["scheduled_at"]?
                        .stringValue,
                  let scheduledAt =
                    ISO8601DateFormatter()
                        .date(
                            from: scheduledRaw
                        )
            else {
                return
            }

            let workoutID =
                data["workout_id"]?
                    .stringValue
                    .flatMap(UUID.init(uuidString:))
                    ?? UUID()

            let kind: WorkoutKind
            switch data["workout_type"]?
                .stringValue {
            case "running":
                kind = .running
            case "strength":
                kind = .strength
            case "mobility":
                kind = .mobility
            default:
                kind = .custom
            }

            let session =
                PlannedSession(
                    id: workoutID,
                    title: title,
                    kind: kind,
                    scheduledStart:
                        scheduledAt,
                    durationMinutes:
                        data[
                            "duration_minutes"
                        ]?.intValue,
                    targetDistanceKilometers:
                        nil,
                    targetPaceSecondsPerKilometer:
                        nil,
                    routeID: nil,
                    exercises: [],
                    notes:
                        data["notes"]?
                            .stringValue
                )

            // Home Assistant always creates a standalone extra session.
            // It never mutates the active training plan.
            appSession
                .addStandalonePlannedSession(
                    session
                )
            await syncHomeAssistantSnapshot()

        case "move_planned_workout":
            guard let data = command.data,
                  let workoutIDRaw =
                    data["workout_id"]?
                        .stringValue,
                  let workoutID =
                    UUID(
                        uuidString:
                            workoutIDRaw
                    ),
                  let scheduledRaw =
                    data["scheduled_at"]?
                        .stringValue,
                  let scheduledAt =
                    ISO8601DateFormatter()
                        .date(
                            from: scheduledRaw
                        ),
                  var session =
                    appSession
                        .standalonePlannedSessions
                        .first(
                            where: {
                                $0.id ==
                                    workoutID
                            }
                        )
            else {
                return
            }

            session.scheduledStart =
                scheduledAt
            appSession
                .updateStandalonePlannedSession(
                    session
                )
            await syncHomeAssistantSnapshot()

        case "open_planned_workout":
            // HomeAssistantConnectionStore also schedules a local
            // notification for this command. Refreshing here guarantees
            // the surfaced workout uses the latest calendar state.
            await syncHomeAssistantSnapshot()

        default:
            break
        }
    }

    @MainActor
    private func syncHomeAssistantPhoneWorkoutLiveState(
        _ workout: PhoneWorkout?,
        force: Bool = false
    ) async {
        guard homeAssistant.isConnected,
              homeAssistant
                .shareLiveWorkoutDetails,
              let workout
        else {
            return
        }

        let now = Date()
        guard force ||
                now.timeIntervalSince(
                    lastHomeAssistantLiveWorkoutSyncAt
                ) >=
                    homeAssistant
                        .syncMode
                        .liveWorkoutInterval
        else {
            return
        }
        lastHomeAssistantLiveWorkoutSyncAt =
            now

        let pace =
            workout
                .currentPaceSecondsPerKilometer
        let speed: Double? =
            pace.flatMap { value -> Double? in
                guard value > 0 else {
                    return nil
                }
                return 3_600.0 / value
            }
        let environment =
            String(
                describing:
                    workout.runEnvironment ??
                    .outdoor
            )
            .lowercased()

        await homeAssistant
            .sendWorkoutLiveUpdate(
                phase:
                    phoneWorkout
                        .automaticPauseActive
                        ? "paused"
                        : "active",
                name: workout.title,
                type:
                    workout.walking
                        ? "walking"
                        : "running",
                elapsedSeconds:
                    workout.elapsed(
                        at: now
                    ),
                distanceMeters:
                    workout.distanceMeters,
                paceSecondsPerKilometer:
                    pace,
                speedKilometersPerHour:
                    speed,
                environment:
                    environment,
                treadmillInclinePercent:
                    workout
                        .treadmillInclinePercent
            )
    }

    @MainActor
    private func syncHomeAssistantStrengthLiveState(
        _ workout: StrengthWorkoutLog?,
        force: Bool = false
    ) async {
        guard homeAssistant.isConnected,
              homeAssistant
                .shareStrengthDetails,
              let workout,
              workout.exercises.indices
                .contains(
                    strengthWorkout
                        .currentExerciseIndex
                )
        else {
            return
        }

        let now = Date()
        guard force ||
                now.timeIntervalSince(
                    lastHomeAssistantStrengthSyncAt
                ) >=
                    homeAssistant
                        .syncMode
                        .liveStrengthInterval
        else {
            return
        }
        lastHomeAssistantStrengthSyncAt =
            now

        let exerciseIndex =
            strengthWorkout
                .currentExerciseIndex
        let exercise =
            workout.exercises[
                exerciseIndex
            ]
        let setIndex =
            min(
                max(
                    strengthWorkout
                        .currentSetIndex,
                    0
                ),
                max(
                    exercise.sets.count - 1,
                    0
                )
            )
        guard exercise.sets.indices
                .contains(setIndex)
        else {
            return
        }

        let set =
            exercise.sets[setIndex]
        let remainingRest =
            strengthWorkout
                .restEndsAt
                .map {
                    max(
                        Int(
                            $0.timeIntervalSince(
                                now
                            )
                            .rounded(.up)
                        ),
                        0
                    )
                }

        await homeAssistant
            .sendStrengthSetUpdate(
                exercise:
                    exercise.exercise.name,
                exerciseIndex:
                    exerciseIndex,
                setNumber:
                    set.setNumber,
                setIndex:
                    setIndex,
                setTotal:
                    exercise.sets.count,
                reps:
                    set.resolvedCompletedReps ??
                    strengthWorkout
                        .draftReps,
                weightKilograms:
                    set.completedWeightKilograms ??
                    strengthWorkout
                        .draftWeightKilograms,
                resistanceLevel:
                    set.completedResistanceLevel ??
                    strengthWorkout
                        .draftResistanceLevel,
                restSeconds:
                    remainingRest,
                rowDistanceMeters:
                    set
                        .resolvedCompletedDistanceMeters,
                completed: false
            )
    }

    @MainActor
    private func emitNewHomeAssistantStrengthSetEvents(
        _ workout: StrengthWorkoutLog?
    ) async {
        guard homeAssistant
                .shareStrengthDetails,
              let workout
        else {
            return
        }

        for (
            exerciseIndex,
            exercise
        ) in workout.exercises
            .enumerated() {
            for (
                setIndex,
                set
            ) in exercise.sets
                .enumerated()
            where set.isCompleted {
                let key =
                    workout.id.uuidString +
                    "|" +
                    set.id.uuidString

                guard !homeAssistantReportedStrengthSetIDs
                    .contains(key)
                else {
                    continue
                }

                homeAssistantReportedStrengthSetIDs
                    .insert(key)

                await homeAssistant
                    .sendStrengthSetUpdate(
                        exercise:
                            exercise
                                .exercise
                                .name,
                        exerciseIndex:
                            exerciseIndex,
                        setNumber:
                            set.setNumber,
                        setIndex:
                            setIndex,
                        setTotal:
                            exercise
                                .sets
                                .count,
                        reps:
                            set.resolvedCompletedReps,
                        weightKilograms:
                            set.completedWeightKilograms,
                        resistanceLevel:
                            set.completedResistanceLevel,
                        restSeconds:
                            set.restSeconds,
                        rowDistanceMeters:
                            set
                                .resolvedCompletedDistanceMeters,
                        completed: true
                    )
            }
        }
    }

    @MainActor
    private func emitHomeAssistantImpactEvents(
        for workoutID: UUID
    ) {
        guard homeAssistant
                .shareMilestoneEvents,
              let impact =
                workoutCompletion
                    .impact(
                        for: workoutID
                    )
        else {
            return
        }

        for item in impact.items {
            let key =
                workoutID.uuidString +
                "|" +
                item.id

            guard !homeAssistantReportedImpactIDs
                .contains(key)
            else {
                continue
            }

            let event: String?
            switch item.kind {
            case .achievement:
                event =
                    "achievement_unlocked"
            case .goal:
                event =
                    item.detail
                        .localizedCaseInsensitiveContains(
                            "goal completed"
                        )
                        ? "goal_completed"
                        : nil
            case .challenge:
                event =
                    item.detail
                        .localizedCaseInsensitiveContains(
                            "completed"
                        )
                        ? "challenge_completed"
                        : nil
            case .gear:
                event = nil
            }

            guard let event else {
                continue
            }

            homeAssistantReportedImpactIDs
                .insert(key)

            Task {
                await homeAssistant
                    .sendMilestoneEvent(
                        event: event,
                        title: item.title,
                        detail: item.detail
                    )
            }
        }
    }

    @MainActor
    private func emitHomeAssistantPersonalRecords(
        for workout:
            SocialPublishableWorkout
    ) async {
        guard homeAssistant
                .shareMilestoneEvents
        else {
            return
        }

        if workout.activity == .strength {
            for record in
                strengthWorkout
                    .repPersonalRecords
            where record.sourceWorkoutID ==
                    workout.id {
                let key =
                    workout.id.uuidString +
                    "|strength-pr|" +
                    record.id

                guard !homeAssistantReportedPersonalRecordIDs
                    .contains(key)
                else {
                    continue
                }

                homeAssistantReportedPersonalRecordIDs
                    .insert(key)

                await homeAssistant
                    .sendMilestoneEvent(
                        event:
                            "personal_record",
                        title:
                            record.title,
                        value:
                            record.value
                    )
            }
        }

        guard let records =
                try? await health
                    .personalRecords(
                        forceRefresh: true
                    )
        else {
            return
        }

        for record in records {
            guard record.date >=
                    workout.startDate
                        .addingTimeInterval(
                            -2
                        ),
                  record.date <=
                    workout.endDate
                        .addingTimeInterval(
                            2
                        )
            else {
                continue
            }

            let key =
                workout.id.uuidString +
                "|health-pr|" +
                record.id

            guard !homeAssistantReportedPersonalRecordIDs
                .contains(key)
            else {
                continue
            }

            homeAssistantReportedPersonalRecordIDs
                .insert(key)

            await homeAssistant
                .sendMilestoneEvent(
                    event: "personal_record",
                    title:
                        record.kind.title,
                    value:
                        record.formattedValue
                )
        }
    }

    private func refreshTrophiesAndNotifications() async {
        await trophies.refresh(
            health: health,
            strength: strengthWorkout,
            goals: goals,
            challenges: challengeStore,
            currentUserID: appSession.profile.userID,
            username:
                appSession.profile.username
        )
        notifications.syncTrophyEvents(from: trophies.unlocks)
    }

    @MainActor
    private func syncHomeAssistantWatchConfiguration() {
        watchConnection.sendHomeAssistantConfiguration(
            homeAssistant.watchConfiguration
        )
    }

    @MainActor
    private func scheduleHomeAssistantSnapshotSync(
        force: Bool = false
    ) {
        homeAssistantSnapshotSyncTask?
            .cancel()

        guard homeAssistant.isConnected,
              appSession.signedIn
        else {
            return
        }

        let mode = homeAssistant.syncMode
        let elapsed =
            Date().timeIntervalSince(
                lastHomeAssistantSnapshotSyncAt
            )
        let intervalDelay =
            force
                ? 0
                : max(
                    mode.routineSnapshotMinimumInterval -
                        elapsed,
                    0
                )
        let delay =
            max(
                mode.coalescingDelay,
                intervalDelay
            )

        homeAssistantSnapshotSyncTask =
            Task { @MainActor in
                if delay > 0 {
                    try? await Task.sleep(
                        for: .milliseconds(
                            Int(
                                (delay * 1_000)
                                    .rounded(.up)
                            )
                        )
                    )
                }

                guard !Task.isCancelled
                else {
                    return
                }

                await syncHomeAssistantSnapshot()
            }
    }

    @MainActor
    private func syncHomeAssistantSnapshot() async {
        guard ATHLTHDeviceRole.isIPhone,
              appSession.signedIn,
              homeAssistant.isConnected
        else {
            return
        }

        let latestWorkout =
            health.workouts.max {
                $0.startDate < $1.startDate
            }

        let trainingLoad: Double?
        if homeAssistant.shareTrainingLoad {
            trainingLoad =
                await health
                    .recoveryTrendSnapshot(
                        days: 28
                    )
                    .trainingLoad
                    .ratio
        } else {
            trainingLoad = nil
        }

        let presence = appSession.profile.presence
        // Never infer an active workout from social/profile availability.
        // A real iPhone recording or mirrored Apple Watch workout is required.
        let actuallyTraining =
            phoneWorkout.active != nil ||
            strengthWorkout.activeWorkout != nil ||
            workoutMirroring.hasActiveMirroredWorkout ||
            ATHLTHWatchWorkoutRuntime.isMirroredWorkoutActive
        let plannedOccurrences =
            homeAssistantPlannedOccurrences()
        let nextWorkout =
            homeAssistantNextWorkoutOccurrence(
                from: plannedOccurrences
            )
        let weeklyMetrics =
            homeAssistantWeeklyTrainingMetrics()
        let primaryGoal =
            goals.primaryGoal ??
            goals.activeGoals.first
        let goalDaysRemaining =
            homeAssistantGoalDaysRemaining(
                primaryGoal
            )

        await homeAssistant.syncSnapshot(
            workoutActive: actuallyTraining,
            activeWorkout:
                actuallyTraining ? presence.workoutTitle : nil,
            activeWorkoutStartedAt:
                actuallyTraining ? presence.startedAt : nil,
            lastWorkout:
                latestWorkout?
                    .activity
                    .rawValue,
            recoveryScore:
                health.recovery.score,
            trainingLoad:
                trainingLoad,
            sleepDurationMinutes:
                health.sleep.totalAsleep > 0
                    ? health.sleep.totalAsleep / 60
                    : nil,
            hrvMilliseconds:
                health.heart.hrvMilliseconds,
            restingHeartRate:
                health.heart.restingHeartRate,
            respiratoryRate:
                health.training.respiratoryRate,
            recoveryState:
                homeAssistantRecoveryStateValue(
                    health.recovery.state
                ),
            weeklyProgress:
                homeAssistantWeeklyProgress(
                    from: plannedOccurrences
                ),
            weeklyTrainingMinutes:
                weeklyMetrics.minutes,
            weeklyDistanceKilometers:
                weeklyMetrics.distanceKilometers,
            weeklyWorkoutCount:
                weeklyMetrics.workoutCount,
            trainingStreak:
                homeAssistantTrainingStreak(),
            nextWorkout:
                nextWorkout?.title,
            nextWorkoutTime:
                nextWorkout?.time,
            activeGoal:
                primaryGoal?.title,
            goalProgress:
                primaryGoal.map {
                    $0.progress * 100
                },
            goalDaysRemaining:
                goalDaysRemaining,
            calendarEvents:
                homeAssistantCalendarEvents(
                    from: plannedOccurrences
                ),
            trainingPlan:
                homeAssistantActiveTrainingPlan(),
            lastWorkoutDetails: latestWorkout
        )

        await syncHomeAssistantPhoneWorkoutLiveState(
            phoneWorkout.active,
            force: true
        )
        await syncHomeAssistantStrengthLiveState(
            strengthWorkout.activeWorkout,
            force: true
        )

        lastHomeAssistantSnapshotSyncAt =
            Date()
    }

    private typealias HomeAssistantPlannedOccurrence =
        (
            planID: UUID?,
            session: PlannedSession
        )

    private func homeAssistantPlannedOccurrences()
        -> [HomeAssistantPlannedOccurrence] {
        var plansByID: [UUID: TrainingPlan] = [:]

        if let activePlan =
                appSession.activePlan {
            plansByID[activePlan.id] =
                activePlan
        }

        for plan in appSession.scheduledPlans {
            plansByID[plan.id] = plan
        }

        var occurrences:
            [HomeAssistantPlannedOccurrence] = []

        for plan in plansByID.values {
            for session in
                plan.weeks
                    .flatMap(\.days)
                    .flatMap(\.sessions) {
                occurrences.append(
                    (
                        planID: plan.id,
                        session: session
                    )
                )
            }
        }

        occurrences.append(
            contentsOf:
                appSession
                    .standalonePlannedSessions
                    .map {
                        (
                            planID: nil,
                            session: $0
                        )
                    }
        )

        return occurrences
    }

    private func homeAssistantNextWorkoutOccurrence(
        from occurrences:
            [HomeAssistantPlannedOccurrence]
    ) -> (title: String, time: Date)? {
        let now = Date()

        let candidates =
            occurrences
                .filter { occurrence in
                    guard let start =
                            occurrence.session
                                .scheduledStart,
                          start >= now
                    else {
                        return false
                    }

                    if let planID =
                            occurrence.planID {
                        if appSession
                            .isPlanSessionSkipped(
                                planID: planID,
                                sessionID:
                                    occurrence
                                        .session
                                        .id
                            ) {
                            return false
                        }

                        if appSession
                            .isPlanSessionManuallyCompleted(
                                planID: planID,
                                sessionID:
                                    occurrence
                                        .session
                                        .id
                            ) {
                            return false
                        }
                    }

                    return true
                }
                .sorted { lhs, rhs in
                    let lhsStart =
                        lhs.session
                            .scheduledStart ??
                        .distantFuture
                    let rhsStart =
                        rhs.session
                            .scheduledStart ??
                        .distantFuture
                    return lhsStart < rhsStart
                }

        guard let occurrence =
                candidates.first
        else {
            return nil
        }

        guard let start =
                occurrence.session
                    .scheduledStart
        else {
            return nil
        }

        return (
            occurrence.session.title,
            start
        )
    }

    private func homeAssistantWeeklyTrainingMetrics()
        -> (
            minutes: Double,
            distanceKilometers: Double,
            workoutCount: Int
        ) {
        var calendar = Calendar.current
        calendar.firstWeekday = 2

        guard let week =
                calendar.dateInterval(
                    of: .weekOfYear,
                    for: Date()
                )
        else {
            return (0, 0, 0)
        }

        let workouts =
            health.workouts.filter {
                week.contains($0.startDate)
            }

        let totalSeconds =
            workouts.reduce(0.0) {
                $0 + max($1.duration, 0)
            }
        let totalMeters =
            workouts.reduce(0.0) {
                $0 + max($1.distanceMeters ?? 0, 0)
            }

        return (
            minutes: totalSeconds / 60,
            distanceKilometers: totalMeters / 1_000,
            workoutCount: workouts.count
        )
    }

    private func homeAssistantTrainingStreak() -> Int {
        let calendar = Calendar.current
        let workoutDays =
            Set(
                health.workouts.map {
                    calendar.startOfDay(
                        for: $0.startDate
                    )
                }
            )

        guard !workoutDays.isEmpty else {
            return 0
        }

        let today =
            calendar.startOfDay(
                for: Date()
            )
        let yesterday =
            calendar.date(
                byAdding: .day,
                value: -1,
                to: today
            ) ?? today

        var cursor: Date
        if workoutDays.contains(today) {
            cursor = today
        } else if workoutDays.contains(
                    yesterday
                  ) {
            cursor = yesterday
        } else {
            return 0
        }

        var streak = 0
        while workoutDays.contains(cursor) {
            streak += 1
            guard let previous =
                    calendar.date(
                        byAdding: .day,
                        value: -1,
                        to: cursor
                    )
            else {
                break
            }
            cursor = previous
        }

        return streak
    }

    private func homeAssistantGoalDaysRemaining(
        _ goal: ATHLTHGoal?
    ) -> Int? {
        guard let deadline =
                goal?.deadline
        else {
            return nil
        }

        let calendar = Calendar.current
        let today =
            calendar.startOfDay(
                for: Date()
            )
        let end =
            calendar.startOfDay(
                for: deadline
            )

        return max(
            calendar.dateComponents(
                [.day],
                from: today,
                to: end
            ).day ?? 0,
            0
        )
    }

    private func homeAssistantActiveTrainingPlan()
        -> HomeAssistantTrainingPlanPayload? {
        guard let plan = appSession.activePlan else {
            return nil
        }
        let title = plan.title.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !title.isEmpty else {
            return nil
        }

        let totalWeeks = min(max(plan.weeks.count, 1), 520)
        var currentWeek = 0
        if let startsAt = plan.startDate {
            let calendar = Calendar.current
            let start = calendar.startOfDay(for: startsAt)
            let today = calendar.startOfDay(for: Date())
            let offset = calendar.dateComponents(
                [.day], from: start, to: today
            ).day ?? 0
            if offset >= 0 {
                currentWeek = min(max(offset / 7 + 1, 1), totalWeeks)
            }
        }

        return HomeAssistantTrainingPlanPayload(
            id: plan.id.uuidString,
            title: title,
            currentWeek: currentWeek,
            totalWeeks: totalWeeks,
            startsAt: plan.startDate
        )
    }

    private func homeAssistantCalendarEvents(
        from occurrences:
            [HomeAssistantPlannedOccurrence]
    ) -> [HomeAssistantCalendarEventPayload] {
        let now = Date()
        let lowerBound =
            Calendar.current.date(
                byAdding: .day,
                value: -7,
                to: now
            ) ?? now
        let upperBound =
            Calendar.current.date(
                byAdding: .day,
                value: 90,
                to: now
            ) ?? now

        let calendar = Calendar.current
        // Each actual workout can complete only one matching planned session.
        var unmatchedWorkouts = health.workouts.filter {
            $0.startDate >= lowerBound && $0.startDate <= upperBound
        }

        return occurrences
            .sorted {
                ($0.session.scheduledStart ?? .distantFuture) <
                ($1.session.scheduledStart ?? .distantFuture)
            }
            .compactMap { occurrence in
                guard let start =
                        occurrence
                            .session
                            .scheduledStart,
                      start >= lowerBound,
                      start <= upperBound
                else {
                    return nil
                }

                let status: String
                if let planID = occurrence.planID,
                   appSession.isPlanSessionSkipped(
                       planID: planID,
                       sessionID: occurrence.session.id
                   ) {
                    status = "skipped"
                } else if let planID = occurrence.planID,
                          appSession.isPlanSessionManuallyCompleted(
                              planID: planID,
                              sessionID: occurrence.session.id
                          ) {
                    status = "completed"
                } else if let index = unmatchedWorkouts.firstIndex(
                    where: {
                        homeAssistantWorkout(
                            $0,
                            matches: occurrence.session,
                            calendar: calendar
                        )
                    }
                ) {
                    unmatchedWorkouts.remove(at: index)
                    status = "completed"
                } else {
                    status = "planned"
                }

                let duration =
                    max(
                        occurrence
                            .session
                            .durationMinutes ??
                            60,
                        1
                    )
                let end =
                    Calendar.current.date(
                        byAdding: .minute,
                        value: duration,
                        to: start
                    ) ??
                    start.addingTimeInterval(
                        Double(duration) * 60
                    )

                return HomeAssistantCalendarEventPayload(
                    id:
                        occurrence
                            .session
                            .id
                            .uuidString,
                    title:
                        occurrence
                            .session
                            .title,
                    start: start,
                    end: end,
                    type:
                        occurrence
                            .session
                            .kind
                            .rawValue,
                    status: status,
                    planID: occurrence.planID?.uuidString
                )
            }
            .sorted {
                $0.start < $1.start
            }
            .prefix(64)
            .map { $0 }
    }

    private func homeAssistantWeeklyProgress(
        from occurrences:
            [HomeAssistantPlannedOccurrence]
    ) -> Double? {
        var calendar = Calendar.current
        calendar.firstWeekday = 2

        guard let week =
                calendar.dateInterval(
                    of: .weekOfYear,
                    for: Date()
                )
        else {
            return nil
        }

        var remainingActual =
            health.workouts
                .filter {
                    week.contains(
                        $0.startDate
                    )
                }

        var completed = 0
        var unfinished = 0

        let planned =
            occurrences
                .filter {
                    guard let start =
                            $0.session
                                .scheduledStart
                    else {
                        return false
                    }
                    return week.contains(start)
                }
                .sorted {
                    (
                        $0.session
                            .scheduledStart ??
                        .distantFuture
                    ) <
                    (
                        $1.session
                            .scheduledStart ??
                        .distantFuture
                    )
                }

        for occurrence in planned {
            if let planID = occurrence.planID {
                if appSession
                    .isPlanSessionSkipped(
                        planID: planID,
                        sessionID:
                            occurrence.session.id
                    ) {
                    continue
                }

                if appSession
                    .isPlanSessionManuallyCompleted(
                        planID: planID,
                        sessionID:
                            occurrence.session.id
                    ) {
                    completed += 1
                    continue
                }
            }

            if let index =
                    remainingActual
                        .firstIndex(
                            where: {
                                homeAssistantWorkout(
                                    $0,
                                    matches:
                                        occurrence
                                            .session,
                                    calendar:
                                        calendar
                                )
                            }
                        ) {
                completed += 1
                remainingActual.remove(
                    at: index
                )
            } else {
                unfinished += 1
            }
        }

        // Extra spontaneous workouts count toward total training metrics,
        // not fulfillment of the planned program.
        let total = completed + unfinished

        guard total > 0 else {
            return nil
        }

        return min(
            max(
                Double(completed) /
                    Double(total) *
                    100,
                0
            ),
            100
        )
    }

    private func homeAssistantWorkout(
        _ workout: WorkoutSummary,
        matches planned: PlannedSession,
        calendar: Calendar
    ) -> Bool {
        guard let start =
                planned.scheduledStart,
              calendar.isDate(
                workout.startDate,
                inSameDayAs: start
              )
        else {
            return false
        }

        switch planned.kind {
        case .running:
            return workout.activity ==
                .running
        case .walking:
            return workout.activity ==
                .walking ||
                workout.activity ==
                    .hiking
        case .strength:
            return workout.activity ==
                .strength
        case .mobility:
            return workout.activity ==
                .yoga ||
                workout.activity ==
                    .coreTraining
        case .recovery:
            return false
        case .custom:
            return workout.activity ==
                .hiit ||
                workout.activity ==
                    .rowing ||
                workout.activity ==
                    .cycling ||
                workout.activity ==
                    .stairClimbing ||
                workout.activity ==
                    .other
        }
    }

    private func syncPushPreferences() async {
        guard appSession.signedIn else { return }

        await APNsPushManager.shared.syncNotificationPreferences(
            workoutUpdates: settings.workoutRemindersEnabled,
            friendActivity: settings.friendActivityNotificationsEnabled,
            challenges: settings.challengeNotificationsEnabled,
            messages: settings.messageNotificationsEnabled,
            mentions: settings.mentionNotificationsEnabled
        )
    }

    private func submitLatestStoreProofIfPossible() async {
        let owner = appSession.profile.userID
        guard appSession.signedIn,
              let proof = subscriptionStore.latestTransactionProof,
              proof.appAccountToken == nil || proof.appAccountToken == owner
        else {
            return
        }

        do {
            try await subscriptionBackend.submit(proof)

            if appSession.signedIn, appSession.profile.userID == owner,
               let bootstrap = try? await accountService.loadCurrentUser(),
               bootstrap.profile.id == owner, appSession.signedIn,
               appSession.profile.userID == owner {
                appSession.applyBackendBootstrap(bootstrap)
            }
        } catch {
            return
        }
    }
}