import Foundation
import XCTest
@testable import ATHLTH

final class ATHLTHTournamentCompetitionSettingsTests: XCTestCase {
    private func participants() -> [ATHLTHTournamentParticipant] {
        [
            ATHLTHTournamentParticipant(id: UUID(), username: "Coach"),
            ATHLTHTournamentParticipant(id: UUID(), username: "Runner"),
            ATHLTHTournamentParticipant(id: UUID(), username: "Walker")
        ]
    }

    func testIdenticalEnvironmentOverridesAreSafeToPublishButDistinctOnesAreNot() {
        let id = UUID()
        var settings = ATHLTHTournamentCompetitionSettings()
        settings.environment = .gym
        settings.selectedExerciseIDs = [id]
        settings.activityEnvironments["strength"] = .gym
        settings.exerciseEnvironments[id] = .gym
        XCTAssertTrue(settings.environmentsCanPublish(activities: [.strength]))
        settings.removeRedundantEnvironmentOverrides(activities: [.strength])
        XCTAssertTrue(settings.activityEnvironments.isEmpty)
        XCTAssertTrue(settings.exerciseEnvironments.isEmpty)
        XCTAssertEqual(settings.environment, .gym)
        settings.environment = .any
        settings.exerciseEnvironments[id] = .gym
        XCTAssertFalse(settings.environmentsCanPublish(activities: [.strength]))
        settings.removeRedundantEnvironmentOverrides(activities: [.strength])
        XCTAssertEqual(settings.exerciseEnvironments[id], .gym)
    }

    func testPublishedManualMeasureReopensWithoutDuplicateCatalogID() {
        let standard = UUID()
        let custom = UUID()
        var settings = ATHLTHTournamentCompetitionSettings()
        settings.selectedExerciseIDs = [standard, custom]
        settings.race.measureDrafts = [
            ATHLTHCompetitionMeasureDraft(activity: .strength, measure: .repsInTime,
                libraryID: custom, libraryName: "Armheving med strikk")
        ]
        settings.exerciseEnvironments[custom] = .gym
        settings.normalizeEditorSelections()
        XCTAssertEqual(settings.selectedExerciseIDs, [standard])
        XCTAssertEqual(settings.editorExerciseIDs, Set([standard, custom]))
        XCTAssertEqual(settings.effectiveEnvironment(activity: .strength, exerciseID: custom), .gym)
        XCTAssertTrue(settings.environmentsValid(activities: [.strength], exerciseActivities: [standard: .strength]))
        XCTAssertNil(settings.validationIssue)
        XCTAssertFalse(settings.environmentsCanPublish(activities: [.strength]))
        XCTAssertEqual(settings.race.manualPublication(selectedIDs: settings.selectedExerciseIDs ?? [],
            allowed: [.strength])?.selectedIDs, [standard, custom])
    }

    func testHybridCompetitionCanUseSeparateVenueRules() throws {
        let runID = UUID(), strengthID = UUID()
        let sports: Set<ATHLTHTournamentActivity> = [.running, .strength]
        let actual: [UUID: ATHLTHTournamentActivity] = [runID: .running, strengthID: .strength]
        var settings = ATHLTHTournamentCompetitionSettings()
        settings.selectedExerciseIDs = [runID, strengthID]
        XCTAssertFalse(ATHLTHCompetitionEnvironment.treadmill.supports(sports))
        settings.activityEnvironments["running"] = .treadmill
        settings.activityEnvironments["strength"] = .gym
        XCTAssertTrue(settings.environmentsValid(activities: sports, exerciseActivities: actual))
        XCTAssertEqual(settings.effectiveEnvironment(activity: .running, exerciseID: runID), .treadmill)
        XCTAssertEqual(settings.effectiveEnvironment(activity: .strength, exerciseID: strengthID), .gym)
        XCTAssertFalse(settings.environmentsCanPublish(activities: sports))
        settings.exerciseEnvironments[runID] = .outdoor
        XCTAssertFalse(settings.environmentsValid(activities: sports, exerciseActivities: actual))
        settings.exerciseEnvironments[runID] = nil
        settings.activityEnvironments["running"] = .indoor
        settings.exerciseEnvironments[runID] = .treadmill
        XCTAssertTrue(settings.environmentsValid(activities: sports, exerciseActivities: actual))
        let restored = try JSONDecoder().decode(ATHLTHTournamentCompetitionSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(restored, settings)
        XCTAssertFalse(restored.environmentsValid(activities: sports, exerciseActivities: [:]))
    }

    func testVenueInheritanceRejectsContradictionsAndStaleIDs() {
        let run = UUID(), stale = UUID()
        let sports: Set<ATHLTHTournamentActivity> = [.running, .strength]
        var settings = ATHLTHTournamentCompetitionSettings()
        settings.environment = .indoor
        settings.selectedExerciseIDs = [run]
        settings.activityEnvironments["running"] = .outdoor
        XCTAssertFalse(settings.environmentsValid(activities: sports, exerciseActivities: [run: .running]))
        settings.activityEnvironments["running"] = .any
        XCTAssertFalse(settings.environmentsValid(activities: sports, exerciseActivities: [run: .running]))
        settings.activityEnvironments = [:]
        settings.exerciseEnvironments[run] = .treadmill
        XCTAssertTrue(settings.environmentsValid(activities: sports, exerciseActivities: [run: .running]))
        XCTAssertFalse(settings.environmentsValid(activities: sports, exerciseActivities: [run: .strength]))
        settings.exerciseEnvironments[stale] = .gym
        XCTAssertFalse(settings.environmentsValid(activities: sports, exerciseActivities: [run: .running, stale: .strength]))
        XCTAssertFalse(settings.isValid)
    }

    func testCompetitionVenueSeparatesTreadmillFromOutdoorGPS() {
        let treadmill = ATHLTHCompetitionEnvironment.treadmill
        XCTAssertTrue(treadmill.supports(Set([ATHLTHTournamentActivity.running])))
        XCTAssertFalse(treadmill.supports(Set([ATHLTHTournamentActivity.running, .strength])))
        XCTAssertFalse(treadmill.canPublish)
        XCTAssertFalse(ATHLTHCompetitionEnvironment.indoor.canPublish)
        var race = ATHLTHCompetitionRaceRules()
        XCTAssertTrue(treadmill.supports(race))
        race.discipline = .laps
        race.lapVerification = .gps
        XCTAssertFalse(treadmill.supports(race))
        XCTAssertFalse(ATHLTHCompetitionEnvironment.indoor.supports(race))
        XCTAssertTrue(ATHLTHCompetitionEnvironment.outdoor.supports(race))
        race.discipline = .workout
        race.allowOptInLiveLocation = true
        XCTAssertFalse(treadmill.supports(race))
        XCTAssertTrue(ATHLTHCompetitionEnvironment.outdoor.supports(race))
    }

    func testLocalVenueMatchingNeverInfersTreadmillFromMissingGPS() {
        let policy = ATHLTHCompetitionLocalResult.self
        XCTAssertTrue(policy.matchesVenue(.treadmill, indoor: true, phoneEnvironment: .treadmill, mixed: false))
        XCTAssertFalse(policy.matchesVenue(.treadmill, indoor: true, phoneEnvironment: nil, mixed: false))
        XCTAssertFalse(policy.matchesVenue(.outdoor, indoor: nil, phoneEnvironment: nil, mixed: false))
        XCTAssertFalse(policy.matchesVenue(.outdoor, indoor: false, phoneEnvironment: .outdoor, mixed: true))
        XCTAssertFalse(policy.matchesVenue(.gym, indoor: true, phoneEnvironment: .indoor, mixed: false))
        XCTAssertTrue(policy.matchesVenue(.indoor, indoor: true, phoneEnvironment: .indoor, mixed: false))
    }

    func testOptionalCompetitionEndMustFollowStart() {
        var settings = ATHLTHTournamentCompetitionSettings()
        settings.startMode = .scheduled
        settings.startsAt = Date().addingTimeInterval(3_600)
        settings.endsAt = settings.startsAt?.addingTimeInterval(-60)
        XCTAssertFalse(settings.isValid)
        settings.endsAt = settings.startsAt?.addingTimeInterval(3_600)
        XCTAssertTrue(settings.isValid)
        settings.endsAt = nil
        XCTAssertTrue(settings.isValid)
    }

    func testEveryIntervalUnitAndEveryoneFinishedAreAvailable() {
        XCTAssertEqual(
            Set(ATHLTHCompetitionIntervalUnit.allCases),
            Set([.minute, .hour, .day, .month])
        )
        XCTAssertEqual(
            Set(ATHLTHCompetitionUnlock.allCases),
            Set([.interval, .everyoneFinished, .allAtStart])
        )
        XCTAssertEqual(ATHLTHTournamentCompetitionSettings().missedExercisePoints, 0)
    }

    func testAllAtStartSurvivesDraftRoundTrip() throws {
        var options = ATHLTHTournamentCompetitionSettings()
        options.unlock = .allAtStart
        let restored = try JSONDecoder().decode(ATHLTHTournamentCompetitionSettings.self,
            from: JSONEncoder().encode(options))
        XCTAssertEqual(restored.unlock, .allAtStart)
        XCTAssertTrue(restored.isValid)
        XCTAssertEqual(restored.unlock.rawValue, "all_at_start")
        XCTAssertEqual(ATHLTHCompetitionUnlock.everyoneFinished.rawValue, "everyone_finished")
        XCTAssertEqual(try JSONDecoder().decode(ATHLTHCompetitionUnlock.self, from: Data("\"everyoneFinished\"".utf8)), .everyoneFinished)
    }

    func testInvalidStartDateCannotBePublished() {
        var options = ATHLTHTournamentCompetitionSettings()
        options.startsAt = Date().addingTimeInterval(-86_400)
        XCTAssertFalse(options.isValid)
        options.startsAt = Date().addingTimeInterval(60 * 86_400)
        XCTAssertTrue(options.isValid)
        options.startsAt = Date().addingTimeInterval(400 * 86_400)
        XCTAssertFalse(options.isValid)
    }

    func testClockAndCalendarIntervalBounds() {
        var options = ATHLTHTournamentCompetitionSettings()
        options.unit = .month
        options.every = 12
        XCTAssertTrue(options.isValid)
        options.every = 13
        XCTAssertFalse(options.isValid)
        options.unit = .minute
        options.every = 15
        XCTAssertTrue(options.isValid)
        options.unit = .hour
        options.every = 721
        XCTAssertFalse(options.isValid)
    }

    func testOnlySupportedExerciseDeadlinePresetsAreAccepted() {
        var options = ATHLTHTournamentCompetitionSettings()
        for hours in ATHLTHTournamentCadence.completionHours {
            options.completionHours = hours
            XCTAssertTrue(options.isValid)
        }
        options.completionHours = 0
        XCTAssertFalse(options.isValid)
        options.completionHours = 721
        XCTAssertFalse(options.isValid)
    }

    func testAllApprovalTypesAndVoluntaryRewardsRoundTripThroughDrafts() throws {
        var options = ATHLTHTournamentCompetitionSettings()
        options.startsAt = Date().addingTimeInterval(6 * 86_400)
        options.unlock = .everyoneFinished
        options.invitationPermission = .participants
        options.joinApproval = .participants
        options.agreement.allowed = "Only completed verified workouts"
        options.agreement.prohibited = "No false activity data"
        options.agreement.firstPrize = "Coffee"
        options.agreement.secondPrize = "Medal"
        options.agreement.thirdPrize = "Trophy"
        options.agreement.loserConsequence = "Volunteer to choose the next playlist"

        let roster = participants()
        let draft = ATHLTHTournamentDraft(
            ownerID: roster[0].id,
            clubID: nil,
            title: "Autumn Championship",
            format: .groups,
            groupSize: 4,
            qualifiersPerGroup: 2,
            participants: roster,
            allowedActivities: [.running, .walking, .strength],
            competitionSettings: options
        )
        let restored = try JSONDecoder().decode(
            ATHLTHTournamentDraft.self,
            from: JSONEncoder().encode(draft)
        )
        XCTAssertEqual(restored.competitionSettings, options)
        XCTAssertTrue(restored.competitionSettings.requiresExplicitConsent)
        XCTAssertEqual(restored.competitionSettings.joinApproval, .participants)
        XCTAssertEqual(restored.competitionSettings.unlock, .everyoneFinished)
        XCTAssertNil(restored.seasonID)
    }

    func testOldTournamentDraftsDefaultToSafePermissionRules() throws {
        let roster = participants()
        let draft = ATHLTHTournamentDraft(
            ownerID: roster[0].id, clubID: nil,
            title: "Legacy league", format: .league,
            groupSize: 4, qualifiersPerGroup: 2, participants: roster
        )
        var payload = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(draft))
                as? [String: Any]
        )
        payload.removeValue(forKey: "competitionSettings")
        let data = try JSONSerialization.data(withJSONObject: payload)
        let old = try JSONDecoder().decode(
            ATHLTHTournamentDraft.self, from: data
        )
        XCTAssertEqual(old.competitionSettings.invitationPermission, .admin)
        XCTAssertEqual(old.competitionSettings.joinApproval, .admin)
        XCTAssertNil(old.competitionSettings.startsAt)
        XCTAssertEqual(old.competitionSettings.unlock, .interval)
        XCTAssertFalse(old.competitionSettings.requiresExplicitConsent)
    }

    func testInvitationsDefaultToThreeDaysAndCancellation() {
        var settings = ATHLTHTournamentCompetitionSettings()
        XCTAssertEqual(settings.invitationDays, 3)
        XCTAssertEqual(settings.unansweredPolicy, .cancel)
        XCTAssertTrue(settings.allowFeedPost)
        settings.invitationDays = 0
        XCTAssertFalse(settings.isValid)
        settings.invitationDays = 31
        XCTAssertFalse(settings.isValid)
        settings.invitationDays = 10
        settings.unansweredPolicy = .replace
        XCTAssertTrue(settings.isValid)
        settings.unansweredPolicy = .continue
        XCTAssertTrue(settings.isValid)
        settings.allowFeedPost = false
        XCTAssertTrue(settings.isValid)
    }

    func testNewStartModesAndMeetingCoordinates() {
        var settings = ATHLTHTournamentCompetitionSettings()
        settings.startMode = .scheduled
        XCTAssertFalse(settings.isValid)
        settings.startsAt = Date().addingTimeInterval(86_400)
        XCTAssertTrue(settings.isValid)
        settings.environment = .outdoor
        settings.meetingPlace = "Stadionporten"
        settings.meetingLat = 63.4297
        settings.meetingLon = 10.3933
        XCTAssertTrue(settings.isValid)
        settings.meetingLon = 181
        XCTAssertFalse(settings.isValid)
        settings.meetingLon = 10.3933
        settings.meetingPlace = String(repeating: "A", count: 241)
        XCTAssertFalse(settings.isValid)
    }

    func testCoachExerciseProposalMustHaveUniqueCatalogIDs() {
        var settings = ATHLTHTournamentCompetitionSettings()
        let id = UUID()
        settings.coachExerciseIDs = [id, id]
        XCTAssertFalse(settings.isValid)
        settings.coachExerciseIDs = [id, UUID()]
        XCTAssertTrue(settings.isValid)
        settings.coachExerciseIDs = (0..<13).map { _ in UUID() }
        XCTAssertFalse(settings.isValid)
    }

    func testPreviousDraftSettingsDecodeWithSafeDefaults() throws {
        let json = Data(#"""
        {
            "unlock":"interval",
            "every":7,
            "unit":"day",
            "completionHours":48,
            "invitationPermission":"admin",
            "joinApproval":"admin",
            "agreement": {
                "allowed":"","prohibited":"","firstPrize":"",
                "secondPrize":"","thirdPrize":"","loserConsequence":""
            }
        }
        """#.utf8)
        let old = try JSONDecoder().decode(
            ATHLTHTournamentCompetitionSettings.self, from: json
        )
        XCTAssertEqual(old.startMode, .manual)
        XCTAssertEqual(old.environment, .any)
        XCTAssertEqual(old.invitationDays, 3)
        XCTAssertEqual(old.unansweredPolicy, .cancel)
        XCTAssertTrue(old.allowFeedPost)
        XCTAssertTrue(old.coachExerciseIDs.isEmpty)
        XCTAssertNil(old.meetingLat)
        XCTAssertNil(old.startsAt)
    }

    func testRulesCannotExceedBackendLengthBound() {
        var options = ATHLTHTournamentCompetitionSettings()
        options.agreement.firstPrize = String(repeating: "A", count: 501)
        XCTAssertFalse(options.isValid)
        options.agreement.firstPrize = String(repeating: "A", count: 500)
        XCTAssertTrue(options.isValid)
    }
    func testPreStartWarmupScopesDoNotSharePersonalRecipeOrAffectScoring() throws {
        var settings = ATHLTHTournamentCompetitionSettings()
        let plan = ATHLTHCompetitionWarmupPlan(activity: .walking, durationMinutes: 8)
        settings.setWarmup(.personal, plan: plan)
        XCTAssertEqual(settings.personalWarmup, plan)
        XCTAssertNil(settings.race.sharedWarmup)
        XCTAssertEqual(settings.warmupScope, .personal)
        XCTAssertTrue(settings.race.isOperational)
        settings.setWarmup(.shared, plan: plan)
        XCTAssertNil(settings.personalWarmup)
        XCTAssertEqual(settings.race.sharedWarmup, plan)
        XCTAssertEqual(settings.warmupScope, .shared)
        let restored = try JSONDecoder().decode(ATHLTHTournamentCompetitionSettings.self,
            from: JSONEncoder().encode(settings))
        XCTAssertEqual(restored.race.sharedWarmup, plan)
        XCTAssertTrue(restored.race.plannedMeasures.isEmpty)
        XCTAssertTrue(restored.race.isOperational)
        settings.setWarmup(.none, plan: plan)
        XCTAssertNil(settings.warmupPlan)
        XCTAssertFalse(ATHLTHCompetitionWarmupPlan(activity: .strength, durationMinutes: 8).isValid)
        XCTAssertFalse(ATHLTHCompetitionWarmupPlan(activity: .walking, durationMinutes: 31).isValid)
    }

    func testWarmupAdmissionNeverStartsAfterReadyOrCompetitionStart() {
        XCTAssertTrue(ATHLTHCompetitionWarmupPlan.permitsStart(status: "inviting", response: "accepted", removed: false, ready: false))
        XCTAssertFalse(ATHLTHCompetitionWarmupPlan.permitsStart(status: "active", response: "accepted", removed: false, ready: false))
        XCTAssertFalse(ATHLTHCompetitionWarmupPlan.permitsStart(status: "inviting", response: "accepted", removed: false, ready: true))
        XCTAssertFalse(ATHLTHCompetitionWarmupPlan.permitsStart(status: "inviting", response: "invited", removed: false, ready: false))
        XCTAssertFalse(ATHLTHCompetitionWarmupPlan.permitsStart(status: "inviting", response: "accepted", removed: true, ready: false))
    }

}
