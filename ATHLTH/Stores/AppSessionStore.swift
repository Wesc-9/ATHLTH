import Foundation

enum TrainingPlanTimingStatus: String, CaseIterable, Identifiable {
    case active
    case upcoming
    case completed
    case unscheduled

    var id: String { rawValue }
}

struct TrainingPlanSessionOccurrence: Identifiable {
    let planID: UUID
    let session: PlannedSession
    let date: Date
    let weekNumber: Int

    var id: String {
        "\(planID.uuidString)|\(session.id.uuidString)"
    }
}

struct TrainingPlanProgressSnapshot {
    let totalSessions: Int
    let completedSessions: Int
    let skippedSessions: Int
    let currentWeek: Int
    let totalWeeks: Int
    let missed: [TrainingPlanSessionOccurrence]

    var completionFraction: Double {
        guard totalSessions > 0 else { return 0 }
        return min(
            max(
                Double(completedSessions) /
                Double(totalSessions),
                0
            ),
            1
        )
    }
}


/// Actual recording times belong to a specific calendar session ID.
/// The planned duration remains unchanged; finish is never inferred from it.
struct ATHLTHPlannedWorkoutRecordedTimes: Codable, Hashable {
    var startedAt: Date
    var endedAt: Date?
    var startedOnWatch: Bool
}

struct AccountTrainingContent: Codable {
    var activePlan: TrainingPlan?
    // Optional for backwards-compatible decoding of existing local backups.
    var pausedTrainingPlanIDs: Set<UUID>? = nil
    var deactivatedTrainingPlanIDs: Set<UUID>? = nil
    var scheduledPlans: [TrainingPlan]
    var planTemplates: [TrainingPlan]
    var savedWorkoutTemplates: [PlannedSession]
    var standalonePlannedSessions: [PlannedSession]? = nil
    var standaloneWorkoutTombstones: Set<UUID>? = nil
    var pendingAccountPlanDeletions: Set<UUID>? = nil
    // Optional for previously saved accounts.
    var recordedPlannedWorkoutTimes: [String: ATHLTHPlannedWorkoutRecordedTimes]? = nil
    var manuallyCompletedPlanSessions: Set<String>
    var skippedPlanSessions: Set<String>? = nil
    // Explicit user-approved Apple Health to planned-session associations.
    // Optional for legacy account content and local backup compatibility.
    var linkedHealthWorkoutsByPlanSession: [String: UUID]? = nil
    var savedRoutes: [TrainingRoute]
    var onboardingProfile: OnboardingProfileData?
    var pendingCoachPlanProposal: CoachPlanChangeProposal? = nil
    var coachPlanAdaptationHistory: [CoachPlanAdaptationRecord]? = nil
}

@MainActor
final class AppSessionStore: ObservableObject {
    @Published var profile: UserProfile {
        didSet {
            if oldValue.userID != profile.userID {
                planSessionIndexes.clear()
                structuredCompletionMemo.clear()
            }
        }
    }
    // Derived indexes are not observable state. A live progress tick must
    // not rebuild or publish them when the plan itself has not changed.
    private let planSessionIndexes = ATHLTHBoundedProjectionMemo<UUID, [UUID: PlannedSession]>(capacity: 4)
    private struct StructuredHistoryRevision: Equatable {
        let account: UUID
        let data: Data?
    }
    private let structuredCompletionMemo = ATHLTHProjectionMemo<StructuredHistoryRevision, [StructuredWorkoutCompletion]>()

    private func structuredCompletions() -> [StructuredWorkoutCompletion] {
        let owner = profile.userID
        let revision = StructuredHistoryRevision(
            account: owner, data: StructuredWorkoutCompletionStore.storageRevision(userID: owner)
        )
        return structuredCompletionMemo.value(for: revision) {
            let signpost = ATHLTHPerformance.begin("StructuredHistoryDecode")
            defer { ATHLTHPerformance.end("StructuredHistoryDecode", id: signpost) }
            return StructuredWorkoutCompletionStore.load(userID: owner)
        }
    }

    /// Never report a failed training save as a successful data change.
    /// Keep the in-memory edits visible so the athlete can retry.
    @Published private(set) var trainingStorageError: String?
    /// True when the account's plans have been read from the server since
    /// sign-in. Before that, an empty list says nothing about the account.
    private(set) var accountPlansLoaded = false
    /// False when the plans stored on this phone could not be read.
    var localPlansAreReadable: Bool { blockedCorruptAccountID != profile.userID }

    func markAccountPlansLoaded(for userID: UUID) {
        guard signedIn, localAccountID == userID else { return }
        accountPlansLoaded = true
        removeReleasedWorkoutRoutes()
    }

    @Published var activePlan: TrainingPlan? {
        didSet {
            planSessionIndexes.clear()
            persistActivePlan()
        }
    }
    @Published private(set) var scheduledPlans: [TrainingPlan] {
        didSet { planSessionIndexes.clear() }
    }
    @Published private(set) var pausedTrainingPlanIDs: Set<UUID>
    @Published private(set) var deactivatedTrainingPlanIDs: Set<UUID>
    @Published private(set) var planTemplates: [TrainingPlan]
    @Published private(set) var savedWorkoutTemplates: [PlannedSession]

    /// Published names are reserved for the original library recipes.
    /// Keep legacy records in account storage (history and recovery may
    /// reference their IDs), but do not present them as separate own workouts.
    func isPublishedWorkoutName(_ title: String) -> Bool {
        let name = ATHLTHWorkoutSearch.normalized(title)
        guard !name.isEmpty else { return false }
        return WorkoutTemplateCatalogStore.shared.entries.contains {
            ATHLTHWorkoutSearch.normalized($0.title) == name
        } || RunningWorkoutLibraryStore.isBuiltInName(title)
    }

    var personalWorkoutTemplates: [PlannedSession] {
        guard !savedWorkoutTemplates.isEmpty else { return [] }
        let names = Set(
            WorkoutTemplateCatalogStore.shared.entries
                .map { ATHLTHWorkoutSearch.normalized($0.title) }
        ).union(RunningWorkoutLibraryStore.builtInNames.values.joined())
        return savedWorkoutTemplates.filter {
            !names.contains(ATHLTHWorkoutSearch.normalized($0.title))
        }
    }

    @Published private(set) var standalonePlannedSessions: [PlannedSession]
    private var standaloneWorkoutTombstones: Set<UUID> = []
    private var pendingAccountPlanDeletions: Set<UUID> = []
    @Published private(set) var recordedPlannedWorkoutTimes:
        [String: ATHLTHPlannedWorkoutRecordedTimes]
    @Published private(set) var manuallyCompletedPlanSessions: Set<String>
    @Published private(set) var skippedPlanSessions: Set<String>
    @Published private(set) var linkedHealthWorkoutsByPlanSession: [String: UUID]
    @Published private(set) var pendingCoachPlanProposal: CoachPlanChangeProposal?
    @Published private(set) var coachPlanAdaptationHistory: [CoachPlanAdaptationRecord]
    @Published var savedRoutes: [TrainingRoute] {
        didSet {
            persistSavedRoutes()
        }
    }
    @Published var previewModeEnabled: Bool
    @Published var signedIn: Bool
    @Published var onboardingCompleted: Bool
    @Published var signInMethod: SignInMethod?
    @Published var onboardingProfile: OnboardingProfileData?
    @Published var usernameSeed: String
    @Published var accountCreatedAt: Date
    @Published private(set) var currentRole: AccountRole {
        didSet {
            if !currentRole.canAccessControlCenter {
                UserDefaults.standard.removeObject(forKey: ATHLTHAppearance.storageKey)
            }
        }
    }
    @Published private(set) var subscriptionAccess: SubscriptionAccess
    @Published private(set) var aiHealthDataSharingEnabled: Bool

    private let defaults: UserDefaults
    // A verified backend profile is cached only after successful authentication.
    // This is local UI identity, never a replacement for server credentials.
    private let verifiedOfflineProfileKey = "session.verifiedOfflineProfile.v1"
    private var localAccountID: UUID?
    // A corrupt but present snapshot is never treated as a fresh empty
    // account. Preserve its bytes until an explicit verified recovery.
    private var blockedCorruptAccountID: UUID?
    var trainingStorageRequiresRecovery: Bool {
        blockedCorruptAccountID != nil &&
        blockedCorruptAccountID == localAccountID
    }
    private var loadingAccountContent = false
    private var accountContentSaveTask: Task<Void, Never>?
    // Dismissing the error popup must not silently forgive an unsaved edit.
    private var failedTrainingWriteNeedsRetry = false
    private var backendSubscriptionAccess: SubscriptionAccess
    private var storeEntitlement: StoreSubscriptionEntitlement?

    init(
        profile: UserProfile? = nil,
        activePlan: TrainingPlan? = nil,
        savedRoutes: [TrainingRoute] = [],
        previewModeEnabled: Bool = false,
        defaults: UserDefaults = .standard
    ) {
        let resolvedProfile = profile ?? Self.makeSignedOutProfile()

        self.profile = resolvedProfile
        self.activePlan = activePlan
        self.scheduledPlans = []
        self.pausedTrainingPlanIDs = []
        self.deactivatedTrainingPlanIDs = []
        self.planTemplates = []
        self.savedWorkoutTemplates = []
        self.standalonePlannedSessions = []
        self.recordedPlannedWorkoutTimes = [:]
        self.manuallyCompletedPlanSessions = []
        self.skippedPlanSessions = []
        self.linkedHealthWorkoutsByPlanSession = [:]
        self.pendingCoachPlanProposal = nil
        self.coachPlanAdaptationHistory = []
        self.savedRoutes = savedRoutes

        // Internal simulator-only compatibility mode. Production launches do
        // not include this argument, so normal authentication remains
        // unchanged. CI uses it to render signed-out product surfaces across
        // the supported iPhone size classes without needing test credentials.
        #if targetEnvironment(simulator)
        let compatibilityPreview = ProcessInfo.processInfo.arguments
            .contains("--athlth-compatibility-preview")
        #else
        let compatibilityPreview = false
        #endif
        self.previewModeEnabled =
            previewModeEnabled ||
            compatibilityPreview

        self.defaults = defaults
        AccountLocalStorage.finishDeletions(defaults: defaults)
        self.usernameSeed = defaults.string(forKey: "session.usernameSeed") ?? resolvedProfile.displayName

        if let storedRole = defaults.string(forKey: "session.accountRole"),
           let role = AccountRole(rawValue: storedRole) {
            self.currentRole = role
        } else {
            self.currentRole = .user
        }

        let storedSubscriptionAccess: SubscriptionAccess
        if let subscriptionData = defaults.data(forKey: "session.subscriptionAccess"),
           let subscription = try? JSONDecoder().decode(SubscriptionAccess.self, from: subscriptionData) {
            storedSubscriptionAccess = subscription
        } else {
            storedSubscriptionAccess = .free
        }

        if storedSubscriptionAccess.state == .trial ||
            storedSubscriptionAccess.state == .expired ||
            storedSubscriptionAccess.state == .revoked ||
            storedSubscriptionAccess.source == .serverVerified {
            self.backendSubscriptionAccess = storedSubscriptionAccess
            self.subscriptionAccess = storedSubscriptionAccess
        } else {
            self.backendSubscriptionAccess = .free
            self.subscriptionAccess = .free
        }
        self.storeEntitlement = nil

        if let storedDate = defaults.object(forKey: "session.accountCreatedAt") as? Date {
            self.accountCreatedAt = storedDate
        } else {
            let createdAt = Date()
            self.accountCreatedAt = createdAt
            defaults.set(createdAt, forKey: "session.accountCreatedAt")
        }
        self.signedIn = defaults.bool(forKey: "session.signedIn")
        self.onboardingCompleted = defaults.bool(forKey: "session.onboardingCompleted")
        self.signInMethod = defaults.string(forKey: "session.signInMethod").flatMap(SignInMethod.init(rawValue:))

        self.onboardingProfile = nil
        self.aiHealthDataSharingEnabled = false

        if self.signedIn && self.currentRole == .owner {
            self.subscriptionAccess = SubscriptionAccess(
                state: .paid,
                source: .ownerOverride
            )
        }

        // Legacy data stays untouched until its owner is authenticated.
        if defaults.data(forKey: "legacy.onboardingProfile") == nil,
           let legacy = defaults.data(forKey: "session.onboardingProfile") {
            defaults.set(legacy, forKey: "legacy.onboardingProfile")
        }
        if defaults.string(forKey: "legacy.trainingOwner") == nil {
            var owners = Set(Self.loadScheduledPlans(from: defaults).map(\.ownerID))
            owners.formUnion(Self.loadPlanTemplates(from: defaults).map(\.ownerID))
            owners.formUnion(Self.loadSavedRoutes(from: defaults).map(\.ownerID))
            if let plan = Self.loadActivePlan(from: defaults) { owners.insert(plan.ownerID) }
            if owners.count == 1, let owner = owners.first {
                defaults.set(owner.uuidString, forKey: "legacy.trainingOwner")
            }
        }

        // An existing, previously authenticated account must be usable
        // immediately in airplane mode. Do not wait for a Supabase request to
        // recover its local plans, sessions and routes.
        if signedIn {
            _ = restoreOfflineAccount(persistedAuthUserID: nil)
        }
        #if targetEnvironment(simulator)
        if ATHLTHStoreDemo.isActive { applyStoreDemo() }
        #endif
    }

    /// Recover local training content only for the account previously
    /// authenticated on this installation. No server data is fabricated.
    /// On older installs without a profile cache, the Keychain-backed
    /// Supabase current user ID supplies the missing account association.
    @discardableResult
    func restoreOfflineAccount(persistedAuthUserID: UUID?) -> Bool {
        guard signedIn else { return false }

        if let data = defaults.data(forKey: verifiedOfflineProfileKey),
           let cached = try? JSONDecoder().decode(UserProfile.self, from: data) {
            // If Keychain contains a different user, stop and require
            // interactive sign-in. Do not expose the last user's local files.
            if let persistedAuthUserID, persistedAuthUserID != cached.userID {
                resetAuthenticationState()
                return false
            }
            profile = cached
            activateLocalAccount(cached.userID)
            return true
        }

        // Never infer account identity from old workout data or a random
        // profile UUID. Pre-cache app versions can migrate from a preserved
        // Supabase Keychain user only while locally marked as signed in.
        guard defaults.data(forKey: verifiedOfflineProfileKey) == nil,
              let persistedAuthUserID else { return false }

        profile.userID = persistedAuthUserID
        profile.username = defaults.string(forKey: "session.usernameSeed") ?? ""
        profile.displayName = defaults.string(forKey: "session.usernameSeed")
            ?? "ATHLTH"
        activateLocalAccount(persistedAuthUserID)
        return true
    }

    private func cacheVerifiedProfile() {
        guard signedIn,
              let data = try? JSONEncoder().encode(profile) else { return }
        defaults.set(data, forKey: verifiedOfflineProfileKey)
    }

    private static func makeSignedOutProfile() -> UserProfile {
        UserProfile(
            id: UUID(),
            userID: UUID(),
            username: "",
            displayName: "",
            bio: "",
            avatarURL: nil,
            headerArtworkName: nil,
            headerImageURL: nil,
            headerDimStrength: 0,
            presence: TrainingPresence(
                state: .available,
                workoutTitle: nil,
                startedAt: nil,
                visibility: .friends
            )
        )
    }

    private var hasPermanentOwnerAccess: Bool {
        signedIn && currentRole == .owner
    }

    var hasPaidAccess: Bool {
        hasPermanentOwnerAccess || subscriptionAccess.hasPaidAccess
    }

    func canAccess(_ feature: ATHLTHFeature) -> Bool {
        !feature.requiresATHLTHPlus || hasPaidAccess
    }

    func applyBackendBootstrap(
        _ bootstrap: BackendUserBootstrap,
        method: SignInMethod? = nil
    ) {
        activateLocalAccount(bootstrap.profile.id)
        signedIn = true
        defaults.set(true, forKey: "session.signedIn")

        if let method {
            signInMethod = method
            defaults.set(method.rawValue, forKey: "session.signInMethod")
        }

        profile.userID = bootstrap.profile.id
        profile.username = bootstrap.profile.username ?? ""
        profile.displayName = bootstrap.profile.displayName ?? profile.displayName
        profile.bio = bootstrap.profile.bio ?? ""
        profile.avatarURL = bootstrap.profile.avatarURL.flatMap(URL.init(string:))
        profile.headerArtworkName =
            bootstrap.profile.headerArtworkName
        profile.headerImageURL =
            bootstrap.profile.headerImageURL.flatMap(URL.init(string:))
        profile.headerDimStrength =
            min(
                max(
                    bootstrap.profile.headerDimStrength ?? 0,
                    0
                ),
                0.45
            )

        accountCreatedAt = bootstrap.profile.createdAt
        defaults.set(accountCreatedAt, forKey: "session.accountCreatedAt")

        currentRole = AccountRole(rawValue: bootstrap.role.role) ?? .user
        defaults.set(currentRole.rawValue, forKey: "session.accountRole")

        switch bootstrap.entitlement.status {
        case "trialing":
            backendSubscriptionAccess = SubscriptionAccess(
                state: .trial,
                trialStartedAt: bootstrap.entitlement.trialStartedAt,
                trialEndsAt: bootstrap.entitlement.trialEndsAt,
                source: .athlthTrial
            )

        case "active":
            backendSubscriptionAccess = SubscriptionAccess(
                state: .paid,
                source: .serverVerified,
                productID: bootstrap.entitlement.appStoreProductID,
                currentPeriodEndsAt: bootstrap.entitlement.currentPeriodEndsAt
            )

        case "expired":
            backendSubscriptionAccess = SubscriptionAccess(
                state: .expired,
                trialStartedAt: bootstrap.entitlement.trialStartedAt,
                trialEndsAt: bootstrap.entitlement.trialEndsAt,
                source: bootstrap.entitlement.source == "athlth_trial"
                    ? .athlthTrial
                    : .serverVerified,
                productID: bootstrap.entitlement.appStoreProductID,
                currentPeriodEndsAt: bootstrap.entitlement.currentPeriodEndsAt
            )

        case "revoked":
            backendSubscriptionAccess = SubscriptionAccess(
                state: .revoked,
                source: .serverVerified,
                productID: bootstrap.entitlement.appStoreProductID,
                currentPeriodEndsAt: bootstrap.entitlement.currentPeriodEndsAt
            )

        case "free":
            backendSubscriptionAccess = .free

        default:
            backendSubscriptionAccess = .free
        }

        // A manually granted Plus entitlement is an overlay. The real
        // subscription_entitlements record (including App Store receipt)
        // stays untouched and returns automatically if the grant is revoked.
        if let grant = bootstrap.adminPlusGrant, grant.isActive {
            backendSubscriptionAccess = SubscriptionAccess(
                state: .paid,
                source: .serverVerified,
                currentPeriodEndsAt: grant.expiresAt
            )
        }
        recomputeSubscriptionAccess()

        onboardingCompleted = bootstrap.profile.onboardingCompleted
        defaults.set(onboardingCompleted, forKey: "session.onboardingCompleted")

        let seed = bootstrap.profile.displayName
            ?? bootstrap.profile.username
            ?? "athlete"
        setUsernameSeed(seed)
        // Persist only after a successful authenticated backend bootstrap.
        cacheVerifiedProfile()
    }

    func applyStoreKitEntitlement(_ entitlement: StoreSubscriptionEntitlement?) {
        storeEntitlement = entitlement
        recomputeSubscriptionAccess()
    }

    private func recomputeSubscriptionAccess() {
        if hasPermanentOwnerAccess {
            // The product owner must never lose ATHLTH+ because a StoreKit
            // receipt, TestFlight environment, or subscription row changes.
            // The owner role is server-controlled and is therefore safe to
            // use as the permanent first-priority entitlement.
            subscriptionAccess = SubscriptionAccess(
                state: .paid,
                source: .ownerOverride
            )
        } else if backendSubscriptionAccess.lifecycleState == .revoked {
            subscriptionAccess = backendSubscriptionAccess
        } else if signedIn,
                  let entitlement = storeEntitlement,
                  entitlement.appAccountToken == profile.userID {
            subscriptionAccess = SubscriptionAccess(
                state: .paid,
                source: .appStore,
                productID: entitlement.productID,
                currentPeriodEndsAt: entitlement.expirationDate
            )
        } else if backendSubscriptionAccess.lifecycleState != .free {
            subscriptionAccess = backendSubscriptionAccess
        } else {
            subscriptionAccess = .free
        }

        persistSubscriptionAccess()
    }

    private func persistSubscriptionAccess() {
        if let data = try? JSONEncoder().encode(subscriptionAccess) {
            defaults.set(data, forKey: "session.subscriptionAccess")
        }
    }

    func setUsernameSeed(_ value: String) {
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        usernameSeed = clean
        defaults.set(clean, forKey: "session.usernameSeed")
    }

    func setPendingUsername(_ username: String) {
        let cleaned = username
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        profile.username = cleaned
    }

    func saveOnboardingProfile(_ data: OnboardingProfileData) {
        onboardingProfile = data

        persistAccountContent()
    }

    func setAIHealthDataSharingEnabled(
        _ enabled: Bool
    ) {
        guard signedIn else {
            aiHealthDataSharingEnabled = false
            return
        }

        let userID = profile.userID
        aiHealthDataSharingEnabled = enabled
        AccountLocalStorage.write(
            enabled,
            name: "aiHealthDataConsent",
            userID: userID,
            defaults: defaults
        )
    }

    func setPersonalizedOfferConsent(_ consent: PersonalizedOfferConsent) {
        guard var profile = onboardingProfile else { return }
        profile.personalizedOfferConsent = consent
        saveOnboardingProfile(profile)
    }

    func setTrainingFocus(_ focus: TrainingFocus?) {
        if var profile = onboardingProfile {
            profile.trainingFocus = focus
            saveOnboardingProfile(profile)
            return
        }

        saveOnboardingProfile(
            OnboardingProfileData(
                dateOfBirth: nil,
                healthSex: nil,
                weightKilograms: nil,
                heightCentimeters: nil,
                maximumHeartRateBPM: nil,
                personalDetailsSource: .none,
                trainingFocus: focus,
                currentGoal: nil,
                interests: [],
                personalizedOfferConsent: .declined
            )
        )
    }

    func setProfileTrainingFocuses(_ focuses: Set<ProfileTrainingFocus>) {
        setTrainingFocus(ProfileTrainingFocus.legacyFocus(focuses))
        if var profile = onboardingProfile {
            profile.trainingFocusIDs = ProfileTrainingFocus.orderedIDs(focuses)
            saveOnboardingProfile(profile)
        }
    }

    func updatePersonalDetails(
        _ basics: HealthProfileBasics,
        source: PersonalDetailsSource,
        fieldSources: ATHLTHHybridHealthProfilePolicy.Sources? = nil
    ) {
        let existing = onboardingProfile
        let updated = OnboardingProfileData(
                dateOfBirth: basics.dateOfBirth,
                healthSex: basics.healthSex,
                weightKilograms: basics.weightKilograms,
                heightCentimeters: basics.heightCentimeters,
                maximumHeartRateBPM: basics.maximumHeartRateBPM,
                maximumHeartRateIsEstimated: basics.maximumHeartRateIsEstimated,
                maximumHeartRateUsesWorkoutPeak: basics.maximumHeartRateUsesWorkoutPeak,
                maximumHeartRateWorkoutID: basics.maximumHeartRateWorkoutID,
                maximumHeartRateWorkoutDate: basics.maximumHeartRateWorkoutDate,
                personalDetailsSource: source,
                healthFieldSources: fieldSources ?? existing?.resolvedHealthFieldSources,
                trainingFocus: existing?.trainingFocus,
                trainingFocusIDs: existing?.trainingFocusIDs,
                currentGoal: existing?.currentGoal,
                interests: existing?.interests ?? [],
                personalizedOfferConsent: existing?.personalizedOfferConsent ?? .notAsked
            )
        guard updated != existing else { return }
        saveOnboardingProfile(updated)
    }



    /// The opted-in auto source follows the most recent 12-month peak.
    /// An older peak expires from the rolling window instead of permanently
    /// keeping a historic high. Manual and age-estimated HRmax never change.
    func adoptHigherWorkoutHeartRatePeak(
        _ peak: ATHLTHWorkoutHeartRatePeak
    ) {
        let now = Date()
        guard var profile = onboardingProfile,
              profile.maximumHeartRateUsesWorkoutPeak == true,
              (100...240).contains(peak.beatsPerMinute),
              ATHLTHWorkoutHeartRatePeakPolicy.isWithinLast12Months(
                workoutDate: peak.workoutDate, asOf: now
              )
        else { return }

        let previousIsRecent = profile.maximumHeartRateWorkoutDate.map {
            ATHLTHWorkoutHeartRatePeakPolicy.isWithinLast12Months(
                workoutDate: $0, asOf: now
            )
        } ?? false

        // With a valid in-window maximum, only higher values can replace
        // it. Once its source falls outside the window, adopt the current
        // peak even if it is lower, as requested for a rolling 12 months.
        guard !previousIsRecent ||
              peak.beatsPerMinute > (profile.maximumHeartRateBPM ?? 0)
        else { return }

        profile.maximumHeartRateBPM = peak.beatsPerMinute
        profile.maximumHeartRateIsEstimated = false
        profile.maximumHeartRateWorkoutID = peak.workoutID
        profile.maximumHeartRateWorkoutDate = peak.workoutDate
        saveOnboardingProfile(profile)
    }

    func mergePersonalDetailsFromAppleHealth(
        _ healthBasics: HealthProfileBasics
    ) {
        guard healthBasics.hasAnyValue else { return }
        let current = onboardingProfile?.healthBasics ?? .empty
        let sources = onboardingProfile?.resolvedHealthFieldSources ?? [:]
        let (values, updatedSources) = ATHLTHHybridHealthProfilePolicy.mergeApple(
            healthBasics, into: current, sources: sources)
        let source: PersonalDetailsSource = updatedSources.values.contains(where: { $0 != .appleHealth }) ? .mixed : .appleHealth
        updatePersonalDetails(values, source: source, fieldSources: updatedSources)
    }

    func applyAccountHealthProfile(_ incoming: HealthProfileBasics) {
        let current = onboardingProfile?.healthBasics ?? .empty
        let sources = onboardingProfile?.resolvedHealthFieldSources ?? [:]
        let (values, updatedSources) = ATHLTHHybridHealthProfilePolicy.mergeAccount(
            incoming, into: current, sources: sources)
        // Preserve local HealthKit integration and its independently acquired values.
        let previous = onboardingProfile?.personalDetailsSource
        let linked = previous == .appleHealth || previous == .mixed
        updatePersonalDetails(values, source: linked ? .mixed : .manual, fieldSources: updatedSources)
    }

    func completeOnboarding() {
        onboardingCompleted = true
        defaults.set(true, forKey: "session.onboardingCompleted")
    }

    func clearAfterAccountDeletion() {
        let deletedID = localAccountID
        if let deletedID {
            // Coach history and generated insights can contain health data.
            // Remove both separately from the regular training-data cleanup.
            ChallengeStore.removeAccountCache(deletedID)
            RecoveryCoachConversationPersistence.delete(userID: deletedID)
            PhoneWorkoutCompletionJournal.remove(userID: deletedID)
            StrengthWorkoutCompletionJournal.remove(userID: deletedID)
            ProfileGearOfflineSnapshot.remove(deletedID)
            RecoveryCoachConsentPreferences.revoke(userID: deletedID)
            RecoveryInsightAIConsentPreferences.removeForDeletedAccount(
                userID: deletedID,
                defaults: defaults
            )
            RecoveryInsightAIConsentPreferences.removeForDeletedAccount(
                userID: deletedID
            )
            for language in ["nb", "en"] {
                let key = "athlth.recoveryAIInsight.\(deletedID.uuidString).\(language)"
                defaults.removeObject(forKey: key)
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        if let deletedID { defaults.set(true, forKey: AccountLocalStorage.key("deleted", userID: deletedID)) }
        clearAfterSignOut()
        if let deletedID {
            try? WorkoutHistoryDatabase.remove(deletedID)
            GoalStore.removeAccountImagesAfterDeletion(deletedID)
            AccountLocalStorage.removeAll(userID: deletedID, defaults: defaults)
            if defaults !== UserDefaults.standard {
                AccountLocalStorage.removeAll(userID: deletedID)
            }
            AccountLocalStorage.write([RunningWorkoutTemplate](), name: "runningLibrary", userID: deletedID, defaults: defaults)
            AccountLocalStorage.write([Exercise](), name: "exerciseLibrary", userID: deletedID, defaults: defaults)
            defaults.set(true, forKey: AccountLocalStorage.key("legacyMigrated", userID: deletedID))
        }
    }

    func clearAfterSignOut() {
        ATHLTHSurfaceCoordinator.clearAccountSurfaces()
        ATHLTHArtworkImage.clearRemoteCache()
        resetAuthenticationState()
        profile = Self.makeSignedOutProfile()
        previewModeEnabled = false
        usernameSeed = profile.displayName
    }

    func resetAuthenticationState() {
        persistAccountContent(immediate: true)
        // Preserve the previous account's unfinished custom workout file,
        // but release its in-process ownership on sign-out.
        ATHLTHManualTimedCapture.switchAccount(nil, defaults: defaults)
        ATHLTHStructuredCaptureAdmission.switchAccount(nil, defaults: defaults)
        localAccountID = nil
        accountPlansLoaded = false
        loadingAccountContent = true
        activePlan = nil
        scheduledPlans = []
        pausedTrainingPlanIDs = []
        deactivatedTrainingPlanIDs = []
        savedRoutes = []
        planTemplates = []
        savedWorkoutTemplates = []
        standalonePlannedSessions = []
        standaloneWorkoutTombstones = []
        pendingAccountPlanDeletions = []
        recordedPlannedWorkoutTimes = [:]
        manuallyCompletedPlanSessions = []
        skippedPlanSessions = []
        linkedHealthWorkoutsByPlanSession = [:]
        pendingCoachPlanProposal = nil
        coachPlanAdaptationHistory = []
        loadingAccountContent = false
        UserDefaults.standard.removeObject(forKey: ATHLTHAppearance.storageKey)
        signedIn = false
        onboardingCompleted = false
        signInMethod = nil
        onboardingProfile = nil
        aiHealthDataSharingEnabled = false
        defaults.removeObject(forKey: "session.signedIn")
        defaults.removeObject(forKey: verifiedOfflineProfileKey)
        defaults.removeObject(forKey: "session.onboardingCompleted")
        defaults.removeObject(forKey: "session.signInMethod")
        defaults.removeObject(forKey: "session.onboardingProfile")
        defaults.removeObject(forKey: "session.usernameSeed")
        defaults.removeObject(forKey: "session.accountCreatedAt")
        defaults.removeObject(forKey: "session.accountRole")
        defaults.removeObject(forKey: "session.subscriptionAccess")
        usernameSeed = ""
        accountCreatedAt = Date()
        currentRole = .user
        backendSubscriptionAccess = .free
        storeEntitlement = nil
        subscriptionAccess = .free
    }

    func isPlanSessionManuallyCompleted(
        planID: UUID,
        sessionID: UUID
    ) -> Bool {
        manuallyCompletedPlanSessions.contains(
            Self.manualCompletionKey(
                planID: planID,
                sessionID: sessionID
            )
        )
    }

    func setPlanSessionManuallyCompleted(
        planID: UUID,
        sessionID: UUID,
        completed: Bool
    ) {
        if completed {
            guard let workout = indexedPlanSession(planID: planID, sessionID: sessionID),
                !workout.isExplicitRestDay else { return }
        }
        let key = Self.manualCompletionKey(
            planID: planID,
            sessionID: sessionID
        )

        if completed {
            manuallyCompletedPlanSessions.insert(key)
            skippedPlanSessions.remove(key)
            ATHLTHClubPlanProgressSync.report(sessionID: sessionID, user: profile.userID, status: "done")
        } else {
            manuallyCompletedPlanSessions.remove(key)
        }

        persistManuallyCompletedPlanSessions()
    }

    func isPlanSessionSkipped(
        planID: UUID,
        sessionID: UUID
    ) -> Bool {
        skippedPlanSessions.contains(
            Self.manualCompletionKey(
                planID: planID,
                sessionID: sessionID
            )
        )
    }

    func setPlanSessionSkipped(
        planID: UUID,
        sessionID: UUID,
        skipped: Bool
    ) {
        let key = Self.manualCompletionKey(
            planID: planID,
            sessionID: sessionID
        )

        if skipped {
            // A stale row, foreign plan ID, or rest day must never create
            // a phantom skipped workout in progress/weekly adherence.
            guard let planned = indexedPlanSession(planID: planID, sessionID: sessionID),
                !planned.isExplicitRestDay else { return }
            skippedPlanSessions.insert(key)
            manuallyCompletedPlanSessions.remove(key)
            ATHLTHClubPlanProgressSync.report(sessionID: sessionID, user: profile.userID, status: "skipped")
        } else {
            skippedPlanSessions.remove(key)
        }

        persistAccountContent()
    }

    /// Links a recorded iPhone workout only to its explicit plan origin.
    /// The persisted HealthKit UUID is required; we never match by date.
    func reconcilePlanLinkedPhoneWorkouts(
        _ phoneHistory: [PhoneWorkout],
        healthWorkouts: [WorkoutSummary]
    ) {
        // Called from the Train view's history/Health observers, including
        // their initial emissions. Avoid disk JSON reads and repeated linear
        // searches when there are no unlinked finished plan workouts.
        let pending = phoneHistory.compactMap { recorded
            -> (planID: UUID, sessionID: UUID, healthID: UUID)? in
            guard recorded.end != nil,
                  let planID = recorded.plannedPlanID,
                  let sessionID = recorded.plannedSessionID,
                  let healthID = recorded.healthID,
                  linkedHealthWorkoutID(planID: planID, sessionID: sessionID) == nil,
                  !isPlanSessionSkipped(planID: planID, sessionID: sessionID) else { return nil }
            return (planID, sessionID, healthID)
        }
        guard !pending.isEmpty, !healthWorkouts.isEmpty else { return }

        let workoutsByID = Dictionary(
            healthWorkouts.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        guard pending.contains(where: { workoutsByID[$0.healthID] != nil })
        else { return }

        let declined = AccountLocalStorage.read(
            Set<String>.self,
            name: "planAutomaticHealthRelinkDeclines",
            userID: profile.userID
        ) ?? []
        for candidate in pending {
            guard !declined.contains(
                Self.manualCompletionKey(
                    planID: candidate.planID, sessionID: candidate.sessionID
                ) + "|" + candidate.healthID.uuidString
            ), let matching = workoutsByID[candidate.healthID] else { continue }
            // The existing linker checks activity and prevents double credit.
            _ = linkHealthWorkout(
                matching,
                toPlan: candidate.planID,
                sessionID: candidate.sessionID
            )
        }
    }

    /// Links a Health workout after explicit selection or a confirmed
    /// plan-origin recording, never based on matching dates.
    @discardableResult
    func linkHealthWorkout(
        _ workout: WorkoutSummary,
        toPlan planID: UUID,
        sessionID: UUID
    ) -> Bool {
        guard let planned = indexedPlanSession(planID: planID, sessionID: sessionID),
              Self.healthWorkout(workout, matches: planned) else {
            return false
        }

        let key = Self.manualCompletionKey(
            planID: planID,
            sessionID: sessionID
        )
        // A Health workout cannot complete two separate plan sessions.
        guard !linkedHealthWorkoutsByPlanSession.contains(
            where: { $0.key != key && $0.value == workout.id }
        ) else {
            return false
        }

        linkedHealthWorkoutsByPlanSession[key] = workout.id
        skippedPlanSessions.remove(key)
        persistAccountContent()
        return true
    }

    func unlinkHealthWorkout(planID: UUID, sessionID: UUID) {
        let key = Self.manualCompletionKey(
            planID: planID, sessionID: sessionID
        )
        guard let linkedID =
            linkedHealthWorkoutsByPlanSession.removeValue(forKey: key)
        else { return }

        // Respect an explicit unlink even when an old iPhone recording
        // still contains the original plan ID and HealthKit UUID.
        var declined = AccountLocalStorage.read(
            Set<String>.self,
            name: "planAutomaticHealthRelinkDeclines",
            userID: profile.userID
        ) ?? []
        declined.insert(key + "|" + linkedID.uuidString)
        AccountLocalStorage.write(
            declined,
            name: "planAutomaticHealthRelinkDeclines",
            userID: profile.userID
        )
        persistAccountContent()
    }

    func linkedHealthWorkoutID(planID: UUID, sessionID: UUID) -> UUID? {
        linkedHealthWorkoutsByPlanSession[
            Self.manualCompletionKey(planID: planID, sessionID: sessionID)
        ]
    }

    /// The first occurrence remains authoritative if legacy data contains
    /// duplicate IDs. Never traverse the entire plan for each visible card.
    private func indexedPlanSession(planID: UUID, sessionID: UUID) -> PlannedSession? {
        guard let plan = trainingPlan(withID: planID) else { return nil }
        let index = planSessionIndexes.value(for: planID) {
            let signpost = ATHLTHPerformance.begin("PlanSessionIndex")
            defer { ATHLTHPerformance.end("PlanSessionIndex", id: signpost) }
            return Dictionary(
                plan.weeks.flatMap(\.days).flatMap(\.sessions).map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
        }
        return index[sessionID]
    }

    func isPlanSessionCompleted(
        planID: UUID,
        sessionID: UUID,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog]
    ) -> Bool {
        // A completion belongs to an existing workout in this exact plan.
        // Stale history or a reused session ID must not credit another plan.
        guard let planned = indexedPlanSession(planID: planID, sessionID: sessionID)
        else { return false }
        guard !planned.isExplicitRestDay else { return false }
        if isPlanSessionSkipped(planID: planID, sessionID: sessionID) {
            return false
        }
        if isPlanSessionManuallyCompleted(planID: planID, sessionID: sessionID) {
            return true
        }
        // Structured workouts launched from a plan are recorded by their
        // original session ID. Credit that recorded completion automatically
        // rather than requiring a second manual completion or Health link.
        if planned.isStructuredWorkout,
           structuredCompletions()
                .contains(where: {
                    $0.sourceWorkoutID == sessionID &&
                    ($0.sourcePlanID == nil || $0.sourcePlanID == planID) &&
                    $0.totalBlockCount > 0 &&
                    $0.completedBlockCount == $0.totalBlockCount
                }) {
            return true
        }
        if strengthHistory.contains(where: {
            $0.isFinished && $0.plannedSessionID == sessionID
        }) {
            return true
        }
        guard let linkedID = linkedHealthWorkoutID(
            planID: planID, sessionID: sessionID
        ) else { return false }
        guard let matchingWorkout = healthWorkouts.first(where: { $0.id == linkedID }) else {
            guard !healthWorkouts.isEmpty else { return true }
            return ATHLTHPlanLinkedCompletionPolicy.staysCompleted(
                plannedDate: planSessionDate(planID: planID, sessionID: sessionID),
                oldestLoaded: healthWorkouts.map(\.startDate).min())
        }
        // A link does not remain a valid completion when the planned workout
        // has since been changed to an incompatible activity.
        return Self.healthWorkout(matchingWorkout, matches: planned)
    }

    /// The day a plan workout belongs to, also when it has no clock time.
    private func planSessionDate(planID: UUID, sessionID: UUID) -> Date? {
        guard let plan = trainingPlan(withID: planID) else { return nil }
        for (weekIndex, week) in plan.weeks.enumerated() {
            for day in week.days {
                guard let workout = day.sessions.first(where: { $0.id == sessionID }) else { continue }
                if let date = workout.scheduledStart { return date }
                return plan.startDate.flatMap {
                    Calendar.current.date(byAdding: .day, value: weekIndex * 7 + max(day.dayIndex - 1, 0), to: $0)
                }
            }
        }
        return nil
    }

    func beginTrainingStatus(for session: PlannedSession) {
        profile.presence = TrainingPresence(
            state: .training,
            workoutTitle: session.title,
            startedAt: Date(),
            visibility: .friends
        )
    }

    func endTrainingStatus() {
        profile.presence = TrainingPresence(
            state: .available,
            workoutTitle: nil,
            startedAt: nil,
            visibility: profile.presence.visibility
        )
    }

    func applyStrengthProgression(
        from workout: StrengthWorkoutLog
    ) {
        guard workout.trackingMode == .advanced,
              workout.isFinished,
              let plannedSessionID = workout.plannedSessionID,
              var plan = activePlan
        else {
            return
        }

        var changed = false

        for weekIndex in plan.weeks.indices {
            for dayIndex in plan.weeks[weekIndex].days.indices {
                guard let sessionIndex = plan.weeks[weekIndex]
                    .days[dayIndex]
                    .sessions
                    .firstIndex(where: { $0.id == plannedSessionID })
                else {
                    continue
                }

                for exerciseLog in workout.exercises {
                    guard let plannedExerciseID = exerciseLog.plannedExerciseID,
                          let plannedIndex = plan.weeks[weekIndex]
                            .days[dayIndex]
                            .sessions[sessionIndex]
                            .exercises
                            .firstIndex(where: { $0.id == plannedExerciseID })
                    else {
                        continue
                    }

                    var planned = plan.weeks[weekIndex]
                        .days[dayIndex]
                        .sessions[sessionIndex]
                        .exercises[plannedIndex]

                    guard let progression = planned.progression,
                          progression.kind != .none,
                          progression.applyWhenAllSetsCompleted,
                          qualifiesForAutomaticProgression(
                              planned: planned,
                              completed: exerciseLog
                          )
                    else {
                        continue
                    }

                    switch progression.kind {
                    case .none:
                        break

                    case .addWeight:
                        guard let current = planned.targetWeightKilograms else {
                            continue
                        }
                        planned.targetWeightKilograms =
                            current + max(progression.amount, 0)

                    case .addReps:
                        let increment = max(
                            Int(progression.amount.rounded()),
                            1
                        )
                        planned.reps = max(
                            (planned.reps ?? 0) + increment,
                            1
                        )

                    case .percentage:
                        guard let current = planned.targetWeightKilograms else {
                            continue
                        }
                        planned.targetWeightKilograms =
                            current * (
                                1 + max(progression.amount, 0) / 100
                            )

                    case .doubleProgression:
                        let minimum = max(
                            progression.minimumReps ?? planned.reps ?? 1,
                            1
                        )
                        let maximum = max(
                            progression.maximumReps ?? minimum,
                            minimum
                        )

                        let achievedMaximum =
                            exerciseLog.sets
                            .filter(\.isCompleted)
                            .allSatisfy {
                                set in

                                if let targetWeight =
                                        planned
                                            .targetWeightKilograms {
                                    return set.completedReps(
                                        atOrAboveWeightKilograms:
                                            targetWeight
                                    ) >= maximum
                                }

                                return
                                    (set.resolvedCompletedReps ?? 0) >=
                                    maximum
                            }

                        if achievedMaximum,
                           let currentWeight = planned.targetWeightKilograms {
                            planned.targetWeightKilograms =
                                currentWeight + max(progression.amount, 0)
                            planned.reps = minimum
                        } else {
                            planned.reps = min(
                                max((planned.reps ?? minimum) + 1, minimum),
                                maximum
                            )
                        }
                    }

                    plan.weeks[weekIndex]
                        .days[dayIndex]
                        .sessions[sessionIndex]
                        .exercises[plannedIndex] = planned
                    changed = true
                }
            }
        }

        guard changed else { return }

        plan.version += 1
        plan.updatedAt = Date()
        activePlan = plan
    }

    private func qualifiesForAutomaticProgression(
        planned: PlannedExercise,
        completed: StrengthExerciseLog
    ) -> Bool {
        // Time- and resistance-based machine work is deliberately excluded
        // from the existing kg/repetition progression engine.
        guard planned.resolvedTargetKind == .reps,
              planned.resolvedLoadKind ==
                .weightKilograms
        else {
            return false
        }

        let completedSets =
            completed.sets.filter(\.isCompleted)

        guard completedSets.count >=
                max(planned.sets, 1)
        else {
            return false
        }

        if let targetWeight =
                planned.targetWeightKilograms,
           let targetReps =
                planned.reps {
            // A split set only qualifies if the planned number of reps was
            // actually completed at or above the planned load. For example,
            // 8 x 10 kg + 2 x 8 kg does not count as 10 x 10 kg.
            return completedSets.allSatisfy {
                $0.completedReps(
                    atOrAboveWeightKilograms:
                        targetWeight
                ) >= targetReps
            }
        }

        if let targetReps = planned.reps {
            guard completedSets.allSatisfy({
                ($0.resolvedCompletedReps ?? 0) >=
                    targetReps
            }) else {
                return false
            }
        }

        if let targetWeight =
                planned.targetWeightKilograms {
            guard completedSets.allSatisfy({
                $0.completedReps(
                    atOrAboveWeightKilograms:
                        targetWeight
                ) > 0
            }) else {
                return false
            }
        }

        return true
    }

    /// Saves to My routes. Call only when the athlete has asked for it.
    func addImportedRoute(_ route: TrainingRoute) {
        var ownedRoute = route
        ownedRoute.ownerID = profile.userID
        ownedRoute.workoutOnly = nil
        var routes = savedRoutes
        // A route that so far only followed a workout moves to My routes.
        routes.removeAll { $0.id == ownedRoute.id && $0.followsWorkoutOnly }
        routes.insert(ownedRoute, at: 0)
        savedRoutes = routes
    }

    func updateSavedRoute(
        _ routeID: UUID,
        title: String? = nil,
        visibility: ProfileVisibility? = nil,
        hideSharedStartNearHome: Bool? = nil,
        hideSharedEndNearHome: Bool? = nil
    ) {
        guard let index = savedRoutes.firstIndex(
            where: { $0.id == routeID }
        ) else {
            return
        }

        if let title {
            let clean = title.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            if !clean.isEmpty {
                savedRoutes[index].title = clean
            }
        }

        if let visibility {
            savedRoutes[index].visibility = visibility
            // Showing a route to others is also a choice to keep it.
            if visibility != .privateOnly { savedRoutes[index].workoutOnly = nil }
        }
        if let hideSharedStartNearHome {
            savedRoutes[index].hideSharedStartNearHome = hideSharedStartNearHome
        }
        if let hideSharedEndNearHome {
            savedRoutes[index].hideSharedEndNearHome = hideSharedEndNearHome
        }
    }

    /// Metadata edits keep the canonical route GPS and leaderboard unchanged.
    func updateSavedRouteMetadata(
        _ routeID: UUID,
        tags: [String],
        surfacePercentages: [String: Int]
    ) {
        guard let index = savedRoutes.firstIndex(where: { $0.id == routeID }),
              savedRoutes[index].ownerID == profile.userID,
              savedRoutes[index].sharedSourceRouteID == nil
        else { return }
        // Publish and persist both metadata fields in one route mutation.
        var updated = savedRoutes[index]
        updated.tags = ATHLTHRouteDetailsPolicy.cleanedTags(tags)
        updated.surfacePercentages =
            ATHLTHRouteDetailsPolicy.cleanedSurfaces(surfacePercentages)
        savedRoutes[index] = updated
    }

    /// Routes the athlete removed on this device must not come back when the
    /// account copy is read again.
    private static let removedRoutesName = "removedRouteIDs.v1"

    private func removedRouteIDs(for userID: UUID) -> Set<UUID> {
        AccountLocalStorage.read(
            Set<UUID>.self, name: Self.removedRoutesName,
            userID: userID, defaults: defaults
        ) ?? []
    }

    /// Which of the account's own routes are missing on this device.
    func missingOwnedRouteIDs(among accountIDs: [UUID]) -> [UUID] {
        let known = Set(savedRoutes.flatMap {
            [$0.id, $0.sharedSourceRouteID].compactMap { $0 }
        }).union(removedRouteIDs(for: profile.userID))
        return accountIDs.filter { !known.contains($0) }
    }

    /// Adds routes back after a new installation or on a second device.
    /// Existing local routes are never replaced.
    func restoreOwnedRoutes(_ routes: [TrainingRoute], ownerID: UUID) {
        guard signedIn, ownerID == profile.userID,
              !trainingStorageRequiresRecovery else { return }
        let own = routes.filter {
            $0.ownerID == ownerID && $0.coordinates.count >= 2
        }
        let missing = Set(missingOwnedRouteIDs(among: own.map(\.id)))
        let restored = own.filter { missing.contains($0.id) }
        guard !restored.isEmpty else { return }
        savedRoutes = (savedRoutes + restored)
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Routes deleted on another phone must not return from the public list.
    func rememberRemovedRoutes(_ ids: [UUID]) {
        let known = removedRouteIDs(for: profile.userID)
        let gone = Set(ids).subtracting(savedRoutes.map(\.id)).subtracting(known)
        guard signedIn, !gone.isEmpty else { return }
        AccountLocalStorage.write(
            known.union(gone), name: Self.removedRoutesName,
            userID: profile.userID, defaults: defaults
        )
    }

    /// Routes and workouts that came from the account, changed or made on
    /// another phone. An existing item keeps its place in the list.
    func storeAccountCopies(routes: [TrainingRoute], workouts: [PlannedSession]) {
        guard signedIn, !trainingStorageRequiresRecovery else { return }
        let ownRoutes = routes.filter { $0.ownerID == profile.userID }
        if !ownRoutes.isEmpty {
            var updated = savedRoutes
            for route in ownRoutes {
                if let index = updated.firstIndex(where: { $0.id == route.id }) {
                    updated[index] = route
                } else {
                    updated.append(route)
                }
            }
            savedRoutes = updated.sorted { $0.createdAt > $1.createdAt }
        }
        guard !workouts.isEmpty else { return }
        for workout in workouts {
            if let index = savedWorkoutTemplates.firstIndex(where: { $0.id == workout.id }) {
                savedWorkoutTemplates[index] = workout
            } else {
                savedWorkoutTemplates.append(workout)
            }
        }
        persistSavedWorkoutTemplates()
    }

    /// Training places and meeting points from the account, by plan or by
    /// single workout. Nothing else in the plan is changed.
    func storeAccountPlaces(_ places: [UUID: ATHLTHAccountPlanPlaces]) {
        guard signedIn, !trainingStorageRequiresRecovery, !places.isEmpty else { return }
        if let plan = activePlan, let own = places[plan.id] {
            let updated = own.applied(to: plan)
            if updated != plan { activePlan = updated }
        }
        scheduledPlans = scheduledPlans.map { plan in places[plan.id]?.applied(to: plan) ?? plan }
        planTemplates = planTemplates.map { plan in places[plan.id]?.applied(to: plan) ?? plan }
        for index in standalonePlannedSessions.indices {
            let workout = standalonePlannedSessions[index]
            guard let own = places[workout.id] else { continue }
            let updated = own.applied(to: workout)
            guard updated != workout else { continue }
            standalonePlannedSessions[index] = updated
            if updated.cancelledAt == nil, recordedTimes(for: updated.id) == nil {
                PlannedWorkoutReminderScheduler.sync(updated)
            }
        }
        persistAccountContent()
    }

    func deleteSavedRoute(_ routeID: UUID) {
        if savedRoutes.contains(where: { $0.id == routeID }) {
            ATHLTHAccountLibraryDeletions.record(.route, routeID, userID: profile.userID, defaults: defaults)
        }
        if savedRoutes.contains(where: {
            $0.id == routeID && $0.ownerID == profile.userID &&
                $0.sharedSourceRouteID == nil
        }) {
            AccountLocalStorage.write(
                removedRouteIDs(for: profile.userID).union([routeID]),
                name: Self.removedRoutesName,
                userID: profile.userID, defaults: defaults
            )
        }
        savedRoutes.removeAll { $0.id == routeID }

        if var plan = activePlan {
            var changed = false

            for weekIndex in plan.weeks.indices {
                for dayIndex in plan.weeks[weekIndex].days.indices {
                    for sessionIndex in plan.weeks[weekIndex]
                        .days[dayIndex]
                        .sessions.indices {
                        if plan.weeks[weekIndex]
                            .days[dayIndex]
                            .sessions[sessionIndex]
                            .routeID == routeID {
                            plan.weeks[weekIndex]
                                .days[dayIndex]
                                .sessions[sessionIndex]
                                .routeID = nil
                            changed = true
                        }
                    }
                }
            }

            if changed {
                plan.version += 1
                plan.updatedAt = Date()
                activePlan = plan
            }
        }

        for planIndex in scheduledPlans.indices {
            var changed = false

            for weekIndex in scheduledPlans[planIndex].weeks.indices {
                for dayIndex in scheduledPlans[planIndex]
                    .weeks[weekIndex]
                    .days.indices {
                    for sessionIndex in scheduledPlans[planIndex]
                        .weeks[weekIndex]
                        .days[dayIndex]
                        .sessions.indices {
                        if scheduledPlans[planIndex]
                            .weeks[weekIndex]
                            .days[dayIndex]
                            .sessions[sessionIndex]
                            .routeID == routeID {
                            scheduledPlans[planIndex]
                                .weeks[weekIndex]
                                .days[dayIndex]
                                .sessions[sessionIndex]
                                .routeID = nil
                            changed = true
                        }
                    }
                }
            }

            if changed {
                scheduledPlans[planIndex].version += 1
                scheduledPlans[planIndex].updatedAt = Date()
            }
        }

        persistScheduledPlans()

        for index in savedWorkoutTemplates.indices {
            if savedWorkoutTemplates[index].routeID == routeID {
                savedWorkoutTemplates[index].routeID = nil
            }
        }

        persistSavedWorkoutTemplates()

        for planIndex in planTemplates.indices {
            for weekIndex in planTemplates[planIndex].weeks.indices {
                for dayIndex in planTemplates[planIndex]
                    .weeks[weekIndex]
                    .days.indices {
                    for sessionIndex in planTemplates[planIndex]
                        .weeks[weekIndex]
                        .days[dayIndex]
                        .sessions.indices {
                        if planTemplates[planIndex]
                            .weeks[weekIndex]
                            .days[dayIndex]
                            .sessions[sessionIndex]
                            .routeID == routeID {
                            planTemplates[planIndex]
                                .weeks[weekIndex]
                                .days[dayIndex]
                                .sessions[sessionIndex]
                                .routeID = nil
                        }
                    }
                }
            }
        }

        persistPlanTemplates()
    }

    var trainingPlans: [TrainingPlan] {
        var plans = scheduledPlans

        if let activePlan {
            plans.removeAll { $0.id == activePlan.id }
            plans.append(activePlan)
        }

        var seen = Set<UUID>()
        return plans
            .filter { seen.insert($0.id).inserted }
            .sorted {
                let lhs = $0.startDate ?? $0.createdAt
                let rhs = $1.startDate ?? $1.createdAt
                return lhs < rhs
            }
    }

    var suggestedTrainingPlanStartDate: Date {
        let calendar = Calendar.current
        var cursor = calendar.startOfDay(for: Date())

        let datedPlans = trainingPlans
            .compactMap { plan -> (Date, Date)? in
                guard let startDate = plan.startDate,
                      let endDate = trainingPlanEndDate(plan)
                else {
                    return nil
                }

                return (
                    calendar.startOfDay(for: startDate),
                    calendar.startOfDay(for: endDate)
                )
            }
            .sorted { $0.0 < $1.0 }

        for (start, end) in datedPlans {
            if end < cursor {
                continue
            }

            if start > cursor {
                break
            }

            cursor = calendar.date(
                byAdding: .day,
                value: 1,
                to: end
            ) ?? cursor
        }

        return cursor
    }

    var nextTrainingPlan: TrainingPlan? {
        let today = Calendar.current.startOfDay(for: Date())

        return trainingPlans
            .filter {
                // A paused/deactivated plan remains saved, but cannot be
                // presented as the next enabled program on Plan overview.
                guard !pausedTrainingPlanIDs.contains($0.id),
                      !deactivatedTrainingPlanIDs.contains($0.id),
                      let startDate = $0.startDate else {
                    return false
                }

                return Calendar.current.startOfDay(for: startDate) > today
            }
            .min {
                ($0.startDate ?? .distantFuture) <
                ($1.startDate ?? .distantFuture)
            }
    }

    func trainingPlan(
        withID planID: UUID
    ) -> TrainingPlan? {
        if activePlan?.id == planID {
            return activePlan
        }

        return scheduledPlans.first { $0.id == planID }
    }

    func trainingPlan(
        containingSessionID sessionID: UUID
    ) -> TrainingPlan? {
        trainingPlans.first { plan in
            plan.weeks.contains { week in
                week.days.contains { day in
                    day.sessions.contains { $0.id == sessionID }
                }
            }
        }
    }

    func trainingPlanEndDate(
        _ plan: TrainingPlan
    ) -> Date? {
        let calendar = Calendar.current

        if let endDate = plan.endDate {
            return calendar.startOfDay(for: endDate)
        }

        guard let startDate = plan.startDate else {
            return nil
        }

        return calendar.date(
            byAdding: .day,
            value: max(plan.weeks.count * 7 - 1, 0),
            to: calendar.startOfDay(for: startDate)
        )
    }

    func trainingPlanStatus(
        _ plan: TrainingPlan,
        referenceDate: Date = Date()
    ) -> TrainingPlanTimingStatus {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: referenceDate)

        guard let rawStart = plan.startDate,
              let rawEnd = trainingPlanEndDate(plan)
        else {
            return activePlan?.id == plan.id
                ? .active
                : .unscheduled
        }

        let start = calendar.startOfDay(for: rawStart)
        let end = calendar.startOfDay(for: rawEnd)

        if today < start {
            return .upcoming
        }

        if today > end {
            return .completed
        }

        return .active
    }

    /// All sessions scheduled on a calendar date, retaining their distinct
    /// session IDs. Used by Watch synchronization and day-level planning.
    func plannedSessions(on date: Date, in plan: TrainingPlan) -> [PlannedSession] {
        let calendar = Calendar.current
        let requestedDay = calendar.startOfDay(for: date)
        let start = plan.startDate.map { calendar.startOfDay(for: $0) }
        var result: [PlannedSession] = []
        for (weekIndex, week) in plan.weeks.enumerated() {
            for day in week.days {
                let fallbackDate = start.flatMap {
                    calendar.date(byAdding: .day,
                        value: weekIndex * 7 + max(day.dayIndex - 1, 0),
                        to: $0)
                } ?? plan.createdAt
                for session in day.sessions {
                    let sessionDate = session.scheduledStart ?? fallbackDate
                    if calendar.isDate(sessionDate, inSameDayAs: requestedDay) {
                        result.append(session)
                    }
                }
            }
        }
        return result.sorted {
            ($0.scheduledStart ?? .distantFuture) <
                ($1.scheduledStart ?? .distantFuture)
        }
    }

    func trainingPlanProgress(
        _ plan: TrainingPlan,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog],
        structuredHistory: [StructuredWorkoutCompletion]? = nil,
        referenceDate: Date = Date()
    ) -> TrainingPlanProgressSnapshot {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: referenceDate)
        let start = plan.startDate.map {
            calendar.startOfDay(for: $0)
        }

        var occurrences: [TrainingPlanSessionOccurrence] = []

        for (weekIndex, week) in plan.weeks.enumerated() {
            for day in week.days {
                for plannedSession in day.sessions {
                    let fallbackDate: Date
                    if let start {
                        fallbackDate =
                            calendar.date(
                                byAdding: .day,
                                value:
                                    weekIndex * 7 +
                                    max(day.dayIndex - 1, 0),
                                to: start
                            ) ?? start
                    } else {
                        fallbackDate = plannedSession.scheduledStart
                            ?? plan.createdAt
                    }

                    occurrences.append(
                        TrainingPlanSessionOccurrence(
                            planID: plan.id,
                            session: plannedSession,
                            date:
                                plannedSession.scheduledStart
                                    .map {
                                        calendar.startOfDay(for: $0)
                                    }
                                    ?? fallbackDate,
                            weekNumber: weekIndex + 1
                        )
                    )
                }
            }
        }

        // Only explicitly linked Health workouts count. Matching a random
        // run to a planned run based on its day/type creates false progress.
        let healthByID = Dictionary(
            uniqueKeysWithValues: healthWorkouts.map { ($0.id, $0) }
        )
        let finishedStrengthSessionIDs = Set(
            strengthHistory.filter(\.isFinished).compactMap(\.plannedSessionID)
        )
        // Keep the overview in sync with isPlanSessionCompleted: the latter
        // already credits completed structured sessions with an explicit origin.
        let finishedStructuredSessionIDs = Set(
            (structuredHistory ?? structuredCompletions())
                .filter {
                    $0.totalBlockCount > 0 &&
                    $0.completedBlockCount == $0.totalBlockCount &&
                    ($0.sourcePlanID == nil || $0.sourcePlanID == plan.id)
                }
                .map(\.sourceWorkoutID)
        )
        let oldestLoaded = healthWorkouts.map(\.startDate).min()
        var completedIDs = Set<UUID>()
        var skippedIDs = Set<UUID>()

        for occurrence in occurrences {
            let planned = occurrence.session

            if isPlanSessionSkipped(
                planID: plan.id,
                sessionID: planned.id
            ) {
                skippedIDs.insert(planned.id)
                continue
            }

            if isPlanSessionManuallyCompleted(
                planID: plan.id,
                sessionID: planned.id
            ) {
                completedIDs.insert(planned.id)
                continue
            }

            if finishedStrengthSessionIDs.contains(planned.id) ||
               (planned.isStructuredWorkout && finishedStructuredSessionIDs.contains(planned.id)) {
                completedIDs.insert(planned.id)
                continue
            }

            if let linked = linkedHealthWorkoutID(
                planID: plan.id,
                sessionID: planned.id
            ) {
                let isCompleted = healthByID[linked].map { Self.healthWorkout($0, matches: planned) }
                    ?? ATHLTHPlanLinkedCompletionPolicy.staysCompleted(
                        plannedDate: occurrence.date, oldestLoaded: oldestLoaded)
                if isCompleted { completedIDs.insert(planned.id) }
            }
        }

        let missed = occurrences
            .filter {
                calendar.startOfDay(for: $0.date) < today &&
                !completedIDs.contains($0.session.id) &&
                !skippedIDs.contains($0.session.id)
            }
            .sorted { $0.date < $1.date }

        let currentWeek: Int
        if let start {
            let dayOffset =
                calendar.dateComponents(
                    [.day],
                    from: start,
                    to: today
                ).day ?? 0

            if dayOffset < 0 {
                currentWeek = 0
            } else {
                currentWeek = min(
                    max(dayOffset / 7 + 1, 1),
                    max(plan.weeks.count, 1)
                )
            }
        } else {
            currentWeek = 0
        }

        return TrainingPlanProgressSnapshot(
            totalSessions: occurrences.count,
            completedSessions: completedIDs.count,
            skippedSessions: skippedIDs.count,
            currentWeek: currentWeek,
            totalWeeks: plan.weeks.count,
            missed: missed
        )
    }

    private static func healthWorkout(
        _ workout: WorkoutSummary,
        matches session: PlannedSession
    ) -> Bool {
        switch session.kind {
        case .running:
            return workout.activity == .running
        case .walking:
            return workout.activity == .walking ||
                workout.activity == .hiking
        case .strength:
            return workout.activity == .strength
        case .mobility:
            return workout.activity == .yoga ||
                workout.activity == .coreTraining
        case .recovery:
            return false
        case .custom:
            return workout.activity == .hiit ||
                workout.activity == .rowing ||
                workout.activity == .cycling ||
                workout.activity == .stairClimbing ||
                workout.activity == .other
        }
    }

    func trainingPlanConflict(
        startDate: Date,
        endDate: Date,
        excludingPlanID: UUID? = nil
    ) -> TrainingPlan? {
        let calendar = Calendar.current
        let candidateStart = calendar.startOfDay(for: startDate)
        let candidateEnd = calendar.startOfDay(for: max(endDate, startDate))

        return trainingPlans.first { plan in
            guard plan.id != excludingPlanID,
                  !pausedTrainingPlanIDs.contains(plan.id),
                  !deactivatedTrainingPlanIDs.contains(plan.id),
                  let rawStart = plan.startDate,
                  let rawEnd = trainingPlanEndDate(plan)
            else {
                return false
            }

            let existingStart = calendar.startOfDay(for: rawStart)
            let existingEnd = calendar.startOfDay(for: rawEnd)

            return candidateStart <= existingEnd &&
                candidateEnd >= existingStart
        }
    }

    func trainingPlanConflict(
        startDate: Date,
        weekCount: Int,
        excludingPlanID: UUID? = nil
    ) -> TrainingPlan? {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: startDate)
        let weeks = min(max(weekCount, 1), 52)
        let end = calendar.date(
            byAdding: .day,
            value: max(weeks * 7 - 1, 0),
            to: start
        ) ?? start

        return trainingPlanConflict(
            startDate: start,
            endDate: end,
            excludingPlanID: excludingPlanID
        )
    }

    /// The plan goes in the calendar. A reusable copy is made only when the
    /// athlete asks for one, never as a side effect.
    @discardableResult
    func addTrainingPlan(
        _ source: TrainingPlan,
        saveToLibrary: Bool = false
    ) -> Bool {
        let isNew = trainingPlan(withID: source.id) == nil
        let plan = normalizedTrainingPlan(source)

        let disabled = isTrainingPlanPaused(plan.id) || isTrainingPlanDeactivated(plan.id)
        if !disabled, let startDate = plan.startDate,
           let endDate = trainingPlanEndDate(plan),
           trainingPlanConflict(
               startDate: startDate,
               endDate: endDate,
               excludingPlanID: plan.id
           ) != nil {
            return false
        }

        if !disabled && trainingPlanStatus(plan) == .active {
            guard activePlan == nil || activePlan?.id == plan.id else {
                return false
            }

            activePlan = plan
            scheduledPlans.removeAll { $0.id == plan.id }
        } else {
            if disabled && activePlan?.id == plan.id { activePlan = nil }
            scheduledPlans.removeAll { $0.id == plan.id }
            scheduledPlans.append(plan)
        }

        pendingAccountPlanDeletions.remove(plan.id)
        persistScheduledPlans()
        refreshActivePlanForToday()
        if isNew && saveToLibrary { savePlanToLibrary(plan) }
        // This also covers complete plans created by Coach or from a template.
        // Only finalized workouts with an actual main phase are indexed.
        ATHLTHWorkoutMainSectionLibrary.captureAll(
            plan.weeks.flatMap(\.days).flatMap(\.sessions),
            userID: profile.userID
        )
        return true
    }

    /// Explicit lifecycle decisions are independent of plan dates. A paused
    /// or deactivated plan must never reappear when the app refreshes Today.
    func isTrainingPlanPaused(_ id: UUID) -> Bool {
        pausedTrainingPlanIDs.contains(id)
    }

    func isTrainingPlanDeactivated(_ id: UUID) -> Bool {
        deactivatedTrainingPlanIDs.contains(id)
    }

    @discardableResult
    func pauseTrainingPlan(_ id: UUID) -> Bool {
        guard trainingPlan(withID: id) != nil else { return false }
        deactivatedTrainingPlanIDs.remove(id)
        pausedTrainingPlanIDs.insert(id)
        if let active = activePlan, active.id == id {
            activePlan = nil
            scheduledPlans.removeAll { $0.id == id }
            scheduledPlans.append(active)
        }
        refreshActivePlanForToday()
        persistScheduledPlans()
        return true
    }

    @discardableResult
    func deactivateTrainingPlan(_ id: UUID) -> Bool {
        guard trainingPlan(withID: id) != nil else { return false }
        pausedTrainingPlanIDs.remove(id)
        deactivatedTrainingPlanIDs.insert(id)
        if let active = activePlan, active.id == id {
            activePlan = nil
            scheduledPlans.removeAll { $0.id == id }
            scheduledPlans.append(active)
        }
        refreshActivePlanForToday()
        persistScheduledPlans()
        return true
    }

    /// Resume/activate an explicitly paused plan. Only one active plan is
    /// allowed and existing overlapping schedules must still be resolved.
    @discardableResult
    func resumeTrainingPlan(_ id: UUID) -> Bool {
        guard let plan = trainingPlan(withID: id) else { return false }
        // A paused program may overlap a newer active program. Reject a
        // conflicting resume instead of silently making two plans active.
        if let start = plan.startDate,
           let end = trainingPlanEndDate(plan),
           trainingPlanConflict(
               startDate: start, endDate: end, excludingPlanID: id
           ) != nil {
            return false
        }
        let wasPaused = pausedTrainingPlanIDs.remove(id) != nil
        let wasDeactivated = deactivatedTrainingPlanIDs.remove(id) != nil
        guard wasPaused || wasDeactivated else { return true }
        refreshActivePlanForToday()
        persistScheduledPlans()
        return true
    }

    func refreshActivePlanForToday(
        referenceDate: Date = Date()
    ) {
        let performanceID = ATHLTHPerformance.begin("RefreshActiveTrainingPlan")
        defer {
            ATHLTHPerformance.end("RefreshActiveTrainingPlan", id: performanceID)
        }
        var plans = trainingPlans.map(normalizedTrainingPlan)
        let activeCandidates = plans.filter {
            !pausedTrainingPlanIDs.contains($0.id) &&
            !deactivatedTrainingPlanIDs.contains($0.id) &&
            trainingPlanStatusWithoutCurrentPlan(
                $0,
                referenceDate: referenceDate
            ) == .active
        }

        let resolvedActive: TrainingPlan?
        if let currentID = activePlan?.id,
           let current = activeCandidates.first(
               where: { $0.id == currentID }
           ) {
            resolvedActive = current
        } else {
            resolvedActive = activeCandidates.max {
                ($0.startDate ?? .distantPast) <
                ($1.startDate ?? .distantPast)
            }
        }

        if let resolvedActive {
            plans.removeAll { $0.id == resolvedActive.id }
        }

        // Only publish genuine plan changes. This method runs on Train
        // entry/foreground; assigning identical @Published values needlessly
        // invalidates Home, Train, Insights and every plan subscriber.
        // The active plan also schedules a full account-content save in didSet.
        if activePlan != resolvedActive {
            activePlan = resolvedActive
        }
        let resolvedScheduled = plans.sorted {
            let lhs = $0.startDate ?? $0.createdAt
            let rhs = $1.startDate ?? $1.createdAt
            return lhs < rhs
        }
        if scheduledPlans != resolvedScheduled {
            scheduledPlans = resolvedScheduled
            persistScheduledPlans()
        }
    }

    func deleteTrainingPlan(
        _ planID: UUID, recordSyncDeletion: Bool = true
    ) {
        if recordSyncDeletion && trainingPlan(withID: planID) != nil {
            pendingAccountPlanDeletions.insert(planID)
            ATHLTHAccountLibraryDeletions.record(.planPlaces, planID, userID: profile.userID, defaults: defaults)
        }
        pausedTrainingPlanIDs.remove(planID)
        deactivatedTrainingPlanIDs.remove(planID)
        if let plan = trainingPlan(withID: planID) {
            for workout in plan.weeks.flatMap(\.days).flatMap(\.sessions) {
                PlannedWorkoutReminderScheduler.cancel(workout.id)
            }
        }
        if activePlan?.id == planID {
            activePlan = nil
        }

        scheduledPlans.removeAll { $0.id == planID }

        let prefix =
            planID.uuidString.lowercased() + "|"
        manuallyCompletedPlanSessions =
            Set(
                manuallyCompletedPlanSessions.filter {
                    !$0.hasPrefix(prefix)
                }
            )
        skippedPlanSessions =
            Set(
                skippedPlanSessions.filter {
                    !$0.hasPrefix(prefix)
                }
            )

        persistScheduledPlans()
        refreshActivePlanForToday()
    }

    @discardableResult
    func duplicateTrainingPlan(
        _ planID: UUID
    ) -> TrainingPlan? {
        guard let source = trainingPlan(withID: planID) else {
            return nil
        }

        let calendar = Calendar.current
        let durationDays = max(source.weeks.count * 7 - 1, 0)
        var proposedStart = calendar.date(
            byAdding: .day,
            value: 1,
            to: trainingPlanEndDate(source) ??
                calendar.startOfDay(for: Date())
        ) ?? calendar.startOfDay(for: Date())
        var proposedEnd = calendar.date(
            byAdding: .day,
            value: durationDays,
            to: proposedStart
        ) ?? proposedStart

        while let conflict = trainingPlanConflict(
            startDate: proposedStart,
            endDate: proposedEnd
        ),
        let conflictEnd = trainingPlanEndDate(conflict) {
            proposedStart = calendar.date(
                byAdding: .day,
                value: 1,
                to: conflictEnd
            ) ?? proposedStart
            proposedEnd = calendar.date(
                byAdding: .day,
                value: durationDays,
                to: proposedStart
            ) ?? proposedStart
        }

        let duplicate = TrainingPlan(
            id: UUID(),
            ownerID: source.ownerID,
            title: "\(source.title) Copy",
            summary: source.summary,
            visibility: .privateOnly,
            version: 1,
            weeks: source.weeks,
            tags: source.tags,
            spotifyPlaylist: source.spotifyPlaylist,
            spotifyAutoplayOnWorkoutStart:
                source.spotifyAutoplayOnWorkoutStart,
            createdAt: Date(),
            updatedAt: Date(),
            startDate: proposedStart,
            endDate: proposedEnd,
            builderProfile: source.builderProfile,
            trainingBlocks: source.trainingBlocks
        )

        guard addTrainingPlan(duplicate) else {
            return nil
        }

        return duplicate
    }

    /// If the athlete actually begins tomorrow's session today, keep its
    /// original ID and workout content and reassign the calendar occurrence.
    /// Opening a preview or merely transferring it to Watch does not call this.
    /// The caller invokes it only after the recording engine has started.
    @discardableResult
    func moveStartedTomorrowWorkoutToToday(
        workoutID: UUID,
        startedAt: Date = Date()
    ) -> Bool {
        let calendar = Calendar.current
        guard calendar.isDateInToday(startedAt) else { return false }

        if let existing = standalonePlannedSessions.first(where: {
            $0.id == workoutID
        }) {
            guard let scheduled = existing.scheduledStart,
                  calendar.isDateInTomorrow(scheduled) else { return false }
            var moved = existing
            moved.scheduledStart = startedAt
            updateStandalonePlannedSession(moved)
            PlannedWorkoutReminderScheduler.cancel(workoutID)
            return true
        }

        let allPlans = ([activePlan].compactMap { $0 } + scheduledPlans)
        guard var plan = allPlans.first(where: { candidate in
            candidate.weeks.contains(where: { week in
                week.days.contains(where: { day in
                    day.sessions.contains(where: { $0.id == workoutID })
                })
            })
        }),
        let original = plan.weeks.flatMap(\.days).flatMap(\.sessions)
            .first(where: { $0.id == workoutID }),
        let scheduled = original.scheduledStart,
        calendar.isDateInTomorrow(scheduled)
        else { return false }

        if movePlanSession(
            planID: plan.id, sessionID: workoutID, to: startedAt
        ) {
            PlannedWorkoutReminderScheduler.cancel(workoutID)
            return true
        }

        // A workout on the very first day of a plan may be started before
        // the plan's start date. Keep the other days and start date intact;
        // the canonical calendar reads scheduledStart for this occurrence.
        var changed = false
        for weekIndex in plan.weeks.indices {
            for dayIndex in plan.weeks[weekIndex].days.indices {
                if let index = plan.weeks[weekIndex].days[dayIndex]
                    .sessions.firstIndex(where: { $0.id == workoutID }) {
                    plan.weeks[weekIndex].days[dayIndex]
                        .sessions[index].scheduledStart = startedAt
                    changed = true
                    break
                }
            }
            if changed { break }
        }
        guard changed else { return false }
        plan.version += 1
        plan.updatedAt = startedAt
        replaceTrainingPlan(plan)
        PlannedWorkoutReminderScheduler.cancel(workoutID)
        return true
    }


    /// Only a confirmed recording start should call this method. It updates
    /// the original session rather than creating a second calendar workout.
    /// An early start on tomorrow's plan first relocates the session to today.
    @discardableResult
    func recordPlannedWorkoutStarted(
        workoutID: UUID,
        startedAt: Date,
        startedOnWatch: Bool
    ) -> Bool {
        let key = workoutID.uuidString
        // Duplicate callbacks for one launch are idempotent. An unfinished
        // workout which was abandoned can be restarted later without keeping
        // the previous attempt's start time forever.
        if let previous = recordedPlannedWorkoutTimes[key] {
            guard previous.endedAt == nil,
                  abs(previous.startedAt.timeIntervalSince(startedAt)) >= 30
            else { return false }
        }

        let original = standalonePlannedSessions.first(where: { $0.id == workoutID })
            ?? ([activePlan].compactMap { $0 } + scheduledPlans)
                .flatMap(\.weeks).flatMap(\.days).flatMap(\.sessions)
                .first(where: { $0.id == workoutID })
        guard let original, !original.isExplicitRestDay,
              original.scheduledStart != nil else { return false }

        if Calendar.current.isDateInTomorrow(original.scheduledStart!) {
            guard moveStartedTomorrowWorkoutToToday(
                workoutID: workoutID, startedAt: startedAt
            ) else { return false }
        }
        guard updateStartedPlannedWorkoutClock(workoutID: workoutID, at: startedAt)
        else { return false }

        recordedPlannedWorkoutTimes[key] = ATHLTHPlannedWorkoutRecordedTimes(
            startedAt: startedAt,
            endedAt: nil,
            startedOnWatch: startedOnWatch
        )
        // Do not acknowledge an account-scoped planned start or cancel its
        // reminder until its calendar timestamp is actually committed.
        guard checkpointTrainingContent() else { return false }
        PlannedWorkoutReminderScheduler.cancel(workoutID)
        return true
    }

    /// Keeps the exact session ID and its planned recipe; the displayed
    /// calendar time becomes the real recorded start, never an estimate.
    @discardableResult
    private func updateStartedPlannedWorkoutClock(
        workoutID: UUID,
        at startedAt: Date
    ) -> Bool {
        if let index = standalonePlannedSessions.firstIndex(
            where: { $0.id == workoutID }
        ) {
            var session = standalonePlannedSessions[index]
            session.scheduledStart = startedAt
            updateStandalonePlannedSession(session)
            return true
        }

        let candidates = ([activePlan].compactMap { $0 } + scheduledPlans)
        guard var plan = candidates.first(where: {
            $0.weeks.flatMap(\.days).flatMap(\.sessions)
                .contains(where: { $0.id == workoutID })
        }) else { return false }

        var found = false
        for wi in plan.weeks.indices {
            for di in plan.weeks[wi].days.indices {
                if let index = plan.weeks[wi].days[di].sessions.firstIndex(
                    where: { $0.id == workoutID }
                ) {
                    plan.weeks[wi].days[di].sessions[index].scheduledStart =
                        startedAt
                    found = true
                    break
                }
            }
            if found { break }
        }
        guard found else { return false }
        plan.version += 1
        plan.updatedAt = Date()
        replaceTrainingPlan(plan)
        return true
    }

    func recordedTimes(for workoutID: UUID) -> ATHLTHPlannedWorkoutRecordedTimes? {
        recordedPlannedWorkoutTimes[workoutID.uuidString]
    }

    /// A finish is recorded only against an actual started session ID.
    /// No duration target, planned end or same-title activity may populate it.
    @discardableResult
    func recordPlannedWorkoutFinished(
        workoutID: UUID,
        recordedStart: Date,
        endedAt: Date
    ) -> Bool {
        let key = workoutID.uuidString
        guard var timing = recordedPlannedWorkoutTimes[key],
              endedAt >= recordedStart,
              abs(timing.startedAt.timeIntervalSince(recordedStart)) < 180,
              timing.endedAt == nil else { return false }
        // HealthKit/Watch carries the authoritative start if it differs by a
        // few seconds from the phone's remote-launch acknowledgement.
        if timing.startedAt != recordedStart {
            guard updateStartedPlannedWorkoutClock(
                workoutID: workoutID, at: recordedStart
            ) else { return false }
            timing.startedAt = recordedStart
        }
        timing.endedAt = endedAt
        recordedPlannedWorkoutTimes[key] = timing
        ATHLTHClubPlanProgressSync.report(sessionID: workoutID, user: profile.userID, status: "done")
        // Watch/HealthKit retains its own recorded workout independently.
        // This receipt describes only the local planned-session timing.
        return checkpointTrainingContent()
    }

    /// Watch completion has no mandatory calendar ID on older builds.
    /// Match by a real source ID, or by a single pending Watch start within
    /// three minutes of the Watch's own recorded start. Never use title only.
    func recordPlannedWatchWorkoutFinished(_ result: WatchWorkoutResult) {
        // A queued Watch result belongs to the account that actually
        // recorded it. Re-check at calendar mutation time: the user may
        // have changed accounts after the transport was first validated.
        // Unknown-owner legacy results must not claim the new account.
        guard ATHLTHWatchWorkoutOwnershipPolicy.canApply(
            resultOwnerID: result.accountOwnerID,
            signedInUserID: profile.userID
        ) else { return }

        let explicitIDs = [
            result.plannedCalendarSessionID,
            result.structuredWorkoutSourceID,
            result.strengthSnapshot?.workoutID
        ].compactMap { $0 }
        if let matchedID = explicitIDs.first(where: {
            recordedPlannedWorkoutTimes[$0.uuidString] != nil
        }) {
            _ = recordPlannedWorkoutFinished(
                workoutID: matchedID,
                recordedStart: result.startedAt,
                endedAt: result.endedAt
            )
            return
        }
        // Starting from Watch Today does not run the iPhone start callback.
        // A Watch completion containing an exact saved workout ID supplies
        // both authoritative times even when the phone was offline.
        if let plannedID = explicitIDs.first(where: { id in
            standalonePlannedSessions.contains(where: { $0.id == id }) ||
            ([activePlan].compactMap { $0 } + scheduledPlans)
                .flatMap(\.weeks).flatMap(\.days).flatMap(\.sessions)
                .contains(where: { $0.id == id })
        }) {
            if recordPlannedWorkoutStarted(
                workoutID: plannedID,
                startedAt: result.startedAt,
                startedOnWatch: true
            ) {
                _ = recordPlannedWorkoutFinished(
                    workoutID: plannedID,
                    recordedStart: result.startedAt,
                    endedAt: result.endedAt
                )
                return
            }
        }
        // Missing exact planned IDs may use the strict legacy time+sport
        // match. A PRESENT but unknown ID is stronger negative evidence:
        // never finish a nearby unrelated scheduled activity after an
        // offline Watch replay, plan deletion or account transition.
        guard ATHLTHWatchPlannedCompletionIdentityPolicy.allowsLegacyTimeMatch(
            calendarSessionID: result.plannedCalendarSessionID,
            structuredSourceID: result.structuredWorkoutSourceID
        ) else { return }

        let candidates = recordedPlannedWorkoutTimes.compactMap {
            (key, timing) -> UUID? in
            guard timing.startedOnWatch, timing.endedAt == nil,
                  abs(timing.startedAt.timeIntervalSince(result.startedAt)) < 180,
                  let id = UUID(uuidString: key)
            else { return nil }
            let planned = standalonePlannedSessions.first(where: { $0.id == id })
                ?? ([activePlan].compactMap { $0 } + scheduledPlans)
                    .flatMap(\.weeks).flatMap(\.days).flatMap(\.sessions)
                    .first(where: { $0.id == id })
            guard let planned,
                  ATHLTHWorkoutCaptureAdmission.matchesCompletedWatchKind(
                      planned, actual: result.kind
                  ) else { return nil }
            return id
        }
        guard candidates.count == 1, let matchedID = candidates.first else {
            return
        }
        _ = recordPlannedWorkoutFinished(
            workoutID: matchedID,
            recordedStart: result.startedAt,
            endedAt: result.endedAt
        )
    }

    @discardableResult
    func movePlanSession(
        planID: UUID,
        sessionID: UUID,
        to targetDate: Date
    ) -> Bool {
        guard var plan = trainingPlan(withID: planID),
              let startDate = plan.startDate
        else {
            return false
        }

        var movedSession: PlannedSession?
        var sourceWeekIndex: Int?
        var sourceDayIndex: Int?

        outerLoop:
        for weekIndex in plan.weeks.indices {
            for dayIndex in plan.weeks[weekIndex].days.indices {
                if let sessionIndex =
                    plan.weeks[weekIndex]
                        .days[dayIndex]
                        .sessions
                        .firstIndex(
                            where: { $0.id == sessionID }
                        ) {
                    movedSession =
                        plan.weeks[weekIndex]
                            .days[dayIndex]
                            .sessions[sessionIndex]
                    sourceWeekIndex = weekIndex
                    sourceDayIndex = dayIndex
                    break outerLoop
                }
            }
        }

        guard var movedSession,
              let sourceWeekIndex,
              let sourceDayIndex
        else {
            return false
        }

        let calendar = Calendar.current
        let start =
            calendar.startOfDay(for: startDate)
        let target =
            calendar.startOfDay(for: targetDate)
        let dayOffset =
            calendar.dateComponents(
                [.day],
                from: start,
                to: target
            ).day ?? -1

        guard dayOffset >= 0 else {
            return false
        }

        let targetWeekIndex = dayOffset / 7
        guard plan.weeks.indices.contains(targetWeekIndex)
        else {
            return false
        }

        // Plan day indexes count from the plan's start date, not
        // the calendar weekday. A plan can start on any weekday.
        let targetDayNumber = (dayOffset % 7) + 1
        guard let targetDayIndex =
                plan.weeks[targetWeekIndex]
                    .days
                    .firstIndex(
                        where: {
                            $0.dayIndex == targetDayNumber
                        }
                    )
        else {
            return false
        }

        plan.weeks[sourceWeekIndex]
            .days[sourceDayIndex]
            .sessions
            .removeAll { $0.id == sessionID }

        // Preserve the athlete's selected start time when rescheduling.
        // A previously unscheduled session uses the standard 18:00 time.
        let clock = movedSession.scheduledStart.map {
            calendar.dateComponents([.hour, .minute, .second], from: $0)
        }
        movedSession.scheduledStart = calendar.date(
            bySettingHour: clock?.hour ?? 18,
            minute: clock?.minute ?? 0,
            second: clock?.second ?? 0,
            of: target
        ) ?? target
        plan.weeks[targetWeekIndex]
            .days[targetDayIndex]
            .sessions
            .append(movedSession)

        setPlanSessionSkipped(
            planID: planID,
            sessionID: sessionID,
            skipped: false
        )

        plan.version += 1
        plan.updatedAt = Date()
        replaceTrainingPlan(plan)
        ATHLTHClubPlanProgressSync.report(
            sessionID: sessionID, user: profile.userID, status: "moved", movedTo: target)
        return true
    }

    @discardableResult
    func updateTrainingPlan(
        planID: UUID,
        title: String,
        summary: String,
        visibility: ProfileVisibility,
        tags: [String],
        startDate: Date,
        weekCount: Int
    ) -> Bool {
        guard var plan = trainingPlan(withID: planID) else {
            return false
        }

        let cleanTitle = title.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !cleanTitle.isEmpty else {
            return false
        }

        let resolvedWeekCount = min(max(weekCount, 1), 52)
        let currentWeekCount = plan.weeks.count

        if resolvedWeekCount > currentWeekCount {
            for number in (currentWeekCount + 1)...resolvedWeekCount {
                plan.weeks.append(makeEmptyWeek(number: number))
            }
        } else if resolvedWeekCount < currentWeekCount {
            // Never silently discard programmed sessions when changing the
            // plan duration in Settings. Athletes can remove populated weeks
            // through the planner's explicit week-removal confirmation.
            let removedWeeks = plan.weeks.dropFirst(resolvedWeekCount)
            guard removedWeeks.allSatisfy({ week in
                week.days.allSatisfy(\.sessions.isEmpty)
            }) else {
                return false
            }
            plan.weeks = Array(
                plan.weeks.prefix(resolvedWeekCount)
            )
        }

        let start = Calendar.current.startOfDay(for: startDate)
        let end = Calendar.current.date(
            byAdding: .day,
            value: max(resolvedWeekCount * 7 - 1, 0),
            to: start
        ) ?? start

        if trainingPlanConflict(
            startDate: start,
            endDate: end,
            excludingPlanID: plan.id
        ) != nil {
            return false
        }

        plan.title = cleanTitle
        plan.summary = summary.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        plan.visibility = visibility
        plan.tags = tags
            .map {
                $0.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                .lowercased()
            }
            .filter { !$0.isEmpty }
        plan.startDate = start
        plan.endDate = end
        plan.updatedAt = Date()
        plan.version += 1

        replaceTrainingPlan(plan)
        return true
    }

    @discardableResult
    func setTrainingPlanWeekCount(
        planID: UUID,
        weekCount: Int
    ) -> Bool {
        guard let plan = trainingPlan(withID: planID) else {
            return false
        }

        return updateTrainingPlan(
            planID: planID,
            title: plan.title,
            summary: plan.summary,
            visibility: plan.visibility,
            tags: plan.tags,
            startDate:
                plan.startDate ??
                Calendar.current.startOfDay(for: Date()),
            weekCount: weekCount
        )
    }

    @discardableResult
    func updateTrainingPlanMetadata(
        planID: UUID,
        title: String,
        summary: String,
        visibility: ProfileVisibility,
        tags: [String],
        startDate: Date
    ) -> Bool {
        guard let plan = trainingPlan(withID: planID) else {
            return false
        }

        return updateTrainingPlan(
            planID: planID,
            title: title,
            summary: summary,
            visibility: visibility,
            tags: tags,
            startDate: startDate,
            weekCount: plan.weeks.count
        )
    }

    private func replaceTrainingPlan(
        _ source: TrainingPlan
    ) {
        let plan = normalizedTrainingPlan(source)

        if activePlan?.id == plan.id {
            activePlan = plan
        } else if let index = scheduledPlans.firstIndex(
            where: { $0.id == plan.id }
        ) {
            scheduledPlans[index] = plan
        } else {
            scheduledPlans.append(plan)
        }

        refreshLinkedLibraryCopy(plan)
        persistScheduledPlans()
        refreshActivePlanForToday()
        // Covers direct calendar edits and copied workouts as well as the
        // dedicated Add Session editor, without adding a save button.
        ATHLTHWorkoutMainSectionLibrary.captureAll(
            plan.weeks.flatMap(\.days).flatMap(\.sessions),
            userID: profile.userID
        )
    }

    private func normalizedTrainingPlan(
        _ source: TrainingPlan
    ) -> TrainingPlan {
        var plan = source
        let calendar = Calendar.current

        guard let startDate = plan.startDate else {
            plan.endDate = nil
            return plan
        }

        let start = calendar.startOfDay(for: startDate)
        plan.startDate = start

        if let endDate = plan.endDate {
            plan.endDate = max(
                calendar.startOfDay(for: endDate),
                start
            )
        } else {
            plan.endDate = calendar.date(
                byAdding: .day,
                value: max(plan.weeks.count * 7 - 1, 0),
                to: start
            )
        }

        return plan
    }

    private func trainingPlanStatusWithoutCurrentPlan(
        _ plan: TrainingPlan,
        referenceDate: Date
    ) -> TrainingPlanTimingStatus {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: referenceDate)

        guard let rawStart = plan.startDate,
              let rawEnd = trainingPlanEndDate(plan)
        else {
            return .unscheduled
        }

        let start = calendar.startOfDay(for: rawStart)
        let end = calendar.startOfDay(for: rawEnd)

        if today < start {
            return .upcoming
        }

        if today > end {
            return .completed
        }

        return .active
    }

    private func migrateLegacyTrainingPlanIfNeeded() {
        guard var plan = activePlan else {
            return
        }

        if plan.startDate == nil {
            plan.startDate = Calendar.current.startOfDay(for: Date())
        }

        plan = normalizedTrainingPlan(plan)
        activePlan = plan
        scheduledPlans.removeAll { $0.id == plan.id }
        persistScheduledPlans()
    }

    @discardableResult
    func createTrainingPlan(
        title: String,
        summary: String,
        weekCount: Int,
        startDate: Date?,
        endDate: Date? = nil,
        visibility: ProfileVisibility = .privateOnly
    ) -> TrainingPlan? {
        let resolvedWeekCount = min(max(weekCount, 1), 52)
        let resolvedStart = Calendar.current.startOfDay(
            for: startDate ?? Date()
        )
        let resolvedEnd = endDate.map {
            Calendar.current.startOfDay(for: max($0, resolvedStart))
        } ?? Calendar.current.date(
            byAdding: .day,
            value: max(resolvedWeekCount * 7 - 1, 0),
            to: resolvedStart
        )

        let plan = TrainingPlan(
            id: UUID(),
            ownerID: profile.userID,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "My Training Plan"
                : title.trimmingCharacters(in: .whitespacesAndNewlines),
            summary: summary.trimmingCharacters(in: .whitespacesAndNewlines),
            visibility: visibility,
            version: 1,
            weeks: (1...resolvedWeekCount).map(makeEmptyWeek),
            tags: [],
            createdAt: Date(),
            updatedAt: Date(),
            startDate: resolvedStart,
            endDate: resolvedEnd
        )

        guard addTrainingPlan(plan) else {
            return nil
        }

        return plan
    }

    @discardableResult
    func createConfiguredTrainingPlan(
        title: String,
        summary: String,
        weekCount: Int,
        startDate: Date?,
        endDate: Date? = nil,
        visibility: ProfileVisibility = .privateOnly,
        builderProfile: TrainingPlanBuilderProfile,
        seedSuggestedWeek: Bool,
        structuredWorkoutsByDay: [Int: ATHLTHPlanStructuredWorkoutBlueprint] = [:],
        weekDayEdits: [Int: ATHLTHPlanWeekDayEdit] = [:],
        saveToLibrary: Bool = false
    ) -> TrainingPlan? {
        let resolvedWeekCount =
            min(max(weekCount, 1), 52)
        let resolvedStart =
            Calendar.current.startOfDay(
                for: startDate ?? Date()
            )
        let resolvedEnd =
            endDate.map {
                Calendar.current.startOfDay(
                    for: max($0, resolvedStart)
                )
            } ??
            Calendar.current.date(
                byAdding: .day,
                value:
                    max(
                        resolvedWeekCount * 7 - 1,
                        0
                    ),
                to: resolvedStart
            )

        // The setup screen chooses real calendar weekdays (Monday = 1).
        // Stored plan days are offsets from the program's first date.
        // Translate only when creating the plan; all existing week views
        // then read and render the same relative day-index convention.
        func dayOffset(for weekday: Int) -> Int {
            ATHLTHTrainingPlanSchedule.relativeDayIndex(
                forCalendarWeekday: weekday, planStart: resolvedStart
            )
        }
        func calendarWeekday(for dayOffset: Int) -> Int {
            ATHLTHTrainingPlanSchedule.calendarWeekdayIndex(
                forRelativeDayIndex: dayOffset, planStart: resolvedStart
            )
        }
        let normalizedDays =
            Array(Set(builderProfile.preferredDayIndexes
                .filter { (1...7).contains($0) }
                .map { dayOffset(for: $0) }))
                .sorted()
        let targetDays =
            normalizedDays.isEmpty
                ? [1, 3, 5]
                : normalizedDays
        let pattern =
            builderProfile
                .primaryFocus?
                .suggestedWorkoutPattern ??
            [.strength, .running]

        func suggestedTitle(
            kind: WorkoutKind,
            slot: Int
        ) -> String {
            switch kind {
            case .strength:
                if builderProfile.primaryFocus ==
                    .hypertrophy {
                    let names = [
                        ATHLTHLocalization.choose(
                            english: "Upper body",
                            norwegian: "Overkropp"
                        ),
                        ATHLTHLocalization.choose(
                            english: "Lower body",
                            norwegian: "Underkropp"
                        ),
                        ATHLTHLocalization.choose(
                            english: "Full body",
                            norwegian: "Helkropp"
                        )
                    ]
                    return names[
                        slot % names.count
                    ]
                }

                return ATHLTHLocalization.choose(
                    english:
                        "Strength \(Character(UnicodeScalar(65 + (slot % 4))!))",
                    norwegian:
                        "Styrke \(Character(UnicodeScalar(65 + (slot % 4))!))"
                )

            case .running:
                let names = [
                    ATHLTHLocalization.choose(
                        english: "Easy run",
                        norwegian: "Rolig løp"
                    ),
                    ATHLTHLocalization.choose(
                        english: "Intervals",
                        norwegian: "Intervaller"
                    ),
                    ATHLTHLocalization.choose(
                        english: "Long run",
                        norwegian: "Langtur"
                    )
                ]
                return names[
                    slot % names.count
                ]

            case .walking:
                return ATHLTHLocalization.choose(
                    english: "Walk",
                    norwegian: "Gåtur"
                )

            case .mobility:
                return ATHLTHLocalization.choose(
                    english: "Mobility",
                    norwegian: "Mobilitet"
                )

            case .recovery:
                return ATHLTHLocalization.choose(
                    english: "Active recovery",
                    norwegian: "Aktiv restitusjon"
                )

            case .custom:
                return ATHLTHLocalization.choose(
                    english: "Workout",
                    norwegian: "Treningsøkt"
                )
            }
        }

        func makeSession(
            kind: WorkoutKind,
            slot: Int,
            dayIndex: Int
        ) -> PlannedSession {
            let duration: Int
            let distance: Double?
            // Only add editable suggestions when the user requested a muscle
            // priority and explicitly chose the suggested week structure.
            let suggestedExercises: [PlannedExercise]
            if kind == .strength,
               let primaryMuscle = builderProfile.priorityMuscles.first {
                suggestedExercises = FocusedMuscleExerciseSuggestions.makeExercises(
                    for: primaryMuscle,
                    sessionIndex: slot
                )
            } else {
                suggestedExercises = []
            }

            // Simple plans use the duration chosen in the three-question
            // flow. Advanced plans retain their per-activity defaults.
            let simpleDuration = builderProfile.mode == .basic
                ? builderProfile.weeklyTimeBudgetMinutes.map {
                    max(5, min(180, $0 / max(targetDays.count, 1)))
                }
                : nil

            switch kind {
            case .running:
                duration = simpleDuration ?? 45
                distance = nil
            case .walking:
                duration = simpleDuration ?? 45
                distance = nil
            case .strength:
                duration = simpleDuration ?? 55
                distance = nil
            case .mobility:
                duration = simpleDuration ?? 25
                distance = nil
            case .recovery:
                duration = simpleDuration ?? 30
                distance = nil
            case .custom:
                duration = simpleDuration ?? 45
                distance = nil
            }

            let calendarDay = calendarWeekday(for: dayIndex)
            let specifiedTitle = builderProfile
                .preferredWorkoutTitlesByDay?[calendarDay]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let chosenTitle = specifiedTitle.flatMap { $0.isEmpty ? nil : $0 }
                ?? suggestedTitle(kind: kind, slot: slot)
            let chosenDuration = builderProfile
                .preferredWorkoutMinutesByDay?[calendarDay]
                .map { min(max($0, 5), 240) } ?? duration

            return PlannedSession(
                id: UUID(),
                title: chosenTitle,
                kind: kind,
                scheduledStart: nil,
                durationMinutes: chosenDuration,
                targetDistanceKilometers:
                    distance,
                targetPaceSecondsPerKilometer:
                    nil,
                routeID: nil,
                exercises: suggestedExercises,
                notes: nil,
                runningWorkout: nil
            )
        }

        var weeks =
            (1...resolvedWeekCount)
                .map(makeEmptyWeek)

        if seedSuggestedWeek {
            for weekIndex in weeks.indices {
                for (
                    slot,
                    dayIndex
                ) in targetDays.enumerated() {
                    guard
                        let actualDayIndex =
                            weeks[weekIndex]
                                .days
                                .firstIndex(
                                    where: {
                                        $0.dayIndex ==
                                        dayIndex
                                    }
                                )
                    else {
                        continue
                    }

                    let kind: WorkoutKind
                    if builderProfile.mode == .basic,
                       let kinds = builderProfile.simpleWorkoutKinds,
                       !kinds.isEmpty {
                        kind = kinds[(weekIndex * targetDays.count + slot) % kinds.count]
                    } else {
                        kind = builderProfile.preferredWorkoutKindsByDay?[
                            calendarWeekday(for: dayIndex)
                        ]
                            ?? pattern[slot % max(pattern.count, 1)]
                    }

                    weeks[weekIndex]
                        .days[actualDayIndex]
                        .sessions = [
                            makeSession(
                                kind: kind,
                                slot: slot,
                                dayIndex: dayIndex
                            )
                        ]
                }
            }
        }

        if builderProfile.mode == .advanced {
            let scheduledBlueprints = Dictionary(
                uniqueKeysWithValues: structuredWorkoutsByDay.map {
                    (dayOffset(for: $0.key), $0.value)
                }
            )
            ATHLTHPlanStructuredWorkoutBlueprint.apply(
                scheduledBlueprints,
                to: &weeks
            )
            ATHLTHPlanWeekDayEdit.apply(
                weekDayEdits, to: &weeks, startDate: resolvedStart
            )
        }

        let trimmedSummary =
            summary
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
        let fallbackSummary =
            [
                builderProfile.primaryFocus?.title,
                builderProfile.goal?.title
            ]
            .compactMap { $0 }
            .joined(separator: " · ")

        let plan = TrainingPlan(
            id: UUID(),
            ownerID: profile.userID,
            title:
                title
                    .trimmingCharacters(
                        in: .whitespacesAndNewlines
                    )
                    .isEmpty
                    ? ATHLTHLocalization.choose(
                        english: "My Training Plan",
                        norwegian: "Min treningsplan"
                    )
                    : title
                        .trimmingCharacters(
                            in: .whitespacesAndNewlines
                        ),
            summary:
                trimmedSummary.isEmpty
                    ? fallbackSummary
                    : trimmedSummary,
            visibility: visibility,
            version: 1,
            weeks: weeks,
            tags: [],
            createdAt: Date(),
            updatedAt: Date(),
            startDate: resolvedStart,
            endDate: resolvedEnd,
            builderProfile: builderProfile
        )

        guard addTrainingPlan(plan, saveToLibrary: saveToLibrary) else {
            return nil
        }

        return plan
    }

    /// Commit the existing builder's edit draft without scheduling a copy.
    /// Unchanged occurrences and their legacy metadata retain their original IDs.
    @discardableResult
    func saveEditedTrainingPlan(
        original: TrainingPlan,
        reusable: Bool,
        originalAnchor: Date,
        title: String,
        summary: String,
        visibility: ProfileVisibility,
        startDate: Date,
        weekCount: Int,
        builderProfile: TrainingPlanBuilderProfile?,
        initialEdits: [Int: ATHLTHPlanWeekDayEdit],
        edits: [Int: ATHLTHPlanWeekDayEdit]
    ) -> Bool {
        let current = reusable
            ? planTemplates.first(where: { $0.id == original.id })
            : trainingPlan(withID: original.id)
        guard var plan = current, plan == original,
              plan.ownerID == profile.userID,
              (1...52).contains(weekCount),
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }

        let calendar = Calendar.current
        let oldStart = calendar.startOfDay(for: originalAnchor)
        let newStart = reusable ? oldStart : calendar.startOfDay(for: startDate)
        let timelineChanged = newStart != oldStart || weekCount != original.weeks.count
        let end = timelineChanged
            ? calendar.date(byAdding: .day, value: weekCount * 7 - 1, to: newStart) ?? newStart
            : original.endDate ?? calendar.date(byAdding: .day, value: weekCount * 7 - 1, to: newStart) ?? newStart
        if !reusable, !isTrainingPlanPaused(plan.id), !isTrainingPlanDeactivated(plan.id),
           trainingPlanConflict(startDate: newStart, endDate: end, excludingPlanID: plan.id) != nil {
            return false
        }
        // Shortening must be deliberate: clear future workouts first, and never
        // discard completed weeks or an existing training block silently.
        if weekCount < original.weeks.count {
            guard original.weeks.dropFirst(weekCount).allSatisfy({ week in
                week.days.allSatisfy { $0.sessions.isEmpty }
            }), (original.trainingBlocks ?? []).allSatisfy({ $0.endWeek <= weekCount }) else { return false }
        }

        let oldWeekday = (calendar.component(.weekday, from: oldStart) + 5) % 7 + 1
        let newWeekday = (calendar.component(.weekday, from: newStart) + 5) % 7 + 1
        let today = calendar.startOfDay(for: Date())
        var revised: [TrainingPlanWeek] = []
        var removedIDs: Set<UUID> = []
        let originalsByID = Dictionary(original.weeks.flatMap(\.days).flatMap(\.sessions).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let originalBlueprints = initialEdits.values.flatMap {
            [$0.detailedWorkout].compactMap { $0 } + ($0.additionalDetailedWorkouts ?? [])
        }
        let draftIDs = edits.filter { $0.key <= weekCount * 7 && $0.value.isRestDay != true && $0.value.removeAllWorkouts != true }.values.flatMap {
            ([$0.detailedWorkout].compactMap { $0 } + ($0.additionalDetailedWorkouts ?? [])).compactMap(\.sourceSessionID)
        }
        let occurrenceCounts = Dictionary(draftIDs.map { ($0, 1) }, uniquingKeysWith: +)
        for weekIndex in 0..<weekCount {
            let oldWeek = original.weeks.indices.contains(weekIndex) ? original.weeks[weekIndex] : nil
            var week = oldWeek ?? makeEmptyWeek(number: weekIndex + 1)
            var days: [TrainingPlanDay] = []
            for offset in 1...7 {
                let weekday = (newWeekday + offset - 2) % 7 + 1
                let oldOffset = (weekday - oldWeekday + 7) % 7 + 1
                let oldDay = oldWeek?.days.first(where: { $0.dayIndex == oldOffset })
                guard var day = oldDay ?? week.days.first(where: { $0.dayIndex == offset }) else { return false }
                day.dayIndex = offset
                let key = weekIndex * 7 + weekday
                let oldEdit = initialEdits[key]
                let edit = edits[key]
                let previous = oldDay?.sessions ?? []
                let oldDate = calendar.date(byAdding: .day, value: weekIndex * 7 + oldOffset - 1, to: oldStart) ?? oldStart
                let newDate = calendar.date(byAdding: .day, value: weekIndex * 7 + offset - 1, to: newStart) ?? newStart
                let moved = !reusable && oldDate != newDate
                let changed = edit != oldEdit
                // Preserve history and recorded occurrences even if a user
                // changes the start date or requests a Coach rewrite.
                if !reusable, (changed || moved), !previous.isEmpty,
                   oldDate < today || previous.contains(where: {
                       isPlanSessionManuallyCompleted(planID: plan.id, sessionID: $0.id) ||
                       isPlanSessionSkipped(planID: plan.id, sessionID: $0.id) ||
                       linkedHealthWorkoutID(planID: plan.id, sessionID: $0.id) != nil
                   }) { return false }
                if !reusable, changed, newDate < today { return false }

                var workouts = previous
                if changed {
                    let blueprints = [edit?.detailedWorkout].compactMap { $0 } +
                        (edit?.additionalDetailedWorkouts ?? [])
                    workouts = []
                    var used: Set<UUID> = []
                    if edit?.isRestDay == true {
                        if let rest = previous.first(where: { $0.isExplicitRestDay }) {
                            workouts = [rest]
                        } else {
                            var rest = PlannedSession(id: UUID(),
                                title: ATHLTHLocalization.choose(english: "Rest day", norwegian: "Hviledag"),
                                kind: .recovery, scheduledStart: nil, durationMinutes: nil,
                                targetDistanceKilometers: nil, targetPaceSecondsPerKilometer: nil,
                                routeID: nil, exercises: [], notes: nil)
                            rest.workoutCategory = "rest_day"
                            workouts = [rest]
                        }
                    } else if edit?.removeAllWorkouts != true {
                        for blueprint in blueprints {
                            let localSource = previous.first { $0.id == blueprint.sourceSessionID && !used.contains($0.id) }
                            let movedSource = blueprint.sourceSessionID.flatMap { id in
                                occurrenceCounts[id] == 1 && !used.contains(id) ? originalsByID[id] : nil
                            }
                            let source = localSource ?? movedSource
                            let oldBlueprint = source.flatMap { existing in
                                originalBlueprints.first { $0.sourceSessionID == existing.id }
                            }
                            var recipe = blueprint
                            recipe.startMinuteOfDay = oldBlueprint?.startMinuteOfDay
                            let sameRecipe = source != nil && oldBlueprint == recipe
                            let sameClock = oldBlueprint?.startMinuteOfDay == blueprint.startMinuteOfDay
                            guard sameRecipe || blueprint.isValid else { return false }
                            var workout = sameRecipe ? source! : blueprint.applying(to: source)
                            if let source { used.insert(source.id) }
                            if !sameRecipe || !sameClock || moved || localSource == nil {
                                if let minute = blueprint.startMinuteOfDay, (0..<1440).contains(minute) {
                                    workout.scheduledStart = calendar.date(byAdding: .minute, value: minute, to: newDate)
                                } else { workout.scheduledStart = nil }
                            }
                            if edit?.trainingPlace != oldEdit?.trainingPlace || source == nil {
                                workout.plannedTrainingPlace = edit?.trainingPlace
                            }
                            workouts.append(workout)
                        }
                    }
                }
                if moved && !changed {
                    workouts = workouts.map { source in
                        var workout = source
                        if let date = source.scheduledStart {
                            let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
                            workout.scheduledStart = calendar.date(bySettingHour: parts.hour ?? 0,
                                minute: parts.minute ?? 0, second: parts.second ?? 0, of: newDate)
                        }
                        return workout
                    }
                }
                removedIDs.formUnion(Set(previous.map(\.id)).subtracting(workouts.map(\.id)))
                day.sessions = workouts
                days.append(day)
            }
            week.days = days
            revised.append(week)
        }

        plan.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        plan.summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        plan.visibility = visibility
        plan.builderProfile = builderProfile
        plan.weeks = revised
        if !reusable {
            plan.startDate = newStart
            if timelineChanged { plan.endDate = end }
        }
        // A template remains unscheduled even when its virtual dates are used
        // to render the builder. Its document ID and library position stay put.
        guard plan != original else { return true }
        plan.version += 1
        plan.updatedAt = Date()
        if reusable {
            guard let index = planTemplates.firstIndex(where: { $0.id == plan.id }) else { return false }
            planTemplates[index] = plan
            persistPlanTemplates()
        } else {
            let retained = plan.weeks.flatMap(\.days).flatMap(\.sessions)
            for id in removedIDs.subtracting(retained.map(\.id)) { PlannedWorkoutReminderScheduler.cancel(id) }
            replaceTrainingPlan(plan)
            if !isTrainingPlanPaused(plan.id) && !isTrainingPlanDeactivated(plan.id) {
                for workout in retained where originalsByID[workout.id] != workout {
                    PlannedWorkoutReminderScheduler.sync(workout)
                }
            }
        }
        return true
    }

    @discardableResult
    func fillEmptyDaysFromGeneratedProgram(
        _ generated: TrainingPlan,
        expectedPlanID: UUID? = nil,
        expectedVersion: Int? = nil
    ) -> Bool {
        guard var current = activePlan,
              expectedPlanID == nil || current.id == expectedPlanID,
              expectedVersion == nil || current.version == expectedVersion
        else { return false }

        // Complete is strictly additive inside the original plan window.
        // Match explicit week/day numbers; never truncate, extend or shift it.
        for weekIndex in current.weeks.indices {
            guard let generatedWeek = generated.weeks.first(where: {
                $0.weekNumber == current.weeks[weekIndex].weekNumber
            }) else { continue }
            for dayIndex in current.weeks[weekIndex].days.indices {
                guard current.weeks[weekIndex].days[dayIndex].sessions.isEmpty,
                      let generatedDay = generatedWeek.days.first(where: {
                          $0.dayIndex == current.weeks[weekIndex].days[dayIndex].dayIndex
                      })
                else { continue }
                current.weeks[weekIndex].days[dayIndex].sessions = generatedDay.sessions
            }
        }
        current.updatedAt = Date()
        current.version += 1
        activePlan = current
        return true
    }

    @discardableResult
    func stageCoachPlanProposal(
        _ proposal: CoachPlanChangeProposal
    ) -> Bool {
        guard let plan = trainingPlan(withID: proposal.planID),
              proposal.status == .proposed,
              proposal.isStillValid(for: plan)
        else {
            return false
        }

        pendingCoachPlanProposal = proposal
        persistAccountContent()
        return true
    }

    func dismissCoachPlanProposal() {
        pendingCoachPlanProposal = nil
        persistAccountContent()
    }

    @discardableResult
    func applyCoachPlanProposal(
        _ proposal: CoachPlanChangeProposal,
        healthWorkouts: [WorkoutSummary] = [],
        strengthHistory: [StrengthWorkoutLog] = []
    ) -> Bool {
        guard var plan = trainingPlan(withID: proposal.planID),
              proposal.status == .proposed,
              proposal.isStillValid(for: plan),
              pendingCoachPlanProposal == proposal,
              proposal.changes.count == 1
        else {
            return false
        }

        let before = plan
        var didChange = false

        func dayLocation(for date: Date) -> (week: Int, day: Int)? {
            guard let startDate = plan.startDate else { return nil }
            let calendar = Calendar.current
            let start = calendar.startOfDay(for: startDate)
            let target = calendar.startOfDay(for: date)
            guard ATHLTHTrainingPlanSchedule.contains(target, start: start, end: plan.endDate,
                      weekCount: plan.weeks.count, calendar: calendar),
                  let offset = calendar.dateComponents([.day], from: start, to: target).day
            else {
                return nil
            }

            let weekNumber = (offset / 7) + 1
            let dayIndex = (offset % 7) + 1
            guard let weekIndex = plan.weeks.firstIndex(
                where: { $0.weekNumber == weekNumber }
            ),
            let resolvedDayIndex = plan.weeks[weekIndex].days.firstIndex(
                where: { $0.dayIndex == dayIndex }
            )
            else {
                return nil
            }

            return (weekIndex, resolvedDayIndex)
        }

        func sessionLocation(
            _ sessionID: UUID
        ) -> (week: Int, day: Int, session: Int)? {
            for weekIndex in plan.weeks.indices {
                for dayIndex in plan.weeks[weekIndex].days.indices {
                    if let sessionIndex = plan.weeks[weekIndex]
                        .days[dayIndex]
                        .sessions
                        .firstIndex(where: { $0.id == sessionID }) {
                        return (weekIndex, dayIndex, sessionIndex)
                    }
                }
            }
            return nil
        }

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var changedWorkoutID: UUID?
        for change in proposal.changes {
            guard change.kind == .moveWorkout || change.kind == .adjustDuration,
                  let workoutID = change.sessionID,
                  let location = sessionLocation(workoutID),
                  let sourceDate = change.sourceDate,
                  let source = dayLocation(for: sourceDate),
                  source.week == location.week, source.day == location.day,
                  calendar.startOfDay(for: sourceDate) >= today else { return false }
            let current = plan.weeks[location.week].days[location.day].sessions[location.session]
            guard !current.isExplicitRestDay, current.cancelledAt == nil, current.trainTogetherMode == nil,
                  current.scheduledStart.map({ calendar.isDate($0, inSameDayAs: sourceDate) }) ?? true,
                  recordedTimes(for: workoutID) == nil,
                  linkedHealthWorkoutID(planID: plan.id, sessionID: workoutID) == nil,
                  !isPlanSessionSkipped(planID: plan.id, sessionID: workoutID),
                  !isPlanSessionCompleted(planID: plan.id, sessionID: workoutID,
                    healthWorkouts: healthWorkouts, strengthHistory: strengthHistory)
            else { return false }
            changedWorkoutID = workoutID
            switch change.kind {
            case .moveWorkout:
                guard let sessionID = change.sessionID,
                      let targetDate = change.targetDate,
                      let source = sessionLocation(sessionID),
                      let target = dayLocation(for: targetDate),
                      target.week == source.week, target.day != source.day,
                      ATHLTHCoachAdaptationPolicy.permitsCoachMove(to: targetDate, in: plan, calendar: calendar),
                      calendar.startOfDay(for: targetDate) > calendar.startOfDay(for: sourceDate),
                      !ATHLTHCoachAdaptationPolicy.occupiedDates(in: plan, calendar: calendar)
                        .contains(calendar.startOfDay(for: targetDate)),
                      plan.weeks[target.week].days[target.day].sessions.isEmpty
                else { return false }

                var session = plan.weeks[source.week]
                    .days[source.day]
                    .sessions.remove(at: source.session)

                if let scheduledStart = session.scheduledStart {
                    let calendar = Calendar.current
                    let components = calendar.dateComponents(
                        [.hour, .minute, .second],
                        from: scheduledStart
                    )
                    session.scheduledStart = calendar.date(
                        bySettingHour: components.hour ?? 8,
                        minute: components.minute ?? 0,
                        second: components.second ?? 0,
                        of: targetDate
                    )
                }

                plan.weeks[target.week]
                    .days[target.day]
                    .sessions.append(session)
                didChange = true

            case .replaceWorkout:
                guard let sessionID = change.sessionID,
                      let location = sessionLocation(sessionID)
                else { continue }

                if let replacementTitle = change.replacementTitle?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                   !replacementTitle.isEmpty {
                    plan.weeks[location.week]
                        .days[location.day]
                        .sessions[location.session]
                        .title = replacementTitle
                }
                if let duration = change.durationMinutes {
                    plan.weeks[location.week]
                        .days[location.day]
                        .sessions[location.session]
                        .durationMinutes = min(max(duration, 10), 240)
                }
                if let note = change.intensityNote?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                   !note.isEmpty {
                    plan.weeks[location.week]
                        .days[location.day]
                        .sessions[location.session]
                        .notes = note
                }
                didChange = true

            case .adjustDuration:
                guard let sessionID = change.sessionID,
                      let duration = change.durationMinutes,
                      let location = sessionLocation(sessionID)
                else { continue }

                guard let adjusted = ATHLTHCoachAdaptationPolicy.shorter(current, minutes: duration) else { return false }
                plan.weeks[location.week].days[location.day].sessions[location.session] = adjusted
                didChange = true

            case .adjustIntensity:
                guard let sessionID = change.sessionID,
                      let note = change.intensityNote?
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                      !note.isEmpty,
                      let location = sessionLocation(sessionID)
                else { continue }

                let existing = plan.weeks[location.week]
                    .days[location.day]
                    .sessions[location.session]
                    .notes?
                    .trimmingCharacters(in: .whitespacesAndNewlines)

                plan.weeks[location.week]
                    .days[location.day]
                    .sessions[location.session]
                    .notes = [existing, "Coach: \(note)"]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n\n")
                didChange = true

            case .addRecovery:
                guard let targetDate = change.targetDate,
                      let target = dayLocation(for: targetDate)
                else { continue }

                let session = PlannedSession(
                    id: UUID(),
                    title: {
                        let value = change.replacementTitle?
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        return (value?.isEmpty == false) ? value! : "Recovery"
                    }(),
                    kind: .recovery,
                    scheduledStart: nil,
                    durationMinutes: min(
                        max(change.durationMinutes ?? 25, 10),
                        90
                    ),
                    targetDistanceKilometers: nil,
                    targetPaceSecondsPerKilometer: nil,
                    routeID: nil,
                    exercises: [],
                    notes: change.intensityNote ?? change.reason
                )
                plan.weeks[target.week]
                    .days[target.day]
                    .sessions.append(session)
                didChange = true

            case .removeWorkout:
                guard let sessionID = change.sessionID,
                      let location = sessionLocation(sessionID)
                else { continue }

                plan.weeks[location.week]
                    .days[location.day]
                    .sessions.remove(at: location.session)
                didChange = true
            }
        }

        guard didChange else {
            return false
        }

        plan.updatedAt = Date()
        plan.version += 1

        var acceptedProposal = proposal
        acceptedProposal.status = .accepted
        let record = CoachPlanAdaptationRecord(
            proposal: acceptedProposal,
            planBefore: before,
            planAfter: plan
        )

        replaceTrainingPlan(plan)
        if let changedWorkoutID,
           let workout = plan.weeks.flatMap(\.days).flatMap(\.sessions).first(where: { $0.id == changedWorkoutID }) {
            PlannedWorkoutReminderScheduler.sync(workout)
        }
        pendingCoachPlanProposal = nil
        coachPlanAdaptationHistory.insert(record, at: 0)
        coachPlanAdaptationHistory = Array(
            coachPlanAdaptationHistory.prefix(12)
        )
        persistAccountContent()
        return true
    }

    @discardableResult
    func revertCoachPlanAdaptation(
        _ recordID: UUID
    ) -> Bool {
        guard let index = coachPlanAdaptationHistory.firstIndex(
            where: { $0.id == recordID }
        ),
        coachPlanAdaptationHistory[index].revertedAt == nil
        else {
            return false
        }

        let record = coachPlanAdaptationHistory[index]
        guard let current = trainingPlan(withID: record.planAfter.id),
              current.version == record.planAfter.version
        else {
            return false
        }

        var restored = record.planBefore
        restored.updatedAt = Date()
        restored.version = current.version + 1

        var revertedProposal = record.proposal
        revertedProposal.status = .reverted
        coachPlanAdaptationHistory[index].proposal = revertedProposal
        coachPlanAdaptationHistory[index].revertedAt = Date()

        replaceTrainingPlan(restored)
        if let id = record.proposal.changes.first?.sessionID,
           let original = restored.weeks.flatMap(\.days).flatMap(\.sessions).first(where: { $0.id == id }) {
            PlannedWorkoutReminderScheduler.sync(original)
        }
        persistAccountContent()
        return true
    }

    func addWeekToTrainingPlan(
        planID: UUID
    ) {
        guard let plan = trainingPlan(withID: planID) else {
            return
        }

        _ = setTrainingPlanWeekCount(
            planID: planID,
            weekCount: min(plan.weeks.count + 1, 52)
        )
    }

    /// Athlete-confirmed recovery adjustment; recompute and check the
    /// selected session again before saving. No automatic changes.
    @discardableResult
    func applyRecoveryAdjustment(
        planID: UUID,
        workoutID: UUID,
        expectedVersion: Int,
        energy: Int?,
        readiness: RecoveryReadinessSummary?,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog]
    ) -> Bool {
        guard var plan = trainingPlan(withID: planID),
              plan.version == expectedVersion else { return false }

        let all = plan.weeks.flatMap(\.days).flatMap(\.sessions)
        let completed = Set(all.compactMap { workout -> UUID? in
            isPlanSessionCompleted(
                planID: planID, sessionID: workout.id,
                healthWorkouts: healthWorkouts,
                strengthHistory: strengthHistory
            ) ? workout.id : nil
        })
        let skipped = Set(all.compactMap { workout -> UUID? in
            isPlanSessionSkipped(planID: planID, sessionID: workout.id)
                ? workout.id : nil
        })
        guard let proposed = ATHLTHTrainRecoveryAdvisor.proposals(
            plan: plan,
            completedIDs: completed,
            skippedIDs: skipped,
            strengthHistory: strengthHistory,
            selfReportedEnergy: energy,
            readiness: readiness
        ).first(where: { $0.workoutID == workoutID }) else { return false }

        for weekIndex in plan.weeks.indices {
            for dayIndex in plan.weeks[weekIndex].days.indices {
                guard let workoutIndex = plan.weeks[weekIndex].days[dayIndex]
                    .sessions.firstIndex(where: { $0.id == workoutID }) else { continue }
                plan.weeks[weekIndex].days[dayIndex].sessions[workoutIndex] =
                    proposed.proposedSession
                plan.version += 1
                plan.updatedAt = Date()
                replaceTrainingPlan(plan)
                return true
            }
        }
        return false
    }

    /// Revert exactly the automatically adjusted exercises, but never
    /// overwrite later manual edits or completed training.
    @discardableResult
    func undoRecoveryAdjustment(
        planID: UUID,
        workoutID: UUID,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog]
    ) -> Bool {
        guard var plan = trainingPlan(withID: planID),
              !isPlanSessionSkipped(planID: planID, sessionID: workoutID),
              !isPlanSessionCompleted(
                planID: planID, sessionID: workoutID,
                healthWorkouts: healthWorkouts,
                strengthHistory: strengthHistory
              ) else { return false }
        let today = Calendar.current.startOfDay(for: Date())
        for weekIndex in plan.weeks.indices {
            for dayIndex in plan.weeks[weekIndex].days.indices {
                let day = plan.weeks[weekIndex].days[dayIndex]
                guard let workoutIndex = day.sessions.firstIndex(where: {
                    $0.id == workoutID
                }), let scheduled = ATHLTHTrainRecoveryAdvisor.scheduledDay(
                    for: day.sessions[workoutIndex], week: plan.weeks[weekIndex].weekNumber,
                    day: day.dayIndex, plan: plan
                ), scheduled >= today else { continue }
                guard let workout = ATHLTHTrainRecoveryAdvisor.restoringOriginal(day.sessions[workoutIndex]) else { return false }
                plan.weeks[weekIndex].days[dayIndex]
                    .sessions[workoutIndex] = workout
                plan.version += 1
                plan.updatedAt = Date()
                replaceTrainingPlan(plan)
                return true
            }
        }
        return false
    }

    /// Commit a single athlete-approved suggestion against the latest plan.
    /// Rebuild evidence and completion state before the atomic write.
    @discardableResult
    func applySuggestedTrainingLoad(
        planID: UUID,
        workoutID: UUID,
        exerciseID: UUID,
        expectedVersion: Int,
        expectedBeforeLoad: Double,
        approvedIncreaseKg: Double,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog]
    ) -> Bool {
        guard var plan = trainingPlan(withID: planID),
              plan.version == expectedVersion,
              approvedIncreaseKg.isFinite,
              (0.5...5).contains(approvedIncreaseKg) else { return false }

        let workouts = plan.weeks.flatMap(\.days).flatMap(\.sessions)
        let completedIDs = Set(workouts.compactMap { workout -> UUID? in
            isPlanSessionCompleted(
                planID: planID, sessionID: workout.id,
                healthWorkouts: healthWorkouts, strengthHistory: strengthHistory
            ) ? workout.id : nil
        })
        let skippedIDs = Set(workouts.compactMap { workout -> UUID? in
            isPlanSessionSkipped(planID: planID, sessionID: workout.id)
                ? workout.id : nil
        })
        let suggestions = ATHLTHTrainProgressionCoach.suggestions(
            plan: plan, strengthHistory: strengthHistory,
            completedSessionIDs: completedIDs, skippedSessionIDs: skippedIDs,
            increaseKg: approvedIncreaseKg
        )
        guard let suggestion = suggestions.first(where: {
            $0.workoutID == workoutID && $0.exerciseID == exerciseID
        }),
              abs(suggestion.beforeLoad - expectedBeforeLoad) < 0.001,
              let location = plan.weeks.indices.compactMap({
                weekIndex -> (Int, Int, Int)? in
                for dayIndex in plan.weeks[weekIndex].days.indices {
                    let day = plan.weeks[weekIndex].days[dayIndex]
                    if let workoutIndex = day.sessions.firstIndex(where: {
                        $0.id == workoutID
                    }) {
                        return (weekIndex, dayIndex, workoutIndex)
                    }
                }
                return nil
              }).first
        else { return false }

        let (weekIndex, dayIndex, workoutIndex) = location
        let original = plan.weeks[weekIndex].days[dayIndex].sessions[workoutIndex]
        guard let adjusted = ATHLTHTrainProgressionCoach.updatingWorkout(original, exerciseID: exerciseID, transform: {
            ATHLTHTrainProgressionCoach.adjustedExercise($0, increaseKg: approvedIncreaseKg)
        }) else { return false }
        plan.weeks[weekIndex].days[dayIndex].sessions[workoutIndex] = adjusted
        plan.version += 1
        plan.updatedAt = Date()
        replaceTrainingPlan(plan)
        return true
    }

    /// Apply only a user-approved repetition increase to one upcoming
    /// strength exercise. Rebuild evidence and check the current plan version
    /// before committing; no completed session or other exercise is modified.
    @discardableResult
    func applySuggestedTrainingRepetitions(
        planID: UUID,
        workoutID: UUID,
        exerciseID: UUID,
        expectedVersion: Int,
        expectedBeforeReps: Int,
        approvedReps: Int,
        approvedRange: ATHLTHCoachStrengthRepetitionVolume.RepRange,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog]
    ) -> Bool {
        guard var plan = trainingPlan(withID: planID),
              plan.version == expectedVersion,
              approvedReps == expectedBeforeReps + 1 else { return false }

        let workouts = plan.weeks.flatMap(\.days).flatMap(\.sessions)
        let completed = Set(workouts.compactMap { workout -> UUID? in
            isPlanSessionCompleted(
                planID: planID, sessionID: workout.id,
                healthWorkouts: healthWorkouts,
                strengthHistory: strengthHistory
            ) ? workout.id : nil
        })
        let skipped = Set(workouts.compactMap { workout -> UUID? in
            isPlanSessionSkipped(planID: planID, sessionID: workout.id)
                ? workout.id : nil
        })
        let suggestions = ATHLTHTrainProgressionCoach.repetitionSuggestions(
            plan: plan,
            strengthHistory: strengthHistory,
            completedSessionIDs: completed,
            skippedSessionIDs: skipped,
            range: approvedRange
        )
        guard suggestions.contains(where: {
            $0.workoutID == workoutID &&
            $0.exerciseID == exerciseID &&
            $0.beforeReps == expectedBeforeReps &&
            $0.proposedReps == approvedReps
        }) else { return false }

        for weekIndex in plan.weeks.indices {
            for dayIndex in plan.weeks[weekIndex].days.indices {
                guard let workoutIndex = plan.weeks[weekIndex].days[dayIndex]
                    .sessions.firstIndex(where: { $0.id == workoutID })
                else { continue }
                let original = plan.weeks[weekIndex].days[dayIndex].sessions[workoutIndex]
                guard let updated = ATHLTHTrainProgressionCoach.updatingWorkout(original, exerciseID: exerciseID, transform: {
                    ATHLTHTrainProgressionCoach.adjustedExerciseRepetitions($0,
                        expectedReps: expectedBeforeReps, approvedReps: approvedReps, range: approvedRange)
                }) else { return false }
                plan.weeks[weekIndex].days[dayIndex].sessions[workoutIndex] = updated
                plan.version += 1
                plan.updatedAt = Date()
                replaceTrainingPlan(plan)
                return true
            }
        }
        return false
    }

    /// Apply only the currently previewed version. Completion is recalculated
    /// at save time rather than relying on a stale UI snapshot.
    @discardableResult
    func applyTrainingBlockProgression(
        planID: UUID,
        blockID: UUID,
        expectedVersion: Int,
        expectedWorkoutIDs: Set<UUID>,
        rule: TrainingBlockProgressionRule,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog]
    ) -> TrainingBlockProgressionEngine.Summary? {
        guard let plan = trainingPlan(withID: planID),
              plan.version == expectedVersion else { return nil }
        let workouts = plan.weeks.flatMap(\.days).flatMap(\.sessions)
        let protected = Set(workouts.compactMap { workout -> UUID? in
            if isPlanSessionSkipped(planID: planID, sessionID: workout.id) ||
               isPlanSessionCompleted(
                   planID: planID,
                   sessionID: workout.id,
                   healthWorkouts: healthWorkouts,
                   strengthHistory: strengthHistory
               ) {
                return workout.id
            }
            return nil
        })
        guard let result = TrainingBlockProgressionEngine.prepare(
            plan: plan,
            blockID: blockID,
            rule: rule,
            protectedSessionIDs: protected
        ), result.summary.hasChanges,
        Set(result.summary.changes.map(\.workoutID)) == expectedWorkoutIDs
        else { return nil }

        var updated = result.plan
        updated.version += 1
        updated.updatedAt = Date()
        replaceTrainingPlan(updated)
        return result.summary
    }

    /// Adds or updates a named, non-overlapping training block. A block is
    /// descriptive metadata; it never rewrites scheduled or completed sessions.
    @discardableResult
    func saveTrainingPlanBlock(planID: UUID, block: TrainingPlanBlock) -> Bool {
        guard var plan = trainingPlan(withID: planID) else { return false }
        var proposed = block
        proposed.title = proposed.title.trimmingCharacters(in: .whitespacesAndNewlines)
        proposed.goal = proposed.goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !proposed.title.isEmpty,
              proposed.title.count <= 80,
              proposed.goal.count <= 500,
              proposed.startWeek >= 1,
              proposed.endWeek >= proposed.startWeek,
              proposed.endWeek <= plan.weeks.count
        else { return false }

        var blocks = plan.trainingBlocks ?? []
        guard !blocks.contains(where: {
            $0.id != proposed.id &&
            proposed.startWeek <= $0.endWeek &&
            proposed.endWeek >= $0.startWeek
        }) else { return false }

        if let existingIndex = blocks.firstIndex(where: { $0.id == proposed.id }) {
            blocks[existingIndex] = proposed
        } else {
            blocks.append(proposed)
        }
        blocks.sort {
            $0.startWeek == $1.startWeek
                ? $0.endWeek < $1.endWeek
                : $0.startWeek < $1.startWeek
        }
        plan.trainingBlocks = blocks
        plan.version += 1
        plan.updatedAt = Date()
        replaceTrainingPlan(plan)
        return true
    }

    /// Removing a training block removes only its annotation and goal.
    @discardableResult
    func removeTrainingPlanBlock(planID: UUID, blockID: UUID) -> Bool {
        guard var plan = trainingPlan(withID: planID),
              var blocks = plan.trainingBlocks,
              blocks.contains(where: { $0.id == blockID })
        else { return false }

        blocks.removeAll(where: { $0.id == blockID })
        plan.trainingBlocks = blocks.isEmpty ? nil : blocks
        plan.version += 1
        plan.updatedAt = Date()
        replaceTrainingPlan(plan)
        return true
    }

    /// Changes only the planning label and phase; completed workouts,
    /// individual sets, and future prescriptions are not recalculated.
    @discardableResult
    func configureTrainingWeek(
        planID: UUID,
        weekID: UUID,
        title: String,
        phase: TrainingWeekStrengthPhase?
    ) -> Bool {
        guard var plan = trainingPlan(withID: planID),
              let index = plan.weeks.firstIndex(where: { $0.id == weekID })
        else { return false }

        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 80 else { return false }
        plan.weeks[index].title = clean
        plan.weeks[index].strengthPhase = phase
        plan.version += 1
        plan.updatedAt = Date()
        replaceTrainingPlan(plan)
        return true
    }

    /// Fill only empty, future days using a selected week as the template.
    /// Original sessions and completion IDs are never replaced.
    @discardableResult
    func copyTrainingWeekToEmptyDays(
        planID: UUID,
        sourceWeekID: UUID,
        scope: TrainingWeekCopyScope,
        progression: TrainingWeekProgressionMode = .unchanged
    ) -> TrainingWeekCopySummary? {
        guard let plan = trainingPlan(withID: planID),
              let result = TrainingWeekTemplateEngine.copy(
                  plan: plan,
                  sourceWeekID: sourceWeekID,
                  scope: scope,
                  progression: progression
              )
        else {
            return nil
        }

        var updated = result.plan
        updated.version += 1
        updated.updatedAt = Date()
        replaceTrainingPlan(updated)
        return result.summary
    }

    func removeWeekFromTrainingPlan(
        planID: UUID,
        weekID: UUID
    ) {
        guard var plan = trainingPlan(withID: planID),
              plan.weeks.count > 1,
              let index = plan.weeks.firstIndex(
                where: { $0.id == weekID }
              )
        else {
            return
        }

        for day in plan.weeks[index].days {
            for workout in day.sessions {
                PlannedWorkoutReminderScheduler.cancel(workout.id)
            }
        }
        plan.weeks.remove(at: index)

        for weekIndex in plan.weeks.indices {
            plan.weeks[weekIndex].weekNumber = weekIndex + 1
            plan.weeks[weekIndex].title = "Week \(weekIndex + 1)"
        }

        if let startDate = plan.startDate {
            plan.endDate = Calendar.current.date(
                byAdding: .day,
                value: max(plan.weeks.count * 7 - 1, 0),
                to: Calendar.current.startOfDay(for: startDate)
            )
        }

        plan.updatedAt = Date()
        plan.version += 1
        replaceTrainingPlan(plan)
    }

    func addStandalonePlannedSession(
        _ session: PlannedSession
    ) {
        guard session.scheduledStart != nil else {
            return
        }

        standalonePlannedSessions.removeAll {
            $0.id == session.id
        }
        standaloneWorkoutTombstones.remove(session.id)
        storeHeldRoutes(for: session)
        standalonePlannedSessions.append(session)
        PlannedWorkoutReminderScheduler.sync(session)
        standalonePlannedSessions.sort {
            ($0.scheduledStart ?? .distantFuture) <
            ($1.scheduledStart ?? .distantFuture)
        }
        persistAccountContent()
        ATHLTHWorkoutMainSectionLibrary.capture(session, userID: profile.userID)
    }

    /// Apply organizer-approved revisions to the calendar copies of guests.
    /// Approval messages are the source of truth: proposals alone never mutate
    /// a saved workout. Keep the recipient's device, gear and music private.
    func syncApprovedSharedWorkouts(
        from messages: [DirectMessageRecord]
    ) {
        guard !standalonePlannedSessions.isEmpty else { return }
        let decisions = messages
            .filter {
                $0.attachmentKind == .workout &&
                $0.shareVersion == 5 &&
                $0.deletedAt == nil
            }
            .sorted { $0.createdAt > $1.createdAt }
        var changed = false

        for index in standalonePlannedSessions.indices {
            let existing = standalonePlannedSessions[index]
            guard let ownerID = existing.sharedSourceOwnerID,
                  let sourceID = existing.sharedSourceSessionID
            else { continue }

            // A direct organizer update/cancellation (v6) supersedes older
            // proposal approvals (v5), including on repeated inbox refreshes.
            if messages.contains(where: {
                $0.attachmentKind == .workout &&
                $0.shareVersion == 6 &&
                $0.senderID == ownerID &&
                $0.recipientID == profile.userID &&
                $0.sourceObjectID == sourceID &&
                $0.sourceOwnerID == ownerID
            }) {
                continue
            }

            let revision = decisions
                .filter {
                    $0.senderID == ownerID &&
                    $0.sourceOwnerID == ownerID &&
                    $0.sourceObjectID == sourceID
                }
                .compactMap {
                    $0.decodeSnapshot(WorkoutChangeDecision.self)
                }
                .first {
                    $0.approved &&
                    $0.workoutID == sourceID &&
                    $0.approvedWorkout?.id == sourceID
                }?
                .approvedWorkout

            guard var revision,
                  revision.scheduledStart != nil
            else { continue }

            // The guest keeps their own capture/gear/music configuration.
            revision.sharedSourceOwnerID = ownerID
            revision.sharedSourceSessionID = sourceID
            revision.invitedPartnerID = nil
            revision.gearIDs = existing.gearIDs
            revision.spotifyPlaylist = existing.spotifyPlaylist
            revision.spotifyAutoplayOnStart = existing.spotifyAutoplayOnStart
            revision.spotifyIntervalTrack = existing.spotifyIntervalTrack
            guard revision != existing else { continue }

            standalonePlannedSessions[index] = revision
            PlannedWorkoutReminderScheduler.sync(revision)
            changed = true
        }

        if changed {
            standalonePlannedSessions.sort {
                ($0.scheduledStart ?? .distantFuture) <
                    ($1.scheduledStart ?? .distantFuture)
            }
            persistAccountContent()
        }
    }

    /// Reconcile organizer-owned edits and cancellation messages.
    /// Only exact owner/source matches can alter a recipient's saved copy.
    func syncSharedWorkoutLifecycles(from messages: [DirectMessageRecord]) {
        guard !standalonePlannedSessions.isEmpty else { return }
        let events = messages
            .filter {
                $0.attachmentKind == .workout &&
                $0.shareVersion == 6 &&
                $0.deletedAt == nil &&
                $0.recipientID == profile.userID
            }
            .sorted { $0.createdAt > $1.createdAt }

        for existing in standalonePlannedSessions {
            guard recordedTimes(for: existing.id) == nil else { continue }
            if PlannedWorkoutWithdrawalPolicy.isOrganizerWorkout(existing) {
                let invitations = PlannedWorkoutWithdrawalPolicy.invitations(
                    in: messages, sourceID: existing.id, organizerID: profile.userID)
                if !invitations.isEmpty && invitations.allSatisfy({ invitation in
                    PlannedWorkoutWithdrawalPolicy.cancellation(
                        in: messages, sourceID: existing.id, organizerID: profile.userID,
                        recipientID: invitation.recipientID) != nil
                }) {
                    if existing.trainTogetherAllowsSolo == false {
                        // An explicitly shared-only workout is cancelled, not silently
                        // removed from the organizer's calendar.
                        var cancelled = existing.detachedTrainTogetherWorkout()
                        cancelled.cancelledAt = Date()
                        updateStandalonePlannedSession(cancelled)
                    } else {
                        removeStandalonePlannedSession(existing.id)
                    }
                    continue
                }
            }
            guard let ownerID = existing.sharedSourceOwnerID,
                  let sourceID = existing.sharedSourceSessionID
            else { continue }

            if PlannedWorkoutWithdrawalPolicy.cancellation(
                in: messages, sourceID: sourceID, organizerID: ownerID,
                recipientID: profile.userID
            ) != nil {
                removeStandalonePlannedSession(existing.id)
                continue
            }
            let latest = events
                .filter { event in
                    event.senderID == ownerID &&
                    event.sourceOwnerID == ownerID &&
                    event.sourceObjectID == sourceID
                }
                .compactMap { event in
                    event.decodeSnapshot(WorkoutInviteLifecycleUpdate.self)
                }
                .first { update in
                    update.organizerID == ownerID &&
                    update.sourceWorkoutID == sourceID
                }
            guard let latest else { continue }

            switch latest.kind {
            case .cancelled:
                removeStandalonePlannedSession(existing.id)
            case .updated:
                guard var updated = latest.updatedWorkout,
                      updated.id == sourceID,
                      updated.scheduledStart != nil
                else { continue }
                updated.sharedSourceOwnerID = ownerID
                updated.sharedSourceSessionID = sourceID
                updated.invitedPartnerID = nil
                updated.gearIDs = existing.gearIDs
                updated.spotifyPlaylist = existing.spotifyPlaylist
                updated.spotifyAutoplayOnStart = existing.spotifyAutoplayOnStart
                updated.spotifyIntervalTrack = existing.spotifyIntervalTrack
                if updated != existing {
                    updateStandalonePlannedSession(updated)
                }
            }
        }
    }

    /// Targeted reconciliation also finds organizer updates older than the
    /// general inbox's rolling recent-message limit.
    func refreshRemoteSharedWorkoutUpdates() async {
        let cutoff = Date().addingTimeInterval(-86_400)
        let sourceIDs = Array(Set(
            standalonePlannedSessions.compactMap { item -> UUID? in
                guard (item.scheduledStart ?? .distantPast) >= cutoff,
                      recordedTimes(for: item.id) == nil else { return nil }
                if item.sharedSourceOwnerID != nil { return item.sharedSourceSessionID }
                return PlannedWorkoutWithdrawalPolicy.isOrganizerWorkout(item) ? item.id : nil
            }
        )).prefix(12)
        let service = SupabaseMessagingService()
        for sourceID in sourceIDs {
            if Task.isCancelled { return }
            guard let messages =
                    try? await service.loadPlannedWorkoutInvitationMessages(
                        sourceWorkoutID: sourceID
                    )
            else { continue }
            syncApprovedSharedWorkouts(from: messages)
            syncSharedWorkoutLifecycles(from: messages)
        }
    }

    func updateStandalonePlannedSession(
        _ session: PlannedSession
    ) {
        // A finished calendar entry and its real execution interval are
        // immutable. The caller may still delete an untouched draft.
        guard recordedTimes(for: session.id) == nil else { return }
        guard let index =
                standalonePlannedSessions
                    .firstIndex(
                        where: {
                            $0.id == session.id
                        }
                    )
        else {
            addStandalonePlannedSession(
                session
            )
            return
        }

        storeHeldRoutes(for: session)
        standalonePlannedSessions[index] =
            session
        PlannedWorkoutReminderScheduler.sync(session)
        standalonePlannedSessions.sort {
            ($0.scheduledStart ?? .distantFuture) <
            ($1.scheduledStart ?? .distantFuture)
        }
        persistAccountContent()
        ATHLTHWorkoutMainSectionLibrary.capture(session, userID: profile.userID)
    }

    func removeStandalonePlannedSession(
        _ sessionID: UUID
    ) {
        if standalonePlannedSessions.contains(where: { $0.id == sessionID }) {
            standaloneWorkoutTombstones.insert(sessionID)
            ATHLTHAccountLibraryDeletions.record(.planPlaces, sessionID, userID: profile.userID, defaults: defaults)
        }
        PlannedWorkoutReminderScheduler.cancel(sessionID)
        standalonePlannedSessions
            .removeAll {
                $0.id == sessionID
            }
        persistAccountContent()
    }

    func standalonePlannedSessions(
        on date: Date
    ) -> [PlannedSession] {
        let calendar = Calendar.current
        return standalonePlannedSessions
            .filter {
                guard let scheduled =
                        $0.scheduledStart
                else {
                    return false
                }

                return calendar.isDate(
                    scheduled,
                    inSameDayAs: date
                )
            }
            .sorted {
                ($0.scheduledStart ?? .distantFuture) <
                ($1.scheduledStart ?? .distantFuture)
            }
    }

    /// Reuse an existing or saved workout without borrowing its completion ID.
    /// All changes are atomic at the plan level, and the source is not mutated.
    @discardableResult
    func insertSavedWorkoutIntoPlan(
        templateID: UUID,
        planID: UUID,
        dayID: UUID
    ) -> Bool {
        guard let template = savedWorkoutTemplates.first(where: { $0.id == templateID }) else {
            return false
        }
        return insertPlanWorkoutCopy(
            source: template,
            planID: planID,
            dayID: dayID
        )
    }

    @discardableResult
    func copyPlanWorkout(
        planID: UUID,
        workoutID: UUID,
        dayID: UUID
    ) -> Bool {
        guard let plan = trainingPlan(withID: planID),
              let original = plan.weeks.flatMap(\.days)
                .flatMap(\.sessions)
                .first(where: { $0.id == workoutID })
        else { return false }
        return insertPlanWorkoutCopy(
            source: original,
            planID: planID,
            dayID: dayID
        )
    }

    /// The one shared clone engine for single-workout and whole-week copies.
    /// New exercise/set/superset IDs prevent completion history from leaking
    /// between a source session and its future duplicate.
    private func makeIndependentPlanStudioCopy(
        source: PlannedSession,
        scheduled: Date?
    ) -> PlannedSession {
        // A copied workout and its exercises are separate from the source.
        // Re-map supersets, keeping their internal grouping intact.
        var supersetIDs: [UUID: UUID] = [:]
        let exercises: [PlannedExercise] = source.exercises.map { old in
            var result = PlannedExercise(
                id: UUID(),
                exerciseID: old.exerciseID,
                embeddedExercise: old.embeddedExercise,
                sets: old.sets,
                reps: old.reps,
                targetWeightKilograms: old.targetWeightKilograms,
                targetRPE: old.targetRPE,
                restSeconds: old.restSeconds,
                notes: old.notes
            )
            result.targetRIR = old.targetRIR
            if let group = old.supersetGroupID {
                if supersetIDs[group] == nil { supersetIDs[group] = UUID() }
                result.supersetGroupID = supersetIDs[group]
            }
            result.progression = old.progression
            result.targetKind = old.targetKind
            result.targetDurationSeconds = old.targetDurationSeconds
            result.loadKind = old.loadKind
            result.targetResistanceLevel = old.targetResistanceLevel
            // New planned sets must not share identities with the source.
            result.setTargets = old.setTargets?.map { target in
                PlannedExerciseSetTarget(
                    id: UUID(),
                    reps: target.reps,
                    durationSeconds: target.durationSeconds,
                    weightKilograms: target.weightKilograms,
                    resistanceLevel: target.resistanceLevel,
                    restSeconds: target.restSeconds,
                    targetRPE: target.targetRPE,
                    targetRIR: target.targetRIR,
                    isWarmUp: target.isWarmUp,
                    setType: target.setType,
                    tempo: target.tempo,
                    notes: target.notes
                )
            }
            return result
        }
        var copy = PlannedSession(
            id: UUID(),
            title: source.title,
            kind: source.kind,
            scheduledStart: scheduled,
            durationMinutes: source.durationMinutes,
            targetDistanceKilometers: source.targetDistanceKilometers,
            targetPaceSecondsPerKilometer: source.targetPaceSecondsPerKilometer,
            routeID: source.routeID,
            exercises: exercises,
            notes: source.notes,
            runningWorkout: source.runningWorkout,
            runningWorkouts: source.runningWorkouts,
            gearIDs: source.gearIDs,
            audioCoachConfiguration: source.audioCoachConfiguration,
            autoPauseEnabled: source.autoPauseEnabled,
            spotifyPlaylist: source.spotifyPlaylist,
            spotifyAutoplayOnStart: source.spotifyAutoplayOnStart,
            spotifyIntervalTrack: source.spotifyIntervalTrack,
            targetAlertConfiguration: source.targetAlertConfiguration,
            routeAlertConfiguration: source.routeAlertConfiguration,
            ghostTargetDurationSeconds: source.ghostTargetDurationSeconds,
            ghostUpdates: source.ghostUpdates,
            workoutTemplateID: source.workoutTemplateID,
            workoutBlocks: source.workoutBlocks,
            workoutCategory: source.workoutCategory
        )
        copy.sharedSourceOwnerID = source.sharedSourceOwnerID
        copy.sharedSourceSessionID = source.sharedSourceSessionID
        return copy
    }

    func independentScheduledWorkout(from source: PlannedSession, on date: Date) -> PlannedSession {
        var copy = makeIndependentPlanStudioCopy(source: source, scheduled: date)
        // A favorite is a private new occurrence, not another invitation.
        copy.sharedSourceOwnerID = nil
        copy.sharedSourceSessionID = nil
        return copy
    }

    /// Reuses the exact independent-copy engine (including fresh exercise,
    /// superset and set-target IDs) before retaining the replaced workout's
    /// calendar identity. Completion and version guards are applied by save.
    func studioFavoriteReplacement(
        source: PlannedSession,
        replacing original: PlannedSession
    ) -> PlannedSession {
        makeIndependentPlanStudioCopy(
            source: source,
            scheduled: original.scheduledStart ?? source.scheduledStart
        ).studioReplacement(keepingIDFrom: original)
    }

    private func insertPlanWorkoutCopy(
        source: PlannedSession,
        planID: UUID,
        dayID: UUID
    ) -> Bool {
        guard var plan = trainingPlan(withID: planID),
              let start = plan.startDate,
              let location = plan.weeks.enumerated().compactMap({
                weekNumber, week -> (Int, Int)? in
                guard let dayNumber = week.days.firstIndex(where: { $0.id == dayID }) else {
                    return nil
                }
                return (weekNumber, dayNumber)
              }).first
        else { return false }

        let (weekNumber, dayNumber) = location
        let originalDay = plan.weeks[weekNumber].days[dayNumber]
        let calendar = Calendar.current
        let date = calendar.date(
            byAdding: .day,
            value: weekNumber * 7 + originalDay.dayIndex - 1,
            to: calendar.startOfDay(for: start)
        ) ?? start
        let scheduled: Date? = source.scheduledStart.flatMap { original in
            let time = calendar.dateComponents([.hour, .minute], from: original)
            return calendar.date(
                bySettingHour: time.hour ?? 18,
                minute: time.minute ?? 0,
                second: 0,
                of: date
            )
        }
        // Enforce the same Plan Studio policy at the shared data boundary.
        // A different entry point (iPhone, iPad or saved library) must not
        // bypass read-only historical dates or place a workout on a rest day.
        guard calendar.startOfDay(for: date) >= calendar.startOfDay(for: Date()),
              !originalDay.sessions.contains(where: \.isExplicitRestDay),
              (!source.isExplicitRestDay || originalDay.sessions.isEmpty)
        else { return false }

        let copy = makeIndependentPlanStudioCopy(
            source: source, scheduled: scheduled
        )
        plan.weeks[weekNumber].days[dayNumber].sessions.append(copy)
        plan.version += 1
        plan.updatedAt = Date()
        replaceTrainingPlan(plan)
        return true
    }

    func addSession(
        _ session: PlannedSession,
        toDay dayID: UUID
    ) {
        guard let planID = activePlan?.id else {
            return
        }

        addSession(
            session,
            toDay: dayID,
            inPlan: planID
        )
    }

    func addSession(
        _ session: PlannedSession,
        toDay dayID: UUID,
        inPlan planID: UUID
    ) {
        guard var plan = trainingPlan(withID: planID) else {
            return
        }

        for weekIndex in plan.weeks.indices {
            guard let dayIndex = plan.weeks[weekIndex].days.firstIndex(
                where: { $0.id == dayID }
            ) else {
                continue
            }

            // An intentional rest day and a workout cannot occupy the same
            // plan day. Never silently turn rest into a scheduled workout.
            let daySessions = plan.weeks[weekIndex].days[dayIndex].sessions
            guard !daySessions.contains(where: { $0.isExplicitRestDay }),
                  !session.isExplicitRestDay || daySessions.isEmpty
            else { return }

            // Every occurrence must own its completion identity. Reusing
            // one library template in two plan days may otherwise mark both
            // dates complete after only one workout. Preserve the first
            // occurrence, but clone subsequent uses (including set IDs).
            let alreadyUsedInPlan = plan.weeks.contains { week in
                week.days.contains { day in
                    day.sessions.contains { $0.id == session.id }
                }
            }
            let inserted = alreadyUsedInPlan
                ? makeIndependentPlanStudioCopy(
                    source: session, scheduled: session.scheduledStart
                  )
                : session
            plan.weeks[weekIndex]
                .days[dayIndex]
                .sessions
                .append(inserted)
            PlannedWorkoutReminderScheduler.sync(inserted)
            plan.updatedAt = Date()
            plan.version += 1
            replaceTrainingPlan(plan)
            return
        }
    }

    /// Resolve an exact Plan Studio day and its calendar date.
    private func planStudioDayLocation(
        in plan: TrainingPlan,
        dayID: UUID
    ) -> (week: Int, day: Int, date: Date)? {
        guard let start = plan.startDate else { return nil }
        let calendar = Calendar.current
        for week in plan.weeks.indices {
            guard let day = plan.weeks[week].days.firstIndex(where: {
                $0.id == dayID
            }) else { continue }
            let number = plan.weeks[week].days[day].dayIndex
            guard let date = calendar.date(
                byAdding: .day,
                value: week * 7 + number - 1,
                to: calendar.startOfDay(for: start)
            ) else { return nil }
            return (week, day, date)
        }
        return nil
    }

    /// A copy is a future session with new workout, exercise and set IDs.
    @discardableResult
    func copyPlanStudioWorkout(
        planID: UUID,
        sourceWorkoutID: UUID,
        targetDayID: UUID,
        expectedVersion: Int
    ) -> Bool {
        guard let plan = trainingPlan(withID: planID),
              plan.version == expectedVersion,
              plan.weeks.flatMap(\.days).flatMap(\.sessions).contains(where: {
                  $0.id == sourceWorkoutID
              }),
              let target = planStudioDayLocation(in: plan, dayID: targetDayID),
              target.date >= Calendar.current.startOfDay(for: Date())
        else { return false }
        return copyPlanWorkout(
            planID: planID,
            workoutID: sourceWorkoutID,
            dayID: targetDayID
        )
    }

    struct PlanStudioWeekCopyReceipt {
        let planID: UUID
        let targetWeekID: UUID
        let newSessionIDs: Set<UUID>
        let expectedVersionAfterCopy: Int
    }

    /// Copies an entire week as ONE atomic change, reusing exactly the
    /// same independent-ID clone logic as an individual copied workout.
    /// The destination must be empty and entirely future-dated; existing,
    /// completed and skipped history is never replaced or cleared.
    @discardableResult
    func copyPlanStudioWeek(
        planID: UUID,
        sourceWeekID: UUID,
        targetWeekID: UUID,
        expectedVersion: Int
    ) -> PlanStudioWeekCopyReceipt? {
        guard var plan = trainingPlan(withID: planID),
              plan.version == expectedVersion,
              let sourceIndex = plan.weeks.firstIndex(where: { $0.id == sourceWeekID }),
              let targetIndex = plan.weeks.firstIndex(where: { $0.id == targetWeekID }),
              sourceIndex != targetIndex,
              plan.weeks[targetIndex].days.allSatisfy(\.sessions.isEmpty)
        else { return nil }

        let sourceWeek = plan.weeks[sourceIndex]
        let destinationWeek = plan.weeks[targetIndex]
        guard sourceWeek.days.count == 7,
              destinationWeek.days.count == 7,
              sourceWeek.days.contains(where: { !$0.sessions.isEmpty })
        else { return nil }

        let today = Calendar.current.startOfDay(for: Date())
        let calendar = Calendar.current
        var copied: [UUID] = []
        var reminders: [PlannedSession] = []

        // Every guard is checked before ANY plan mutation is persisted.
        for day in destinationWeek.days {
            guard let sourceDay = sourceWeek.days.first(where: {
                $0.dayIndex == day.dayIndex
            }),
            let target = planStudioDayLocation(in: plan, dayID: day.id),
            target.date >= today else { return nil }

            var newSessions: [PlannedSession] = []
            for original in sourceDay.sessions {
                let scheduled = original.scheduledStart.flatMap { previous in
                    let time = calendar.dateComponents(
                        [.hour, .minute, .second], from: previous
                    )
                    return calendar.date(
                        bySettingHour: time.hour ?? 18,
                        minute: time.minute ?? 0,
                        second: time.second ?? 0,
                        of: target.date
                    )
                }
                let next = makeIndependentPlanStudioCopy(
                    source: original, scheduled: scheduled
                )
                copied.append(next.id)
                if next.scheduledStart != nil { reminders.append(next) }
                newSessions.append(next)
            }
            plan.weeks[targetIndex].days[target.day].sessions = newSessions
        }
        guard !copied.isEmpty else { return nil }

        plan.version += 1
        plan.updatedAt = Date()
        replaceTrainingPlan(plan)
        for reminder in reminders {
            PlannedWorkoutReminderScheduler.sync(reminder)
        }
        return PlanStudioWeekCopyReceipt(
            planID: planID, targetWeekID: targetWeekID,
            newSessionIDs: Set(copied),
            expectedVersionAfterCopy: plan.version
        )
    }

    struct PlanStudioWeekMoveReceipt {
        let planID: UUID
        let sourceWeekID: UUID
        let targetWeekID: UUID
        let sessionIDs: Set<UUID>
        let expectedVersionAfterMove: Int
    }

    /// Moves every day in one revision. Existing IDs, local targets and
    /// exercise definitions are preserved; completed/history/shared sessions
    /// are not silently rescheduled.
    @discardableResult
    func movePlanStudioWeek(
        planID: UUID, sourceWeekID: UUID, targetWeekID: UUID,
        expectedVersion: Int, healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog]
    ) -> PlanStudioWeekMoveReceipt? {
        guard var plan = trainingPlan(withID: planID),
              plan.version == expectedVersion,
              let sourceIndex = plan.weeks.firstIndex(where: { $0.id == sourceWeekID }),
              let targetIndex = plan.weeks.firstIndex(where: { $0.id == targetWeekID }),
              sourceIndex != targetIndex,
              plan.weeks[targetIndex].days.allSatisfy(\.sessions.isEmpty)
        else { return nil }
        let sourceWeek = plan.weeks[sourceIndex]
        let destination = plan.weeks[targetIndex]
        let originals = sourceWeek.days.flatMap(\.sessions)
        guard sourceWeek.days.count == 7, destination.days.count == 7,
              !originals.isEmpty, Set(originals.map(\.id)).count == originals.count,
              originals.allSatisfy({
                  $0.cancelledAt == nil &&
                  !PlannedWorkoutWithdrawalPolicy.isOrganizerWorkout($0) &&
                  recordedTimes(for: $0.id)?.startedAt == nil &&
                  !isPlanSessionSkipped(planID: planID, sessionID: $0.id) &&
                  !isPlanSessionCompleted(planID: planID, sessionID: $0.id,
                    healthWorkouts: healthWorkouts, strengthHistory: strengthHistory)
              }) else { return nil }

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var moved: [PlannedSession] = []
        for day in destination.days {
            guard let source = sourceWeek.days.first(where: { $0.dayIndex == day.dayIndex }),
                  let sourceLocation = planStudioDayLocation(in: plan, dayID: source.id),
                  let target = planStudioDayLocation(in: plan, dayID: day.id),
                  sourceLocation.date >= today, target.date >= today else { return nil }
            var sessions: [PlannedSession] = []
            for original in source.sessions {
                var workout = original
                if let scheduled = original.scheduledStart {
                    let time = calendar.dateComponents([.hour, .minute, .second], from: scheduled)
                    guard let newDate = calendar.date(bySettingHour: time.hour ?? 18,
                        minute: time.minute ?? 0, second: time.second ?? 0, of: target.date)
                    else { return nil }
                    workout.scheduledStart = newDate
                }
                sessions.append(workout)
                moved.append(workout)
            }
            plan.weeks[targetIndex].days[target.day].sessions = sessions
        }
        for index in plan.weeks[sourceIndex].days.indices {
            plan.weeks[sourceIndex].days[index].sessions.removeAll()
        }
        plan.version += 1
        plan.updatedAt = Date()
        replaceTrainingPlan(plan)
        for workout in moved { PlannedWorkoutReminderScheduler.sync(workout) }
        return PlanStudioWeekMoveReceipt(planID: planID, sourceWeekID: sourceWeekID,
            targetWeekID: targetWeekID, sessionIDs: Set(moved.map(\.id)),
            expectedVersionAfterMove: plan.version)
    }

    @discardableResult
    func undoPlanStudioWeekMove(
        _ receipt: PlanStudioWeekMoveReceipt,
        healthWorkouts: [WorkoutSummary], strengthHistory: [StrengthWorkoutLog]
    ) -> Bool {
        guard let plan = trainingPlan(withID: receipt.planID),
              plan.version == receipt.expectedVersionAfterMove,
              let week = plan.weeks.first(where: { $0.id == receipt.targetWeekID }),
              Set(week.days.flatMap(\.sessions).map(\.id)) == receipt.sessionIDs
        else { return false }
        return movePlanStudioWeek(planID: receipt.planID,
            sourceWeekID: receipt.targetWeekID, targetWeekID: receipt.sourceWeekID,
            expectedVersion: plan.version, healthWorkouts: healthWorkouts,
            strengthHistory: strengthHistory) != nil
    }

    /// Undo only the exact week-copy transaction that is still current.
    /// Any intervening edit/version bump prevents rollback rather than
    /// overwriting other changes or recorded training.
    @discardableResult
    func undoPlanStudioWeekCopy(
        _ receipt: PlanStudioWeekCopyReceipt,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog]
    ) -> Bool {
        guard var plan = trainingPlan(withID: receipt.planID),
              plan.version == receipt.expectedVersionAfterCopy,
              let targetIndex = plan.weeks.firstIndex(where: {
                  $0.id == receipt.targetWeekID
              }) else { return false }

        let sessions = plan.weeks[targetIndex].days.flatMap(\.sessions)
        guard Set(sessions.map(\.id)) == receipt.newSessionIDs,
              sessions.count == receipt.newSessionIDs.count,
              plan.weeks[targetIndex].days.allSatisfy({ day in
                  guard let location = planStudioDayLocation(
                      in: plan, dayID: day.id
                  ) else { return false }
                  return location.date >= Calendar.current.startOfDay(for: Date())
              }),
              sessions.allSatisfy({
                  !isPlanSessionSkipped(
                      planID: receipt.planID, sessionID: $0.id
                  ) && !isPlanSessionCompleted(
                      planID: receipt.planID, sessionID: $0.id,
                      healthWorkouts: healthWorkouts,
                      strengthHistory: strengthHistory
                  )
              }) else { return false }

        for dayIndex in plan.weeks[targetIndex].days.indices {
            plan.weeks[targetIndex].days[dayIndex].sessions.removeAll()
        }
        plan.version += 1
        plan.updatedAt = Date()
        replaceTrainingPlan(plan)
        for session in sessions {
            PlannedWorkoutReminderScheduler.cancel(session.id)
        }
        return true
    }

    /// The older move API remains available to existing training flows.
    /// Plan Studio adds completion, skipped-session and optimistic-version guards.
    @discardableResult
    func movePlanStudioWorkout(
        planID: UUID,
        workoutID: UUID,
        targetDate: Date,
        expectedVersion: Int,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog]
    ) -> Bool {
        guard let plan = trainingPlan(withID: planID),
              plan.version == expectedVersion,
              let sourceDay = plan.weeks.flatMap(\.days).first(where: {
                  $0.sessions.contains(where: { $0.id == workoutID })
              }),
              let workout = sourceDay.sessions.first(where: { $0.id == workoutID }),
              !workout.isExplicitRestDay, workout.cancelledAt == nil, workout.trainTogetherMode == nil,
              recordedTimes(for: workoutID) == nil,
              linkedHealthWorkoutID(planID: planID, sessionID: workoutID) == nil,
              !isPlanSessionManuallyCompleted(planID: planID, sessionID: workoutID),
              let source = planStudioDayLocation(in: plan, dayID: sourceDay.id),
              source.date >= Calendar.current.startOfDay(for: Date()),
              Calendar.current.startOfDay(for: targetDate) >=
                  Calendar.current.startOfDay(for: Date()),
              // Moving to the existing day must not rewrite the plan or
              // increment its version (which invalidates open editors).
              !Calendar.current.isDate(source.date, inSameDayAs: targetDate),
              !isPlanSessionSkipped(planID: planID, sessionID: workoutID),
              !isPlanSessionCompleted(
                  planID: planID, sessionID: workoutID,
                  healthWorkouts: healthWorkouts,
                  strengthHistory: strengthHistory
              ) else { return false }
        guard movePlanSession(planID: planID, sessionID: workoutID, to: targetDate) else { return false }
        if let moved = trainingPlan(withID: planID)?.weeks.flatMap(\.days).flatMap(\.sessions).first(where: { $0.id == workoutID }) {
            PlannedWorkoutReminderScheduler.sync(moved)
        }
        return true
    }

    /// Atomically move/copy several planned workouts from the iPad editor.
    /// Every candidate and the exact plan version are validated before any
    /// mutation. One persisted plan revision prevents half-applied batches.
    @discardableResult
    func batchTransferPlanStudioWorkouts(
        planID: UUID,
        workoutIDs: [UUID],
        targetDayID: UUID,
        copy: Bool,
        expectedVersion: Int,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog]
    ) -> Bool {
        let selectedIDs = Set(workoutIDs)
        guard (2...16).contains(selectedIDs.count),
              var plan = trainingPlan(withID: planID),
              plan.version == expectedVersion,
              let target = planStudioDayLocation(in: plan, dayID: targetDayID),
              target.date >= Calendar.current.startOfDay(for: .now),
              !plan.weeks[target.week].days[target.day]
                  .sessions.contains(where: \.isExplicitRestDay)
        else { return false }

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var sourceItems: [(week: Int, day: Int, workout: PlannedSession)] = []
        for week in plan.weeks.indices {
            for day in plan.weeks[week].days.indices {
                let sourceDay = plan.weeks[week].days[day]
                for workout in sourceDay.sessions where selectedIDs.contains(workout.id) {
                    guard !workout.isExplicitRestDay,
                          let location = planStudioDayLocation(
                              in: plan, dayID: sourceDay.id
                          ), location.date >= today,
                          copy || sourceDay.id != targetDayID,
                          !isPlanSessionSkipped(
                              planID: planID, sessionID: workout.id
                          ),
                          !isPlanSessionCompleted(
                              planID: planID, sessionID: workout.id,
                              healthWorkouts: healthWorkouts,
                              strengthHistory: strengthHistory
                          )
                    else { return false }
                    sourceItems.append((week, day, workout))
                }
            }
        }
        guard sourceItems.count == selectedIDs.count else { return false }

        let scheduled: [(PlannedSession)] = sourceItems.map { source in
            let clock = source.workout.scheduledStart.map {
                calendar.dateComponents([.hour, .minute, .second], from: $0)
            }
            let dayStart = calendar.startOfDay(for: target.date)
            let start = calendar.date(
                bySettingHour: clock?.hour ?? 18,
                minute: clock?.minute ?? 0,
                second: clock?.second ?? 0,
                of: dayStart
            ) ?? dayStart
            if copy {
                return makeIndependentPlanStudioCopy(
                    source: source.workout, scheduled: start
                )
            }
            var moved = source.workout
            moved.scheduledStart = start
            return moved
        }

        if !copy {
            for week in plan.weeks.indices {
                for day in plan.weeks[week].days.indices {
                    plan.weeks[week].days[day].sessions.removeAll {
                        selectedIDs.contains($0.id)
                    }
                }
            }
        }
        plan.weeks[target.week].days[target.day].sessions.append(
            contentsOf: scheduled
        )
        plan.version += 1
        plan.updatedAt = Date()
        replaceTrainingPlan(plan)
        for workout in scheduled {
            PlannedWorkoutReminderScheduler.sync(workout)
        }
        return true
    }

    /// An uncompleted, unskipped planned workout may be removed even after
    /// its date has passed. The exact plan version is still checked and
    /// recorded workout results are never deleted.
    @discardableResult
    func removePlanStudioWorkout(
        planID: UUID,
        workoutID: UUID,
        dayID: UUID,
        expectedVersion: Int,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog]
    ) -> Bool {
        guard var plan = trainingPlan(withID: planID),
              plan.version == expectedVersion,
              let location = planStudioDayLocation(in: plan, dayID: dayID),
              let workoutIndex = plan.weeks[location.week].days[location.day]
                  .sessions.firstIndex(where: { $0.id == workoutID }),
              recordedTimes(for: workoutID) == nil,
              linkedHealthWorkoutID(planID: planID, sessionID: workoutID) == nil,
              !isPlanSessionManuallyCompleted(
                  planID: planID, sessionID: workoutID
              ),
              !isPlanSessionCompleted(
                  planID: planID, sessionID: workoutID,
                  healthWorkouts: healthWorkouts,
                  strengthHistory: strengthHistory
              ) else { return false }
        // Cancelled and skipped sessions may still be explicitly deleted.
        // The operation cannot erase a real started/completed workout.
        plan.weeks[location.week].days[location.day]
            .sessions.remove(at: workoutIndex)
        PlannedWorkoutReminderScheduler.cancel(workoutID)
        plan.version += 1
        plan.updatedAt = Date()
        replaceTrainingPlan(plan)
        if isPlanSessionSkipped(planID: planID, sessionID: workoutID) {
            setPlanSessionSkipped(
                planID: planID, sessionID: workoutID, skipped: false
            )
        }
        return true
    }

    /// Atomic Plan Studio save. Rejects stale editors, completed/skipped
    /// workouts and past dates; no existing execution or history is touched.
    @discardableResult
    func savePlanStudioWorkout(
        _ draft: PlannedSession,
        inPlan planID: UUID,
        dayID: UUID,
        editingWorkoutID: UUID?,
        expectedPlanVersion: Int,
        healthWorkouts: [WorkoutSummary],
        strengthHistory: [StrengthWorkoutLog]
    ) -> Bool {
        guard var plan = trainingPlan(withID: planID),
              plan.version == expectedPlanVersion,
              let start = plan.startDate,
              !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              draft.title.count <= 120,
              let location = plan.weeks.enumerated().compactMap({
                weekOffset, week -> (Int, Int)? in
                guard let dayOffset = week.days.firstIndex(where: {
                    $0.id == dayID
                }) else { return nil }
                return (weekOffset, dayOffset)
              }).first else { return false }

        let (weekIndex, dayIndex) = location
        let day = plan.weeks[weekIndex].days[dayIndex]
        guard let plannedDate = Calendar.current.date(
            byAdding: .day,
            value: weekIndex * 7 + day.dayIndex - 1,
            to: Calendar.current.startOfDay(for: start)
        ), plannedDate >= Calendar.current.startOfDay(for: Date()),
            ATHLTHTrainingPlanSchedule.contains(plannedDate, start: start, end: plan.endDate, weekCount: plan.weeks.count)
        else { return false }

        // The day selected in Plan Studio is authoritative. A reused
        // template or edited session may carry a scheduledStart from another
        // day; keep its clock time but normalize the date to the target day.
        var normalizedDraft = draft
        if let scheduledStart = draft.scheduledStart {
            let calendar = Calendar.current
            let clock = calendar.dateComponents(
                [.hour, .minute, .second], from: scheduledStart
            )
            normalizedDraft.scheduledStart = calendar.date(
                bySettingHour: clock.hour ?? 18,
                minute: clock.minute ?? 0,
                second: clock.second ?? 0,
                of: plannedDate
            ) ?? plannedDate
        }

        if let editingWorkoutID {
            guard draft.id == editingWorkoutID,
                  let workoutIndex = day.sessions.firstIndex(where: {
                    $0.id == editingWorkoutID
                  }),
                  day.sessions[workoutIndex].cancelledAt == nil,
                  recordedTimes(for: editingWorkoutID) == nil,
                  linkedHealthWorkoutID(planID: planID, sessionID: editingWorkoutID) == nil,
                  !isPlanSessionSkipped(
                    planID: planID, sessionID: editingWorkoutID
                  ),
                  !isPlanSessionCompleted(
                    planID: planID,
                    sessionID: editingWorkoutID,
                    healthWorkouts: healthWorkouts,
                    strengthHistory: strengthHistory
                  )
            else { return false }
            plan.weeks[weekIndex].days[dayIndex]
                .sessions[workoutIndex] = normalizedDraft
        } else {
            // New IDs must not collide with any workout already in the plan.
            guard !plan.weeks.flatMap(\.days).flatMap(\.sessions)
                .contains(where: { $0.id == draft.id }) else { return false }
            plan.weeks[weekIndex].days[dayIndex].sessions.append(normalizedDraft)
        }
        plan.version += 1
        plan.updatedAt = Date()
        replaceTrainingPlan(plan)
        return true
    }

    func updateSession(
        _ updatedSession: PlannedSession,
        inPlan planID: UUID
    ) {
        // The editor cannot mutate an executed, explicitly credited or
        // manually completed workout, even if a stale sheet remains open.
        guard recordedTimes(for: updatedSession.id) == nil,
              !isPlanSessionManuallyCompleted(
                planID: planID, sessionID: updatedSession.id
              ),
              linkedHealthWorkoutID(
                planID: planID, sessionID: updatedSession.id
              ) == nil,
              !isPlanSessionSkipped(
                planID: planID, sessionID: updatedSession.id
              ),
              var plan = trainingPlan(withID: planID) else {
            return
        }

        for weekIndex in plan.weeks.indices {
            for dayIndex in plan.weeks[weekIndex].days.indices {
                guard let sessionIndex =
                    plan.weeks[weekIndex]
                        .days[dayIndex]
                        .sessions
                        .firstIndex(
                            where: {
                                $0.id == updatedSession.id
                            }
                        )
                else {
                    continue
                }

                plan.weeks[weekIndex]
                    .days[dayIndex]
                    .sessions[sessionIndex] = updatedSession
                PlannedWorkoutReminderScheduler.sync(updatedSession)
                plan.updatedAt = Date()
                plan.version += 1
                replaceTrainingPlan(plan)
                return
            }
        }
    }

    func removeSession(
        _ sessionID: UUID,
        fromDay dayID: UUID,
        inPlan planID: UUID
    ) {
        guard var plan = trainingPlan(withID: planID) else {
            return
        }

        for weekIndex in plan.weeks.indices {
            guard let dayIndex = plan.weeks[weekIndex].days.firstIndex(
                where: { $0.id == dayID }
            ) else {
                continue
            }

            plan.weeks[weekIndex]
                .days[dayIndex]
                .sessions
                .removeAll { $0.id == sessionID }
            PlannedWorkoutReminderScheduler.cancel(sessionID)
            plan.updatedAt = Date()
            plan.version += 1
            replaceTrainingPlan(plan)
            return
        }
    }

    @discardableResult
    func setTrainingPlanSpotify(
        planID: UUID,
        playlist: SpotifyPlaylistReference?,
        autoplay: Bool
    ) -> Bool {
        guard var plan = trainingPlan(withID: planID) else {
            return false
        }

        plan.spotifyPlaylist = playlist
        plan.spotifyAutoplayOnWorkoutStart = autoplay
        plan.updatedAt = Date()
        plan.version += 1
        replaceTrainingPlan(plan)
        return true
    }

    /// Stable source tag prevents duplicate library copies after retries.
    func savePlanToLibrary(_ source: TrainingPlan) {
        let tag = "saved-source:" + source.id.uuidString
        guard !planTemplates.contains(where: { $0.tags.contains(tag) }) else { return }
        let template = TrainingPlan(
            id: UUID(), ownerID: profile.userID, title: source.title,
            summary: source.summary, visibility: .privateOnly, version: 1,
            weeks: source.weeks, tags: source.tags + [tag],
            spotifyPlaylist: source.spotifyPlaylist,
            spotifyAutoplayOnWorkoutStart: source.spotifyAutoplayOnWorkoutStart,
            createdAt: source.createdAt, updatedAt: source.updatedAt,
            startDate: nil, builderProfile: source.builderProfile,
            trainingBlocks: source.trainingBlocks
        )
        planTemplates.insert(template, at: 0)
        persistPlanTemplates()
    }

    /// A copy the athlete saved stays usable after the plan's weeks are filled.
    /// Explicitly deleted copies and opt-outs must never be recreated by editing.
    private func refreshLinkedLibraryCopy(_ source: TrainingPlan) {
        let tag = "saved-source:" + source.id.uuidString
        guard let index = planTemplates.firstIndex(where: { $0.tags.contains(tag) }) else { return }
        let previous = planTemplates[index]
        planTemplates[index] = TrainingPlan(
            id: previous.id, ownerID: profile.userID, title: source.title,
            summary: source.summary, visibility: previous.visibility,
            version: previous.version + 1,
            weeks: source.weeks, tags: source.tags.filter { $0 != tag } + [tag],
            spotifyPlaylist: source.spotifyPlaylist,
            spotifyAutoplayOnWorkoutStart: source.spotifyAutoplayOnWorkoutStart,
            createdAt: previous.createdAt, updatedAt: source.updatedAt,
            startDate: nil, builderProfile: source.builderProfile,
            trainingBlocks: source.trainingBlocks
        )
    }

    /// Transport markers distinguish reusable library plans and lifecycle state.
    /// They never reach the visible plan or change calendar scheduling rules.
    var accountPlanDocuments: [TrainingPlan] {
        let plans = trainingPlans.map { source in
            var plan = source
            if isTrainingPlanPaused(plan.id) { plan.tags.append("sync:paused") }
            if isTrainingPlanDeactivated(plan.id) { plan.tags.append("sync:inactive") }
            return plan
        }
        return plans + planTemplates.map { source in
            var plan = source
            plan.tags.append("sync:template")
            return plan
        }
    }


    /// A transport-only document per standalone workout, never a library plan.
    /// Stable IDs and metadata keep repeated exports identical across devices.
    var accountSyncDocuments: [TrainingPlan] {
        accountPlanDocuments + standalonePlannedSessions.map {
            standaloneSyncDocument(id: $0.id, workout: $0)
        } + standaloneWorkoutTombstones.map {
            standaloneSyncDocument(id: $0, workout: nil)
        }
    }

    func accountSyncDocument(withID id: UUID) -> TrainingPlan? {
        if let workout = standalonePlannedSessions.first(where: { $0.id == id }) {
            return standaloneSyncDocument(id: id, workout: workout)
        }
        if standaloneWorkoutTombstones.contains(id) {
            return standaloneSyncDocument(id: id, workout: nil)
        }
        return accountPlanDocument(withID: id)
    }

    private func standaloneSyncDocument(id: UUID, workout: PlannedSession?) -> TrainingPlan {
        let epoch = Date(timeIntervalSince1970: 0)
        var document = TrainingPlan(
            id: id, ownerID: profile.userID, title: workout?.title ?? "Deleted workout",
            summary: "", visibility: .privateOnly, version: 1,
            weeks: workout.map { item in
                [TrainingPlanWeek(id: id, weekNumber: 1, title: "",
                    days: [TrainingPlanDay(id: id, dayIndex: 1, title: "", sessions: [item])])]
            } ?? [],
            tags: ["sync:standalone"], createdAt: epoch, updatedAt: epoch
        )
        document.standaloneCalendarTiming = workout == nil ? nil : recordedTimes(for: id)
        return document
    }

    @discardableResult
    func importAccountSyncDocument(_ source: TrainingPlan) -> Bool {
        guard source.tags.contains("sync:standalone") else {
            return importAccountPlanDocument(source)
        }
        guard source.ownerID == profile.userID,
              localAccountID == source.ownerID,
              !trainingStorageRequiresRecovery,
              accountPlanDocument(withID: source.id) == nil else { return false }
        var workouts = source.weeks.flatMap(\.days).flatMap(\.sessions)
        guard workouts.count <= 1,
              workouts.allSatisfy({ $0.id == source.id && $0.scheduledStart != nil }),
              !workouts.isEmpty || source.standaloneCalendarTiming == nil else { return false }
        if let timing = source.standaloneCalendarTiming {
            guard let workout = workouts.first, workout.cancelledAt == nil,
                  workout.scheduledStart == timing.startedAt,
                  timing.endedAt.map({ $0 >= timing.startedAt }) ?? true else { return false }
        }
        let oldWorkouts = standalonePlannedSessions
        let oldTombstones = standaloneWorkoutTombstones
        let oldTiming = recordedPlannedWorkoutTimes
        // Never replace a confirmed execution with an unstarted/deleted copy.
        if let existing = recordedTimes(for: source.id) {
            guard let incoming = source.standaloneCalendarTiming,
                  !workouts.isEmpty,
                  existing.endedAt == nil || incoming == existing else { return false }
        }
        if workouts.contains(where: { ATHLTHWorkoutExerciseBinding.needsDuplicateMigration($0) }) {
            let index = ATHLTHWorkoutExerciseBinding.DuplicateIndex(library: ExerciseLibraryStore().allExercises)
            workouts = workouts.map { index.migrate($0) }
        }
        standalonePlannedSessions.removeAll { $0.id == source.id }
        if let workout = workouts.first {
            standaloneWorkoutTombstones.remove(source.id)
            standalonePlannedSessions.append(workout)
        } else {
            standaloneWorkoutTombstones.insert(source.id)
        }
        recordedPlannedWorkoutTimes[source.id.uuidString] = source.standaloneCalendarTiming
        standalonePlannedSessions.sort {
            ($0.scheduledStart ?? .distantFuture) < ($1.scheduledStart ?? .distantFuture)
        }
        if !persistAccountContent(immediate: true) {
            standalonePlannedSessions = oldWorkouts
            standaloneWorkoutTombstones = oldTombstones
            recordedPlannedWorkoutTimes = oldTiming
            return false
        }
        if let workout = workouts.first,
           workout.cancelledAt == nil, source.standaloneCalendarTiming == nil {
            PlannedWorkoutReminderScheduler.sync(workout)
        } else {
            PlannedWorkoutReminderScheduler.cancel(source.id)
        }
        return true
    }

    func deleteAccountSyncDocument(_ id: UUID) {
        if let document = accountSyncDocument(withID: id),
           document.tags.contains("sync:standalone") {
            guard recordedTimes(for: id) == nil else { return }
            removeStandalonePlannedSession(id)
        } else {
            deleteAccountPlanDocument(id)
        }
    }

    func accountPlanDocument(withID id: UUID) -> TrainingPlan? {
        accountPlanDocuments.first { $0.id == id }
    }

    @discardableResult
    func importAccountPlanDocument(_ source: TrainingPlan) -> Bool {
        guard source.ownerID == profile.userID, localAccountID == source.ownerID,
              !trainingStorageRequiresRecovery else { return false }
        var plan = source
        if ATHLTHWorkoutExerciseBinding.needsDuplicateMigration(plan) {
            let index = ATHLTHWorkoutExerciseBinding.DuplicateIndex(library: ExerciseLibraryStore().allExercises)
            plan = index.migrate(plan)
        }
        let template = plan.tags.contains("sync:template")
        let paused = plan.tags.contains("sync:paused")
        let inactive = plan.tags.contains("sync:inactive")
        plan.tags.removeAll { ["sync:template", "sync:paused", "sync:inactive"].contains($0) }
        let oldActive = activePlan
        let oldScheduled = scheduledPlans
        let oldTemplates = planTemplates
        let oldPaused = pausedTrainingPlanIDs
        let oldInactive = deactivatedTrainingPlanIDs
        let oldDeletions = pendingAccountPlanDeletions
        func rollback() {
            activePlan = oldActive
            scheduledPlans = oldScheduled
            planTemplates = oldTemplates
            pausedTrainingPlanIDs = oldPaused
            deactivatedTrainingPlanIDs = oldInactive
            pendingAccountPlanDeletions = oldDeletions
        }
        if template {
            planTemplates.removeAll { $0.id == plan.id }
            planTemplates.append(plan)
        } else {
            if paused { pausedTrainingPlanIDs.insert(plan.id) } else { pausedTrainingPlanIDs.remove(plan.id) }
            if inactive { deactivatedTrainingPlanIDs.insert(plan.id) } else { deactivatedTrainingPlanIDs.remove(plan.id) }
            // Concurrently created overlapping programs must not prevent
            // either document from reaching the device. Keep both in Mine;
            // the same deterministic priority decides which is inactive.
            if !paused && !inactive, let start = plan.startDate,
               let end = trainingPlanEndDate(plan) {
                let calendar = Calendar.current
                let overlaps = trainingPlans.filter { other in
                    guard other.id != plan.id, !isTrainingPlanPaused(other.id),
                          !isTrainingPlanDeactivated(other.id),
                          let otherStart = other.startDate, let otherEnd = trainingPlanEndDate(other)
                    else { return false }
                    return calendar.startOfDay(for: start) <= calendar.startOfDay(for: otherEnd) &&
                        calendar.startOfDay(for: end) >= calendar.startOfDay(for: otherStart)
                }
                if overlaps.contains(where: { ATHLTHStudioPlanSyncDecision.prefers($0, over: plan) }) {
                    deactivatedTrainingPlanIDs.insert(plan.id)
                } else {
                    for other in overlaps {
                        deactivatedTrainingPlanIDs.insert(other.id)
                        if activePlan?.id == other.id {
                            activePlan = nil
                            scheduledPlans.removeAll { $0.id == other.id }
                            scheduledPlans.append(other)
                        }
                    }
                }
            }
            guard addTrainingPlan(plan, saveToLibrary: false) else { rollback(); return false }
        }
        pendingAccountPlanDeletions.remove(plan.id)
        guard persistAccountContent(immediate: true) else {
            rollback()
            return false
        }
        return true
    }

    func hasExplicitAccountPlanDeletion(_ id: UUID) -> Bool {
        pendingAccountPlanDeletions.contains(id)
    }

    func acknowledgeAccountPlanDeletion(_ id: UUID) {
        if pendingAccountPlanDeletions.remove(id) != nil { persistAccountContent(immediate: true) }
    }

    func deleteAccountPlanDocument(_ id: UUID) {
        if planTemplates.contains(where: { $0.id == id }) {
            deletePlanTemplate(id, recordSyncDeletion: false)
        } else { deleteTrainingPlan(id, recordSyncDeletion: false) }
    }

    @discardableResult
    func usePlanTemplate(
        _ templateID: UUID,
        startDate: Date? = nil
    ) -> TrainingPlan? {
        guard let template = planTemplates.first(
            where: { $0.id == templateID }
        ) else {
            return nil
        }

        let requestedStart =
            Calendar.current.startOfDay(
                for: startDate ?? Date()
            )
        let isCatalogTemplate =
            template.tags.contains {
                $0.hasPrefix("catalog:")
            }
        let resolvedStartDate =
            isCatalogTemplate
                ? Self.catalogWeekStart(
                    onOrAfter: requestedStart
                )
                : requestedStart
        let resolvedEndDate = Calendar.current.date(
            byAdding: .day,
            value: max(template.weeks.count * 7 - 1, 0),
            to: resolvedStartDate
        )

        let plan = TrainingPlan(
            id: UUID(),
            ownerID: profile.userID,
            title: template.title,
            summary: template.summary,
            visibility: .privateOnly,
            version: 1,
            weeks: template.weeks,
            tags: template.tags,
            spotifyPlaylist: template.spotifyPlaylist,
            spotifyAutoplayOnWorkoutStart:
                template.spotifyAutoplayOnWorkoutStart,
            createdAt: Date(),
            updatedAt: Date(),
            startDate: resolvedStartDate,
            endDate: resolvedEndDate,
            builderProfile: template.builderProfile,
            trainingBlocks: template.trainingBlocks
        )

        guard addTrainingPlan(plan) else {
            return nil
        }

        return plan
    }

    func deletePlanTemplate(_ templateID: UUID, recordSyncDeletion: Bool = true) {
        if recordSyncDeletion && planTemplates.contains(where: { $0.id == templateID }) {
            pendingAccountPlanDeletions.insert(templateID)
            ATHLTHAccountLibraryDeletions.record(.planPlaces, templateID, userID: profile.userID, defaults: defaults)
        }
        planTemplates.removeAll { $0.id == templateID }
        persistPlanTemplates()
    }

    /// Every executable catalog movement must come from the existing
    /// exercise library, including when a caller omitted or passed an empty
    /// library. Never silently save unbound strength steps in this situation.
    /// This leaves non-strength (running/walking) plans independent of RepDB.
    private func bindCatalogPlanExerciseReferences(
        _ plan: inout TrainingPlan,
        suppliedLibrary: [ExerciseLibraryEntry]
    ) -> Bool {
        let requiresExercises = plan.weeks.contains { week in
            week.days.contains { day in
                day.sessions.contains { workout in
                    !workout.exercises.isEmpty ||
                    workout.resolvedWorkoutBlocks.contains { $0.kind == .exercise }
                }
            }
        }
        guard requiresExercises else { return true }
        let library = suppliedLibrary.isEmpty
            ? ExerciseLibraryStore().allExercises
            : suppliedLibrary
        guard !library.isEmpty else { return false }
        let report = ATHLTHWorkoutExerciseBinding.bind(&plan, library: library)
        guard report.isReady else { return false }
        // Validate the final execution IDs in O(n) with one set of known
        // library identities. Do not run a second linear catalog search
        // for every exercise in every week of a long program.
        let availableIDs = Set(library.map(\.id))
        return plan.weeks.allSatisfy { week in
            week.days.allSatisfy { day in
                day.sessions.allSatisfy { workout in
                    workout.resolvedWorkoutBlocks.allSatisfy { block in
                        block.kind != .exercise ||
                        block.exerciseID.map(availableIDs.contains) == true
                    }
                }
            }
        }
    }

    @discardableResult
    func saveCatalogPlanTemplate(
        _ entry: TrainingPlanCatalogEntry,
        preferredDayIndexes: [Int]? = nil,
        exerciseLibrary: [ExerciseLibraryEntry] = []
    ) -> TrainingPlan? {
        guard entry.hasCompleteWorkoutPattern else { return nil }
        let catalogTag = "catalog:\(entry.slug)"
        let versionTag =
            "catalog-version:\(entry.catalogVersion)"

        if preferredDayIndexes == nil,
           let existing = planTemplates.first(
            where: {
                $0.tags.contains(catalogTag) &&
                $0.tags.contains(versionTag)
            }
           ) {
            return existing
        }

        var template = makeCatalogPlan(
            entry,
            startDate: nil,
            preferredDayIndexes: preferredDayIndexes
        )
        guard bindCatalogPlanExerciseReferences(
            &template, suppliedLibrary: exerciseLibrary
        ) else { return nil }

        if preferredDayIndexes != nil {
            template.title = "\(entry.title) · Custom"
            template.updatedAt = Date()
        }

        planTemplates.insert(template, at: 0)
        persistPlanTemplates()
        return template
    }

    func existingScheduledCatalogPlan(
        _ entry: TrainingPlanCatalogEntry,
        startDate: Date
    ) -> TrainingPlan? {
        let calendar = Calendar.current
        let resolvedStart =
            Self.catalogWeekStart(
                onOrAfter: startDate
            )
        let catalogTag =
            "catalog:\(entry.slug)"
        let versionTag =
            "catalog-version:\(entry.catalogVersion)"

        return trainingPlans.first { plan in
            guard
                plan.tags.contains(catalogTag),
                plan.tags.contains(versionTag),
                let planStart = plan.startDate
            else {
                return false
            }

            return calendar.isDate(
                calendar.startOfDay(
                    for: planStart
                ),
                inSameDayAs:
                    resolvedStart
            )
        }
    }

    @discardableResult
    func scheduleCatalogPlan(
        _ entry: TrainingPlanCatalogEntry,
        startDate: Date,
        preferredDayIndexes: [Int],
        exerciseLibrary: [ExerciseLibraryEntry] = []
    ) -> TrainingPlan? {
        guard entry.hasCompleteWorkoutPattern else { return nil }
        let start = Self.catalogWeekStart(
            onOrAfter: startDate
        )

        // Scheduling the exact same catalog plan for the same start
        // date is idempotent. This prevents a successfully created
        // upcoming plan from turning into an apparent duplicate/error
        // if the user opens the Library flow again.
        if let existing =
            existingScheduledCatalogPlan(
                entry,
                startDate: start
            ) {
            return existing
        }

        var plan = makeCatalogPlan(
            entry,
            startDate: start,
            preferredDayIndexes: preferredDayIndexes
        )
        guard bindCatalogPlanExerciseReferences(
            &plan, suppliedLibrary: exerciseLibrary
        ) else { return nil }

        guard addTrainingPlan(plan) else {
            return nil
        }

        return plan
    }

    /// A plan from ATHLTH with every exercise in place, not in the calendar yet.
    func catalogPlan(
        _ entry: TrainingPlanCatalogEntry,
        startDate: Date,
        exerciseLibrary: [ExerciseLibraryEntry]
    ) -> TrainingPlan? {
        guard entry.hasCompleteWorkoutPattern else { return nil }
        var plan = makeCatalogPlan(entry, startDate: startDate, preferredDayIndexes: nil)
        guard bindCatalogPlanExerciseReferences(&plan, suppliedLibrary: exerciseLibrary) else { return nil }
        return plan
    }

    /// The club's plan in the athlete's own calendar: a private copy, without
    /// anyone's training place.
    func addClubPlan(_ source: TrainingPlan, sourceOwnerID: UUID?, sourcePlanID: UUID) -> Bool {
        let weeks = source.weeks.map { week -> TrainingPlanWeek in
            var copy = week
            copy.days = week.days.map { day -> TrainingPlanDay in
                var safeDay = day
                safeDay.sessions = day.sessions.map { workout -> PlannedSession in
                    var safe = workout
                    safe.plannedTrainingPlace = nil
                    safe.dailyAlternativeOriginal = nil
                    return safe
                }
                return safeDay
            }
            return copy
        }
        var plan = TrainingPlan(
            id: UUID(), ownerID: profile.userID, title: source.title, summary: source.summary,
            visibility: .privateOnly, version: 1, weeks: weeks, tags: source.tags,
            spotifyPlaylist: source.spotifyPlaylist,
            spotifyAutoplayOnWorkoutStart: source.spotifyAutoplayOnWorkoutStart,
            createdAt: Date(), updatedAt: Date(), startDate: source.startDate,
            builderProfile: source.builderProfile, trainingBlocks: source.trainingBlocks)
        plan.sharedSourceOwnerID = sourceOwnerID
        plan.sharedSourcePlanID = sourcePlanID
        if !plan.tags.contains(ATHLTHClubPlanSeparation.followTag) {
            plan.tags.append(ATHLTHClubPlanSeparation.followTag)
        }
        return addTrainingPlan(plan)
    }

    /// Puts the club's sessions into the personal plan the athlete already
    /// follows. With no personal plan, the follow stays on the calendar only.
    func activateClubPlan(_ source: TrainingPlan, sourceOwnerID: UUID?, sourcePlanID: UUID) -> Bool {
        if var personal = personalPlanHostingClubWork() {
            let calendar = Calendar.current
            guard let personalStart = personal.startDate, let sourceStart = source.startDate else { return false }
            let origin = calendar.startOfDay(for: personalStart)
            var added = false
            for (weekIndex, week) in source.weeks.enumerated() {
                for day in week.days {
                    let offset = weekIndex * 7 + max(day.dayIndex - 1, 0)
                    guard let date = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: sourceStart)) else { continue }
                    let into = calendar.dateComponents([.day], from: origin, to: calendar.startOfDay(for: date)).day ?? -1
                    guard into >= 0 else { continue }
                    let targetWeek = into / 7
                    let dayNumber = (into % 7) + 1
                    while personal.weeks.count <= targetWeek {
                        personal.weeks.append(makeEmptyWeek(number: personal.weeks.count + 1))
                    }
                    guard let dayIndex = personal.weeks[targetWeek].days.firstIndex(where: { $0.dayIndex == dayNumber })
                    else { continue }
                    for session in day.sessions where !session.isExplicitRestDay {
                        guard !personal.weeks[targetWeek].days[dayIndex].sessions.contains(where: { $0.id == session.id }) else { continue }
                        var copy = session
                        copy.plannedTrainingPlace = nil
                        let clock = copy.scheduledStart.map {
                            calendar.dateComponents([.hour, .minute, .second], from: $0)
                        }
                        copy.scheduledStart = calendar.date(
                            bySettingHour: clock?.hour ?? 18,
                            minute: clock?.minute ?? 0,
                            second: clock?.second ?? 0,
                            of: date
                        ) ?? date
                        personal.weeks[targetWeek].days[dayIndex].sessions.append(copy)
                        added = true
                    }
                }
            }
            let marker = ATHLTHClubPlanSeparation.activatedTag(sourcePlanID)
            let already = personal.tags.contains(marker)
            guard added || already else { return false }
            if !already { personal.tags.append(marker) }
            personal.version += 1
            personal.updatedAt = Date()
            replaceTrainingPlan(personal)
            return true
        }
        return addClubPlan(source, sourceOwnerID: sourceOwnerID, sourcePlanID: sourcePlanID)
    }

    /// A reusable copy in the personal library. Not the live club plan.
    func saveClubPlanToLibrary(_ source: TrainingPlan) -> Bool {
        let plan = TrainingPlan(
            id: UUID(), ownerID: profile.userID, title: source.title, summary: source.summary,
            visibility: .privateOnly, version: 1, weeks: source.weeks,
            tags: source.tags.filter { $0 != ATHLTHClubPlanSeparation.followTag && !$0.hasPrefix("athlth-club-activated:") },
            spotifyPlaylist: source.spotifyPlaylist,
            spotifyAutoplayOnWorkoutStart: source.spotifyAutoplayOnWorkoutStart,
            createdAt: Date(), updatedAt: Date(), startDate: nil,
            builderProfile: source.builderProfile, trainingBlocks: source.trainingBlocks)
        planTemplates.insert(plan, at: 0)
        persistPlanTemplates()
        return true
    }

    private func personalPlanHostingClubWork() -> TrainingPlan? {
        let hosts = trainingPlans.filter {
            !$0.tags.contains(ATHLTHClubPlanSeparation.followTag)
                && !isTrainingPlanPaused($0.id) && !isTrainingPlanDeactivated($0.id)
        }
        if let activePlan, hosts.contains(where: { $0.id == activePlan.id }) { return activePlan }
        return hosts.first
    }

    private func makeCatalogPlan(
        _ entry: TrainingPlanCatalogEntry,
        startDate: Date?,
        preferredDayIndexes: [Int]?
    ) -> TrainingPlan {
        let weekCount = min(
            max(entry.durationWeeks, 1),
            52
        )
        // A complete catalog may prescribe one through seven distinct
        // training days. Never silently add or drop sessions when saving.
        let sessionsPerWeek = entry.sessionsPerWeek
        // Public entry points validate the complete source pattern. No
        // invented fallback workouts when an external plan is malformed.
        let blueprints = entry.sessionBlueprints
        let targetDayIndexes =
            resolvedCatalogDayIndexes(
                preferredDayIndexes,
                sessionsPerWeek: sessionsPerWeek
            )

        func makeCatalogSession(
            _ blueprint: TrainingPlanCatalogSessionBlueprint,
            weekNumber: Int
        ) -> PlannedSession {
            // All catalog sessions share the same source of truth as the
            // library preview. Never create placeholder workouts.
            ATHLTHCatalogPlanSessionFactory.session(
                entry: entry, blueprint: blueprint, week: weekNumber
            )
        }

        var weeks = (1...weekCount).map(makeEmptyWeek)

        if let zoned = ATHLTHZonedPlanLibrary.plan(for: entry.slug) {
            // Zoned plans are real week-by-week programmes: never repeat the
            // same generic recipe across all weeks or lose their HR targets.
            for weekIndex in weeks.indices where weekIndex < zoned.weeks.count {
                let sourceWeek = zoned.weeks[weekIndex]
                // Preserve source week targets for calendar/plan progress.
                // They are catalog prescriptions, not observed performance.
                weeks[weekIndex].sourcePlanPhase = sourceWeek.phase
                weeks[weekIndex].sourcePlanRecoveryWeek = sourceWeek.isRecoveryWeek
                weeks[weekIndex].sourcePlanVolumePercent = sourceWeek.volumePercent
                weeks[weekIndex].sourcePlanRunningKilometers = sourceWeek.targetKm
                weeks[weekIndex].sourcePlanLongRunKilometers = sourceWeek.targetLongRunKm
                weeks[weekIndex].sourcePlanWeeklyLoadScore = sourceWeek.weeklyLoadScore
                let prescribed = ATHLTHZonedPlanLibrary.orderedRequiredSessions(in: sourceWeek)
                for (slot, sourceSession) in prescribed.enumerated() {
                    let dayIndex = slot < targetDayIndexes.count
                        ? targetDayIndexes[slot]
                        : ATHLTHZonedPlanLibrary.weekday(sourceSession.dayOfWeek)
                    guard let destination = weeks[weekIndex].days.firstIndex(where: {
                        $0.dayIndex == dayIndex
                    }), let workout = ATHLTHZonedPlanLibrary.plannedSession(
                        sourceSession, week: sourceWeek, sourcePlan: zoned
                    ) else { continue }
                    weeks[weekIndex].days[destination].sessions.append(workout)
                }
            }
        } else if let gymcoach = ATHLTHGymCoachStrengthLibrary.program(for: entry.slug) {
            // This is a source-authentic strength microcycle, not a generic
            // training-plan recipe. A/B rotations alternate across weeks.
            // No weights are guessed from uncalibrated training max values.
            for weekIndex in weeks.indices {
                let workouts = ATHLTHGymCoachStrengthLibrary.sourceWorkouts(
                    for: gymcoach, week: weekIndex + 1
                )
                for (slot, template) in workouts.enumerated() {
                    guard slot < targetDayIndexes.count,
                          let destination = weeks[weekIndex].days.firstIndex(where: {
                            $0.dayIndex == targetDayIndexes[slot]
                          }) else { continue }
                    weeks[weekIndex].days[destination].sessions.append(
                        ATHLTHGymCoachStrengthLibrary.plannedSession(
                            template, program: gymcoach, week: weekIndex + 1
                        )
                    )
                }
            }
        } else {
        for weekIndex in weeks.indices {
            for (slot, dayIndex) in
                targetDayIndexes.enumerated() {
                guard let actualDayIndex =
                        weeks[weekIndex]
                            .days
                            .firstIndex(
                                where: {
                                    $0.dayIndex == dayIndex
                                }
                            )
                else {
                    continue
                }

                let blueprint =
                    blueprints[slot % blueprints.count]

                weeks[weekIndex]
                    .days[actualDayIndex]
                    .sessions = [
                        makeCatalogSession(
                            blueprint,
                            weekNumber: weekIndex + 1
                        )
                    ]
            }
        }

        }

        let catalogTag = "catalog:\(entry.slug)"
        let versionTag =
            "catalog-version:\(entry.catalogVersion)"
        let resolvedStart = startDate.map {
            Calendar.current.startOfDay(for: $0)
        }
        let resolvedEnd = resolvedStart.flatMap {
            Calendar.current.date(
                byAdding: .day,
                value: max(weekCount * 7 - 1, 0),
                to: $0
            )
        }

        return TrainingPlan(
            id: UUID(),
            ownerID: profile.userID,
            title: entry.title,
            summary: entry.summary,
            visibility: .privateOnly,
            version: 1,
            weeks: weeks,
            tags:
                Array(
                    Set(
                        entry.tags +
                        [
                            catalogTag,
                            versionTag,
                            entry.category,
                            entry.level.lowercased()
                        ]
                    )
                ),
            createdAt: Date(),
            updatedAt: Date(),
            startDate: resolvedStart,
            endDate: resolvedEnd
        )
    }

    nonisolated static func catalogWeekStart(
        onOrAfter date: Date
    ) -> Date {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(
            .weekday,
            from: day
        )
        let daysToMonday =
            (9 - weekday) % 7

        return calendar.date(
            byAdding: .day,
            value: daysToMonday,
            to: day
        ) ?? day
    }

    private func resolvedCatalogDayIndexes(
        _ preferred: [Int]?,
        sessionsPerWeek: Int
    ) -> [Int] {
        if let preferred {
            let normalized =
                Array(
                    Set(
                        preferred.filter {
                            (1...7).contains($0)
                        }
                    )
                )
                .sorted()

            if normalized.count == sessionsPerWeek {
                return normalized
            }
        }

        // Use exactly the weekday presets shown in the plan picker.
        // Unsupported remote patterns are rejected before this path.
        return TrainingPlanCatalogEntry.defaultDayIndexes(
            for: sessionsPerWeek
        )
    }

    func saveSharedPlan(
        _ source: TrainingPlan,
        sourceOwnerID: UUID? = nil,
        sourcePlanID: UUID? = nil,
        sourceVersion: Int? = nil
    ) {
        // Training locations can contain home and hotel addresses. They are
        // per-athlete details, never part of a reusable shared plan.
        let shareableWeeks = source.weeks.map { week -> TrainingPlanWeek in
            var copy = week
            copy.days = week.days.map { day -> TrainingPlanDay in
                var safeDay = day
                safeDay.sessions = day.sessions.map { workout -> PlannedSession in
                    var safe = workout
                    safe.plannedTrainingPlace = nil
                    // The user's previous unswapped workout remains private
                    // and must not travel inside shared training plans.
                    safe.dailyAlternativeOriginal = nil
                    return safe
                }
                return safeDay
            }
            return copy
        }
        var copy = TrainingPlan(
            id: UUID(),
            ownerID: profile.userID,
            title: source.title,
            summary: source.summary,
            visibility: .privateOnly,
            version: 1,
            weeks: shareableWeeks,
            tags: source.tags,
            spotifyPlaylist: source.spotifyPlaylist,
            spotifyAutoplayOnWorkoutStart: source.spotifyAutoplayOnWorkoutStart,
            createdAt: Date(),
            updatedAt: Date(),
            startDate: nil,
            builderProfile: source.builderProfile,
            trainingBlocks: source.trainingBlocks
        )
        copy.sharedSourceOwnerID =
            source.sharedSourceOwnerID ?? sourceOwnerID ?? source.ownerID
        copy.sharedSourcePlanID =
            source.sharedSourcePlanID ?? sourcePlanID ?? source.id
        copy.sharedSourceVersion =
            source.sharedSourceVersion ?? sourceVersion ?? source.version

        planTemplates.insert(copy, at: 0)
        persistPlanTemplates()
    }

    @discardableResult
    func saveSharedWorkout(
        _ source: PlannedSession,
        sourceOwnerID: UUID? = nil,
        sourceSessionID: UUID? = nil
    ) -> UUID {
        var copy = PlannedSession(
            id: UUID(),
            title: source.title,
            kind: source.kind,
            scheduledStart: nil,
            durationMinutes: source.durationMinutes,
            targetDistanceKilometers: source.targetDistanceKilometers,
            targetPaceSecondsPerKilometer: source.targetPaceSecondsPerKilometer,
            routeID: source.routeID,
            exercises: source.exercises,
            notes: source.notes,
            runningWorkout: source.runningWorkout,
            runningWorkouts: source.runningWorkouts,
            gearIDs: source.gearIDs,
            audioCoachConfiguration:
                source.audioCoachConfiguration,
            spotifyPlaylist:
                source.spotifyPlaylist,
            spotifyAutoplayOnStart:
                source.spotifyAutoplayOnStart,
            spotifyIntervalTrack: source.spotifyIntervalTrack,
            targetAlertConfiguration:
                source.targetAlertConfiguration,
            routeAlertConfiguration:
                source.routeAlertConfiguration,
            ghostTargetDurationSeconds:
                source.ghostTargetDurationSeconds,
            ghostUpdates:
                source.ghostUpdates,
            workoutTemplateID:
                source.workoutTemplateID,
            workoutBlocks:
                source.workoutBlocks,
            workoutCategory:
                source.workoutCategory
        )
        copy.sharedSourceOwnerID =
            source.sharedSourceOwnerID ?? sourceOwnerID
        copy.sharedSourceSessionID =
            source.sharedSourceSessionID ?? sourceSessionID ?? source.id

        storeHeldRoutes(for: copy)
        savedWorkoutTemplates.insert(copy, at: 0)
        persistSavedWorkoutTemplates()
        // This is a derived library index, not the saved workout itself.
        // Defer its disk read/encode/write so a tap can navigate immediately.
        // The session is already account-scoped and queued for persistence.
        let savedSnapshot = copy
        let accountID = profile.userID
        Task { @MainActor in
            await Task.yield()
            ATHLTHWorkoutMainSectionLibrary.capture(
                savedSnapshot, userID: accountID
            )
        }
        return copy.id
    }

    /// The coach can offer the same workout again. It is kept only once.
    func hasSavedWorkout(title: String, notes: String, minutes: Int) -> Bool {
        savedWorkoutTemplates.contains {
            $0.title == title && ($0.notes ?? "") == notes && $0.durationMinutes == minutes
        }
    }

    /// Update the exact saved template rather than generating duplicate entries.
    /// Existing source attribution and the template identifier are preserved.
    @discardableResult
    func updateSavedWorkoutTemplate(_ source: PlannedSession, id: UUID) -> Bool {
        guard let index = savedWorkoutTemplates.firstIndex(where: { $0.id == id }) else {
            return false
        }
        var stored = savedWorkoutTemplates[index]
        stored.title = source.title
        stored.kind = source.kind
        stored.durationMinutes = source.durationMinutes
        stored.routeID = source.routeID
        stored.targetDistanceKilometers = source.targetDistanceKilometers
        stored.targetPaceSecondsPerKilometer = source.targetPaceSecondsPerKilometer
        stored.workoutBlocks = source.workoutBlocks
        stored.workoutCategory = source.workoutCategory
        stored.exercises = source.exercises
        stored.notes = source.notes
        stored.runningWorkout = source.runningWorkout
        stored.runningWorkouts = source.runningWorkouts
        storeHeldRoutes(for: stored)
        savedWorkoutTemplates[index] = stored
        persistSavedWorkoutTemplates()
        ATHLTHWorkoutMainSectionLibrary.capture(stored, userID: profile.userID)
        return true
    }

    func deleteSavedWorkoutTemplate(_ workoutID: UUID) {
        if savedWorkoutTemplates.contains(where: { $0.id == workoutID }) {
            ATHLTHAccountLibraryDeletions.record(.savedWorkout, workoutID, userID: profile.userID, defaults: defaults)
        }
        savedWorkoutTemplates.removeAll { $0.id == workoutID }
        persistSavedWorkoutTemplates()
    }

    func saveSharedRoute(
        _ source: TrainingRoute,
        sourceOwnerID: UUID? = nil,
        sourceRouteID: UUID? = nil
    ) {
        let copy = source.privateCopy(
            for: profile.userID, sourceOwnerID: sourceOwnerID, sourceRouteID: sourceRouteID
        )
        // The same route may already follow a planned workout. Keep that one.
        if let known = savedRoutes.first(where: {
            $0.followsWorkoutOnly && $0.sharedSourceRouteID == copy.sharedSourceRouteID &&
                $0.coordinates == copy.coordinates
        }) {
            saveWorkoutRoute(known.id)
            return
        }
        savedRoutes.insert(copy, at: 0)
    }

    /// Build an immutable point-in-time snapshot only when a write actually
    /// proceeds. The old path copied the entire plan/workout graph for every
    /// keystroke or quick add even when a subsequent edit cancelled that write.
    private func accountTrainingSnapshot() -> AccountTrainingContent {
        let signpost = ATHLTHPerformance.begin("TrainingContentSnapshot")
        defer { ATHLTHPerformance.end("TrainingContentSnapshot", id: signpost) }
        return AccountTrainingContent(
            activePlan: activePlan,
            pausedTrainingPlanIDs: pausedTrainingPlanIDs,
            deactivatedTrainingPlanIDs: deactivatedTrainingPlanIDs,
            scheduledPlans: scheduledPlans,
            planTemplates: planTemplates,
            savedWorkoutTemplates: savedWorkoutTemplates,
            standalonePlannedSessions: standalonePlannedSessions,
            standaloneWorkoutTombstones: standaloneWorkoutTombstones,
            pendingAccountPlanDeletions: pendingAccountPlanDeletions,
            recordedPlannedWorkoutTimes: recordedPlannedWorkoutTimes,
            manuallyCompletedPlanSessions: manuallyCompletedPlanSessions,
            skippedPlanSessions: skippedPlanSessions,
            linkedHealthWorkoutsByPlanSession: linkedHealthWorkoutsByPlanSession,
            savedRoutes: savedRoutes,
            onboardingProfile: onboardingProfile,
            pendingCoachPlanProposal: pendingCoachPlanProposal,
            coachPlanAdaptationHistory: coachPlanAdaptationHistory
        )
    }

    @discardableResult
    private func persistAccountContent(
        immediate: Bool = false
    ) -> Bool {
        guard !loadingAccountContent,
              let userID = localAccountID
        else {
            return false
        }

        if immediate, blockedCorruptAccountID != userID {
            alignWorkoutRoutes(owner: userID)
        }

        accountContentSaveTask?.cancel()
        accountContentSaveTask = nil

        // A newer/incompatible or corrupted snapshot must not be replaced
        // by an empty model merely because JSON decoding returned nil.
        if blockedCorruptAccountID == userID {
            return false
        }

        if immediate {
            // Explicit checkpoints and account changes remain synchronous to
            // guarantee durability before switching/reloading the account.
            return writeAccountContent(
                accountTrainingSnapshot(), userID: userID
            )
        }

        accountContentSaveTask =
            Task { @MainActor [weak self] in
                do {
                    try await Task.sleep(for: .milliseconds(400))
                } catch {
                    return
                }
                guard !Task.isCancelled,
                      let self,
                      !self.loadingAccountContent,
                      self.localAccountID == userID
                else {
                    return
                }

                // A route change here schedules another save. This one
                // already contains it.
                if self.alignWorkoutRoutes(owner: userID) {
                    self.accountContentSaveTask?.cancel()
                }
                // Snapshot the *latest* state after the debounce, not stale
                // state from the tap that originally scheduled this task.
                self.writeAccountContent(
                    self.accountTrainingSnapshot(), userID: userID
                )
                self.accountContentSaveTask = nil
            }
        // A deferred write has been scheduled, not yet committed.
        // Callers requiring durability must pass immediate: true.
        return true
    }

    @discardableResult
    private func writeAccountContent(
        _ content: AccountTrainingContent,
        userID: UUID
    ) -> Bool {
        let signpost = ATHLTHPerformance.begin("TrainingLocalWrite")
        defer { ATHLTHPerformance.end("TrainingLocalWrite", id: signpost) }
        guard blockedCorruptAccountID != userID else {
            return false
        }
        do {
            try ATHLTHAccountTrainingCommit.save(
                content, userID: userID, defaults: defaults
            ) {
                ATHLTHTrainingDataChangeSignal.post(userID: userID)
            }
            failedTrainingWriteNeedsRetry = false
            if trainingStorageError != nil {
                trainingStorageError = nil
            }
            return true
        } catch {
            failedTrainingWriteNeedsRetry = true
            // A missing save must not notify the cloud, reset the editor,
            // or be presented to the athlete as a successful checkpoint.
            // Keep the in-memory snapshot available for a manual retry.
            ATHLTHPerformance.event("TrainingLocalWriteFailed")
            trainingStorageError = ATHLTHLocalization.choose(
                english: "Training changes could not be saved on this device. Your edits remain open. Please retry before leaving the app.",
                norwegian: "Treningsendringene ble ikke lagret på enheten. Endringene er fortsatt åpne. Prøv igjen før du lukker appen."
            )
            return false
        }
    }

    func reloadTrainingContent() {
        guard signedIn,
              blockedCorruptAccountID != profile.userID else { return }
        // Reload would discard the current editor graph. A scheduled write
        // or a previously failed save must be committed first. Dismissing
        // the alert alone cannot turn failed data into a saved revision.
        if accountContentSaveTask != nil || failedTrainingWriteNeedsRetry {
            guard checkpointTrainingContent() else { return }
        }
        localAccountID = nil
        activateLocalAccount(profile.userID)
    }

    @discardableResult
    func checkpointTrainingContent() -> Bool {
        persistAccountContent(immediate: true)
    }

    func dismissTrainingStorageError() {
        trainingStorageError = nil
    }

    private func activateLocalAccount(_ userID: UUID) {
        guard localAccountID != userID else { return }
        let signpost = ATHLTHPerformance.begin("AccountLocalActivation")
        defer { ATHLTHPerformance.end("AccountLocalActivation", id: signpost) }
        persistAccountContent(immediate: true)
        loadingAccountContent = true
        localAccountID = userID
        accountPlansLoaded = false
        // Restore a single per-account manual timer before any new workout
        // admission on this installation. A valid checkpoint occupies the
        // same universal recording slot as running and strength.
        ATHLTHManualTimedCapture.switchAccount(userID, defaults: defaults)
        ATHLTHStructuredCaptureAdmission.switchAccount(userID, defaults: defaults)
        aiHealthDataSharingEnabled =
            AccountLocalStorage.read(
                Bool.self,
                name: "aiHealthDataConsent",
                userID: userID,
                defaults: defaults
            ) ?? false
        let rawTrainingSnapshot = defaults.data(
            forKey: AccountLocalStorage.key("training", userID: userID)
        )
        let stored = rawTrainingSnapshot.flatMap {
            try? JSONDecoder().decode(AccountTrainingContent.self, from: $0)
        }
        blockedCorruptAccountID = rawTrainingSnapshot != nil && stored == nil
            ? userID : nil
        if blockedCorruptAccountID == userID {
            // Do not erase unrecognized on-device data during a future-version
            // rollback or an interrupted upgrade. Leave recovery to a
            // deliberate restore while retaining the original bytes.
            trainingStorageError = ATHLTHLocalization.choose(
                english: "Saved training data could not be read. ATHLTH has protected the original data and will not overwrite it. Restore a verified backup or contact support before making changes.",
                norwegian: "Lagrede treningsdata kunne ikke leses. ATHLTH har beskyttet originaldataene og vil ikke overskrive dem. Gjenopprett en verifisert sikkerhetskopi eller kontakt brukerstøtte før du gjør endringer."
            )
        }
        let mayMigrate = !defaults.bool(forKey: AccountLocalStorage.key("legacyMigrated", userID: userID))
        let ownsUnlabelledLegacy = defaults.string(forKey: "legacy.trainingOwner") == userID.uuidString
        let legacyPlan = mayMigrate ? Self.loadActivePlan(from: defaults) : nil
        activePlan = stored?.activePlan ?? (legacyPlan?.ownerID == userID ? legacyPlan : nil)
        pausedTrainingPlanIDs = stored?.pausedTrainingPlanIDs ?? []
        deactivatedTrainingPlanIDs = stored?.deactivatedTrainingPlanIDs ?? []
        scheduledPlans = stored?.scheduledPlans ?? (mayMigrate ? Self.loadScheduledPlans(from: defaults).filter { $0.ownerID == userID } : [])
        planTemplates = stored?.planTemplates ?? (mayMigrate ? Self.loadPlanTemplates(from: defaults).filter { $0.ownerID == userID } : [])
        savedRoutes = stored?.savedRoutes ?? (mayMigrate ? Self.loadSavedRoutes(from: defaults).filter { $0.ownerID == userID } : [])
        savedWorkoutTemplates = stored?.savedWorkoutTemplates ?? (mayMigrate && ownsUnlabelledLegacy ? Self.loadSavedWorkoutTemplates(from: defaults) : [])
        standalonePlannedSessions =
            (stored?.standalonePlannedSessions ?? [])
                .sorted {
                    ($0.scheduledStart ?? .distantFuture) <
                    ($1.scheduledStart ?? .distantFuture)
                }
        // Account-scoped, idempotent upgrade. Do not decode a second RepDB
        // catalog on ordinary launches without legacy public references.
        let loadedPlans = [activePlan].compactMap { $0 } + scheduledPlans + planTemplates
        if loadedPlans.contains(where: { ATHLTHWorkoutExerciseBinding.needsDuplicateMigration($0) }) ||
            (savedWorkoutTemplates + standalonePlannedSessions).contains(where: {
                ATHLTHWorkoutExerciseBinding.needsDuplicateMigration($0)
            }) {
            let index = ATHLTHWorkoutExerciseBinding.DuplicateIndex(library: ExerciseLibraryStore().allExercises)
            activePlan = activePlan.map { index.migrate($0) }
            scheduledPlans = scheduledPlans.map { index.migrate($0) }
            planTemplates = planTemplates.map { index.migrate($0) }
            savedWorkoutTemplates = savedWorkoutTemplates.map { index.migrate($0) }
            standalonePlannedSessions = standalonePlannedSessions.map { index.migrate($0) }
        }
        pendingAccountPlanDeletions = stored?.pendingAccountPlanDeletions ?? []
        pendingAccountPlanDeletions.subtract(accountPlanDocuments.map(\.id))
        standaloneWorkoutTombstones = stored?.standaloneWorkoutTombstones ?? []
        standaloneWorkoutTombstones.subtract(standalonePlannedSessions.map(\.id))
        recordedPlannedWorkoutTimes = stored?.recordedPlannedWorkoutTimes ?? [:]
        manuallyCompletedPlanSessions = stored?.manuallyCompletedPlanSessions ?? (mayMigrate && ownsUnlabelledLegacy ? Self.loadManuallyCompletedPlanSessions(from: defaults) : [])
        skippedPlanSessions = stored?.skippedPlanSessions ?? []
        linkedHealthWorkoutsByPlanSession = stored?.linkedHealthWorkoutsByPlanSession ?? [:]
        pendingCoachPlanProposal = stored?.pendingCoachPlanProposal
        coachPlanAdaptationHistory = stored?.coachPlanAdaptationHistory ?? []
        onboardingProfile = stored?.onboardingProfile
        if stored == nil && mayMigrate && ownsUnlabelledLegacy,
           let data = defaults.data(forKey: "legacy.onboardingProfile") {
            onboardingProfile = try? JSONDecoder().decode(OnboardingProfileData.self, from: data)
        }
        // Never mark legacy data as migrated until an actual account-scoped
        // snapshot has been encoded and verified. Otherwise a failed write
        // could permanently hide the user's old training plans on relaunch.
        loadingAccountContent = false
        migrateLegacyTrainingPlanIfNeeded()
        refreshActivePlanForToday()
        if mayMigrate {
            if persistAccountContent(immediate: true) {
                defaults.set(
                    true, forKey: AccountLocalStorage.key(
                        "legacyMigrated", userID: userID
                    )
                )
            }
        } else {
            persistAccountContent()
        }

        // Do not create an index from empty fallback state while a valid
        // account snapshot is temporarily unreadable.
        guard blockedCorruptAccountID != userID else { return }

        // Index previously saved main workouts once on upgrade, including
        // personal sessions and all calendar plans. Later edits use the
        // normal save-time hooks; app launches do not rescan the library.
        let indexKey = AccountLocalStorage.key(
            "workoutMainSectionsIndexedV1", userID: userID
        )
        if !defaults.bool(forKey: indexKey) {
            let planWorkouts = ([activePlan].compactMap { $0 } + scheduledPlans)
                .flatMap(\.weeks).flatMap(\.days).flatMap(\.sessions)
            ATHLTHWorkoutMainSectionLibrary.captureAll(
                planWorkouts + savedWorkoutTemplates + standalonePlannedSessions,
                userID: userID
            )
            defaults.set(true, forKey: indexKey)
        }
    }

    private func persistActivePlan() {
        persistAccountContent()
    }

    private func persistScheduledPlans() {
        persistAccountContent()
    }

    private func persistSavedRoutes() {
        persistAccountContent()
    }

    private static func loadSavedRoutes(from defaults: UserDefaults) -> [TrainingRoute] {
        guard let data = defaults.data(forKey: "session.savedRoutes"),
              let routes = try? JSONDecoder().decode([TrainingRoute].self, from: data)
        else {
            return []
        }

        return routes.sorted { $0.createdAt > $1.createdAt }
    }

    private func persistPlanTemplates() {
        persistAccountContent()
    }

    private func persistManuallyCompletedPlanSessions() {
        persistAccountContent()
    }

    private static func loadManuallyCompletedPlanSessions(
        from defaults: UserDefaults
    ) -> Set<String> {
        guard let data = defaults.data(
            forKey: "session.manuallyCompletedPlanSessions"
        ),
        let values = try? JSONDecoder().decode([String].self, from: data)
        else {
            return []
        }

        return Set(values)
    }

    private static func manualCompletionKey(
        planID: UUID,
        sessionID: UUID
    ) -> String {
        "\(planID.uuidString.lowercased())|\(sessionID.uuidString.lowercased())"
    }

    private func persistSavedWorkoutTemplates() {
        persistAccountContent()
    }

    private static func loadSavedWorkoutTemplates(
        from defaults: UserDefaults
    ) -> [PlannedSession] {
        guard let data = defaults.data(forKey: "session.savedWorkoutTemplates"),
              let workouts = try? JSONDecoder().decode([PlannedSession].self, from: data)
        else {
            return []
        }

        return workouts
    }

    private static func loadActivePlan(from defaults: UserDefaults) -> TrainingPlan? {
        guard let data = defaults.data(forKey: "session.activeTrainingPlan") else {
            return nil
        }

        return try? JSONDecoder().decode(TrainingPlan.self, from: data)
    }

    private static func loadScheduledPlans(
        from defaults: UserDefaults
    ) -> [TrainingPlan] {
        guard let data = defaults.data(
            forKey: "session.scheduledTrainingPlans"
        ),
        let plans = try? JSONDecoder().decode(
            [TrainingPlan].self,
            from: data
        )
        else {
            return []
        }

        return plans
    }

    private static func loadPlanTemplates(from defaults: UserDefaults) -> [TrainingPlan] {
        guard let data = defaults.data(forKey: "session.trainingPlanTemplates"),
              let plans = try? JSONDecoder().decode([TrainingPlan].self, from: data)
        else {
            return []
        }

        return plans
    }

    private func makeEmptyWeek(number: Int) -> TrainingPlanWeek {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")

        let dayNames = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

        return TrainingPlanWeek(
            id: UUID(),
            weekNumber: number,
            title: "Week \(number)",
            days: dayNames.enumerated().map { index, title in
                TrainingPlanDay(
                    id: UUID(),
                    dayIndex: index + 1,
                    title: title,
                    sessions: []
                )
            }
        )
    }
}

#if targetEnvironment(simulator)
extension AppSessionStore {
    /// Example routes for the Explore map in App Store pictures.
    func showStoreDemoRoutes(_ routes: [TrainingRoute]) {
        guard ATHLTHStoreDemo.isActive else { return }
        loadingAccountContent = true
        savedRoutes = routes
    }

    /// App Store pictures only. Nothing is written to storage.
    private func applyStoreDemo() {
        loadingAccountContent = true
        profile = ATHLTHStoreDemo.ownProfile
        signedIn = true
        onboardingCompleted = true
        subscriptionAccess = SubscriptionAccess(state: .paid, source: .serverVerified)
        if !ATHLTHStoreScene.startsWithoutPlan { activePlan = ATHLTHStoreDemo.plan }
        for item in ATHLTHStoreDemo.completedSessions {
            let key = Self.manualCompletionKey(planID: ATHLTHStoreDemo.planID, sessionID: item.session)
            manuallyCompletedPlanSessions.insert(key)
            linkedHealthWorkoutsByPlanSession[key] = item.workout
        }
    }
}
#endif

/// A plan workout was linked to its Apple Health recording when it was
/// finished. The app only keeps the latest months of recordings in memory, so
/// a recording that is merely not loaded must not undo the completion.
enum ATHLTHPlanLinkedCompletionPolicy {
    /// Call only when a link exists and its recording is not in the list.
    /// Within the loaded period a missing recording has been deleted.
    static func staysCompleted(plannedDate: Date?, oldestLoaded: Date?) -> Bool {
        guard let oldestLoaded else { return true }
        guard let plannedDate else { return false }
        // The workout may have been done some days before or after its day.
        return plannedDate < oldestLoaded.addingTimeInterval(7 * 86_400)
    }
}
