import XCTest
@testable import ATHLTH

final class AudioCoachVoicePausePolicyTests: XCTestCase {
    func testManualMuteBlocksSpeechButDoesNotRewriteCoachConfiguration() {
        var coach = WatchAudioCoachConfiguration.disabled
        coach.enabled = true
        coach.distanceIntervalMeters = 1_000
        coach.timeIntervalSeconds = 600

        XCTAssertTrue(
            ATHLTHCoachVoicePausePolicy.allowsSpeech(
                coachEnabled: coach.enabled,
                speechPaused: false,
                priority: .routineCoach
            )
        )
        XCTAssertFalse(
            ATHLTHCoachVoicePausePolicy.allowsSpeech(
                coachEnabled: coach.enabled,
                speechPaused: true,
                priority: .routineCoach
            )
        )
        XCTAssertEqual(coach.distanceIntervalMeters, 1_000)
        XCTAssertEqual(coach.timeIntervalSeconds, 600)
        XCTAssertTrue(coach.enabled)
    }

    func testDisabledCoachCannotSpeakWhenResumeVoiceIsTapped() {
        XCTAssertFalse(
            ATHLTHCoachVoicePausePolicy.allowsSpeech(
                coachEnabled: false,
                speechPaused: false,
                priority: .routineCoach
            )
        )
        XCTAssertFalse(
            ATHLTHCoachVoicePausePolicy.allowsSpeech(
                coachEnabled: false,
                speechPaused: true,
                priority: .routineCoach
            )
        )
    }

    func testMutedVoiceDoesNotSuppressSelectedSafetyHaptics() {
        let channels = ATHLTHCoachAlertChannels.resolve(
            delivery: .both,
            voiceEnabled: ATHLTHCoachVoicePausePolicy.allowsSpeech(
                coachEnabled: true,
                speechPaused: true,
                priority: .routineCoach
            ),
            hapticsEnabled: true,
            hapticPermittedByPriority: true
        )
        XCTAssertFalse(channels.voice)
        XCTAssertTrue(channels.haptic)
    }

    func testSpeechCanResumeWithoutReconfiguringMilestones() {
        let original = WatchAudioCoachConfiguration.disabled
        var configured = original
        configured.enabled = true
        configured.distanceIntervalMeters = 500
        configured.timeIntervalSeconds = 300

        var paused = true
        XCTAssertFalse(
            ATHLTHCoachVoicePausePolicy.allowsSpeech(
                coachEnabled: configured.enabled,
                speechPaused: paused,
                priority: .routineCoach
            )
        )
        paused = false
        XCTAssertTrue(
            ATHLTHCoachVoicePausePolicy.allowsSpeech(
                coachEnabled: configured.enabled,
                speechPaused: paused,
                priority: .routineCoach
            )
        )
        XCTAssertEqual(configured.distanceIntervalMeters, 500)
        XCTAssertEqual(configured.timeIntervalSeconds, 300)
    }

    func testIndependentCriticalAndGhostAlertsRemainAllowedDuringCoachMute() {
        for priority in [
            ATHLTHGuidancePriority.routeCritical,
            .ghostPeriodic, .ghostImportant
        ] {
            XCTAssertTrue(
                ATHLTHCoachVoicePausePolicy.allowsSpeech(
                    coachEnabled: false,
                    speechPaused: true,
                    priority: priority
                )
            )
        }
    }

    /// Zones, pace and countdowns belong to Audio Coach.
    func testNothingFromTheCoachIsSpokenWhenItIsOff() {
        for priority in [ATHLTHGuidancePriority.routineCoach, .structuredStep, .targetCritical] {
            XCTAssertFalse(ATHLTHCoachVoicePausePolicy.allowsSpeech(
                coachEnabled: false, speechPaused: false, priority: priority))
        }
        XCTAssertTrue(ATHLTHCoachVoicePausePolicy.allowsSpeech(
            coachEnabled: true, speechPaused: true, priority: .targetCritical))
    }

    /// Following a route is not the same as asking for spoken directions.
    func testARouteWithoutTheAddOnNeverSpeaks() {
        XCTAssertFalse(WatchRouteAlertConfiguration.silent.delivery.usesVoice)
    }

    @MainActor
    func testANewAccountHasNoVoiceUntilItIsChosen() throws {
        let name = "voice-opt-in-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        // The old default was stored as if somebody had chosen it.
        defaults.set(true, forKey: "settings.audioCoach.enabledByDefault")
        defaults.set(true, forKey: "settings.routeAlerts.enabled")
        let settings = AppSettingsStore(defaults: defaults)
        for activity in ATHLTHCoachStandardActivity.allCases {
            XCTAssertFalse(settings.activityCoach(activity).enabled)
        }
        XCTAssertFalse(settings.routeAlertConfiguration.enabled)
        XCTAssertNotEqual(GhostRaceStartService.soloAudio(settings: settings, distanceMeters: 5_000).announceWorkoutStart, true)

        var draft = AudioCoachDraft()
        draft.load(from: settings, standardActivity: .running)
        draft.enabled = true
        settings.saveActivityStandard(.running, draft: draft)
        XCTAssertTrue(settings.activityCoach(.running).enabled)
        XCTAssertFalse(settings.activityCoach(.strength).enabled)
    }

    func testStructuredAudioCoachRespectsMute() {
        XCTAssertFalse(
            ATHLTHCoachVoicePausePolicy.allowsSpeech(
                coachEnabled: true,
                speechPaused: true,
                priority: .structuredStep
            )
        )
    }

}

extension AudioCoachVoicePausePolicyTests {
    @MainActor
    func testStrengthMuteBeforeFirstMessageSurvivesWorkoutPauseOnly() {
        let speaker = StrengthAudioCoachSpeaker()
        speaker.setSpeechPaused(true)
        XCTAssertTrue(speaker.speechPaused)
        speaker.suspendPlayback()
        XCTAssertTrue(speaker.speechPaused)
        speaker.stop()
        XCTAssertFalse(speaker.speechPaused)
    }
}
