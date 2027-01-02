import CoreMotion
import Foundation

/// iPhone side of spoken questions: AirPods head gestures, only when ATHLTH
/// Motion is on and the athlete has set it up.
@MainActor
enum ATHLTHCoachQuestionListener {
    static let enabledOwnerKey = "athlth.motion.enabledOwner.v1"
    static let calibrationKey = "athlth.motion.calibration.v1"

    /// The setup, as long as AirPods are the chosen audio output.
    static func calibration(owner: UUID) -> ATHLTHMotionCalibration? {
        let remembered = UserDefaults.standard.string(forKey: "athlth.airpods.recognizedAudioRoute") ?? ""
        guard ATHLTHAirPodsRoute.current().isRecognized(rememberedUID: remembered) else { return nil }
        return savedCalibration(owner: owner)
    }

    /// How large a nod is belongs to the person, not to one pair of AirPods,
    /// so the same setup follows the athlete to another pair.
    static func savedCalibration(owner: UUID) -> ATHLTHMotionCalibration? {
        savedCalibration(in: UserDefaults.standard.data(forKey: calibrationKey), owner: owner)
    }

    static func savedCalibration(in data: Data?, owner: UUID) -> ATHLTHMotionCalibration? {
        guard let data,
              let value = try? JSONDecoder().decode(ATHLTHMotionCalibration.self, from: data),
              value.owner == owner.uuidString, value.ready else { return nil }
        return value
    }

    static func isEnabled(owner: UUID) -> Bool {
        UserDefaults.standard.string(forKey: enabledOwnerKey) == owner.uuidString
    }

    /// The questions chosen in ATHLTH Motion, asked in every workout.
    static var everyWorkoutQuestions: [ATHLTHCoachQuestion] {
        ATHLTHMotionQuestions.decode(UserDefaults.standard.data(forKey: ATHLTHMotionQuestions.storageKey))
            ?? ATHLTHMotionQuestions.standard
    }

    /// Nil when ATHLTH Motion is off, or this workout did not include it.
    /// That also turns it off on the Watch. Trying a question in Settings
    /// uses `listen` and does not come through here.
    static func questionsForWatch(owner: UUID) -> [ATHLTHCoachQuestion]? {
        guard isEnabled(owner: owner), ATHLTHMotionWorkoutDefault.asks(owner: owner) else { return nil }
        return everyWorkoutQuestions.filter(\.enabled)
    }

    /// Answers given while running or walking.
    static func listenWhileMoving(window: ATHLTHMovingHeadWindow,
                                  valid: @MainActor () -> Bool) async -> ATHLTHMotionAnswer? {
        let motion = CMHeadphoneMotionManager()
        guard valid(), motion.isDeviceMotionAvailable,
              CMHeadphoneMotionManager.authorizationStatus() == .authorized else { return nil }
        motion.startDeviceMotionUpdates()
        defer { motion.stopDeviceMotionUpdates() }
        var detector = window
        var previous: Double?
        let deadline = ProcessInfo.processInfo.systemUptime + 8
        while !Task.isCancelled && valid() && ProcessInfo.processInfo.systemUptime < deadline {
            do { try await Task.sleep(for: .milliseconds(40)) } catch { return nil }
            guard valid(), let reading = motion.deviceMotion, previous != reading.timestamp else { continue }
            previous = reading.timestamp
            if let answer = detector.ingest(timestamp: reading.timestamp, pitch: reading.attitude.pitch,
                                            yaw: reading.attitude.yaw) { return answer }
        }
        return nil
    }

    /// The same listening in workouts and when trying a question in Settings.
    /// `onSample` also tells whether an answer can be given now.
    static func listen(window: ATHLTHMotionResponseWindow,
                       valid: @MainActor () -> Bool,
                       onSample: @MainActor (ATHLTHMotionSample, Bool) -> Void = { _, _ in }
    ) async -> ATHLTHMotionAnswer? {
        let motion = CMHeadphoneMotionManager()
        guard valid(), motion.isDeviceMotionAvailable,
              CMHeadphoneMotionManager.authorizationStatus() != .denied,
              CMHeadphoneMotionManager.authorizationStatus() != .restricted else { return nil }
        motion.startDeviceMotionUpdates()
        defer { motion.stopDeviceMotionUpdates() }
        var detector = window
        var previous: Double?
        let deadline = ProcessInfo.processInfo.systemUptime + 6
        while !Task.isCancelled && valid() && ProcessInfo.processInfo.systemUptime < deadline {
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return nil }
            guard valid(), let reading = motion.deviceMotion, previous != reading.timestamp else { continue }
            previous = reading.timestamp
            let sample = ATHLTHMotionSample(reading)
            let gesture = detector.ingestFromRest(timestamp: sample.timestamp, pitch: sample.pitch,
                                                  yaw: sample.yaw, acceleration: sample.acceleration)
            onSample(sample, detector.isArmed)
            if let gesture { return valid() ? gesture.answer : nil }
            if detector.rejected { return nil }
        }
        return nil
    }
}
