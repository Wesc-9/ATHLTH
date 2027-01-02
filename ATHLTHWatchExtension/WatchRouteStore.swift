import Combine
import Foundation
import WatchConnectivity
import WatchKit
import AVFoundation
import WidgetKit

// A WatchConnectivity reply block can outlive its caller. Transport it
// explicitly across the MainActor hop without capturing the delegate closure
// in a potentially concurrently executing SwiftUI render transaction.
private final class WatchWorkoutActivityQueryReply: @unchecked Sendable {
    private let callback: ([String: Any]) -> Void

    init(_ callback: @escaping ([String: Any]) -> Void) {
        self.callback = callback
    }

    func send(_ activity: WatchWorkoutActivityState) {
        guard let data = try? JSONEncoder().encode(activity) else {
            callback([:])
            return
        }
        callback([
            WatchTransferMetadataKey.kind:
                WatchTransferKind.workoutActivityState.rawValue,
            WatchTransferMetadataKey.payload: data,
            WatchTransferMetadataKey.sentAt:
                activity.updatedAt.timeIntervalSince1970
        ])
    }
}

// The WatchConnectivity callback crosses an actor boundary only after the
// pending launch identity is durably staged by WatchWorkoutManager.
private final class WatchRemoteLaunchIdentityReply: @unchecked Sendable {
    private let callback: ([String: Any]) -> Void

    init(_ callback: @escaping ([String: Any]) -> Void) {
        self.callback = callback
    }

    func send(requestID: UUID, accepted: Bool) {
        callback([
            WatchTransferMetadataKey.kind:
                WatchTransferKind.workoutRemoteLaunchIdentity.rawValue,
            WatchTransferMetadataKey.relayRequestID: requestID.uuidString,
            WatchTransferMetadataKey.workoutAllowed: accepted
        ])
    }
}

private final class ATHLTHWatchDiagnosticReply: @unchecked Sendable {
    private let callback: ([String: Any]) -> Void
    init(_ callback: @escaping ([String: Any]) -> Void) { self.callback = callback }
    func send(_ value: [String: Any]) { callback(value) }
}

@MainActor
final class WatchRouteStore: NSObject, ObservableObject {
    private let diagnosticSpeech = AVSpeechSynthesizer()
    // One WCSession delegate and prepared-workout cache shared by the Watch
    // SwiftUI root and the HealthKit remote-launch delegate.
    static let shared = WatchRouteStore()

    @Published private(set) var sharedWorkoutProgress: WatchSharedWorkoutProgress?
    @Published private(set) var automaticStartCountdownSeconds: Int?

    func setAutomaticStartCountdown(_ seconds: Int?) {
        automaticStartCountdownSeconds = seconds
    }

    @Published private(set) var routes: [WatchRouteTransfer] = []
    @Published private(set) var connectionText = ATHLTHLocalization.choose(english: "Connecting to iPhone", norwegian: "Kobler til iPhone")
    @Published private(set) var companionLinked = false
    @Published private(set) var todayWorkout: WatchTodayWorkoutTransfer?
    @Published private(set) var todayWorkouts: [WatchTodayWorkoutTransfer] = []
    @Published private(set) var homeDashboard: WatchHomeDashboardTransfer?
    private let homeDashboardDefaultsKey = "athlth.watch.homeDashboard.v1"
    @Published private(set) var sentWorkouts: [WatchPreparedWorkoutTransfer] = []
    var preparedWorkout: WatchPreparedWorkoutTransfer? { sentWorkouts.first }
    private let sentWorkoutsKey = "athlth.watch.sentWorkouts.v1"
    private let consumedSentWorkoutsKey = "athlth.watch.consumedSentWorkouts.v1"
    private var consumedSentIDs: [UUID] = []
    // One transient preflight at a time, before any card can mutate the
    // shared manager's route, coach or interval configuration.
    private var pendingPreparedLaunchID: UUID?
    @Published private(set) var petCatalog: [WatchPetIdentity] = []
    @Published private(set) var selectedPetIDs: Set<UUID> = []
    @Published private(set) var companionAccountID: UUID?
    @Published private(set) var companionWorkoutSetupMode: String?
    private var latestCompanionAccountUpdatedAt = Date.distantPast
    private let accountIdentityDefaultsKey =
        "athlth.watch.accountIdentity.v1"
    private var petOwnerID: UUID?
    private var petSegments: [WatchPetParticipationSegment] = []
    private let petCatalogDefaultsKey = "athlth.watch.pet-catalog.v1"
    @Published private(set) var spotifyPlaybackState =
        WatchSpotifyPlaybackState.unavailable

    private let fileManager = FileManager.default
    private let todayWorkoutDefaultsKey =
        "athlth.watch.todayWorkout.v1"
    private let todayWorkoutsDefaultsKey = "athlth.watch.todayWorkouts.v1"
    private let preparedWorkoutDefaultsKey =
        "athlth.watch.preparedWorkout.v1"
    private let preparedWorkoutSnapshotDateKey =
        "athlth.watch.preparedWorkoutSnapshotDate.v1"
    private let confirmedTodayLaunchesKey =
        "athlth.watch.confirmedTodayLaunches.v1"
    private var confirmedTodayLaunches: [ATHLTHWatchTodayLaunchReceipt] = []
    private var pendingWorkoutRouteID: UUID?
    private var latestTransportTimestampByKind:
        [String: TimeInterval] = [:]

    override init() {
        super.init()
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--athlth-store-demo") {
            applyStoreDemo()
            return
        }
        #endif
        restoreCompanionAccountIdentity()
        restoreConfirmedTodayLaunches()
        loadRoutes()
        loadTodayWorkout()
        loadTodayWorkouts()
        publishScheduledWorkoutRelevance()
        if let bytes = UserDefaults.standard.data(forKey: homeDashboardDefaultsKey),
           let saved = try? JSONDecoder().decode(WatchHomeDashboardTransfer.self, from: bytes),
           saved.ownerID == companionAccountID { homeDashboard = saved }
        publishWatchFaceForm()
        loadPreparedWorkout()
        restorePetCatalog()
        activateConnectivity()
    }

    private func publishWatchFaceForm() {
        let snapshot: ATHLTHWatchFaceFormSnapshot?
        if let dashboard = homeDashboard, dashboard.ownerID == companionAccountID,
           let form = dashboard.dailyForm, form.isCurrent(), let score = form.validScore {
            snapshot = ATHLTHWatchFaceFormSnapshot(score: score, updatedAt: form.updatedAt)
        } else {
            snapshot = nil
        }
        if ATHLTHWatchFaceFormSnapshot.write(snapshot,
            to: UserDefaults(suiteName: ATHLTHWatchFaceFormSnapshot.suite)) {
            WidgetCenter.shared.reloadTimelines(ofKind: ATHLTHWatchFaceFormSnapshot.widgetKind)
        }
    }

    private func publishScheduledWorkoutRelevance() {
        let date = companionAccountID == nil ? nil : ATHLTHWatchScheduleRelevance.nextDate(
            todayWorkouts.filter { canLaunchTodayWorkout($0.workoutID) }.compactMap(\.scheduledStart)
        )
        if ATHLTHWatchScheduleRelevance.write(date, to: UserDefaults(suiteName: ATHLTHWatchFaceFormSnapshot.suite)) {
            WidgetCenter.shared.reloadTimelines(ofKind: ATHLTHWatchScheduleRelevance.widgetKind)
            if #available(watchOS 26.0, *) {
                WidgetCenter.shared.invalidateRelevance(ofKind: ATHLTHWatchScheduleRelevance.widgetKind)
            }
        }
    }

    private func restoreCompanionAccountIdentity() {
        guard let data = UserDefaults.standard.data(
            forKey: accountIdentityDefaultsKey
        ),
        let transfer = try? JSONDecoder().decode(
            WatchAccountIdentityTransfer.self, from: data
        ) else { return }
        companionAccountID = transfer.ownerID
        companionWorkoutSetupMode = transfer.ownerID != nil && ["basic", "advanced", "lastUsed"].contains(transfer.workoutSetupMode ?? "") ? transfer.workoutSetupMode : nil
        latestCompanionAccountUpdatedAt = transfer.updatedAt
    }

    private func applyCompanionAccountIdentity(
        _ transfer: WatchAccountIdentityTransfer
    ) {
        guard transfer.updatedAt >= latestCompanionAccountUpdatedAt else {
            return
        }
        // Do not alter the account captured by an already-running workout.
        if companionAccountID != transfer.ownerID {
            sharedWorkoutProgress = nil
            homeDashboard = nil
            todayWorkouts = []
            todayWorkout = nil
            sentWorkouts = []
            consumedSentIDs = []
            for key in [homeDashboardDefaultsKey, todayWorkoutDefaultsKey, todayWorkoutsDefaultsKey,
                        sentWorkoutsKey, consumedSentWorkoutsKey, preparedWorkoutDefaultsKey,
                        preparedWorkoutSnapshotDateKey, "athlth.watch.todayWorkoutSnapshotDate.v1"] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        companionAccountID = transfer.ownerID
        companionWorkoutSetupMode = transfer.ownerID != nil && ["basic", "advanced", "lastUsed"].contains(transfer.workoutSetupMode ?? "") ? transfer.workoutSetupMode : nil
        latestCompanionAccountUpdatedAt = transfer.updatedAt
        publishWatchFaceForm()
        publishScheduledWorkoutRelevance()
        WatchWorkoutManager.shared.replayCompletedResults()
        if let data = try? JSONEncoder().encode(transfer) {
            UserDefaults.standard.set(data, forKey: accountIdentityDefaultsKey)
        }
    }

    private func restorePetCatalog() {
        guard let data = UserDefaults.standard.data(forKey: petCatalogDefaultsKey),
              let catalog = try? JSONDecoder().decode(WatchPetCatalogTransfer.self, from: data)
        else { return }
        petOwnerID = catalog.ownerID
        petCatalog = catalog.pets
        selectedPetIDs = Set(catalog.selectedPetIDs).intersection(Set(catalog.pets.map(\.id)))
        petSegments = selectedPetIDs.map {
            WatchPetParticipationSegment(
                petID: $0, enteredAt: nil, exitedAt: nil,
                enteredMeters: nil, exitedMeters: nil)
        }
    }

    private func applyPetCatalog(_ catalog: WatchPetCatalogTransfer) {
        if let previous = petOwnerID, previous != catalog.ownerID {
            petSegments = []
            selectedPetIDs = []
        }
        petOwnerID = catalog.ownerID
        petCatalog = catalog.pets
        let available = Set(catalog.pets.map(\.id))
        if !WatchWorkoutManager.shared.isActive {
            selectedPetIDs = Set(catalog.selectedPetIDs).intersection(available)
            petSegments = selectedPetIDs.map {
                WatchPetParticipationSegment(
                    petID: $0, enteredAt: nil, exitedAt: nil,
                    enteredMeters: nil, exitedMeters: nil)
            }
        } else {
            selectedPetIDs.formIntersection(available)
        }
        persistPetCatalog()
    }

    private func persistPetCatalog() {
        guard let ownerID = petOwnerID else { return }
        let snapshot = WatchPetCatalogTransfer(
            ownerID: ownerID, pets: petCatalog,
            selectedPetIDs: Array(selectedPetIDs), updatedAt: Date())
        if let bytes = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(bytes, forKey: petCatalogDefaultsKey)
        }
    }

    func setSelectedPetIDs(_ ids: Set<UUID>, distanceMeters: Double? = nil) {
        let selected = ids.intersection(Set(petCatalog.map(\.id)))
        let isRecording = WatchWorkoutManager.shared.isActive
        let now = Date()
        if isRecording {
            let existing = selectedPetIDs
            for i in petSegments.indices where
                petSegments[i].exitedAt == nil &&
                existing.subtracting(selected).contains(petSegments[i].petID) {
                petSegments[i].exitedAt = now
                petSegments[i].exitedMeters = distanceMeters
            }
            for id in selected.subtracting(existing) {
                petSegments.append(WatchPetParticipationSegment(
                    petID: id, enteredAt: now, exitedAt: nil,
                    enteredMeters: distanceMeters, exitedMeters: nil))
            }
        } else {
            petSegments = selected.map {
                WatchPetParticipationSegment(
                    petID: $0, enteredAt: nil, exitedAt: nil,
                    enteredMeters: nil, exitedMeters: nil)
            }
        }
        selectedPetIDs = selected
        persistPetCatalog()
        guard let ownerID = petOwnerID,
              WCSession.isSupported(),
              WCSession.default.activationState == .activated else { return }
        let transfer = WatchPetSelectionTransfer(
            ownerID: ownerID, selectedPetIDs: Array(selected),
            segments: petSegments, updatedAt: now, workoutStartedAt: nil)
        guard let data = try? JSONEncoder().encode(transfer) else { return }
        let payload: [String: Any] = [
            WatchTransferMetadataKey.kind: WatchTransferKind.petSelection.rawValue,
            WatchTransferMetadataKey.payload: data,
            WatchTransferMetadataKey.sentAt: now.timeIntervalSince1970
        ]
        // Durable path handles an offline iPhone; fast path updates live.
        WCSession.default.transferUserInfo(payload)
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        }
    }

    func completedPetSegments() -> [WatchPetParticipationSegment] {
        petSegments
    }

    func clearCompletedPetSelection() {
        selectedPetIDs = []
        petSegments = []
        persistPetCatalog()
    }

    func route(with id: UUID) -> WatchRouteTransfer? {
        routes.first(where: { $0.id == id })
    }

    private func activateConnectivity() {
        guard WCSession.isSupported() else {
            connectionText = ATHLTHLocalization.choose(english: "WatchConnectivity unavailable", norwegian: "Kan ikke koble til iPhone")
            return
        }

        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    private static func connectivityAck(probeID: String) -> [String: Any] {
        let device = WKInterfaceDevice.current()
        let diagnostics = ATHLTHWatchDeviceDiagnostics(
            model: device.model,
            systemVersion: device.systemVersion,
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        )
        var result: [String: Any] = [
            WatchTransferMetadataKey.kind: WatchTransferKind.connectivityAck.rawValue,
            WatchTransferMetadataKey.probeID: probeID,
            WatchTransferMetadataKey.sentAt: Date().timeIntervalSince1970
        ]
        if let data = try? JSONEncoder().encode(diagnostics) {
            result[WatchTransferMetadataKey.payload] = data
        }
        return result
    }

    private func performDiagnostic(_ action: ATHLTHWatchDiagnosticTransport.Action, data: Data?) -> Bool {
        switch action {
        case .haptic, .speech:
            // Do not disrupt an active recording or an active coach message.
            guard WatchWorkoutManager.shared.state == .idle else { return false }
            if action == .haptic {
                WKInterfaceDevice.current().play(.notification)
            } else {
                guard !diagnosticSpeech.isSpeaking else { return false }
                let utterance = AVSpeechUtterance(string: "ATHLTH. Audio test.")
                utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
                diagnosticSpeech.speak(utterance)
            }
            return true
        case .coachPipeline:
            guard !diagnosticSpeech.isSpeaking else { return false }
            return WatchWorkoutManager.shared.runIdleAudioCoachDiagnostic()
        case .workoutPackage:
            // Decode and validate only. Never stage or launch a test workout.
            guard let data,
                  let workout = try? JSONDecoder().decode(WatchPreparedWorkoutTransfer.self, from: data),
                  workout.kind == .running,
                  ATHLTHWatchPreparedPlanIdentityPolicy.allows(planID: workout.plannedPlanID, sessionID: workout.plannedSessionID)
            else { return false }
            return workout.title == "ATHLTH diagnostic"
        }
    }

    nonisolated private static func makeTransferFallbackErrorHandler(
        payload: [String: Any]
    ) -> (Error) -> Void {
        { _ in
            WCSession.default.transferUserInfo(
                payload
            )
        }
    }

    nonisolated private static func makeEphemeralSpotifyErrorHandler()
        -> (Error) -> Void {
        { _ in
            // Ephemeral remote-control commands are intentionally dropped.
        }
    }

    private func markCompanionConnected() {
        companionLinked = true
        connectionText = ATHLTHLocalization.choose(english: "Connected to iPhone", norwegian: "Koblet til iPhone")
    }

    private func applyRouteSelection(
        rawRouteID: String
    ) {
        // Incoming next-card routes must not replace a recorder awaiting
        // authorization for the original prepared card.
        if pendingPreparedLaunchID != nil ||
            WatchWorkoutManager.shared.isActive {
            pendingWorkoutRouteID = UUID(uuidString: rawRouteID)
            return
        }
        guard !rawRouteID.isEmpty,
              let routeID = UUID(uuidString: rawRouteID)
        else {
            pendingWorkoutRouteID = nil
            WatchWorkoutManager.shared
                .configurePlannedRoute(nil)
            return
        }

        pendingWorkoutRouteID = routeID

        if let route = route(with: routeID) {
            WatchWorkoutManager.shared
                .configurePlannedRoute(route)
        }
    }

    private func restoreConfirmedTodayLaunches() {
        guard let data = UserDefaults.standard.data(
            forKey: confirmedTodayLaunchesKey
        ), let receipts = try? JSONDecoder().decode(
            [ATHLTHWatchTodayLaunchReceipt].self, from: data
        ) else { return }
        confirmedTodayLaunches = Array(receipts.filter {
            let age = Date().timeIntervalSince($0.confirmedAt)
            return age >= 0 &&
                age < ATHLTHWatchTodayReplayPolicy.retention
        }.suffix(120))
    }

    private func wasTodaySessionLaunched(_ id: UUID) -> Bool {
        ATHLTHWatchTodayReplayPolicy.wasConfirmed(
            sessionID: id, ownerID: companionAccountID,
            receipts: confirmedTodayLaunches
        )
    }

    func canLaunchTodayWorkout(_ id: UUID) -> Bool {
        !wasTodaySessionLaunched(id)
    }

    private func recordConfirmedTodayLaunch(_ sessionID: UUID) {
        guard todayWorkouts.contains(where: { $0.workoutID == sessionID }) ||
              todayWorkout?.workoutID == sessionID ||
              sentWorkouts.contains(where: { $0.plannedSessionID == sessionID }),
              !wasTodaySessionLaunched(sessionID) else { return }
        confirmedTodayLaunches.append(ATHLTHWatchTodayLaunchReceipt(
            sessionID: sessionID, ownerID: companionAccountID,
            confirmedAt: Date()
        ))
        confirmedTodayLaunches = Array(confirmedTodayLaunches.suffix(120))
        if let data = try? JSONEncoder().encode(confirmedTodayLaunches) {
            UserDefaults.standard.set(data, forKey: confirmedTodayLaunchesKey)
        }
        todayWorkouts.removeAll { $0.workoutID == sessionID }
        if todayWorkout?.workoutID == sessionID {
            todayWorkout = nil
        }
        publishScheduledWorkoutRelevance()
    }

    private func loadTodayWorkout() {
        guard let data =
                UserDefaults.standard.data(
                    forKey: todayWorkoutDefaultsKey
                ),
              let workout =
                try? JSONDecoder().decode(
                    WatchTodayWorkoutTransfer.self,
                    from: data
                )
        else {
            return
        }

        guard Calendar.current
                .isDateInToday(
                    workout.updatedAt
                )
        else {
            UserDefaults.standard
                .removeObject(
                    forKey:
                        todayWorkoutDefaultsKey
                )
            todayWorkout = nil
            return
        }

        todayWorkout = wasTodaySessionLaunched(workout.workoutID)
            ? nil : workout
    }

    private func storeTodayWorkout(
        _ workout: WatchTodayWorkoutTransfer?
    ) {
        let visible = workout.flatMap {
            wasTodaySessionLaunched($0.workoutID) ? nil : $0
        }
        if todayWorkout != visible { todayWorkout = visible }

        guard let workout else {
            UserDefaults.standard.removeObject(
                forKey: todayWorkoutDefaultsKey
            )
            return
        }

        guard let data =
                try? JSONEncoder().encode(workout)
        else {
            return
        }

        if UserDefaults.standard.data(forKey: todayWorkoutDefaultsKey) != data {
            UserDefaults.standard.set(data, forKey: todayWorkoutDefaultsKey)
        }
    }

    private func loadTodayWorkouts() {
        guard let data = UserDefaults.standard.data(forKey: todayWorkoutsDefaultsKey),
              let snapshot = try? JSONDecoder().decode(WatchTodaySnapshot.self, from: data),
              Date().timeIntervalSince(snapshot.updatedAt) < 8 * 86_400 else {
            todayWorkouts = todayWorkout.map { [$0] } ?? []
            return
        }
        let startOfToday = Calendar.current.startOfDay(for: Date())
        todayWorkouts = snapshot.scheduledWorkouts.filter { workout in
            guard let start = workout.scheduledStart else {
                return Calendar.current.isDateInToday(snapshot.updatedAt)
            }
            return start >= startOfToday &&
                !wasTodaySessionLaunched(workout.workoutID)
        }
    }

    private func storeTodayWorkouts(_ workouts: [WatchTodayWorkoutTransfer]) {
        let visible = workouts.filter {
            !wasTodaySessionLaunched($0.workoutID)
        }
        if todayWorkouts != visible { todayWorkouts = visible }
        let snapshot = WatchTodaySnapshot(
            workout: workouts.first, updatedAt: Date(), workouts: workouts)
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: todayWorkoutsDefaultsKey)
        }
    }

    private func loadPreparedWorkout() {
        consumedSentIDs = (UserDefaults.standard.data(forKey: consumedSentWorkoutsKey)
            .flatMap { try? JSONDecoder().decode([UUID].self, from: $0) }) ?? []
        let queue: [WatchPreparedWorkoutTransfer]
        if let data = UserDefaults.standard.data(forKey: sentWorkoutsKey),
           let saved = try? JSONDecoder().decode([WatchPreparedWorkoutTransfer].self, from: data) {
            queue = saved
        } else if let data = UserDefaults.standard.data(forKey: preparedWorkoutDefaultsKey),
                  let legacy = try? JSONDecoder().decode(WatchPreparedWorkoutTransfer.self, from: data) {
            queue = [legacy]
        } else { queue = [] }
        sentWorkouts = WatchHomeSentQueue.visible(queue, owner: companionAccountID)
            .filter { !consumedSentIDs.contains($0.id) }
        persistSentWorkouts()
    }

    private func persistSentWorkouts() {
        if let data = try? JSONEncoder().encode(sentWorkouts) {
            UserDefaults.standard.set(data, forKey: sentWorkoutsKey)
            UserDefaults.standard.removeObject(forKey: preparedWorkoutDefaultsKey)
        }
        if let data = try? JSONEncoder().encode(consumedSentIDs) {
            UserDefaults.standard.set(data, forKey: consumedSentWorkoutsKey)
        }
    }

    func consumePreparedWorkout(_ id: UUID) {
        guard sentWorkouts.contains(where: { $0.id == id }) else { return }
        sentWorkouts.removeAll { $0.id == id }
        consumedSentIDs.append(id)
        consumedSentIDs = Array(consumedSentIDs.suffix(128))
        persistSentWorkouts()
    }

    // Reused by both the manual START card and iPhone-triggered launch.
    // Applying the payload before HealthKit starts preserves route, audio
    // coach, Ghost and treadmill configuration on the first live frame.
    @discardableResult
    func launchPreparedWorkout(
        _ workout: WatchPreparedWorkoutTransfer,
        manager: WatchWorkoutManager,
        initiatedByIPhone: Bool = false
    ) async -> Bool {
        guard (initiatedByIPhone || workout.sharedLobbySourceID == nil),
              manager.canAcceptPreparedWorkout(),
              ATHLTHWatchPreparedPlanIdentityPolicy.allows(
                  planID: workout.plannedPlanID,
                  sessionID: workout.plannedSessionID
              ),
              ATHLTHWatchPreparedRecipeAdmissionPolicy.permits(
                  kind: workout.kind,
                  hasRunningRecipe: workout.runningWorkout != nil,
                  hasStrengthRecipe: workout.strengthWorkout != nil,
                  hasRoute: workout.routeID != nil
              ),
              workout.plannedSessionID.map({
                  !wasTodaySessionLaunched($0)
              }) ?? true else {
            return false
        }

        let route = workout.routeID.flatMap {
            self.route(with: $0)
        }
        guard workout.routeID == nil || route != nil,
              ATHLTHWatchPreparedLaunchReservationPolicy.mayBegin(
                  pendingID: pendingPreparedLaunchID
              ) else { return false }

        pendingPreparedLaunchID = workout.id
        defer {
            if pendingPreparedLaunchID == workout.id {
                pendingPreparedLaunchID = nil
            }
        }

        // Remove staged configuration from an earlier rejected attempt
        // before configuring THIS original workout. Never reset active HK.
        guard manager.prepareForIncomingWatchWorkout() else { return false }

        // Claim the preflight synchronously on the MainActor before the
        // asynchronous phone check; another card cannot replace this payload.
        manager.configureCalendarSessionID(workout.plannedSessionID)
        manager.configurePlannedRoute(route)
        manager.configureAudioCoach(workout.audioCoach ?? .disabled)
        manager.configureGhostRace(workout.ghostRace)

        if workout.kind == .strength, let strength = workout.strengthWorkout {
            manager.configureStrengthSession(strength)
        }
        if let running = workout.runningWorkout {
            manager.configureRunningWorkout(running)
        } else if workout.kind == .running || workout.kind == .walking {
            manager.configureRunningWorkout(
                WatchRunningWorkoutTransfer(
                    title: workout.title,
                    steps: [],
                    routeAlerts: .silent
                )
            )
        }

        let launchedWorkoutID = await manager.startPreparedWorkout(
            kind: workout.kind,
            route: route,
            indoor: workout.indoor,
            initiatedByIPhone: initiatedByIPhone,
            simplePresentation: workout.simplePresentation
        )

        // An unrelated session may have started during the asynchronous
        // Watch preflight. Only this exact HealthKit invocation can consume
        // the prepared card; a generic .running state is never sufficient.
        guard ATHLTHWatchPreparedLaunchConfirmationPolicy.confirms(
            acknowledgedWorkoutID: launchedWorkoutID,
            currentWorkoutID: manager.activeWorkoutIdentity,
            requestedKind: workout.kind,
            activeKind: manager.kind,
            isRecording: manager.state == .running ||
                manager.state == .paused
        ) else { return false }

        if let sessionID = workout.plannedSessionID {
            recordConfirmedTodayLaunch(sessionID)
        }
        consumePreparedWorkout(workout.id)
        // A Today card has a fresh transport UUID, but may represent the
        // same previously prepared calendar session. Hide only the older
        // matching card once the original HealthKit workout was confirmed.
        if let sessionID = workout.plannedSessionID {
            for existing in sentWorkouts.filter({ $0.plannedSessionID == sessionID }) {
                consumePreparedWorkout(existing.id)
            }
        }
        return true
    }

    private func applyPreparedWorkout(data: Data) {
        guard let workout = try? JSONDecoder().decode(WatchPreparedWorkoutTransfer.self, from: data),
              workout.plannedSessionID.map({ !wasTodaySessionLaunched($0) }) ?? true else { return }
        let previous = sentWorkouts
        let next = WatchHomeSentQueue.inserting(workout, into: previous,
            consumed: Set(consumedSentIDs), owner: companionAccountID)
        guard next != previous else { return }
        let nextIDs = Set(next.map(\.id))
        consumedSentIDs.append(contentsOf: previous.filter { !nextIDs.contains($0.id) }.map(\.id))
        consumedSentIDs = Array(consumedSentIDs.suffix(128))
        sentWorkouts = next
        persistSentWorkouts()
        if next.first?.id == workout.id {
            applyRouteSelection(rawRouteID: workout.routeID?.uuidString ?? "")
        }
    }

    // Called by WatchHomeView on appear as well as by WCSession activation.
    // Keep transport internals private, but expose this idempotent request.
    func requestSharedLobby(_ reference: WatchSharedLobbyReference,
                            action: WatchSharedLobbyRequest.Action) async -> WatchSharedLobbyReply? {
        guard let owner = companionAccountID, WCSession.isSupported(),
              WCSession.default.activationState == .activated, WCSession.default.isReachable else { return nil }
        let request = WatchSharedLobbyRequest(id: UUID(), ownerID: owner,
            sourceWorkoutID: reference.sourceWorkoutID, action: action, sentAt: Date())
        guard let data = try? JSONEncoder().encode(request) else { return nil }
        let response: WatchSharedLobbyReply? = await withCheckedContinuation { continuation in
            WCSession.default.sendMessage([
                WatchTransferMetadataKey.kind: WatchSharedLobbyRequest.transportKind,
                WatchTransferMetadataKey.payload: data
            ], replyHandler: { response in
                let bytes = response[WatchTransferMetadataKey.payload] as? Data
                continuation.resume(returning: bytes.flatMap { try? JSONDecoder().decode(WatchSharedLobbyReply.self, from: $0) })
            }, errorHandler: { _ in continuation.resume(returning: nil) })
        }
        guard !Task.isCancelled, companionAccountID == owner,
              response?.requestID == request.id, response?.ownerID == owner,
              response?.sourceWorkoutID == reference.sourceWorkoutID else { return nil }
        return response
    }

    func requestTodayWorkoutSnapshot() {
        guard WCSession.isSupported(),
              WCSession.default.isCompanionAppInstalled,
              WCSession.default.activationState == .activated
        else {
            return
        }

        let payload: [String: Any] = [
            WatchTransferMetadataKey.kind:
                WatchTransferKind.todayWorkoutRequest.rawValue,
            WatchTransferMetadataKey.sentAt:
                Date().timeIntervalSince1970
        ]

        if WCSession.default.isReachable {
            WCSession.default.sendMessage(
                payload,
                replyHandler: nil,
                errorHandler:
                    Self.makeTransferFallbackErrorHandler(
                        payload: payload
                    )
            )
        } else {
            WCSession.default.transferUserInfo(
                payload
            )
        }
    }

    func requestSpotifyPlaybackState() {
        sendSpotifyCommand(.requestState)
    }

    func sendSpotifyCommand(
        _ kind: WatchSpotifyCommandKind
    ) {
        guard WCSession.isSupported(),
              WCSession.default.activationState == .activated,
              WCSession.default.isReachable,
              let data = try? JSONEncoder().encode(
                WatchSpotifyCommand(kind: kind)
              )
        else {
            // Spotify control is intentionally not queued. A delayed pause,
            // resume or skip arriving when the phone reconnects would control
            // music long after the user tapped the Watch.
            spotifyPlaybackState = .unavailable
            return
        }

        let payload: [String: Any] = [
            WatchTransferMetadataKey.kind:
                WatchTransferKind.spotifyCommand.rawValue,
            WatchTransferMetadataKey.payload:
                data,
            WatchTransferMetadataKey.sentAt:
                Date().timeIntervalSince1970
        ]

        WCSession.default.sendMessage(
            payload,
            replyHandler: nil,
            errorHandler:
                Self.makeEphemeralSpotifyErrorHandler()
        )
    }

    private func applyWorkoutConfiguration(
        kind rawKind: String,
        data: Data
    ) {
        guard let kind = WatchTransferKind(rawValue: rawKind)
        else {
            return
        }

        switch kind {
        case .accountIdentity:
            guard let transfer = try? JSONDecoder().decode(
                WatchAccountIdentityTransfer.self, from: data
            ) else { return }
            applyCompanionAccountIdentity(transfer)

        case .aiCoachConversationState:
            guard let active = try? JSONDecoder().decode(Bool.self, from: data)
            else { return }
            WatchWorkoutManager.shared.setAIConversationVoiceSuppressed(active)

        case .audioCoachConfiguration:
            guard let configuration = try? JSONDecoder().decode(
                WatchAudioCoachConfiguration.self,
                from: data
            ) else {
                return
            }

            WatchWorkoutManager.shared
                .configureAudioCoach(configuration)

        case .runningWorkout:
            guard let workout = try? JSONDecoder().decode(
                WatchRunningWorkoutTransfer.self,
                from: data
            ) else {
                return
            }

            WatchWorkoutManager.shared
                .configureRunningWorkout(workout)

        case .ghostRace:
            guard let ghost = try? JSONDecoder().decode(
                WatchGhostRaceTransfer.self,
                from: data
            ) else {
                return
            }

            WatchWorkoutManager.shared
                .configureGhostRace(
                    ghost.points.isEmpty
                        ? nil
                        : ghost
                )

        case .liveSurfaceConfiguration:
            guard let configuration = try? JSONDecoder().decode(
                ATHLTHLiveWorkoutSurfaceConfiguration.self,
                from: data
            ) else {
                return
            }

            WatchWorkoutManager.shared
                .configureLiveSurface(configuration)

        case .liveSurfaceContext:
            guard let context = try? JSONDecoder().decode(
                ATHLTHLiveWorkoutContext.self,
                from: data
            ) else {
                return
            }

            WatchWorkoutManager.shared
                .configureLiveSurfaceContext(context)

        case .todayWorkout:
            guard let snapshot =
                    try? JSONDecoder().decode(
                        WatchTodaySnapshot.self,
                        from: data
                    )
            else {
                return
            }

            if let dashboard = snapshot.dashboard, dashboard.ownerID != companionAccountID { return }
            let currentUpdatedAt =
                UserDefaults.standard.object(
                    forKey: "athlth.watch.todayWorkoutSnapshotDate.v1"
                ) as? Date ?? .distantPast

            // A newer snapshot always wins. This protects against older queued
            // transferUserInfo payloads arriving after a fresh clear/update.
            guard snapshot.updatedAt >= currentUpdatedAt else {
                return
            }

            UserDefaults.standard.set(
                snapshot.updatedAt,
                forKey:
                    "athlth.watch.todayWorkoutSnapshotDate.v1"
            )
            storeTodayWorkout(snapshot.workout)
            storeTodayWorkouts(snapshot.scheduledWorkouts)
            publishScheduledWorkoutRelevance()
            if let dashboard = snapshot.dashboard {
                homeDashboard = dashboard
                if let data = try? JSONEncoder().encode(dashboard) {
                    UserDefaults.standard.set(data, forKey: homeDashboardDefaultsKey)
                }
                publishWatchFaceForm()
            }

        case .strengthSnapshot:
            guard let snapshot = try? JSONDecoder().decode(
                WatchStrengthSessionSnapshot.self,
                from: data
            ) else {
                return
            }

            WatchWorkoutManager.shared
                .configureStrengthSession(snapshot)

        case .petCatalog:
            guard let catalog = try? JSONDecoder().decode(
                WatchPetCatalogTransfer.self, from: data
            ) else { return }
            applyPetCatalog(catalog)

        case .spotifyPlaybackState:
            guard let playbackState = try? JSONDecoder().decode(
                WatchSpotifyPlaybackState.self,
                from: data
            ) else {
                return
            }

            spotifyPlaybackState = playbackState

        case .homeAssistantConfiguration:
            guard let configuration =
                    try? JSONDecoder().decode(
                        WatchHomeAssistantConfiguration.self,
                        from: data
                    )
            else {
                return
            }

            WatchHomeAssistantBridge.shared
                .apply(configuration)

        case .workoutActivityState:
            guard let state =
                    try? JSONDecoder().decode(
                        WatchWorkoutActivityState.self,
                        from: data
                    )
            else {
                return
            }

            WatchWorkoutManager.shared
                .configureCompanionWorkoutActivity(
                    state
                )

        case .route,
             .petSelection,
             .aiCoachConversationRequest,
             .workoutResult,
             .workoutActivityQuery,
             .workoutRemoteLaunchCompletion,
             .workoutRemoteLaunchIdentity,
             .workoutStartGuard,
             .workoutCommand,
             .workoutRouteSelection,
             .todayWorkoutRequest,
             .strengthCommand,
             .spotifyCommand,
             .spotifyCredentials,
             .connectivityProbe,
             .connectivityAck:
            break
        }
    }

    private func applyWorkoutCommand(
        rawCommand: String,
        workoutID: UUID?,
        endedAt: Date? = nil
    ) {
        guard let command =
                WatchWorkoutCommand(rawValue: rawCommand)
        else {
            return
        }

        if let workoutID {
            let manager = WatchWorkoutManager.shared
            // Prefer the original HealthKit recording identity. The strength
            // presentation can disappear or change during reconnect; it must
            // not grant a stale END permission over another recording.
            guard ATHLTHWorkoutMirrorContinuity.acceptsScopedCommand(
                requestedID: workoutID,
                recordingID: manager.activeWorkoutIdentity,
                strengthID: manager.kind == .strength
                    ? manager.strengthSession?.workoutID : nil
            ) else { return }
        }

        switch command {
        case .end:
            WatchWorkoutManager.shared.end(endedOnPhoneAt: endedAt)
        case .discard:
            guard let workoutID else { return }
            WatchWorkoutManager.shared.discardFromPhone(requestedID: workoutID)
        case .discardShort:
            // Never allow an unscoped or delayed command to discard another workout.
            guard let workoutID else { return }
            WatchWorkoutManager.shared.discardShortWorkout(requestedID: workoutID)
        case .pause:
            WatchWorkoutManager.shared.pause()
        case .resume:
            WatchWorkoutManager.shared.resume()
        case .setTreadmillIncline, .setTreadmillTargetPace,
             .setTreadmillBeltSpeed:
            // Treadmill adjustments require numeric values delivered
            // with the authorized workout mirror. A raw WCSession command
            // carries neither value and must not overwrite live settings.
            break
        case .returnToStart:
            // Require the workout-scoped identity carried by the live
            // HealthKit mirror, never act on a stale WCSession command.
            break
        case .appendRunningWorkout, .advanceRunningStep:
            // Structured phases need the workout token and intended step
            // index delivered through the authorized HealthKit mirror.
            break
        }
    }

    private var storageURL: URL? {
        fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )
        .first?
        .appendingPathComponent(
            "ATHLTHWatchRoutes.json"
        )
    }

    private func loadRoutes() {
        guard
            let url = storageURL,
            let data = try? Data(contentsOf: url),
            let decoded = try? JSONDecoder().decode(
                [WatchRouteTransfer].self,
                from: data
            )
        else {
            return
        }

        routes = decoded.sorted {
            $0.updatedAt > $1.updatedAt
        }
    }

    private func persistRoutes() {
        guard let url = storageURL else {
            return
        }

        do {
            try fileManager.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            let data = try JSONEncoder().encode(
                routes
            )
            try data.write(
                to: url,
                options: .atomic
            )
        } catch {
            connectionText =
                ATHLTHLocalization.choose(english: "Couldn't save route", norwegian: "Kunne ikke lagre ruten")
        }
    }

    private func importRouteData(
        _ data: Data
    ) {
        do {
            let route = try JSONDecoder().decode(
                WatchRouteTransfer.self,
                from: data
            )

            var updated = routes
            if let index = updated.firstIndex(where: { $0.id == route.id }) {
                if updated[index] != route {
                    updated[index] = route
                }
            } else {
                updated.insert(route, at: 0)
            }

            updated.sort { $0.updatedAt > $1.updatedAt }
            if routes != updated {
                routes = updated
                persistRoutes()
            }
            if connectionText != ATHLTHLocalization.choose(english: "Route received", norwegian: "Rute mottatt") {
                connectionText = ATHLTHLocalization.choose(english: "Route received", norwegian: "Rute mottatt")
            }

            // A duplicate transport delivery must not reset live navigation.
            // A pending route that is not yet configured still gets applied.
            // During a workout a new copy, or the route for the next workout,
            // must never replace the route being followed.
            if pendingWorkoutRouteID == route.id,
               WatchWorkoutManager.shared.plannedRoute != route,
               !WatchWorkoutManager.shared.isActive || WatchWorkoutManager.shared.plannedRoute == nil {
                WatchWorkoutManager.shared.configurePlannedRoute(route)
            }
        } catch {
            connectionText =
                ATHLTHLocalization.choose(english: "Couldn't import route", norwegian: "Kunne ikke hente ruten")
        }
    }

    private func applyActivationResult(
        activated: Bool,
        errorDescription: String?
    ) {
        if let errorDescription {
            connectionText = errorDescription
        } else {
            connectionText = activated
                ? ATHLTHLocalization.choose(english: "Ready for iPhone", norwegian: "Klar for iPhone")
                : ATHLTHLocalization.choose(english: "Connecting to iPhone", norwegian: "Kobler til iPhone")

            if !activated {
                companionLinked = false
            }
        }
    }

    private func applyReachability(
        reachable: Bool,
        activated: Bool
    ) {
        if reachable {
            companionLinked = true
            connectionText =
                ATHLTHLocalization.choose(english: "Connected to iPhone", norwegian: "Koblet til iPhone")

            if WatchWorkoutManager.shared.kind
                == .strength,
               WatchWorkoutManager.shared.isActive {
                WatchWorkoutManager.shared
                    .requestStrengthSnapshot()
            }

            requestSpotifyPlaybackState()
            WatchWorkoutManager.shared
                .syncWorkoutActivityStateToPhone()
            WatchWorkoutManager.shared
                .replayRelayCompletionProofs(durable: false)
            WatchWorkoutManager.shared.replayCompletedResults()
        } else if activated {
            companionLinked = false
            // WCSession reachability is false when the companion iPhone
            // app sleeps. That does not make Watch workouts unavailable.
            connectionText = companionAccountID != nil
                ? ATHLTHLocalization.choose(english: "Watch ready · iPhone unavailable",
                                             norwegian: "Klokken er klar · iPhone utilgjengelig")
                : ATHLTHLocalization.choose(english: "Connect ATHLTH on iPhone first",
                                             norwegian: "Koble til ATHLTH på iPhone først")
            spotifyPlaybackState =
                .unavailable
        }
    }

    private func shouldAcceptTransport(
        kind: String,
        sentAt: TimeInterval?
    ) -> Bool {
        guard let sentAt else {
            // Keep compatibility with older iPhone builds.
            return true
        }

        // A choice made for an earlier workout can still wait in the queue. It
        // must not make this one speak before the new choice arrives.
        if kind == WatchTransferKind.audioCoachConfiguration.rawValue,
           Date().timeIntervalSince1970 - sentAt > 600 {
            return false
        }

        if let latest =
                latestTransportTimestampByKind[
                    kind
                ],
           sentAt < latest {
            return false
        }

        latestTransportTimestampByKind[
            kind
        ] = sentAt
        return true
    }

    nonisolated private static func flag(_ value: Any?) -> Bool? {
        if let value = value as? Bool { return value }
        if let value = value as? NSNumber { return value.boolValue }
        return nil
    }

    nonisolated private func receive(
        _ payload: [String: Any],
        replyHandler:
            (([String: Any]) -> Void)? = nil
    ) {
        guard let rawKind =
                payload[
                    WatchTransferMetadataKey.kind
                ] as? String
        else {
            replyHandler?([:])
            return
        }

        if rawKind == "appearanceTheme" {
            if let theme = payload["theme"] as? String,
               ["original", "champagne", "midnightNavy"].contains(theme),
               let sentAt = payload[WatchTransferMetadataKey.sentAt] as? Double {
                let language = payload["language"] as? String
                Task { @MainActor in
                    let defaults = UserDefaults.standard
                    guard sentAt >= defaults.double(forKey: "athlth.appearance.receivedAt") else { return }
                    defaults.set(sentAt, forKey: "athlth.appearance.receivedAt")
                    defaults.set(theme, forKey: "athlth.appearance.theme")
                    // Older iPhone versions do not send a language.
                    if let language,
                       (defaults.string(forKey: "settings.language") ?? "system") != language {
                        defaults.set(language, forKey: "settings.language")
                    }
                }
            }
            replyHandler?([:])
            return
        }

        if rawKind == "watchPinch" {
            if let sentAt = payload[WatchTransferMetadataKey.sentAt] as? Double {
                let enabled = Self.flag(payload["pinchEnabled"])
                let running = Self.flag(payload["pinchRunning"])
                let strength = Self.flag(payload["pinchStrength"])
                Task { @MainActor in
                    let defaults = UserDefaults.standard
                    guard sentAt >= defaults.double(forKey: "athlth.watch.pinch.receivedAt") else { return }
                    defaults.set(sentAt, forKey: "athlth.watch.pinch.receivedAt")
                    if let enabled { defaults.set(enabled, forKey: ATHLTHWatchGesturePreferences.enabledKey) }
                    if let running { defaults.set(running, forKey: ATHLTHWatchGesturePreferences.runningKey) }
                    if let strength { defaults.set(strength, forKey: ATHLTHWatchGesturePreferences.strengthKey) }
                }
            }
            replyHandler?([:])
            return
        }

        if rawKind == WatchSharedWorkoutProgress.transportKind {
            if let data = payload[WatchTransferMetadataKey.payload] as? Data,
               let snapshot = try? JSONDecoder().decode(WatchSharedWorkoutProgress.self, from: data) {
                Task { @MainActor [weak self] in
                    guard let self, snapshot.ownerID == self.companionAccountID,
                          snapshot.updatedAt >= (self.sharedWorkoutProgress?.updatedAt ?? .distantPast),
                          abs(Date().timeIntervalSince(snapshot.updatedAt)) <= 30 else { return }
                    self.sharedWorkoutProgress = snapshot
                }
            }
            replyHandler?([:])
            return
        }

        if rawKind == WatchTransferKind.workoutRemoteLaunchIdentity.rawValue {
            guard let replyHandler,
                  let data = payload[WatchTransferMetadataKey.payload] as? Data,
                  let identity = try? JSONDecoder().decode(
                    WatchRemoteLaunchIdentity.self, from: data
                  )
            else {
                replyHandler?([:])
                return
            }
            let reply = WatchRemoteLaunchIdentityReply(replyHandler)
            Task { @MainActor in
                let accepted = WatchWorkoutManager.shared
                    .stageRemoteLaunchIdentity(identity)
                reply.send(requestID: identity.requestID, accepted: accepted)
            }
            return
        }

        if rawKind == WatchTransferKind.workoutActivityQuery.rawValue {
            if let replyHandler {
                let reply = WatchWorkoutActivityQueryReply(replyHandler)
                Task { @MainActor in
                    let manager = WatchWorkoutManager.shared
                    // Check for a HealthKit session that has not yet been
                    // restored into the Watch UI after process relaunch.
                    if manager.state == .idle {
                        await manager.recoverActiveWorkout()
                    }
                    reply.send(manager.currentWorkoutActivityForProbe())
                }
            } else {
                Task { @MainActor in
                    WatchWorkoutManager.shared
                        .syncWorkoutActivityStateToPhone()
                }
            }
            return
        }

        if rawKind == ATHLTHWatchDiagnosticTransport.kind {
            // Reject background or replayed commands: tests must be requested
            // interactively while both apps are reachable.
            guard let replyHandler,
                  let raw = payload[ATHLTHWatchDiagnosticTransport.action] as? String,
                  let action = ATHLTHWatchDiagnosticTransport.Action(rawValue: raw),
                  let sentAt = payload[WatchTransferMetadataKey.sentAt] as? TimeInterval,
                  ATHLTHAIWatchCoachRequestPolicy.accepts(sentAt: sentAt)
            else { replyHandler?([:]); return }
            let reply = ATHLTHWatchDiagnosticReply(replyHandler)
            let data = payload[WatchTransferMetadataKey.payload] as? Data
            Task { @MainActor [weak self] in
                let ok = self?.performDiagnostic(action, data: data) ?? false
                reply.send([
                    WatchTransferMetadataKey.kind: ATHLTHWatchDiagnosticTransport.acknowledgement,
                    ATHLTHWatchDiagnosticTransport.result: ok
                ])
            }
            return
        }

        if rawKind ==
            WatchTransferKind
                .connectivityProbe.rawValue {
            let probeID =
                payload[
                    WatchTransferMetadataKey.probeID
                ] as? String
                ?? UUID().uuidString
            let reply = replyHandler.map(ATHLTHWatchDiagnosticReply.init)
            Task { @MainActor [weak self] in
                let ack = Self.connectivityAck(probeID: probeID)
                if let reply { reply.send(ack) }
                else if WCSession.default.activationState == .activated {
                    WCSession.default.transferUserInfo(ack)
                }
                self?.markCompanionConnected()
            }
            return
        }

        if rawKind ==
            WatchPreparedWorkoutTransport.kind,
           let data =
                payload[
                    WatchTransferMetadataKey.payload
                ] as? Data {
            Task { @MainActor [weak self] in
                self?.applyPreparedWorkout(data: data)
            }

            replyHandler?([:])
            return
        }

        if rawKind ==
            WatchTransferKind
                .workoutRouteSelection.rawValue {
            let rawRouteID =
                payload[
                    WatchTransferMetadataKey.routeID
                ] as? String
                ?? ""

            let sentAt =
                payload[
                    WatchTransferMetadataKey.sentAt
                ] as? TimeInterval

            Task { @MainActor [weak self] in
                guard let self,
                      self.shouldAcceptTransport(
                        kind: rawKind,
                        sentAt: sentAt
                      )
                else {
                    return
                }

                self.applyRouteSelection(
                    rawRouteID: rawRouteID
                )
            }

            replyHandler?([:])
            return
        }

        if let data =
            payload[
                WatchTransferMetadataKey.payload
            ] as? Data,
           let transferKind =
            WatchTransferKind(
                rawValue: rawKind
            ),
           transferKind ==
                .audioCoachConfiguration ||
           transferKind == .runningWorkout ||
           transferKind == .aiCoachConversationState ||
           transferKind == .ghostRace ||
           transferKind == .liveSurfaceConfiguration ||
           transferKind == .liveSurfaceContext ||
           transferKind == .todayWorkout ||
           transferKind == .strengthSnapshot ||
           transferKind == .petCatalog ||
           transferKind == .accountIdentity ||
           transferKind == .workoutActivityState ||
           transferKind == .spotifyPlaybackState ||
           transferKind == .homeAssistantConfiguration {
            let sentAt =
                payload[
                    WatchTransferMetadataKey.sentAt
                ] as? TimeInterval

            Task { @MainActor [weak self] in
                guard let self,
                      self.shouldAcceptTransport(
                        kind: rawKind,
                        sentAt: sentAt
                      )
                else {
                    return
                }

                if transferKind == .aiCoachConversationState,
                   !ATHLTHAIWatchCoachRequestPolicy.accepts(sentAt: sentAt) {
                    return
                }

                self.applyWorkoutConfiguration(
                    kind: rawKind,
                    data: data
                )
            }

            replyHandler?([:])
            return
        }

        if rawKind ==
            WatchTransferKind
                .workoutCommand.rawValue,
           let rawCommand =
            payload[
                WatchTransferMetadataKey.command
            ] as? String {
            let sentAt =
                payload[
                    WatchTransferMetadataKey.sentAt
                ] as? TimeInterval
            let workoutID =
                (
                    payload[
                        WatchTransferMetadataKey
                            .workoutID
                    ] as? String
                )
                .flatMap(UUID.init(uuidString:))
            let endedAt = (payload[WatchTransferMetadataKey.endedAt] as? TimeInterval)
                .map { Date(timeIntervalSince1970: $0) }

            Task { @MainActor [weak self] in
                guard let self,
                      self.shouldAcceptTransport(
                        kind: rawKind,
                        sentAt: sentAt
                      )
                else {
                    return
                }

                self.applyWorkoutCommand(
                    rawCommand: rawCommand,
                    workoutID: workoutID,
                    endedAt: endedAt
                )
            }
        }

        replyHandler?([:])
    }
}

extension WatchRouteStore:
    WCSessionDelegate {

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith
            activationState:
                WCSessionActivationState,
        error: Error?
    ) {
        let activated =
            activationState == .activated
        let errorDescription =
            error?.localizedDescription

        Task { @MainActor [weak self] in
            self?.applyActivationResult(
                activated: activated,
                errorDescription:
                    errorDescription
            )
        }

        if activated {
            // Recover the latest queued launch configuration immediately
            // after process activation; don't wait for a new live message.
            let context = session.receivedApplicationContext
            if !context.isEmpty {
                receive(context)
            }
            Task { @MainActor [weak self] in
                if WCSession.default.isCompanionAppInstalled {
                    WCSession.default.transferUserInfo(Self.connectivityAck(probeID: "watch-launch"))
                }
                self?.requestTodayWorkoutSnapshot()
                self?.requestSpotifyPlaybackState()
                WatchWorkoutManager.shared
                    .syncWorkoutActivityStateToPhone()
                // Requeue tiny completion proofs if Watch terminated after
                // saving HealthKit but before the iPhone received the result.
                WatchWorkoutManager.shared.replayRelayCompletionProofs()
                WatchWorkoutManager.shared.replayCompletedResults()
            }
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage
            message: [String: Any]
    ) {
        receive(message)
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage
            message: [String: Any],
        replyHandler:
            @escaping ([String: Any]) -> Void
    ) {
        receive(
            message,
            replyHandler: replyHandler
        )
    }

    nonisolated func session(
        _ session: WCSession,
        didFinish userInfoTransfer: WCSessionUserInfoTransfer,
        error: Error?
    ) {
        let payload = userInfoTransfer.userInfo
        guard payload[WatchTransferMetadataKey.kind] as? String == WatchTransferKind.workoutResult.rawValue,
              let data = payload[WatchTransferMetadataKey.payload] as? Data,
              let result = try? JSONDecoder().decode(WatchWorkoutResult.self, from: data)
        else { return }
        let id = result.id
        let succeeded = error == nil
        Task { @MainActor in
            WatchWorkoutManager.shared.completedResultTransferDidFinish(id: id, succeeded: succeeded)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveUserInfo
            userInfo: [String: Any] = [:]
    ) {
        receive(userInfo)
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext
            applicationContext:
                [String: Any]
    ) {
        receive(applicationContext)
    }

    nonisolated func
        sessionReachabilityDidChange(
            _ session: WCSession
        ) {
        let reachable =
            session.isReachable
        let activated =
            session.activationState
                == .activated

        Task { @MainActor [weak self] in
            self?.applyReachability(
                reachable: reachable,
                activated: activated
            )
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceive file: WCSessionFile
    ) {
        guard
            file.metadata?[
                WatchTransferMetadataKey.kind
            ] as? String
                == WatchTransferKind
                    .route.rawValue
        else {
            return
        }

        guard let data =
                try? Data(
                    contentsOf: file.fileURL
                )
        else {
            Task { @MainActor [weak self] in
                self?.connectionText =
                    ATHLTHLocalization.choose(english: "Couldn't import route", norwegian: "Kunne ikke hente ruten")
            }
            return
        }

        Task { @MainActor [weak self] in
            self?.importRouteData(data)
        }
    }
}

#if targetEnvironment(simulator)
extension WatchRouteStore {
    /// Invented content for the App Store pictures, only in the simulator.
    private func applyStoreDemo() {
        let owner = UUID(), now = Date(), calendar = Calendar.current
        let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now) ?? now
        companionAccountID = owner
        companionLinked = true
        homeDashboard = WatchHomeDashboardTransfer(
            ownerID: owner, favorites: [], favoriteRouteIDs: [], updatedAt: now,
            dailyForm: WatchDailyFormTransfer(score: 86, measuredScore: 86, state: "ready", sleepSeconds: 27_720,
                                              hrvMilliseconds: 68, restingHeartRate: 49, trainingLoadRatio: 1.06,
                                              baselineDays: 28, updatedAt: now))
        todayWorkouts = [WatchTodayWorkoutTransfer(
            planID: UUID(), workoutID: UUID(),
            title: ATHLTHLocalization.choose(english: "Intervals", norwegian: "Intervaller"),
            summary: "", kind: .running, scheduledStart: evening, durationMinutes: 40, updatedAt: now)]
    }
}
#endif
