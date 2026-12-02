import SwiftUI

/// Scene deactivation is never a user-initiated Back, Done or Discard.
/// UIKit/SwiftUI can write a false/nil presentation binding while the host
/// suspends. Keep the user's selection until they explicitly dismiss it in
/// foreground; the parent remains the sole presentation owner.
enum ATHLTHScenePresentationContinuityPolicy {
    static func acceptsDismissal(sceneIsActive: Bool) -> Bool {
        sceneIsActive
    }
}

extension Binding where Value == Bool {
    func keepingPresentedWhenInactive(
        _ phase: ScenePhase
    ) -> Binding<Bool> {
        Binding(
            get: { wrappedValue },
            set: { next in
                if !next &&
                   !ATHLTHScenePresentationContinuityPolicy.acceptsDismissal(
                       sceneIsActive: phase == .active
                   ) {
                    return
                }
                wrappedValue = next
            }
        )
    }
}

extension Binding {
    func keepingPresentedItemWhenInactive<Wrapped>(
        _ phase: ScenePhase
    ) -> Binding<Wrapped?> where Value == Wrapped? {
        Binding(
            get: { wrappedValue },
            set: { next in
                if next == nil &&
                   !ATHLTHScenePresentationContinuityPolicy.acceptsDismissal(
                       sceneIsActive: phase == .active
                   ) {
                    return
                }
                wrappedValue = next
            }
        )
    }
}


// MARK: - Foreground, low-light workout display (not native system AOD)
import UIKit
import UIKit.UIGestureRecognizerSubclass

enum ATHLTHWorkoutDimPolicy {
    static func shouldDim(enabled: Bool, awake: Bool, active: Bool,
                          unobstructed: Bool, idleSeconds: Double, delay: Int) -> Bool {
        enabled && awake && active && unobstructed &&
            idleSeconds.isFinite && idleSeconds >= Double(max(5, delay))
    }
    static func targetBrightness(original: CGFloat, percent: Int) -> CGFloat {
        min(original, CGFloat(min(50, max(5, percent))) / 100)
    }
}

/// Observes physical touches without consuming the workout's own gestures.
private final class ATHLTHWorkoutTouchObserver: UIGestureRecognizer {
    var touched: (() -> Void)?
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { touched?() }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { touched?() }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        touched?()
        state = .failed
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        touched?()
        state = .failed
    }
}

@MainActor
private final class ATHLTHWorkoutDimController: ObservableObject {
    @Published private(set) var dimmed = false
    weak var probe: UIView?
    private weak var screen: UIScreen?
    private var originalBrightness: CGFloat?
    private var appliedBrightness: CGFloat?
    private var lastTouch = ProcessInfo.processInfo.systemUptime

    func touch() {
        lastTouch = ProcessInfo.processInfo.systemUptime
    }

    private var unobstructed: Bool {
        guard let probe, let window = probe.window,
              window.isKeyWindow, window.windowScene?.activationState == .foregroundActive,
              var top = window.rootViewController else { return false }
        while let presented = top.presentedViewController { top = presented }
        return probe.isDescendant(of: top.view)
    }

    func tick(enabled: Bool, awake: Bool, active: Bool, delay: Int, brightness: Int) {
        guard enabled, awake, active, unobstructed else {
            wake()
            return
        }
        guard !dimmed, ATHLTHWorkoutDimPolicy.shouldDim(
            enabled: enabled, awake: awake, active: active, unobstructed: true,
            idleSeconds: ProcessInfo.processInfo.systemUptime - lastTouch, delay: delay
        ), let display = probe?.window?.windowScene?.screen else { return }
        let original = display.brightness
        let target = ATHLTHWorkoutDimPolicy.targetBrightness(original: original, percent: brightness)
        screen = display
        originalBrightness = original
        appliedBrightness = target
        display.brightness = target
        dimmed = true
    }

    func wake() {
        if let screen, let originalBrightness, let appliedBrightness,
           abs(screen.brightness - appliedBrightness) < 0.015 {
            screen.brightness = originalBrightness
        }
        // Do not overwrite a brightness change made by the athlete/system.
        screen = nil
        originalBrightness = nil
        appliedBrightness = nil
        if dimmed { dimmed = false }
        touch()
    }
}

private struct ATHLTHWorkoutDimProbe: UIViewRepresentable {
    let controller: ATHLTHWorkoutDimController
    final class Probe: UIView {
        weak var controller: ATHLTHWorkoutDimController?
        private weak var observedWindow: UIWindow?
        private var observer: ATHLTHWorkoutTouchObserver?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let observer { observedWindow?.removeGestureRecognizer(observer) }
            observer = nil
            observedWindow = nil
            guard let window else {
                controller?.wake()
                return
            }
            controller?.probe = self
            let observer = ATHLTHWorkoutTouchObserver(target: nil, action: nil)
            observer.cancelsTouchesInView = false
            observer.delaysTouchesBegan = false
            observer.delaysTouchesEnded = false
            observer.touched = { [weak self] in self?.controller?.touch() }
            window.addGestureRecognizer(observer)
            self.observer = observer
            observedWindow = window
        }
    }
    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.controller = controller
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ uiView: Probe, context: Context) {}
}

struct ATHLTHWorkoutLowLightMetrics {
    var title: String
    var primaryLabel: String
    var primaryValue: String
    var secondary: String? = nil
    var leftLabel: String
    var leftValue: String
    var rightLabel: String
    var rightValue: String
    var footer: String? = nil

    static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "—" }
        let value = Int(max(0, min(seconds, 1_000_000)))
        return value >= 3600
            ? String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60)
            : String(format: "%02d:%02d", value / 60, value % 60)
    }
    static func pace(_ seconds: Double?, unit: String = "/km") -> String {
        guard let seconds, seconds.isFinite, seconds > 0, seconds < 3600 else { return "—" }
        return duration(seconds) + " " + unit
    }
    static func pulse(_ bpm: Double?) -> String {
        guard let bpm, bpm.isFinite, (30...240).contains(bpm) else { return "—" }
        return "\(Int(bpm.rounded())) bpm"
    }
    static func pulseLine(_ bpm: Double?, maximum: Double?) -> String {
        let result = tr("Heart rate", "Puls") + " · " + pulse(bpm)
        guard let bpm, let maximum, let zone = ATHLTHHeartRateZones.measuredZone(
            heartRateBPM: bpm, maximumBPM: maximum
        ) else { return result }
        return result + " · " + tr("Zone", "Sone") + " \(zone)"
    }
    static func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }
}

private struct ATHLTHWorkoutLowLightFace: View {
    let metrics: ATHLTHWorkoutLowLightMetrics
    let wake: () -> Void
    var body: some View {
        Button(action: wake) {
            VStack(spacing: 24) {
                Text(metrics.title.uppercased())
                    .font(.caption.weight(.medium))
                    .tracking(2)
                    .foregroundStyle(.gray)
                Spacer(minLength: 8)
                VStack(spacing: 8) {
                    Text(metrics.primaryLabel.uppercased())
                        .font(.caption.weight(.medium)).tracking(1.3).foregroundStyle(.gray)
                    Text(metrics.primaryValue)
                        .font(.system(size: 66, weight: .medium, design: .rounded))
                        .monospacedDigit().lineLimit(2).minimumScaleFactor(0.35)
                    if let secondary = metrics.secondary {
                        Text(secondary).font(.subheadline).foregroundStyle(.gray)
                    }
                }
                HStack(spacing: 16) {
                    metric(metrics.leftLabel, metrics.leftValue)
                    metric(metrics.rightLabel, metrics.rightValue)
                }
                if let footer = metrics.footer {
                    Text(footer).font(.title3.weight(.medium))
                        .monospacedDigit().lineLimit(2).minimumScaleFactor(0.65)
                }
                Spacer(minLength: 8)
                Text(ATHLTHWorkoutLowLightMetrics.tr("Tap to return", "Trykk for full visning"))
                    .font(.caption).foregroundStyle(.gray)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .foregroundStyle(Color.white)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Color.black.ignoresSafeArea())
        .accessibilityLabel(ATHLTHWorkoutLowLightMetrics.tr("Low-light workout display. Return to workout", "Strømsparende treningsvisning. Tilbake til økten"))
        .accessibilityIdentifier("athlth-workout-low-light-face")
    }
    private func metric(_ label: String, _ value: String) -> some View {
        VStack(spacing: 6) {
            Text(label.uppercased()).font(.caption).foregroundStyle(.gray)
            Text(value).font(.system(size: 32, weight: .medium, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.45)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct ATHLTHWorkoutLowLightModifier: ViewModifier {
    @EnvironmentObject private var settings: AppSettingsStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var controller = ATHLTHWorkoutDimController()
    let active: Bool
    let obstructed: Bool
    let interval: TimeInterval
    let metrics: (Date) -> ATHLTHWorkoutLowLightMetrics
    private var armed: Bool {
        UIDevice.current.userInterfaceIdiom == .phone &&
        settings.dimWorkoutScreen && settings.keepWorkoutScreenAwake &&
        active && !obstructed && scenePhase == .active
    }
    func body(content: Content) -> some View {
        content
            .accessibilityHidden(controller.dimmed)
            .background {
                if armed {
                    ATHLTHWorkoutDimProbe(controller: controller)
                        .frame(width: 0, height: 0)
                }
            }
            .overlay {
                if controller.dimmed && armed {
                    TimelineView(.periodic(from: .now, by: interval)) { tick in
                        ATHLTHWorkoutLowLightFace(metrics: metrics(tick.date), wake: controller.wake)
                    }
                }
            }
            .task(id: armed) {
                controller.wake()
                guard armed else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    guard !Task.isCancelled else { return }
                    controller.tick(enabled: settings.dimWorkoutScreen,
                                    awake: settings.keepWorkoutScreenAwake, active: true,
                                    delay: settings.dimWorkoutDelaySeconds,
                                    brightness: settings.dimWorkoutBrightnessPercent)
                }
            }
            .onChange(of: armed) { _, _ in controller.wake() }
            .onChange(of: settings.dimWorkoutDelaySeconds) { _, _ in controller.wake() }
            .onChange(of: settings.dimWorkoutBrightnessPercent) { _, _ in controller.wake() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                controller.wake()
            }
            .onDisappear { controller.wake() }
    }
}

extension View {
    func athlthWorkoutLowLight(active: Bool, obstructed: Bool = false,
                               interval: TimeInterval = 5,
                               metrics: @escaping (Date) -> ATHLTHWorkoutLowLightMetrics) -> some View {
        modifier(ATHLTHWorkoutLowLightModifier(active: active, obstructed: obstructed,
                                               interval: interval, metrics: metrics))
    }
}
