import Combine
import CoreLocation
import Foundation
import UIKit
@preconcurrency import HealthKit

/// What an interrupted Health read means at the next launch. iOS often ends an
/// app that is in the background, so one interruption is not a crash loop.
enum ATHLTHHealthLaunchPolicy {
    /// Interrupted reads in a row, counted at launch.
    static func interruptions(previous: Int, wasInterrupted: Bool) -> Int {
        wasInterrupted ? max(previous, 0) + 1 : max(previous, 0)
    }

    /// Only repeated interruptions keep Health reading off for a whole launch.
    static func pausesWholeLaunch(interruptions: Int, wasInterrupted: Bool) -> Bool {
        wasInterrupted && interruptions >= 2
    }
}

/// Prevent an older, still-running all-history query from repopulating a
/// cache invalidated by a newly received HealthKit workout or memory pressure.
/// HealthKitManager owns this value on the main actor.
struct ATHLTHHealthHistoryCacheEpoch {
    private(set) var value: UInt64 = 0

    mutating func invalidate() {
        value &+= 1
    }

    func acceptsResult(startedAt: UInt64) -> Bool {
        startedAt == value
    }
}

private final class HealthRouteQueryAccumulator:
    @unchecked Sendable {

    private let lock = NSLock()
    private var locations: [CLLocation] = []
    private var completed = false

    func consume(
        batch: [CLLocation]?,
        done: Bool,
        error: Error?
    ) -> Result<[CLLocation], Error>? {
        lock.lock()
        defer { lock.unlock() }

        guard !completed else {
            return nil
        }

        if let error {
            completed = true
            return .failure(error)
        }

        locations.append(
            contentsOf: batch ?? []
        )

        guard done else {
            return nil
        }

        completed = true
        return .success(locations)
    }
}


 // MARK: - Shared HealthKit sleep-session grouping
 //
 // Sleep may have a long, explicitly recorded awake interval in the middle of
 // one night. Splitting all gaps above two hours drops genuine asleep stages
 // from both the latest value and the historical trend.
 enum SleepSessionGrouping {
     static func sessions(from samples: [HKCategorySample]) -> [[HKCategorySample]] {
         let asleep = samples.filter { sample in
             guard sample.endDate > sample.startDate,
                   let value = HKCategoryValueSleepAnalysis(rawValue: sample.value)
             else { return false }
             switch value {
             case .asleepCore, .asleepDeep, .asleepREM, .asleepUnspecified:
                 return true
             default:
                 return false
             }
         }
         .sorted { $0.startDate < $1.startDate }

         let sleepWindowEvidence = samples.filter { sample in
             guard sample.endDate > sample.startDate,
                   let value = HKCategoryValueSleepAnalysis(rawValue: sample.value)
             else { return false }
             switch value {
             case .awake, .inBed:
                 return true
             default:
                 return false
             }
         }

         var sessions: [[HKCategorySample]] = []
         for sample in asleep {
             guard let current = sessions.indices.last else {
                 sessions.append([sample])
                 continue
             }
             guard let latestSample = sessions[current].max(by: {
                 $0.endDate < $1.endDate
             }) else {
                 sessions.append([sample])
                 continue
             }

             let gapStart = latestSample.endDate
             let gap = sample.startDate.timeIntervalSince(gapStart)
             if gap <= 2 * 3_600 ||
                 (gap <= 4 * 3_600 &&
                  hasRecordedSleepWindow(
                      from: gapStart,
                      to: sample.startDate,
                      sources: Set([
                          latestSample.sourceRevision.source.bundleIdentifier,
                          sample.sourceRevision.source.bundleIdentifier
                      ]),
                      evidence: sleepWindowEvidence
                  )) {
                 sessions[current].append(sample)
             } else {
                 sessions.append([sample])
             }
         }
         return sessions
     }

     private static func hasRecordedSleepWindow(
         from start: Date,
         to end: Date,
         sources: Set<String>,
         evidence: [HKCategorySample]
     ) -> Bool {
         let gap = end.timeIntervalSince(start)
         guard gap > 0 else { return false }

         // Use explicit awake/in-bed coverage belonging to the adjoining
         // sleep sources. Merely being on the same calendar day is not proof
         // that two otherwise separate naps are one sleep session.
         let intervals = evidence.compactMap { sample -> (Date, Date)? in
             guard sources.contains(sample.sourceRevision.source.bundleIdentifier),
                   sample.startDate < end,
                   sample.endDate > start
             else { return nil }
             return (max(start, sample.startDate), min(end, sample.endDate))
         }
         .sorted { $0.0 < $1.0 }

         guard let first = intervals.first else { return false }
         var currentStart = first.0
         var currentEnd = first.1
         var covered: TimeInterval = 0

         for (segmentStart, segmentEnd) in intervals.dropFirst() {
             if segmentStart <= currentEnd {
                 currentEnd = max(currentEnd, segmentEnd)
             } else {
                 covered += currentEnd.timeIntervalSince(currentStart)
                 currentStart = segmentStart
                 currentEnd = segmentEnd
             }
         }
         covered += currentEnd.timeIntervalSince(currentStart)
         return covered >= gap * 0.75
     }
 }

/// Single-process admission guard for an async HealthKit write. A second
/// completion callback cannot create a duplicate workout while the first
/// builder is active. The sync identifier also remains stable across launches.
struct ATHLTHManualStrengthWorkoutWriteGate {
    private var pending: Set<UUID> = []

    mutating func reserve(_ workoutID: UUID) -> Bool {
        pending.insert(workoutID).inserted
    }

    mutating func release(_ workoutID: UUID) {
        pending.remove(workoutID)
    }
}

/// Registration acceptance is not proof that iOS has delivered an event.
enum ATHLTHBackgroundDeliveryStatus: Equatable {
    case notChecked, registering, active, partial, unavailable, disabled, deferred

    static func registrationResult(accepted: Int, total: Int) -> Self {
        guard total > 0, accepted > 0 else { return .unavailable }
        return accepted >= total ? .active : .partial
    }

    var title: String {
        switch self {
        case .notChecked: ATHLTHLocalization.choose(english: "Not checked", norwegian: "Ikke kontrollert")
        case .registering: ATHLTHLocalization.choose(english: "Registering", norwegian: "Registrerer")
        case .active: ATHLTHLocalization.choose(english: "Active", norwegian: "Aktiv")
        case .partial: ATHLTHLocalization.choose(english: "Partially active", norwegian: "Delvis aktiv")
        case .unavailable: ATHLTHLocalization.choose(english: "Unavailable", norwegian: "Utilgjengelig")
        case .disabled: ATHLTHLocalization.choose(english: "Disabled", norwegian: "Deaktivert")
        case .deferred: ATHLTHLocalization.choose(english: "Deferred", norwegian: "Utsatt")
        }
    }
}

@MainActor
final class HealthKitManager: ObservableObject {
    static let shared = HealthKitManager()

    private(set) var workoutListRevision: UInt64 = 0
    @Published private(set) var workouts: [WorkoutSummary] = [] {
        didSet { workoutListRevision &+= 1 }
    }
    @Published private(set) var pendingWorkoutImports: [PendingWorkoutImport] = []
    @Published private(set) var sleep: SleepSummary = .empty
    @Published private(set) var heart: HeartSummary = .empty
    @Published private(set) var training: TrainingHealthSummary = .empty
    @Published private(set) var recovery: RecoveryReadinessSummary = .buildingBaseline
    @Published private(set) var personalDetails: HealthProfileBasics = .empty
    @Published private(set) var isRefreshing = false
    @Published var authorizationError: String?
    @Published private(set) var backgroundDeliveryTestResult: String?
    @Published private(set) var routeCapabilityTestResult: String?
    @Published private(set) var lastSuccessfulRefreshAt: Date?
    @Published private(set) var backgroundSyncError: String?
    @Published private(set) var backgroundDeliveryRegistrationStatus: ATHLTHBackgroundDeliveryStatus = .notChecked
    @Published private(set) var lastSuccessfulBackgroundRefreshAt: Date?
    private var backgroundRegistrationGeneration = 0
    private var backgroundRegistrationInProgress = false
    private var backgroundRefreshReceivedWhileBackgrounded = false
    @Published private(set) var automaticRefreshSuspended = false
    @Published private(set) var deferFullRefreshUntilNextLaunch = false
    @Published private(set) var authorizationReviewNeeded = false
    @Published private(set) var authorizationStatusChecked = false
    @Published private(set) var hasCompletedHealthReadThisLaunch = false
    @Published private(set) var workoutImportError: String?

    // A permission request marker describes setup, not proof of read access.
    // Empty, cold-start or locked-device snapshots cannot disconnect Health.
    static func isConfiguredConnection(enabled: Bool, available: Bool, requested: Bool) -> Bool {
        enabled && available && requested
    }

    // True for the one-time safe-launch migration and after a single
    // interrupted read. If the process died during a Health refresh several
    // launches in a row, keep the stricter next-launch recovery behavior to
    // avoid recreating a crash loop.
    private var canResumeDeferredHealthWorkThisLaunch = false
    private var pausedAfterRepeatedInterruptions = false

    /// Home explains the empty cards and offers to read Health again.
    var isHealthReadingPaused: Bool {
        pausedAfterRepeatedInterruptions && deferFullRefreshUntilNextLaunch
    }

    /// Reading waits while Apple Watch records, so that it never disturbs the workout.
    var isWaitingForWatchWorkout: Bool {
        ATHLTHWatchWorkoutRuntime.isMirroredWorkoutActive
    }

    var hasTrainingHealthData: Bool {
        !workouts.isEmpty ||
        !pendingWorkoutImports.isEmpty ||
        sleep.totalAsleep > 0 ||
        heart.latestHeartRate != nil ||
        heart.restingHeartRate != nil ||
        heart.hrvMilliseconds != nil ||
        training.stepsToday != nil ||
        training.activeEnergyKilocaloriesToday != nil ||
        training.exerciseMinutesToday != nil ||
        training.distanceWalkingRunningMetersToday != nil ||
        training.basalEnergyKilocaloriesToday != nil ||
        training.distanceCyclingMetersToday != nil ||
        training.distanceSwimmingMetersToday != nil ||
        training.flightsClimbedToday != nil ||
        training.vo2Max != nil ||
        training.walkingHeartRateAverage != nil ||
        training.oxygenSaturationPercent != nil ||
        training.respiratoryRate != nil
    }

    var hasReadableHealthData: Bool {
        hasTrainingHealthData || personalDetails.hasAnyValue
    }

    /// Called after a HealthKit background observer has refreshed ATHLTH's
    /// in-memory health snapshot, before the HealthKit completion handler is
    /// released. This lets integrations finish a small background network
    /// update while iOS still grants execution time.
    var backgroundRefreshDidComplete:
        (@MainActor @Sendable () async -> Void)?

        private let healthStore = HKHealthStore()
    private var workoutObjects: [UUID: HKWorkout] = [:]
    private var manualStrengthWrites = ATHLTHManualStrengthWorkoutWriteGate()
    private var strengthSensorCapture: AnyObject?
    private var strengthSensorOwner: UUID?

    @available(iOS 26.0, *)
    private var nativeStrengthCapture: ATHLTHPhoneLiveSensorCapture? {
        strengthSensorCapture as? ATHLTHPhoneLiveSensorCapture
    }

    func startStrengthSensorCapture(workoutID: UUID, startedAt: Date, ownerID: UUID) {
        guard #available(iOS 26.0, *), ATHLTHDeviceRole.isIPhone,
              integrationEnabled, healthDataAvailable, canWriteWorkouts,
              UserDefaults.standard.bool(forKey: "athlth.airpods.liveSensorPilot") else { return }
        // A previously stopped builder is still owned by its exporter.
        // Do not replace it or attribute it to a new strength workout.
        guard nativeStrengthCapture == nil else { return }
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        let capture = ATHLTHPhoneLiveSensorCapture(workoutID: workoutID, startedAt: startedAt)
        strengthSensorOwner = ownerID
        strengthSensorCapture = capture
        capture.start(store: healthStore, configuration: configuration)
    }

    func setStrengthSensorPaused(workoutID: UUID, ownerID: UUID, paused: Bool) {
        guard #available(iOS 26.0, *), strengthSensorOwner == ownerID,
              let capture = nativeStrengthCapture, capture.workoutID == workoutID else { return }
        capture.setPaused(paused)
    }

    func strengthSensorHeartRate(workoutID: UUID, ownerID: UUID, at now: Date = Date()) -> Double? {
        guard #available(iOS 26.0, *), integrationEnabled, strengthSensorOwner == ownerID,
              let capture = nativeStrengthCapture, capture.workoutID == workoutID else { return nil }
        return capture.freshHeartRate(at: now)
    }

    func strengthSensorSummary(workoutID: UUID, ownerID: UUID) -> (activeCalories: Double?, averageHeartRate: Double?, maxHeartRate: Double?) {
        guard #available(iOS 26.0, *), integrationEnabled, strengthSensorOwner == ownerID,
              let capture = nativeStrengthCapture, capture.workoutID == workoutID else { return (nil, nil, nil) }
        return capture.summary()
    }

    func stopStrengthSensorCapture(workoutID: UUID, ownerID: UUID, at end: Date) {
        guard #available(iOS 26.0, *), strengthSensorOwner == ownerID,
              let capture = nativeStrengthCapture, capture.workoutID == workoutID else { return }
        capture.requestStop(at: end)
    }

    func discardStrengthSensorCapture(ownerID: UUID, workoutID: UUID? = nil) {
        guard #available(iOS 26.0, *), strengthSensorOwner == ownerID,
              let capture = nativeStrengthCapture,
              workoutID == nil || capture.workoutID == workoutID else { return }
        capture.discard()
        strengthSensorCapture = nil
        strengthSensorOwner = nil
    }
    private var workoutObjectCacheOrder: [UUID] = []
    private static let workoutObjectCacheLimit = 128

    private var observerQueries: [HKObserverQuery] = []
    private var backgroundRefreshTask: Task<Void, Never>?
    private var backgroundRefreshNeedsFull = false
    private var backgroundRefreshPending = false
    private var healthReadRetryNeeded = false
    private var backgroundMarkerObserver: (any NSObjectProtocol)?

    var hasPendingHealthRead: Bool {
        healthReadRetryNeeded || backgroundRefreshPending || workoutImportError != nil
    }
    private var allWorkoutsCache: (workouts: [HKWorkout], generatedAt: Date)?
    private var allWorkoutsCacheEpoch = ATHLTHHealthHistoryCacheEpoch()
    // Coalesce profile, trophy and performance consumers sharing an expired
    // all-time HealthKit snapshot. They should never issue parallel unlimited
    // HKSampleQuery requests for the same history.
    private var allWorkoutsFetchTask: Task<[HKWorkout], Error>?
    private var workoutPeakCache:
        (records: [ATHLTHWorkoutHeartRatePeak], generatedAt: Date)?
    // Background auto-updates scan only a few uncached sample histories.
    // Keep this cache separate from exhaustive user-initiated HRmax searches.
    private var workoutPeakLightCache:
        (records: [ATHLTHWorkoutHeartRatePeak], generatedAt: Date)?
    private var workoutPeakLightScanInProgress = false
    // Home's light recent-workout refresh must not launch simultaneous
    // HealthKit queries or repeat a full health assessment on every render.
    private var lastHomeWorkoutRefreshAt: Date?
    private var homeWorkoutRefreshInProgress = false
    private var workoutRouteCache:
        [UUID: (route: [CLLocation], generatedAt: Date)] = [:]
    private var workoutRouteCacheOrder: [UUID] = []
    private static let workoutRouteCacheLimit = 8

    private var profilePerformanceCache: (stats: ProfilePerformanceStats, generatedAt: Date)?
    private var runningRoutePerformanceCache:
        [UUID: RunningRoutePerformanceEntry] = [:]
    private var runningRoutePerformanceCacheLoaded = false
    private let runningRoutePerformanceDiskKey =
        "athlth.health.runningRoutePerformance.v1"
    private var recoveryTrendCache:
        [Int: (snapshot: RecoveryTrendSnapshot, generatedAt: Date)] = [:]
    private var personalRecordsCache: (records: [HealthPersonalRecord], generatedAt: Date)?
    private var trophySnapshotCache: (snapshot: TrophyHealthSnapshot, generatedAt: Date)?
    private var trophyCacheLatestWorkoutID: UUID?
    private var trophyCacheLatestWorkoutEnd: Date?
    private var trophyCacheLatestSleepDuration: TimeInterval?
    private let trophySnapshotDiskKey = "athlth.health.trophySnapshotCache.v2"
    /// Pausing Apple Health inside ATHLTH does not revoke the iOS
    /// permission. Background and user-facing imports honor this opt-out.
    private var integrationEnabled: Bool {
        UserDefaults.standard.object(
            forKey: "settings.appleHealthIntegrationEnabled"
        ) as? Bool ?? true
    }

    private let legacyAuthorizationFlagKey = "athlth.healthAuthorizationRequested"
    private let authorizationVersionKey = "athlth.healthAuthorizationVersion"
    // Tracks the newest permission set ATHLTH has explicitly requested.
    // Never use this value alone as the connection state: an app update or
    // a newly added Health type must not disconnect an existing Health setup.
    private let currentAuthorizationVersion = 4

    static func hasPersistedAuthorizationMarker(
        legacyRequested: Bool,
        authorizationVersion: Int
    ) -> Bool {
        legacyRequested || authorizationVersion > 0
    }

    private let refreshInProgressKey = "athlth.healthRefreshInProgress"
    private let refreshInterruptionsKey = "athlth.healthRefreshInterruptions"
    private let safeRefreshVersionKey = "athlth.healthSafeRefreshVersion"
    private let currentSafeRefreshVersion = 2
    private let lastSuccessfulRefreshKey = "athlth.healthLastSuccessfulRefreshAt"
    private let lastSuccessfulBackgroundRefreshKey = "athlth.healthLastSuccessfulBackgroundRefreshAt"
    private let workoutImportCutoverKey = "athlth.health.workoutImport.cutover.v1"
    private let workoutImportAnchorKey = "athlth.health.workoutImport.anchor.v1"
    private let workoutImportPendingIDsKey = "athlth.health.workoutImport.pendingIDs.v1"
    private let workoutImportImportedIDsKey = "athlth.health.workoutImport.importedIDs.v1"
    private let workoutImportIgnoredIDsKey = "athlth.health.workoutImport.ignoredIDs.v1"
    private var workoutImportCutoverDate = Date()
    private var workoutImportAnchor: HKQueryAnchor?
    private var workoutImportRefreshInProgress = false
    private var workoutImportRefreshPending = false
    private var pendingExternalWorkoutIDs: Set<UUID> = []
    private var importedExternalWorkoutIDs: Set<UUID> = []
    private var ignoredExternalWorkoutIDs: Set<UUID> = []

    init() {
        let defaults = UserDefaults.standard

        if let storedCutover = defaults.object(
            forKey: workoutImportCutoverKey
        ) as? Date {
            workoutImportCutoverDate = storedCutover
        } else {
            // Grandfather existing Health history while still catching a
            // workout that may have triggered the first post-update launch.
            let cutover = Date().addingTimeInterval(-15 * 60)
            workoutImportCutoverDate = cutover
            defaults.set(cutover, forKey: workoutImportCutoverKey)
        }

        pendingExternalWorkoutIDs = Self.loadWorkoutImportUUIDSet(
            key: workoutImportPendingIDsKey,
            defaults: defaults
        )
        importedExternalWorkoutIDs = Self.loadWorkoutImportUUIDSet(
            key: workoutImportImportedIDsKey,
            defaults: defaults
        )
        ignoredExternalWorkoutIDs = Self.loadWorkoutImportUUIDSet(
            key: workoutImportIgnoredIDsKey,
            defaults: defaults
        )

        if let anchorData = defaults.data(forKey: workoutImportAnchorKey) {
            workoutImportAnchor = try? NSKeyedUnarchiver.unarchivedObject(
                ofClass: HKQueryAnchor.self,
                from: anchorData
            )
        }

        if let data = defaults.data(forKey: trophySnapshotDiskKey),
           let cached = try? JSONDecoder().decode(
               TrophySnapshotDiskCache.self,
               from: data
           ),
           Date().timeIntervalSince(cached.generatedAt) < 900 {
            trophySnapshotCache = (
                cached.snapshot,
                cached.generatedAt
            )
            trophyCacheLatestWorkoutID =
                cached.latestWorkoutID
            trophyCacheLatestWorkoutEnd =
                cached.latestWorkoutEnd
            trophyCacheLatestSleepDuration =
                cached.latestSleepDuration
        }

        lastSuccessfulRefreshAt = defaults.object(
            forKey: lastSuccessfulRefreshKey
        ) as? Date
        lastSuccessfulBackgroundRefreshAt = defaults.object(
            forKey: lastSuccessfulBackgroundRefreshKey
        ) as? Date

        let interruptedRefresh = defaults.bool(forKey: refreshInProgressKey)
        let hasExistingHealthAuthorization =
            Self.hasPersistedAuthorizationMarker(
                legacyRequested:
                    defaults.bool(forKey: legacyAuthorizationFlagKey),
                authorizationVersion:
                    defaults.integer(forKey: authorizationVersionKey)
            )
        let needsSafeLaunchMigration =
            hasExistingHealthAuthorization &&
            defaults.integer(forKey: safeRefreshVersionKey) <
            currentSafeRefreshVersion

        let shouldUseSafeLaunch =
            interruptedRefresh || needsSafeLaunchMigration

        automaticRefreshSuspended = shouldUseSafeLaunch
        deferFullRefreshUntilNextLaunch = shouldUseSafeLaunch
        let interruptions = ATHLTHHealthLaunchPolicy.interruptions(
            previous: defaults.integer(forKey: refreshInterruptionsKey),
            wasInterrupted: interruptedRefresh
        )
        pausedAfterRepeatedInterruptions = ATHLTHHealthLaunchPolicy.pausesWholeLaunch(
            interruptions: interruptions, wasInterrupted: interruptedRefresh
        )
        canResumeDeferredHealthWorkThisLaunch =
            shouldUseSafeLaunch && !pausedAfterRepeatedInterruptions
        defaults.set(interruptions, forKey: refreshInterruptionsKey)

        // A process termination during a Health refresh must never create an
        // endless crash loop. The next launch starts with automatic Health
        // work suspended and lets the product UI become usable first.
        defaults.set(false, forKey: refreshInProgressKey)
        // iOS may end a suspended app at any time. That is not a crash, so a
        // read that is still running in the background leaves no mark.
        backgroundMarkerObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { _ in
            UserDefaults.standard.set(false, forKey: "athlth.healthRefreshInProgress")
        }
        defaults.set(
            currentSafeRefreshVersion,
            forKey: safeRefreshVersionKey
        )
        #if targetEnvironment(simulator)
        if ATHLTHStoreDemo.isActive { applyStoreDemo() }
        #endif
    }

    var hasRequestedAuthorization: Bool {
        #if targetEnvironment(simulator)
        if ATHLTHStoreDemo.isActive { return true }
        #endif
        let defaults = UserDefaults.standard
        return Self.hasPersistedAuthorizationMarker(
            legacyRequested:
                defaults.bool(forKey: legacyAuthorizationFlagKey),
            authorizationVersion:
                defaults.integer(forKey: authorizationVersionKey)
        )
    }

    var pendingWorkoutImportCount: Int {
        pendingExternalWorkoutIDs.count
    }

    @discardableResult
    func refreshWorkoutImportInbox() async -> Bool {
        // Observer, foreground and manual refreshes may overlap. Keep one
        // reader/anchor writer in flight so an older delta cannot commit
        // after a newer import or resurface a completed inbox item.
        if workoutImportRefreshInProgress {
            workoutImportRefreshPending = true
            return false
        }
        guard integrationEnabled,
              healthDataAvailable,
              hasRequestedAuthorization,
              UIApplication.shared.isProtectedDataAvailable,
              !shouldDeferAutomaticHealthWork
        else {
            return false
        }

        workoutImportRefreshInProgress = true
        defer {
            workoutImportRefreshInProgress = false
            if workoutImportRefreshPending {
                workoutImportRefreshPending = false
                Task { @MainActor [weak self] in
                    _ = await self?.refreshWorkoutImportInbox()
                }
            }
        }
        var acceptedWorkoutChanged = false

        do {
            if pendingWorkoutImports.isEmpty,
               !pendingExternalWorkoutIDs.isEmpty {
                await rehydratePendingWorkoutImports()
            }

            let changes = try await fetchWorkoutImportChanges()
            guard integrationEnabled, !Task.isCancelled,
                  UIApplication.shared.isProtectedDataAvailable else { return false }
            workoutImportError = nil

            // Do not advance the persisted HealthKit anchor until the
            // fetched additions/deletions have been reconciled and saved.
            // A termination during reconciliation must replay the delta
            // rather than silently lose unprocessed workouts.
            let deletedIDs = Set(changes.deleted.map(\.uuid))
            if !deletedIDs.isEmpty {
                if workouts.contains(where: { deletedIDs.contains($0.id) }) {
                    acceptedWorkoutChanged = true
                }

                pendingExternalWorkoutIDs.subtract(deletedIDs)
                importedExternalWorkoutIDs.subtract(deletedIDs)
                ignoredExternalWorkoutIDs.subtract(deletedIDs)
                pendingWorkoutImports.removeAll {
                    deletedIDs.contains($0.id)
                }
                workouts.removeAll {
                    deletedIDs.contains($0.id)
                }

                for id in deletedIDs {
                    removeCachedWorkoutObject(
                        id
                    )
                }
            }

            let mode = externalWorkoutImportMode

            for workout in changes.workouts {
                cacheWorkoutObject(
                    workout
                )

                if isATHLTHWorkout(workout) {
                    if !workouts.contains(where: { $0.id == workout.uuid }) {
                        acceptedWorkoutChanged = true
                    }
                    continue
                }

                if workout.endDate < workoutImportCutoverDate {
                    continue
                }

                if importedExternalWorkoutIDs.contains(workout.uuid) ||
                    ignoredExternalWorkoutIDs.contains(workout.uuid) {
                    continue
                }

                switch mode {
                case .ask:
                    pendingExternalWorkoutIDs.insert(workout.uuid)

                    if !pendingWorkoutImports.contains(
                        where: { $0.id == workout.uuid }
                    ) {
                        pendingWorkoutImports.append(
                            makePendingWorkoutImport(workout)
                        )
                    }

                case .automatic:
                    importedExternalWorkoutIDs.insert(workout.uuid)
                    pendingExternalWorkoutIDs.remove(workout.uuid)
                    pendingWorkoutImports.removeAll {
                        $0.id == workout.uuid
                    }
                    acceptedWorkoutChanged = true

                case .never:
                    ignoredExternalWorkoutIDs.insert(workout.uuid)
                    pendingExternalWorkoutIDs.remove(workout.uuid)
                    pendingWorkoutImports.removeAll {
                        $0.id == workout.uuid
                    }
                }
            }

            pendingWorkoutImports.sort {
                $0.summary.endDate > $1.summary.endDate
            }
            persistWorkoutImportState()
            if let newAnchor = changes.anchor {
                workoutImportAnchor = newAnchor
                persistWorkoutImportAnchor(newAnchor)
            }

            if acceptedWorkoutChanged {
                invalidateWorkoutDerivedCaches()
            }

            return acceptedWorkoutChanged
        } catch {
            // Import discovery is deliberately non-blocking. A failed
            // incremental read must never make the rest of ATHLTH unusable;
            // the next foreground/background Health refresh retries it.
            if !Self.isTemporarilyUnavailableHealthRead(error), integrationEnabled {
                workoutImportError = error.localizedDescription
            }
            return false
        }
    }

    func importPendingWorkout(_ id: UUID) {
        importPendingWorkouts([id])
    }

    func importPendingWorkouts(_ ids: Set<UUID>) {
        let resolved = ids.intersection(pendingExternalWorkoutIDs)
        guard !resolved.isEmpty else { return }

        let importedSummaries = pendingWorkoutImports
            .filter { resolved.contains($0.id) }
            .map(\.summary)

        pendingExternalWorkoutIDs.subtract(resolved)
        ignoredExternalWorkoutIDs.subtract(resolved)
        importedExternalWorkoutIDs.formUnion(resolved)
        pendingWorkoutImports.removeAll {
            resolved.contains($0.id)
        }

        for summary in importedSummaries
        where !workouts.contains(where: { $0.id == summary.id }) {
            workouts.append(summary)
        }

        workouts.sort { $0.startDate > $1.startDate }
        persistWorkoutImportState()
        invalidateWorkoutDerivedCaches()
    }

    func importAllPendingWorkouts() {
        importPendingWorkouts(pendingExternalWorkoutIDs)
    }

    func ignorePendingWorkout(_ id: UUID) {
        ignorePendingWorkouts([id])
    }

    func ignorePendingWorkouts(_ ids: Set<UUID>) {
        let resolved = ids.intersection(pendingExternalWorkoutIDs)
        guard !resolved.isEmpty else { return }

        pendingExternalWorkoutIDs.subtract(resolved)
        importedExternalWorkoutIDs.subtract(resolved)
        ignoredExternalWorkoutIDs.formUnion(resolved)
        pendingWorkoutImports.removeAll {
            resolved.contains($0.id)
        }
        workouts.removeAll {
            resolved.contains($0.id)
        }

        persistWorkoutImportState()
        invalidateWorkoutDerivedCaches()
    }

    func ignoreAllPendingWorkouts() {
        ignorePendingWorkouts(pendingExternalWorkoutIDs)
    }

    func applyExternalWorkoutImportMode(
        _ mode: ExternalWorkoutImportMode
    ) async {
        switch mode {
        case .ask:
            break
        case .automatic:
            importAllPendingWorkouts()
        case .never:
            ignoreAllPendingWorkouts()
        }

        _ = await refreshWorkoutImportInbox()
    }

    func prepareBackgroundObserversAtLaunch() {
        let defaults = UserDefaults.standard
        let backgroundSyncEnabled =
            defaults.object(forKey: "settings.backgroundHealthSyncEnabled") as? Bool ?? true

        guard healthDataAvailable,
              hasRequestedAuthorization,
              integrationEnabled,
              backgroundSyncEnabled
        else {
            return
        }

        // HealthKit may relaunch the app in the background. Observer queries
        // need to exist as early as possible in the launch lifecycle so the
        // pending delivery has a listener ready.
        startBackgroundObservers()
    }

    var healthDataAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    private var trainingQuantityIdentifiers: [HKQuantityTypeIdentifier] {
        [
            .heartRate,
            .restingHeartRate,
            .walkingHeartRateAverage,
            .heartRateVariabilitySDNN,
            .activeEnergyBurned,
            .basalEnergyBurned,
            .distanceWalkingRunning,
            .distanceCycling,
            .distanceSwimming,
            .stepCount,
            .flightsClimbed,
            .appleExerciseTime,
            .appleStandTime,
            .vo2Max,
            .oxygenSaturation,
            .respiratoryRate,
            .walkingSpeed,
            .walkingStepLength,
            .runningSpeed,
            .runningPower,
            .runningStrideLength,
            .runningVerticalOscillation,
            .runningGroundContactTime,
            .cyclingSpeed,
            .cyclingPower,
            .swimmingStrokeCount,
            .height,
            .bodyMass,
            // Optional Insights-only samples: no synthetic scores or targets.
            .bodyMassIndex,
            .bodyFatPercentage,
            .appleSleepingWristTemperature,
            .heartRateRecoveryOneMinute
        ]
    }

    private var shareTypes: Set<HKSampleType> {
        var types: Set<HKSampleType> = [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute()
        ]

        if let distance =
                HKObjectType.quantityType(
                    forIdentifier:
                        .distanceWalkingRunning
                ) {
            types.insert(distance)
        }

        return types
    }

    var canWriteWorkouts: Bool {
        healthStore.authorizationStatus(
            for: HKObjectType.workoutType()
        ) == .sharingAuthorized
    }

    private var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute(),
            HKObjectType.activitySummaryType()
        ]

        for identifier in trainingQuantityIdentifiers {
            if let type = HKObjectType.quantityType(forIdentifier: identifier) {
                types.insert(type)
            }
        }

        // Health Insights may show more measurements than the workout engine.
        // Request read-only access; values are fetched on demand, not imported.
        for metric in ATHLTHInsightHealthMetric.allCases {
            guard let identifier = metric.query?.identifier,
                  let type = HKObjectType.quantityType(forIdentifier: identifier)
            else { continue }
            types.insert(type)
        }

        if let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            types.insert(sleep)
        }

        let characteristicIdentifiers: [HKCharacteristicTypeIdentifier] = [
            .dateOfBirth,
            .biologicalSex
        ]

        for identifier in characteristicIdentifiers {
            if let type = HKObjectType.characteristicType(forIdentifier: identifier) {
                types.insert(type)
            }
        }

        return types
    }

    // Startup and foreground recovery can reach HealthKit on the same turn.
    // Share only the in-flight status check, never a cached permission answer.
    private var authorizationCheck: Task<Bool, Never>?

    @discardableResult
    func restoreAuthorizationStateFromSystem() async -> Bool {
        if let authorizationCheck { return await authorizationCheck.value }
        let check = Task { @MainActor in
            defer { self.authorizationCheck = nil }
            return await self.readAuthorizationStateFromSystem()
        }
        authorizationCheck = check
        return await check.value
    }

    // A previous write decision is evidence that setup was presented, not
    // that any particular read permission was granted. Newly introduced
    // read types can make the full permission set return shouldRequest.
    nonisolated static func mayRestoreAuthorizationMarker(
        existingMarker: Bool, requestUnnecessary: Bool, priorWorkoutWriteDecision: Bool
    ) -> Bool {
        existingMarker || requestUnnecessary || priorWorkoutWriteDecision
    }

    private func restoreLocalAuthorizationMarker(fullSetReviewed: Bool) {
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: legacyAuthorizationFlagKey)
        if fullSetReviewed {
            defaults.set(currentAuthorizationVersion, forKey: authorizationVersionKey)
        }
        // Do not clear the interrupted-refresh safety latch.
        objectWillChange.send()
    }

    private func readAuthorizationStateFromSystem() async -> Bool {
        guard integrationEnabled, healthDataAvailable,
              UIApplication.shared.isProtectedDataAvailable else { return false }

        let priorWriteDecision = healthStore.authorizationStatus(for: HKObjectType.workoutType()) != .notDetermined
        do {
            let status = try await healthStore.statusForAuthorizationRequest(toShare: shareTypes, read: readTypes)
            guard integrationEnabled else { return false }
            let existing = hasRequestedAuthorization
            switch status {
            case .unnecessary:
                if !existing { restoreLocalAuthorizationMarker(fullSetReviewed: true) }
                authorizationReviewNeeded = false
                authorizationStatusChecked = true
                return true
            case .shouldRequest:
                let recoverable = Self.mayRestoreAuthorizationMarker(existingMarker: existing,
                    requestUnnecessary: false, priorWorkoutWriteDecision: priorWriteDecision)
                if recoverable && !existing { restoreLocalAuthorizationMarker(fullSetReviewed: false) }
                authorizationReviewNeeded = recoverable
                authorizationStatusChecked = true
                return recoverable
            case .unknown:
                return existing
            @unknown default:
                return existing
            }
        } catch {
            // Temporary failure must not disconnect or mark a fresh install
            // as definitively unauthorized. The next foreground can retry.
            return hasRequestedAuthorization
        }
    }

    func requestAuthorization() async {
        authorizationError = nil

        guard healthDataAvailable else {
            authorizationError = ATHLTHLocalization.choose(
                english: "Apple Health data isn't available on this device.",
                norwegian: "Apple Health er ikke tilgjengelig på denne enheten."
            )
            return
        }

        do {
            try await healthStore.requestAuthorization(
                toShare: shareTypes,
                read: readTypes
            )
            UserDefaults.standard.set(true, forKey: legacyAuthorizationFlagKey)
            UserDefaults.standard.set(currentAuthorizationVersion, forKey: authorizationVersionKey)
            UserDefaults.standard.set(
                currentSafeRefreshVersion,
                forKey: safeRefreshVersionKey
            )
            authorizationReviewNeeded = false
            authorizationStatusChecked = true
            automaticRefreshSuspended = false
            deferFullRefreshUntilNextLaunch = true
            objectWillChange.send()

            // Keep the permission-sheet callback lightweight. A full Health
            // import is intentionally not started while iOS is dismissing
            // the authorization sheet.
            await refreshPersonalDetails()
        } catch {
            authorizationError = error.localizedDescription
        }
    }

    private var backgroundSyncPreferenceEnabled: Bool {
        UserDefaults.standard.object(forKey: "settings.backgroundHealthSyncEnabled") as? Bool ?? true
    }

    var backgroundDeliveryStatus: ATHLTHBackgroundDeliveryStatus {
        guard integrationEnabled, backgroundSyncPreferenceEnabled else { return .disabled }
        guard healthDataAvailable else { return .unavailable }
        guard hasRequestedAuthorization else { return .notChecked }
        if shouldDeferAutomaticHealthWork { return .deferred }
        return backgroundDeliveryRegistrationStatus
    }

    private func recordSuccessfulBackgroundRefresh() {
        guard integrationEnabled, backgroundSyncPreferenceEnabled, !Task.isCancelled else { return }
        let now = Date()
        lastSuccessfulBackgroundRefreshAt = now
        UserDefaults.standard.set(now, forKey: lastSuccessfulBackgroundRefreshKey)
    }

    func configureBackgroundSync(allowed: Bool) async {
        // Opt-out must take effect even when normal refreshes are deferred.
        guard allowed, integrationEnabled else {
            await disableBackgroundSync()
            return
        }
        guard healthDataAvailable else {
            backgroundDeliveryRegistrationStatus = .unavailable
            return
        }
        guard hasRequestedAuthorization, !shouldDeferAutomaticHealthWork else { return }
        guard !backgroundRegistrationInProgress else { return }
        backgroundRegistrationInProgress = true
        defer { backgroundRegistrationInProgress = false }
        backgroundRegistrationGeneration += 1
        let generation = backgroundRegistrationGeneration
        backgroundDeliveryRegistrationStatus = .registering
        backgroundSyncError = nil

        startBackgroundObservers()

        var registrations: [(HKObjectType, HKUpdateFrequency)] = [
            (HKObjectType.workoutType(), .immediate)
        ]

        if let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            // Sleep updates are comparatively sparse, so immediate delivery
            // keeps Home Assistant current without creating a high-rate wake loop.
            registrations.append((sleepType, .immediate))
        }

        let quantityTypes: [(HKQuantityTypeIdentifier, HKUpdateFrequency)] = [
            // Continuous raw heart rate can be very high frequency, so keep it
            // hourly outside an active Watch workout. Recovery signals arrive
            // much less often and can safely wake ATHLTH as soon as HealthKit
            // publishes a new sample.
            (.heartRate, .hourly),
            (.restingHeartRate, .immediate),
            (.walkingHeartRateAverage, .hourly),
            (.heartRateVariabilitySDNN, .immediate),
            (.respiratoryRate, .immediate),
            (.activeEnergyBurned, .hourly),
            (.basalEnergyBurned, .hourly),
            (.distanceWalkingRunning, .hourly),
            (.distanceCycling, .hourly),
            (.distanceSwimming, .hourly),
            (.stepCount, .hourly),
            (.flightsClimbed, .hourly),
            (.appleExerciseTime, .hourly),
            (.vo2Max, .daily),
            (.bodyMass, .hourly),
            (.height, .daily)
        ]

        for (identifier, frequency) in quantityTypes {
            if let type = HKObjectType.quantityType(forIdentifier: identifier) {
                registrations.append((type, frequency))
            }
        }

        var failures: [String] = []
        var successfulRegistrations = 0

        for (type, frequency) in registrations {
            guard generation == backgroundRegistrationGeneration else { return }
            let result: (Bool, String?) = await withCheckedContinuation { continuation in
                healthStore.enableBackgroundDelivery(for: type, frequency: frequency) { success, error in
                    continuation.resume(
                        returning: (success, error?.localizedDescription)
                    )
                }
            }

            guard generation == backgroundRegistrationGeneration else {
                // A user opt-out may race an already in-flight HealthKit call.
                // Disable again after it completes so it cannot re-enable delivery.
                if backgroundDeliveryRegistrationStatus == .disabled {
                    await disableBackgroundSync()
                }
                return
            }
            if result.0 {
                successfulRegistrations += 1
            } else {
                failures.append(
                    result.1 ?? "HealthKit rejected background delivery for \(type.identifier)."
                )
            }
        }

        // A user can intentionally deny individual Health types. Treat that as
        // partial availability rather than a global sync failure. Surface an
        // issue only when HealthKit could not enable any background delivery.
        backgroundDeliveryRegistrationStatus = .registrationResult(
            accepted: successfulRegistrations, total: registrations.count
        )
        if successfulRegistrations == 0, !failures.isEmpty {
            backgroundSyncError = failures.joined(separator: "\n")
        }
    }

    func disableBackgroundSync() async {
        backgroundRegistrationGeneration += 1
        backgroundDeliveryRegistrationStatus = .disabled
        backgroundSyncError = nil
        backgroundRefreshReceivedWhileBackgrounded = false
        backgroundRefreshPending = false
        backgroundRefreshNeedsFull = false
        backgroundRefreshTask?.cancel()
        for query in observerQueries {
            healthStore.stop(query)
        }
        observerQueries.removeAll()

        _ = await withCheckedContinuation { continuation in
            healthStore.disableAllBackgroundDelivery { success, _ in
                continuation.resume(returning: success)
            }
        }
    }

    private func startBackgroundObservers() {
        guard observerQueries.isEmpty else { return }

        // Only observe core workout/recovery sources. Observing every
        // Insights-only nutrient, clinical and hearing quantity would create
        // unnecessary wakeups and refresh work.
        var observedTypes = Set<HKSampleType>()
        observedTypes.insert(HKObjectType.workoutType())
        observedTypes.insert(HKSeriesType.workoutRoute())
        for identifier in trainingQuantityIdentifiers {
            if let type = HKObjectType.quantityType(forIdentifier: identifier) {
                observedTypes.insert(type)
            }
        }
        if let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            observedTypes.insert(sleepType)
        }
        let sampleTypes = observedTypes

        for type in sampleTypes {
            let query = HKObserverQuery(sampleType: type, predicate: nil) {
                [weak self] _, completionHandler, error in

                guard error == nil else {
                    completionHandler()
                    return
                }

                let completion = ATHLTHHealthObserverCompletion(completionHandler)
                // HealthKit disables background delivery after repeated
                // missing completions. Never let a stalled refresh hold its
                // callback indefinitely, and never call it twice.
                let deadline = Task.detached(priority: .utility) {
                    do {
                        try await Task.sleep(for: .seconds(20))
                    } catch {
                        return
                    }
                    completion.call()
                }

                Task { @MainActor [weak self] in
                    defer {
                        deadline.cancel()
                        completion.call()
                    }
                    guard let self else { return }

                    guard self.integrationEnabled, self.backgroundSyncPreferenceEnabled else { return }
                    let receivedInBackground = UIApplication.shared.applicationState == .background
                    let isWorkoutEvent =
                        type.identifier ==
                        HKObjectType.workoutType().identifier

                    await self.coalescedBackgroundRefresh(
                        requireFullRefresh: isWorkoutEvent,
                        receivedInBackground: receivedInBackground
                    )
                }
            }

            observerQueries.append(query)
            healthStore.execute(query)
        }
    }

    func refreshIfStale(
        maxAge: TimeInterval = 60
    ) async {
        func isFresh() -> Bool {
            guard let lastSuccessfulRefreshAt else { return false }
            return Date().timeIntervalSince(lastSuccessfulRefreshAt) < maxAge &&
                hasCompletedHealthReadThisLaunch && hasTrainingHealthData &&
                !hasPendingHealthRead && authorizationError == nil
        }
        guard integrationEnabled, healthDataAvailable, hasRequestedAuthorization,
              !shouldDeferAutomaticHealthWork, !isFresh() else { return }
        let before = lastSuccessfulRefreshAt
        guard await waitForHealthRefreshSlot(), !Task.isCancelled else { return }
        // Another consumer may have completed a read while we waited.
        if isFresh() || (lastSuccessfulRefreshAt != before &&
            hasCompletedHealthReadThisLaunch && hasTrainingHealthData && !hasPendingHealthRead) { return }
        await performFullRefresh(recordBackgroundSync: false)
    }

    private func coalescedBackgroundRefresh(
        requireFullRefresh: Bool,
        receivedInBackground: Bool
    ) async {
        backgroundRefreshPending = true
        backgroundRefreshNeedsFull = backgroundRefreshNeedsFull || requireFullRefresh
        backgroundRefreshReceivedWhileBackgrounded =
            backgroundRefreshReceivedWhileBackgrounded || receivedInBackground

        if let existing = backgroundRefreshTask {
            await existing.value
            return
        }

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.backgroundRefreshTask = nil }
            // Drain events that arrive during an in-flight batch rather than
            // clearing their flags after the first Health query completes.
            while self.backgroundRefreshPending && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(650))
                guard !Task.isCancelled,
                      self.integrationEnabled, self.backgroundSyncPreferenceEnabled,
                      UIApplication.shared.isProtectedDataAvailable,
                      !self.shouldDeferAutomaticHealthWork else {
                    if self.integrationEnabled && self.backgroundSyncPreferenceEnabled {
                        self.healthReadRetryNeeded = true
                    }
                    break
                }
                guard await self.waitForHealthRefreshSlot() else { break }

                let full = self.backgroundRefreshNeedsFull
                let background = self.backgroundRefreshReceivedWhileBackgrounded
                self.backgroundRefreshPending = false
                self.backgroundRefreshNeedsFull = false
                self.backgroundRefreshReceivedWhileBackgrounded = false

                let previousWorkouts = self.workouts
                let previousSleep = self.sleep
                let previousHeart = self.heart
                let previousTraining = self.training
                let previousRecovery = self.recovery
                let previousPersonalDetails = self.personalDetails

                if full {
                    await self.performFullRefresh(recordBackgroundSync: background)
                } else {
                    await self.refreshHealthSignals(recordBackgroundSync: background)
                }

                if !Task.isCancelled, self.integrationEnabled,
                   self.backgroundSyncPreferenceEnabled,
                   previousWorkouts != self.workouts ||
                    previousSleep != self.sleep ||
                    previousHeart != self.heart ||
                    previousTraining != self.training ||
                    previousRecovery != self.recovery ||
                    previousPersonalDetails != self.personalDetails {
                    if let handler = self.backgroundRefreshDidComplete { await handler() }
                }
            }
        }

        backgroundRefreshTask = task
        await task.value
    }

    /// Manual and observer requests may arrive during a light/full read.
    /// Wait for the same main-actor slot, without parallel heavy queries.
    private func waitForHealthRefreshSlot() async -> Bool {
        for _ in 0..<100 {
            guard !Task.isCancelled, integrationEnabled,
                  UIApplication.shared.isProtectedDataAvailable,
                  !shouldDeferAutomaticHealthWork else {
                if integrationEnabled && hasRequestedAuthorization { healthReadRetryNeeded = true }
                return false
            }
            if !isRefreshing && !homeWorkoutRefreshInProgress && !workoutImportRefreshInProgress {
                return true
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        healthReadRetryNeeded = true
        return false
    }

    private func refreshHealthSignals(recordBackgroundSync: Bool) async {
        #if targetEnvironment(simulator)
        if ATHLTHStoreDemo.isActive { return }
        #endif
        guard integrationEnabled,
              healthDataAvailable,
              hasRequestedAuthorization,
              UIApplication.shared.isProtectedDataAvailable,
              !shouldDeferAutomaticHealthWork,
              !isRefreshing
        else {
            return
        }

        isRefreshing = true
        defer { isRefreshing = false }

        let previousSleepDuration =
            sleep.totalAsleep
        let previousHRV =
            heart.hrvMilliseconds
        let previousRestingHeartRate =
            heart.restingHeartRate
        let previousRespiratoryRate =
            training.respiratoryRate

        async let sleepTask = fetchLatestSleep()
        async let heartTask = fetchHeartSummary()
        async let trainingTask = fetchTrainingSummary()
        async let profileTask =
            fetchPersonalDetailsSnapshot()

        let fetchedSleep =
            try? await sleepTask
        let fetchedHeart =
            try? await heartTask
        let fetchedTraining =
            try? await trainingTask
        let fetchedProfile =
            await profileTask

        let refreshedRecovery:
            RecoveryReadinessSummary?
        if let fetchedSleep,
           let fetchedHeart {
            refreshedRecovery =
                try? await fetchRecoveryReadiness(
                    currentSleep:
                        fetchedSleep,
                    currentHeart:
                        fetchedHeart
                )
        } else {
            refreshedRecovery = nil
        }

        guard integrationEnabled, !Task.isCancelled,
              UIApplication.shared.isProtectedDataAvailable else { return }
        let recoveryTrendInputsChanged =
            (
                fetchedSleep.map {
                    $0.totalAsleep !=
                        previousSleepDuration
                } ?? false
            ) ||
            (
                fetchedHeart.map {
                    $0.hrvMilliseconds !=
                        previousHRV ||
                    $0.restingHeartRate !=
                        previousRestingHeartRate
                } ?? false
            ) ||
            (
                fetchedTraining.map {
                    $0.respiratoryRate !=
                        previousRespiratoryRate
                } ?? false
            )

        if recoveryTrendInputsChanged {
            recoveryTrendCache.removeAll()
        }

        if let fetchedSleep {
            if fetchedSleep.totalAsleep !=
                previousSleepDuration {
                invalidateTrophySnapshotCache()
            }
            if sleep != fetchedSleep {
                sleep = fetchedSleep
            }
        }

        if let fetchedHeart,
           heart != fetchedHeart {
            heart = fetchedHeart
        }

        if let fetchedTraining,
           training != fetchedTraining {
            training = fetchedTraining
        }

        if let refreshedRecovery,
           recovery != refreshedRecovery {
            recovery = refreshedRecovery
        }

        if personalDetails != fetchedProfile {
            personalDetails = fetchedProfile
        }
        if recordBackgroundSync &&
            (fetchedSleep != nil || fetchedHeart != nil || fetchedTraining != nil) {
            recordSuccessfulBackgroundRefresh()
        }
    }

    func refreshAll() async {
        guard await waitForHealthRefreshSlot() else { return }
        await performFullRefresh(recordBackgroundSync: false)
    }

    private func performFullRefresh(recordBackgroundSync: Bool) async {
        #if targetEnvironment(simulator)
        if ATHLTHStoreDemo.isActive { return }
        #endif
        guard integrationEnabled else { return }
        let performanceID =
            ATHLTHPerformance.begin("HealthRefresh")
        defer {
            ATHLTHPerformance.end(
                "HealthRefresh",
                id: performanceID
            )
        }

        guard healthDataAvailable, hasRequestedAuthorization,
              UIApplication.shared.isProtectedDataAvailable,
              !shouldDeferAutomaticHealthWork
        else {
            return
        }

        guard !isRefreshing else {
            return
        }

        let defaults = UserDefaults.standard
        if UIApplication.shared.applicationState != .background {
            defaults.set(true, forKey: refreshInProgressKey)
        }

        isRefreshing = true
        authorizationError = nil
        healthReadRetryNeeded = false
        // A deferred observer batch from before unlock is covered by this
        // full read. New callbacks arriving during it still queue normally.
        if backgroundRefreshTask == nil {
            backgroundRefreshPending = false
            backgroundRefreshNeedsFull = false
            backgroundRefreshReceivedWhileBackgrounded = false
        }
        defer {
            isRefreshing = false
            defaults.set(
                false,
                forKey:
                    refreshInProgressKey
            )
            defaults.set(0, forKey: refreshInterruptionsKey)
        }

        // Reconcile anchored additions before filtering accepted workouts.
        // This also catches external workouts when background delivery is off.
        _ = await refreshWorkoutImportInbox()
        guard integrationEnabled, !Task.isCancelled,
              UIApplication.shared.isProtectedDataAvailable else {
            if integrationEnabled { healthReadRetryNeeded = true }
            return
        }

        let end = Date()
        let start =
            Calendar.current.date(
                byAdding: .month,
                value: -3,
                to: end
            ) ??
            end.addingTimeInterval(
                -7_776_000
            )

        let previousWorkoutIDs =
            Set(workouts.map(\.id))
        let previousSleepDuration =
            sleep.totalAsleep
        let previousHRV =
            heart.hrvMilliseconds
        let previousRestingHeartRate =
            heart.restingHeartRate
        let previousRespiratoryRate =
            training.respiratoryRate

        async let workoutsTask = fetchWorkouts(
            startDate: start,
            endDate: end,
            // Three months, also for someone who trains several times a day.
            limit: 400
        )
        async let sleepTask = fetchLatestSleep()
        async let heartTask = fetchHeartSummary()
        async let trainingTask = fetchTrainingSummary()
        async let profileTask =
            fetchPersonalDetailsSnapshot()

        var fetchedWorkouts: [HKWorkout]?
        var fetchedSleep: SleepSummary?
        var fetchedHeart: HeartSummary?
        var fetchedTraining:
            TrainingHealthSummary?
        var failures: [String] = []

        do {
            fetchedWorkouts =
                try await workoutsTask
        } catch {
            failures.append(
                "Workouts: \(error.localizedDescription)"
            )
        }

        do {
            fetchedSleep =
                try await sleepTask
        } catch {
            failures.append(
                "Sleep: \(error.localizedDescription)"
            )
        }

        do {
            fetchedHeart =
                try await heartTask
        } catch {
            failures.append(
                "Heart: \(error.localizedDescription)"
            )
        }

        do {
            fetchedTraining =
                try await trainingTask
        } catch {
            failures.append(
                "Activity: \(error.localizedDescription)"
            )
        }

        let fetchedProfile =
            await profileTask

        var fetchedRecovery:
            RecoveryReadinessSummary?
        if let fetchedSleep,
           let fetchedHeart {
            do {
                fetchedRecovery =
                    try await fetchRecoveryReadiness(
                        currentSleep:
                            fetchedSleep,
                        currentHeart:
                            fetchedHeart
                    )
            } catch {
                failures.append(
                    "Recovery: \(error.localizedDescription)"
                )
            }
        }

        guard integrationEnabled, !Task.isCancelled,
              UIApplication.shared.isProtectedDataAvailable else {
            if integrationEnabled { healthReadRetryNeeded = true }
            return
        }

        var completedRead = false
        var recentWorkoutsChanged = false

        if let fetchedWorkouts {
            let summaries =
                fetchedWorkouts.map(
                    WorkoutSummary.init
                )
            let latestFetchedWorkout =
                fetchedWorkouts.max {
                    $0.endDate <
                        $1.endDate
                }

            if previousWorkoutIDs.isEmpty,
               trophySnapshotCache != nil {
                recentWorkoutsChanged =
                    latestFetchedWorkout?.uuid !=
                        trophyCacheLatestWorkoutID ||
                    latestFetchedWorkout?.endDate !=
                        trophyCacheLatestWorkoutEnd
            } else {
                recentWorkoutsChanged =
                    Set(summaries.map(\.id)) !=
                        previousWorkoutIDs
            }

            if recentWorkoutsChanged {
                invalidateWorkoutDerivedCaches()
            }

            if workouts != summaries {
                workouts = summaries
            }
            replaceWorkoutObjectCache(
                with: fetchedWorkouts
            )
            completedRead = true
        }

        let signalInputsChanged =
            (
                fetchedSleep.map {
                    $0.totalAsleep !=
                        previousSleepDuration
                } ?? false
            ) ||
            (
                fetchedHeart.map {
                    $0.hrvMilliseconds !=
                        previousHRV ||
                    $0.restingHeartRate !=
                        previousRestingHeartRate
                } ?? false
            ) ||
            (
                fetchedTraining.map {
                    $0.respiratoryRate !=
                        previousRespiratoryRate
                } ?? false
            )

        if signalInputsChanged {
            recoveryTrendCache.removeAll()
        }

        if let fetchedSleep {
            if fetchedSleep.totalAsleep !=
                previousSleepDuration {
                invalidateTrophySnapshotCache()
            }
            if sleep != fetchedSleep {
                sleep = fetchedSleep
            }
            completedRead = true
        }

        if let fetchedHeart {
            if heart != fetchedHeart {
                heart = fetchedHeart
            }
            completedRead = true
        }

        if let fetchedTraining {
            if training != fetchedTraining {
                training = fetchedTraining
            }
            completedRead = true
        }

        if let fetchedRecovery {
            if recovery != fetchedRecovery {
                recovery = fetchedRecovery
            }
            completedRead = true
        }

        if personalDetails != fetchedProfile {
            personalDetails = fetchedProfile
        }

        if completedRead || fetchedProfile.hasAnyValue {
            hasCompletedHealthReadThisLaunch = true
        }
        // A successful empty HealthKit response is not proof that any
        // personal data was read. Do not advertise it as a successful sync.
        if (completedRead || fetchedProfile.hasAnyValue) && hasReadableHealthData {
            let refreshedAt = Date()
            lastSuccessfulRefreshAt =
                refreshedAt
            defaults.set(
                refreshedAt,
                forKey:
                    lastSuccessfulRefreshKey
            )
        }

        if recordBackgroundSync && completedRead && hasReadableHealthData {
            recordSuccessfulBackgroundRefresh()
        }

        if let firstFailure =
                failures.first {
            healthReadRetryNeeded = true
            authorizationError =
                failures.count == 1
                    ? firstFailure
                    : "\(firstFailure) (+\(failures.count - 1) more)"
        }
    }

    func resumeAutomaticRefresh() {
        automaticRefreshSuspended = false
        UserDefaults.standard.set(false, forKey: refreshInProgressKey)
    }

    @discardableResult
    func resumeDeferredHealthWorkAfterStableLaunch() -> Bool {
        guard canResumeDeferredHealthWorkThisLaunch else {
            // Preserve the strict crash-recovery path: clear only the
            // automatic-refresh latch, while the full-refresh deferral remains
            // in force until the next clean launch.
            resumeAutomaticRefresh()
            return false
        }

        canResumeDeferredHealthWorkThisLaunch = false
        automaticRefreshSuspended = false
        deferFullRefreshUntilNextLaunch = false

        let defaults = UserDefaults.standard
        defaults.set(false, forKey: refreshInProgressKey)
        defaults.set(
            currentSafeRefreshVersion,
            forKey: safeRefreshVersionKey
        )
        objectWillChange.send()
        return true
    }

    /// The athlete asked for fresh numbers. That always lifts the pause
    /// after interrupted reads, but never disturbs a running Watch workout.
    func refreshAfterUserRequest() async {
        resumeUserInitiatedHealthSync()
        await refreshAll()
    }

    func resumeUserInitiatedHealthSync() {
        automaticRefreshSuspended = false
        deferFullRefreshUntilNextLaunch = false
        UserDefaults.standard.set(false, forKey: refreshInProgressKey)
        UserDefaults.standard.set(
            currentSafeRefreshVersion,
            forKey: safeRefreshVersionKey
        )
    }

    func completeAuthorizationSetup() async {
        // Give iOS a short moment to finish dismissing the Health permission
        // sheet before ATHLTH starts the first full read.
        try? await Task.sleep(nanoseconds: 650_000_000)
        resumeUserInitiatedHealthSync()
    }

    var needsHealthRefreshRecovery: Bool {
        automaticRefreshSuspended
    }

    var shouldDeferAutomaticHealthWork: Bool {
        automaticRefreshSuspended ||
            deferFullRefreshUntilNextLaunch ||
            ATHLTHWatchWorkoutRuntime.isMirroredWorkoutActive
    }

    /// Return an existing workout if the same ATHLTH strength session was
    /// already saved. This also recovers a HealthKit save whose iPhone
    /// history-link callback was interrupted by process termination.
    private func existingManualStrengthWorkout(
        syncIdentifier: String
    ) async throws -> HKWorkout? {
        if let cached = workoutObjects.values.first(where: {
            ($0.metadata?[HKMetadataKeySyncIdentifier] as? String)
                == syncIdentifier
        }) {
            return cached
        }
        let predicate = HKQuery.predicateForObjects(
            withMetadataKey: HKMetadataKeySyncIdentifier,
            operatorType: .equalTo,
            value: syncIdentifier
        )
        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<HKWorkout?, Error>) in
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: predicate,
                limit: 1,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(
                        returning: samples?.first as? HKWorkout
                    )
                }
            }
            healthStore.execute(query)
        }
    }

    func saveManualStrengthWorkout(
        startDate: Date,
        endDate: Date,
        externalID: UUID,
        recoveryPauseIntervals: [DateInterval] = [],
        sensorOwnerID: UUID? = nil
    ) async -> UUID? {
        guard manualStrengthWrites.reserve(externalID) else { return nil }
        defer {
            manualStrengthWrites.release(externalID)
            if let sensorOwnerID { discardStrengthSensorCapture(ownerID: sensorOwnerID, workoutID: externalID) }
        }
        guard integrationEnabled, healthDataAvailable, canWriteWorkouts,
              endDate > startDate else { return nil }

        let syncIdentifier = "athlth-strength-" + externalID.uuidString
        // Query by stable HealthKit sync identity before constructing a
        // second workout, including on the next launch after a crash.
        if let existing = try? await existingManualStrengthWorkout(
            syncIdentifier: syncIdentifier
        ) {
            cacheWorkoutObject(existing)
            return existing.uuid
        }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor

        let builder: HKWorkoutBuilder
        let native: Bool
        if #available(iOS 26.0, *), let sensorOwnerID, strengthSensorOwner == sensorOwnerID,
           let capture = nativeStrengthCapture, capture.workoutID == externalID,
           let liveBuilder = await capture.stopForExport(at: endDate) {
            builder = liveBuilder
            native = true
        } else {
            builder = HKWorkoutBuilder(healthStore: healthStore, configuration: configuration, device: nil)
            native = false
        }

        do {
            if !native { try await builder.beginCollection(at: startDate) }
            try await builder.addMetadata([
                HKMetadataKeyExternalUUID: externalID.uuidString,
                HKMetadataKeySyncIdentifier: syncIdentifier,
                HKMetadataKeySyncVersion: 1
            ])

            // Preserve the athlete's real start and finish timestamps.
            // Without these pause events, Apple Health counts the whole
            // crash/offline interval as a continuous strength workout.
            // Ordinary rest between sets still counts as session time.
            let recoveryEvents = recoveryPauseIntervals.flatMap {
                interval -> [HKWorkoutEvent] in
                let pausedAt = max(startDate, interval.start)
                let resumedAt = min(endDate, interval.end)
                guard resumedAt > pausedAt else { return [] }
                return [
                    HKWorkoutEvent(
                        type: .pause,
                        dateInterval: DateInterval(
                            start: pausedAt, duration: 0
                        ), metadata: nil
                    ),
                    HKWorkoutEvent(
                        type: .resume,
                        dateInterval: DateInterval(
                            start: resumedAt, duration: 0
                        ), metadata: nil
                    )
                ]
            }
            if !recoveryEvents.isEmpty {
                try await withCheckedThrowingContinuation {
                    (continuation: CheckedContinuation<Void, Error>) in
                    builder.addWorkoutEvents(recoveryEvents) { success, error in
                        if let error {
                            continuation.resume(throwing: error)
                        } else if success {
                            continuation.resume()
                        } else {
                            continuation.resume(throwing: NSError(
                                domain: "ATHLTH.HealthKit",
                                code: 502,
                                userInfo: [NSLocalizedDescriptionKey:
                                    ATHLTHLocalization.choose(english: "Could not preserve recovered workout pauses", norwegian: "Pausene i den gjenopprettede økten kunne ikke lagres")]
                            ))
                        }
                    }
                }
            }
            try await builder.endCollection(at: endDate)
            let workout = try await builder.finishWorkout()
            if #available(iOS 26.0, *), native, workout != nil,
               nativeStrengthCapture?.workoutID == externalID {
                nativeStrengthCapture?.markExported()
            }

            if let workout {
                cacheWorkoutObject(
                    workout
                )

                let summary = WorkoutSummary(workout: workout)
                workouts.removeAll { $0.id == summary.id }
                workouts.append(summary)
                workouts.sort { $0.startDate > $1.startDate }
                invalidateWorkoutDerivedCaches()
            }

            return workout?.uuid
        } catch {
            builder.discardWorkout()
            authorizationError =
                ATHLTHLocalization.choose(english: "Could not save the ATHLTH strength workout to Apple Health: \(error.localizedDescription)", norwegian: "Styrkeøkten kunne ikke lagres i Apple Health: \(error.localizedDescription)")
            return nil
        }
    }

    func workoutHistory() async throws -> [WorkoutSummary] {
        let fetched = try await fetchAllWorkoutsCached()

        cacheWorkoutObjects(
            fetched
        )

        return fetched
            .map(WorkoutSummary.init)
            .sorted { $0.startDate > $1.startDate }
    }

    /// Read only the maximum pulse for one workout. HKStatisticsQuery keeps
    /// thousands of raw heart-rate samples out of memory and off the UI path.
    private func fetchWorkoutHeartRatePeak(for workout: HKWorkout) async -> Int? {
        guard let type = HKObjectType.quantityType(forIdentifier: .heartRate)
        else { return nil }

        let unit = HKUnit.count().unitDivided(by: .minute())
        let measured = await withCheckedContinuation {
            (continuation: CheckedContinuation<Double?, Never>) in

            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate: HKQuery.predicateForObjects(from: workout),
                options: .discreteMax
            ) { _, statistics, _ in
                continuation.resume(
                    returning: statistics?.maximumQuantity()?.doubleValue(for: unit)
                )
            }
            healthStore.execute(query)
        }

        return measured.flatMap(ATHLTHWorkoutHeartRatePeakPolicy.validPeak)
    }

    /// Scan only the last twelve calendar months of HealthKit workouts.
    /// This is a recorded training pulse, not laboratory-measured HRmax,
    /// and requires explicit opt-in before being used for zones.
    /// Existing HKWorkout statistics avoid per-workout sample queries;
    /// where missing, the fallback is bounded to eligible recent workouts.
    func highestRecordedWorkoutHeartRates(
        limit: Int = 5,
        forceRefresh: Bool = false,
        sampleFallbackLimit: Int = 100
    ) async throws -> [ATHLTHWorkoutHeartRatePeak] {
        guard integrationEnabled,
              healthDataAvailable,
              hasRequestedAuthorization,
              !shouldDeferAutomaticHealthWork,
              let heartRateType = HKObjectType.quantityType(
                forIdentifier: .heartRate
              ) else { return [] }

        let now = Date()
        let startDate = ATHLTHWorkoutHeartRatePeakPolicy.windowStart(asOf: now)
        // A lightweight foreground refresh avoids sequential sample queries;
        // the picker scans eligible workouts more exhaustively.
        let fallbackLimit = min(max(sampleFallbackLimit, 0), 100)
        if !forceRefresh,
           let cache = workoutPeakCache,
           Date().timeIntervalSince(cache.generatedAt) < 600 {
            return Array(ATHLTHWorkoutHeartRatePeakPolicy.recent(
                among: cache.records, asOf: now
            ).prefix(max(1, limit)))
        }
        if fallbackLimit < 100 {
            if !forceRefresh,
               let light = workoutPeakLightCache,
               Date().timeIntervalSince(light.generatedAt) < 600 {
                return Array(ATHLTHWorkoutHeartRatePeakPolicy.recent(
                    among: light.records, asOf: now
                ).prefix(max(1, limit)))
            }
            // Two foreground observers may ask for the same results together.
            // The first owner will apply the result; the second avoids
            // duplicating HealthKit work.
            guard !workoutPeakLightScanInProgress else { return [] }
            workoutPeakLightScanInProgress = true
        }
        defer {
            if fallbackLimit < 100 {
                workoutPeakLightScanInProgress = false
            }
        }

        // Query HealthKit with a date predicate rather than loading every
        // historical workout into memory just to filter it afterwards.
        let workouts = try await fetchWorkouts(
            startDate: startDate, endDate: now
        )
        let unit = HKUnit.count().unitDivided(by: .minute())
        var records: [ATHLTHWorkoutHeartRatePeak] = []
        var fallbackWorkouts: [HKWorkout] = []

        for workout in workouts {
            try Task.checkCancellation()
            guard workout.duration >= 60,
                  ATHLTHWorkoutHeartRatePeakPolicy.isWithinLast12Months(
                    workoutDate: workout.startDate, asOf: now
                  ) else { continue }

            let cachedPeak = workout.statistics(for: heartRateType)
                .flatMap { Self.safeDoubleValue(
                    $0.maximumQuantity(), unit: unit
                ) }

            if let cachedPeak,
               let peak = ATHLTHWorkoutHeartRatePeakPolicy.validPeak(cachedPeak) {
                records.append(ATHLTHWorkoutHeartRatePeak(
                    beatsPerMinute: peak,
                    workoutID: workout.uuid,
                    workoutDate: workout.startDate,
                    workoutTitle: WorkoutSummary(workout: workout).activity.rawValue
                ))
            } else if fallbackWorkouts.count < fallbackLimit {
                fallbackWorkouts.append(workout)
            }
        }

        // In groups of six, let HealthKit aggregate peaks concurrently.
        // Never load each workout's complete heart-rate sample history.
        // The twelve-month predicate and the existing fallback cap remain.
        let batchSize = 6
        for start in stride(from: 0, to: fallbackWorkouts.count, by: batchSize) {
            try Task.checkCancellation()
            let batch = Array(
                fallbackWorkouts[start..<min(start + batchSize, fallbackWorkouts.count)]
            )
            let found = await withTaskGroup(
                of: ATHLTHWorkoutHeartRatePeak?.self,
                returning: [ATHLTHWorkoutHeartRatePeak].self
            ) { group in
                for workout in batch {
                    group.addTask { [weak self] in
                        guard let self,
                              let peak = await self.fetchWorkoutHeartRatePeak(
                                for: workout
                              ) else { return nil }
                        return ATHLTHWorkoutHeartRatePeak(
                            beatsPerMinute: peak,
                            workoutID: workout.uuid,
                            workoutDate: workout.startDate,
                            workoutTitle: WorkoutSummary(workout: workout).activity.rawValue
                        )
                    }
                }
                var values: [ATHLTHWorkoutHeartRatePeak] = []
                for await value in group {
                    if let value { values.append(value) }
                }
                return values
            }
            records.append(contentsOf: found)
        }

        records.sort {
            $0.beatsPerMinute == $1.beatsPerMinute
                ? $0.workoutDate > $1.workoutDate
                : $0.beatsPerMinute > $1.beatsPerMinute
        }
        if fallbackLimit == 100 {
            workoutPeakCache = (records, Date())
        } else {
            workoutPeakLightCache = (records, Date())
        }
        return Array(records.prefix(max(1, limit)))
    }

    func activeWorkoutDays(
        startDate: Date,
        endDate: Date
    ) async throws -> [Date] {
        guard startDate <= endDate else {
            return []
        }

        let workouts = try await fetchWorkouts(
            startDate: startDate,
            endDate: endDate
        )
        let calendar = Calendar.current

        return Array(
            Set(
                workouts.map {
                    calendar.startOfDay(for: $0.startDate)
                }
            )
        )
        .sorted()
    }

    func progressSnapshot(
        startDate: Date,
        endDate: Date,
        previousStartDate: Date,
        previousEndDate: Date,
        grouping: HealthProgressGrouping
    ) async throws -> HealthProgressSnapshot {
        #if targetEnvironment(simulator)
        if ATHLTHStoreDemo.isActive {
            return ATHLTHStoreDemo.progress(from: startDate, to: endDate,
                                            previousStart: previousStartDate, previousEnd: previousEndDate)
        }
        #endif
        async let currentTask =
            progressMetrics(
                startDate: startDate,
                endDate: endDate,
                grouping: grouping
            )
        async let previousTask =
            progressMetrics(
                startDate:
                    previousStartDate,
                endDate:
                    previousEndDate,
                grouping: grouping
            )

        let (current, previous) =
            try await (
                currentTask,
                previousTask
            )

        return HealthProgressSnapshot(
            startDate: startDate,
            endDate: endDate,
            workoutCount: current.workoutCount,
            totalSteps: current.totalSteps,
            averageDailySteps: current.averageDailySteps,
            averageSleepDuration: current.averageSleepDuration,
            trainingDuration: current.trainingDuration,
            workoutDistanceMeters: current.workoutDistanceMeters,
            activeWorkoutDays: current.activeWorkoutDays,
            buckets: current.buckets,
            previousWorkoutCount: previous.workoutCount,
            previousTotalSteps: previous.totalSteps,
            previousAverageDailySteps: previous.averageDailySteps,
            previousAverageSleepDuration: previous.averageSleepDuration,
            previousTrainingDuration: previous.trainingDuration,
            previousWorkoutDistanceMeters:
                previous.workoutDistanceMeters
        )
    }

    /// Read Apple's native Cardio Recovery measurement first. On days
    /// without a native reading, use a measured-only fallback near the end
    /// of completed HealthKit workouts. No synthetic heart-rate values and
    /// no upload of observations are involved.
    private func insightHeartRateRecoveryDays(
        startDate: Date,
        endDate: Date
    ) async -> [ATHLTHInsightHealthDay] {
        let calendar = Calendar.current
        let native = (try? await dailyAverageQuantities(
            identifier: .heartRateRecoveryOneMinute,
            unit: .count(),
            startDate: startDate,
            endDate: endDate
        )) ?? [:]

        var days: [Date: ATHLTHInsightHealthDay] = [:]
        for (day, value) in native
            where value.isFinite && (1...120).contains(value) {
            days[day] = ATHLTHInsightHealthDay(
                date: day, value: value
            )
        }

        guard !Task.isCancelled else {
            return days.values.sorted { $0.date < $1.date }
        }

        // Use all workouts recorded in Apple Health, including workouts
        // awaiting ATHLTH Inbox approval. This is read-only health history;
        // it does not import or publish any external workout.
        let workouts = (try? await fetchRawWorkouts(
            startDate: startDate, endDate: endDate
        )) ?? []

        let eligible = workouts
            .filter { workout in
                let day = calendar.startOfDay(for: workout.endDate)
                guard days[day] == nil,
                      workout.duration >= 180,
                      workout.endDate.addingTimeInterval(90) <= endDate
                else { return false }

                // Another workout beginning immediately after the first
                // makes a true passive one-minute recovery ambiguous.
                return !workouts.contains { other in
                    other.uuid != workout.uuid &&
                    other.startDate > workout.endDate &&
                    other.startDate < workout.endDate.addingTimeInterval(90)
                }
            }
            .sorted { $0.endDate > $1.endDate }

        var fallbackByDay: [Date: [Double]] = [:]
        let heartUnit = HKUnit.count().unitDivided(by: .minute())
        guard let sampleType = HKObjectType.quantityType(
            forIdentifier: .heartRate
        ) else {
            return days.values.sorted { $0.date < $1.date }
        }

        // Query only short, workout-end windows, in bounded batches.
        // Never load months of continuous heart-rate history.
        for offset in stride(from: 0, to: eligible.count, by: 20) {
            guard !Task.isCancelled else { break }
            let chunk = Array(eligible[offset..<min(offset + 20, eligible.count)])
            let predicates: [NSPredicate] = chunk.map { workout in
                HKQuery.predicateForSamples(
                    withStart: workout.endDate.addingTimeInterval(-30),
                    end: workout.endDate.addingTimeInterval(90),
                    options: .strictStartDate
                )
            }
            let windowPredicate = NSCompoundPredicate(
                orPredicateWithSubpredicates: predicates
            )

            let samples: [HKQuantitySample]
            do {
                samples = try await withCheckedThrowingContinuation {
                    (continuation: CheckedContinuation<[HKQuantitySample], Error>) in
                    let query = HKSampleQuery(
                        sampleType: sampleType,
                        predicate: windowPredicate,
                        limit: HKObjectQueryNoLimit,
                        sortDescriptors: nil
                    ) { _, objects, error in
                        if let error {
                            continuation.resume(throwing: error)
                        } else {
                            continuation.resume(
                                returning: (objects as? [HKQuantitySample]) ?? []
                            )
                        }
                    }
                    healthStore.execute(query)
                }
            } catch {
                // A denied or failed query is missing data, never zero.
                continue
            }

            let readings = samples.compactMap {
                sample -> ATHLTHHeartRateRecoveryCalculator.Reading? in
                let bpm = sample.quantity.doubleValue(for: heartUnit)
                guard bpm.isFinite else { return nil }
                return ATHLTHHeartRateRecoveryCalculator.Reading(
                    date: sample.startDate,
                    bpm: bpm,
                    sourceIdentifier: sample.sourceRevision.source.bundleIdentifier
                )
            }
            for workout in chunk {
                let window = readings.filter {
                    $0.date >= workout.endDate.addingTimeInterval(-30) &&
                    $0.date <= workout.endDate.addingTimeInterval(90)
                }
                guard let drop =
                    ATHLTHHeartRateRecoveryCalculator.dropAfterOneMinute(
                        workoutEnd: workout.endDate, readings: window
                    )
                else { continue }
                let day = calendar.startOfDay(for: workout.endDate)
                fallbackByDay[day, default: []].append(drop)
            }
        }

        for (day, drops) in fallbackByDay where days[day] == nil {
            guard !drops.isEmpty else { continue }
            let average = drops.reduce(0, +) / Double(drops.count)
            days[day] = ATHLTHInsightHealthDay(
                date: day, value: average, isEstimated: true
            )
        }
        return days.values.sorted { $0.date < $1.date }
    }

    /// Recorded heart-rate time by zone for recent accepted workouts.
    /// The user's configured HRmax is required; missing HR is NOT replaced
    /// by estimated zone times. Gaps longer than 15 s stay uncounted.
    func insightHeartRateZoneDistribution(
        maximumHeartRateBPM: Int?,
        days: Int = 7
    ) async -> ATHLTHInsightZoneDistribution? {
        guard integrationEnabled, healthDataAvailable,
              hasRequestedAuthorization,
              !shouldDeferAutomaticHealthWork,
              let maximumHeartRateBPM,
              (80...250).contains(maximumHeartRateBPM)
        else { return nil }

        let now = Date()
        let calendar = Calendar.current
        let window = min(max(days, 7), 28)
        let from = calendar.date(
            byAdding: .day, value: -(window - 1),
            to: calendar.startOfDay(for: now)
        ) ?? now.addingTimeInterval(-Double(window) * 86_400)

        guard let workouts = try? await fetchWorkouts(
            startDate: from, endDate: now, limit: 80
        ) else { return nil }

        var seconds = Array(repeating: 0.0, count: 5)
        var includedWorkouts = 0
        let unit = HKUnit.count().unitDivided(by: .minute())
        let maxHR = Double(maximumHeartRateBPM)
        let boundaries = [0.50, 0.60, 0.70, 0.80, 0.90]

        for workout in workouts.prefix(16) {
            guard !Task.isCancelled else { return nil }
            guard workout.duration >= 300 else { continue }
            guard let samples = try? await fetchHeartRateSamplesForInsight(
                for: workout
            ), samples.count >= 2 else { continue }

            var workoutCoverage = 0.0
            var workoutZones = Array(repeating: 0.0, count: 5)
            for index in samples.indices {
                let sample = samples[index]
                let date = sample.startDate
                guard date >= workout.startDate, date < workout.endDate else {
                    continue
                }
                let bpm = sample.quantity.doubleValue(for: unit)
                guard bpm.isFinite, (30...260).contains(bpm) else {
                    continue
                }
                let next = index + 1 < samples.count
                    ? min(samples[index + 1].startDate, workout.endDate)
                    : min(date.addingTimeInterval(5), workout.endDate)
                let duration = min(max(next.timeIntervalSince(date), 0), 15)
                guard duration > 0 else { continue }
                let fraction = bpm / maxHR
                guard fraction >= boundaries[0] else { continue }
                let zone = fraction >= boundaries[4] ? 4 :
                    fraction >= boundaries[3] ? 3 :
                    fraction >= boundaries[2] ? 2 :
                    fraction >= boundaries[1] ? 1 : 0
                workoutZones[zone] += duration
                workoutCoverage += duration
            }
            if workoutCoverage >= 60 {
                includedWorkouts += 1
                for zone in 0..<5 {
                    seconds[zone] += workoutZones[zone]
                }
            }
        }

        guard seconds.reduce(0, +) >= 120 else { return nil }
        return ATHLTHInsightZoneDistribution(
            zoneSeconds: seconds,
            matchedWorkouts: includedWorkouts,
            maximumHeartRateBPM: maximumHeartRateBPM
        )
    }

    /// Same-session running measurements, not independent daily averages.
    /// External workouts obey ATHLTH's existing Inbox approval policy.
    /// The query is intentionally on-demand and bounded to recent workouts.
    func insightRunningPerformanceSessions(
        days: Int = 90
    ) async -> [ATHLTHInsightsRunPerformanceSession] {
        guard integrationEnabled, healthDataAvailable else { return [] }

        let window = min(max(days, 30), 180)
        let now = Date()
        let start = Calendar.current.date(
            byAdding: .day, value: -window, to: now
        ) ?? now.addingTimeInterval(-Double(window) * 86_400)

        let workouts: [HKWorkout]
        do {
            workouts = try await fetchWorkouts(
                startDate: start, endDate: now
            )
        } catch {
            return []
        }
        let recentRuns = workouts
            .filter {
                $0.workoutActivityType == .running &&
                    $0.duration.isFinite &&
                    (5 * 60...3 * 3_600).contains($0.duration)
            }
            .sorted { $0.endDate > $1.endDate }
            .prefix(24)

        var result: [ATHLTHInsightsRunPerformanceSession] = []
        let runningSpeedUnit = HKUnit.meter().unitDivided(by: .second())

        for workout in recentRuns {
            if Task.isCancelled { break }

            // Keep the original HKWorkout as the common association key.
            // Reuse the existing statistics-first queries with workout
            // predicate fallback, which also works for older imported runs.
            async let heartTask = fetchHeartRateStats(for: workout)
            async let powerTask = workoutQuantity(
                identifier: .runningPower,
                unit: .watt(),
                option: .discreteAverage,
                workout: workout
            )
            async let speedTask = workoutQuantity(
                identifier: .runningSpeed,
                unit: runningSpeedUnit,
                option: .discreteAverage,
                workout: workout
            )

            let heart = (try? await heartTask) ?? (nil, nil)
            let recordedPower = try? await powerTask
            let recordedSpeed = try? await speedTask

            let averageHeart = heart.0.flatMap {
                $0.isFinite && (35...245).contains($0) ? $0 : nil
            }
            let averagePower = recordedPower.flatMap {
                $0.isFinite && (30...1500).contains($0) ? $0 : nil
            }

            let validSpeed = recordedSpeed.flatMap { value -> Double? in
                let kph = value * 3.6
                return kph.isFinite && (3...30).contains(kph) ? kph : nil
            }

            // Distance / elapsed workout duration is a real, separately
            // labelled calculation. Never pretend it is recorded speed.
            let durationMinutes = workout.duration / 60
            let distanceMeters = workout.totalDistance?.doubleValue(
                for: .meter()
            )
            let calculatedSpeed = distanceMeters.flatMap { distance -> Double? in
                guard distance.isFinite, distance > 0,
                      workout.duration > 0 else { return nil }
                let kph = distance / workout.duration * 3.6
                return kph.isFinite && (3...30).contains(kph) ? kph : nil
            }
            let speed = validSpeed ?? calculatedSpeed

            result.append(ATHLTHInsightsRunPerformanceSession(
                id: workout.uuid,
                endDate: workout.endDate,
                durationMinutes: durationMinutes,
                averageHeartRateBPM: averageHeart,
                averageRunningPowerWatts: averagePower,
                averageSpeedKPH: speed,
                speedFromDistance: validSpeed == nil && calculatedSpeed != nil
            ))
        }
        return result.sorted { $0.endDate > $1.endDate }
    }

    /// Read only the requested metric and period after the user opens it.
    /// Bounded HealthKit statistics preserve Apple's source de-duplication.
    /// Missing authorization or missing measurements returns an empty series.
    func insightDailyValues(
        for metric: ATHLTHInsightHealthMetric,
        days: Int
    ) async -> [ATHLTHInsightHealthDay] {
        #if targetEnvironment(simulator)
        if ATHLTHStoreDemo.isActive { return metric == .steps ? ATHLTHStoreDemo.steps : [] }
        #endif
        guard integrationEnabled, healthDataAvailable else { return [] }
        let count = min(max(days, 7), 180)
        let calendar = Calendar.current
        let now = Date()
        let start = calendar.date(
            byAdding: .day, value: -(count - 1),
            to: calendar.startOfDay(for: now)
        ) ?? now.addingTimeInterval(-Double(count - 1) * 86_400)

        if metric == .sleepDuration {
            // Use real sleep records for the full selected period, up to 180
            // days. Recovery snapshots intentionally stop at 90 days.
            let durations = (try? await sleepDurationsByWakeDay(
                startDate: start, endDate: now
            )) ?? [:]
            return durations.compactMap { day, duration in
                guard duration.isFinite, duration > 0 else { return nil }
                return ATHLTHInsightHealthDay(date: day, value: duration / 3600)
            }
            .sorted { $0.date < $1.date }
        }

        // Sleep stages are derived only from the selected last main sleep
        // session. Never project that session backwards over historical days.
        if metric.area == .sleep {
            guard let value = metric.currentValue(in: self),
                  let sleepEnd = sleep.sleepEnd, value > 0,
                  sleepEnd >= start else { return [] }
            return [ATHLTHInsightHealthDay(
                date: calendar.startOfDay(for: sleepEnd), value: value
            )]
        }

        if metric == .heartRateRecovery {
            return await insightHeartRateRecoveryDays(
                startDate: start, endDate: now
            )
        }

        guard let query = metric.query else { return [] }
        let measurements: [Date: Double]
        do {
            if metric.cumulative {
                measurements = try await dailyCumulativeQuantities(
                    identifier: query.identifier,
                    unit: query.unit, startDate: start, endDate: now
                )
            } else {
                measurements = try await dailyAverageQuantities(
                    identifier: query.identifier,
                    unit: query.unit, startDate: start, endDate: now
                )
            }
        } catch {
            // Read access is private in HealthKit. Do not interpret a
            // denied or empty result as a real zero measurement.
            return []
        }

        return measurements.compactMap { day, raw in
            let value = raw * query.multiplier
            guard raw.isFinite, value.isFinite,
                  value >= 0 || metric == .wristTemperature else { return nil }
            return ATHLTHInsightHealthDay(date: day, value: value)
        }
        .sorted { $0.date < $1.date }
    }

    func recoveryTrendSnapshot(
        days: Int = 14
    ) async -> RecoveryTrendSnapshot {
        #if targetEnvironment(simulator)
        if ATHLTHStoreDemo.isActive { return ATHLTHStoreDemo.recoveryTrend }
        #endif
        let resolvedDays = min(max(days, 7), 90)

        if let cached = recoveryTrendCache[resolvedDays],
           Date().timeIntervalSince(cached.generatedAt) < 120 {
            ATHLTHPerformance.event(
                "RecoveryTrendCacheHit"
            )
            return cached.snapshot
        }

        let performanceID =
            ATHLTHPerformance.begin(
                "RecoveryTrendLoad"
            )
        defer {
            ATHLTHPerformance.end(
                "RecoveryTrendLoad",
                id: performanceID
            )
        }

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let trendStart = calendar.date(
            byAdding: .day,
            value: -(resolvedDays - 1),
            to: today
        ) ?? today.addingTimeInterval(
            -Double(resolvedDays - 1) * 86_400
        )
        let now = Date()

        let chronicStart = calendar.date(
            byAdding: .day,
            value: -27,
            to: today
        ) ?? today.addingTimeInterval(-27 * 86_400)

        async let sleepTask = sleepDurationsByWakeDay(
            startDate: trendStart,
            endDate: now
        )
        async let hrvTask = dailyAverageQuantities(
            identifier: .heartRateVariabilitySDNN,
            unit: .secondUnit(with: .milli),
            startDate: trendStart,
            endDate: now
        )
        async let restingTask = dailyAverageQuantities(
            identifier: .restingHeartRate,
            unit: HKUnit.count().unitDivided(by: .minute()),
            startDate: trendStart,
            endDate: now
        )
        async let respiratoryTask = dailyAverageQuantities(
            identifier: .respiratoryRate,
            unit: HKUnit.count().unitDivided(by: .minute()),
            startDate: trendStart,
            endDate: now
        )
        // One read keeps the trend, 7-day load and 28-day average on the
        // same snapshot even when Watch sync finishes while opening Insights.
        async let loadWorkoutsTask = fetchWorkouts(
            startDate: min(trendStart, chronicStart), endDate: now
        )

        let sleepByDay = (try? await sleepTask) ?? [:]
        let hrvByDay = (try? await hrvTask) ?? [:]
        let restingByDay = (try? await restingTask) ?? [:]
        let respiratoryByDay = (try? await respiratoryTask) ?? [:]
        let fetchedWorkouts = (try? await loadWorkoutsTask) ?? []
        var seenWorkouts = Set<UUID>()
        let recorded = fetchedWorkouts.filter { workout in
            let elapsed = workout.endDate.timeIntervalSince(workout.startDate)
            return workout.endDate <= now && elapsed.isFinite && elapsed > 0 &&
                workout.duration.isFinite && workout.duration > 0 && workout.duration <= elapsed + 1 &&
                seenWorkouts.insert(workout.uuid).inserted
        }
        let trendWorkouts = recorded.filter { $0.startDate >= trendStart }
        let chronicWorkouts = recorded.filter { $0.startDate >= chronicStart }

        var trainingMinutesByDay: [Date: Double] = [:]

        for workout in trendWorkouts {
            let day = calendar.startOfDay(
                for: workout.startDate
            )
            trainingMinutesByDay[day, default: 0] +=
                workout.duration / 60
        }

        let trendDays: [RecoveryTrendDay] =
            (0..<resolvedDays).compactMap { offset in
                guard let day = calendar.date(
                    byAdding: .day,
                    value: offset,
                    to: trendStart
                ) else {
                    return nil
                }

                let normalizedDay = calendar.startOfDay(for: day)

                return RecoveryTrendDay(
                    date: normalizedDay,
                    sleepDuration: sleepByDay[normalizedDay],
                    hrvMilliseconds: hrvByDay[normalizedDay],
                    restingHeartRate:
                        restingByDay[normalizedDay],
                    respiratoryRate:
                        respiratoryByDay[normalizedDay],
                    trainingMinutes:
                        trainingMinutesByDay[normalizedDay] ?? 0
                )
            }

        let acuteStart = calendar.date(
            byAdding: .day,
            value: -6,
            to: today
        ) ?? today.addingTimeInterval(-6 * 86_400)

        let acuteWorkouts = chronicWorkouts
            .filter { $0.startDate >= acuteStart }

        let acuteMinutes = acuteWorkouts.reduce(0) {
            $0 + ($1.duration / 60)
        }

        var strengthMinutes = 0.0
        var runningMinutes = 0.0
        var walkingMinutes = 0.0
        var otherMinutes = 0.0
        var latestStrengthAt: Date?
        var latestRunningAt: Date?
        var latestWalkingAt: Date?

        for workout in acuteWorkouts {
            let minutes = max(workout.duration / 60, 0)
            let activityDate = workout.endDate

            switch workout.workoutActivityType {
            case .running:
                runningMinutes += minutes
                if latestRunningAt.map({ activityDate > $0 }) ?? true {
                    latestRunningAt = activityDate
                }

            case .walking, .hiking:
                walkingMinutes += minutes
                if latestWalkingAt.map({ activityDate > $0 }) ?? true {
                    latestWalkingAt = activityDate
                }

            case .traditionalStrengthTraining,
                 .functionalStrengthTraining:
                strengthMinutes += minutes
                if latestStrengthAt.map({ activityDate > $0 }) ?? true {
                    latestStrengthAt = activityDate
                }

            default:
                otherMinutes += minutes
            }
        }

        // Muscle recovery has a separate rolling 14-day window. Keep the
        // seven-day acute/chronic training-load ratio unchanged.
        let muscleCutoff = now.addingTimeInterval(-14 * 86_400)
        let muscleWorkouts = chronicWorkouts.filter {
            $0.startDate >= muscleCutoff && $0.endDate <= now
        }
        let muscleRuns = muscleWorkouts.filter { $0.workoutActivityType == .running }
        let muscleWalks = muscleWorkouts.filter {
            $0.workoutActivityType == .walking || $0.workoutActivityType == .hiking
        }

        let chronicMinutes = chronicWorkouts.reduce(0) {
            $0 + ($1.duration / 60)
        }

        let chronicWeeklyAverage =
            chronicMinutes > 0
                ? chronicMinutes / 4
                : nil

        let snapshot = RecoveryTrendSnapshot(
            days: trendDays,
            trainingLoad: RecoveryTrainingLoadSummary(
                acuteMinutes: acuteMinutes,
                chronicWeeklyAverageMinutes:
                    chronicWeeklyAverage,
                strengthMinutes: strengthMinutes,
                runningMinutes: runningMinutes,
                walkingMinutes: walkingMinutes,
                otherMinutes: otherMinutes,
                latestStrengthAt: latestStrengthAt,
                latestRunningAt: latestRunningAt,
                latestWalkingAt: latestWalkingAt,
                muscleRunningMinutes: muscleRuns.reduce(0) { $0 + max($1.duration / 60, 0) },
                muscleWalkingMinutes: muscleWalks.reduce(0) { $0 + max($1.duration / 60, 0) },
                muscleLatestRunningAt: muscleRuns.map(\.endDate).max(),
                muscleLatestWalkingAt: muscleWalks.map(\.endDate).max(),
                muscleMovementSessions: muscleRuns.map {
                    RecoveryMovementSession(endedAt: $0.endDate,
                        runningMinutes: max($0.duration / 60, 0), walkingMinutes: 0)
                } + muscleWalks.map {
                    RecoveryMovementSession(endedAt: $0.endDate,
                        runningMinutes: 0, walkingMinutes: max($0.duration / 60, 0))
                }
            )
        )

        recoveryTrendCache[resolvedDays] = (
            snapshot,
            Date()
        )
        return snapshot
    }

    func trophySnapshot() async throws -> TrophyHealthSnapshot {
        if let cached = trophySnapshotCache,
           Date().timeIntervalSince(cached.generatedAt) < 900 {
            return cached.snapshot
        }

        let workouts = try await fetchAllWorkoutsCached()
            .sorted { $0.startDate < $1.startDate }

        let workoutThresholds = [10, 50, 100, 500, 1_000]
        var workoutCountReachedAt: [Int: Date] = [:]

        for (index, workout) in workouts.enumerated() {
            let count = index + 1
            if workoutThresholds.contains(count) {
                workoutCountReachedAt[count] = workout.endDate
            }
        }

        let calendar = Calendar.current
        let dayDensityThresholds = [2, 3, 4]
        let weekDensityThresholds = [5, 7, 10]
        var workoutsByDay: [Date: Int] = [:]
        var workoutsByWeek: [String: Int] = [:]
        var workoutDayDensityReachedAt: [Int: Date] = [:]
        var workoutWeekDensityReachedAt: [Int: Date] = [:]
        var maxWorkoutsInDay = 0
        var maxWorkoutsInWeek = 0

        for workout in workouts {
            let day =
                calendar.startOfDay(
                    for: workout.startDate
                )
            let dayCount =
                (workoutsByDay[day] ?? 0) + 1
            workoutsByDay[day] = dayCount
            maxWorkoutsInDay =
                max(
                    maxWorkoutsInDay,
                    dayCount
                )

            for threshold in dayDensityThresholds
            where workoutDayDensityReachedAt[threshold] == nil &&
                    dayCount >= threshold {
                workoutDayDensityReachedAt[threshold] =
                    workout.endDate
            }

            let weekYear =
                calendar.component(
                    .yearForWeekOfYear,
                    from: workout.startDate
                )
            let week =
                calendar.component(
                    .weekOfYear,
                    from: workout.startDate
                )
            let weekKey =
                "\(weekYear)-\(week)"
            let weekCount =
                (workoutsByWeek[weekKey] ?? 0) + 1
            workoutsByWeek[weekKey] =
                weekCount
            maxWorkoutsInWeek =
                max(
                    maxWorkoutsInWeek,
                    weekCount
                )

            for threshold in weekDensityThresholds
            where workoutWeekDensityReachedAt[threshold] == nil &&
                    weekCount >= threshold {
                workoutWeekDensityReachedAt[threshold] =
                    workout.endDate
            }
        }

        let runThresholds = [
            25_000,
            100_000,
            500_000,
            1_000_000,
            2_500_000,
            5_000_000,
            10_000_000
        ]
        var runningDistanceReachedAt: [Int: Date] = [:]
        var cumulativeRunDistance = 0.0
        var runningWorkoutCount = 0
        var runningWorkoutCountReachedAt: [Int: Date] = [:]
        let runningWorkoutThresholds = [250, 500]
        var longestRunMeters = 0.0
        var firstFiveKDate: Date?
        var firstTenKDate: Date?
        var firstHalfMarathonDate: Date?
        var firstMarathonDate: Date?
        var firstHalfMarathonEvidence:
            PrestigeRunEvidence?
        var firstMarathonEvidence:
            PrestigeRunEvidence?
        var firstThirtyKRunEvidence:
            PrestigeRunEvidence?
        var firstFiftyKRunEvidence:
            PrestigeRunEvidence?

        for workout in workouts where workout.workoutActivityType == .running {
            runningWorkoutCount += 1

            for threshold in runningWorkoutThresholds
            where runningWorkoutCountReachedAt[threshold] == nil &&
                    runningWorkoutCount >= threshold {
                runningWorkoutCountReachedAt[threshold] =
                    workout.endDate
            }

            let distance = workout.athlthDistanceMeters ?? 0
            guard distance > 0 else { continue }

            longestRunMeters = max(longestRunMeters, distance)
            cumulativeRunDistance += distance

            if firstFiveKDate == nil, distance >= 5_000 {
                firstFiveKDate = workout.endDate
            }

            if firstTenKDate == nil, distance >= 10_000 {
                firstTenKDate = workout.endDate
            }

            let wasUserEntered: Bool = {
                guard let value =
                        workout.metadata?[
                            HKMetadataKeyWasUserEntered
                        ]
                else {
                    return false
                }

                if let number =
                    value as? NSNumber {
                    return number.boolValue
                }

                if let bool =
                    value as? Bool {
                    return bool
                }

                return false
            }()

            let sourceBundleIdentifier =
                workout
                    .sourceRevision
                    .source
                    .bundleIdentifier
            let sourceName =
                workout
                    .sourceRevision
                    .source
                    .name

            let locationType =
                workout
                    .workoutActivities
                    .first?
                    .workoutConfiguration
                    .locationType
            let isIndoor: Bool?
            switch locationType {
            case .indoor:
                isIndoor = true
            case .outdoor:
                isIndoor = false
            default:
                isIndoor = nil
            }

            let prestigeEvidence =
                PrestigeRunEvidence(
                    workoutID:
                        workout.uuid,
                    distanceMeters:
                        distance,
                    durationSeconds:
                        workout.duration,
                    startedAt:
                        workout.startDate,
                    endedAt:
                        workout.endDate,
                    sourceBundleIdentifier:
                        sourceBundleIdentifier,
                    sourceName:
                        sourceName,
                    isIndoor:
                        isIndoor,
                    wasUserEntered:
                        wasUserEntered
                )

            let prestigeAverageSpeed =
                workout.duration > 0
                    ? distance /
                        workout.duration
                    : .infinity
            let prestigeElapsedSeconds =
                workout.endDate
                    .timeIntervalSince(
                        workout.startDate
                    )
            let prestigeEligible =
                !wasUserEntered &&
                workout.duration >= 20 * 60 &&
                prestigeElapsedSeconds > 0 &&
                abs(
                    prestigeElapsedSeconds -
                    workout.duration
                ) <= 10 * 60 &&
                prestigeAverageSpeed >= 0.4 &&
                prestigeAverageSpeed <= 8.0 &&
                !sourceBundleIdentifier
                    .isEmpty &&
                workout.endDate <=
                    Date().addingTimeInterval(
                        5 * 60
                    )

            // Gold running trophies require one real HealthKit workout.
            // Manually entered or implausible workout records are excluded.
            if firstHalfMarathonDate == nil,
               distance >= 21_097.5,
               prestigeEligible {
                firstHalfMarathonDate =
                    workout.endDate
                firstHalfMarathonEvidence =
                    prestigeEvidence
            }

            if firstThirtyKRunEvidence == nil,
               distance >= 30_000,
               prestigeEligible {
                firstThirtyKRunEvidence =
                    prestigeEvidence
            }

            if firstMarathonDate == nil,
               distance >= 42_195,
               prestigeEligible {
                firstMarathonDate =
                    workout.endDate
                firstMarathonEvidence =
                    prestigeEvidence
            }

            if firstFiftyKRunEvidence == nil,
               distance >= 50_000,
               prestigeEligible {
                firstFiftyKRunEvidence =
                    prestigeEvidence
            }

            for threshold in runThresholds
            where runningDistanceReachedAt[threshold] == nil &&
                    cumulativeRunDistance >= Double(threshold) {
                runningDistanceReachedAt[threshold] = workout.endDate
            }
        }

        let walkDistanceThresholds = [
            10_000,
            50_000,
            250_000,
            2_500_000
        ]
        let walkSessionThresholds = [
            10,
            50,
            150,
            1_000
        ]
        var walkingDistanceReachedAt: [Int: Date] = [:]
        var walkingWorkoutCountReachedAt: [Int: Date] = [:]
        var cumulativeWalkDistance = 0.0
        var walkingWorkoutCount = 0
        var longestWalkMeters = 0.0
        var firstFiveKWalkDate: Date?
        var firstTenKWalkDate: Date?

        for workout in workouts where workout.workoutActivityType == .walking {
            walkingWorkoutCount += 1

            for threshold in walkSessionThresholds
            where walkingWorkoutCountReachedAt[threshold] == nil &&
                    walkingWorkoutCount >= threshold {
                walkingWorkoutCountReachedAt[threshold] =
                    workout.endDate
            }

            let distance =
                workout.athlthDistanceMeters ?? 0
            guard distance > 0 else {
                continue
            }

            longestWalkMeters =
                max(
                    longestWalkMeters,
                    distance
                )
            cumulativeWalkDistance +=
                distance

            if firstFiveKWalkDate == nil,
               distance >= 5_000 {
                firstFiveKWalkDate =
                    workout.endDate
            }

            if firstTenKWalkDate == nil,
               distance >= 10_000 {
                firstTenKWalkDate =
                    workout.endDate
            }

            for threshold in walkDistanceThresholds
            where walkingDistanceReachedAt[threshold] == nil &&
                    cumulativeWalkDistance >= Double(threshold) {
                walkingDistanceReachedAt[threshold] =
                    workout.endDate
            }
        }

        let workoutDays = Array(
            Set(workouts.map { calendar.startOfDay(for: $0.startDate) })
        )
        .sorted()

        let streakThresholds = [3, 7, 14, 90]
        var workoutStreakReachedAt: [Int: Date] = [:]
        var longestStreak = 0
        var currentStreak = 0
        var previousDay: Date?

        for day in workoutDays {
            if let previousDay,
               calendar.dateComponents([.day], from: previousDay, to: day).day == 1 {
                currentStreak += 1
            } else {
                currentStreak = 1
            }

            longestStreak = max(longestStreak, currentStreak)

            for threshold in streakThresholds
            where workoutStreakReachedAt[threshold] == nil &&
                    currentStreak >= threshold {
                workoutStreakReachedAt[threshold] = day
            }

            previousDay = day
        }

        let historicalStart = calendar.date(
            from: DateComponents(year: 2000, month: 1, day: 1)
        ) ?? Date(timeIntervalSince1970: 946_684_800)
        let sleepByDay = try await sleepDurationsByWakeDay(
            startDate: historicalStart,
            endDate: Date()
        )
        let qualifyingSleepDays = sleepByDay
            .filter { $0.value >= 7 * 3_600 }
            .map(\.key)
            .sorted()

        let sleepThresholds = [
            7,
            30,
            100,
            730
        ]
        var qualifyingSleepNightsReachedAt: [Int: Date] = [:]

        for (index, day) in qualifyingSleepDays.enumerated() {
            let count = index + 1
            if sleepThresholds.contains(count) {
                qualifyingSleepNightsReachedAt[count] = day
            }
        }

        let snapshot = TrophyHealthSnapshot(
            workoutCount: workouts.count,
            workoutCountReachedAt: workoutCountReachedAt,
            totalRunningDistanceMeters: cumulativeRunDistance,
            runningDistanceReachedAt: runningDistanceReachedAt,
            runningWorkoutCount:
                runningWorkoutCount,
            runningWorkoutCountReachedAt:
                runningWorkoutCountReachedAt,
            maxWorkoutsInDay:
                maxWorkoutsInDay,
            workoutDayDensityReachedAt:
                workoutDayDensityReachedAt,
            maxWorkoutsInWeek:
                maxWorkoutsInWeek,
            workoutWeekDensityReachedAt:
                workoutWeekDensityReachedAt,
            longestRunMeters: longestRunMeters,
            firstFiveKDate: firstFiveKDate,
            firstTenKDate: firstTenKDate,
            firstHalfMarathonDate: firstHalfMarathonDate,
            firstMarathonDate: firstMarathonDate,
            firstHalfMarathonEvidence:
                firstHalfMarathonEvidence,
            firstMarathonEvidence:
                firstMarathonEvidence,
            firstThirtyKRunEvidence:
                firstThirtyKRunEvidence,
            firstFiftyKRunEvidence:
                firstFiftyKRunEvidence,
            walkingWorkoutCount: walkingWorkoutCount,
            walkingWorkoutCountReachedAt:
                walkingWorkoutCountReachedAt,
            totalWalkingDistanceMeters:
                cumulativeWalkDistance,
            walkingDistanceReachedAt:
                walkingDistanceReachedAt,
            longestWalkMeters:
                longestWalkMeters,
            firstFiveKWalkDate:
                firstFiveKWalkDate,
            firstTenKWalkDate:
                firstTenKWalkDate,
            longestWorkoutStreakDays: longestStreak,
            workoutStreakReachedAt: workoutStreakReachedAt,
            qualifyingSleepNights: qualifyingSleepDays.count,
            qualifyingSleepNightsReachedAt: qualifyingSleepNightsReachedAt
        )

        let generatedAt = Date()
        trophySnapshotCache = (
            snapshot,
            generatedAt
        )

        let latestWorkout = workouts.last
        trophyCacheLatestWorkoutID =
            latestWorkout?.uuid
        trophyCacheLatestWorkoutEnd =
            latestWorkout?.endDate
        trophyCacheLatestSleepDuration =
            sleep.totalAsleep

        let diskCache = TrophySnapshotDiskCache(
            snapshot: snapshot,
            generatedAt: generatedAt,
            latestWorkoutID: latestWorkout?.uuid,
            latestWorkoutEnd: latestWorkout?.endDate,
            latestSleepDuration: sleep.totalAsleep
        )

        if let data = try? JSONEncoder().encode(
            diskCache
        ) {
            UserDefaults.standard.set(
                data,
                forKey: trophySnapshotDiskKey
            )
        }

        return snapshot
    }

    /// Conservative hill check; GPS altitude is noisy, so require several
    /// good-accuracy samples and both climb and descent. This is independent
    /// of, and never substitutes for, the recorded ATHLTH work steps.
    private enum ATHLTHChallengeHillGPSPolicy {
        static func hasHillClimbs(
            _ route: [CLLocation],
            minimumRepetitions: Int,
            minimumClimbMeters: Double
        ) -> Bool {
            let good = route.filter {
                $0.verticalAccuracy >= 0 &&
                $0.verticalAccuracy <= 20 &&
                $0.altitude.isFinite
            }
            guard good.count >= 5 else { return false }

            var gain = 0.0
            var descent = 0.0
            for (previous, next) in zip(good, good.dropFirst()) {
                guard next.timestamp >= previous.timestamp,
                      next.timestamp.timeIntervalSince(previous.timestamp) <= 60
                else { continue }
                let delta = next.altitude - previous.altitude
                if delta > 2 { gain += delta }
                if delta < -2 { descent -= delta }
            }
            let required = ATHLTHChallengeHillThresholds.required(
                repetitions: minimumRepetitions,
                climbPerRepeatMeters: minimumClimbMeters
            )
            return gain >= required.gain && descent >= required.descent
        }
    }

    func challengeRunningEvidence(
        for result: WatchWorkoutResult,
        rules: ATHLTHChallengeRules
    ) async -> ChallengeRunningEvidence {
        let elapsedDuration = max(
            result.endedAt.timeIntervalSince(
                result.startedAt
            ),
            0
        )
        let movingDuration = max(result.duration, 0)
        let selectedDuration =
            rules.timeBasis == .elapsed
                ? elapsedDuration
                : movingDuration

        var route: [CLLocation] = []
        var workout: HKWorkout?

        if let workoutUUID =
                result.healthKitWorkoutUUID,
           let resolvedWorkout =
                try? await workoutForChallenge(
                    uuid: workoutUUID
                ) {
            workout = resolvedWorkout
            route =
                (try? await fetchRoute(
                    for: resolvedWorkout
                )) ?? []
        }

        let isIndoor =
            workout?.workoutActivities.first?
                .workoutConfiguration
                .locationType == .indoor
        let treadmillAllowed =
            rules.allowTreadmill ?? false

        if rules.runningFocus == .intervals,
           rules.runningVenueRaw != nil {
            let venue = rules.runningVenue
            if venue == .outdoor && isIndoor {
                return challengeEvidenceFailure(
                    result: result,
                    duration: selectedDuration,
                    routeMatch: nil,
                    reason: ATHLTHLocalization.choose(english: "This interval challenge requires an outdoor GPS workout.", norwegian: "Denne intervallutfordringen krever en GPS-økt ute.")
                )
            }
            if venue != .outdoor && !isIndoor {
                return challengeEvidenceFailure(
                    result: result,
                    duration: selectedDuration,
                    routeMatch: nil,
                    reason: ATHLTHLocalization.choose(english: "This interval challenge requires a verified indoor workout.", norwegian: "Denne intervallutfordringen krever en bekreftet økt inne.")
                )
            }
        }

        if isIndoor &&
            !treadmillAllowed {
            return challengeEvidenceFailure(
                result: result,
                duration: selectedDuration,
                routeMatch: nil,
                reason:
                    ATHLTHLocalization.choose(english: "Indoor treadmill runs are not allowed for this challenge.", norwegian: "Tredemølle er ikke tillatt i denne utfordringen.")
            )
        }

        if isIndoor &&
            rules.gpsRequired {
            return challengeEvidenceFailure(
                result: result,
                duration: selectedDuration,
                routeMatch: nil,
                reason:
                    ATHLTHLocalization.choose(english: "GPS verification is required, so an indoor treadmill run cannot qualify.", norwegian: "GPS-kontroll er påkrevd, så en tur på tredemølle teller ikke.")
            )
        }

        let routeNeeded =
            rules.gpsRequired ||
            rules.route != nil ||
            (rules.scoring == .farthestInTime &&
             (rules.runningFocus ?? .standard) == .standard)

        if routeNeeded &&
            route.count < 2 {
            return challengeEvidenceFailure(
                result: result,
                duration: selectedDuration,
                routeMatch: nil,
                reason:
                    ATHLTHLocalization.choose(english: "No qualifying GPS route was available for this attempt.", norwegian: "Forsøket mangler en gyldig GPS-rute.")
            )
        }

        var routeMatch: Double?

        if let requiredRoute = rules.route {
            routeMatch = routeMatchPercent(
                actualLocations: route,
                referenceCoordinates:
                    requiredRoute.coordinates
            )

            let requiredMatch =
                rules.minimumRouteMatchPercent ??
                90

            if (routeMatch ?? 0) <
                requiredMatch {
                return ChallengeRunningEvidence(
                    startedAt: result.startedAt,
                    endedAt: result.endedAt,
                    durationSeconds:
                        selectedDuration,
                    distanceMeters:
                        result.distanceMeters,
                    routeMatchPercent:
                        routeMatch,
                    score: 0,
                    detail: String(
                        format:
                            ATHLTHLocalization.choose(english: "%.0f%% route match", norwegian: "%.0f %% rutetreff"),
                        routeMatch ?? 0
                    ),
                    isEligible: false,
                    ineligibilityReason: String(
                        format:
                            ATHLTHLocalization.choose(english: "Route match %.0f%% · required %.0f%%.", norwegian: "Rutetreff %.0f %% · krav %.0f %%."),
                        routeMatch ?? 0,
                        requiredMatch
                    )
                )
            }

            if let tolerance =
                    rules.startFinishToleranceMeters,
               tolerance > 0,
               !challengeEndpointsMatch(
                   actualLocations: route,
                   referenceCoordinates:
                       requiredRoute.coordinates,
                   toleranceMeters: tolerance,
                   direction:
                       rules.routeDirection ??
                       .sameDirection
               ) {
                return challengeEvidenceFailure(
                    result: result,
                    duration: selectedDuration,
                    routeMatch: routeMatch,
                    reason:
                        ATHLTHLocalization.choose(english: "Start or finish was outside the allowed \(Int(tolerance)) m tolerance.", norwegian: "Start eller mål var utenfor grensen på \(Int(tolerance)) m.")
                )
            }
        }

        if let focus = rules.runningFocus,
           focus != .standard {
            // These challenges require a completed ATHLTH structured session
            // with measured per-step data. A generic Apple Health workout has
            // only whole-workout totals and must NEVER be scored as intervals.
            guard let templateID = rules.runningTemplateID,
                  let work = ATHLTHChallengeRunningWorkPolicy.measuredWork(
                      from: result,
                      expectedTemplateID: templateID,
                      minimumRepetitions: rules.runningMinimumRepetitions ?? 1
                  ) else {
                return challengeEvidenceFailure(
                    result: result,
                    duration: selectedDuration,
                    routeMatch: routeMatch,
                    reason: ATHLTHLocalization.choose(english: "Completed ATHLTH structured work intervals are required. Warmup and cooldown are not counted.", norwegian: "Fullførte intervalldrag i ATHLTH er påkrevd. Oppvarming og nedjogging teller ikke.")
                )
            }

            if focus == .hills &&
                !ATHLTHChallengeHillGPSPolicy.hasHillClimbs(
                    route,
                    minimumRepetitions: rules.runningMinimumRepetitions ?? 1,
                    minimumClimbMeters: rules.hillMinimumClimbMeters ?? 8
                ) {
                return challengeEvidenceFailure(
                    result: result,
                    duration: selectedDuration,
                    routeMatch: routeMatch,
                    reason: ATHLTHLocalization.choose(english: "Not enough GPS-measured climbing and descending for the required hill repeats.", norwegian: "For lite stigning og fall målt med GPS til bakkedragene som kreves.")
                )
            }

            let comparison = rules.runningComparison ?? .fastestWork
            let score: Double
            let detail: String
            switch comparison {
            case .fastestWork:
                score = work.seconds
                detail = "\(challengeClock(work.seconds)) work · \(work.count) reps"
            case .mostWorkDistance:
                score = work.meters
                detail = String(format: "%.2f km work · %d reps",
                                work.meters / 1_000, work.count)
            case .completedRepeats:
                score = Double(work.count)
                detail = ATHLTHLocalization.choose(english: "\(work.count) completed work reps", norwegian: "\(work.count) fullførte drag")
            }
            return ChallengeRunningEvidence(
                startedAt: result.startedAt,
                endedAt: result.endedAt,
                durationSeconds: work.seconds,
                distanceMeters: work.meters,
                routeMatchPercent: routeMatch,
                score: score,
                detail: detail,
                isEligible: true,
                ineligibilityReason: nil
            )
        }

        switch rules.scoring {
        case .fastestDistance:
            guard let target =
                    rules.targetDistanceMeters,
                  target > 0
            else {
                return challengeEvidenceFailure(
                    result: result,
                    duration: selectedDuration,
                    routeMatch: routeMatch,
                    reason:
                        ATHLTHLocalization.choose(english: "This challenge has no valid target distance.", norwegian: "Utfordringen har ingen gyldig måldistanse.")
                )
            }

            if let tolerancePercent =
                    rules.distanceTolerancePercent {
                let tolerance =
                    target *
                    max(
                        min(
                            tolerancePercent,
                            25
                        ),
                        0
                    ) /
                    100
                let lower =
                    max(target - tolerance, 0)
                let upper =
                    target + tolerance

                guard
                    result.distanceMeters >= lower &&
                    result.distanceMeters <= upper
                else {
                    return challengeEvidenceFailure(
                        result: result,
                        duration:
                            selectedDuration,
                        routeMatch:
                            routeMatch,
                        reason: String(
                            format:
                                ATHLTHLocalization.choose(english: "%.2f km completed · allowed %.2f–%.2f km.", norwegian: "%.2f km fullført · tillatt %.2f–%.2f km."),
                            result.distanceMeters /
                                1_000,
                            lower / 1_000,
                            upper / 1_000
                        )
                    )
                }
            } else {
                // Legacy challenges keep the original minimum-distance
                // behaviour unless they were created with tolerance rules.
                guard result.distanceMeters >=
                        target
                else {
                    return challengeEvidenceFailure(
                        result: result,
                        duration:
                            selectedDuration,
                        routeMatch:
                            routeMatch,
                        reason: String(
                            format:
                                ATHLTHLocalization.choose(english: "%.2f km completed · %.2f km required.", norwegian: "%.2f km fullført · krav %.2f km."),
                            result.distanceMeters /
                                1_000,
                            target / 1_000
                        )
                    )
                }
            }

            let qualifyingDuration:
                TimeInterval

            if route.count >= 2 {
                guard let segmentDuration =
                        fastestSegmentDuration(
                            in: route,
                            targetDistance: target
                        )
                else {
                    return challengeEvidenceFailure(
                        result: result,
                        duration:
                            selectedDuration,
                        routeMatch:
                            routeMatch,
                        reason:
                            ATHLTHLocalization.choose(english: "ATHLTH could not verify the target distance from the GPS track.", norwegian: "ATHLTH kunne ikke bekrefte måldistansen fra GPS-sporet.")
                    )
                }

                qualifyingDuration =
                    segmentDuration
            } else if
                !rules.gpsRequired {
                // Apple Health/Watch distance can qualify without a route
                // when GPS is optional. This is what enables treadmill use.
                qualifyingDuration =
                    selectedDuration
            } else {
                return challengeEvidenceFailure(
                    result: result,
                    duration:
                        selectedDuration,
                    routeMatch:
                        routeMatch,
                    reason:
                        ATHLTHLocalization.choose(english: "GPS verification is required for this attempt.", norwegian: "Forsøket krever GPS-kontroll.")
                )
            }

            return ChallengeRunningEvidence(
                startedAt: result.startedAt,
                endedAt: result.endedAt,
                durationSeconds:
                    qualifyingDuration,
                distanceMeters: target,
                routeMatchPercent:
                    routeMatch,
                score: qualifyingDuration,
                detail:
                    "\(challengeClock(qualifyingDuration)) · \(String(format: "%.2f", target / 1_000)) km",
                isEligible: true,
                ineligibilityReason: nil
            )

        case .fastestRoute:
            guard rules.route != nil else {
                return challengeEvidenceFailure(
                    result: result,
                    duration: selectedDuration,
                    routeMatch: routeMatch,
                    reason:
                        ATHLTHLocalization.choose(english: "A specific route is required for this challenge.", norwegian: "Utfordringen krever en bestemt rute.")
                )
            }

            return ChallengeRunningEvidence(
                startedAt: result.startedAt,
                endedAt: result.endedAt,
                durationSeconds:
                    selectedDuration,
                distanceMeters:
                    result.distanceMeters,
                routeMatchPercent:
                    routeMatch,
                score: selectedDuration,
                detail:
                    "\(challengeClock(selectedDuration)) · \(String(format: "%.0f%%", routeMatch ?? 0)) route match",
                isEligible: true,
                ineligibilityReason: nil
            )

        case .farthestInTime:
            guard let targetDuration =
                    rules.targetDurationSeconds,
                  targetDuration > 0
            else {
                return challengeEvidenceFailure(
                    result: result,
                    duration: selectedDuration,
                    routeMatch: routeMatch,
                    reason:
                        ATHLTHLocalization.choose(english: "This challenge has no valid time target.", norwegian: "Utfordringen har ikke noe gyldig tidsmål.")
                )
            }

            guard let distance =
                    maximumRouteDistance(
                        in: route,
                        within: targetDuration
                    )
            else {
                return challengeEvidenceFailure(
                    result: result,
                    duration: selectedDuration,
                    routeMatch: routeMatch,
                    reason:
                        ATHLTHLocalization.choose(english: "ATHLTH could not verify distance inside the required time window.", norwegian: "ATHLTH kunne ikke bekrefte distansen innenfor tidskravet.")
                )
            }

            return ChallengeRunningEvidence(
                startedAt: result.startedAt,
                endedAt: result.endedAt,
                durationSeconds:
                    targetDuration,
                distanceMeters: distance,
                routeMatchPercent:
                    routeMatch,
                score: distance,
                detail:
                    "\(String(format: "%.2f km", distance / 1_000)) in \(challengeClock(targetDuration))",
                isEligible: true,
                ineligibilityReason: nil
            )

        case .mostDistance:
            return ChallengeRunningEvidence(
                startedAt: result.startedAt,
                endedAt: result.endedAt,
                durationSeconds:
                    selectedDuration,
                distanceMeters:
                    result.distanceMeters,
                routeMatchPercent:
                    routeMatch,
                score:
                    result.distanceMeters,
                detail: String(
                    format:
                        "%.2f km",
                    result.distanceMeters /
                        1_000
                ),
                isEligible: true,
                ineligibilityReason: nil
            )

        case .heaviestWeight,
                .mostReps,
                .exerciseVolume,
                .workoutVolume,
                .heartRateZoneTime:
            return challengeEvidenceFailure(
                result: result,
                duration: selectedDuration,
                routeMatch: routeMatch,
                reason:
                    ATHLTHLocalization.choose(english: "This is not a running scoring rule.", norwegian: "Dette er ikke en poengregel for løping.")
            )
        }
    }

    func challengeHeartRateEvidence(
        workoutID: UUID,
        rules: ATHLTHChallengeRules,
        maximumHeartRateBPM: Int
    ) async -> ChallengeHeartRateEvidence? {
        guard maximumHeartRateBPM >= 80,
              maximumHeartRateBPM <= 250,
              let workout =
                try? await workoutForChallenge(
                    uuid: workoutID
                ),
              let type =
                HKObjectType.quantityType(
                    forIdentifier: .heartRate
                )
        else {
            return nil
        }

        let predicate =
            HKQuery.predicateForObjects(from: workout)
        let sort = NSSortDescriptor(
            key: HKSampleSortIdentifierStartDate,
            ascending: true
        )

        let samples: [HKQuantitySample]

        do {
            samples =
                try await withCheckedThrowingContinuation {
                    (
                        continuation:
                            CheckedContinuation<
                                [HKQuantitySample],
                                Error
                            >
                    ) in
                    let query = HKSampleQuery(
                        sampleType: type,
                        predicate: predicate,
                        limit: HKObjectQueryNoLimit,
                        sortDescriptors: [sort]
                    ) { _, values, error in
                        if let error {
                            continuation.resume(
                                throwing: error
                            )
                        } else {
                            continuation.resume(
                                returning:
                                    values
                                        as? [HKQuantitySample]
                                        ?? []
                            )
                        }
                    }

                    healthStore.execute(query)
                }
        } catch {
            return nil
        }

        guard samples.count >= 2 else {
            return nil
        }

        let unit =
            HKUnit.count()
                .unitDivided(by: .minute())
        let zone = min(
            max(rules.heartRateZone ?? 5, 1),
            5
        )

        let lowerFraction: Double
        let upperFraction: Double?

        switch zone {
        case 1:
            lowerFraction = 0.50
            upperFraction = 0.60
        case 2:
            lowerFraction = 0.60
            upperFraction = 0.70
        case 3:
            lowerFraction = 0.70
            upperFraction = 0.80
        case 4:
            lowerFraction = 0.80
            upperFraction = 0.90
        default:
            lowerFraction = 0.90
            upperFraction = nil
        }

        let minimumBPM =
            Double(maximumHeartRateBPM) *
            lowerFraction
        let maximumBPM =
            upperFraction.map {
                Double(maximumHeartRateBPM) * $0
            }

        let values = samples.compactMap { sample -> Double? in
            guard let value =
                    Self.safeDoubleValue(
                        sample.quantity,
                        unit: unit
                    ),
                  value.isFinite,
                  value >= 30,
                  value <= 260
            else {
                return nil
            }

            return value
        }

        guard !values.isEmpty else {
            return nil
        }

        var zoneSeconds: TimeInterval = 0
        var coveredSeconds: TimeInterval = 0

        for index in samples.indices {
            guard let bpm =
                    Self.safeDoubleValue(
                        samples[index].quantity,
                        unit: unit
                    ),
                  bpm.isFinite,
                  bpm >= 30,
                  bpm <= 260
            else {
                continue
            }

            let sampleDate =
                samples[index].startDate
            let nextDate: Date

            if index + 1 < samples.count {
                nextDate =
                    samples[index + 1].startDate
            } else {
                nextDate = min(
                    workout.endDate,
                    sampleDate.addingTimeInterval(5)
                )
            }

            // Cap every sample interval so sensor dropouts cannot
            // artificially add long blocks of zone time.
            let interval = min(
                max(
                    nextDate.timeIntervalSince(
                        sampleDate
                    ),
                    0
                ),
                15
            )

            guard interval > 0 else {
                continue
            }

            coveredSeconds += interval

            let isInZone =
                bpm >= minimumBPM &&
                (
                    maximumBPM == nil ||
                    bpm < maximumBPM!
                )

            if isInZone {
                zoneSeconds += interval
            }
        }

        // Require enough real HR coverage to treat the workout as
        // verified rather than extrapolating from a handful of samples.
        guard coveredSeconds >= 30 else {
            return nil
        }

        let average =
            values.reduce(0, +) /
            Double(values.count)
        let peak = values.max()

        var detail =
            ATHLTHLocalization.choose(english: "\(challengeClock(zoneSeconds)) in Zone \(zone)", norwegian: "\(challengeClock(zoneSeconds)) i sone \(zone)")

        if let peak {
            detail +=
                " · peak \(Int(peak.rounded())) bpm"
        }

        return ChallengeHeartRateEvidence(
            startedAt: workout.startDate,
            endedAt: workout.endDate,
            zone: zone,
            zoneTimeSeconds: zoneSeconds,
            averageHeartRateBPM: average,
            peakHeartRateBPM: peak,
            score: zoneSeconds,
            detail: detail,
            isEligible: true,
            ineligibilityReason: nil
        )
    }

    func groupChallengeRouteMatchPercent(
        workoutID: UUID,
        referenceCoordinates: [RouteCoordinate],
        toleranceMeters: Double
    ) async -> Double? {
        guard referenceCoordinates.count >= 2,
              let workout = try? await workoutForChallenge(
                uuid: workoutID
              ),
              let route = try? await fetchRoute(
                for: workout
              ),
              route.count >= 2
        else {
            return nil
        }

        let actual = route.filter {
            $0.horizontalAccuracy >= 0 &&
            $0.horizontalAccuracy <= 65
        }

        guard actual.count >= 2 else {
            return nil
        }

        let references = referenceCoordinates.map {
            CLLocation(
                latitude: $0.latitude,
                longitude: $0.longitude
            )
        }

        let sampleStep = max(
            references.count / 100,
            1
        )
        let samples = stride(
            from: 0,
            to: references.count,
            by: sampleStep
        ).map { references[$0] }

        guard !samples.isEmpty else {
            return nil
        }

        let tolerance = min(
            max(toleranceMeters, 25),
            1_000
        )
        let matched = samples.reduce(0) {
            count,
            reference in

            let nearest = actual.lazy
                .map {
                    $0.distance(from: reference)
                }
                .min()
                ?? .greatestFiniteMagnitude

            return count +
                (nearest <= tolerance ? 1 : 0)
        }

        return Double(matched) /
            Double(samples.count) *
            100
    }

    func groupChallengeFastestSegmentDuration(
        workoutID: UUID,
        targetDistanceMeters: Double
    ) async -> TimeInterval? {
        guard targetDistanceMeters > 0,
              let workout = try? await workoutForChallenge(
                uuid: workoutID
              ),
              let route = try? await fetchRoute(
                for: workout
              ),
              route.count >= 2
        else {
            return nil
        }

        return fastestSegmentDuration(
            in: route,
            targetDistance: targetDistanceMeters
        )
    }

    func profilePerformanceStats(
        forceRefresh: Bool = false
    ) async throws -> ProfilePerformanceStats {
        if !forceRefresh,
           let cached = profilePerformanceCache,
           Date().timeIntervalSince(cached.generatedAt) < 600 {
            return cached.stats
        }

        let allWorkouts = try await fetchAllWorkoutsCached(
            forceRefresh: forceRefresh
        )
        let workoutsByDate = allWorkouts.sorted { $0.startDate < $1.startDate }

        let longestWorkout = allWorkouts.max { lhs, rhs in
            lhs.duration < rhs.duration
        }

        let longestDistanceWorkout = allWorkouts
            .filter { ($0.athlthDistanceMeters ?? 0) > 0 }
            .max { lhs, rhs in
                (lhs.athlthDistanceMeters ?? 0) <
                (rhs.athlthDistanceMeters ?? 0)
            }

        let runningWorkouts = workoutsByDate.filter {
            $0.workoutActivityType == .running &&
            ($0.athlthDistanceMeters ?? 0) > 0
        }

        let longestRun = runningWorkouts.max { lhs, rhs in
            (lhs.athlthDistanceMeters ?? 0) <
            (rhs.athlthDistanceMeters ?? 0)
        }

        let totalRunningDistance = runningWorkouts.reduce(0.0) { partial, workout in
            partial + (workout.athlthDistanceMeters ?? 0)
        }

        let runningPerformance =
            await runningRoutePerformanceEntries(
                for: runningWorkouts
            )

        func bestRecord(
            distanceMeters: Double,
            duration: (RunningRoutePerformanceEntry) -> TimeInterval?
        ) -> TimedDistancePerformanceRecord? {
            runningPerformance
                .compactMap { entry -> TimedDistancePerformanceRecord? in
                    guard let value = duration(entry) else {
                        return nil
                    }

                    return TimedDistancePerformanceRecord(
                        distanceMeters: distanceMeters,
                        duration: value,
                        date: entry.startDate,
                        workoutID: entry.workoutID
                    )
                }
                .min { $0.duration < $1.duration }
        }

        let fastestOneK = bestRecord(
            distanceMeters: 1_000,
            duration: { $0.fastestOneK }
        )
        let fastestFiveK = bestRecord(
            distanceMeters: 5_000,
            duration: { $0.fastestFiveK }
        )
        let fastestMarathon = bestRecord(
            distanceMeters: 42_195,
            duration: { $0.fastestMarathon }
        )

        let stats = ProfilePerformanceStats(
            fastestOneKilometer: fastestOneK,
            fastestFiveKilometers: fastestFiveK,
            fastestMarathon: fastestMarathon,
            longestWorkoutDuration: longestWorkout?.duration,
            longestWorkoutDate: longestWorkout?.startDate,
            longestWorkoutActivity: longestWorkout.map {
                WorkoutActivity(healthKitType: $0.workoutActivityType)
            },
            longestWorkoutDistanceMeters: longestDistanceWorkout?.athlthDistanceMeters,
            longestWorkoutDistanceDate: longestDistanceWorkout?.startDate,
            longestWorkoutDistanceActivity: longestDistanceWorkout.map {
                WorkoutActivity(healthKitType: $0.workoutActivityType)
            },
            longestRunMeters: longestRun?.athlthDistanceMeters,
            longestRunDate: longestRun?.startDate,
            totalWorkoutCount: allWorkouts.count,
            totalTrainingDuration: allWorkouts.reduce(0) { $0 + $1.duration },
            totalRunningDistanceMeters: totalRunningDistance
        )

        profilePerformanceCache = (stats, Date())
        return stats
    }

    func performanceWorkoutHistory(
        forceRefresh: Bool = false
    ) async throws -> [WorkoutSummary] {
        let workouts =
            try await fetchAllWorkoutsCached(
                forceRefresh:
                    forceRefresh
            )

        return workouts.map(
            WorkoutSummary.init
        )
    }

    /// Historical personal bests earned *at the date of this run*.
    /// Reuses the same accepted HealthKit workouts and cached, route-verified
    /// segment times as the Profile records screen.
    func runningAchievements(
        for workoutID: UUID
    ) async -> [ATHLTHRunningAchievement] {
        guard integrationEnabled,
              let allWorkouts = try? await fetchAllWorkoutsCached(),
              let current = allWorkouts.first(where: {
                  $0.uuid == workoutID &&
                  $0.workoutActivityType == .running &&
                  $0.metadata?[HKMetadataKeyWasUserEntered] as? Bool != true
              })
        else { return [] }

        let older = allWorkouts.filter {
            $0.workoutActivityType == .running &&
            $0.startDate < current.startDate &&
            $0.metadata?[HKMetadataKeyWasUserEntered] as? Bool != true
        }
        guard !older.isEmpty else { return [] }

        var records: [ATHLTHRunningAchievement] = []

        // Distance is measured by HealthKit and is compared only with runs
        // completed before this workout, never with future runs.
        let earlierLongest = older.compactMap(\.athlthDistanceMeters)
            .filter { $0.isFinite && $0 >= 1_000 }
            .max()
        if let record = ATHLTHRunningAchievementPolicy.longestRun(
            currentMeters: current.athlthDistanceMeters,
            previousBestMeters: earlierLongest
        ) {
            records.append(record)
        }

        // Calling this with the full accepted running population retains the
        // integrity of HealthKitManager's account-wide GPS performance cache.
        let routeCandidates = allWorkouts.filter {
            $0.workoutActivityType == .running &&
            $0.metadata?[HKMetadataKeyWasUserEntered] as? Bool != true &&
            ($0.athlthDistanceMeters ?? 0) >= 400
        }
        let entries = await runningRoutePerformanceEntries(for: routeCandidates)
        if let measured = entries.first(where: { $0.workoutID == workoutID }),
           measured.routeAvailable {
            let previous = entries.filter {
                $0.startDate < current.startDate
            }
            if let record = ATHLTHRunningAchievementPolicy.fasterTime(
                kind: .fastestKilometer,
                current: measured.fastestOneK,
                previousBest: previous.compactMap(\.fastestOneK).min(),
                allowedRange: 150...1_200
            ) {
                records.append(record)
            }
            if let record = ATHLTHRunningAchievementPolicy.fasterTime(
                kind: .fastestFiveKilometers,
                current: measured.fastestFiveK,
                previousBest: previous.compactMap(\.fastestFiveK).min(),
                allowedRange: 750...9_000
            ) {
                records.append(record)
            }
        }

        // A peak pulse is an observation, not an indication of improved
        // fitness. Only compare actual per-workout statistics when present.
        if let heartRateType = HKObjectType.quantityType(forIdentifier: .heartRate) {
            let unit = HKUnit.count().unitDivided(by: .minute())
            func measuredMaximum(_ workout: HKWorkout) -> Double? {
                guard let quantity = workout.statistics(for: heartRateType)?
                    .maximumQuantity(),
                      let value = Self.safeDoubleValue(quantity, unit: unit),
                      (40...240).contains(value)
                else { return nil }
                return value
            }
            let previousValues = older.compactMap(measuredMaximum)
            if previousValues.count >= 2,
               let record = ATHLTHRunningAchievementPolicy.maximumHeartRate(
                    currentBPM: measuredMaximum(current),
                    previousMaximumBPM: previousValues.max()
               ) {
                records.append(record)
            }
        }

        return ATHLTHRunningAchievementPolicy.top(records, limit: 5)
    }

    func personalRecords(
        forceRefresh: Bool = false
    ) async throws -> [HealthPersonalRecord] {
        if !forceRefresh,
           let cached = personalRecordsCache,
           Date().timeIntervalSince(cached.generatedAt) < 600 {
            return cached.records
        }

        let workouts = try await fetchAllWorkoutsCached(
            forceRefresh: forceRefresh
        )
        var records: [HealthPersonalRecord] = []

        if let workout = workouts
            .filter({ $0.workoutActivityType == .running && $0.athlthDistanceMeters != nil })
            .max(by: {
                ($0.athlthDistanceMeters ?? 0) <
                ($1.athlthDistanceMeters ?? 0)
            }),
           let distance = workout.athlthDistanceMeters,
           distance > 0 {
            records.append(
                HealthPersonalRecord(
                    kind: .longestRun,
                    value: distance,
                    date: workout.startDate
                )
            )
        }

        let timedRunningTargets: [(HealthPersonalRecordKind, Double)] = [
            (.fastest400M, 400),
            (.fastest800M, 800),
            (.fastest1K, 1_000),
            (.fastestMile, 1_609.344),
            (.fastest3K, 3_000),
            (.fastest5K, 5_000),
            (.fastest10K, 10_000),
            (.fastest15K, 15_000),
            (.fastest10Mile, 16_093.44),
            (.fastestHalfMarathon, 21_097.5),
            (.fastestMarathon, 42_195)
        ]

        var fastestRunningRecords:
            [HealthPersonalRecordKind: (duration: TimeInterval, date: Date)] = [:]

        let runningWorkouts = workouts.filter {
            $0.workoutActivityType == .running &&
            ($0.athlthDistanceMeters ?? 0) >= 400
        }

        let runningPerformance =
            await runningRoutePerformanceEntries(
                for: runningWorkouts
            )

        func appendBestPace(
            _ kind: HealthPersonalRecordKind,
            candidates: [(pace: Double, date: Date)]
        ) {
            guard let best = candidates
                .filter({ $0.pace.isFinite && $0.pace >= 150 && $0.pace <= 1_200 })
                .min(by: { $0.pace < $1.pace })
            else { return }
            records.append(HealthPersonalRecord(
                kind: kind, value: best.pace, date: best.date
            ))
        }

        appendBestPace(
            .bestRunningAveragePace,
            candidates: runningWorkouts.compactMap { workout in
                guard workout.metadata?[HKMetadataKeyWasUserEntered] as? Bool != true,
                      let meters = workout.athlthDistanceMeters,
                      meters >= 1_000,
                      workout.duration >= 180
                else { return nil }
                return (workout.duration * 1_000 / meters, workout.startDate)
            }
        )
        appendBestPace(
            .fastestFiveMinutePace,
            candidates: runningPerformance.compactMap { entry in
                guard let pace = entry.fastestFiveMinutePace else { return nil }
                return (pace, entry.startDate)
            }
        )
        appendBestPace(
            .fastestTenMinutePace,
            candidates: runningPerformance.compactMap { entry in
                guard let pace = entry.fastestTenMinutePace else { return nil }
                return (pace, entry.startDate)
            }
        )
        if let bestAscent = runningPerformance
            .compactMap({ entry -> (meters: Double, date: Date)? in
                guard let value = entry.ascentMeters, value > 0 else { return nil }
                return (value, entry.startDate)
            })
            .max(by: { $0.meters < $1.meters }) {
            records.append(HealthPersonalRecord(
                kind: .mostRunningElevationGain,
                value: bestAscent.meters,
                date: bestAscent.date
            ))
        }

        for entry in runningPerformance {
            for (kind, _) in timedRunningTargets {
                guard let duration =
                        entry.duration(for: kind)
                else {
                    continue
                }

                if let existing =
                        fastestRunningRecords[kind] {
                    if duration < existing.duration {
                        fastestRunningRecords[kind] = (
                            duration,
                            entry.startDate
                        )
                    }
                } else {
                    fastestRunningRecords[kind] = (
                        duration,
                        entry.startDate
                    )
                }
            }
        }

        for (kind, _) in timedRunningTargets {
            guard let record = fastestRunningRecords[kind] else {
                continue
            }

            records.append(
                HealthPersonalRecord(
                    kind: kind,
                    value: record.duration,
                    date: record.date
                )
            )
        }

        if let workout = workouts
            .filter({ $0.workoutActivityType == .cycling && $0.athlthDistanceMeters != nil })
            .max(by: {
                ($0.athlthDistanceMeters ?? 0) <
                ($1.athlthDistanceMeters ?? 0)
            }),
           let distance = workout.athlthDistanceMeters,
           distance > 0 {
            records.append(
                HealthPersonalRecord(
                    kind: .longestRide,
                    value: distance,
                    date: workout.startDate
                )
            )
        }

        let walkingPaces: [(pace: Double, date: Date)] =
            workouts.compactMap { workout in
                guard workout.workoutActivityType == .walking,
                      workout.metadata?[HKMetadataKeyWasUserEntered] as? Bool != true,
                      let meters = workout.athlthDistanceMeters,
                      meters >= 1_000,
                      workout.duration >= 300
                else { return nil }
                return (workout.duration * 1_000 / meters, workout.startDate)
            }
        appendBestPace(.bestWalkingAveragePace, candidates: walkingPaces)

        if let workout = workouts
            .filter({
                ($0.workoutActivityType == .walking || $0.workoutActivityType == .hiking) &&
                $0.athlthDistanceMeters != nil
            })
            .max(by: {
                ($0.athlthDistanceMeters ?? 0) <
                ($1.athlthDistanceMeters ?? 0)
            }),
           let distance = workout.athlthDistanceMeters,
           distance > 0 {
            records.append(
                HealthPersonalRecord(
                    kind: .longestWalkOrHike,
                    value: distance,
                    date: workout.startDate
                )
            )
        }

        if let workout = workouts
            .filter({
                $0.workoutActivityType == .swimming &&
                $0.athlthDistanceMeters != nil
            })
            .max(by: {
                ($0.athlthDistanceMeters ?? 0) <
                ($1.athlthDistanceMeters ?? 0)
            }),
           let distance = workout.athlthDistanceMeters,
           distance > 0 {
            records.append(
                HealthPersonalRecord(
                    kind: .longestSwim,
                    value: distance,
                    date: workout.startDate
                )
            )
        }

        if let workout = workouts.max(by: { $0.duration < $1.duration }),
           workout.duration > 0 {
            records.append(
                HealthPersonalRecord(
                    kind: .longestWorkout,
                    value: workout.duration,
                    date: workout.startDate
                )
            )
        }

        func appendLongestDurationRecord(
            _ kind: HealthPersonalRecordKind,
            activities: Set<HKWorkoutActivityType>
        ) {
            let matchingWorkouts =
                workouts.filter {
                    activities.contains(
                        $0.workoutActivityType
                    )
                }

            guard let workout =
                    matchingWorkouts.max(
                        by: {
                            $0.duration <
                            $1.duration
                        }
                    )
            else {
                return
            }

            guard workout.duration > 0 else {
                return
            }

            records.append(
                HealthPersonalRecord(
                    kind: kind,
                    value: workout.duration,
                    date: workout.startDate
                )
            )
        }

        // A manually entered workout can carry a user-provided duration.
        // Do not present that as an automatically verified running PR.
        if let longestMeasuredRun = workouts
            .filter({
                $0.workoutActivityType == .running &&
                $0.metadata?[HKMetadataKeyWasUserEntered] as? Bool != true &&
                $0.duration > 0
            })
            .max(by: { $0.duration < $1.duration }) {
            records.append(
                HealthPersonalRecord(
                    kind: .longestRunningDuration,
                    value: longestMeasuredRun.duration,
                    date: longestMeasuredRun.startDate
                )
            )
        }
        appendLongestDurationRecord(
            .longestStrengthWorkout,
            activities: [
                .traditionalStrengthTraining,
                .functionalStrengthTraining
            ]
        )
        appendLongestDurationRecord(
            .longestHIITWorkout,
            activities: [
                .highIntensityIntervalTraining
            ]
        )
        appendLongestDurationRecord(
            .longestRowingWorkout,
            activities: [.rowing]
        )
        appendLongestDurationRecord(
            .longestEllipticalWorkout,
            activities: [.elliptical]
        )
        appendLongestDurationRecord(
            .longestStairClimbingWorkout,
            activities: [.stairClimbing]
        )
        appendLongestDurationRecord(
            .longestYogaWorkout,
            activities: [.yoga]
        )
        appendLongestDurationRecord(
            .longestCoreWorkout,
            activities: [.coreTraining]
        )

        if let activeEnergyType =
                HKObjectType.quantityType(
                    forIdentifier:
                        .activeEnergyBurned
                ),
           let record = workouts.compactMap({
                workout ->
                    (
                        workout: HKWorkout,
                        calories: Double
                    )? in

                guard let quantity =
                        workout.statistics(
                            for: activeEnergyType
                        )?.sumQuantity(),
                      let calories =
                        Self.safeDoubleValue(
                            quantity,
                            unit: .kilocalorie()
                        )
                else {
                    return nil
                }

                return (
                    workout: workout,
                    calories: calories
                )
           }).max(by: {
                $0.calories < $1.calories
           }),
           record.calories > 0 {
            records.append(
                HealthPersonalRecord(
                    kind: .mostActiveCalories,
                    value: record.calories,
                    date: record.workout.startDate
                )
            )
        }

        if let stepType =
                HKObjectType.quantityType(
                    forIdentifier: .stepCount
                ),
           let record =
                workouts
                    .compactMap({
                        workout ->
                            (
                                workout: HKWorkout,
                                steps: Double
                            )? in

                        guard let quantity =
                                workout.statistics(
                                    for: stepType
                                )?.sumQuantity(),
                              let steps =
                                Self.safeDoubleValue(
                                    quantity,
                                    unit: .count()
                                ),
                              steps > 0
                        else {
                            return nil
                        }

                        return (
                            workout: workout,
                            steps: steps
                        )
                    })
                    .max(
                        by: {
                            $0.steps <
                            $1.steps
                        }
                    ) {
            records.append(
                HealthPersonalRecord(
                    kind: .mostStepsInWorkout,
                    value: record.steps,
                    date: record.workout.startDate
                )
            )
        }

        // What each record had to beat: the best result that is older.
        func earlier(_ record: HealthPersonalRecord, _ activities: Set<HKWorkoutActivityType>?) -> [HKWorkout] {
            workouts.filter { workout in
                guard workout.startDate < record.date else { return false }
                return activities?.contains(workout.workoutActivityType) ?? true
            }
        }
        func distance(_ record: HealthPersonalRecord, _ activities: Set<HKWorkoutActivityType>) -> Double? {
            earlier(record, activities).compactMap(\.athlthDistanceMeters).max()
        }
        func duration(_ record: HealthPersonalRecord, _ activities: Set<HKWorkoutActivityType>?) -> Double? {
            earlier(record, activities).map(\.duration).max()
        }
        func measured(_ workout: HKWorkout) -> Bool {
            workout.metadata?[HKMetadataKeyWasUserEntered] as? Bool != true
        }
        func pace(_ record: HealthPersonalRecord, _ activity: HKWorkoutActivityType, minimum: TimeInterval) -> Double? {
            let values = earlier(record, [activity]).compactMap { workout -> Double? in
                guard measured(workout), let meters = workout.athlthDistanceMeters,
                      meters >= 1_000, workout.duration >= minimum else { return nil }
                return workout.duration * 1_000 / meters
            }
            return values.filter { (150...1_200).contains($0) }.min()
        }
        func total(_ record: HealthPersonalRecord, _ identifier: HKQuantityTypeIdentifier, _ unit: HKUnit) -> Double? {
            guard let type = HKObjectType.quantityType(forIdentifier: identifier) else { return nil }
            let values = earlier(record, nil).compactMap { workout -> Double? in
                guard let quantity = workout.statistics(for: type)?.sumQuantity() else { return nil }
                return Self.safeDoubleValue(quantity, unit: unit)
            }
            return values.max()
        }
        func previousBest(_ record: HealthPersonalRecord) -> Double? {
            let routes = runningPerformance.filter { $0.startDate < record.date }
            switch record.kind {
            case .fastest400M, .fastest800M, .fastest1K, .fastestMile, .fastest3K, .fastest5K, .fastest10K,
                 .fastest15K, .fastest10Mile, .fastestHalfMarathon, .fastestMarathon:
                return routes.compactMap { $0.duration(for: record.kind) }.min()
            case .fastestFiveMinutePace:
                return routes.compactMap(\.fastestFiveMinutePace).filter { (150...1_200).contains($0) }.min()
            case .fastestTenMinutePace:
                return routes.compactMap(\.fastestTenMinutePace).filter { (150...1_200).contains($0) }.min()
            case .mostRunningElevationGain:
                return routes.compactMap(\.ascentMeters).max()
            case .bestRunningAveragePace: return pace(record, .running, minimum: 180)
            case .bestWalkingAveragePace: return pace(record, .walking, minimum: 300)
            case .longestRun: return distance(record, [.running])
            case .longestRide: return distance(record, [.cycling])
            case .longestWalkOrHike: return distance(record, [.walking, .hiking])
            case .longestSwim: return distance(record, [.swimming])
            case .longestRunningDuration:
                return earlier(record, [.running]).filter(measured).map(\.duration).max()
            case .longestWorkout: return duration(record, nil)
            case .longestStrengthWorkout:
                return duration(record, [.traditionalStrengthTraining, .functionalStrengthTraining])
            case .longestHIITWorkout: return duration(record, [.highIntensityIntervalTraining])
            case .longestRowingWorkout: return duration(record, [.rowing])
            case .longestEllipticalWorkout: return duration(record, [.elliptical])
            case .longestStairClimbingWorkout: return duration(record, [.stairClimbing])
            case .longestYogaWorkout: return duration(record, [.yoga])
            case .longestCoreWorkout: return duration(record, [.coreTraining])
            case .mostActiveCalories: return total(record, .activeEnergyBurned, .kilocalorie())
            case .mostStepsInWorkout: return total(record, .stepCount, .count())
            }
        }
        for index in records.indices {
            records[index].previousValue = previousBest(records[index])
        }

        personalRecordsCache = (records, Date())
        return records
    }

    func goalEvidence(
        for rule: GoalAutomationRule,
        since startDate: Date
    ) async throws -> GoalAutomationEvidence? {
        let endDate = Date()

        switch rule.metric {
        case .bodyWeightKilograms, .bodyWeightChangeKilograms:
            guard let sample = try await latestQuantity(
                identifier: .bodyMass,
                unit: HKUnit.gramUnit(with: .kilo),
                startDate: startDate
            ) else {
                return nil
            }

            return GoalAutomationEvidence(
                currentValue: sample.0,
                evidenceDate: sample.1,
                description: String(format: ATHLTHLocalization.choose(english: "Apple Health weight: %.1f kg", norwegian: "Vekt i Apple Health: %.1f kg"), sample.0)
            )

        case .singleWorkoutDistanceMeters:
            let workouts = try await fetchWorkouts(
                startDate: startDate,
                endDate: endDate
            )
            let candidates = workouts.filter { workoutMatchesGoalActivity($0, filter: rule.activity) }

            guard let workout = candidates
                .filter({ $0.athlthDistanceMeters != nil })
                .max(by: {
                    ($0.athlthDistanceMeters ?? 0) <
                    ($1.athlthDistanceMeters ?? 0)
                }),
                let distance = workout.athlthDistanceMeters
            else {
                return nil
            }

            return GoalAutomationEvidence(
                currentValue: distance,
                evidenceDate: workout.endDate,
                description: String(
                    format: "%@ workout: %.2f km",
                    rule.activity?.title ?? "Tracked",
                    distance / 1_000
                )
            )

        case .workoutCount:
            let workouts = try await fetchWorkouts(
                startDate: startDate,
                endDate: endDate
            )
            let candidates = workouts.filter { workoutMatchesGoalActivity($0, filter: rule.activity) }

            guard !candidates.isEmpty else { return nil }

            return GoalAutomationEvidence(
                currentValue: Double(candidates.count),
                evidenceDate: candidates.map(\.endDate).max() ?? endDate,
                description: ATHLTHLocalization.choose(english: "\(candidates.count) qualifying workouts since this goal started", norwegian: "\(candidates.count) gyldige økter siden målet startet")
            )

        case .dailySteps:
            let values = try await dailyCumulativeQuantities(
                identifier: .stepCount,
                unit: .count(),
                startDate: startDate,
                endDate: endDate
            )

            guard let best = values.max(by: { $0.value < $1.value }) else {
                return nil
            }

            return GoalAutomationEvidence(
                currentValue: best.value,
                evidenceDate: best.key,
                description: "\(Int(best.value.rounded())) steps in one day"
            )

        case .sleepDurationSeconds:
            let values = try await sleepDurationsByWakeDay(
                startDate: startDate,
                endDate: endDate
            )

            guard let best = values.max(by: { $0.value < $1.value }) else {
                return nil
            }

            return GoalAutomationEvidence(
                currentValue: best.value,
                evidenceDate: best.key,
                description: best.value.shortDuration + " sleep"
            )

        case .strengthWeightKilograms, .manualProgress:
            return nil
        }
    }

    func refreshPersonalDetails() async {
        guard integrationEnabled, UIApplication.shared.isProtectedDataAvailable else { return }
        let fetched =
            await fetchPersonalDetailsSnapshot()
        guard integrationEnabled, !Task.isCancelled,
              UIApplication.shared.isProtectedDataAvailable else { return }
        if personalDetails != fetched {
            personalDetails = fetched
        }
    }

    private func fetchPersonalDetailsSnapshot()
        async -> HealthProfileBasics {
        guard healthDataAvailable else {
            return .empty
        }

        var details =
            HealthProfileBasics.empty

        if let components =
                try? healthStore
                    .dateOfBirthComponents() {
            details.dateOfBirth =
                Calendar.current.date(
                    from: components
                )
        }

        if let biologicalSex =
                try? healthStore
                    .biologicalSex()
                    .biologicalSex {
            switch biologicalSex {
            case .female:
                details.healthSex = .female
            case .male:
                details.healthSex = .male
            case .other:
                details.healthSex = .other
            case .notSet:
                details.healthSex = nil
            @unknown default:
                details.healthSex = nil
            }
        }

        details.heightCentimeters =
            try? await latestQuantity(
                identifier: .height,
                unit:
                    HKUnit.meterUnit(
                        with: .centi
                    )
            )?.0

        details.weightKilograms =
            try? await latestQuantity(
                identifier: .bodyMass,
                unit:
                    HKUnit.gramUnit(
                        with: .kilo
                    )
            )?.0

        return details
    }

    func authorizationRequestStatusDescription() async -> String {
        await withCheckedContinuation { continuation in
            healthStore.getRequestStatusForAuthorization(
                toShare: shareTypes,
                read: readTypes
            ) { status, error in
                if let error {
                    continuation.resume(returning: "Error: \(error.localizedDescription)")
                    return
                }

                switch status {
                case .shouldRequest:
                    continuation.resume(returning: "Apple Health permission sheet should be shown.")
                case .unnecessary:
                    continuation.resume(returning: "Authorization has already been requested for this data set.")
                case .unknown:
                    continuation.resume(returning: "Authorization status is unknown.")
                @unknown default:
                    continuation.resume(returning: "Authorization returned a newer status.")
                }
            }
        }
    }

    func testBackgroundDelivery() async {
        guard integrationEnabled, backgroundSyncPreferenceEnabled,
              healthDataAvailable, hasRequestedAuthorization,
              !shouldDeferAutomaticHealthWork else {
            backgroundDeliveryTestResult = backgroundDeliveryStatus.title
            return
        }
        backgroundDeliveryTestResult = ATHLTHLocalization.choose(english: "Testing…", norwegian: "Tester…")
        await configureBackgroundSync(allowed: true)
        backgroundDeliveryTestResult = backgroundDeliveryStatus.title
    }

    func testWorkoutRouteCapability() async {
        routeCapabilityTestResult = "Searching recent run/walk workouts…"

        let candidates = workouts
            .filter { $0.activity == .running || $0.activity == .walking }
            .prefix(10)

        guard !candidates.isEmpty else {
            routeCapabilityTestResult = "No recent running or walking workout is loaded yet."
            return
        }

        for workout in candidates {
            let detail = await workoutDetail(for: workout)
            if !detail.route.isEmpty {
                routeCapabilityTestResult = "Route read succeeded: \(detail.route.count) GPS points found."
                return
            }
        }

        routeCapabilityTestResult = "HealthKit access works, but no GPS route was found in the recent run/walk workouts checked."
    }

    func workoutDetail(for summary: WorkoutSummary) async -> WorkoutDetail {
        await workoutDetail(for: summary.id)
    }

    /// Resolve a historical attempt by its original HealthKit workout ID.
    /// The normal home-screen workout feed loads only the latest 100 workouts;
    /// older route attempts must not lose direction reclassification for that reason.
    func workoutSummaryForRouteAttempt(_ workoutID: UUID) async -> WorkoutSummary? {
        guard let workout = try? await workoutForChallenge(uuid: workoutID),
              isWorkoutAcceptedForATHLTH(workout) else { return nil }
        cacheWorkoutObject(workout)
        return WorkoutSummary(workout: workout)
    }


    func routePerformance(
        for summary: WorkoutSummary,
        against route: TrainingRoute
    ) async -> RoutePerformanceAnalysis? {
        guard summary.activity == .running ||
                summary.activity == .walking,
              route.coordinates.count >= 2
        else {
            return nil
        }

        let detail = await workoutDetail(for: summary)

        let actual = detail.route
            .filter {
                $0.horizontalAccuracy >= 0 &&
                $0.horizontalAccuracy <= 65
            }
            .sorted { $0.timestamp < $1.timestamp }

        guard actual.count >= 2 else {
            return nil
        }

        // Direction matching depends on path order, not the storage
        // order returned by a route import or database lookup.
        let reference = route.coordinates.sorted {
            $0.sequence < $1.sequence
        }.map {
            CLLocation(
                latitude: $0.latitude,
                longitude: $0.longitude
            )
        }

        guard reference.count >= 2 else {
            return nil
        }

        guard let match =
                RoutePerformanceMatcher
                    .analyze(
                        reference:
                            reference,
                        actual:
                            actual
                    )
        else {
            return nil
        }

        let actualStart = actual.first!
        let actualEnd = actual.last!
        let referenceStart = reference.first!
        let referenceEnd = reference.last!

        let forwardStart = actualStart.distance(from: referenceStart)
        let forwardEnd = actualEnd.distance(from: referenceEnd)
        let reverseStart = actualStart.distance(from: referenceEnd)
        let reverseEnd = actualEnd.distance(from: referenceStart)

        let useReverse =
            (reverseStart + reverseEnd) <
            (forwardStart + forwardEnd)

        return RoutePerformanceAnalysis(
            workoutID: summary.id,
            activity: summary.activity,
            startedAt: summary.startDate,
            durationSeconds: summary.duration,
            distanceMeters: summary.distanceMeters ?? 0,
            routeMatchPercent:
                match.routeMatchPercent,
            averageDeviationMeters:
                match.averageDeviationMeters,
            maxDeviationMeters:
                match.maxDeviationMeters,
            startDistanceMeters:
                useReverse ? reverseStart : forwardStart,
            endDistanceMeters:
                useReverse ? reverseEnd : forwardEnd,
            direction: ATHLTHRouteAttemptDirectionPolicy.classify(
                reference: reference,
                actual: actual,
                precomputedRouteMatchPercent: match.routeMatchPercent
            )
        )
    }

    func workoutRoute(for workoutID: UUID) async -> [CLLocation] {
        if let cached = workoutRouteCache[workoutID],
           Date().timeIntervalSince(cached.generatedAt) < 600 {
            return cached.route
        }

        let workout: HKWorkout?
        if let cachedWorkout = workoutObjects[workoutID] {
            workout = cachedWorkout
        } else {
            workout = try? await workoutForChallenge(uuid: workoutID)
            if let workout {
                cacheWorkoutObject(
                    workout
                )
            }
        }

        guard let workout else { return [] }
        let route = (try? await fetchRoute(for: workout)) ?? []
        cacheWorkoutRoute(
            route,
            for: workoutID
        )
        return route
    }

    func workoutDetail(for workoutID: UUID) async -> WorkoutDetail {
        let workout: HKWorkout?

        if let cached = workoutObjects[workoutID] {
            workout = cached
        } else {
            workout = try? await workoutForChallenge(uuid: workoutID)
            if let workout {
                cacheWorkoutObject(
                    workout
                )
            }
        }

        guard let workout else { return WorkoutDetail() }
        return await workoutDetail(for: workout)
    }

    private func workoutDetail(for workout: HKWorkout) async -> WorkoutDetail {
        async let routeTask = workoutRoute(
            for: workout.uuid
        )
        async let heartTask = fetchHeartRateStats(for: workout)
        async let stepsTask = workoutQuantity(
            identifier: .stepCount,
            unit: .count(),
            option: .cumulativeSum,
            workout: workout
        )
        async let runningSpeedTask = workoutQuantity(
            identifier: .runningSpeed,
            unit: .meter().unitDivided(by: .second()),
            option: .discreteAverage,
            workout: workout
        )
        async let runningPowerTask = workoutQuantity(
            identifier: .runningPower,
            unit: .watt(),
            option: .discreteAverage,
            workout: workout
        )
        async let strideTask = workoutQuantity(
            identifier: .runningStrideLength,
            unit: .meter(),
            option: .discreteAverage,
            workout: workout
        )
        async let verticalOscillationTask = workoutQuantity(
            identifier: .runningVerticalOscillation,
            unit: .meterUnit(with: .centi),
            option: .discreteAverage,
            workout: workout
        )
        async let groundContactTask = workoutQuantity(
            identifier: .runningGroundContactTime,
            unit: .secondUnit(with: .milli),
            option: .discreteAverage,
            workout: workout
        )
        async let cyclingSpeedTask = workoutQuantity(
            identifier: .cyclingSpeed,
            unit: .meter().unitDivided(by: .second()),
            option: .discreteAverage,
            workout: workout
        )
        async let cyclingPowerTask = workoutQuantity(
            identifier: .cyclingPower,
            unit: .watt(),
            option: .discreteAverage,
            workout: workout
        )
        async let swimmingStrokeTask = workoutQuantity(
            identifier: .swimmingStrokeCount,
            unit: .count(),
            option: .cumulativeSum,
            workout: workout
        )

        let route = await routeTask
        let heartStats = (try? await heartTask) ?? (nil, nil)
        let workoutLocation = storedWorkoutLocation(for: workout)

        return WorkoutDetail(
            route: route,
            workoutLocation: workoutLocation,
            averageHeartRate: heartStats.0,
            maxHeartRate: heartStats.1,
            stepCount: (try? await stepsTask) ?? nil,
            averageRunningSpeedMetersPerSecond: (try? await runningSpeedTask) ?? nil,
            averageRunningPowerWatts: (try? await runningPowerTask) ?? nil,
            averageRunningStrideLengthMeters: (try? await strideTask) ?? nil,
            averageRunningVerticalOscillationCentimeters: (try? await verticalOscillationTask) ?? nil,
            averageRunningGroundContactTimeMilliseconds: (try? await groundContactTask) ?? nil,
            averageCyclingSpeedMetersPerSecond: (try? await cyclingSpeedTask) ?? nil,
            averageCyclingPowerWatts: (try? await cyclingPowerTask) ?? nil,
            swimmingStrokeCount: (try? await swimmingStrokeTask) ?? nil
        )
    }

    func workoutAIInsightContext(
        for summary: WorkoutSummary,
        detail existingDetail: WorkoutDetail? = nil,
        maximumHeartRateBPM: Int?
    ) async -> WorkoutAIInsightContext {
        let detail: WorkoutDetail
        if let existingDetail {
            detail = existingDetail
        } else {
            detail =
                await workoutDetail(
                    for: summary
                )
        }

        let workout: HKWorkout?
        if let cached = workoutObjects[summary.id] {
            workout = cached
        } else {
            workout = try? await workoutForChallenge(
                uuid: summary.id
            )
            if let workout {
                cacheWorkoutObject(
                    workout
                )
            }
        }

        let heartSamples: [HKQuantitySample]
        if let workout {
            heartSamples =
                (try? await fetchHeartRateSamplesForInsight(
                    for: workout
                )) ?? []
        } else {
            heartSamples = []
        }

        let route = detail.route
            .filter {
                $0.horizontalAccuracy >= 0 &&
                $0.horizontalAccuracy <= 65
            }
            .sorted { $0.timestamp < $1.timestamp }

        let elevationGain =
            workoutInsightElevationGain(route)

        let pace: Double?
        if let distance = summary.distanceMeters,
           distance > 0 {
            pace = summary.duration /
                (distance / 1_000)
        } else {
            pace = nil
        }

        return WorkoutAIInsightContext(
            activity: summary.activity.rawValue,
            durationSeconds: summary.duration,
            distanceMeters: summary.distanceMeters,
            activeEnergyKilocalories:
                summary.activeEnergyKilocalories,
            averageHeartRateBPM:
                detail.averageHeartRate,
            maxHeartRateBPM:
                detail.maxHeartRate,
            personalMaximumHeartRateBPM:
                maximumHeartRateBPM,
            elevationGainMeters:
                elevationGain > 0
                    ? elevationGain
                    : nil,
            routePointCount: route.count,
            averagePaceSecondsPerKilometer:
                pace,
            averageRunningPowerWatts:
                detail.averageRunningPowerWatts,
            averageRunningStrideLengthMeters:
                detail.averageRunningStrideLengthMeters,
            averageRunningVerticalOscillationCentimeters:
                detail.averageRunningVerticalOscillationCentimeters,
            averageRunningGroundContactTimeMilliseconds:
                detail.averageRunningGroundContactTimeMilliseconds,
            segments:
                workoutInsightSegments(
                    route: route,
                    heartSamples: heartSamples,
                    startDate: summary.startDate,
                    endDate: summary.endDate
                )
        )
    }

    /// Prefer workout-associated Apple Watch distance samples when producing
    /// retrospective km pace. GPS geometry is for maps, not the Watch's fused
    /// running distance. Missing, condensed or inconsistent samples return [],
    /// allowing the result screen to retain its existing verified GPS fallback.
    func runningDistanceKilometerSplits(
        for workoutID: UUID
    ) async -> [ATHLTHRunningResultInsights.KilometerSplit] {
        let workout: HKWorkout?
        if let cached = workoutObjects[workoutID] {
            workout = cached
        } else {
            workout = try? await workoutForChallenge(uuid: workoutID)
            if let workout { cacheWorkoutObject(workout) }
        }
        guard let workout,
              workout.workoutActivityType == .running ||
                workout.workoutActivityType == .walking,
              let type = HKObjectType.quantityType(
                forIdentifier: .distanceWalkingRunning
              )
        else { return [] }

        let samples: [HKQuantitySample]
        do {
            samples = try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<[HKQuantitySample], Error>) in
                let query = HKSampleQuery(
                    sampleType: type,
                    predicate: HKQuery.predicateForObjects(from: workout),
                    limit: 12_000,
                    sortDescriptors: [
                        NSSortDescriptor(
                            key: HKSampleSortIdentifierStartDate,
                            ascending: true
                        )
                    ]
                ) { _, results, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(
                            returning: results as? [HKQuantitySample] ?? []
                        )
                    }
                }
                healthStore.execute(query)
            }
        } catch {
            return []
        }

        guard !Task.isCancelled else { return [] }
        var pauses: [DateInterval] = []
        var pausedAt: Date?
        for event in (workout.workoutEvents ?? []).sorted(
            by: { $0.dateInterval.start < $1.dateInterval.start }
        ) {
            switch event.type {
            case .pause, .motionPaused:
                if pausedAt == nil { pausedAt = event.dateInterval.start }
            case .resume, .motionResumed:
                if let start = pausedAt, event.dateInterval.start > start {
                    pauses.append(DateInterval(
                        start: start, end: event.dateInterval.start
                    ))
                }
                pausedAt = nil
            default:
                break
            }
        }
        if let start = pausedAt, workout.endDate > start {
            pauses.append(DateInterval(start: start, end: workout.endDate))
        }

        let distance = workout.statistics(for: type)?
            .sumQuantity()?.doubleValue(for: .meter()) ??
            workout.totalDistance?.doubleValue(for: .meter())

        let intervals = samples.map {
            ATHLTHRunningResultInsights.HealthDistanceInterval(
                startDate: $0.startDate,
                endDate: $0.endDate,
                distanceMeters: $0.quantity.doubleValue(for: .meter())
            )
        }
        return ATHLTHRunningResultInsights.healthDistanceKilometerSplits(
            from: intervals,
            workoutStart: workout.startDate,
            workoutEnd: workout.endDate,
            reportedDistanceMeters: distance,
            pausedIntervals: pauses
        )
    }

    /// Measured heart-rate timeline for a single completed workout.
    /// A failed/denied HealthKit read returns no points, never simulated data.
    func runningHeartRateTimeline(for workoutID: UUID)
        async -> [ATHLTHRunningHeartRatePoint] {
        let workout: HKWorkout?
        if let cached = workoutObjects[workoutID] {
            workout = cached
        } else {
            workout = try? await workoutForChallenge(uuid: workoutID)
            if let workout { cacheWorkoutObject(workout) }
        }
        guard let workout else { return [] }
        let samples = (try? await fetchHeartRateSamplesForInsight(
            for: workout
        )) ?? []
        let unit = HKUnit.count().unitDivided(by: .minute())
        let points = samples.compactMap { sample -> ATHLTHRunningHeartRatePoint? in
            let bpm = sample.quantity.doubleValue(for: unit)
            guard bpm.isFinite, (30...240).contains(bpm),
                  sample.startDate >= workout.startDate,
                  sample.startDate <= workout.endDate else { return nil }
            return ATHLTHRunningHeartRatePoint(date: sample.startDate, bpm: bpm)
        }
        return ATHLTHRunningHeartRateAnalysis.validPoints(
            points, from: workout.startDate, through: workout.endDate
        )
    }

    private func fetchHeartRateSamplesForInsight(
        for workout: HKWorkout
    ) async throws -> [HKQuantitySample] {
        guard let type =
                HKObjectType.quantityType(
                    forIdentifier: .heartRate
                )
        else {
            return []
        }

        let predicate =
            HKQuery.predicateForObjects(
                from: workout
            )
        let sort = NSSortDescriptor(
            key: HKSampleSortIdentifierStartDate,
            ascending: true
        )

        return try await withCheckedThrowingContinuation {
            (
                continuation:
                    CheckedContinuation<
                        [HKQuantitySample],
                        Error
                    >
            ) in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sort]
            ) { _, samples, error in
                if let error {
                    continuation.resume(
                        throwing: error
                    )
                } else {
                    continuation.resume(
                        returning:
                            samples
                                as? [HKQuantitySample]
                                ?? []
                    )
                }
            }

            healthStore.execute(query)
        }
    }

    private func workoutInsightSegments(
        route: [CLLocation],
        heartSamples: [HKQuantitySample],
        startDate: Date,
        endDate: Date
    ) -> [WorkoutRouteHealthSegment] {
        let duration =
            max(
                endDate.timeIntervalSince(
                    startDate
                ),
                1
            )
        let labels = [
            "Opening quarter",
            "Second quarter",
            "Third quarter",
            "Final quarter"
        ]
        let heartUnit =
            HKUnit.count()
                .unitDivided(by: .minute())

        return (0..<4).map { index in
            let segmentStart =
                startDate.addingTimeInterval(
                    duration *
                    Double(index) / 4
                )
            let segmentEnd =
                index == 3
                    ? endDate
                    : startDate
                        .addingTimeInterval(
                            duration *
                            Double(index + 1) /
                            4
                        )

            let points = route.filter {
                $0.timestamp >= segmentStart &&
                $0.timestamp <= segmentEnd
            }

            var segmentDistance = 0.0
            var gain = 0.0
            var loss = 0.0

            if points.count >= 2 {
                for pointIndex in 1..<points.count {
                    let previous =
                        points[pointIndex - 1]
                    let current =
                        points[pointIndex]
                    let elapsed =
                        current.timestamp
                            .timeIntervalSince(
                                previous.timestamp
                            )

                    if elapsed > 0 {
                        let distance =
                            current.distance(
                                from: previous
                            )
                        let speed =
                            distance / elapsed

                        if distance >= 0 &&
                            speed <= 12.5 {
                            segmentDistance +=
                                distance
                        }
                    }

                    let altitudeDelta =
                        current.altitude -
                        previous.altitude

                    if altitudeDelta > 0 &&
                        altitudeDelta < 50 {
                        gain += altitudeDelta
                    } else if
                        altitudeDelta < 0 &&
                        altitudeDelta > -50 {
                        loss +=
                            abs(altitudeDelta)
                    }
                }
            }

            let heartValues =
                heartSamples.compactMap {
                    sample -> Double? in
                    guard
                        sample.startDate >=
                            segmentStart,
                        sample.startDate <
                            segmentEnd
                    else {
                        return nil
                    }

                    guard let value =
                            Self.safeDoubleValue(
                                sample.quantity,
                                unit: heartUnit
                            ),
                          value >= 30,
                          value <= 260
                    else {
                        return nil
                    }

                    return value
                }

            let averageHR =
                heartValues.isEmpty
                    ? nil
                    : heartValues.reduce(0, +) /
                        Double(
                            heartValues.count
                        )
            let maxHR =
                heartValues.max()
            let segmentDuration =
                segmentEnd.timeIntervalSince(
                    segmentStart
                )
            let segmentPace =
                segmentDistance >= 50
                    ? segmentDuration /
                        (
                            segmentDistance /
                            1_000
                        )
                    : nil

            return WorkoutRouteHealthSegment(
                label: labels[index],
                durationSeconds:
                    segmentDuration,
                distanceMeters:
                    segmentDistance,
                elevationGainMeters: gain,
                elevationLossMeters: loss,
                averageHeartRateBPM:
                    averageHR,
                maxHeartRateBPM: maxHR,
                paceSecondsPerKilometer:
                    segmentPace
            )
        }
    }

    private func workoutInsightElevationGain(
        _ route: [CLLocation]
    ) -> Double {
        guard route.count >= 2 else {
            return 0
        }

        var gain = 0.0

        for index in 1..<route.count {
            let delta =
                route[index].altitude -
                route[index - 1].altitude

            if delta > 0 && delta < 50 {
                gain += delta
            }
        }

        return gain
    }

    private func storedWorkoutLocation(
        for workout: HKWorkout
    ) -> CLLocation? {
        guard let metadata = workout.metadata,
              let latitude = metadataNumber(
                metadata[ATHLTHWorkoutMetadataKey.locationLatitude]
              ),
              let longitude = metadataNumber(
                metadata[ATHLTHWorkoutMetadataKey.locationLongitude]
              ),
              CLLocationCoordinate2DIsValid(
                CLLocationCoordinate2D(
                    latitude: latitude,
                    longitude: longitude
                )
              )
        else {
            return nil
        }

        let accuracy = metadataNumber(
            metadata[
                ATHLTHWorkoutMetadataKey.locationHorizontalAccuracy
            ]
        ) ?? 50

        return CLLocation(
            coordinate: CLLocationCoordinate2D(
                latitude: latitude,
                longitude: longitude
            ),
            altitude: 0,
            horizontalAccuracy: max(accuracy, 0),
            verticalAccuracy: -1,
            timestamp: workout.startDate
        )
    }

    private func metadataNumber(_ value: Any?) -> Double? {
        if let number = value as? NSNumber {
            return number.doubleValue
        }

        if let value = value as? Double {
            return value
        }

        if let value = value as? String {
            return Double(value)
        }

        return nil
    }

    private func workoutMatchesGoalActivity(
        _ workout: HKWorkout,
        filter: GoalActivityFilter?
    ) -> Bool {
        switch filter ?? .any {
        case .any:
            return true
        case .running:
            return workout.workoutActivityType == .running
        case .walking:
            return workout.workoutActivityType == .walking
        case .cycling:
            return workout.workoutActivityType == .cycling
        case .hiking:
            return workout.workoutActivityType == .hiking
        }
    }

    private struct TrophySnapshotDiskCache: Codable {
        let snapshot: TrophyHealthSnapshot
        let generatedAt: Date
        let latestWorkoutID: UUID?
        let latestWorkoutEnd: Date?
        let latestSleepDuration: TimeInterval
    }

    private var externalWorkoutImportMode: ExternalWorkoutImportMode {
        ExternalWorkoutImportMode(
            rawValue: UserDefaults.standard.string(
                forKey: "settings.externalWorkoutImportMode"
            ) ?? ""
        ) ?? .ask
    }

    private func isATHLTHWorkout(_ workout: HKWorkout) -> Bool {
        let bundleIdentifier =
            workout.sourceRevision.source.bundleIdentifier.lowercased()

        if bundleIdentifier.hasPrefix("com.wesc9.athlth") {
            return true
        }

        if let syncIdentifier =
                workout.metadata?[HKMetadataKeySyncIdentifier] as? String,
           syncIdentifier.lowercased().hasPrefix("athlth-") {
            return true
        }

        return false
    }

    private func isWorkoutAcceptedForATHLTH(
        _ workout: HKWorkout
    ) -> Bool {
        if ignoredExternalWorkoutIDs.contains(workout.uuid) {
            return false
        }

        if isATHLTHWorkout(workout) {
            return true
        }

        if workout.endDate < workoutImportCutoverDate {
            return true
        }

        return importedExternalWorkoutIDs.contains(workout.uuid)
    }

    private func makePendingWorkoutImport(
        _ workout: HKWorkout
    ) -> PendingWorkoutImport {
        PendingWorkoutImport(
            summary: WorkoutSummary(workout: workout),
            sourceName: workout.sourceRevision.source.name,
            deviceName: workout.device?.name
        )
    }

    private func fetchWorkoutImportChanges() async throws -> (
        workouts: [HKWorkout],
        deleted: [HKDeletedObject],
        anchor: HKQueryAnchor?
    ) {
        let predicate = HKQuery.predicateForSamples(
            withStart: workoutImportCutoverDate,
            end: nil,
            options: []
        )
        let anchor = workoutImportAnchor

        return try await withCheckedThrowingContinuation {
            continuation in

            let query = HKAnchoredObjectQuery(
                type: HKObjectType.workoutType(),
                predicate: predicate,
                anchor: anchor,
                limit: HKObjectQueryNoLimit
            ) { _, samples, deleted, newAnchor, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                continuation.resume(
                    returning: (
                        (samples as? [HKWorkout]) ?? [],
                        deleted ?? [],
                        newAnchor
                    )
                )
            }

            healthStore.execute(query)
        }
    }

    private func rehydratePendingWorkoutImports() async {
        guard !pendingExternalWorkoutIDs.isEmpty else {
            pendingWorkoutImports = []
            return
        }

        // Rehydrate exact pending workouts, not just the 250 newest samples.
        // Large HealthKit histories must not silently drop older Inbox items.
        guard let fetched = try? await fetchPendingWorkoutObjects() else {
            return
        }

        let matching = fetched.filter {
            pendingExternalWorkoutIDs.contains($0.uuid) &&
                !importedExternalWorkoutIDs.contains($0.uuid) &&
                !ignoredExternalWorkoutIDs.contains($0.uuid)
        }

        cacheWorkoutObjects(matching)
        pendingWorkoutImports = matching
            .map(makePendingWorkoutImport)
            .sorted { $0.summary.endDate > $1.summary.endDate }

        // HealthKit deliberately hides denied reads as empty results.
        // Missing samples are not proof of deletion. Keep pending IDs until
        // the incremental observer returns explicit HKDeletedObject events.
    }

    private func fetchPendingWorkoutObjects() async throws -> [HKWorkout] {
        let identifiers = pendingExternalWorkoutIDs
        guard !identifiers.isEmpty else { return [] }
        let predicate = HKQuery.predicateForObjects(with: identifiers)
        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<[HKWorkout], Error>) in
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(
                        returning: (samples as? [HKWorkout]) ?? []
                    )
                }
            }
            healthStore.execute(query)
        }
    }

    private static func loadWorkoutImportUUIDSet(
        key: String,
        defaults: UserDefaults
    ) -> Set<UUID> {
        Set(
            (defaults.stringArray(forKey: key) ?? [])
                .compactMap(UUID.init(uuidString:))
        )
    }

    private func persistWorkoutImportState() {
        let defaults = UserDefaults.standard
        defaults.set(
            pendingExternalWorkoutIDs.map(\.uuidString),
            forKey: workoutImportPendingIDsKey
        )
        defaults.set(
            importedExternalWorkoutIDs.map(\.uuidString),
            forKey: workoutImportImportedIDsKey
        )
        defaults.set(
            ignoredExternalWorkoutIDs.map(\.uuidString),
            forKey: workoutImportIgnoredIDsKey
        )
    }

    private func persistWorkoutImportAnchor(
        _ anchor: HKQueryAnchor
    ) {
        guard let data = try? NSKeyedArchiver.archivedData(
            withRootObject: anchor,
            requiringSecureCoding: true
        ) else {
            return
        }

        UserDefaults.standard.set(
            data,
            forKey: workoutImportAnchorKey
        )
    }

    private func cacheWorkoutObject(
        _ workout: HKWorkout
    ) {
        let id = workout.uuid

        workoutObjectCacheOrder
            .removeAll {
                $0 == id
            }
        workoutObjects[id] =
            workout
        workoutObjectCacheOrder
            .append(id)

        while workoutObjectCacheOrder
            .count >
            Self.workoutObjectCacheLimit {
            let evicted =
                workoutObjectCacheOrder
                    .removeFirst()
            workoutObjects[
                evicted
            ] = nil
        }
    }

    private func cacheWorkoutObjects(
        _ workouts: [HKWorkout]
    ) {
        for workout in
            workouts
                .prefix(
                    Self.workoutObjectCacheLimit
                )
                .reversed() {
            cacheWorkoutObject(
                workout
            )
        }
    }

    private func replaceWorkoutObjectCache(
        with workouts: [HKWorkout]
    ) {
        workoutObjects
            .removeAll(
                keepingCapacity: true
            )
        workoutObjectCacheOrder
            .removeAll(
                keepingCapacity: true
            )
        // Newest first. More than the limit would push out the newest ones.
        cacheWorkoutObjects(
            Array(workouts.prefix(Self.workoutObjectCacheLimit))
        )
    }

    private func removeCachedWorkoutObject(
        _ id: UUID
    ) {
        workoutObjects[id] = nil
        workoutObjectCacheOrder
            .removeAll {
                $0 == id
            }
    }

    private func cacheWorkoutRoute(
        _ route: [CLLocation],
        for workoutID: UUID
    ) {
        workoutRouteCacheOrder
            .removeAll {
                $0 == workoutID
            }
        workoutRouteCache[
            workoutID
        ] = (
            route,
            Date()
        )
        workoutRouteCacheOrder
            .append(
                workoutID
            )

        while workoutRouteCacheOrder
            .count >
            Self.workoutRouteCacheLimit {
            let evicted =
                workoutRouteCacheOrder
                    .removeFirst()
            workoutRouteCache[
                evicted
            ] = nil
        }
    }

    func releaseTransientCachesForMemoryPressure() {
        allWorkoutsCacheEpoch.invalidate()
        allWorkoutsCache = nil

        workoutObjects
            .removeAll(
                keepingCapacity: false
            )
        workoutObjectCacheOrder
            .removeAll(
                keepingCapacity: false
            )

        workoutRouteCache
            .removeAll(
                keepingCapacity: false
            )
        workoutRouteCacheOrder
            .removeAll(
                keepingCapacity: false
            )

        profilePerformanceCache = nil
        personalRecordsCache = nil
        recoveryTrendCache
            .removeAll(
                keepingCapacity: false
            )
    }

    private func invalidateWorkoutDerivedCaches() {
        allWorkoutsCacheEpoch.invalidate()
        allWorkoutsCache = nil
        workoutPeakCache = nil
        workoutPeakLightCache = nil
        workoutRouteCache.removeAll(
            keepingCapacity: false
        )
        workoutRouteCacheOrder
            .removeAll(
                keepingCapacity: false
            )
        profilePerformanceCache = nil
        personalRecordsCache = nil
        recoveryTrendCache.removeAll()
        invalidateTrophySnapshotCache()
    }

    private func invalidateTrophySnapshotCache() {
        trophySnapshotCache = nil
        trophyCacheLatestWorkoutID = nil
        trophyCacheLatestWorkoutEnd = nil
        trophyCacheLatestSleepDuration = nil
        UserDefaults.standard.removeObject(
            forKey: trophySnapshotDiskKey
        )
    }

    private struct RunningRoutePerformanceEntry: Codable {
        let workoutID: UUID
        let startDate: Date
        let endDate: Date
        let reportedDistanceMeters: Double
        let analyzedAt: Date
        let routeAvailable: Bool
        let fastestFourHundredM: TimeInterval?
        let fastestEightHundredM: TimeInterval?
        let fastestOneK: TimeInterval?
        let fastestMile: TimeInterval?
        let fastestThreeK: TimeInterval?
        let fastestFiveK: TimeInterval?
        let fastestTenK: TimeInterval?
        let fastestFifteenK: TimeInterval?
        let fastestTenMile: TimeInterval?
        let fastestHalfMarathon: TimeInterval?
        let fastestMarathon: TimeInterval?
        // Optional for decoding previously cached route performances.
        let fastestFiveMinutePace: Double?
        let fastestTenMinutePace: Double?
        let ascentMeters: Double?
        let hasTimedPaceAnalysis: Bool?

        func duration(
            for kind: HealthPersonalRecordKind
        ) -> TimeInterval? {
            switch kind {
            case .fastest400M:
                return fastestFourHundredM
            case .fastest800M:
                return fastestEightHundredM
            case .fastest1K:
                return fastestOneK
            case .fastestMile:
                return fastestMile
            case .fastest3K:
                return fastestThreeK
            case .fastest5K:
                return fastestFiveK
            case .fastest10K:
                return fastestTenK
            case .fastest15K:
                return fastestFifteenK
            case .fastest10Mile:
                return fastestTenMile
            case .fastestHalfMarathon:
                return fastestHalfMarathon
            case .fastestMarathon:
                return fastestMarathon
            default:
                return nil
            }
        }
    }

    private struct RunningRoutePerformanceDiskCache: Codable {
        let entries: [RunningRoutePerformanceEntry]
    }

    private func loadRunningRoutePerformanceCacheIfNeeded() {
        guard !runningRoutePerformanceCacheLoaded else {
            return
        }

        runningRoutePerformanceCacheLoaded = true

        guard let data = UserDefaults.standard.data(
                  forKey: runningRoutePerformanceDiskKey
              ),
              let cache = try? JSONDecoder().decode(
                  RunningRoutePerformanceDiskCache.self,
                  from: data
              )
        else {
            return
        }

        runningRoutePerformanceCache =
            Dictionary(
                uniqueKeysWithValues:
                    cache.entries.map {
                        ($0.workoutID, $0)
                    }
            )
    }

    private func persistRunningRoutePerformanceCache() {
        let diskCache =
            RunningRoutePerformanceDiskCache(
                entries:
                    runningRoutePerformanceCache
                    .values
                    .sorted {
                        $0.endDate > $1.endDate
                    }
            )

        guard let data =
                try? JSONEncoder().encode(diskCache)
        else {
            return
        }

        UserDefaults.standard.set(
            data,
            forKey: runningRoutePerformanceDiskKey
        )
    }

    private func runningRoutePerformanceEntries(
        for runningWorkouts: [HKWorkout]
    ) async -> [RunningRoutePerformanceEntry] {
        loadRunningRoutePerformanceCacheIfNeeded()

        let currentIDs =
            Set(runningWorkouts.map(\.uuid))
        let staleIDs =
            runningRoutePerformanceCache.keys
            .filter { !currentIDs.contains($0) }

        var cacheChanged = !staleIDs.isEmpty
        for id in staleIDs {
            runningRoutePerformanceCache[id] = nil
        }

        for workout in runningWorkouts {
            let distance =
                workout.athlthDistanceMeters ?? 0

            guard distance >= 400 else {
                continue
            }

            if let cached =
                    runningRoutePerformanceCache[
                        workout.uuid
                    ],
               abs(
                   cached.endDate.timeIntervalSince(
                       workout.endDate
                   )
               ) < 1,
               abs(
                   cached.reportedDistanceMeters -
                   distance
               ) < 1 {
                let shouldRetryUnavailableRoute =
                    !cached.routeAvailable &&
                    Date().timeIntervalSince(
                        cached.analyzedAt
                    ) > 600 &&
                    Date().timeIntervalSince(
                        workout.endDate
                    ) < 86_400

                if !shouldRetryUnavailableRoute &&
                    (cached.hasTimedPaceAnalysis == true ||
                     !cached.routeAvailable) {
                    continue
                }
            }

            let route =
                (try? await fetchRoute(
                    for: workout
                )) ?? []
            let hasRoute = route.count >= 2

            func segment(
                _ target: Double
            ) -> TimeInterval? {
                guard hasRoute,
                      distance >= target
                else {
                    return nil
                }

                return fastestSegmentDuration(
                    in: route,
                    targetDistance: target
                )
            }

            runningRoutePerformanceCache[
                workout.uuid
            ] = RunningRoutePerformanceEntry(
                workoutID: workout.uuid,
                startDate: workout.startDate,
                endDate: workout.endDate,
                reportedDistanceMeters: distance,
                analyzedAt: Date(),
                routeAvailable: hasRoute,
                fastestFourHundredM: segment(400),
                fastestEightHundredM: segment(800),
                fastestOneK: segment(1_000),
                fastestMile: segment(1_609.344),
                fastestThreeK: segment(3_000),
                fastestFiveK: segment(5_000),
                fastestTenK: segment(10_000),
                fastestFifteenK: segment(15_000),
                fastestTenMile: segment(16_093.44),
                fastestHalfMarathon: segment(21_097.5),
                fastestMarathon: segment(42_195),
                fastestFiveMinutePace: hasRoute
                    ? bestRoutePace(in: route, duration: 300)
                    : nil,
                fastestTenMinutePace: hasRoute
                    ? bestRoutePace(in: route, duration: 600)
                    : nil,
                ascentMeters: hasRoute
                    ? verifiedRouteAscent(in: route)
                    : nil,
                hasTimedPaceAnalysis: true
            )
            cacheChanged = true
        }

        if cacheChanged {
            persistRunningRoutePerformanceCache()
        }

        return runningWorkouts.compactMap {
            runningRoutePerformanceCache[$0.uuid]
        }
    }

    private func fetchAllWorkoutsCached(
        forceRefresh: Bool = false
    ) async throws -> [HKWorkout] {
        if !forceRefresh,
           let cached = allWorkoutsCache,
           Date().timeIntervalSince(cached.generatedAt) < 600 {
            return cached.workouts
        }

        if let inFlight = allWorkoutsFetchTask {
            return try await inFlight.value
        }

        let startedAtEpoch = allWorkoutsCacheEpoch.value
        let fetch = Task { @MainActor in
            let signpost = ATHLTHPerformance.begin("HealthHistoricalRead")
            defer {
                ATHLTHPerformance.end("HealthHistoricalRead", id: signpost)
            }
            return try await fetchAllWorkouts()
        }
        allWorkoutsFetchTask = fetch
        defer { allWorkoutsFetchTask = nil }
        let fetched = try await fetch.value

        // A new workout may have arrived while HKSampleQuery was running.
        // Return this result to its original caller, but never overwrite
        // the newly invalidated cache with an older snapshot.
        if allWorkoutsCacheEpoch.acceptsResult(startedAt: startedAtEpoch) {
            allWorkoutsCache = (fetched, Date())
            cacheWorkoutObjects(fetched)
        }
        return fetched
    }

    private func fetchAllWorkouts() async throws -> [HKWorkout] {
        let fetched = try await fetchRawAllWorkouts()
        return fetched.filter(isWorkoutAcceptedForATHLTH)
    }

    private func fetchRawAllWorkouts() async throws -> [HKWorkout] {
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)

        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<[HKWorkout], Error>) in

            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: nil,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sort]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
                }
            }

            healthStore.execute(query)
        }
    }

    private func fetchWorkouts(
        startDate: Date,
        endDate: Date,
        limit: Int = HKObjectQueryNoLimit
    ) async throws -> [HKWorkout] {
        let fetched = try await fetchRawWorkouts(
            startDate: startDate,
            endDate: endDate,
            limit: limit
        )
        return fetched.filter(isWorkoutAcceptedForATHLTH)
    }

    private func fetchRawWorkouts(
        startDate: Date,
        endDate: Date,
        limit: Int = HKObjectQueryNoLimit
    ) async throws -> [HKWorkout] {
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        let predicate = HKQuery.predicateForSamples(
            withStart: startDate,
            end: endDate,
            options: .strictStartDate
        )

        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<[HKWorkout], Error>) in

            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: predicate,
                limit: limit,
                sortDescriptors: [sort]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
                }
            }

            healthStore.execute(query)
        }
    }

    private func fetchLatestSleep() async throws -> SleepSummary {
        guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else {
            return .empty
        }

        let end = Date()
        let calendar = Calendar.current
        let start =
            calendar.date(
                byAdding: .day,
                value: -3,
                to: calendar.startOfDay(for: end)
            ) ??
            end.addingTimeInterval(-259_200)
        let predicate = HKQuery.predicateForSamples(
            withStart: start,
            end: end,
            options: []
        )
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)

        let samples = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<[HKCategorySample], Error>) in

            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [sort]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: (samples as? [HKCategorySample]) ?? [])
                }
            }

            healthStore.execute(query)
        }

        func sleepValue(_ sample: HKCategorySample) -> HKCategoryValueSleepAnalysis? {
            HKCategoryValueSleepAnalysis(rawValue: sample.value)
        }

        func mergedDuration(_ input: [HKCategorySample]) -> TimeInterval {
            let sorted = input
                .filter { $0.endDate > $0.startDate }
                .sorted { $0.startDate < $1.startDate }

            guard let first = sorted.first else { return 0 }

            var total: TimeInterval = 0
            var currentStart = first.startDate
            var currentEnd = first.endDate

            for sample in sorted.dropFirst() {
                if sample.startDate <= currentEnd {
                    currentEnd = max(currentEnd, sample.endDate)
                } else {
                    total += currentEnd.timeIntervalSince(currentStart)
                    currentStart = sample.startDate
                    currentEnd = sample.endDate
                }
            }

            total += currentEnd.timeIntervalSince(currentStart)
            return max(total, 0)
        }

        let sessions = SleepSessionGrouping.sessions(from: samples)
        guard !sessions.isEmpty else { return .empty }

        // Prefer the newest substantial sleep session. The previous
        // 36-hour query could begin in the middle of an older overnight
        // session late in the afternoon, leaving only the final couple of
        // hours visible to ATHLTH. A wider query plus a minimum main-sleep
        // duration avoids both that truncation and a short later nap
        // replacing the most recent overnight sleep.
        let substantialSessions = sessions.filter {
            mergedDuration($0) >= 3 * 60 * 60
        }
        let primaryCandidates =
            substantialSessions.isEmpty
                ? sessions
                : substantialSessions

        guard let primarySession =
                primaryCandidates.max(by: { lhs, rhs in
                    let leftEnd =
                        lhs.map(\.endDate).max() ??
                        .distantPast
                    let rightEnd =
                        rhs.map(\.endDate).max() ??
                        .distantPast

                    if abs(
                        leftEnd.timeIntervalSince(
                            rightEnd
                        )
                    ) > 60 {
                        return leftEnd < rightEnd
                    }

                    return mergedDuration(lhs) <
                        mergedDuration(rhs)
                })
        else {
            return .empty
        }

        guard let sessionStart = primarySession.map(\.startDate).min(),
              let sessionEnd = primarySession.map(\.endDate).max()
        else {
            return .empty
        }

        let sourceGroups = Dictionary(
            grouping: primarySession,
            by: { $0.sourceRevision.source.bundleIdentifier }
        )

        func detailedStageDuration(_ group: [HKCategorySample]) -> TimeInterval {
            mergedDuration(group.filter { sample in
                guard let value = sleepValue(sample) else { return false }
                switch value {
                case .asleepCore, .asleepDeep, .asleepREM:
                    return true
                default:
                    return false
                }
            })
        }

        let preferredSourceGroup = sourceGroups.values.max(by: { lhs, rhs in
            let leftDetailed = detailedStageDuration(lhs)
            let rightDetailed = detailedStageDuration(rhs)

            if abs(leftDetailed - rightDetailed) > 60 {
                return leftDetailed < rightDetailed
            }

            return mergedDuration(lhs) < mergedDuration(rhs)
        }) ?? primarySession

        let preferredBundleID =
            preferredSourceGroup.first?
                .sourceRevision
                .source
                .bundleIdentifier
        let preferredSessionStart =
            preferredSourceGroup
                .map(\.startDate)
                .min() ??
            sessionStart
        let preferredSessionEnd =
            preferredSourceGroup
                .map(\.endDate)
                .max() ??
            sessionEnd

        func stageDuration(
            _ stage:
                HKCategoryValueSleepAnalysis
        ) -> TimeInterval {
            mergedDuration(
                preferredSourceGroup.filter {
                    sleepValue($0) ==
                        stage
                }
            )
        }

        let awakeSamples =
            samples.filter { sample in
                guard
                    sleepValue(sample) ==
                        .awake,
                    sample.endDate >
                        preferredSessionStart,
                    sample.startDate <
                        preferredSessionEnd
                else {
                    return false
                }

                if let preferredBundleID {
                    return sample
                        .sourceRevision
                        .source
                        .bundleIdentifier ==
                        preferredBundleID
                }

                return true
            }

        var result = SleepSummary.empty
        result.totalAsleep =
            mergedDuration(
                preferredSourceGroup
            )
        result.core =
            stageDuration(.asleepCore)
        result.deep =
            stageDuration(.asleepDeep)
        result.rem =
            stageDuration(.asleepREM)
        result.awake =
            mergedDuration(awakeSamples)
        result.sleepStart =
            preferredSessionStart
        result.sleepEnd =
            preferredSessionEnd
        return result
    }

    private func fetchHeartSummary() async throws -> HeartSummary {
        let now = Date()

        async let latest = latestQuantity(
            identifier: .heartRate,
            unit: HKUnit.count().unitDivided(by: .minute()),
            startDate:
                now.addingTimeInterval(
                    -24 * 3_600
                )
        )
        async let resting = latestQuantity(
            identifier: .restingHeartRate,
            unit: HKUnit.count().unitDivided(by: .minute()),
            startDate:
                now.addingTimeInterval(
                    -72 * 3_600
                )
        )
        async let hrv = latestDailyAverageQuantity(
            identifier: .heartRateVariabilitySDNN,
            unit: .secondUnit(with: .milli),
            lookbackDays: 3,
            now: now
        )

        let latestValue:
            (Double, Date)?
        do {
            latestValue =
                try await latest
        } catch {
            if Self.isTemporarilyUnavailableHealthRead(
                error
            ) {
                throw error
            }

            latestValue = nil
        }

        let restingValue: (Double, Date)?
        do {
            restingValue = try await resting
        } catch {
            if Self.isTemporarilyUnavailableHealthRead(error) { throw error }
            restingValue = nil
        }
        let hrvValue: (Double, Date)?
        do {
            hrvValue = try await hrv
        } catch {
            if Self.isTemporarilyUnavailableHealthRead(error) { throw error }
            hrvValue = nil
        }

        let validLatest =
            latestValue.flatMap {
                $0.0 > 0 ? $0 : nil
            }
        let validResting =
            restingValue.flatMap {
                $0.0 > 0 ? $0 : nil
            }

        return HeartSummary(
            latestHeartRate:
                validLatest?.0,
            latestHeartRateDate:
                validLatest?.1,
            restingHeartRate:
                validResting?.0,
            restingHeartRateDate:
                validResting?.1,
            hrvMilliseconds:
                hrvValue?.0,
            hrvDate:
                hrvValue?.1
        )
    }

    private func fetchTrainingSummary() async throws -> TrainingHealthSummary {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        let end = Date()

        async let steps = summedQuantity(
            identifier: .stepCount,
            unit: .count(),
            start: start,
            end: end
        )
        async let activeEnergy = summedQuantity(
            identifier: .activeEnergyBurned,
            unit: .kilocalorie(),
            start: start,
            end: end
        )
        async let basalEnergy = summedQuantity(
            identifier: .basalEnergyBurned,
            unit: .kilocalorie(),
            start: start,
            end: end
        )
        async let exerciseMinutes = summedQuantity(
            identifier: .appleExerciseTime,
            unit: .minute(),
            start: start,
            end: end
        )
        async let walkingRunningDistance = summedQuantity(
            identifier: .distanceWalkingRunning,
            unit: .meter(),
            start: start,
            end: end
        )
        async let cyclingDistance = summedQuantity(
            identifier: .distanceCycling,
            unit: .meter(),
            start: start,
            end: end
        )
        async let swimmingDistance = summedQuantity(
            identifier: .distanceSwimming,
            unit: .meter(),
            start: start,
            end: end
        )
        async let flights = summedQuantity(
            identifier: .flightsClimbed,
            unit: .count(),
            start: start,
            end: end
        )
        let now = Date()

        async let vo2 = latestQuantity(
            identifier: .vo2Max,
            unit: HKUnit(from: "ml/kg*min"),
            startDate:
                now.addingTimeInterval(
                    -90 * 86_400
                )
        )
        async let walkingHeartRate = latestQuantity(
            identifier: .walkingHeartRateAverage,
            unit: HKUnit.count().unitDivided(by: .minute()),
            startDate:
                now.addingTimeInterval(
                    -7 * 86_400
                )
        )
        async let oxygen = latestQuantity(
            identifier: .oxygenSaturation,
            unit: .percent(),
            startDate:
                now.addingTimeInterval(
                    -7 * 86_400
                )
        )
        async let respiratory = latestQuantity(
            identifier: .respiratoryRate,
            unit: HKUnit.count().unitDivided(by: .minute()),
            startDate:
                now.addingTimeInterval(
                    -7 * 86_400
                )
        )

        let stepsValue: Double?
        do {
            stepsValue =
                try await steps
        } catch {
            if Self.isTemporarilyUnavailableHealthRead(
                error
            ) {
                throw error
            }

            stepsValue = nil
        }

        let activeEnergyValue =
            try? await activeEnergy
        let moveGoalValue: Double?
        if ATHLTHWatchWorkoutRuntime
            .isMirroredWorkoutActive {
            // HKActivitySummaryQuery has historically been the most fragile
            // HealthKit read in ATHLTH during an active mirrored Watch workout.
            // Keep the last known goal while the workout is live instead of
            // starting that Objective-C predicate/query on app activation.
            moveGoalValue =
                training
                    .moveGoalKilocaloriesToday
        } else {
            moveGoalValue =
                try? await fetchTodayMoveGoal()
        }
        let basalEnergyValue = try? await basalEnergy
        let exerciseMinutesValue = try? await exerciseMinutes
        let walkingRunningDistanceValue = try? await walkingRunningDistance
        let cyclingDistanceValue = try? await cyclingDistance
        let swimmingDistanceValue = try? await swimmingDistance
        let flightsValue = try? await flights
        let vo2Value = try? await vo2
        let walkingHeartRateValue = try? await walkingHeartRate
        let oxygenValue = try? await oxygen
        let respiratoryValue = try? await respiratory

        return TrainingHealthSummary(
            stepsToday: stepsValue,
            activeEnergyKilocaloriesToday: activeEnergyValue,
            moveGoalKilocaloriesToday: moveGoalValue,
            basalEnergyKilocaloriesToday: basalEnergyValue,
            exerciseMinutesToday: exerciseMinutesValue,
            distanceWalkingRunningMetersToday: walkingRunningDistanceValue,
            distanceCyclingMetersToday: cyclingDistanceValue,
            distanceSwimmingMetersToday: swimmingDistanceValue,
            flightsClimbedToday: flightsValue,
            vo2Max: vo2Value?.0,
            walkingHeartRateAverage: walkingHeartRateValue?.0,
            oxygenSaturationPercent:
                oxygenValue.flatMap {
                    sample in

                    let value = sample.0
                    guard value >= 0,
                          value <= 1
                    else {
                        return nil
                    }

                    return value * 100
                },
            respiratoryRate: respiratoryValue?.0
        )
    }

    private struct ProgressMetrics {
        let workoutCount: Int
        let totalSteps: Double?
        let averageDailySteps: Double?
        let averageSleepDuration: TimeInterval?
        let trainingDuration: TimeInterval
        let workoutDistanceMeters: Double
        let activeWorkoutDays: [Date]
        let buckets: [HealthProgressBucket]
    }

    private func progressMetrics(
        startDate: Date,
        endDate: Date,
        grouping: HealthProgressGrouping
    ) async throws -> ProgressMetrics {
        async let workoutsTask = fetchWorkouts(
            startDate: startDate,
            endDate: endDate
        )
        async let stepsTask = dailyCumulativeQuantities(
            identifier: .stepCount,
            unit: .count(),
            startDate: startDate,
            endDate: endDate
        )
        async let sleepTask = sleepDurationsByWakeDay(
            startDate: startDate,
            endDate: endDate
        )

        let workouts = (try? await workoutsTask) ?? []
        let stepsByDay = (try? await stepsTask) ?? [:]
        let sleepByDay = (try? await sleepTask) ?? [:]

        let calendar = Calendar.current
        let totalTrainingDuration = workouts.reduce(0) { $0 + $1.duration }
        let totalWorkoutDistance = workouts.reduce(0) { partial, workout in
            partial +
                (workout.athlthDistanceMeters ?? 0)
        }
        let totalSteps = stepsByDay.isEmpty ? nil : stepsByDay.values.reduce(0, +)
        let averageSteps = average(Array(stepsByDay.values))
        let averageSleep = average(Array(sleepByDay.values))
        let activeWorkoutDays = Array(
            Set(workouts.map { calendar.startOfDay(for: $0.startDate) })
        )
        .sorted()

        return ProgressMetrics(
            workoutCount: workouts.count,
            totalSteps: totalSteps,
            averageDailySteps: averageSteps,
            averageSleepDuration: averageSleep,
            trainingDuration: totalTrainingDuration,
            workoutDistanceMeters: totalWorkoutDistance,
            activeWorkoutDays: activeWorkoutDays,
            buckets: makeProgressBuckets(
                startDate: startDate,
                endDate: endDate,
                grouping: grouping,
                workouts: workouts,
                stepsByDay: stepsByDay,
                sleepByDay: sleepByDay
            )
        )
    }

    private func fetchTodayMoveGoal() async throws -> Double? {
        guard !ATHLTHWatchWorkoutRuntime
            .isMirroredWorkoutActive
        else {
            return training
                .moveGoalKilocaloriesToday
        }

        let calendar = Calendar.current
        var components = calendar.dateComponents(
            [.era, .year, .month, .day],
            from: Date()
        )

        // HealthKit requires the DateComponents used for an activity-summary
        // predicate to carry a valid Calendar. iOS 27 raises an Objective-C
        // exception here (which Swift cannot catch) when calendar is nil.
        // Calendar.dateComponents(_:from:) does not guarantee that property.
        components.calendar = calendar
        components.timeZone = calendar.timeZone

        let predicate = HKQuery.predicateForActivitySummary(
            with: components
        )

        let summaries = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<[HKActivitySummary], Error>) in

            let query = HKActivitySummaryQuery(predicate: predicate) {
                _, summaries, error in

                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: summaries ?? [])
                }
            }

            healthStore.execute(query)
        }

        guard let summary = summaries.first else { return nil }

        guard let goal = Self.safeDoubleValue(
            summary.activeEnergyBurnedGoal,
            unit: .kilocalorie()
        ) else {
            return nil
        }

        return goal > 0 ? goal : nil
    }

    private func fetchRecoveryReadiness(
        currentSleep: SleepSummary,
        currentHeart: HeartSummary
    ) async throws -> RecoveryReadinessSummary {
        let calendar = Calendar.current
        let baselineEnd = calendar.startOfDay(for: Date())
        // A five-day paired baseline should not fail simply because one
        // HealthKit signal is sparse in the last two weeks. Use the recent
        // 28-day history, excluding the incomplete current calendar day.
        let baselineStart = calendar.date(
            byAdding: .day,
            value: -28,
            to: baselineEnd
        ) ?? baselineEnd.addingTimeInterval(-28 * 86_400)

        async let sleepDaysTask = sleepDurationsByWakeDay(
            startDate: baselineStart,
            endDate: baselineEnd
        )
        async let hrvDaysTask = dailyAverageQuantities(
            identifier: .heartRateVariabilitySDNN,
            unit: .secondUnit(with: .milli),
            startDate: baselineStart,
            endDate: baselineEnd,
            missingDayFallbackLimit: 10
        )
        async let restingDaysTask = dailyAverageQuantities(
            identifier: .restingHeartRate,
            unit: HKUnit.count().unitDivided(by: .minute()),
            startDate: baselineStart,
            endDate: baselineEnd,
            missingDayFallbackLimit: 10
        )

        // Do not silently turn a failed HealthKit query into "no history".
        // Show which signal could not be fetched without exposing samples.
        var failedSignals: [RecoveryReadinessSignal] = []
        let sleepDays: [Date: Double]
        let hrvDays: [Date: Double]
        let restingDays: [Date: Double]

        do {
            sleepDays = try await sleepDaysTask
        } catch {
            sleepDays = [:]
            failedSignals.append(.sleep)
        }
        do {
            hrvDays = try await hrvDaysTask
        } catch {
            hrvDays = [:]
            failedSignals.append(.hrv)
        }
        do {
            restingDays = try await restingDaysTask
        } catch {
            restingDays = [:]
            failedSignals.append(.restingHeartRate)
        }

        return RecoveryReadinessEngine.evaluate(
            currentSleep: currentSleep,
            currentHeart: currentHeart,
            sleepDays: sleepDays,
            hrvDays: hrvDays,
            restingHeartRateDays: restingDays,
            lookbackDays: 28,
            failedSignals: failedSignals
        )
    }

    private func dailyAverageQuantities(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        startDate: Date,
        endDate: Date,
        missingDayFallbackLimit: Int = 4
    ) async throws -> [Date: Double] {
        guard startDate <= endDate,
              let type =
                HKObjectType.quantityType(
                    forIdentifier: identifier
                )
        else {
            return [:]
        }

        let calendar = Calendar.current
        let anchor =
            calendar.startOfDay(
                for: startDate
            )
        let predicate =
            HKQuery.predicateForSamples(
                withStart: startDate,
                end: endDate,
                options: .strictStartDate
            )

        var values =
            try await withCheckedThrowingContinuation {
                (
                    continuation:
                        CheckedContinuation<
                            [Date: Double],
                            Error
                        >
                ) in

                let query =
                    HKStatisticsCollectionQuery(
                        quantityType: type,
                        quantitySamplePredicate:
                            predicate,
                        options:
                            .discreteAverage,
                        anchorDate: anchor,
                        intervalComponents:
                            DateComponents(
                                day: 1
                            )
                    )

                query.initialResultsHandler = {
                    _,
                    results,
                    error in

                    if let error {
                        continuation.resume(
                            throwing: error
                        )
                        return
                    }

                    guard let results else {
                        continuation.resume(
                            returning: [:]
                        )
                        return
                    }

                    var collected:
                        [Date: Double] = [:]

                    results.enumerateStatistics(
                        from: startDate,
                        to: endDate
                    ) {
                        statistics,
                        _ in

                        guard let quantity =
                                statistics
                                    .averageQuantity(),
                              let value =
                                Self.safeDoubleValue(
                                    quantity,
                                    unit: unit
                                ),
                              value > 0
                        else {
                            return
                        }

                        let day =
                            calendar.startOfDay(
                                for:
                                    statistics
                                        .startDate
                            )
                        collected[day] =
                            value
                    }

                    continuation.resume(
                        returning: collected
                    )
                }

                healthStore.execute(query)
            }

        // Preserve HealthKit's normal source-merging statistics. If a recent
        // interval is unexpectedly empty, re-check only a few missing days
        // with a single HKStatisticsQuery per day. This covers the intermittent
        // iOS 27 collection-gap behavior without raw-summing multiple sources.
        let rangeStart =
            calendar.startOfDay(
                for: startDate
            )
        // End is exclusive. When the baseline ends at midnight, do not
        // spend one of our recovery queries on the empty current day.
        let finalDay =
            min(
                calendar.startOfDay(
                    for: endDate.addingTimeInterval(-0.001)
                ),
                calendar.startOfDay(
                    for: Date()
                )
            )

        var missingDays:
            [Date] = []
        var cursor = rangeStart

        while cursor <= finalDay {
            if values[cursor] == nil {
                missingDays.append(
                    cursor
                )
            }

            guard let next =
                    calendar.date(
                        byAdding: .day,
                        value: 1,
                        to: cursor
                    ),
                  next > cursor
            else {
                break
            }
            cursor = next
        }

        // Readiness needs at least five paired days. A four-day fallback
        // could never establish a baseline if iOS omitted every collection
        // bucket. Other callers keep the smaller four-day default.
        for day in missingDays.suffix(
            max(0, min(missingDayFallbackLimit, 28))
        ) {
            guard let dayEnd =
                    calendar.date(
                        byAdding: .day,
                        value: 1,
                        to: day
                    )
            else {
                continue
            }

            if let fallback =
                    try? await averageQuantity(
                        identifier: identifier,
                        unit: unit,
                        start: max(
                            day,
                            startDate
                        ),
                        end: min(
                            dayEnd,
                            endDate
                        )
                    ),
               fallback > 0 {
                values[day] = fallback
            }
        }

        return values
    }

    private func dailyCumulativeQuantities(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        startDate: Date,
        endDate: Date
    ) async throws -> [Date: Double] {
        guard startDate <= endDate,
              let type =
                HKObjectType.quantityType(
                    forIdentifier: identifier
                )
        else {
            return [:]
        }

        let calendar = Calendar.current
        let anchor =
            calendar.startOfDay(
                for: startDate
            )
        let predicate =
            HKQuery.predicateForSamples(
                withStart: startDate,
                end: endDate,
                options: .strictStartDate
            )

        var values =
            try await withCheckedThrowingContinuation {
                (
                    continuation:
                        CheckedContinuation<
                            [Date: Double],
                            Error
                        >
                ) in

                let query =
                    HKStatisticsCollectionQuery(
                        quantityType: type,
                        quantitySamplePredicate:
                            predicate,
                        options:
                            .cumulativeSum,
                        anchorDate: anchor,
                        intervalComponents:
                            DateComponents(
                                day: 1
                            )
                    )

                query.initialResultsHandler = {
                    _,
                    results,
                    error in

                    if let error {
                        continuation.resume(
                            throwing: error
                        )
                        return
                    }

                    guard let results else {
                        continuation.resume(
                            returning: [:]
                        )
                        return
                    }

                    var collected:
                        [Date: Double] = [:]

                    results.enumerateStatistics(
                        from: startDate,
                        to: endDate
                    ) {
                        statistics,
                        _ in

                        guard let quantity =
                                statistics
                                    .sumQuantity(),
                              let value =
                                Self.safeDoubleValue(
                                    quantity,
                                    unit: unit
                                )
                        else {
                            return
                        }

                        let day =
                            calendar.startOfDay(
                                for:
                                    statistics
                                        .startDate
                            )
                        collected[day] =
                            value
                    }

                    continuation.resume(
                        returning: collected
                    )
                }

                healthStore.execute(query)
            }

        // iOS 27 has shown intermittent empty HKStatisticsCollection buckets
        // for existing step data. Re-check only the newest missing days with a
        // direct statistics query. This is intentionally bounded to avoid
        // turning progress refreshes into N-per-day HealthKit work.
        let today =
            calendar.startOfDay(
                for: Date()
            )
        let recentStart =
            max(
                calendar.startOfDay(
                    for: startDate
                ),
                calendar.date(
                    byAdding: .day,
                    value: -6,
                    to: today
                ) ?? today
            )

        var missingRecentDays:
            [Date] = []
        var cursor = recentStart
        let finalDay =
            min(
                calendar.startOfDay(
                    for: endDate
                ),
                today
            )

        while cursor <= finalDay {
            if values[cursor] == nil {
                missingRecentDays.append(
                    cursor
                )
            }

            guard let next =
                    calendar.date(
                        byAdding: .day,
                        value: 1,
                        to: cursor
                    ),
                  next > cursor
            else {
                break
            }
            cursor = next
        }

        for day in
            missingRecentDays.suffix(3) {
            guard let dayEnd =
                    calendar.date(
                        byAdding: .day,
                        value: 1,
                        to: day
                    )
            else {
                continue
            }

            if let fallback =
                    try? await summedQuantity(
                        identifier: identifier,
                        unit: unit,
                        start: max(
                            day,
                            startDate
                        ),
                        end: min(
                            dayEnd,
                            endDate
                        )
                    ) {
                values[day] = fallback
            }
        }

        return values
    }

    private func sleepDurationsByWakeDay(
        startDate: Date,
        endDate: Date
    ) async throws -> [Date: TimeInterval] {
        guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else {
            return [:]
        }

        let calendar = Calendar.current
        let queryStart = calendar.date(byAdding: .day, value: -1, to: startDate) ?? startDate
        let predicate = HKQuery.predicateForSamples(
            withStart: queryStart,
            end: endDate,
            options: []
        )

        let samples = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<[HKCategorySample], Error>) in

            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: (samples as? [HKCategorySample]) ?? [])
                }
            }

            healthStore.execute(query)
        }

        let sessions = SleepSessionGrouping.sessions(from: samples)
        guard !sessions.isEmpty else { return [:] }

        func mergedDuration(_ input: [HKCategorySample]) -> TimeInterval {
            let sorted = input.sorted { $0.startDate < $1.startDate }
            guard let first = sorted.first else { return 0 }

            var total: TimeInterval = 0
            var currentStart = first.startDate
            var currentEnd = first.endDate

            for sample in sorted.dropFirst() {
                if sample.startDate <= currentEnd {
                    currentEnd = max(currentEnd, sample.endDate)
                } else {
                    total += currentEnd.timeIntervalSince(currentStart)
                    currentStart = sample.startDate
                    currentEnd = sample.endDate
                }
            }

            total += currentEnd.timeIntervalSince(currentStart)
            return max(total, 0)
        }

        // Tie the complete session to its wake-up day. If a nap and an
        // overnight sleep end on the same day, keep the longer session for
        // sleep trends/recovery instead of inflating the nightly duration.
        var durations: [Date: TimeInterval] = [:]

        for session in sessions {
            let sourceGroups =
                Dictionary(
                    grouping: session,
                    by: {
                        $0.sourceRevision
                            .source
                            .bundleIdentifier
                    }
                )

            func detailedStageDuration(
                _ group:
                    [HKCategorySample]
            ) -> TimeInterval {
                mergedDuration(
                    group.filter {
                        sample in

                        guard let value =
                                HKCategoryValueSleepAnalysis(
                                    rawValue:
                                        sample.value
                                )
                        else {
                            return false
                        }

                        switch value {
                        case .asleepCore,
                             .asleepDeep,
                             .asleepREM:
                            return true
                        default:
                            return false
                        }
                    }
                )
            }

            let preferred =
                sourceGroups.values.max {
                    lhs,
                    rhs in

                    let leftDetailed =
                        detailedStageDuration(
                            lhs
                        )
                    let rightDetailed =
                        detailedStageDuration(
                            rhs
                        )

                    if abs(
                        leftDetailed -
                        rightDetailed
                    ) > 60 {
                        return leftDetailed <
                            rightDetailed
                    }

                    return mergedDuration(lhs) <
                        mergedDuration(rhs)
                } ??
                session

            guard let wakeTime =
                    preferred
                        .map(\.endDate)
                        .max(),
                  wakeTime >= startDate,
                  wakeTime <= endDate
            else {
                continue
            }

            let wakeDay =
                calendar.startOfDay(
                    for: wakeTime
                )
            let duration =
                mergedDuration(
                    preferred
                )

            if duration >
                (durations[wakeDay] ?? 0) {
                durations[wakeDay] =
                    duration
            }
        }

        return durations
    }

    private func makeProgressBuckets(
        startDate: Date,
        endDate: Date,
        grouping: HealthProgressGrouping,
        workouts: [HKWorkout],
        stepsByDay: [Date: Double],
        sleepByDay: [Date: TimeInterval]
    ) -> [HealthProgressBucket] {
        let calendar = Calendar.current
        var buckets: [HealthProgressBucket] = []
        var cursor = calendar.startOfDay(for: startDate)

        while cursor < endDate {
            let next: Date

            switch grouping {
            case .day:
                next = calendar.date(byAdding: .day, value: 1, to: cursor) ?? endDate
            case .week:
                next = calendar.date(byAdding: .day, value: 7, to: cursor) ?? endDate
            case .month:
                next = calendar.date(byAdding: .month, value: 1, to: cursor) ?? endDate
            }

            let bucketEnd = min(next, endDate)
            let bucketWorkouts = workouts.filter {
                $0.startDate >= cursor && $0.startDate < bucketEnd
            }

            let stepValues = stepsByDay.compactMap { day, value in
                day >= cursor && day < bucketEnd ? value : nil
            }
            let sleepValues = sleepByDay.compactMap { day, value in
                day >= cursor && day < bucketEnd ? value : nil
            }

            buckets.append(
                HealthProgressBucket(
                    startDate: cursor,
                    endDate: bucketEnd,
                    workoutCount: bucketWorkouts.count,
                    averageDailySteps: average(stepValues),
                    averageSleepDuration: average(sleepValues),
                    trainingDuration:
                        bucketWorkouts.reduce(0) { $0 + $1.duration },
                    workoutDistanceMeters:
                        bucketWorkouts.reduce(0) { partial, workout in
                            partial +
                                (workout.athlthDistanceMeters ?? 0)
                        }
                )
            )

            cursor = next
        }

        return buckets
    }

    private func average(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private func averageQuantity(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        start: Date,
        end: Date
    ) async throws -> Double? {
        guard start <= end,
              let type =
                HKObjectType.quantityType(
                    forIdentifier: identifier
                )
        else {
            return nil
        }

        let predicate =
            HKQuery.predicateForSamples(
                withStart: start,
                end: end,
                options: .strictStartDate
            )

        return try await withCheckedThrowingContinuation {
            (
                continuation:
                    CheckedContinuation<
                        Double?,
                        Error
                    >
            ) in

            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate:
                    predicate,
                options: .discreteAverage
            ) { _, result, error in
                if let error {
                    continuation.resume(
                        throwing: error
                    )
                    return
                }

                continuation.resume(
                    returning:
                        Self.safeDoubleValue(
                            result?
                                .averageQuantity(),
                            unit: unit
                        )
                )
            }

            healthStore.execute(query)
        }
    }

    private func summedQuantity(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        start: Date,
        end: Date
    ) async throws -> Double? {
        guard start <= end,
              let type = HKObjectType.quantityType(forIdentifier: identifier)
        else {
            return nil
        }

        let predicate = HKQuery.predicateForSamples(
            withStart: start,
            end: end,
            options: .strictStartDate
        )

        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Double?, Error>) in

            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, result, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                continuation.resume(
                    returning: Self.safeDoubleValue(result?.sumQuantity(), unit: unit)
                )
            }

            healthStore.execute(query)
        }
    }

    private func workoutQuantity(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        option: HKStatisticsOptions,
        workout: HKWorkout
    ) async throws -> Double? {
        guard let type =
                HKObjectType.quantityType(
                    forIdentifier: identifier
                )
        else {
            return nil
        }

        func quantity(
            from statistics: HKStatistics
        ) -> HKQuantity? {
            if option.contains(
                .cumulativeSum
            ) {
                return statistics
                    .sumQuantity()
            }

            if option.contains(
                .discreteAverage
            ) {
                return statistics
                    .averageQuantity()
            }

            if option.contains(
                .discreteMax
            ) {
                return statistics
                    .maximumQuantity()
            }

            if option.contains(
                .discreteMin
            ) {
                return statistics
                    .minimumQuantity()
            }

            return nil
        }

        if let statistics =
                workout.statistics(
                    for: type
                ),
           let value =
                Self.safeDoubleValue(
                    quantity(
                        from: statistics
                    ),
                    unit: unit
                ) {
            return value
        }

        // Compatibility fallback for older/imported workouts that have
        // associated samples but no cached workout statistics.
        let predicate =
            HKQuery.predicateForObjects(
                from: workout
            )

        return try await withCheckedThrowingContinuation {
            (
                continuation:
                    CheckedContinuation<
                        Double?,
                        Error
                    >
            ) in

            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate:
                    predicate,
                options: option
            ) { _, result, error in
                if let error {
                    continuation.resume(
                        throwing: error
                    )
                    return
                }

                guard let result else {
                    continuation.resume(
                        returning: nil
                    )
                    return
                }

                continuation.resume(
                    returning:
                        Self.safeDoubleValue(
                            quantity(
                                from: result
                            ),
                            unit: unit
                        )
                )
            }

            healthStore.execute(query)
        }
    }

    private func latestDailyAverageQuantity(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        lookbackDays: Int,
        now: Date = Date()
    ) async throws -> (Double, Date)? {
        let calendar = Calendar.current
        let start =
            calendar.date(
                byAdding: .day,
                value:
                    -max(
                        lookbackDays,
                        1
                    ),
                to: now
            ) ??
            now.addingTimeInterval(
                -Double(
                    max(
                        lookbackDays,
                        1
                    )
                ) * 86_400
            )

        guard let latest =
                try await latestQuantity(
                    identifier: identifier,
                    unit: unit,
                    startDate: start
                ),
              latest.0 > 0
        else {
            return nil
        }

        let dayStart =
            calendar.startOfDay(
                for: latest.1
            )
        guard let dayEnd =
                calendar.date(
                    byAdding: .day,
                    value: 1,
                    to: dayStart
                ),
              let average =
                try await averageQuantity(
                    identifier: identifier,
                    unit: unit,
                    start: dayStart,
                    end: min(dayEnd, now)
                ),
              average > 0
        else {
            return latest
        }

        return (average, latest.1)
    }

    private func latestQuantity(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        startDate: Date
    ) async throws -> (Double, Date)? {
        let endDate = Date()
        guard startDate <= endDate,
              let type = HKObjectType.quantityType(forIdentifier: identifier)
        else {
            return nil
        }

        let predicate = HKQuery.predicateForSamples(
            withStart: startDate,
            end: endDate,
            options: .strictStartDate
        )
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)

        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<(Double, Date)?, Error>) in

            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: 1,
                sortDescriptors: [sort]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                guard let sample = samples?.first as? HKQuantitySample else {
                    continuation.resume(returning: nil)
                    return
                }

                guard let value =
                        Self.safeDoubleValue(
                            sample.quantity,
                            unit: unit
                        )
                else {
                    continuation.resume(
                        returning: nil
                    )
                    return
                }

                continuation.resume(
                    returning:
                        (value, sample.endDate)
                )
            }

            healthStore.execute(query)
        }
    }

    private func latestQuantity(
        identifier: HKQuantityTypeIdentifier,
        unit: HKUnit
    ) async throws -> (Double, Date)? {
        guard let type = HKObjectType.quantityType(forIdentifier: identifier) else {
            return nil
        }

        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)

        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<(Double, Date)?, Error>) in

            let query = HKSampleQuery(
                sampleType: type,
                predicate: nil,
                limit: 1,
                sortDescriptors: [sort]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                guard let sample = samples?.first as? HKQuantitySample else {
                    continuation.resume(returning: nil)
                    return
                }

                guard let value =
                        Self.safeDoubleValue(
                            sample.quantity,
                            unit: unit
                        )
                else {
                    continuation.resume(
                        returning: nil
                    )
                    return
                }

                continuation.resume(
                    returning:
                        (value, sample.endDate)
                )
            }

            healthStore.execute(query)
        }
    }

    private func fetchHeartRateStats(
        for workout: HKWorkout
    ) async throws -> (Double?, Double?) {
        guard let type =
                HKObjectType.quantityType(
                    forIdentifier: .heartRate
                )
        else {
            return (nil, nil)
        }

        let unit =
            HKUnit.count()
                .unitDivided(by: .minute())

        if let statistics =
                workout.statistics(
                    for: type
                ) {
            let average =
                Self.safeDoubleValue(
                    statistics
                        .averageQuantity(),
                    unit: unit
                )
            let maximum =
                Self.safeDoubleValue(
                    statistics
                        .maximumQuantity(),
                    unit: unit
                )
            let validAverage =
                average.flatMap {
                    $0 >= 30 &&
                    $0 <= 260
                        ? $0
                        : nil
                }
            let validMaximum =
                maximum.flatMap {
                    $0 >= 30 &&
                    $0 <= 260
                        ? $0
                        : nil
                }

            if validAverage != nil ||
                validMaximum != nil {
                return (
                    validAverage,
                    validMaximum
                )
            }
        }

        let predicate =
            HKQuery.predicateForObjects(
                from: workout
            )
        let samples =
            try await withCheckedThrowingContinuation {
                (
                    continuation:
                        CheckedContinuation<
                            [HKQuantitySample],
                            Error
                        >
                ) in

                let query = HKSampleQuery(
                    sampleType: type,
                    predicate: predicate,
                    limit: HKObjectQueryNoLimit,
                    sortDescriptors: nil
                ) { _, samples, error in
                    if let error {
                        continuation.resume(
                            throwing: error
                        )
                        return
                    }

                    continuation.resume(
                        returning:
                            samples
                                as? [HKQuantitySample]
                                ?? []
                    )
                }

                healthStore.execute(query)
            }

        let values =
            samples.compactMap {
                sample -> Double? in

                guard let value =
                        Self.safeDoubleValue(
                            sample.quantity,
                            unit: unit
                        ),
                      value >= 30,
                      value <= 260
                else {
                    return nil
                }

                return value
            }

        guard !values.isEmpty else {
            return (nil, nil)
        }

        return (
            values.reduce(0, +) /
                Double(values.count),
            values.max()
        )
    }

    // Sliding GPS windows; exclude implausible fixes and jumps. No route,
    // no record: a whole-workout average is never used as an interval PR.
    private func bestRoutePace(
        in locations: [CLLocation],
        duration: TimeInterval
    ) -> Double? {
        guard duration > 0 else { return nil }
        let points = locations
            .filter {
                $0.horizontalAccuracy >= 0 &&
                $0.horizontalAccuracy <= 35
            }
            .sorted { $0.timestamp < $1.timestamp }
        guard points.count >= 2 else { return nil }

        var distance = Array(repeating: 0.0, count: points.count)
        for i in 1..<points.count {
            let seconds = points[i].timestamp.timeIntervalSince(points[i - 1].timestamp)
            let meters = points[i].distance(from: points[i - 1])
            let accepted = seconds > 0 && meters.isFinite &&
                meters >= 0 && meters / seconds <= 8.5
            distance[i] = distance[i - 1] + (accepted ? meters : 0)
        }

        var end = 1
        var best: Double?
        for start in 0..<(points.count - 1) {
            if end <= start { end = start + 1 }
            let targetTime = points[start].timestamp.addingTimeInterval(duration)
            while end < points.count && points[end].timestamp < targetTime {
                end += 1
            }
            if end >= points.count { break }
            let prev = end - 1
            let dt = points[end].timestamp.timeIntervalSince(points[prev].timestamp)
            guard dt > 0 else { continue }
            let fraction = max(0, min(1,
                targetTime.timeIntervalSince(points[prev].timestamp) / dt))
            let lastDistance = distance[prev] +
                (distance[end] - distance[prev]) * fraction
            let meters = lastDistance - distance[start]
            guard meters > 0 else { continue }
            let pace = duration * 1_000 / meters
            // GPS errors must never produce superhuman performances.
            guard pace.isFinite && pace >= 150 && pace <= 1_200 else {
                continue
            }
            best = min(best ?? pace, pace)
        }
        return best
    }

    private func verifiedRouteAscent(
        in locations: [CLLocation]
    ) -> Double? {
        let points = locations
            .filter {
                $0.horizontalAccuracy >= 0 &&
                $0.horizontalAccuracy <= 35 &&
                $0.verticalAccuracy >= 0 &&
                $0.verticalAccuracy <= 20
            }
            .sorted { $0.timestamp < $1.timestamp }
        guard points.count >= 3 else { return nil }
        var ascent = 0.0
        for i in 1..<points.count {
            let dt = points[i].timestamp.timeIntervalSince(points[i - 1].timestamp)
            guard dt > 0 && dt <= 30,
                  points[i].distance(from: points[i - 1]) / dt <= 8.5
            else { continue }
            let rise = points[i].altitude - points[i - 1].altitude
            if rise >= 1.5 && rise < 30 { ascent += rise }
        }
        return ascent >= 1 ? ascent : nil
    }

    private func fastestSegmentDuration(
        in locations: [CLLocation],
        targetDistance: Double
    ) -> TimeInterval? {
        guard targetDistance > 0 else { return nil }

        let points = locations
            .filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 65 }
            .sorted { $0.timestamp < $1.timestamp }

        guard points.count >= 2 else { return nil }

        var cumulativeDistance = Array(repeating: 0.0, count: points.count)

        for index in 1..<points.count {
            let previous = points[index - 1]
            let current = points[index]
            let elapsed = current.timestamp.timeIntervalSince(previous.timestamp)

            guard elapsed > 0 else {
                cumulativeDistance[index] = cumulativeDistance[index - 1]
                continue
            }

            let distance = current.distance(from: previous)
            let speed = distance / elapsed

            // Reject GPS jumps that would imply a non-running speed.
            let acceptedDistance = distance >= 0 && speed <= 12.5 ? distance : 0
            cumulativeDistance[index] = cumulativeDistance[index - 1] + acceptedDistance
        }

        guard cumulativeDistance.last ?? 0 >= targetDistance else {
            return nil
        }

        var bestDuration: TimeInterval?
        var endIndex = 1

        for startIndex in 0..<(points.count - 1) {
            if endIndex <= startIndex {
                endIndex = startIndex + 1
            }

            while endIndex < points.count &&
                    cumulativeDistance[endIndex] - cumulativeDistance[startIndex] < targetDistance {
                endIndex += 1
            }

            guard endIndex < points.count else { break }

            let previousEndIndex = max(endIndex - 1, startIndex)
            let distanceBeforeEnd =
                cumulativeDistance[previousEndIndex] - cumulativeDistance[startIndex]
            let distanceAtEnd =
                cumulativeDistance[endIndex] - cumulativeDistance[startIndex]
            let finalSegmentDistance = distanceAtEnd - distanceBeforeEnd

            let fraction: Double
            if finalSegmentDistance > 0 {
                fraction = min(
                    max(
                        (targetDistance - distanceBeforeEnd) / finalSegmentDistance,
                        0
                    ),
                    1
                )
            } else {
                fraction = 1
            }

            let finalSegmentTime = points[endIndex].timestamp.timeIntervalSince(
                points[previousEndIndex].timestamp
            )
            let interpolatedEnd = points[previousEndIndex].timestamp.addingTimeInterval(
                finalSegmentTime * fraction
            )
            let duration = interpolatedEnd.timeIntervalSince(points[startIndex].timestamp)

            guard duration > 0 else { continue }

            if bestDuration == nil || duration < bestDuration! {
                bestDuration = duration
            }
        }

        return bestDuration
    }

    private func challengeEndpointsMatch(
        actualLocations: [CLLocation],
        referenceCoordinates: [RouteCoordinate],
        toleranceMeters: Double,
        direction: ChallengeRouteDirection
    ) -> Bool {
        let actual = actualLocations
            .filter {
                $0.horizontalAccuracy >= 0 &&
                $0.horizontalAccuracy <= 65
            }
            .sorted {
                $0.timestamp < $1.timestamp
            }

        guard let actualStart = actual.first,
              let actualFinish = actual.last,
              let referenceStart =
                referenceCoordinates.first,
              let referenceFinish =
                referenceCoordinates.last
        else {
            return false
        }

        let requiredStart = CLLocation(
            latitude: referenceStart.latitude,
            longitude: referenceStart.longitude
        )
        let requiredFinish = CLLocation(
            latitude: referenceFinish.latitude,
            longitude: referenceFinish.longitude
        )

        let direct =
            actualStart.distance(
                from: requiredStart
            ) <= toleranceMeters &&
            actualFinish.distance(
                from: requiredFinish
            ) <= toleranceMeters

        guard direction == .eitherDirection else {
            return direct
        }

        let reverse =
            actualStart.distance(
                from: requiredFinish
            ) <= toleranceMeters &&
            actualFinish.distance(
                from: requiredStart
            ) <= toleranceMeters

        return direct || reverse
    }

    private func workoutForChallenge(uuid: UUID) async throws -> HKWorkout? {
        if let cached = workoutObjects[uuid] {
            return cached
        }

        let predicate = HKQuery.predicateForObject(with: uuid)

        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<HKWorkout?, Error>) in

            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: predicate,
                limit: 1,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                continuation.resume(returning: samples?.first as? HKWorkout)
            }

            healthStore.execute(query)
        }
    }

    private func challengeEvidenceFailure(
        result: WatchWorkoutResult,
        duration: TimeInterval,
        routeMatch: Double?,
        reason: String
    ) -> ChallengeRunningEvidence {
        ChallengeRunningEvidence(
            startedAt: result.startedAt,
            endedAt: result.endedAt,
            durationSeconds: duration,
            distanceMeters: result.distanceMeters,
            routeMatchPercent: routeMatch,
            score: 0,
            detail: String(format: "%.2f km", result.distanceMeters / 1_000),
            isEligible: false,
            ineligibilityReason: reason
        )
    }

    private func challengeClock(_ duration: TimeInterval) -> String {
        let seconds = max(Int(duration.rounded()), 0)
        let hours = seconds / 3_600
        let minutes = (seconds % 3_600) / 60
        let remainder = seconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainder)
        }

        return String(format: "%d:%02d", minutes, remainder)
    }

    private func routeMatchPercent(
        actualLocations: [CLLocation],
        referenceCoordinates: [RouteCoordinate]
    ) -> Double {
        guard actualLocations.count >= 2,
              referenceCoordinates.count >= 2
        else {
            return 0
        }

        let actual = actualLocations
            .filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 65 }

        guard actual.count >= 2 else { return 0 }

        let referenceLocations = referenceCoordinates.map {
            CLLocation(
                latitude: $0.latitude,
                longitude: $0.longitude
            )
        }

        let sampleStep = max(referenceLocations.count / 100, 1)
        let samples = stride(
            from: 0,
            to: referenceLocations.count,
            by: sampleStep
        )
        .map { referenceLocations[$0] }

        guard !samples.isEmpty else { return 0 }

        let tolerance = 80.0
        let matched = samples.reduce(0) { count, reference in
            let nearest = actual.lazy
                .map { $0.distance(from: reference) }
                .min() ?? .greatestFiniteMagnitude

            return count + (nearest <= tolerance ? 1 : 0)
        }

        return Double(matched) / Double(samples.count) * 100
    }

    private func maximumRouteDistance(
        in locations: [CLLocation],
        within duration: TimeInterval
    ) -> Double? {
        let points = locations
            .filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 65 }
            .sorted { $0.timestamp < $1.timestamp }

        guard points.count >= 2, duration > 0 else { return nil }

        var cumulative = Array(repeating: 0.0, count: points.count)

        for index in 1..<points.count {
            let previous = points[index - 1]
            let current = points[index]
            let elapsed = current.timestamp.timeIntervalSince(previous.timestamp)

            guard elapsed > 0 else {
                cumulative[index] = cumulative[index - 1]
                continue
            }

            let distance = current.distance(from: previous)
            let speed = distance / elapsed
            cumulative[index] = cumulative[index - 1] + (
                distance >= 0 && speed <= 12.5 ? distance : 0
            )
        }

        var best = 0.0
        var endIndex = 1

        for startIndex in 0..<(points.count - 1) {
            if endIndex <= startIndex {
                endIndex = startIndex + 1
            }

            let cutoff = points[startIndex].timestamp.addingTimeInterval(duration)

            while endIndex + 1 < points.count &&
                    points[endIndex + 1].timestamp <= cutoff {
                endIndex += 1
            }

            guard endIndex > startIndex else { continue }
            best = max(
                best,
                cumulative[endIndex] - cumulative[startIndex]
            )
        }

        return best > 0 ? best : nil
    }

    private func fetchRoute(for workout: HKWorkout) async throws -> [CLLocation] {
        let predicate = HKQuery.predicateForObjects(from: workout)

        let routes = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<[HKWorkoutRoute], Error>) in

            let query = HKSampleQuery(
                sampleType: HKSeriesType.workoutRoute(),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: (samples as? [HKWorkoutRoute]) ?? [])
                }
            }

            healthStore.execute(query)
        }

        var allLocations: [CLLocation] = []
        for route in routes {
            allLocations.append(contentsOf: try await locations(for: route))
        }

        return allLocations.sorted { $0.timestamp < $1.timestamp }
    }

    private func locations(
        for route: HKWorkoutRoute
    ) async throws -> [CLLocation] {
        try await withCheckedThrowingContinuation {
            (
                continuation:
                    CheckedContinuation<
                        [CLLocation],
                        Error
                    >
            ) in
            let accumulator =
                HealthRouteQueryAccumulator()

            let query =
                HKWorkoutRouteQuery(
                    route: route
                ) {
                    _,
                    batch,
                    done,
                    error in

                    guard let result =
                            accumulator.consume(
                                batch: batch,
                                done: done,
                                error: error
                            )
                    else {
                        return
                    }

                    continuation.resume(
                        with: result
                    )
                }

            healthStore.execute(query)
        }
    }
    nonisolated private static func isTemporarilyUnavailableHealthRead(
        _ error: Error
    ) -> Bool {
        guard let healthError =
                error as? HKError
        else {
            return false
        }

        return healthError.code ==
            .errorDatabaseInaccessible
    }

    nonisolated private static func safeDoubleValue(
        _ quantity: HKQuantity?,
        unit: HKUnit
    ) -> Double? {
        guard let quantity,
              quantity.is(compatibleWith: unit)
        else {
            return nil
        }

        let value = quantity.doubleValue(for: unit)
        return value.isFinite ? value : nil
    }

}

#if targetEnvironment(simulator)
extension HealthKitManager {
    /// App Store pictures only. Apple Health is neither read nor written.
    private func applyStoreDemo() {
        workouts = ATHLTHStoreDemo.workouts
        sleep = ATHLTHStoreDemo.sleep
        heart = ATHLTHStoreDemo.heart
        training = ATHLTHStoreDemo.training
        recovery = ATHLTHStoreDemo.recovery
        lastSuccessfulRefreshAt = Date()
        authorizationStatusChecked = true
        hasCompletedHealthReadThisLaunch = true
    }
}
#endif
