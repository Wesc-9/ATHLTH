import SwiftUI

enum ATHLTHWatchPinchUse { case running, strength }

extension View {
    /// The finger pinch follows the setting. The button itself stays usable.
    func athlthPinch(_ use: ATHLTHWatchPinchUse, isEnabled: Bool = true) -> some View {
        modifier(ATHLTHWatchPinchShortcut(use: use, isEnabled: isEnabled))
    }
}

private struct ATHLTHWatchPinchShortcut: ViewModifier {
    @AppStorage(ATHLTHWatchGesturePreferences.enabledKey) private var enabled = false
    @AppStorage(ATHLTHWatchGesturePreferences.runningKey) private var running = true
    @AppStorage(ATHLTHWatchGesturePreferences.strengthKey) private var strength = true
    let use: ATHLTHWatchPinchUse
    let isEnabled: Bool

    func body(content: Content) -> some View {
        let allowed = enabled && (use == .running ? running : strength) && isEnabled
        content.handGestureShortcut(.primaryAction, isEnabled: allowed)
    }
}

import CoreMotion
import AVFoundation
import WatchKit

/// The detector is serialized off the UI thread. Its lock also protects
/// snapshot reads and rejects callbacks from a stopped/replaced set.
private final class WatchRepMotionWorker: @unchecked Sendable {
    struct Change: Sendable {
        let count: Int
        let suggestsReview: Bool
    }

    private let lock = NSLock()
    private var detector: ATHLTHRepMotionDetector
    private var active: UUID?
    private var headMovingAt: Double?
    private var lastWristReceivedAt: Double?

    init(profile: ATHLTHRepMotionProfile = .generic, calibration: ATHLTHRepMotionCalibration? = nil,
         restoredCount: Int? = nil) {
        detector = ATHLTHRepMotionDetector(profile: profile, calibration: calibration)
        if let restoredCount { detector.restoreCount(restoredCount) }
    }

    func begin(_ id: UUID, resuming: Bool) {
        lock.lock(); defer { lock.unlock() }
        if resuming { detector.interrupt() }
        active = id
        headMovingAt = nil
        lastWristReceivedAt = nil
    }

    func stop() {
        lock.lock(); defer { lock.unlock() }
        active = nil
        headMovingAt = nil
    }

    var summary: ATHLTHRepMotionCycleSummary {
        lock.lock(); defer { lock.unlock() }
        return detector.summary
    }

    var lastSampleAt: Double? {
        lock.lock(); defer { lock.unlock() }
        return lastWristReceivedAt
    }

    var uninterrupted: Bool {
        lock.lock(); defer { lock.unlock() }
        return detector.uninterrupted
    }

    var current: Change {
        lock.lock(); defer { lock.unlock() }
        return Change(count: detector.count, suggestsReview: detector.suggestsReview)
    }

    func head(_ id: UUID, moving: Bool, receivedAt: Double) {
        lock.lock(); defer { lock.unlock() }
        guard active == id else { return }
        if moving && receivedAt.isFinite { headMovingAt = receivedAt }
    }

    func wrist(_ id: UUID, timestamp: Double, x: Double, y: Double, z: Double,
               acceleration: Double, receivedAt: Double) -> Change? {
        lock.lock(); defer { lock.unlock() }
        guard active == id else { return nil }
        if timestamp.isFinite && x.isFinite && y.isFinite && z.isFinite && receivedAt.isFinite {
            lastWristReceivedAt = receivedAt
        }
        let previous = detector.count
        let review = detector.suggestsReview
        let supplemental = ATHLTHRepMotionContext.isMoving(acceleration: acceleration, rotation: 0) ||
            ATHLTHRepMotionContext.freshHeadMovement(movingAt: headMovingAt, receivedAt: receivedAt)
        let count = detector.ingest(timestamp: timestamp, x: x, y: y, z: z, supplementalMotion: supplemental)
        guard previous != count || review != detector.suggestsReview else { return nil }
        return Change(count: count, suggestsReview: detector.suggestsReview)
    }
}

/// Sensors run only during the explicitly armed set, never during rest.
/// No raw samples are retained or sent over the network.
@MainActor
private final class WatchRepCounter: ObservableObject {
    @Published private(set) var count = 0
    @Published private(set) var measuring = false
    @Published private(set) var unavailable = false
    @Published private(set) var suggestsReview = false
    private let motion = CMMotionManager()
    private var headphoneMotion: CMHeadphoneMotionManager?
    private let queue: OperationQueue = {
        let value = OperationQueue()
        value.name = "athlth.motion.set"
        value.maxConcurrentOperationCount = 1
        value.qualityOfService = .utility
        return value
    }()
    private var worker = WatchRepMotionWorker()
    private var generation = UUID()
    private var timeoutTask: Task<Void, Never>?

    var summary: ATHLTHRepMotionCycleSummary { worker.summary }
    var uninterrupted: Bool { worker.uninterrupted && !unavailable }

    func start(profile: ATHLTHRepMotionProfile, calibration: ATHLTHRepMotionCalibration?,
               headphones: Bool, restoredCount: Int? = nil) {
        stop()
        count = restoredCount ?? 0
        worker = WatchRepMotionWorker(profile: profile, calibration: calibration, restoredCount: restoredCount)
        beginUpdates(resuming: false, headphones: headphones)
    }

    func resume(headphones: Bool) {
        stop()
        beginUpdates(resuming: true, headphones: headphones)
    }

    private func beginUpdates(resuming: Bool, headphones: Bool) {
        suggestsReview = false
        unavailable = !motion.isDeviceMotionAvailable
        guard !unavailable else { return }
        let id = UUID()
        generation = id
        let activeWorker = worker
        activeWorker.begin(id, resuming: resuming)
        measuring = true
        motion.deviceMotionUpdateInterval = 0.05
        motion.startDeviceMotionUpdates(to: queue) { @Sendable [weak self, activeWorker] data, error in
            guard let data else {
                if error != nil {
                    Task { @MainActor [weak self] in
                        guard let self, self.generation == id else { return }
                        self.unavailable = true
                        self.stop()
                    }
                }
                return
            }
            let x = data.rotationRate.x, y = data.rotationRate.y, z = data.rotationRate.z
            let a = data.userAcceleration
            let magnitude = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            guard activeWorker.wrist(id, timestamp: data.timestamp, x: x, y: y, z: z,
                acceleration: magnitude, receivedAt: ProcessInfo.processInfo.systemUptime) != nil else { return }
            // Publish on a completed rep or review transition, not at 20 Hz.
            Task { @MainActor [weak self] in
                guard let self, self.measuring, self.generation == id else { return }
                let change = activeWorker.current
                if change.count != self.count { self.count = change.count }
                if self.suggestsReview != change.suggestsReview { self.suggestsReview = change.suggestsReview }
                if change.count >= 100 { self.stop() }
            }
        }
        // On unsupported/disconnected headphones the wrist remains the only
        // source. No raw data is transmitted to iPhone, and no connection
        // polling continues after the set.
        if headphones, #available(watchOS 11.0, *) {
            let manager = CMHeadphoneMotionManager()
            let authorization = CMHeadphoneMotionManager.authorizationStatus()
            if manager.isDeviceMotionAvailable, authorization != .denied, authorization != .restricted {
                headphoneMotion = manager
                manager.startDeviceMotionUpdates(to: queue) { @Sendable [activeWorker] data, _ in
                    guard let data else { return }
                    let a = data.userAcceleration, rotation = data.rotationRate
                    let moving = ATHLTHRepMotionContext.isMoving(
                        acceleration: (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot(),
                        rotation: (rotation.x * rotation.x + rotation.y * rotation.y + rotation.z * rotation.z).squareRoot())
                    activeWorker.head(id, moving: moving, receivedAt: ProcessInfo.processInfo.systemUptime)
                }
            }
        }
        // Missing data is not evidence of a stationary athlete. Check the
        // monotonic receive time once per second, without publishing samples.
        let beganAt = ProcessInfo.processInfo.systemUptime
        timeoutTask = Task { @MainActor [weak self, activeWorker] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, self.generation == id, self.measuring else { return }
                let now = ProcessInfo.processInfo.systemUptime
                if now - beganAt >= 300 || ATHLTHRepMotionFlowPolicy.sensorIsSilent(
                    lastSampleAt: activeWorker.lastSampleAt, startedAt: beganAt, now: now) {
                    self.unavailable = true
                    self.stop()
                    return
                }
            }
        }
    }

    func stop() {
        generation = UUID()
        worker.stop()
        if measuring { count = worker.current.count }
        timeoutTask?.cancel()
        timeoutTask = nil
        motion.stopDeviceMotionUpdates()
        headphoneMotion?.stopDeviceMotionUpdates()
        headphoneMotion = nil
        measuring = false
    }
}

/// Watch-specific opt-in. The AirPods pilot has a separate switch on iPhone.
enum WatchMotionPreferences {
    static let headAnswersKey = "athlth.watch.motion.headAnswers.v1"
    static let headCalibrationKey = "athlth.watch.motion.headCalibration.v1"
    static let handsFreeKey = "athlth.watch.motion.handsFree.v1"
    static let enabledKey = "athlth.watch.motion.enabled.v1"
    static let automaticKey = "athlth.watch.motion.automatic.v1"
    static let preparationKey = "athlth.watch.motion.preparation.v1"
    static let experimentalProfilesKey = "athlth.watch.motion.experimentalProfiles.v1"
    static let backgroundCountingKey = "athlth.watch.motion.backgroundCounting.v1"
    static let headphoneContextKey = "athlth.watch.motion.headphoneContext.v1"
    static let autoReviewKey = "athlth.watch.motion.autoReview.v1"
    static let voiceKey = "athlth.watch.motion.voice.v1"
}

struct WatchMotionSettingsView: View {
    @State private var experimentsExpanded = false
    @AppStorage(WatchMotionPreferences.enabledKey) private var enabled = false
    @AppStorage(WatchMotionPreferences.automaticKey) private var automatic = false
    @AppStorage(WatchMotionPreferences.handsFreeKey) private var handsFree = false
    @AppStorage(WatchMotionPreferences.headAnswersKey) private var headAnswers = false
    @AppStorage(WatchMotionPreferences.experimentalProfilesKey) private var experimentalProfiles = false
    @AppStorage(WatchMotionPreferences.autoReviewKey) private var autoReview = false
    @AppStorage(WatchMotionPreferences.backgroundCountingKey) private var backgroundCounting = false
    @AppStorage(WatchMotionPreferences.headphoneContextKey) private var headphoneContext = false
    @AppStorage(WatchMotionPreferences.preparationKey) private var preparation = 3
    @AppStorage(WatchMotionPreferences.voiceKey) private var voice = ATHLTHRepMotionVoiceLevel.minimal.rawValue
    @State private var showingHeadCalibration = false

    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }

    /// Shows what the phone has chosen until it is changed here.
    private var answersBinding: Binding<Bool> {
        Binding(get: { headAnswers || WatchHeadGestureSampler.isOn(owner: WatchRouteStore.shared.companionAccountID) },
                set: { headAnswers = $0 })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(tr("Nod and shake to answer", "Nikk og rist for å svare"), isOn: answersBinding)
                Text(tr("With AirPods. The questions are chosen on your iPhone: AirPods → ATHLTH Motion.",
                        "Med AirPods. Spørsmålene velges på iPhone: AirPods → ATHLTH Motion."))
                    .font(.caption2).foregroundStyle(WatchNightTheme.secondary)
                if answersBinding.wrappedValue {
                    Button(tr("Calibrate head gestures", "Kalibrer hodebevegelser")) { showingHeadCalibration = true }
                        .sheet(isPresented: $showingHeadCalibration) { WatchHeadCalibrationView() }
                }
                Toggle(tr("Count repetitions", "Tell repetisjoner"), isOn: $enabled)
                Toggle(tr("Automatic reps", "Automatisk repetisjonstelling"), isOn: $automatic)
                    .disabled(!enabled)
                if enabled {
                    Toggle(tr("Hands-free flow · beta", "Berøringsfri flyt · beta"), isOn: $handsFree)
                    if headAnswers {
                        Text(tr("Nod acknowledges count. Double tap still saves.", "Nikk godkjenner antall. Dobbeltrykk lagrer fortsatt."))
                            .font(.caption2).foregroundStyle(WatchNightTheme.secondary)
                    }
                }
                if enabled && (automatic || handsFree) {
                    Toggle(tr("Suggest review · beta", "Foreslå kontroll · beta"), isOn: $autoReview)
                    Picker(tr("Preparation", "Klargjøring"), selection: $preparation) {
                        ForEach([3, 5, 10], id: \.self) { seconds in
                            Text("\(seconds) s").tag(seconds)
                        }
                    }
                }
                if enabled && automatic {
                    Toggle(tr("Wrist down · beta", "Senket håndledd · beta"), isOn: $backgroundCounting)
                    Text(backgroundCounting
                        ? tr("Counting continues with the wrist down. Raise to review.",
                             "Tellingen fortsetter med senket håndledd. Løft for kontroll.")
                        : tr("Counting pauses when the screen becomes inactive.",
                             "Tellingen settes på pause når skjermen blir inaktiv."))
                        .font(.caption2).foregroundStyle(WatchNightTheme.secondary)
                    Button {
                        experimentsExpanded.toggle()
                    } label: {
                        Label(tr("Sensor experiments", "Sensoreksperimenter"),
                              systemImage: experimentsExpanded ? "chevron.up" : "chevron.down")
                    }
                    if experimentsExpanded {
                        Toggle(tr("More exercise profiles", "Flere øvelsesprofiler"), isOn: $experimentalProfiles)
                        if experimentalProfiles {
                            Text(tr("Includes rows. The Watch can only measure movement of the wrist wearing it.",
                                    "Inkluderer roing. Klokken måler kun bevegelsen til håndleddet den sitter på."))
                                .font(.caption2).foregroundStyle(WatchNightTheme.secondary)
                        }
                        Toggle(tr("AirPods context", "AirPods-kontekst"), isOn: $headphoneContext)
                    }
                }
                if enabled {
                    Picker(tr("Motion voice", "Motion-stemme"), selection: $voice) {
                        Text(tr("Off", "Av")).tag(ATHLTHRepMotionVoiceLevel.off.rawValue)
                        Text(tr("Minimal", "Minimal")).tag(ATHLTHRepMotionVoiceLevel.minimal.rawValue)
                        Text(tr("Milestones", "Milepæler")).tag(ATHLTHRepMotionVoiceLevel.milestones.rawValue)
                        Text(tr("Every rep", "Hver rep")).tag(ATHLTHRepMotionVoiceLevel.everyRep.rawValue)
                    }
                    Text(tr("Minimal: last three seconds and count at review. Requires Audio Coach. Other Coach settings are unchanged.", "Minimal: de siste tre sekundene og antall ved kontroll. Krever Audio Coach. Øvrige Coach-innstillinger er uendret."))
                        .font(.caption2).foregroundStyle(WatchNightTheme.secondary)
                }
                Text(automatic
                     ? tr("Supported exercises count after preparation. Double tap stops counting for review. Other exercises use manual counting.", "Støttede øvelser telles etter nedtelling. Dobbeltrykk stopper tellingen for kontroll. Andre øvelser bruker manuell telling.")
                     : tr("In the count screen, double tap adds one rep. Review the count before saving the set.", "I tellevisningen gir dobbeltrykk én rep. Kontroller antallet før du lagrer settet."))
                    .font(.caption2).foregroundStyle(WatchNightTheme.secondary)
                Text(tr("Experimental · Watch only. Counts are never saved automatically.", "Eksperimentelt · kun Watch. Antall lagres aldri automatisk."))
                    .font(.caption2).foregroundStyle(WatchNightTheme.secondary)
            }
            .padding(.horizontal, 6)
        }
        .background(WatchNightTheme.canvas.ignoresSafeArea())
        .foregroundStyle(WatchNightTheme.ink)
        .navigationTitle("Motion")
    }
}

/// The finger pinch that presses the main button during a workout.
struct WatchPinchSettingsView: View {
    @AppStorage(ATHLTHWatchGesturePreferences.enabledKey) private var enabled = false
    @AppStorage(ATHLTHWatchGesturePreferences.runningKey) private var running = true
    @AppStorage(ATHLTHWatchGesturePreferences.strengthKey) private var strength = true

    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(tr("Double tap", "Knips"), isOn: $enabled)
                Text(tr("Pinch your thumb and index finger to press the main button. The buttons still work when this is off.",
                        "Knips med tommel og pekefinger for å trykke hovedknappen. Knappene virker fortsatt når dette er av."))
                    .font(.caption2).foregroundStyle(WatchNightTheme.secondary)
                Toggle(tr("While running", "Under løping"), isOn: $running)
                    .disabled(!enabled)
                Text(tr("Starts the main section, or marks a lap.", "Starter hoveddelen, eller markerer en runde."))
                    .font(.caption2).foregroundStyle(WatchNightTheme.secondary)
                Toggle(tr("While lifting", "Under styrke"), isOn: $strength)
                    .disabled(!enabled)
                Text(tr("Starts, finishes or counts a set.", "Starter, avslutter eller teller et sett."))
                    .font(.caption2).foregroundStyle(WatchNightTheme.secondary)
            }
            .padding(.horizontal, 6)
        }
        .background(WatchNightTheme.canvas.ignoresSafeArea())
        .foregroundStyle(WatchNightTheme.ink)
        .navigationTitle(tr("Double tap", "Knips"))
    }
}

/// Lives above the timer/start controls and the reduced-luminance layout.
@MainActor
final class WatchMotionPresentation: ObservableObject {
    struct Request: Identifiable {
        let id = UUID()
        let snapshot: WatchStrengthSessionSnapshot
        let starts: Bool
    }
    @Published var request: Request?
    var draft: ATHLTHMotionDraft?

    func present(_ snapshot: WatchStrengthSessionSnapshot, starts: Bool) {
        guard request == nil else { return }
        if draft?.matches(snapshot.motionRepSetKey) != true { draft = nil }
        request = Request(snapshot: snapshot, starts: starts)
    }
}

/// Route both strength layouts through the same preparation flow. Only
/// supported, opted-in automatic sets defer the existing start command.
struct WatchMotionStartSetButton<Label: View>: View {
    @EnvironmentObject private var workout: WatchWorkoutManager
    @AppStorage(WatchMotionPreferences.enabledKey) private var enabled = false
    @AppStorage(WatchMotionPreferences.automaticKey) private var automatic = false
    @AppStorage(WatchMotionPreferences.handsFreeKey) private var handsFree = false
    @AppStorage(WatchMotionPreferences.headAnswersKey) private var headAnswers = false
    @AppStorage(WatchMotionPreferences.experimentalProfilesKey) private var experimentalProfiles = false
    let snapshot: WatchStrengthSessionSnapshot
    @ViewBuilder var label: Label
    @EnvironmentObject private var presentation: WatchMotionPresentation

    var body: some View {
        Button {
            if enabled && ATHLTHRepMotionFlowPolicy.mayOpenCounting(
                supported: snapshot.motionRepSetSupported,
                hasProfile: snapshot.motionRepProfile(allowExperimental: experimentalProfiles) != nil,
                automatic: automatic, handsFree: handsFree) {
                guard workout.state == .running, !workout.strengthActionPending else { return }
                presentation.present(snapshot, starts: true)
            } else {
                workout.startStrengthSet()
            }
        } label: { label }
    }
}

/// Both Watch strength layouts use this explicit count entry.
struct WatchRepCounterButton: View {
    @EnvironmentObject private var workout: WatchWorkoutManager
    @AppStorage(WatchMotionPreferences.enabledKey) private var enabled = false
    let snapshot: WatchStrengthSessionSnapshot
    /// Only the symbol, for the row of buttons on the set page.
    var compact = false
    @EnvironmentObject private var presentation: WatchMotionPresentation

    var body: some View {
        if enabled, snapshot.motionRepSetKey != nil {
            let title = ATHLTHLocalization.choose(english: "Count reps", norwegian: "Tell reps")
            Group {
                if compact {
                    Button { presentation.present(snapshot, starts: true) } label: {
                        Image(systemName: "waveform.path")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(WatchTheme.liveStrengthReps)
                            .frame(width: 38)
                            .frame(maxHeight: .infinity)
                            .background(WatchTheme.liveStrengthReps.opacity(0.16), in: RoundedRectangle(cornerRadius: 14))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title)
                } else {
                    Button { presentation.present(snapshot, starts: true) } label: {
                        Label(title, systemImage: "waveform.path")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                }
            }
            .disabled(workout.state != .running || workout.strengthActionPending)
        }
    }
}

/// With Motion enabled, the usual completion control opens a review rather
/// than saving a repetition set on the first gesture. Non-rep sets retain
/// their original action and native shortcut.
struct WatchMotionCompleteSetButton<Label: View>: View {
    @EnvironmentObject private var workout: WatchWorkoutManager
    @AppStorage(WatchMotionPreferences.enabledKey) private var enabled = false
    let snapshot: WatchStrengthSessionSnapshot
    @ViewBuilder var label: Label
    @EnvironmentObject private var presentation: WatchMotionPresentation

    private var usesReview: Bool { enabled && snapshot.motionRepSetSupported }

    var body: some View {
        Button {
            if usesReview {
                guard workout.state == .running, snapshot.motionRepSetKey != nil else { return }
                presentation.present(snapshot, starts: false)
            } else {
                workout.completeStrengthSet()
            }
        } label: { label }
        .athlthPinch(.strength, isEnabled:
            snapshot.setEffortStartedAt != nil && !snapshot.isResting &&
            !snapshot.currentExerciseComplete && !workout.strengthActionPending)
        .disabled(workout.strengthActionPending ||
                  (usesReview && (snapshot.motionRepSetKey == nil || workout.state != .running)))
    }
}

struct WatchMotionSetSheet: View {
    @EnvironmentObject private var presentation: WatchMotionPresentation
    @State private var restored = false
    @State private var detectedBeforeManual: Int?
    @State private var sensorInterrupted = false
    @State private var discardDraft = false
    @State private var editingDetails = false
    @EnvironmentObject private var workout: WatchWorkoutManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(WatchMotionPreferences.enabledKey) private var enabled = false
    @AppStorage(WatchMotionPreferences.automaticKey) private var automatic = false
    @AppStorage(WatchMotionPreferences.handsFreeKey) private var handsFree = false
    @AppStorage(WatchMotionPreferences.headAnswersKey) private var headAnswers = false
    @AppStorage(WatchMotionPreferences.experimentalProfilesKey) private var experimentalProfiles = false
    @StateObject private var counter = WatchRepCounter()
    let original: WatchStrengthSessionSnapshot
    let beginsCounting: Bool
    @AppStorage(WatchMotionPreferences.autoReviewKey) private var autoReview = false
    @AppStorage(WatchMotionPreferences.backgroundCountingKey) private var backgroundCounting = false
    @AppStorage(WatchMotionPreferences.headphoneContextKey) private var headphoneContext = false
    @AppStorage(WatchMotionPreferences.preparationKey) private var preparation = 3
    @AppStorage(WatchMotionPreferences.voiceKey) private var voice = ATHLTHRepMotionVoiceLevel.minimal.rawValue
    @AppStorage(ATHLTHWatchGesturePreferences.enabledKey) private var pinch = false
    @AppStorage(ATHLTHWatchGesturePreferences.strengthKey) private var pinchStrength = true
    @State private var countdownIdentity = UUID()
    @State private var useCalibration = false
    @State private var calibrationKey: String?
    @State private var activeCalibration: ATHLTHRepMotionCalibration?
    @State private var expectedSet: ATHLTHRepMotionSetKey?
    @State private var preparing = false
    @State private var preparationRemaining = 0
    @State private var preparationCancelled = false
    @State private var reviewing: Bool
    @State private var reps: Int
    @State private var autoMode = false
    @State private var initialized = false
    @State private var submissionInProgress = false
    @State private var submissionFailed = false
    @State private var canContinue = false
    @State private var countWasCorrected = false
    @State private var tempoCueSent = false
    @State private var manualTargetSuggested = false
    @State private var reviewOpenedAt: TimeInterval?
    @State private var gestureReady = false
    @State private var reviewCuePending = false
    @State private var headAcknowledged = false
    @State private var headListening = false

    init(original: WatchStrengthSessionSnapshot, beginsCounting: Bool) {
        self.original = original
        self.beginsCounting = beginsCounting
        _expectedSet = State(initialValue: original.motionRepSetKey)
        _reviewing = State(initialValue: !beginsCounting)
        _reps = State(initialValue: beginsCounting ? 0 : min(100, max(0, original.draftReps)))
    }

    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }

    private var sameSlot: Bool {
        guard enabled, workout.state == .running, !workout.strengthActionPending,
              let current = workout.strengthSession, current.motionRepSetSupported else { return false }
        let currentIdentity = current.exerciseQueue?.first(where: { $0.index == current.exerciseIndex })?.libraryExerciseID
        let originalIdentity = original.exerciseQueue?.first(where: { $0.index == original.exerciseIndex })?.libraryExerciseID
        return current.workoutID == original.workoutID &&
            current.exerciseIndex == original.exerciseIndex && current.setIndex == original.setIndex &&
            current.exerciseName == original.exerciseName && currentIdentity == originalIdentity
    }

    private var sameSet: Bool {
        guard sameSlot, let expectedSet else { return false }
        return workout.strengthSession?.motionRepSetKey == expectedSet
    }

    private var validContext: Bool {
        if expectedSet != nil { return sameSet }
        return sameSlot && beginsCounting && original.setEffortStartedAt == nil &&
            workout.strengthSession?.setEffortStartedAt == nil
    }

    private var displayedReps: Int { autoMode && !reviewing ? counter.count : reps }
    private var voiceLevel: ATHLTHRepMotionVoiceLevel { ATHLTHRepMotionVoiceLevel(rawValue: voice) ?? .minimal }
    private var calibrationCandidate: ATHLTHRepMotionCalibration? {
        guard autoMode, reviewing, counter.uninterrupted, !countWasCorrected, calibrationKey != nil,
              let profile = original.motionRepProfile(allowExperimental: experimentalProfiles) else { return nil }
        return counter.summary.calibration(profile: profile, confirmed: reps)
    }

    private func announceRep(_ count: Int) {
        guard sameSet, !preparing, !reviewing, scenePhase == .active else { return }
        if autoMode, !tempoCueSent, counter.uninterrupted,
           voiceLevel == .milestones || voiceLevel == .everyRep,
           count != original.draftReps,
           let target = ATHLTHRepMotionTempoTarget.seconds(original.motionRepPlanTempo),
           ATHLTHRepMotionTempoTarget.significantlyDifferent(counter.summary.cycles, target: target) {
            tempoCueSent = true
            workout.speakMotionTempoDeviation()
            return
        }
        if voiceLevel.announcesRep(count, target: original.draftReps) { workout.speakMotionReps(count) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 7) {
                Text(original.exerciseName ?? tr("Strength", "Styrke"))
                    .font(.caption.weight(.semibold)).lineLimit(2)
                if preparing {
                    Text(tr("Get ready", "Gjør deg klar"))
                        .font(.caption.weight(.semibold))
                    Text(String(preparationRemaining))
                        .font(.system(size: 48, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .accessibilityIdentifier("watch-motion-countdown")
                    Text(tr("Counting starts at the next vibration.", "Tellingen starter ved neste startvibrasjon."))
                        .font(.caption2).foregroundStyle(WatchTheme.muted)
                        .multilineTextAlignment(.center)
                    Button(tr("Cancel", "Avbryt"), role: .cancel) { cancelPreparation() }
                } else {
                Text(reviewing ? tr("Review reps", "Kontroller reps") :
                     autoMode ? tr("Estimated reps · beta", "Estimerte reps · beta") : tr("Count reps", "Tell reps"))
                    .font(.caption2).foregroundStyle(WatchTheme.muted)
                Text(String(displayedReps))
                    .font(.system(size: 42, weight: .semibold, design: .rounded)).monospacedDigit()
                    .accessibilityIdentifier("watch-motion-reps")
                if let tempo = original.motionRepPlanTempo, !tempo.isEmpty {
                    Text(tr("Target tempo", "Måltempo") + " · " + tempo)
                        .font(.caption2).foregroundStyle(WatchTheme.muted)
                }
                if reviewing {
                    if restored {
                        Text(tr("Recovered count. Check before saving or continuing.",
                                "Tellingen er gjenopprettet. Kontroller før du fortsetter."))
                            .font(.caption2)
                    }
                    if reps == 0 {
                        Text(tr("Add at least one rep or skip the set from the workout.",
                                "Legg til minst én rep eller hopp over settet fra økten."))
                            .font(.caption2)
                    }
                    HStack {
                        Button { countWasCorrected = true; reps = ATHLTHRepMotionCountPolicy.decrement(reps) } label: { Image(systemName: "minus") }
                            .disabled(reps == 0)
                            .accessibilityLabel(tr("Remove rep", "Trekk fra rep"))
                        Button { countWasCorrected = true; reps = ATHLTHRepMotionCountPolicy.increment(reps) } label: { Image(systemName: "plus") }
                            .disabled(reps == 100)
                            .accessibilityLabel(tr("Add rep", "Legg til rep"))
                    }
                    if autoMode && counter.unavailable {
                        Text(tr("Sensor interrupted. Check the count or continue manually.",
                                "Sensor avbrutt. Kontroller antallet eller fortsett manuelt."))
                            .font(.caption2).foregroundStyle(WatchTheme.muted)
                    }
                    if let current = workout.strengthSession, sameSet {
                        Button {
                            editingDetails.toggle()
                            if editingDetails {
                                workout.cancelMotionHeadQuestion()
                                gestureReady = false
                            } else { armReviewGesture() }
                        } label: {
                            Label(tr("Set", "Sett") + " \(current.setIndex + 1)/\(current.setCount) · " +
                                (current.loadKindRaw == "resistanceLevel" ? tr("Level", "Nivå") + " \(current.draftResistanceLevel ?? 5)" :
                                    String(format: "%.1f kg", current.draftWeightKilograms)),
                                systemImage: editingDetails ? "chevron.up" : "slider.horizontal.3")
                                .font(.caption2.bold())
                        }
                        if editingDetails {
                            WatchLiveLoadEditor(snapshot: current)
                            WatchLiveSetEditor(snapshot: current)
                        }
                    }
                    if autoMode, !countWasCorrected,
                       let cycles = counter.summary.timings(confirmed: reps, uninterrupted: counter.uninterrupted) {
                        let mean = cycles.reduce(0.0) { $0 + $1.elapsed } / Double(cycles.count)
                        let active = cycles.reduce(0.0) { $0 + $1.activeSeconds }
                        Text(String(format: tr("%.1f s/rep · %.1f s motion", "%.1f s/rep · %.1f s bevegelse"), mean, active))
                            .font(.caption2).foregroundStyle(WatchTheme.muted)
                        Text(tr("Wrist estimate, not muscle tension.", "Håndleddsestimat, ikke muskelspenning."))
                            .font(.caption2).foregroundStyle(WatchTheme.muted)
                    }
                    if autoMode, ATHLTHRepMotionEvidence.make(
                        summary: counter.summary, detected: counter.count, confirmed: reps,
                        uninterrupted: counter.uninterrupted && !countWasCorrected
                    )?.suggestsManualCount == true {
                        Text(tr("Uncertain motion estimate. Try manual counting next set.", "Usikkert bevegelsesestimat. Prøv manuell telling neste sett."))
                            .font(.caption2).foregroundStyle(WatchTheme.muted)
                    }
                    if headListening {
                        Text(tr("Hold still, then answer", "Hold hodet i ro, svar deretter"))
                            .font(.caption2).foregroundStyle(WatchTheme.muted)
                    } else if headAcknowledged {
                        Label(tr("Count acknowledged", "Antall godkjent"), systemImage: "checkmark")
                            .font(.caption2).foregroundStyle(WatchTheme.accent)
                    }
                    if canContinue && reps < 100 {
                        Button(tr("Continue set", "Fortsett sett")) { continueSet() }
                            .disabled(!sameSet || submissionInProgress)
                    }
                    if calibrationCandidate != nil {
                        Toggle(tr("Learn from this set", "Lær av dette settet"), isOn: $useCalibration)
                            .font(.caption2)
                        Text(tr("Enable only if the suggested count was correct.", "Aktiver kun hvis det foreslåtte antallet var riktig."))
                            .font(.caption2).foregroundStyle(WatchTheme.muted)
                    }
                    if activeCalibration != nil, let key = calibrationKey {
                        Button(tr("Reset exercise calibration", "Nullstill øvelseskalibrering")) {
                            UserDefaults.standard.removeObject(forKey: key)
                            activeCalibration = nil
                            useCalibration = false
                        }.font(.caption2)
                    }
                    Button(tr("Confirm set", "Bekreft sett")) { confirm() }
                        .buttonStyle(.borderedProminent)
                        .athlthPinch(.strength, isEnabled: !editingDetails && reps > 0 && sameSet && gestureReady && !submissionInProgress && scenePhase == .active)
                        .disabled(reps == 0 || !sameSet || submissionInProgress)
                        .accessibilityIdentifier("watch-motion-confirm-set")
                    if submissionFailed {
                        Text(tr("Set not saved. Check workout status and retry.", "Settet ble ikke lagret. Sjekk øktstatus og prøv igjen."))
                            .font(.caption2)
                    }
                } else if autoMode {
                    if counter.unavailable {
                        Text(tr("Sensor unavailable. Review or count manually.", "Sensor utilgjengelig. Kontroller eller tell manuelt."))
                            .font(.caption2)
                    }
                    if original.motionRepProfile(allowExperimental: experimentalProfiles) == .row {
                        Text(tr("Rows need wrist rotation. For one-arm rows, only the Watch arm is measured.",
                                "Roing krever håndleddsrotasjon. Ved enarmsroing måles bare armen med klokken."))
                            .font(.caption2).foregroundStyle(WatchTheme.muted)
                    }
                    Button(tr("Manual count", "Tell manuelt")) {
                        guard sameSet, !reviewing else { return }
                        counter.stop()
                        reps = counter.count
                        detectedBeforeManual = counter.count
                        autoMode = false
                        useCalibration = false
                        workout.cancelMotionSpeech()
                    }.disabled(!sameSet)
                    Button(tr("Review set", "Kontroller sett")) { openReview() }
                        .buttonStyle(.borderedProminent)
                        .athlthPinch(.strength, isEnabled: sameSet)
                        .disabled(!sameSet)
                } else {
                    if counter.unavailable {
                        Text(tr("Sensor unavailable · manual count", "Sensor utilgjengelig · manuell telling"))
                            .font(.caption2).foregroundStyle(WatchTheme.muted)
                    }
                    Button {
                        reps = ATHLTHRepMotionCountPolicy.increment(reps)
                        WKInterfaceDevice.current().play(.click)
                        announceRep(reps)
                        if reps == 100 {
                            manualTargetSuggested = true
                            openReview()
                        } else if ATHLTHRepMotionFlowPolicy.manualTargetReview(
                            count: reps, target: original.draftReps,
                            alreadySuggested: manualTargetSuggested, handsFree: handsFree,
                            autoReview: autoReview) {
                            manualTargetSuggested = true
                            openReview(allowContinue: true)
                        }
                    } label: { Label("+1", systemImage: "plus.circle") }
                        .buttonStyle(.borderedProminent)
                        .athlthPinch(.strength, isEnabled: sameSet && reps < 100)
                        .disabled(!sameSet || reps >= 100)
                        .accessibilityIdentifier("watch-motion-increment")
                    Button(tr("Review set", "Kontroller sett")) { openReview() }
                        .disabled(!sameSet)
                }
                Text(reviewing
                     ? (pinch && pinchStrength
                        ? tr("Correct the count before confirming. Double tap confirms.", "Korriger antallet før du bekrefter. Dobbeltrykk bekrefter.")
                        : tr("Correct the count before confirming.", "Korriger antallet før du bekrefter."))
                     : autoMode
                         ? (pinch && pinchStrength
                            ? tr("Keep this view open. Double tap to review.", "Hold visningen åpen. Dobbeltrykk for kontroll.")
                            : tr("Keep this view open, then review the set.", "Hold visningen åpen, og kontroller settet."))
                         : (pinch && pinchStrength
                            ? tr("Double tap adds one rep.", "Dobbeltrykk gir én rep.")
                            : tr("Tap +1 to add one rep.", "Trykk +1 for én rep.")))
                    .font(.caption2).foregroundStyle(WatchTheme.muted)
                Button(tr("Cancel", "Avbryt"), role: .cancel) {
                    discardDraft = true
                    presentation.draft = nil
                    workout.storeMotionDraft(nil)
                    dismiss()
                }
                }
            }
            .padding(.horizontal, 4)
        }
        .task {
            guard !initialized else { return }
            initialized = true
            guard validContext else { dismiss(); return }
            if let draft = presentation.draft ?? workout.recoveredMotionDraft(), draft.matches(expectedSet), sameSet {
                reps = draft.reps
                detectedBeforeManual = draft.detected
                sensorInterrupted = draft.interrupted
                restored = true
                reviewing = true
                canContinue = true
                armReviewGesture()
                return
            }
            if beginsCounting && scenePhase == .active {
                let profile = automatic ? original.motionRepProfile(allowExperimental: experimentalProfiles) : nil
                if profile != nil || handsFree {
                    await prepareAndStart(profile: profile)
                } else if !sameSet {
                    dismiss()
                }
            } else if !sameSet {
                dismiss()
            } else if reviewing {
                armReviewGesture()
            }
        }
        .task(id: reviewOpenedAt) {
            guard let opened = reviewOpenedAt else { return }
            do { try await Task.sleep(for: .milliseconds(800)) } catch { return }
            guard !Task.isCancelled, reviewing, reviewOpenedAt == opened else { return }
            gestureReady = ATHLTHRepMotionFlowPolicy.gestureCanConfirm(
                reviewOpenedAt: opened, now: ProcessInfo.processInfo.systemUptime)
            if !editingDetails && headAnswers && voiceLevel != .off && scenePhase == .active {
                await runHeadReview(opened: opened)
            }
        }
        .onChange(of: counter.count) { _, count in
            if autoMode {
                announceRep(count)
                if !reviewing && sameSet { checkpointCount() }
            }
            if autoMode && count >= 100 && !reviewing { openReview() }
        }
        .onChange(of: counter.suggestsReview) { _, suggested in
            if suggested && autoReview && autoMode && !reviewing && sameSet && scenePhase == .active {
                openReview(allowContinue: true)
            }
        }
        .onChange(of: reps) { _, _ in
            if !autoMode || reviewing { checkpointCount() }
            if reviewing {
                useCalibration = false
                headAcknowledged = false
                workout.cancelMotionHeadQuestion()
            }
        }
        .onChange(of: headAnswers) { _, enabled in
            if !enabled { workout.cancelMotionHeadQuestion() }
        }
        .onChange(of: voice) { _, _ in
            workout.cancelMotionHeadQuestion()
            workout.cancelMotionSpeech()
            if voiceLevel == .off { reviewCuePending = false }
        }
        .onChange(of: validContext) { _, valid in
            if !valid {
                preserveDraft()
                cancelPreparation()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                workout.cancelMotionHeadQuestion()
                if preparing && !(backgroundCounting && autoMode) { cancelPreparation() }
                else if !preparing && !reviewing && autoMode && (!backgroundCounting || !sameSet) {
                    openReview(allowContinue: true)
                }
            } else if autoMode && autoReview && !reviewing && sameSet && counter.suggestsReview {
                openReview(allowContinue: true)
            } else if reviewing && reviewCuePending && sameSet {
                reviewCuePending = false
                if headAnswers && voiceLevel != .off && !headListening { armReviewGesture() }
                else if voiceLevel != .off { workout.speakMotionReview(reps) }
            }
        }
        .onChange(of: counter.unavailable) { _, unavailable in
            if unavailable && autoMode { sensorInterrupted = true }
            if unavailable && autoMode && !preparing && !reviewing && sameSet {
                openReview(allowContinue: true)
            }
        }
        .onChange(of: backgroundCounting) { _, value in
            if !value && scenePhase != .active && autoMode && !reviewing && !preparing { openReview(allowContinue: true) }
        }
        .onChange(of: headphoneContext) { _, value in
            if !value && autoMode && !reviewing && !preparing { openReview() }
        }
        .onChange(of: experimentalProfiles) { _, value in
            if !value && original.motionRepProfile == nil {
                if preparing { cancelPreparation() }
                else if autoMode && !reviewing { openReview() }
            }
        }
        .onChange(of: handsFree) { _, value in
            if !value && preparing && !autoMode { cancelPreparation() }
        }
        .onChange(of: automatic) { _, value in
            if !value && preparing && autoMode { cancelPreparation() }
            else if !value && autoMode && !reviewing { openReview() }
        }
        .onDisappear {
            preserveDraft()
            preparationCancelled = true
            counter.stop()
            workout.cancelMotionHeadQuestion()
            workout.cancelMotionSpeech()
        }
    }

    private func preserveDraft() {
        guard initialized, !preparing, !discardDraft, enabled,
              let expectedSet, workout.strengthSession?.motionRepSetKey == expectedSet,
              workout.state == .running || workout.state == .paused else { return }
        counter.stop()
        checkpointCount()
    }

    private func checkpointCount() {
        guard initialized, !preparing, !discardDraft, enabled, !submissionInProgress,
              let expectedSet, workout.strengthSession?.motionRepSetKey == expectedSet,
              workout.state == .running || workout.state == .paused else { return }
        presentation.draft = ATHLTHMotionDraft(key: expectedSet, reps: displayedReps,
            detected: autoMode ? counter.count : detectedBeforeManual,
            interrupted: sensorInterrupted || counter.unavailable)
        workout.storeMotionDraft(presentation.draft)
    }

    private func cancelPreparation() {
        preparationCancelled = true
        counter.stop()
        workout.cancelMotionSpeech()
        dismiss()
    }

    @MainActor private func prepareAndStart(profile: ATHLTHRepMotionProfile?) async {
        preparing = true
        autoMode = profile != nil
        let duration = ATHLTHRepMotionPreparation.duration(preparation)
        let deadline = ProcessInfo.processInfo.systemUptime + Double(duration)
        preparationRemaining = duration
        var lastSpoken: Int? = nil
        if let profile {
            calibrationKey = workout.motionCalibrationKey(for: original, profile: profile)
        }
        if let key = calibrationKey, let data = UserDefaults.standard.data(forKey: key) {
            activeCalibration = try? JSONDecoder().decode(ATHLTHRepMotionCalibration.self, from: data)
        }
        // Nothing starts, and no motion updates are requested, during preparation.
        while true {
            guard !Task.isCancelled, !preparationCancelled, validContext,
                  scenePhase == .active || (backgroundCounting && autoMode),
                  profile != nil ? (automatic && workout.strengthSession?.motionRepProfile(allowExperimental: experimentalProfiles) == profile) : handsFree else {
                cancelPreparation(); return
            }
            let remaining = ATHLTHRepMotionPreparation.remaining(
                deadline: deadline, now: ProcessInfo.processInfo.systemUptime)
            if remaining == 0 { break }
            if preparationRemaining != remaining { preparationRemaining = remaining }
            if voiceLevel.announcesCountdown(remaining), lastSpoken != remaining {
                lastSpoken = remaining
                workout.speakMotionCountdown(remaining, identity: countdownIdentity,
                    deadline: Date().addingTimeInterval(0.85))
            }
            do { try await Task.sleep(for: .milliseconds(50)) }
            catch { cancelPreparation(); return }
        }
        workout.cancelMotionSpeech()
        if expectedSet == nil {
            workout.startStrengthSet()
            guard let key = workout.strengthSession?.motionRepSetKey else {
                cancelPreparation(); return
            }
            expectedSet = key
        }
        guard sameSet, !Task.isCancelled, !preparationCancelled,
              scenePhase == .active || (backgroundCounting && autoMode) else {
            cancelPreparation(); return
        }
        if let profile {
            counter.start(profile: profile, calibration: activeCalibration, headphones: headphoneContext)
            if counter.unavailable {
                sensorInterrupted = true
                detectedBeforeManual = 0
                autoMode = false
                reps = 0
            }
        }
        preparing = false
        preparationRemaining = 0
        if !counter.unavailable { WKInterfaceDevice.current().play(.start) }
    }

    private func armReviewGesture() {
        gestureReady = false
        headAcknowledged = false
        reviewOpenedAt = ProcessInfo.processInfo.systemUptime
    }

    private func continueSet() {
        guard sameSet, scenePhase == .active, !submissionInProgress, canContinue, reps < 100 else { return }
        workout.cancelMotionHeadQuestion()
        workout.cancelMotionSpeech()
        reviewing = false
        editingDetails = false
        gestureReady = false
        reviewOpenedAt = nil
        reviewCuePending = false
        headAcknowledged = false
        canContinue = false
        useCalibration = false
        if restored && !autoMode && automatic && !countWasCorrected && !sensorInterrupted,
           detectedBeforeManual == reps,
           let profile = original.motionRepProfile(allowExperimental: experimentalProfiles) {
            autoMode = true
            counter.start(profile: profile, calibration: activeCalibration, headphones: headphoneContext, restoredCount: reps)
            if counter.unavailable { autoMode = false; sensorInterrupted = true }
        } else if autoMode && automatic && !countWasCorrected && !counter.unavailable {
            counter.resume(headphones: headphoneContext)
        } else {
            if autoMode { detectedBeforeManual = counter.count }
            autoMode = false
            counter.stop()
        }
    }

    @MainActor private func runHeadReview(opened: TimeInterval) async {
        let count = reps
        guard let owner = workout.motionHeadOwnerID,
              let route = WatchHeadGestureSampler.routeUID,
              let calibration = WatchHeadGestureSampler.calibration(owner: owner, route: route),
              let prompt = workout.speakMotionHeadQuestion(count, mayResume: canContinue && count < 100) else {
            if sameSet && reviewing { workout.speakMotionReview(count) }
            return
        }
        defer { workout.cancelMotionHeadQuestion(prompt); headListening = false }
        func valid() -> Bool {
            !Task.isCancelled && headAnswers && voiceLevel != .off && sameSet &&
                reviewing && !submissionInProgress && reviewOpenedAt == opened &&
                reps == count && scenePhase == .active && workout.motionHeadOwnerID == owner &&
                WatchHeadGestureSampler.routeUID == route
        }
        let deadline = ProcessInfo.processInfo.systemUptime + 12
        while valid() && ProcessInfo.processInfo.systemUptime < deadline {
            if workout.motionHeadQuestionFinished(prompt) { break }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
        guard valid(), workout.motionHeadQuestionFinished(prompt) else { return }
        headListening = true
        let result = await WatchHeadGestureSampler.listen(window: calibration.responseWindow()) {
            valid() && workout.motionHeadQuestionFinished(prompt)
        }
        guard let result, valid() else { return }
        switch ATHLTHHeadReviewPolicy.action(answer: result.answer, sameSet: sameSet,
                sameCount: reps == count, promptFinished: workout.motionHeadQuestionFinished(prompt),
                calibrated: true, mayResume: canContinue && count < 100) {
        case .acknowledge:
            headAcknowledged = true
            WKInterfaceDevice.current().play(.success)
        case .resume: continueSet()
        case .ignore: break
        }
    }

    private func openReview(allowContinue: Bool = false) {
        guard !reviewing, !preparing else { return }
        canContinue = allowContinue || handsFree
        counter.stop()
        if autoMode { reps = counter.count }
        reviewing = true
        armReviewGesture()
        workout.cancelMotionSpeech()
        WKInterfaceDevice.current().play(.notification)
        if voiceLevel != .off && sameSet {
            if scenePhase == .active && headAnswers { return }
            if scenePhase == .active { workout.speakMotionReview(reps) }
            else { reviewCuePending = true }
        }
    }

    private func confirm() {
        guard reps > 0, sameSet, scenePhase == .active, reviewing, !submissionInProgress,
              let expected = expectedSet else { return }
        submissionInProgress = true
        submissionFailed = false
        let candidate = useCalibration ? calibrationCandidate : nil
        workout.cancelMotionHeadQuestion()
        workout.cancelMotionSpeech()
        let evidence: ATHLTHRepMotionEvidence?
        if sensorInterrupted || counter.unavailable || restored || detectedBeforeManual != nil {
            let detected = autoMode ? counter.count : detectedBeforeManual
            evidence = detected.map {
                ATHLTHRepMotionEvidence(detectedReps: $0, confirmedReps: reps, cycles: nil,
                    sensorInterrupted: sensorInterrupted || counter.unavailable)
            }
        } else if autoMode {
            evidence = ATHLTHRepMotionEvidence.make(summary: counter.summary, detected: counter.count,
                confirmed: reps, uninterrupted: counter.uninterrupted && !countWasCorrected,
                captureWrist: Int(WKInterfaceDevice.current().wristLocation.rawValue))
        } else {
            evidence = nil
        }
        let accepted = workout.completeMotionStrengthSet(reps: reps, expected: expected, evidence: evidence)
        if accepted {
            discardDraft = true
            presentation.draft = nil
            workout.storeMotionDraft(nil)
            if let candidate, let key = calibrationKey,
               let data = try? JSONEncoder().encode(activeCalibration?.incorporating(candidate, profile: original.motionRepProfile(allowExperimental: experimentalProfiles) ?? .generic) ?? candidate) {
                UserDefaults.standard.set(data, forKey: key)
            }
            dismiss()
        }
        else { submissionFailed = true; submissionInProgress = false }
    }
}


@MainActor
enum WatchHeadGestureSampler {
    static var routeUID: String? {
        AVAudioSession.sharedInstance().currentRoute.outputs.first {
            $0.portType == .bluetoothA2DP || $0.portType == .bluetoothHFP || $0.portType == .bluetoothLE
        }?.uid
    }

    /// A setup made on this Watch comes first, then the one from the phone.
    static func calibration(owner: UUID, route: String) -> ATHLTHMotionCalibration? {
        if let data = UserDefaults.standard.data(forKey: WatchMotionPreferences.headCalibrationKey),
           let value = try? JSONDecoder().decode(ATHLTHMotionCalibration.self, from: data),
           value.owner == owner.uuidString, value.routeUID == route, value.ready { return value }
        return phoneCalibration(owner: owner)
    }

    /// ATHLTH Motion follows the phone until the athlete chooses on the Watch.
    static func isOn(owner: UUID?) -> Bool {
        if let choice = UserDefaults.standard.object(forKey: WatchMotionPreferences.headAnswersKey) as? Bool {
            return choice
        }
        return owner != nil && everyWorkoutQuestions(owner: owner) != nil
    }

    /// Nil when ATHLTH Motion is off on the phone.
    static func everyWorkoutQuestions(owner: UUID?) -> [ATHLTHCoachQuestion]? {
        guard let owner, let dashboard = WatchRouteStore.shared.homeDashboard,
              dashboard.ownerID == owner else { return nil }
        return dashboard.motionQuestions
    }

    /// Answers given while running or walking.
    static func listenWhileMoving(window: ATHLTHMovingHeadWindow,
                                  valid: @MainActor () -> Bool) async -> ATHLTHMotionAnswer? {
        let motion = CMHeadphoneMotionManager()
        guard valid(), motion.isDeviceMotionAvailable,
              CMHeadphoneMotionManager.authorizationStatus() != .denied,
              CMHeadphoneMotionManager.authorizationStatus() != .restricted else { return nil }
        motion.startDeviceMotionUpdates()
        defer { motion.stopDeviceMotionUpdates() }
        var detector = window
        var previous: Double?
        let deadline = ProcessInfo.processInfo.systemUptime + 8
        while !Task.isCancelled && valid() && ProcessInfo.processInfo.systemUptime < deadline {
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return nil }
            guard valid(), let reading = motion.deviceMotion, previous != reading.timestamp else { continue }
            previous = reading.timestamp
            if let answer = detector.ingest(timestamp: reading.timestamp, pitch: reading.attitude.pitch,
                                            yaw: reading.attitude.yaw) { return answer }
        }
        return nil
    }

    static func phoneCalibration(owner: UUID) -> ATHLTHMotionCalibration? {
        guard let dashboard = WatchRouteStore.shared.homeDashboard, dashboard.ownerID == owner,
              let value = dashboard.headCalibration,
              value.owner == owner.uuidString, value.ready else { return nil }
        return value
    }

    static func listen(window: ATHLTHMotionResponseWindow,
                       valid: @MainActor () -> Bool) async -> ATHLTHMotionGesture? {
        guard valid() else { return nil }
        let motion = CMHeadphoneMotionManager()
        guard motion.isDeviceMotionAvailable,
              CMHeadphoneMotionManager.authorizationStatus() != .denied,
              CMHeadphoneMotionManager.authorizationStatus() != .restricted else { return nil }
        motion.startDeviceMotionUpdates()
        defer { motion.stopDeviceMotionUpdates() }
        var detector = window
        var previousTimestamp: Double?
        let deadline = ProcessInfo.processInfo.systemUptime + 6
        while !Task.isCancelled && valid() && ProcessInfo.processInfo.systemUptime < deadline {
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return nil }
            guard valid(), let sample = motion.deviceMotion else { continue }
            guard previousTimestamp != sample.timestamp else { continue }
            previousTimestamp = sample.timestamp
            let a = sample.userAcceleration
            if let answer = detector.ingestFromRest(timestamp: sample.timestamp, pitch: sample.attitude.pitch,
                yaw: sample.attitude.yaw, acceleration: (a.x*a.x + a.y*a.y + a.z*a.z).squareRoot()) {
                return valid() ? answer : nil
            }
            if detector.rejected { return nil }
        }
        return nil
    }
}

private struct WatchHeadCalibrationView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var request: ATHLTHMotionAnswer?
    @State private var status = ""
    @State private var saved: ATHLTHMotionCalibration?
    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }

    private var usesPhoneSetup: Bool {
        WatchRouteStore.shared.companionAccountID
            .flatMap { WatchHeadGestureSampler.phoneCalibration(owner: $0) } != nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if usesPhoneSetup {
                    Label(tr("Set up on iPhone", "Satt opp på iPhone"), systemImage: "checkmark.circle")
                        .foregroundStyle(WatchNightTheme.accent)
                }
                Text(usesPhoneSetup
                    ? tr("You are ready. Calibrate here only if answers are missed.",
                         "Du er klar. Kalibrer her bare hvis svarene ikke blir fanget opp.")
                    : tr("Easiest on iPhone: Settings → AirPods → ATHLTH Motion. Or calibrate here: hold still for one second, then nod or shake.",
                         "Enklest på iPhone: Innstillinger → AirPods → ATHLTH Motion. Eller kalibrer her: Hold hodet i ro i ett sekund, og nikk eller rist."))
                    .font(.caption2)
                Button(tr("Calibrate nod", "Kalibrer nikk")) { request = .yes }.disabled(request != nil)
                Button(tr("Calibrate shake", "Kalibrer hoderisting")) { request = .no }.disabled(request != nil)
                if saved?.ready == true {
                    Label(tr("Ready", "Klar"), systemImage: "checkmark.circle").foregroundStyle(WatchNightTheme.accent)
                }
                if !status.isEmpty { Text(status).font(.caption2) }
                Button(tr("Reset", "Nullstill"), role: .destructive) {
                    UserDefaults.standard.removeObject(forKey: WatchMotionPreferences.headCalibrationKey)
                    saved = nil
                }.disabled(request != nil)
            }.padding(4)
        }
        .navigationTitle(tr("Head gestures", "Hodebevegelser"))
        .task(id: request) {
            guard let expected = request else { return }
            defer { request = nil }
            guard scenePhase == .active, WatchWorkoutManager.shared.state == .idle,
                  let owner = WatchRouteStore.shared.companionAccountID,
                  let route = WatchHeadGestureSampler.routeUID else {
                status = tr("Connect AirPods outside an active workout.", "Koble til AirPods utenfor en aktiv økt.")
                return
            }
            status = tr("Hold still, then gesture", "Hold hodet i ro, gjør deretter gesten")
            let result = await WatchHeadGestureSampler.listen(
                window: ATHLTHMotionResponseWindow(pitchThreshold: 0.25, yawThreshold: 0.25)) {
                    scenePhase == .active && WatchWorkoutManager.shared.state == .idle &&
                    WatchRouteStore.shared.companionAccountID == owner && WatchHeadGestureSampler.routeUID == route
                }
            guard let result, result.answer == expected, (0.25...1.3).contains(result.peak),
                  !Task.isCancelled, scenePhase == .active,
                  WatchRouteStore.shared.companionAccountID == owner, WatchHeadGestureSampler.routeUID == route else {
                status = tr("No reliable response. Try again.", "Ingen sikker respons. Prøv igjen.")
                return
            }
            let stored = UserDefaults.standard.data(forKey: WatchMotionPreferences.headCalibrationKey)
                .flatMap { try? JSONDecoder().decode(ATHLTHMotionCalibration.self, from: $0) }
            var value = stored.flatMap { $0.owner == owner.uuidString && $0.routeUID == route ? $0 : nil }
                ?? ATHLTHMotionCalibration(owner: owner.uuidString, routeUID: route)
            if expected == .yes { value.nodPeak = result.peak } else { value.shakePeak = result.peak }
            if let data = try? JSONEncoder().encode(value) {
                UserDefaults.standard.set(data, forKey: WatchMotionPreferences.headCalibrationKey)
                saved = value
                status = tr("Gesture saved", "Gest lagret")
            }
        }
    }
}
