import SwiftUI
import CoreMotion
import WatchKit

/// Samples only during an explicit, visible count session. No raw motion
/// samples are retained or sent over the network.
@MainActor
private final class WatchRepCounter: ObservableObject {
    @Published private(set) var count = 0
    @Published private(set) var measuring = false
    @Published private(set) var unavailable = false
    private let motion = CMMotionManager()
    private var detector = ATHLTHRepMotionDetector()
    private var generation = UUID()

    func start() {
        stop()
        count = 0
        detector.reset()
        unavailable = !motion.isDeviceMotionAvailable
        guard !unavailable else { return }
        let id = UUID()
        generation = id
        measuring = true
        motion.deviceMotionUpdateInterval = 0.05
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, error in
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
            let time = data.timestamp
            let x = data.rotationRate.x, y = data.rotationRate.y, z = data.rotationRate.z
            Task { @MainActor [weak self] in
                guard let self, self.measuring, self.generation == id else { return }
                let next = self.detector.ingest(timestamp: time, x: x, y: y, z: z)
                if next != self.count { self.count = next }
                if next >= 100 { self.stop() }
            }
        }
    }

    func stop() {
        generation = UUID()
        motion.stopDeviceMotionUpdates()
        measuring = false
    }
}

/// Watch-specific opt-in. The AirPods pilot has a separate switch on iPhone.
enum WatchMotionPreferences {
    static let enabledKey = "athlth.watch.motion.enabled.v1"
    static let automaticKey = "athlth.watch.motion.automatic.v1"
}

struct WatchMotionSettingsView: View {
    @AppStorage(WatchMotionPreferences.enabledKey) private var enabled = false
    @AppStorage(WatchMotionPreferences.automaticKey) private var automatic = false

    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("ATHLTH Motion", isOn: $enabled)
                Toggle(tr("Automatic reps", "Automatisk repetisjonstelling"), isOn: $automatic)
                    .disabled(!enabled)
                Text(automatic
                     ? tr("The wrist sensor estimates reps during an explicitly opened count. Double tap stops counting for review.", "Håndleddssensoren anslår reps når telling åpnes. Dobbeltrykk stopper tellingen for kontroll.")
                     : tr("In the count screen, double tap adds one rep. Review the count before saving the set.", "I tellevisningen gir dobbeltrykk én rep. Kontroller antallet før du lagrer settet."))
                    .font(.caption2).foregroundStyle(WatchTheme.muted)
                Text(tr("Experimental · Watch only. Counts are never saved automatically.", "Eksperimentelt · kun Watch. Antall lagres aldri automatisk."))
                    .font(.caption2).foregroundStyle(WatchTheme.muted)
            }
            .padding(.horizontal, 6)
        }
        .navigationTitle("Motion")
    }
}

/// Both Watch strength layouts use this explicit count entry.
struct WatchRepCounterButton: View {
    @EnvironmentObject private var workout: WatchWorkoutManager
    @AppStorage(WatchMotionPreferences.enabledKey) private var enabled = false
    let snapshot: WatchStrengthSessionSnapshot
    @State private var showing = false

    var body: some View {
        if enabled, snapshot.motionRepSetKey != nil {
            Button { showing = true } label: {
                Label(ATHLTHLocalization.choose(english: "Count reps", norwegian: "Tell reps"), systemImage: "waveform.path")
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .disabled(workout.state != .running || workout.strengthActionPending)
            .sheet(isPresented: $showing) {
                WatchMotionSetSheet(original: snapshot, beginsCounting: true)
                    .environmentObject(workout)
            }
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
    @State private var showing = false

    private var usesReview: Bool { enabled && snapshot.motionRepSetSupported }

    var body: some View {
        Button {
            if usesReview {
                guard workout.state == .running, snapshot.motionRepSetKey != nil else { return }
                showing = true
            } else {
                workout.completeStrengthSet()
            }
        } label: { label }
        .handGestureShortcut(.primaryAction, isEnabled:
            snapshot.setEffortStartedAt != nil && !snapshot.isResting &&
            !snapshot.currentExerciseComplete && !workout.strengthActionPending)
        .disabled(workout.strengthActionPending ||
                  (usesReview && (snapshot.motionRepSetKey == nil || workout.state != .running)))
        .sheet(isPresented: $showing) {
            WatchMotionSetSheet(original: snapshot, beginsCounting: false)
                .environmentObject(workout)
        }
    }
}

private struct WatchMotionSetSheet: View {
    @EnvironmentObject private var workout: WatchWorkoutManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(WatchMotionPreferences.enabledKey) private var enabled = false
    @AppStorage(WatchMotionPreferences.automaticKey) private var automatic = false
    @StateObject private var counter = WatchRepCounter()
    let original: WatchStrengthSessionSnapshot
    let beginsCounting: Bool
    @State private var reviewing: Bool
    @State private var reps: Int
    @State private var autoMode = false
    @State private var initialized = false
    @State private var submissionInProgress = false
    @State private var submissionFailed = false

    init(original: WatchStrengthSessionSnapshot, beginsCounting: Bool) {
        self.original = original
        self.beginsCounting = beginsCounting
        _reviewing = State(initialValue: !beginsCounting)
        _reps = State(initialValue: beginsCounting ? 0 : min(100, max(0, original.draftReps)))
    }

    private func tr(_ en: String, _ no: String) -> String { ATHLTHLocalization.choose(english: en, norwegian: no) }

    private var sameSet: Bool {
        guard enabled, workout.state == .running, !workout.strengthActionPending,
              let expected = original.motionRepSetKey else { return false }
        return workout.strengthSession?.motionRepSetKey == expected
    }

    private var displayedReps: Int { autoMode && !reviewing ? counter.count : reps }

    var body: some View {
        ScrollView {
            VStack(spacing: 7) {
                Text(original.exerciseName ?? tr("Strength", "Styrke"))
                    .font(.caption.weight(.semibold)).lineLimit(2)
                Text(reviewing ? tr("Review reps", "Kontroller reps") :
                     autoMode ? tr("Estimated reps · beta", "Estimerte reps · beta") : tr("Count reps", "Tell reps"))
                    .font(.caption2).foregroundStyle(WatchTheme.muted)
                Text(String(displayedReps))
                    .font(.system(size: 42, weight: .semibold, design: .rounded)).monospacedDigit()
                    .accessibilityIdentifier("watch-motion-reps")
                if reviewing {
                    HStack {
                        Button { reps = ATHLTHRepMotionCountPolicy.decrement(reps) } label: { Image(systemName: "minus") }
                            .disabled(reps == 0)
                            .accessibilityLabel(tr("Remove rep", "Trekk fra rep"))
                        Button { reps = ATHLTHRepMotionCountPolicy.increment(reps) } label: { Image(systemName: "plus") }
                            .disabled(reps == 100)
                            .accessibilityLabel(tr("Add rep", "Legg til rep"))
                    }
                    if let current = workout.strengthSession {
                        Text(String(format: "%.1f kg", current.draftWeightKilograms))
                            .font(.caption2).foregroundStyle(WatchTheme.muted)
                    }
                    Button(tr("Confirm set", "Bekreft sett")) { confirm() }
                        .buttonStyle(.borderedProminent)
                        .handGestureShortcut(.primaryAction, isEnabled: sameSet && !submissionInProgress)
                        .disabled(!sameSet || submissionInProgress)
                        .accessibilityIdentifier("watch-motion-confirm-set")
                    if submissionFailed {
                        Text(tr("Set not saved. Check workout status and retry.", "Settet ble ikke lagret. Sjekk øktstatus og prøv igjen."))
                            .font(.caption2)
                    }
                } else if autoMode {
                    if counter.unavailable {
                        Text(tr("Sensor unavailable. Review or count manually.", "Sensor utilgjengelig. Kontroller eller tell manuelt."))
                            .font(.caption2)
                        Button(tr("Manual count", "Tell manuelt")) {
                            counter.stop()
                            reps = counter.count
                            autoMode = false
                        }
                    }
                    Button(tr("Review set", "Kontroller sett")) { openReview() }
                        .buttonStyle(.borderedProminent)
                        .handGestureShortcut(.primaryAction, isEnabled: sameSet)
                        .disabled(!sameSet)
                } else {
                    Button {
                        reps = ATHLTHRepMotionCountPolicy.increment(reps)
                        WKInterfaceDevice.current().play(.click)
                    } label: { Label("+1", systemImage: "plus.circle") }
                        .buttonStyle(.borderedProminent)
                        .handGestureShortcut(.primaryAction, isEnabled: sameSet && reps < 100)
                        .disabled(!sameSet || reps >= 100)
                        .accessibilityIdentifier("watch-motion-increment")
                    Button(tr("Review set", "Kontroller sett")) { openReview() }
                        .disabled(!sameSet)
                }
                Text(reviewing
                     ? tr("Correct the count before confirming. Double tap confirms.", "Korriger antallet før du bekrefter. Dobbeltrykk bekrefter.")
                     : autoMode
                         ? tr("Keep this view open. Double tap to review.", "Hold visningen åpen. Dobbeltrykk for kontroll.")
                         : tr("Double tap adds one rep.", "Dobbeltrykk gir én rep."))
                    .font(.caption2).foregroundStyle(WatchTheme.muted)
                Button(tr("Cancel", "Avbryt"), role: .cancel) { dismiss() }
            }
            .padding(.horizontal, 4)
        }
        .onAppear {
            guard !initialized else { return }
            initialized = true
            guard sameSet else { dismiss(); return }
            if beginsCounting && automatic && scenePhase == .active {
                autoMode = true
                counter.start()
            }
        }
        .onChange(of: sameSet) { _, valid in if !valid { counter.stop(); dismiss() } }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active && !reviewing { openReview() }
        }
        .onDisappear { counter.stop() }
    }

    private func openReview() {
        if autoMode { reps = counter.count }
        counter.stop()
        reviewing = true
    }

    private func confirm() {
        guard sameSet, scenePhase == .active, reviewing, !submissionInProgress,
              let expected = original.motionRepSetKey else { return }
        submissionInProgress = true
        submissionFailed = false
        let accepted = workout.completeMotionStrengthSet(reps: reps, expected: expected)
        if accepted { dismiss() }
        else { submissionFailed = true; submissionInProgress = false }
    }
}
