import CoreMotion
import Foundation

/// One reading of how the head is held.
struct ATHLTHMotionSample: Equatable {
    let timestamp: Double
    let pitch: Double
    let yaw: Double
    let acceleration: Double

    init(timestamp: Double, pitch: Double, yaw: Double, acceleration: Double) {
        self.timestamp = timestamp
        self.pitch = pitch
        self.yaw = yaw
        self.acceleration = acceleration
    }

    init(_ motion: CMDeviceMotion) {
        let force = motion.userAcceleration
        self.init(timestamp: motion.timestamp, pitch: motion.attitude.pitch, yaw: motion.attitude.yaw,
                  acceleration: (force.x * force.x + force.y * force.y + force.z * force.z).squareRoot())
    }
}

/// Learns one movement from a couple of good repetitions. A restless start
/// only begins again, so the setup never ends because of a small movement.
struct ATHLTHMotionSetupRound {
    enum Event: Equatable { case nothing, counted, otherMovement, tooLarge }
    enum Hint: Equatable { case clearer, holdStill }

    static let repetitions = 2
    static let largestPeak = 1.3
    static let smallestPeak = 0.25

    let expected: ATHLTHMotionAnswer
    private(set) var peaks: [Double] = []
    /// Where the head is now compared with rest, in radians.
    private(set) var pitch = 0.0
    private(set) var yaw = 0.0
    private var largest = 0.0
    private var rest: (pitch: Double, yaw: Double)?
    private var window = Self.freshWindow()

    init(expected: ATHLTHMotionAnswer) {
        self.expected = expected
    }

    var isReadyForMovement: Bool { window.isArmed }
    var isComplete: Bool { peaks.count >= Self.repetitions }

    /// The smaller of the repetitions, so an ordinary nod always counts later.
    var peak: Double? { isComplete ? peaks.min() : nil }

    /// What to say when nothing was counted in time.
    var hint: Hint { largest >= 0.08 && largest < Self.smallestPeak ? .clearer : .holdStill }

    mutating func startOver() {
        window = Self.freshWindow()
        rest = nil
        largest = 0
    }

    mutating func ingest(_ sample: ATHLTHMotionSample) -> Event {
        guard !isComplete else { return .nothing }
        let gesture = window.ingest(timestamp: sample.timestamp, pitch: sample.pitch,
                                    yaw: sample.yaw, acceleration: sample.acceleration)
        follow(sample)
        if let gesture {
            startOver()
            guard gesture.answer == expected else { return .otherMovement }
            guard gesture.peak <= Self.largestPeak else { return .tooLarge }
            peaks.append(gesture.peak)
            return .counted
        }
        if window.rejected {
            window = Self.freshWindow()
            rest = nil
        }
        return .nothing
    }

    private mutating func follow(_ sample: ATHLTHMotionSample) {
        guard sample.pitch.isFinite, sample.yaw.isFinite else { return }
        guard let rest else {
            self.rest = (sample.pitch, sample.yaw)
            pitch = 0
            yaw = 0
            return
        }
        pitch = ATHLTHMotionResponseWindow.angle(sample.pitch - rest.pitch)
        yaw = ATHLTHMotionResponseWindow.angle(sample.yaw - rest.yaw)
        largest = max(largest, abs(expected == .yes ? pitch : yaw))
    }

    private static func freshWindow() -> ATHLTHMotionResponseWindow {
        ATHLTHMotionResponseWindow(pitchThreshold: smallestPeak, yawThreshold: smallestPeak)
    }
}
