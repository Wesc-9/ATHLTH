import AVFoundation
import Combine
import CoreMotion
import SwiftUI
import UIKit

extension TrophyRarity {
    var progressPalette:
        [Color]
    {
        switch self {
        case .core:
            return [
                Color(
                    red: 0.37,
                    green: 0.40,
                    blue: 0.44
                ),
                Color(
                    red: 0.67,
                    green: 0.69,
                    blue: 0.72
                )
            ]

        case .rare:
            return [
                Color(
                    red: 0.54,
                    green: 0.57,
                    blue: 0.61
                ),
                Color.white
                    .opacity(0.92)
            ]

        case .epic:
            return [
                Color(
                    red: 0.28,
                    green: 0.27,
                    blue: 0.25
                ),
                ATHLTHTheme
                    .premiumGold
                    .opacity(0.88)
            ]

        case .signature:
            return [
                ATHLTHTheme
                    .premiumGold
                    .opacity(0.82),
                Color.white
                    .opacity(0.96)
            ]
        }
    }

}

struct AchievementProgressRing:
    View
{
    let progress: Double
    let rarity: TrophyRarity
    var lineWidth: CGFloat = 4

    private var normalized:
        Double
    {
        min(
            max(
                progress,
                0
            ),
            1
        )
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(
                    Color.white
                        .opacity(0.16),
                    lineWidth:
                        lineWidth
                )

            Circle()
                .trim(
                    from: 0,
                    to: normalized
                )
                .stroke(
                    AngularGradient(
                        colors:
                            rarity
                                .progressPalette,
                        center: .center
                    ),
                    style:
                        StrokeStyle(
                            lineWidth:
                                lineWidth,
                            lineCap:
                                .round
                        )
                )
                .rotationEffect(
                    .degrees(-90)
                )

            Text(
                "\(Int((normalized * 100).rounded()))"
            )
            .font(
                .system(
                    size: 10,
                    weight: .bold,
                    design: .rounded
                )
            ).minimumScaleFactor(0.8)
            .foregroundStyle(
                .white
            )
        }
        .accessibilityLabel(
            "Progress"
        )
        .accessibilityValue(
            "\(Int((normalized * 100).rounded())) \(ATHLTHLocalization.choose(english: "percent", norwegian: "prosent"))"
        )
    }
}

@MainActor
enum AchievementUnlockFeedback {
    static func play(
        rarity: TrophyRarity,
        soundEnabled: Bool,
        hapticsEnabled: Bool
    ) {
        if hapticsEnabled {
            playHaptics(
                rarity: rarity
            )
        }

        if soundEnabled {
            AchievementUnlockSoundPlayer
                .shared
                .play(
                    rarity: rarity
                )
        }
    }

    private static func playHaptics(
        rarity: TrophyRarity
    ) {
        switch rarity {
        case .core:
            UIImpactFeedbackGenerator(
                style: .light
            )
            .impactOccurred(
                intensity: 0.58
            )

        case .rare:
            UIImpactFeedbackGenerator(
                style: .medium
            )
            .impactOccurred(
                intensity: 0.72
            )

        case .epic:
            UIImpactFeedbackGenerator(
                style: .heavy
            )
            .impactOccurred(
                intensity: 0.86
            )

            DispatchQueue.main
                .asyncAfter(
                    deadline:
                        .now() + 0.11
                ) {
                    UIImpactFeedbackGenerator(
                        style: .medium
                    )
                    .impactOccurred(
                        intensity:
                            0.65
                    )
                }

        case .signature:
            UINotificationFeedbackGenerator()
                .notificationOccurred(
                    .success
                )

            DispatchQueue.main
                .asyncAfter(
                    deadline:
                        .now() + 0.14
                ) {
                    UIImpactFeedbackGenerator(
                        style: .heavy
                    )
                    .impactOccurred(
                        intensity:
                            1.0
                    )
                }
        }
    }
}

@MainActor
private final class AchievementUnlockSoundPlayer {
    static let shared =
        AchievementUnlockSoundPlayer()

    private let engine =
        AVAudioEngine()
    private let player =
        AVAudioPlayerNode()
    private let sampleRate =
        44_100.0
    private lazy var format =
        AVAudioFormat(
            standardFormatWithSampleRate:
                sampleRate,
            channels: 1
        )!

    private init() {
        engine.attach(player)
        engine.connect(
            player,
            to:
                engine
                    .mainMixerNode,
            format: format
        )
    }

    func play(
        rarity: TrophyRarity
    ) {
        let session =
            AVAudioSession
                .sharedInstance()

        try? session.setCategory(
            .ambient,
            mode: .default,
            options:
                [.mixWithOthers]
        )
        try? session.setActive(true)

        if !engine.isRunning {
            engine.prepare()
            try? engine.start()
        }

        let profile =
            soundProfile(
                for: rarity
            )
        let frameCount =
            AVAudioFrameCount(
                sampleRate *
                profile.duration
            )

        guard
            let buffer =
                AVAudioPCMBuffer(
                    pcmFormat:
                        format,
                    frameCapacity:
                        frameCount
                ),
            let samples =
                buffer
                    .floatChannelData?[
                        0
                    ]
        else {
            return
        }

        buffer.frameLength =
            frameCount

        for frame in
            0..<Int(frameCount) {
            let time =
                Double(frame) /
                sampleRate
            let fadeIn =
                min(
                    1,
                    time / 0.018
                )
            let fadeOut =
                min(
                    1,
                    max(
                        0,
                        (
                            profile
                                .duration -
                            time
                        ) /
                        0.11
                    )
                )
            let envelope =
                fadeIn *
                fadeOut

            var value = 0.0

            for (
                noteIndex,
                frequency
            ) in
                profile
                    .frequencies
                    .enumerated()
            {
                let stagger =
                    Double(noteIndex) *
                    profile
                        .stagger
                let localTime =
                    max(
                        0,
                        time - stagger
                    )

                guard time >= stagger
                else {
                    continue
                }

                let fundamental =
                    sin(
                        2 *
                        Double.pi *
                        frequency *
                        localTime
                    )
                let harmonic =
                    0.24 *
                    sin(
                        2 *
                        Double.pi *
                        frequency *
                        2 *
                        localTime
                    )

                value +=
                    fundamental +
                    harmonic
            }

            let divisor =
                Double(
                    max(
                        profile
                            .frequencies
                            .count,
                        1
                    )
                )

            samples[frame] =
                Float(
                    value /
                    divisor *
                    profile.volume *
                    envelope
                )
        }

        player.stop()
        player.scheduleBuffer(
            buffer,
            at: nil,
            options: .interrupts
        )
        player.play()
    }

    private func soundProfile(
        for rarity:
            TrophyRarity
    ) -> (
        frequencies: [Double],
        duration: Double,
        stagger: Double,
        volume: Double
    ) {
        switch rarity {
        case .core:
            return (
                [523.25],
                0.19,
                0,
                0.16
            )

        case .rare:
            return (
                [
                    523.25,
                    659.25
                ],
                0.28,
                0.045,
                0.16
            )

        case .epic:
            return (
                [
                    523.25,
                    659.25,
                    783.99
                ],
                0.40,
                0.055,
                0.17
            )

        case .signature:
            return (
                [
                    392.00,
                    523.25,
                    659.25,
                    783.99
                ],
                0.55,
                0.065,
                0.18
            )
        }
    }
}
