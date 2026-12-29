@preconcurrency import CoreMotion
import Foundation
import UIKit

/// Leads the athlete through one setup by voice: hear the coach, nod, shake,
/// and answer one real question. Every run has its own voice and sensor, so
/// a run that was closed can never disturb the next one.
@MainActor
final class ATHLTHMotionSetupGuide {
    typealias Problem = ATHLTHMotionSetup.Problem

    private let screen: ATHLTHMotionSetup
    private let request: ATHLTHMotionSetup.Request
    private let check: @MainActor () -> Problem?
    private let save: @MainActor (ATHLTHMotionCalibration) -> Void
    private let voice = ATHLTHMotionSetupVoice()
    private var sensor: CMHeadphoneMotionManager?
    /// How the head was held when the coach finished the question.
    private var rest: ATHLTHMotionSample?
    /// How long to wait for a movement before the coach helps.
    private let patience = 8.0

    init(screen: ATHLTHMotionSetup, request: ATHLTHMotionSetup.Request,
         check: @escaping @MainActor () -> Problem?,
         save: @escaping @MainActor (ATHLTHMotionCalibration) -> Void) {
        self.screen = screen
        self.request = request
        self.check = check
        self.save = save
    }

    func lead() async throws {
        try await startSensor()
        var calibration = request.saved
        if request.kind == .full {
            try await say("Hi! I am going to learn how you nod and shake your head. Sit or stand still.",
                          "Hei! Nå skal jeg lære hvordan du nikker og rister på hodet. Sitt eller stå i ro.")
            try await waitForMovementData()

            screen.step = .nod
            try await say("Give one calm nod each time you hear the sound.",
                          "Nikk rolig én gang hver gang du hører lyden.")
            let nod = try await learn(.yes)

            screen.step = .shake
            screen.counted = 0
            try await say("Good. Now shake your head calmly each time you hear the sound.",
                          "Fint. Nå rister du rolig på hodet hver gang du hører lyden.")
            let shake = try await learn(.no)

            let learned = ATHLTHMotionCalibration(owner: request.owner.uuidString, routeUID: request.routeUID,
                                                  nodPeak: nod, shakePeak: shake)
            save(learned)
            calibration = learned
            screen.step = .question
        } else {
            try await waitForMovementData()
        }
        stopSensor()
        guard let calibration, calibration.ready else { throw Problem.noMovement }
        try await tryQuestion(calibration)
    }

    func finish() {
        stopSensor()
        voice.finish()
    }

    // MARK: The voice

    private func say(_ english: String, _ norwegian: String) async throws {
        screen.moment = .listen
        screen.pitch = 0
        screen.yaw = 0
        let spoken = await voice.say(request.voice.isNorwegian ? norwegian : english, choice: request.voice)
        try await makeSureItCanGoOn()
        guard spoken else { throw Problem.noSound }
    }

    private func confirm() {
        voice.play(.counted)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    // MARK: Learning a movement

    private func learn(_ expected: ATHLTHMotionAnswer) async throws -> Double {
        var round = ATHLTHMotionSetupRound(expected: expected)
        var previous: Double?
        var misses = 0
        var latest = now + patience
        screen.moment = .holdStill

        while true {
            try await pause(.milliseconds(40))
            var event = ATHLTHMotionSetupRound.Event.nothing
            if let reading = sensor?.deviceMotion, reading.timestamp != previous {
                previous = reading.timestamp
                event = round.ingest(ATHLTHMotionSample(reading))
                screen.pitch = round.pitch
                screen.yaw = round.yaw
            }
            if event == .counted {
                screen.counted = round.peaks.count
                confirm()
                try await pause(.milliseconds(500))
                if let peak = round.peak { return peak }
                round.startOver()
                screen.moment = .holdStill
                latest = now + patience
            } else if event != .nothing || now > latest {
                misses += 1
                guard misses < 4 else { throw Problem.noMovement }
                let help = Self.help(for: event, hint: round.hint, expected: expected)
                try await say(help.english, help.norwegian)
                round.startOver()
                screen.moment = .holdStill
                latest = now + patience
            } else if round.isReadyForMovement && screen.moment == .holdStill {
                screen.moment = .move
                voice.play(.now)
            }
        }
    }

    private static func help(for event: ATHLTHMotionSetupRound.Event, hint: ATHLTHMotionSetupRound.Hint,
                             expected: ATHLTHMotionAnswer) -> (english: String, norwegian: String) {
        let nod = expected == .yes
        if event == .tooLarge {
            return ("A little less movement.", "Litt mindre bevegelse.")
        }
        if event == .otherMovement {
            return nod
                ? ("That was a shake. Nod up and down.", "Nå ristet du. Nikk opp og ned.")
                : ("That was a nod. Shake from side to side.", "Nå nikket du. Rist fra side til side.")
        }
        if hint == .clearer {
            return nod
                ? ("Nod a little more clearly.", "Nikk litt tydeligere.")
                : ("Shake a little more clearly.", "Rist litt tydeligere.")
        }
        return nod
            ? ("Hold still for a moment, and nod when you hear the sound.",
               "Hold hodet i ro et øyeblikk, og nikk når du hører lyden.")
            : ("Hold still for a moment, and shake your head when you hear the sound.",
               "Hold hodet i ro et øyeblikk, og rist på hodet når du hører lyden.")
    }

    // MARK: A real question

    private func tryQuestion(_ calibration: ATHLTHMotionCalibration) async throws {
        try await say("Let's try it. Can you hear me well? Nod for yes, or shake your head for no.",
                      "Da prøver vi. Hører du meg godt? Nikk for ja, eller rist på hodet for nei.")
        var reply = try await listen(with: calibration)
        if reply == nil {
            try await say("I missed that. Nod for yes, or shake your head for no.",
                          "Jeg fikk ikke med svaret. Nikk for ja, eller rist på hodet for nei.")
            reply = try await listen(with: calibration)
        }
        guard let reply else { return }
        screen.answer = reply
        confirm()
        try await pause(.milliseconds(400))
        if reply == .yes {
            try await say("Great. You are all set.", "Flott. Da er alt klart.")
        } else {
            try await say("I got your no. Turn the volume up a little.",
                          "Jeg fikk med meg nei. Skru opp volumet litt.")
        }
    }

    /// Exactly the same listening as in a workout.
    private func listen(with calibration: ATHLTHMotionCalibration) async throws -> ATHLTHMotionAnswer? {
        screen.moment = .holdStill
        rest = nil
        let reply = await ATHLTHCoachQuestionListener.listen(
            window: calibration.responseWindow(),
            valid: { check() == nil },
            onSample: { sample, ready in
                let still = rest ?? sample
                rest = still
                screen.pitch = ATHLTHMotionResponseWindow.angle(sample.pitch - still.pitch)
                screen.yaw = ATHLTHMotionResponseWindow.angle(sample.yaw - still.yaw)
                if ready { screen.moment = .move }
            }
        )
        try await makeSureItCanGoOn()
        return reply
    }

    // MARK: The sensor

    private func startSensor() async throws {
        let sensor = CMHeadphoneMotionManager()
        guard sensor.isDeviceMotionAvailable else { throw Problem.noSensor }
        self.sensor = sensor
        let asksFirst = CMHeadphoneMotionManager.authorizationStatus() == .notDetermined
        sensor.startDeviceMotionUpdates()
        if asksFirst {
            // Wait for the answer to the iOS question before the coach talks.
            for _ in 0..<900 {
                try await pause(.milliseconds(100))
                if CMHeadphoneMotionManager.authorizationStatus() != .notDetermined { break }
            }
            sensor.stopDeviceMotionUpdates()
            sensor.startDeviceMotionUpdates()
        }
        guard CMHeadphoneMotionManager.authorizationStatus() == .authorized else { throw Problem.noPermission }
    }

    private func waitForMovementData() async throws {
        for _ in 0..<50 {
            if sensor?.deviceMotion != nil { return }
            try await pause(.milliseconds(100))
        }
        throw Problem.noSensor
    }

    private func stopSensor() {
        sensor?.stopDeviceMotionUpdates()
        sensor = nil
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func pause(_ duration: Duration) async throws {
        try await Task.sleep(for: duration)
        try await makeSureItCanGoOn()
    }

    /// AirPods can vanish for a moment when the sound switches over, so a
    /// lost connection must last a little before the setup stops.
    private func makeSureItCanGoOn() async throws {
        try Task.checkCancellation()
        for _ in 0..<15 where check() == .noAirPods {
            try await Task.sleep(for: .milliseconds(100))
        }
        if let problem = check() { throw problem }
    }
}
