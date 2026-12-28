import CoreMotion
import Foundation

/// iPhone side of spoken questions: AirPods head gestures, only when ATHLTH
/// Motion is on and calibrated for the connected AirPods.
@MainActor
enum ATHLTHCoachQuestionListener {
    static let enabledOwnerKey = "athlth.motion.enabledOwner.v1"
    static let calibrationKey = "athlth.motion.calibration.v1"

    static func calibration(owner: UUID) -> ATHLTHMotionCalibration? {
        let route = ATHLTHAirPodsRoute.current()
        let remembered = UserDefaults.standard.string(forKey: "athlth.airpods.recognizedAudioRoute") ?? ""
        guard route.isRecognized(rememberedUID: remembered),
              let data = UserDefaults.standard.data(forKey: calibrationKey),
              let value = try? JSONDecoder().decode(ATHLTHMotionCalibration.self, from: data),
              value.owner == owner.uuidString, value.routeUID == route.uid, value.ready else { return nil }
        return value
    }

    static func isEnabled(owner: UUID) -> Bool {
        UserDefaults.standard.string(forKey: enabledOwnerKey) == owner.uuidString
    }

    static func listen(window: ATHLTHMotionResponseWindow,
                       valid: @MainActor () -> Bool) async -> ATHLTHMotionAnswer? {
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
            guard valid(), let sample = motion.deviceMotion, previous != sample.timestamp else { continue }
            previous = sample.timestamp
            let a = sample.userAcceleration
            if let gesture = detector.ingest(timestamp: sample.timestamp, pitch: sample.attitude.pitch,
                yaw: sample.attitude.yaw, acceleration: (a.x*a.x + a.y*a.y + a.z*a.z).squareRoot()) {
                return valid() ? gesture.answer : nil
            }
            if detector.rejected { return nil }
        }
        return nil
    }
}
