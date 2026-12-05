import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHAudioCoachAccountSyncTests: XCTestCase {
    @MainActor
    func testActivityStandardsAreIndependentAndSyncInExistingSnapshot() throws {
        let suite = "coach-standard-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettingsStore(defaults: defaults)
        var running = AudioCoachDraft()
        running.load(from: settings, standardActivity: .running)
        running.enabled = true
        running.distanceIntervalKilometers = 2
        running.distanceTriggerEnabled = true
        settings.saveActivityStandard(.running, draft: running)

        var walking = AudioCoachDraft()
        walking.load(from: settings, standardActivity: .walking)
        walking.enabled = false
        walking.customRules = [ATHLTHAudioCoachRule(trigger: .time, metric: .elapsedTime, interval: 300)]
        settings.saveActivityStandard(.walking, draft: walking)

        XCTAssertEqual(settings.activityStandard(.running).distanceIntervalMeters, 2000)
        XCTAssertFalse(settings.activityStandard(.walking).enabled)
        XCTAssertEqual(settings.activityStandard(.walking).customRules?.count, 1)
        XCTAssertEqual(settings.audioCoachActivityStandards.count, 4)

        let restored = try JSONDecoder().decode(ATHLTHAudioCoachAccountSnapshot.self,
            from: JSONEncoder().encode(ATHLTHAudioCoachAccountSnapshot(settings: settings)))
        XCTAssertEqual(restored.activityStandards, settings.audioCoachActivityStandards)
        XCTAssertEqual(AppSettingsStore(defaults: defaults).audioCoachActivityStandards, settings.audioCoachActivityStandards)
    }

    func testSharedStrengthCuesRoundTripWithoutLosingCustomRules() {
        var legacy = StrengthAudioCoachConfiguration()
        legacy.enabled = true
        legacy.announceSetComplete = false
        legacy.announceRestCountdown = true
        legacy.restCountdownSeconds = 15
        var config = legacy.watchConfiguration
        var rule = ATHLTHAudioCoachRule(trigger: .strengthSetCompleted, metric: .remainingSets, interval: 2)
        rule.activityFilter = .strength
        config.customRules = [rule]
        var draft = AudioCoachDraft()
        draft.standardActivity = .strength
        draft.load(configuration: config)
        let result = StrengthAudioCoachConfiguration.fromSharedCoach(draft.templateConfiguration())
        XCTAssertFalse(result.announceSetComplete)
        XCTAssertTrue(result.announceRestCountdown)
        XCTAssertEqual(result.restCountdownSeconds, 15)
        XCTAssertEqual(result.customStrengthEventRules?.first?.id, rule.id)
    }

    func testLocalChangeUploadsWhenCloudMatchesLastAcknowledgement() {
        XCTAssertEqual(
            ATHLTHAudioCoachAccountSyncDecision.choose(
                local: "new-local", remote: "ack", lastAcknowledged: "ack",
                localEditedAt: Date(), remoteEditedAt: .distantPast
            ), .upload
        )
    }

    func testRemoteChangeDownloadsWhenLocalMatchesAcknowledgement() {
        XCTAssertEqual(
            ATHLTHAudioCoachAccountSyncDecision.choose(
                local: "ack", remote: "new-remote", lastAcknowledged: "ack",
                localEditedAt: .distantPast, remoteEditedAt: Date()
            ), .download
        )
    }

    func testConcurrentEditsResolveDeterministicallyWithLatestTimestamp() {
        let past = Date(timeIntervalSince1970: 1000)
        let future = Date(timeIntervalSince1970: 2000)
        XCTAssertEqual(
            ATHLTHAudioCoachAccountSyncDecision.choose(
                local: "local", remote: "remote", lastAcknowledged: "baseline",
                localEditedAt: future, remoteEditedAt: past
            ), .upload
        )
        XCTAssertEqual(
            ATHLTHAudioCoachAccountSyncDecision.choose(
                local: "local", remote: "remote", lastAcknowledged: "baseline",
                localEditedAt: past, remoteEditedAt: future
            ), .download
        )
    }

    func testUploadRequiresNewerNonnegativeRevision() {
        let policy = ATHLTHAudioCoachAccountSyncDecision.self
        XCTAssertTrue(policy.acceptsRevision(1, after: 0))
        XCTAssertTrue(policy.acceptsRevision(12, after: 11))
        XCTAssertFalse(policy.acceptsRevision(11, after: 11))
        XCTAssertFalse(policy.acceptsRevision(10, after: 11))
        XCTAssertFalse(policy.acceptsRevision(0, after: -1))
    }

    func testSameSnapshotDoesNotLoopBetweenPhoneAndPad() {
        XCTAssertEqual(
            ATHLTHAudioCoachAccountSyncDecision.choose(
                local: "same", remote: "same", lastAcknowledged: "outdated",
                localEditedAt: Date(), remoteEditedAt: .distantPast
            ), .unchanged
        )
    }

    func testGroupPhaseAndActivationSurviveJSONRoundTrip() throws {
        var group = ATHLTHAudioCoachGroup(name: "Main work")
        group.enabled = false
        group.phases = [.main, .recovery]
        let restored = try JSONDecoder().decode(
            ATHLTHAudioCoachGroup.self, from: JSONEncoder().encode(group)
        )
        XCTAssertFalse(restored.isEnabled)
        XCTAssertEqual(restored.phases, [.main, .recovery])
    }
}
