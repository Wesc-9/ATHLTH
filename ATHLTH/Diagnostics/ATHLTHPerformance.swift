import Foundation
import os
import MetricKit

enum ATHLTHPerformance {
    private static let log = OSLog(
        subsystem: Bundle.main.bundleIdentifier ?? "com.wesc9.athlth",
        category: "Performance"
    )

    static func begin(
        _ name: StaticString
    ) -> OSSignpostID {
        let id = OSSignpostID(log: log)
        os_signpost(
            .begin,
            log: log,
            name: name,
            signpostID: id
        )
        return id
    }

    static func end(
        _ name: StaticString,
        id: OSSignpostID
    ) {
        os_signpost(
            .end,
            log: log,
            name: name,
            signpostID: id
        )
    }

    // Bounded, build-scoped local timing aggregates. No identifiers, workout
    // details, network telemetry or writes at frame cadence.
    @MainActor private static let timingStorageKey = "athlth.diagnostics.timings.v2"
    @MainActor private static var buildIdentity: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return version + " (" + build + ")"
    }

    private struct TimingHistory: Codable {
        let build: String
        let samples: [String: [Double]]
    }

    @MainActor private static var timings: [String: [Double]] = {
        guard let data = UserDefaults.standard.data(forKey: timingStorageKey),
              let history = try? JSONDecoder().decode(TimingHistory.self, from: data),
              history.build == buildIdentity else { return [:] }
        return history.samples.mapValues { Array($0.filter { $0.isFinite && $0 >= 0 }.suffix(32)) }
    }()

    static func statistics(_ samples: [Double]) -> (median: Double, p95: Double)? {
        let sorted = samples.filter { $0.isFinite && $0 >= 0 }.sorted()
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        let median = sorted.count.isMultiple(of: 2)
            ? sorted[middle - 1] / 2 + sorted[middle] / 2
            : sorted[middle]
        return (median, sorted[max(0, Int(ceil(Double(sorted.count) * 0.95)) - 1)])
    }

    @MainActor static func recordDuration(_ name: String, since start: TimeInterval) {
        let milliseconds = (ProcessInfo.processInfo.systemUptime - start) * 1_000
        recordDurations([name: milliseconds])
    }

    /// Batch related timing measurements into one bounded storage write.
    static func mergingTimingSamples(_ history: [String: [Double]],
                                     samples: [String: Double]) -> [String: [Double]] {
        var result = history
        for (name, milliseconds) in samples where milliseconds.isFinite && milliseconds >= 0 {
            var values = result[name, default: []]
            values.append(milliseconds)
            result[name] = Array(values.suffix(32))
        }
        return result
    }

    @MainActor static func recordDurations(_ samples: [String: Double]) {
        guard samples.values.contains(where: { $0.isFinite && $0 >= 0 }) else { return }
        timings = mergingTimingSamples(timings, samples: samples)
        if let data = try? JSONEncoder().encode(TimingHistory(build: buildIdentity, samples: timings)) {
            UserDefaults.standard.set(data, forKey: timingStorageKey)
        }
    }

    @MainActor static func timingSummary(_ name: String) -> String {
        guard let samples = timings[name], let stats = statistics(samples) else { return "—" }
        return String(format: "%.0f / %.0f ms (n=%d)", stats.median, stats.p95, samples.count)
    }

    // Explicit allowlist: no arbitrary timing names, identifiers, error
    // strings, account details, or health values are included in an export.
    private static let reportTimingNames = [
        "LifecycleStartup", "StartupAuthentication", "ExerciseLibraryStartup",
        "PhoneWorkoutFinish", "WorkoutReviewPresentation",
        "PhoneFinishToReviewAppearance", "InboxFirstMessageRefresh",
        "DirectMessageFirstRefresh", "WatchNativeAdmission",
        "WatchNativeHandoff", "WatchNativeRequest"
    ]

    static func reportTimingLines(_ history: [String: [Double]]) -> [String] {
        reportTimingNames.map { name in
            let samples = Array((history[name] ?? [])
                .filter { $0.isFinite && $0 >= 0 }.suffix(32))
            guard let stats = statistics(samples) else {
                return "\(name): not measured"
            }
            let values = String(format: "%.0f / %.0f ms (n=%d)", stats.median, stats.p95, samples.count)
            return "\(name): \(values)"
        }
    }

    @MainActor static func diagnosticTimingReport() -> [String] {
        reportTimingLines(timings)
    }

    static func event(
        _ name: StaticString
    ) {
        os_signpost(
            .event,
            log: log,
            name: name
        )
    }
}


/// A view-local, single-entry memo. It does not publish observable changes,
/// retain historical accounts or use a global cache. Keys must include every
/// input affecting the pure projection, including nil results.
final class ATHLTHProjectionMemo<Key: Equatable, Value> {
    private var entry: (key: Key, value: Value)?

    func value(for key: Key, compute: () -> Value) -> Value {
        if let entry, entry.key == key { return entry.value }
        let result = compute()
        entry = (key, result)
        return result
    }

    func clear() { entry = nil }
}

/// Small, owner-local LRU for pure UI projections. No published state,
/// no task scheduling, no global account data. Call on the owning actor.
/// Keys must capture all inputs; clear on account/data revision changes.
final class ATHLTHBoundedProjectionMemo<Key: Equatable, Value> {
    private let capacity: Int
    private var entries: [(key: Key, value: Value)] = []

    init(capacity: Int) { self.capacity = max(1, capacity) }

    func cachedValue(for key: Key) -> Value? {
        guard let index = entries.firstIndex(where: { $0.key == key }) else { return nil }
        let entry = entries.remove(at: index)
        entries.append(entry)
        return entry.value
    }

    func insert(_ value: Value, for key: Key) {
        entries.removeAll { $0.key == key }
        entries.append((key, value))
        if entries.count > capacity { entries.removeFirst(entries.count - capacity) }
    }

    func value(for key: Key, compute: () -> Value) -> Value {
        if let value = cachedValue(for: key) { return value }
        let value = compute()
        insert(value, for: key)
        return value
    }

    func clear() { entries.removeAll(keepingCapacity: true) }
}


/// One shared request per resource and account. Callers arriving during an
/// in-flight read await that read, even when they request a forced refresh.
/// Failed/cancelled reads never advance the successful freshness timestamp.
/// The owning store must reset on account changes.
@MainActor
final class ATHLTHRefreshCoalescer {
    private var pending: (id: UUID, task: Task<Bool, Never>)?
    private var lastSuccess: TimeInterval?
    private let uptime: () -> TimeInterval

    // Monotonic time prevents manual clock changes or NTP adjustments from
    // causing a successful refresh to be cached for the wrong duration.
    init(uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.uptime = uptime
    }

    func run(maxAge: TimeInterval, force: Bool = false,
             work: @escaping @MainActor () async -> Bool) async {
        guard !Task.isCancelled else { return }
        if let pending {
            _ = await pending.task.value
            return
        }
        if !force, let lastSuccess {
            let age = uptime() - lastSuccess
            if age.isFinite && age >= 0 && age < maxAge { return }
        }
        let id = UUID()
        let task = Task { @MainActor in
            guard !Task.isCancelled else { return false }
            return await work()
        }
        pending = (id, task)
        let succeeded = await task.value
        guard pending?.id == id else { return }
        pending = nil
        if succeeded && !task.isCancelled { lastSuccess = uptime() }
    }

    func reset() {
        pending?.task.cancel()
        pending = nil
        lastSuccess = nil
    }
}


/// Owner-local change detection for derived view state. Unlike endpoint or
/// count signatures, equal-length edits to the middle of a collection are
/// observed. Updating the gate itself does not publish SwiftUI changes.
final class ATHLTHProjectionChangeGate<Key: Equatable> {
    private var last: Key?

    func changed(_ key: Key) -> Bool {
        if let last, last == key { return false }
        last = key
        return true
    }

    func reset() { last = nil }
}


/// Read the system only at lifecycle or optional-work boundaries, never at
/// frame cadence. A constrained device must still record and save workouts.
enum ATHLTHSystemResourcePolicy: Equatable, Sendable {
    case normal, constrained, critical

    static func resolve(lowPower: Bool, thermal: ProcessInfo.ThermalState) -> Self {
        switch thermal {
        case .critical: return .critical
        case .serious: return .constrained
        case .fair, .nominal: return lowPower ? .constrained : .normal
        @unknown default: return .constrained
        }
    }

    static var current: Self {
        let process = ProcessInfo.processInfo
        return resolve(lowPower: process.isLowPowerModeEnabled, thermal: process.thermalState)
    }

    var allowsOptionalPreparation: Bool { self == .normal }
    var storageImageBudget: Int { self == .normal ? 20 * 1024 * 1024 : 8 * 1024 * 1024 }
    var exerciseThumbnailBudget: Int { self == .normal ? 24 * 1024 * 1024 : 10 * 1024 * 1024 }

    var title: String {
        switch self {
        case .normal: return ATHLTHLocalization.choose(english: "Normal", norwegian: "Normal")
        case .constrained: return ATHLTHLocalization.choose(english: "Reduced optional work", norwegian: "Redusert tilleggsarbeid")
        case .critical: return ATHLTHLocalization.choose(english: "Critical temperature", norwegian: "Kritisk temperatur")
        }
    }
}

/// MetricKit owns the collection schedule. Retain only the latest delivery
/// timestamps and aggregate counts plus a bounded local stack for explicit
/// user-approved support submissions. No automatic upload or raw error strings.
final class ATHLTHMetricDeliveryObserver: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    private static let shared = ATHLTHMetricDeliveryObserver()
    @MainActor private static var installed = false
    private static let metricDateKey = "athlth.diagnostics.metricKit.lastMetricDate"
    private static let diagnosticDateKey = "athlth.diagnostics.metricKit.lastDiagnosticDate"
    private static let crashKey = "athlth.diagnostics.metricKit.lastCrashCount"
    private static let stackKey = "athlth.diagnostics.metricKit.lastCrashStack"
    private static let stackDateKey = "athlth.diagnostics.metricKit.lastCrashStackDate"
    private static let stackKindKey = "athlth.diagnostics.metricKit.lastStackKind"
    private static let hangKey = "athlth.diagnostics.metricKit.lastHangCount"
    private static let memoryKey = "athlth.diagnostics.metricKit.lastPeakMemoryMB"
    private static let cpuKey = "athlth.diagnostics.metricKit.lastCPUSeconds"
    private static let metricStartKey = "athlth.diagnostics.metricKit.lastMetricStart"
    private static let metricVersionKey = "athlth.diagnostics.metricKit.lastMetricVersion"
    private static let metricBuildKey = "athlth.diagnostics.metricKit.lastMetricBuild"
    private static let mixedVersionsKey = "athlth.diagnostics.metricKit.mixedVersions"

    @MainActor static func install() {
        guard !installed else { return }
        installed = true
        MXMetricManager.shared.add(shared)
    }

    static var lastMetricDate: Date? { UserDefaults.standard.object(forKey: metricDateKey) as? Date }
    static var lastMetricStart: Date? { UserDefaults.standard.object(forKey: metricStartKey) as? Date }
    static var lastMetricVersion: String? { UserDefaults.standard.string(forKey: metricVersionKey) }
    static var lastMetricBuild: String? { UserDefaults.standard.string(forKey: metricBuildKey) }
    static var mixedMetricVersions: Bool? { UserDefaults.standard.object(forKey: mixedVersionsKey) as? Bool }
    static var lastDiagnosticDate: Date? { UserDefaults.standard.object(forKey: diagnosticDateKey) as? Date }
    static var lastCrashCount: Int { UserDefaults.standard.integer(forKey: crashKey) }
    static var lastHangCount: Int { UserDefaults.standard.integer(forKey: hangKey) }

    static var reportStack: String? {
        guard let date = reportStackDate, Date().timeIntervalSince(date) < 7 * 86400 else { return nil }
        return UserDefaults.standard.string(forKey: stackKey)
    }
    static var reportStackDate: Date? { UserDefaults.standard.object(forKey: stackDateKey) as? Date }
    static var reportStackKind: String? { UserDefaults.standard.string(forKey: stackKindKey) }

    static var lastPeakMemoryMB: Double? { UserDefaults.standard.object(forKey: memoryKey) as? Double }
    static var lastCPUSeconds: Double? { UserDefaults.standard.object(forKey: cpuKey) as? Double }

    func didReceive(_ payloads: [MXMetricPayload]) {
        guard let latest = payloads.max(by: { $0.timeStampEnd < $1.timeStampEnd }) else { return }
        let defaults = UserDefaults.standard
        if let previous = Self.lastMetricDate, latest.timeStampEnd < previous { return }
        defaults.set(latest.timeStampBegin, forKey: Self.metricStartKey)
        defaults.set(latest.latestApplicationVersion, forKey: Self.metricVersionKey)
        defaults.set(latest.metaData?.applicationBuildVersion, forKey: Self.metricBuildKey)
        defaults.set(latest.includesMultipleApplicationVersions, forKey: Self.mixedVersionsKey)
        defaults.set(latest.memoryMetrics?.peakMemoryUsage.converted(to: .megabytes).value, forKey: Self.memoryKey)
        defaults.set(latest.cpuMetrics?.cumulativeCPUTime.converted(to: .seconds).value, forKey: Self.cpuKey)
        defaults.set(latest.timeStampEnd, forKey: Self.metricDateKey)
        ATHLTHPerformance.event("MetricKitMetricsReceived")
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        guard !payloads.isEmpty else { return }
        let defaults = UserDefaults.standard
        defaults.set(payloads.reduce(0) { $0 + ($1.crashDiagnostics?.count ?? 0) }, forKey: Self.crashKey)
        defaults.set(payloads.reduce(0) { $0 + ($1.hangDiagnostics?.count ?? 0) }, forKey: Self.hangKey)
        defaults.set(Date(), forKey: Self.diagnosticDateKey)
        // Only Apple's stack tree, never exception reason or the full diagnostic payload.
        let latest = payloads.sorted { $0.timeStampEnd > $1.timeStampEnd }
        var selected: (Data, String)?
        for payload in latest {
            if let crash = payload.crashDiagnostics?.first {
                selected = (crash.callStackTree.jsonRepresentation(), "crash")
                break
            }
            if let hang = payload.hangDiagnostics?.first {
                selected = (hang.callStackTree.jsonRepresentation(), "performance")
                break
            }
        }
        if let (data, kind) = selected, data.count <= 65536,
           let stack = String(data: data, encoding: .utf8) {
            defaults.set(stack, forKey: Self.stackKey)
            defaults.set(Date(), forKey: Self.stackDateKey)
            defaults.set(kind, forKey: Self.stackKindKey)
        }
        ATHLTHPerformance.event("MetricKitDiagnosticsReceived")
    }
}


struct ATHLTHScrollPhaseState {
    private var activeSources: Set<UUID> = []
    var isScrolling: Bool { !activeSources.isEmpty }

    mutating func set(source: UUID, active: Bool) {
        if active { activeSources.insert(source) }
        else { activeSources.remove(source) }
    }
}

/// Phase-only, process-wide hint for OPTIONAL work. Never gate recording,
/// persistence, explicit user operations, or device synchronization here.
@MainActor
enum ATHLTHOptionalScrollWork {
    private static var phaseState = ATHLTHScrollPhaseState()
    private static var scrollSignpost: OSSignpostID?

    static func setScrolling(source: UUID, active: Bool) {
        let wasScrolling = phaseState.isScrolling
        phaseState.set(source: source, active: active)
        let nowScrolling = phaseState.isScrolling
        if !wasScrolling && nowScrolling {
            scrollSignpost = ATHLTHPerformance.begin("InteractiveScroll")
        } else if wasScrolling && !nowScrolling, let signpost = scrollSignpost {
            ATHLTHPerformance.end("InteractiveScroll", id: signpost)
            scrollSignpost = nil
        }
    }

    static var isScrolling: Bool { phaseState.isScrolling }

    /// At most one second of delay; callers may discard speculative work,
    /// or proceed with non-speculative work after the bounded delay.
    static func waitForQuiet() async -> Bool {
        for _ in 0..<5 {
            guard !Task.isCancelled else { return false }
            if !isScrolling { return true }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return false }
        }
        return !Task.isCancelled && !isScrolling
    }
}

// Process-local aggregate only. Never persist account IDs, SQL, error strings or GPS.
enum ATHLTHRuntimeDiagnostics {
    enum Metric: String, CaseIterable, Sendable {
        case home, train, insights, explore, community, profile, history
    }

    struct Snapshot: Sendable {
        var memoryWarnings = 0
        var slowTransactions = 0
        var failedTransactions = 0
        var samples: [Metric: [Double]] = [:]

        mutating func record(_ metric: Metric, milliseconds: Double, failed: Bool = false) {
            guard milliseconds.isFinite, milliseconds >= 0 else { return }
            if metric == .history {
                if milliseconds >= 100 { slowTransactions += 1 }
                if failed { failedTransactions += 1 }
            }
            samples[metric, default: []].append(milliseconds)
            if samples[metric, default: []].count > 32 {
                samples[metric]?.removeFirst()
            }
        }

        func summary(_ metric: Metric) -> String {
            guard let values = samples[metric], let stats = ATHLTHPerformance.statistics(values) else { return "—" }
            return String(format: "%.1f / %.1f ms (n=%d)", stats.median, stats.p95, values.count)
        }

        var report: [String] {
            ["Process memory warnings: \(memoryWarnings)",
             "History transactions >=100 ms: \(slowTransactions)",
             "History transaction errors: \(failedTransactions)",
             "Tab construction to appearance and history transactions (median / p95):"] +
                Metric.allCases.map { "\($0.rawValue): \(summary($0))" }
        }
    }

    private static let state = OSAllocatedUnfairLock(initialState: Snapshot())
    static var snapshot: Snapshot { state.withLock { $0 } }
    static func memoryWarning() { state.withLock { $0.memoryWarnings += 1 } }
    static func record(_ metric: Metric, since start: TimeInterval, failed: Bool = false) {
        let ms = (ProcessInfo.processInfo.systemUptime - start) * 1000
        state.withLock { $0.record(metric, milliseconds: ms, failed: failed) }
    }
}

// One sample per selection in each window. Rebuilding a view or dismissing
// a sheet must not restart the timer or record a second, stale appearance.
@MainActor
final class ATHLTHTabAppearanceTiming {
    private var selection: Int?
    private var start: TimeInterval?

    func begin(_ tab: Int) -> TimeInterval? {
        if selection != tab {
            selection = tab
            start = ProcessInfo.processInfo.systemUptime
        }
        return start
    }

    func finish(_ tab: Int, since token: TimeInterval?) -> TimeInterval? {
        guard selection == tab, let token, start == token else { return nil }
        start = nil
        return token
    }
}
