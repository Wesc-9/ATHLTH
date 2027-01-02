import CoreGraphics
import XCTest
@testable import ATHLTH

final class ATHLTHCompetitionCreationPolicyTests: ATHLTHNorwegianTextTestCase {
    private let owner = UUID()
    private let rival = UUID()

    func testCompetitionRegistrationRejectionDoesNotBlameNetwork() {
        let rejected = ATHLTHCompetitionExerciseRegistrationError.rejected(status: 422, code: "unknown_native")
        XCTAssertTrue(ATHLTHCompetitionExerciseRegistrationError.message(for: rejected).contains("ikke godkjent"))
        let measurement = ATHLTHCompetitionExerciseRegistrationError.rejected(status: 422, code: "measurement_type")
        XCTAssertTrue(ATHLTHCompetitionExerciseRegistrationError.message(for: measurement).contains("resultatmåling"))
        XCTAssertTrue(ATHLTHCompetitionExerciseRegistrationError.message(for: URLError(.notConnectedToInternet)).contains("internett"))
    }

    func testPredefinedCompetitionExercisesKeepServerMetricAndTarget() {
        let fixtures: [(ATHLTHTournamentActivity, String, Double?, String)] = [
            (.strength, "repetitions", nil, "Flest repetisjoner"), // push-ups
            (.strength, "repetitions", nil, "Flest repetisjoner"), // squats
            (.strength, "repetitions", nil, "Flest repetisjoner"), // burpees
            (.strength, "time", nil, "Lengst holdetid"), // plank
            (.running, "distance", 3000, "Raskest tid"),
            (.running, "distance", 5000, "Raskest tid"),
            (.running, "distance", 10000, "Raskest tid"),
            (.running, "duration", 1800, "Lengst distanse"),
            (.walking, "distance", 5000, "Raskest tid"),
            (.walking, "distance", 10000, "Raskest tid")
        ]
        for (activity, metric, target, description) in fixtures {
            let id = UUID()
            let remote = ATHLTHTournamentActivityTemplateRemote(id: id, title: "Preset",
                activityType: activity, metric: metric, targetValue: target)
            let selected = remote.competitionSelection
            XCTAssertEqual(selected.id, id)
            XCTAssertEqual(selected.metric, metric)
            XCTAssertEqual(selected.targetValue, target)
            XCTAssertTrue(selected.hasSupportedMetric)
            XCTAssertFalse(selected.canCustomizeMeasure)
            XCTAssertTrue(selected.resultDescription.hasPrefix(description))
        }
        let library = ATHLTHTournamentExerciseSearchResult(id: UUID(), name: "Bench Press", isActivityTemplate: false)
        XCTAssertTrue(library.canCustomizeMeasure)
        XCTAssertTrue(library.hasSupportedMetric)
        let invalid = ATHLTHTournamentExerciseSearchResult(id: UUID(), name: "Invalid", isActivityTemplate: true,
            metric: "distance", activity: .running)
        XCTAssertFalse(invalid.hasSupportedMetric)
        XCTAssertFalse(invalid.canCustomizeMeasure)
    }

    func testLongestDistanceCardNamesTheMeasureAndKeepsTheRunningTarget() {
        let longest = ATHLTHCompetitionCardioTarget(activity: .running, treadmill: false,
                                                    metric: .duration, value: 1800)
        XCTAssertEqual(longest.competitionTitle, "Lengste distanse")
        XCTAssertEqual(longest.competitionValueText, "30 min")
        XCTAssertFalse(longest.isSprint)
        let walking = ATHLTHCompetitionCardioTarget(activity: .walking, treadmill: false,
                                                    metric: .duration, value: 1800)
        XCTAssertEqual(walking.competitionTitle, "Lengste distanse")
        XCTAssertEqual(walking.competitionValueText, "30 min")
        let sprint = ATHLTHCompetitionCardioTarget(activity: .running, treadmill: false,
                                                   metric: .distance, value: 100)
        XCTAssertTrue(sprint.isSprint)
        XCTAssertEqual(sprint.competitionTitle, "Sprint")
        XCTAssertEqual(sprint.competitionValueText, "100 m")
        let fiveKilometres = ATHLTHCompetitionCardioTarget(activity: .running, treadmill: false,
                                                           metric: .distance, value: 5000)
        XCTAssertEqual(fiveKilometres.competitionTitle, "Raskeste tid")
        XCTAssertEqual(fiveKilometres.competitionValueText, "5 km")
    }

    func testRulesRequireNameAndValidRosterBeforeReview() {
        let others = [rival, UUID(), UUID(), UUID()]
        for format in ATHLTHCompetitionFormat.allCases {
            let min = ATHLTHCompetitionCreationPolicy.minOpponents(format)
            let valid = Set(others.prefix(min))
            XCTAssertTrue(ATHLTHCompetitionCreationPolicy.canCompleteSetup(
                name: format.title, ownerID: owner, opponents: valid, format: format))
            XCTAssertFalse(ATHLTHCompetitionCreationPolicy.canCompleteSetup(
                name: format.title, ownerID: owner, opponents: Set(others.prefix(min - 1)), format: format))
            XCTAssertFalse(ATHLTHCompetitionCreationPolicy.canCompleteSetup(
                name: " ", ownerID: owner, opponents: valid, format: format))
            XCTAssertFalse(ATHLTHCompetitionCreationPolicy.canCompleteSetup(
                name: format.title, ownerID: owner, opponents: valid.union([owner]), format: format))
        }
        XCTAssertFalse(ATHLTHCompetitionCreationPolicy.canCompleteSetup(
            name: "Duell", ownerID: owner, opponents: Set(others.prefix(2)), format: .duel))
    }

    func testRulesValidationRejectsMissingOrUnavailableFriends() {
        for format in ATHLTHCompetitionFormat.allCases {
            let roster = Set((0..<ATHLTHCompetitionCreationPolicy.minOpponents(format)).map { _ in UUID() })
            XCTAssertNotNil(ATHLTHCompetitionCreationPolicy.setupIssue(
                name: format.title, ownerID: owner, opponents: [], availableFriends: roster, format: format))
            XCTAssertNotNil(ATHLTHCompetitionCreationPolicy.setupIssue(
                name: format.title, ownerID: owner, opponents: roster, availableFriends: [], format: format))
            XCTAssertNil(ATHLTHCompetitionCreationPolicy.setupIssue(
                name: format.title, ownerID: owner, opponents: roster, availableFriends: roster, format: format))
        }
    }

    func testChangingCompetitionFormatPreservesSelectedFriend() {
        let other = UUID()
        let roster: Set<UUID> = [rival, other]
        XCTAssertEqual(ATHLTHCompetitionCreationPolicy.opponentsAfterFormatChange(
            roster, format: .duel, preferred: rival), Set([rival]))
        XCTAssertEqual(ATHLTHCompetitionCreationPolicy.opponentsAfterFormatChange(
            roster, format: .single, preferred: rival), roster)
    }

    private func valid(
        activity: ATHLTHQuickStartActivity,
        format: ATHLTHCompetitionFormat,
        opponents: Set<UUID>,
        metric: ATHLTHChallengeScoring,
        distance: Double = 5,
        duration: Double = 30,
        exercise: String = "Squat",
        name: String = "Competition"
    ) -> Bool {
        ATHLTHCompetitionCreationPolicy.canPublish(
            name: name,
            ownerID: owner,
            opponents: opponents,
            format: format,
            metric: metric,
            activity: activity,
            distanceKM: distance,
            durationMinutes: duration,
            exerciseName: exercise,
            endsAt: Date().addingTimeInterval(7 * 86_400),
            now: Date()
        )
    }

    func testAllThreeSportsUseEstablishedChallengeAndTournamentTypes() {
        XCTAssertEqual(
            ATHLTHCompetitionCreationPolicy.sport(.running), .running
        )
        XCTAssertEqual(
            ATHLTHCompetitionCreationPolicy.sport(.walking), .walking
        )
        XCTAssertEqual(
            ATHLTHCompetitionCreationPolicy.sport(.strength), .strength
        )
        XCTAssertEqual(
            ATHLTHCompetitionCreationPolicy.tournamentActivity(.running),
            .running
        )
        XCTAssertEqual(
            ATHLTHCompetitionCreationPolicy.tournamentActivity(.walking),
            .walking
        )
        XCTAssertEqual(
            ATHLTHCompetitionCreationPolicy.tournamentActivity(.strength),
            .strength
        )
    }

    func testSharedCompetitionPickerUsesCanonicalTypesWithoutIncorrectSportMapping() {
        XCTAssertEqual(Set(ATHLTHPlannedWorkoutType.defaultOrder), Set(ATHLTHPlannedWorkoutType.allCases))
        XCTAssertEqual(ATHLTHPlannedWorkoutType.defaultOrder.count, 6)
        XCTAssertEqual(ATHLTHCompetitionCreationPolicy.quickStartActivity(for: .running), .running)
        XCTAssertEqual(ATHLTHCompetitionCreationPolicy.quickStartActivity(for: .walking), .walking)
        XCTAssertEqual(ATHLTHCompetitionCreationPolicy.quickStartActivity(for: .strength), .strength)
        XCTAssertNil(ATHLTHCompetitionCreationPolicy.quickStartActivity(for: .cycling))
        XCTAssertNil(ATHLTHCompetitionCreationPolicy.quickStartActivity(for: .mobility))
        XCTAssertNil(ATHLTHCompetitionCreationPolicy.quickStartActivity(for: .custom))
    }

    func testCompetitionHasOwnEntryInsteadOfQuickStart() {
        for sport in [
            ATHLTHQuickStartActivity.running, .walking, .strength
        ] {
            XCTAssertFalse(sport.types.contains(.competition))
        }
        XCTAssertEqual(ATHLTHCompetitionFormat.allCases.count, 4)
    }

    func testDuelCannotStartWithoutOneEligibleOpponent() {
        XCTAssertFalse(valid(
            activity: .running, format: .duel, opponents: [],
            metric: .fastestDistance
        ))
        XCTAssertFalse(valid(
            activity: .running, format: .duel, opponents: [owner],
            metric: .fastestDistance
        ))
        XCTAssertTrue(valid(
            activity: .running, format: .duel, opponents: [rival],
            metric: .fastestDistance
        ))
        XCTAssertFalse(valid(
            activity: .running, format: .duel,
            opponents: [rival, UUID()],
            metric: .fastestDistance
        ))
    }

    func testCupAndLeagueRequireDifferentRosterSizes() {
        let players: Set<UUID> = [rival, UUID()]
        XCTAssertTrue(valid(
            activity: .walking, format: .league,
            opponents: players, metric: .mostDistance
        ))
        XCTAssertFalse(valid(
            activity: .walking, format: .cup,
            opponents: players, metric: .mostDistance
        ))
        XCTAssertTrue(valid(
            activity: .walking, format: .cup,
            opponents: players.union([UUID()]), metric: .mostDistance
        ))
    }

    func testLeagueAllowsOneOpponentAndCupNeedsThreeOpponents() {
        XCTAssertEqual(ATHLTHCompetitionCreationPolicy.minOpponents(.league), 1)
        XCTAssertEqual(ATHLTHCompetitionCreationPolicy.minOpponents(.cup), 3)
        XCTAssertTrue(valid(
            activity: .running, format: .league,
            opponents: [rival], metric: .fastestDistance
        ))
        XCTAssertFalse(valid(
            activity: .running, format: .cup,
            opponents: [rival, UUID()], metric: .fastestDistance
        ))
        XCTAssertTrue(valid(
            activity: .running, format: .cup,
            opponents: [rival, UUID(), UUID()], metric: .fastestDistance
        ))
    }

    func testSingleEventHasExactlyOneSharedEventWithThreeOrMoreAthletes() {
        XCTAssertEqual(ATHLTHCompetitionCreationPolicy.minOpponents(.single), 2)
        XCTAssertTrue(ATHLTHCompetitionCreationPolicy.participantText(.single).hasPrefix("3–21 "))
        XCTAssertTrue(ATHLTHCompetitionCreationPolicy.participantText(.duel).hasPrefix("2 "))
        XCTAssertFalse(valid(
            activity: .running, format: .single,
            opponents: [rival], metric: .fastestDistance
        ))
        XCTAssertTrue(valid(
            activity: .running, format: .single,
            opponents: [rival, UUID()], metric: .fastestDistance
        ))
        XCTAssertTrue(valid(
            activity: .strength, format: .single,
            opponents: [rival, UUID(), UUID()], metric: .workoutVolume
        ))
    }

    func testVeryShortSprintsMayLastTenSeconds() {
        XCTAssertTrue(valid(
            activity: .running, format: .duel,
            opponents: [rival], metric: .farthestInTime,
            duration: 10.0 / 60.0
        ))
    }

    func testDistanceAndTimeMustBeFiniteAndWithinBounds() {
        XCTAssertFalse(valid(
            activity: .running, format: .duel, opponents: [rival],
            metric: .fastestDistance, distance: .nan
        ))
        XCTAssertFalse(valid(
            activity: .running, format: .duel, opponents: [rival],
            metric: .fastestDistance, distance: 600
        ))
        XCTAssertFalse(valid(
            activity: .walking, format: .duel, opponents: [rival],
            metric: .farthestInTime, duration: 0
        ))
    }

    func testStrengthNeedsAnExerciseForExerciseSpecificScoring() {
        XCTAssertFalse(valid(
            activity: .strength, format: .duel, opponents: [rival],
            metric: .mostReps, exercise: " "
        ))
        XCTAssertTrue(valid(
            activity: .strength, format: .duel, opponents: [rival],
            metric: .workoutVolume, exercise: ""
        ))
    }

    func testRouteTimeTrialRequiresSelectedRoute() {
        XCTAssertFalse(ATHLTHCompetitionCreationPolicy.canPublish(
            name: "Route duel",
            ownerID: owner,
            opponents: [rival],
            format: .duel,
            metric: .fastestRoute,
            activity: .running,
            distanceKM: 5,
            durationMinutes: 30,
            exerciseName: "",
            hasRoute: false,
            endsAt: Date().addingTimeInterval(86_400),
            now: Date()
        ))
        XCTAssertTrue(ATHLTHCompetitionCreationPolicy.canPublish(
            name: "Route duel",
            ownerID: owner,
            opponents: [rival],
            format: .duel,
            metric: .fastestRoute,
            activity: .running,
            distanceKM: 5,
            durationMinutes: 30,
            exerciseName: "",
            hasRoute: true,
            endsAt: Date().addingTimeInterval(86_400),
            now: Date()
        ))
    }

    func testOnlyCompatibleDuelsCanBePublished() {
        XCTAssertFalse(valid(
            activity: .strength, format: .duel, opponents: [rival],
            metric: .fastestDistance
        ))
        XCTAssertFalse(valid(
            activity: .running, format: .duel, opponents: [rival],
            metric: .workoutVolume
        ))
    }

    func testAutomaticDuelTitleIncludesBothUsersAndChosenBranches() {
        XCTAssertEqual(ATHLTHCompetitionCreationPolicy.duelName(owner: "bruker1",
            opponent: "bruker2", branches: ["Løping", "Styrke"], norwegian: true),
            "Løping og Styrke · bruker1 vs bruker2")
        XCTAssertEqual(ATHLTHCompetitionCreationPolicy.duelName(owner: "bruker1",
            opponent: "bruker2", branches: ["Styrke"], exercises: ["Benkpress", "Knebøy"],
            norwegian: true), "Benkpress +1 · bruker1 vs bruker2")
        XCTAssertEqual(ATHLTHCompetitionCreationPolicy.duelName(owner: "bruker1",
            opponent: "bruker2", branches: [], norwegian: true), "bruker1 vs bruker2")
        XCTAssertEqual(ATHLTHCompetitionCreationPolicy.groupName(format: "Liga",
            branches: [], exercises: ["Benkpress"], norwegian: true), "Liga · Benkpress")
        XCTAssertEqual(ATHLTHCompetitionCreationPolicy.duelName(owner: "bruker1",
            opponent: "bruker2", branches: ["Running", "Strength"], norwegian: false),
            "Running and Strength · bruker1 vs bruker2")
        XCTAssertLessThanOrEqual(ATHLTHCompetitionCreationPolicy.duelName(
            owner: String(repeating: "a", count: 100),
            opponent: String(repeating: "b", count: 100), branches: ["Løping", "Styrke"]).count, 80)
    }

    func testCompetitionCheckpointRestoresIncompleteRulesAndAccountIsolation() throws {
        let defaults = UserDefaults(suiteName: "athlth.test.competition.\(UUID())")!
        let key = "duel.test.running.true"
        var settings = ATHLTHTournamentCompetitionSettings()
        settings.selectedExerciseIDs = []
        settings.race.duelMode = true
        settings.completionHours = 72
        let draft = ATHLTHTournamentDraft(ownerID: owner, clubID: nil,
            title: "", format: .league, singleEventMode: true, groupSize: 4,
            qualifiersPerGroup: 2, participants: [.init(id: owner, username: "bruker1"),
                .init(id: rival, username: "bruker2")], allowedActivities: [.running, .strength],
            competitionSettings: settings)
        let checkpoint = ATHLTHCompetitionCreationCheckpoint(owner: owner, format: "duel",
            leagueStyle: .league, customTitle: "", opponents: [rival], rules: draft,
            inRules: true, scrollID: "timing")
        checkpoint.save(entry: key, defaults: defaults)
        let loaded = try XCTUnwrap(ATHLTHCompetitionCreationCheckpoint.load(owner: owner, entry: key, defaults: defaults))
        XCTAssertEqual(loaded.customTitle, "")
        XCTAssertEqual(loaded.opponents, [rival])
        XCTAssertEqual(loaded.rules?.id, draft.id)
        XCTAssertEqual(loaded.rules?.competitionSettings.completionHours, 72)
        XCTAssertEqual(loaded.rules?.competitionSettings.selectedExerciseIDs, [])
        XCTAssertEqual(loaded.scrollID, "timing")
        XCTAssertTrue(loaded.inRules)
        XCTAssertNil(ATHLTHCompetitionCreationCheckpoint.load(owner: rival, entry: key, defaults: defaults))
        ATHLTHCompetitionCreationCheckpoint.clear(owner: owner, entry: key, defaults: defaults)
        XCTAssertNil(ATHLTHCompetitionCreationCheckpoint.load(owner: owner, entry: key, defaults: defaults))
    }

    func testOnlyOperationalCompetitionBranchesCanBeSelected() throws {
        XCTAssertEqual(ATHLTHTournamentActivity.supportedForCreation, [.running, .walking, .strength])
        for format in ATHLTHCompetitionFormat.allCases {
            XCTAssertTrue(ATHLTHTournamentActivity.canCreate(with: [.running, .strength]), format.rawValue)
            for unavailable in [ATHLTHTournamentActivity.swimming, .hiking, .cycling] {
                XCTAssertFalse(unavailable.isAvailableForCreation)
                XCTAssertFalse(ATHLTHTournamentActivity.canCreate(with: [unavailable]), format.rawValue)
                XCTAssertFalse(ATHLTHTournamentActivity.canCreate(with: [.running, unavailable]), format.rawValue)
                let data = try JSONEncoder().encode(unavailable)
                XCTAssertEqual(try JSONDecoder().decode(ATHLTHTournamentActivity.self, from: data), unavailable)
            }
        }
        XCTAssertFalse(ATHLTHTournamentActivity.canCreate(with: []))
    }

    func testIncompleteParticipantStepIsResumableForEveryFormat() throws {
        let defaults = UserDefaults(suiteName: "athlth.test.competition.\(UUID())")!
        for format in ATHLTHCompetitionFormat.allCases {
            let key = format.rawValue + ".none.running.true"
            let checkpoint = ATHLTHCompetitionCreationCheckpoint(owner: owner, format: format.rawValue,
                leagueStyle: .league, customTitle: "", opponents: [rival], rules: nil,
                inRules: false, scrollID: nil)
            checkpoint.save(entry: key, defaults: defaults)
            let restored = try XCTUnwrap(ATHLTHCompetitionCreationCheckpoint.load(owner: owner, entry: key, defaults: defaults))
            XCTAssertTrue(restored.hasProgress)
            XCTAssertFalse(restored.inRules)
            XCTAssertEqual(restored.format, format.rawValue)
            XCTAssertNotNil(restored.updatedAt)
            ATHLTHCompetitionCreationCheckpoint.clear(owner: owner, entry: key, defaults: defaults)
        }
    }

    func testStudioCompetitionLayoutUsesActualDetailWidth() {
        XCTAssertFalse(ATHLTHCompetitionStudioLayout.usesColumns(width: 799, accessibilityText: false))
        XCTAssertTrue(ATHLTHCompetitionStudioLayout.usesColumns(width: 800, accessibilityText: false))
        XCTAssertFalse(ATHLTHCompetitionStudioLayout.usesColumns(width: 1200, accessibilityText: true))
        for width: CGFloat in [800, 850, 1000, 1350] {
            let content = width - 2 * ATHLTHCompetitionStudioLayout.padding
            let overview = ATHLTHCompetitionStudioLayout.overviewWidth(contentWidth: content)
            let remaining = content - overview - ATHLTHCompetitionStudioLayout.spacing
            XCTAssertGreaterThanOrEqual(overview, 285)
            XCTAssertGreaterThan(remaining, overview)
        }
    }

    func testStudioFormatCardsRespectColumnBudgetAndCompactHeight() {
        let layout = ATHLTHCompetitionStudioLayout.self
        for width: CGFloat in [320, 470, 620, 1000] {
            let grid = layout.formatGridWidth(available: width)
            XCTAssertLessThan(grid, width)
            let count = layout.formatColumnCount(width: grid, accessibilityText: false)
            let tile = (grid - CGFloat(count - 1) * layout.formatSpacing) / CGFloat(count)
            XCTAssertGreaterThan(tile, 0)
            XCTAssertLessThanOrEqual(tile * CGFloat(count) + CGFloat(count - 1) * layout.formatSpacing, width)
        }
        XCTAssertLessThan(layout.formatImageHeight(isGhost: false, accessibilityText: false), 142)
        XCTAssertLessThan(layout.formatTextMinimumHeight(isGhost: false, accessibilityText: false), 112)
        XCTAssertEqual(layout.formatImageHeight(isGhost: false, accessibilityText: true), 142)
        XCTAssertEqual(layout.formatTextMinimumHeight(isGhost: false, accessibilityText: true), 112)
    }

    func testStudioCompetitionFormatsAdaptToAvailableColumnWidth() {
        XCTAssertEqual(ATHLTHCompetitionStudioLayout.formatColumnCount(width: 469, accessibilityText: false), 1)
        XCTAssertEqual(ATHLTHCompetitionStudioLayout.formatColumnCount(width: 470, accessibilityText: false), 2)
        XCTAssertEqual(ATHLTHCompetitionStudioLayout.formatColumnCount(width: 800, accessibilityText: true), 1)
    }

    func testSetupTabsReopenWhereTheDraftWasLeft() {
        typealias Tab = ATHLTHCompetitionSetupTab
        for tab in Tab.allCases {
            XCTAssertEqual(Tab.containing(scrollID: tab.firstScrollID, isDuel: true), tab)
        }
        XCTAssertEqual(Tab.containing(scrollID: "capture", isDuel: true), .rules)
        XCTAssertEqual(Tab.containing(scrollID: "capture", isDuel: false), .rules)
        XCTAssertNil(Tab.containing(scrollID: "unknown", isDuel: false))
        XCTAssertEqual(Tab.available(hasParticipants: false), [.exercises, .rules])
    }

    @MainActor
    func testRunningTargetsAreSortedByLengthAndNotByName() {
        let items = [("Løp 10 km", 10_000.0), ("Løp 3 km", 3_000), ("Sprint 100 m", 100)].map {
            ATHLTHTournamentExerciseSearchResult(id: UUID(), name: $0.0, isActivityTemplate: true,
                                                 metric: "distance", activity: .running, targetValue: $0.1)
        }
        XCTAssertEqual(ATHLTHCompetitionCardioPicker.sorted(items, metric: "distance").map(\.name),
                       ["Sprint 100 m", "Løp 3 km", "Løp 10 km"])
        XCTAssertTrue(ATHLTHCompetitionCardioPicker.sorted(items, metric: "duration").isEmpty)
    }

    @MainActor
    func testFriendListShowsRecentRivalsFirstAndKeepsChosenVisible() {
        func friend(_ name: String) -> SocialProfileCard {
            SocialProfileCard(userID: UUID(), username: nil, displayName: name, bio: nil, avatarURL: nil,
                              profileVisibility: "public", createdAt: nil, updatedAt: nil)
        }
        let anna = friend("Anna"), berit = friend("Berit"), carl = friend("Carl")
        typealias Picker = ATHLTHCompetitionFriendPicker
        let ordered = Picker.ordered([berit, anna, carl], recentRivals: [carl.userID])
        XCTAssertEqual(ordered.map(\.resolvedName), ["Carl", "Anna", "Berit"])
        func names(_ chosen: Set<UUID>, _ query: String, _ all: Bool) -> [String] {
            Picker.visible(ordered, chosen: chosen, query: query, showsAll: all, collapsedCount: 1).map(\.resolvedName)
        }
        XCTAssertEqual(names([], "", false), ["Carl"])
        XCTAssertEqual(names([berit.userID], "", false), ["Carl", "Berit"])
        XCTAssertEqual(names([], "ann", false), ["Anna"])
        XCTAssertEqual(names([], "", true).count, 3)
    }
}
