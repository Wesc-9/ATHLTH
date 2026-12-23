import Combine
import Foundation
@preconcurrency import HealthKit
@preconcurrency import WatchConnectivity

enum AppleWatchConnectionState: Equatable {
    case checking
    case unsupported
    case notPaired
    case appNotInstalled
    case ready

    var isReady: Bool {
        self == .ready
    }

    var subtitle: String {
        switch self {
        case .checking:
            return ATHLTHLocalization.choose(english: "Checking Apple Watch", norwegian: "Sjekker Apple Watch")
        case .unsupported:
            return ATHLTHLocalization.choose(english: "Apple Watch connection is unavailable on this device", norwegian: "Apple Watch kan ikke kobles til denne enheten")
        case .notPaired:
            return ATHLTHLocalization.choose(english: "No paired Apple Watch found", norwegian: "Fant ingen tilkoblet Apple Watch")
        case .appNotInstalled:
            return ATHLTHLocalization.choose(english: "ATHLTH Watch app is not installed yet", norwegian: "ATHLTH er ikke installert på klokken ennå")
        case .ready:
            return ATHLTHLocalization.choose(english: "ATHLTH Watch app installed", norwegian: "ATHLTH er installert på klokken")
        }
    }
}

enum AppleWatchWorkoutLaunchError: LocalizedError {
    case watchUnavailable
    case launchAlreadyInProgress
    case workoutAlreadyActive
    case watchWorkoutStatusUnconfirmed
    case watchLockedOrPasscodeRequired

    var errorDescription: String? {
        switch self {
        case .watchUnavailable:
            return ATHLTHLocalization.choose(
                english:
                    "Apple Watch is not ready to start an ATHLTH workout.",
                norwegian:
                    "Apple Watch er ikke klar til å starte en ATHLTH-økt."
            )

        case .launchAlreadyInProgress:
            return ATHLTHLocalization.choose(
                english:
                    "ATHLTH is already starting a workout on Apple Watch.",
                norwegian:
                    "ATHLTH starter allerede en økt på Apple Watch."
            )

        case .workoutAlreadyActive:
            return ATHLTHLocalization.choose(
                english:
                    "Another ATHLTH workout is already active. Finish it before starting a new workout.",
                norwegian:
                    "En annen ATHLTH-økt er allerede aktiv. Avslutt den før du starter en ny økt."
            )

        case .watchWorkoutStatusUnconfirmed:
            return ATHLTHLocalization.choose(
                english:
                    "ATHLTH could not verify that Apple Watch is ready for a new workout. Check the Watch and try again. No new workout was started.",
                norwegian:
                    "ATHLTH fikk ikke bekreftet at Apple Watch er klar for en ny økt. Sjekk klokken og prøv igjen. Ingen ny økt ble startet."
            )

        case .watchLockedOrPasscodeRequired:
            return ATHLTHLocalization.choose(
                english:
                    "Apple Watch is locked. Unlock your watch with your passcode, then try starting the workout again.",
                norwegian:
                    "Apple Watch er låst. Lås opp klokken med koden din, og prøv å starte økten på nytt."
            )
        }
    }
}

private final class IPhoneWorkoutActivityLock:
    @unchecked Sendable {
    private let lock = NSLock()
    private var active = false
    private var title: String?

    func update(
        active: Bool,
        title: String?
    ) {
        lock.lock()
        self.active = active
        self.title = title
        lock.unlock()
    }

    func snapshot() -> (
        active: Bool,
        title: String?
    ) {
        lock.lock()
        let result = (
            active: active,
            title: title
        )
        lock.unlock()
        return result
    }
}

// Reply, failure and timeout may race. Complete the continuation only once.
private final class WatchWorkoutActivityProbeContinuation: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation:
        CheckedContinuation<WatchWorkoutActivityState?, Never>?

    init(
        _ continuation:
            CheckedContinuation<WatchWorkoutActivityState?, Never>
    ) {
        self.continuation = continuation
    }

    func complete(_ activity: WatchWorkoutActivityState?) {
        lock.lock()
        let waiting = continuation
        continuation = nil
        lock.unlock()
        waiting?.resume(returning: activity)
    }

    nonisolated func makeReplyHandler() -> ([String: Any]) -> Void {
        { [self] reply in
            guard reply[WatchTransferMetadataKey.kind] as? String ==
                    WatchTransferKind.workoutActivityState.rawValue,
                  let data = reply[WatchTransferMetadataKey.payload] as? Data,
                  let activity = try? JSONDecoder().decode(
                      WatchWorkoutActivityState.self,
                      from: data
                  )
            else {
                complete(nil)
                return
            }
            complete(activity)
        }
    }

    nonisolated func makeErrorHandler() -> (Error) -> Void {
        { [self] _ in
            complete(nil)
        }
    }
}

// A relay identity is only usable when the Watch confirms the identical
// UUID was staged. A timeout or reply from a previous command is rejection.
private final class WatchRemoteLaunchIdentityAck: @unchecked Sendable {
    private let lock = NSLock()
    private let expectedID: UUID
    private var continuation: CheckedContinuation<Bool, Never>?

    init(expectedID: UUID, continuation: CheckedContinuation<Bool, Never>) {
        self.expectedID = expectedID
        self.continuation = continuation
    }

    func complete(_ accepted: Bool) {
        lock.lock()
        let waiting = continuation
        continuation = nil
        lock.unlock()
        waiting?.resume(returning: accepted)
    }

    nonisolated func reply(_ payload: [String: Any]) {
        let matches = payload[WatchTransferMetadataKey.kind] as? String ==
                WatchTransferKind.workoutRemoteLaunchIdentity.rawValue &&
            payload[WatchTransferMetadataKey.relayRequestID] as? String ==
                expectedID.uuidString &&
            payload[WatchTransferMetadataKey.workoutAllowed] as? Bool == true
        complete(matches)
    }

    nonisolated func failed(_ error: Error) {
        complete(false)
    }
}

private struct IncomingWatchPayload: Sendable {
    let kind: String?
    let probeID: String?
    let data: Data?
    let sentAt: TimeInterval?

    init(_ payload: [String: Any]) {
        kind = payload[WatchTransferMetadataKey.kind] as? String
        probeID = payload[WatchTransferMetadataKey.probeID] as? String
        data = payload[WatchTransferMetadataKey.payload] as? Data
        sentAt = payload[WatchTransferMetadataKey.sentAt] as? TimeInterval
    }
}

/// A pairing/installation check is not the same as a recent live Watch handshake.
/// Keep this calculation testable without requiring physical Watch hardware.
enum AppleWatchLinkVerificationPolicy {
    enum NativeLaunchReadiness: Equatable {
        case ready, waitForActivation, unavailable
    }

    // An installed, paired Watch may have a sleeping counterpart app.
    // HealthKit, not WCSession reachability or a cached ping, owns native launch.
    static func nativeLaunchReadiness(_ state: AppleWatchConnectionState) -> NativeLaunchReadiness {
        switch state {
        case .ready: return .ready
        case .checking: return .waitForActivation
        case .unsupported, .notPaired, .appNotInstalled: return .unavailable
        }
    }

    static func permitsPendingLaunch(capturedGeneration: UUID, currentGeneration: UUID,
                                     cancelled: Bool) -> Bool {
        !cancelled && capturedGeneration == currentGeneration
    }

    static func isFresh(
        lastVerifiedAt: Date?,
        now: Date,
        validFor: TimeInterval = 120
    ) -> Bool {
        guard let lastVerifiedAt else { return false }
        let age = now.timeIntervalSince(lastVerifiedAt)
        return age >= 0 && age <= validFor
    }
}

/// Retry only preflight queries and identity staging, never the HealthKit
/// start itself. A brief WCSession transition must not abort an otherwise
/// valid launch. Revalidate account/recording ownership around every await.
@MainActor
enum AppleWatchLaunchPreflightRetry {
    static func confirm(
        budget: Duration = .seconds(8),
        pause: Duration = .milliseconds(250),
        validate: () throws -> Void,
        attempt: () async throws -> Bool
    ) async throws -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: budget)
        while true {
            try Task.checkCancellation()
            try validate()
            let confirmed = try await attempt()
            try Task.checkCancellation()
            try validate()
            if confirmed { return true }
            if clock.now >= deadline { return false }
            try await Task.sleep(for: pause)
            if clock.now >= deadline { return false }
        }
    }
}

/// A cached Watch activity is ambiguous when WatchConnectivity is offline.
/// Preserve the recording lock, but explain why starting is blocked.
enum AppleWatchActivityStartPolicy {
    enum CheckResult: Equatable {
        case clear
        case active
        case unconfirmed
    }

    /// Reachable Watch: require an actual, non-stale HealthKit activity reply.
    /// Sleeping/offline Watch: preserve the existing iPhone fallback unless
    /// the last reported activity was active (never clear that lock by age).
    static func resolve(
        watchReachable: Bool,
        cachedActive: Bool,
        reply: WatchWorkoutActivityState?,
        replyIsCurrent: Bool
    ) -> CheckResult {
        guard watchReachable else {
            return cachedActive ? .unconfirmed : .clear
        }
        guard let reply, replyIsCurrent else {
            return .unconfirmed
        }
        return reply.isActive ? .active : .clear
    }

    static func blockingError(
        hasActiveWatchWorkout: Bool,
        isWatchReachable: Bool
    ) -> AppleWatchWorkoutLaunchError {
        if hasActiveWatchWorkout && !isWatchReachable {
            return .watchWorkoutStatusUnconfirmed
        }
        return .workoutAlreadyActive
    }
}

@MainActor
final class AppleWatchConnectionStore: NSObject, ObservableObject, @unchecked Sendable {
    @Published private(set) var state: AppleWatchConnectionState = .checking
    @Published private(set) var lastCompletedWorkout: WatchWorkoutResult?
    @Published private(set) var pendingWorkoutResults:
        [WatchWorkoutResult] = []
    @Published private(set) var lastStrengthCommand: WatchStrengthCommand?
    @Published private(set) var pendingStrengthCommands:
        [WatchStrengthCommand] = []
    @Published private(set) var lastSpotifyCommand: WatchSpotifyCommand?
    @Published private(set) var latestAIConversationRequestID: UUID?
    @Published private(set) var workoutLaunchInProgress = false
    @Published private(set) var workoutLaunchError: String?
    @Published private(set) var watchWorkoutActivityState:
        WatchWorkoutActivityState?
    // Fires even if the regular workout-history result is already consumed.
    @Published private(set) var latestRelayCompletionRequestID: UUID?

    private let localWorkoutActivityLock =
        IPhoneWorkoutActivityLock()
    private var lastWatchWorkoutActivitySentAt:
        TimeInterval = 0
    private var currentATHLTHAccountID: UUID?
    private var launchAccountGeneration = UUID()
    var strengthExercisePickerHandler: (@MainActor (WatchStrengthExercisePickerRequest) -> WatchStrengthExercisePickerReply)?
    var sharedLobbyRequestHandler: (@MainActor (WatchSharedLobbyRequest) async -> WatchSharedLobbyReply)?

    func setCurrentAccount(_ userID: UUID?) {
        if currentATHLTHAccountID != userID {
            launchAccountGeneration = UUID()
            currentATHLTHAccountID = userID
        }
        // Reattach the canonical account's Watch activity observer after
        // temporary inspection/test stores have been deallocated.
        ATHLTHWorkoutRecordingArbiter.watchConnection = self
    }

    // Diagnostics are intentionally separate from isReady. Apple's
    // isReachable only means the counterpart app is currently active;
    // it is not an installation check.
    @Published private(set) var paired: Bool?
    @Published private(set) var watchAppInstalled: Bool?
    @Published private(set) var reachable = false
    @Published private(set) var activationStateText = ATHLTHLocalization.choose(english: "Not activated", norwegian: "Ikke aktivert")
    @Published private(set) var lastVerifiedAt: Date?
    @Published private(set) var deviceDiagnostics: ATHLTHWatchDeviceDiagnostics?
    @Published private(set) var diagnosticMessage: String?
    @Published private(set) var diagnosticInProgress = false
    struct LinkCheckEvent: Identifiable {
        let id = UUID()
        let date = Date()
        let message: String
    }
    @Published private(set) var linkCheckHistory: [LinkCheckEvent] = []
    @Published private(set) var verificationInProgress = false
    @Published private(set) var connectivityError: String?

    private let healthStore = HKHealthStore()
    private var verificationRequested = true
    private var lastProbeID: String?
    private var handledWorkoutResultIDs:
        [UUID] = []
    private var handledWorkoutOriginalIDs: [UUID] = []
    private var handledStrengthCommandIDs:
        [UUID] = []
    private static let handledWorkoutResultsKey =
        "athlth.watch.handledWorkoutResultIDs.v1"
    private static let handledWorkoutOriginalsKey =
        "athlth.watch.handledWorkoutOriginalIDs.v1"
    private static let handledStrengthCommandsKey =
        "athlth.watch.handledStrengthCommandIDs.v1"
    private static let pendingStrengthCommandsKey =
        "athlth.watch.pendingStrengthCommands.v1"
    private static let pendingWorkoutResultsKey =
        "athlth.watch.pendingWorkoutResults.v1"
    private static let relayCompletionReceiptsKey =
        "athlth.watch.relayCompletionReceipts.v1"
    private var relayCompletionReceipts: [WatchRemoteLaunchCompletionReceipt] = []
    private var lastSpotifyCommandSentAt:
        Date = .distantPast
    private var latestWatchOwnerID: UUID?
    private var latestWatchWorkoutSetupMode: String?
    private var latestTodaySnapshot =
        WatchTodaySnapshot(
            workout: nil,
            updatedAt: .distantPast
        )

    var session: WCSession? {
        guard ATHLTHDeviceRole.supportsDirectAppleWatch else {
            return nil
        }

        return WCSession.isSupported()
            ? WCSession.default
            : nil
    }

    override init() {
        super.init()
        ATHLTHWorkoutRecordingArbiter.watchConnection = self

        if let data = UserDefaults.standard.data(
            forKey: Self.relayCompletionReceiptsKey
        ), let stored = try? JSONDecoder().decode(
            [WatchRemoteLaunchCompletionReceipt].self, from: data
        ) {
            relayCompletionReceipts = stored.filter {
                $0.endedAt >= Date().addingTimeInterval(-30 * 86_400)
            }
        }

        if let stored =
                UserDefaults.standard
                    .stringArray(
                        forKey:
                            Self.handledWorkoutResultsKey
                    ) {
            handledWorkoutResultIDs =
                stored
                    .compactMap(
                        UUID.init(uuidString:)
                    )
        }

        if let stored = UserDefaults.standard.stringArray(
            forKey: Self.handledWorkoutOriginalsKey
        ) {
            handledWorkoutOriginalIDs = stored.compactMap(UUID.init(uuidString:))
        }

        if let stored =
                UserDefaults.standard
                    .stringArray(
                        forKey:
                            Self.handledStrengthCommandsKey
                    ) {
            handledStrengthCommandIDs =
                stored
                    .compactMap(
                        UUID.init(uuidString:)
                    )
        }

        if let data =
                UserDefaults.standard.data(
                    forKey:
                        Self.pendingWorkoutResultsKey
                ),
           let pending =
                try? JSONDecoder().decode(
                    [WatchWorkoutResult].self,
                    from: data
                ) {
            pendingWorkoutResults =
                ATHLTHWatchWorkoutResultIdentity.restorePending(
                    pending,
                    handledReceiptIDs: handledWorkoutResultIDs,
                    handledOriginalIDs: handledWorkoutOriginalIDs
                )
            lastCompletedWorkout =
                pendingWorkoutResults.first
        }

        if let data =
                UserDefaults.standard.data(
                    forKey:
                        Self.pendingStrengthCommandsKey
                ),
           let pending =
                try? JSONDecoder().decode(
                    [WatchStrengthCommand].self,
                    from: data
                ) {
            pendingStrengthCommands =
                pending
                    .filter {
                        !handledStrengthCommandIDs
                            .contains($0.id)
                    }
                    .sorted {
                        $0.sentAt < $1.sentAt
                    }
            lastStrengthCommand =
                pendingStrengthCommands.first
        }

        // WatchConnectivity tracks Apple Watch availability independently
        // of workout capture. The user chooses iPhone or Apple Watch when
        // starting each workout; this store only reports Watch readiness.
    }

    var isReady: Bool {
        state.isReady
    }

    /// Pairing + installation alone does not prove the Watch is nearby.
    /// WCSession reachability only covers the active Watch app, so a fresh
    /// acknowledgement is accepted for a short window as well.
    var isVerifiedForLiveLaunch: Bool {
        guard isReady else { return false }
        if reachable { return true }
        return AppleWatchLinkVerificationPolicy.isFresh(
            lastVerifiedAt: lastVerifiedAt,
            now: Date()
        )
    }

    /// A cached active workout must not be cleared just because the Watch is
    /// temporarily unreachable. Show a specific recovery message instead.
    var blockedWatchWorkoutLaunchError: AppleWatchWorkoutLaunchError {
        AppleWatchActivityStartPolicy.blockingError(
            hasActiveWatchWorkout: hasActiveWatchWorkout,
            isWatchReachable: reachable
        )
    }

    var hasActiveWatchWorkout: Bool {
        watchWorkoutActivityState?
            .isActive == true
    }

    /// A failed or timed-out probe never proves that the Watch is idle.
    /// An offline Watch retains the original iPhone fallback unless it last
    /// reported an active workout. No stale active flag is cleared by age.
    func checkWatchWorkoutActivity(
        timeout: Duration = .seconds(3),
        requireLiveReply: Bool = false
    ) async -> AppleWatchActivityStartPolicy.CheckResult {
        guard let session,
              session.activationState == .activated,
              session.isReachable
        else {
            if requireLiveReply { return .unconfirmed }
            return AppleWatchActivityStartPolicy.resolve(
                watchReachable: false,
                cachedActive: hasActiveWatchWorkout,
                reply: nil,
                replyIsCurrent: false
            )
        }

        let activity: WatchWorkoutActivityState? =
            await withCheckedContinuation { continuation in
                let gate = WatchWorkoutActivityProbeContinuation(
                    continuation
                )
                session.sendMessage([
                    WatchTransferMetadataKey.kind:
                        WatchTransferKind.workoutActivityQuery.rawValue,
                    WatchTransferMetadataKey.sentAt:
                        Date().timeIntervalSince1970
                ], replyHandler: gate.makeReplyHandler(),
                   errorHandler: gate.makeErrorHandler())

                Task {
                    try? await Task.sleep(for: timeout)
                    gate.complete(nil)
                }
            }

        let replyIsCurrent = activity.map {
            $0.updatedAt.timeIntervalSince1970 >= lastWatchWorkoutActivitySentAt
        } ?? false

        if let activity, replyIsCurrent {
            lastWatchWorkoutActivitySentAt =
                activity.updatedAt.timeIntervalSince1970
            watchWorkoutActivityState = activity
        }

        return AppleWatchActivityStartPolicy.resolve(
            watchReachable: true,
            cachedActive: hasActiveWatchWorkout,
            reply: activity,
            replyIsCurrent: replyIsCurrent
        )
    }

    func confirmNoActiveWatchWorkout() async -> Bool {
        await checkWatchWorkoutActivity() == .clear
    }

    /// A fresh, explicit reply from the Watch is the only proof usable for
    /// reconciling an interrupted iPad-relayed launch. Cached activity or a
    /// same-kind workout without the UUID must not resolve ambiguity.
    func confirmedActiveRelayRequestID() async -> UUID? {
        guard await checkWatchWorkoutActivity() == .active,
              let activity = watchWorkoutActivityState,
              activity.isActive
        else { return nil }
        return activity.relayRequestID
    }

    /// All recording entry points share the same fail-safe rule. Only
    /// Watch launches retry a transient probe; phone-only launch policy
    /// and its existing offline fallback remain unchanged.
    func requireNoActiveWatchWorkout(
        forNativeWatchLaunch: Bool = false,
        retryTransientFailure: Bool = false
    ) async throws {
        let timeout: Duration = forNativeWatchLaunch ? .seconds(5) : .seconds(3)
        if !forNativeWatchLaunch && !retryTransientFailure {
            switch await checkWatchWorkoutActivity(timeout: timeout) {
            case .clear: return
            case .active: throw AppleWatchWorkoutLaunchError.workoutAlreadyActive
            case .unconfirmed: throw AppleWatchWorkoutLaunchError.watchWorkoutStatusUnconfirmed
            }
        }

        let generation = launchAccountGeneration
        var needsLiveActivityProof = false
        let confirmed = try await AppleWatchLaunchPreflightRetry.confirm(
            validate: {
                guard generation == launchAccountGeneration else { throw CancellationError() }
                guard !hasActiveIPhoneWorkout else {
                    throw AppleWatchWorkoutLaunchError.workoutAlreadyActive
                }
            }
        ) {
            let result = await checkWatchWorkoutActivity(
                timeout: timeout, requireLiveReply: needsLiveActivityProof
            )
            switch result {
            case .active:
                throw AppleWatchWorkoutLaunchError.workoutAlreadyActive
            case .clear:
                return true
            case .unconfirmed:
                // A subsequent reachability drop must not turn uncertainty
                // into an offline "clear" without a fresh Watch reply.
                needsLiveActivityProof = true
                return false
            }
        }
        guard confirmed else {
            throw AppleWatchWorkoutLaunchError.watchWorkoutStatusUnconfirmed
        }
    }

    // The iPhone is authoritative for locally recorded workouts. Both
    // direct Watch launches and starts initiated from the iPhone must
    // respect the same activity lock; otherwise a second HealthKit
    // session can be created while an iPhone workout is running.
    var hasActiveIPhoneWorkout: Bool {
        localWorkoutActivityLock.snapshot().active
    }

    var statusText: String {
        switch state {
        case .checking:
            return ATHLTHLocalization.choose(english: "Checking Apple Watch", norwegian: "Sjekker Apple Watch")
        case .unsupported:
            return ATHLTHLocalization.choose(english: "Apple Watch unavailable", norwegian: "Apple Watch er utilgjengelig")
        case .notPaired:
            return ATHLTHLocalization.choose(english: "No paired Apple Watch", norwegian: "Ingen tilkoblet Apple Watch")
        case .appNotInstalled:
            return ATHLTHLocalization.choose(english: "ATHLTH Watch app not installed", norwegian: "ATHLTH er ikke installert på klokken")
        case .ready:
            if isVerifiedForLiveLaunch {
                return ATHLTHLocalization.choose(english: "ATHLTH Watch connection verified", norwegian: "Tilkoblingen til klokken er bekreftet")
            }
            if reachable {
                return ATHLTHLocalization.choose(english: "ATHLTH Watch app installed · active now", norwegian: "ATHLTH er installert på klokken · aktiv nå")
            }
            return ATHLTHLocalization.choose(english: "ATHLTH Watch app installed", norwegian: "ATHLTH er installert på klokken")
        }
    }

    func connect() {
        refreshStatus(requestVerification: true)
    }

    func refreshStatus() {
        refreshStatus(requestVerification: false)
    }

    /// Called only when the athlete requests a native Watch recording.
    /// Wait briefly for WCSession activation, not for an already open Watch app.
    /// A paired/installed Watch is eligible for HealthKit to attempt the launch;
    /// that eligibility is not proof of a successful recording.
    func awaitNativeWorkoutLaunchReadiness() async -> Bool {
        refreshStatus()
        for _ in 0..<8 {
            guard !Task.isCancelled else { return false }
            switch AppleWatchLinkVerificationPolicy.nativeLaunchReadiness(state) {
            case .ready: return true
            case .unavailable: return false
            case .waitForActivation:
                do {
                    try await Task.sleep(for: .milliseconds(250))
                } catch {
                    return false
                }
            }
        }
        return !Task.isCancelled &&
            AppleWatchLinkVerificationPolicy.nativeLaunchReadiness(state) == .ready
    }

    private func refreshStatus(requestVerification: Bool) {
        if requestVerification {
            verificationRequested = true
        }

        guard let session else {
            publishSnapshot(
                state: .unsupported,
                paired: nil,
                installed: nil,
                reachable: false,
                activation: "Unsupported"
            )
            return
        }

        // WCSession's pairing and installation properties are only valid
        // after successful activation. Never classify a Watch while the
        // session is inactive or still activating.
        session.delegate = self

        switch session.activationState {
        case .activated:
            evaluate(session)

        case .notActivated:
            publishSnapshot(
                state: .checking,
                paired: nil,
                installed: nil,
                reachable: false,
                activation: "Activating"
            )
            session.activate()

        case .inactive:
            publishSnapshot(
                state: .checking,
                paired: nil,
                installed: nil,
                reachable: false,
                activation: "Inactive"
            )

        @unknown default:
            publishSnapshot(
                state: .checking,
                paired: nil,
                installed: nil,
                reachable: false,
                activation: "Unknown"
            )
        }
    }

    @MainActor
    func startWorkoutOnWatch(
        _ kind: WatchWorkoutKind,
        indoor: Bool? = nil,
        outdoorHybrid: Bool = false,
        relayRequestID: UUID? = nil,
        isSports: Bool = false,
        sportCategory: ATHLTHSportCategory? = nil
    ) async throws {
        guard !outdoorHybrid || (kind == .strength && indoor == false) else {
            throw NSError(
                domain: "ATHLTH.OutdoorHybrid", code: 1,
                userInfo: [NSLocalizedDescriptionKey:
                    "Outdoor hybrid requires one strength-owned Watch session with GPS enabled."]
            )
        }

        guard !workoutLaunchInProgress else {
            throw AppleWatchWorkoutLaunchError
                .launchAlreadyInProgress
        }

        // Claim this launch before awaiting a Watch reply; two taps must
        // not pass the guard while the first request is still checking.
        workoutLaunchInProgress = true
        workoutLaunchError = nil
        let launchMeasurementStart = ProcessInfo.processInfo.systemUptime
        let launchGeneration = launchAccountGeneration
        defer { workoutLaunchInProgress = false }

        func requireCurrentLaunch() throws {
            guard AppleWatchLinkVerificationPolicy.permitsPendingLaunch(
                capturedGeneration: launchGeneration,
                currentGeneration: launchAccountGeneration,
                cancelled: Task.isCancelled
            ) else { throw CancellationError() }
            guard !hasActiveIPhoneWorkout else {
                throw AppleWatchWorkoutLaunchError.workoutAlreadyActive
            }
        }
        try requireCurrentLaunch()

        // Both native and relayed starts may arrive while WCSession is
        // activating. Pairing/installation still determines eligibility.
        guard await awaitNativeWorkoutLaunchReadiness() else {
            try requireCurrentLaunch()
            throw AppleWatchWorkoutLaunchError.watchUnavailable
        }
        try requireCurrentLaunch()

        try await requireNoActiveWatchWorkout(
            forNativeWatchLaunch: relayRequestID == nil,
            retryTransientFailure: true
        )
        try requireCurrentLaunch()
        let admissionSeconds = ProcessInfo.processInfo.systemUptime - launchMeasurementStart
        NSLog("ATHLTH iPhone Watch start: admission ready %.2fs", admissionSeconds)

        let configuration = HKWorkoutConfiguration()

        switch kind {
        case .running:
            configuration.activityType = .running
        case .walking:
            configuration.activityType = .walking
        case .strength:
            // One cross-training parent, with phase detail in ATHLTH rather
            // than a second running workout or mixed native HK activities.
            configuration.activityType = outdoorHybrid
                ? .crossTraining : .traditionalStrengthTraining
        case .hiit:
            configuration.activityType = .highIntensityIntervalTraining
        case .functional:
            configuration.activityType = .functionalStrengthTraining
        case .cycling:
            configuration.activityType = .cycling
        case .rowing:
            configuration.activityType = .rowing
        case .stairClimbing:
            configuration.activityType = .stairClimbing
        case .yoga:
            configuration.activityType = .yoga
        case .other:
            // Open game/practice identity survives the HealthKit save and import.
            configuration.activityType = isSports ? .play : .other
        }

        configuration.locationType =
            indoor.map {
                $0 ? .indoor : .outdoor
            } ??
            (
                kind.usesOutdoorLocation
                    ? .outdoor
                    : .indoor
            )

        // Queue the current display preferences before the Watch workout
        // starts. Delivery is independent of the workout launch itself.
        sendLiveSurfaceConfiguration(
            ATHLTHLiveWorkoutPreferencesStore.load()
        )
        sendLiveSurfaceContext(
            ATHLTHLiveWorkoutContextStore.load()
        )

        if let relayRequestID {
            try await stageRemoteLaunchIdentity(
                requestID: relayRequestID, kind: kind,
                validate: requireCurrentLaunch
            )
        } else if isSports, kind == .other, let sportCategory,
                  let owner = currentATHLTHAccountID {
            try await stageRemoteLaunchIdentity(
                requestID: UUID(), kind: kind,
                sportCategory: sportCategory, sportOwnerID: owner,
                validate: requireCurrentLaunch
            )
        }

        // The relay acknowledgement above can suspend across an account
        // switch or cancellation. Revalidate immediately before HealthKit.
        try requireCurrentLaunch()
        guard !hasActiveWatchWorkout else {
            throw AppleWatchWorkoutLaunchError.workoutAlreadyActive
        }
        do {
            let healthKitRequestStart = ProcessInfo.processInfo.systemUptime
            try await healthStore.startWatchApp(toHandle: configuration)
            let finishedAt = ProcessInfo.processInfo.systemUptime
            NSLog("ATHLTH iPhone Watch start: HealthKit handoff %.2fs", finishedAt - healthKitRequestStart)
            // A returned request is not proof that a Watch recording began.
            // Keep native and relay measurements separate; persist native
            // successful handoffs once, outside the preflight critical path.
            if relayRequestID == nil {
                ATHLTHPerformance.recordDurations([
                    "WatchNativeAdmission": admissionSeconds * 1_000,
                    "WatchNativeHandoff": (finishedAt - healthKitRequestStart) * 1_000,
                    "WatchNativeRequest": (finishedAt - launchMeasurementStart) * 1_000
                ])
            }
        } catch {
            let resolvedError =
                Self.friendlyWorkoutLaunchError(
                    for: error
                )

            workoutLaunchError =
                resolvedError.localizedDescription
            throw resolvedError
        }
    }

    /// Relay correlation and native sport metadata require an exact identity
    /// acknowledgement. Stage the same ID on every attempt; the Watch only
    /// stores it, and HealthKit is invoked once after successful preflight.
    private func stageRemoteLaunchIdentity(
        requestID: UUID, kind: WatchWorkoutKind,
        sportCategory: ATHLTHSportCategory? = nil, sportOwnerID: UUID? = nil,
        validate: () throws -> Void
    ) async throws {
        let identity = WatchRemoteLaunchIdentity(
            requestID: requestID, kind: kind, issuedAt: Date(),
            sportCategory: sportCategory, sportOwnerID: sportOwnerID
        )
        let data = try JSONEncoder().encode(identity)
        let staged = try await AppleWatchLaunchPreflightRetry.confirm(
            validate: validate
        ) {
            guard let session,
                  session.activationState == .activated,
                  session.isPaired, session.isWatchAppInstalled,
                  session.isReachable else { return false }

            return await withCheckedContinuation { continuation in
                let gate = WatchRemoteLaunchIdentityAck(
                    expectedID: requestID, continuation: continuation
                )
                session.sendMessage([
                    WatchTransferMetadataKey.kind:
                        WatchTransferKind.workoutRemoteLaunchIdentity.rawValue,
                    WatchTransferMetadataKey.payload: data,
                    WatchTransferMetadataKey.sentAt: Date().timeIntervalSince1970
                ], replyHandler: { gate.reply($0) },
                   errorHandler: { gate.failed($0) })
                Task {
                    try? await Task.sleep(for: .seconds(3))
                    gate.complete(false)
                }
            }
        }
        guard staged else {
            throw NSError(
                domain: "ATHLTH.WatchRelay", code: 8,
                userInfo: [NSLocalizedDescriptionKey: ATHLTHLocalization.choose(
                    english: "ATHLTH could not confirm the workout on Apple Watch. Check the Watch and try again. No new workout was started.",
                    norwegian: "ATHLTH fikk ikke bekreftet økten på Apple Watch. Sjekk klokken og prøv igjen. Ingen ny økt ble startet."
                )]
            )
        }
    }

    private static func friendlyWorkoutLaunchError(
        for error: Error
    ) -> Error {
        let message =
            error.localizedDescription
                .lowercased()

        if message.contains(
            "open urls while locked"
        ) ||
            message.contains(
                "passcode compliance"
            ) ||
            (
                message.contains("locked") &&
                message.contains("passcode")
            ) {
            return AppleWatchWorkoutLaunchError
                .watchLockedOrPasscodeRequired
        }

        return error
    }

    func updateLocalWorkoutActivity(
        isActive: Bool,
        title: String?
    ) {
        localWorkoutActivityLock.update(
            active: isActive,
            title: title
        )

        guard
            let session,
            session.activationState == .activated
        else {
            return
        }

        let state =
            WatchWorkoutActivityState(
                isActive: isActive,
                title: title,
                updatedAt: Date()
            )

        guard let data =
                try? JSONEncoder()
                    .encode(state)
        else {
            return
        }

        let payload: [String: Any] = [
            WatchTransferMetadataKey.kind:
                WatchTransferKind
                    .workoutActivityState
                    .rawValue,
            WatchTransferMetadataKey.payload:
                data,
            WatchTransferMetadataKey.sentAt:
                state.updatedAt
                    .timeIntervalSince1970
        ]

        // Keep a durable copy so a Watch that is temporarily offline learns
        // about the current iPhone workout before its next local launch.
        session.transferUserInfo(payload)

        if session.isReachable {
            session.sendMessage(
                payload,
                replyHandler: nil,
                errorHandler: nil
            )
        }
    }

    func sendWorkoutRouteSelection(
        _ routeID: UUID?
    ) {
        guard
            let session,
            session.activationState == .activated
        else {
            return
        }

        let payload: [String: Any] = [
            WatchTransferMetadataKey.kind:
                WatchTransferKind.workoutRouteSelection.rawValue,
            WatchTransferMetadataKey.routeID:
                routeID?.uuidString ?? "",
            WatchTransferMetadataKey.sentAt:
                Date().timeIntervalSince1970
        ]

        if session.isReachable {
            session.sendMessage(
                payload,
                replyHandler: nil,
                errorHandler: Self.makeDurableMessageErrorHandler(
                    session: session,
                    payload: payload,
                    store: self
                )
            )
        } else {
            session.transferUserInfo(payload)
        }
    }

    func sendPreparedWorkout(
        _ original: WatchPreparedWorkoutTransfer
    ) {
        var workout = original
        workout.ownerID = latestWatchOwnerID
        guard
            let session,
            session.activationState == .activated,
            let data = try? JSONEncoder().encode(workout)
        else {
            return
        }

        let payload: [String: Any] = [
            WatchTransferMetadataKey.kind:
                WatchPreparedWorkoutTransport.kind,
            WatchTransferMetadataKey.payload: data,
            WatchTransferMetadataKey.sentAt:
                workout.updatedAt.timeIntervalSince1970
        ]

        // A prepared workout must survive the phone being put away before
        // START is pressed on Watch. Queue a durable copy and also use the
        // immediate path when Watch is reachable.
        session.transferUserInfo(payload)

        if session.isReachable {
            session.sendMessage(
                payload,
                replyHandler: nil,
                errorHandler: nil
            )
        }
    }

    /// Interactive only. Never persist or queue a voice-mute command.
    @discardableResult
    func sendAIConversationVoiceSuppression(_ active: Bool) -> Bool {
        guard let session,
              session.activationState == .activated,
              session.isReachable,
              let data = try? JSONEncoder().encode(active)
        else { return false }

        session.sendMessage([
            WatchTransferMetadataKey.kind:
                WatchTransferKind.aiCoachConversationState.rawValue,
            WatchTransferMetadataKey.payload: data,
            WatchTransferMetadataKey.sentAt: Date().timeIntervalSince1970
        ], replyHandler: nil, errorHandler: nil)
        return true
    }

    func sendAudioCoachConfiguration(
        _ configuration: WatchAudioCoachConfiguration
    ) {
        sendWatchPayload(
            configuration,
            kind: .audioCoachConfiguration,
            durable: true
        )
    }

    func sendRunningWorkout(
        _ workout: WatchRunningWorkoutTransfer
    ) {
        sendWatchPayload(
            workout,
            kind: .runningWorkout,
            durable: true
        )
    }

    func sendAccountIdentity(_ ownerID: UUID?, workoutSetupMode: String? = nil) {
        if latestWatchOwnerID != ownerID || ownerID == nil { latestWatchWorkoutSetupMode = nil }
        if ownerID != nil, let workoutSetupMode { latestWatchWorkoutSetupMode = workoutSetupMode }
        latestWatchOwnerID = ownerID
        if latestTodaySnapshot.dashboard?.ownerID != ownerID || ownerID == nil {
            latestTodaySnapshot = WatchTodaySnapshot(workout: nil, updatedAt: Date(), workouts: [])
        }
        // User identity is sent even if this account has no pets, planned
        // workouts or routes. A logout sends nil to clear future ownership.
        sendWatchPayload(
            WatchAccountIdentityTransfer(ownerID: ownerID, updatedAt: Date(), workoutSetupMode: latestWatchWorkoutSetupMode),
            kind: .accountIdentity,
            durable: true
        )
    }

    func sendAppearanceTheme() {
        guard let session, session.activationState == .activated,
              session.isPaired, session.isWatchAppInstalled else { return }
        let payload: [String: Any] = [
            WatchTransferMetadataKey.kind: "appearanceTheme",
            "theme": ATHLTHAppearance.current.rawValue,
            "language": UserDefaults.standard.string(forKey: "settings.language") ?? "system",
            WatchTransferMetadataKey.sentAt: Date().timeIntervalSince1970
        ]
        session.transferUserInfo(payload)
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        }
    }

    func sendPetCatalog(_ catalog: WatchPetCatalogTransfer) {
        // The Watch retains its last trusted catalog while offline.
        sendWatchPayload(catalog, kind: .petCatalog, durable: true)
    }

    func sendGhostRace(
        _ ghost: WatchGhostRaceTransfer
    ) {
        // Ghost configuration is launch-critical. Queue delivery even
        // when the Watch app is closed; live reachability is NOT required.
        sendWatchPayload(
            ghost,
            kind: .ghostRace,
            durable: true
        )
        if let session,
           session.activationState == .activated,
           let data = try? JSONEncoder().encode(ghost) {
            // The latest Ghost payload is also ready when the Watch app
            // wakes in response to a HealthKit remote workout launch.
            try? session.updateApplicationContext([
                WatchTransferMetadataKey.kind: WatchTransferKind.ghostRace.rawValue,
                WatchTransferMetadataKey.payload: data,
                WatchTransferMetadataKey.sentAt: Date().timeIntervalSince1970
            ])
        }
    }

    func sendTodayWorkout(
        _ workout: WatchTodayWorkoutTransfer?
    ) {
        sendTodayWorkouts(workout.map { [$0] } ?? [])
    }

    /// Send the full day in one atomic snapshot. The legacy single-workout
    /// field remains populated for older Watch app versions.
    func sendTodayWorkouts(_ workouts: [WatchTodayWorkoutTransfer], dashboard: WatchHomeDashboardTransfer? = nil) {
        let ordered = workouts.sorted {
            ($0.scheduledStart ?? .distantFuture) <
                ($1.scheduledStart ?? .distantFuture)
        }
        let snapshot = WatchTodaySnapshot(
            workout: ordered.first,
            updatedAt: Date(),
            workouts: ordered,
            dashboard: dashboard
        )
        latestTodaySnapshot = snapshot
        sendWatchPayload(snapshot, kind: .todayWorkout)
    }

    /// Refresh only the form projection; don't rebuild routes or recipes.
    func updateWatchDailyForm(_ form: WatchDailyFormTransfer, ownerID: UUID) {
        guard latestTodaySnapshot.dashboard?.ownerID == ownerID,
              latestTodaySnapshot.dashboard?.dailyForm != form else { return }
        latestTodaySnapshot.dashboard?.dailyForm = form
        latestTodaySnapshot.updatedAt = Date()
        sendWatchPayload(latestTodaySnapshot, kind: .todayWorkout)
    }

    func sendLiveSurfaceConfiguration(
        _ configuration: ATHLTHLiveWorkoutSurfaceConfiguration
    ) {
        ATHLTHLiveWorkoutPreferencesStore.save(configuration)

        sendWatchPayload(
            configuration,
            kind: .liveSurfaceConfiguration
        )
    }

    /// Live participant snapshots are never queued for later delivery.
    func sendSharedWorkoutProgress(_ progress: WatchSharedWorkoutProgress) {
        guard currentATHLTHAccountID == progress.ownerID,
              let session, session.activationState == .activated, session.isReachable,
              let data = try? JSONEncoder().encode(progress) else { return }
        session.sendMessage([
            WatchTransferMetadataKey.kind: WatchSharedWorkoutProgress.transportKind,
            WatchTransferMetadataKey.payload: data
        ], replyHandler: nil, errorHandler: nil)
    }

    func sendLiveSurfaceContext(
        _ context: ATHLTHLiveWorkoutContext
    ) {
        ATHLTHLiveWorkoutContextStore.save(context)

        sendWatchPayload(
            context,
            kind: .liveSurfaceContext
        )
    }

    func sendHomeAssistantConfiguration(
        _ configuration: WatchHomeAssistantConfiguration
    ) {
        sendWatchPayload(
            configuration,
            kind: .homeAssistantConfiguration,
            durable: true
        )
    }

    func sendSpotifyPlaybackState(
        _ playbackState: WatchSpotifyPlaybackState
    ) {
        sendWatchPayload(
            playbackState,
            kind: .spotifyPlaybackState
        )
    }

    func clearGhostRace() {
        sendGhostRace(
            WatchGhostRaceTransfer(
                title: "",
                referenceDuration: 0,
                routeDistanceMeters: 0,
                points: []
            )
        )
    }

    func sendStrengthSnapshot(
        _ snapshot: WatchStrengthSessionSnapshot
    ) {
        guard
            let session,
            session.activationState == .activated,
            let data = try? JSONEncoder().encode(snapshot)
        else {
            return
        }

        let payload: [String: Any] = [
            WatchTransferMetadataKey.kind:
                WatchTransferKind.strengthSnapshot.rawValue,
            WatchTransferMetadataKey.payload: data,
            WatchTransferMetadataKey.sentAt:
                Date().timeIntervalSince1970
        ]

        // applicationContext keeps only the newest strength state, which is
        // exactly what reconnect needs. Avoid queueing stale set snapshots.
        try? session.updateApplicationContext(
            payload
        )

        if session.isReachable {
            session.sendMessage(
                payload,
                replyHandler: nil,
                errorHandler: nil
            )
        }
    }

    func clearStrengthCommand() {
        guard let command =
                lastStrengthCommand
        else {
            return
        }

        consumeStrengthCommand(
            command.id
        )
    }

    func consumeStrengthCommand(
        _ id: UUID
    ) {
        pendingStrengthCommands
            .removeAll {
                $0.id == id
            }

        if !handledStrengthCommandIDs
            .contains(id) {
            handledStrengthCommandIDs
                .append(id)

            if handledStrengthCommandIDs
                .count > 2_048 {
                handledStrengthCommandIDs =
                    Array(
                        handledStrengthCommandIDs
                            .suffix(1_024)
                    )
            }
        }

        persistStrengthCommandState()
        lastStrengthCommand =
            pendingStrengthCommands.first
    }

    private func persistStrengthCommandState() {
        UserDefaults.standard.set(
            handledStrengthCommandIDs
                .map(\.uuidString),
            forKey:
                Self.handledStrengthCommandsKey
        )

        if let data =
                try? JSONEncoder().encode(
                    pendingStrengthCommands
                ) {
            UserDefaults.standard.set(
                data,
                forKey:
                    Self.pendingStrengthCommandsKey
            )
        }
    }

    func clearSpotifyCommand() {
        lastSpotifyCommand = nil
    }

    private func sendWatchPayload<T: Encodable>(
        _ value: T,
        kind: WatchTransferKind,
        durable: Bool = false
    ) {
        guard
            let session,
            session.activationState == .activated,
            let data = try? JSONEncoder().encode(value)
        else {
            return
        }

        let payload: [String: Any] = [
            WatchTransferMetadataKey.kind: kind.rawValue,
            WatchTransferMetadataKey.payload: data,
            WatchTransferMetadataKey.sentAt:
                Date().timeIntervalSince1970
        ]

        // Launch-critical configuration must survive the iPhone being put
        // down or losing Watch reachability immediately after workout start.
        // The Watch rejects older timestamped payloads, so the queued copy is
        // safe even when the immediate message arrived first.
        if durable {
            session.transferUserInfo(payload)
        }

        if session.isReachable {
            session.sendMessage(
                payload,
                replyHandler: nil,
                errorHandler:
                    durable
                        ? nil
                        : Self.makeDurableMessageErrorHandler(
                            session: session,
                            payload: payload,
                            store: self
                        )
            )
        } else if !durable {
            session.transferUserInfo(payload)
        }
    }

    /// Legacy Watch results predate session-owner metadata. Keep them
    /// durable until a signed-in athlete explicitly confirms ownership in
    /// Training Data settings. This never claims an already-owned result.
    @discardableResult
    func claimLegacyCompletedWorkout(
        _ id: UUID,
        for userID: UUID
    ) -> Bool {
        guard let index = pendingWorkoutResults.firstIndex(where: {
            $0.id == id && $0.accountOwnerID == nil
        }) else { return false }
        pendingWorkoutResults[index].accountOwnerID = userID
        persistWorkoutResultState()
        lastCompletedWorkout = pendingWorkoutResults.first
        return true
    }

    func clearCompletedWorkout() {
        guard let id =
                lastCompletedWorkout?.id
        else {
            return
        }

        consumeCompletedWorkout(id)
    }

    /// Reconciliation reads proof independently of normal history import:
    /// the latter may have consumed the Watch result hours earlier.
    func completedRelayReceipt(
        requestID: UUID, ownerID: UUID
    ) -> WatchRemoteLaunchCompletionReceipt? {
        WatchRemoteLaunchCompletionPolicy.uniqueReceipt(
            relayCompletionReceipts,
            requestID: requestID,
            ownerID: ownerID
        )
    }

    private func rememberRelayCompletion(_ result: WatchWorkoutResult) {
        guard let receipt = WatchRemoteLaunchCompletionReceipt(
            result: result
        ) else { return }
        rememberRelayCompletionReceipt(receipt)
    }

    private func rememberRelayCompletionReceipt(
        _ receipt: WatchRemoteLaunchCompletionReceipt
    ) {
        // Watch sends immediate and durable copies of the same result.
        // Keep only one exact copy; if a DIFFERENT HealthKit UUID claims
        // this request ID, retain both so reconciliation fails closed.
        if relayCompletionReceipts.contains(receipt) { return }
        relayCompletionReceipts.append(receipt)
        relayCompletionReceipts = Array(
            relayCompletionReceipts.filter {
                $0.endedAt >= Date().addingTimeInterval(-30 * 86_400)
            }.suffix(128)
        )
        if let data = try? JSONEncoder().encode(
            relayCompletionReceipts
        ) {
            UserDefaults.standard.set(
                data, forKey: Self.relayCompletionReceiptsKey
            )
        }
        latestRelayCompletionRequestID = receipt.relayRequestID
    }

    func consumeCompletedWorkout(
        _ id: UUID
    ) {
        let originals = pendingWorkoutResults
            .filter { $0.id == id }
            .compactMap(ATHLTHWatchWorkoutResultIdentity.originalID)
        pendingWorkoutResults.removeAll { $0.id == id }
        for original in originals where !handledWorkoutOriginalIDs.contains(original) {
            handledWorkoutOriginalIDs.append(original)
        }
        if handledWorkoutOriginalIDs.count > 256 {
            handledWorkoutOriginalIDs =
                Array(handledWorkoutOriginalIDs.suffix(192))
        }

        if !handledWorkoutResultIDs
            .contains(id) {
            handledWorkoutResultIDs
                .append(id)

            if handledWorkoutResultIDs.count > 128 {
                handledWorkoutResultIDs =
                    Array(
                        handledWorkoutResultIDs
                            .suffix(64)
                    )
            }
        }

        persistWorkoutResultState()
        lastCompletedWorkout =
            pendingWorkoutResults.first
    }

    private func persistWorkoutResultState() {
        UserDefaults.standard.set(
            handledWorkoutResultIDs
                .map(\.uuidString),
            forKey:
                Self.handledWorkoutResultsKey
        )

        UserDefaults.standard.set(
            handledWorkoutOriginalIDs.map(\.uuidString),
            forKey: Self.handledWorkoutOriginalsKey
        )

        if let data =
                try? JSONEncoder().encode(
                    pendingWorkoutResults
                ) {
            UserDefaults.standard.set(
                data,
                forKey:
                    Self.pendingWorkoutResultsKey
            )
        }
    }

    func sendWorkoutCommand(
        _ command: WatchWorkoutCommand,
        workoutID: UUID? = nil
    ) {
        guard command != .discardShort || workoutID != nil else { return }
        guard let session else { return }
        guard session.activationState == .activated else {
            // A retry after reactivation must not depend on a stale UI flag.
            if command == .end || command == .discardShort { refreshStatus() }
            return
        }
        guard state.isReady || ((command == .end || command == .discardShort) && workoutID != nil &&
            session.isPaired && session.isWatchAppInstalled) else { return }

        let payload: [String: Any] = [
            WatchTransferMetadataKey.kind:
                WatchTransferKind.workoutCommand.rawValue,
            WatchTransferMetadataKey.command:
                command.rawValue,
            WatchTransferMetadataKey.workoutID:
                workoutID?.uuidString ?? "",
            WatchTransferMetadataKey.sentAt:
                Date().timeIntervalSince1970
        ]

        // Ending a workout must be durable. sendMessage is the fast path,
        // while transferUserInfo guarantees delivery if the Watch app or
        // connection changes state during HealthKit finalization. Duplicate
        // .end commands are harmless because WatchWorkoutManager.end() only
        // acts while the workout is running or paused.
        if command == .end || command == .discardShort {
            session.transferUserInfo(
                payload
            )
        }

        if session.isReachable {
            session.sendMessage(
                payload,
                replyHandler: nil,
                errorHandler:
                    command == .end
                        ? Self.makeMessageErrorHandler(
                            store: self
                        )
                        : Self.makeMessageErrorHandler(
                            store: self
                        )
            )
        } else if command != .end {
            workoutLaunchError =
                ATHLTHLocalization.choose(
                    english:
                        "Apple Watch is not reachable. Pause or resume directly on the Watch.",
                    norwegian:
                        "Apple Watch er ikke tilgjengelig. Pause eller fortsett direkte på klokken."
                )
        }
    }

    // WatchConnectivity invokes reply/error blocks on its own operation
    // queues. These factories are deliberately nonisolated so Swift 6 does
    // not attach MainActor isolation to the Objective-C callback blocks.
    // Any mutation of observable app state is explicitly hopped back to
    // MainActor inside the returned block.
    nonisolated private static func makeDurableMessageErrorHandler(
        session: WCSession,
        payload: [String: Any],
        store: AppleWatchConnectionStore?
    ) -> (Error) -> Void {
        { [weak store] error in
            session.transferUserInfo(payload)
            let message = error.localizedDescription

            Task { @MainActor [weak store] in
                store?.workoutLaunchError = message
            }
        }
    }

    nonisolated private static func makeMessageErrorHandler(
        store: AppleWatchConnectionStore?
    ) -> (Error) -> Void {
        { [weak store] error in
            let message = error.localizedDescription

            Task { @MainActor [weak store] in
                store?.workoutLaunchError = message
            }
        }
    }

    nonisolated private static func makeConnectivityReplyHandler(
        store: AppleWatchConnectionStore?
    ) -> ([String: Any]) -> Void {
        { [weak store] reply in
            let incoming = IncomingWatchPayload(reply)

            Task { @MainActor [weak store] in
                store?.handleConnectivityAck(incoming)
            }
        }
    }

    nonisolated private static func makeConnectivityErrorHandler(
        store: AppleWatchConnectionStore?,
        probeID: String
    ) -> (Error) -> Void {
        { [weak store] error in
            let message = error.localizedDescription

            Task { @MainActor [weak store] in
                guard let store else { return }

                store.connectivityError = message
                store.recordLinkCheck(ATHLTHLocalization.choose(english: "Direct connection failed; retry via background", norwegian: "Direkte tilkobling feilet; prøver i bakgrunnen"))

                guard let currentSession = store.session,
                      currentSession.activationState == .activated
                else {
                    return
                }

                store.queueConnectivityProbe(
                    probeID: probeID,
                    on: currentSession
                )
            }
        }
    }

    private func evaluate(_ session: WCSession) {
        guard session.activationState == .activated else {
            publishSnapshot(
                state: .checking,
                paired: nil,
                installed: nil,
                reachable: false,
                activation: ATHLTHLocalization.choose(english: "Not activated", norwegian: "Ikke aktivert")
            )
            return
        }

        #if os(iOS)
        let isPaired = session.isPaired
        let isInstalled = isPaired && session.isWatchAppInstalled
        let isReachable = session.isReachable

        let resolvedState: AppleWatchConnectionState
        if !isPaired {
            resolvedState = .notPaired
        } else if !isInstalled {
            resolvedState = .appNotInstalled
        } else {
            resolvedState = .ready
        }

        publishSnapshot(
            state: resolvedState,
            paired: isPaired,
            installed: isInstalled,
            reachable: isReachable,
            activation: "Activated"
        )

        if resolvedState == .ready, verificationRequested {
            verificationRequested = false
            sendConnectivityProbe(session)
        }
        #else
        publishSnapshot(
            state: .unsupported,
            paired: nil,
            installed: nil,
            reachable: false,
            activation: "Unsupported"
        )
        #endif
    }

    private func sendConnectivityProbe(_ session: WCSession) {
        guard
            session.activationState == .activated,
            session.isPaired,
            session.isWatchAppInstalled
        else {
            return
        }

        let probeID = UUID().uuidString
        lastProbeID = probeID
        verificationInProgress = true
        connectivityError = nil

        let payload = connectivityProbePayload(probeID: probeID)

        if session.isReachable {
            session.sendMessage(
                payload,
                replyHandler: Self.makeConnectivityReplyHandler(
                    store: self
                ),
                errorHandler: Self.makeConnectivityErrorHandler(
                    store: self,
                    probeID: probeID
                )
            )
        } else {
            queueConnectivityProbe(
                probeID: probeID,
                on: session
            )
        }
    }

    func runDiagnostic(_ action: ATHLTHWatchDiagnosticTransport.Action) {
        guard !diagnosticInProgress, state == .ready,
              let session, session.activationState == .activated, session.isReachable else { return }
        var payload: [String: Any] = [
            WatchTransferMetadataKey.kind: ATHLTHWatchDiagnosticTransport.kind,
            ATHLTHWatchDiagnosticTransport.action: action.rawValue,
            WatchTransferMetadataKey.sentAt: Date().timeIntervalSince1970
        ]
        if action == .workoutPackage {
            let workout = WatchPreparedWorkoutTransfer(
                id: UUID(), title: "ATHLTH diagnostic", summary: "Decode only",
                kind: .running, routeID: nil, runningWorkout: nil, audioCoach: nil,
                updatedAt: Date()
            )
            guard let data = try? JSONEncoder().encode(workout) else { return }
            payload[WatchTransferMetadataKey.payload] = data
        }
        diagnosticInProgress = true
        diagnosticMessage = nil
        session.sendMessage(payload,
            replyHandler: Self.diagnosticReply(store: self, action: action),
            errorHandler: Self.diagnosticFailure(store: self))
    }

    nonisolated private static func diagnosticReply(
        store: AppleWatchConnectionStore, action: ATHLTHWatchDiagnosticTransport.Action
    ) -> ([String: Any]) -> Void {
        { [weak store] reply in
            let ok = reply[WatchTransferMetadataKey.kind] as? String == ATHLTHWatchDiagnosticTransport.acknowledgement &&
                reply[ATHLTHWatchDiagnosticTransport.result] as? Bool == true
            Task { @MainActor [weak store] in
                store?.diagnosticInProgress = false
                store?.diagnosticMessage = ok
                    ? (action == .workoutPackage
                       ? ATHLTHLocalization.choose(english: "The watch confirmed that it received and decoded the test package.", norwegian: "Klokken bekreftet mottak og dekoding av testpakken.")
                       : action == .coachPipeline
                           ? ATHLTHLocalization.choose(english: "Audio Coach accepted the test. Confirm that you hear the selected voice on the watch.", norwegian: "Audio Coach godtok testen. Bekreft at du hører valgt stemme på klokken.")
                           : ATHLTHLocalization.choose(english: "The watch confirmed the test command. Check for yourself that you noticed the sound or vibration.", norwegian: "Klokken bekreftet testkommandoen. Bekreft selv at lyd eller vibrasjon ble registrert."))
                    : ATHLTHLocalization.choose(english: "The test was not confirmed. Check that the watch is up to date and not in a workout.", norwegian: "Testen ble ikke bekreftet. Kontroller at klokken er oppdatert og ikke i en økt.")
            }
        }
    }

    nonisolated private static func diagnosticFailure(store: AppleWatchConnectionStore) -> (Error) -> Void {
        { [weak store] error in
            let message = error.localizedDescription
            Task { @MainActor [weak store] in
                store?.diagnosticInProgress = false
                store?.diagnosticMessage = message
            }
        }
    }

    private func connectivityProbePayload(
        probeID: String
    ) -> [String: Any] {
        [
            WatchTransferMetadataKey.kind:
                WatchTransferKind.connectivityProbe.rawValue,
            WatchTransferMetadataKey.probeID: probeID,
            WatchTransferMetadataKey.sentAt:
                Date().timeIntervalSince1970
        ]
    }

    private func queueConnectivityProbe(
        probeID: String,
        on session: WCSession
    ) {
        guard session.activationState == .activated else { return }

        _ = session.transferUserInfo(
            connectivityProbePayload(probeID: probeID)
        )
    }

    private func handleConnectivityAck(
        _ payload: IncomingWatchPayload
    ) {
        guard
            payload.kind == WatchTransferKind.connectivityAck.rawValue
        else {
            return
        }

        let probeID = payload.probeID

        // A launch acknowledgement from the Watch can arrive without matching
        // the most recent explicit probe. Either form proves that the paired
        // ATHLTH Watch app is alive and communicating.
        if let probeID,
           let lastProbeID,
           probeID != lastProbeID,
           probeID != "watch-launch" {
            return
        }

        lastVerifiedAt = Date()
        recordLinkCheck(ATHLTHLocalization.choose(english: "Watch connection verified", norwegian: "Klokkeforbindelse verifisert"))
        if let data = payload.data,
           let decoded = try? JSONDecoder().decode(ATHLTHWatchDeviceDiagnostics.self, from: data) {
            deviceDiagnostics = decoded
        }
        verificationInProgress = false
        connectivityError = nil
    }

    private func recordLinkCheck(_ message: String) {
        linkCheckHistory.insert(.init(message: message), at: 0)
        if linkCheckHistory.count > 20 { linkCheckHistory.removeLast(linkCheckHistory.count - 20) }
    }

    private func publishSnapshot(
        state newState: AppleWatchConnectionState,
        paired: Bool?,
        installed: Bool?,
        reachable: Bool,
        activation: String
    ) {
        if state != newState { state = newState }
        if self.paired != paired { self.paired = paired }
        if watchAppInstalled != installed { watchAppInstalled = installed }
        if self.reachable != reachable { self.reachable = reachable }
        if activationStateText != activation { activationStateText = activation }

        if newState != .ready {
            if verificationInProgress { verificationInProgress = false }
            if deviceDiagnostics != nil { deviceDiagnostics = nil }
            if (newState == .notPaired || newState == .unsupported), !linkCheckHistory.isEmpty {
                linkCheckHistory = []
            }
        }
    }

    private func receiveStrengthCommand(
        from payload: IncomingWatchPayload
    ) -> Bool {
        guard
            payload.kind == WatchTransferKind.strengthCommand.rawValue,
            let data = payload.data,
            let command = try? JSONDecoder().decode(
                WatchStrengthCommand.self,
                from: data
            )
        else {
            return false
        }

        guard !handledStrengthCommandIDs
                .contains(command.id),
              !pendingStrengthCommands
                .contains(
                    where: {
                        $0.id == command.id
                    }
                )
        else {
            return true
        }

        pendingStrengthCommands
            .append(command)
        pendingStrengthCommands.sort {
            $0.sentAt < $1.sentAt
        }

        persistStrengthCommandState()
        lastStrengthCommand =
            pendingStrengthCommands.first
        return true
    }

    private func receiveSpotifyCommand(
        from payload: IncomingWatchPayload
    ) -> Bool {
        guard
            payload.kind == WatchTransferKind.spotifyCommand.rawValue,
            let data = payload.data,
            let command = try? JSONDecoder().decode(
                WatchSpotifyCommand.self,
                from: data
            )
        else {
            return false
        }

        guard command.sentAt >
                lastSpotifyCommandSentAt
        else {
            return true
        }

        lastSpotifyCommandSentAt =
            command.sentAt
        lastSpotifyCommand = command
        return true
    }

    private func receiveRelayCompletionProof(
        from payload: IncomingWatchPayload
    ) -> Bool {
        guard payload.kind ==
                WatchTransferKind.workoutRemoteLaunchCompletion.rawValue
        else { return false }
        // Even if this proof is malformed, do not misinterpret the payload
        // as a normal workout result or mutate training history.
        guard let data = payload.data,
              let receipt = try? JSONDecoder().decode(
                WatchRemoteLaunchCompletionReceipt.self, from: data
              ),
              receipt.endedAt >= receipt.startedAt,
              receipt.startedAt <= Date().addingTimeInterval(120),
              receipt.endedAt >= Date().addingTimeInterval(-30 * 86_400)
        else { return true }
        rememberRelayCompletionReceipt(receipt)
        return true
    }

    private func receiveWorkoutResult(
        from payload: IncomingWatchPayload
    ) {
        guard
            payload.kind == WatchTransferKind.workoutResult.rawValue,
            let data = payload.data,
            let result = try? JSONDecoder().decode(
                WatchWorkoutResult.self,
                from: data
            )
        else {
            return
        }

        // Preserve the minimal HealthKit completion proof BEFORE the normal
        // result queue can deduplicate or consume this result. The evidence
        // survives a crash during social/history processing.
        rememberRelayCompletion(result)

        // Watch sends a fast message AND a durable transfer for the same
        // completion. De-duplicate before touching pet participation, current
        // workout state or Live Activity, not only before queue insertion.
        guard ATHLTHWatchWorkoutResultIdentity.shouldEnqueue(
            result,
            handledReceiptIDs: handledWorkoutResultIDs,
            handledOriginalIDs: handledWorkoutOriginalIDs,
            pending: pendingWorkoutResults
        ) else { return }

        // Commit the received result before optional presentation/history
        // side effects. The queued original can be reconciled on next launch
        // if the phone terminates during one of those operations.
        pendingWorkoutResults.append(result)
        pendingWorkoutResults.sort { $0.endedAt < $1.endedAt }
        persistWorkoutResultState()

        // Watch workout activity is a device-level lock, not an account's
        // training history. Release the completed session even after an
        // account switch, without clearing any newer active Watch session.
        let activity = WatchWorkoutActivityState.afterCompletion(
            current: watchWorkoutActivityState, endedAt: result.endedAt
        )
        watchWorkoutActivityState = activity
        lastWatchWorkoutActivitySentAt = max(
            lastWatchWorkoutActivitySentAt,
            activity.updatedAt.timeIntervalSince1970
        )

        // A completed workout can belong to a different ATHLTH account.
        // Queue it durably for its owner, but never touch the current
        // account's pet participation or private Live Activity surface.
        if ATHLTHWatchWorkoutOwnershipPolicy.canApply(
            resultOwnerID: result.accountOwnerID,
            signedInUserID: currentATHLTHAccountID
        ) {
            if result.isSports == true, let category = result.sportCategory,
               let owner = currentATHLTHAccountID {
                ATHLTHSportCategory.save(category, workoutID: result.healthKitWorkoutUUID ?? result.id, userID: owner)
            }
            if let segments = result.petSegments {
                ATHLTHPetStore.shared.acceptCompletedWatchPetSegments(segments)
            }
            ATHLTHSurfaceCoordinator.completedWatchWorkoutDidArrive(result)
            // Persist the solo result before any other receiver consumes
            // the queued completion. A later HealthKit import links the
            // history card by the same exact health workout UUID.
            if result.soloGhostResult != nil,
               let account = currentATHLTHAccountID {
                ATHLTHRunningPerformanceHistory.saveWatch(
                    result, userID: account, knownWorkoutIDs: [])
            }
        }

        lastCompletedWorkout =
            pendingWorkoutResults.first
    }

    private func receiveWatchWorkoutActivity(
        from payload: IncomingWatchPayload
    ) -> Bool {
        guard
            payload.kind ==
                WatchTransferKind
                    .workoutActivityState
                    .rawValue,
            let data = payload.data,
            let state =
                try? JSONDecoder().decode(
                    WatchWorkoutActivityState.self,
                    from: data
                )
        else {
            return false
        }

        let sentAt =
            payload.sentAt ??
            state.updatedAt.timeIntervalSince1970

        guard sentAt >=
                lastWatchWorkoutActivitySentAt
        else {
            return true
        }

        lastWatchWorkoutActivitySentAt =
            sentAt
        watchWorkoutActivityState =
            state
        return true
    }

    private func receive(_ payload: IncomingWatchPayload) {
        if payload.kind == WatchTransferKind.petSelection.rawValue {
            if let data = payload.data,
               let transfer = try? JSONDecoder().decode(
                   WatchPetSelectionTransfer.self, from: data),
               abs(transfer.updatedAt.timeIntervalSinceNow) < 36 * 3600 {
                ATHLTHPetStore.shared.acceptWatchPetSelection(transfer)
            }
            return
        }
        if payload.kind == WatchTransferKind.aiCoachConversationRequest.rawValue {
            if ATHLTHAIWatchCoachRequestPolicy.accepts(sentAt: payload.sentAt) {
                latestAIConversationRequestID = UUID()
            }
            return
        }
        if payload.kind ==
            WatchTransferKind.todayWorkoutRequest.rawValue {
            sendWatchPayload(
                latestTodaySnapshot,
                kind: .todayWorkout
            )
            return
        }

        if payload.kind == WatchTransferKind.connectivityAck.rawValue {
            handleConnectivityAck(payload)
            return
        }

        if receiveRelayCompletionProof(from: payload) {
            return
        }

        if receiveWatchWorkoutActivity(
            from: payload
        ) {
            return
        }

        if receiveStrengthCommand(from: payload) {
            return
        }

        if receiveSpotifyCommand(from: payload) {
            return
        }

        receiveWorkoutResult(from: payload)
    }
}

extension AppleWatchConnectionStore: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let rawActivationState = activationState.rawValue
        let errorMessage = error?.localizedDescription

        Task { @MainActor [weak self] in
            guard let self else { return }

            if let errorMessage {
                self.connectivityError = errorMessage
            }

            guard
                let resolvedState =
                    WCSessionActivationState(
                        rawValue: rawActivationState
                    ),
                resolvedState == .activated,
                let currentSession = self.session
            else {
                self.publishSnapshot(
                    state: .checking,
                    paired: nil,
                    installed: nil,
                    reachable: false,
                    activation: "Activation failed"
                )
                return
            }

            self.evaluate(currentSession)
            self.sendAppearanceTheme()
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any]
    ) {
        let incoming = IncomingWatchPayload(message)

        Task { @MainActor [weak self] in
            self?.receive(incoming)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage
            message: [String: Any],
        replyHandler:
            @escaping ([String: Any]) -> Void
    ) {
        if message[WatchTransferMetadataKey.kind] as? String == WatchStrengthExercisePickerRequest.transportKind {
            guard let data = message[WatchTransferMetadataKey.payload] as? Data, data.count <= 2_048,
                  let request = try? JSONDecoder().decode(WatchStrengthExercisePickerRequest.self, from: data)
            else { replyHandler([:]); return }
            let reply = WatchConnectivityJSONReply(replyHandler)
            Task { @MainActor [weak self] in
                guard let self, currentATHLTHAccountID == request.ownerID,
                      let handler = strengthExercisePickerHandler else {
                    reply.send(WatchStrengthExercisePickerReply.unavailable(request)); return
                }
                reply.send(handler(request))
            }
            return
        }

        if message[WatchTransferMetadataKey.kind] as? String == WatchSharedLobbyRequest.transportKind {
            guard let data = message[WatchTransferMetadataKey.payload] as? Data,
                  let request = try? JSONDecoder().decode(WatchSharedLobbyRequest.self, from: data) else {
                replyHandler([:]); return
            }
            let reply = WatchConnectivityJSONReply(replyHandler)
            Task { @MainActor [weak self] in
                guard let self, currentATHLTHAccountID == request.ownerID,
                      WatchSharedLobbyStartPolicy.accepts(sentAt: request.sentAt),
                      let handler = sharedLobbyRequestHandler else {
                    reply.send(WatchSharedLobbyReply.unavailable(request)); return
                }
                let result = await handler(request)
                reply.send(currentATHLTHAccountID == request.ownerID ? result : .unavailable(request))
            }
            return
        }

        if message[
            WatchTransferMetadataKey.kind
        ] as? String ==
            WatchTransferKind
                .workoutStartGuard
                .rawValue {
            let local =
                localWorkoutActivityLock
                    .snapshot()

            replyHandler([
                WatchTransferMetadataKey.kind:
                    WatchTransferKind
                        .workoutStartGuard
                        .rawValue,
                WatchTransferMetadataKey
                    .workoutAllowed:
                    !local.active,
                WatchTransferMetadataKey
                    .workoutActive:
                    local.active,
                WatchTransferMetadataKey.title:
                    local.title ?? ""
            ])
            return
        }

        let incoming =
            IncomingWatchPayload(message)

        Task { @MainActor [weak self] in
            self?.receive(incoming)
        }

        replyHandler([:])
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveUserInfo userInfo: [String: Any] = [:]
    ) {
        let incoming = IncomingWatchPayload(userInfo)

        Task { @MainActor [weak self] in
            self?.receive(incoming)
        }
    }

    nonisolated func sessionReachabilityDidChange(
        _ session: WCSession
    ) {
        Task { @MainActor [weak self] in
            guard let self,
                  let currentSession = self.session
            else {
                return
            }

            self.evaluate(currentSession)
        }
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(
        _ session: WCSession
    ) {
        Task { @MainActor [weak self] in
            self?.publishSnapshot(
                state: .checking,
                paired: nil,
                installed: nil,
                reachable: false,
                activation: "Inactive"
            )
        }
    }

    nonisolated func sessionDidDeactivate(
        _ session: WCSession
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }

            self.verificationRequested = true
            self.publishSnapshot(
                state: .checking,
                paired: nil,
                installed: nil,
                reachable: false,
                activation: "Reactivating"
            )
            self.session?.activate()
        }
    }

    nonisolated func sessionWatchStateDidChange(
        _ session: WCSession
    ) {
        Task { @MainActor [weak self] in
            guard let self,
                  let currentSession = self.session
            else {
                return
            }

            self.verificationRequested = true
            self.evaluate(currentSession)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didFinish fileTransfer: WCSessionFileTransfer,
        error: Error?
    ) {
        let fileURL = fileTransfer.file.fileURL
        try? FileManager.default.removeItem(at: fileURL)
    }
    #endif
}


private final class WatchConnectivityJSONReply: @unchecked Sendable {
    private let callback: ([String: Any]) -> Void
    init(_ callback: @escaping ([String: Any]) -> Void) { self.callback = callback }
    func send<Result: Encodable>(_ result: Result) {
        guard let data = try? JSONEncoder().encode(result) else { callback([:]); return }
        callback([WatchTransferMetadataKey.payload: data])
    }
}
