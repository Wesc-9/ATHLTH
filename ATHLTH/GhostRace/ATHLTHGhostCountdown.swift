import AVFoundation
import SwiftUI

/// Runs the start countdown for a Ghost Race. The ghost and the athlete
/// begin at the same moment, after the last second.
@MainActor
final class ATHLTHGhostCountdownController: ObservableObject {
    static let secondsKey = "athlth.ghostRace.countdownSeconds"
    static let defaultSeconds = 5
    static let choices = [0, 3, 5, 10, 30]

    @Published var isPresented = false
    private(set) var seconds = 0
    private var continuation: CheckedContinuation<Bool, Never>?
    private var approved = false
    private var appeared = false

    static var savedSeconds: Int {
        let value = UserDefaults.standard.object(forKey: secondsKey) as? Int ?? defaultSeconds
        return choices.contains(value) ? value : defaultSeconds
    }

    /// Returns false if the athlete cancels. A warm-up needs no countdown.
    func run(skipping: Bool) async -> Bool {
        let chosen = Self.savedSeconds
        guard !skipping, chosen > 0, continuation == nil else { return true }
        // Let a closing confirmation dialog leave the screen first.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return false }
        seconds = chosen
        approved = false
        appeared = false
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            isPresented = true
            Task { @MainActor in
                // Never leave the start waiting for a screen that failed to open.
                try? await Task.sleep(for: .seconds(2))
                guard !self.appeared, self.continuation != nil else { return }
                self.approved = true
                self.isPresented = false
                self.finish()
            }
        }
    }

    func didAppear() { appeared = true }

    func close(start: Bool) {
        approved = start
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { isPresented = false }
    }

    func finish() {
        continuation?.resume(returning: approved)
        continuation = nil
    }
}

extension View {
    func athlthGhostCountdown(_ controller: ATHLTHGhostCountdownController) -> some View {
        modifier(ATHLTHGhostCountdownModifier(controller: controller))
    }
}

private struct ATHLTHGhostCountdownModifier: ViewModifier {
    @ObservedObject var controller: ATHLTHGhostCountdownController

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $controller.isPresented, onDismiss: { controller.finish() }) {
            ATHLTHGhostCountdownView(controller: controller)
        }
    }
}

private struct ATHLTHGhostCountdownView: View {
    let controller: ATHLTHGhostCountdownController
    @EnvironmentObject private var settings: AppSettingsStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var remaining = 0
    @State private var interrupted = false
    @State private var voice = AVSpeechSynthesizer()

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Text(interrupted ? tr("The countdown stopped", "Nedtellingen stoppet") : tr("Get ready", "Gjør deg klar"))
                .font(.title3.weight(.semibold))
            if !interrupted {
                Text("\(remaining)")
                    .font(.system(size: 150, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
            }
            Text(tr("You and the ghost start together.", "Du og ghosten starter samtidig."))
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.85))
            Button { controller.close(start: true) } label: {
                Text(tr("Start now", "Start nå"))
                    .font(.headline)
                    .foregroundStyle(Color(red: 0.05, green: 0.09, blue: 0.16))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            Button { controller.close(start: false) } label: {
                Text(tr("Cancel", "Avbryt")).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ATHLTHGhostArtwork(image: "GhostRaceHero", alignment: .center).ignoresSafeArea() }
        .background(Color(red: 0.04, green: 0.06, blue: 0.10).ignoresSafeArea())
        .sensoryFeedback(.impact(weight: .medium), trigger: remaining)
        .onAppear { controller.didAppear() }
        .onDisappear { voice.stopSpeaking(at: .immediate) }
        .task { await count() }
        .onChange(of: scenePhase) { _, phase in
            // A run must never start by itself while the app is in the background.
            if phase == .background { interrupted = true }
        }
    }

    private func count() async {
        // The spoken count uses the system's own session, so music keeps playing.
        voice.usesApplicationAudioSession = false
        let end = ContinuousClock.now + .seconds(controller.seconds)
        remaining = controller.seconds
        for left in stride(from: controller.seconds, to: 0, by: -1) {
            guard !Task.isCancelled, !interrupted else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { remaining = left }
            if left <= 3 { say("\(left)") }
            do { try await Task.sleep(until: end - .seconds(left - 1), clock: .continuous) } catch { return }
        }
        guard !Task.isCancelled, !interrupted, scenePhase != .background else { return }
        controller.close(start: true)
    }

    private func say(_ text: String) {
        guard settings.ghostRaceAudioEnabled else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: tr("en-US", "nb-NO"))
        voice.speak(utterance)
    }
}

/// Choose the countdown. The choice is remembered for every Ghost Race.
struct ATHLTHGhostCountdownCard: View {
    @AppStorage(ATHLTHGhostCountdownController.secondsKey)
    private var seconds = ATHLTHGhostCountdownController.defaultSeconds
    var warmupEnabled = false

    var body: some View {
        ATHLTHUnifiedCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label(ATHLTHLocalization.choose(english: "Countdown", norwegian: "Nedtelling"), systemImage: "timer")
                        .font(.headline)
                    Spacer()
                    Picker(ATHLTHLocalization.choose(english: "Countdown", norwegian: "Nedtelling"), selection: $seconds) {
                        ForEach(ATHLTHGhostCountdownController.choices, id: \.self) { value in
                            Text(value == 0 ? ATHLTHLocalization.choose(english: "None", norwegian: "Ingen")
                                 : "\(value) " + ATHLTHLocalization.choose(english: "sec", norwegian: "sek")).tag(value)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .tint(ATHLTHTrainDesign.ink)
                    .disabled(warmupEnabled)
                }
                if warmupEnabled {
                    Text(ATHLTHLocalization.choose(english: "Not used when you start with a warm-up.",
                                                   norwegian: "Brukes ikke når du starter med oppvarming."))
                        .font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                }
            }
            .foregroundStyle(ATHLTHTheme.primaryText)
        }
    }
}
